extends RefCounted
## Keyboard and gamepad -> PlayerInput for the local user, laid out like 2K.
## Movement and the dribble stick are camera-relative: up is "into the screen".
##
##   Gamepad (Xbox / PlayStation)          Keyboard
##   Left stick   move                     WASD
##   Right stick  dribble moves            Arrow keys
##   RT / R2      sprint                   Shift
##   X / Square   shoot (hold) / steal     J or Space
##   A / Cross    pass / switch player     K or E
##   B / Circle   call screen (hold)       L
##   Y / Triangle jump, block, rebound     I (Space also jumps on defence)
##   LB / L1      switch player            Q

const PlayerInput = preload("res://scripts/player_input.gd")

const S_SHOOTING := 1
const DEADZONE := 0.2
const FLICK_ON := 0.75
const FLICK_OFF := 0.3
const FLICK_SETTLE := 2       # ticks to wait so keyboard diagonals register

var switch_pressed := false
var _prev := {}
var _stick_armed := true
var _flick_wait := -1


func _edge(id: String, down: bool) -> bool:
	var was: bool = _prev.get(id, false)
	_prev[id] = down
	return down and not was


static func _key(k: Key) -> bool:
	return Input.is_physical_key_pressed(k)


static func _pad(b: JoyButton) -> bool:
	return Input.is_joy_button_pressed(0, b)


static func _to_world(v: Vector2, cam: Camera3D) -> Vector2:
	var right := cam.global_basis.x
	right.y = 0.0
	right = right.normalized()
	var fwd := -cam.global_basis.z
	fwd.y = 0.0
	fwd = fwd.normalized()
	var m := right * v.x + fwd * v.y
	if m.length() > 1.0:
		m = m.normalized()
	return Vector2(m.x, m.z)


func read(p, _g, cam: Camera3D):
	var inp = PlayerInput.new()

	# left stick / WASD
	var mv := Vector2.ZERO
	if _key(KEY_D):
		mv.x += 1.0
	if _key(KEY_A):
		mv.x -= 1.0
	if _key(KEY_W):
		mv.y += 1.0
	if _key(KEY_S):
		mv.y -= 1.0
	var ls := Vector2(Input.get_joy_axis(0, JOY_AXIS_LEFT_X), -Input.get_joy_axis(0, JOY_AXIS_LEFT_Y))
	if ls.length() > DEADZONE:
		mv += ls
	inp.move = _to_world(mv, cam)

	# right stick / arrows: a flick from centre is one dribble move
	var rs := Vector2.ZERO
	if _key(KEY_RIGHT):
		rs.x += 1.0
	if _key(KEY_LEFT):
		rs.x -= 1.0
	if _key(KEY_UP):
		rs.y += 1.0
	if _key(KEY_DOWN):
		rs.y -= 1.0
	var pad_rs := Vector2(Input.get_joy_axis(0, JOY_AXIS_RIGHT_X), -Input.get_joy_axis(0, JOY_AXIS_RIGHT_Y))
	if pad_rs.length() > rs.length():
		rs = pad_rs
	if rs.length() < FLICK_OFF:
		_stick_armed = true
	elif rs.length() > FLICK_ON and _stick_armed:
		_stick_armed = false
		_flick_wait = FLICK_SETTLE
	if _flick_wait >= 0:
		_flick_wait -= 1
		if _flick_wait < 0 and rs.length() > FLICK_OFF:
			inp.stick_flick = _to_world(rs.normalized(), cam).normalized()

	inp.sprint = _key(KEY_SHIFT) or Input.get_joy_axis(0, JOY_AXIS_TRIGGER_RIGHT) > 0.4

	var offence: bool = p.has_ball() or p.state == S_SHOOTING
	var square := _key(KEY_J) or _key(KEY_SPACE) or _pad(JOY_BUTTON_X)
	var cross := _key(KEY_K) or _key(KEY_E) or _pad(JOY_BUTTON_A)
	var circle := _key(KEY_L) or _pad(JOY_BUTTON_B)
	var triangle := _key(KEY_I) or _pad(JOY_BUTTON_Y)
	var square_edge := _edge("square", square)
	var cross_edge := _edge("cross", cross)
	var tri_edge := _edge("triangle", triangle)
	var space_edge := _edge("space", _key(KEY_SPACE))

	if offence:
		inp.shoot = square
		inp.pass_pressed = cross_edge
		inp.screen = circle
	else:
		inp.steal_pressed = (square_edge and not _key(KEY_SPACE)) or _edge("f", _key(KEY_F))
		inp.jump_pressed = tri_edge or space_edge
	inp.cross_pressed = _edge("c", _key(KEY_C))
	switch_pressed = _edge("switch", _key(KEY_Q) or _pad(JOY_BUTTON_LEFT_SHOULDER)) or (cross_edge and not offence)
	return inp
