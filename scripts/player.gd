extends Node3D
## One basketball player. Each tick sim() reads a PlayerInput and moves the
## player on; the stick figure rig only draws what the player decides. All the
## player's state lives here, and the work is done by components under
## scripts/player/, each working on this node's state:
##
##   locomotion  running with momentum, braking, plants, which way he faces
##   moves       right-stick dribble moves and post moves
##   dribble     the bounce as real physics, the ball through every move
##   shooting    picking the shot, the gather, the jump, the release, fakes
##   guarding    swipes for the ball, block and contest jumps
##   stamina     sprinting tires you out: slower legs, a shakier release

const StickFigure = preload("res://scripts/stick_figure.gd")
const Court = preload("res://scripts/court.gd")
const Locomotion = preload("res://scripts/player/locomotion.gd")
const Moves = preload("res://scripts/player/moves.gd")
const Shooting = preload("res://scripts/player/shooting.gd")
const Dribble = preload("res://scripts/player/dribble.gd")
const Guarding = preload("res://scripts/player/guarding.gd")
const Stamina = preload("res://scripts/player/stamina.gd")

enum State { NORMAL, SHOOTING, CONTEST, STEAL, PASSING }

const RUN_SPEED := 4.3      # a game jog (NBA tracking: players average ~4 mph over a game, jog ~8-10 mph)
const SPRINT_SPEED := 6.8   # ~15 mph, a fast break
const ACCEL := 24.0         # special moves (shots, steals, screens) that ignore momentum
const GRAVITY := 9.8
const DRIBBLE_TOP := 0.86   # ball centre height where the hand meets it

## Shot types. vy: jump speed, jump_at: seconds of gather before the feet
## leave the floor, hw: base green half-width, contest: how much defender
## hands matter, close: uses the forgiving finishing timing table.
const SHOTS := {
	"JUMPER":       {"vy": 3.0, "jump_at": 0.26, "hw": 0.048, "contest": 1.0,  "close": false},
	"RHYTHM SHOT":  {"vy": 3.0, "jump_at": 0.22, "hw": 0.066, "contest": 1.0,  "close": false},
	"STEPBACK":     {"vy": 3.0, "jump_at": 0.20, "hw": 0.044, "contest": 0.9,  "close": false},
	"FADEAWAY":     {"vy": 3.1, "jump_at": 0.26, "hw": 0.040, "contest": 0.7,  "close": false},
	"HOP SHOT":     {"vy": 3.0, "jump_at": 0.32, "hw": 0.046, "contest": 0.9,  "close": false},
	"SPIN JUMPER":  {"vy": 3.0, "jump_at": 0.40, "hw": 0.042, "contest": 0.8,  "close": false},
	"FLOATER":      {"vy": 2.7, "jump_at": 0.20, "hw": 0.045, "contest": 0.75, "close": false},
	"HOOK":         {"vy": 2.9, "jump_at": 0.24, "hw": 0.055, "contest": 0.75, "close": false},
	"POST HOOK":    {"vy": 2.9, "jump_at": 0.24, "hw": 0.058, "contest": 0.7,  "close": false},
	"POST FADE":    {"vy": 3.1, "jump_at": 0.26, "hw": 0.045, "contest": 0.65, "close": false},
	"POST HOP":     {"vy": 3.0, "jump_at": 0.30, "hw": 0.050, "contest": 0.8,  "close": false},
	"LAYUP":        {"vy": 3.5, "jump_at": 0.44, "hw": 0.075, "contest": 1.0,  "close": true},
	"HOP LAYUP":    {"vy": 3.5, "jump_at": 0.46, "hw": 0.070, "contest": 0.9,  "close": true},
	"POST LAYUP":   {"vy": 3.4, "jump_at": 0.30, "hw": 0.072, "contest": 0.9,  "close": true},
	"DROP STEP":    {"vy": 3.6, "jump_at": 0.36, "hw": 0.075, "contest": 0.7,  "close": true},
	"STEP THROUGH": {"vy": 3.4, "jump_at": 0.30, "hw": 0.080, "contest": 0.5,  "close": true},
	"DUNK":         {"vy": 4.3, "jump_at": 0.34, "hw": 0.075, "contest": 0.6,  "close": true},
	"POST DUNK":    {"vy": 4.1, "jump_at": 0.30, "hw": 0.070, "contest": 0.6,  "close": true},
	"ALLEY-OOP":    {"vy": 0.0, "jump_at": 0.0,  "hw": 0.085, "contest": 0.6,  "close": true},
	"FREE THROW":   {"vy": 0.0, "jump_at": 0.3,  "hw": 0.06,  "contest": 0.0,  "close": false},
}
const ONE_HAND := ["LAYUP", "HOP LAYUP", "POST LAYUP", "DROP STEP", "STEP THROUGH", "DUNK",
	"POST DUNK", "ALLEY-OOP", "FLOATER", "HOOK", "POST HOOK"]

## Right-stick dribble and post moves: ankle-breaker strength, duration
const MOVES := {
	"CROSSOVER":        {"ankles": 1.0, "t": 0.0},
	"BETWEEN THE LEGS": {"ankles": 0.8, "t": 0.0},
	"BEHIND THE BACK":  {"ankles": 0.9, "t": 0.0},
	"HESITATION":       {"ankles": 0.9, "t": 0.85},
	"SPIN":             {"ankles": 1.2, "t": 0.55},
	"STEPBACK":         {"ankles": 0.6, "t": 0.3},
	"POST SPIN":        {"ankles": 1.1, "t": 0.5},
	"STEP-AWAY":        {"ankles": 0.5, "t": 0.35},
	"FACE UP":          {"ankles": 0.3, "t": 0.2},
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
var contest_aim := Vector3.INF   # where a block or contest jump went for the ball
var _contest_t := 0.3

var state: int = State.NORMAL
var state_t := 0.0

var shot_type := "JUMPER"
var shot_fill := 0.0
var shot_released := false
var shot_jumped := false
var hang_t := 0.0                 # hanging on the rim after a dunk
var hang_grip := Vector3.ZERO     # where the dunking hand holds the rim (world)
const DUNKS := ["DUNK", "POST DUNK", "ALLEY-OOP"]
var shot_by_stick := false  # started on the shot stick: letting the stick go releases it
var tap_release := false    # alley-oop finish: tap shoot to release
var meter_time := 0.77
var release_t := 0.0
var shot_hand := 1.0        # +1 right, -1 left: the hand that finishes one-handed shots
var shot_contact := 0.0     # body contact taken during the gather (0..1)
var ai_release_at := 0.72   # where the CPU will let go on the meter
var _hop_dir := Vector3.ZERO
var _gather_from := Vector3.ZERO
var _step_motion := false
var _prev_stick := false

var dribble_phase := 0.0    # 0..1, one bounce; 0 = ball at the hand
var dribble_side := 1.0     # +1 right hand, -1 left hand
var crossing := false
var cross_style := "CROSSOVER"
var _cross_start := 0.0
var _cross_queued := false

var move_kind := ""         # active timed move (hesi, spin, stepback, post moves)
var move_t := 0.0
var move_cd := 0.0
var step_window := 0.0      # a shot inside this window after a stepback is a stepback jumper
var fake_window := 0.0      # after a pump fake, a shot near the rim is an up-and-under
var spin_angle := 0.0
var _spin_wait := -1.0      # spin called: waiting for the ball to come up into the palm (-1 = in hand)
var spin_loose := false     # mid-spin: the ball is bouncing on its own, no hand on it
var _spin_rel := Vector3.INF   # world: where the ball was pushed down to start the spin
var last_move := ""
var last_move_t := 9.0
var _down_tap_t := 9.0      # time since a right-stick tap down (rhythm shot = down, then up)

var posting := false        # backing down in the post (LT)
var protecting := false     # LT away from the post: shield the dribble
var intense := false        # LT on defence
var hands_up := false       # right stick down on defence
var aggressive := false     # RT while posting: power backdown

var screen_t := 0.0         # > 0 while this player is setting a screen
var screen_set := false
var screen_spot := Vector3.ZERO
var roll_t := 0.0           # rolling to the rim after the screen
var lane_t := 0.0           # seconds in the lane on offence (three seconds)
var alley_t := 0.0          # > 0 while running to catch an alley-oop lob
var alley_spot := Vector3.ZERO

var bump_t := 0.0           # body contact reaction
var plant_t := 0.0          # planting to change direction at speed
var land_t := 0.0           # landing recovery after a jump
var _air_peak := 0.0
var _buffer_flick := Vector3.ZERO   # a move pressed during another move plays right after it
var _buffer_t := 0.0
var _sync_left := 0.0       # how far the bounce is off the footsteps
var _pull_t := 0.0          # how long the dribbler has been pulling the ball back to turn round
var contact_cd := 0.0
var bump_dir := Vector3.ZERO
var bump_k := 0.0           # how hard the last hit was
var reckless := false       # (set plays) jumps at the ball without keeping his verticality

var ball_local := Vector3(0.3, DRIBBLE_TOP, 0.3)
var _catch_local := Vector3.ZERO
var _catch_t := 1.0
var dribble_floor_u := 0.42   # phase of the bounce when the ball hits the floor
var dribble_palm_dy := 0.0   # how far above the ball the dribbling palm waits while the ball is free
var dribble_free := false    # the dribble is out of the hand, bouncing in the physics engine
var dribble_top := DRIBBLE_TOP   # this bounce's height at the hand (ball centre, body units)
var dribble_chase := Vector3.ZERO   # the step toward a bounce coming up away from the hand (m/s)
var dribble_reach := 0.0            # how hard the dribbling hand is reaching for the bounce (0-1)
var ball_act := {}          # a shot or pass called with the dribble away: done once the hand has it
var dribble_palm_at := Vector3.ZERO   # while it's away: where the palm waits for it (body units, as the ball centre it would hold)
var _free_kind := ""         # "dribble" or "spin": what decides when the hand takes it back
var _catch_off := Vector3.ZERO   # caught away from the pocket: the hand brings it in (body units)
var _free_vel := Vector3.ZERO    # body velocity when the ball left the hand
var _free_t := 0.0               # seconds the ball has been out of the hand
var want_vel := Vector3.ZERO     # where the stick is taking the body this tick
var face_want := 0.0             # the yaw update_facing is turning toward
const FREE_DV := 1.3             # the most the body's velocity changes while the dribble is away
var _settle_from := Vector2.ZERO   # where a move left the ball (lateral, forward), easing back to the pocket
var _settle_t := 1.0
var _db_key := Vector4.INF
var _db := {}
var _db_last := {}
var _db_off := 0.0
var _db_palm_off := 0.0

var steal_cd := 0.0
## Created in the move and jumpshot creator (scripts/creator/): base move ->
## its dribble move layer, and the jumper (empty: the stock ones).
var custom_moves := {}
var custom_shot := {}
var _custom_params := {}    # shot type -> SHOTS entry with the created jumper's timing
var jumper_target := Vector3.INF   # a created jumper: where the hands take the ball (the ball rides the palm)
## Body types you pick from before the game. size scales the whole body
## (height, legs, reach), arm on top of that, speed and burst the legs.
const BODIES := {
	"larry": {"name": "Lumbering Larry", "size": 1.12, "arm": 1.16, "speed": 0.86, "burst": 0.78,
		"blurb": "Tall, long arms, slow"},
	"malcolm": {"name": "Middling Malcolm", "size": 1.0, "arm": 1.0, "speed": 1.0, "burst": 1.0,
		"blurb": "All-round"},
	"tim": {"name": "Tiny Tim", "size": 0.86, "arm": 0.97, "speed": 1.12, "burst": 1.25,
		"blurb": "Small and fast"},
}

var catch_cd := 0.0
var catch_target := Vector3.INF   # where the hands are going to take the ball (set by the game)
var stumble_t := 0.0
var fall_t := 0.0            # knocked to the floor: sitting there, then getting up
var fall_dir := Vector3.ZERO # which way the hit sent him
var fall_on_land := 0.0      # a hard hit in the air: how long he goes down for when he lands
var ragdoll = null           # the physics engine's ragdoll while knocked down (scripts/physics/)
var ragdoll_req := false     # knocked off his feet: go limp as soon as the shot is away
var ragdoll_push := Vector3.ZERO
var _steal_done := false
var steal_aim := Vector3.ZERO     # where this swipe goes for the ball (world)
var steal_hand := 1.0             # swiping hand: +1 right, -1 left
var steal_hit := false            # the swipe has touched the ball
var _prev_shoot := false

var rig
var body := "malcolm"
var size := 1.0             # body scale against the standard figure
var speed_k := 1.0
var burst_k := 1.0
var energy := 1.0           # stamina, 1 = fresh (scripts/player/stamina.gd)
var held_t := 99.0          # seconds since this player caught the ball
var from_pass := false      # the ball he holds came to him on a pass (catch-and-shoot)
var ball_still := false     # caught and not put on the floor yet: both hands on it, feet set (no travel)
var shot_speed := 0.0       # how fast he was moving when the shot started
var shot_cas := false       # this shot is a catch-and-shoot (off a pass, no dribble move)

# the components
var locomotion: Locomotion
var moves: Moves
var shooting: Shooting
var dribble: Dribble
var guarding: Guarding
var stamina: Stamina


func _init() -> void:
	locomotion = Locomotion.new(self)
	moves = Moves.new(self)
	shooting = Shooting.new(self)
	dribble = Dribble.new(self)
	guarding = Guarding.new(self)
	stamina = Stamina.new(self)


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
	return global_transform * (ball_local * size)


func shot_params() -> Dictionary:
	if _custom_params.has(shot_type):
		return _custom_params[shot_type]
	return SHOTS[shot_type]


## Equips created moves and a jumpshot (AnimStore.equipped's format).
func set_custom(eq: Dictionary) -> void:
	custom_moves = eq.get("moves", {})
	custom_shot = eq.get("shot", {})
	_custom_params = {}
	if custom_shot.is_empty():
		return
	# the jump and gather are the created jumper's, scaled from the stock
	# jumper's so a stepback or a fade keeps its own feel
	for kind in shooting.JUMP_SHOTS:
		var sp: Dictionary = SHOTS[kind].duplicate()
		sp["vy"] = float(sp["vy"]) * float(custom_shot["jump"]) / float(SHOTS["JUMPER"]["vy"])
		sp["jump_at"] = float(sp["jump_at"]) * float(custom_shot["gather"]) / float(SHOTS["JUMPER"]["jump_at"])
		_custom_params[kind] = sp


## The created jumper when this shot uses it, else empty.
func custom_jumper() -> Dictionary:
	return custom_shot if _custom_params.has(shot_type) else {}


## How long a timed move lasts: a created hesitation sets its own.
func move_duration(kind: String) -> float:
	if custom_moves.has(kind) and kind == "HESITATION":
		return float(custom_moves[kind]["dur"])
	return MOVES[kind]["t"]


func is_one_hand_shot() -> bool:
	return shot_type in ONE_HAND


func is_big() -> bool:
	return body == "larry" or (body == "malcolm" and idx >= 3)


## Pick the body type: Lumbering Larry, Middling Malcolm or Tiny Tim.
func set_body(b: String) -> void:
	if not BODIES.has(b):
		b = "malcolm"
	body = b
	var d: Dictionary = BODIES[b]
	size = d["size"]
	speed_k = d["speed"]
	burst_k = d["burst"]
	if rig != null:
		rig.arm_k = d["arm"]
		rig.scale = Vector3.ONE * size


func hoop_dir() -> Vector3:
	var to_hoop: Vector3 = game.hoop_of(team) - pos
	to_hoop.y = 0.0
	return to_hoop.normalized()


func hoop_dist() -> float:
	var h: Vector3 = game.hoop_of(team)
	return Vector2(h.x - pos.x, h.z - pos.z).length()


## The hand currently controlling the dribble (+1 right, -1 left).
func dribble_hand() -> float:
	if crossing and dribble_phase >= dribble_floor_u:
		return -dribble_side
	return dribble_side


func on_catch(world_pos: Vector3) -> void:
	_catch_local = to_local(world_pos) / size
	_catch_t = 0.0
	held_t = 0.0
	ball_still = true
	_settle_t = 1.0
	dribble_phase = 0.0
	crossing = false
	_cross_queued = false
	move_kind = ""
	spin_angle = 0.0
	_spin_wait = -1.0
	posting = false
	if state == State.PASSING or state == State.STEAL:
		set_state(State.NORMAL)
	# catching an alley-oop lob in the air goes straight into the finish
	if alley_t > 0.0 and not on_ground():
		alley_t = 0.0
		shooting.begin_shot("ALLEY-OOP", false)
		shot_jumped = true
		vy = maxf(vy, 1.6)       # a little hang time to throw it down
		tap_release = true
		meter_time = 0.45


func stumble(t: float) -> void:
	stumble_t = maxf(stumble_t, t)


## Body contact strong enough to move the whole body: the hit carries him
## along the push, the upper body whips with it, and a hard enough one in the
## air puts him on the floor when he comes down.
func knock(dir: Vector3, strength: float) -> void:
	var d := Vector3(dir.x, 0.0, dir.z).normalized()
	vel += d * strength * 2.2 / maxf(size, 0.5)
	bump(d, strength)
	bump_t = 0.45
	if not on_ground() and strength > 0.45:
		fall_on_land = 0.9 + strength * 0.6
		fall_dir = d
		ragdoll_req = true
		ragdoll_push = d * strength * 2.2
	elif strength > 0.75:
		fall_t = 0.8 + strength * 0.5
		fall_dir = d
		ragdoll_req = true
		ragdoll_push = d * strength * 2.2


func bump(dir: Vector3, strength: float) -> void:
	bump_t = 0.3
	bump_dir = dir
	bump_k = strength
	if state == State.SHOOTING and not shot_released:
		shot_contact = clampf(shot_contact + strength, 0.0, 1.0)


func clear_screen() -> void:
	screen_t = 0.0
	screen_set = false
	roll_t = 0.0
	alley_t = 0.0


func sync_transform() -> void:
	position = pos + Vector3(0.0, jump_y, 0.0)
	rotation = Vector3(0.0, facing + spin_angle, 0.0)


func set_state(s: int) -> void:
	state = s
	state_t = 0.0


func sim(dt: float, inp) -> void:
	state_t += dt
	steal_cd = maxf(0.0, steal_cd - dt)
	catch_cd = maxf(0.0, catch_cd - dt)
	stumble_t = maxf(0.0, stumble_t - dt)
	fall_t = maxf(0.0, fall_t - dt)
	move_cd = maxf(0.0, move_cd - dt)
	step_window = maxf(0.0, step_window - dt)
	fake_window = maxf(0.0, fake_window - dt)
	bump_t = maxf(0.0, bump_t - dt)
	land_t = maxf(0.0, land_t - dt)
	_buffer_t = maxf(0.0, _buffer_t - dt)
	last_move_t += dt
	_down_tap_t += dt
	held_t += dt
	alley_t = maxf(0.0, alley_t - dt)
	if screen_t > 0.0:
		screen_t -= dt
		if screen_t <= 0.0 and screen_set:
			screen_set = false
			roll_t = 2.0
	elif roll_t > 0.0:
		roll_t -= dt

	var with_ball := has_ball()
	var move3 := Vector3(inp.move.x, 0.0, inp.move.y)
	var stick := Vector3(inp.shot_stick.x, 0.0, inp.shot_stick.y)
	var stick_on: bool = stick.length() > 0.5
	var stick_edge: bool = stick_on and not _prev_stick
	_prev_stick = stick_on
	var shoot_edge: bool = inp.shoot and not _prev_shoot
	_prev_shoot = inp.shoot
	var defending: bool = game.ball.holder != null and game.ball.holder.team != team
	intense = defending and inp.lt
	hands_up = defending and inp.hands_up
	aggressive = posting and inp.sprint

	# LT with the ball: post up near the basket with a defender on you, else protect
	if with_ball and state == State.NORMAL:
		var near_def: float = game.nearest_opponent_dist(self)
		if inp.lt and not posting and hoop_dist() < 6.5 and near_def < 2.2 and move_kind == "":
			posting = true
			last_move = "POST UP"
			last_move_t = 0.0
		elif not inp.lt:
			posting = false
		protecting = inp.lt and not posting
	elif not with_ball:
		posting = false
		protecting = false

	match state:
		State.NORMAL:
			if with_ball and shoot_edge:
				shooting.start_shot_button(inp, move3)
			elif with_ball and stick_edge:
				shooting.start_shot_stick(inp, move3, stick)
			elif with_ball and inp.pass_pressed:
				if game.do_pass(self, inp.pass_target, move3, inp.pass_kind):
					posting = false
					set_state(State.PASSING)
			elif not with_ball and inp.steal_pressed and steal_cd <= 0.0 and on_ground():
				set_state(State.STEAL)
				_steal_done = false
				steal_cd = 0.9
				guarding.aim_steal()
			elif not with_ball and inp.jump_pressed and on_ground():
				guarding.contest_jump()
		State.SHOOTING:
			shooting.update_shot(inp, shoot_edge, stick_on)
		State.CONTEST:
			if on_ground() and state_t > 0.2:
				set_state(State.NORMAL)
		State.STEAL:
			if state_t >= 0.38:
				set_state(State.NORMAL)
		State.PASSING:
			if state_t >= 0.28:
				set_state(State.NORMAL)

	# a caught ball stays in the hands until he puts it on the floor: moving,
	# a dribble move or posting up starts the dribble
	if ball_still and (not has_ball() or move3.length() > 0.2 or inp.stick_flick.length() > 0.5 \
			or inp.cross_pressed or inp.stick_spin or posting or protecting or state == State.SHOOTING):
		ball_still = false
	if has_ball() and state == State.NORMAL:
		if posting:
			moves.read_post_moves(inp, move3)
		else:
			moves.read_dribble_moves(inp, move3)

	# movement
	var speed := (SPRINT_SPEED if inp.sprint else RUN_SPEED) * speed_k * stamina.speed_mult()
	if has_ball():
		speed *= 0.92
	if protecting:
		speed *= 0.8
	if intense:
		speed *= 0.8
	elif hands_up:
		speed *= 0.85
	var target := move3 * speed
	if ball_still and has_ball():
		target = Vector3.ZERO      # holding it: feet stay put (pivoting only)
	var accel := ACCEL
	var free_run := true        # normal running uses momentum; set moves don't
	if posting:
		target = move3 * (2.3 if aggressive else 1.4)
		accel = 10.0
		free_run = false
	if screen_set:
		target = Vector3.ZERO
		accel = 40.0
		free_run = false
	if state == State.SHOOTING:
		target = shooting.shot_motion()
		accel = 18.0
		free_run = false
	elif state == State.STEAL:
		target = forward_vec() * 2.5
		free_run = false
	elif move_kind == "HESITATION":
		if move_t < 0.35:
			target *= 0.25       # freeze: sell it
			accel = 16.0
		else:
			target = (move3 if move3.length() > 0.2 else forward_vec()) * SPRINT_SPEED * 1.12 * speed_k
			accel = 30.0         # then explode
		free_run = false
	elif move_kind == "SPIN":
		# round the planted foot first, then out the new way
		var k := clampf(move_t / float(MOVES["SPIN"]["t"]), 0.0, 1.0)
		target = (move3 if move3.length() > 0.2 else forward_vec()) * RUN_SPEED * 0.9 * speed_k \
			* lerpf(0.3, 1.0, smoothstep(0.4, 0.8, k))
		accel = 14.0
		free_run = false
	elif move_kind == "POST SPIN":
		target = moves.post_spin_dir() * 4.2
		accel = 30.0
		free_run = false
	elif move_kind == "STEPBACK":
		target = -forward_vec() * 4.8
		accel = 45.0
		free_run = false
	elif move_kind == "STEP-AWAY":
		target = -hoop_dir().rotated(Vector3.UP, dribble_side * 0.6) * 4.2
		accel = 45.0
		free_run = false
	elif crossing:
		# the body follows the ball across: a hard step to the new hand's side,
		# biggest on the crossover, a little less through the legs or behind
		var prog := clampf((dribble_phase - _cross_start) / maxf(1.0 - _cross_start, 0.01), 0.0, 1.0)
		var push: float = {"CROSSOVER": 1.7, "BETWEEN THE LEGS": 1.1, "BEHIND THE BACK": 1.3}.get(cross_style, 1.2)
		target += right_vec() * -dribble_side * push * sin(prog * PI)
		accel = 24.0
		free_run = false
	if stumble_t > 0.0:
		target *= 0.15
	if fall_t > 0.0:
		target = Vector3.ZERO     # on the floor
		accel = 9.0
		free_run = false
	if land_t > 0.0:
		target *= 0.35
	want_vel = target
	if not on_ground():
		vel = vel.move_toward(target, 1.5 * dt)
	elif free_run:
		locomotion.locomote(target, dt, defending)
	else:
		plant_t = 0.0
		vel = vel.move_toward(target, accel * dt)
	if dribble_free and has_ball():
		# the ball is on its way to the floor and back: the body can't cut or
		# stop away from it until it's back in the hand
		vel = _free_vel + (vel - _free_vel).limit_length(FREE_DV)
		# and on its way back up he goes to meet it
		vel += dribble_chase
	pos += vel * dt
	pos.x = clampf(pos.x, -Court.HALF_L - 0.8, Court.HALF_L + 0.8)
	pos.z = clampf(pos.z, -Court.HALF_W - 0.8, Court.HALF_W + 0.8)

	# hanging on the rim: held up by the arms until letting go
	if hang_t > 0.0:
		hang_t -= dt
		vel = Vector3.ZERO
		vy = 0.0
	# jumping
	elif jump_y > 0.0 or vy > 0.0:
		vy -= GRAVITY * dt
		jump_y += vy * dt
		_air_peak = maxf(_air_peak, jump_y)
		if jump_y <= 0.0:
			jump_y = 0.0
			vy = 0.0
			if fall_on_land > 0.0:
				fall_t = fall_on_land       # knocked out of the air: down he goes
				fall_on_land = 0.0
			# a big jump takes a beat to recover from
			if _air_peak > 0.25:
				land_t = 0.08 + 0.14 * minf(_air_peak, 1.0)
			_air_peak = 0.0

	stamina.update(dt)
	moves.update_move_timer(dt)
	locomotion.update_facing(dt)
	sync_transform()
	dribble.update_ball_local(dt)


# ---------------------------------------------------------------- forwarded to the components
# (the calls the match, the rig and the tests make into the player)

func steal_reach_point() -> Vector3:
	return guarding.steal_reach_point()


func legs_local() -> Array:
	return dribble.legs_local()


func keep_ball_off_legs(target: Vector3, legs: Array = []) -> Vector3:
	return dribble.keep_ball_off_legs(target, legs)


func predict_ball(t: float) -> Vector3:
	return guarding.predict_ball(t)


func contest_jump() -> void:
	guarding.contest_jump()


func begin_shot(kind: String, by_stick: bool) -> void:
	shooting.begin_shot(kind, by_stick)


## The hand has the bounce back: a shot or pass called while it was away goes now.
func ball_acts_on_catch() -> void:
	var a := ball_act
	ball_act = {}
	if a.is_empty() or game.sim_time - float(a["at"]) > 0.6 or state != State.NORMAL:
		return
	if a["kind"] == "shot":
		shooting.begin_shot(a["shot"], a["stick"])
	elif game.do_pass(self, a["target"], a["dir"], a["pass"]):
		posting = false
		set_state(State.PASSING)


func jump_time() -> float:
	return shooting.jump_time()
