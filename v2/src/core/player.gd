class_name Player
## One player in the simulation: movement, the action state machine and the
## pose it asks of its body. Driven only by its InputFrame.

enum St { FREE, DRIBBLE, HOLD, SHOT, PASS, LEAP, STUN, CELEB }
enum Shot { JUMPER, FADE, FLOATER, LAYUP, DUNK, HOOK, FREE }
## Celebrations live in Celebs (data); 1..CELEB_COUNT.
const CELEB_COUNT := 25

## Green effects: drawn by the view (GreenFx), picked here so every machine
## shows the same one. Independent of the celebration. Each comes in four
## rarities (Celebs.Tier) that make it bigger and more elaborate.
const FX_NAMES := ["CLASSIC GLOW", "ASCEND", "GREEN FLAMES", "ORBITAL STRIKE", "LIGHTNING", "FIREWORKS",
	"METEOR", "HALO", "WINGS", "ACID RAIN", "VORTEX", "SHOCKWAVE", "AURA", "PILLARS", "SIGIL",
	"SUPERNOVA", "ORBS", "GEYSER", "COMET", "CROWN", "RIPPLE", "AURORA", "CONFETTI", "CODE RAIN", "EARTHQUAKE"]
const FX_COUNT := 25

const TYPES := {
	"T": {"name": "Tiny Tim", "size": 0.93, "speed": 1.07, "arm": 1.0, "jump": 1.02, "shoot": 1.08, "finish": 0.92},
	"M": {"name": "Middling Malcolm", "size": 1.0, "speed": 1.0, "arm": 1.0, "jump": 1.0, "shoot": 1.0, "finish": 1.0},
	"L": {"name": "Lumbering Larry", "size": 1.09, "speed": 0.90, "arm": 1.04, "jump": 0.96, "shoot": 0.88, "finish": 1.10},
}

const RUN := 4.5
const SPRINT := 6.9
const RUN_BALL := 4.2
const SPRINT_BALL := 6.2
const SLIDE := 4.3
const G_JUMP := 9.4
const FLIGHT_ACC := 4.5      # how hard the body can change speed while the ball is off the hand

# dribble shapes, hips-local (forward, up, right-for-the-ball-hand); `sw` = ball changes hand
const MOVES := {
	"cross": {"sw": true, "carry": 0.13, "T": 0.29, "rel": Vector3(0.30, -0.34, 0.20), "catch": Vector3(0.30, -0.34, 0.30), "burst": 2.6, "cap": 5.0},
	"btl": {"sw": true, "carry": 0.15, "T": 0.30, "rel": Vector3(0.27, -0.34, 0.20), "catch": Vector3(-0.10, -0.32, 0.30), "burst": 1.6, "cap": 2.4},
	"bhb": {"sw": true, "carry": 0.24, "T": 0.30, "rel": Vector3(-0.30, -0.26, 0.14), "catch": Vector3(-0.02, -0.30, 0.42), "burst": 2.2, "cap": 4.2},
	"hesi": {"sw": false, "carry": 0.36, "T": 0.30, "rel": Vector3(0.30, 0.0, 0.36), "catch": Vector3(0.30, -0.26, 0.34), "burst": 0.0, "cap": 1.6},
	"spin": {"sw": true, "carry": 0.12, "T": 0.50, "rel": Vector3(0.20, -0.26, 0.26), "catch": Vector3(0.26, -0.28, 0.30), "burst": 0.0, "cap": 3.6},
	"stepback": {"sw": false, "carry": 0.12, "T": 0.36, "rel": Vector3(0.22, -0.24, 0.30), "catch": Vector3(0.24, -0.24, 0.32), "burst": 0.0, "cap": 5.0},
}

var m: Match
var idx := 0
var team := 0
var slot := 0
var kind := "M"
var human := false

var body := Body.new()
var cmd := PoseCmd.new()
var inp := InputFrame.new()

var size := 1.0
var spd_k := 1.0
var jump_k := 1.0
var shoot_k := 1.0
var finish_k := 1.0
var rat := Ratings.make()      # 75 everywhere for the CPU; your own player's come from Career
var box := {}                  # this game's line: pts reb ast stl blk to fgm fga tpm tpa

var pos := Vector3.ZERO
var vel := Vector3.ZERO
var yaw := 0.0
var state: int = St.FREE
var st_t := 0.0
var hand := 1                 # ball hand: 0 left, 1 right
var can_dribble := true
var stamina := 1.0

# timers
var recover_t := 0.0
var grab_cd := 0.0
var steal_t := 0.0
var steal_cd := 0.0
var steal_hand := 1
var steal_hit := false
var burst_t := 0.0
var stun_t := 0.0
var expect_pass := 0.0
var screening := false
var hands_up := false
var jumped := false
var just_landed := false
var pf := 0                   # personal fouls
var arm_hit_tick := -1
var contest_k := 0.0          # how strongly this defender contested the last shot

# dribble
var carry_t := 0.0
var carry_dur := 0.18
var carry_from := Vector3.ZERO
var drib_rel := Vector3.ZERO
var drib_catch := Vector3.ZERO
var drib_T := 0.33
var drib_catch_y := 0.7
var drib_n := Vector3.UP
var move := ""                # dribble move in progress
var move_t := 0.0
var move_q := ""              # queued move
var act_q := 0                # 1 shoot, 2 pass (waiting for the ball to come back up)
var act_pass_to := -1
var spin_left := 0.0
var spin_dir := 1.0
var hop_t := 0.0              # after a hop or step-back: a quick shot is on

# shot
var shot := Shot.JUMPER
var sh_gather := 0.2
var sh_ideal := 0.46
var sh_rel_t := -1.0
var sh_launched := false
var sh_quality := 0.0         # signed timing error, seconds
var sh_origin := Vector3.ZERO
var sh_dir := Vector3.ZERO
var meter := 0.0              # for the HUD: 0..1 is the fill, 1 = perfect
var meter_show := 0.0
var meter_grade := 0          # 0 none, 1 perfect, 2 good, 3 early/late
var green := false            # the last release was a green: perfect timing and it is going in
var green_t := -1.0           # seconds since that green release (-1: none)
var celeb := 0                # Celeb in progress
var celeb_used := false       # one celebration per green
var green_fx := 0             # effect shown for the last green
var green_tier := 0           # its rarity
var celeb_tier := 0           # rarity of the celebration in progress
var tier_pref := -1           # setting: rarity of effects and celebrations (-1 random)
var _cb: Array = []           # the celebration's beats
var _cb_i := -1
var _cb_t0 := 0.0
var _cb_yaw0 := 0.0
var _cb_jumped := -1
var _cb_air := false
var fx_pref := -1             # setting: Fx to use on a green (-1 random)
var fx_pool: Array = []       # unlocked effects as [fx, tier]; empty = anything
var fx_slot := -1             # the equipped one in fx_pool (-1 random from it)
var celeb_pool: Array = []    # unlocked celebrations as [kind, tier]; when set, celebrate = slot in it
var celeb_pref := 0           # setting: 0 pick with the buttons, -1 random, 1.. that celebration every time
var flip_ang := 0.0           # backflip: body rotation applied after the pose solve
var _flip_up := false

# pass
var pass_target := -1
var pass_done := false

var _want_v := Vector3.ZERO
var why_lost := ""
var _last_move := ""
var _push_T := 0.0
var _push_spd := 0.0
var _push_yaw := 0.0
var drib_catch_now := Vector3.ZERO
var protect_sw := false
var _p_shoot := false
var _p_pass := false
var _p_steal := false
var _p_jump := false
var _p_stick := false


func setup(match_: Match, i: int, team_: int, slot_: int, kind_: String) -> void:
	m = match_
	idx = i
	team = team_
	slot = slot_
	kind = kind_
	var t: Dictionary = TYPES[kind]
	size = t["size"]
	spd_k = t["speed"]
	jump_k = t["jump"]
	shoot_k = t["shoot"]
	finish_k = t["finish"]
	body.setup(size, t["arm"])
	box = {"pts": 0, "reb": 0, "ast": 0, "stl": 0, "blk": 0, "to": 0, "fgm": 0, "fga": 0, "tpm": 0, "tpa": 0}


## Give this player ratings (75 everywhere is how the CPU plays).
func apply_ratings(rt: Ratings) -> void:
	rat = rt
	var t: Dictionary = TYPES[kind]
	spd_k = t["speed"] * rat.k("speed")
	jump_k = t["jump"] * rat.k("vert")


## Shooting multiplier for the shot being taken: the body type's touch times
## the rating for that kind of shot.
func shot_k() -> float:
	match shot:
		Shot.FREE:
			return shoot_k * rat.k("ft")
		Shot.LAYUP, Shot.FLOATER, Shot.HOOK, Shot.DUNK:
			return rat.k("close")
	return shoot_k * rat.k("three" if Court.is_three(sh_origin, m.attack_sx(team)) else "mid")


func place(p: Vector3, y: float) -> void:
	pos = Vector3(p.x, 0.0, p.z)
	vel = Vector3.ZERO
	yaw = y
	set_state(St.FREE)
	recover_t = 0.0
	steal_t = 0.0
	stun_t = 0.0
	expect_pass = 0.0
	screening = false
	jumped = false
	move = ""
	move_q = ""
	act_q = 0
	green = false
	green_t = -1.0
	celeb = 0
	celeb_used = false
	body.place(pos, yaw)


func set_state(s: int) -> void:
	state = s
	st_t = 0.0
	if s != St.CELEB:
		flip_ang = 0.0


func has_ball() -> bool:
	return m.ball.holder == idx


func grounded() -> bool:
	return pos.y <= 0.0 and vel.y <= 0.0


func speed() -> float:
	return sqrt(vel.x * vel.x + vel.z * vel.z)


func fwd() -> Vector3:
	return MathX.fwd(yaw)


func hoop() -> Vector3:
	return Court.hoop_floor(m.attack_sx(team))


func hoop_dir() -> Vector3:
	var d := hoop() - MathX.flat(pos)
	if d.length() < 0.01:
		return fwd()
	return d.normalized()


func side_sign() -> float:
	return 1.0 if hand == 1 else -1.0


# =====================================================================
func think(dt: float) -> void:
	st_t += dt
	recover_t = maxf(recover_t - dt, 0.0)
	grab_cd = maxf(grab_cd - dt, 0.0)
	steal_cd = maxf(steal_cd - dt, 0.0)
	burst_t = maxf(burst_t - dt, 0.0)
	expect_pass = maxf(expect_pass - dt, 0.0)
	hop_t = maxf(hop_t - dt, 0.0)
	meter_show = maxf(meter_show - dt, 0.0)
	if green_t >= 0.0:
		green_t += dt
		if green_t > 6.0:
			green_t = -1.0
	if steal_t > 0.0:
		steal_t -= dt
	cmd.reset()
	var e_shoot := inp.shoot and not _p_shoot
	var e_pass := inp.pass_btn and not _p_pass
	var e_steal := inp.steal and not _p_steal
	var e_jump := inp.jump and not _p_jump
	var stick_on := inp.stick.length() > 0.6
	var e_stick := stick_on and not _p_stick
	_p_shoot = inp.shoot
	_p_pass = inp.pass_btn
	_p_steal = inp.steal
	_p_jump = inp.jump
	_p_stick = stick_on
	if inp.sprint and speed() > RUN:
		stamina = maxf(stamina - 0.07 * dt / rat.k("stamina"), 0.0)
	else:
		stamina = minf(stamina + 0.05 * dt, 1.0)

	if inp.celebrate == 0 and celeb_pref != 0 and m.phase == Match.Ph.SCORED and m.ph_t > 0.25 and can_celebrate():
		inp.celebrate = pick_celeb()
	if inp.celebrate > 0 and can_celebrate():
		_begin_celeb(inp.celebrate)
	match state:
		St.FREE:
			_free(dt, e_steal, e_jump)
		St.DRIBBLE:
			_dribble(dt, e_shoot, e_pass, e_stick)
		St.HOLD:
			_hold(dt, e_shoot, e_pass)
		St.SHOT:
			_shot(dt, e_pass)
		St.PASS:
			_pass(dt)
		St.LEAP:
			_leap(dt)
		St.STUN:
			_stun(dt)
		St.CELEB:
			_celeb(dt)


func integrate(dt: float) -> void:
	just_landed = false
	if pos.y > 0.0 or vel.y > 0.0:
		vel.y -= G_JUMP * dt
		pos.y += vel.y * dt
		if pos.y <= 0.0:
			pos.y = 0.0
			vel.y = 0.0
			just_landed = true
	pos.x += vel.x * dt
	pos.z += vel.z * dt
	body.set_vertical(vel.y)


func solve_pose(dt: float) -> void:
	body.solve(pos, vel, yaw, cmd, dt)
	if flip_ang != 0.0:
		# backflip: turn the whole solved body over around its middle
		var axis := MathX.fwd(yaw).cross(Vector3.UP).normalized()
		var piv := (body.j[Body.PELVIS] + body.j[Body.CHEST]) * 0.5
		var bs := Basis(axis, flip_ang)
		for n in body.j.size():
			body.j[n] = piv + bs * (body.j[n] - piv)


func _locomote(dir: Vector3, top: float, acc: float, dt: float) -> void:
	if not grounded():
		return
	var target := dir * top
	var fv := MathX.flat(vel)
	_want_v = target
	var a := acc
	if target.length() < fv.length() * 0.6 or target.dot(fv) < 0.0:
		a *= 1.35
	fv = MathX.approach_v(fv, target, a * dt)
	vel.x = fv.x
	vel.z = fv.z


func _top(run: float, sprint: float) -> float:
	var t := run
	if inp.sprint:
		t = lerpf(run, sprint, clampf(stamina * 6.0, 0.0, 1.0))
	t *= spd_k
	if recover_t > 0.0:
		t *= 0.45
	if burst_t > 0.0:
		t *= 1.10
	return t


# ------------------------------------------------------------- FREE
func _free(dt: float, e_steal: bool, e_jump: bool) -> void:
	var b := m.ball
	var on_def := m.off_team >= 0 and m.off_team != team
	var top := _top(RUN, SPRINT)
	if inp.stance:
		top = minf(top, SLIDE * spd_k)
	if steal_t > 0.0:
		top *= 0.35
	if screening:
		top = 0.0
	_locomote(inp.move, top, 17.0, dt)
	var sp := speed()
	var face := yaw
	var to_ball := MathX.flat(b.pos - pos)
	if on_def:
		if (inp.stance or sp < 4.9) and to_ball.length() > 0.2:
			var look := m.def_look(self)
			face = MathX.yaw_of(look - pos)
		elif sp > 0.5:
			face = MathX.yaw_of(vel)
	else:
		if sp > 1.3:
			face = MathX.yaw_of(vel)
		elif to_ball.length() > 0.3 and b.holder != idx:
			face = MathX.yaw_of(to_ball)
	if screening:
		face = yaw
	var turn_rate := 10.0
	if _green_walk_off():
		# so sure it is going in he turns away before it gets there
		face = MathX.yaw_of(-hoop_dir())
		turn_rate = 4.5
	yaw = MathX.turn_toward(yaw, face, turn_rate * dt)

	if e_jump and grounded() and recover_t <= 0.0:
		set_state(St.LEAP)
		jumped = false
		return
	if e_steal and steal_cd <= 0.0 and on_def:
		steal_t = 0.30
		steal_cd = 0.80
		steal_hit = false
		var rel := b.pos - pos
		steal_hand = 1 if rel.dot(MathX.right(yaw)) >= 0.0 else 0
	hands_up = on_def and inp.stick.length() > 0.5

	# ---- pose ----
	cmd.crouch = 0.0
	if inp.stance:
		cmd.crouch = 0.48
		cmd.stance_w = 0.12
	elif on_def and sp < 3.0:
		cmd.crouch = 0.18
	var reach := false
	var bd := b.pos.distance_to(body.j[Body.CHEST])
	var hands_off := m.shot_protected() and not human
	if b.state == Ball.St.LOOSE and grab_cd <= 0.0 and bd < 2.0 * size * rat.k("rebound") and b.pos.y < 2.9 + pos.y and m.phase == Match.Ph.LIVE and not hands_off:
		reach = true
	if b.state == Ball.St.PASS and (b.pass_to == idx or team != b.last_team) and bd < 3.2 and b.passer != idx:
		reach = true
	if reach:
		cmd.bend_to_reach = true
		var lead := b.pos + b.vel * 0.035
		for i in 2:
			var sd := -1.0 if i == 0 else 1.0
			cmd.hand_mode[i] = PoseCmd.Hand.WORLD
			cmd.hand_pos[i] = lead + body.cr * sd * 0.09
			cmd.hand_hl[i] = 0.045
	elif expect_pass > 0.0:
		for i in 2:
			var sd := -1.0 if i == 0 else 1.0
			cmd.hand_mode[i] = PoseCmd.Hand.LOCAL
			cmd.hand_pos[i] = Vector3(0.34, -0.12, sd * 0.16)
	elif steal_t > 0.0:
		cmd.hand_mode[steal_hand] = PoseCmd.Hand.WORLD
		cmd.hand_pos[steal_hand] = b.pos + b.vel * 0.04
		cmd.hand_hl[steal_hand] = 0.04
		cmd.lean = 0.25
		cmd.crouch = maxf(cmd.crouch, 0.35)
	elif hands_up or (on_def and m.shooter_near(self)):
		# contest: the hand on the ball's side goes up toward it
		var sd := 1.0 if (b.pos - pos).dot(MathX.right(yaw)) >= 0.0 else -1.0
		var i := 1 if sd > 0.0 else 0
		cmd.hand_mode[i] = PoseCmd.Hand.WORLD
		var up_pt := body.j[Body.CHEST] + Vector3.UP * 0.62 * size + fwd() * 0.28 * size
		var tb := b.pos
		if tb.distance_to(body.j[Body.CHEST]) < 1.5 * size:
			up_pt = up_pt.lerp(tb, 0.6)
		cmd.hand_pos[i] = up_pt
		cmd.hand_hl[i] = 0.07
		cmd.hand_mode[1 - i] = PoseCmd.Hand.LOCAL
		cmd.hand_pos[1 - i] = Vector3(0.22, -0.30, -sd * 0.42)
	elif inp.stance:
		for i in 2:
			var sd := -1.0 if i == 0 else 1.0
			cmd.hand_mode[i] = PoseCmd.Hand.LOCAL
			cmd.hand_pos[i] = Vector3(0.24, -0.34, sd * 0.50)
			cmd.hand_hl[i] = 0.10
	elif screening:
		for i in 2:
			var sd := -1.0 if i == 0 else 1.0
			cmd.hand_mode[i] = PoseCmd.Hand.LOCAL
			cmd.hand_pos[i] = Vector3(0.17, -0.24, -sd * 0.03)
		cmd.stance_w = 0.10
		cmd.crouch = 0.2
	elif green and green_t >= 0.0 and green_t < 1.6 and not has_ball():
		# a green: the shooting hand stays up in the follow-through
		var sd := side_sign()
		var k := 1.0 - MathX.smooth(MathX.remap01(green_t, 1.15, 1.6))
		cmd.hand_mode[hand] = PoseCmd.Hand.LOCAL
		cmd.hand_pos[hand] = Vector3(0.30, -0.25, sd * 0.24).lerp(Vector3(0.36, 0.74, sd * 0.10), k)
		cmd.hand_hl[hand] = 0.08
		cmd.hand_pole[hand] = Vector3(0.6, -0.3, sd * 0.6)
		cmd.arm_swing = 1.0 - k
		cmd.lean = -0.06 * k


# ------------------------------------------------------------- LEAP
func _leap(dt: float) -> void:
	var b := m.ball
	if not jumped:
		_locomote(Vector3.ZERO, 0.0, 8.0, dt)
		cmd.crouch = 0.6
		if st_t >= 0.09:
			jumped = true
			vel.y = 3.35 * jump_k
			# verticality: a jump keeps only a little of the run
			vel.x *= 0.45
			vel.z *= 0.45
	elif grounded():
		recover_t = 0.22
		if has_ball():
			set_state(St.HOLD)
			can_dribble = true
		else:
			set_state(St.FREE)
		return
	var holding := has_ball()
	if holding:
		cmd.ball_held = true
		cmd.ball_local = Vector3(0.22, 0.42, 0.0)
		cmd.ball_hl = 0.07
		_two_hands()
		cmd.tuck = 0.3
		return
	var chest := body.j[Body.CHEST]
	var near := b.pos.distance_to(chest) < 1.7 * size and b.holder != idx
	if m.shot_protected() and not human:
		near = false
	for i in 2:
		var sd := -1.0 if i == 0 else 1.0
		if near and (b.state != Ball.St.HELD or m.players[b.holder].team != team):
			cmd.hand_mode[i] = PoseCmd.Hand.WORLD
			cmd.hand_pos[i] = b.pos + b.vel * 0.04 + body.cr * sd * 0.07
			cmd.hand_hl[i] = 0.045
		else:
			cmd.hand_mode[i] = PoseCmd.Hand.LOCAL
			cmd.hand_pos[i] = Vector3(0.14, 0.66, sd * 0.20)
			cmd.hand_hl[i] = 0.07
	cmd.tuck = 0.15


func _stun(dt: float) -> void:
	_locomote(Vector3.ZERO, 0.0, 9.0, dt)
	cmd.crouch = 0.35
	cmd.lean = 0.2
	stun_t -= dt
	if stun_t <= 0.0:
		set_state(St.FREE)


func stun(t: float) -> void:
	if has_ball():
		return
	stun_t = t
	set_state(St.STUN)


func _two_hands() -> void:
	for i in 2:
		var sd := -1.0 if i == 0 else 1.0
		cmd.hand_mode[i] = PoseCmd.Hand.BALL
		cmd.hand_normal[i] = (body.cr * sd * 0.92 - body.cf * 0.30 - Vector3.UP * 0.15).normalized()


# ------------------------------------------------------------- HOLD
func gain_ball() -> void:
	## Called by the match when this player catches or picks up the ball.
	expect_pass = 0.0
	steal_t = 0.0
	if state == St.LEAP and not grounded():
		return
	if state == St.FREE or state == St.LEAP or state == St.STUN:
		set_state(St.HOLD)
	move = ""
	move_q = ""
	act_q = 0


func _hold(dt: float, e_shoot: bool, e_pass: bool) -> void:
	var walking := m.dead_ball_carry(self)
	if walking:
		_locomote(inp.move, RUN * 0.9 * spd_k, 12.0, dt)
		if speed() > 0.6:
			yaw = MathX.turn_toward(yaw, MathX.yaw_of(vel), 8.0 * dt)
	else:
		_locomote(Vector3.ZERO, 0.0, 16.0 if speed() < 3.0 else 11.0, dt)
		var face := MathX.yaw_of(hoop_dir())
		if m.is_inbounder(self):
			face = yaw
			if inp.move.length() > 0.3:
				face = MathX.yaw_of(inp.move)
		yaw = MathX.turn_toward(yaw, face, 6.0 * dt)
	cmd.ball_held = true
	cmd.ball_local = Vector3(0.24, 0.10, side_sign() * 0.13)
	cmd.ball_hl = 0.07
	cmd.crouch = 0.22
	_two_hands()
	if m.is_inbounder(self):
		cmd.ball_local = Vector3(0.20, 0.52, 0.0)
		cmd.crouch = 0.05
	if st_t < 0.08:
		return
	if e_shoot and m.can_shoot(self):
		_begin_shot()
		return
	if m.is_ft_shooter(self):
		return
	if e_pass or inp.pass_to >= 0:
		var t := inp.pass_to if inp.pass_to >= 0 else m.pick_pass_target(self, inp.move)
		if t >= 0:
			_begin_pass(t)
			return
	if can_dribble and not walking and not m.is_inbounder(self) and inp.move.length() > 0.35 and st_t > 0.12:
		_begin_dribble()


# ------------------------------------------------------------- DRIBBLE
func _begin_dribble() -> void:
	set_state(St.DRIBBLE)
	can_dribble = false
	# dribble with the hand away from the nearest defender
	var d := m.nearest_opponent(self)
	if d != null and MathX.flat_dist(d.pos, pos) < 2.2:
		hand = 0 if (d.pos - pos).dot(MathX.right(yaw)) > 0.0 else 1
	move = ""
	_plan_normal()
	carry_t = 0.0
	carry_dur = 0.16
	carry_from = _ball_local_now()


func _ball_local_now() -> Vector3:
	var d := m.ball.pos - body.j[Body.PELVIS]
	return Vector3(d.dot(body.cf), d.y, d.dot(body.cr)) / size


func _pressure() -> float:
	var d := m.nearest_opponent(self)
	if d == null:
		return 0.0
	return 1.0 - MathX.remap01(MathX.flat_dist(d.pos, pos), 0.9, 2.4)


func _plan_normal() -> void:
	var sd := side_sign()
	var run := MathX.remap01(speed(), 1.5, 5.5)
	var pr := _pressure()
	var low := maxf(pr * 0.9, 0.0) * (1.0 - run * 0.6)
	# with a defender in front the ball stays back by the hip
	var fw := 0.24 * (1.0 - 0.9 * pr) + 0.14 * run
	drib_rel = Vector3(fw, -0.14 - 0.14 * low + 0.06 * run, sd * (0.33 + 0.07 * pr))
	drib_catch = Vector3(fw - 0.02, -0.24 - 0.12 * low + 0.06 * run, sd * (0.33 + 0.07 * pr))
	drib_T = lerpf(0.36, 0.27, low) + 0.03 * run
	carry_dur = lerpf(0.19, 0.13, low)
	# on the move with nobody close, let the rhythm drift toward the natural
	# step rate so one bounce fits one stride (the steps do the rest)
	var sp := speed()
	if sp > 1.6 and low < 0.3:
		var cyc := 1.0 / body.natural_hz(sp)
		drib_T += clampf(cyc - (drib_T + carry_dur), -0.12, 0.04) * (1.0 - low / 0.3)
	drib_n = Vector3.UP


func _dribble(dt: float, e_shoot: bool, e_pass: bool, e_stick: bool) -> void:
	var b := m.ball
	var sd := side_sign()
	var in_hand := b.state == Ball.St.HELD
	# ---- queue actions ----
	if e_shoot and m.can_shoot(self):
		act_q = 1
	if e_pass or inp.pass_to >= 0:
		act_q = 2
		act_pass_to = inp.pass_to if inp.pass_to >= 0 else m.pick_pass_target(self, inp.move)
	if e_stick and move == "" and move_q == "":
		move_q = _read_stick()
	if in_hand and act_q != 0:
		var a := act_q
		act_q = 0
		if a == 1:
			_begin_shot()
			return
		if a == 2 and act_pass_to >= 0:
			_begin_pass(act_pass_to)
			return

	# ---- movement ----
	var top := _top(RUN_BALL, SPRINT_BALL)
	var acc := 13.0
	var mkey := move if move != "" else move_q
	if move != "":
		move_t += dt
	if mkey != "" and MOVES.has(mkey) and burst_t <= 0.0:
		# hesitation slows before the push, the others stay low through the catch
		if mkey != "hesi" or move == "":
			top = minf(top, float(MOVES[mkey]["cap"]) * spd_k)
	if not in_hand:
		acc = FLIGHT_ACC
	var dir := inp.move
	if move == "stepback" and move_t < 0.30:
		dir = Vector3.ZERO
		acc = 3.0
	_locomote(dir, top, acc if (burst_t <= 0.0 or not in_hand) else acc * 1.6, dt)
	if not in_hand and b.bounces >= 0 and grounded():
		# keep the body with its dribble: step toward where the ball will come up
		var t_left := maxf(_push_T - b.t_free, 0.06)
		var hand_l := (fwd() * drib_catch_now.x + MathX.right(yaw) * drib_catch_now.z) * size
		var err := MathX.flat(b.pos + b.vel * t_left) - (MathX.flat(pos) + MathX.flat(vel) * t_left + hand_l)
		var el := err.length()
		if el > 0.12:
			var fix := err / el * minf((el - 0.12) / t_left, 10.0 * dt * 2.0)
			vel.x += fix.x
			vel.z += fix.z
			var cap := SPRINT_BALL * spd_k * 1.08
			var sp2 := speed()
			if sp2 > cap:
				vel.x *= cap / sp2
				vel.z *= cap / sp2

	# ---- facing ----
	var sp := speed()
	if spin_left > 0.0:
		var stp := minf((TAU / 0.52) * dt, spin_left)
		spin_left -= stp
		yaw = wrapf(yaw + stp * spin_dir, -PI, PI)
	else:
		var hd := hoop_dir()
		var face := MathX.yaw_of(hd)
		if sp > 1.0:
			var vd := MathX.flat(vel) / sp
			var k := MathX.remap01(sp, 1.0, 3.2)
			if vd.dot(hd) < -0.2 and sp < 3.6:
				k = 0.0   # backing up: keep looking at the hoop
			var mix := hd.lerp(vd, k)
			if mix.length() > 0.05:
				face = MathX.yaw_of(mix)
		var rate := 7.0 if in_hand else 1.6
		yaw = MathX.turn_toward(yaw, face, rate * dt)

	# ---- the ball ----
	var pr := _pressure()
	cmd.crouch = 0.32 + 0.2 * pr
	cmd.lean = 0.09
	if move == "hesi":
		cmd.crouch = 0.08
	if move == "cross" or move == "btl" or move == "bhb":
		cmd.crouch = 0.46
		cmd.stance_w = 0.08
	if move == "btl":
		# the leg on the catching side is forward so the ball has a gap
		cmd.stagger = 0.24 * (1.0 if hand == 0 else -1.0)
	if in_hand:
		carry_t += dt
		var u := clampf(carry_t / carry_dur, 0.0, 1.0)
		var e := MathX.smooth(u)
		var rel := drib_rel
		var path := carry_from.lerp(rel, e)
		path.y += 0.07 * sin(PI * u) * (1.0 if move != "hesi" else 2.2)
		if move == "bhb":
			# wrap round the hip, not through it
			path += Vector3(-0.05, 0.0, sd * 0.16) * sin(PI * u)
		cmd.ball_held = true
		cmd.ball_local = path
		cmd.ball_hl = 0.035
		cmd.hand_mode[hand] = PoseCmd.Hand.BALL
		cmd.hand_normal[hand] = Vector3.UP.lerp(drib_n, e).normalized()
		cmd.hand_hl[hand] = 0.03
		if u >= 1.0:
			if move_q == "":
				_protect()
			_push()
	else:
		# hand rides above the ball and waits for it at catch height
		var top_pt := b.pos + Vector3.UP * (Ball.R + 0.015)
		var floor_y := drib_catch_y + Ball.R - 0.10 * size
		if b.bounces == 0:
			floor_y -= 0.10 * size   # follow through on the push
		top_pt.y = maxf(top_pt.y, floor_y)
		cmd.hand_mode[hand] = PoseCmd.Hand.WORLD
		cmd.hand_pos[hand] = top_pt
		cmd.hand_hl[hand] = 0.028
	# off hand: an arm bar when someone is close
	var o := 1 - hand
	if pr > 0.25 and move == "":
		cmd.hand_mode[o] = PoseCmd.Hand.LOCAL
		cmd.hand_pos[o] = Vector3(0.30, -0.20, -sd * 0.26)
		cmd.hand_hl[o] = 0.10
	else:
		# the free arm pumps with the legs, more as the pace picks up
		cmd.arm_swing = 0.45 + 0.5 * MathX.remap01(sp, 1.5, 5.5)
	cmd.ball_side = -1 if hand == 0 else 1
	# ---- step rhythm follows the bounce ----
	if move == "" and move_q == "" and spin_left <= 0.0 and grounded():
		var to_push := 0.0
		var cyc := 0.0
		if in_hand:
			to_push = maxf(carry_dur - carry_t, 0.0)
			cyc = carry_dur + drib_T
		elif b.state == Ball.St.DRIBBLE:
			to_push = maxf(_push_T - b.t_free, 0.0) + carry_dur
			cyc = _push_T + carry_dur
		if cyc > 0.1:
			cmd.gait_lock_hz = 1.0 / cyc
			cmd.gait_lock_u = clampf(1.0 - to_push / cyc, 0.0, 1.0)
			# right hand pushes as the left foot lands, and the other way round
			cmd.gait_lock_phase = 0.0 if hand == 1 else 0.5


## Smart dribble: when a defender is on the ball's side, switch hands so the
## body is between him and the ball.
func _protect() -> void:
	var d := m.nearest_opponent(self)
	if d == null:
		return
	var rel := MathX.flat(d.pos - pos)
	var dist := rel.length()
	if dist > 1.7 or dist < 0.05:
		return
	var lat := rel.dot(MathX.right(yaw)) * side_sign()
	var ahead := rel.dot(fwd())
	if lat > 0.22 and ahead > -0.3:
		move_q = "cross" if ahead > 0.9 or speed() > 3.0 else "btl"
		_plan_carry_keep()
		protect_sw = true


func _read_stick() -> String:
	var s := inp.stick.normalized()
	var f := s.dot(fwd())
	var r := s.dot(MathX.right(yaw)) * side_sign()   # + = toward the ball hand
	if inp.sprint and absf(r) > 0.6:
		return "hop_r" if s.dot(MathX.right(yaw)) > 0.0 else "hop_l"
	if f > 0.7:
		return "spin"
	if f < -0.75:
		return "stepback"
	if r < -0.3:
		return "btl" if f < -0.3 else "cross"
	if f < -0.3:
		return "bhb"
	return "hesi"


## The hand pushes the ball down: it is a free projectile until it comes back up.
func _push() -> void:
	var b := m.ball
	var next := move_q
	move_q = ""
	if next == "hop_l" or next == "hop_r":
		_hop(-1.0 if next == "hop_l" else 1.0)
		return
	var sd := side_sign()
	var catch_hand := hand
	var T := drib_T
	var catch_l := drib_catch
	var lead_yaw := yaw
	move = ""
	if next != "":
		var mv: Dictionary = MOVES[next]
		move = next
		move_t = 0.0
		T = mv["T"]
		var c: Vector3 = mv["catch"]
		if mv["sw"]:
			catch_hand = 1 - hand
			catch_l = Vector3(c.x, c.y, -sd * c.z)
		else:
			catch_l = Vector3(c.x, c.y, sd * c.z)
		var r := MathX.right(yaw)
		var burst: float = mv["burst"]
		if protect_sw:
			burst = 0.0
		protect_sw = false
		if burst > 0.0:
			# the body goes with the ball
			vel += r * (-sd) * burst * spd_k * rat.k("handle")
			burst_t = 0.45
		if next == "spin":
			spin_dir = -sd      # turn the back toward the old ball side
			spin_left = TAU
			burst_t = 0.0
		if next == "stepback":
			var back := -hoop_dir()
			vel = back * 5.2 * spd_k * rat.k("handle")
			vel.y = 1.5
			hop_t = 0.9
		if next == "hesi":
			burst_t = 0.0
		m.on_move(self, next)
	var p0 := b.pos
	var Tt := T
	_last_move = move
	_push_T = T
	_push_spd = speed()
	_push_yaw = yaw
	var fpos := MathX.flat(pos) + _travel(Tt)
	if move == "stepback":
		fpos = MathX.flat(pos) + MathX.flat(vel) * 0.30
	var f := MathX.fwd(lead_yaw)
	var r2 := MathX.right(lead_yaw)
	var p1 := fpos + (f * catch_l.x + r2 * catch_l.z) * size
	var hips_y := body.j[Body.PELVIS].y - pos.y
	drib_catch_y = hips_y + catch_l.y * size
	drib_catch_now = catch_l
	_push_T = Tt
	var sol := Ball.solve_bounce(p0.y, drib_catch_y, Tt)
	var t1: float = sol[1]
	var t2: float = sol[2]
	var d := MathX.flat(p1 - p0)
	var vh := d / maxf(t1 + Ball.KEEP_FLOOR * t2, 0.05)
	b.release(Ball.St.DRIBBLE, Vector3(vh.x, -float(sol[0]), vh.z))
	b.holder = idx
	b.last_touch = idx
	b.last_team = team
	hand = catch_hand
	# the next carry starts where this catch will be
	carry_from = catch_l
	_plan_normal()
	if move != "":
		# after a move the next dribble is a normal one in the new hand
		pass
	var sd2 := side_sign()
	drib_rel.z = absf(drib_rel.z) * sd2
	drib_catch.z = absf(drib_catch.z) * sd2
	drib_T = T if move != "" else drib_T
	m.sfx("dribble", 0.0)
	_dbg("push %s y0=%.2f catch_y=%.2f T=%.2f v=(%.2f,%.2f,%.2f) spd=%.1f" % [move, p0.y, drib_catch_y, Tt, vh.x, -float(sol[0]), vh.z, speed()])


## Where the body will be after t seconds of the ball being off the hand.
func _travel(t: float) -> Vector3:
	var v0 := MathX.flat(vel)
	var dv := _want_v - v0
	var l := dv.length()
	if l < 0.01:
		return v0 * t
	var tr := l / FLIGHT_ACC
	if tr >= t:
		return v0 * t + dv / l * (0.5 * FLIGHT_ACC * t * t)
	return v0 * tr + dv * (0.5 * tr) + _want_v * (t - tr)


func _plan_carry_keep() -> void:
	# the move was chosen at the end of the carry: only its release matters
	var sd := side_sign()
	var mv: Dictionary = MOVES[move_q]
	var c: Vector3 = mv["catch"]
	var rl: Vector3 = mv["rel"]
	var tz := (-sd if mv["sw"] else sd) * c.z
	drib_n = (-Vector3(c.x - rl.x, -0.9, tz - sd * rl.z)).normalized()


## Set up the carry for the queued move (called at each catch).
func _plan_carry() -> void:
	carry_t = 0.0
	_plan_normal()
	var sd := side_sign()
	if move_q != "" and MOVES.has(move_q):
		var mv: Dictionary = MOVES[move_q]
		carry_dur = mv["carry"]
		var rl: Vector3 = mv["rel"]
		drib_rel = Vector3(rl.x, rl.y, sd * rl.z)
		var c: Vector3 = mv["catch"]
		var tz := (-sd if mv["sw"] else sd) * c.z
		# the palm rolls to the side it will push from
		var push := Vector3(c.x - rl.x, -0.9, tz - sd * rl.z)
		drib_n = (-push).normalized()
		if move_q == "hesi" or move_q == "stepback" or move_q == "spin":
			drib_n = Vector3.UP


## Called by the match after the poses are solved while the ball is bouncing.
func dribble_contact() -> void:
	var b := m.ball
	if b.state != Ball.St.DRIBBLE or b.holder != idx:
		return
	var top := b.pos + Vector3.UP * (Ball.R + 0.015)
	var hp := body.hand(hand)
	var d := hp.distance_to(top)
	if b.bounces >= 1 and b.vel.y > -0.6:
		var high := b.pos.y >= pos.y + drib_catch_y - 0.03 or b.vel.y <= 0.5
		if high and d < 0.17:
			b.state = Ball.St.HELD
			b.holder = idx
			body.ball_pos = b.pos
			body._ball_was = true
			var rv := b.vel - vel
			var l := b.pos - body.j[Body.PELVIS]
			body._ball.reset(Vector3(l.dot(body.cf), l.y, l.dot(body.cr)),
				Vector3(rv.dot(body.cf), rv.y * 0.5, rv.dot(body.cr)))
			carry_from = Vector3(l.dot(body.cf), l.y, l.dot(body.cr)) / size
			move = ""
			_dbg("catch y=%.2f vy=%.2f d=%.2f t=%.2f" % [b.pos.y, b.vel.y, d, b.t_free])
			_plan_carry()
			return
	var lost := b.bounces >= 2 or MathX.flat_dist(b.pos, pos) > 1.7 * size \
		or (b.bounces >= 1 and b.vel.y < -1.5 and d > 0.25)
	if lost:
		why_lost = "bounce2" if b.bounces >= 2 else ("far" if MathX.flat_dist(b.pos, pos) > 1.7 * size else "missed")
		if OS.get_environment("LOST_DEBUG") != "":
			print("%6.2f p%d LOST %s move=%s last=%s bounces=%d d=%.2f bally=%.2f vy=%.2f catch_y=%.2f flat=%.2f t=%.2f T=%.2f spd=%.1f push_spd=%.1f dyaw=%.2f" % [m.tick_n / 60.0, idx, why_lost, move, _last_move, b.bounces, d, b.pos.y, b.vel.y, drib_catch_y, MathX.flat_dist(b.pos, pos), b.t_free, _push_T, speed(), _push_spd, wrapf(yaw - _push_yaw, -PI, PI)])
		lose_ball(why_lost)


func lose_ball(why := "") -> void:
	var b := m.ball
	m.ev("lost", {"by": idx, "why": why})
	if b.holder == idx:
		b.holder = -1
		if b.state == Ball.St.HELD:
			b.release(Ball.St.LOOSE, vel + Vector3(0, 0.5, 0))
		else:
			b.state = Ball.St.LOOSE
	grab_cd = 0.35
	move = ""
	move_q = ""
	act_q = 0
	spin_left = 0.0
	if state == St.DRIBBLE or state == St.HOLD:
		set_state(St.FREE)


## A hook is on when the shooter is moving across the lane, or a taller
## player has a defender tight between him and the hoop.
func _hook_on(hd: Vector3, d: float) -> bool:
	var side := MathX.right(MathX.yaw_of(hd))
	if absf(MathX.flat(vel).dot(side)) > 1.4 or (absf(inp.move.dot(side)) > 0.75 and inp.move.dot(hd) < 0.5):
		return true
	if kind == "T" or d > 4.0:
		return false
	for o in m.players:
		if o.team == team:
			continue
		var rel := MathX.flat(o.pos - pos)
		if rel.length() < 1.15 and rel.dot(hd) > 0.25:
			return true
	return false


## Facing for a hook: side-on, the ball arm away from the hoop.
func _hook_yaw(hd: Vector3) -> float:
	var base := MathX.yaw_of(hd)
	var a := wrapf(base + PI * 0.5, -PI, PI)
	if MathX.right(a).dot(hd) * side_sign() > 0.0:
		a = wrapf(base - PI * 0.5, -PI, PI)
	return a


## Sprint + stick sideways: pick the ball up into a two-foot hop.
func _hop(dir_sign: float) -> void:
	var r := MathX.right(MathX.yaw_of(hoop_dir()))
	vel = r * dir_sign * 4.6 * spd_k + hoop_dir() * 1.2
	vel.y = 1.7
	hop_t = 0.9
	move = ""
	set_state(St.HOLD)
	can_dribble = false
	m.on_move(self, "hop")


# ------------------------------------------------------------- SHOT
func _begin_shot() -> void:
	var b := m.ball
	var sx := m.attack_sx(team)
	var d := Court.hoop_dist(pos, sx)
	var hd := hoop_dir()
	var toward := MathX.flat(vel).dot(hd)
	var from_dribble := state == St.DRIBBLE
	shot = Shot.JUMPER
	sh_gather = 0.20 if from_dribble else 0.15
	var behind := pos.x * sx > Court.RIM_X + 0.1
	var reach_top := body.stand_h + body.spine + body.arm_len + (4.55 * jump_k) * (4.55 * jump_k) / (2.0 * G_JUMP)
	if d < 4.3 and toward > 2.2 and not behind and grounded():
		if d < 3.6:
			shot = Shot.LAYUP
			if (inp.sprint or toward > 4.6) and reach_top > Court.RIM_H + 0.10 - rat.over("dunk") * 0.004 and d > 1.0 and d < 3.3 + rat.over("dunk") * 0.02 and m.lane_open(self):
				shot = Shot.DUNK
			sh_gather = clampf((d - (2.7 if shot == Shot.LAYUP else 2.9)) / maxf(toward, 3.0), 0.08, 0.34)
		else:
			shot = Shot.FLOATER
			sh_gather = 0.13
	elif d > 1.3 and d < 4.8 and not behind and grounded() and _hook_on(hd, d):
		shot = Shot.HOOK
		sh_gather = 0.20
		var lat := MathX.flat(vel).dot(MathX.right(MathX.yaw_of(hd)))
		if absf(inp.move.dot(MathX.right(MathX.yaw_of(hd)))) > 0.5:
			lat = inp.move.dot(MathX.right(MathX.yaw_of(hd)))
		if absf(lat) > 0.4:
			hand = 1 if lat > 0.0 else 0     # the arm away from the hoop
	elif d < 1.9 and not behind:
		shot = Shot.LAYUP
		sh_gather = 0.16
	elif toward < -1.2 or (inp.move.length() > 0.5 and inp.move.dot(hd) < -0.6):
		shot = Shot.FADE
	if m.is_ft_shooter(self):
		shot = Shot.FREE
		sh_gather = 0.22
	set_state(St.SHOT)
	jumped = false
	sh_rel_t = -1.0
	sh_launched = false
	sh_origin = pos
	sh_dir = hd
	sh_ideal = sh_gather + (0.27 if shot != Shot.FLOATER else 0.17)
	meter = 0.0
	meter_grade = 0
	meter_show = 0.0
	green = false
	green_t = -1.0
	move = ""
	move_q = ""
	act_q = 0
	spin_left = 0.0
	if b.state != Ball.St.HELD:
		b.state = Ball.St.HELD
	m.on_shot_start(self)


func _shot(dt: float, e_pass: bool) -> void:
	var b := m.ball
	var sx := m.attack_sx(team)
	var sd := side_sign()
	var rimp := Court.rim(sx)
	var running := shot == Shot.LAYUP or shot == Shot.DUNK
	var hd := hoop_dir()
	# a pass out of the shot
	if not sh_launched and (e_pass or inp.pass_to >= 0) and has_ball():
		var t := inp.pass_to if inp.pass_to >= 0 else m.pick_pass_target(self, inp.move)
		if t >= 0:
			_begin_pass(t)
			return
	if not jumped:
		# ----- gather -----
		if running:
			var spd := clampf(speed(), 3.4, 6.2)
			_locomote(hd, spd, 14.0, dt)
			yaw = MathX.turn_toward(yaw, MathX.yaw_of(hd), 9.0 * dt)
		else:
			var keep := Vector3.ZERO
			if shot == Shot.FADE:
				keep = -hd * 1.4
			if shot == Shot.HOOK:
				var fv := MathX.flat(vel)
				if fv.length() > 1.6:
					keep = fv.normalized() * 1.6
			if grounded():
				_locomote(keep.normalized() if keep != Vector3.ZERO else Vector3.ZERO, keep.length(), 20.0, dt)
			yaw = MathX.turn_toward(yaw, _hook_yaw(hd) if shot == Shot.HOOK else MathX.yaw_of(hd), 12.0 * dt)
		cmd.crouch = 0.55 * MathX.smooth(st_t / maxf(sh_gather, 0.05))
		if running:
			cmd.crouch *= 0.6
		if st_t >= sh_gather and grounded():
			jumped = true
			sh_origin = pos
			match shot:
				Shot.LAYUP, Shot.DUNK:
					var vy := (3.45 if shot == Shot.LAYUP else 4.55) * jump_k
					var t_rel := 0.25 if shot == Shot.LAYUP else vy / G_JUMP * 0.92
					var stop := 1.20 if shot == Shot.LAYUP else 0.50
					var spot := MathX.flat(rimp) - hd * stop
					var vh := (spot - MathX.flat(pos)) / t_rel
					if vh.length() > 6.4:
						vh = vh.normalized() * 6.4
					if vh.dot(hd) < 0.0 and vh.length() > 1.6:
						vh = vh.normalized() * 1.6
					vel = Vector3(vh.x, vy, vh.z)
					sh_ideal = sh_gather + t_rel
				Shot.FLOATER:
					vel = Vector3(vel.x * 0.55, 2.7 * jump_k, vel.z * 0.55)
				Shot.FADE:
					var back := -hd * 1.9
					vel = Vector3(back.x, 2.85 * jump_k, back.z)
				Shot.HOOK:
					vel = Vector3(vel.x * 0.6, 2.75 * jump_k, vel.z * 0.6)
				Shot.FREE:
					vel = Vector3(0.0, 1.9, 0.0)
				_:
					vel = Vector3(vel.x * 0.35, 2.95 * jump_k, vel.z * 0.35)
	else:
		yaw = MathX.turn_toward(yaw, _hook_yaw(hd) if shot == Shot.HOOK else MathX.yaw_of(hd), 6.0 * dt)
	var ta := st_t - sh_gather      # time since takeoff
	meter = st_t / sh_ideal

	# ----- release -----
	if jumped and not sh_launched:
		if sh_rel_t < 0.0:
			var auto := running
			var latest := sh_ideal + 0.20 + inp.lag
			if auto and st_t >= sh_ideal:
				sh_rel_t = st_t
				sh_quality = 0.03
			elif not auto and ((not inp.shoot and ta >= 0.05) or st_t >= latest):
				sh_rel_t = st_t
				# online the release is judged on the meter the person saw, which
				# runs behind the host by their lag
				var seen := st_t
				if not inp.shoot and inp.rel_st >= 0.0:
					seen = clampf(inp.rel_st, st_t - inp.lag - 0.05, st_t)
				sh_quality = seen - sh_ideal
			if sh_rel_t >= 0.0:
				meter_show = 1.2
				var w := m.green_window(self)
				var q := absf(sh_quality)
				meter_grade = 1 if q <= w else (2 if q <= w * 2.6 else 3)
		elif st_t >= sh_rel_t + (0.05 if not running else 0.0):
			sh_launched = true
			if shot == Shot.DUNK:
				var hp := body.ball_pos
				_dbg("dunk? flat=%.2f y=%.2f pos.y=%.2f" % [MathX.flat_dist(hp, rimp), hp.y, pos.y])
				if MathX.flat_dist(hp, rimp) < 0.34 and hp.y > rimp.y - 0.05:
					m.dunk(self)
				else:
					shot = Shot.LAYUP
					m.launch_shot(self)
			else:
				m.launch_shot(self)
	if jumped and grounded() and ta > 0.1:
		if not sh_launched and has_ball():
			# came down with it: it has to go now
			sh_quality = 0.3
			sh_launched = true
			m.launch_shot(self)
		recover_t = 0.20
		set_state(St.FREE)
		return

	# ----- pose -----
	var held := has_ball() and not sh_launched
	var up_k := MathX.smooth(MathX.remap01(st_t, sh_gather * 0.55, sh_gather + 0.14))
	var ext := 0.0
	if sh_rel_t >= 0.0:
		ext = MathX.smooth(MathX.remap01(st_t, sh_rel_t, sh_rel_t + 0.06))
	if shot == Shot.FADE:
		cmd.lean = -0.22 * up_k
	if shot == Shot.HOOK:
		# the arm sweeps from the hip, out to the side and over the head
		var u := MathX.remap01(st_t, sh_gather * 0.4, sh_ideal + 0.05)
		var a0 := Vector3(0.10, 0.05, sd * 0.30)
		var a1 := Vector3(0.02, 0.66, sd * 0.56)
		var a2 := Vector3(0.0, 1.24, -sd * 0.06)
		var loc := a0.lerp(a1, MathX.smooth(clampf(u * 2.0, 0.0, 1.0))).lerp(a2, MathX.smooth(clampf(u * 2.0 - 1.0, 0.0, 1.0)))
		cmd.roll = -sd * 0.16 * up_k      # lean toward the hoop shoulder
		cmd.knee_drive = -1 if hand == 1 else 1
		if held:
			cmd.ball_held = true
			cmd.ball_local = loc
			cmd.ball_hl = 0.04
			cmd.hand_mode[hand] = PoseCmd.Hand.BALL
			cmd.hand_normal[hand] = (-Vector3.UP * 0.75 + body.cr * sd * 0.6).normalized()
			if u < 0.25:
				cmd.hand_mode[1 - hand] = PoseCmd.Hand.BALL
				cmd.hand_normal[1 - hand] = (body.cr * -sd * 0.9 - body.cf * 0.3).normalized()
			else:
				cmd.hand_mode[1 - hand] = PoseCmd.Hand.LOCAL
				cmd.hand_pos[1 - hand] = Vector3(0.12, 0.02, -sd * 0.44)   # arm bar to the hoop side
				cmd.hand_hl[1 - hand] = 0.08
		else:
			cmd.hand_mode[hand] = PoseCmd.Hand.LOCAL
			cmd.hand_pos[hand] = Vector3(0.02, 0.60, -sd * 0.26)
			cmd.hand_hl[hand] = 0.08
			cmd.hand_mode[1 - hand] = PoseCmd.Hand.LOCAL
			cmd.hand_pos[1 - hand] = Vector3(0.12, -0.05, -sd * 0.40)
			cmd.hand_hl[1 - hand] = 0.10
	elif running:
		cmd.knee_drive = 1 if hand == 1 else -1
		var kk := MathX.smooth(MathX.remap01(ta, -0.05, 0.16))
		var loc := Vector3(0.24, 0.10, sd * 0.14).lerp(Vector3(0.30, 1.16, sd * 0.16), kk)
		if held:
			cmd.ball_held = true
			cmd.ball_local = loc
			cmd.ball_hl = 0.05
			if shot == Shot.DUNK:
				var dk := MathX.smooth(MathX.remap01(ta, 0.06, (sh_ideal - sh_gather) * 0.9))
				cmd.ball_world = rimp + Vector3.UP * 0.24 - hd * 0.03
				cmd.ball_world_w = dk
			cmd.hand_mode[hand] = PoseCmd.Hand.BALL
			var under := (-Vector3.UP * 0.75 - body.cf * 0.55 + body.cr * sd * 0.2).normalized()
			if shot == Shot.DUNK:
				under = under.lerp((Vector3.UP * 0.6 - body.cf * 0.7).normalized(), MathX.remap01(ta, 0.1, 0.3)).normalized()
			cmd.hand_normal[hand] = under
			if kk < 0.5:
				cmd.hand_mode[1 - hand] = PoseCmd.Hand.BALL
				cmd.hand_normal[1 - hand] = (body.cr * -sd * 0.9 - body.cf * 0.3).normalized()
		else:
			cmd.hand_mode[hand] = PoseCmd.Hand.LOCAL
			cmd.hand_pos[hand] = Vector3(0.40, 0.55, sd * 0.14) if shot != Shot.DUNK else Vector3(0.42, 0.50, sd * 0.10)
			cmd.hand_hl[hand] = 0.09
	else:
		var pocket := Vector3(0.22, 0.02, sd * 0.10)
		var setp := Vector3(0.15, 0.80, sd * 0.10)
		var relp := Vector3(0.30, 1.20, sd * 0.08)
		if shot == Shot.FLOATER:
			setp = Vector3(0.26, 0.62, sd * 0.14)
			relp = Vector3(0.40, 1.12, sd * 0.14)
		var loc := pocket.lerp(setp, up_k).lerp(relp, ext)
		if held:
			cmd.ball_held = true
			cmd.ball_local = loc
			cmd.ball_hl = 0.045 if ext <= 0.0 else 0.022
			cmd.hand_mode[hand] = PoseCmd.Hand.BALL
			cmd.hand_normal[hand] = (-Vector3.UP * lerpf(0.35, 0.80, up_k) - body.cf * 0.6 + body.cr * sd * 0.25).normalized()
			if shot != Shot.FLOATER:
				cmd.hand_mode[1 - hand] = PoseCmd.Hand.BALL
				cmd.hand_normal[1 - hand] = (body.cr * -sd * 0.95 - body.cf * 0.15 + Vector3.UP * 0.1).normalized()
		elif green:
			# a green: the arm locks out high with the wrist snapped down
			# (a held goose neck), the guide hand drops away to the side
			cmd.hand_mode[hand] = PoseCmd.Hand.LOCAL
			cmd.hand_pos[hand] = Vector3(0.36, 0.76, sd * 0.10)
			cmd.hand_hl[hand] = 0.05
			cmd.hand_pole[hand] = Vector3(0.6, -0.3, sd * 0.6)
			cmd.hand_mode[1 - hand] = PoseCmd.Hand.LOCAL
			cmd.hand_pos[1 - hand] = Vector3(0.10, -0.22, -sd * 0.36)
			cmd.hand_hl[1 - hand] = 0.12
			cmd.lean = minf(cmd.lean, 0.0) - 0.05
			cmd.knee_drive = 1 if hand == 1 else -1
		else:
			# follow through: the wrist stays up, the guide hand drops away
			cmd.hand_mode[hand] = PoseCmd.Hand.LOCAL
			cmd.hand_pos[hand] = Vector3(0.44, 0.60, sd * 0.10)
			cmd.hand_hl[hand] = 0.07
			cmd.hand_mode[1 - hand] = PoseCmd.Hand.LOCAL
			cmd.hand_pos[1 - hand] = Vector3(0.26, 0.30, -sd * 0.16)
			cmd.hand_hl[1 - hand] = 0.10


# ------------------------------------------------------------- GREEN
## Called by the match when a shot leaves the hand with perfect timing and
## the roll says it goes in.
func on_green(fx := 0, tier := 0) -> void:
	green = true
	green_t = 0.0
	celeb_used = false
	green_fx = fx
	green_tier = tier


## Rarity from the setting, or rolled from a hash of the tick (about 50%
## common, 30% rare, 15% legendary, 5% exotic).
func pick_tier(salt: int) -> int:
	if tier_pref >= 0:
		return clampi(tier_pref, 0, 3)
	var h := (m.tick_n * 2654435761 + idx * 40503 + salt * 977) & 0x7fffffff
	return Celebs.roll_tier(h >> 7)


## The celebration to use from the setting (random picks are seeded by the
## tick so they need no draw from the match's random numbers).
func pick_celeb() -> int:
	var n := CELEB_COUNT if celeb_pool.is_empty() else celeb_pool.size()
	if celeb_pref > 0:
		return clampi(celeb_pref, 1, n)
	return 1 + (m.tick_n * 7 + idx * 31) % n


## The effect and rarity for a green: [fx, tier].
func pick_fx() -> Array:
	if fx_pref >= 0:
		return [fx_pref, pick_tier(1)]
	if not fx_pool.is_empty():
		var e: Array = fx_pool[fx_slot if fx_slot >= 0 and fx_slot < fx_pool.size() else (m.tick_n * 13 + idx * 5) % fx_pool.size()]
		return [e[0], e[1]]
	return [(m.tick_n * 13 + idx * 5) % FX_COUNT, pick_tier(1)]


func _green_walk_off() -> bool:
	var b := m.ball
	return green and green_t > 0.30 and grounded() and b.state == Ball.St.SHOT and b.shooter == idx \
		and inp.move.length() < 0.2 and shot != Shot.FREE


## A celebration is on from landing after a green until the inbound.
func can_celebrate() -> bool:
	if not green or celeb_used or green_t < 0.0 or shot == Shot.FREE:
		return false
	if state != St.FREE or not grounded() or has_ball():
		return false
	var b := m.ball
	return m.phase == Match.Ph.SCORED or (b.state == Ball.St.SHOT and b.shooter == idx)


func _begin_celeb(kind: int) -> void:
	if not celeb_pool.is_empty():
		# the person's unlocked celebrations: `kind` is a slot in that list
		var e: Array = celeb_pool[(maxi(kind, 1) - 1) % celeb_pool.size()]
		celeb = e[0]
		celeb_tier = e[1]
	else:
		celeb = clampi(kind, 1, CELEB_COUNT)
		celeb_tier = pick_tier(3)
	celeb_used = true
	_cb = Celebs.beats(celeb, celeb_tier)
	_cb_i = -1
	_cb_jumped = -1
	_cb_air = false
	flip_ang = 0.0
	set_state(St.CELEB)
	m.ev("celebrate", {"by": idx, "kind": celeb, "tier": celeb_tier})


func celebrating() -> bool:
	return state == St.CELEB


# ------------------------------------------------------------- CELEB
const _CB_KEYS := ["c", "l", "r", "tw", "sw"]
const _HAND_DOWN := Vector3(0.0, -0.45, 0.24)


## Plays the celebration's beats (see Celebs for what a beat holds).
func _celeb(dt: float) -> void:
	var t := st_t
	var dur := Celebs.length(_cb)
	var live_ball := m.phase == Match.Ph.LIVE and not (m.ball.state == Ball.St.SHOT and m.ball.shooter == idx)
	var airborne := not grounded() or _cb_air
	if (t >= dur or live_ball or (inp.move.length() > 0.5 and t > 0.35) or has_ball()) and not (airborne and t < dur + 1.0):
		celeb = 0
		flip_ang = 0.0
		_cb = []
		set_state(St.FREE)
		return
	# which beat
	var i := 0
	var t0 := 0.0
	while i < _cb.size() - 1 and t >= t0 + float(_cb[i]["d"]):
		t0 += float(_cb[i]["d"])
		i += 1
	var bt: Dictionary = _cb[i]
	var u := t - t0
	if i != _cb_i:
		_cb_i = i
		_cb_yaw0 = yaw
	var prev: Dictionary = _cb[i - 1] if i > 0 else {}
	var w := MathX.smooth(MathX.remap01(u, 0.0, float(bt.get("blend", 0.22))))
	# in and out of the whole thing from standing
	var e := MathX.smooth(MathX.remap01(t, 0.0, 0.25)) * (1.0 - MathX.smooth(MathX.remap01(t, dur - 0.35, dur)))
	var vals := {}
	for k in _CB_KEYS:
		var v := lerpf(_cb_val(prev, k, t), _cb_val(bt, k, t), w)
		vals[k] = v * e
	cmd.crouch = vals["c"]
	cmd.lean = vals["l"]
	cmd.roll = vals["r"]
	cmd.twist = vals["tw"]
	cmd.stance_w = vals["sw"]
	for h in 2:
		var hp := _cb_hand(prev, h, t).lerp(_cb_hand(bt, h, t), w)
		var sd := -1.0 if h == 0 else 1.0
		var down := Vector3(_HAND_DOWN.x, _HAND_DOWN.y, _HAND_DOWN.z * sd)
		cmd.hand_mode[h] = PoseCmd.Hand.LOCAL
		cmd.hand_pos[h] = down.lerp(hp, e)
		var pole: Vector3 = bt.get("pole", Vector3.ZERO)
		cmd.hand_pole[h] = Vector3(pole.x, pole.y, pole.z * sd)
		cmd.hand_hl[h] = float(bt.get("hl", 0.06))
	# turn to the crowd, unless the beat spins or runs
	var spin := float(bt.get("spin", 0.0))
	var mvs: Array = bt.get("mv", [])
	if spin != 0.0:
		yaw = _cb_yaw0 + TAU * spin * MathX.smooth(clampf(u / float(bt["d"]), 0.0, 1.0))
	elif mvs.is_empty() or mvs[0] != "circle":
		var face := MathX.yaw_of(Vector3(0.25 * signf(-pos.x), 0.0, 1.0))
		yaw = MathX.turn_toward(yaw, face, 6.0 * dt)
	# hops and flips
	var jv := float(bt.get("jump", 0.0))
	if jv > 0.0:
		var at := float(bt.get("at", 0.25))
		if u < at and _cb_jumped != i:
			# load up: sit down and swing the arms back
			var ld := MathX.smooth(u / at)
			cmd.crouch = maxf(cmd.crouch, 0.5 * ld)
			for h in 2:
				var sd2 := -1.0 if h == 0 else 1.0
				cmd.hand_pos[h] = cmd.hand_pos[h].lerp(Vector3(-0.22, -0.40, 0.24 * sd2), ld)
		elif _cb_jumped != i and grounded():
			_cb_jumped = i
			_cb_air = true
			vel = Vector3(0.0, jv, 0.0) - MathX.fwd(yaw) * (0.4 if bt.has("flip") else 0.0)
		if _cb_jumped == i and not grounded():
			var air_t := 2.0 * jv / G_JUMP
			var pr := clampf((u - at) / air_t, 0.0, 1.0)
			var nf := float(bt.get("flip", 0.0))
			if nf > 0.0:
				flip_ang = TAU * nf * MathX.smooth(MathX.remap01(pr, 0.06, 0.92))
			var tk := float(bt.get("tuck", 0.0)) * sin(PI * clampf(pr * 1.15, 0.0, 1.0))
			cmd.tuck = tk
			if tk > 0.0:
				for h in 2:
					var sd3 := -1.0 if h == 0 else 1.0
					cmd.hand_pos[h] = cmd.hand_pos[h].lerp(Vector3(0.40, -0.38, 0.18 * sd3), tk)
					cmd.hand_hl[h] = 0.04
	if grounded() and _cb_air and _cb_jumped >= 0 and vel.y <= 0.0:
		_cb_air = false
		flip_ang = 0.0
	# moving celebrations
	var mv := Vector3.ZERO
	if not mvs.is_empty():
		match String(mvs[0]):
			"side":
				mv = MathX.right(yaw) * signf(sin(TAU * float(mvs[1]) * t)) * e
			"back":
				mv = -MathX.fwd(yaw) * 0.6 * e
			"circle":
				var hz := float(mvs[1])
				var ang := _cb_yaw0 + TAU * hz * u
				mv = MathX.fwd(ang) * 1.6 * e
				yaw = MathX.turn_toward(yaw, ang + signf(hz) * 0.4, 8.0 * dt)
	_locomote(mv, 1.1 if mvs.is_empty() or mvs[0] != "circle" else 2.6, 9.0, dt)


func _cb_val(bt: Dictionary, k: String, t: float) -> float:
	var v := float(bt.get(k, 0.0))
	for o in bt.get("osc", []):
		if o[0] == k:
			v += float(o[1]) * sin(TAU * float(o[2]) * t + float(o[3]))
	return v


func _cb_hand(bt: Dictionary, h: int, t: float) -> Vector3:
	var sd := -1.0 if h == 0 else 1.0
	var p := Vector3(_HAND_DOWN.x, _HAND_DOWN.y, _HAND_DOWN.z * sd)
	if bt.has("H"):
		var hh: Vector3 = bt["H"]
		p = Vector3(hh.x, hh.y, hh.z * sd)
	if h == 0 and bt.has("L"):
		p = bt["L"]
	if h == 1 and bt.has("R"):
		p = bt["R"]
	for o in bt.get("hosc", []):
		var which: int = o[0]
		if which == h or which >= 2:
			var amp: Vector3 = o[1]
			if which == 2 and h == 0:
				amp.z = -amp.z
			p += amp * sin(TAU * float(o[2]) * t + float(o[3]))
	return p


# ------------------------------------------------------------- PASS
func _begin_pass(t: int) -> void:
	pass_target = t
	pass_done = false
	move = ""
	move_q = ""
	act_q = 0
	spin_left = 0.0
	var b := m.ball
	if b.state == Ball.St.DRIBBLE and b.holder == idx:
		# cannot pass a ball that is on the floor: wait for it
		act_q = 2
		act_pass_to = t
		return
	set_state(St.PASS)


func _pass(dt: float) -> void:
	var tp: Player = m.players[pass_target]
	var to := MathX.flat(tp.pos - pos)
	var ang := wrapf(MathX.yaw_of(to) - yaw, -PI, PI)
	if grounded():
		_locomote(inp.move, 2.6 * spd_k if not m.is_inbounder(self) else 0.0, 12.0, dt)
		yaw = MathX.turn_toward(yaw, MathX.yaw_of(to), 7.0 * dt)
	cmd.twist = clampf(ang, -1.1, 1.1)
	cmd.crouch = 0.15
	var wind := 0.11
	if not pass_done:
		var u := st_t / wind
		cmd.ball_held = true
		cmd.ball_local = Vector3(0.20, 0.30, 0.0).lerp(Vector3(0.46, 0.34, 0.0), MathX.smooth(u) * 0.8)
		cmd.ball_hl = 0.04
		for i in 2:
			var sd := -1.0 if i == 0 else 1.0
			cmd.hand_mode[i] = PoseCmd.Hand.BALL
			cmd.hand_normal[i] = (body.cr * sd * 0.75 - body.cf * 0.62).normalized()
		if st_t >= wind:
			pass_done = true
			m.throw_pass(self, pass_target)
	else:
		for i in 2:
			var sd := -1.0 if i == 0 else 1.0
			cmd.hand_mode[i] = PoseCmd.Hand.LOCAL
			cmd.hand_pos[i] = Vector3(0.56, -0.02, sd * 0.12)
			cmd.hand_hl[i] = 0.06
		if st_t >= wind + 0.20:
			if grounded():
				set_state(St.FREE)


func _dbg(s: String) -> void:
	if OS.get_environment("DRIB_DEBUG") != "" and idx == 0:
		print("%6.2f p%d %s" % [m.tick_n / 60.0, idx, s])
