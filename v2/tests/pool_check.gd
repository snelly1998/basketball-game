extends SceneTree
## Unlocked pools drive the green effect and celebration: godot --headless -s tests/pool_check.gd

func _init() -> void:
	var m := Match.new()
	m.human_team = -1
	m.setup("MTMML", "TTMML", 3, 3.0)
	Scenarios.apply(m, "green1")
	var p := m.players[0]
	p.fx_pool = [[14, 2]]
	p.celeb_pool = [[19, 3]]
	p.celeb_pref = -1
	var seen := {}
	for i in 600:
		m.tick(null)
		for e in m.events:
			seen[e["t"]] = e
		m.events.clear()
	var g: Dictionary = seen.get("green", {})
	var c: Dictionary = seen.get("celebrate", {})
	print("green ", g, "\ncelebrate ", c)
	var ok: bool = g.get("fx", -1) == 14 and g.get("tier", -1) == 2 and c.get("kind", -1) == 19 and c.get("tier", -1) == 3
	print("PASS" if ok else "FAIL")
	quit(0 if ok else 1)
