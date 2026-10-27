extends Node3D
## One basketball player: movement, the dribble and dribble moves, every shot
## type, screens and defensive actions. Each tick it reads a PlayerInput; the
## stick figure rig only draws what this script decides.

const StickFigure = preload("res://scripts/stick_figure.gd")
const Court = preload("res://scripts/court.gd")

enum State { NORMAL, SHOOTING, CONTEST, STEAL, PASSING }

const BALL_R := 0.12
const RUN_SPEED := 5.0
const SPRINT_SPEED := 6.9
const ACCEL := 24.0
const GRAVITY := 9.8
const DRIBBLE_TOP := 0.86   # ball centre height where the hand meets it
const GREEN_TIME_K := 1.15  # release lands just after the top of the jump

## Shot types. vy: jump speed, jump_at: seconds of gather before the feet
## leave the floor, hw: base green half-width, contest: how much defender
## hands matter, close: uses the forgiving layup timing table.
const SHOTS := {
	"JUMPER":    {"vy": 3.0, "jump_at": 0.20, "hw": 0.048, "contest": 1.0,  "close": false},
	"STEPBACK":  {"vy": 3.0, "jump_at": 0.16, "hw": 0.044, "contest": 0.9,  "close": false},
	"FADEAWAY":  {"vy": 3.1, "jump_at": 0.20, "hw": 0.040, "contest": 0.7,  "close": false},
	"HOP SHOT":  {"vy": 3.0, "jump_at": 0.32, "hw": 0.046, "contest": 0.9,  "close": false},
	"FLOATER":   {"vy": 2.6, "jump_at": 0.12, "hw": 0.045, "contest": 0.75, "close": false},
	"HOOK":      {"vy": 2.9, "jump_at": 0.18, "hw": 0.055, "contest": 0.75, "close": false},
	"LAYUP":     {"vy": 3.6, "jump_at": 0.22, "hw": 0.075, "contest": 1.0,  "close": true},
	"HOP LAYUP": {"vy": 3.6, "jump_at": 0.32, "hw": 0.070, "contest": 0.9,  "close": true},
	"DUNK":      {"vy": 4.8, "jump_at": 0.18, "hw": 0.100, "contest": 0.6,  "close": true},
}

## Right-stick dribble moves: ankle-breaker strength, duration
const MOVES := {
	"CROSSOVER":       {"ankles": 1.0, "t": 0.0},
	"BETWEEN THE LEGS": {"ankles": 0.8, "t": 0.0},
	"BEHIND THE BACK": {"ankles": 0.9, "t": 0.0},
	"HESITATION":      {"ankles": 0.9, "t": 0.9},
	"SPIN":            {"ankles": 1.2, "t": 0.5},
	"STEPBACK":        {"ankles": 0.6, "t": 0.3},
}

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

var shot_type := "JUMPER"
var shot_fill := 0.0
var shot_released := false
var shot_jumped := false
var meter_time := 0.77
var release_t := 0.0
var shot_hand := 1.0        # +1 right, -1 left: the hand that finishes one-handed shots
var _hop_dir := Vector3.ZERO
var _gather_from := Vector3.ZERO

var dribble_phase := 0.0    # 0..1, one bounce; 0 = ball at the hand
var dribble_side := 1.0     # +1 right hand, -1 left hand
var crossing := false
var cross_style := "CROSSOVER"
var _cross_start := 0.0
var _cross_queued := false

var move_kind := ""         # active timed dribble move (hesi, spin, stepback)
var move_t := 0.0
var move_cd := 0.0
var step_window := 0.0      # a shot inside this window after a stepback is a stepback jumper
var spin_angle := 0.0
var last_move := ""
var last_move_t := 9.0

var screen_t := 0.0         # > 0 while this player is setting a screen
var screen_set := false
var screen_spot := Vector3.ZERO
var roll_t := 0.0           # rolling to the rim after the screen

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


func shot_params() -> Dictionary:
	return SHOTS[shot_type]


func is_one_hand_shot() -> bool:
	return shot_type in ["LAYUP", "HOP LAYUP", "DUNK", "FLOATER", "HOOK"]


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
	move_kind = ""
	spin_angle = 0.0
	if state == State.PASSING or state == State.STEAL:
		_set_state(State.NORMAL)


func stumble(t: float) -> void:
	stumble_t = maxf(stumble_t, t)


func clear_screen() -> void:
	screen_t = 0.0
	screen_set = false
	roll_t = 0.0


func sync_transform() -> void:
	position = pos + Vector3(0.0, jump_y, 0.0)
	rotation = Vector3(0.0, facing + spin_angle, 0.0)


func _set_state(s: int) -> void:
	state = s
	state_t = 0.0


func sim(dt: float, inp) -> void:
	state_t += dt
	steal_cd = maxf(0.0, steal_cd - dt)
	catch_cd = maxf(0.0, catch_cd - dt)
	stumble_t = maxf(0.0, stumble_t - dt)
	move_cd = maxf(0.0, move_cd - dt)
	step_window = maxf(0.0, step_window - dt)
	last_move_t += dt
	if screen_t > 0.0:
		screen_t -= dt
		if screen_t <= 0.0 and screen_set:
			screen_set = false
			roll_t = 2.0
	elif roll_t > 0.0:
		roll_t -= dt
	var with_ball := has_ball()
	var move3 := Vector3(inp.move.x, 0.0, inp.move.y)
	var shoot_edge: bool = inp.shoot and not _prev_shoot
	_prev_shoot = inp.shoot

	match state:
		State.NORMAL:
			if with_ball and shoot_edge:
				_start_shot(inp)
			elif with_ball and inp.pass_pressed:
				if game.do_pass(self, inp.pass_target, move3):
					_set_state(State.PASSING)
			elif not with_ball and inp.steal_pressed and steal_cd <= 0.0 and on_ground():
				_set_state(State.STEAL)
				_steal_done = false
				steal_cd = 0.9
			elif not with_ball and inp.jump_pressed and on_ground():
				_set_state(State.CONTEST)
				vy = 3.6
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

	if has_ball() and state == State.NORMAL:
		_read_dribble_moves(inp, move3)

	# movement
	var speed := SPRINT_SPEED if inp.sprint else RUN_SPEED
	if has_ball():
		speed *= 0.92
	var target := move3 * speed
	var accel := ACCEL
	if screen_set:
		target = Vector3.ZERO
		accel = 40.0
	if state == State.SHOOTING:
		target = _shot_motion()
		accel = 18.0
	elif state == State.STEAL:
		target = forward_vec() * 2.5
	elif move_kind == "HESITATION":
		if move_t < 0.3:
			target *= 0.25
		else:
			target = (move3 if move3.length() > 0.2 else forward_vec()) * SPRINT_SPEED * 1.12
			accel = 40.0
	elif move_kind == "SPIN":
		target = (move3 if move3.length() > 0.2 else forward_vec()) * RUN_SPEED * 0.9
	elif move_kind == "STEPBACK":
		target = -forward_vec() * 4.8
		accel = 60.0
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

	_update_move_timer(dt)
	_update_facing(dt)
	sync_transform()
	_update_ball_local(dt)


func _update_facing(dt: float) -> void:
	var face := Vector3.ZERO
	var flat_vel := Vector3(vel.x, 0.0, vel.z)
	var holder = game.ball.holder
	var to_hoop: Vector3 = game.hoop_of(team) - pos
	to_hoop.y = 0.0
	if state == State.SHOOTING:
		face = to_hoop
		if shot_type == "HOOK":
			# shoulder to the rim, ball on the far side
			face = to_hoop.rotated(Vector3.UP, -shot_hand * PI * 0.5)
	elif move_kind == "STEPBACK":
		return
	elif screen_set:
		return
	elif holder != null and holder.team != team:
		# on defence: square up to the ball, unless sprinting back in transition
		face = game.ball.position - pos
		if flat_vel.length() > 5.6:
			face = flat_vel
	elif flat_vel.length() > 0.4:
		face = flat_vel
	elif has_ball():
		face = to_hoop
	face.y = 0.0
	if face.length() > 0.01:
		var want := atan2(face.x, face.z)
		var rate := 7.0 if has_ball() else 9.0
		if state == State.SHOOTING:
			rate = 12.0
		facing = lerp_angle(facing, want, 1.0 - exp(-rate * dt))


# ---------------------------------------------------------------- dribble moves

## Classifies a right-stick flick relative to the ball handler, 2K pro-stick style.
func classify_flick(flick: Vector3) -> String:
	var lat := flick.dot(right_vec()) * dribble_side     # + toward the ball hand
	var fwd := flick.dot(forward_vec())
	if fwd > 0.7:
		return "SPIN"
	if fwd < -0.38 and absf(lat) > 0.38:
		return "BETWEEN THE LEGS" if lat > 0.0 else "BEHIND THE BACK"
	if fwd < -0.7:
		return "STEPBACK"
	return "HESITATION" if lat > 0.0 else "CROSSOVER"


func _read_dribble_moves(inp, move3: Vector3) -> void:
	if crossing or _cross_queued or move_kind != "":
		return
	var flick := Vector3(inp.stick_flick.x, 0.0, inp.stick_flick.y)
	var kind := ""
	if flick.length() > 0.5 and move_cd <= 0.0:
		kind = classify_flick(flick.normalized())
	elif inp.cross_pressed and move_cd <= 0.0:
		kind = "CROSSOVER"
	elif move3.length() > 0.5 and move3.dot(right_vec()) * dribble_side < -0.45:
		# cutting hard toward the off hand switches hands on its own
		_cross_queued = true
		cross_style = "CROSSOVER"
		return
	if kind == "":
		return
	move_cd = 0.45
	last_move = kind
	last_move_t = 0.0
	match kind:
		"CROSSOVER", "BETWEEN THE LEGS", "BEHIND THE BACK":
			_cross_queued = true
			cross_style = kind
		_:
			move_kind = kind
			move_t = 0.0
			game.on_dribble_move(self, kind, MOVES[kind]["ankles"])


func _update_move_timer(dt: float) -> void:
	if move_kind == "":
		return
	move_t += dt
	var dur: float = MOVES[move_kind]["t"]
	if move_kind == "SPIN":
		var k := clampf(move_t / dur, 0.0, 1.0)
		spin_angle = smoothstep(0.0, 1.0, k) * TAU * -dribble_side
	if move_t >= dur:
		if move_kind == "SPIN":
			spin_angle = 0.0
			dribble_side = -dribble_side
		if move_kind == "STEPBACK":
			step_window = 0.7
		move_kind = ""


# ---------------------------------------------------------------- shooting

## Picks the shot from the situation, like 2K's contextual shot button.
func pick_shot_type(inp) -> String:
	var hoop: Vector3 = game.hoop_of(team)
	var to_hoop := Vector3(hoop.x - pos.x, 0.0, hoop.z - pos.z)
	var d := to_hoop.length()
	var dirh := to_hoop / maxf(d, 0.01)
	var move3 := Vector3(inp.move.x, 0.0, inp.move.y)
	var toward := vel.dot(dirh)
	var spd := Vector2(vel.x, vel.z).length()
	var side_stick := absf(move3.dot(right_vec())) > 0.6 and move3.length() > 0.5
	if step_window > 0.0 or move_kind == "STEPBACK":
		return "STEPBACK"
	if inp.sprint and side_stick and d < 7.5:
		return "HOP LAYUP" if d < 3.2 else "HOP SHOT"
	if d < 2.6 and inp.sprint and toward > 2.5 and spd > 3.5:
		return "DUNK"
	if d < 2.6:
		return "LAYUP"
	if d < 4.8 and toward > 2.0:
		return "FLOATER"
	if d < 4.2 and forward_vec().dot(dirh) < 0.2:
		return "HOOK"
	if move3.length() > 0.5 and move3.dot(dirh) < -0.5:
		return "FADEAWAY"
	return "JUMPER"


func _start_shot(inp) -> void:
	_set_state(State.SHOOTING)
	shot_type = pick_shot_type(inp)
	var sp := shot_params()
	meter_time = (sp["jump_at"] + sp["vy"] / GRAVITY * GREEN_TIME_K) / game.GREEN_CENTER
	shot_fill = 0.0
	shot_released = false
	shot_jumped = false
	shot_hand = dribble_side
	var move3 := Vector3(inp.move.x, 0.0, inp.move.y)
	_hop_dir = right_vec() * signf(move3.dot(right_vec()))
	_gather_from = ball_local
	crossing = false
	_cross_queued = false
	move_kind = ""
	spin_angle = 0.0
	game.on_shot_start(self)


## Horizontal velocity the shot wants: gather steps, hops, drifts and fades.
func _shot_motion() -> Vector3:
	var to_hoop: Vector3 = game.hoop_of(team) - pos
	to_hoop.y = 0.0
	var d := to_hoop.length()
	var dirh := to_hoop / maxf(d, 0.01)
	var before_jump := not shot_jumped
	match shot_type:
		"LAYUP":
			if before_jump and d > 1.4:
				return dirh * 3.4
		"DUNK":
			if d > 1.0:
				return dirh * 4.6
		"FLOATER":
			return dirh * 1.4
		"HOP SHOT", "HOP LAYUP":
			if before_jump:
				return _hop_dir * 4.2 + (dirh * 1.5 if shot_type == "HOP LAYUP" else Vector3.ZERO)
		"FADEAWAY":
			if not before_jump:
				return -dirh * 2.6
	return Vector3.ZERO


func _update_shot(inp) -> void:
	var sp := shot_params()
	shot_fill = clampf(state_t / meter_time, 0.0, 1.0)
	if not shot_jumped and not shot_released and state_t >= sp["jump_at"]:
		shot_jumped = true
		vy = sp["vy"]
		if shot_type == "FADEAWAY":
			var to_hoop: Vector3 = game.hoop_of(team) - pos
			to_hoop.y = 0.0
			vel = -to_hoop.normalized() * 2.6
	if not shot_released and (not inp.shoot or shot_fill >= 1.0):
		shot_released = true
		release_t = state_t
		game.release_shot(self, shot_fill)
	if shot_released and on_ground() and state_t - release_t > 0.25:
		_set_state(State.NORMAL)


## Where the ball sits at the top of each shot, in local space.
func _set_point() -> Vector3:
	var h := shot_hand
	match shot_type:
		"LAYUP", "HOP LAYUP":
			return Vector3(0.18 * h, 2.08, 0.42)
		"DUNK":
			return Vector3(0.1 * h, 2.32, 0.5)
		"FLOATER":
			return Vector3(0.14 * h, 2.02, 0.34)
		"HOOK":
			return Vector3(0.5 * h, 2.2, -0.02)
	return Vector3(0.1, 1.98, 0.18)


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
		# gather into the pocket, then up to the shot's set point
		var k := clampf(state_t / maxf(shot_params()["jump_at"] + 0.06, 0.2), 0.0, 1.0)
		k = k * k * (3.0 - 2.0 * k)
		var pocket := Vector3(0.05, 1.25, 0.32)
		if shot_type == "HOOK":
			pocket = Vector3(0.35 * shot_hand, 1.3, 0.1)
		var a := _gather_from.lerp(pocket, clampf(k * 2.0, 0.0, 1.0))
		ball_local = a.lerp(_set_point(), clampf(k * 2.0 - 1.0, 0.0, 1.0))
		return
	if state == State.PASSING:
		return

	var spd := Vector2(vel.x, vel.z).length()
	var freq := 1.6 + spd * 0.2
	var prev := dribble_phase
	# hesitations, spins and stepbacks palm the ball at the top for a beat
	var hold := move_kind != "" and not (move_kind == "HESITATION" and move_t > 0.3)
	if hold and dribble_phase > 0.85:
		dribble_phase = minf(dribble_phase + freq * dt, 0.999)
	elif hold and dribble_phase < 0.08:
		dribble_phase = minf(dribble_phase + freq * dt * 0.15, 0.08)
	else:
		dribble_phase += freq * dt * (1.25 if crossing else 1.0)
	if dribble_phase >= 1.0:
		dribble_phase -= 1.0
		if crossing:
			crossing = false
			dribble_side = -dribble_side
	# start a queued hand switch only while the ball is on its way down
	if _cross_queued and not crossing and (dribble_phase < 0.3 or dribble_phase < prev):
		_cross_queued = false
		crossing = true
		_cross_start = dribble_phase
		game.on_dribble_move(self, cross_style, MOVES[cross_style]["ankles"])

	var lateral := dribble_side * 0.3
	if move_kind == "SPIN":
		# the ball swaps hands as the body comes round
		var sk := smoothstep(0.3, 0.9, move_t / float(MOVES["SPIN"]["t"]))
		lateral = lerpf(dribble_side, -dribble_side, sk) * 0.3
	var fwd := 0.3 + spd * 0.045
	var y := dribble_height(dribble_phase)
	if crossing:
		var prog := clampf((dribble_phase - _cross_start) / maxf(1.0 - _cross_start, 0.01), 0.0, 1.0)
		lateral = lerpf(dribble_side, -dribble_side, smoothstep(0.1, 0.9, prog)) * 0.3
		var bell := sin(prog * PI)
		match cross_style:
			"BETWEEN THE LEGS":
				fwd = lerpf(fwd, 0.02, bell)       # bounced through the stance
				y = minf(y, lerpf(DRIBBLE_TOP, 0.55, bell))
			"BEHIND THE BACK":
				fwd = lerpf(fwd, -0.3, bell)       # wrapped behind the hips
	var target := Vector3(lateral, y, fwd)

	# blend in from wherever the ball was caught
	if _catch_t < 1.0:
		_catch_t = minf(1.0, _catch_t + dt / 0.2)
		var w := _catch_t * _catch_t * (3.0 - 2.0 * _catch_t)
		ball_local = _catch_local.lerp(target, w)
	else:
		ball_local = target
	# ball spin follows the bounce
	game.ball.spin_visual(right_vec(), 9.0, dt)
