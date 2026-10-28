extends SceneTree
## Prints what the motion library built from the clips: loop length, speed,
## gait cycles, which hand dribbles, and the foot contact pattern.
## godot --headless --path . -s tests/motion_lib_report.gd

const MotionLib = preload("res://scripts/mocap/motion_lib.gd")


func _initialize() -> void:
	var t0 := Time.get_ticks_msec()
	var lib = MotionLib.get_lib()
	print("built in %d ms, ok %s" % [Time.get_ticks_msec() - t0, lib.ok])
	for k in lib.sets:
		for e in lib.sets[k]:
			var pat := ""
			for i in range(0, e["len"], 3):
				pat += ("L" if e["contact"][0][i] else "_") if not e["contact"][1][i] else ("B" if e["contact"][0][i] else "R")
			var hips := 0.0
			for d in e["poses"]:
				hips += d["pelvis"].y
			print("%-14s %-6s from %.2fs len %.2fs speed %.2f dir %s cycles %d (%.2f Hz) hand %+.0f err %.3f hips %.2f" % [e["name"], e["src"], e["from"],
				e["len"] / MotionLib.FPS, e["speed"], e.get("dir", Vector3.ZERO), e["cycles"], MotionLib.cycle_hz(e) if e["cycles"] > 0 else 0.0,
				e["ball_hand"], e["loop_err"], hips / e["len"]])
			print("    " + pat)
	quit()
