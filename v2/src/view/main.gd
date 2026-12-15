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
var net_mode := 0            # 0 offline (or in a lobby), 1 hosting a match, 2 playing in somebody's match
var online: OnlineScreen
var tags: NameTags
var _arg_host := false
var _arg_join := ""
var _arg_side := -1
var _arg_lock := -2
var _arg_name := ""
var _arg_port := NetGame.PORT
var _host_wait := 0           # --host-wait=N: wait in the lobby for N people, then start
var _restart_at := 0.0        # --restart-at=S: back to the lobby after S seconds, start again 2 s later
var _net_bot := ""            # "", "walk" or "shooter"
var _net_log := false
var _join_screen := false
var _pair_a := -1             # ticks of the two snapshots on screen
var _pair_b := -1
var _meter_a := 0.0           # our shooter's meter in the older snapshot
var _prev_shoot := false
var _rel_hold := 0
var _rel_st := -1.0
var _net_t := 0.0
var _lobby_wait_t := -1.0
var _shot_log := {}           # host test log: player index -> sh_rel_t last seen
var _grades := {}             # host test log: peer -> [perfect, good, off, sum |quality|]
var _seat_names := {}         # player index -> peer id, from the last snapshot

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
		elif a.begins_with("--host-wait="):
			_arg_host = true
			_host_wait = int(a.substr(12))
		elif a.begins_with("--join="):
			_arg_join = a.substr(7)
			direct = true
		elif a.begins_with("--side=") or a.begins_with("--team="):
			_arg_side = int(a.substr(7))
		elif a.begins_with("--lock="):
			_arg_lock = int(a.substr(7))
		elif a.begins_with("--name="):
			_arg_name = a.substr(7)
		elif a.begins_with("--port="):
			_arg_port = int(a.substr(7))
		elif a.begins_with("--restart-at="):
			_restart_at = float(a.substr(13))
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
			_net_bot = "walk"
		elif a.begins_with("--net-bot="):
			_net_bot = a.substr(10)
		elif a == "--net-drill":
			_net_drill = true
		elif a == "--spectate":
			_spectate = true
		elif a == "--net-log":
			_net_log = true
		elif a == "--no-lag-comp":
			_no_lag_comp = true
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
	net.lobby.connect(_on_lobby)
	net.roster_changed.connect(_on_roster)
	net.peers_changed.connect(_on_peers)
	net.lag_comp = not _no_lag_comp
	tags = NameTags.new()
	tags.cam = cam
	layer.add_child(tags)
	layer.move_child(tags, 0)
	menu = Menu.new()
	menu.career = career
	menu.cmode = cmode
	menu.start_career.connect(_on_career_start)
	menu.lock_my = lock_my
	menu.start_game.connect(_on_menu_start)
	menu.join_game.connect(_on_menu_join)
	layer.add_child(menu)
	online = OnlineScreen.new()
	online.net = net
	layer.add_child(online)
	online.start_pressed.connect(_host_start)
	online.closed.connect(_on_online_closed)
	online.join_pressed.connect(_on_online_join)
	if _arg_name != "":
		net.my_name = NetGame.clean_name(_arg_name)
		online.name_s = net.my_name
	if _arg_side >= 0:
		net.want_team = clampi(_arg_side, 0, 1)
	if _arg_lock >= -1:
		net.want_lock = clampi(_arg_lock, -1, 4)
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
	if _arg_cgame:
		# straight into your next career game, at the --minutes / --difficulty given
		if not cmode.active:
			cmode.start(seed_)
		_on_career_start(cmode.next_game(), false)
	elif _arg_join != "":
		menu.visible = false
		hud.visible = false
		autoplay = true
		start_match()
		autoplay = false
		if not net.join(_arg_join, _arg_port):
			print("NET client: bad address ", _arg_join)
			get_tree().quit()
	elif _arg_host and _host_wait > 0:
		menu.visible = false
		autoplay = true
		start_match()
		autoplay = false
		_open_host_lobby()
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
			menu.visible = false
			online.open(OnlineScreen.Mode.JOIN)
		if _open_myp:
			menu.myp.open(career)
		if _open_career:
			menu.open_career()
	if time_scale != 1.0:
		Engine.time_scale = time_scale
		Engine.physics_ticks_per_second = int(round(60.0 / time_scale)) if time_scale < 1.0 else 60
		Engine.time_scale = 1.0
		Engine.physics_ticks_per_second = int(round(60.0 * time_scale))


func _on_menu_start(h: String, a: String, mins: float, diff: float, zone_d: bool, online_: bool) -> void:
	lock_my = menu.lock_my
	home = h
	away = a
	minutes = mins
	difficulty = diff
	_take_green_picks()
	autoplay = false
	menu.visible = false
	hud.visible = true
	seed_ = int(Time.get_unix_time_from_system()) % 100000 + 1
	_zone_d = zone_d
	if online_:
		# a lobby first: friends join, pick teams, then the host starts
		autoplay = true
		hud.visible = false
		_open_host_lobby()
		return
	start_match()
	m.zone[1] = zone_d


var _zone_d := false
var _net_drill := false      # --net-drill: the host keeps handing remote people the ball for jumpers (meter test)
var _drill_i := 0
var _bot_hold := 0
var _spectate := false        # --spectate: the host only watches (for tests)
var _no_lag_comp := false


func _open_host_lobby() -> void:
	if not net.host(_arg_port, OS.get_cmdline_user_args().find("--no-upnp") < 0 and _host_wait == 0):
		menu.visible = true
		menu.status = "Could not host: port %d is in use (is another copy of the game hosting?)" % _arg_port
		return
	hud.visible = false
	online.lineups = [home, away]
	online.open(OnlineScreen.Mode.HOST)
	print("NET host: lobby open on port %d" % _arg_port)


## Host pressed START GAME (or --host-wait was met): play, with everyone seated.
func _host_start() -> void:
	online.close()
	menu.visible = false
	autoplay = false
	hud.visible = true
	seed_ = int(Time.get_unix_time_from_system()) % 100000 + 1
	start_match()
	m.zone[1] = _zone_d
	m.human_team = -1 if _spectate else net.want_team
	m.local_lock = net.want_lock
	net.start(m, {"home": home, "away": away, "minutes": minutes, "seed": seed_, "difficulty": difficulty, "zone": _zone_d})
	net_mode = 1
	_sim_t = 0.0
	hud.net_text = _host_text()


## The green effect and celebration picked in the menu (only what you own).
func _take_green_picks() -> void:
	var fc := menu.fx_choice()
	var cc := menu.celeb_choice()
	fx_pool = fc[0]
	fx_slot = fc[1]
	celeb_pool = cc[0]
	celeb_pref = cc[1]
	fx_pref = -1
	tier_pref = -1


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
		_take_green_picks()
	autoplay = false
	menu.visible = false
	hud.visible = true
	seed_ = int(Time.get_unix_time_from_system()) % 100000 + 1
	_cgame = g
	start_match()


## Hosting with --host: no lobby, the match starts at once and people drop in.
=======
func _host() -> void:
	var ok := net.host(_arg_port, false)
	if ok:
		m.human_team = net.want_team
		net.start(m, {"home": home, "away": away, "minutes": minutes, "seed": seed_, "difficulty": difficulty, "zone": false})
	net_mode = 1 if ok else 0
	hud.net_text = _host_text() if ok else "COULD NOT HOST (PORT %d IN USE)" % _arg_port


func _host_text() -> String:
	var a := net.addresses()
	var where := ""
	if a.size() > 0:
		where = "CODE %s  (%s)" % [NetGame.code_for(a[0][1], net.port), a[0][1]]
	return "HOSTING  %s   PLAYERS %d" % [where, net.players_online()]


func _on_peers() -> void:
	if net_mode != 1:
		return
	hud.net_text = _host_text()
	hud.flash("A PLAYER JOINED" if net.players_online() > _last_online else "A PLAYER LEFT", Color.WHITE, 1.5)
	_last_online = net.players_online()


var _last_online := 1


func _on_roster() -> void:
	if net_mode == 1 and m != null:
		m.human_team = -1 if _spectate else net.want_team
		m.local_lock = net.want_lock
		hud.net_text = _host_text()
	elif net_mode == 2 and m != null:
		m.human_team = net.want_team
	if net.is_host and _host_wait > 0 and net_mode == 0 and net.roster.size() >= _host_wait:
		_lobby_wait_t = 1.0


func _on_menu_join() -> void:
	menu.visible = false
	online.open(OnlineScreen.Mode.JOIN)


func _on_online_join(addr: String) -> void:
	if not net.join(addr, _arg_port):
		online.status = "That address does not look right: " + addr


## Back out of the lobby (closes a hosted game, or leaves the host's).
func _on_online_closed() -> void:
	net.leave()
	net_mode = 0
	online.close()
	menu.open()


## In the host's lobby, waiting for the start.
func _on_lobby() -> void:
	if net_mode == 2:
		net_mode = 0
		var keep := autoplay
		autoplay = true
		start_match()
		autoplay = keep
		hud.visible = false
	menu.visible = false
	online.lineups = [home, away]
	online.open(OnlineScreen.Mode.WAIT)
	if _arg_join != "":
		print("NET client: in the lobby as %s, id %d" % [net.my_name, net.my_id])


## The host let us in: build a match that only mirrors what it sends.
func _on_joined(d: Dictionary) -> void:
	home = d["home"]
	away = d["away"]
	minutes = d["minutes"]
	seed_ = d["seed"]
	difficulty = d.get("difficulty", difficulty)
	autoplay = false
	menu.visible = false
	online.close()
	hud.visible = true
	net_mode = 2
	start_match()
	m.zone[1] = d.get("zone", false)
	m.human_team = d["team"]
	_pair_a = -1
	_pair_b = -1
	_client_text()
	if _arg_join != "":
		print("NET client: match started, team %d" % m.human_team)


func _client_text() -> void:
	hud.net_text = "ONLINE  %s  %s TEAM   PING %d ms" % [net.my_name, hud.names[clampi(net.want_team, 0, 1)], net.ping_ms]


func _on_net_left(reason: String) -> void:
	net_mode = 0
	if _arg_join != "":
		print("NET client: ", reason)
		get_tree().quit()
		return
	if online.visible and online.mode == OnlineScreen.Mode.JOIN:
		online.status = reason
		return
	_to_menu()
	menu.visible = false
	online.open(OnlineScreen.Mode.JOIN)
	online.status = reason


func start_match() -> void:
	_crate_game_done = false
	if rig != null:
		rig.queue_free()
		ball_view.queue_free()
		ring.queue_free()
	m = Match.new()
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
	tags.rig = rig
	tags.tags = []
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
		if net_mode == 1:
			net.feed_inputs()
		m.tick(human_in)
		if _meter_for >= 0 and m.human_team < 0:
			m.ctrl = _meter_for
		if net_mode == 1:
			net.after_tick()
			if _net_log:
				_log_shots()
			if _net_drill and _frame % 200 == 0 and m.ball.state != Ball.St.SHOT:
				_drill()
		_pay_career()
		_play_events(m.events)
		m.events.clear()
		rig.snapshot(_teleport)
		ball_view.snapshot(m.ball, _teleport)
	_sim_t += Match.DT
	_frame += 1
	if _restart_at > 0.0 and net_mode == 1 and _sim_t >= _restart_at:
		_restart_at = 0.0
		print("NET host: back to the lobby (players=%d)" % net.players_online())
		_host_to_lobby()
		_lobby_wait_t = 2.0
	if quit_after > 0.0 and _sim_t >= quit_after:
		if not _cgame.is_empty():
			print("CAREER game: q=%d clock=%.1f score=%s phase=%d stage=%s" % [m.quarter, m.clock, m.score, m.phase, cmode.stage_name()])
		_quit_report()


func _quit_report() -> void:
	if net.is_host:
		print("NET host: players=%d inputs_rx=%d seats=%d score=%s" % [net.players_online(), net.inputs_rx, m.seats.size() if net_mode == 1 else 0, m.score])
		for id in _grades:
			var g: Array = _grades[id]
			var n := int(g[0] + g[1] + g[2])
			print("NET host: %s shots=%d perfect=%d good=%d early_late=%d mean_off_ms=%.0f lag_ticks=%.1f" % [
				net.roster[id]["name"] if net.roster.has(id) else str(id), n, g[0], g[1], g[2], 1000.0 * g[3] / maxf(n, 1), float(g[4]) if g.size() > 4 else 0.0])
	elif _arg_join != "":
		print("NET client: %s snaps=%d ctrl=%d tick=%d score=%s clock=%.1f ping=%d delay=%.1f underruns=%d tags=%s" % [
			net.my_name, net.snaps_rx, m.ctrl, m.tick_n, m.score, m.clock, net.ping_ms, net.delay, net.underruns, tags.tags])
	get_tree().quit()


## Meter test: a remote person gets the ball alone at the elbow.
func _drill() -> void:
	var remote: Array = []
	for st in m.seats:
		if st.id != 0:
			remote.append(st)
	if remote.is_empty():
		return
	_drill_i += 1
	var st: Match.Seat = remote[_drill_i % remote.size()]
	var p := m.players[st.team * 5 + (st.lock if st.lock >= 0 else 0)]
	m.freeze_clock = true
	for o in m.players:
		o.place(Vector3(-13.0 + o.idx * 0.9, 0, -7.0), PI * 0.5)
	var sx := m.attack_sx(st.team)
	p.place(Vector3(sx * 6.5, 0, 1.0), 0.0 if sx > 0 else PI)
	m.phase = Match.Ph.LIVE
	m.inbounder = -1
	m.off_team = st.team
	m.ball.state = Ball.St.LOOSE
	m.give_ball(p)


## Test log on the host: how remote people's releases were graded.
func _log_shots() -> void:
	for st in m.seats:
		if st.id == 0 or st.ctrl < 0:
			continue
		var p := m.players[st.ctrl]
		var was: float = _shot_log.get(p.idx, -1.0)
		if p.state == Player.St.SHOT and p.sh_rel_t >= 0.0 and was < 0.0 and p.shot != Player.Shot.LAYUP and p.shot != Player.Shot.DUNK:
			if not _grades.has(st.id):
				_grades[st.id] = [0, 0, 0, 0.0]
			var g: Array = _grades[st.id]
			g[clampi(p.meter_grade - 1, 0, 2)] += 1
			g[3] += absf(p.sh_quality)
			if g.size() < 5:
				g.append(0.0)
			g[4] = float(net._lag.get(st.id, 0))
		_shot_log[p.idx] = p.sh_rel_t if p.state == Player.St.SHOT else -1.0


## Joined game: send our input (the screen is drawn in _process).
func _client_tick() -> void:
	var f := _read_input()
	var c := m.ctrl
	var me: Player = m.players[c] if c >= 0 else null
	var shooting := me != null and me.state == Player.St.SHOT and not me.sh_launched
	if _net_bot != "":
		f.clear()
		f.move = Vector3(1, 0, 0) if (_frame / 90) % 2 == 0 else Vector3(0, 0, 1)
		if _net_bot == "shooter" and me != null:
			if m.ball.holder == c and not shooting:
				f.move = Vector3.ZERO
				# hold long enough for the shot to show up through the lag, then press again
				_bot_hold = (_bot_hold + 1) % 60
				f.shoot = _bot_hold < 50
			elif shooting:
				f.move = Vector3.ZERO
				f.shoot = _seen_meter() < 1.0
			else:
				_bot_hold = 0
		elif _net_bot == "walk":
			f.shoot = _frame % 240 > 200
	# a release carries the meter time this person saw, for a few ticks
	if _prev_shoot and not f.shoot and shooting:
		_rel_st = _seen_meter() * me.sh_ideal
		_rel_hold = 20
	_prev_shoot = f.shoot
	f.rel_st = _rel_st if _rel_hold > 0 else -1.0
	_rel_hold -= 1
	net.send_input(f)


## Our shooter's meter as it is drawn right now.
func _seen_meter() -> float:
	if m.ctrl < 0:
		return 0.0
	var mb := m.players[m.ctrl].meter
	if _meter_a > mb:
		return mb            # the older snapshot still has the last shot's meter
	return lerpf(_meter_a, mb, hud.alpha)


## Joined game: pick the two snapshots around the moment on screen and play its events.
func _client_view(dt: float) -> float:
	var pair := net.advance_view(dt)
	if pair.is_empty():
		return 1.0
	var a: Array = pair[0]
	var b: Array = pair[1]
	if int(a[0]) != _pair_a or int(b[0]) != _pair_b:
		var cut := _teleport
		for e in net.events:
			if e["t"] == "cut" and int(e["k"]) > int(a[0]) and int(e["k"]) <= int(b[0]):
				cut = true
		if int(a[0]) != _pair_b or _pair_a < 0:
			NetSnap.apply(m, a[1])
			rig.snapshot(true)
			ball_view.snapshot(m.ball, true)
		_meter_a = m.players[m.ctrl].meter if m.ctrl >= 0 else 0.0
		var seats := NetSnap.apply(m, b[1])
		rig.snapshot(cut)
		ball_view.snapshot(m.ball, cut)
		_pair_a = int(a[0])
		_pair_b = int(b[0])
		_seat_names.clear()
		for s2 in seats:
			if int(s2[1]) >= 0:
				_seat_names[int(s2[1])] = int(s2[0])
	var due := net.due_events()
	if not due.is_empty():
		_play_events(due)
	return float(pair[2])


func _update_tags() -> void:
	var list: Array = []
	if net_mode == 1:
		for st in m.seats:
			if st.id != 0 and st.ctrl >= 0 and net.roster.has(st.id):
				list.append([st.ctrl, net.roster[st.id]["name"], st.team])
	elif net_mode == 2:
		for idx in _seat_names:
			var id: int = _seat_names[idx]
			if id != net.my_id and net.roster.has(id):
				list.append([idx, net.roster[id]["name"], int(net.roster[id]["team"])])
	tags.tags = list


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
				if net_mode == 1:
					_host_to_lobby()        # friends stay connected for the next game
				elif net_mode == 2 and m.phase == Match.Ph.OVER and net.connected():
					_on_lobby()             # wait there for the host's next game
				else:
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
		alpha = _client_view(dt)
	elif paused:
		alpha = 1.0
	if _lobby_wait_t > 0.0:
		_lobby_wait_t -= dt
		if _lobby_wait_t <= 0.0 and net.is_host and net_mode == 0:
			print("NET host: starting with %d people" % net.roster.size())
			_host_start()
	_net_t -= dt
	if _net_t <= 0.0:
		_net_t = 0.5
		if net_mode == 2:
			_client_text()
	if net_mode != 0:
		_update_tags()
	else:
		tags.tags = []
	tags.alpha = alpha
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


## The host ends the match; everyone goes back to the lobby still connected.
func _host_to_lobby() -> void:
	net.stop()
	net_mode = 0
	paused = false
	hud.visible = false
	var keep := autoplay
	autoplay = true
	start_match()
	autoplay = keep
	online.lineups = [home, away]
	online.open(OnlineScreen.Mode.HOST)


func _to_menu() -> void:
	net.leave()
	net_mode = 0
	paused = false
	hud.visible = false
	online.close()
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
