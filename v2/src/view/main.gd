extends Node3D
## Runs a match on screen: steps the simulation at 60 Hz, draws it blended
## between ticks, and feeds it the person's input.

var m: Match
var court: CourtView
var rig: RigView
var ball_view: BallView
var cam := Camera3D.new()
var hud: Hud
var sfx: Sfx
var input := HumanInput.new()
var ring: MeshInstance3D
var fade: ColorRect
var menu: Menu
var net: NetGame
var net_mode := 0            # 0 offline, 1 hosting, 2 joined somebody's game
var _snap_seen := 0
var _snap_age := 0.0
var _arg_host := false
var _arg_join := ""
var _arg_side := 0
var _net_bot := false
var _join_screen := false
var _snaps_rx := 0

var autoplay := false
var seed_ := 0
var home := "MTMML"
var away := "TTMML"
var minutes := 3.0
var difficulty := 1.0
var cam_mode := 0            # 0 broadcast, 1 drive
var paused := false
var shots_dir := ""
var shot_every := 10
var skip_s := 0.0
var quit_after := 0.0
var time_scale := 1.0
var follow := -1
var cam_arg := ""
var _frame := 0
var _focus := Vector3.ZERO
var _cam_pos := Vector3(0, 9, 20)
var _cam_look := Vector3.ZERO
var _fade_t := 0.0
var _teleport := false
var _sim_t := 0.0
var _scenario := ""
var _meter_for := -1          # --meter=N: show player N's shot meter while watching
var career: Career
var lock_my := false          # play only your own player (menu: YOU CONTROL)
var _paid := false            # this match's points are already paid
var _career_path := Career.PATH
var _no_career := false
var _open_myp := false
var cmode: CareerMode
var _cgame := {}              # the career game being played, {} otherwise
var _cmode_path := CareerMode.PATH
var _open_career := false
var _arg_cgame := false


func _ready() -> void:
	var direct := false
	for a in OS.get_cmdline_user_args():
		if a == "--autoplay":
			autoplay = true
			direct = true
		elif a == "--play":
			direct = true
		elif a.begins_with("--seed="):
			seed_ = int(a.substr(7))
		elif a.begins_with("--home="):
			home = a.substr(7)
		elif a.begins_with("--away="):
			away = a.substr(7)
		elif a.begins_with("--minutes="):
			minutes = float(a.substr(10))
		elif a.begins_with("--shots="):
			shots_dir = a.substr(8)
		elif a.begins_with("--every="):
			shot_every = int(a.substr(8))
		elif a.begins_with("--skip="):
			skip_s = float(a.substr(7))
		elif a.begins_with("--quit-after="):
			quit_after = float(a.substr(13))
		elif a.begins_with("--camera="):
			cam_arg = a.substr(9)
			if cam_arg == "drive":
				cam_mode = 1
		elif a.begins_with("--follow="):
			follow = int(a.substr(9))
		elif a.begins_with("--slowmo="):
			time_scale = float(a.substr(9))
		elif a.begins_with("--scenario="):
			_scenario = a.substr(11)
			direct = true
		elif a.begins_with("--difficulty="):
			difficulty = float(a.substr(13))
		elif a.begins_with("--meter="):
			_meter_for = int(a.substr(8))
		elif a == "--host":
			_arg_host = true
			direct = true
		elif a.begins_with("--join="):
			_arg_join = a.substr(7)
			direct = true
		elif a.begins_with("--side="):
			_arg_side = int(a.substr(7))
		elif a == "--net-bot":
			_net_bot = true
		elif a == "--join-screen":
			_join_screen = true
		elif a.begins_with("--career="):
			_career_path = a.substr(9)
		elif a == "--no-career":
			_no_career = true
		elif a == "--lock":
			lock_my = true
		elif a == "--my-player-screen":
			_open_myp = true
		elif a.begins_with("--career-mode="):
			_cmode_path = a.substr(14)
		elif a == "--career-screen":
			_open_career = true
		elif a == "--career-game":
			_arg_cgame = true
	if seed_ == 0:
		seed_ = int(Time.get_unix_time_from_system()) % 100000 + 1
	career = Career.load_from(_career_path)
	cmode = CareerMode.load_from(_cmode_path)
	court = CourtView.new()
	add_child(court)
	cam.fov = 34.0
	cam.far = 200.0
	add_child(cam)
	sfx = Sfx.new()
	add_child(sfx)
	var layer := CanvasLayer.new()
	add_child(layer)
	hud = Hud.new()
	layer.add_child(hud)
	fade = ColorRect.new()
	fade.color = Color(0, 0, 0, 0)
	fade.set_anchors_preset(Control.PRESET_FULL_RECT)
	fade.mouse_filter = Control.MOUSE_FILTER_IGNORE
	layer.add_child(fade)
	net = NetGame.new()
	net.name = "Net"
	add_child(net)
	net.joined.connect(_on_joined)
	net.left.connect(_on_net_left)
	menu = Menu.new()
	menu.net = net
	menu.career = career
	menu.cmode = cmode
	menu.start_career.connect(_on_career_start)
	menu.lock_my = lock_my
	menu.start_game.connect(_on_menu_start)
	menu.join_game.connect(_on_menu_join)
	layer.add_child(menu)
	if _arg_cgame:
		# straight into your next career game, at the --minutes / --difficulty given
		if not cmode.active:
			cmode.start(seed_)
		_on_career_start(cmode.next_game(), false)
	elif _arg_join != "":
		menu.visible = false
		hud.visible = false
		net.join(_arg_join, _arg_side)
	elif direct:
		menu.visible = false
		start_match()
		if _arg_host:
			_host()
	else:
		# a CPU game plays behind the menu
		var keep := autoplay
		autoplay = true
		start_match()
		autoplay = keep
		hud.visible = false
		if _join_screen:
			menu.joining = true
			net.listen_lan(true)
		if _open_myp:
			menu.myp.open(career)
		if _open_career:
			menu.open_career()
	if time_scale != 1.0:
		Engine.time_scale = time_scale
		Engine.physics_ticks_per_second = int(round(60.0 / time_scale)) if time_scale < 1.0 else 60
		Engine.time_scale = 1.0
		Engine.physics_ticks_per_second = int(round(60.0 * time_scale))


func _on_menu_start(h: String, a: String, mins: float, diff: float, zone_d: bool, online: bool) -> void:
	lock_my = menu.lock_my
	home = h
	away = a
	minutes = mins
	difficulty = diff
	autoplay = false
	menu.visible = false
	hud.visible = true
	seed_ = int(Time.get_unix_time_from_system()) % 100000 + 1
	start_match()
	m.zone[1] = zone_d
	if online:
		_host()


## Play your next career game: your team against the career opponent, both
## at their team ratings; quarter length, difficulty and YOU CONTROL come from the menu.
func _on_career_start(g: Dictionary, from_menu := true) -> void:
	if g.is_empty():
		return
	home = g["home"]
	away = g["away"]
	if from_menu:
		lock_my = menu.lock_my
		minutes = Menu.MINUTES[menu.min_i]
		difficulty = Menu.DIFFS[menu.diff_i][1]
	autoplay = false
	menu.visible = false
	hud.visible = true
	seed_ = int(Time.get_unix_time_from_system()) % 100000 + 1
	_cgame = g
	start_match()


func _host() -> void:
	var ok := net.host(m, {"home": home, "away": away, "minutes": minutes, "seed": seed_})
	net_mode = 1 if ok else 0
	hud.net_text = _host_text() if ok else "COULD NOT HOST (PORT %d IN USE)" % NetGame.PORT
	if not net.peers_changed.is_connected(_on_peers):
		net.peers_changed.connect(_on_peers)


func _host_text() -> String:
	var ips := NetGame.local_addresses()
	return "HOSTING  %s   PLAYERS %d" % [ips[0] if ips.size() > 0 else "", net.players_online()]


func _on_peers() -> void:
	hud.net_text = _host_text()
	hud.flash("A PLAYER JOINED" if net.players_online() > _last_online else "A PLAYER LEFT", Color.WHITE, 1.5)
	_last_online = net.players_online()


var _last_online := 1


func _on_menu_join(addr: String, side: int) -> void:
	if not net.join(addr, side):
		menu.status = "Could not connect to " + addr


## The host let us in: build a match that only mirrors what it sends.
func _on_joined(d: Dictionary) -> void:
	home = d["home"]
	away = d["away"]
	minutes = d["minutes"]
	seed_ = d["seed"]
	autoplay = false
	menu.visible = false
	hud.visible = true
	net_mode = 2
	start_match()
	m.human_team = d["team"]
	hud.net_text = "ONLINE  %s TEAM" % hud.names[m.human_team]
	_snap_seen = net.snap_n


func _on_net_left(reason: String) -> void:
	net_mode = 0
	_to_menu()
	menu.status = reason
	if _arg_join != "":
		print("NET client: ", reason)
		get_tree().quit()


func start_match() -> void:
	if rig != null:
		rig.queue_free()
		ball_view.queue_free()
		ring.queue_free()
	m = Match.new()
	if net_mode == 1:
		net.set_match(m)
	m.human_team = -1 if autoplay else 0
	m.difficulty = difficulty
	var mine := _uses_career()
	if mine:
		# your own player takes his spot on the home five
		home = home.substr(0, career.slot) + career.build + home.substr(career.slot + 1)
	m.setup(home, away, seed_, minutes)
	_paid = false
	if mine:
		m.set_my_player(career.slot, career.ratings, lock_my)
	if _scenario != "":
		Scenarios.apply(m, _scenario)
	var bodies: Array[Body] = []
	var limb: Array[Color] = []
	var acc: Array[Color] = []
	for p in m.players:
		bodies.append(p.body)
		if p.team == 0:
			limb.append(Color(0.93, 0.94, 0.96))
			acc.append(Color(0.13, 0.38, 0.92))
		else:
			limb.append(Color(0.10, 0.10, 0.12))
			acc.append(Color(0.88, 0.16, 0.13))
	rig = RigView.new()
	add_child(rig)
	rig.setup(bodies, limb, acc)
	ball_view = BallView.new()
	add_child(ball_view)
	ball_view.snapshot(m.ball, true)
	ring = MeshInstance3D.new()
	var tm := TorusMesh.new()
	tm.inner_radius = 0.40
	tm.outer_radius = 0.47
	tm.rings = 32
	tm.ring_segments = 4
	ring.mesh = tm
	ring.scale = Vector3(1, 0.05, 1)
	var rm := StandardMaterial3D.new()
	rm.albedo_color = Color(1.0, 0.9, 0.25)
	rm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	ring.material_override = rm
	ring.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(ring)
	hud.m = m
	hud.career = null
	hud.names = ["HOME", "AWAY"]
	if not _cgame.is_empty() and not autoplay:
		# career game: everybody but you plays at his team's overall
		for p in m.players:
			if p.idx != m.my_idx:
				p.apply_ratings(Ratings.make(_cgame["home_ovr"] if p.team == 0 else _cgame["away_ovr"]))
		hud.names = [_cgame["home_abbr"], _cgame["away_abbr"]]
	if net_mode == 0:
		hud.net_text = ""
	hud.cam = cam
	hud.rig = rig
	_focus = m.ball.pos
	_teleport = true
	paused = false
	if skip_s > 0.0:
		var n := int(skip_s * 60.0)
		for i in n:
			m.tick(null)
			m.events.clear()
		rig.snapshot(true)
		rig.snapshot(true)
		ball_view.snapshot(m.ball, true)


## Your own player plays in matches you play at this machine (not CPU games
## behind the menu, scenarios, or somebody else's online game).
func _uses_career() -> bool:
	return career != null and not _no_career and not autoplay and net_mode != 2 and _scenario == "" and home.length() == 5


func _pay_career() -> void:
	if _paid or m.my_idx < 0 or m.phase != Match.Ph.OVER:
		return
	_paid = true
	var me := m.players[m.my_idx]
	var won := m.score[me.team] > m.score[1 - me.team]
	if not _cgame.is_empty():
		cmode.report(m.score[me.team], m.score[1 - me.team], me.box, minutes, career.overall())
		if not cmode.save():
			push_warning("could not save " + cmode.path)
	career.award(me.box, won, minutes, difficulty)
	if not career.save():
		push_warning("could not save " + career.path)
	hud.career = career


func _read_input() -> InputFrame:
	var right := cam.global_basis.x
	right.y = 0.0
	right = right.normalized()
	var up := -cam.global_basis.z
	up.y = 0.0
	up = up.normalized()
	var f := input.read(right, up)
	if f.cam_toggle:
		cam_mode = 1 - cam_mode
	if paused:
		f.clear()
	return f


func _physics_process(_dt: float) -> void:
	if m == null or (paused and net_mode == 0):
		return
	if net_mode == 2:
		_client_tick()
	else:
		var human_in: InputFrame = null
		if m.human_team >= 0:
			human_in = _read_input()
		m.tick(human_in)
		if _meter_for >= 0 and m.human_team < 0:
			m.ctrl = _meter_for
		if net_mode == 1:
			net.after_tick()
		_pay_career()
		_play_events(m.events)
		m.events.clear()
		rig.snapshot(_teleport)
		ball_view.snapshot(m.ball, _teleport)
	_sim_t += Match.DT
	_frame += 1
	if quit_after > 0.0 and _sim_t >= quit_after:
		if not _cgame.is_empty():
			print("CAREER game: q=%d clock=%.1f score=%s phase=%d stage=%s" % [m.quarter, m.clock, m.score, m.phase, cmode.stage_name()])
		if net_mode == 1:
			print("NET host: players=%d inputs_rx=%d seats=%d score=%s" % [net.players_online(), net.inputs_rx, m.seats.size(), m.score])
		elif net_mode == 2 or _arg_join != "":
			print("NET client: snaps=%d ctrl=%d tick=%d score=%s clock=%.1f" % [_snaps_rx, m.ctrl, m.tick_n, m.score, m.clock])
		get_tree().quit()


## Joined game: send our input, show the newest snapshot.
func _client_tick() -> void:
	var f := _read_input()
	if _net_bot:
		f.move = Vector3(1, 0, 0) if (_frame / 90) % 2 == 0 else Vector3(0, 0, 1)
		f.shoot = _frame % 240 > 200
	net.send_input(f)
	if net.snap_n != _snap_seen:
		_snap_seen = net.snap_n
		_snaps_rx += 1
		NetSnap.apply(m, net.snap)
		rig.snapshot(_teleport)
		ball_view.snapshot(m.ball, _teleport)
		_snap_age = 0.0
	if not net.events.is_empty():
		_play_events(net.events)
		net.events.clear()


func _play_events(list: Array) -> void:
	for e in list:
		match e["t"]:
			"sfx":
				sfx.play(e["name"], e["vol"])
			"cut":
				_teleport = true
				_fade_t = 0.35
			"score":
				court.swish(e["sx"], 1.0 if e["clean"] else 0.6)
				hud.flash("+%d" % e["pts"], hud.cols[e["team"]], 1.3)
				sfx.play("crowd", 1.0 if e["pts"] == 3 else 0.7)
				ball_view.green_on = false
				if e.get("green", false):
					court.green_burst(e["sx"])
					sfx.play("crowd", 1.0)
					var by: int = e["by"]
					if by >= 0:
						rig.glow[by] = maxf(rig.glow[by], 0.8)
			"green":
				var gb: int = e["by"]
				ball_view.green_on = true
				rig.glow[gb] = 1.0
				sfx.play("green", 0.9 if gb == m.ctrl else 0.5)
			"celebrate":
				sfx.play("crowd", 0.8)
			"block":
				hud.flash("BLOCKED", Color(1, 1, 1), 1.0)
			"steal":
				hud.flash("STEAL", Color(1, 1, 1), 0.9)


func _process(dt: float) -> void:
	if m == null:
		return
	if m.human_team >= 0 or paused:
		# pause works even when the simulation is stopped
		if paused:
			input.read(Vector3.RIGHT, Vector3.FORWARD)
		if input.pause_pressed and m.phase != Match.Ph.OVER:
			paused = not paused
			input.pause_pressed = false
		if (paused or m.phase == Match.Ph.OVER) and (Input.is_physical_key_pressed(KEY_ENTER) or _any_start()):
			if m.phase == Match.Ph.OVER or Input.is_physical_key_pressed(KEY_ENTER):
				_to_menu()
				return
	hud.paused = paused
	var alpha := Engine.get_physics_interpolation_fraction()
	if net_mode == 2:
		# snapshots arrive every other tick: blend across that gap
		_snap_age += dt
		alpha = clampf(_snap_age / (NetGame.SNAP_EVERY * Match.DT), 0.0, 1.0)
	elif paused:
		alpha = 1.0
	rig.fade_glow(dt)
	rig.draw(alpha)
	if ball_view.green_on and m.ball.state != Ball.St.SHOT:
		ball_view.green_on = false
	ball_view.draw(alpha, dt)
	hud.alpha = alpha
	_camera(dt)
	_teleport = false
	if m.ctrl >= 0:
		var p := m.players[m.ctrl]
		var c := rig.joint(p.idx, Body.PELVIS, alpha)
		ring.visible = true
		ring.position = Vector3(c.x, 0.02, c.z)
	else:
		ring.visible = false
	_fade_t = maxf(_fade_t - dt, 0.0)
	fade.color.a = clampf(_fade_t / 0.35, 0.0, 1.0)
	if shots_dir != "" and _frame % shot_every == 0 and _frame > 0:
		await RenderingServer.frame_post_draw
		get_viewport().get_texture().get_image().save_png("%s/f%05d.png" % [shots_dir, _frame])


func _any_start() -> bool:
	for dev in Input.get_connected_joypads():
		if Input.is_joy_button_pressed(dev, JOY_BUTTON_START) and m.phase == Match.Ph.OVER:
			return true
	return false


func _to_menu() -> void:
	net.leave()
	net_mode = 0
	paused = false
	hud.visible = false
	menu.open()
	var was_career := not _cgame.is_empty()
	_cgame = {}
	var keep := autoplay
	autoplay = true
	start_match()
	autoplay = keep
	if was_career:
		menu.open_career()


func _camera(dt: float) -> void:
	var target := ball_view.drawn_pos()
	var h := m.holder()
	if h != null:
		target = rig.joint(h.idx, Body.PELVIS, hud.alpha)
	if follow >= 0:
		target = rig.joint(follow, Body.PELVIS, hud.alpha)
	target.y = 0.0
	var kf := 1.0 if (_teleport or cam_arg.begins_with("close")) else MathX.k(3.2, dt)
	_focus = _focus.lerp(target, kf)
	var pos: Vector3
	var look: Vector3
	if cam_arg.begins_with("close"):
		var dist := 7.5
		if cam_arg.contains(":"):
			dist = float(cam_arg.get_slice(":", 1))
		pos = _focus + Vector3(0.0, dist * 0.34, dist)
		look = _focus + Vector3(0, 1.15, 0)
		cam.fov = 38.0
		_teleport = true
	elif cam_mode == 0:
		var fx := clampf(_focus.x, -Court.HALF_L + 4.0, Court.HALF_L - 4.0)
		pos = Vector3(fx * 0.90, 7.4, 17.5 + _focus.z * 0.30)
		look = Vector3(fx, 1.1, _focus.z * 0.5 - 0.5)
		cam.fov = 31.0
	else:
		var team := m.human_team if m.human_team >= 0 else 0
		var sx := m.attack_sx(team)
		if m.off_team != team:
			sx = -sx if m.human_team < 0 else sx
		if m.human_team >= 0 and m.off_team != team:
			sx = m.attack_sx(1 - team)
		var fx2 := _focus.x
		pos = Vector3(fx2 - sx * 11.5, 6.2, _focus.z * 0.55)
		look = Vector3(fx2 + sx * 3.5, 1.2, _focus.z * 0.7)
		cam.fov = 46.0
	var kc := 1.0 if _teleport else MathX.k(5.0, dt)
	_cam_pos = _cam_pos.lerp(pos, kc)
	_cam_look = _cam_look.lerp(look, kc)
	cam.position = _cam_pos
	cam.look_at(_cam_look)
