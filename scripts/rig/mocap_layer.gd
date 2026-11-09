extends RefCounted
## Motion capture under the built body: the clips nearest the player's speed,
## blended on one shared gait phase, and the clips' feet planted on the floor.

const StickFigure = preload("res://scripts/stick_figure.gd")
const MotionLib = preload("res://scripts/mocap/motion_lib.gd")
const MotionMatcher = preload("res://scripts/mocap/motion_matcher.gd")
const RigMath = preload("res://scripts/rig/rig_math.gd")

const LEG_JOINTS := ["knee_l", "ankle_l", "toe_l", "knee_r", "ankle_r", "toe_r"]
const ARM_JOINTS := ["chest", "neck", "head", "shoulder_l", "elbow_l", "hand_l",
	"shoulder_r", "elbow_r", "hand_r"]
const UPPER_JOINTS := ["pelvis", "chest", "neck", "head", "shoulder_l", "elbow_l", "hand_l",
	"shoulder_r", "elbow_r", "hand_r", "hip_l", "hip_r"]
const TRAJ_LAMBDA := 4.0      # 1/s: how fast the body's speed closes on the stick's, for the predicted path
const FACE_RATE := 7.5        # 1/s: as update_facing turns an off-ball player
const HANDOVER_HALFLIFE := 0.12

var rig: StickFigure


func _init(owner_node: StickFigure) -> void:
	rig = owner_node


## The clip pose for this frame, in the player's local space: the clips
## nearest the player's speed from the dribbling or free set, in step on one
## shared gait phase. Sets _mo_w, how much of the body should use it.
func mocap(dt: float, v_local: Vector3, speed: float, with_ball: bool, st: int, defending: bool,
		air: bool, holder) -> Dictionary:
	rig._ds_w = 0.0
	var was_mm := rig._mo_mm
	rig._mo_mm = false
	var lib = MotionLib.get_lib() if rig.use_mocap else null
	if lib == null or not lib.ok:
		rig._mo_w = 0.0
		rig._mo_prev = {}
		return {}
	var p = rig.player
	var want := 1.0
	var gather: bool = st == StickFigure.S_SHOOTING and not p.shot_jumped and not air \
		and p.shot_type in ["LAYUP", "HOP LAYUP", "DUNK", "FLOATER"]
	if air or not (st == StickFigure.S_NORMAL or st == StickFigure.S_PASSING or st == StickFigure.S_STEAL or gather):
		want = 0.0
	if p.posting or p.screen_set or p.protecting:
		want = 0.0
	# guarding the ball: a real defender's stance and slides
	var def_mode: bool = defending and Vector2(p.pos.x - holder.pos.x, p.pos.z - holder.pos.z).length() < 4.5 \
		and not lib.sets["def"].is_empty()
	# the dribbler's legs stay on the loop blends (SkillMimic's low, wide
	# stance): the capture's dribblers are upright. Moving, his upper body
	# comes from motion matching (see _upper_from_mm)
	rig._mm_ball = StickFigure.use_mm and with_ball and not def_mode
	if StickFigure.use_mm and not with_ball:
		var mask := MotionMatcher.TAG_DEF if def_mode else MotionMatcher.TAG_FREE
		var mm := _matched(dt, want, speed, not was_mm, mask)
		if not mm.is_empty():
			return _handover(mm, true, dt)
	if not with_ball and not def_mode:
		want *= smoothstep(0.5, 1.3, speed)    # there's no standing clip without the ball
	# the clips run one way (forward, or sideways for slides): other
	# directions fall back to the built steps
	var cands := []
	var travel_dir := Vector3(0, 0, 1)
	if def_mode:
		for e in lib.sets["def"]:
			if e["stand"]:
				if not e["mirror"]:
					cands.append(e)
			elif (e["dir"].x > 0.0) == (v_local.x >= 0.0):
				cands.append(e)
				travel_dir = e["dir"]
	var ang := 0.0
	if speed > 0.3:
		ang = wrapf(atan2(v_local.x, v_local.z) - atan2(travel_dir.x, travel_dir.z), -PI, PI)
	rig._mo_angle = lerp_angle(rig._mo_angle, ang, 1.0 - exp(-10.0 * dt))
	if speed > 0.6:
		want *= 1.0 - smoothstep(0.8, 1.25, absf(rig._mo_angle))
	rig._mo_w = RigMath.approach(rig._mo_w, want, 6.0, dt)

	# target weights: the two entries either side of the speed
	var hand: float = p.dribble_hand() if with_ball else 0.0
	if not def_mode:
		for e in lib.sets["ball" if with_ball else "free"]:
			if with_ball and not is_equal_approx(e["ball_hand"], hand):
				continue
			if not with_ball and e["mirror"]:
				continue
			cands.append(e)
	var target := {}
	if not cands.is_empty():
		var speeds := []
		for e in cands:
			speeds.append(0.0 if e["stand"] else e["speed"])
		if speed <= speeds[0]:
			target[cands[0]["name"]] = 1.0
		elif speed >= speeds[-1]:
			target[cands[-1]["name"]] = 1.0
		else:
			for k in range(cands.size() - 1):
				var a: float = speeds[k]
				var b: float = speeds[k + 1]
				if speed >= a and speed < b:
					var u := (speed - a) / maxf(b - a, 0.01)
					if cands[k]["stand"]:
						# a standing clip and a stepping one don't average: a
						# mix is neither, so hand over to the steps by a slow walk
						u = clampf((speed - 0.2) / 0.35, 0.0, 1.0)
					target[cands[k]["name"]] = 1.0 - u
					target[cands[k + 1]["name"]] = u
	var wts := {}
	for n in rig._mo_wts:
		wts[n] = RigMath.approach(rig._mo_wts[n], target.get(n, 0.0), 8.0, dt)
	for n in target:
		if not wts.has(n):
			wts[n] = RigMath.approach(0.0, target[n], 8.0, dt)
	rig._mo_wts = {}
	var tot := 0.0
	for n in wts:
		if wts[n] > 0.004:
			rig._mo_wts[n] = wts[n]
			tot += wts[n]
	if tot < 0.001:
		rig._mo_prev = {}
		return {}

	# advance the shared gait phase at the blended clips' cadence
	var gsum := 0.0
	var hz := 0.0
	for n in rig._mo_wts:
		var e: Dictionary = lib.entries[n]
		if e["cycles"] > 0:
			var rate := clampf(pow(speed / maxf(e["speed"], 0.1), 0.6), 0.55, 1.6)
			hz += rig._mo_wts[n] * MotionLib.cycle_hz(e) * rate
			gsum += rig._mo_wts[n]
	rig._mo_gait_w = gsum / tot
	if rig._mo_feet and gsum > 0.0:
		rig.gait_hz = hz / gsum
		rig._gphase = fmod(rig._gphase + dt * rig.gait_hz, 64.0)
		rig._gait = rig._gphase * TAU
	rig._mo_stand_f += dt * MotionLib.FPS

	# blend
	var out := {}
	for j in MotionLib.JOINTS:
		out[j] = Vector3.ZERO
	rig._mo_contact = [0.0, 0.0]
	for n in rig._mo_wts:
		var e: Dictionary = lib.entries[n]
		var w: float = rig._mo_wts[n] / tot
		var f: float = MotionLib.frame_at_phase(e, rig._gphase) if e["cycles"] > 0 else rig._mo_stand_f
		var ps := MotionLib.pose_at(e, f)
		if e["cycles"] > 0:
			# longer or shorter strides for speeds between and beyond the clips
			var sf := clampf(pow(speed / maxf(e["speed"], 0.1), 0.4), 0.75, 1.4)
			var pz: float = ps["pelvis"].z
			for j in LEG_JOINTS:
				var k := sf if not j.begins_with("knee") else lerpf(1.0, sf, 0.5)
				var v: Vector3 = ps[j]
				v.z = pz + (v.z - pz) * k
				ps[j] = v
			for side in 2:
				rig._mo_contact[side] += w * (1.0 if MotionLib.contact_at(e, f, side) else 0.0)
		else:
			rig._mo_contact[0] += w
			rig._mo_contact[1] += w
		for j in MotionLib.JOINTS:
			out[j] += ps[j] * w
	# legs turn toward the way they run, the hips part of the way
	if absf(rig._mo_angle) > 0.01 and speed > 0.3:
		var piv: Vector3 = out["pelvis"]
		var rot := Basis(Vector3.UP, rig._mo_angle)
		var half_rot := Basis(Vector3.UP, rig._mo_angle * 0.5)
		for j in LEG_JOINTS:
			out[j] = piv + rot * (out[j] - piv)
		for j in ["hip_l", "hip_r"]:
			out[j] = piv + half_rot * (out[j] - piv)
	if with_ball and not def_mode:
		for n in rig._mo_wts:
			if lib.entries[n]["stand"]:
				rig._ds_w += rig._mo_wts[n] / tot
		rig._ds_w *= rig._mo_w
	if rig._mm_ball:
		_upper_from_mm(dt, speed, out, p.dribble_hand())
	else:
		rig._mm_up_w = 0.0
	return _handover(out, false, dt)


## A moving dribbler: chest, head and arms from the basketball takes in the
## motion matching database, on top of the loop blends' hips and legs. The
## take is kept in step with the legs, so the free arm swings against them.
func _upper_from_mm(dt: float, speed: float, out: Dictionary, hand: float) -> void:
	rig._mm_up_w = RigMath.approach(rig._mm_up_w, smoothstep(0.5, 1.2, speed), 4.0, dt)
	if rig._mm_up_w < 0.01:
		rig._mm_up_w = 0.0
		if rig._mm != null:
			rig._mm.f = -1.0
		return
	var db = MotionMatcher.get_db()
	if not db.ok:
		return
	var mm: Dictionary = _query(dt, speed, MotionMatcher.TAG_BALL, hand, fposmod(rig._gphase, 1.0))
	var piv: Vector3 = out["pelvis"]
	var mp: Vector3 = mm["pelvis"]
	for j in ARM_JOINTS:
		out[j] = out[j].lerp(piv + (mm[j] - mp), rig._mm_up_w)


## Runs this player's motion matching on the path the game is taking him:
## his speed closing on the stick's, his facing turning toward where
## update_facing wants it.
func _query(dt: float, speed: float, mask: int, hand: float, sync_phase := -1.0) -> Dictionary:
	var db = MotionMatcher.get_db()
	var p = rig.player
	if rig._mm == null:
		rig._mm = MotionMatcher.Player.new(db, fposmod(p.get_instance_id() * 0.0137, MotionMatcher.SEARCH_EVERY))
	var inv: Basis = p.global_transform.basis.scaled(Vector3.ONE * p.size).inverse()
	var v := Vector3(p.vel.x, 0.0, p.vel.z)
	var vd := Vector3(p.want_vel.x, 0.0, p.want_vel.z)
	var turn := wrapf(p.face_want - p.facing, -PI, PI)
	var pos := []
	var dirs := []
	for t in db.traj_t:
		var e := exp(-TRAJ_LAMBDA * t)
		pos.append(inv * (vd * t + (v - vd) * (1.0 - e) / TRAJ_LAMBDA))
		var a: float = p.facing + turn * (1.0 - exp(-FACE_RATE * t))
		dirs.append((inv * Vector3(sin(a), 0.0, cos(a))).normalized())
	return rig._mm.step(dt, pos, dirs, speed, hand, mask, sync_phase)


## The pose from motion matching (scripts/mocap/motion_matcher.gd), from the
## takes this player may use (off the ball, with it, guarding it). The query
## is the path the game is taking him on: his speed closing on the stick's,
## his facing turning toward where update_facing wants it; with the ball, the
## hand he dribbles with too.
func _matched(dt: float, want: float, speed: float, fresh: bool, mask: int) -> Dictionary:
	var db = MotionMatcher.get_db()
	if not db.ok:
		return {}
	if fresh and rig._mm != null:
		rig._mm.f = -1.0
	var out: Dictionary = _query(dt, speed, mask, 0.0)
	# a defender sits lower and leans in (half as much on the guarding
	# takes, which are already low): sink everything above the knees and let the legs bend
	var sink_to := 0.12 * rig._w_def * (0.5 if mask == MotionMatcher.TAG_DEF else 1.0)
	rig._mm_sink = RigMath.approach(rig._mm_sink, sink_to, 6.0, dt)
	if rig._mm_sink > 0.002:
		var lean := rig._mm_sink * 0.5
		for j in UPPER_JOINTS:
			var u: Vector3 = out[j]
			out[j] = Vector3(u.x, u.y - rig._mm_sink, u.z + lean * maxf(u.y - 0.9, 0.0) / 0.6)
	# the dribble keeps time with the capture's steps
	var gp: float = rig._mm.gait_phase()
	rig._gphase = fposmod(rig._gphase + wrapf(gp - fposmod(rig._gphase, 1.0), -0.5, 0.5), 64.0)
	rig._gait = rig._gphase * TAU
	rig.gait_hz = maxf(rig._mm.gait_hz(), 0.6)
	rig._mo_w = RigMath.approach(rig._mo_w, want, 6.0, dt)
	rig._mo_contact = [1.0 if rig._mm.contact(0) else 0.0, 1.0 if rig._mm.contact(1) else 0.0]
	rig._mo_gait_w = 1.0
	rig._mo_mm = true
	return out


## Switching between motion matching and the loop blends: the pose carries
## on from where it was and the difference decays away on a spring.
func _handover(out: Dictionary, is_mm: bool, dt: float) -> Dictionary:
	if not rig._mo_prev.is_empty() and rig._mo_prev.get("_mm", is_mm) != is_mm:
		for j in MotionLib.JOINTS:
			var off: Vector3 = rig._mo_prev[j] - out[j]
			if rig._mo_off.has(j):
				off += rig._mo_off[j][0]
			rig._mo_off[j] = [off, Vector3.ZERO]
	if not rig._mo_off.is_empty():
		var y := 2.0 * 0.6931 / HANDOVER_HALFLIFE
		var eydt := exp(-y * dt)
		var left := 0.0
		for j in rig._mo_off:
			var x: Vector3 = rig._mo_off[j][0]
			var v: Vector3 = rig._mo_off[j][1]
			var j1 := v + x * y
			x = eydt * (x + j1 * dt)
			v = eydt * (v - j1 * y * dt)
			rig._mo_off[j] = [x, v]
			out[j] += x
			left += x.length()
		if left < 0.002:
			rig._mo_off = {}
	rig._mo_prev = out.duplicate()
	rig._mo_prev["_mm"] = is_mm
	return out


## Where a foot goes when the clips drive the feet: locked to the floor while
## the clip has it down, following the clip's swing (with the offset it left
## the floor at fading out) while it's up.
func mocap_foot(i: int, s: float, mo: Dictionary, xf: Transform3D, to_local: Transform3D,
		hip: Vector3, max_r: float, dt: float) -> Vector3:
	var clip_f: Vector3 = mo["ankle_l" if i == 0 else "ankle_r"]
	var down := rig._mo_contact[i] > 0.5
	if not down:
		rig._mo_wait[i] = false
	if rig._mo_down[i]:
		# never let a planted leg stretch past its reach: step early, and wait
		# for the clip's next step before planting again
		var hip_w := xf * hip
		if hip_w.distance_to(Vector3(rig._foot_lock[i].x, clip_f.y, rig._foot_lock[i].z)) > (StickFigure.THIGH + StickFigure.SHIN) * 0.97:
			down = false
			rig._mo_wait[i] = true
			rig.mo_forced += 1
	elif rig._mo_wait[i]:
		down = false
	if down and not rig._mo_down[i]:
		# touchdown where the foot is now
		var k := clampf(rig._mo_lift_t[i] / 0.22, 0.0, 1.0)
		var now := clip_f + rig._mo_lift[i] * (1.0 - k * k * (3.0 - 2.0 * k))
		rig._foot_lock[i] = xf * now
		rig._foot_swing[i] = -1.0
		rig._mo_down[i] = true
		rig.on_plant(s)
	elif not down and rig._mo_down[i]:
		rig._mo_lift[i] = (to_local * rig._foot_lock[i]) - clip_f
		rig._mo_lift_t[i] = 0.0
		rig._mo_down[i] = false
	if rig._mo_down[i]:
		# the foot stays put over the floor; the heel still rises with the clip
		rig._foot_swing[i] = -1.0
		var lw := rig._foot_lock[i]
		var l := to_local * Vector3(lw.x, 0.0, lw.z)
		return Vector3(l.x, clip_f.y, l.z)
	rig._mo_lift_t[i] += dt
	var k2 := clampf(rig._mo_lift_t[i] / 0.22, 0.0, 1.0)
	rig._foot_swing[i] = k2 * 0.99
	return clip_f + rig._mo_lift[i] * (1.0 - k2 * k2 * (3.0 - 2.0 * k2))
