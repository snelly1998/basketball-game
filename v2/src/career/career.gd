class_name Career
extends RefCounted
## Your own player: name, build, position, ratings and the upgrade points
## earned by playing. Starts at 60 overall; every finished game pays points,
## and points raise ratings one at a time until everything is 99.
##
## Saved as JSON in user:// (on Windows %APPDATA%/Godot/app_userdata/<project>/).
## Everything the match needs is `ratings` plus `build` and `slot`, so an online
## guest could send the same Dictionary to a host later.

const VERSION := 1
const PATH := "user://my_player.json"
const POSITIONS := ["PG", "SG", "SF", "PF", "C"]

# ---- what a finished game pays (see `award`) ----
const PAY_GAME := 15.0        # finishing a game, at 3-minute quarters
const PAY_WIN := 10.0         # winning it, at 3-minute quarters
const PAY := {"pts": 1.0, "reb": 1.5, "ast": 2.0, "stl": 2.0, "blk": 2.0}
const DIFF_PAY := [[0.8, 0.8], [1.1, 1.0], [1.3, 1.3]]    # [difficulty up to, multiplier]

var name := "ROOKIE"
var build := "M"              # body type: T, M or L
var slot := 0                 # 0 PG .. 4 C on the home team
var ratings := Ratings.make(Ratings.START)
var points := 0               # upgrade points not yet spent
var earned := 0               # all points ever earned
var games := 0
var wins := 0
var totals := {"pts": 0, "reb": 0, "ast": 0, "stl": 0, "blk": 0}
var last := {}                # what the last finished game paid, for the HUD
var path := PATH


func overall() -> int:
	return ratings.overall()


## Points to raise `key` by one, or 0 when it is already 99.
func cost_of(key: String) -> int:
	var v := ratings.get_r(key)
	return 0 if v >= Ratings.MAX else Ratings.cost(v)


func can_upgrade(key: String) -> bool:
	var c := cost_of(key)
	return c > 0 and points >= c


func upgrade(key: String) -> bool:
	if not can_upgrade(key):
		return false
	points -= cost_of(key)
	ratings.v[key] = ratings.get_r(key) + 1
	return true


## Undo one point of an upgrade (the screen only allows this for points
## bought since it was opened).
func refund(key: String) -> bool:
	var v := ratings.get_r(key)
	if v <= Ratings.START:
		return false
	ratings.v[key] = v - 1
	points += Ratings.cost(v - 1)
	return true


## Pay out a finished game. `line` is your player's box score. Returns what
## was paid, also kept in `last`.
static func pay_for(line: Dictionary, won: bool, minutes: float, difficulty: float) -> Dictionary:
	var len_k := clampf(minutes / 3.0, 0.34, 2.0)
	var diff_k := 1.3
	for d in DIFF_PAY:
		if difficulty <= d[0] + 0.001:
			diff_k = d[1]
			break
	var base := PAY_GAME * len_k
	var win := PAY_WIN * len_k if won else 0.0
	var perf := 0.0
	for k in PAY:
		perf += float(line.get(k, 0)) * float(PAY[k])
	var total := int(round((base + win + perf) * diff_k))
	return {"game": int(round(base * diff_k)), "win": int(round(win * diff_k)), "perf": int(round(perf * diff_k)), "total": total}


func award(line: Dictionary, won: bool, minutes: float, difficulty: float) -> Dictionary:
	var before := overall()
	var pay := pay_for(line, won, minutes, difficulty)
	points += pay["total"]
	earned += pay["total"]
	games += 1
	if won:
		wins += 1
	for k in totals:
		totals[k] = int(totals[k]) + int(line.get(k, 0))
	last = pay.duplicate()
	last["line"] = line.duplicate()
	last["won"] = won
	last["ovr"] = before
	return pay


## Rough number of games like the last one it still takes to max out.
func games_to_max() -> int:
	var need := maxi(ratings.points_to_max() - points, 0)
	if need == 0:
		return 0
	var per := 35.0
	if games > 0:
		per = maxf(float(earned) / games, 5.0)
	return int(ceil(need / per))


func to_dict() -> Dictionary:
	return {"version": VERSION, "name": name, "build": build, "slot": slot, "ratings": ratings.to_dict(),
		"points": points, "earned": earned, "games": games, "wins": wins, "totals": totals.duplicate()}


static func from_dict(d: Dictionary) -> Career:
	var c := Career.new()
	c.name = str(d.get("name", c.name)).substr(0, 14)
	var b := str(d.get("build", "M"))
	c.build = b if b in ["T", "M", "L"] else "M"
	c.slot = clampi(int(d.get("slot", 0)), 0, 4)
	c.ratings = Ratings.from_dict(d.get("ratings", {}), Ratings.START)
	c.points = maxi(int(d.get("points", 0)), 0)
	c.earned = maxi(int(d.get("earned", 0)), 0)
	c.games = maxi(int(d.get("games", 0)), 0)
	c.wins = clampi(int(d.get("wins", 0)), 0, c.games)
	var t: Dictionary = d.get("totals", {})
	for k in c.totals:
		c.totals[k] = maxi(int(t.get(k, 0)), 0)
	return c


static func load_from(p := PATH) -> Career:
	var c := Career.new()
	if FileAccess.file_exists(p):
		var f := FileAccess.open(p, FileAccess.READ)
		if f != null:
			var d = JSON.parse_string(f.get_as_text())
			if d is Dictionary:
				c = from_dict(d)
	c.path = p
	return c


func save() -> bool:
	var tmp := path + ".tmp"
	var f := FileAccess.open(tmp, FileAccess.WRITE)
	if f == null:
		return false
	f.store_string(JSON.stringify(to_dict(), "\t"))
	f.close()
	if DirAccess.rename_absolute(ProjectSettings.globalize_path(tmp), ProjectSettings.globalize_path(path)) == OK:
		return true
	# some systems will not rename over an existing file: write it in place
	var g := FileAccess.open(path, FileAccess.WRITE)
	if g == null:
		return false
	g.store_string(JSON.stringify(to_dict(), "\t"))
	g.close()
	DirAccess.remove_absolute(ProjectSettings.globalize_path(tmp))
	return true
