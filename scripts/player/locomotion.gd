extends RefCounted
## Running with weight: momentum, braking, plants on hard cuts, and which way
## the body faces (a dribbler pulls the ball back before turning round).

const Player = preload("res://scripts/player.gd")

## Momentum: players speed up, brake and turn with some weight, like 2K.
const ACCEL_JOG := 11.0     # standstill up to jog speed
const ACCEL_SPRINT := 3.6   # jog up to full sprint: the burst takes a moment to build
const BRAKE := 11.5         # letting go of the stick
const PLANT_BRAKE := 20.0   # planting a foot to reverse direction
const TURN_SLOW := 16.0     # rad/s heading change when nearly still
const TURN_FAST := 2.6      # rad/s heading change at full sprint

var p: Player


func _init(owner_node: Player) -> void:
	p = owner_node


## Running with weight: speed builds up, the heading turns at a rate that
## drops with speed, hard reversals plant a foot first, and letting go of the
## stick brakes over a couple of steps instead of stopping dead.
func locomote(target: Vector3, dt: float, defending: bool) -> void:
	var flat_v := Vector3(p.vel.x, 0.0, p.vel.z)
	var spd := flat_v.length()
	var want := target.length()
	p.plant_t = maxf(0.0, p.plant_t - dt)
	var brake := BRAKE * (1.25 if defending else 1.0)
	if want < 0.05:
		p.plant_t = 0.0
		p.vel = flat_v.move_toward(Vector3.ZERO, brake * dt)
		return
	var wdir := target / want
	if p.has_ball() and not defending:
		# with the ball, going backwards is a retreat dribble, not a sprint
		var back := -wdir.dot(p.forward_vec())
		if back > 0.3:
			want = minf(want, lerpf(want, 2.6, clampf((back - 0.3) / 0.5, 0.0, 1.0)))
	if spd < 0.4:
		p.vel = flat_v.move_toward(wdir * want, ACCEL_JOG * dt)
		return
	var dir := flat_v / spd
	var ang := dir.signed_angle_to(wdir, Vector3.UP)
	# reversing at speed: plant, brake hard, then push off the other way
	if p.plant_t <= 0.0 and spd > 4.0 and absf(ang) > 2.1:
		p.plant_t = 0.08 + 0.03 * spd
	if p.plant_t > 0.0:
		spd = move_toward(spd, 0.0, PLANT_BRAKE * dt)
		if spd < 1.4:
			p.plant_t = 0.0
			p.vel = wdir * spd
		else:
			p.vel = dir * spd
		return
	# defenders slide, so they change direction quicker than a runner
	var turn := lerpf(TURN_SLOW, TURN_FAST, clampf((spd - 1.0) / 6.0, 0.0, 1.0)) * (1.6 if defending else 1.0)
	dir = dir.rotated(Vector3.UP, clampf(ang, -turn * dt, turn * dt))
	# bending a run costs speed
	var want_spd := want * lerpf(1.0, 0.6, clampf(absf(ang) / (PI * 0.6), 0.0, 1.0))
	var a := brake
	if want_spd > spd:
		a = (ACCEL_JOG if spd < Player.RUN_SPEED * p.speed_k * 0.9 else ACCEL_SPRINT) * p.burst_k * p.stamina.burst_mult()
		if defending:
			a *= 1.2
	spd = move_toward(spd, want_spd, a * dt)
	p.vel = dir * spd


func update_facing(dt: float) -> void:
	var face := Vector3.ZERO
	var flat_vel := Vector3(p.vel.x, 0.0, p.vel.z)
	var holder = p.game.ball.holder
	var to_hoop := p.hoop_dir()
	if p.state == Player.State.SHOOTING:
		face = to_hoop
		if p.shot_type == "HOOK" or p.shot_type == "POST HOOK":
			# shoulder to the rim, ball on the far side
			face = to_hoop.rotated(Vector3.UP, -p.shot_hand * PI * 0.5)
	elif p.move_kind == "STEPBACK" or p.move_kind == "STEP-AWAY" or p.screen_set or p.crossing:
		return      # crossing over, the body slides across still square to the play
	elif p.posting:
		face = -to_hoop          # back to the basket
	elif holder != null and holder.team != p.team:
		# on defence: square up to the ball, unless sprinting back in transition
		face = p.game.ball.position - p.pos
		if flat_vel.length() > 5.6:
			face = flat_vel
	elif flat_vel.length() > 0.4:
		face = flat_vel
	elif p.has_ball():
		face = to_hoop
	face.y = 0.0
	p.face_want = p.facing
	if face.length() > 0.01:
		var want := atan2(face.x, face.z)
		p.face_want = want
		var rate := 5.5 if p.has_ball() else 7.5
		if p.state == Player.State.SHOOTING or p.move_kind == "FACE UP":
			rate = 10.0
		var nf := lerp_angle(p.facing, want, 1.0 - exp(-rate * dt))
		if p.has_ball() and p.state == Player.State.NORMAL and p.move_kind == "" and not p.posting:
			# a dribbler can't spin round on the spot: going back the way he
			# came he first pulls the ball back and backpedals, then turns
			# with it, at the speed his feet and the dribble allow
			var diff := wrapf(want - p.facing, -PI, PI)
			if absf(diff) > 2.0 and flat_vel.length() > 0.4:
				p._pull_t += dt
			elif absf(diff) < 1.3:
				p._pull_t = 0.0
			var max_turn := 5.0
			if p._pull_t > 0.0:
				max_turn = 0.0 if p._pull_t < 0.35 else 3.2
			if p.dribble_free:
				# the ball is away on its bounce: the turn waits for it to be
				# back in the hand (it doesn't turn with the body)
				max_turn = minf(max_turn, 0.6)
			nf = p.facing + clampf(wrapf(nf - p.facing, -PI, PI), -max_turn * dt, max_turn * dt)
		p.facing = nf
