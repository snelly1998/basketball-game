extends Control
## Before tip-off: fill your five from three body types, any mix (two Larrys,
## two Malcolms and a Tim is fine). Up/down picks a spot, left/right changes
## who plays it, Enter / Space / A starts. Mouse: click a spot to cycle it.

signal done(home: Array)

const Player = preload("res://scripts/player.gd")
const CreatorMenu = preload("res://scripts/creator/creator_menu.gd")
const ORDER := ["tim", "malcolm", "larry"]
const ROLES := ["PG", "SG", "SF", "PF", "C"]

const C_BG := Color(0.03, 0.035, 0.05, 0.94)
const C_PANEL := Color(0.09, 0.1, 0.14)
const C_SEL := Color(0.16, 0.2, 0.3)
const C_TEXT := Color(0.95, 0.96, 0.98)
const C_DIM := Color(0.62, 0.66, 0.74)
const C_HOME := Color(0.29, 0.55, 1.0)
const C_GREEN := Color(0.2, 0.92, 0.42)

var picks := ["tim", "malcolm", "malcolm", "malcolm", "larry"]
var sel := 0
var font: Font
var _held := {}
var _rows: Array[Rect2] = []
var _start_rect := Rect2()
var _create_rect := Rect2()
var _creator: Control = null


func _ready() -> void:
	font = ThemeDB.fallback_font
	set_anchors_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP


func _pressed(name: String, down: bool) -> bool:
	var was: bool = _held.get(name, false)
	_held[name] = down
	return down and not was


func _process(_d: float) -> void:
	size = get_viewport_rect().size
	if _creator != null:
		_held.clear()
		return
	var up := Input.is_physical_key_pressed(KEY_UP) or Input.is_physical_key_pressed(KEY_W) or Input.is_joy_button_pressed(0, JOY_BUTTON_DPAD_UP) or Input.get_joy_axis(0, JOY_AXIS_LEFT_Y) < -0.6
	var dn := Input.is_physical_key_pressed(KEY_DOWN) or Input.is_physical_key_pressed(KEY_S) or Input.is_joy_button_pressed(0, JOY_BUTTON_DPAD_DOWN) or Input.get_joy_axis(0, JOY_AXIS_LEFT_Y) > 0.6
	var lf := Input.is_physical_key_pressed(KEY_LEFT) or Input.is_physical_key_pressed(KEY_A) or Input.is_joy_button_pressed(0, JOY_BUTTON_DPAD_LEFT) or Input.get_joy_axis(0, JOY_AXIS_LEFT_X) < -0.6
	var rt := Input.is_physical_key_pressed(KEY_RIGHT) or Input.is_physical_key_pressed(KEY_D) or Input.is_joy_button_pressed(0, JOY_BUTTON_DPAD_RIGHT) or Input.get_joy_axis(0, JOY_AXIS_LEFT_X) > 0.6
	var go := Input.is_physical_key_pressed(KEY_ENTER) or Input.is_physical_key_pressed(KEY_SPACE) or Input.is_joy_button_pressed(0, JOY_BUTTON_A) or Input.is_joy_button_pressed(0, JOY_BUTTON_START)
	if _pressed("up", up):
		sel = (sel + 4) % 5
	if _pressed("dn", dn):
		sel = (sel + 1) % 5
	if _pressed("lf", lf):
		_cycle(sel, -1)
	if _pressed("rt", rt):
		_cycle(sel, 1)
	if _pressed("go", go):
		_start()
	if _pressed("create", Input.is_physical_key_pressed(KEY_C) or Input.is_joy_button_pressed(0, JOY_BUTTON_Y)):
		_open_creator()
	queue_redraw()


## Create a move / create a jumpshot, over the picker until it's closed.
func _open_creator() -> void:
	_creator = CreatorMenu.new()
	add_child(_creator)
	_creator.closed.connect(func(): _creator = null)


func _cycle(i: int, d: int) -> void:
	picks[i] = ORDER[(ORDER.find(picks[i]) + d + ORDER.size()) % ORDER.size()]


func _start() -> void:
	done.emit(picks.duplicate())
	queue_free()


func _gui_input(e: InputEvent) -> void:
	if _creator != null:
		return
	if e is InputEventMouseButton and e.pressed and e.button_index == MOUSE_BUTTON_LEFT:
		if _create_rect.has_point(e.position):
			_open_creator()
			return
		for i in _rows.size():
			if _rows[i].has_point(e.position):
				sel = i
				_cycle(i, -1 if e.position.x < _rows[i].position.x + _rows[i].size.x * 0.35 else 1)
		if _start_rect.has_point(e.position):
			_start()


func _text(pos: Vector2, s: String, sz: int, col: Color, align := HORIZONTAL_ALIGNMENT_LEFT, w := -1.0) -> void:
	draw_string(font, pos, s, align, w, sz, col)


## A little stick figure at the body's height and reach, standing on (x, floor).
func _figure(x: float, floor_y: float, b: Dictionary, col: Color) -> void:
	var k: float = 34.0 * b["size"]
	var arm: float = b["arm"]
	var hip := Vector2(x, floor_y - 0.94 * k)
	var neck := hip + Vector2(0, -0.6 * k)
	var head := neck + Vector2(0, -0.16 * k)
	for s in [-1.0, 1.0]:
		draw_line(hip, Vector2(x + s * 0.16 * k, floor_y), col, 3.0)
		draw_line(neck, neck + Vector2(s * 0.5 * arm * k, 0.25 * k), col, 3.0)
	draw_line(hip, neck, col, 3.0)
	draw_circle(head, 0.12 * k, col)


func _bar(pos: Vector2, label: String, v: float) -> void:
	_text(pos + Vector2(0, 12), label, 13, C_DIM)
	draw_rect(Rect2(pos + Vector2(70, 2), Vector2(110, 10)), C_PANEL.lightened(0.15))
	draw_rect(Rect2(pos + Vector2(70, 2), Vector2(110 * clampf(v, 0.0, 1.0), 10)), C_GREEN)


func _draw() -> void:
	draw_rect(Rect2(Vector2.ZERO, size), C_BG)
	var w := minf(size.x - 32.0, 760.0)
	var x0 := (size.x - w) * 0.5
	var y := maxf(40.0, size.y * 0.5 - 300.0)
	_text(Vector2(x0, y + 34), "PICK YOUR FIVE", 36, C_TEXT)
	_text(Vector2(x0, y + 62), "Up / down picks a spot, left / right changes who plays it. Any mix is fine.", 15, C_DIM)
	y += 90.0
	_rows.clear()
	for i in 5:
		var b: Dictionary = Player.BODIES[picks[i]]
		var r := Rect2(x0, y, w, 78)
		_rows.append(r)
		var sb := StyleBoxFlat.new()
		sb.bg_color = C_SEL if i == sel else C_PANEL
		sb.set_corner_radius_all(8)
		if i == sel:
			sb.border_color = C_HOME
			sb.set_border_width_all(2)
		draw_style_box(sb, r)
		_text(Vector2(x0 + 18, y + 46), ROLES[i], 20, C_DIM)
		_figure(x0 + 100, y + 72, b, C_HOME)
		_text(Vector2(x0 + 150, y + 36), ("<  %s  >" % b["name"]) if i == sel else b["name"], 24, C_TEXT)
		_text(Vector2(x0 + 150, y + 60), b["blurb"], 14, C_DIM)
		if w > 600.0:
			var bx := x0 + w - 200
			_bar(Vector2(bx, y + 10), "Height", (b["size"] - 0.8) / 0.35)
			_bar(Vector2(bx, y + 30), "Reach", (b["size"] * b["arm"] - 0.8) / 0.55)
			_bar(Vector2(bx, y + 50), "Speed", (b["speed"] - 0.8) / 0.35)
		y += 86.0
	y += 10.0
	_start_rect = Rect2(x0 + w - 220, y, 220, 50)
	var sb2 := StyleBoxFlat.new()
	sb2.bg_color = C_HOME
	sb2.set_corner_radius_all(8)
	draw_style_box(sb2, _start_rect)
	_text(Vector2(_start_rect.position.x, y + 33), "TIP OFF  (Enter / A)", 18, C_TEXT, HORIZONTAL_ALIGNMENT_CENTER, 220)
	_create_rect = Rect2(x0, y, 330, 50)
	var sb3 := StyleBoxFlat.new()
	sb3.bg_color = C_PANEL
	sb3.border_color = C_HOME
	sb3.set_border_width_all(2)
	sb3.set_corner_radius_all(8)
	draw_style_box(sb3, _create_rect)
	_text(Vector2(x0, y + 33), "CREATE A MOVE / JUMPSHOT  (C / Y)", 16, C_TEXT, HORIZONTAL_ALIGNMENT_CENTER, 330)
	_text(Vector2(x0, y + 76), "The CPU picks a mix too.", 15, C_DIM)
