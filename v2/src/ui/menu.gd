class_name Menu
extends Control
## Title screen: pick the two line-ups and the game settings, then play.
## Works with the keyboard or a gamepad.

signal start_game(home: String, away: String, minutes: float, difficulty: float, zone: bool, online: bool)
signal join_game                    # open the online join screen

const KINDS := ["T", "M", "L"]
const MINUTES := [1.0, 2.0, 3.0, 5.0, 8.0]
const DIFFS := [["ROOKIE", 0.7], ["PRO", 1.0], ["ALL-STAR", 1.25]]

var home := ["T", "T", "M", "M", "L"]
var away := ["T", "T", "M", "M", "L"]
var min_i := 2
var diff_i := 1
var zone := false
var row := 0
var col := 0
var help := false
var status := ""
var _font: Font
var _prev := {}
var _t := 0.0


func _ready() -> void:
	set_anchors_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_font = ThemeDB.fallback_font


func open() -> void:
	visible = true
	_prev.clear()
	_t = 0.0


func _pressed(name: String, now: bool) -> bool:
	var was: bool = _prev.get(name, true)
	_prev[name] = now
	return now and not was


func _process(dt: float) -> void:
	if not visible:
		return
	_t += dt
	size = get_viewport_rect().size
	var up := Input.is_physical_key_pressed(KEY_UP)
	var down := Input.is_physical_key_pressed(KEY_DOWN)
	var left := Input.is_physical_key_pressed(KEY_LEFT)
	var right := Input.is_physical_key_pressed(KEY_RIGHT)
	var ok := Input.is_physical_key_pressed(KEY_ENTER)
	up = up or Input.is_physical_key_pressed(KEY_W)
	down = down or Input.is_physical_key_pressed(KEY_S)
	left = left or Input.is_physical_key_pressed(KEY_A)
	right = right or Input.is_physical_key_pressed(KEY_D)
	ok = ok or Input.is_physical_key_pressed(KEY_SPACE)
	var back := Input.is_physical_key_pressed(KEY_ESCAPE)
	for dev in Input.get_connected_joypads():
		var ly := Input.get_joy_axis(dev, JOY_AXIS_LEFT_Y)
		var lx := Input.get_joy_axis(dev, JOY_AXIS_LEFT_X)
		up = up or ly < -0.6 or Input.is_joy_button_pressed(dev, JOY_BUTTON_DPAD_UP)
		down = down or ly > 0.6 or Input.is_joy_button_pressed(dev, JOY_BUTTON_DPAD_DOWN)
		left = left or lx < -0.6 or Input.is_joy_button_pressed(dev, JOY_BUTTON_DPAD_LEFT)
		right = right or lx > 0.6 or Input.is_joy_button_pressed(dev, JOY_BUTTON_DPAD_RIGHT)
		ok = ok or Input.is_joy_button_pressed(dev, JOY_BUTTON_A) or Input.is_joy_button_pressed(dev, JOY_BUTTON_START)
		back = back or Input.is_joy_button_pressed(dev, JOY_BUTTON_B)
	var e_up := _pressed("up", up)
	var e_down := _pressed("down", down)
	var e_left := _pressed("left", left)
	var e_right := _pressed("right", right)
	var e_ok := _pressed("ok", ok)
	var e_back := _pressed("back", back)
	if _t < 0.3:
		queue_redraw()
		return
	if help:
		if e_ok or e_back:
			help = false
		queue_redraw()
		return
	var rows := 10
	if e_up:
		row = (row + rows - 1) % rows
	if e_down:
		row = (row + 1) % rows
	var dx := (1 if e_right else 0) - (1 if e_left else 0)
	match row:
		0, 1:
			if e_ok:
				status = ""
				start_game.emit("".join(home), "".join(away), MINUTES[min_i], DIFFS[diff_i][1], zone, row == 1)
		2:
			if e_ok:
				status = ""
				join_game.emit()
		3, 4:
			var team: Array = home if row == 3 else away
			if dx != 0:
				col = (col + dx + 5) % 5
			if e_ok:
				team[col] = KINDS[(KINDS.find(team[col]) + 1) % 3]
		5:
			if dx != 0 or e_ok:
				min_i = (min_i + (dx if dx != 0 else 1) + MINUTES.size()) % MINUTES.size()
		6:
			if dx != 0 or e_ok:
				diff_i = (diff_i + (dx if dx != 0 else 1) + DIFFS.size()) % DIFFS.size()
		7:
			if dx != 0 or e_ok:
				zone = not zone
		8:
			if e_ok:
				help = true
		9:
			if e_ok:
				get_tree().quit()
	queue_redraw()


func _txt(pos: Vector2, s: String, sz: int, col: Color, align := HORIZONTAL_ALIGNMENT_LEFT, w := 800.0) -> void:
	var p := pos - Vector2(w * 0.5, 0) if align == HORIZONTAL_ALIGNMENT_CENTER else pos
	draw_string_outline(_font, p, s, align, w, sz, maxi(sz / 7, 2), Color(0, 0, 0, 0.8))
	draw_string(_font, p, s, align, w, sz, col)


func _draw() -> void:
	if size.y < 50.0:
		return
	var W := size.x
	var u := size.y / 900.0
	draw_rect(Rect2(0, 0, W, size.y), Color(0.02, 0.03, 0.06, 0.62))
	_txt(Vector2(W * 0.5, 150 * u), "STICK BALL 5v5", int(84 * u), Color.WHITE, HORIZONTAL_ALIGNMENT_CENTER, W)
	if help:
		var y := 250.0 * u
		_txt(Vector2(W * 0.5 - 380 * u, y), "                    KEYBOARD        GAMEPAD", int(18 * u), Color(0.6, 0.7, 0.9))
		for line in HumanInput.help_lines():
			y += 36.0 * u
			_txt(Vector2(W * 0.5 - 380 * u, y), line, int(21 * u), Color(0.92, 0.94, 1.0))
		_txt(Vector2(W * 0.5, y + 70 * u), "Enter / A: back", int(20 * u), Color(0.8, 0.85, 0.9), HORIZONTAL_ALIGNMENT_CENTER, W)
		return
	var labels := ["PLAY", "HOST ONLINE GAME", "JOIN ONLINE GAME", "HOME FIVE", "AWAY FIVE", "QUARTER LENGTH", "DIFFICULTY", "CPU DEFENSE", "CONTROLS", "QUIT"]
	var x := W * 0.5 - 330 * u
	var y2 := 215.0 * u
	for i in labels.size():
		var sel := i == row
		var c := Color(1.0, 0.88, 0.3) if sel else Color(0.85, 0.88, 0.95)
		if sel:
			draw_rect(Rect2(x - 24 * u, y2 - 36 * u, 710 * u, 52 * u), Color(1, 1, 1, 0.08))
		_txt(Vector2(x, y2), labels[i], int(30 * u), c)
		var vx := x + 330 * u
		match i:
			3, 4:
				var team: Array = home if i == 3 else away
				for k in 5:
					var on := sel and k == col
					var bx := vx + k * 70 * u
					draw_rect(Rect2(bx, y2 - 34 * u, 60 * u, 46 * u), Color(0.2, 0.5, 1.0, 0.9) if (i == 3) else Color(0.9, 0.25, 0.2, 0.9))
					if on:
						draw_rect(Rect2(bx, y2 - 34 * u, 60 * u, 46 * u), Color(1, 0.9, 0.3), false, 4 * u)
					_txt(Vector2(bx + 30 * u, y2), team[k], int(28 * u), Color.WHITE, HORIZONTAL_ALIGNMENT_CENTER, 60 * u)
			5:
				_txt(Vector2(vx, y2), "%d MIN" % int(MINUTES[min_i]), int(30 * u), c)
			6:
				_txt(Vector2(vx, y2), DIFFS[diff_i][0], int(30 * u), c)
			7:
				_txt(Vector2(vx, y2), "2-3 ZONE" if zone else "MAN TO MAN", int(30 * u), c)
		y2 += 56.0 * u
	var hint := "Up / Down: choose     Left / Right: change     Enter / A: select"
	if status != "":
		_txt(Vector2(W * 0.5, 185 * u), status, int(22 * u), Color(1.0, 0.8, 0.4), HORIZONTAL_ALIGNMENT_CENTER, W)
	if row == 2:
		hint = "Join a friend's game with their code or address, or pick one found on your network."
	if row == 1:
		hint = "Opens a lobby with codes for your friends. The settings below are used; the CPU plays every spot nobody picks."
	if row == 3 or row == 4:
		var team2: Array = home if row == 3 else away
		var t: Dictionary = Player.TYPES[team2[col]]
		hint = "%s   (Enter / A: change player)" % t["name"]
	_txt(Vector2(W * 0.5, y2 + 40 * u), hint, int(20 * u), Color(0.75, 0.8, 0.9), HORIZONTAL_ALIGNMENT_CENTER, W)
	_txt(Vector2(W * 0.5, y2 + 76 * u), "T = Tiny Tim (small, quick, shooter)    M = Middling Malcolm    L = Lumbering Larry (tall, slow, finisher)",
		int(16 * u), Color(0.6, 0.65, 0.75), HORIZONTAL_ALIGNMENT_CENTER, W)
