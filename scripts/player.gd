extends Node3D
## One basketball player: movement, the dribble and dribble moves, the post
## game, every shot type, screens and defensive actions. Each tick it reads a
## PlayerInput; the stick figure rig only draws what this script decides.

const StickFigure = preload("res://scripts/stick_figure.gd")
const Court = preload("res://scripts/court.gd")

enum State { NORMAL, SHOOTING, CONTEST, STEAL, PASSING }

const BALL_R := 0.12
const RUN_SPEED := 4.3      # a game jog (NBA tracking: players average ~4 mph over a game, jog ~8-10 mph)
const SPRINT_SPEED := 6.8   # ~15 mph, a fast break
const ACCEL := 24.0         # special moves (shots, steals, screens) that ignore momentum
## Momentum: players speed up, brake and turn with some weight, like 2K.
const ACCEL_JOG := 11.0     # standstill up to jog speed
const ACCEL_SPRINT := 3.6   # jog up to full sprint: the burst takes a moment to build
const BRAKE := 11.5         # letting go of the stick
const PLANT_BRAKE := 20.0   # planting a foot to reverse direction
const TURN_SLOW := 16.0     # rad/s heading change when nearly still
const TURN_FAST := 2.6      # rad/s heading change at full sprint
const MAX_TURN := 9.0       # rad/s: fastest the body itself turns round (180 degrees in 0.35 s)
const GRAVITY := 9.8
const HANG_TIME := 0.55
const DRIBBLE_TOP := 0.86   # ball centre height where the hand meets it
const GREEN_TIME_K := 1.15  # release lands just after the top of the jump
const FAKE_TIME := 0.15     # let go of the shot before this and it's a pump fake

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
const NO_FAKE := ["DUNK", "POST DUNK", "ALLEY-OOP", "HOP SHOT", "HOP LAYUP", "POST HOP", "SPIN JUMPER", "DROP STEP"]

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
var _sprint_face := false   # a defender sprinting back faces the way he runs, not the ball
var _prev_facing := 0.0     # facing last tick, for the turn rate
var contact_cd := 0.0
var bump_dir := Vector3.ZERO
var bump_k := 0.0           # how hard the last hit was
var reckless := false       # (set plays) jumps at the ball without keeping his verticality

var ball_local := Vector3(0.3, DRIBBLE_TOP, 0.3)
var chest_hold := false       # the ball is held to the chest in both hands (in the air, a throw-in)
var _catch_local := Vector3.ZERO
var _catch_t := 1.0
var dribble_floor_u := 0.42   # phase of the bounce when the ball hits the floor
var dribble_palm_dy := 0.0   # how far above the ball the dribbling palm waits while the ball is free
var _settle_from := Vector2.ZERO   # where a move left the ball (lateral, forward), easing back to the pocket
var _settle_t := 1.0
var _db_key := Vector4.INF
var _db := {}
var _db_last := {}
var _db_off := 0.0
var _db_palm_off := 0.0
var _fly := false                   # the dribble is out of the hand, on its own in the world
var _fly_pos := Vector3.ZERO        # world
var _fly_vel := Vector3.ZERO
var _fly_floor := false             # it has hit the floor on this bounce
var _cross_from := Vector2.ZERO     # (lateral, forward) where the ball was when a hand switch began

var steal_cd := 0.0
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
const STEAL_AIM_ERR := 0.13       # metres: how far off a swipe's aim typically is
var catch_cd := 0.0
var catch_target := Vector3.INF   # where the hands are going to take the ball (set by the game)
var stumble_t := 0.0
var fall_t := 0.0            # knocked to the floor: sitting there, then getting up
var fall_dir := Vector3.ZERO # which way the hit sent him
var _fall_on_land := 0.0     # a hard hit in the air: how long he goes down for when he lands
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


## A swipe goes where the ball will be when the hand gets there, judged by
## eye: a few centimetres off, less with intense defence. Whether it touches
## the ball is up to the hand's actual path (game._hand_contacts).
func _aim_steal() -> void:
	var b = game.ball
	var err := Vector3(randfn(0.0, 1.0), randfn(0.0, 0.7), randfn(0.0, 1.0)) * (STEAL_AIM_ERR * (0.8 if intense else 1.0))
	steal_aim = b.position + b.vel * 0.12 + err
	steal_aim.y = clampf(steal_aim.y, 0.25, 1.6)
	var rel := steal_aim - pos
	steal_hand = 1.0 if rel.dot(right_vec()) >= 0.0 else -1.0
	steal_hit = false


## The swiping hand's path (world): from up and outside, down and across
## through the aim point, so a swipe sweeps through the space the ball is in.
func steal_reach_point() -> Vector3:
	var u := clampf((state_t - 0.02) / 0.24, 0.0, 1.0)
	var e := u * u * (3.0 - 2.0 * u)
	var side := right_vec() * steal_hand
	var a := steal_aim + Vector3.UP * 0.3 + side * 0.22 - forward_vec() * 0.12
	var b := steal_aim - Vector3.UP * 0.14 - side * 0.2 + forward_vec() * 0.12
	return a.lerp(b, e)


## A dribbler keeps the ball out of a close defender's body: the bounce is
## pulled in and round to the side away from them, as far as the arm allows.
## Drive straight into someone and there's nowhere left to put it.
func _keep_ball_clear(target: Vector3) -> Vector3:
	const REACH := 0.62          # furthest the dribble can be from the hips
	var inv := global_transform.scaled_local(Vector3.ONE * size).affine_inverse()
	var t := target
	for d in game.teams[1 - team]:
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
		var away := off.normalized() if off.length() > 0.01 else Vector2(dribble_side, 0.0)
		var want := Vector2(dl.x, dl.z) + away * clear
		if want.length() > REACH:
			want = want.normalized() * REACH
		t.x = want.x
		t.z = want.y
	return t


## The legs in body space: hip, knee, ankle, toe, left then right.
func _legs_local() -> Array:
	var out := []
	if rig == null or rig.leg_world.size() < 8:
		for i in 8:
			out.append(Vector3(0.12 * (-1.0 if i < 4 else 1.0), 0.0, 0.0))
		return out
	var inv := global_transform.scaled_local(Vector3.ONE * size).affine_inverse()
	for w in rig.leg_world:
		out.append(inv * w)
	return out


## The dribble never goes through the dribbler's own legs: where the ball
## would touch a thigh, shin or foot it's moved out sideways, clear of it.
func _keep_ball_off_legs(target: Vector3, legs: Array = []) -> Vector3:
	if legs.is_empty():
		if rig == null or rig.leg_world.size() < 8:
			return target
		legs = _legs_local()
	var r := 0.12 / size + 0.055      # ball radius plus a leg's, in body units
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
				var dir := d / l if l > 0.001 else Vector3(dribble_side, 0.0, 0.0)
				t += dir * (r - l)
	return t


func has_ball() -> bool:
	return game.ball.holder == self


func on_ground() -> bool:
	return jump_y <= 0.0001 and vy <= 0.0


## Where the ball will be in t seconds: on its flight if it's loose or shot,
## carried up with a shooter still in the air, or moved with whoever has it.
func predict_ball(t: float) -> Vector3:
	var b = game.ball
	var h = b.holder
	if h == null:
		return b.position + b.vel * t + Vector3(0.0, -0.5 * GRAVITY * t * t, 0.0)
	var up := 0.0
	if h.state == State.SHOOTING and (h.vy > 0.0 or h.jump_y > 0.0):
		up = maxf(h.vy * t - 0.5 * GRAVITY * t * t, -h.jump_y)
	return b.position + Vector3(h.vel.x * t, up, h.vel.z * t)


## Leave the floor to block or contest: a real defender jumps at the ball,
## not straight up. Pick the moment in the jump when the hand can get closest
## to where the ball will be, and carry the body toward that spot.
func contest_jump() -> void:
	_set_state(State.CONTEST)
	vy = 3.6
	var top := 2.3 * size * lerpf(1.0, rig.arm_k if rig else 1.0, 0.4)
	var best := INF
	contest_aim = Vector3.INF
	for k in range(3, 13):
		var t := k * 0.05
		var bp := predict_ball(t)
		var hand_y := top + vy * t - 0.5 * GRAVITY * t * t
		var flat := Vector2(bp.x - pos.x, bp.z - pos.z)
		# the hand can be about an arm's length out to the side of the body
		var miss := Vector2(maxf(flat.length() - 0.55 * size, 0.0), maxf(bp.y - hand_y, 0.0)).length()
		if miss < best:
			best = miss
			contest_aim = bp
			_contest_t = t
	if contest_aim == Vector3.INF:
		return
	var to := Vector3(contest_aim.x - pos.x, 0.0, contest_aim.z - pos.z)
	var need := maxf(to.length() - 0.45 * size, 0.0)
	var drift := to.normalized() * minf(need / _contest_t, 1.8) if to.length() > 0.01 else Vector3.ZERO
	# take-off keeps some of the run and adds the push toward the ball
	vel = Vector3(vel.x, 0.0, vel.z) * 0.5 + drift
	# a CPU defender goes up straight at a shooter close by instead of flying
	# into his body (the user has to keep his own verticality)
	var h = game.ball.holder
	if (game.user_player != self or game.autoplay) and not reckless and h != null and h.team != team:
		var at := Vector3(h.pos.x - pos.x, 0.0, h.pos.z - pos.z)
		var d := at.length()
		if d > 0.01:
			var dir := at / d
			var air := 2.0 * vy / GRAVITY
			var room := maxf(d - 0.34 * (size + h.size) - 0.05, 0.0)
			var into := vel.dot(dir)
			var cap := room / air
			if into > cap:
				vel -= dir * (into - cap)


func held_ball_world() -> Vector3:
	return global_transform * (ball_local * size)


func shot_params() -> Dictionary:
	return SHOTS[shot_type]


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


## Where the hands can take the ball from, in body units: within an arm of
## the shoulders and not behind the hips. A ball scooped from the floor or
## trapped at the side starts the blend from a spot a hand can be at, so it
## never hangs out of reach behind the legs while it comes to the pocket.
const CATCH_CENTRE := Vector3(0.0, 1.32, 0.06)
const CATCH_REACH := 0.72


func on_catch(world_pos: Vector3) -> void:
	var c := to_local(world_pos) / size
	var off := c - CATCH_CENTRE
	if off.length() > CATCH_REACH:
		c = CATCH_CENTRE + off.normalized() * CATCH_REACH
	c.z = maxf(c.z, -0.08)
	c.y = maxf(c.y, BALL_R / size)
	_catch_local = c
	ball_local = c          # drawn in the hands from this frame, not where it last was
	_catch_t = 0.0
	chest_hold = false
	_fly = false
	_settle_t = 1.0
	dribble_phase = 0.0
	crossing = false
	_cross_queued = false
	move_kind = ""
	spin_angle = 0.0
	_spin_wait = -1.0
	posting = false
	if state == State.PASSING or state == State.STEAL:
		_set_state(State.NORMAL)
	# catching an alley-oop lob in the air goes straight into the finish
	if alley_t > 0.0 and not on_ground():
		alley_t = 0.0
		_begin_shot("ALLEY-OOP", false)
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
		_fall_on_land = 0.9 + strength * 0.6
		fall_dir = d
	elif strength > 0.75:
		fall_t = 0.8 + strength * 0.5
		fall_dir = d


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


func _set_state(s: int) -> void:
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
				_start_shot_button(inp, move3)
			elif with_ball and stick_edge:
				_start_shot_stick(inp, move3, stick)
			elif with_ball and inp.pass_pressed:
				if game.do_pass(self, inp.pass_target, move3, inp.pass_kind):
					posting = false
					_set_state(State.PASSING)
			elif not with_ball and inp.steal_pressed and steal_cd <= 0.0 and on_ground():
				_set_state(State.STEAL)
				_steal_done = false
				steal_cd = 0.9
				_aim_steal()
			elif not with_ball and inp.jump_pressed and on_ground():
				contest_jump()
		State.SHOOTING:
			_update_shot(inp, shoot_edge, stick_on)
		State.CONTEST:
			if on_ground() and state_t > 0.2:
				_set_state(State.NORMAL)
		State.STEAL:
			if state_t >= 0.38:
				_set_state(State.NORMAL)
		State.PASSING:
			if state_t >= 0.28:
				_set_state(State.NORMAL)

	if has_ball() and state == State.NORMAL:
		if posting:
			_read_post_moves(inp, move3)
		else:
			_read_dribble_moves(inp, move3)

	# movement
	var speed := (SPRINT_SPEED if inp.sprint else RUN_SPEED) * speed_k
	if has_ball():
		speed *= 0.92
	if protecting:
		speed *= 0.8
	if intense:
		speed *= 0.8
	elif hands_up:
		speed *= 0.85
	var target := move3 * speed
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
		target = _shot_motion()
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
		target = (move3 if move3.length() > 0.2 else forward_vec()) * RUN_SPEED * 0.9 * speed_k
		accel = 14.0
		free_run = false
	elif move_kind == "POST SPIN":
		target = _post_spin_dir() * 4.2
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
	if not on_ground():
		vel = vel.move_toward(target, 1.5 * dt)
	elif free_run:
		_locomote(target, dt, defending)
	else:
		plant_t = 0.0
		vel = vel.move_toward(target, accel * dt)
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
			if _fall_on_land > 0.0:
				fall_t = _fall_on_land       # knocked out of the air: down he goes
				_fall_on_land = 0.0
			# a big jump takes a beat to recover from
			if _air_peak > 0.25:
				land_t = 0.08 + 0.14 * minf(_air_peak, 1.0)
			_air_peak = 0.0

	_update_move_timer(dt)
	_prev_facing = facing
	_update_facing(dt)
	sync_transform()
	_update_ball_local(dt)


## Running with weight: speed builds up, the heading turns at a rate that
## drops with speed, hard reversals plant a foot first, and letting go of the
## stick brakes over a couple of steps instead of stopping dead.
func _locomote(target: Vector3, dt: float, defending: bool) -> void:
	var flat_v := Vector3(vel.x, 0.0, vel.z)
	var spd := flat_v.length()
	var want := target.length()
	plant_t = maxf(0.0, plant_t - dt)
	var brake := BRAKE * (1.25 if defending else 1.0)
	if want < 0.05:
		plant_t = 0.0
		vel = flat_v.move_toward(Vector3.ZERO, brake * dt)
		return
	var wdir := target / want
	if has_ball() and not defending:
		# with the ball, going backwards is a retreat dribble, not a sprint
		var back := -wdir.dot(forward_vec())
		if back > 0.3:
			want = minf(want, lerpf(want, 2.6, clampf((back - 0.3) / 0.5, 0.0, 1.0)))
	if spd < 0.4:
		vel = flat_v.move_toward(wdir * want, ACCEL_JOG * dt)
		return
	var dir := flat_v / spd
	var ang := dir.signed_angle_to(wdir, Vector3.UP)
	# reversing at speed: plant, brake hard, then push off the other way
	if plant_t <= 0.0 and spd > 4.0 and absf(ang) > 2.1:
		plant_t = 0.08 + 0.03 * spd
	if plant_t > 0.0:
		spd = move_toward(spd, 0.0, PLANT_BRAKE * dt)
		if spd < 1.4:
			plant_t = 0.0
			vel = wdir * spd
		else:
			vel = dir * spd
		return
	# defenders slide, so they change direction quicker than a runner
	var turn := lerpf(TURN_SLOW, TURN_FAST, clampf((spd - 1.0) / 6.0, 0.0, 1.0)) * (1.6 if defending else 1.0)
	dir = dir.rotated(Vector3.UP, clampf(ang, -turn * dt, turn * dt))
	# bending a run costs speed
	var want_spd := want * lerpf(1.0, 0.6, clampf(absf(ang) / (PI * 0.6), 0.0, 1.0))
	var a := brake
	if want_spd > spd:
		a = (ACCEL_JOG if spd < RUN_SPEED * speed_k * 0.9 else ACCEL_SPRINT) * burst_k
		if defending:
			a *= 1.2
	spd = move_toward(spd, want_spd, a * dt)
	vel = dir * spd


func _update_facing(dt: float) -> void:
	var face := Vector3.ZERO
	var flat_vel := Vector3(vel.x, 0.0, vel.z)
	var holder = game.ball.holder
	var to_hoop := hoop_dir()
	if state == State.SHOOTING:
		face = to_hoop
		if shot_type == "HOOK" or shot_type == "POST HOOK":
			# shoulder to the rim, ball on the far side
			face = to_hoop.rotated(Vector3.UP, -shot_hand * PI * 0.5)
	elif move_kind == "STEPBACK" or move_kind == "STEP-AWAY" or screen_set or crossing:
		return      # crossing over, the body slides across still square to the play
	elif posting:
		face = -to_hoop          # back to the basket
	elif holder != null and holder.team != team:
		# on defence: square up to the ball, unless sprinting back in transition
		# (with some give either side, so he doesn't flip back and forth on
		# the edge of a sprint)
		face = game.ball.position - pos
		if flat_vel.length() > (4.9 if _sprint_face else 5.6):
			face = flat_vel
			_sprint_face = true
		else:
			_sprint_face = false
	elif flat_vel.length() > 0.4:
		face = flat_vel
	elif has_ball():
		face = to_hoop
	face.y = 0.0
	if face.length() > 0.01:
		var want := atan2(face.x, face.z)
		var rate := 5.5 if has_ball() else 7.5
		if state == State.SHOOTING or move_kind == "FACE UP":
			rate = 10.0
		var nf := lerp_angle(facing, want, 1.0 - exp(-rate * dt))
		# a body turns round in about a third of a second, not a few frames
		var cap := MAX_TURN * (1.4 if state == State.SHOOTING else 1.0)
		nf = facing + clampf(wrapf(nf - facing, -PI, PI), -cap * dt, cap * dt)
		if has_ball() and state == State.NORMAL and move_kind == "" and not posting:
			# a dribbler can't spin round on the spot: going back the way he
			# came he first pulls the ball back and backpedals, then turns
			# with it, at the speed his feet and the dribble allow
			var diff := wrapf(want - facing, -PI, PI)
			if absf(diff) > 2.0 and flat_vel.length() > 0.4:
				_pull_t += dt
			elif absf(diff) < 1.3:
				_pull_t = 0.0
			var max_turn := 5.0
			if _pull_t > 0.0:
				max_turn = 0.0 if _pull_t < 0.35 else 3.2
			nf = facing + clampf(wrapf(nf - facing, -PI, PI), -max_turn * dt, max_turn * dt)
		facing = nf


# ---------------------------------------------------------------- dribble moves

## Classifies a right-stick tap relative to the ball handler, 2K pro-stick style.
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


func _begin_move(kind: String) -> void:
	move_cd = 0.3
	last_move = kind
	last_move_t = 0.0
	match kind:
		"CROSSOVER", "BETWEEN THE LEGS", "BEHIND THE BACK":
			_cross_queued = true
			cross_style = kind
		_:
			move_kind = kind
			move_t = 0.0
			# a spin is made with the ball in the palm: if it's on its way to
			# the floor the body waits for it to come back up first
			_spin_wait = 0.0 if kind == "SPIN" or kind == "POST SPIN" else -1.0
			game.on_dribble_move(self, kind, MOVES[kind]["ankles"])


func _read_dribble_moves(inp, move3: Vector3) -> void:
	var flick := Vector3(inp.stick_flick.x, 0.0, inp.stick_flick.y)
	var busy: bool = crossing or _cross_queued or move_kind != "" or move_cd > 0.0
	if busy and flick.length() > 0.5:
		# pressed during a move: chain it as soon as this one finishes
		_buffer_flick = flick
		_buffer_t = 0.7
		if flick.dot(hoop_dir()) < -0.7:
			_down_tap_t = 0.0
		return
	if crossing or _cross_queued or move_kind != "":
		return
	if flick.length() < 0.5 and _buffer_t > 0.0 and move_cd <= 0.0:
		flick = _buffer_flick
		_buffer_t = 0.0
	var kind := ""
	if flick.length() > 0.5:
		if flick.dot(hoop_dir()) < -0.7:
			_down_tap_t = 0.0      # half of a rhythm shot
		if move_cd <= 0.0:
			kind = classify_flick(flick.normalized())
			# a stepback needs momentum; standing still a down tap just sets up a rhythm shot
			if kind == "STEPBACK" and Vector2(vel.x, vel.z).length() < 2.0:
				kind = ""
	elif inp.cross_pressed and move_cd <= 0.0:
		kind = "CROSSOVER"
	elif move3.length() > 0.5 and move3.dot(right_vec()) * dribble_side < -0.45:
		# cutting hard toward the off hand switches hands on its own
		_cross_queued = true
		cross_style = "CROSSOVER"
		return
	if kind != "":
		_begin_move(kind)


func _post_spin_dir() -> Vector3:
	# spin off the defender toward the baseline side of the rim
	var dirh := hoop_dir()
	var base := Vector3(float(game.attack_side(team)), 0.0, 0.0)
	var d := (dirh + base * 0.6).normalized()
	return d


## Post moves (LT held): face-up pivot, spin, step-away. Shots are handled in
## _start_shot_button / _start_shot_stick.
func _read_post_moves(inp, move3: Vector3) -> void:
	if move_kind != "" or move_cd > 0.0:
		return
	var flick := Vector3(inp.stick_flick.x, 0.0, inp.stick_flick.y)
	var dirh := hoop_dir()
	var base := Vector3(float(game.attack_side(team)), 0.0, 0.0)
	var toward_baseline: bool = move3.length() > 0.6 and move3.normalized().dot(base) > 0.75 and move3.normalized().dot(dirh) < 0.6
	if inp.stick_spin or toward_baseline:
		posting = false
		_begin_move("POST SPIN")
		return
	if flick.length() > 0.5:
		var up := flick.dot(dirh)
		if up > 0.6:
			posting = false            # pivot and face up the defender
			_begin_move("FACE UP")
		elif up < -0.6 and inp.sprint:
			posting = false
			_begin_move("STEP-AWAY")


## A spin, as it's really done: the hand pounds the ball down beside him as
## he plants and turns, it bounces once on its own (no hand on it, so it
## doesn't turn with him), and the same hand picks it up as he comes round
## facing up the floor again. Worked out in the world, where the ball
## really is, then put back in the body's frame.
func _spin_ball(pocket: Vector3, top: float) -> Vector3:
	const K_REL := 0.12      # push: just as the turn gets going
	const K_CATCH := 0.92    # back in the hand just before the turn ends
	var dur: float = MOVES[move_kind]["t"]
	var k := clampf(move_t / dur, 0.0, 1.0)
	var xf := Transform3D(Basis(Vector3.UP, facing + spin_angle), pos + Vector3(0.0, jump_y, 0.0))
	if k < K_REL or _spin_rel == Vector3.INF and k < K_CATCH:
		_spin_rel = xf * (pocket * size)
		return pocket
	# where the hand will be when the turn ends: same hand, same pocket,
	# facing up the floor again, carried on by the run
	var end_xf := Transform3D(Basis(Vector3.UP, facing), pos + vel * maxf(dur * K_CATCH - move_t, 0.0) + Vector3(0.0, jump_y, 0.0))
	var catch_w: Vector3 = end_xf * (Vector3(pocket.x, top, pocket.z) * size)
	if k >= K_CATCH:
		return Vector3(pocket.x, top, pocket.z)
	var t := move_t - dur * K_REL
	var T := dur * (K_CATCH - K_REL)
	var w := _spin_rel.lerp(catch_w, t / T)
	w.y = _bounce_y(_spin_rel.y, catch_w.y, T, t)
	spin_loose = k < 0.84      # the hand comes back to meet it
	return xf.affine_inverse() * w / size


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
func _ball_in_palm() -> bool:
	return dribble_phase > 0.9 or dribble_phase < 0.06


func _update_move_timer(dt: float) -> void:
	if move_kind == "":
		return
	var dur: float = MOVES[move_kind]["t"]
	if move_kind == "SPIN" or move_kind == "POST SPIN":
		if _spin_wait >= 0.0:
			_spin_wait += dt
			if not _ball_in_palm() and _spin_wait < 0.6:
				return
			_spin_wait = -1.0
	move_t += dt
	if move_kind == "SPIN" or move_kind == "POST SPIN":
		var k := clampf(move_t / dur, 0.0, 1.0)
		spin_angle = smoothstep(0.0, 1.0, k) * TAU * -dribble_side
	if move_t >= dur:
		if move_kind == "SPIN" or move_kind == "POST SPIN":
			spin_angle = 0.0    # same hand all the way round: the ball was pulled with it
		if move_kind == "STEPBACK" or move_kind == "STEP-AWAY":
			step_window = 0.7
		move_kind = ""


# ---------------------------------------------------------------- shooting

## X / Square: picks the shot from the situation, like 2K's shot button.
func pick_shot_type(inp) -> String:
	if game.ft_shooter() == self:
		return "FREE THROW"
	var dirh := hoop_dir()
	var d := hoop_dist()
	var move3 := Vector3(inp.move.x, 0.0, inp.move.y)
	var toward := vel.dot(dirh)
	var spd := Vector2(vel.x, vel.z).length()
	var mv := move3.normalized() if move3.length() > 0.5 else Vector3.ZERO
	if posting:
		if mv.dot(dirh) > 0.5:
			return "DROP STEP"
		return "POST HOOK" if is_big() else "POST FADE"
	if fake_window > 0.0 and d < 3.5:
		return "STEP THROUGH"
	if step_window > 0.0 or move_kind == "STEPBACK" or move_kind == "STEP-AWAY":
		return "STEPBACK"
	# hop: left stick held in an escape direction (sideways or away)
	if mv != Vector3.ZERO and mv.dot(dirh) < 0.35 and absf(mv.dot(right_vec())) > 0.6 and d < 7.5:
		return "HOP LAYUP" if d < 3.2 else "HOP SHOT"
	if d < 2.6 and inp.sprint and toward > 2.5 and spd > 3.5:
		return "DUNK"
	if d < 2.6:
		return "LAYUP"
	if d < 4.8 and toward > 2.0:
		return "FLOATER"
	if d < 4.2 and forward_vec().dot(dirh) < 0.2:
		return "HOOK"
	return "JUMPER"


## Right stick held: the direction relative to the rim picks the shot.
func pick_stick_shot(inp, stick: Vector3) -> String:
	var dirh := hoop_dir()
	var side := Vector3(-dirh.z, 0.0, dirh.x)     # to the right when facing the rim
	var s := stick.normalized()
	var up := s.dot(dirh)
	var lat := s.dot(side)
	var d := hoop_dist()
	var move3 := Vector3(inp.move.x, 0.0, inp.move.y)
	var mv := move3.normalized() if move3.length() > 0.5 else Vector3.ZERO
	shot_hand = signf(lat) if absf(lat) > 0.2 else dribble_side
	if posting:
		if up > 0.7:
			if inp.lt and inp.sprint and d < 2.8:
				return "POST DUNK"
			if mv.dot(dirh) > 0.5:
				return "POST LAYUP"
			return "POST HOOK" if is_big() else "POST FADE"
		if up > 0.3:
			return "POST HOOK"
		if inp.sprint:
			_hop_dir = side * signf(lat)
			return "POST HOP"
		return "POST FADE"
	if fake_window > 0.0 and d < 3.5:
		return "STEP THROUGH"
	if up > 0.7:
		if _down_tap_t < 0.5 and d > 3.0:
			return "RHYTHM SHOT"
		if d < 2.6:
			return "DUNK" if inp.sprint and Vector2(vel.x, vel.z).length() > 3.0 else "LAYUP"
		if d < 4.8:
			return "FLOATER"
		return "JUMPER"
	if up < -0.7:
		if inp.sprint:
			_step_motion = step_window <= 0.0
			return "STEPBACK"
		return "STEPBACK" if step_window > 0.0 else "JUMPER"
	if up < -0.3:
		return "FADEAWAY"
	if absf(lat) > 0.7:
		_hop_dir = side * signf(lat)
		return "HOP LAYUP" if d < 3.2 else "HOP SHOT"
	return "LAYUP" if d < 2.6 else "FLOATER"


func _start_shot_button(inp, move3: Vector3) -> void:
	_hop_dir = right_vec() * signf(move3.dot(right_vec()))
	_step_motion = false
	shot_hand = dribble_side
	_begin_shot(pick_shot_type(inp), false)


func _start_shot_stick(inp, _move3: Vector3, stick: Vector3) -> void:
	_step_motion = false
	_begin_shot(pick_stick_shot(inp, stick), true)


func _begin_shot(kind: String, by_stick: bool) -> void:
	_set_state(State.SHOOTING)
	shot_type = kind
	shot_by_stick = by_stick
	tap_release = false
	var sp := shot_params()
	var jump_at: float = sp["jump_at"] + (0.14 if _step_motion else 0.0)
	meter_time = (jump_at + sp["vy"] / GRAVITY * GREEN_TIME_K) / game.GREEN_CENTER
	shot_fill = 0.0
	shot_released = false
	shot_jumped = false
	shot_contact = 0.0
	ai_release_at = game.GREEN_CENTER - 0.02 + randfn(0.0, skill_sigma)
	_gather_from = ball_local
	_fly = false
	crossing = false
	_cross_queued = false
	move_kind = ""
	spin_angle = 0.0
	_spin_wait = -1.0
	posting = false
	protecting = false
	game.on_shot_start(self)


func jump_time() -> float:
	return float(shot_params()["jump_at"]) + (0.14 if _step_motion else 0.0)


## Horizontal velocity the shot wants: gather steps, hops, drifts and fades.
func _shot_motion() -> Vector3:
	var dirh := hoop_dir()
	var d := hoop_dist()
	var before_jump := not shot_jumped
	var side := Vector3(-dirh.z, 0.0, dirh.x)
	match shot_type:
		"LAYUP", "POST LAYUP", "POST DUNK":
			# the last steps carry on to the take-off, and the momentum goes
			# up with him, rather than stopping dead and jumping straight up
			if before_jump:
				return dirh * ((3.4 if d > 1.4 else 2.2) if shot_type == "LAYUP" else (2.5 if d > 1.4 else 1.6))
		"DUNK":
			# full tilt to the gather, then the last two steps plant for the
			# two-foot take-off with the run carried up into the air
			if before_jump:
				return dirh * (4.6 if d > 2.2 else 2.8)
			if d > 1.0:
				return dirh * 2.8
		"FLOATER":
			return dirh * 1.4
		"HOP SHOT", "HOP LAYUP", "POST HOP":
			if before_jump:
				return _hop_dir * 4.2 + (dirh * 1.5 if shot_type == "HOP LAYUP" else Vector3.ZERO)
		"FADEAWAY", "POST FADE":
			if not before_jump:
				return -dirh * (2.6 if shot_type == "FADEAWAY" else 2.2)
		"STEPBACK":
			if before_jump and _step_motion:
				return -dirh * 4.5
		"SPIN JUMPER":
			if before_jump:
				return forward_vec() * 2.0
		"DROP STEP":
			if before_jump:
				# swing around the defender's side toward the rim
				var away: float = game.defender_side(self)
				return (side * -away * 2.6 + dirh * 2.4)
		"STEP THROUGH":
			if before_jump and d > 1.2:
				return dirh * 3.0
	return Vector3.ZERO


func _update_shot(inp, shoot_edge: bool, stick_on: bool) -> void:
	var jt := jump_time()
	shot_fill = clampf(state_t / meter_time, 0.0, 1.0)
	if shot_type == "SPIN JUMPER":
		spin_angle = smoothstep(0.0, 1.0, clampf(state_t / 0.36, 0.0, 1.0)) * TAU * -dribble_side
		if state_t >= 0.36:
			spin_angle = 0.0
	# RT + double tap X while driving turns the drive into a spin jumper
	if shoot_edge and not tap_release and not shot_jumped and state_t < 0.25 and inp.sprint \
			and shot_type in ["LAYUP", "DUNK", "FLOATER", "JUMPER"]:
		shot_type = "SPIN JUMPER"
		state_t = 0.0
		var sp := shot_params()
		meter_time = (float(sp["jump_at"]) + float(sp["vy"]) / GRAVITY * GREEN_TIME_K) / game.GREEN_CENTER
		ai_release_at = game.GREEN_CENTER - 0.02 + randfn(0.0, skill_sigma)
		return
	if not shot_jumped and not shot_released and state_t >= jt:
		shot_jumped = true
		vy = shot_params()["vy"]
		if shot_type == "FADEAWAY" or shot_type == "POST FADE":
			vel = -hoop_dir() * 2.4
	var holding: bool = stick_on if shot_by_stick else inp.shoot
	var let_go := false
	if tap_release:
		let_go = shoot_edge or (stick_on and not shot_by_stick)
	else:
		let_go = not holding
	if not shot_released and let_go and not shot_jumped and state_t < FAKE_TIME and not (shot_type in NO_FAKE):
		_pump_fake()
		return
	if not shot_released and let_go and not shot_jumped and shot_type in NO_FAKE:
		let_go = false       # committed: the release lands when the feet leave the floor
		if state_t >= jt - 0.01:
			let_go = true
	if not shot_released and (let_go or shot_fill >= 1.0):
		shot_released = true
		release_t = state_t
		spin_angle = 0.0
		var at: Vector3 = held_ball_world()
		game.release_shot(self, shot_fill)
		# a dunk thrown down at the rim: grab it and hang
		var rim: Vector3 = game.hoop_of(team)
		if shot_type in DUNKS and jump_y > 0.35 and Vector2(at.x - rim.x, at.z - rim.z).length() < 0.75:
			hang_t = HANG_TIME
			hang_grip = rim - hoop_dir() * Court.RIM_R + Vector3(0.0, 0.02, 0.0)
	if shot_released and on_ground() and state_t - release_t > 0.25:
		_set_state(State.NORMAL)


func _pump_fake() -> void:
	_set_state(State.NORMAL)
	shot_released = false
	fake_window = 0.8
	last_move = "PUMP FAKE"
	last_move_t = 0.0
	dribble_phase = 0.0
	_catch_local = ball_local
	_catch_t = 0.0
	game.on_pump_fake(self)


## Where the ball sits at the top of each shot, in local space.
func _set_point() -> Vector3:
	var h := shot_hand
	match shot_type:
		"LAYUP", "HOP LAYUP", "POST LAYUP", "DROP STEP", "STEP THROUGH":
			return Vector3(0.18 * h, 2.04, 0.36)
		"DUNK", "POST DUNK", "ALLEY-OOP":
			return Vector3(0.1 * h, 2.2, 0.42)
		"FLOATER":
			return Vector3(0.14 * h, 2.02, 0.34)
		"HOOK", "POST HOOK":
			# the shooting hand stretched up from the far shoulder, at arm's length
			return Vector3(0.42 * h, 2.06, 0.0)
	return Vector3(0.1, 1.98, 0.18)


# ---------------------------------------------------------------- dribble

const DRIBBLE_E := 0.8       # the ball keeps this share of its speed off the floor

## The bounce as real physics, in rig units. The palm catches the ball still
## rising, rides it up to the top and pushes it back down; it falls under
## gravity, comes off the floor slower and rises into the palm again. Solved
## for the push that makes one loop take exactly the dribble's period.
func dribble_solve(top: float, period: float, min_carry := 0.0) -> Dictionary:
	var key := Vector4(top, period, size, min_carry)
	if key.is_equal_approx(_db_key):
		return _db
	var g := 9.81 / size
	var r := BALL_R / size
	var d := {}
	# the palm carries the ball into the top and out again over tau each way.
	# A rhythm too slow for the height (a jog: one bounce every two steps)
	# first sends the ball higher, the way a real player dribbles waist to
	# chest high on the move; only then does the carry lengthen, softly, so
	# the ball never sits still in mid-air.
	var tau0 := minf(0.09, period * 0.18) + min_carry * 0.5
	var tau := tau0
	var top_e := top
	var raise := 0.0
	for attempt in 80:
		var tf := period - 2.0 * tau    # out of the hand
		var lo := 0.0
		var hi := 40.0
		for it in 40:
			var vr := (lo + hi) * 0.5
			var hr := top_e - vr * tau * 0.5
			var t1 := (-vr + sqrt(vr * vr + 2.0 * g * maxf(hr - r, 0.0))) / g
			var t2 := tf - t1
			if t2 <= 0.0:
				lo = vr
				continue
			var vu := DRIBBLE_E * (vr + g * t1)
			var vc := vu - g * t2
			var hc := r + vu * t2 - 0.5 * g * t2 * t2
			d = {"g": g, "r": r, "tau": tau, "tf": tf, "h": 0.0, "vr": vr, "hr": hr, "t1": t1, "vu": vu,
				"vc": vc, "hc": hc, "period": period, "top": top_e}
			if hc > top_e - vc * tau * 0.5:
				hi = vr
			else:
				lo = vr
		if not d.is_empty() and float(d["vc"]) > 0.3 / size:
			break
		if raise < 0.16:
			raise += 0.02
			top_e = top + raise
		elif tau < period * 0.42:
			tau += period * 0.015
		else:
			break
	_db_key = key
	_db = d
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
	var a := tf * 0.3
	var b := tf * 0.4
	var vr: float = d["vr"]
	var vc := maxf(float(d["vc"]), 0.0)
	# the push follows the ball down to about the knee, then the hand comes
	# back up to take it
	var low: float = maxf(float(d["hr"]) - 0.3, float(d["r"]) + 0.35)
	if s < a:
		return _hermite(float(d["hr"]), low, -vr * a, 0.0, s / a)
	if s < tf - b:
		return low
	return _hermite(low, float(d["hc"]), 0.0, vc * b, (s - (tf - b)) / b)


static func _hermite(p0: float, p1: float, m0: float, m1: float, k: float) -> float:
	var k2 := k * k
	var k3 := k2 * k
	return (2.0 * k3 - 3.0 * k2 + 1.0) * p0 + (k3 - 2.0 * k2 + k) * m0 + (-2.0 * k3 + 3.0 * k2) * p1 + (k3 - k2) * m1


func _update_ball_local(dt: float) -> void:
	if not has_ball():
		return
	if state == State.SHOOTING:
		if shot_released:
			return
		# gather into the pocket, then up to the shot's set point
		var k := clampf(state_t / maxf(jump_time() + 0.06, 0.2), 0.0, 1.0)
		if shot_type == "ALLEY-OOP":
			k = 1.0
		k = k * k * (3.0 - 2.0 * k)
		var pocket := Vector3(0.05, 1.25, 0.32)
		if shot_type == "HOOK" or shot_type == "POST HOOK":
			pocket = Vector3(0.35 * shot_hand, 1.3, 0.1)
		var a := _gather_from.lerp(pocket, clampf(k * 2.0, 0.0, 1.0))
		var target_pt := a.lerp(_set_point(), clampf(k * 2.0 - 1.0, 0.0, 1.0))
		if rig != null and rig.video_ball.is_finite():
			target_pt = target_pt.lerp(rig.video_ball, rig._js_w)    # the real player's hands
		if shot_type in DUNKS and jump_y > 0.05:
			# in the air the hand takes the ball to the front of the rim
			var hoop: Vector3 = game.hoop_of(team)
			var lip: Vector3 = hoop - hoop_dir() * 0.1 + Vector3(0.0, 0.16, 0.0)
			var lip_l: Vector3 = global_transform.scaled_local(Vector3.ONE * size).affine_inverse() * lip
			# the rim takes over as the hand gets near it, never in one jump
			var near := smoothstep(0.9, 0.3, lip_l.distance_to(target_pt))
			target_pt = target_pt.lerp(lip_l, clampf(jump_y / 0.6, 0.0, 1.0) * near)
		if shot_type == "ALLEY-OOP":
			ball_local = ball_local.lerp(_set_point(), 1.0 - exp(-18.0 * dt))
		else:
			ball_local = target_pt
		return
	if state == State.PASSING:
		return

	# caught in the air or still coming down from a jump (a rebound, a ball
	# kept after a block), or throwing it in: held to the chest in both hands.
	# The dribble only starts once he is on his feet, from the chest.
	var hold_chest: bool = game.inbounder == self or not on_ground() or state == State.CONTEST
	if hold_chest:
		var at := Vector3(0.0, 1.2, 0.32)
		if _catch_t < 1.0:
			_catch_t = minf(1.0, _catch_t + dt / 0.2)
			var w := _catch_t * _catch_t * (3.0 - 2.0 * _catch_t)
			ball_local = _catch_local.lerp(at, w)
		else:
			ball_local = ball_local.lerp(at, 1.0 - exp(-14.0 * dt))
		chest_hold = true
		_fly = false
		dribble_palm_dy = 0.0
		return
	if chest_hold:
		chest_hold = false
		_catch_local = ball_local
		_catch_t = 0.0
		dribble_phase = 0.0
	var spd := Vector2(vel.x, vel.z).length()
	var freq := 1.7 + spd * 0.05    # a control dribble standing: under two bounces a second
	# on the move, one bounce every two steps, landing with the ball-side foot
	if rig != null and spd > 1.5 and rig._rhythm:
		freq = clampf(rig.gait_hz, 1.5, 2.1)
		if not crossing and move_kind == "":
			# where the bounce should be: on the floor as the ball-side foot lands
			var g: float = fmod(rig._gphase, 1.0)
			var want := fposmod(g - (0.5 if dribble_side > 0.0 else 0.0) + dribble_floor_u, 1.0)
			_sync_left = wrapf(want - dribble_phase, -0.5, 0.5)
		else:
			_sync_left = 0.0
	# keep it low (knee to hip) with a defender close; a speed dribble in the
	# open is pushed higher and further out in front
	var top := DRIBBLE_TOP + clampf(spd - 2.0, 0.0, 4.0) * 0.03
	if game.nearest_opponent_dist(self) < 2.5:
		top = 0.74
	if posting or protecting:
		top = 0.62
		freq = 1.9
	var prev := dribble_phase
	# hesitations, spins and stepbacks palm the ball at the top for a beat
	var hold := move_kind != "" and not (move_kind == "HESITATION" and move_t > 0.3)
	if _spin_wait >= 0.0 and not _ball_in_palm():
		# spin called with the ball away: hurry it back up to the hand
		dribble_phase += freq * dt * 1.7
	elif hold and dribble_phase > 0.85:
		dribble_phase = minf(dribble_phase + freq * dt, 0.999)
	elif hold and dribble_phase < 0.08:
		dribble_phase = minf(dribble_phase + freq * dt * 0.15, 0.08)
	else:
		# a crossover is one quick dribble
		dribble_phase += freq * dt * ((1.25 if cross_style == "BEHIND THE BACK" else 1.7) if crossing else 1.0)
		# ease the bounce toward the footstep instead of jumping to it (in the
		# hand: once it has left the palm the flight is what it is)
		if not crossing and not _fly and absf(_sync_left) > 0.001:
			var nudge := _sync_left * minf(1.0, dt * 4.0)
			dribble_phase = maxf(0.0, dribble_phase + nudge)
	if prev < dribble_floor_u and dribble_phase >= dribble_floor_u and game.sfx != null and not _fly:
		game.sfx.bounce(0.35)
	if dribble_phase >= 1.0:
		dribble_phase -= 1.0
		if crossing:
			crossing = false
			dribble_side = -dribble_side
			_settle_from = Vector2(ball_local.x, ball_local.z)
			_settle_t = 0.0
	# start a queued hand switch only while the ball is on its way down
	if _cross_queued and not crossing and dribble_phase > 0.9:
		dribble_phase = 0.0       # ball is back in the palm: push it across now
	if _cross_queued and not crossing and (dribble_phase < 0.3 or dribble_phase < prev):
		_cross_queued = false
		crossing = true
		_cross_start = dribble_phase
		_cross_from = Vector2(ball_local.x, ball_local.z)
		if _fly:
			# the move takes the ball from where it really is
			_fly = false
			_db_off = ball_local.y - dribble_height(dribble_phase, _db) if not _db.is_empty() else 0.0
		game.on_dribble_move(self, cross_style, MOVES[cross_style]["ankles"])

	var lateral := dribble_side * 0.3
	# a speed dribble goes out ahead, but no further than the arm follows it
	var fwd := 0.3 + spd * 0.035
	# backpedalling: the ball is pulled back to the hip, away from the man in front
	var back_v := clampf(-vel.dot(forward_vec()) / 2.0, 0.0, 1.0)
	fwd = lerpf(fwd, 0.06, back_v)
	lateral = lerpf(lateral, dribble_side * 0.4, back_v)
	if posting:
		# back to the defender: ball out front, on the hand away from him
		fwd = 0.38
		lateral = dribble_side * 0.34
	elif protecting:
		fwd = 0.12
		lateral = dribble_side * 0.4
	# behind the back the palm wraps the ball round the hips before the push:
	# a longer beat in the hand, and not the crossover's quick snap
	var btb := crossing and cross_style == "BEHIND THE BACK"
	var db := dribble_solve(top, 1.0 / (freq * (1.25 if btb else (1.7 if crossing else 1.0))), 0.18 if btb else 0.0)
	dribble_floor_u = (float(db["h"]) + float(db["tau"]) + float(db["t1"])) / float(db["period"])
	# the rhythm changing (speed, a move, a defender close) reshapes the
	# bounce: carry the difference and bleed it off, so the ball never jumps
	if not _db_last.is_empty() and _db_last != db:
		_db_off += dribble_height(dribble_phase, _db_last) - dribble_height(dribble_phase, db)
		_db_palm_off += dribble_palm_height(dribble_phase, _db_last) - dribble_palm_height(dribble_phase, db)
	_db_last = db
	_db_off *= exp(-10.0 * dt)
	_db_palm_off *= exp(-10.0 * dt)
	var y := maxf(dribble_height(dribble_phase, db) + _db_off, BALL_R / size)
	var palm_y := dribble_palm_height(dribble_phase, db) + _db_palm_off
	if crossing:
		var prog := clampf((dribble_phase - _cross_start) / maxf(1.0 - _cross_start, 0.01), 0.0, 1.0)
		lateral = lerpf(dribble_side, -dribble_side, smoothstep(0.1, 0.9, prog)) * 0.3
		match cross_style:
			"CROSSOVER", "BETWEEN THE LEGS":
				# one bounce from hand to hand: straight down to the floor and up
				# again, through a spot clear of the legs (well out in front of
				# the knees, or in the gap between the feet)
				var lg := _legs_local()
				var m := Vector2(0.0, maxf(0.46, maxf(lg[1].z, lg[5].z) + 0.3))
				var back_z := 0.3
				if cross_style == "BETWEEN THE LEGS":
					m = Vector2((lg[2].x + lg[6].x) * 0.5, (lg[2].z + lg[6].z) * 0.5)
					back_z = m.y - 0.12
				var a := _cross_from
				var b := Vector2(-dribble_side * 0.32, back_z)
				# the path bends where the ball meets the floor
				var fp := clampf((dribble_floor_u - _cross_start) / maxf(1.0 - _cross_start, 0.01), 0.05, 0.95)
				var q := a.lerp(m, prog / fp) if prog < fp else m.lerp(b, (prog - fp) / (1.0 - fp))
				if cross_style == "BETWEEN THE LEGS" and prog >= fp:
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
				var lg := _legs_local()
				var ur := (float(db["h"]) + float(db["tau"])) / float(db["period"])
				var rp := clampf((ur - _cross_start) / maxf(1.0 - _cross_start, 0.01), 0.05, 0.9)
				var fp := clampf((dribble_floor_u - _cross_start) / maxf(1.0 - _cross_start, 0.01), rp + 0.02, 0.95)
				var a := _cross_from
				var hz := minf(lg[0].z, lg[4].z) - 0.2
				var r := Vector2(dribble_side * 0.12, hz)
				var m := Vector2(-dribble_side * 0.2, hz + 0.08)
				var b := Vector2(-dribble_side * 0.32, 0.3)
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
	if _settle_t < 1.0:
		# out of a move the ball comes back to the usual pocket over a bounce,
		# not in one frame
		_settle_t = minf(1.0, _settle_t + dt / 0.3)
		var sw := _settle_t * _settle_t * (3.0 - 2.0 * _settle_t)
		lateral = lerpf(_settle_from.x, lateral, sw)
		fwd = lerpf(_settle_from.y, fwd, sw)
	var target := Vector3(lateral, y, fwd)
	spin_loose = false
	var spinning := (move_kind == "SPIN" or move_kind == "POST SPIN") and _spin_wait < 0.0
	if spinning:
		target = _spin_ball(target, top)
	else:
		_spin_rel = Vector3.INF
	# out of the hand the ball is on its own in the world: pushed with the
	# solved speed toward where the hand will be when it comes up, falling,
	# bouncing and rising straight, however the body turns or cuts meanwhile
	var u_rel := float(db["tau"]) / float(db["period"])
	var u_catch := 1.0 - u_rel
	if _fly and (crossing or spinning):
		_fly = false
	var plain: bool = not crossing and not spinning and not hold and _spin_wait < 0.0 and _catch_t >= 1.0
	if plain and not _fly and prev < u_rel and dribble_phase >= u_rel and dribble_phase < u_catch:
		var xf := global_transform.scaled_local(Vector3.ONE * size)
		var tf: float = db["tf"]
		_fly_pos = held_ball_world()      # from where it is, not where the design has it
		# where the pocket will be: carried on by the run and the turn in progress
		var turn := wrapf(facing - _prev_facing, -PI, PI) / maxf(dt, 0.001)
		var fut := Transform3D(Basis(Vector3.UP, facing + turn * tf * 0.5), pos + Vector3(vel.x, 0.0, vel.z) * tf + Vector3(0.0, jump_y, 0.0))
		var catch_w: Vector3 = fut * (Vector3(lateral, float(db["hc"]), fwd) * size)
		_fly_vel = Vector3((catch_w.x - _fly_pos.x) / tf, -float(db["vr"]) * size, (catch_w.z - _fly_pos.z) / tf)
		_fly_floor = false
		_fly = true
	if _fly:
		_fly_vel.y -= 9.81 * dt
		_fly_pos += _fly_vel * dt
		# a cut or a turn after the push would leave it coming up out of
		# reach: it is steered gently toward the pocket as it goes, so the
		# path stays nearly straight and the hand still meets it
		var design: Vector3 = global_transform.scaled_local(Vector3.ONE * size) * Vector3(lateral, 0.0, fwd)
		var pull := 1.0 - exp(-3.0 * dt)
		_fly_pos.x = lerpf(_fly_pos.x, design.x, pull)
		_fly_pos.z = lerpf(_fly_pos.z, design.z, pull)
		if _fly_pos.y < BALL_R:
			_fly_pos.y = BALL_R
			if _fly_vel.y < 0.0:
				_fly_vel.y = -_fly_vel.y * DRIBBLE_E
				_fly_vel.x *= 0.92
				_fly_vel.z *= 0.92
			if not _fly_floor and game.sfx != null:
				game.sfx.bounce(0.35)
			_fly_floor = true
		var inv := global_transform.scaled_local(Vector3.ONE * size).affine_inverse()
		var fl: Vector3 = inv * _fly_pos
		if Vector2(fl.x, fl.z).length() > 1.2:
			# the body was put somewhere else (a reset): it is back in the hand
			_fly = false
			fl = Vector3(lateral, y, fwd)
		var hc_now := dribble_height(u_catch, db)
		# the catch: the rhythm says so, it has come up to the palm, or it
		# peaked short of the hand and the hand takes it on the way down
		if dribble_phase >= u_catch or (_fly_floor and _fly_vel.y > 0.0 and fl.y >= hc_now - 0.02) or (_fly_floor and _fly_vel.y <= 0.0):
			_fly = false
			dribble_phase = maxf(dribble_phase, u_catch)
			_settle_from = Vector2(fl.x, fl.z)
			_settle_t = 0.0
			_db_off = fl.y - dribble_height(dribble_phase, db)
		target = fl
	target = _keep_ball_clear(target)
	target = _keep_ball_off_legs(target)
	if _fly:
		_fly_pos = global_transform.scaled_local(Vector3.ONE * size) * target

	# blend in from wherever the ball was caught
	if _catch_t < 1.0:
		_catch_t = minf(1.0, _catch_t + dt / 0.2)
		var w := _catch_t * _catch_t * (3.0 - 2.0 * _catch_t)
		ball_local = _catch_local.lerp(target, w)
		dribble_palm_dy = 0.0
	else:
		ball_local = target
		# the palm rides the top of the ball, never below it
		dribble_palm_dy = maxf(palm_y - ball_local.y, 0.0)
	# ball spin follows the bounce
	game.ball.spin_visual(right_vec(), 9.0, dt)
