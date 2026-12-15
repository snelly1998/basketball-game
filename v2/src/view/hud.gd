class_name Hud
extends Control
## Scoreboard, clocks, shot meter and messages, drawn straight onto the screen.

var m: Match
var cam: Camera3D
var rig: RigView
var alpha := 1.0
var show_help := false
var paused := false
var net_text := ""
var career: Career            # set when a finished game has paid your player
var caption_fx := ""          # --captions: which green effect and celebration are playing
var caption_celeb := ""
var caption_fx_col := Color(0.45, 1.0, 0.55)
var _toast := ""
var _toast_t := 0.0
var caption_celeb_col := Color(1.0, 0.92, 0.45)
var names := ["HOME", "AWAY"]
var cols := [Color(0.25, 0.55, 1.0), Color(0.95, 0.25, 0.2)]
var _font: Font
var _flash := 0.0
var _flash_text := ""
var _flash_col := Color.WHITE
var all_meters := false       # draw a meter over every shooter, not only your own


func _ready() -> void:
	set_anchors_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_font = ThemeDB.fallback_font


func flash(text: String, col: Color, t := 1.2) -> void:
	_flash_text = text
	_flash_col = col
	_flash = t


func _process(dt: float) -> void:
	_flash = maxf(_flash - dt, 0.0)
	_toast_t = maxf(_toast_t - dt, 0.0)
	queue_redraw()


## A short note in the corner, e.g. a crate earned.
func toast(s: String) -> void:
	_toast = s
	_toast_t = 2.5


func _txt(pos: Vector2, s: String, size: int, col: Color, align := HORIZONTAL_ALIGNMENT_CENTER, w := 400.0) -> void:
	var p := pos - Vector2(w * 0.5, 0) if align == HORIZONTAL_ALIGNMENT_CENTER else pos
	draw_string_outline(_font, p, s, align, w, size, maxi(size / 7, 2), Color(0, 0, 0, 0.75))
	draw_string(_font, p, s, align, w, size, col)


func _draw() -> void:
	size = get_viewport_rect().size
	if m == null or size.y < 50.0:
		return
	var W := size.x
	var u := size.y / 900.0
	# ---- scoreboard (drawn larger so it reads on a small screen) ----
	var us := u * 1.4
	var bw := 560.0 * us
	var bh := 54.0 * us
	var x0 := (W - bw) * 0.5
	var y0 := 16.0 * us
	draw_rect(Rect2(x0, y0, bw, bh), Color(0.05, 0.06, 0.09, 0.86))
	draw_rect(Rect2(x0, y0, 8 * us, bh), cols[0])
	draw_rect(Rect2(x0 + bw - 8 * us, y0, 8 * us, bh), cols[1])
	_txt(Vector2(x0 + 80 * us, y0 + 37 * us), names[0], int(22 * us), Color(0.85, 0.88, 0.95), HORIZONTAL_ALIGNMENT_CENTER, 140 * us)
	_txt(Vector2(x0 + 175 * us, y0 + 41 * us), str(m.score[0]), int(34 * us), Color.WHITE, HORIZONTAL_ALIGNMENT_CENTER, 80 * us)
	_txt(Vector2(x0 + bw - 80 * us, y0 + 37 * us), names[1], int(22 * us), Color(0.85, 0.88, 0.95), HORIZONTAL_ALIGNMENT_CENTER, 140 * us)
	_txt(Vector2(x0 + bw - 175 * us, y0 + 41 * us), str(m.score[1]), int(34 * us), Color.WHITE, HORIZONTAL_ALIGNMENT_CENTER, 80 * us)
	var c := int(ceil(m.clock))
	var cs := "%d:%02d" % [c / 60, c % 60]
	if m.clock < 10.0:
		cs = "%.1f" % m.clock
	_txt(Vector2(W * 0.5 - 34 * us, y0 + 24 * us), m.period_name(), int(15 * us), Color(0.7, 0.75, 0.85), HORIZONTAL_ALIGNMENT_CENTER, 80 * us)
	_txt(Vector2(W * 0.5 - 34 * us, y0 + 46 * us), cs, int(22 * us), Color.WHITE, HORIZONTAL_ALIGNMENT_CENTER, 90 * us)
	var sc := int(ceil(m.shot_clock))
	_txt(Vector2(W * 0.5 + 38 * us, y0 + 41 * us), str(sc), int(28 * us), Color(1.0, 0.75, 0.2) if sc > 5 else Color(1.0, 0.3, 0.25), HORIZONTAL_ALIGNMENT_CENTER, 60 * us)
	# team fouls (yellow once the other team is in the bonus)
	for t in 2:
		var fx := x0 + (80 * us if t == 0 else bw - 80 * us)
		var fc := Color(1.0, 0.8, 0.25) if m.team_fouls[t] >= Match.BONUS else Color(0.6, 0.65, 0.75)
		_txt(Vector2(fx, y0 + bh + 15 * us), "FOULS %d" % m.team_fouls[t], int(12 * us), fc, HORIZONTAL_ALIGNMENT_CENTER, 140 * us)
	# possession dot
	if m.off_team >= 0:
		var px := x0 + (118 * us if m.off_team == 0 else bw - 118 * us)
		draw_circle(Vector2(px, y0 + bh - 8 * us), 4 * us, Color(1, 0.85, 0.3))

	# ---- shot meter ----
	# your own player's meter; when watching CPU vs CPU, every shooter's
	if cam != null:
		if m.ctrl >= 0:
			_draw_meter(m.players[m.ctrl], u)
		if all_meters or m.human_team < 0:
			for p in m.players:
				if p.idx != m.ctrl:
					_draw_meter(p, u)

	# ---- after a green: how to celebrate ----
	if m.ctrl >= 0 and cam != null and m.net_green < 0.0:
		var cp := m.players[m.ctrl]
		if cp.can_celebrate() and cp.green_t > 0.35:
			var hp := rig.joint(cp.idx, Body.HEAD, alpha) + Vector3.UP * 0.45
			if not cam.is_position_behind(hp):
				var hs := cam.unproject_position(hp)
				_txt(hs, "CELEBRATE: 1-9, 0 / D-PAD", int(15 * u), Color(0.35, 1.0, 0.5), HORIZONTAL_ALIGNMENT_CENTER, 360 * u)

	if caption_fx != "" or caption_celeb != "":
		var cy := size.y - 96 * u
		draw_rect(Rect2(W * 0.5 - 420 * u, cy - 50 * u, 840 * u, 116 * u), Color(0, 0, 0, 0.6))
		_txt(Vector2(W * 0.5, cy), ("EFFECT:  " + caption_fx) if caption_fx != "" else "", int(40 * u), caption_fx_col, HORIZONTAL_ALIGNMENT_CENTER, 840 * u)
		_txt(Vector2(W * 0.5, cy + 48 * u), ("CELLY:  " + caption_celeb) if caption_celeb != "" else "", int(40 * u), caption_celeb_col, HORIZONTAL_ALIGNMENT_CENTER, 840 * u)

	if _toast_t > 0.0:
		var ta := clampf(_toast_t * 2.0, 0.0, 1.0)
		_txt(Vector2(W - 230 * u, size.y * 0.16), _toast, int(26 * u), Color(0.45, 1.0, 0.55, ta), HORIZONTAL_ALIGNMENT_CENTER, 420 * u)

	# ---- your own player, when you are playing somebody else ----
	if m.my_idx >= 0 and m.my_idx != m.ctrl and cam != null and m.phase != Match.Ph.OVER:
		var mp := rig.joint(m.my_idx, Body.HEAD, alpha) + Vector3.UP * 0.42
		if not cam.is_position_behind(mp):
			_txt(cam.unproject_position(mp), "ME", int(15 * u), Color(1.0, 0.88, 0.3), HORIZONTAL_ALIGNMENT_CENTER, 120 * u)

	if net_text != "":
		_txt(Vector2(16 * u, size.y - 18 * u), net_text, int(16 * u), Color(0.75, 0.82, 0.95, 0.9), HORIZONTAL_ALIGNMENT_LEFT, 900 * u)

	# ---- messages ----
	if m.banner_t > 0.0:
		var a := clampf(m.banner_t * 3.0, 0.0, 1.0)
		_txt(Vector2(W * 0.5, size.y * 0.30), m.banner, int(54 * u), Color(1, 1, 1, a), HORIZONTAL_ALIGNMENT_CENTER, W)
	if _flash > 0.0:
		var a2 := clampf(_flash * 2.5, 0.0, 1.0)
		var cc := _flash_col
		cc.a = a2
		_txt(Vector2(W * 0.5, size.y * 0.22), _flash_text, int(40 * u), cc, HORIZONTAL_ALIGNMENT_CENTER, W)
	if m.phase == Match.Ph.OVER:
		draw_rect(Rect2(0, 0, W, size.y), Color(0, 0, 0, 0.45))
		var mine := maxi(m.human_team, 0)
		var win_t := "YOU WIN" if m.score[mine] > m.score[1 - mine] else "YOU LOSE"
		if m.human_team < 0:
			win_t = "%s WINS" % names[0 if m.score[0] > m.score[1] else 1]
		_txt(Vector2(W * 0.5, size.y * 0.45), win_t, int(80 * u), Color.WHITE, HORIZONTAL_ALIGNMENT_CENTER, W)
		_txt(Vector2(W * 0.5, size.y * 0.55), "%d - %d" % [m.score[0], m.score[1]], int(48 * u), Color(0.9, 0.9, 0.95), HORIZONTAL_ALIGNMENT_CENTER, W)
		if career != null and not career.last.is_empty():
			var L: Dictionary = career.last["line"]
			var cy := size.y * 0.63
			_txt(Vector2(W * 0.5, cy), "%s:  %d PTS   %d REB   %d AST   %d STL   %d BLK   %d-%d FG" % [career.name, L["pts"], L["reb"], L["ast"], L["stl"], L["blk"], L["fgm"], L["fga"]],
				int(24 * u), Color(0.92, 0.94, 1.0), HORIZONTAL_ALIGNMENT_CENTER, W)
			var pay := "+%d GAME" % career.last["game"]
			if career.last["won"]:
				pay += "   +%d WIN" % career.last["win"]
			pay += "   +%d STATS   =   +%d UPGRADE POINTS" % [career.last["perf"], career.last["total"]]
			_txt(Vector2(W * 0.5, cy + 40 * u), pay, int(28 * u), Color(1.0, 0.88, 0.3), HORIZONTAL_ALIGNMENT_CENTER, W)
			_txt(Vector2(W * 0.5, cy + 76 * u), "%d OVERALL   %d POINTS TO SPEND IN MY PLAYER" % [career.overall(), career.points],
				int(20 * u), Color(0.8, 0.85, 0.9), HORIZONTAL_ALIGNMENT_CENTER, W)
		_txt(Vector2(W * 0.5, size.y * (0.66 if career == null else 0.80)), "Press Enter / Start for the menu", int(22 * u), Color(0.8, 0.85, 0.9), HORIZONTAL_ALIGNMENT_CENTER, W)
	if paused or show_help:
		draw_rect(Rect2(0, 0, W, size.y), Color(0, 0, 0, 0.6))
		_txt(Vector2(W * 0.5, 190 * u), "PAUSED" if paused else "CONTROLS", int(54 * u), Color.WHITE, HORIZONTAL_ALIGNMENT_CENTER, W)
		var y := 270.0 * u
		_txt(Vector2(W * 0.5 - 380 * u, y), "                    KEYBOARD        GAMEPAD", int(18 * u), Color(0.6, 0.7, 0.9), HORIZONTAL_ALIGNMENT_LEFT, 900 * u)
		for line in HumanInput.help_lines():
			y += 34.0 * u
			draw_string(ThemeDB.fallback_font, Vector2(W * 0.5 - 380 * u, y), line, HORIZONTAL_ALIGNMENT_LEFT, 900 * u, int(20 * u), Color(0.92, 0.94, 1.0))
		if paused:
			_txt(Vector2(W * 0.5, y + 70 * u), "Esc / Start: resume      Enter: quit to menu", int(20 * u), Color(0.8, 0.85, 0.9), HORIZONTAL_ALIGNMENT_CENTER, W)


## The shot meter beside a shooter: it fills while the button is held, the
## green band is the release window, and the grade shows on the release.
func _draw_meter(p: Player, u: float) -> void:
	var showing := p.state == Player.St.SHOT and not p.sh_launched and p.shot != Player.Shot.LAYUP and p.shot != Player.Shot.DUNK
	if not showing and p.meter_show <= 0.0:
		return
	if p.sh_ideal <= 0.0 or p.shot == Player.Shot.LAYUP or p.shot == Player.Shot.DUNK:
		return
	var head := rig.joint(p.idx, Body.HEAD, alpha) + cam.global_basis.x * 0.55
	if cam.is_position_behind(head):
		return
	var sp := cam.unproject_position(head)
	var mh := 104.0 * u
	var mw := 15.0 * u
	var r := Rect2(sp.x, sp.y - mh * 0.5, mw, mh)
	draw_rect(r.grow(3 * u), Color(0, 0, 0, 0.75))
	var win := m.green_window(p) / p.sh_ideal
	var top := 1.0 + win * 2.6 + 0.22
	var gy0 := 1.0 - (1.0 + win) / top
	var gy1 := 1.0 - (1.0 - win) / top
	# the "good" band either side of the green
	var oy0 := 1.0 - (1.0 + win * 2.6) / top
	var oy1 := 1.0 - (1.0 - win * 2.6) / top
	draw_rect(Rect2(r.position.x, r.position.y + oy0 * mh, mw, (oy1 - oy0) * mh), Color(1.0, 0.85, 0.3, 0.35))
	draw_rect(Rect2(r.position.x, r.position.y + gy0 * mh, mw, (gy1 - gy0) * mh), Color(0.2, 0.95, 0.35))
	var fill := clampf(p.meter / top, 0.0, 1.0)
	if not showing:
		fill = clampf(((p.sh_ideal + p.sh_quality) / p.sh_ideal) / top, 0.0, 1.0)   # where it was released (online: as that person saw it)
	var fy := r.position.y + (1.0 - fill) * mh
	var green_rel := not showing and p.green
	draw_rect(Rect2(r.position.x, fy, mw, r.end.y - fy), Color(0.3, 1.0, 0.45, 0.85) if green_rel else Color(1, 1, 1, 0.6))
	if green_rel:
		var pulse := clampf(p.meter_show / 1.2, 0.0, 1.0)
		draw_rect(r.grow(3 * u + 6 * u * (1.0 - pulse)), Color(0.3, 1.0, 0.45, 0.6 * pulse), false, 3 * u)
	draw_rect(Rect2(r.position.x - 4 * u, fy - 2.0 * u, mw + 8 * u, 4 * u), Color.WHITE)
	if not showing and p.meter_grade > 0:
		var g: String = ["", "PERFECT", "GOOD", "EARLY" if p.sh_quality < 0.0 else "LATE"][p.meter_grade]
		var gc: Color = [Color.WHITE, Color(0.3, 1.0, 0.45), Color(1, 1, 1), Color(1.0, 0.6, 0.3)][p.meter_grade]
		var gs := 18
		if p.green:
			g = "GREEN"
			gc = Color(0.35, 1.0, 0.5)
			gs = 26
		_txt(Vector2(sp.x + mw * 0.5, r.position.y - 10 * u), g, int(gs * u), gc, HORIZONTAL_ALIGNMENT_CENTER, 220 * u)
