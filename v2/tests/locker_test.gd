extends SceneTree
## Crate odds and unlocks: godot --headless -s tests/locker_test.gd

func _init() -> void:
	Locker.path = "user://locker_test.cfg"
	DirAccess.remove_absolute(ProjectSettings.globalize_path(Locker.path))
	Locker.ensure()
	var ok := Locker.list("fx") == [[0, 0]] and Locker.list("cel") == [[1, 0]] and Locker.crates == Locker.START_CRATES
	# rarity odds over many rolls
	var n := [0, 0, 0, 0]
	var rng := RandomNumberGenerator.new()
	rng.seed = 5
	for i in 200000:
		n[Locker.roll_tier(rng.randf() * 100.0)] += 1
	var pct := []
	for c in n:
		pct.append(snappedf(c / 2000.0, 0.01))
	print("odds %% common/rare/legendary/exotic: ", pct)
	ok = ok and absf(pct[3] - 1.0) < 0.1 and absf(pct[0] - 69.0) < 0.6
	# open crates: each one unlocks something or gives a shard, and it all saves
	Locker.crates = 300
	var got := 0
	for i in 300:
		var d := Locker.open_crate()
		if not d["dup"]:
			got += 1
	var owned := Locker.list("fx").size() + Locker.list("cel").size()
	print("300 crates: %d new, owned %d, crates left %d, shards %d" % [got, owned, Locker.crates, Locker.shards])
	ok = ok and owned == got + 2
	Locker._loaded = false
	Locker.owned = {}
	Locker.ensure()
	ok = ok and Locker.list("fx").size() + Locker.list("cel").size() == owned
	print("PASS" if ok else "FAIL")
	DirAccess.remove_absolute(ProjectSettings.globalize_path(Locker.path))
	quit(0 if ok else 1)
