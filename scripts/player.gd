extends Node3D
## One basketball player: movement, dribbling, the jump shot, and defensive
## actions. Each tick it reads a PlayerInput; the stick figure rig only draws
## what this script decides.

const StickFigure = preload("res://scripts/stick_figure.gd")
const Court = preload("res://scripts/court.gd")

enum State { NORMAL, SHOOTING, CONTEST, STEAL, PASSING }

const BALL_R := 0.12
const RUN_SPEED := 5.0
const SPRINT_SPEED := 6.9
const ACCEL := 24.0
const GRAVITY := 9.8
const METER_TIME := 0.8     # seconds from gather to a full meter
const JUMP_AT := 0.2        # seconds into the shot when the feet leave the floor
const DRIBBLE_TOP := 0.86   # ball centre height where the hand meets it

var team := 0
var idx := 0
var number := 0
var role := ""
var game                    # the match; untyped to avoid a preload cycle
var skill_sigma := 0.06     # CPU release timing spread, in meter units
var is_shooter := true      # comfortable shooting threes

var pos := Vector3.ZERO     # ground position
var vel := Vector3.ZERO
var facing := 0.0           # yaw; local +Z is forward
var jump_y := 0.0
var vy := 0.0

var state: int = State.NORMAL
var state_t := 0.0

var shot_fill := 0.0
var shot_released := false
var shot_close := false
var shot_jumped := false
var release_t := 0.0
var _gather_from := Vector3.ZERO

var dribble_phase := 0.0    # 0..1, one bounce; 0 = ball at the hand
var dribble_side := 1.0     # +1 right hand, -1 left hand
var crossing := false
var _cross_start := 0.0
var _cross_queued := false

var ball_local := Vector3(0.3, DRIBBLE_TOP, 0.3)
var _catch_local := Vector3.ZERO
var _catch_t := 1.0

var steal_cd := 0.0
var catch_cd := 0.0
var stumble_t := 0.0
var _steal_done := false
var _prev_shoot := false

var rig


func setup(p_team: int, p_idx: int, p_game, color: Color) -> void:
	team = p_team
	idx = p_idx
	game = p_game
	rig = StickFigure.new()
	rig.player = self
	rig.color = color
	add_child(rig)


func forward_vec() -> Vector3:
	return Vector3(sin(facing), 0.0, cos(facing))


func right_vec() -> Vector3:
	return Vector3(cos(facing), 0.0, -sin(facing))


func has_ball() -> bool:
	return game.ball.holder == self


func on_ground() -> bool:
	return jump_y <= 0.0001 and vy <= 0.0


func held_ball_world() -> Vector3:
	return global_transform * ball_local


## The hand currently controlling the dribble (+1 right, -1 left).
func dribble_hand() -> float:
	if crossing and dribble_phase >= 0.42:
		return -dribble_side
	return dribble_side


func on_catch(world_pos: Vector3) -> void:
	_catch_local = to_local(world_pos)
	_catch_t = 0.0
	dribble_phase = 0.0
	crossing = false
	_cross_queued = false
	if state == State.PASSING or state == State.STEAL:
		_set_state(State.NORMAL)


func stumble(t: float) -> void:
	stumble_t = t


func sync_transform() -> void:
	position = pos + Vector3(0.0, jump_y, 0.0)
	rotation = Vector3(0.0, facing, 0.0)


func _set_state(s: int) -> void:
	state = s
	state_t = 0.0


func sim(dt: float, inp) -> void:
	state_t += dt
	steal_cd = maxf(0.0, steal_cd - dt)
	catch_cd = maxf(0.0, catch_cd - dt)
	stumble_t = maxf(0.0, stumble_t - dt)
	var with_ball := has_ball()
	var move3 := Vector3(inp.move.x, 0.0, inp.move.y)
	var shoot_edge: bool = inp.shoot and not _prev_shoot
	_prev_shoot = inp.shoot

	match state:
		State.NORMAL:
			if with_ball and shoot_edge:
				_start_shot()
			elif with_ball and inp.pass_pressed:
				if game.do_pass(self, inp.pass_target, move3):
					_set_state(State.PASSING)
			elif not with_ball and inp.steal_pressed and steal_cd <= 0.0 and on_ground():
				_set_state(State.STEAL)
				_steal_done = false
				steal_cd = 0.9
			elif not with_ball and inp.jump_pressed and on_ground():
				_set_state(State.CONTEST)
				vy = 3.5
		State.SHOOTING:
			_update_shot(inp)
		State.CONTEST:
			if on_ground() and state_t > 0.2:
				_set_state(State.NORMAL)
		State.STEAL:
			if not _steal_done and state_t >= 0.14:
				_steal_done = true
				game.try_steal(self)
			if state_t >= 0.38:
				_set_state(State.NORMAL)
		State.PASSING:
			if state_t >= 0.28:
				_set_state(State.NORMAL)

	# crossover: on request, or automatically when cutting toward the off hand
	if has_ball() and state == State.NORMAL and not crossing and not _cross_queued:
		var lateral := move3.dot(right_vec())
		if inp.cross_pressed or (move3.length() > 0.5 and lateral * dribble_side < -0.45):
			_cross_queued = true

	# movement
	var speed := SPRINT_SPEED if inp.sprint else RUN_SPEED
	if has_ball():
		speed *= 0.92
	var target := move3 * speed
	var accel := ACCEL
	if state == State.SHOOTING:
		var to_hoop: Vector3 = game.hoop_of(team) - pos
		to_hoop.y = 0.0
		if shot_close and not shot_jumped and to_hoop.length() > 1.6:
			target = to_hoop.normalized() * 3.2
		else:
			target = Vector3.ZERO
			accel = 14.0
	elif state == State.STEAL:
		target = forward_vec() * 2.5
	if stumble_t > 0.0:
		target *= 0.15
	if not on_ground():
		accel = 1.5
	vel = vel.move_toward(target, accel * dt)
	pos += vel * dt
	pos.x = clampf(pos.x, -Court.HALF_L - 0.8, Court.HALF_L + 0.8)
	pos.z = clampf(pos.z, -Court.HALF_W - 0.8, Court.HALF_W + 0.8)

	# jumping
	if jump_y > 0.0 or vy > 0.0:
		vy -= GRAVITY * dt
		jump_y += vy * dt
		if jump_y <= 0.0:
			jump_y = 0.0
			vy = 0.0

	_update_facing(dt)
	sync_transform()
	_update_ball_local(dt)


func _update_facing(dt: float) -> void:
	var face := Vector3.ZERO
	var flat_vel := Vector3(vel.x, 0.0, vel.z)
	var holder = game.ball.holder
	if state == State.SHOOTING:
		face = game.hoop_of(team) - pos
	elif holder != null and holder.team != team:
		# on defence: square up to the ball, unless sprinting back in transition
		face = game.ball.position - pos
		if flat_vel.length() > 5.6:
			face = flat_vel
	elif flat_vel.length() > 0.4:
		face = flat_vel
	elif has_ball():
		face = game.hoop_of(team) - pos
	face.y = 0.0
	if face.length() > 0.01:
		var want := atan2(face.x, face.z)
		var rate := 7.0 if has_ball() else 9.0
		facing = lerp_angle(facing, want, 1.0 - exp(-rate * dt))


# ---------------------------------------------------------------- shooting

func _start_shot() -> void:
	_set_state(State.SHOOTING)
	shot_fill = 0.0
	shot_released = false
	shot_jumped = false
	var hoop: Vector3 = game.hoop_of(team)
	shot_close = Vector2(hoop.x - pos.x, hoop.z - pos.z).length() < 2.6
	_gather_from = ball_local
	crossing = false
	_cross_queued = false
	game.on_shot_start(self)


func _update_shot(inp) -> void:
	shot_fill = clampf(state_t / METER_TIME, 0.0, 1.0)
	if not shot_jumped and not shot_released and state_t >= JUMP_AT:
		shot_jumped = true
		vy = 3.4 if shot_close else 3.0
	if not shot_released and (not inp.shoot or shot_fill >= 1.0):
		shot_released = true
		release_t = state_t
		game.release_shot(self, shot_fill)
	if shot_released and on_ground() and state_t - release_t > 0.25:
		_set_state(State.NORMAL)


# ---------------------------------------------------------------- dribble

static func dribble_height(u: float) -> float:
	# Hand pushes the ball down, it accelerates to the floor, rebounds and
	# decelerates back into the palm. C1-continuous across the loop.
	if u < 0.42:
		var k := u / 0.42
		return lerpf(DRIBBLE_TOP, BALL_R, k * k)
	var k2 := (u - 0.42) / 0.58
	return lerpf(BALL_R, DRIBBLE_TOP, 1.0 - (1.0 - k2) * (1.0 - k2))


func _update_ball_local(dt: float) -> void:
	if not has_ball():
		return
	if state == State.SHOOTING:
		if shot_released:
			return
		# gather into the shot pocket, then up to the set point above the forehead
		var k := clampf(state_t / 0.24, 0.0, 1.0)
		k = k * k * (3.0 - 2.0 * k)
		var pocket := Vector3(0.05, 1.25, 0.32)
		var set_pt := Vector3(0.1, 1.98, 0.18)
		var a := _gather_from.lerp(pocket, clampf(k * 2.0, 0.0, 1.0))
		ball_local = a.lerp(set_pt, clampf(k * 2.0 - 1.0, 0.0, 1.0))
		return
	if state == State.PASSING:
		return

	var spd := Vector2(vel.x, vel.z).length()
	var freq := 1.6 + spd * 0.2
	var prev := dribble_phase
	dribble_phase += freq * dt
	if dribble_phase >= 1.0:
		dribble_phase -= 1.0
		if crossing:
			crossing = false
			dribble_side = -dribble_side
	# start a queued crossover only while the ball is on its way down
	if _cross_queued and not crossing and (dribble_phase < 0.3 or dribble_phase < prev):
		_cross_queued = false
		crossing = true
		_cross_start = dribble_phase
		game.on_crossover(self)

	var lateral := dribble_side * 0.3
	if crossing:
		var prog := clampf((dribble_phase - _cross_start) / maxf(1.0 - _cross_start, 0.01), 0.0, 1.0)
		lateral = lerpf(dribble_side, -dribble_side, smoothstep(0.1, 0.9, prog)) * 0.3
	var fwd := 0.3 + spd * 0.045
	var target := Vector3(lateral, dribble_height(dribble_phase), fwd)

	# blend in from wherever the ball was caught
	if _catch_t < 1.0:
		_catch_t = minf(1.0, _catch_t + dt / 0.2)
		var w := _catch_t * _catch_t * (3.0 - 2.0 * _catch_t)
		ball_local = _catch_local.lerp(target, w)
	else:
		ball_local = target
	# ball spin follows the bounce
	game.ball.spin_visual(right_vec(), 9.0, dt)
