extends Control
## Scoreboard, shot meter with the green window, contest readout, shot
## feedback and banners, drawn directly with the canvas API.

const Player = preload("res://scripts/player.gd")

const C_PANEL := Color(0.05, 0.06, 0.09, 0.86)
const C_TEXT := Color(0.95, 0.96, 0.98)
const C_DIM := Color(0.62, 0.66, 0.74)
const C_GREEN := Color(0.2, 0.92, 0.42)
const C_YELLOW := Color(1.0, 0.8, 0.2)
const C_RED := Color(1.0, 0.33, 0.3)

var game
var cam: Camera3D
var font: Font
var show_help := true
var _panel := StyleBoxFlat.new()


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	font = ThemeDB.fallback_font
	_panel.bg_color = C_PANEL
	_panel.set_corner_radius_all(8)


func _process(_d: float) -> void:
	size = get_viewport_rect().size
	queue_redraw()


func _text(pos: Vector2, s: String, size: int, col: Color, align := HORIZONTAL_ALIGNMENT_LEFT, width := -1.0) -> void:
	draw_string(font, pos, s, align, width, size, col)


func _draw() -> void:
	if game == null:
		return
	_draw_scoreboard()
	_draw_meter()
	_draw_feedback()
	_draw_banner()
	_draw_user_tag()
	_draw_player_labels()
	_draw_icon_pass()
	if show_help:
		_draw_help()


func _draw_scoreboard() -> void:
	var w := 560.0
	var x := (size.x - w) * 0.5
	var r := Rect2(x, 14, w, 58)
	draw_style_box(_panel, r)
	for t in 2:
		var col: Color = game.TEAM_COLORS[t]
		var bx := x + (14.0 if t == 0 else w - 214.0)
		draw_rect(Rect2(bx, 26, 6, 34), col)
		_text(Vector2(bx + 16, 50), game.TEAM_NAMES[t], 18, C_TEXT)
		_text(Vector2(bx + 100, 56), str(game.score[t]), 34, C_TEXT, HORIZONTAL_ALIGNMENT_RIGHT, 90)
		if game.offense == t and game.phase_is_live():
			draw_circle(Vector2(bx + 82, 43), 4, C_YELLOW)
	var clock: float = game.game_clock
	var mins := int(clock) / 60
	var secs := int(clock) % 60
	var ctext := "%d:%02d" % [mins, secs] if clock >= 10.0 else "%.1f" % clock
	_text(Vector2(x + w * 0.5 - 60, 38), game.period_name(), 15, C_DIM, HORIZONTAL_ALIGNMENT_CENTER, 120)
	_text(Vector2(x + w * 0.5 - 60, 62), ctext, 24, C_TEXT, HORIZONTAL_ALIGNMENT_CENTER, 120)
	# shot clock
	var sc_rect := Rect2(x + w * 0.5 - 28, 78, 56, 30)
	draw_style_box(_panel, sc_rect)
	var sc: float = game.shot_clock
	var sc_col := C_RED if sc < 5.0 else C_YELLOW
	_text(Vector2(sc_rect.position.x, sc_rect.position.y + 23), str(ceili(sc)), 20, sc_col, HORIZONTAL_ALIGNMENT_CENTER, 56)


func _grade_color(grade: String) -> Color:
	if grade == "GREEN":
		return C_GREEN
	if grade.begins_with("SLIGHTLY"):
		return C_YELLOW
	return C_RED


func _contest_color(c: float) -> Color:
	if c < 0.12:
		return C_GREEN
	if c < 0.4:
		return C_YELLOW.lerp(C_GREEN, 0.4)
	if c < 0.7:
		return C_YELLOW
	return C_RED


func _draw_meter() -> void:
	var p = game.user_player
	var ls: Dictionary = game.last_shot
	var shooting: bool = p != null and p.state == Player.State.SHOOTING and not p.shot_released
	var after: bool = not ls.is_empty() and ls.get("user", false) and ls.get("t", 9.0) < 0.9
	if not shooting and not after:
		return
	var who = p if shooting else ls["shooter"]
	var anchor: Vector3 = who.global_position + Vector3(0, 1.3, 0)
	if cam.is_position_behind(anchor):
		return
	var sp := cam.unproject_position(anchor) + Vector2(64, 0)
	var h := 160.0
	var w := 20.0
	var bottom := sp.y + h * 0.5
	var frame := Rect2(sp.x - 4, sp.y - h * 0.5 - 4, w + 8, h + 8)
	draw_style_box(_panel, frame)
	var fill: float = who.shot_fill if shooting else ls["fill"]
	var contest: float = game.live_contest if shooting else ls["contest"]
	var hw: float = game.green_half_width(who, contest) if shooting else ls["hw"]
	var gc: float = game.GREEN_CENTER
	# green window
	var g0 := bottom - (gc + hw) * h
	var g1 := bottom - (gc - hw) * h
	draw_rect(Rect2(sp.x, g0, w, g1 - g0), Color(C_GREEN, 0.85))
	# fill bar
	var fcol := Color(0.97, 0.97, 0.97)
	if not shooting:
		fcol = _grade_color(ls["grade"])
	draw_rect(Rect2(sp.x + 4, bottom - fill * h, w - 8, fill * h), fcol)
	draw_rect(Rect2(sp.x - 6, bottom - fill * h - 1.5, w + 12, 3), fcol)
	# live contest under the meter
	var label: String = game.contest_label(contest)
	if shooting and who.shot_contact > 0.15:
		label += " + BUMPED"
	_text(Vector2(sp.x - 70, bottom + 24), label, 11, _contest_color(contest), HORIZONTAL_ALIGNMENT_CENTER, w + 140)


## The release on the last shot: a small, airy readout under the shot clock.
## Timing on top, the shot's details spaced out underneath.
func _draw_feedback() -> void:
	var ls: Dictionary = game.last_shot
	if ls.is_empty() or ls.get("t", 9.0) > 2.4:
		return
	var a := clampf((2.4 - ls["t"]) / 0.4, 0.0, 1.0)
	var grade: String = ls["grade"]
	if grade == "BLOCKED":
		return
	var title := "GREEN" if grade == "GREEN" else grade
	var label: String = ls["label"]
	if ls.get("bumped", false):
		label += " + bumped"
	var parts := [str(ls.get("type", "JUMPER")).capitalize(), label.capitalize(),
		"%d%%" % int(round(ls["chance"] * 100.0))]
	var cx := size.x * 0.5
	var w := 380.0
	var r := Rect2(cx - w * 0.5, 120, w, 50)
	var sb := _panel.duplicate()
	sb.bg_color = Color(C_PANEL, 0.55 * a)
	draw_style_box(sb, r)
	draw_rect(Rect2(cx - w * 0.5 + 12, 131, 4, 28), Color(game.TEAM_COLORS[ls["team"]], a))
	_text(Vector2(cx - w * 0.5, 140), title, 14, Color(_grade_color(grade), a), HORIZONTAL_ALIGNMENT_CENTER, w)
	# details spread across the panel instead of run together
	var col_w := (w - 40.0) / parts.size()
	for k in parts.size():
		_text(Vector2(cx - w * 0.5 + 20 + col_w * k, 161), parts[k], 11,
			Color(C_DIM if k != 1 else _contest_color(ls["contest"]), a), HORIZONTAL_ALIGNMENT_CENTER, col_w)


func _draw_banner() -> void:
	# only the end of the game gets a banner; plays speak for themselves
	if game.phase != "final" or game.banner == "":
		return
	var a := 1.0
	var cy := size.y * 0.42
	var r := Rect2(size.x * 0.5 - 300, cy - 40, 600, 64)
	var sb := _panel.duplicate()
	sb.bg_color = Color(C_PANEL, C_PANEL.a * a)
	draw_style_box(sb, r)
	_text(Vector2(size.x * 0.5 - 300, cy + 4), game.banner, 30, Color(C_TEXT, a), HORIZONTAL_ALIGNMENT_CENTER, 600)
	if game.phase == "final":
		_text(Vector2(size.x * 0.5 - 300, cy + 60), "Press R to play again", 16, C_DIM, HORIZONTAL_ALIGNMENT_CENTER, 600)


func _draw_user_tag() -> void:
	var p = game.user_player
	if p == null:
		return
	var anchor: Vector3 = p.global_position + Vector3(0, 2.35, 0)
	if cam.is_position_behind(anchor):
		return
	var sp := cam.unproject_position(anchor)
	var col: Color = game.TEAM_COLORS[p.team]
	draw_colored_polygon(PackedVector2Array([sp + Vector2(-9, -12), sp + Vector2(9, -12), sp + Vector2(0, 0)]), col.lightened(0.3))
	_text(sp + Vector2(-40, -18), "#%d %s" % [p.number, p.role], 13, C_TEXT, HORIZONTAL_ALIGNMENT_CENTER, 80)
	# stamina: green when fresh, yellow then red as the legs go
	var e: float = p.energy
	var bar := Rect2(sp + Vector2(-22, -28), Vector2(44, 4))
	draw_rect(bar, Color(0, 0, 0, 0.55))
	var ecol := Color(0.3, 0.9, 0.4) if e > 0.55 else (Color(1.0, 0.8, 0.2) if e > 0.3 else Color(1.0, 0.3, 0.25))
	draw_rect(Rect2(bar.position, Vector2(44.0 * e, 4)), ecol)


## Dribble move names under your player, and SCREEN / ROLL over screeners.
func _draw_player_labels() -> void:
	var up = game.user_player
	if up != null and up.last_move_t < 0.8 and up.last_move != "":
		var anchor: Vector3 = up.global_position
		if not cam.is_position_behind(anchor):
			var sp := cam.unproject_position(anchor) + Vector2(0, 26)
			var a := clampf((0.8 - up.last_move_t) / 0.25, 0.0, 1.0)
			_text(sp - Vector2(100, 0), up.last_move, 15, Color(C_YELLOW, a), HORIZONTAL_ALIGNMENT_CENTER, 200)
	for p in game.players:
		var label := ""
		if p.alley_t > 0.0:
			label = "ALLEY"
		elif p.posting:
			label = "POST"
		elif p.screen_t > 0.0:
			label = "SCREEN"
		elif p.roll_t > 0.0:
			label = "ROLL"
		if label == "" or p.team != game.human_team:
			continue
		var anchor2: Vector3 = p.global_position + Vector3(0, 2.3, 0)
		if cam.is_position_behind(anchor2):
			continue
		var sp2 := cam.unproject_position(anchor2)
		_text(sp2 - Vector2(50, 0), label, 13, C_TEXT, HORIZONTAL_ALIGNMENT_CENTER, 100)


## RB held: button icons over each teammate for icon passing.
func _draw_icon_pass() -> void:
	var h = game.human
	if h == null or not h.icon_mode or game.autoplay:
		return
	var cols := {"A": C_GREEN, "B": C_RED, "X": Color(0.35, 0.6, 1.0), "Y": C_YELLOW}
	var keys := {"A": "K", "B": "L", "X": "J", "Y": "I"}
	for i in mini(h.icon_targets.size(), 4):
		var m = game.teams[game.human_team][h.icon_targets[i]]
		var anchor: Vector3 = m.global_position + Vector3(0, 2.55, 0)
		if cam.is_position_behind(anchor):
			continue
		var sp := cam.unproject_position(anchor)
		var b: String = h.ICON_BUTTONS[i]
		draw_circle(sp, 15, cols[b])
		_text(sp + Vector2(-15, 6), b, 17, Color(0.05, 0.05, 0.08), HORIZONTAL_ALIGNMENT_CENTER, 30)
		_text(sp + Vector2(-30, 32), keys[b], 12, C_TEXT, HORIZONTAL_ALIGNMENT_CENTER, 60)


func _draw_help() -> void:
	var lines := [
		"WASD move  ·  Shift sprint  ·  Arrows: tap = dribble/post moves, hold = shot stick  ·  V camera  ·  P pause",
		"Offence: hold J shoot (tap = pump fake)  ·  K pass  ·  L bounce  ·  I lob, I I alley-oop  ·  U post up  ·  O+button icon pass  ·  Q call play",
		"Defence: J steal  ·  I/Space block, rebound  ·  U intense D  ·  hold Down arrow (or H) hands up  ·  K switch  ·  1-4 coaching",
		"Coach: " + game.coaching_text(game.human_team),
	]
	var y := size.y - 18.0 - (lines.size() - 1) * 20.0
	for l in lines:
		_text(Vector2(18, y), l, 14, C_DIM)
		y += 20.0
	var st: Dictionary = game.stats
	var fg := "FG  HOME %d/%d  ·  CPU %d/%d  ·  Greens %d" % [st["fgm"][0], st["fga"][0], st["fgm"][1], st["fga"][1], st["greens"]]
	_text(Vector2(size.x - 420, size.y - 18), fg, 14, C_DIM, HORIZONTAL_ALIGNMENT_RIGHT, 400)
