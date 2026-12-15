extends SceneTree
## Smoothness of player 0's joints in a scenario: mean and max per-tick
## acceleration (metres per tick squared) and how many joint-ticks pass 2 cm.
## godot --headless -s tests/smooth_probe.gd -- --scenario=run   (JV=1 lists spikes over 6 cm)
func _init() -> void:
	var scen := "run"
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--scenario="):
			scen = a.substr(11)
	var m := Match.new()
	m.human_team = -1
	m.setup("TTMML", "TTMML", 1, 2.0)
	Scenarios.apply(m, scen)
	var p: Player = m.players[0]
	var h: Array = []
	var tot := 0.0
	var mx := 0.0
	var cnt := 0
	var big := 0
	for n in 540:
		m.tick(null)
		h.append(p.body.j.duplicate())
		if h.size() >= 3 and n > 30:
			for k in Body.COUNT:
				var a: Vector3 = h[-1][k] - 2.0 * h[-2][k] + h[-3][k]
				var l := a.length()
				tot += l
				cnt += 1
				mx = maxf(mx, l)
				if l > 0.02:
					big += 1
				if l > 0.06 and OS.get_environment("JV") != "":
					print("  t=%.2f joint=%d a=%.3f sp=%.1f pl=%s st=%.2f/%.2f ph=%.2f hz=%.2f" % [n / 60.0, k, l, p.speed(), str(p.body.planted), p.body.sw_t[0], p.body.sw_t[1], p.body.phase, p.body._hz_eff])
	print("JERK mean=%.5f max=%.4f over2cm=%d" % [tot / cnt, mx, big])
	quit()
