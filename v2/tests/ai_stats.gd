extends SceneTree
## How realistic the CPU plays, as numbers. Runs one CPU vs CPU game headless
## and prints one JSON line (both teams added together) for tests/ai_stats.py
## to average over seeds.
##   godot --headless -s tests/ai_stats.gd -- --seed=1 --minutes=3 [--zone]

const ZONES := ["rim", "short", "mid", "corner3", "above3"]


func _init() -> void:
	var seed_ := 1
	var minutes := 3.0
	var zone := false
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--seed="):
			seed_ = int(a.substr(7))
		if a.begins_with("--minutes="):
			minutes = float(a.substr(10))
		if a == "--zone":
			zone = true
	var m := Match.new()
	m.human_team = -1
	m.setup("TTMML", "TTMML", seed_, minutes)
	if zone:
		m.zone = [true, true]
	var s := {
		"poss": 0, "fga": 0, "fgm": 0, "pts": 0, "fta": 0, "to": 0,
		"to_oob_ball": 0, "to_oob_step": 0, "to_pass_steal": 0, "to_strip": 0, "to_body": 0,
		"to_viol": 0, "shot_clock_viol": 0,
		"passes": 0, "shot_contest": 0.0, "open_shots": 0, "heavily_contested": 0,
		"shot_poss_t": 0.0, "fast_break_fga": 0,
		"miss_reb": 0, "oreb": 0,
		"spacing_samples": 0, "crowd_pairs": 0.0, "mate_gap": 0.0, "onball_gap": 0.0, "onball_samples": 0,
		"paint_off": 0.0,
	}
	for z in ZONES:
		s["fga_" + z] = 0
		s["fgm_" + z] = 0
	var last_off := -1
	var reb_from := -1          # team of a missed shot, waiting for the rebound
	var pending_shot := {}      # shot id -> zone, resolved on score/miss
	var last_shot_zone := ""
	var last_shot_team := -1
	var n := 0
	var prev_state := -1
	var loose_from := ""
	while m.phase != Match.Ph.OVER and n < 60 * 60 * 60:
		var hold_before := m.ball.holder
		m.tick(null)
		n += 1
		var b := m.ball
		if b.state == Ball.St.LOOSE and prev_state != Ball.St.LOOSE:
			loose_from = ["held", "dribble", "pass", "shot", "loose"][prev_state] if prev_state >= 0 else "?"
			if m.reb_pending:
				loose_from = "rebound"
			if loose_from == "pass":
				var how := "deflected" if b.last_team != m.players[b.passer].team else ("bounced" if b.bounces > 1 else "dropped")
				s["pass_loose_" + how] = s.get("pass_loose_" + how, 0) + 1
				if OS.get_environment("LOOSE_DEBUG") != "":
					var ps: Player = m.players[b.passer]
					var rc: Player = m.players[b.pass_to]
					var lt: Player = m.players[b.last_touch]
					print("PASS LOOSE %s t=%.1f p%d (%.1f,%.1f) -> p%d (%.1f,%.1f) touched by p%d (%.1f,%.1f) ball (%.1f,%.1f,%.1f) pass_t=%.2f" % [how, n / 60.0, ps.idx, ps.pos.x, ps.pos.z, rc.idx, rc.pos.x, rc.pos.z, lt.idx, lt.pos.x, lt.pos.z, b.pos.x, b.pos.y, b.pos.z, b.t_free])
		prev_state = b.state
		if m.off_team != last_off and m.off_team >= 0:
			s["poss"] += 1
			last_off = m.off_team
		# who got the rebound
		if reb_from >= 0 and b.state == Ball.St.HELD and b.holder >= 0:
			s["miss_reb"] += 1
			if m.players[b.holder].team == reb_from:
				s["oreb"] += 1
				if OS.get_environment("REB_DEBUG") != "":
					var rp: Player = m.players[b.holder]
					print("OREB slot%d d=%.1f y=%.1f state=%d t=%.1f" % [rp.slot, Court.hoop_dist(rp.pos, m.attack_sx(rp.team)), b.pos.y, rp.state, b.t_free])
			elif OS.get_environment("REB_DEBUG") != "":
				var rp2: Player = m.players[b.holder]
				print("DREB slot%d d=%.1f y=%.1f state=%d t=%.1f" % [rp2.slot, Court.hoop_dist(rp2.pos, -m.attack_sx(rp2.team)), b.pos.y, rp2.state, b.t_free])
			reb_from = -1
		if m.phase == Match.Ph.DEAD or m.phase == Match.Ph.INBOUND:
			reb_from = -1
		var steal_tick := false
		var lost_why := ""
		for e in m.events:
			match e["t"]:
				"shot":
					if e["pts"] == 1:
						continue
					var p: Player = m.players[e["by"]]
					var z := _zone(m, p)
					s["fga"] += 1
					s["fga_" + z] += 1
					var kn: String = ["jumper", "fade", "floater", "layup", "dunk", "hook", "ft"][e["kind"]]
					s["kind_" + kn] = s.get("kind_" + kn, 0) + 1
					s["shot_contest"] += e["contest"]
					if e["contest"] < 0.15:
						s["open_shots"] += 1
					if e["contest"] > 0.5:
						s["heavily_contested"] += 1
					var pt := (m.tick_n - m.poss_start_tick) * Match.DT
					s["shot_poss_t"] += pt
					if pt < 7.0 and m.passes_this_poss <= 2:
						s["fast_break_fga"] += 1
					s["passes"] += m.passes_this_poss
					last_shot_zone = z
					last_shot_team = p.team
					if not e["make"]:
						reb_from = p.team
				"score":
					s["pts"] += e["pts"]
					if e["pts"] >= 2 and last_shot_zone != "" and e["team"] == last_shot_team:
						s["fgm"] += 1
						s["fgm_" + last_shot_zone] += 1
					last_shot_zone = ""
					reb_from = -1
				"steal":
					steal_tick = true
				"lost":
					lost_why = e["why"]
				"oob":
					if e["kind"] == "ball":
						s["to_oob_ball"] += 1
						s["oob_from_" + loose_from] = s.get("oob_from_" + loose_from, 0) + 1
					else:
						s["to_oob_step"] += 1
		if steal_tick:
			if lost_why == "":
				s["to_pass_steal"] += 1
				if OS.get_environment("STEAL_DEBUG") != "" and b.passer >= 0:
					var ps: Player = m.players[b.passer]
					var rc: Player = m.players[b.pass_to] if b.pass_to >= 0 else null
					var st: Player = m.players[b.holder]
					print("PASS STEAL t=%.1f passer p%d (%.1f,%.1f) -> p%d (%.1f,%.1f) stolen by p%d (%.1f,%.1f) ball (%.1f,%.1f,%.1f) inbound=%s" % [n / 60.0, ps.idx, ps.pos.x, ps.pos.z, rc.idx if rc else -1, rc.pos.x if rc else 0.0, rc.pos.z if rc else 0.0, st.idx, st.pos.x, st.pos.z, b.pos.x, b.pos.y, b.pos.z, m.players[b.passer].st_t])
			else:
				s["to_strip"] += 1
		elif lost_why == "body":
			s["to_body"] += 1
		if m.banner_t > 1.49 and m.banner_t < 1.51:
			if m.banner in ["BACKCOURT", "8 SECONDS", "5 SECONDS", "SHOT CLOCK"]:
				s["to_viol"] += 1
			if m.banner == "SHOT CLOCK":
				s["shot_clock_viol"] += 1
		m.events.clear()
		# spacing, sampled 4 times a second in the half court
		if n % 15 == 0 and m.phase == Match.Ph.LIVE and b.holder >= 0:
			var h := m.players[b.holder]
			var sx := m.attack_sx(h.team)
			if h.pos.x * sx > 2.0 and m.tick_n - m.poss_start_tick > 60 * 6:
				s["spacing_samples"] += 1
				var gap := 0.0
				for a in m.players:
					if a.team != h.team:
						continue
					var nearest := 99.0
					for c in m.players:
						if c.team != h.team or c.idx == a.idx:
							continue
						var d := MathX.flat_dist(a.pos, c.pos)
						nearest = minf(nearest, d)
						if c.idx > a.idx and d < 2.8:
							s["crowd_pairs"] += 1
							if OS.get_environment("CROWD_DEBUG") != "":
								print("CROWD %s-%s" % [_role(m, a, h), _role(m, c, h)])
					gap += nearest
					if Court.in_lane(a.pos, sx):
						s["paint_off"] += 1
				s["mate_gap"] += gap / 5.0
				var def := m.players[m.ai.matchup_of(h.idx)]
				if not m.zone[1 - h.team]:
					s["onball_gap"] += MathX.flat_dist(def.pos, h.pos)
					s["onball_samples"] += 1
	for t in 2:
		s["to"] += m.stats[t]["to"]
		s["fta"] += m.stats[t]["fta"]
	s["game_min"] = minutes * 4.0
	s["score"] = m.score
	for k in m.ai.shot_why:
		s["why_" + k] = m.ai.shot_why[k]
	print("AISTATS " + JSON.stringify(s))
	quit()


static func _zone(m: Match, p: Player) -> String:
	var sx := m.attack_sx(p.team)
	var o := p.sh_origin
	if p.shot == Player.Shot.DUNK:
		o = p.pos
	var d := Court.hoop_dist(o, sx)
	if Court.is_three(o, sx):
		return "corner3" if absf(o.z) > 6.0 else "above3"
	if d < 1.8 or p.shot == Player.Shot.LAYUP or p.shot == Player.Shot.DUNK:
		return "rim"
	if d < 4.6:
		return "short"
	return "mid"


static func _role(m: Match, p: Player, h: Player) -> String:
	var me = m.ai.mem[p.idx]
	var r := "H" if p == h else "s%d" % me.spot_id
	if me.cut_t > 0.0: r += "cut"
	if me.roll_t > 0.0: r += "roll"
	if m.ai.screener[p.team] == p.idx and m.ai.screen_call[p.team] > 0.0: r += "scr"
	return r
