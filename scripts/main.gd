extends Node3D
## Entry point: lighting, broadcast camera, the match and the HUD.
## Run with `-- --autoplay` to let the CPU play both teams.

const Game = preload("res://scripts/game.gd")
const Hud = preload("res://scripts/hud.gd")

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


func _ready() -> void:
	randomize()
	var args := OS.get_cmdline_user_args()
	_build_environment()
	cam = Camera3D.new()
	cam.fov = 46.0
	cam.position = Vector3(0, 10.5, 17.5)
	add_child(cam)
	cam.current = true

	game = Game.new()
	add_child(game)
	game.setup(cam, args.has("--autoplay"))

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


func _process(delta: float) -> void:
	var pause_down := Input.is_physical_key_pressed(KEY_P) or Input.is_physical_key_pressed(KEY_ESCAPE)
	if pause_down and not _prev_pause:
		paused = not paused
	_prev_pause = pause_down
	if game.phase == "final" and Input.is_physical_key_pressed(KEY_R):
		get_tree().reload_current_scene()
		return

	if not paused:
		var dt := minf(delta, 0.05)
		var steps := maxi(1, int(ceil(dt * SIM_HZ)))
		for i in steps:
			game.tick(dt / steps)
		for p in game.players:
			p.rig.update_pose(dt)
	_update_camera(delta)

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


func _update_camera(delta: float) -> void:
	var target: Vector3 = game.ball.position
	_focus = _focus.lerp(target, 1.0 - exp(-3.0 * delta))
	var fx := clampf(_focus.x, -9.5, 9.5)
	var desired := Vector3(fx * 0.9, 10.5, 17.5 + _focus.z * 0.15)
	cam.position = cam.position.lerp(desired, 1.0 - exp(-4.0 * delta))
	cam.look_at(Vector3(fx, 1.0, _focus.z * 0.35), Vector3.UP)
