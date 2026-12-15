class_name MyPlayerScreen
extends Control
## The MY PLAYER screen: name, build and position of your own player, and
## where his upgrade points go. Opened from the menu, which feeds it the
## button presses. Holding Right keeps buying.

const ROW_ATTR := 3
const REPEAT_WAIT := 0.40
const REPEAT_EVERY := 0.07

var c: Career
var row := 0
var _base := {}               # ratings when the screen opened: only those points can be refunded
var _hold := 0.0
var _rep := 0.0
var _font: Font
var _blink := 0.0


func _ready() -> void:
	set_anchors_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_font = ThemeDB.fallback_font


func open(career: Career) -> void:
	c = career
	_base = c.ratings.to_dict()
	row = ROW_ATTR if c.points > 0 else 0
	visible = true


func close() -> void:
	c.save()
	visible = false


func rows() -> int:
	return ROW_ATTR + Ratings.ATTRS.size() + 1


## True while the name is being typed (letters must not steer the menu).
func typing() -> bool:
	return visible and row == 0


func _attr_key(r: int) -> String:
	return Ratings.ATTRS[r - ROW_ATTR][0]


func handle(e_up: bool, e_down: bool, e_left: bool, e_right: bool, e_ok: bool, e_back: bool, left: bool, right: bool, dt: float) -> void:
	_blink += dt
	var n := rows()
	if e_back:
		close()
		return
	if e_up:
		row = (row + n - 1) % n
	if e_down or (e_ok and row == 0):
		row = (row + 1) % n
		return
	# holding left or right repeats
	var rep_l := false
	var rep_r := false
	if left or right:
		_hold += dt
		if _hold > REPEAT_WAIT:
			_rep -= dt
			if _rep <= 0.0:
				_rep = REPEAT_EVERY
				rep_l = left
				rep_r = right
	else:
		_hold = 0.0
		_rep = 0.0
	var dx := (1 if e_right else 0) - (1 if e_left else 0)
	if row == 1:
		if dx != 0 or e_ok:
			var kinds := ["T", "M", "L"]
			c.build = kinds[(kinds.find(c.build) + (dx if dx != 0 else 1) + 3) % 3]
	elif row == 2:
		if dx != 0 or e_ok:
			c.slot = (c.slot + (dx if dx != 0 else 1) + 5) % 5
	elif row >= ROW_ATTR and row < n - 1:
		var key := _attr_key(row)
		if e_right or e_ok or rep_r:
			c.upgrade(key)
		elif e_left or rep_l:
			if c.ratings.get_r(key) > int(_base.get(key, Ratings.START)):
				c.refund(key)
	elif row == n - 1 and e_ok:
		close()


func _input(event: InputEvent) -> void:
	if not typing():
		return
	var k := event as InputEventKey
	if k == null or not k.pressed:
		return
	if k.keycode == KEY_BACKSPACE:
		c.name = c.name.substr(0, maxi(c.name.length() - 1, 0))
	elif k.unicode >= 32 and k.unicode < 127 and c.name.length() < 14:
		var ch := char(k.unicode).to_upper()
		if (ch >= "A" and ch <= "Z") or ch.is_valid_int() or ch == " " or ch == "." or ch == "-" or ch == "'":
			c.name += ch


func _process(_dt: float) -> void:
	if visible:
		size = get_viewport_rect().size
		queue_redraw()


func _txt(pos: Vector2, s: String, sz: int, col: Color, align := HORIZONTAL_ALIGNMENT_LEFT, w := 800.0) -> void:
	var p := pos - Vector2(w * 0.5, 0) if align == HORIZONTAL_ALIGNMENT_CENTER else pos
	draw_string_outline(_font, p, s, align, w, sz, maxi(sz / 7, 2), Color(0, 0, 0, 0.8))
	draw_string(_font, p, s, align, w, sz, col)


func _ovr_col(v: int) -> Color:
	if v >= 90:
		return Color(0.35, 1.0, 0.55)
	if v >= 80:
		return Color(0.45, 0.8, 1.0)
	if v >= 70:
		return Color(1.0, 0.88, 0.3)
	return Color(0.92, 0.94, 1.0)


func _draw() -> void:
	if c == null or size.y < 50.0:
		return
	var W := size.x
	var u := size.y / 900.0
	draw_rect(Rect2(0, 0, W, size.y), Color(0.02, 0.03, 0.06, 0.55))
	var x := W * 0.5 - 590 * u
	var y := 200.0 * u
	var rh := 34.0 * u
	var n := rows()
	var gi := 0
	for i in n:
		var sel := i == row
		var col := Color(1.0, 0.88, 0.3) if sel else Color(0.85, 0.88, 0.95)
		if i == ROW_ATTR or i == n - 1:
			y += 10 * u
		if sel:
			draw_rect(Rect2(x - 16 * u, y - 25 * u, 800 * u, rh), Color(1, 1, 1, 0.08))
		var vx := x + 230 * u
		if i == 0:
			_txt(Vector2(x, y), "NAME", int(22 * u), col)
			var cur := "_" if (sel and int(_blink * 2.0) % 2 == 0) else ""
			_txt(Vector2(vx, y), c.name + cur, int(22 * u), Color.WHITE)
		elif i == 1:
			_txt(Vector2(x, y), "BUILD", int(22 * u), col)
			_txt(Vector2(vx, y), "%s  %s" % [c.build, Player.TYPES[c.build]["name"]], int(22 * u), col)
		elif i == 2:
			_txt(Vector2(x, y), "POSITION", int(22 * u), col)
			_txt(Vector2(vx, y), Career.POSITIONS[c.slot], int(22 * u), col)
		elif i < n - 1:
			var a: Array = Ratings.ATTRS[i - ROW_ATTR]
			var key: String = a[0]
			var v := c.ratings.get_r(key)
			var base := int(_base.get(key, v))
			while gi + 1 < Ratings.GROUPS.size() and i - ROW_ATTR >= int(Ratings.GROUPS[gi + 1][1]):
				gi += 1
			if i - ROW_ATTR == int(Ratings.GROUPS[gi][1]):
				_txt(Vector2(x - 150 * u, y), Ratings.GROUPS[gi][0], int(13 * u), Color(0.55, 0.62, 0.75))
			_txt(Vector2(x, y), a[1], int(20 * u), col)
			# bar: grey = before this visit, gold = bought now
			var bw := 330.0 * u
			var by := y - 15 * u
			draw_rect(Rect2(vx, by, bw, 12 * u), Color(1, 1, 1, 0.10))
			draw_rect(Rect2(vx, by, bw * base / 99.0, 12 * u), _ovr_col(base).darkened(0.15))
			if v > base:
				draw_rect(Rect2(vx + bw * base / 99.0, by, bw * (v - base) / 99.0, 12 * u), Color(1.0, 0.88, 0.3))
			_txt(Vector2(vx + bw + 14 * u, y), str(v), int(22 * u), _ovr_col(v))
			var cost := c.cost_of(key)
			var ct := "MAX" if cost == 0 else "+1 = %d PT%s" % [cost, "" if cost == 1 else "S"]
			var cc := Color(0.6, 0.65, 0.75)
			if cost > 0 and c.points >= cost:
				cc = Color(0.55, 1.0, 0.6) if sel else Color(0.7, 0.85, 0.7)
			_txt(Vector2(vx + bw + 70 * u, y), ct, int(16 * u), cc)
		else:
			_txt(Vector2(x, y), "DONE", int(22 * u), col)
		y += rh

	# ---- right side: the player card ----
	var rx := W * 0.5 + 300 * u
	var ovr := c.overall()
	_txt(Vector2(rx, 230 * u), c.name, int(30 * u), Color.WHITE, HORIZONTAL_ALIGNMENT_CENTER, 320 * u)
	_txt(Vector2(rx, 262 * u), "%s   %s" % [Career.POSITIONS[c.slot], Player.TYPES[c.build]["name"].to_upper()], int(18 * u), Color(0.75, 0.8, 0.9), HORIZONTAL_ALIGNMENT_CENTER, 320 * u)
	_txt(Vector2(rx, 380 * u), str(ovr), int(120 * u), _ovr_col(ovr), HORIZONTAL_ALIGNMENT_CENTER, 320 * u)
	_txt(Vector2(rx, 414 * u), "OVERALL", int(20 * u), Color(0.75, 0.8, 0.9), HORIZONTAL_ALIGNMENT_CENTER, 320 * u)
	# progress from 60 to 99
	var pw := 260.0 * u
	var pk := clampf((ovr - Ratings.START) / float(Ratings.MAX - Ratings.START), 0.0, 1.0)
	draw_rect(Rect2(rx - pw * 0.5, 432 * u, pw, 10 * u), Color(1, 1, 1, 0.12))
	draw_rect(Rect2(rx - pw * 0.5, 432 * u, pw * pk, 10 * u), _ovr_col(ovr))
	_txt(Vector2(rx - pw * 0.5, 462 * u), "60", int(14 * u), Color(0.6, 0.65, 0.75))
	_txt(Vector2(rx + pw * 0.5 - 20 * u, 462 * u), "99", int(14 * u), Color(0.6, 0.65, 0.75))
	_txt(Vector2(rx, 520 * u), "%d" % c.points, int(46 * u), Color(1.0, 0.88, 0.3), HORIZONTAL_ALIGNMENT_CENTER, 320 * u)
	_txt(Vector2(rx, 548 * u), "UPGRADE POINTS", int(18 * u), Color(0.75, 0.8, 0.9), HORIZONTAL_ALIGNMENT_CENTER, 320 * u)
	var g := maxi(c.games, 1)
	var lines := [
		"GAMES %d   WINS %d" % [c.games, c.wins],
		"%.1f PTS  %.1f REB  %.1f AST" % [c.totals["pts"] / float(g), c.totals["reb"] / float(g), c.totals["ast"] / float(g)],
		"%.1f STL  %.1f BLK  PER GAME" % [c.totals["stl"] / float(g), c.totals["blk"] / float(g)],
	]
	var to_max := c.games_to_max()
	lines.append("MAXED OUT" if to_max == 0 else "ABOUT %d MORE GAMES TO 99" % to_max)
	var ly := 600.0 * u
	for l in lines:
		_txt(Vector2(rx, ly), l, int(17 * u), Color(0.85, 0.88, 0.95), HORIZONTAL_ALIGNMENT_CENTER, 360 * u)
		ly += 28 * u

	# ---- hint ----
	var hint := "Up / Down: choose     Right / Enter: +1 (hold to keep going)     Left: undo     Esc / B: done"
	if row == 0:
		hint = "Type a name, then Enter."
	elif row == 1:
		hint = "Body type. T: small, quick, a shooter.  M: in between.  L: tall, slow, a finisher.  The ratings stay the same."
	elif row == 2:
		hint = "Your spot on the home five."
	elif row >= ROW_ATTR and row < n - 1:
		hint = Ratings.ATTRS[row - ROW_ATTR][2] + "     Right / Enter: +1     Left: undo"
	_txt(Vector2(W * 0.5, 850 * u), hint, int(18 * u), Color(0.75, 0.8, 0.9), HORIZONTAL_ALIGNMENT_CENTER, W)
	_txt(Vector2(W * 0.5, 878 * u), "Each finished game pays points: more for a win, your stats, longer quarters and harder CPU.", int(15 * u), Color(0.6, 0.65, 0.75), HORIZONTAL_ALIGNMENT_CENTER, W)
	_txt(Vector2(W * 0.5, 150 * u), "MY PLAYER", int(64 * u), Color.WHITE, HORIZONTAL_ALIGNMENT_CENTER, W)
