extends SceneTree
## Motion matching database: load time, search time, and a self-match check.
##   godot --headless --path . -s tests/mm_bench.gd

const MM = preload("res://scripts/mocap/motion_matcher.gd")


func _init() -> void:
	var t0 := Time.get_ticks_usec()
	var db = MM.get_db()
	print("load %.0f ms, ok=%s, %d frames, %d boxes" % [(Time.get_ticks_usec() - t0) / 1000.0, db.ok, db.n, db.box_lo.size() / MM.DIMS])
	var rng := RandomNumberGenerator.new()
	rng.seed = 7
	var tot := 0.0
	var hits := 0
	var N := 200
	for k in N:
		var r := rng.randi_range(0, 2 * db.n - 1)
		var q := PackedFloat32Array()
		q.resize(MM.DIMS)
		var r2 := rng.randi_range(0, 2 * db.n - 1) if k % 2 == 1 else r
		for d in MM.DIMS:
			q[d] = db.feats[(r2 if d < 12 else r) * MM.DIMS + d] + rng.randfn(0.0, 0.05)
		var t := Time.get_ticks_usec()
		var res: Array = db.search(q, INF, 7)
		tot += Time.get_ticks_usec() - t
		if k % 2 == 0 and abs(res[0] - r) < 4:
			hits += 1
	print("search %.2f ms avg, self-match %d/%d" % [tot / N / 1000.0, hits, N])
	quit()
