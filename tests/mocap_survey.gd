extends SceneTree
## Prints a summary of every BVH clip in a folder, to pick clips by what they
## contain: duration, travel speed, how far the hips rise (jumps), how high
## the hands go, and how often each hand drops low (dribbles).
## godot --headless --path . -s tests/mocap_survey.gd -- /path/to/folder

const Bvh = preload("res://scripts/mocap/bvh.gd")
const Clip = preload("res://scripts/mocap/clip.gd")


func _initialize() -> void:
	var dir: String = OS.get_cmdline_user_args()[0]
	var files := DirAccess.get_files_at(dir)
	files.sort()
	for f in files:
		if not f.ends_with(".bvh"):
			continue
		var b = Bvh.load_file(dir.path_join(f))
		if b == null:
			print("%s: unreadable" % f)
			continue
		var c = Clip.from_bvh(b, f)
		var hip_min := 9.0
		var hip_max := 0.0
		var hand_max := 0.0
		var lows := [0, 0]
		var was_low := [false, false]
		for pose in c.poses:
			hip_min = minf(hip_min, pose["pelvis"].y)
			hip_max = maxf(hip_max, pose["pelvis"].y)
			for i in 2:
				var h: Vector3 = pose["hand_l" if i == 0 else "hand_r"]
				hand_max = maxf(hand_max, h.y)
				var low := h.y < 0.75
				if low and not was_low[i]:
					lows[i] += 1
				was_low[i] = low
		var dur: float = b.duration()
		print("%-10s %5.1fs  speed %.1f m/s  hips %.2f-%.2f  hands up to %.2f  low hand dips L%d R%d (%.1f/s)" % [
			f, dur, c.mean_speed(), hip_min, hip_max, hand_max, lows[0], lows[1], (lows[0] + lows[1]) / maxf(dur, 0.1)])
	quit()
