class_name CareerScreen
extends Control
## The CAREER screen: where your player is (high school, college, pro), the
## next game, what just happened, and the standings. Opened from the menu,
## which feeds it the button presses and acts on what `handle` returns.

var cm: CareerMode
var c: Career
var minutes := 3.0
var difficulty := 1.0
var row := 0
var confirm_new := false      # NEW CAREER was pressed once
var _font: Font


func _ready() -> void:
	set_anchors_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_font = ThemeDB.fallback_font


func open(mode: CareerMode, career: Career) -> void:
	cm = mode
	c = career
	row = 0
	confirm_new = false
	visible = true


func rows() -> Array:
	if not cm.active:
		return ["start", "myp", "back"]
	if cm.pending == "declare":
		return ["declare", "stay", "myp", "new", "back"]
	return ["play", "sim", "myp", "new", "back"]


const LABELS := {"start": "START CAREER", "play": "PLAY NEXT GAME", "sim": "SIM NEXT GAME", "myp": "MY PLAYER",
	"declare": "DECLARE FOR THE DRAFT", "stay": "STAY IN SCHOOL", "new": "NEW CAREER", "back": "BACK"}


## Returns "play" (start `cm.next_game()`), "myp" (open MY PLAYER), "close", or "".
func handle(e_up: bool, e_down: bool, e_ok: bool, e_back: bool) -> String:
	var r := rows()
	row = mini(row, r.size() - 1)
	if e_back:
		visible = false
		return "close"
	if e_up:
		row = (row + r.size() - 1) % r.size()
		confirm_new = false
	if e_down:
		row = (row + 1) % r.size()
		confirm_new = false
	if not e_ok:
		return ""
	match r[row]:
		"start":
			cm.start(int(Time.get_unix_time_from_system()) % 100000 + 1)
			cm.save()
			row = 0
		"play":
			if not cm.next_game().is_empty():
				return "play"
		"sim":
			_sim()
		"myp":
			return "myp"
		"declare", "stay":
			cm.decide(r[row] == "declare")
			cm.save()
			row = 0
		"new":
			if confirm_new:
				confirm_new = false
				cm.start(int(Time.get_unix_time_from_system()) % 100000 + 1)
				cm.save()
				row = 0
			else:
				confirm_new = true
		"back":
			visible = false
			return "close"
	return ""


## Sim your next game: it counts for the career and pays upgrade points (the
## game and win parts at half rate, since you did not play it).
func _sim() -> void:
	var ovr := c.overall()
	var g := cm.sim_my_game(ovr, minutes)
	if g.is_empty():
		return
	cm.report(g["my"], g["their"], g["line"], minutes, ovr, true)
	c.award(g["line"], g["my"] > g["their"], minutes * 0.5, difficulty)
	c.save()
	cm.save()


func _process(_dt: float) -> void:
	if visible:
		size = get_viewport_rect().size
		queue_redraw()


func _txt(pos: Vector2, s: String, sz: int, col: Color, align := HORIZONTAL_ALIGNMENT_LEFT, w := 800.0) -> void:
	var p := pos - Vector2(w * 0.5, 0) if align == HORIZONTAL_ALIGNMENT_CENTER else pos
	draw_string_outline(_font, p, s, align, w, sz, maxi(sz / 7, 2), Color(0, 0, 0, 0.8))
	draw_string(_font, p, s, align, w, sz, col)


func _draw() -> void:
	if cm == null or size.y < 50.0:
		return
	var W := size.x
	var u := size.y / 900.0
	var dim := Color(0.75, 0.8, 0.9)
	draw_rect(Rect2(0, 0, W, size.y), Color(0.02, 0.03, 0.06, 0.55))
	_txt(Vector2(W * 0.5, 130 * u), "CAREER", int(64 * u), Color.WHITE, HORIZONTAL_ALIGNMENT_CENTER, W)
	var x := W * 0.5 - 600 * u
	if not cm.active:
		_txt(Vector2(W * 0.5, 190 * u), "High school tournament  >  college or straight to the draft  >  16-game pro seasons and playoffs",
			int(20 * u), dim, HORIZONTAL_ALIGNMENT_CENTER, W)
	else:
		_txt(Vector2(W * 0.5, 185 * u), cm.stage_name(), int(28 * u), Color(1.0, 0.88, 0.3), HORIZONTAL_ALIGNMENT_CENTER, W)
		var t: Dictionary = cm.teams[cm.me]
		var sub := "%s  %d OVR   %s   %d OVERALL" % [t["n"], int(t["o"]), c.name, c.overall()]
		if cm.titles > 0:
			sub += "   %d TITLE%s" % [cm.titles, "" if cm.titles == 1 else "S"]
		_txt(Vector2(W * 0.5, 218 * u), sub, int(20 * u), dim, HORIZONTAL_ALIGNMENT_CENTER, W)

	# ---- left: next game, news, choices ----
	var y := 290.0 * u
	var g := cm.next_game()
	if not g.is_empty():
		_txt(Vector2(x, y), "NEXT:  %s" % g["label"], int(22 * u), Color.WHITE)
		_txt(Vector2(x, y + 32 * u), "vs %s  (%d OVR)" % [g["opp_name"], g["opp_ovr"]], int(26 * u), Color.WHITE)
		y += 80 * u
	for line in cm.news:
		_txt(Vector2(x, y), line, int(16 * u), Color(0.92, 0.94, 1.0), HORIZONTAL_ALIGNMENT_LEFT, 750 * u)
		y += 26 * u
	y = maxf(y + 20 * u, 520 * u)
	var r := rows()
	row = mini(row, r.size() - 1)
	for i in r.size():
		var sel := i == row
		var col := Color(1.0, 0.88, 0.3) if sel else Color(0.85, 0.88, 0.95)
		if sel:
			draw_rect(Rect2(x - 16 * u, y - 30 * u, 520 * u, 42 * u), Color(1, 1, 1, 0.08))
		var lab: String = LABELS[r[i]]
		if r[i] == "new" and confirm_new:
			lab = "PRESS AGAIN TO START OVER"
		if r[i] == "myp":
			lab += "   (%d PTS TO SPEND)" % c.points
		_txt(Vector2(x, y), lab, int(26 * u), col)
		y += 46 * u

	# ---- right: standings or bracket, then history ----
	var rx := W * 0.5 + 170 * u
	var ry := 290.0 * u
	if cm.active and cm.stage == "pro":
		_txt(Vector2(rx, ry), "STANDINGS" if not cm.playoffs else "PLAYOFFS   (BEST OF 3)", int(20 * u), dim)
		ry += 30 * u
		if not cm.playoffs:
			var st := cm.standings()
			for k in st.size():
				var ti: int = st[k]
				var col2 := Color(1.0, 0.88, 0.3) if ti == cm.me else (Color(0.9, 0.92, 1.0) if k < CareerMode.PLAYOFF_TEAMS else Color(0.6, 0.65, 0.75))
				_txt(Vector2(rx, ry), "%2d  %s" % [k + 1, cm.teams[ti]["n"]], int(16 * u), col2)
				_txt(Vector2(rx + 300 * u, ry), "%d-%d" % [cm.wl[ti][0], cm.wl[ti][1]], int(16 * u), col2)
				ry += 21 * u
		else:
			for k in cm.series.size():
				var a: int = cm.alive[k * 2]
				var b: int = cm.alive[k * 2 + 1]
				var col3 := Color(1.0, 0.88, 0.3) if (a == cm.me or b == cm.me) else Color(0.9, 0.92, 1.0)
				_txt(Vector2(rx, ry), "%s  %d - %d  %s" % [cm.teams[a]["a"], cm.series[k][0], cm.series[k][1], cm.teams[b]["a"]], int(18 * u), col3)
				ry += 26 * u
	elif cm.active:
		_txt(Vector2(rx, ry), "TEAMS LEFT: %d OF %d" % [cm.alive.size(), cm.teams.size()], int(20 * u), dim)
		ry += 30 * u
		if cm.alive.size() <= 16:
			for k in range(0, cm.alive.size(), 2):
				if k + 1 >= cm.alive.size():
					break
				var a2: int = cm.alive[k]
				var b2: int = cm.alive[k + 1]
				var col4 := Color(1.0, 0.88, 0.3) if (a2 == cm.me or b2 == cm.me) else Color(0.9, 0.92, 1.0)
				_txt(Vector2(rx, ry), "%s (%d)  vs  %s (%d)" % [cm.teams[a2]["n"], int(cm.teams[a2]["o"]), cm.teams[b2]["n"], int(cm.teams[b2]["o"])], int(16 * u), col4)
				ry += 22 * u
	if not cm.history.is_empty():
		ry = maxf(ry + 20 * u, 640 * u)
		_txt(Vector2(rx, ry), "CAREER SO FAR", int(18 * u), dim)
		ry += 26 * u
		var from := maxi(cm.history.size() - 6, 0)
		for k in range(from, cm.history.size()):
			_txt(Vector2(rx, ry), cm.history[k], int(14 * u), Color(0.85, 0.88, 0.95), HORIZONTAL_ALIGNMENT_LEFT, 560 * u)
			ry += 20 * u

	var hint := "Up / Down: choose     Enter / A: select     Esc / B: back"
	if r[row] == "sim":
		hint = "Sim your game from the team ratings. It counts, but pays fewer upgrade points than playing it."
	elif r[row] == "play":
		hint = "Quarter length, difficulty and YOU CONTROL come from the main menu."
	elif r[row] == "declare":
		hint = "Go to the draft now. Your pick depends on your overall, how you played and how far your team went."
	elif r[row] == "stay":
		hint = "Another college year: more games to grow, and your draft stock starts fresh."
	_txt(Vector2(W * 0.5, 870 * u), hint, int(18 * u), dim, HORIZONTAL_ALIGNMENT_CENTER, W)
