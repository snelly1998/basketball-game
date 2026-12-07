class_name CareerMode
extends RefCounted
## Career mode: your own player (Career, the MY PLAYER ratings) goes from a
## high school tournament to the pros.
##
##   HIGH SCHOOL  a 16-team state tournament, 4 games if you keep winning. A
##                big enough showing gets you drafted straight to the pros,
##                otherwise you go to college.
##   COLLEGE      every year is a 64-team national tournament (6 games if you
##                keep winning). After a good year you may declare for the
##                draft; after year 4 you have to.
##   PRO          a 16-team league: 16-game seasons, then the top 8 play
##                best-of-3 playoff series. Seasons repeat.
##
## You play (or sim) only your own team's games; every other game is simmed
## from team strength. Team strength is an overall rating that also becomes
## the ratings of the CPU players in a game you play, so high school teams
## really are worse than pro teams. Saved as JSON next to my_player.json.

const VERSION := 1
const PATH := "user://career_mode.json"

const HS_TEAMS := 16
const COLLEGE_TEAMS := 64
const PRO_TEAMS := 16
const SEASON_GAMES := 16
const PLAYOFF_TEAMS := 8
const SERIES_WINS := 2          # best of 3
const COLLEGE_YEARS := 4

## Team overall ranges per level: [low, high]
const HS_OVR := [50, 66]
const COLLEGE_OVR := [60, 76]
const PRO_OVR := [72, 85]

## Draft stock (0..100, see `stock`) needed to skip college, and to be allowed
## to leave college early.
const HS_DRAFT_STOCK := 62.0
const DECLARE_STOCK := 40.0

const PLACES := ["Riverside", "Oak Hill", "Lakeview", "Westfield", "Eastbrook", "Northgate", "Southport", "Cedar Creek",
	"Pine Valley", "Maple Grove", "Stonebridge", "Fairmont", "Bayside", "Highland", "Clearwater", "Ironwood",
	"Silver Lake", "Granite City", "Red Rock", "Sunset Ridge", "Fox Hollow", "Willow Park", "Brookfield", "Hillcrest",
	"Harbor City", "Elm Ridge", "Copper Falls", "Mill Creek", "Summit", "Kingsport", "Ashford", "Blue Springs"]
const MASCOTS := ["Hawks", "Wolves", "Bears", "Comets", "Knights", "Rams", "Storm", "Falcons", "Tigers", "Pilots",
	"Owls", "Bison", "Vipers", "Mustangs", "Lynx", "Titans"]
const PRO_CITIES := ["Metro", "Bay City", "Capital", "Lakeshore", "Desert", "Harbor", "Mountain", "River City",
	"Gulf", "Prairie", "Northern", "Coastal", "Steel City", "Sun Valley", "Twin Lakes", "Empire"]
const KINDS := ["T", "M", "L"]

var active := false
var stage := ""                 # "hs", "college", "pro"
var year := 1                   # college year, or pro season
var teams: Array = []           # {"n": name, "a": abbreviation, "o": overall, "l": line-up}
var me := 0                     # your team's index in `teams`
var alive: Array = []           # knockout: teams still in, in bracket order (1st plays 2nd, ...)
var rounds_won := 0
var schedule: Array = []        # pro: per game day, pairs [a, b]
var game_i := 0                 # pro: game days played this season
var wl: Array = []              # pro: [wins, losses] per team
var playoffs := false
var series: Array = []          # pro playoffs: [wins of alive[2i], wins of alive[2i+1]] per series
var pending := ""               # "declare": you choose to declare or stay in school
var news: Array[String] = []    # what just happened, shown on the career screen
var history: Array[String] = [] # one line per finished stage
var gs: Array = []              # your game scores at this stage (per 3-minute quarters)
var titles := 0
var drafted := ""               # "Pick 3 by Metro Hawks, year 2026"
var last_game := {}             # your last game: {"opp", "my", "their", "line", "won", "sim"}
var seed_ := 1
var rng := RandomNumberGenerator.new()
var path := PATH


# ================================================================ starting
func start(seed_in: int) -> void:
	seed_ = seed_in
	rng.seed = seed_in
	active = true
	history.clear()
	titles = 0
	drafted = ""
	last_game = {}
	year = 1
	_start_hs()


func _start_hs() -> void:
	stage = "hs"
	teams = _make_teams(HS_TEAMS, HS_OVR, "hs")
	me = 0
	teams[me]["o"] = 58
	_start_knockout()
	news = ["Your high school is in the state tournament: 16 teams, win 4 to take the title.",
		"Play big and the pro scouts may draft you straight out of high school."]


func _start_college(team_ovr: int) -> void:
	stage = "college"
	teams = _make_teams(COLLEGE_TEAMS, COLLEGE_OVR, "college")
	me = 0
	teams[me]["o"] = team_ovr
	_start_knockout()


func _start_knockout() -> void:
	alive = range(teams.size())
	_shuffle(alive)
	rounds_won = 0
	gs = []
	pending = ""


func _start_pro_season() -> void:
	stage = "pro"
	playoffs = false
	game_i = 0
	gs = []
	wl = []
	for i in teams.size():
		wl.append([0, 0])
	schedule = _round_robin(teams.size(), SEASON_GAMES)


# ============================================================== what's next
## Your next game, or {} when there is none (a choice is pending).
## {"label", "opp", "home", "away", "home_ovr", "away_ovr", "home_abbr", "away_abbr"}
func next_game() -> Dictionary:
	if not active or pending != "":
		return {}
	var opp := _opponent()
	if opp < 0:
		return {}
	return {"label": round_label(), "opp": opp, "opp_name": teams[opp]["n"], "opp_ovr": int(teams[opp]["o"]),
		"home": teams[me]["l"], "away": teams[opp]["l"], "home_ovr": int(teams[me]["o"]), "away_ovr": int(teams[opp]["o"]),
		"home_abbr": teams[me]["a"], "away_abbr": teams[opp]["a"]}


func _opponent() -> int:
	if stage == "pro" and not playoffs:
		if game_i >= schedule.size():
			return -1
		for pr in schedule[game_i]:
			if pr[0] == me:
				return pr[1]
			if pr[1] == me:
				return pr[0]
		return -1
	var k := alive.find(me)
	if k < 0:
		return -1
	return alive[k ^ 1]


func stage_name() -> String:
	match stage:
		"hs":
			return "HIGH SCHOOL STATE TOURNAMENT"
		"college":
			return "COLLEGE YEAR %d   NATIONAL TOURNAMENT" % year
		"pro":
			return "PRO SEASON %d   %s" % [year, "PLAYOFFS" if playoffs else "REGULAR SEASON"]
	return ""


func round_label() -> String:
	if stage == "pro" and not playoffs:
		return "GAME %d OF %d" % [game_i + 1, SEASON_GAMES]
	var n := alive.size()
	var name := ""
	match n:
		2:
			name = "FINALS" if stage == "pro" else ("CHAMPIONSHIP" if stage == "college" else "STATE FINAL")
		4:
			name = "FINAL FOUR" if stage == "college" else "SEMIFINAL"
		8:
			name = "ELITE 8" if stage == "college" else ("QUARTERFINAL" if stage == "hs" else "FIRST ROUND")
		16:
			name = "SWEET 16" if stage == "college" else "FIRST ROUND"
		32:
			name = "SECOND ROUND"
		_:
			name = "FIRST ROUND"
	if stage == "pro":
		var s := _my_series()
		if s >= 0:
			var mine: int = 0 if alive[s * 2] == me else 1
			name += "   GAME %d   SERIES %d-%d" % [series[s][0] + series[s][1] + 1, series[s][mine], series[s][1 - mine]]
	return name


# ============================================================ game results
## Record your game. `line` is your player's box score, `minutes` the quarter length.
func report(my_pts: int, their_pts: int, line: Dictionary, minutes: float, ovr: int, simmed := false) -> void:
	var opp := _opponent()
	if opp < 0:
		return
	my_ovr = ovr
	var won := my_pts > their_pts
	gs.append(game_score(line) * 3.0 / maxf(minutes, 0.5))
	last_game = {"opp": teams[opp]["n"], "my": my_pts, "their": their_pts, "line": line.duplicate(), "won": won, "sim": simmed}
	news = ["%s %d-%d vs %s.   You: %d PTS  %d REB  %d AST" % ["WON" if won else "LOST", my_pts, their_pts, teams[opp]["n"],
		int(line.get("pts", 0)), int(line.get("reb", 0)), int(line.get("ast", 0))]]
	if stage == "pro" and not playoffs:
		_season_day(won)
	elif stage == "pro":
		_playoff_game(won)
	else:
		_knockout_round(won)


func _knockout_round(won: bool) -> void:
	var next := []
	for i in range(0, alive.size(), 2):
		var a: int = alive[i]
		var b: int = alive[i + 1]
		if a == me or b == me:
			next.append(me if won else (b if a == me else a))
		else:
			next.append(a if _sim_win(a, b) else b)
	alive = next
	if won:
		rounds_won += 1
	if not won or alive.size() == 1:
		var champ := won and alive.size() == 1
		if champ:
			titles += 1
		if stage == "hs":
			_end_hs(champ)
		else:
			_end_college_year(champ)


func _end_hs(champ: bool) -> void:
	var st := stock(champ)
	var how := "won the state title" if champ else "lost in the %s" % _out_round_name()
	history.append("High school: %s, %.1f game score, draft stock %d" % [how, _avg_gs(), int(st)])
	if st >= HS_DRAFT_STOCK:
		news.append("Your high school team %s. The scouts have seen enough: you are entering the draft." % how)
		_draft(st)
	else:
		var ovr := clampi(int(round(62.0 + st * 0.15)), COLLEGE_OVR[0] + 2, COLLEGE_OVR[1] - 2)
		_start_college(ovr)
		news.append("Your high school team %s. Draft stock %d (%d skips college)." % [how, int(st), int(HS_DRAFT_STOCK)])
		news.append("You signed with %s (%d OVR). The national tournament awaits." % [teams[me]["n"], ovr])


func _end_college_year(champ: bool) -> void:
	var st := stock(champ)
	var how := "won the national title" if champ else "lost in the %s" % _out_round_name()
	history.append("College year %d: %s, %.1f game score, draft stock %d" % [year, how, _avg_gs(), int(st)])
	news.append("%s %s. Draft stock %d." % [teams[me]["n"], how, int(st)])
	if year >= COLLEGE_YEARS:
		news.append("That was your senior year: you are entering the draft.")
		_draft(st)
	elif st >= DECLARE_STOCK:
		pending = "declare"
		_last_stock = st
		news.append("Scouts project you around pick %d. Declare for the draft, or stay in school?" % draft_pick(st))
	else:
		news.append("Scouts want to see more (stock %d to declare). On to year %d." % [int(DECLARE_STOCK), year + 1])
		_next_college_year()


var _last_stock := 0.0


## Answer the "declare" choice.
func decide(declare: bool) -> void:
	if pending != "declare":
		return
	pending = ""
	news = []
	if declare:
		_draft(_last_stock)
	else:
		news.append("You are staying in school for year %d." % (year + 1))
		_next_college_year()


func _next_college_year() -> void:
	year += 1
	var o := mini(int(teams[me]["o"]) + 1, COLLEGE_OVR[1])
	var n: String = teams[me]["n"]
	var l: String = teams[me]["l"]
	_start_college(o)
	teams[me]["n"] = n
	teams[me]["a"] = _abbr(n)
	teams[me]["l"] = l


func _draft(st: float) -> void:
	var pick := draft_pick(st)
	var from := stage
	teams = _make_teams(PRO_TEAMS, PRO_OVR, "pro")
	# better picks go to worse teams
	var order := range(teams.size())
	order.sort_custom(func(x, y): return int(teams[x]["o"]) < int(teams[y]["o"]))
	me = order[(pick - 1) % teams.size()]
	year = 1
	drafted = "Pick %d by the %s, out of %s" % [pick, teams[me]["n"], "high school" if from == "hs" else "college"]
	history.append("Draft: " + drafted)
	news.append("DRAFT NIGHT: the %s take you with pick %d!" % [teams[me]["n"], pick])
	_start_pro_season()


func _season_day(won: bool) -> void:
	for pr in schedule[game_i]:
		var a: int = pr[0]
		var b: int = pr[1]
		var a_wins := (won if a == me else not won) if (a == me or b == me) else _sim_win(a, b)
		wl[a][0 if a_wins else 1] += 1
		wl[b][1 if a_wins else 0] += 1
	game_i += 1
	if game_i >= SEASON_GAMES:
		var st := standings()
		alive = []
		for s in [0, 7, 3, 4, 1, 6, 2, 5]:     # 1v8, 4v5, 2v7, 3v6
			alive.append(st[s])
		var rank := st.find(me) + 1
		news.append("Regular season over: %d-%d, %s place." % [wl[me][0], wl[me][1], _ordinal(rank)])
		playoffs = true
		series = []
		for i in alive.size() / 2:
			series.append([0, 0])
		if rank > PLAYOFF_TEAMS:
			news.append("You missed the playoffs.")
			_finish_playoffs_without_me()


func _my_series() -> int:
	var k := alive.find(me)
	return -1 if k < 0 else k / 2


func _playoff_game(won: bool) -> void:
	var s := _my_series()
	var mine: int = 0 if alive[s * 2] == me else 1
	series[s][mine if won else 1 - mine] += 1
	if maxi(series[s][0], series[s][1]) < SERIES_WINS:
		return
	_advance_playoff_round()
	if alive.find(me) < 0:
		news.append("You were knocked out of the playoffs.")
		_finish_playoffs_without_me()
	elif alive.size() == 1:
		titles += 1
		news.append("CHAMPIONS! The %s win the title in season %d." % [teams[me]["n"], year])
		history.append("Pro season %d: %d-%d, won the championship" % [year, wl[me][0], wl[me][1]])
		_next_pro_season()
	else:
		news.append("Series won! On to the %s." % round_label().get_slice("   ", 0))


## Finish every series of this round that is not over yet, then move on.
func _advance_playoff_round() -> void:
	var next := []
	for i in series.size():
		var a: int = alive[i * 2]
		var b: int = alive[i * 2 + 1]
		while maxi(series[i][0], series[i][1]) < SERIES_WINS:
			series[i][0 if _sim_win(a, b) else 1] += 1
		next.append(a if series[i][0] >= SERIES_WINS else b)
	alive = next
	series = []
	for i in alive.size() / 2:
		series.append([0, 0])


func _finish_playoffs_without_me() -> void:
	while alive.size() > 1:
		_advance_playoff_round()
	news.append("The %s won the championship." % teams[alive[0]]["n"])
	var rank := standings().find(me) + 1
	history.append("Pro season %d: %d-%d (%s), %s" % [year, wl[me][0], wl[me][1], _ordinal(rank),
		"missed the playoffs" if rank > PLAYOFF_TEAMS else "lost in the playoffs"])
	_next_pro_season()


func _next_pro_season() -> void:
	year += 1
	for t in teams:
		t["o"] = clampi(int(t["o"]) + rng.randi_range(-2, 2), PRO_OVR[0] - 2, PRO_OVR[1] + 2)
	_start_pro_season()
	news.append("Season %d starts: %d games, then the top %d make the playoffs." % [year, SEASON_GAMES, PLAYOFF_TEAMS])


## Team indices by record, best first (ties: better overall).
func standings() -> Array:
	var order := range(teams.size())
	order.sort_custom(func(x, y):
		if wl[x][0] != wl[y][0]:
			return wl[x][0] > wl[y][0]
		return int(teams[x]["o"]) > int(teams[y]["o"]))
	return order


# ================================================================ simming
## Win chance of team a over team b from overall: 50% when equal, ~73% at +4.
func win_prob(a: int, b: int) -> float:
	return 1.0 / (1.0 + exp(-(float(teams[a]["o"]) - float(teams[b]["o"])) / 4.0))


func _sim_win(a: int, b: int) -> bool:
	return rng.randf() < win_prob(a, b)


## Sim your own next game: a score and a line for your player from his overall.
## Returns {"my", "their", "line"}; call `report` with it.
func sim_my_game(my_ovr: int, minutes: float) -> Dictionary:
	var opp := _opponent()
	if opp < 0:
		return {}
	# your own overall counts as one of the five
	var team_ovr := (float(teams[me]["o"]) * 4.0 + my_ovr) / 5.0
	var p := 1.0 / (1.0 + exp(-(team_ovr - float(teams[opp]["o"])) / 4.0))
	var won := rng.randf() < p
	var per := 9.5 * minutes
	var a := int(round(per + rng.randf_range(-0.25, 0.25) * per))
	var b := int(round(per + rng.randf_range(-0.25, 0.25) * per))
	if a == b:
		a += 2
	if (a > b) != won:
		var t := a
		a = b
		b = t
	return {"my": a, "their": b, "line": sim_line(my_ovr, a, minutes)}


func sim_line(ovr: int, team_pts: int, minutes: float) -> Dictionary:
	var lk := minutes / 3.0
	var good := clampf((ovr - 60) / 39.0, 0.0, 1.0)
	var share := clampf((0.17 + good * 0.25) * rng.randf_range(0.6, 1.4), 0.05, 0.6)
	var pts := int(round(team_pts * share))
	var tpm := rng.randi_range(0, pts / 6)
	var fgm := tpm + (pts - tpm * 3) / 2
	var ftm := pts - tpm * 3 - (fgm - tpm) * 2
	var fga := fgm + int(round(fgm * rng.randf_range(0.6, 1.3))) + 1
	return {"pts": pts, "fgm": fgm, "fga": fga, "tpm": tpm, "tpa": tpm + rng.randi_range(0, 3), "ftm": ftm,
		"reb": int(round((2.0 + good * 5.0) * lk * rng.randf_range(0.5, 1.5))),
		"ast": int(round((1.5 + good * 4.0) * lk * rng.randf_range(0.4, 1.6))),
		"stl": int(round((0.4 + good * 1.4) * lk * rng.randf_range(0.0, 2.0))),
		"blk": int(round((0.2 + good * 1.0) * lk * rng.randf_range(0.0, 2.0))),
		"to": int(round(1.0 * lk * rng.randf_range(0.0, 2.0)))}


# ================================================================== draft
## A simple game score (Hollinger-style) for one line.
static func game_score(l: Dictionary) -> float:
	var fga := float(l.get("fga", 0))
	var fgm := float(l.get("fgm", 0))
	return float(l.get("pts", 0)) + 0.4 * fgm - 0.7 * fga + 0.7 * float(l.get("reb", 0)) + 0.7 * float(l.get("ast", 0)) \
		+ float(l.get("stl", 0)) + 0.7 * float(l.get("blk", 0)) - float(l.get("to", 0))


func _avg_gs() -> float:
	if gs.is_empty():
		return 0.0
	var s := 0.0
	for g in gs:
		s += g
	return s / gs.size()


## Draft stock, 0..100: your overall, how you played, how far your team went.
var my_ovr := 60     # your overall at the last reported game


func stock(champ: bool) -> float:
	var s := (my_ovr - 60) * 1.0 + _avg_gs() * 2.2 + rounds_won * 3.0 + (6.0 if champ else 0.0)
	return clampf(s, 0.0, 100.0)


## Stock 80 or more is the first pick, 0 the 60th (last pick of round 2).
static func draft_pick(st: float) -> int:
	return clampi(int(round(61.0 - st * 0.75)), 1, 60)


# ================================================================ helpers
func _make_teams(n: int, ovr: Array, level: String) -> Array:
	var out := []
	var used := {}
	for i in n:
		var nm := ""
		for tries in 200:
			if level == "pro":
				nm = "%s %s" % [PRO_CITIES[i % PRO_CITIES.size()], MASCOTS[rng.randi() % MASCOTS.size()]]
			else:
				var place: String = PLACES[rng.randi() % PLACES.size()]
				if level == "hs":
					nm = place + " High"
				else:
					var kind: int = rng.randi() % 3
					nm = place + (" State" if kind == 0 else (" Tech" if kind == 1 else " " + MASCOTS[rng.randi() % MASCOTS.size()]))
			if not used.has(nm) and not used.has(_abbr(nm)):
				break
		used[nm] = true
		used[_abbr(nm)] = true
		out.append({"n": nm, "a": _abbr(nm), "o": rng.randi_range(ovr[0], ovr[1]), "l": _lineup()})
	return out


func _lineup() -> String:
	var s := ""
	for slot in 5:
		var w: Array = [[3, 2, 0], [2, 3, 0], [1, 3, 1], [0, 2, 3], [0, 1, 4]][slot]
		var r: int = rng.randi() % (w[0] + w[1] + w[2])
		s += "T" if r < w[0] else ("M" if r < w[0] + w[1] else "L")
	return s


static func _abbr(nm: String) -> String:
	var parts := nm.split(" ", false)
	if parts.size() >= 2:
		return (parts[0].substr(0, 2) + parts[1].substr(0, 2)).to_upper()
	return nm.substr(0, 4).to_upper()


func _shuffle(a: Array) -> void:
	for i in range(a.size() - 1, 0, -1):
		var j := rng.randi() % (i + 1)
		var t = a[i]
		a[i] = a[j]
		a[j] = t


## Circle-method round robin: `days` game days of n/2 pairs (repeats after n-1).
func _round_robin(n: int, days: int) -> Array:
	var ids := range(n)
	_shuffle(ids)
	var out := []
	for d in days:
		var day := []
		var r := d % (n - 1)
		var rot := [ids[0]]
		for k in n - 1:
			rot.append(ids[1 + (k + r) % (n - 1)])
		for k in n / 2:
			day.append([rot[k], rot[n - 1 - k]] if d % 2 == 0 else [rot[n - 1 - k], rot[k]])
		out.append(day)
	return out


func _out_round_name() -> String:
	var lost_at := alive.size() * 2
	var keep := alive
	alive = range(lost_at)
	var nm := round_label().to_lower()
	alive = keep
	return nm


static func _ordinal(n: int) -> String:
	var suf := "th"
	if n % 100 < 11 or n % 100 > 13:
		suf = ["th", "st", "nd", "rd", "th", "th", "th", "th", "th", "th"][n % 10]
	return "%d%s" % [n, suf]


# ============================================================ save / load
func to_dict() -> Dictionary:
	return {"version": VERSION, "active": active, "stage": stage, "year": year, "teams": teams, "me": me, "alive": alive,
		"rounds_won": rounds_won, "schedule": schedule, "game_i": game_i, "wl": wl, "playoffs": playoffs, "series": series,
		"pending": pending, "last_stock": _last_stock, "news": news, "history": history, "gs": gs, "titles": titles,
		"drafted": drafted, "last_game": last_game, "seed": seed_, "rng_state": str(rng.state)}


static func from_dict(d: Dictionary) -> CareerMode:
	var c := CareerMode.new()
	c.active = bool(d.get("active", false))
	c.stage = str(d.get("stage", ""))
	c.year = int(d.get("year", 1))
	c.teams = d.get("teams", [])
	for t in c.teams:
		t["o"] = int(t.get("o", 70))
	c.me = int(d.get("me", 0))
	c.alive = _ints(d.get("alive", []))
	c.rounds_won = int(d.get("rounds_won", 0))
	c.schedule = []
	for day in d.get("schedule", []):
		var dd := []
		for pr in day:
			dd.append(_ints(pr))
		c.schedule.append(dd)
	c.game_i = int(d.get("game_i", 0))
	c.wl = []
	for r in d.get("wl", []):
		c.wl.append(_ints(r))
	c.playoffs = bool(d.get("playoffs", false))
	c.series = []
	for s in d.get("series", []):
		c.series.append(_ints(s))
	c.pending = str(d.get("pending", ""))
	c._last_stock = float(d.get("last_stock", 0.0))
	for s in d.get("news", []):
		c.news.append(str(s))
	for s in d.get("history", []):
		c.history.append(str(s))
	c.gs = d.get("gs", [])
	c.titles = int(d.get("titles", 0))
	c.drafted = str(d.get("drafted", ""))
	c.last_game = d.get("last_game", {})
	c.seed_ = int(d.get("seed", 1))
	c.rng.seed = c.seed_
	if d.has("rng_state"):
		c.rng.state = int(str(d["rng_state"]))
	# a broken or foreign file: start over rather than crash
	if c.active and (c.teams.is_empty() or c.me < 0 or c.me >= c.teams.size() or not c.stage in ["hs", "college", "pro"]):
		c.active = false
	return c


static func _ints(a) -> Array:
	var out := []
	if a is Array:
		for x in a:
			out.append(int(x))
	return out


static func load_from(p := PATH) -> CareerMode:
	var c := CareerMode.new()
	if FileAccess.file_exists(p):
		var f := FileAccess.open(p, FileAccess.READ)
		if f != null:
			var d = JSON.parse_string(f.get_as_text())
			if d is Dictionary:
				c = from_dict(d)
	c.path = p
	return c


func save() -> bool:
	var f := FileAccess.open(path, FileAccess.WRITE)
	if f == null:
		return false
	f.store_string(JSON.stringify(to_dict(), "\t"))
	f.close()
	return true
