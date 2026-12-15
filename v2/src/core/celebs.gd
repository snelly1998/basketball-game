class_name Celebs
## Every post-green celebration as data: a list of beats (poses held for a
## time, with wobbles, hops, flips and spins). Rarity decides how much of the
## routine plays: a Common plays its first part, a Rare adds the second, a
## Legendary the third and an Exotic the whole thing with its finisher.
##
## A beat is a Dictionary:
##   d      seconds
##   c l r tw sw   crouch, lean, roll, twist, stance width (PoseCmd)
##   H      right hand target (fwd, up, right) from the chest; the left hand mirrors it
##   L R    one hand only (overrides H)
##   pole   right elbow direction, mirrored for the left
##   hl     how fast hands follow (half-life, s)
##   osc    [[key, amp, Hz, phase], ...]  wobble on c l r tw sw
##   hosc   [[which, Vector3 amp, Hz, phase], ...]  hand wobble; which 0 left, 1 right,
##          2 both mirrored, 3 both the same way
##   jump   take-off speed (m/s) at `at` seconds into the beat (loads first)
##   flip   backflips while in the air;  tuck: knees up in the air
##   spin   turns on the spot over the beat
##   mv     ["side", Hz] shuffle, ["circle", Hz] run a loop, ["back", speed]
##   blend  seconds to ease in from the beat before

enum Tier { COMMON, RARE, LEGENDARY, EXOTIC }
const TIER_NAMES := ["COMMON", "RARE", "LEGENDARY", "EXOTIC"]
const TIER_COLS := [Color(0.82, 0.86, 0.90), Color(0.35, 0.65, 1.0), Color(1.0, 0.78, 0.22), Color(0.85, 0.40, 1.0)]

static var _all: Array = []


static func count() -> int:
	return all().size()


static func name_of(kind: int) -> String:
	if kind < 1 or kind > count():
		return ""
	return all()[kind - 1]["name"]


## The beats a celebration plays at a rarity.
static func beats(kind: int, tier: int) -> Array:
	var c: Dictionary = all()[clampi(kind, 1, count()) - 1]
	var out: Array = []
	var parts: Array = c["parts"]
	for i in mini(tier + 1, parts.size()):
		out.append_array(parts[i])
	return out


static func length(bs: Array) -> float:
	var t := 0.0
	for b in bs:
		t += float(b["d"])
	return t


## Tier picked from a hash: about 50% common, 30% rare, 15% legendary, 5% exotic.
static func roll_tier(h: int) -> int:
	var x := absi(h) % 100
	if x < 50:
		return Tier.COMMON
	if x < 80:
		return Tier.RARE
	if x < 95:
		return Tier.LEGENDARY
	return Tier.EXOTIC


static func _c(nm: String, parts: Array) -> Dictionary:
	return {"name": nm, "parts": parts}


static func V(x: float, y: float, z: float) -> Vector3:
	return Vector3(x, y, z)


static func all() -> Array:
	if not _all.is_empty():
		return _all
	var UP := V(0.06, 0.58, 0.40)             # arms up in a V
	var A := _all
	# 1
	A.append(_c("SHIMMY", [
		[{"d": 1.5, "c": 0.2, "l": -0.1, "sw": 0.06, "H": V(0.30, -0.04, 0.22), "hl": 0.05,
			"osc": [["tw", 0.34, 5.5, 0.0], ["r", 0.05, 5.5, 0.0], ["c", 0.07, 2.75, 0.0]]}],
		[{"d": 1.2, "c": 0.45, "l": 0.12, "sw": 0.12, "H": V(0.35, 0.0, 0.42), "osc": [["tw", 0.40, 6.0, 0.0], ["c", 0.06, 3.0, 0.0]]}],
		[{"d": 1.2, "c": 0.2, "spin": 1.0, "H": V(0.10, 0.30, 0.30), "osc": [["tw", 0.2, 5.5, 0.0]]}],
		[{"d": 1.3, "jump": 4.2, "at": 0.25, "H": UP}],
	]))
	# 2
	A.append(_c("FLEX", [
		[{"d": 1.5, "c": 0.24, "l": -0.16, "sw": 0.13, "H": V(0.02, 0.30, 0.46), "pole": V(-0.1, -0.25, 1.0),
			"osc": [["r", 0.07, 0.9, 0.0]], "hosc": [[2, V(0, 0.04, 0), 2.0, 0.0]]}],
		[{"d": 1.2, "c": 0.2, "tw": 0.6, "R": V(0.02, 0.30, 0.46), "L": V(-0.05, -0.28, -0.30), "pole": V(-0.1, -0.25, 1.0), "osc": [["c", 0.05, 2.0, 0.0]]}],
		[{"d": 1.2, "c": 0.2, "tw": -0.6, "L": V(0.02, 0.30, -0.46), "R": V(-0.05, -0.28, 0.30), "pole": V(-0.1, -0.25, 1.0), "osc": [["c", 0.05, 2.0, 0.0]]}],
		[{"d": 1.5, "c": 0.55, "l": 0.28, "sw": 0.18, "H": V(0.30, -0.05, 0.58), "osc": [["r", 0.05, 6.0, 0.0]]}],
	]))
	# 3
	A.append(_c("NIGHT NIGHT", [
		[{"d": 1.6, "c": 0.1, "l": 0.04, "r": 0.2, "L": V(0.10, 0.28, 0.13), "R": V(0.10, 0.28, 0.21), "pole": V(0.2, -0.6, 0.8), "osc": [["tw", 0.08, 0.6, 0.0]]}],
		[{"d": 1.2, "c": 0.1, "r": -0.2, "L": V(0.10, 0.28, -0.21), "R": V(0.10, 0.28, -0.13), "pole": V(0.2, -0.6, 0.8)}],
		[{"d": 1.3, "c": 0.4, "l": 0.28, "r": 0.25, "L": V(0.10, 0.28, 0.13), "R": V(0.10, 0.28, 0.21), "pole": V(0.2, -0.6, 0.8), "osc": [["r", 0.04, 0.5, 0.0]]}],
		[{"d": 1.5, "l": -0.25, "H": V(0.0, 0.62, 0.28), "osc": [["tw", 0.12, 0.5, 0.0]]}],
	]))
	# 4
	A.append(_c("DANCE", [
		[{"d": 1.6, "mv": ["side", 1.1], "H": V(0.10, 0.52, 0.20), "hl": 0.09, "hosc": [[3, V(0, 0, 0.2), 1.1, 0.0]],
			"osc": [["c", 0.10, 2.2, 0.0], ["r", 0.12, 1.1, 0.0], ["tw", 0.12, 2.2, 0.0]], "c": 0.18}],
		[{"d": 1.3, "c": 0.2, "H": V(0.25, 0.12, 0.25), "hosc": [[2, V(0, 0.2, 0), 2.2, 0.0]], "osc": [["c", 0.1, 2.2, 0.0]]}],
		[{"d": 1.2, "c": 0.15, "spin": 1.0, "H": V(0.10, 0.45, 0.35)}],
		[{"d": 1.3, "jump": 4.4, "at": 0.25, "H": UP}],
	]))
	# 5
	var nose := V(0.17, 0.25, 0.03)
	A.append(_c("SCUBA DIVE", [
		[{"d": 1.3, "c": 0.08, "l": 0.06, "R": nose, "L": V(0.06, 0.56, -0.22), "pole": V(0.2, -0.5, 1.0), "hosc": [[0, V(0.06, 0, 0.12), 3.2, 0.0]]},
			{"d": 1.4, "c": 0.85, "l": 0.16, "sw": 0.10, "R": nose, "L": V(0.06, 0.46, -0.22), "pole": V(0.2, -0.5, 1.0),
			"hosc": [[0, V(0.06, 0, 0.12), 3.2, 0.0]], "osc": [["r", 0.16, 3.2, 0.0], ["tw", 0.18, 1.6, 0.0]], "blend": 0.9}],
		[{"d": 1.6, "c": 0.55, "l": 0.55, "H": V(0.45, 0.12, 0.12), "hosc": [[2, V(0, 0, 0.3), 1.0, 0.0], [2, V(-0.2, 0, 0), 1.0, PI * 0.5]]}],
		[{"d": 1.3, "c": 0.7, "l": 0.2, "R": nose, "L": V(0.30, 0.0, -0.30), "pole": V(0.2, -0.5, 1.0), "osc": [["r", 0.2, 2.0, 0.0]], "hosc": [[0, V(0.0, 0.15, 0), 2.0, 0.0]]}],
		[{"d": 1.3, "jump": 3.8, "at": 0.2, "H": UP}],
	]))
	# 6
	A.append(_c("POINT TO THE SKY", [
		[{"d": 1.4, "l": -0.3, "c": 0.06, "R": V(0.10, 0.66, 0.16), "L": V(0.20, 0.02, 0.04), "osc": [["tw", 0.1, 0.4, 0.0]]}],
		[{"d": 1.2, "l": -0.32, "H": V(0.10, 0.66, 0.16)}],
		[{"d": 1.7, "l": -0.30, "spin": 1.0, "H": V(0.10, 0.66, 0.16)}],
		[{"d": 1.3, "jump": 4.6, "at": 0.25, "R": V(0.10, 0.66, 0.16), "L": V(0.0, -0.40, -0.28)}],
	]))
	# 7
	var hop := {"d": 1.1, "jump": 3.0, "at": 0.28, "H": UP}
	A.append(_c("BACKFLIP", [
		[hop],
		[{"d": 1.7, "jump": 5.7, "at": 0.34, "flip": 1.0, "tuck": 1.0, "H": V(0.40, -0.38, 0.18)}],
		[{"d": 1.0, "c": 0.15, "H": UP}],
		[{"d": 2.2, "jump": 7.4, "at": 0.34, "flip": 2.0, "tuck": 1.0, "H": V(0.40, -0.38, 0.18)}, {"d": 0.9, "c": 0.2, "H": UP}],
	]))
	# 8
	var gog := {"d": 1.4, "c": 0.14, "l": 0.14, "H": V(0.19, 0.27, 0.07), "pole": V(0.0, -0.2, 1.0), "osc": [["l", 0.05, 1.5, 0.0], ["tw", 0.3, 0.45, 0.0]]}
	A.append(_c("GOGGLES", [
		[gog],
		[{"d": 1.3, "c": 0.14, "l": 0.1, "H": V(0.19, 0.27, 0.07), "pole": V(0.0, -0.2, 1.0), "osc": [["tw", 0.55, 0.8, 0.0]]}],
		[{"d": 1.2, "c": 0.5, "l": 0.32, "H": V(0.19, 0.27, 0.07), "pole": V(0.0, -0.2, 1.0)}],
		[{"d": 1.4, "jump": 4.0, "at": 0.25, "H": V(0.19, 0.27, 0.07), "pole": V(0.0, -0.2, 1.0)}],
	]))
	# 9
	var calm := V(0.40, -0.25, 0.34)
	A.append(_c("CALM DOWN", [
		[{"d": 1.6, "c": 0.2, "l": 0.1, "H": calm, "hl": 0.08, "osc": [["c", 0.08, 1.2, 0.0]], "hosc": [[2, V(0, 0.13, 0), 1.2, 0.0]]}],
		[{"d": 1.3, "c": 0.2, "tw": 0.5, "H": calm, "hosc": [[2, V(0, 0.13, 0), 1.2, 0.0]]}],
		[{"d": 1.3, "c": 0.2, "tw": -0.5, "H": calm, "hosc": [[2, V(0, 0.13, 0), 1.2, 0.0]]}],
		[{"d": 1.5, "c": 0.9, "l": 0.22, "H": V(0.42, -0.36, 0.42)}],
	]))
	# 10
	var rp := func(l: Vector3, r: Vector3, tw: float) -> Dictionary:
		return {"d": 0.32, "blend": 0.08, "hl": 0.025, "L": l, "R": r, "tw": tw, "c": 0.12, "pole": V(-0.3, -0.6, 0.7)}
	var robot1 := [rp.call(V(0.36, 0.0, -0.30), V(0.0, -0.40, 0.30), 0.35), rp.call(V(0.0, 0.32, -0.36), V(0.36, 0.0, 0.30), -0.35),
		rp.call(V(0.36, 0.0, -0.20), V(0.36, 0.0, 0.20), 0.0), rp.call(V(0.0, -0.40, -0.30), V(0.0, 0.32, 0.36), 0.35)]
	var robot3: Array = []
	for i in 4:
		var b: Dictionary = robot1[i].duplicate()
		b["spin"] = 0.25
		robot3.append(b)
	A.append(_c("ROBOT", [
		robot1,
		[rp.call(V(0.36, 0.20, -0.10), V(0.36, 0.20, 0.10), 0.0), rp.call(V(0.0, -0.40, -0.30), V(0.40, 0.25, 0.30), 0.5),
			rp.call(V(0.40, 0.25, -0.30), V(0.0, -0.40, 0.30), -0.5), rp.call(V(0.36, 0.0, -0.20), V(0.36, 0.0, 0.20), 0.0)],
		robot3,
		[{"d": 1.4, "c": 0.7, "l": 0.6, "blend": 0.6, "H": V(0.1, -0.55, 0.20), "hl": 0.2}],
	]))
	# 11
	var palms := V(0.25, -0.12, 0.46)
	A.append(_c("SHRUG", [
		[{"d": 1.4, "l": -0.06, "H": palms, "hosc": [[2, V(0, 0.07, 0), 1.6, 0.0]], "osc": [["r", 0.08, 0.8, 0.0]]}],
		[{"d": 1.2, "tw": 0.55, "H": palms, "osc": [["l", 0.05, 1.6, 0.0]]}],
		[{"d": 1.4, "mv": ["back", 1.2], "H": palms, "osc": [["tw", 0.3, 0.7, 0.0]]}],
		[{"d": 1.3, "jump": 3.6, "at": 0.25, "H": palms, "spin": 0.5}, {"d": 0.6, "H": palms}],
	]))
	# 12
	A.append(_c("CHEF'S KISS", [
		[{"d": 0.7, "R": V(0.18, 0.24, 0.02), "L": V(0.0, -0.45, -0.24)}, {"d": 0.8, "R": V(0.55, 0.30, 0.30), "L": V(0.0, -0.45, -0.24), "blend": 0.12, "l": -0.1}],
		[{"d": 0.7, "L": V(0.18, 0.24, -0.02), "R": V(0.0, -0.45, 0.24)}, {"d": 0.8, "L": V(0.55, 0.30, -0.30), "R": V(0.0, -0.45, 0.24), "blend": 0.12, "l": -0.1}],
		[{"d": 0.6, "H": V(0.18, 0.24, 0.03)}, {"d": 1.0, "H": V(0.30, 0.55, 0.55), "blend": 0.15, "l": -0.2}],
		[{"d": 1.6, "spin": 1.0, "H": V(0.30, 0.55, 0.55), "l": -0.15}],
	]))
	# 13
	A.append(_c("MIC DROP", [
		[{"d": 0.9, "R": V(0.30, 0.25, 0.30), "L": V(0.0, -0.45, -0.24), "l": -0.08}, {"d": 0.8, "R": V(0.30, -0.10, 0.30), "L": V(0.0, -0.45, -0.24), "blend": 0.06}],
		[{"d": 1.2, "H": V(0.30, -0.15, 0.50), "tw": 0.5, "l": -0.12}],
		[{"d": 1.4, "mv": ["back", 1.3], "H": V(0.0, -0.45, 0.24), "osc": [["tw", 0.25, 0.8, 0.0]]}],
		[{"d": 1.4, "c": 0.3, "spin": -1.0, "H": V(0.25, 0.10, 0.50)}],
	]))
	# 14
	A.append(_c("TAKE A BOW", [
		[{"d": 1.5, "l": 0.85, "c": 0.12, "R": V(0.30, -0.05, -0.05), "L": V(-0.25, -0.20, -0.30), "blend": 0.45}],
		[{"d": 1.1, "l": -0.15, "H": V(0.20, 0.30, 0.50)}],
		[{"d": 1.5, "l": 0.85, "c": 0.12, "tw": 0.6, "R": V(0.30, -0.05, -0.05), "L": V(-0.25, -0.20, -0.30), "blend": 0.45}],
		[{"d": 1.6, "spin": 1.0, "H": V(0.10, 0.45, 0.55), "l": -0.1}],
	]))
	# 15
	A.append(_c("AIR GUITAR", [
		[{"d": 1.6, "c": 0.2, "l": -0.12, "sw": 0.12, "L": V(0.30, 0.12, -0.38), "R": V(0.22, -0.18, 0.08), "hosc": [[1, V(0, 0.12, 0), 5.0, 0.0]], "osc": [["c", 0.05, 2.5, 0.0]]}],
		[{"d": 1.3, "c": 0.45, "l": -0.30, "sw": 0.18, "L": V(0.30, 0.25, -0.38), "R": V(0.22, -0.10, 0.08), "hosc": [[1, V(0, 0.14, 0), 7.0, 0.0]]}],
		[{"d": 1.3, "c": 0.2, "spin": 1.0, "L": V(0.30, 0.12, -0.38), "R": V(0.22, -0.18, 0.08), "hosc": [[1, V(0, 0.12, 0), 5.0, 0.0]]}],
		[{"d": 1.4, "jump": 4.4, "at": 0.25, "tuck": 0.6, "L": V(0.30, 0.25, -0.38), "R": V(0.10, 0.55, 0.30)}],
	]))
	# 16
	A.append(_c("LASSO", [
		[{"d": 1.6, "R": V(0.05, 0.55, 0.12), "L": V(0.0, -0.45, -0.24), "hosc": [[1, V(0.18, 0, 0), 1.8, 0.0], [1, V(0, 0, 0.18), 1.8, PI * 0.5]], "osc": [["c", 0.05, 1.8, 0.0]]}],
		[{"d": 1.3, "c": 0.15, "R": V(0.50, 0.05, 0.10), "L": V(0.50, 0.0, -0.05), "hosc": [[3, V(-0.12, 0, 0), 2.0, 0.0]], "l": -0.15}],
		[{"d": 1.4, "mv": ["circle", 0.6], "R": V(0.05, 0.55, 0.12), "L": V(0.0, -0.45, -0.24), "hosc": [[1, V(0.18, 0, 0), 2.2, 0.0], [1, V(0, 0, 0.18), 2.2, PI * 0.5]]}],
		[{"d": 1.3, "jump": 4.0, "at": 0.25, "R": V(0.05, 0.55, 0.12), "L": V(0.0, -0.45, -0.24), "hosc": [[1, V(0.18, 0, 0), 2.6, 0.0], [1, V(0, 0, 0.18), 2.6, PI * 0.5]]}],
	]))
	# 17
	var heart := V(0.38, 0.08, 0.04)
	A.append(_c("HEART HANDS", [
		[{"d": 1.6, "H": heart, "pole": V(0.0, -0.5, 1.0), "l": -0.05, "osc": [["tw", 0.12, 0.6, 0.0]]}],
		[{"d": 1.3, "H": V(0.40, 0.30, 0.04), "pole": V(0.0, -0.5, 1.0), "l": -0.12, "tw": 0.4}],
		[{"d": 1.3, "H": V(0.40, 0.30, 0.04), "pole": V(0.0, -0.5, 1.0), "l": -0.12, "tw": -0.4}],
		[{"d": 1.5, "H": V(0.10, 0.60, 0.04), "l": -0.2, "spin": 1.0}],
	]))
	# 18
	A.append(_c("SALUTE", [
		[{"d": 1.5, "R": V(0.14, 0.26, 0.12), "L": V(0.0, -0.45, -0.20), "pole": V(0.3, 0.0, 1.0), "l": -0.06}],
		[{"d": 1.2, "R": V(0.14, 0.26, 0.12), "L": V(0.0, -0.45, -0.20), "pole": V(0.3, 0.0, 1.0), "tw": 0.6}],
		[{"d": 1.2, "R": V(0.14, 0.26, 0.12), "L": V(0.0, -0.45, -0.20), "pole": V(0.3, 0.0, 1.0), "tw": -0.6}],
		[{"d": 1.3, "jump": 4.0, "at": 0.25, "R": V(0.14, 0.26, 0.12), "L": V(0.0, -0.45, -0.20), "pole": V(0.3, 0.0, 1.0)}, {"d": 0.6, "R": UP, "L": V(0.06, 0.58, -0.40)}],
	]))
	# 19
	var jab := func(right: bool, tw: float) -> Dictionary:
		var out := V(0.62, 0.12, 0.10)
		var guard := V(0.25, 0.10, 0.12)
		return {"d": 0.24, "blend": 0.06, "hl": 0.03, "c": 0.25, "sw": 0.1, "tw": tw,
			"R": out if right else guard, "L": V(guard.x, guard.y, -guard.z) if right else V(out.x, out.y, -out.z)}
	A.append(_c("SHADOW BOXING", [
		[jab.call(false, 0.2), jab.call(true, -0.3), jab.call(false, 0.2), jab.call(true, -0.3), {"d": 0.5, "c": 0.25, "H": V(0.25, 0.10, 0.12), "osc": [["c", 0.05, 3.0, 0.0]]}],
		[jab.call(true, -0.3), jab.call(true, -0.3), jab.call(false, 0.3), {"d": 0.4, "c": 0.4, "H": V(0.25, 0.10, 0.12)}],
		[{"d": 1.0, "c": 0.3, "H": V(0.25, 0.10, 0.12), "osc": [["r", 0.25, 1.6, 0.0], ["c", 0.15, 3.2, 0.0]]}],
		[{"d": 1.4, "c": 0.1, "R": V(0.10, 0.62, 0.20), "L": V(0.0, -0.45, -0.24), "jump": 4.2, "at": 0.25}],
	]))
	# 20
	var spr := func(tw: float) -> Dictionary:
		return {"d": 0.18, "blend": 0.05, "tw": tw, "c": 0.15, "L": V(0.02, 0.28, -0.12), "R": V(0.50, 0.15, 0.25), "pole": V(-0.2, 0.3, 1.0)}
	var sweep: Array = []
	for i in 6:
		sweep.append(spr.call(-0.6 + 0.24 * i))
	var back_sweep: Array = []
	for i in 6:
		back_sweep.append(spr.call(0.6 - 0.24 * i))
	A.append(_c("SPRINKLER", [
		sweep + [{"d": 0.5, "tw": 0.6, "c": 0.15, "L": V(0.02, 0.28, -0.12), "R": V(0.50, 0.15, 0.25)}],
		back_sweep,
		sweep + back_sweep,
		[{"d": 1.4, "spin": 1.0, "c": 0.15, "L": V(0.02, 0.28, -0.12), "R": V(0.50, 0.15, 0.25)}],
	]))
	# 21
	var wings := V(0.0, 0.10, 0.62)
	A.append(_c("AIRPLANE", [
		[{"d": 1.6, "H": wings, "hl": 0.08, "osc": [["r", 0.30, 0.7, 0.0]], "l": 0.15}],
		[{"d": 1.8, "mv": ["circle", 0.45], "H": wings, "r": -0.35, "l": 0.2}],
		[{"d": 1.6, "mv": ["circle", -0.45], "H": wings, "r": 0.35, "l": 0.2}],
		[{"d": 1.4, "jump": 4.2, "at": 0.25, "H": wings, "spin": 1.0}],
	]))
	# 22
	A.append(_c("ROCK THE BABY", [
		[{"d": 1.6, "R": V(0.30, -0.10, 0.10), "L": V(0.22, -0.02, -0.12), "pole": V(0.0, -1.0, 0.5), "hosc": [[3, V(0, 0, 0.12), 1.0, 0.0]], "osc": [["tw", 0.25, 1.0, 0.0]]}],
		[{"d": 1.3, "c": 0.2, "R": V(0.30, -0.10, 0.10), "L": V(0.22, -0.02, -0.12), "pole": V(0.0, -1.0, 0.5), "hosc": [[3, V(0, 0, 0.16), 1.3, 0.0]], "osc": [["r", 0.12, 1.3, 0.0]]}],
		[{"d": 1.6, "mv": ["side", 0.8], "R": V(0.30, -0.10, 0.10), "L": V(0.22, -0.02, -0.12), "pole": V(0.0, -1.0, 0.5), "hosc": [[3, V(0, 0, 0.12), 1.0, 0.0]]}],
		[{"d": 1.4, "H": V(0.20, 0.62, 0.15), "l": -0.2, "spin": 1.0}],
	]))
	# 23
	var brush_r := {"d": 0.4, "blend": 0.1, "R": V(0.02, 0.18, -0.20), "L": V(0.0, -0.45, -0.24), "tw": -0.2}
	var brush_r2 := {"d": 0.35, "blend": 0.1, "R": V(0.30, 0.05, 0.10), "L": V(0.0, -0.45, -0.24), "tw": -0.1}
	var brush_l := {"d": 0.4, "blend": 0.1, "L": V(0.02, 0.18, 0.20), "R": V(0.0, -0.45, 0.24), "tw": 0.2}
	var brush_l2 := {"d": 0.35, "blend": 0.1, "L": V(0.30, 0.05, -0.10), "R": V(0.0, -0.45, 0.24), "tw": 0.1}
	A.append(_c("BRUSH IT OFF", [
		[brush_r, brush_r2, brush_r, brush_r2],
		[brush_l, brush_l2, brush_l, brush_l2],
		[{"d": 1.4, "mv": ["back", 1.2], "H": V(0.0, -0.40, 0.30), "osc": [["tw", 0.2, 0.8, 0.0], ["r", 0.08, 1.6, 0.0]]}],
		[{"d": 1.4, "c": 0.4, "spin": -1.0, "H": V(0.10, 0.10, 0.45)}],
	]))
	# 24
	A.append(_c("RAISE THE ROOF", [
		[{"d": 1.6, "H": V(0.10, 0.50, 0.24), "hosc": [[2, V(0, 0.12, 0), 2.4, 0.0]], "osc": [["c", 0.08, 2.4, 0.0]], "c": 0.12}],
		[{"d": 1.4, "mv": ["side", 1.0], "H": V(0.10, 0.50, 0.24), "hosc": [[2, V(0, 0.12, 0), 2.4, 0.0]], "c": 0.15}],
		[{"d": 1.3, "spin": 1.0, "H": V(0.10, 0.50, 0.24), "hosc": [[2, V(0, 0.12, 0), 2.4, 0.0]], "c": 0.15}],
		[{"d": 1.4, "jump": 4.6, "at": 0.25, "H": V(0.10, 0.60, 0.24)}],
	]))
	# 25
	A.append(_c("PIROUETTE", [
		[{"d": 1.3, "spin": 1.0, "H": V(0.30, 0.10, 0.02), "pole": V(0.0, -0.3, 1.0)}],
		[{"d": 1.2, "spin": 2.0, "H": V(0.05, 0.60, 0.10)}],
		[{"d": 1.3, "spin": -2.0, "H": V(0.0, 0.10, 0.60), "r": 0.1}],
		[{"d": 1.6, "jump": 5.2, "at": 0.3, "spin": 2.0, "H": V(0.05, 0.60, 0.10)}],
	]))
	return A
