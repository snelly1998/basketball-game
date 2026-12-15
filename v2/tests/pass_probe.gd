extends SceneTree
## Measures which passes get picked off. Run with PASS_EXPLORE=1 so the CPU
## also throws passes its lane check would refuse. Prints one line per pass:
## PASS <outcome> <len> <toucher> then per defender along,lat_now,lat_proj,role
##   PASS_EXPLORE=1 godot --headless -s tests/pass_probe.gd -- --seed=1

func _init() -> void:
	var seed_ := 1
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--seed="):
			seed_ = int(a.substr(7))
	var m := Match.new()
	m.human_team = -1
	m.setup("TTMML", "TTMML", seed_, 3.0)
	var prev := -1
	var rec := ""
	var passer_team := -1
	var n := 0
	while m.phase != Match.Ph.OVER and n < 60 * 60 * 40:
		m.tick(null)
		n += 1
		var b := m.ball
		if b.state == Ball.St.PASS and prev != Ball.St.PASS and m.phase == Match.Ph.LIVE:
			var ps: Player = m.players[b.passer]
			var r: Player = m.players[b.pass_to]
			passer_team = ps.team
			var a := MathX.flat(b.pos)
			var to := MathX.flat(b.pass_aim)
			var len := a.distance_to(to)
			var spd := 12.5 + minf(len, 12.0) * 0.35
			rec = "%.1f s%d" % [len, m.ai.mem[r.idx].spot_id]
			var parts := []
			for o in m.players:
				if o.team == ps.team:
					continue
				var op := MathX.flat(o.pos)
				var c := MathX.seg_closest(a, to, op)
				var along := a.distance_to(c)
				var lat := c.distance_to(op)
				var opp := op + MathX.flat(o.vel) * (along / spd)
				var c2 := MathX.seg_closest(a, to, opp)
				var latp := c2.distance_to(opp)
				var role := "o"
				if m.ai.guard[o.idx] == ps.idx:
					role = "p"
				elif m.ai.guard[o.idx] == r.idx:
					role = "r"
				parts.append("%d:%.2f:%.2f:%.2f:%s" % [o.idx, along, lat, latp, role])
			rec += " " + " ".join(parts)
		if prev == Ball.St.PASS and b.state != Ball.St.PASS and rec != "":
			var out := "ok"
			var tch := -1
			if b.state == Ball.St.HELD and b.holder >= 0 and m.players[b.holder].team != passer_team:
				out = "steal"
				tch = b.holder
			elif b.state == Ball.St.LOOSE and b.last_team != passer_team:
				out = "tip"
				tch = b.last_touch
			elif b.state == Ball.St.LOOSE:
				out = "drop"
			print("PASS %s %d %s" % [out, tch, rec])
			rec = ""
		prev = b.state
		m.events.clear()
	quit()
