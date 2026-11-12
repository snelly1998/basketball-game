extends Control
## Create a move / create a jumpshot: set the keyframes of a dribble move
## (the hips, the lean, the one step) or the frames of a jumpshot (the arm
## at the dip, set point, release and follow-through, the legs and timing),
## watch it on a stick figure from behind, the side and above, and save it.
## Every change is checked by realism.gd; a move that a real body can't do
## lists why and can't be saved. Saved ones are equipped for your team.
##
## Keys: up / down picks a row, left / right changes it (hold Shift for big
## steps), Enter / A presses a button, Esc / B goes back, Space pauses the
## preview. Mouse: click the left or right half of a row, or scroll on it.

signal closed

const Realism = preload("res://scripts/creator/realism.gd")
const Store = preload("res://scripts/creator/anim_store.gd")

const C_BG := Color(0.03, 0.035, 0.05, 0.98)
const C_PANEL := Color(0.09, 0.1, 0.14)
const C_SEL := Color(0.16, 0.2, 0.3)
const C_TEXT := Color(0.95, 0.96, 0.98)
const C_DIM := Color(0.62, 0.66, 0.74)
const C_HOME := Color(0.29, 0.55, 1.0)
const C_GREEN := Color(0.2, 0.92, 0.42)
const C_RED := Color(1.0, 0.36, 0.32)
const C_BALL := Color(1.0, 0.55, 0.15)
const ROW_H := 32.0

enum Screen { HOME, MOVE, SHOT }
const FRAME_NAMES := {"dip": "Dip", "set": "Set point", "release": "Release", "follow": "Follow-through"}

var data := {}
var screen: int = Screen.HOME
var sel := 0
var font: Font
var cur := {}                 # the move or jumpshot being edited
var _orig_name := ""          # its name when opened (saving over it replaces it)
var key_i := 1                # selected keyframe
var frame_i := 1              # selected jumpshot frame
var problems := []
var _dirty := true
var _held := {}
var _repeat_t := 0.0
var _rows: Array = []
var _row_rects: Array[Rect2] = []
var _hover := -1
var _anim_t := 0.0
var _paused := false
var _hold_t := 0.0            # after an edit the preview holds on the edited frame
var _note := ""
var _note_t := 0.0
var _name_edit: LineEdit


func _ready() -> void:
	font = ThemeDB.fallback_font
	set_anchors_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP
	data = Store.load_all()
	_name_edit = LineEdit.new()
	_name_edit.visible = false
	_name_edit.max_length = 24
	_name_edit.add_theme_font_size_override("font_size", 17)
	_name_edit.text_changed.connect(func(t): cur["name"] = t; _dirty = true)
	_name_edit.text_submitted.connect(func(_t): _name_edit.release_focus())
	add_child(_name_edit)


# ---------------------------------------------------------------- input

func _pressed(name: String, down: bool) -> bool:
	var was: bool = _held.get(name, false)
	_held[name] = down
	return down and not was


func _key(k: Key) -> bool:
	return Input.is_physical_key_pressed(k)


func _process(dt: float) -> void:
	size = get_viewport_rect().size
	_anim_t += 0.0 if _paused or _hold_t > 0.0 else dt
	_hold_t = maxf(0.0, _hold_t - dt)
	_note_t = maxf(0.0, _note_t - dt)
	if _dirty:
		_dirty = false
		problems = Realism.check_move(cur) if screen == Screen.MOVE else (Realism.check_shot(cur) if screen == Screen.SHOT else [])
	_rows = _build_rows()
	sel = clampi(sel, 0, maxi(_rows.size() - 1, 0))
	var typing := _name_edit.has_focus()
	var joy_y := Input.get_joy_axis(0, JOY_AXIS_LEFT_Y)
	var joy_x := Input.get_joy_axis(0, JOY_AXIS_LEFT_X)
	var up := _key(KEY_UP) or Input.is_joy_button_pressed(0, JOY_BUTTON_DPAD_UP) or joy_y < -0.6
	var dn := _key(KEY_DOWN) or Input.is_joy_button_pressed(0, JOY_BUTTON_DPAD_DOWN) or joy_y > 0.6
	var lf := _key(KEY_LEFT) or Input.is_joy_button_pressed(0, JOY_BUTTON_DPAD_LEFT) or joy_x < -0.6
	var rt := _key(KEY_RIGHT) or Input.is_joy_button_pressed(0, JOY_BUTTON_DPAD_RIGHT) or joy_x > 0.6
	var go := _key(KEY_ENTER) or _key(KEY_KP_ENTER) or Input.is_joy_button_pressed(0, JOY_BUTTON_A)
	var back := _key(KEY_ESCAPE) or Input.is_joy_button_pressed(0, JOY_BUTTON_B)
	var big := _key(KEY_SHIFT) or Input.is_joy_button_pressed(0, JOY_BUTTON_RIGHT_SHOULDER)
	if typing:
		_held.clear()
		if back:
			_name_edit.release_focus()
		return
	if _pressed("up", up):
		sel = (sel + _rows.size() - 1) % _rows.size()
	if _pressed("dn", dn):
		sel = (sel + 1) % _rows.size()
	# left / right repeat while held
	var l_edge := _pressed("lf", lf)
	var r_edge := _pressed("rt", rt)
	if lf or rt:
		_repeat_t += dt
	else:
		_repeat_t = 0.0
	var rep := _repeat_t > 0.35 and fmod(_repeat_t, 0.06) < dt
	if l_edge or (lf and rep):
		_adjust(sel, -1, big)
	if r_edge or (rt and rep):
		_adjust(sel, 1, big)
	if _pressed("go", go):
		_activate(sel)
	if _pressed("back", back):
		_go_back()
	if _pressed("space", _key(KEY_SPACE)):
		_paused = not _paused
	if screen == Screen.HOME:
		if _pressed("equip", _key(KEY_E) or Input.is_joy_button_pressed(0, JOY_BUTTON_X)):
			_equip(sel)
		if _pressed("del", _key(KEY_DELETE) or _key(KEY_X) or Input.is_joy_button_pressed(0, JOY_BUTTON_Y)):
			_delete(sel)
	queue_redraw()


func _gui_input(e: InputEvent) -> void:
	if e is InputEventMouseMotion:
		_hover = _row_at(e.position)
	if e is InputEventMouseButton and e.pressed:
		var i := _row_at(e.position)
		if i < 0:
			if _name_edit.has_focus():
				_name_edit.release_focus()
			return
		sel = i
		var r: Rect2 = _row_rects[i]
		var row: Dictionary = _rows[i]
		if e.button_index == MOUSE_BUTTON_WHEEL_UP:
			_adjust(i, 1, e.shift_pressed)
		elif e.button_index == MOUSE_BUTTON_WHEEL_DOWN:
			_adjust(i, -1, e.shift_pressed)
		elif e.button_index == MOUSE_BUTTON_LEFT:
			if row.get("kind", "") == "item":
				# [edit] [equip] [delete] on a saved move
				var x: float = e.position.x - r.position.x
				if x > r.size.x - 70.0:
					_delete(i)
				elif x > r.size.x - 160.0:
					_equip(i)
				else:
					_activate(i)
			elif row.get("kind", "") in ["value", "choice"]:
				_adjust(i, -1 if e.position.x < r.position.x + r.size.x * 0.62 else 1, e.shift_pressed)
			else:
				_activate(i)


func _row_at(pos: Vector2) -> int:
	for i in _row_rects.size():
		if _row_rects[i].has_point(pos):
			return i
	return -1


# ---------------------------------------------------------------- rows

## The rows on this screen. value rows change by step with left / right.
func _build_rows() -> Array:
	var out := []
	match screen:
		Screen.HOME:
			out.append({"kind": "button", "label": "+  Create a dribble move", "do": func(): _open_move(Store.new_move("CROSSOVER"))})
			out.append({"kind": "button", "label": "+  Create a jumpshot", "do": func(): _open_shot(Store.new_shot())})
			for m in data["moves"]:
				out.append({"kind": "item", "item": m, "slot": m["base"]})
			for s in data["jumpshots"]:
				out.append({"kind": "item", "item": s, "slot": Store.JUMPSHOT})
			out.append({"kind": "button", "label": "Done", "do": func(): _close()})
		Screen.MOVE:
			out.append({"kind": "name", "label": "Name"})
			out.append({"kind": "choice", "label": "Base move", "text": cur["base"], "step": func(d):
				var i: int = (Store.BASES.find(cur["base"]) + d + Store.BASES.size()) % Store.BASES.size()
				var nm: String = cur["name"]
				cur = Store.new_move(Store.BASES[i])
				cur["name"] = nm
				key_i = 1})
			if cur["base"] == "HESITATION":
				out.append(_val("Length", "duration", 0.05, "%.2f s"))
			else:
				out.append({"kind": "info", "label": "Length", "text": "set by the dribble (%.2f s)" % Realism.move_time(cur)})
			var keys: Array = cur["keys"]
			key_i = clampi(key_i, 0, keys.size() - 1)
			out.append({"kind": "choice", "label": "Keyframe", "text": "%d of %d" % [key_i + 1, keys.size()], "step": func(d):
				key_i = clampi(key_i + d, 0, keys.size() - 1)
				_hold_t = 1.6})
			var k: Dictionary = keys[key_i]
			var ends := key_i == 0 or key_i == keys.size() - 1
			if ends:
				out.append({"kind": "info", "label": "  Time in move", "text": "start" if key_i == 0 else "end"})
			else:
				out.append(_val("  Time in move", "u", 0.02, "%.0f%%", k, 100.0))
			out.append(_val("  Hips across", "shift", 0.01, "%+.0f cm", k, 100.0, "toward the ball hand +"))
			out.append(_val("  Sink", "sink", 0.01, "%+.0f cm", k, 100.0))
			out.append(_val("  Hips forward", "fwd", 0.01, "%+.0f cm", k, 100.0))
			out.append(_val("  Lean forward", "lean", 1.0, "%+.0f°", k))
			out.append(_val("  Lean to the side", "tilt", 1.0, "%+.0f°", k, 1.0, "toward the ball hand +"))
			out.append({"kind": "button", "label": "  Add a keyframe after this one", "do": func(): _add_key()})
			if not ends:
				out.append({"kind": "button", "label": "  Delete this keyframe", "do": func(): _del_key()})
			var st: Dictionary = cur["step"]
			out.append({"kind": "choice", "label": "Step", "text": "on" if st["on"] else "off", "step": func(_d): st["on"] = not st["on"]})
			if st["on"]:
				out.append(_val("  Foot lifts", "u0", 0.02, "%.0f%%", st, 100.0))
				out.append(_val("  Foot lands", "u1", 0.02, "%.0f%%", st, 100.0))
				out.append(_val("  Foot lands, out from the middle", "side", 0.01, "%.0f cm", st, -100.0))
				out.append(_val("  Step forward", "fwd", 0.01, "%+.0f cm", st, 100.0))
			out.append({"kind": "button", "label": "Save and equip", "do": func(): _save()})
			out.append({"kind": "button", "label": "Back", "do": func(): _go_back()})
		Screen.SHOT:
			out.append({"kind": "name", "label": "Name"})
			var f: String = Realism.SHOT_FRAMES[frame_i]
			out.append({"kind": "choice", "label": "Frame", "text": FRAME_NAMES[f], "step": func(d):
				frame_i = (frame_i + d + 4) % 4
				_hold_t = 1.6})
			var fa: Dictionary = cur["frames"][f]
			out.append(_val("  Shoulder (arm raised)", "elev", 1.0, "%.0f°", fa))
			out.append(_val("  Elbow bend", "elbow", 1.0, "%.0f°", fa))
			out.append(_val("  Elbow flare", "flare", 1.0, "%+.0f°", fa))
			out.append(_val("Gather", "gather", 0.01, "%.2f s"))
			out.append({"kind": "value", "label": "Jump", "step": func(d): cur["jump"] = snappedf(float(cur["jump"]) + d * 0.05, 0.01),
				"text": "%.0f cm" % (pow(float(cur["jump"]), 2.0) / (2.0 * Realism.G) * 100.0)})
			out.append(_val("Release point", "release_at", 0.05, "%.0f%% of the way up", cur, 100.0))
			out.append(_val("Knee dip", "knee_dip", 1.0, "%.0f°"))
			out.append(_val("Feet apart", "base_width", 0.01, "%.0f cm", cur, 100.0))
			out.append(_val("Leg kick", "kick", 1.0, "%.0f°"))
			out.append({"kind": "button", "label": "Save and equip", "do": func(): _save()})
			out.append({"kind": "button", "label": "Back", "do": func(): _go_back()})
	return out


## A number row: field in dict d, shown multiplied by show_k.
func _val(label: String, field: String, step: float, fmt: String, d: Dictionary = {}, show_k := 1.0, hint := "") -> Dictionary:
	var dd: Dictionary = cur if d.is_empty() else d
	return {"kind": "value", "label": label, "hint": hint, "text": fmt % (float(dd[field]) * show_k),
		"step": func(s): dd[field] = snappedf(float(dd[field]) + s * step, step * 0.5)}


func _adjust(i: int, d: int, big: bool) -> void:
	if i < 0 or i >= _rows.size():
		return
	var row: Dictionary = _rows[i]
	if row.has("step") and row["kind"] in ["value", "choice"]:
		var n := 5 if big and row["kind"] == "value" else 1
		row["step"].call(d * n)
		if screen == Screen.MOVE and row["kind"] == "value" and not row["label"].begins_with("Length"):
			_hold_t = 1.6
		if screen == Screen.SHOT:
			_hold_t = 1.6
		_dirty = true


func _activate(i: int) -> void:
	if i < 0 or i >= _rows.size():
		return
	var row: Dictionary = _rows[i]
	match row["kind"]:
		"button":
			row["do"].call()
			_dirty = true
		"item":
			var it: Dictionary = row["item"]
			if it["type"] == "move":
				_open_move(it.duplicate(true))
			else:
				_open_shot(it.duplicate(true))
		"name":
			_name_edit.grab_focus()
		"choice":
			_adjust(i, 1, false)


# ---------------------------------------------------------------- actions

func _open_move(mv: Dictionary) -> void:
	cur = mv
	_orig_name = mv["name"] if not Store.find(data["moves"], mv["name"]).is_empty() else ""
	screen = Screen.MOVE
	sel = 0
	key_i = 1
	_name_edit.text = cur["name"]
	_dirty = true


func _open_shot(js: Dictionary) -> void:
	cur = js
	_orig_name = js["name"] if not Store.find(data["jumpshots"], js["name"]).is_empty() else ""
	screen = Screen.SHOT
	sel = 0
	frame_i = 1
	_name_edit.text = cur["name"]
	_dirty = true


func _add_key() -> void:
	var keys: Array = cur["keys"]
	if keys.size() >= 6:
		_say("Six keyframes is the most a move can have.")
		return
	var i := mini(key_i, keys.size() - 2)
	var a: Dictionary = keys[i]
	var b: Dictionary = keys[i + 1]
	var nk := {}
	for f in a:
		nk[f] = (float(a[f]) + float(b[f])) * 0.5
	nk["u"] = snappedf(nk["u"], 0.01)
	keys.insert(i + 1, nk)
	key_i = i + 1


func _del_key() -> void:
	var keys: Array = cur["keys"]
	if key_i > 0 and key_i < keys.size() - 1 and keys.size() > 2:
		keys.remove_at(key_i)
		key_i = mini(key_i, keys.size() - 2)


func _save() -> void:
	problems = Realism.check_move(cur) if screen == Screen.MOVE else Realism.check_shot(cur)
	if not problems.is_empty():
		_say("Not realistic yet: fix the %d problem%s listed first." % [problems.size(), "" if problems.size() == 1 else "s"])
		return
	var nm := String(cur["name"]).strip_edges()
	if nm == "":
		_say("Give it a name first.")
		return
	cur["name"] = nm
	var list: Array = data["moves"] if screen == Screen.MOVE else data["jumpshots"]
	var same := Store.find(list, nm)
	if not same.is_empty() and nm != _orig_name:
		_say("You already have one called \"%s\"." % nm)
		return
	var old := Store.find(list, _orig_name)
	if not old.is_empty():
		list.erase(old)
	list.append(cur.duplicate(true))
	var slot: String = cur["base"] if screen == Screen.MOVE else Store.JUMPSHOT
	data["equipped"][slot] = nm
	if not Store.save_all(data):
		_say("Couldn't write the save file.")
		return
	_orig_name = nm
	_say("Saved and equipped: %s." % nm)
	screen = Screen.HOME
	sel = 0


func _equip(i: int) -> void:
	if i < 0 or i >= _rows.size() or _rows[i]["kind"] != "item":
		return
	var row: Dictionary = _rows[i]
	var nm: String = row["item"]["name"]
	if data["equipped"].get(row["slot"], "") == nm:
		data["equipped"].erase(row["slot"])
		_say("%s unequipped: back to the stock %s." % [nm, row["slot"].to_lower()])
	else:
		data["equipped"][row["slot"]] = nm
		_say("%s equipped for your team." % nm)
	Store.save_all(data)


func _delete(i: int) -> void:
	if i < 0 or i >= _rows.size() or _rows[i]["kind"] != "item":
		return
	var row: Dictionary = _rows[i]
	var it: Dictionary = row["item"]
	(data["moves"] if it["type"] == "move" else data["jumpshots"]).erase(it)
	if data["equipped"].get(row["slot"], "") == it["name"]:
		data["equipped"].erase(row["slot"])
	Store.save_all(data)
	_say("Deleted %s." % it["name"])


func _go_back() -> void:
	if screen == Screen.HOME:
		_close()
	else:
		screen = Screen.HOME
		sel = 0
		_name_edit.visible = false


func _close() -> void:
	closed.emit()
	queue_free()


func _say(s: String) -> void:
	_note = s
	_note_t = 3.5


# ---------------------------------------------------------------- drawing

func _text(pos: Vector2, s: String, sz: int, col: Color, align := HORIZONTAL_ALIGNMENT_LEFT, w := -1.0) -> void:
	draw_string(font, pos, s, align, w, sz, col)


func _draw() -> void:
	draw_rect(Rect2(Vector2.ZERO, size), C_BG)
	var x0 := 24.0
	var title: String = ["MY MOVES & JUMPSHOTS", "CREATE A MOVE", "CREATE A JUMPSHOT"][screen]
	_text(Vector2(x0, 50), title, 32, C_TEXT)
	var sub: String = ["Make your own dribble moves and jumpshots. Only moves a real body can do can be saved.",
		"Key the hips, lean and step through the move. Left / right changes a row, Shift for big steps.",
		"Set the shooting arm at each frame, then the legs and timing."][screen]
	_text(Vector2(x0, 76), sub, 15, C_DIM)
	var list_w := clampf(size.x * 0.34, 340.0, 520.0)
	_draw_rows(Rect2(x0, 96, list_w, size.y - 120))
	var px := x0 + list_w + 20.0
	var pr := Rect2(px, 96, size.x - px - 24.0, size.y - 120)
	if screen == Screen.HOME:
		_draw_home_help(pr)
	else:
		_draw_preview(Rect2(pr.position, Vector2(pr.size.x, pr.size.y * 0.62)))
		_draw_problems(Rect2(pr.position + Vector2(0, pr.size.y * 0.62 + 10), Vector2(pr.size.x, pr.size.y * 0.38 - 10)))
	if _note_t > 0.0:
		var w := minf(size.x - 48.0, 720.0)
		var r := Rect2((size.x - w) * 0.5, size.y - 64, w, 44)
		var sb := StyleBoxFlat.new()
		sb.bg_color = C_SEL
		sb.set_corner_radius_all(8)
		draw_style_box(sb, r)
		_text(Vector2(r.position.x, r.position.y + 29), _note, 17, C_TEXT, HORIZONTAL_ALIGNMENT_CENTER, w)


func _draw_rows(area: Rect2) -> void:
	_row_rects.clear()
	var y := area.position.y
	# keep the selected row on screen
	var fit := int(area.size.y / (ROW_H + 4.0))
	var first := clampi(sel - fit + 2, 0, maxi(_rows.size() - fit, 0))
	_name_edit.visible = false
	for i in _rows.size():
		if i < first or i >= first + fit:
			_row_rects.append(Rect2())
			continue
		var row: Dictionary = _rows[i]
		var r := Rect2(area.position.x, y, area.size.x, ROW_H)
		_row_rects.append(r)
		var sb := StyleBoxFlat.new()
		sb.bg_color = C_SEL if i == sel else (C_PANEL.lightened(0.04) if i == _hover else C_PANEL)
		sb.set_corner_radius_all(6)
		if i == sel:
			sb.border_color = C_HOME
			sb.set_border_width_all(2)
		draw_style_box(sb, r)
		var ty := y + 22.0
		match row["kind"]:
			"button":
				var col := C_GREEN if row["label"].begins_with("Save") and problems.is_empty() else C_TEXT
				if row["label"].begins_with("Save") and not problems.is_empty():
					col = C_DIM
				_text(Vector2(r.position.x + 12, ty), row["label"], 17, col)
			"item":
				var it: Dictionary = row["item"]
				var on: bool = data["equipped"].get(row["slot"], "") == it["name"]
				_text(Vector2(r.position.x + 12, ty), it["name"], 17, C_TEXT)
				var tag: String = row["slot"].to_lower() if row["slot"] != Store.JUMPSHOT else "jumpshot"
				_text(Vector2(r.position.x + 12 + font.get_string_size(it["name"], HORIZONTAL_ALIGNMENT_LEFT, -1, 17).x + 10, ty), tag, 13, C_DIM)
				_text(Vector2(r.end.x - 155, ty), "EQUIPPED" if on else "equip (E)", 14, C_GREEN if on else C_DIM)
				_text(Vector2(r.end.x - 62, ty), "delete", 14, C_DIM)
			"name":
				_text(Vector2(r.position.x + 12, ty), row["label"], 16, C_DIM)
				_name_edit.visible = true
				_name_edit.position = Vector2(r.position.x + r.size.x * 0.38, y + 2)
				_name_edit.size = Vector2(r.size.x * 0.62 - 6, ROW_H - 4)
			_:
				var dim: bool = row["kind"] == "info"
				_text(Vector2(r.position.x + 12, ty), row["label"], 16, C_DIM if not dim else C_DIM.darkened(0.2))
				var vt: String = row.get("text", "")
				if row["kind"] in ["value", "choice"] and i == sel:
					vt = "<  " + vt + "  >"
				_text(Vector2(r.position.x + r.size.x * 0.38, ty), vt, 17, C_TEXT if not dim else C_DIM, HORIZONTAL_ALIGNMENT_CENTER, r.size.x * 0.6)
		y += ROW_H + 4.0
	if first + fit < _rows.size():
		_text(Vector2(area.position.x + 12, y + 14), "more below...", 13, C_DIM)


func _draw_home_help(r: Rect2) -> void:
	var sb := StyleBoxFlat.new()
	sb.bg_color = C_PANEL
	sb.set_corner_radius_all(8)
	draw_style_box(sb, r)
	var lines := [
		"Create a move: start from a crossover, between the legs, behind the back or hesitation,",
		"then key the hips (across, sink, forward), the lean and the one step the move takes.",
		"",
		"Create a jumpshot: set the shooting arm at the dip, set point, release and follow-through,",
		"then the gather, jump, release point, knee dip, base and leg kick.",
		"",
		"Everything is checked for realism as you go: joint limits (knees, elbows, shoulders,",
		"spine), balance over the feet, how fast a body part can move, legs that scissor, a ball",
		"that can't fit through the legs, a release that doesn't extend the elbow. Anything that",
		"fails says why, and can't be saved.",
		"",
		"Saving equips it for your whole team. Equip (E) or delete (X / Delete) saved ones here.",
		"A higher release is harder to contest; a quicker one has a smaller green window.",
	]
	var y := r.position.y + 34
	for l in lines:
		_text(Vector2(r.position.x + 20, y), l, 16, C_DIM if l != "" else C_DIM)
		y += 24


## The stick figure from behind, the side and above, at the preview's time.
func _draw_preview(r: Rect2) -> void:
	var sb := StyleBoxFlat.new()
	sb.bg_color = C_PANEL
	sb.set_corner_radius_all(8)
	draw_style_box(sb, r)
	var pose := {}
	var label := ""
	var bar := 0.0
	var marks := []
	if screen == Screen.MOVE:
		var T := Realism.move_time(cur)
		var slow := 4.0            # a 0.25 s crossover shown over a second
		var u := fmod(_anim_t / (T * slow + 0.5), 1.0) * (T * slow + 0.5) / (T * slow)
		u = clampf(u, 0.0, 1.0)
		if _hold_t > 0.0 or _paused:
			u = float(cur["keys"][key_i]["u"])
		pose = Realism.move_pose(cur, u)
		label = "%d%% through  ·  %.0f%% speed" % [int(u * 100.0), 100.0 / slow]
		bar = u
		for k in cur["keys"]:
			marks.append(float(k["u"]))
	else:
		var tm := Realism.shot_times(cur)
		var end: float = tm["end"]
		var slow := 3.0
		var t := fmod(_anim_t / slow, end + 0.4)
		t = minf(t, end)
		if _hold_t > 0.0 or _paused:
			t = float(tm[Realism.SHOT_FRAMES[frame_i]]) - 0.0001
		pose = Realism.shot_pose(cur, t)
		var ph := "gather"
		if t >= tm["takeoff"]:
			ph = "rising" if t < (tm["takeoff"] + float(cur["jump"]) / Realism.G) else "falling"
		if t >= tm["land"]:
			ph = "landing"
		label = "%.2f s  ·  %s%s  ·  %.0f%% speed" % [t, ph, "  ·  released" if pose["released"] else "", 100.0 / slow]
		bar = t / end
		for f in Realism.SHOT_FRAMES:
			marks.append(float(tm[f]) / end)
	var vw := r.size.x / 3.0
	var scale := minf(vw * 0.9, (r.size.y - 70.0) / 2.6)
	_view(pose, Rect2(r.position.x, r.position.y, vw, r.size.y - 50), "BEHIND", 0, scale)
	_view(pose, Rect2(r.position.x + vw, r.position.y, vw, r.size.y - 50), "SIDE", 1, scale)
	_view(pose, Rect2(r.position.x + vw * 2.0, r.position.y, vw, r.size.y - 50), "FEET (ABOVE)", 2, scale * 1.2)
	# timeline with the keyframes marked
	var tl := Rect2(r.position.x + 20, r.end.y - 34, r.size.x - 40, 6)
	draw_rect(tl, C_SEL)
	draw_rect(Rect2(tl.position, Vector2(tl.size.x * clampf(bar, 0.0, 1.0), tl.size.y)), C_HOME)
	for m in marks:
		draw_circle(Vector2(tl.position.x + tl.size.x * clampf(m, 0.0, 1.0), tl.position.y + 3), 5.0, C_TEXT)
	_text(Vector2(tl.position.x, tl.position.y - 8), label, 13, C_DIM)
	_text(Vector2(tl.end.x - 260, tl.position.y - 8), "Space: hold on the selected frame" if not _paused else "holding (Space to play)", 13, C_DIM, HORIZONTAL_ALIGNMENT_RIGHT, 260)


## One view: 0 from behind (x right, y up), 1 from the side (z right, y up),
## 2 from above (x right, z up) with the feet's support and the balance point.
func _view(pose: Dictionary, r: Rect2, title: String, mode: int, k: float) -> void:
	_text(Vector2(r.position.x + 14, r.position.y + 24), title, 13, C_DIM)
	var floor_y := r.end.y - 16.0
	var cx := r.position.x + r.size.x * 0.5
	var proj := func(p: Vector3) -> Vector2:
		match mode:
			0:
				return Vector2(cx + p.x * k, floor_y - p.y * k)
			1:
				return Vector2(cx + p.z * k, floor_y - p.y * k)
		return Vector2(cx + p.x * k, r.position.y + r.size.y * 0.55 - p.z * k)
	if mode == 2:
		var hull := Realism.support(pose)
		if hull.size() >= 3:
			var pts := PackedVector2Array()
			for q in hull:
				pts.append(proj.call(Vector3(q.x, 0.0, q.y)))
			draw_colored_polygon(pts, Color(C_HOME, 0.22))
		for i in 2:
			var a: Vector3 = pose["ankles"][i]
			var c := C_TEXT if pose["down"][i] else C_DIM
			draw_rect(Rect2(proj.call(a + Vector3(-0.05, 0.0, 0.18)), Vector2(0.1 * k, 0.24 * k)), c, false, 2.0)
		if pose.has("ball"):
			draw_circle(proj.call(Vector3(pose["ball"].x, 0.0, pose["ball"].z)), Realism.BALL_R * k, Color(C_BALL, 0.25))
		var cm := Realism.com(pose)
		var airborne: bool = not pose["down"][0] and not pose["down"][1]
		var off := Realism.outside_support(pose)
		var col := C_DIM if airborne else (C_GREEN if off <= Realism.BALANCE_MARGIN else C_RED)
		draw_circle(proj.call(Vector3(cm.x, 0.0, cm.z)), 6.0, col)
		var msg := "in the air" if airborne else ("balanced" if off <= Realism.BALANCE_MARGIN else "weight outside the feet")
		_text(Vector2(r.position.x + 14, r.position.y + 42), "dot: balance point, " + msg, 12, col)
		return
	draw_line(Vector2(r.position.x + 10, floor_y), Vector2(r.end.x - 10, floor_y), C_DIM.darkened(0.4), 2.0)
	var col := C_HOME
	var w := 4.0
	var bone := func(a: Vector3, b: Vector3, c: Color):
		draw_line(proj.call(a), proj.call(b), c, w)
	# the far side drawn darker so the near side reads in front
	var near := 1 if mode == 1 else -1
	for i in 2:
		var c := col if (i == 1) == (near == 1) or mode == 0 else col.darkened(0.35)
		bone.call(pose["hips"][i], pose["knees"][i], c)
		bone.call(pose["knees"][i], pose["ankles"][i], c)
		bone.call(pose["ankles"][i], pose["ankles"][i] + Vector3(0.0, -0.05, 0.15), c)
		bone.call(pose["sh"][i], pose["elbows"][i], c)
		bone.call(pose["elbows"][i], pose["hands"][i], c)
	bone.call(pose["hips"][0], pose["hips"][1], col)
	bone.call(pose["sh"][0], pose["sh"][1], col)
	bone.call(pose["pelvis"], pose["chest"], col)
	bone.call(pose["chest"], pose["neck"], col)
	draw_circle(proj.call(pose["head"]), 0.125 * k, col.lightened(0.3))
	for j in [pose["knees"][0], pose["knees"][1], pose["elbows"][0], pose["elbows"][1], pose["hands"][0], pose["hands"][1]]:
		draw_circle(proj.call(j), 4.0, col.lightened(0.2))
	if pose.has("ball"):
		draw_circle(proj.call(pose["ball"]), Realism.BALL_R * k, C_BALL)


func _draw_problems(r: Rect2) -> void:
	var sb := StyleBoxFlat.new()
	sb.bg_color = C_PANEL
	sb.set_corner_radius_all(8)
	if problems.is_empty():
		sb.border_color = C_GREEN
	else:
		sb.border_color = C_RED
	sb.set_border_width_all(2)
	draw_style_box(sb, r)
	var y := r.position.y + 30
	if problems.is_empty():
		_text(Vector2(r.position.x + 18, y), "REALISTIC  ·  ready to save", 20, C_GREEN)
		if screen == Screen.SHOT:
			var fx := Realism.shot_effects(cur)
			y += 30
			_text(Vector2(r.position.x + 18, y), "Release %.2f m high at %.2f s." % [fx["release_h"], fx["release_t"]], 16, C_TEXT)
			y += 24
			var c_pct := int(round((1.0 - fx["contest_k"]) * 100.0))
			var g_pct := int(round((fx["hw_k"] - 1.0) * 100.0))
			_text(Vector2(r.position.x + 18, y), "Contests bother it %s  ·  green window %s" % [
				"the same" if c_pct == 0 else ("%d%% less" % c_pct if c_pct > 0 else "%d%% more" % -c_pct),
				"the same" if g_pct == 0 else ("%d%% bigger" % g_pct if g_pct > 0 else "%d%% smaller" % -g_pct)], 16, C_DIM)
		return
	_text(Vector2(r.position.x + 18, y), "NOT REALISTIC  ·  %d problem%s" % [problems.size(), "" if problems.size() == 1 else "s"], 20, C_RED)
	y += 12
	var max_y := r.end.y - 10
	for p in problems:
		var lines := ceili(font.get_string_size(p, HORIZONTAL_ALIGNMENT_LEFT, -1, 15).x / (r.size.x - 50))
		if y + 20 * lines > max_y:
			_text(Vector2(r.position.x + 18, y + 18), "...", 15, C_DIM)
			break
		draw_multiline_string(font, Vector2(r.position.x + 30, y + 18), p, HORIZONTAL_ALIGNMENT_LEFT, r.size.x - 50, 15, -1, C_TEXT)
		draw_circle(Vector2(r.position.x + 20, y + 13), 3.0, C_RED)
		y += 20 * lines + 4
