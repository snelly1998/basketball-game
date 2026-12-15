extends SceneTree
## Career mode checks: sims whole careers (high school, college, draft, pro
## seasons and playoffs) without drawing anything.
##   godot --headless -s tests/career_mode_test.gd
##   ... -- --careers=200     # also print how often players skip college, draft picks

var fails := 0


func check(ok: bool, what: String) -> void:
	print(("ok    " if ok else "FAIL  ") + what)
	if not ok:
		fails += 1


func _init() -> void:
	var careers := 0
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--careers="):
			careers = int(a.substr(10))
	_structure()
	_save_load()
	_whole_career(60, 7)
	_whole_career(85, 11)
	if careers > 0:
		_spread(careers)
	print("FAILURES: %d" % fails)
	quit(1 if fails > 0 else 0)


## Sim one game of yours and report it.
func _sim(c: CareerMode, ovr: int) -> void:
	var g := c.sim_my_game(ovr, 3.0)
	c.report(g["my"], g["their"], g["line"], 3.0, ovr, true)


func _structure() -> void:
	var c := CareerMode.new()
	c.start(3)
	check(c.stage == "hs" and c.teams.size() == 16 and c.alive.size() == 16, "high school: 16-team tournament")
	var g := c.next_game()
	check(not g.is_empty() and g["opp"] != c.me and str(g["home"]).length() == 5, "first game has an opponent and line-ups")
	check(c.round_label() == "FIRST ROUND", "first round label (%s)" % c.round_label())
	# win every HS game: 4 games and then either drafted or college
	var played := 0
	while c.stage == "hs":
		c.report(40, 20, {"pts": 12, "reb": 4, "ast": 3, "fgm": 5, "fga": 9}, 3.0, 60)
		played += 1
	check(played == 4, "winning out in high school takes 4 games (%d)" % played)
	check(c.titles == 1, "won the state title")
	check(c.stage in ["college", "pro"], "after high school: college or pro (%s)" % c.stage)
	if c.stage == "college":
		check(c.teams.size() == 64 and c.alive.size() == 64 and c.year == 1, "college: 64-team bracket, year 1")
		played = 0
		while c.stage == "college" and c.year == 1 and c.pending == "":
			c.report(40, 20, {"pts": 30, "reb": 10, "ast": 8, "stl": 3, "blk": 2, "fgm": 12, "fga": 18}, 3.0, 70)
			played += 1
		check(played == 6, "winning out in college takes 6 games (%d)" % played)
		check(c.pending == "declare", "a big year lets you declare")
		check(c.next_game().is_empty(), "no game while the choice is open")
		c.decide(true)
	check(c.stage == "pro" and c.teams.size() == 16 and c.schedule.size() == 16 and c.drafted != "", "drafted into a 16-team league")
	# every team plays exactly once per game day, 16 games each
	var count := {}
	var ok_days := true
	for day in c.schedule:
		var seen := {}
		for pr in day:
			for t in pr:
				if seen.has(t):
					ok_days = false
				seen[t] = true
				count[t] = int(count.get(t, 0)) + 1
		ok_days = ok_days and seen.size() == 16
	check(ok_days, "every team plays once per game day")
	var all16 := true
	for t in count:
		all16 = all16 and count[t] == 16
	check(all16, "16 games per team")
	for i in 16:
		c.report(30, 20 if i % 2 == 0 else 40, {"pts": 10}, 3.0, 75)
	var games := 0
	for r in c.wl:
		games += r[0] + r[1]
	check(c.playoffs or c.year == 2, "season over after 16 games")
	check(games == 16 * 16 or c.year == 2, "standings add up to 16 games each (%d)" % games)


func _save_load() -> void:
	var a := CareerMode.new()
	a.start(21)
	for i in 3:
		if a.next_game().is_empty():
			break
		_sim(a, 65)
	a.path = "user://career_mode_test.json"
	check(a.save(), "save")
	var b := CareerMode.load_from("user://career_mode_test.json")
	check(b.active and b.stage == a.stage and b.teams.size() == a.teams.size() and b.alive == a.alive, "load gives the same state")
	# both carry on identically (same random numbers after load)
	for i in 30:
		if a.next_game().is_empty():
			if a.pending == "declare":
				a.decide(false)
				b.decide(false)
			continue
		_sim(a, 66)
		_sim(b, 66)
	check(JSON.stringify(a.to_dict()) == JSON.stringify(b.to_dict()), "a loaded career carries on exactly like the original")
	var bad := CareerMode.from_dict({"active": true, "stage": "pro", "teams": []})
	check(not bad.active, "a broken save starts over instead of crashing")
	DirAccess.remove_absolute(ProjectSettings.globalize_path("user://career_mode_test.json"))


## A whole career with simmed games, until pro season 3.
func _whole_career(ovr: int, seed_in: int) -> void:
	var c := CareerMode.new()
	c.start(seed_in)
	var n := 0
	while not (c.stage == "pro" and c.year >= 3) and n < 400:
		if c.pending == "declare":
			c.decide(true)
			continue
		if c.next_game().is_empty():
			break
		_sim(c, ovr)
		n += 1
	check(c.stage == "pro" and c.year >= 3, "a %d-overall career reaches pro season 3 in %d games" % [ovr, n])
	for h in c.history:
		print("      " + h)


## How often a player skips college, and where he is drafted.
func _spread(n: int) -> void:
	for ovr in [60, 70, 80, 90]:
		var skip := 0
		var picks := []
		var years := []
		for k in n:
			var c := CareerMode.new()
			c.start(1000 + k)
			var guard := 0
			while c.stage != "pro" and guard < 60:
				guard += 1
				if c.pending == "declare":
					c.decide(true)
					continue
				_sim(c, ovr)
			if c.history.size() > 0 and c.history[0].begins_with("High school") and c.history.size() >= 2 and c.history[1].begins_with("Draft"):
				skip += 1
			picks.append(int(c.drafted.get_slice(" ", 1)))
			years.append(c.history.size() - 2)
		picks.sort()
		print("ovr %d: skipped college %d%%, median pick %d, best %d, worst %d" % [ovr, 100 * skip / n, picks[n / 2], picks[0], picks[n - 1]])
