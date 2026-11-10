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
	menu = Menu.new()
	menu.start_game.connect(_on_menu_start)
	layer.add_child(menu)
	if direct:
		menu.visible = false
		start_match()
	else:
		# a CPU game plays behind the menu
		var keep := autoplay
		autoplay = true
		start_match()
		autoplay = keep
		hud.visible = false
	if time_scale != 1.0:
		Engine.time_scale = time_scale
		Engine.physics_ticks_per_second = int(round(60.0 / time_scale)) if time_scale < 1.0 else 60
		Engine.time_scale = 1.0
		Engine.physics_ticks_per_second = int(round(60.0 * time_scale))


func _on_menu_start(h: String, a: String, mins: float, diff: float, zone_d: bool) -> void:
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


func start_match() -> void:
	if rig != null:
		rig.queue_free()
		ball_view.queue_free()
		ring.queue_free()
	m = Match.new()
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


func _physics_process(_dt: float) -> void:
	if m == null or paused:
		return
	var human_in: InputFrame = null
	if m.human_team >= 0:
		var right := cam.global_basis.x
		right.y = 0.0
		right = right.normalized()
		var up := -cam.global_basis.z
		up.y = 0.0
		up = up.normalized()
		human_in = input.read(right, up)
		if human_in.cam_toggle:
			cam_mode = 1 - cam_mode
		if human_in.screen and m.off_team == m.human_team:
			m.ai.call_screen(m.human_team)
	m.tick(human_in)
	_sim_t += Match.DT
	for e in m.events:
		match e["t"]:
			"sfx":
				sfx.play(e["name"], e["vol"])
			"cut":
				_teleport = true
				_fade_t = 0.35
			"score":
				court.swish(e["sx"], 1.0 if e["clean"] else 0.6)
				var who := "" 
				hud.flash(("+%d" % e["pts"]) + who, hud.cols[e["team"]], 1.3)
				sfx.play("crowd", 1.0 if e["pts"] == 3 else 0.7)
			"block":
				hud.flash("BLOCKED", Color(1, 1, 1), 1.0)
			"steal":
				hud.flash("STEAL", Color(1, 1, 1), 0.9)
	m.events.clear()
	rig.snapshot(_teleport)
	ball_view.snapshot(m.ball, _teleport)
	_frame += 1
	if quit_after > 0.0 and _sim_t >= quit_after:
		get_tree().quit()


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
	if paused:
		alpha = 1.0
	rig.draw(alpha)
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
