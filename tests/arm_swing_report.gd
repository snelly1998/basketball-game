extends SceneTree
## How far back each locomotion clip swings the arms: the hand behind the
## shoulder (m, along the way the body faces) and how many frames have both
## hands far back at once (the "Naruto run" look).
## godot --headless --path . -s tests/arm_swing_report.gd

const MotionLib = preload("res://scripts/mocap/motion_lib.gd")


func _initialize() -> void:
	var lib = MotionLib.get_lib()
	for k in lib.sets:
		for e in lib.sets[k]:
			var back_max := 0.0
			var both := 0
			var high := 0.0
			for d in e["poses"]:
				var fwd: Vector3 = (d["hip_r"] - d["hip_l"]).cross(Vector3.UP).normalized()
				var bl: float = -(d["hand_l"] - d["shoulder_l"]).dot(fwd)
				var br: float = -(d["hand_r"] - d["shoulder_r"]).dot(fwd)
				back_max = maxf(back_max, maxf(bl, br))
				if bl > 0.3 and br > 0.3:
					both += 1
				high = maxf(high, maxf(d["hand_l"].y - d["pelvis"].y, d["hand_r"].y - d["pelvis"].y) if maxf(bl, br) > 0.3 else -9.0)
			var lo := [9.0, 9.0]
			var hi := [-9.0, -9.0]
			for d in e["poses"]:
				var fw: Vector3 = (d["hip_r"] - d["hip_l"]).cross(Vector3.UP).normalized()
				for h in 2:
					var sd := "l" if h == 0 else "r"
					var b: float = -(d["hand_" + sd] - d["shoulder_" + sd]).dot(fw)
					lo[h] = minf(lo[h], b)
					hi[h] = maxf(hi[h], b)
			print("    left back %.2f..%.2f  right back %.2f..%.2f" % [lo[0], hi[0], lo[1], hi[1]])
			print("%-14s %-24s speed %.2f  hand back max %.2f m  both back %d/%d frames  hand above hips when back %.2f" % [e["name"], e["src"], e["speed"], back_max, both, e["poses"].size(), high])
	quit()
