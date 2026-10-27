extends RefCounted
## Keyboard and gamepad -> PlayerInput for the local user.
## Movement is camera-relative: up on the stick is "into the screen".

const PlayerInput = preload("res://scripts/player_input.gd")

const S_SHOOTING := 1
const DEADZONE := 0.2

var switch_pressed := false
var _prev := {}


func _edge(id: String, down: bool) -> bool:
	var was: bool = _prev.get(id, false)
	_prev[id] = down
	return down and not was


static func _key(k: Key) -> bool:
	return Input.is_physical_key_pressed(k)


static func _pad(b: JoyButton) -> bool:
	return Input.is_joy_button_pressed(0, b)


func read(p, _g, cam: Camera3D):
	var inp = PlayerInput.new()
	var x := 0.0
	var y := 0.0
	if _key(KEY_D) or _key(KEY_RIGHT):
		x += 1.0
	if _key(KEY_A) or _key(KEY_LEFT):
		x -= 1.0
	if _key(KEY_W) or _key(KEY_UP):
		y += 1.0
	if _key(KEY_S) or _key(KEY_DOWN):
		y -= 1.0
	var stick := Vector2(Input.get_joy_axis(0, JOY_AXIS_LEFT_X), -Input.get_joy_axis(0, JOY_AXIS_LEFT_Y))
	if stick.length() > DEADZONE:
		x += stick.x
		y += stick.y

	var right := cam.global_basis.x
	right.y = 0.0
	right = right.normalized()
	var fwd := -cam.global_basis.z
	fwd.y = 0.0
	fwd = fwd.normalized()
	var m := right * x + fwd * y
	if m.length() > 1.0:
		m = m.normalized()
	inp.move = Vector2(m.x, m.z)

	inp.sprint = _key(KEY_SHIFT) or Input.get_joy_axis(0, JOY_AXIS_TRIGGER_RIGHT) > 0.4
	var shoot_down := _key(KEY_SPACE) or _key(KEY_J) or _pad(JOY_BUTTON_X)
	var shoot_edge := _edge("shoot", shoot_down)
	if p.has_ball() or p.state == S_SHOOTING:
		inp.shoot = shoot_down
	else:
		inp.jump_pressed = shoot_edge
	inp.pass_pressed = _edge("pass", _key(KEY_E) or _key(KEY_K) or _pad(JOY_BUTTON_A))
	inp.steal_pressed = _edge("steal", _key(KEY_F) or _key(KEY_L) or _pad(JOY_BUTTON_B))
	inp.cross_pressed = _edge("cross", _key(KEY_C) or _pad(JOY_BUTTON_Y))
	switch_pressed = _edge("switch", _key(KEY_Q) or _pad(JOY_BUTTON_LEFT_SHOULDER))
	return inp
