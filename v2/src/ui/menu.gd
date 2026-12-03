class_name Menu
extends Control
## Title screen: pick the two line-ups and the game settings, then play.
## Works with the keyboard or a gamepad.

signal start_game(home: String, away: String, minutes: float, difficulty: float, zone: bool, online: bool)
signal join_game(addr: String, side: int)

const KINDS := ["T", "M", "L"]
const MINUTES := [1.0, 2.0, 3.0, 5.0, 8.0]
const DIFFS := [["ROOKIE", 0.7], ["PRO", 1.0], ["ALL-STAR", 1.25]]

var home := ["T", "T", "M", "M", "L"]
var away := ["T", "T", "M", "M", "L"]
var min_i := 2
var diff_i := 1
var zone := false
var fx_i := 0                 # green effect: 0 random from what you own, then Locker.list("fx")
var celeb_i := 0              # celebration: 0 pick with buttons, 1 random, then Locker.list("cel")
var crating := false          # the crate screen is open
var _drop := {}               # what the last crate gave
var _open_t := -1.0           # seconds into opening a crate (-1: not opening)
var _shown := 0               # rarity flashing on the crate while it opens
var demo := false             # --crate-demo: open crates by itself (for videos)
var _demo_t := 0.0
var row := 0
var col := 0
var help := false
var net: NetGame
var joining := false          # the join screen is open
var addr := ""
var side := 0                 # 0 with the host, 1 against him
var jrow := 0
var status := ""
var _font: Font
var _prev := {}
var _t := 0.0


func _ready() -> void:
	set_anchors_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_font = ThemeDB.fallback_font
	Locker.ensure()


func open() -> void:
	visible = true
	joining = false
	if net != null:
		net.listen_lan(false)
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
	if not joining:
		# letters are typed on the join screen, so they only steer here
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
	if joining:
		_join_screen(e_up, e_down, e_left or e_right, e_ok, e_back)
		queue_redraw()
		return
	if crating:
		_crate_screen(dt, e_ok, e_back)
		queue_redraw()
		return
	var rows := 13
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
				joining = true
				jrow = 0
				status = ""
				net.listen_lan(true)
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
				crating = true
				_drop = {}
				_open_t = -1.0
		9:
			var nf := Locker.list("fx").size() + 1
			if dx != 0 or e_ok:
				fx_i = (fx_i + (dx if dx != 0 else 1) + nf) % nf
		10:
			var nc := Locker.list("cel").size() + 2
			if dx != 0 or e_ok:
				celeb_i = (celeb_i + (dx if dx != 0 else 1) + nc) % nc
		11:
			if e_ok:
				help = true
		12:
			if e_ok:
				get_tree().quit()
	queue_redraw()


# ------------------------------------------------------------- join screen
## Rows: address, side, connect, one per game found on the network, back.
func _found_ips() -> Array:
	var ips: Array = net.found.keys()
	ips.sort()
	return ips


func _join_screen(e_up: bool, e_down: bool, e_side: bool, e_ok: bool, e_back: bool) -> void:
	var ips := _found_ips()
	var rows := 4 + ips.size()
	jrow = mini(jrow, rows - 1)
	if e_up:
		jrow = (jrow + rows - 1) % rows
	if e_down:
		jrow = (jrow + 1) % rows
	if e_back:
		joining = false
		net.listen_lan(false)
		return
	if jrow == 1 and (e_side or e_ok):
		side = 1 - side
	elif e_ok:
		if jrow == rows - 1:
			joining = false
			net.listen_lan(false)
		elif jrow == 0 or jrow == 2:
			if addr.strip_edges() != "":
				_connect_to(addr.strip_edges())
		elif jrow >= 3:
			_connect_to(ips[jrow - 3])


func _connect_to(a: String) -> void:
	status = "Connecting to %s ..." % a
	join_game.emit(a, side)


func _input(event: InputEvent) -> void:
	if not visible or not joining or jrow != 0:
		return
	var k := event as InputEventKey
	if k == null or not k.pressed:
		return
	if k.keycode == KEY_BACKSPACE:
		addr = addr.substr(0, maxi(addr.length() - 1, 0))
	elif k.unicode > 32 and k.unicode < 127 and addr.length() < 40:
		var ch := char(k.unicode)
		if ch.is_valid_int() or ch == "." or ch == "-" or ch == ":" or (ch.to_lower() >= "a" and ch.to_lower() <= "z"):
			addr += ch


func _draw_join(W: float, u: float) -> void:
	var ips := _found_ips()
	var x := W * 0.5 - 330 * u
	var y := 270.0 * u
	var labels := ["HOST ADDRESS", "PLAY", "CONNECT"]
	for ip in ips:
		labels.append("JOIN  %s   (%d playing)" % [ip, int(net.found[ip]["n"])])
	labels.append("BACK")
	for i in labels.size():
		var sel := i == jrow
		var c := Color(1.0, 0.88, 0.3) if sel else Color(0.85, 0.88, 0.95)
		if sel:
			draw_rect(Rect2(x - 24 * u, y - 36 * u, 710 * u, 52 * u), Color(1, 1, 1, 0.08))
		_txt(Vector2(x, y), labels[i], int(30 * u), c)
		var vx := x + 330 * u
		if i == 0:
			var cur := "_" if (sel and int(_t * 2.0) % 2 == 0) else ""
			_txt(Vector2(vx, y), addr + cur, int(30 * u), Color.WHITE)
		elif i == 1:
			_txt(Vector2(vx, y), "WITH THE HOST" if side == 0 else "AGAINST THE HOST", int(30 * u), c)
		y += 60.0 * u
	var hint := "Type the host's address (shown at the bottom of his screen), then Enter."
	if ips.is_empty():
		hint += "   Games on your own network show up here by themselves."
	_txt(Vector2(W * 0.5, y + 40 * u), hint, int(18 * u), Color(0.75, 0.8, 0.9), HORIZONTAL_ALIGNMENT_CENTER, W)
	_txt(Vector2(W * 0.5, y + 76 * u), status, int(22 * u), Color(1.0, 0.8, 0.4), HORIZONTAL_ALIGNMENT_CENTER, W)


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
	if joining:
		_draw_join(W, u)
		return
	if crating:
		_draw_crates(W, u)
		return
	var labels := ["PLAY", "HOST ONLINE GAME", "JOIN ONLINE GAME", "HOME FIVE", "AWAY FIVE", "QUARTER LENGTH", "DIFFICULTY", "CPU DEFENSE", "OPEN CRATES", "GREEN EFFECT", "CELEBRATION", "CONTROLS", "QUIT"]
	var x := W * 0.5 - 330 * u
	var y2 := 200.0 * u
	for i in labels.size():
		var sel := i == row
		var c := Color(1.0, 0.88, 0.3) if sel else Color(0.85, 0.88, 0.95)
		if sel:
			draw_rect(Rect2(x - 24 * u, y2 - 34 * u, 710 * u, 46 * u), Color(1, 1, 1, 0.08))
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
			8:
				_txt(Vector2(vx, y2), "%d READY" % Locker.crates, int(30 * u), Color(0.45, 1.0, 0.55) if Locker.crates > 0 else c)
			9:
				var fl := Locker.list("fx")
				fx_i = mini(fx_i, fl.size())
				if fx_i == 0:
					_txt(Vector2(vx, y2), "RANDOM (%d OWNED)" % fl.size(), int(30 * u), c)
				else:
					_item_txt(Vector2(vx, y2), "fx", fl[fx_i - 1], u)
			10:
				var cl := Locker.list("cel")
				celeb_i = mini(celeb_i, cl.size() + 1)
				if celeb_i <= 1:
					_txt(Vector2(vx, y2), "PICK WITH 1-9, 0" if celeb_i == 0 else "RANDOM (%d OWNED)" % cl.size(), int(30 * u), c)
				else:
					_item_txt(Vector2(vx, y2), "cel", cl[celeb_i - 2], u)
		y2 += 47.0 * u
	var hint := "Up / Down: choose     Left / Right: change     Enter / A: select"
	if status != "":
		_txt(Vector2(W * 0.5, 185 * u), status, int(22 * u), Color(1.0, 0.8, 0.4), HORIZONTAL_ALIGNMENT_CENTER, W)
	if row == 8:
		hint = "Earn crates: 1 per green you hit, 1 per game played, 1 more for a win."
	if row == 9 or row == 10:
		hint = "Only what you've unlocked from crates. Rarer = bigger and longer."
	if row == 1:
		hint = "You host and play for HOME. Friends join with your address; the CPU plays every other spot."
	if row == 3 or row == 4:
		var team2: Array = home if row == 3 else away
		var t: Dictionary = Player.TYPES[team2[col]]
		hint = "%s   (Enter / A: change player)" % t["name"]
	_txt(Vector2(W * 0.5, y2 + 40 * u), hint, int(20 * u), Color(0.75, 0.8, 0.9), HORIZONTAL_ALIGNMENT_CENTER, W)
	_txt(Vector2(W * 0.5, y2 + 76 * u), "T = Tiny Tim (small, quick, shooter)    M = Middling Malcolm    L = Lumbering Larry (tall, slow, finisher)",
		int(16 * u), Color(0.6, 0.65, 0.75), HORIZONTAL_ALIGNMENT_CENTER, W)


# ------------------------------------------------------------- crates
func _item_txt(pos: Vector2, kind: String, it: Array, u: float) -> void:
	var tier: int = it[1]
	var s := "%s  %s" % [Celebs.TIER_NAMES[tier], Locker.item_name(kind, it[0])]
	_txt(pos, s, int(26 * u), Celebs.TIER_COLS[tier])


## The equipped picks, for the game: [pool, slot]. slot -1 = random from the pool.
func fx_choice() -> Array:
	var fl := Locker.list("fx")
	return [fl, fx_i - 1 if fx_i > 0 and fx_i <= fl.size() else -1]


## [pool, pref] where pref 0 = pick with the buttons, -1 random, k = slot k.
func celeb_choice() -> Array:
	var cl := Locker.list("cel")
	var pref := 0 if celeb_i == 0 else (-1 if celeb_i == 1 else celeb_i - 1)
	return [cl, pref]


const OPEN_T := 2.4


func _crate_screen(dt: float, e_ok: bool, e_back: bool) -> void:
	if _open_t >= 0.0:
		var was := _open_t
		_open_t += dt
		# the rarity flashes quickly, slows down, and lands on the real one
		var steps := [0.06, 0.06, 0.06, 0.07, 0.08, 0.09, 0.11, 0.13, 0.16, 0.2, 0.25, 0.32]
		var acc := 0.0
		for i in steps.size():
			acc += steps[i]
			if was < acc and _open_t >= acc:
				_shown = (_shown + 1 + _rng_i(i)) % 4
		if _open_t >= OPEN_T:
			_open_t = -1.0
			_shown = _drop["tier"]
		return
	if e_back:
		crating = false
		return
	if demo:
		_demo_t += dt
		e_ok = _demo_t > 2.6
	if e_ok:
		_demo_t = 0.0
		var d := Locker.open_crate()
		if not d.is_empty():
			_drop = d
			_open_t = 0.0


func _rng_i(i: int) -> int:
	return (i * 7 + Time.get_ticks_msec()) % 3


func _draw_crates(W: float, u: float) -> void:
	var cx := W * 0.5
	_txt(Vector2(cx, 235 * u), "CRATES: %d      SHARDS: %d / %d" % [Locker.crates, Locker.shards, Locker.SHARDS_PER_CRATE], int(30 * u), Color.WHITE, HORIZONTAL_ALIGNMENT_CENTER, W)
	var odds := "COMMON %d%%    RARE %d%%    LEGENDARY %d%%    EXOTIC %d%%" % [int(Locker.ODDS[0]), int(Locker.ODDS[1]), int(Locker.ODDS[2]), int(Locker.ODDS[3])]
	_txt(Vector2(cx, 278 * u), odds, int(24 * u), Color(0.75, 0.8, 0.9), HORIZONTAL_ALIGNMENT_CENTER, W)
	# the crate
	var opening := _open_t >= 0.0
	var tier: int = _shown if (opening or not _drop.is_empty()) else 0
	var col: Color = Celebs.TIER_COLS[tier] if (opening or not _drop.is_empty()) else Color(0.3, 1.0, 0.45)
	var sh := Vector2.ZERO
	if opening:
		var k := MathX.remap01(_open_t, 0.0, OPEN_T)
		sh = Vector2(sin(_open_t * 61.0), sin(_open_t * 47.0)) * 9.0 * u * k
	var box := Rect2(cx - 150 * u + sh.x, 315 * u + sh.y, 300 * u, 250 * u)
	if not opening and not _drop.is_empty():
		# open: glow behind it, bigger for rarer drops
		var gr := (170.0 + 70.0 * tier) * u
		for i in 6:
			var a := 0.10 * (1.0 - i / 6.0)
			draw_circle(box.get_center(), gr * (0.5 + i * 0.12), Color(col.r, col.g, col.b, a))
		if tier == 3:
			for i in 16:
				var ang := TAU * i / 16.0 + _t * 0.6
				var p0 := box.get_center() + Vector2(cos(ang), sin(ang)) * 170 * u
				var p1 := box.get_center() + Vector2(cos(ang), sin(ang)) * 330 * u
				draw_line(p0, p1, Color(col.r, col.g, col.b, 0.45), 6 * u)
	draw_rect(box, Color(0.08, 0.09, 0.12, 0.95))
	draw_rect(box, col, false, 6 * u)
	draw_rect(Rect2(box.position + Vector2(0, 80 * u), Vector2(box.size.x, 20 * u)), col)
	draw_rect(Rect2(box.position + Vector2(box.size.x * 0.5 - 10 * u, 0), Vector2(20 * u, box.size.y)), col)
	if opening:
		_txt(Vector2(cx, 630 * u), Celebs.TIER_NAMES[_shown] + "?", int(48 * u), col, HORIZONTAL_ALIGNMENT_CENTER, W)
	elif not _drop.is_empty():
		var what := "GREEN EFFECT" if _drop["kind"] == "fx" else "CELEBRATION"
		_txt(Vector2(cx, 635 * u), Celebs.TIER_NAMES[tier] + ("!!!" if tier == 3 else ("!" if tier >= 1 else "")), int(60 * u), col, HORIZONTAL_ALIGNMENT_CENTER, W)
		_txt(Vector2(cx, 695 * u), "%s:  %s" % [what, _drop["name"]], int(40 * u), Color.WHITE, HORIZONTAL_ALIGNMENT_CENTER, W)
		if _drop["dup"]:
			_txt(Vector2(cx, 740 * u), "ALREADY OWNED: +1 SHARD", int(24 * u), Color(0.8, 0.8, 0.85), HORIZONTAL_ALIGNMENT_CENTER, W)
		else:
			_txt(Vector2(cx, 740 * u), "UNLOCKED", int(30 * u), Color(0.45, 1.0, 0.55), HORIZONTAL_ALIGNMENT_CENTER, W)
	var have := "Effects %d / %d     Celebrations %d / %d" % [Locker.list("fx").size(), Player.FX_COUNT * 4, Locker.list("cel").size(), Player.CELEB_COUNT * 4]
	_txt(Vector2(cx, 790 * u), have, int(20 * u), Color(0.75, 0.8, 0.9), HORIZONTAL_ALIGNMENT_CENTER, W)
	var hint := "Enter / A: open a crate     Esc / B: back" if Locker.crates > 0 else "No crates left: play games and hit greens to earn more.     Esc / B: back"
	_txt(Vector2(cx, 830 * u), hint, int(20 * u), Color(0.8, 0.85, 0.9), HORIZONTAL_ALIGNMENT_CENTER, W)
