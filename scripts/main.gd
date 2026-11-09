extends Node3D
## Entry point: lighting, broadcast camera, the match and the HUD.
## Run with `-- --autoplay` to let the CPU play both teams.

const Game = preload("res://scripts/game.gd")
const Hud = preload("res://scripts/hud.gd")
const Court = preload("res://scripts/court.gd")
const TeamMenu = preload("res://scripts/team_menu.gd")
const Player = preload("res://scripts/player.gd")
const StickFigure = preload("res://scripts/stick_figure.gd")

const SIM_HZ := 60.0

var game
var cam: Camera3D
var hud
var ring: MeshInstance3D
var paused := false
var _focus := Vector3.ZERO
var _prev_pause := false
var _shot_path := ""
var _shot_frame := -1
var _shot_meter := false

enum CamMode { BROADCAST, DRIVE, CLOSE, FOLLOW, FIXED }
const CAM_NAMES := ["BROADCAST", "DRIVE", "CLOSE", "FOLLOW", "FIXED"]
var fixed_at := Vector3.ZERO
var fixed_look := Vector3.ZERO
var follow_off := Vector3(0.0, 1.4, 6.5)   # --camera=follow: fixed offset from the player being shown
var follow_idx := -1                       # --follow=N: follow players[N] instead of the user or the ball
var cam_mode: int = CamMode.BROADCAST
var _prev_cam_key := false
var _look := Vector3.ZERO
var _drive_dir := 1.0       # which basket the drive camera faces (+1 / -1 along X)
var showcase := false       # demo recording: CPU vs CPU, the camera alternates
var _showcase_t := 0.0
var _skip := 0.0
const SHOWCASE_CUT := 15.0
# --slowmo=F@A-B: slow motion by F between match times A and B (s). The match
# still steps at 60 Hz exactly as at full speed, so a replay is the same play;
# the frames in between are drawn by blending every body part between steps.
# The match ticks in _physics_process, once per physics engine step, so the
# engine and the match always move together: slow motion and --skip change
# how many engine steps run per real second, never the step itself.
var slow_f := 1.0
var slow_a := INF
var slow_b := INF
var _slow_c := 0
var _snap_prev := {}
var _snap_next := {}


func _ready() -> void:
	randomize()
	var args := OS.get_cmdline_user_args()
	for a in args:
		if a.begins_with("--seed="):
			seed(int(a.substr(7)))        # same seed, same game (with --fixed-fps 60)
		if a == "--mm=off":
			StickFigure.use_mm = false    # off-ball bodies from the old loop blends
	Engine.physics_ticks_per_second = int(SIM_HZ)
	Engine.max_physics_steps_per_frame = 64
	_build_environment()
	cam = Camera3D.new()
	cam.fov = 46.0
	cam.position = Vector3(0, 10.5, 17.5)
	add_child(cam)
	cam.current = true

	# body types: --home=LMMTL / --away=... (L Larry, M Malcolm, T Tim); a
	# human game without them starts on the team picker
	var home := _parse_team(args, "--home=")
	var away := _parse_team(args, "--away=")
	if home.is_empty() and not args.has("--autoplay"):
		var layer := CanvasLayer.new()
		add_child(layer)
		var menu := TeamMenu.new()
		layer.add_child(menu)
		menu.done.connect(func(picks): _start(args, picks, away))
		return
	_start(args, home, away)


static func _parse_team(args: PackedStringArray, key: String) -> Array:
	var names := {"L": "larry", "M": "malcolm", "T": "tim"}
	for a in args:
		if a.begins_with(key):
			var out := []
			for c in a.substr(key.length()).to_upper():
				if names.has(c):
					out.append(names[c])
			if out.size() == 5:
				return out
	return []


## The CPU's five: a random mix, the small ones bringing it up, the big ones inside.
static func _cpu_team() -> Array:
	var out := []
	for i in 5:
		out.append(["tim", "malcolm", "malcolm", "larry"][randi() % 4])
	var rank := {"tim": 0, "malcolm": 1, "larry": 2}
	out.sort_custom(func(a, b): return rank[a] < rank[b])
	return out


func _start(args: PackedStringArray, home: Array, away: Array) -> void:
	if not home.is_empty() and away.is_empty():
		away = _cpu_team()
	game = Game.new()
	add_child(game)
	game.setup(cam, args.has("--autoplay"), [home, away])

	# floor ring under the player you control
	var torus := TorusMesh.new()
	torus.inner_radius = 0.42
	torus.outer_radius = 0.5
	torus.rings = 32
	var rm := StandardMaterial3D.new()
	rm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	rm.albedo_color = Color(1.0, 0.85, 0.25)
	ring = MeshInstance3D.new()
	ring.mesh = torus
	ring.material_override = rm
	ring.scale = Vector3(1, 0.05, 1)
	add_child(ring)

	var layer := CanvasLayer.new()
	add_child(layer)
	hud = Hud.new()
	hud.game = game
	hud.cam = cam
	layer.add_child(hud)
	hud.set_anchors_preset(Control.PRESET_FULL_RECT)

	for a in args:
		if a == "--camera=drive":
			cam_mode = CamMode.DRIVE
		if a == "--camera=close":
			cam_mode = CamMode.CLOSE
		if a.begins_with("--camera=fixed:"):
			# recordings: a still camera, --camera=fixed:x,y,z,lookx,looky,lookz
			var fv: PackedFloat64Array = a.get_slice(":", 1).split_floats(",")
			if fv.size() == 6:
				cam_mode = CamMode.FIXED
				fixed_at = Vector3(fv[0], fv[1], fv[2])
				fixed_look = Vector3(fv[3], fv[4], fv[5])
		if a.begins_with("--camera=follow"):
			cam_mode = CamMode.FOLLOW      # recordings: one player, up close
			if a.contains(":"):
				var v: PackedFloat64Array = a.get_slice(":", 1).split_floats(",")
				if v.size() == 3:
					follow_off = Vector3(v[0], v[1], v[2])
		if a.begins_with("--follow="):
			follow_idx = int(a.substr(9))
		if a == "--showcase":
			showcase = true
			hud.show_help = false
		if a == "--clean":
			hud.show_help = false
		if a == "--nohud":
			hud.visible = false
		if a.begins_with("--zoom="):
			cam.fov = 46.0 / maxf(float(a.substr(7)), 0.2)     # tighter shot for recordings
		if a.begins_with("--scenario="):
			game.start_scenario(a.substr(11))
		if a.begins_with("--skip="):
			_skip = float(a.substr(7))
		if a.begins_with("--slowmo="):
			var sm := a.substr(9)
			slow_f = float(sm.get_slice("@", 0))
			if sm.contains("@"):
				var r := sm.get_slice("@", 1).split_floats("-")
				slow_a = r[0]
				slow_b = r[1]
			else:
				slow_a = 0.0
				slow_b = INF
		if a.begins_with("--screenshot="):
			var parts: PackedStringArray = a.substr(13).split(":")
			_shot_path = parts[0]
			_shot_frame = 240
			if parts.size() > 1:
				_shot_meter = parts[1] == "meter"
				_shot_frame = 2 if _shot_meter else int(parts[1])


func _build_environment() -> void:
	var env := Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color(0.025, 0.03, 0.045)
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color(0.6, 0.63, 0.7)
	env.ambient_light_energy = 0.55
	env.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	env.glow_enabled = true
	env.glow_intensity = 0.35
	env.ssao_enabled = true
	var we := WorldEnvironment.new()
	we.environment = env
	add_child(we)

	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-64, 28, 0)
	sun.light_energy = 1.05
	sun.shadow_enabled = true
	sun.directional_shadow_max_distance = 55.0
	add_child(sun)
	for x in [-9.0, 0.0, 9.0]:
		var o := OmniLight3D.new()
		o.position = Vector3(x, 11.0, 0.0)
		o.omni_range = 22.0
		o.light_energy = 0.9
		o.light_color = Color(1.0, 0.96, 0.9)
		add_child(o)


## --skip=S plays the first S seconds of the match before the first frame is
## drawn, frame by frame at 60 Hz exactly as a --fixed-fps 60 run would, so a
## seeded game can be recorded from the middle. The engine runs up to 50
## steps a frame meanwhile (a recording shows a second or so of fast forward).
func _set_rate(steps_per_tick: float) -> void:
	Engine.time_scale = steps_per_tick
	Engine.physics_ticks_per_second = maxi(1, int(round(SIM_HZ * steps_per_tick)))


func _step_match() -> void:
	game.tick(1.0 / SIM_HZ)
	for p in game.players:
		p.rig.update_pose(1.0 / SIM_HZ)


func _physics_process(_delta: float) -> void:
	if game == null:
		return
	if _skip > 0.0:
		_step_match()
		if game.sim_time >= _skip or game.phase == "final":
			_skip = 0.0
			_set_rate(1.0)
			for i in 30:
				_update_camera(0.2)
		return
	if paused:
		return
	var slow: bool = slow_f < 0.999 and game.sim_time >= slow_a and game.sim_time < slow_b
	if slow:
		_apply_snap(_snap_next)     # back to the true state before stepping
		_snap_prev = _take_snap()
		_step_match()
		_snap_next = _take_snap()
		_slow_c = 0
	else:
		if _slow_c >= 0 and not _snap_next.is_empty():
			_apply_snap(_snap_next)
			_snap_next = {}
		_step_match()
	var n := maxi(1, int(round(1.0 / slow_f)))
	_set_rate(1.0 / n if slow else 1.0)


func _process(delta: float) -> void:
	if game == null:
		return          # still picking teams
	var pause_down := Input.is_physical_key_pressed(KEY_P) or Input.is_physical_key_pressed(KEY_ESCAPE)
	if pause_down and not _prev_pause:
		paused = not paused
	_prev_pause = pause_down
	var cam_key := Input.is_physical_key_pressed(KEY_V) or Input.is_joy_button_pressed(0, JOY_BUTTON_BACK)
	if cam_key and not _prev_cam_key:
		cam_mode = (cam_mode + 1) % 3
		game.show_banner("CAMERA: %s" % CAM_NAMES[cam_mode], 1.0)
	_prev_cam_key = cam_key
	if game.phase == "final" and Input.is_physical_key_pressed(KEY_R):
		get_tree().reload_current_scene()
		return

	if showcase:
		_showcase_t += delta
		# opens on the close camera, then broadcast, then drive
		var want: int = (int(_showcase_t / SHOWCASE_CUT) + CamMode.CLOSE) % 3
		if want != cam_mode:
			cam_mode = want
	if _skip > 0.0:
		_set_rate(clampf((_skip - game.sim_time) * SIM_HZ, 1.0, 50.0))
		return
	PhysicsServer3D.set_active(not paused)
	if Engine.time_scale < 0.999 and not paused:
		_slow_blend()
	_update_camera(delta)       # delta is already slowed by Engine.time_scale

	var up = game.user_player
	ring.visible = up != null
	if up != null:
		ring.position = Vector3(up.pos.x, 0.02, up.pos.z)

	if _shot_frame >= 0:
		_shot_frame -= 1
		# frame 0 of "path:meter" waits for the user's shot meter to be near the green
		var waiting_for_meter: bool = _shot_frame == 0 and _shot_meter and not (up != null and up.state == 1 and up.shot_fill > 0.6)
		if waiting_for_meter:
			_shot_frame = 1
		elif _shot_frame == 0:
			get_viewport().get_texture().get_image().save_png(_shot_path)
			get_tree().quit()


## One frame of slow motion: every n-th frame the match takes its normal
## 1/60 s step (from the true positions, in _physics_process); the frames
## between show every body part blended from the last step to the next.
func _slow_blend() -> void:
	var n := maxi(1, int(round(1.0 / slow_f)))
	_slow_c += 1
	var k := minf(float(_slow_c) / n, 1.0)
	for node in _snap_next:
		if _snap_prev.has(node) and is_instance_valid(node):
			var a: Transform3D = _snap_prev[node]
			var b: Transform3D = _snap_next[node]
			# a 60th of a second turns a limb only a little, so blending the axes
			# is close to a true rotation and keeps each bone's stretch
			var bb := Basis(a.basis.x.lerp(b.basis.x, k), a.basis.y.lerp(b.basis.y, k), a.basis.z.lerp(b.basis.z, k))
			node.transform = Transform3D(bb, a.origin.lerp(b.origin, k))


func _take_snap() -> Dictionary:
	var d := {}
	var stack: Array = [game.ball]
	for p in game.players:
		stack.append(p)
	while not stack.is_empty():
		var n = stack.pop_back()
		if n is CollisionObject3D:
			continue           # the engine's bodies move themselves
		if n is Node3D:
			d[n] = n.transform
		for c in n.get_children():
			stack.append(c)
	return d


func _apply_snap(d: Dictionary) -> void:
	for node in d:
		if is_instance_valid(node):
			node.transform = d[node]


func _update_camera(delta: float) -> void:
	var target: Vector3 = game.ball.position
	_focus = _focus.lerp(target, 1.0 - exp(-3.0 * delta))
	var desired: Vector3
	var look: Vector3
	if cam_mode == CamMode.DRIVE:
		# 2K-style drive cam: behind the offence, looking down the court at
		# the basket they attack, so the court runs up and down the screen
		var want_dir := float(game.attack_side(game.offense))
		_drive_dir = lerpf(_drive_dir, want_dir, 1.0 - exp(-2.5 * delta))
		var fx := clampf(_focus.x, -Court.HALF_L + 2.0, Court.HALF_L - 2.0)
		desired = Vector3(fx - _drive_dir * 11.5, 7.8, _focus.z * 0.55)
		look = Vector3(fx + _drive_dir * 3.5, 1.0, _focus.z * 0.4)
		# when the drive camera swings ends, go wide so it arcs around instead of
		# passing through the players
		desired.z += (1.0 - absf(_drive_dir)) * 14.0
	elif cam_mode == CamMode.FIXED:
		desired = fixed_at
		look = fixed_look
	elif cam_mode == CamMode.FOLLOW:
		var who = game.user_player if game.user_player != null else game.ball.holder
		if follow_idx >= 0 and follow_idx < game.players.size():
			who = game.players[follow_idx]
		var at: Vector3 = who.pos if who != null else _focus
		var up: float = who.jump_y if who != null else 0.0
		desired = Vector3(at.x, up * 0.6, at.z) + follow_off
		look = Vector3(at.x, 1.1 + up * 0.8, at.z)
	elif cam_mode == CamMode.CLOSE:
		# low on the sideline and tight on the ball, to see the bodies move
		var fx := clampf(_focus.x, -13.5, 13.5)
		desired = Vector3(fx, 4.0, 9.0 + _focus.z * 0.6)
		look = Vector3(fx, 1.0, _focus.z * 0.85)
	else:
		var fx := clampf(_focus.x, -9.5, 9.5)
		desired = Vector3(fx * 0.9, 10.5, 17.5 + _focus.z * 0.15)
		look = Vector3(fx, 1.0, _focus.z * 0.35)
	var k := 1.0 - exp((-12.0 if cam_mode == CamMode.FOLLOW else -4.0) * delta)
	cam.position = cam.position.lerp(desired, k)
	_look = _look.lerp(look, k)
	cam.look_at(_look, Vector3.UP)
