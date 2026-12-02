class_name Body
## The stick figure's skeleton and its pose solver. It is part of the
## simulation: the hands, feet and the held ball that gameplay uses are the
## same points the screen draws, so nothing can float or clip by drifting
## apart from the picture.

enum { PELVIS, SPINE, CHEST, NECK, HEAD, SH_L, EL_L, HA_L, SH_R, EL_R, HA_R,
	HIP_L, KN_L, AN_L, TOE_L, HIP_R, KN_R, AN_R, TOE_R, COUNT }

const BONES := [
	[PELVIS, SPINE], [SPINE, CHEST], [CHEST, NECK], [SH_L, SH_R], [HIP_L, HIP_R],
	[SH_L, EL_L], [EL_L, HA_L], [SH_R, EL_R], [EL_R, HA_R],
	[HIP_L, KN_L], [KN_L, AN_L], [AN_L, TOE_L], [HIP_R, KN_R], [KN_R, AN_R], [AN_R, TOE_R],
]

# --- dimensions (set by setup) ---
var s := 1.0
var ankle_h := 0.09
var shin := 0.46
var thigh := 0.47
var hip_drop := 0.05
var hip_w := 0.105
var spine := 0.50
var neck := 0.11
var head_off := 0.13
var head_r := 0.115
var sh_w := 0.205
var uarm := 0.34
var farm := 0.36
var foot_len := 0.20
var stand_h := 1.04
var leg_len := 0.93
var arm_len := 0.70

# --- output ---
var j := PackedVector3Array()
var ball_pos := Vector3.ZERO      # where a held ball sits (valid when cmd.ball_held)
var f := Vector3.RIGHT            # body forward / right this tick
var r := Vector3.BACK
var cf := Vector3.RIGHT           # chest forward / right (with twist)
var cr := Vector3.BACK
var air := false

# --- gait state ---
var phase := 0.0
var foot: Array[Vector3] = [Vector3.ZERO, Vector3.ZERO]   # sole point under the ankle
var foot_yaw: Array[float] = [0.0, 0.0]
var planted: Array[bool] = [true, true]
var sw_from: Array[Vector3] = [Vector3.ZERO, Vector3.ZERO]
var sw_to: Array[Vector3] = [Vector3.ZERO, Vector3.ZERO]
var sw_yaw0: Array[float] = [0.0, 0.0]
var sw_t: Array[float] = [0.0, 0.0]
var sw_dur: Array[float] = [0.2, 0.2]
var sw_lift: Array[float] = [0.05, 0.05]
var foot_pitch: Array[float] = [0.0, 0.0]
var _air_leg: Array = [Springs.V.new(), Springs.V.new()]
var _was_moving := false
var _idle_cool := 0.0
var _mw := Springs.F.new()          # moving weight 0..1
var _run := Springs.F.new()         # run factor 0..1
var _hz_eff := 1.0                  # step cycles per second actually used this tick
var _lock_w := Springs.F.new()      # how much the steps follow the dribble 0..1
var _hz_s := Springs.F.new()
var _lock_n := 1.0                  # gait cycles per dribble: 1 running, 0.5 walking

# --- trunk state ---
var _crouch := Springs.F.new()
var _lean := Springs.F.new()
var _roll := Springs.F.new()
var _twist := Springs.F.new()
var _sink := Springs.F.new()
var _poff := Springs.V.new()
var _acc := Vector3.ZERO
var _pvel := Vector3.ZERO
var _land := Springs.F.new()

# --- arms / ball ---
var _hand: Array = [Springs.V.new(), Springs.V.new()]   # chest-local
var _pole: Array = [Springs.V.new(), Springs.V.new()]
var _on_ball: Array[float] = [0.0, 0.0]
var _ball := Springs.V.new()                             # hips-local held ball
var _ball_was := false
var _tmp: Array = [Vector3.ZERO]


func setup(size: float, arm_k := 1.0) -> void:
	s = size
	ankle_h = 0.09 * s
	shin = 0.46 * s
	thigh = 0.47 * s
	hip_drop = 0.05 * s
	hip_w = 0.105 * s
	spine = 0.50 * s
	neck = 0.11 * s
	head_off = 0.13 * s
	head_r = 0.115 * (0.6 + 0.4 * s)
	sh_w = 0.205 * s
	uarm = 0.34 * s * arm_k
	farm = 0.36 * s * arm_k
	foot_len = 0.20 * s
	leg_len = thigh + shin
	arm_len = uarm + farm
	stand_h = ankle_h + leg_len + hip_drop - 0.03 * s
	j.resize(COUNT)


## Put the body at rest at a spot (kick-off, teleports).
func place(pos: Vector3, yaw: float) -> void:
	f = MathX.fwd(yaw)
	r = MathX.right(yaw)
	cf = f
	cr = r
	for i in 2:
		var side := -1.0 if i == 0 else 1.0
		foot[i] = MathX.flat(pos) + r * side * 0.15 * s
		foot_yaw[i] = yaw + side * 0.12
		planted[i] = true
		foot_pitch[i] = 0.0
		_hand[i].reset(Vector3(0.05, -arm_len * 0.93, side * (sh_w + 0.06)))
		_pole[i].reset(Vector3(-0.5, -0.3, side * 0.5))
		_on_ball[i] = 0.0
	phase = 0.0
	_was_moving = false
	_crouch.reset(0.0)
	_lean.reset(0.0)
	_roll.reset(0.0)
	_twist.reset(0.0)
	_sink.reset(0.0)
	_poff.reset(Vector3.ZERO)
	_mw.reset(0.0)
	_run.reset(0.0)
	_lock_w.reset(0.0)
	_lock_n = 1.0
	_hz_eff = 1.0
	_hz_s.reset(_hz(0.0))
	_land.reset(0.0)
	_acc = Vector3.ZERO
	_pvel = Vector3.ZERO
	_ball_was = false
	air = false
	var cmd := PoseCmd.new()
	solve(pos, Vector3.ZERO, yaw, cmd, 1.0 / 60.0)


func hand(i: int) -> Vector3:
	return j[HA_L] if i == 0 else j[HA_R]


func shoulder(i: int) -> Vector3:
	return j[SH_L] if i == 0 else j[SH_R]


## World point for a hips-local (forward, up, right) offset, using this tick's frame.
func hips_point(l: Vector3) -> Vector3:
	return j[PELVIS] + cf * l.x + Vector3.UP * l.y + cr * l.z


func chest_point(l: Vector3) -> Vector3:
	return j[CHEST] + cf * l.x + Vector3.UP * l.y + cr * l.z


func solve(pos: Vector3, vel: Vector3, yaw: float, cmd: PoseCmd, dt: float) -> void:
	var fv := MathX.flat(vel)
	var speed := fv.length()
	f = MathX.fwd(yaw)
	r = MathX.right(yaw)
	var up := Vector3.UP
	var acc_now := (fv - _pvel) / dt
	_pvel = fv
	_acc = _acc.lerp(acc_now, MathX.k(10.0, dt))
	var was_air := air
	air = pos.y > 0.004
	var mw := _mw.step(1.0 if speed > 0.4 else 0.0, 0.07, dt)
	var run := _run.step(MathX.smooth(MathX.remap01(speed / s, 2.2, 5.5)), 0.08, dt)

	# ---------------- reach assist: bend down for low targets ----------------
	var reach_crouch := 0.0
	var reach_lean := 0.0
	for i in 2:
		if cmd.bend_to_reach and cmd.hand_mode[i] == PoseCmd.Hand.WORLD:
			var ty: float = cmd.hand_pos[i].y - pos.y
			var drop := (stand_h + spine - arm_len * 0.8) - ty
			if drop > 0.0:
				reach_crouch = maxf(reach_crouch, clampf(drop / (0.75 * s), 0.0, 1.0))
				reach_lean = maxf(reach_lean, clampf(drop / (0.7 * s), 0.0, 1.0) * 0.95)

	if air and not was_air:
		_begin_air()
	elif was_air and not air:
		_end_air(pos, fv, yaw)

	var crouch := _crouch.step(clampf(maxf(cmd.crouch, reach_crouch), 0.0, 1.0), 0.07, dt)
	var land_dip := _land.step(0.0, 0.09, dt)

	# ---------------- feet ----------------
	var hw := (0.14 + cmd.stance_w + crouch * 0.10) * s
	if air:
		pass  # feet are placed after the hips are known
	else:
		_ground_feet(pos, fv, speed, yaw, hw, cmd.stagger * s, cmd, dt)

	# ---------------- hips ----------------
	var fa := _acc.dot(f)
	var la := _acc.dot(r)
	var pitch_t := 0.03 + 0.032 * speed * (1.0 if fv.dot(f) >= 0.0 else -0.4) + clampf(fa * 0.012, -0.12, 0.2) \
		+ crouch * 0.42 + cmd.lean + reach_lean
	if air:
		pitch_t = 0.04 + cmd.lean
	var pitch := _lean.step(pitch_t, 0.09, dt)
	var roll := _roll.step(clampf(la * 0.015, -0.2, 0.2) + cmd.roll, 0.10, dt)
	var twist_gait := 0.0
	var bob := 0.0
	var sway := 0.0
	var duty := _duty(speed)
	if not air:
		twist_gait = lerpf(0.11, 0.17, run) * cos(TAU * phase) * mw
		var bk := lerpf(1.0, -1.0, run)
		bob = (0.018 + 0.022 * run) * s * bk * cos(2.0 * TAU * (phase - duty * 0.5)) * mw
		sway = -0.022 * s * sin(TAU * (phase - duty * 0.5)) * mw * (1.0 - run * 0.5)
	var tw := _twist.step(cmd.twist, 0.07, dt)
	var poff := _poff.step(cmd.pelvis_off, 0.07, dt)
	var pel := Vector3(pos.x, 0.0, pos.z) + r * sway - f * sin(pitch) * 0.16 * s \
		+ f * poff.x + r * poff.z
	var pel_y := stand_h - crouch * 0.34 * s - land_dip + bob + poff.y - run * 0.03 * s
	# the hips may never be so high that a planted leg cannot reach its foot
	if not air:
		var need := 0.0
		for i in 2:
			if not planted[i]:
				continue
			var side := -1.0 if i == 0 else 1.0
			var hipxz := pel + r * side * hip_w
			var d := MathX.flat_dist(hipxz, foot[i])
			var back := (foot[i] - hipxz).dot(fv) < 0.0 and speed > 0.5
			var lmax := leg_len * 0.985 + (0.09 * s if back else 0.0)
			var top := ankle_h + hip_drop + sqrt(maxf(lmax * lmax - d * d, 0.09 * s * s))
			need = maxf(need, pel_y - top)
		var sink := _sink.step(need, 0.035, dt)
		pel_y -= maxf(sink, need * 0.9)
	else:
		_sink.step(0.0, 0.05, dt)
	pel.y = pos.y + pel_y
	j[PELVIS] = pel

	# ---------------- spine, chest, head ----------------
	var pyaw := yaw + twist_gait
	var pf := MathX.fwd(pyaw)
	var pr := MathX.right(pyaw)
	var cyaw := yaw + tw - twist_gait * 1.05
	cf = MathX.fwd(cyaw)
	cr = MathX.right(cyaw)
	var sdir := (up * cos(pitch) + f * sin(pitch) + r * sin(roll)).normalized()
	var sdir_lo := (up * cos(pitch * 0.45) + f * sin(pitch * 0.45) + r * sin(roll * 0.5)).normalized()
	j[SPINE] = pel + sdir_lo * spine * 0.5
	j[CHEST] = j[SPINE] + sdir * spine * 0.5
	var ndir := (sdir * 0.55 + up * 0.45 + f * 0.10).normalized()
	j[NECK] = j[CHEST] + ndir * neck
	var hdir := (sdir * 0.3 + up * 0.7 + f * 0.12).normalized()
	j[HEAD] = j[NECK] + hdir * head_off
	var sh_drop := sdir * (-0.02 * s)
	var cr_t := (cr - sdir * cr.dot(sdir)).normalized()
	j[SH_L] = j[CHEST] + sh_drop - cr_t * sh_w
	j[SH_R] = j[CHEST] + sh_drop + cr_t * sh_w
	if cmd.ball_side != 0 and not air:
		# the dribbling shoulder rolls down and forward over the ball
		var dip := (cf * 0.035 - up * 0.03) * s * (0.5 + 0.5 * mw)
		if cmd.ball_side < 0:
			j[SH_L] += dip
		else:
			j[SH_R] += dip
	var hip_c := pel - up * hip_drop
	var pr_t := (pr + up * sin(roll) * 0.3).normalized()
	# the hip over the swinging leg drops a touch
	j[HIP_L] = hip_c - pr_t * hip_w
	j[HIP_R] = hip_c + pr_t * hip_w

	# ---------------- legs ----------------
	if air:
		_air_feet(cmd, pos, dt)
	for i in 2:
		var side := -1.0 if i == 0 else 1.0
		var hip := j[HIP_L] if i == 0 else j[HIP_R]
		var fd := MathX.fwd(foot_yaw[i])
		var sole := foot[i]
		var ankle := sole + up * ankle_h
		var pitch_f := foot_pitch[i]
		var toe: Vector3
		if planted[i] and not air:
			toe = sole + fd * foot_len + up * (0.035 * s)
			var lmax := leg_len * 0.992
			if hip.distance_to(ankle) > lmax:
				var base := ankle - toe
				var bl := base.length()
				var d0 := base / bl
				var d1 := (hip - toe).normalized()
				for n in 5:
					var kk := float(n + 1) / 5.0
					var a2 := toe + d0.lerp(d1, kk).normalized() * bl
					ankle = a2
					if hip.distance_to(a2) <= lmax:
						break
		else:
			var dn := fd * cos(pitch_f) - up * sin(pitch_f)
			toe = ankle + dn * foot_len - up * (ankle_h - 0.035 * s) * cos(pitch_f)
		var kpole := (pf * 1.0 + fd * 0.6 + pr * side * (0.10 + crouch * 0.35) + up * 0.15)
		var knee := MathX.ik2(hip, ankle, thigh, shin, kpole, _tmp)
		var an: Vector3 = _tmp[0]
		# keep the drawn foot attached to the solved ankle
		toe += an - ankle
		if toe.y < 0.03 * s:
			toe.y = 0.03 * s
		if i == 0:
			j[KN_L] = knee
			j[AN_L] = an
			j[TOE_L] = toe
		else:
			j[KN_R] = knee
			j[AN_R] = an
			j[TOE_R] = toe

	# ---------------- held ball ----------------
	if cmd.ball_held:
		if not _ball_was:
			# start from wherever the ball is now so a catch eases in
			var d := ball_pos - pel
			_ball.reset(Vector3(d.dot(cf), d.y, d.dot(cr)))
		var bl := _ball.step(cmd.ball_local * s, cmd.ball_hl, dt)
		var bp := pel + cf * bl.x + up * bl.y + cr * bl.z
		if cmd.ball_world_w > 0.0:
			bp = bp.lerp(cmd.ball_world, cmd.ball_world_w)
		# never inside the trunk
		bp = _clear_trunk(bp, Court.BALL_R + 0.07 * s)
		if bp.y < Court.BALL_R:
			bp.y = Court.BALL_R
		# never further than the hand that holds it can reach
		for i in 2:
			if cmd.hand_mode[i] == PoseCmd.Hand.BALL:
				var shp := j[SH_L] if i == 0 else j[SH_R]
				var hp: Vector3 = bp + cmd.hand_normal[i] * (Court.BALL_R + 0.015)
				var dd := hp - shp
				var lim := arm_len * 0.97
				if dd.length() > lim:
					bp += dd.normalized() * lim - dd
		ball_pos = bp
	_ball_was = cmd.ball_held

	# ---------------- arms ----------------
	var ch := j[CHEST]
	for i in 2:
		var side := -1.0 if i == 0 else 1.0
		var sh := j[SH_L] if i == 0 else j[SH_R]
		var mode: int = cmd.hand_mode[i]
		var tgt_l: Vector3
		var pole_l: Vector3
		var hl: float = cmd.hand_hl[i]
		var sh_l := Vector3((sh - ch).dot(cf), (sh - ch).y, (sh - ch).dot(cr))
		if mode == PoseCmd.Hand.SWING:
			var sw := (-side) * -cos(TAU * phase) * mw * cmd.arm_swing
			if air:
				sw = 0.0
			var amp := lerpf(0.30, 0.80, run)
			var a := 0.06 + sw * amp + crouch * 0.25
			var b := lerpf(0.28, 1.45, run) + maxf(sw, 0.0) * 0.35 * run + crouch * 0.5
			var ud := Vector3(sin(a), -cos(a), side * 0.14).normalized()
			var fd2 := Vector3(sin(a + b), -cos(a + b), -side * 0.10 * run).normalized()
			var el_l := sh_l + ud * uarm
			tgt_l = el_l + fd2 * farm
			pole_l = Vector3(-0.8, -0.2, side * 0.45)
			hl = 0.035
		else:
			var world_t: Vector3 = cmd.hand_pos[i]
			if mode == PoseCmd.Hand.LOCAL:
				tgt_l = cmd.hand_pos[i] * s
			else:
				if mode == PoseCmd.Hand.BALL:
					world_t = ball_pos + cmd.hand_normal[i] * (Court.BALL_R + 0.015)
				var d := world_t - ch
				tgt_l = Vector3(d.dot(cf), d.y, d.dot(cr))
			var hgt := tgt_l.y - sh_l.y
			var hi := MathX.smooth(MathX.remap01(hgt, -0.15 * s, 0.30 * s))
			pole_l = Vector3(-0.55, -0.6, side * 0.75).lerp(Vector3(0.75, -0.25, side * 0.65), hi)
			if cmd.hand_pole[i] != Vector3.ZERO:
				pole_l = cmd.hand_pole[i]
		var on_ball := mode == PoseCmd.Hand.BALL
		_on_ball[i] = MathX.approach(_on_ball[i], 1.0 if on_ball else 0.0, dt * (14.0 if on_ball else 30.0))
		var hl_l: Vector3 = _hand[i].step(tgt_l, hl, dt)
		if _on_ball[i] > 0.0:
			var kk := MathX.smooth(_on_ball[i])
			hl_l = hl_l.lerp(tgt_l, kk)
			if kk >= 1.0:
				_hand[i].x = tgt_l
		var pl: Vector3 = _pole[i].step(pole_l, 0.08, dt)
		var tw_h := ch + cf * hl_l.x + up * hl_l.y + cr * hl_l.z
		tw_h = _clear_trunk(tw_h, 0.13 * s)
		var pole_w := cf * pl.x + up * pl.y + cr * pl.z
		var el := MathX.ik2(sh, tw_h, uarm, farm, pole_w, _tmp)
		if i == 0:
			j[EL_L] = el
			j[HA_L] = _tmp[0]
		else:
			j[EL_R] = el
			j[HA_R] = _tmp[0]


func _duty(speed: float) -> float:
	return lerpf(0.62, 0.28, MathX.smooth(MathX.remap01(speed / s, 1.4, 6.5)))


func _hz(speed: float) -> float:
	return clampf(0.84 + 0.19 * speed / s, 0.85, 2.25)


## Stride cycles per second a free runner would take at this speed.
func natural_hz(speed: float) -> float:
	return _hz(speed)


## Step rate for this tick: the natural cadence, pulled onto the dribble so the
## ball hits the floor in rhythm with the feet (one bounce a stride running,
## one a step walking).
func _gait_hz(speed: float, cmd: PoseCmd, dt: float) -> float:
	var nat := _hz(speed)
	var want := 0.0
	if cmd.gait_lock_hz > 0.0 and speed > 0.6 * s:
		want = 1.0
	var w := _lock_w.step(want, 0.12, dt)
	if w <= 0.001 or cmd.gait_lock_hz <= 0.0:
		return nat
	# one bounce per stride or per step, whichever is closer to the natural cadence
	var r1 := nat / cmd.gait_lock_hz
	if _lock_n == 1.0 and r1 < 0.68:
		_lock_n = 0.5
	elif _lock_n == 0.5 and r1 > 0.78:
		_lock_n = 1.0
	var span := 1.0 if _lock_n == 1.0 else 0.5
	var lock := cmd.gait_lock_hz * _lock_n
	var target := fposmod(cmd.gait_lock_phase + _lock_n * cmd.gait_lock_u, span)
	var err := wrapf(target - fposmod(phase, span), -span * 0.5, span * 0.5)
	var hz := lock + clampf(err * 2.5, -0.3, 0.3) * lock
	hz = clampf(hz, nat * 0.86, nat * 1.3)
	return lerpf(nat, hz, w)


func _ground_feet(pos: Vector3, fv: Vector3, speed: float, yaw: float, hw: float, stagger: float, cmd: PoseCmd, dt: float) -> void:
	var moving := speed > 0.4
	var hz := _hz_s.step(_gait_hz(speed, cmd, dt), 0.06, dt)
	_hz_eff = hz
	var duty := _duty(speed)
	var run := _run.x
	if moving and not _was_moving:
		# start with the trailing foot
		var lead := 0
		if (foot[1] - foot[0]).dot(fv) > 0.0:
			lead = 0   # left is behind: it lifts first
		else:
			lead = 1
		phase = fposmod(duty - 0.5 * lead, 1.0)
	_was_moving = moving
	if moving:
		phase = fposmod(phase + hz * dt, 1.0)
	_idle_cool = maxf(_idle_cool - dt, 0.0)
	var flat_pos := MathX.flat(pos)
	var worst := -1
	var worst_err := 0.0
	for i in 2:
		var side := -1.0 if i == 0 else 1.0
		var ph := fposmod(phase + 0.5 * i, 1.0)
		var home := flat_pos + r * side * hw + f * stagger * (-side)
		var home_yaw := yaw + side * 0.12
		if planted[i]:
			foot_pitch[i] = 0.0
			var hipxz := flat_pos + r * side * hip_w
			var off := foot[i] - hipxz
			var far := off.length() > 0.70 * s or absf(off.dot(r)) > 0.52 * s
			if moving:
				if ph >= duty and ph < duty + 0.2:
					_lift(i, (1.0 - ph) / hz, lerpf(0.07, 0.36, run) * s)
				elif far and ph < duty:
					phase = fposmod(phase + (duty - ph), 1.0)
					_lift(i, (1.0 - duty) / hz, lerpf(0.07, 0.36, run) * s)
			else:
				var err := MathX.flat_dist(foot[i], home) + absf(wrapf(foot_yaw[i] - home_yaw, -PI, PI)) * 0.22
				if far:
					err += 1.0
				if err > worst_err:
					worst_err = err
					worst = i
		if not planted[i]:
			sw_t[i] += dt / sw_dur[i]
			var st: float = sw_t[i]
			var t_rem := maxf(1.0 - st, 0.0) * sw_dur[i]
			var target := home
			if moving:
				var leadv := fv * (t_rem + 0.38 * duty / hz)
				# sideways steps are shorter than forward ones
				leadv -= r * leadv.dot(r) * 0.45
				var ll := leadv.length()
				var lim := 0.62 * s + t_rem * speed
				if ll > lim:
					leadv *= lim / ll
				target = home + leadv
			sw_to[i] = sw_to[i].lerp(target, MathX.k(22.0, dt))
			var stc := clampf(st, 0.0, 1.0)
			# running: the foot lingers behind as the heel kicks up, then the
			# knee drives it through and it reaches out for the floor
			var e := MathX.smooth(lerpf(stc, pow(stc, 1.25), run))
			var p := sw_from[i].lerp(sw_to[i], e)
			# a foot never crosses to the other side of the other foot
			var o := 1 - i
			var lat := (p - foot[o]).dot(r) * side
			var gap := maxf(0.15 * s, hw * 1.1)
			if lat < gap:
				p += r * side * (gap - lat)
			# the lift peaks early (sooner when running) but leaves the floor
			# at a finite speed, so the ankle never snaps up at toe-off
			var kp := lerpf(0.3, 0.6, run)
			p.y = sw_lift[i] * sin(PI * (stc + kp * stc * (1.0 - stc)))
			foot[i] = p
			foot_yaw[i] = sw_yaw0[i] + wrapf(home_yaw - sw_yaw0[i], -PI, PI) * e
			# toes down as the foot leaves, toes up before it lands
			foot_pitch[i] = lerpf(0.9 + 0.5 * run, -0.25, MathX.smooth(st)) * sin(PI * stc) * (0.4 + 0.6 * run)
			if st >= 1.0:
				p.y = 0.0
				foot[i] = p
				planted[i] = true
				foot_pitch[i] = 0.0
				_idle_cool = 0.05
	if not moving and worst >= 0 and worst_err > 0.17 * s and planted[0] and planted[1] and _idle_cool <= 0.0:
		_lift(worst, 0.20, 0.05 * s)


func _lift(i: int, dur: float, lift: float) -> void:
	planted[i] = false
	sw_from[i] = foot[i]
	sw_to[i] = foot[i]
	sw_yaw0[i] = foot_yaw[i]
	sw_t[i] = 0.0
	sw_dur[i] = maxf(dur, 0.09)
	sw_lift[i] = lift


func _begin_air() -> void:
	for i in 2:
		var hip := j[HIP_L] if i == 0 else j[HIP_R]
		var d := (foot[i] + Vector3.UP * ankle_h) - hip
		_air_leg[i].reset(Vector3(d.dot(f), d.y, d.dot(r)))
		planted[i] = false


func _end_air(pos: Vector3, fv: Vector3, yaw: float) -> void:
	for i in 2:
		foot[i].y = 0.0
		planted[i] = true
		foot_pitch[i] = 0.0
		sw_t[i] = 1.0
	_land.v += 1.6 * s
	_was_moving = false
	_idle_cool = 0.12


func _air_feet(cmd: PoseCmd, pos: Vector3, dt: float) -> void:
	# falling close to the floor: reach the feet down for the landing
	var near := MathX.remap01(pos.y, 0.30 * s, 0.02) if _pvel_y_down else 0.0
	for i in 2:
		var side := -1.0 if i == 0 else 1.0
		var hip := j[HIP_L] if i == 0 else j[HIP_R]
		var ext := 0.90 - cmd.tuck * 0.30
		var fwd_off := -0.05 + cmd.split * 0.30 * (-side)
		var t := Vector3(fwd_off * s, -(leg_len * ext), side * 0.03 * s)
		if cmd.knee_drive != 0 and int(side) == cmd.knee_drive:
			t = Vector3(0.36 * s, -leg_len * 0.48, side * 0.02 * s)
		elif cmd.knee_drive != 0:
			t = Vector3(-0.16 * s, -leg_len * 0.93, side * 0.02 * s)
		t = t.lerp(Vector3(0.02 * s, -leg_len * 0.985, side * 0.05 * s), near)
		var l: Vector3 = _air_leg[i].step(t, 0.06, dt)
		var a := hip + f * l.x + Vector3.UP * l.y + r * l.z
		var sole := a - Vector3.UP * ankle_h
		if sole.y < 0.0:
			sole.y = 0.0
		foot[i] = sole
		foot_yaw[i] = MathX.yaw_of(f) + side * 0.10
		foot_pitch[i] = lerpf(0.75, 0.1, near)


var _pvel_y_down := false


func set_vertical(vy: float) -> void:
	_pvel_y_down = vy < 0.0


## Push a point out of the trunk (a capsule from hips to chest) and the head.
func _clear_trunk(p: Vector3, rad: float) -> Vector3:
	var a := j[PELVIS]
	var b := j[CHEST]
	var c := MathX.seg_closest(a, b, p)
	var d := p - c
	var l := d.length()
	if l < rad:
		if l < 1e-4:
			d = cf
			l = 1.0
		p = c + d / l * rad
	var hd := p - j[HEAD]
	var hl := hd.length()
	var hr := head_r + rad * 0.6
	if hl < hr and hl > 1e-4:
		p = j[HEAD] + hd / hl * hr
	return p
