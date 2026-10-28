extends SceneTree
## Prints a clip second by second, to find the useful stretch in a long take:
## travel speed in the hips' own frame (right, forward), hip and hand heights,
## and the lower foot's height.
## godot --headless --path . -s tests/mocap_timeline.gd -- file.bvh [step_s]

const Bvh = preload("res://scripts/mocap/bvh.gd")
const Clip = preload("res://scripts/mocap/clip.gd")


func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	var step := 0.25 if args.size() < 2 else float(args[1])
	var c = Clip.from_bvh(Bvh.load_file(args[0]), args[0].get_file())
	var n: int = c.world.size()
	var s := int(step * c.fps)
	var i := s
	while i < n - s:
		var a: Dictionary = c.world[i - s / 2]
		var b: Dictionary = c.world[i + s / 2]
		var w: Dictionary = c.world[i]
		var across: Vector3 = w["hip_r"] - w["hip_l"]
		var fwd := Vector3.UP.cross(Vector3(across.x, 0.0, across.z)).normalized()
		var right := Vector3(-fwd.z, 0.0, fwd.x)
		var v: Vector3 = (b["pelvis"] - a["pelvis"]) / (s / c.fps)
		print("%6.2fs  right %+.1f fwd %+.1f m/s  hips %.2f  hands %.2f %.2f  foot %.2f  feet apart %.2f" % [i / c.fps,
			v.dot(right), v.dot(fwd), w["pelvis"].y, w["hand_l"].y, w["hand_r"].y,
			minf(w["ankle_l"].y, w["ankle_r"].y), Vector2(w["ankle_l"].x - w["ankle_r"].x, w["ankle_l"].z - w["ankle_r"].z).length()])
		i += s
	quit()
