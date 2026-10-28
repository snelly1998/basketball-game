extends Node3D
## Motion-capture demo: stick figures driven by real CMU basketball clips on
## the game's court. Run: godot --path . res://mocap_demo.tscn -- --clips=06_13,102_28
## Each clip plays at its own spot, centred on where the player moves around.

const Court = preload("res://scripts/court.gd")
const Bvh = preload("res://scripts/mocap/bvh.gd")
const Clip = preload("res://scripts/mocap/clip.gd")
const Figure = preload("res://scripts/mocap/mocap_figure.gd")

var cam: Camera3D
var figures: Array = []
var cam_from := Vector3(0, 4.0, 11.0)
var cam_look := Vector3(0, 1.0, 0)


func _ready() -> void:
	var env := Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color(0.025, 0.03, 0.045)
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color(0.6, 0.63, 0.7)
	env.ambient_light_energy = 0.55
	env.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	var we := WorldEnvironment.new()
	we.environment = env
	add_child(we)
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-64, 28, 0)
	sun.light_energy = 1.05
	sun.shadow_enabled = true
	add_child(sun)
	add_child(Court.new())
	cam = Camera3D.new()
	cam.fov = 46.0
	add_child(cam)
	cam.current = true

	var names := PackedStringArray(["06_13", "102_28", "06_15"])
	var spacing := 3.2
	var origin := Vector3.ZERO
	var colors := [Color(0.25, 0.55, 1.0), Color(0.95, 0.28, 0.25), Color(0.3, 0.85, 0.5), Color(1.0, 0.8, 0.25)]
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--clips="):
			names = a.substr(8).split(",")
		if a.begins_with("--at="):
			var o := a.substr(5).split_floats(",")
			origin = Vector3(o[0], 0.0, o[1])
		if a.begins_with("--spacing="):
			spacing = float(a.substr(10))
		if a.begins_with("--cam="):
			var v := a.substr(6).split_floats(",")
			cam_from = Vector3(v[0], v[1], v[2])
			cam_look = Vector3(v[3], v[4], v[5])

	for i in names.size():
		var spec: String = names[i]          # name[@start-end]
		var nm := spec.get_slice("@", 0)
		var b = Bvh.load_file("res://assets/mocap/cmu/%s.bvh" % nm)
		var c = Clip.from_bvh(b, nm)
		var f = Figure.new()
		f.setup(c, colors[i % colors.size()])
		if spec.contains("@"):
			var r := spec.get_slice("@", 1).split_floats("-")
			f.start_at = r[0]
			f.end_at = r[1]
		# centre the clip on its spot
		var mean := Vector3.ZERO
		for w in c.world:
			mean += Vector3(w["pelvis"].x, 0.0, w["pelvis"].z)
		mean /= maxf(c.world.size(), 1.0)
		var spot := origin + Vector3((i - (names.size() - 1) * 0.5) * spacing, 0.0, 0.0)
		var yaw := 0.0
		if f._release_t > 0.0:
			# a shot: turn the shooter to face the rim and send the ball at it
			var hoop := Court.hoop_pos(1)
			var w: Dictionary = c.world[int(f._release_t * c.fps)]
			var across: Vector3 = w["hip_r"] - w["hip_l"]
			var fwd := Vector3.UP.cross(Vector3(across.x, 0.0, across.z)).normalized()
			var to := Vector3(hoop.x - spot.x, 0.0, hoop.z - spot.z).normalized()
			yaw = atan2(to.x, to.z) - atan2(fwd.x, fwd.z)
			f.shot_target = hoop
		f.rotation.y = yaw
		f.position = spot - Basis(Vector3.UP, yaw) * mean
		add_child(f)
		figures.append(f)
	cam.position = cam_from
	cam.look_at(cam_look, Vector3.UP)
