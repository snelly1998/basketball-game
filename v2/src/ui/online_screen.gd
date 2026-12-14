class_name OnlineScreen
extends Control
## The online lobby, drawn like the title menu and driven by keyboard or
## gamepad. Three faces:
## - HOST: your addresses and join codes to tell friends, who has joined,
##   your own team and position, and START GAME.
## - JOIN: your name, the host's address or code, the games found on your
##   own network, and the team and position you want.
## - WAIT: joined and waiting for the host to start; you can still change
##   team and position.
## Your name, the last address and your picks are remembered.

signal start_pressed
signal closed
signal join_pressed(addr: String)

enum Mode { HOST, JOIN, WAIT }

const CFG := "user://online.cfg"

var mode: int = Mode.JOIN
var net: NetGame
var lineups := ["TTMML", "TTMML"]
var name_s := ""
var addr_s := ""
var row := 0
var status := ""
var _font: Font
var _prev := {}
var _t := 0.0
var _copied_t := 0.0


func _ready() -> void:
	set_anchors_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_font = ThemeDB.fallback_font
	visible = false
	_load()


func _load() -> void:
	var c := ConfigFile.new()
	if c.load(CFG) == OK:
		name_s = str(c.get_value("online", "name", ""))
		addr_s = str(c.get_value("online", "addr", ""))
		if net != null:
			net.want_team = int(c.get_value("online", "team", 0))
			net.want_lock = int(c.get_value("online", "lock", -1))
	if name_s == "":
		name_s = OS.get_environment("USERNAME") if OS.get_environment("USERNAME") != "" else OS.get_environment("USER")
		name_s = NetGame.clean_name(name_s.to_upper())
	if net != null:
		net.my_name = NetGame.clean_name(name_s)


func save() -> void:
	var c := ConfigFile.new()
	c.set_value("online", "name", name_s)
	c.set_value("online", "addr", addr_s)
	c.set_value("online", "team", net.want_team)
	c.set_value("online", "lock", net.want_lock)
	c.save(CFG)


func open(mode_: int) -> void:
	if net != null and name_s != "":
		net.my_name = NetGame.clean_name(name_s)
	mode = mode_
	visible = true
	row = 3 if mode == Mode.HOST else (4 if mode == Mode.JOIN and addr_s != "" else (1 if mode == Mode.JOIN else 2))
	status = ""
	_prev.clear()
	_t = 0.0
	net.listen_lan(mode == Mode.JOIN)


func close() -> void:
	visible = false
	if net != null:
		net.listen_lan(false)


func _rows() -> Array:
	match mode:
		Mode.HOST:
			return ["YOUR NAME", "TEAM", "POSITION", "START GAME", "COPY JOIN CODE", "BACK"]
		Mode.WAIT:
			return ["TEAM", "POSITION", "LEAVE"]
	var r := ["YOUR NAME", "HOST ADDRESS OR CODE", "TEAM", "POSITION", "CONNECT"]
	for ip in _found_ips():
		r.append("JOIN  %s" % _found_label(ip))
	r.append("BACK")
	return r


func _found_ips() -> Array:
	var ips: Array = net.found.keys()
	ips.sort()
	return ips


func _found_label(ip: String) -> String:
	var g: Dictionary = net.found[ip]
	var who := "%s's game" % g["name"] if str(g.get("name", "")) != "" else ip
	return "%s   (%d playing)" % [who, int(g["n"])]


## The row being typed into, or "".
func _text_row() -> String:
	var r: String = _rows()[row]
	if r == "YOUR NAME":
		return "name"
	if r == "HOST ADDRESS OR CODE":
		return "addr"
	return ""


func _pressed(n: String, now: bool) -> bool:
	var was: bool = _prev.get(n, true)
	_prev[n] = now
	return now and not was


func _process(dt: float) -> void:
	if not visible:
		return
	_t += dt
	_copied_t = maxf(_copied_t - dt, 0.0)
	size = get_viewport_rect().size
	var typing := _text_row() != ""
	var up := Input.is_physical_key_pressed(KEY_UP)
	var down := Input.is_physical_key_pressed(KEY_DOWN)
	var left := Input.is_physical_key_pressed(KEY_LEFT)
	var right := Input.is_physical_key_pressed(KEY_RIGHT)
	var ok := Input.is_physical_key_pressed(KEY_ENTER) or Input.is_physical_key_pressed(KEY_KP_ENTER)
	if not typing:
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
	queue_redraw()
	if _t < 0.25:
		return
	var rows := _rows()
	row = clampi(row, 0, rows.size() - 1)
	if e_back:
		_leave()
		return
	if e_up:
		_commit_name()
		row = (row + rows.size() - 1) % rows.size()
	if e_down:
		_commit_name()
		row = (row + 1) % rows.size()
	var dx := (1 if e_right else 0) - (1 if e_left else 0)
	var r: String = rows[row]
	match r:
		"TEAM":
			if dx != 0 or e_ok:
				net.set_mine(1 - net.want_team, net.want_lock)
				save()
		"POSITION":
			if dx != 0 or e_ok:
				var d := dx if dx != 0 else 1
				net.set_mine(net.want_team, (net.want_lock + 1 + d + 6) % 6 - 1)
				save()
		"START GAME":
			if e_ok:
				_commit_name()
				start_pressed.emit()
		"COPY JOIN CODE":
			if e_ok:
				var best := _best_address()
				if best.size() > 0:
					DisplayServer.clipboard_set(NetGame.code_for(best[1], net.port))
					_copied_t = 2.5
		"CONNECT", "HOST ADDRESS OR CODE":
			if e_ok and addr_s.strip_edges() != "":
				_commit_name()
				save()
				_connect(addr_s.strip_edges())
		"YOUR NAME":
			if e_ok:
				_commit_name()
				row += 1
		"BACK", "LEAVE":
			if e_ok:
				_leave()
		_:
			if e_ok and r.begins_with("JOIN"):
				_commit_name()
				var ips := _found_ips()
				var i := row - 5
				if i >= 0 and i < ips.size():
					_connect(ips[i] + ":" + str(int(net.found[ips[i]]["port"])))


func _connect(a: String) -> void:
	status = "Connecting to %s ..." % a
	join_pressed.emit(a)


func _leave() -> void:
	save()
	closed.emit()


func _commit_name() -> void:
	var n := NetGame.clean_name(name_s.to_upper())
	if n != net.my_name:
		net.my_name = n
		if net.is_host and net.roster.has(1):
			net.roster[1]["name"] = n
			net._send_roster()
		save()


func _best_address() -> Array:
	var a := net.addresses()
	return a[0] if a.size() > 0 else []


func _input(event: InputEvent) -> void:
	if not visible:
		return
	var which := _text_row()
	if which == "":
		return
	var k := event as InputEventKey
	if k == null or not k.pressed:
		return
	var s := name_s if which == "name" else addr_s
	if k.keycode == KEY_BACKSPACE:
		s = s.substr(0, maxi(s.length() - 1, 0))
	elif k.keycode == KEY_V and (k.ctrl_pressed or k.meta_pressed):
		s += DisplayServer.clipboard_get().strip_edges().substr(0, 40)
	elif k.unicode >= 32 and k.unicode < 127 and s.length() < (14 if which == "name" else 40):
		var ch := char(k.unicode)
		var good := ch.is_valid_int() or (ch.to_lower() >= "a" and ch.to_lower() <= "z") or ch == "-"
		if which == "name":
			good = good or ch == " "
			ch = ch.to_upper()
		else:
			good = good or ch == "." or ch == ":"
		if good:
			s += ch
	else:
		return
	if which == "name":
		name_s = s
	else:
		addr_s = s
	get_viewport().set_input_as_handled()


# ------------------------------------------------------------- drawing
func _txt(pos: Vector2, s: String, sz: int, col: Color, align := HORIZONTAL_ALIGNMENT_LEFT, w := 800.0) -> void:
	var p := pos - Vector2(w * 0.5, 0) if align == HORIZONTAL_ALIGNMENT_CENTER else pos
	draw_string_outline(_font, p, s, align, w, sz, maxi(sz / 7, 2), Color(0, 0, 0, 0.8))
	draw_string(_font, p, s, align, w, sz, col)


func _pos_label(team: int, lock: int) -> String:
	if lock < 0:
		return "ANY (FOLLOW THE BALL)"
	var kinds: String = lineups[team]
	var kind := kinds[lock] if lock < kinds.length() else ""
	var nm: String = {"T": "Tim", "M": "Malcolm", "L": "Larry"}.get(kind, "")
	return "%s  %s" % [NetGame.POSITIONS[lock + 1], nm]


func _draw() -> void:
	if size.y < 50.0:
		return
	var W := size.x
	var u := size.y / 900.0
	draw_rect(Rect2(0, 0, W, size.y), Color(0.02, 0.03, 0.06, 0.72))
	var title: String = ["HOST ONLINE GAME", "JOIN ONLINE GAME", "ONLINE LOBBY"][mode]
	_txt(Vector2(W * 0.5, 110 * u), title, int(60 * u), Color.WHITE, HORIZONTAL_ALIGNMENT_CENTER, W)
	var cols := [Color(0.25, 0.55, 1.0), Color(0.95, 0.25, 0.2)]
	var team_names := ["HOME", "AWAY"]
	# ---- left: the rows ----
	var x := W * 0.5 - 600 * u
	var y := 210.0 * u
	var rows := _rows()
	for i in rows.size():
		var sel := i == row
		var c := Color(1.0, 0.88, 0.3) if sel else Color(0.85, 0.88, 0.95)
		if sel:
			draw_rect(Rect2(x - 20 * u, y - 32 * u, 640 * u, 46 * u), Color(1, 1, 1, 0.08))
		var r: String = rows[i]
		var lsz := 26 if not r.begins_with("JOIN ") else 22
		_txt(Vector2(x, y), r, int(lsz * u), c)
		var vx := x + 300 * u
		var cur := "_" if (sel and int(_t * 2.0) % 2 == 0) else ""
		match r:
			"YOUR NAME":
				_txt(Vector2(vx, y), name_s + cur, int(26 * u), Color.WHITE)
			"HOST ADDRESS OR CODE":
				_txt(Vector2(vx, y), addr_s + cur, int(26 * u), Color.WHITE)
			"TEAM":
				_txt(Vector2(vx, y), team_names[net.want_team], int(26 * u), cols[net.want_team])
			"POSITION":
				_txt(Vector2(vx, y), _pos_label(net.want_team, net.want_lock), int(22 * u), c)
			"COPY JOIN CODE":
				if _copied_t > 0.0:
					_txt(Vector2(vx, y), "COPIED", int(22 * u), Color(0.4, 1.0, 0.5))
		y += 52.0 * u
	# ---- right: who is here, and (host) how friends get in ----
	var rx := W * 0.5 + 80 * u
	var ry := 210.0 * u
	if mode == Mode.HOST:
		_txt(Vector2(rx, ry), "TELL YOUR FRIENDS", int(22 * u), Color(0.6, 0.75, 1.0))
		ry += 36 * u
		var addrs := net.addresses()
		if addrs.is_empty():
			_txt(Vector2(rx, ry), "No network found", int(20 * u), Color(1, 0.6, 0.4))
			ry += 30 * u
		for a in addrs.slice(0, 4):
			_txt(Vector2(rx, ry), a[0], int(15 * u), Color(0.65, 0.7, 0.8))
			_txt(Vector2(rx + 150 * u, ry), "%s   code %s" % [a[1], NetGame.code_for(a[1], net.port)], int(20 * u), Color.WHITE)
			ry += 30 * u
		var up_s := ""
		match net.upnp_state:
			"trying":
				up_s = "Asking your router to open port %d ..." % net.port
			"open":
				up_s = "Router opened port %d: friends anywhere can use the INTERNET code." % net.port
			"failed":
				up_s = "Router did not open the port. Friends away from home: use Tailscale (see ONLINE.md)."
		_txt(Vector2(rx, ry + 4 * u), up_s, int(15 * u), Color(0.75, 0.8, 0.9), HORIZONTAL_ALIGNMENT_LEFT, 560 * u)
		ry += 50 * u
	_txt(Vector2(rx, ry), "PLAYERS (%d)" % net.roster.size(), int(22 * u), Color(0.6, 0.75, 1.0))
	ry += 36 * u
	var ids: Array = net.roster.keys()
	ids.sort()
	for id in ids:
		var e: Dictionary = net.roster[id]
		var t := int(e["team"])
		draw_rect(Rect2(rx, ry - 18 * u, 10 * u, 22 * u), cols[t])
		var who := str(e["name"])
		if id == 1:
			who += "  (host)"
		if id == net.my_id:
			who += "  (you)"
		_txt(Vector2(rx + 20 * u, ry), who, int(20 * u), Color.WHITE)
		_txt(Vector2(rx + 300 * u, ry), NetGame.POSITIONS[int(e["lock"]) + 1], int(18 * u), Color(0.8, 0.85, 0.95))
		if id != 1:
			var ping := int(e.get("ping", 0))
			var pc := Color(0.5, 1.0, 0.5) if ping < 80 else (Color(1.0, 0.85, 0.3) if ping < 160 else Color(1.0, 0.45, 0.35))
			_txt(Vector2(rx + 380 * u, ry), "%d ms" % ping, int(18 * u), pc)
		ry += 30 * u
	if net.roster.is_empty():
		_txt(Vector2(rx, ry), "Not connected yet", int(18 * u), Color(0.65, 0.7, 0.8))
	# ---- bottom hint and status ----
	var hint := ""
	match mode:
		Mode.HOST:
			hint = "Friends pick JOIN ONLINE GAME and type a code or address. Everyone nobody plays is CPU. People can join after the start too."
		Mode.JOIN:
			hint = "Type the host's code or address (on their lobby screen), then Enter. Games on your own network show up here by themselves."
		Mode.WAIT:
			hint = "Waiting for %s to start the game." % (str(net.roster[1]["name"]) if net.roster.has(1) else "the host")
	_txt(Vector2(W * 0.5, size.y - 120 * u), hint, int(18 * u), Color(0.75, 0.8, 0.9), HORIZONTAL_ALIGNMENT_CENTER, W * 0.9)
	if status != "":
		_txt(Vector2(W * 0.5, size.y - 80 * u), status, int(21 * u), Color(1.0, 0.8, 0.4), HORIZONTAL_ALIGNMENT_CENTER, W * 0.9)
	_txt(Vector2(W * 0.5, size.y - 40 * u), "Up / Down: choose     Left / Right: change     Enter / A: select     Esc / B: back", int(16 * u), Color(0.6, 0.65, 0.75), HORIZONTAL_ALIGNMENT_CENTER, W)
