extends RefCounted
## Right-stick dribble moves and post moves: reading the stick, starting a
## move and timing it out (a spin waits for the ball to come up into the palm).

const Player = preload("res://scripts/player.gd")

var p: Player


func _init(owner_node: Player) -> void:
	p = owner_node


## Classifies a right-stick tap relative to the ball handler, 2K pro-stick style.
func classify_flick(flick: Vector3) -> String:
	var lat := flick.dot(p.right_vec()) * p.dribble_side     # + toward the ball hand
	var fwd := flick.dot(p.forward_vec())
	if fwd > 0.7:
		return "SPIN"
	if fwd < -0.38 and absf(lat) > 0.38:
		return "BETWEEN THE LEGS" if lat > 0.0 else "BEHIND THE BACK"
	if fwd < -0.7:
		return "STEPBACK"
	return "HESITATION" if lat > 0.0 else "CROSSOVER"


func _begin_move(kind: String) -> void:
	p.move_cd = 0.3
	p.stamina.spend(p.stamina.MOVE_COST)
	p.last_move = kind
	p.last_move_t = 0.0
	match kind:
		"CROSSOVER", "BETWEEN THE LEGS", "BEHIND THE BACK":
			p._cross_queued = true
			p.cross_style = kind
		_:
			p.move_kind = kind
			p.move_t = 0.0
			# a spin is made with the ball in the palm: if it's on its way to
			# the floor the body waits for it to come back up first
			p._spin_wait = 0.0 if kind == "SPIN" or kind == "POST SPIN" else -1.0
			p.game.on_dribble_move(p, kind, Player.MOVES[kind]["ankles"])


func read_dribble_moves(inp, move3: Vector3) -> void:
	var flick := Vector3(inp.stick_flick.x, 0.0, inp.stick_flick.y)
	var busy: bool = p.crossing or p._cross_queued or p.move_kind != "" or p.move_cd > 0.0
	if busy and flick.length() > 0.5:
		# pressed during a move: chain it as soon as this one finishes
		p._buffer_flick = flick
		p._buffer_t = 0.7
		if flick.dot(p.hoop_dir()) < -0.7:
			p._down_tap_t = 0.0
		return
	if p.crossing or p._cross_queued or p.move_kind != "":
		return
	if flick.length() < 0.5 and p._buffer_t > 0.0 and p.move_cd <= 0.0:
		flick = p._buffer_flick
		p._buffer_t = 0.0
	var kind := ""
	if flick.length() > 0.5:
		if flick.dot(p.hoop_dir()) < -0.7:
			p._down_tap_t = 0.0      # half of a rhythm shot
		if p.move_cd <= 0.0:
			kind = classify_flick(flick.normalized())
			# a stepback needs momentum; standing still a down tap just sets up a rhythm shot
			if kind == "STEPBACK" and Vector2(p.vel.x, p.vel.z).length() < 2.0:
				kind = ""
	elif inp.cross_pressed and p.move_cd <= 0.0:
		kind = "CROSSOVER"
	elif move3.length() > 0.5 and move3.dot(p.right_vec()) * p.dribble_side < -0.45:
		# cutting hard toward the off hand switches hands on its own
		p._cross_queued = true
		p.cross_style = "CROSSOVER"
		return
	if kind != "":
		_begin_move(kind)


func post_spin_dir() -> Vector3:
	# spin off the defender toward the baseline side of the rim
	var dirh := p.hoop_dir()
	var base := Vector3(float(p.game.attack_side(p.team)), 0.0, 0.0)
	var d := (dirh + base * 0.6).normalized()
	return d


## Post moves (LT held): face-up pivot, spin, step-away. Shots are handled in
## _start_shot_button / _start_shot_stick.
func read_post_moves(inp, move3: Vector3) -> void:
	if p.move_kind != "" or p.move_cd > 0.0:
		return
	var flick := Vector3(inp.stick_flick.x, 0.0, inp.stick_flick.y)
	var dirh := p.hoop_dir()
	var base := Vector3(float(p.game.attack_side(p.team)), 0.0, 0.0)
	var toward_baseline: bool = move3.length() > 0.6 and move3.normalized().dot(base) > 0.75 and move3.normalized().dot(dirh) < 0.6
	if inp.stick_spin or toward_baseline:
		p.posting = false
		_begin_move("POST SPIN")
		return
	if flick.length() > 0.5:
		var up := flick.dot(dirh)
		if up > 0.6:
			p.posting = false            # pivot and face up the defender
			_begin_move("FACE UP")
		elif up < -0.6 and inp.sprint:
			p.posting = false
			_begin_move("STEP-AWAY")


func update_move_timer(dt: float) -> void:
	if p.move_kind == "":
		return
	var dur: float = Player.MOVES[p.move_kind]["t"]
	if p.move_kind == "SPIN" or p.move_kind == "POST SPIN":
		if p._spin_wait >= 0.0:
			p._spin_wait += dt
			if not p.dribble.ball_in_palm() and p._spin_wait < 0.6:
				return
			p._spin_wait = -1.0
	p.move_t += dt
	if p.move_kind == "SPIN" or p.move_kind == "POST SPIN":
		var k := clampf(p.move_t / dur, 0.0, 1.0)
		p.spin_angle = smoothstep(0.0, 1.0, k) * TAU * -p.dribble_side
	if p.move_t >= dur:
		if p.move_kind == "SPIN" or p.move_kind == "POST SPIN":
			p.spin_angle = 0.0    # same hand all the way round: the ball was pulled with it
		if p.move_kind == "STEPBACK" or p.move_kind == "STEP-AWAY":
			p.step_window = 0.7
		p.move_kind = ""
