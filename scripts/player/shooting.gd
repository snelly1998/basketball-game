extends RefCounted
## The player's side of a shot: picking the shot from the button or the shot
## stick, the gather, the jump, the release on the meter, pump fakes and
## hanging on the rim after a dunk. Whether it goes in is the match's call
## (scripts/match/shot_model.gd).

const Player = preload("res://scripts/player.gd")
const Court = preload("res://scripts/court.gd")

const HANG_TIME := 0.55
const GREEN_TIME_K := 1.15  # release lands just after the top of the jump
const FAKE_TIME := 0.15     # let go of the shot before this and it's a pump fake
const JUMP_SHOTS := ["JUMPER", "RHYTHM SHOT", "STEPBACK", "FADEAWAY", "HOP SHOT", "SPIN JUMPER",
	"POST FADE", "POST HOP"]
const NO_FAKE := ["DUNK", "POST DUNK", "ALLEY-OOP", "HOP SHOT", "HOP LAYUP", "POST HOP", "SPIN JUMPER", "DROP STEP"]

var p: Player


func _init(owner_node: Player) -> void:
	p = owner_node


## X / Square: picks the shot from the situation, like 2K's shot button.
func pick_shot_type(inp) -> String:
	if p.game.ft_shooter() == p:
		return "FREE THROW"
	var dirh := p.hoop_dir()
	var d := p.hoop_dist()
	var move3 := Vector3(inp.move.x, 0.0, inp.move.y)
	var toward := p.vel.dot(dirh)
	var spd := Vector2(p.vel.x, p.vel.z).length()
	var mv := move3.normalized() if move3.length() > 0.5 else Vector3.ZERO
	if p.posting:
		if mv.dot(dirh) > 0.5:
			return "DROP STEP"
		return "POST HOOK" if p.is_big() else "POST FADE"
	if p.fake_window > 0.0 and d < 3.5:
		return "STEP THROUGH"
	if p.step_window > 0.0 or p.move_kind == "STEPBACK" or p.move_kind == "STEP-AWAY":
		return "STEPBACK"
	# hop: left stick held in an escape direction (sideways or away)
	if mv != Vector3.ZERO and mv.dot(dirh) < 0.35 and absf(mv.dot(p.right_vec())) > 0.6 and d < 7.5:
		return "HOP LAYUP" if d < 3.2 else "HOP SHOT"
	if d < 2.6 and inp.sprint and toward > 2.5 and spd > 3.5:
		return "DUNK"
	if d < 2.6:
		return "LAYUP"
	if d < 4.8 and toward > 2.0:
		return "FLOATER"
	if d < 4.2 and p.forward_vec().dot(dirh) < 0.2:
		return "HOOK"
	return "JUMPER"


## Right stick held: the direction relative to the rim picks the shot.
func pick_stick_shot(inp, stick: Vector3) -> String:
	var dirh := p.hoop_dir()
	var side := Vector3(-dirh.z, 0.0, dirh.x)     # to the right when facing the rim
	var s := stick.normalized()
	var up := s.dot(dirh)
	var lat := s.dot(side)
	var d := p.hoop_dist()
	var move3 := Vector3(inp.move.x, 0.0, inp.move.y)
	var mv := move3.normalized() if move3.length() > 0.5 else Vector3.ZERO
	p.shot_hand = signf(lat) if absf(lat) > 0.2 else p.dribble_side
	if p.posting:
		if up > 0.7:
			if inp.lt and inp.sprint and d < 2.8:
				return "POST DUNK"
			if mv.dot(dirh) > 0.5:
				return "POST LAYUP"
			return "POST HOOK" if p.is_big() else "POST FADE"
		if up > 0.3:
			return "POST HOOK"
		if inp.sprint:
			p._hop_dir = side * signf(lat)
			return "POST HOP"
		return "POST FADE"
	if p.fake_window > 0.0 and d < 3.5:
		return "STEP THROUGH"
	if up > 0.7:
		if p._down_tap_t < 0.5 and d > 3.0:
			return "RHYTHM SHOT"
		if d < 2.6:
			return "DUNK" if inp.sprint and Vector2(p.vel.x, p.vel.z).length() > 3.0 else "LAYUP"
		if d < 4.8:
			return "FLOATER"
		return "JUMPER"
	if up < -0.7:
		if inp.sprint:
			p._step_motion = p.step_window <= 0.0
			return "STEPBACK"
		return "STEPBACK" if p.step_window > 0.0 else "JUMPER"
	if up < -0.3:
		return "FADEAWAY"
	if absf(lat) > 0.7:
		p._hop_dir = side * signf(lat)
		return "HOP LAYUP" if d < 3.2 else "HOP SHOT"
	return "LAYUP" if d < 2.6 else "FLOATER"


func start_shot_button(inp, move3: Vector3) -> void:
	p._hop_dir = p.right_vec() * signf(move3.dot(p.right_vec()))
	p._step_motion = false
	p.shot_hand = p.dribble_side
	begin_shot(pick_shot_type(inp), false)


func start_shot_stick(inp, _move3: Vector3, stick: Vector3) -> void:
	p._step_motion = false
	begin_shot(pick_stick_shot(inp, stick), true)


func begin_shot(kind: String, by_stick: bool) -> void:
	if p.dribble_free:
		# the ball is on its bounce: he can only go up with it once it's in his hand
		p.ball_act = {"kind": "shot", "shot": kind, "stick": by_stick, "at": p.game.sim_time}
		return
	p.set_state(Player.State.SHOOTING)
	p.shot_type = kind
	p.shot_by_stick = by_stick
	p.tap_release = false
	var sp := p.shot_params()
	var jump_at: float = sp["jump_at"] + (0.14 if p._step_motion else 0.0)
	p.meter_time = (jump_at + sp["vy"] / Player.GRAVITY * green_time_k()) / p.game.GREEN_CENTER
	p.shot_fill = 0.0
	p.shot_released = false
	p.shot_jumped = false
	p.shot_contact = 0.0
	p.shot_speed = Vector2(p.vel.x, p.vel.z).length()
	p.shot_cas = p.from_pass and p.held_t < 1.2 and p.last_move_t > p.held_t
	p.ai_release_at = p.game.GREEN_CENTER - 0.02 + randfn(0.0, p.skill_sigma)
	p._gather_from = p.ball_local
	p.crossing = false
	p._cross_queued = false
	p.move_kind = ""
	p.spin_angle = 0.0
	p._spin_wait = -1.0
	p.posting = false
	p.protecting = false
	p.game.on_shot_start(p)


## Where in the jump the green release is (1 = the top): a created jumper
## sets its own release point.
func green_time_k() -> float:
	var cj := p.custom_jumper()
	return float(cj["release_at"]) if not cj.is_empty() else GREEN_TIME_K


func jump_time() -> float:
	return float(p.shot_params()["jump_at"]) + (0.14 if p._step_motion else 0.0)


## Horizontal velocity the shot wants: gather steps, hops, drifts and fades.
func shot_motion() -> Vector3:
	var dirh := p.hoop_dir()
	var d := p.hoop_dist()
	var before_jump := not p.shot_jumped
	var side := Vector3(-dirh.z, 0.0, dirh.x)
	match p.shot_type:
		"LAYUP", "POST LAYUP", "POST DUNK":
			if before_jump and d > 1.4:
				return dirh * (3.4 if p.shot_type == "LAYUP" else 2.5)
		"DUNK":
			if d > 1.0:
				return dirh * 4.6
		"FLOATER":
			return dirh * 1.4
		"HOP SHOT", "HOP LAYUP", "POST HOP":
			if before_jump:
				return p._hop_dir * 4.2 + (dirh * 1.5 if p.shot_type == "HOP LAYUP" else Vector3.ZERO)
		"FADEAWAY", "POST FADE":
			if not before_jump:
				return -dirh * (2.6 if p.shot_type == "FADEAWAY" else 2.2)
		"STEPBACK":
			if before_jump and p._step_motion:
				return -dirh * 4.5
		"SPIN JUMPER":
			if before_jump:
				return p.forward_vec() * 2.0
		"DROP STEP":
			if before_jump:
				# swing around the defender's side toward the rim
				var away: float = p.game.defender_side(p)
				return (side * -away * 2.6 + dirh * 2.4)
		"STEP THROUGH":
			if before_jump and d > 1.2:
				return dirh * 3.0
	return Vector3.ZERO


func update_shot(inp, shoot_edge: bool, stick_on: bool) -> void:
	var jt := jump_time()
	p.shot_fill = clampf(p.state_t / p.meter_time, 0.0, 1.0)
	if p.shot_type == "SPIN JUMPER":
		p.spin_angle = smoothstep(0.0, 1.0, clampf(p.state_t / 0.36, 0.0, 1.0)) * TAU * -p.dribble_side
		if p.state_t >= 0.36:
			p.spin_angle = 0.0
	# RT + double tap X while driving turns the drive into a spin jumper
	if shoot_edge and not p.tap_release and not p.shot_jumped and p.state_t < 0.25 and inp.sprint \
			and p.shot_type in ["LAYUP", "DUNK", "FLOATER", "JUMPER"]:
		p.shot_type = "SPIN JUMPER"
		p.state_t = 0.0
		var sp := p.shot_params()
		p.meter_time = (float(sp["jump_at"]) + float(sp["vy"]) / Player.GRAVITY * green_time_k()) / p.game.GREEN_CENTER
		p.ai_release_at = p.game.GREEN_CENTER - 0.02 + randfn(0.0, p.skill_sigma)
		return
	if not p.shot_jumped and not p.shot_released and p.state_t >= jt:
		p.shot_jumped = true
		p.vy = p.shot_params()["vy"]
		if p.vy > 0.0:
			p.stamina.spend(p.stamina.JUMP_COST)
		if p.shot_type == "FADEAWAY" or p.shot_type == "POST FADE":
			p.vel = -p.hoop_dir() * 2.4
	var holding: bool = stick_on if p.shot_by_stick else inp.shoot
	var let_go := false
	if p.tap_release:
		let_go = shoot_edge or (stick_on and not p.shot_by_stick)
	else:
		let_go = not holding
	if not p.shot_released and let_go and not p.shot_jumped and p.state_t < FAKE_TIME and not (p.shot_type in NO_FAKE):
		_pump_fake()
		return
	if not p.shot_released and let_go and not p.shot_jumped and p.shot_type in NO_FAKE:
		let_go = false       # committed: the release lands when the feet leave the floor
		if p.state_t >= jt - 0.01:
			let_go = true
	if not p.shot_released and (let_go or p.shot_fill >= 1.0):
		p.shot_released = true
		p.release_t = p.state_t
		p.spin_angle = 0.0
		var at: Vector3 = p.held_ball_world()
		p.game.release_shot(p, p.shot_fill)
		# a dunk thrown down at the rim: grab it and hang
		var rim: Vector3 = p.game.hoop_of(p.team)
		if p.shot_type in Player.DUNKS and p.jump_y > 0.35 and Vector2(at.x - rim.x, at.z - rim.z).length() < 0.75:
			p.hang_t = HANG_TIME
			p.hang_grip = rim - p.hoop_dir() * Court.RIM_R + Vector3(0.0, 0.02, 0.0)
	if p.shot_released and p.on_ground() and p.state_t - p.release_t > 0.25:
		p.set_state(Player.State.NORMAL)


func _pump_fake() -> void:
	p.set_state(Player.State.NORMAL)
	p.shot_released = false
	p.fake_window = 0.8
	p.last_move = "PUMP FAKE"
	p.last_move_t = 0.0
	p.dribble_phase = 0.0
	p._catch_local = p.ball_local
	p._catch_t = 0.0
	p.game.on_pump_fake(p)


## Where the ball sits at the top of each shot, in local space.
func set_point() -> Vector3:
	var h := p.shot_hand
	match p.shot_type:
		"LAYUP", "HOP LAYUP", "POST LAYUP", "DROP STEP", "STEP THROUGH":
			return Vector3(0.18 * h, 2.08, 0.42)
		"DUNK", "POST DUNK", "ALLEY-OOP":
			return Vector3(0.1 * h, 2.32, 0.5)
		"FLOATER":
			return Vector3(0.14 * h, 2.02, 0.34)
		"HOOK", "POST HOOK":
			return Vector3(0.5 * h, 2.2, -0.02)
	var cj := p.custom_jumper()
	if not cj.is_empty():
		return cj["ball_release"]
	return Vector3(0.1, 1.98, 0.18)
