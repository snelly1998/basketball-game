extends SceneTree
## Builds the motion library from the BVH clips and saves it, so the game
## starts without parsing motion capture.
## godot --headless --path . -s tests/bake_motion_lib.gd

const MotionLib = preload("res://scripts/mocap/motion_lib.gd")


func _initialize() -> void:
	var lib = MotionLib.new()
	lib._build()
	print("built: %s, saved: %s" % [lib.ok, lib.save_baked()])
	quit()
