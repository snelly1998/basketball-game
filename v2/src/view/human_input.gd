class_name HumanInput
## Reads keyboard and gamepad into an InputFrame. Directions come out in
## world space, turned to match the camera.

const DEAD := 0.22

var frame := InputFrame.new()
var pause_pressed := false
var _p_cam := false
var _p_pause := false


static func help_lines() -> Array[String]:
	return [
		"MOVE           WASD            Left stick",
		"SPRINT         Shift           RT",
		"SHOOT / STEAL  Space           X / Square   (hold, release at the top)",
		"PASS / SWITCH  E               A / Cross",
		"JUMP           Q               Y / Triangle (block, rebound)",
		"DRIBBLE MOVES  Arrow keys      Right stick  (sprint + side = hop)",
		"DEFEND STANCE  C               LT",
		"CALL SCREEN    F               B / Circle",
		"CELEBRATE      1-9, 0 / arrows D-pad        (after a green: your unlocked ones)",
		"CAMERA         V               Back / Select",
		"PAUSE          Esc             Start",
	]


func _axis(dev: int, a: int) -> float:
	return Input.get_joy_axis(dev, a)


## `right` and `up` are the world directions of screen-right and screen-up.
func read(right: Vector3, up: Vector3) -> InputFrame:
	var f := frame
	f.clear()
	var mx := 0.0
	var my := 0.0
	if Input.is_physical_key_pressed(KEY_A): mx -= 1.0
	if Input.is_physical_key_pressed(KEY_D): mx += 1.0
	if Input.is_physical_key_pressed(KEY_W): my += 1.0
	if Input.is_physical_key_pressed(KEY_S): my -= 1.0
	var sx := 0.0
	var sy := 0.0
	if Input.is_physical_key_pressed(KEY_LEFT): sx -= 1.0
	if Input.is_physical_key_pressed(KEY_RIGHT): sx += 1.0
	if Input.is_physical_key_pressed(KEY_UP): sy += 1.0
	if Input.is_physical_key_pressed(KEY_DOWN): sy -= 1.0
	f.sprint = Input.is_physical_key_pressed(KEY_SHIFT)
	f.shoot = Input.is_physical_key_pressed(KEY_SPACE)
	f.pass_btn = Input.is_physical_key_pressed(KEY_E)
	f.jump = Input.is_physical_key_pressed(KEY_Q)
	f.stance = Input.is_physical_key_pressed(KEY_C)
	f.screen = Input.is_physical_key_pressed(KEY_F)
	var cel := 0
	for k in 10:
		# keys 1-9 then 0 for the tenth
		if Input.is_physical_key_pressed(KEY_1 + k if k < 9 else KEY_0):
			cel = k + 1
	var cam := Input.is_physical_key_pressed(KEY_V)
	var pause := Input.is_physical_key_pressed(KEY_ESCAPE)
	for dev in Input.get_connected_joypads():
		var lx := _axis(dev, JOY_AXIS_LEFT_X)
		var ly := _axis(dev, JOY_AXIS_LEFT_Y)
		if Vector2(lx, ly).length() > DEAD:
			mx += lx
			my -= ly
		var rx := _axis(dev, JOY_AXIS_RIGHT_X)
		var ry := _axis(dev, JOY_AXIS_RIGHT_Y)
		if Vector2(rx, ry).length() > 0.5:
			sx += rx
			sy -= ry
		f.sprint = f.sprint or _axis(dev, JOY_AXIS_TRIGGER_RIGHT) > 0.3
		f.stance = f.stance or _axis(dev, JOY_AXIS_TRIGGER_LEFT) > 0.3
		f.shoot = f.shoot or Input.is_joy_button_pressed(dev, JOY_BUTTON_X)
		f.pass_btn = f.pass_btn or Input.is_joy_button_pressed(dev, JOY_BUTTON_A)
		f.jump = f.jump or Input.is_joy_button_pressed(dev, JOY_BUTTON_Y)
		f.screen = f.screen or Input.is_joy_button_pressed(dev, JOY_BUTTON_B)
		cam = cam or Input.is_joy_button_pressed(dev, JOY_BUTTON_BACK)
		var pads := [JOY_BUTTON_DPAD_UP, JOY_BUTTON_DPAD_RIGHT, JOY_BUTTON_DPAD_DOWN, JOY_BUTTON_DPAD_LEFT]
		for k in 4:
			if Input.is_joy_button_pressed(dev, pads[k]):
				cel = k + 1
		pause = pause or Input.is_joy_button_pressed(dev, JOY_BUTTON_START)
	var mv := Vector2(mx, my)
	if mv.length() > 1.0:
		mv = mv.normalized()
	f.move = right * mv.x + up * mv.y
	var st := Vector2(sx, sy)
	if st.length() > 1.0:
		st = st.normalized()
	f.stick = right * st.x + up * st.y
	# a flick of the arrows or right stick also picks a celebration
	# (the player only uses it in the moments after a green)
	if cel == 0 and st.length() > 0.6:
		if absf(st.y) >= absf(st.x):
			cel = 1 if st.y > 0.0 else 3
		else:
			cel = 2 if st.x > 0.0 else 4
	f.celebrate = cel
	f.steal = f.shoot
	f.switch_btn = f.pass_btn
	f.cam_toggle = cam and not _p_cam
	_p_cam = cam
	pause_pressed = pause and not _p_pause
	_p_pause = pause
	return f
