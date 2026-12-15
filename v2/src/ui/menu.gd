class_name Menu
extends Control
## Title screen: pick the two line-ups and the game settings, then play.
## Works with the keyboard or a gamepad.

signal start_game(home: String, away: String, minutes: float, difficulty: float, zone: bool, online: bool)
signal join_game                    # open the online join screen
signal start_career(game: Dictionary)

const KINDS := ["T", "M", "L"]
const MINUTES := [1.0, 2.0, 3.0, 5.0, 8.0]
const DIFFS := [["ROOKIE", 0.7], ["PRO", 1.0], ["ALL-STAR", 1.25]]

const ROWS := ["play", "career", "host", "join", "myp", "lock", "home", "away", "min", "diff", "zone", "crates", "fx", "celeb", "help", "quit"]
const LABELS := {"play": "PLAY", "career": "CAREER", "host": "HOST ONLINE GAME", "join": "JOIN ONLINE GAME", "myp": "MY PLAYER", "lock": "YOU CONTROL",
	"home": "HOME FIVE", "away": "AWAY FIVE", "min": "QUARTER LENGTH", "diff": "DIFFICULTY", "zone": "CPU DEFENSE",
	"crates": "OPEN CRATES", "fx": "GREEN EFFECT", "celeb": "CELEBRATION", "help": "CONTROLS", "quit": "QUIT"}

var career: Career
var lock_my := false          # play only your own player
var myp: MyPlayerScreen
var cmode: CareerMode
var cs: CareerScreen
var _myp_from_cs := false     # MY PLAYER was opened from the career screen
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
var status := ""
var _font: Font
var _prev := {}
var _t := 0.0


func _ready() -> void:
	set_anchors_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_font = ThemeDB.fallback_font
	myp = MyPlayerScreen.new()
	myp.visible = false
	add_child(myp)
	cs = CareerScreen.new()
	cs.visible = false
	add_child(cs)
	Locker.ensure()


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
	if not (myp.visible and myp.typing()):
		# letters are typed for your player's name, so they only steer here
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
	if myp.visible:
		myp.handle(e_up, e_down, e_left, e_right, e_ok, e_back, left, right, dt)
		if not myp.visible:
			_sync_home()
			if _myp_from_cs:
				_myp_from_cs = false
				cs.visible = true
		queue_redraw()
		return
	if cs.visible:
		match cs.handle(e_up, e_down, e_ok, e_back):
			"play":
				cs.visible = false
				status = ""
				start_career.emit(cmode.next_game())
			"myp":
				cs.visible = false
				_myp_from_cs = true
				myp.open(career)
		queue_redraw()
		return
	if crating:
		_crate_screen(dt, e_ok, e_back)
		queue_redraw()
		return
	_sync_home()
	var rows := ROWS.size()
	if e_up:
		row = (row + rows - 1) % rows
	if e_down:
		row = (row + 1) % rows
	var dx := (1 if e_right else 0) - (1 if e_left else 0)
	match ROWS[row]:
		"play", "host":
			if e_ok:
				status = ""
				start_game.emit("".join(home), "".join(away), MINUTES[min_i], DIFFS[diff_i][1], zone, ROWS[row] == "host")
		"career":
			if e_ok and cmode != null and career != null:
				open_career()
		"join":
			if e_ok:
				status = ""
				join_game.emit()
		"myp":
			if e_ok and career != null:
				myp.open(career)
		"lock":
			if dx != 0 or e_ok:
				lock_my = not lock_my
		"home", "away":
			var team: Array = home if ROWS[row] == "home" else away
			if dx != 0:
				col = (col + dx + 5) % 5
			if e_ok:
				team[col] = KINDS[(KINDS.find(team[col]) + 1) % 3]
				if ROWS[row] == "home" and career != null and col == career.slot:
					career.build = team[col]      # that spot is your own player
					career.save()
		"min":
			if dx != 0 or e_ok:
				min_i = (min_i + (dx if dx != 0 else 1) + MINUTES.size()) % MINUTES.size()
		"diff":
			if dx != 0 or e_ok:
				diff_i = (diff_i + (dx if dx != 0 else 1) + DIFFS.size()) % DIFFS.size()
		"zone":
			if dx != 0 or e_ok:
				zone = not zone
		"crates":
			if e_ok:
				crating = true
				_drop = {}
				_open_t = -1.0
		"fx":
			var nf := Locker.list("fx").size() + 1
			if dx != 0 or e_ok:
				fx_i = (fx_i + (dx if dx != 0 else 1) + nf) % nf
		"celeb":
			var nc := Locker.list("cel").size() + 2
			if dx != 0 or e_ok:
				celeb_i = (celeb_i + (dx if dx != 0 else 1) + nc) % nc
		"help":
			if e_ok:
				help = true
		"quit":
			if e_ok:
				get_tree().quit()
	queue_redraw()


func open_career() -> void:
	cs.minutes = MINUTES[min_i]
	cs.difficulty = DIFFS[diff_i][1]
	cs.open(cmode, career)


## Your own player's build always fills his spot on the home five.
func _sync_home() -> void:
	if career != null:
		home[career.slot] = career.build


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
	if myp.visible or cs.visible:
		return
	_txt(Vector2(W * 0.5, 150 * u), "STICK BALL 5v5", int(84 * u), Color.WHITE, HORIZONTAL_ALIGNMENT_CENTER, W)
	if help:
		var y := 250.0 * u
		_txt(Vector2(W * 0.5 - 380 * u, y), "                    KEYBOARD        GAMEPAD", int(18 * u), Color(0.6, 0.7, 0.9))
		for line in HumanInput.help_lines():
			y += 36.0 * u
			_txt(Vector2(W * 0.5 - 380 * u, y), line, int(21 * u), Color(0.92, 0.94, 1.0))
		_txt(Vector2(W * 0.5, y + 70 * u), "Enter / A: back", int(20 * u), Color(0.8, 0.85, 0.9), HORIZONTAL_ALIGNMENT_CENTER, W)
		return
	if crating:
		_draw_crates(W, u)
		return
	var x := W * 0.5 - 330 * u
	var y2 := 210.0 * u
	for i in ROWS.size():
		var id: String = ROWS[i]
		var sel := i == row
		var c := Color(1.0, 0.88, 0.3) if sel else Color(0.85, 0.88, 0.95)
		if sel:
			draw_rect(Rect2(x - 24 * u, y2 - 29 * u, 710 * u, 38 * u), Color(1, 1, 1, 0.08))
		_txt(Vector2(x, y2), LABELS[id], int(25 * u), c)
		var vx := x + 330 * u
		match id:
			"career":
				if cmode != null and cmode.active:
					_txt(Vector2(vx, y2), cmode.stage_name(), int(20 * u), c)
				else:
					_txt(Vector2(vx, y2), "NOT STARTED", int(24 * u), c)
			"myp":
				if career != null:
					_txt(Vector2(vx, y2), "%s   %d OVR   %d PTS TO SPEND" % [career.name, career.overall(), career.points], int(24 * u), c)
			"lock":
				_txt(Vector2(vx, y2), "MY PLAYER ONLY" if lock_my else "WHOLE TEAM", int(25 * u), c)
			"home", "away":
				var team: Array = home if id == "home" else away
				for k in 5:
					var on := sel and k == col
					var bx := vx + k * 70 * u
					draw_rect(Rect2(bx, y2 - 28 * u, 60 * u, 36 * u), Color(0.2, 0.5, 1.0, 0.9) if (id == "home") else Color(0.9, 0.25, 0.2, 0.9))
					if on:
						draw_rect(Rect2(bx, y2 - 28 * u, 60 * u, 36 * u), Color(1, 0.9, 0.3), false, 4 * u)
					var mine := id == "home" and career != null and k == career.slot
					_txt(Vector2(bx + (22 if mine else 30) * u, y2), team[k], int(24 * u), Color.WHITE, HORIZONTAL_ALIGNMENT_CENTER, 60 * u)
					if mine:
						_txt(Vector2(bx + 47 * u, y2 - 2 * u), "ME", int(12 * u), Color(1, 0.9, 0.3), HORIZONTAL_ALIGNMENT_CENTER, 30 * u)
			"min":
				_txt(Vector2(vx, y2), "%d MIN" % int(MINUTES[min_i]), int(25 * u), c)
			"diff":
				_txt(Vector2(vx, y2), DIFFS[diff_i][0], int(25 * u), c)
			"zone":
				_txt(Vector2(vx, y2), "2-3 ZONE" if zone else "MAN TO MAN", int(25 * u), c)
			"crates":
				_txt(Vector2(vx, y2), "%d READY" % Locker.crates, int(25 * u), Color(0.45, 1.0, 0.55) if Locker.crates > 0 else c)
			"fx":
				var fl := Locker.list("fx")
				fx_i = mini(fx_i, fl.size())
				if fx_i == 0:
					_txt(Vector2(vx, y2), "RANDOM (%d OWNED)" % fl.size(), int(25 * u), c)
				else:
					_item_txt(Vector2(vx, y2), "fx", fl[fx_i - 1], u)
			"celeb":
				var cl := Locker.list("cel")
				celeb_i = mini(celeb_i, cl.size() + 1)
				if celeb_i <= 1:
					_txt(Vector2(vx, y2), "PICK WITH 1-9, 0" if celeb_i == 0 else "RANDOM (%d OWNED)" % cl.size(), int(25 * u), c)
				else:
					_item_txt(Vector2(vx, y2), "cel", cl[celeb_i - 2], u)
		y2 += 38.0 * u
	var hint := "Up / Down: choose     Left / Right: change     Enter / A: select"
	if status != "":
		_txt(Vector2(W * 0.5, 180 * u), status, int(22 * u), Color(1.0, 0.8, 0.4), HORIZONTAL_ALIGNMENT_CENTER, W)
	match ROWS[row]:
		"host":
			hint = "Opens a lobby with codes for your friends. The settings below are used; the CPU plays every spot nobody picks."
		"join":
			hint = "Join a friend's game with their code or address, or pick one found on your network."
		"career":
			hint = "High school tournament, college or straight to the draft, then 16-game pro seasons and playoffs."
		"myp":
			hint = "Your own player: starts at 60 overall. Every finished game earns upgrade points to spend here."
		"lock":
			hint = "MY PLAYER ONLY: you play just your guy (Pass / A calls for the ball). WHOLE TEAM: switch players as before."
		"crates":
			hint = "Earn crates: 1 per green you hit, 1 per game played, 1 more for a win."
		"fx", "celeb":
			hint = "Only what you've unlocked from crates. Rarer = bigger and longer."
		"home", "away":
			var team2: Array = home if ROWS[row] == "home" else away
			var t: Dictionary = Player.TYPES[team2[col]]
			hint = "%s   (Enter / A: change player)" % t["name"]
			if ROWS[row] == "home" and career != null and col == career.slot:
				hint = "Your own player, %s (%s).   Enter / A: change build" % [career.name, t["name"]]
	_txt(Vector2(W * 0.5, y2 + 10 * u), hint, int(19 * u), Color(0.75, 0.8, 0.9), HORIZONTAL_ALIGNMENT_CENTER, W)
	_txt(Vector2(W * 0.5, y2 + 38 * u), "T = Tiny Tim (small, quick, shooter)    M = Middling Malcolm    L = Lumbering Larry (tall, slow, finisher)",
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
