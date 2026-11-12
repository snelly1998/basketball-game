class_name Ratings
extends RefCounted
## A player's ratings, 25..99. Every CPU player is 75 everywhere, which is
## exactly how the game played before ratings existed: each rating turns into
## a multiplier that is 1.0 at 75 (see `k`). Your own player starts at 60
## everywhere (60 overall) and is upgraded towards 99 with points earned by
## playing (see Career).
##
## Pure data: it serialises to a Dictionary so it can be saved, or sent to a
## host in an online game.

const MIN := 25
const MAX := 99
const CPU := 75
const START := 60

## key, label, what it does, slope of the multiplier per rating point
const ATTRS := [
	["close", "CLOSE SHOT", "Layups, floaters and hook shots go in more often.", 0.006],
	["mid", "MID-RANGE", "Two-point jumpers and fadeaways: more makes and a wider green window.", 0.006],
	["three", "THREE POINT", "Threes: more makes and a wider green window.", 0.006],
	["ft", "FREE THROW", "Free throws: more makes and a wider green window.", 0.006],
	["dunk", "DUNK", "Dunk from further out, and without needing as much bounce.", 0.0],
	["handle", "BALL HANDLE", "Harder to strip or poke the ball loose, and quicker dribble moves.", 0.003],
	["pass", "PASSING", "Faster passes that are harder to intercept.", 0.004],
	["speed", "SPEED", "Run, sprint and slide faster.", 0.003],
	["vert", "VERTICAL", "Jump higher for shots, blocks and rebounds.", 0.004],
	["stamina", "STAMINA", "Sprint for longer before you tire.", 0.012],
	["defense", "PERIMETER D", "Your hands bother shooters more on contests.", 0.008],
	["steal", "STEAL", "Swipes, pokes and jumped passing lanes win the ball more often.", 0.015],
	["block", "BLOCK", "Longer reach to get a hand on shots.", 0.002],
	["rebound", "REBOUND", "Reach and grab loose balls from further away.", 0.004],
]

const GROUPS := [["SHOOTING", 0, 4], ["FINISHING", 4, 5], ["PLAYMAKING", 5, 7], ["ATHLETICISM", 7, 10], ["DEFENSE", 10, 14]]

var v := {}


static func make(value := CPU) -> Ratings:
	var r := Ratings.new()
	for a in ATTRS:
		r.v[a[0]] = value
	return r


static func keys() -> Array:
	var out := []
	for a in ATTRS:
		out.append(a[0])
	return out


func get_r(key: String) -> int:
	return int(v.get(key, CPU))


## The multiplier for one rating: 1.0 at 75 (CPU level), below 1 under it.
func k(key: String) -> float:
	for a in ATTRS:
		if a[0] == key:
			return 1.0 + (get_r(key) - CPU) * float(a[3])
	return 1.0


## Rating minus 75: positive above CPU level, negative below.
func over(key: String) -> float:
	return float(get_r(key) - CPU)


## The average of all ratings, rounded: 60 at the start, 99 when everything is maxed.
func overall() -> int:
	var s := 0
	for a in ATTRS:
		s += get_r(a[0])
	return int(round(float(s) / ATTRS.size()))


## Upgrade points it takes to raise a rating from `value` to `value + 1`.
static func cost(value: int) -> int:
	if value < 70:
		return 1
	if value < 80:
		return 2
	if value < 90:
		return 3
	return 4


## Points still needed to take every rating to 99.
func points_to_max() -> int:
	var t := 0
	for a in ATTRS:
		for x in range(get_r(a[0]), MAX):
			t += cost(x)
	return t


func to_dict() -> Dictionary:
	return v.duplicate()


static func from_dict(d: Dictionary, fallback := START) -> Ratings:
	var r := Ratings.make(fallback)
	for key in keys():
		if d.has(key):
			r.v[key] = clampi(int(d[key]), MIN, MAX)
	return r
