extends SceneTree
## Player progression checks.
##   godot --headless -s tests/career_test.gd                 # ratings, points, save and load
##   godot --headless -s tests/career_test.gd -- --games=4    # plus games: your player at 60 and at 99
##   ... --team                                               # the whole home five at 60 / 99 instead

var fails := 0


func check(ok: bool, what: String) -> void:
	print(("ok    " if ok else "FAIL  ") + what)
	if not ok:
		fails += 1


func _init() -> void:
	var games := 0
	var team := false
	var minutes := 3.0
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--games="):
			games = int(a.substr(8))
		elif a == "--team":
			team = true
		elif a.begins_with("--minutes="):
			minutes = float(a.substr(10))
	_unit()
	if games > 0:
		for rating in [60, 99]:
			_games(rating, games, team, minutes)
	print("FAILURES: %d" % fails)
	quit(1 if fails > 0 else 0)


func _unit() -> void:
	var cpu := Ratings.make()
	check(is_equal_approx(cpu.k("three"), 1.0) and is_equal_approx(cpu.k("steal"), 1.0), "CPU ratings (75) are multiplier 1.0")
	var c := Career.new()
	check(c.overall() == 60, "a new player is 60 overall")
	check(c.ratings.points_to_max() == 1344, "60 to 99 everywhere costs 1344 points (got %d)" % c.ratings.points_to_max())
	check(not c.upgrade("three"), "no upgrade without points")
	c.points = 25
	for i in 12:
		c.upgrade("three")
	check(c.ratings.get_r("three") == 72 and c.points == 25 - 10 - 4, "ten 1-point and two 2-point steps (72, %d left)" % c.points)
	c.refund("three")
	check(c.ratings.get_r("three") == 71 and c.points == 13, "refund gives the 2 points back")
	var pay := Career.pay_for({"pts": 10, "reb": 4, "ast": 2, "stl": 1, "blk": 0}, true, 3.0, 1.0)
	check(pay["total"] == 15 + 10 + 10 + 6 + 4 + 2, "a 3-minute PRO win with 10/4/2/1 pays 47 (got %d)" % pay["total"])
	var short := Career.pay_for({}, false, 1.0, 0.7)
	check(short["total"] == int(round(15.0 / 3.0 * 0.8)), "a 1-minute ROOKIE loss pays little (%d)" % short["total"])
	c.award({"pts": 10, "reb": 4, "ast": 2, "stl": 1, "blk": 0, "fgm": 4, "fga": 9}, true, 3.0, 1.0)
	check(c.games == 1 and c.wins == 1 and c.points == 13 + 47, "award adds the game, the win and the points")
	c.name = "TEST GUY"
	c.build = "T"
	c.slot = 2
	c.path = "user://career_test.json"
	check(c.save(), "save")
	check(c.save(), "save again over the file")
	var l := Career.load_from("user://career_test.json")
	check(l.name == "TEST GUY" and l.build == "T" and l.slot == 2 and l.points == c.points and l.ratings.get_r("three") == 71 and l.games == 1, "load gives the same player back")
	DirAccess.remove_absolute(ProjectSettings.globalize_path("user://career_test.json"))
	var bad := Career.from_dict({"ratings": {"three": 500, "mid": -4}, "build": "Z", "slot": 9})
	check(bad.ratings.get_r("three") == 99 and bad.ratings.get_r("mid") == 25 and bad.build == "M" and bad.slot == 4, "a hand-edited save is clamped")
	# the match: ratings reach the player
	var m := Match.new()
	m.setup("MTMML", "TTMML", 1, 1.0)
	m.human_team = 0
	m.set_my_player(0, Ratings.make(99), true)
	check(m.players[0].spd_k > 1.05 and m.players[0].jump_k > 1.05, "99 speed and vertical make him faster and bouncier")
	m.tick(InputFrame.new())
	check(m.ctrl == 0, "locked: you play your own player")


func _games(rating: int, n: int, team: bool, minutes: float) -> void:
	var tot := {"pts": 0, "reb": 0, "ast": 0, "stl": 0, "blk": 0, "to": 0, "fgm": 0, "fga": 0, "tpm": 0, "tpa": 0}
	var team_pts := 0
	var opp_pts := 0
	var team_fg := [0, 0]
	var paid := 0
	var wins := 0
	for g in n:
		var m := Match.new()
		m.human_team = 0
		m.setup("MTMML", "TTMML", 100 + g, minutes)
		var rt := Ratings.make(rating)
		m.set_my_player(0, rt, true)
		if team:
			for i in range(1, 5):
				m.players[i].apply_ratings(Ratings.make(rating))
		var hi := InputFrame.new()
		var ticks := 0
		while m.phase != Match.Ph.OVER and ticks < 60 * 60 * 40:
			hi.clear()
			if m.ctrl >= 0:
				var cp := m.players[m.ctrl]
				cp.inp.clear()
				m.ai.think(cp, Match.DT)
				hi.copy_from(cp.inp)
			m.tick(hi)
			m.events.clear()
			ticks += 1
		var me := m.players[0]
		for k in tot:
			tot[k] += int(me.box[k])
		team_pts += m.score[0]
		opp_pts += m.score[1]
		team_fg[0] += m.stats[0]["fgm"]
		team_fg[1] += m.stats[0]["fga"]
		var won := m.score[0] > m.score[1]
		wins += 1 if won else 0
		paid += Career.pay_for(me.box, won, minutes, 1.0)["total"]
		# box score adds up
		var sum := 0
		for p in m.players:
			if p.team == 0:
				sum += int(p.box["pts"])
		check(sum == m.score[0], "rating %d game %d: player points add up to the score (%d vs %d)" % [rating, g, sum, m.score[0]])
	var fn := float(n)
	print("== rating %d %s, %d games of %.0f-min quarters: won %d, score %.1f - %.1f, team FG %d/%d" % [rating, "(whole home five)" if team else "(your player only)", n, minutes, wins, team_pts / fn, opp_pts / fn, team_fg[0], team_fg[1]])
	print("   your player per game: %.1f pts %.1f reb %.1f ast %.1f stl %.1f blk %.1f to, FG %d/%d, 3P %d/%d" % [tot["pts"] / fn, tot["reb"] / fn, tot["ast"] / fn, tot["stl"] / fn, tot["blk"] / fn, tot["to"] / fn, tot["fgm"], tot["fga"], tot["tpm"], tot["tpa"]])
	print("   upgrade points per game: %.1f  (60 to 99 takes 1344: about %d games like these)" % [paid / fn, int(ceil(1344.0 / maxf(paid / fn, 1.0)))])
