extends SceneTree
## Play-by-play trace of a CPU game: godot --headless -s tests/trace.gd -- --seed=1 --ticks=3000

func _init() -> void:
	var seed_ := 1
	var max_ticks := 3000
	var scen := ""
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--seed="):
			seed_ = int(a.substr(7))
		if a.begins_with("--ticks="):
			max_ticks = int(a.substr(8))
		if a.begins_with("--scenario="):
			scen = a.substr(11)
	var m := Match.new()
	m.human_team = -1
	m.setup("MTMML", "TTMML", seed_, 3.0)
	if scen != "":
		Scenarios.apply(m, scen)
	var last_state := -1
	var last_holder := -2
	var last_phase := -1
	var names := ["HELD", "DRIBBLE", "PASS", "SHOT", "LOOSE"]
	var pst := ["FREE", "DRIBBLE", "HOLD", "SHOT", "PASS", "LEAP", "STUN"]
	for n in max_ticks:
		m.tick(null)
		var b := m.ball
		var t := "%6.2f" % (n / 60.0)
		if m.phase != last_phase:
			print(t, " PHASE ", ["LIVE", "DEAD", "INBOUND", "SCORED", "OVER", "FT"][m.phase], "  ", m.banner if m.banner_t > 0 else "")
			last_phase = m.phase
		var key := b.state * 100 + b.holder
		if b.state == Ball.St.DRIBBLE or (b.state == Ball.St.HELD and last_state == Ball.St.DRIBBLE and b.holder == last_holder):
			key = 100 + b.holder   # dribbling: don't print every bounce
			if last_state != Ball.St.DRIBBLE and last_state != Ball.St.HELD:
				key = -5
		if b.state != last_state or b.holder != last_holder:
			var quiet := (b.state == Ball.St.DRIBBLE and last_state == Ball.St.HELD and b.holder == last_holder) or \
				(b.state == Ball.St.HELD and last_state == Ball.St.DRIBBLE and b.holder == last_holder)
			if not quiet:
				var who := ""
				if b.holder >= 0:
					var p := m.players[b.holder]
					who = " p%d(%s) at (%.1f, %.1f)" % [p.idx, pst[p.state], p.pos.x, p.pos.z]
				print(t, " ball ", names[b.state], who, "  pos (%.1f, %.1f, %.1f) sc=%.0f" % [b.pos.x, b.pos.y, b.pos.z, m.shot_clock])
			last_state = b.state
			last_holder = b.holder
		for e in m.events:
			if e["t"] != "sfx":
				print(t, "   ", e)
			elif e["name"] in ["rim", "board", "whistle"]:
				print(t, "   sfx ", e["name"])
		m.events.clear()
	print("score ", m.score)
	for tt in 2:
		print(m.stats[tt])
	quit()
