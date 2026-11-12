extends SceneTree
## Headless CPU-vs-CPU game. Prints the box score.
## godot --headless -s tests/sim_test.gd -- --seed=1 --minutes=2

func _init() -> void:
	var seed_ := 1
	var minutes := 2.0
	var verbose := false
	var bot := false
	var max_ticks := 60 * 60 * 40
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--seed="):
			seed_ = int(a.substr(7))
		if a.begins_with("--minutes="):
			minutes = float(a.substr(10))
		if a.begins_with("--ticks="):
			max_ticks = int(a.substr(8))
		if a == "--bot":
			bot = true
		if a == "--verbose":
			verbose = true
	var m := Match.new()
	m.human_team = 0 if bot else -1
	var hi := InputFrame.new()
	var ctrl_changes := 0
	var last_ctrl := -1
	m.setup("TTMML", "TTMML", seed_, minutes)
	var t0 := Time.get_ticks_msec()
	var n := 0
	var kinds := {}
	var held_by_state := {}
	var loose_t := 0.0
	var why := {}
	var last_banner_t := 0.0
	while m.phase != Match.Ph.OVER and n < max_ticks:
		if bot:
			hi.clear()
			if m.ctrl >= 0:
				var cp := m.players[m.ctrl]
				cp.inp.clear()
				m.ai.think(cp, Match.DT)
				hi.copy_from(cp.inp)
				hi.switch_btn = hi.pass_btn
			m.tick(hi)
			if m.ctrl != last_ctrl:
				ctrl_changes += 1
				last_ctrl = m.ctrl
		else:
			m.tick(null)
		n += 1
		if m.ball.state == Ball.St.LOOSE and m.phase == Match.Ph.LIVE:
			loose_t += Match.DT
		for e in m.events:
			if e["t"] == "shot":
				var k: int = e["kind"]
				kinds[k] = kinds.get(k, 0) + 1
				if verbose:
					print("%s shot by %d kind=%d pts=%d contest=%.2f prob=%.2f make=%s" % [m.period_name(), e["by"], k, e["pts"], e["contest"], e["prob"], e["make"]])
			elif e["t"] == "green" or e["t"] == "celebrate":
				why[e["t"]] = why.get(e["t"], 0) + 1
			elif e["t"] == "lost":
				why["lost:" + e["why"]] = why.get("lost:" + e["why"], 0) + 1
			elif e["t"] == "steal":
				why["steal(pass or strip)"] = why.get("steal(pass or strip)", 0) + 1
			elif verbose and e["t"] != "sfx":
				print("  ", e)
		if m.banner_t > 1.49 and m.banner_t < 1.51:
			why[m.banner] = why.get(m.banner, 0) + 1
		m.events.clear()
	var ms := Time.get_ticks_msec() - t0
	print("ticks=%d  %.1f ms  (%.0fx real time)" % [n, ms, n / 60.0 / (ms / 1000.0)])
	print("score ", m.score, "  shot kinds ", kinds, "  loose %.1fs" % loose_t)
	print("why ", why, "  ctrl changes ", ctrl_changes)
	for t in 2:
		print("team %d: %s" % [t, m.stats[t]])
	quit()
