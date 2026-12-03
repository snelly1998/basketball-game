extends Node3D
## Runs a match on screen: steps the simulation at 60 Hz, draws it blended
## between ticks, and feeds it the person's input.

var m: Match
var court: CourtView
var rig: RigView
var ball_view: BallView
var green_fx: GreenFx
var fx_pref := -1             # green effect for your team (-1 random)
var celeb_pref := 0           # celebration for your team (0 pick with buttons, -1 random)
var tier_pref := -1           # rarity for your team (-1 random)
var fx_pool: Array = []       # your unlocked effects (from the locker) when you play
var fx_slot := -1
var celeb_pool: Array = []
var _crate_game_done := false
var _crate_demo := false
var captions := false         # --captions: name the effect and celebration on screen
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
		elif a.begins_with("--fx="):
			fx_pref = int(a.substr(5))
		elif a.begins_with("--celeb="):
			celeb_pref = int(a.substr(8))
		elif a.begins_with("--tier="):
			tier_pref = int(a.substr(7))
		elif a.begins_with("--pool-fx="):
			var pf := a.substr(10).split(":")
			fx_pool = [[int(pf[0]), int(pf[1])]]
		elif a.begins_with("--pool-cel="):
			var pc := a.substr(11).split(":")
			celeb_pool = [[int(pc[0]), int(pc[1])]]
		elif a == "--crate-demo":
			_crate_demo = true
		elif a == "--captions":
			captions = true
		elif a == "--net-bot":
			_net_bot = true
		elif a == "--join-screen":
			_join_screen = true
	if seed_ == 0:
		seed_ = int(Time.get_unix_time_from_system()) % 100000 + 1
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
	menu.start_game.connect(_on_menu_start)
	menu.join_game.connect(_on_menu_join)
	layer.add_child(menu)
	if _crate_demo:
		# a fresh locker in a throwaway file, crates with set rarities
		Locker.path = "user://locker_demo.cfg"
		DirAccess.remove_absolute(ProjectSettings.globalize_path(Locker.path))
		Locker._loaded = false
		Locker.ensure()
		Locker.crates = 4
		Locker.force = [["cel", 11, 0], ["fx", 4, 1], ["cel", 7, 2], ["fx", 3, 3]]
		menu.demo = true
		menu.crating = true
		menu._demo_t = 1.6
	if _arg_join != "":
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
	if time_scale != 1.0:
		Engine.time_scale = time_scale
		Engine.physics_ticks_per_second = int(round(60.0 / time_scale)) if time_scale < 1.0 else 60
		Engine.time_scale = 1.0
		Engine.physics_ticks_per_second = int(round(60.0 * time_scale))


func _on_menu_start(h: String, a: String, mins: float, diff: float, zone_d: bool, online: bool) -> void:
	home = h
	away = a
	minutes = mins
	difficulty = diff
	var fc := menu.fx_choice()
	var cc := menu.celeb_choice()
	fx_pool = fc[0]
	fx_slot = fc[1]
	celeb_pool = cc[0]
	celeb_pref = cc[1]
	fx_pref = -1
	tier_pref = -1
	autoplay = false
	menu.visible = false
	hud.visible = true
	seed_ = int(Time.get_unix_time_from_system()) % 100000 + 1
	start_match()
	m.zone[1] = zone_d
	if online:
		_host()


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
	_crate_game_done = false
	if rig != null:
		rig.queue_free()
		ball_view.queue_free()
		ring.queue_free()
	m = Match.new()
	if net_mode == 1:
		net.set_match(m)
	m.human_team = -1 if autoplay else 0
	m.difficulty = difficulty
	m.setup(home, away, seed_, minutes)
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
	if green_fx != null:
		green_fx.clear()
		green_fx.queue_free()
	green_fx = GreenFx.new()
	add_child(green_fx)
	green_fx.setup(rig)
	_apply_green_prefs()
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


## Green effect and celebration settings go to the people's team (or, when
## watching, to everybody so a showcase uses them).
func _apply_green_prefs() -> void:
	for p in m.players:
		if m.human_team < 0 or p.team == m.human_team:
			p.fx_pref = fx_pref
			p.celeb_pref = celeb_pref
			p.tier_pref = tier_pref
			if m.human_team >= 0 or p.idx == 0:
				p.fx_pool = fx_pool
				p.fx_slot = fx_slot
				p.celeb_pool = celeb_pool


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
		_play_events(m.events)
		m.events.clear()
		rig.snapshot(_teleport)
		ball_view.snapshot(m.ball, _teleport)
	_sim_t += Match.DT
	_frame += 1
	if quit_after > 0.0 and _sim_t >= quit_after:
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
				green_fx.clear()
				_teleport = true
				_fade_t = 0.35
			"score":
				court.swish(e["sx"], 1.0 if e["clean"] else 0.6)
				hud.flash("+%d" % e["pts"], hud.cols[e["team"]], 1.3)
				sfx.play("crowd", 1.0 if e["pts"] == 3 else 0.7)
				ball_view.green_on = false
				if e.get("green", false):
					court.green_burst(e["sx"])
					if e["by"] >= 0:
						green_fx.scored(e["by"])
					sfx.play("crowd", 1.0)
					var by: int = e["by"]
					if by >= 0:
						rig.glow[by] = maxf(rig.glow[by], 0.8)
			"green":
				var gb: int = e["by"]
				ball_view.green_on = true
				rig.glow[gb] = 1.0
				sfx.play("green", 0.9 if gb == m.ctrl else 0.5)
				var fx: int = e.get("fx", 0)
				var tier: int = e.get("tier", 0)
				if m.human_team >= 0 and m.players[gb].team == m.human_team:
					Locker.add_crates(1)
					hud.toast("+1 CRATE  (GREEN)")
				green_fx.start(gb, fx, tier)
				if captions:
					hud.caption_fx = "%s  %s" % [Celebs.TIER_NAMES[tier], Player.FX_NAMES[fx]]
					hud.caption_fx_col = Celebs.TIER_COLS[tier]
					hud.caption_celeb = ""
			"celebrate":
				sfx.play("crowd", 0.8)
				green_fx.celebrate(e["by"], e.get("tier", 0))
				if captions:
					var ct: int = e.get("tier", 0)
					hud.caption_celeb = "%s  %s" % [Celebs.TIER_NAMES[ct], Celebs.name_of(e["kind"])]
					hud.caption_celeb_col = Celebs.TIER_COLS[ct]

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
	if m.phase == Match.Ph.OVER and not _crate_game_done and m.human_team >= 0:
		_crate_game_done = true
		var won: bool = m.score[m.human_team] > m.score[1 - m.human_team]
		Locker.add_crates(2 if won else 1)
		hud.toast("+2 CRATES  (WIN)" if won else "+1 CRATE  (GAME PLAYED)")
	var alpha := Engine.get_physics_interpolation_fraction()
	if net_mode == 2:
		# snapshots arrive every other tick: blend across that gap
		_snap_age += dt
		alpha = clampf(_snap_age / (NetGame.SNAP_EVERY * Match.DT), 0.0, 1.0)
	elif paused:
		alpha = 1.0
	rig.fade_glow(dt)
	green_fx.step(dt, alpha)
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
	var keep := autoplay
	autoplay = true
	start_match()
	autoplay = keep


func _camera(dt: float) -> void:
	var target := ball_view.drawn_pos()
	var h := m.holder()
	if h != null:
		target = rig.joint(h.idx, Body.PELVIS, hud.alpha)
	if follow >= 0:
		target = rig.joint(follow, Body.PELVIS, hud.alpha)
	elif green_fx.focus >= 0 and m.phase == Match.Ph.SCORED:
		# hold on the shooter while a green plays out
		target = rig.joint(green_fx.focus, Body.PELVIS, hud.alpha)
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
	var shk := Vector3.ZERO
	if green_fx.shake > 0.0:
		var a := green_fx.shake * green_fx.shake * 0.12
		var tt := Time.get_ticks_msec() * 0.001
		shk = Vector3(sin(tt * 53.0), sin(tt * 61.0 + 1.0), 0.0) * a
	cam.position = _cam_pos + shk
	cam.look_at(_cam_look + shk * 0.5)
