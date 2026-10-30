extends RefCounted
## The dribble as real physics: the bounce solved for the rhythm, the ball in
## the body's frame through crossovers, between the legs, behind the back and
## spins, kept off the dribbler's own legs and away from a close defender.

const Player = preload("res://scripts/player.gd")

const BALL_R := 0.12
const DRIBBLE_E := 0.8       # the ball keeps this share of its speed off the floor

var p: Player


func _init(owner_node: Player) -> void:
	p = owner_node


## The bounce as real physics, in rig units. The palm catches the ball still
## rising, rides it up to the top and pushes it back down; it falls under
## gravity, comes off the floor slower and rises into the palm again. Solved
## for the push that makes one loop take exactly the dribble's period.
func dribble_solve(top: float, period: float, min_hold := 0.0) -> Dictionary:
	var key := Vector4(top, period, p.size, min_hold)
	if key.is_equal_approx(p._db_key):
		return p._db
	var g := 9.81 / p.size
	var r := BALL_R / p.size
	var d := {}
	# a slow bounce rhythm (walking) means the palm carries the ball a moment
	# at the top: the hand still meets it on the way up, never waits for it
	var tau := minf(0.09, period * 0.18)    # catch to top, and top to release
	var hold := min_hold
	while hold < period * 0.5:
		var tf := period - 2.0 * tau - hold    # out of the hand
		var lo := 0.0
		var hi := 40.0
		for it in 40:
			var vr := (lo + hi) * 0.5
			var hr := top - vr * tau * 0.5
			var t1 := (-vr + sqrt(vr * vr + 2.0 * g * maxf(hr - r, 0.0))) / g
			var t2 := tf - t1
			if t2 <= 0.0:
				lo = vr
				continue
			var vu := DRIBBLE_E * (vr + g * t1)
			var vc := vu - g * t2
			var hc := r + vu * t2 - 0.5 * g * t2 * t2
			d = {"g": g, "r": r, "tau": tau, "tf": tf, "h": hold * 0.5, "vr": vr, "hr": hr, "t1": t1, "vu": vu,
				"vc": vc, "hc": hc, "period": period, "top": top}
			if hc > top - vc * tau * 0.5:
				hi = vr
			else:
				lo = vr
		if not d.is_empty() and float(d["vc"]) > 0.3 / p.size:
			break
		hold += period * 0.02
	p._db_key = key
	p._db = d
	return d


## Ball centre height at phase u of a bounce (0 = top, in the palm).
static func dribble_height(u: float, d: Dictionary) -> float:
	var t := fposmod(u, 1.0) * float(d["period"]) - float(d["h"])
	var tau: float = d["tau"]
	var g: float = d["g"]
	var top: float = d["top"]
	if t < 0.0:
		return top
	if t < tau:
		return top - 0.5 * (float(d["vr"]) / tau) * t * t
	var s := t - tau
	if s < float(d["t1"]):
		return float(d["hr"]) - float(d["vr"]) * s - 0.5 * g * s * s
	s -= float(d["t1"])
	if t < tau + float(d["tf"]):
		return float(d["r"]) + float(d["vu"]) * s - 0.5 * g * s * s
	var left := maxf(float(d["period"]) - float(d["h"]) * 2.0 - t, 0.0)
	return top - 0.5 * (maxf(float(d["vc"]), 0.0) / tau) * left * left


## Where the palm is (as the ball centre it would hold) at phase u: on the
## ball while in contact; out of it the hand stops just after the push and
## comes back up to meet the ball, instead of freezing in mid-air.
static func dribble_palm_height(u: float, d: Dictionary) -> float:
	var t := fposmod(u, 1.0) * float(d["period"]) - float(d["h"])
	var tau: float = d["tau"]
	var tf: float = d["tf"]
	if t < tau or t >= tau + tf:
		return dribble_height(u, d)
	var s := t - tau
	var a := tf * 0.18
	var b := tf * 0.4
	var vr: float = d["vr"]
	var vc := maxf(float(d["vc"]), 0.0)
	var low: float = float(d["hr"]) - vr * a / 3.0
	if s < a:
		return _hermite(float(d["hr"]), low, -vr * a, 0.0, s / a)
	if s < tf - b:
		return low
	return _hermite(low, float(d["hc"]), 0.0, vc * b, (s - (tf - b)) / b)


## A created jumper's ball: from the catch down to its dip, up to its set
## point by the take-off, then on to the release point at the green.
func _custom_jumper_ball(cj: Dictionary) -> Vector3:
	var jt: float = p.shooting.jump_time()
	var t: float = p.state_t
	var t_dip := jt * 0.6
	var t_set := jt + 0.06
	var t_rel := jt + float(p.shot_params()["vy"]) / Player.GRAVITY * p.shooting.green_time_k()
	if t < t_dip:
		return p._gather_from.lerp(cj["ball_dip"], smoothstep(0.0, t_dip, t))
	if t < t_set:
		return (cj["ball_dip"] as Vector3).lerp(cj["ball_set"], smoothstep(t_dip, t_set, t))
	return (cj["ball_set"] as Vector3).lerp(cj["ball_release"], smoothstep(t_set, maxf(t_rel, t_set + 0.01), t))


static func _hermite(p0: float, p1: float, m0: float, m1: float, k: float) -> float:
	var k2 := k * k
	var k3 := k2 * k
	return (2.0 * k3 - 3.0 * k2 + 1.0) * p0 + (k3 - 2.0 * k2 + k) * m0 + (-2.0 * k3 + 3.0 * k2) * p1 + (k3 - k2) * m1


func update_ball_local(dt: float) -> void:
	if not p.has_ball():
		return
	if p.state == Player.State.SHOOTING:
		if p.shot_released:
			return
		# gather into the pocket, then up to the shot's set point
		var k := clampf(p.state_t / maxf(p.shooting.jump_time() + 0.06, 0.2), 0.0, 1.0)
		if p.shot_type == "ALLEY-OOP":
			k = 1.0
		k = k * k * (3.0 - 2.0 * k)
		var pocket := Vector3(0.05, 1.25, 0.32)
		if p.shot_type == "HOOK" or p.shot_type == "POST HOOK":
			pocket = Vector3(0.35 * p.shot_hand, 1.3, 0.1)
		var a := p._gather_from.lerp(pocket, clampf(k * 2.0, 0.0, 1.0))
		var target_pt := a.lerp(p.shooting.set_point(), clampf(k * 2.0 - 1.0, 0.0, 1.0))
		var cj := p.custom_jumper()
		if not cj.is_empty():
			target_pt = _custom_jumper_ball(cj)
		if p.rig != null and p.rig.video_ball.is_finite():
			target_pt = target_pt.lerp(p.rig.video_ball, p.rig._js_w)    # the real player's hands
		if p.shot_type in Player.DUNKS and p.jump_y > 0.05:
			# in the air the hand takes the ball to the front of the rim
			var hoop: Vector3 = p.game.hoop_of(p.team)
			var lip: Vector3 = hoop - p.hoop_dir() * 0.1 + Vector3(0.0, 0.16, 0.0)
			var lip_l: Vector3 = p.global_transform.scaled_local(Vector3.ONE * p.size).affine_inverse() * lip
			if lip_l.distance_to(target_pt) < 1.1:
				target_pt = target_pt.lerp(lip_l, clampf(p.jump_y / 0.6, 0.0, 1.0))
		if p.shot_type == "ALLEY-OOP":
			p.ball_local = p.ball_local.lerp(p.shooting.set_point(), 1.0 - exp(-18.0 * dt))
		else:
			p.ball_local = target_pt
		return
	if p.state == Player.State.PASSING:
		return

	if p.game.inbounder == p:
		# throwing it in: no dribble, the ball held in both hands at the chest
		p.ball_local = p.ball_local.lerp(Vector3(0.0, 1.2, 0.32), 1.0 - exp(-14.0 * dt))
		return
	var spd := Vector2(p.vel.x, p.vel.z).length()
	var freq := 1.7 + spd * 0.05    # a control dribble standing: under two bounces a second
	# on the move, one bounce every two steps, landing with the ball-side foot
	if p.rig != null and spd > 1.5 and p.rig._rhythm:
		freq = clampf(p.rig.gait_hz, 1.2, 2.0)
		if not p.crossing and p.move_kind == "":
			# where the bounce should be: on the floor as the ball-side foot lands
			var g: float = fmod(p.rig._gphase, 1.0)
			var want := fposmod(g - (0.5 if p.dribble_side > 0.0 else 0.0) + p.dribble_floor_u, 1.0)
			p._sync_left = wrapf(want - p.dribble_phase, -0.5, 0.5)
		else:
			p._sync_left = 0.0
	# keep it low (knee to hip) with a defender close; a speed dribble in the
	# open is pushed higher and further out in front
	var top := Player.DRIBBLE_TOP
	if p.game.nearest_opponent_dist(p) < 2.5:
		top = 0.74
	if p.posting or p.protecting:
		top = 0.62
		freq = 1.9
	var prev := p.dribble_phase
	# hesitations, spins and stepbacks palm the ball at the top for a beat
	var hold := p.move_kind != "" and not (p.move_kind == "HESITATION" and p.move_t > 0.3)
	if p._spin_wait >= 0.0 and not ball_in_palm():
		# spin called with the ball away: hurry it back up to the hand
		p.dribble_phase += freq * dt * 1.7
	elif hold and p.dribble_phase > 0.85:
		p.dribble_phase = minf(p.dribble_phase + freq * dt, 0.999)
	elif hold and p.dribble_phase < 0.08:
		p.dribble_phase = minf(p.dribble_phase + freq * dt * 0.15, 0.08)
	else:
		# a crossover is one quick dribble
		p.dribble_phase += freq * dt * ((1.25 if p.cross_style == "BEHIND THE BACK" else 1.7) if p.crossing else 1.0)
		# ease the bounce toward the footstep instead of jumping to it
		if not p.crossing and absf(p._sync_left) > 0.001:
			var nudge := p._sync_left * minf(1.0, dt * 4.0)
			p.dribble_phase = maxf(0.0, p.dribble_phase + nudge)
	if prev < p.dribble_floor_u and p.dribble_phase >= p.dribble_floor_u and p.game.sfx != null:
		p.game.sfx.bounce(0.35)
	if p.dribble_phase >= 1.0:
		p.dribble_phase -= 1.0
		if p.crossing:
			p.crossing = false
			p.dribble_side = -p.dribble_side
			p._settle_from = Vector2(p.ball_local.x, p.ball_local.z)
			p._settle_t = 0.0
	# start a queued hand switch only while the ball is on its way down
	if p._cross_queued and not p.crossing and p.dribble_phase > 0.9:
		p.dribble_phase = 0.0       # ball is back in the palm: push it across now
	if p._cross_queued and not p.crossing and (p.dribble_phase < 0.3 or p.dribble_phase < prev):
		p._cross_queued = false
		p.crossing = true
		p._cross_start = p.dribble_phase
		p.game.on_dribble_move(p, p.cross_style, Player.MOVES[p.cross_style]["ankles"])

	var lateral := p.dribble_side * 0.3
	var fwd := 0.3 + spd * 0.06
	# backpedalling: the ball is pulled back to the hip, away from the man in front
	var back_v := clampf(-p.vel.dot(p.forward_vec()) / 2.0, 0.0, 1.0)
	fwd = lerpf(fwd, 0.06, back_v)
	lateral = lerpf(lateral, p.dribble_side * 0.4, back_v)
	if p.posting:
		# back to the defender: ball out front, on the hand away from him
		fwd = 0.38
		lateral = p.dribble_side * 0.34
	elif p.protecting:
		fwd = 0.12
		lateral = p.dribble_side * 0.4
	# behind the back the palm wraps the ball round the hips before the push:
	# a longer beat in the hand, and not the crossover's quick snap
	var btb := p.crossing and p.cross_style == "BEHIND THE BACK"
	var db := dribble_solve(top, 1.0 / (freq * (1.25 if btb else (1.7 if p.crossing else 1.0))), 0.18 if btb else 0.0)
	p.dribble_floor_u = (float(db["h"]) + float(db["tau"]) + float(db["t1"])) / float(db["period"])
	# the rhythm changing (speed, a move, a defender close) reshapes the
	# bounce: carry the difference and bleed it off, so the ball never jumps
	if not p._db_last.is_empty() and p._db_last != db:
		p._db_off += dribble_height(p.dribble_phase, p._db_last) - dribble_height(p.dribble_phase, db)
		p._db_palm_off += dribble_palm_height(p.dribble_phase, p._db_last) - dribble_palm_height(p.dribble_phase, db)
	p._db_last = db
	p._db_off *= exp(-10.0 * dt)
	p._db_palm_off *= exp(-10.0 * dt)
	var y := maxf(dribble_height(p.dribble_phase, db) + p._db_off, BALL_R / p.size)
	var palm_y := dribble_palm_height(p.dribble_phase, db) + p._db_palm_off
	if p.crossing:
		var prog := clampf((p.dribble_phase - p._cross_start) / maxf(1.0 - p._cross_start, 0.01), 0.0, 1.0)
		lateral = lerpf(p.dribble_side, -p.dribble_side, smoothstep(0.1, 0.9, prog)) * 0.3
		match p.cross_style:
			"CROSSOVER", "BETWEEN THE LEGS":
				# one bounce from hand to hand: straight down to the floor and up
				# again, through a spot clear of the legs (well out in front of
				# the knees, or in the gap between the feet)
				var lg := legs_local()
				var m := Vector2(0.0, maxf(0.46, maxf(lg[1].z, lg[5].z) + 0.3))
				var back_z := 0.3
				if p.cross_style == "BETWEEN THE LEGS":
					m = Vector2((lg[2].x + lg[6].x) * 0.5, (lg[2].z + lg[6].z) * 0.5)
					back_z = m.y - 0.12
				var a := Vector2(p.dribble_side * 0.3, fwd)
				var b := Vector2(-p.dribble_side * 0.32, back_z)
				# the path bends where the ball meets the floor
				var fp := clampf((p.dribble_floor_u - p._cross_start) / maxf(1.0 - p._cross_start, 0.01), 0.05, 0.95)
				var q := a.lerp(m, prog / fp) if prog < fp else m.lerp(b, (prog - fp) / (1.0 - fp))
				if p.cross_style == "BETWEEN THE LEGS" and prog >= fp:
					# off the floor it's out the back first, behind the hips, so
					# it never rises up between the thighs
					var u := (prog - fp) / (1.0 - fp)
					var hz := minf(lg[0].z, lg[4].z) - 0.14
					q.y = lerpf(m.y, minf(back_z, hz), 1.0 - pow(1.0 - minf(u * 1.6, 1.0), 3.0))
				lateral = q.x
				fwd = q.y
			"BEHIND THE BACK":
				# in the palm it's wrapped round behind the hips; let go there,
				# it flies straight to the floor behind the far hip and comes up
				# in front into the other hand
				var lg := legs_local()
				var ur := (float(db["h"]) + float(db["tau"])) / float(db["period"])
				var rp := clampf((ur - p._cross_start) / maxf(1.0 - p._cross_start, 0.01), 0.05, 0.9)
				var fp := clampf((p.dribble_floor_u - p._cross_start) / maxf(1.0 - p._cross_start, 0.01), rp + 0.02, 0.95)
				var a := Vector2(p.dribble_side * 0.3, fwd)
				var hz := minf(lg[0].z, lg[4].z) - 0.2
				var r := Vector2(p.dribble_side * 0.12, hz)
				var m := Vector2(-p.dribble_side * 0.2, hz + 0.08)
				var b := Vector2(-p.dribble_side * 0.32, 0.3)
				var q: Vector2
				if prog < rp:
					# round the hip on an arc, not through it
					var k := smoothstep(0.0, 1.0, prog / rp)
					var ang := k * PI * 0.5
					var c := Vector2(r.x, a.y)
					q = Vector2(c.x + (a.x - c.x) * cos(ang), c.y + (r.y - c.y) * sin(ang))
				elif prog < fp:
					q = r.lerp(m, (prog - rp) / (fp - rp))
				else:
					q = m.lerp(b, (prog - fp) / (1.0 - fp))
				lateral = q.x
				fwd = q.y
	if p._settle_t < 1.0:
		# out of a move the ball comes back to the usual pocket over a bounce,
		# not in one frame
		p._settle_t = minf(1.0, p._settle_t + dt / 0.3)
		var sw := p._settle_t * p._settle_t * (3.0 - 2.0 * p._settle_t)
		lateral = lerpf(p._settle_from.x, lateral, sw)
		fwd = lerpf(p._settle_from.y, fwd, sw)
	var target := Vector3(lateral, y, fwd)
	p.spin_loose = false
	if (p.move_kind == "SPIN" or p.move_kind == "POST SPIN") and p._spin_wait < 0.0:
		target = _spin_ball(target, top)
	else:
		p._spin_rel = Vector3.INF
	target = _keep_ball_clear(target)
	target = keep_ball_off_legs(target)

	# blend in from wherever the ball was caught
	if p._catch_t < 1.0:
		p._catch_t = minf(1.0, p._catch_t + dt / 0.2)
		var w := p._catch_t * p._catch_t * (3.0 - 2.0 * p._catch_t)
		p.ball_local = p._catch_local.lerp(target, w)
		p.dribble_palm_dy = 0.0
	else:
		p.ball_local = target
		p.dribble_palm_dy = palm_y - y
	# ball spin follows the bounce
	p.game.ball.spin_visual(p.right_vec(), 9.0, dt)


## A spin, as it's really done: the hand pounds the ball down beside him as
## he plants and turns, it bounces once on its own (no hand on it, so it
## doesn't turn with him), and the same hand picks it up as he comes round
## facing up the floor again. Worked out in the world, where the ball
## really is, then put back in the body's frame.
func _spin_ball(pocket: Vector3, top: float) -> Vector3:
	const K_REL := 0.12      # push: just as the turn gets going
	const K_CATCH := 0.92    # back in the hand just before the turn ends
	var dur: float = Player.MOVES[p.move_kind]["t"]
	var k := clampf(p.move_t / dur, 0.0, 1.0)
	var xf := Transform3D(Basis(Vector3.UP, p.facing + p.spin_angle), p.pos + Vector3(0.0, p.jump_y, 0.0))
	if k < K_REL or p._spin_rel == Vector3.INF and k < K_CATCH:
		p._spin_rel = xf * (pocket * p.size)
		return pocket
	# where the hand will be when the turn ends: same hand, same pocket,
	# facing up the floor again, carried on by the run
	var end_xf := Transform3D(Basis(Vector3.UP, p.facing), p.pos + p.vel * maxf(dur * K_CATCH - p.move_t, 0.0) + Vector3(0.0, p.jump_y, 0.0))
	var catch_w: Vector3 = end_xf * (Vector3(pocket.x, top, pocket.z) * p.size)
	if k >= K_CATCH:
		return Vector3(pocket.x, top, pocket.z)
	var t := p.move_t - dur * K_REL
	var T := dur * (K_CATCH - K_REL)
	var w := p._spin_rel.lerp(catch_w, t / T)
	w.y = _bounce_y(p._spin_rel.y, catch_w.y, T, t)
	p.spin_loose = k < 0.84      # the hand comes back to meet it
	return xf.affine_inverse() * w / p.size


## Height of a ball pushed down from h0 that bounces once and rises to h1 at
## time T, at time t (metres, seconds): gravity, floor, rebound DRIBBLE_E.
static func _bounce_y(h0: float, h1: float, T: float, t: float) -> float:
	const G := 9.81
	var r := BALL_R
	var lo := 0.0
	var hi := 20.0
	var v0 := 0.0
	var tf := 0.0
	var vu := 0.0
	for _i in 40:
		v0 = (lo + hi) * 0.5
		var vi := sqrt(v0 * v0 + 2.0 * G * maxf(h0 - r, 0.0))
		tf = (vi - v0) / G
		vu = vi * DRIBBLE_E
		# rising from the floor to h1
		var disc := vu * vu - 2.0 * G * maxf(h1 - r, 0.0)
		var tr := (vu - sqrt(maxf(disc, 0.0))) / G if disc >= 0.0 else 9.0
		if tf + tr > T:
			lo = v0
		else:
			hi = v0
	if t < tf:
		return h0 - v0 * t - 0.5 * G * t * t
	var u := t - tf
	return r + vu * u - 0.5 * G * u * u


## The ball is up in the hand (the top of the bounce), not on its way down or up.
func ball_in_palm() -> bool:
	return p.dribble_phase > 0.9 or p.dribble_phase < 0.06


## A dribbler keeps the ball out of a close defender's body: the bounce is
## pulled in and round to the side away from them, as far as the arm allows.
## Drive straight into someone and there's nowhere left to put it.
func _keep_ball_clear(target: Vector3) -> Vector3:
	const REACH := 0.62          # furthest the dribble can be from the hips
	var inv := p.global_transform.scaled_local(Vector3.ONE * p.size).affine_inverse()
	var t := target
	for d in p.game.teams[1 - p.team]:
		var dl: Vector3 = inv * d.global_position
		if Vector2(dl.x, dl.z).length() > 1.6:
			continue
		# clear of their feet too: a wide stance takes up more floor
		var spread := 0.0
		for a in d.rig.ankle_world:
			spread = maxf(spread, Vector2(a.x - d.pos.x, a.z - d.pos.z).length())
		var clear := clampf(spread + 0.2, 0.45, 0.68)
		var off := Vector2(t.x - dl.x, t.z - dl.z)
		if off.length() >= clear:
			continue
		var away := off.normalized() if off.length() > 0.01 else Vector2(p.dribble_side, 0.0)
		var want := Vector2(dl.x, dl.z) + away * clear
		if want.length() > REACH:
			want = want.normalized() * REACH
		t.x = want.x
		t.z = want.y
	return t


## The legs in body space: hip, knee, ankle, toe, left then right.
func legs_local() -> Array:
	var out := []
	if p.rig == null or p.rig.leg_world.size() < 8:
		for i in 8:
			out.append(Vector3(0.12 * (-1.0 if i < 4 else 1.0), 0.0, 0.0))
		return out
	var inv := p.global_transform.scaled_local(Vector3.ONE * p.size).affine_inverse()
	for w in p.rig.leg_world:
		out.append(inv * w)
	return out


## The dribble never goes through the dribbler's own legs: where the ball
## would touch a thigh, shin or foot it's moved out sideways, clear of it.
func keep_ball_off_legs(target: Vector3, legs: Array = []) -> Vector3:
	if legs.is_empty():
		if p.rig == null or p.rig.leg_world.size() < 8:
			return target
		legs = legs_local()
	var r := 0.12 / p.size + 0.055      # ball radius plus a leg's, in body units
	var t := target
	for pass_i in 3:
		for leg in 2:
			for k in 3:
				var a: Vector3 = legs[leg * 4 + k]
				var b: Vector3 = legs[leg * 4 + k + 1]
				var c := Geometry3D.get_closest_point_to_segment(t, a, b)
				if t.distance_to(c) >= r:
					continue
				var d := t - c
				d.y = 0.0
				var l := d.length()
				if l >= r:
					continue
				var dir := d / l if l > 0.001 else Vector3(p.dribble_side, 0.0, 0.0)
				t += dir * (r - l)
	return t
