class_name Locker
## What the person owns: green effects and celebrations, each at a rarity,
## plus unopened crates. Saved to user://locker.cfg.
##
## Crates are earned by playing (see Main): one per green you hit, one for
## finishing a game and one more for winning it. A new locker starts with
## Classic Glow and Shimmy (Common) and 3 crates.
##
## A crate holds one item: an effect or a celebration (50/50, then any of the
## 25), at a rarity rolled with ODDS. A copy of something you already own
## gives a shard instead; 3 shards make a crate.

const PATH := "user://locker.cfg"
const ODDS := [69.0, 22.0, 8.0, 1.0]       # Common, Rare, Legendary, Exotic (%)
const SHARDS_PER_CRATE := 3
const START_CRATES := 3

static var owned := {}          # "fx:3:2" / "cel:7:0" -> true
static var crates := 0
static var shards := 0
static var _loaded := false
static var _rng := RandomNumberGenerator.new()
static var force: Array = []    # demo only: [[kind, idx, tier], ...] for the next crates
static var path := PATH


static func ensure() -> void:
	if _loaded:
		return
	_loaded = true
	_rng.randomize()
	var cf := ConfigFile.new()
	if cf.load(path) == OK:
		crates = int(cf.get_value("locker", "crates", 0))
		shards = int(cf.get_value("locker", "shards", 0))
		for k in cf.get_value("locker", "owned", []):
			owned[String(k)] = true
	else:
		owned = {_key("fx", 0, 0): true, _key("cel", 1, 0): true}
		crates = START_CRATES
		save()


static func save() -> void:
	var cf := ConfigFile.new()
	cf.set_value("locker", "crates", crates)
	cf.set_value("locker", "shards", shards)
	cf.set_value("locker", "owned", owned.keys())
	cf.save(path)


static func _key(kind: String, idx: int, tier: int) -> String:
	return "%s:%d:%d" % [kind, idx, tier]


static func has(kind: String, idx: int, tier: int) -> bool:
	ensure()
	return owned.has(_key(kind, idx, tier))


## Owned items of a kind ("fx" or "cel") as [idx, tier], by index then rarity.
static func list(kind: String) -> Array:
	ensure()
	var out: Array = []
	for k in owned.keys():
		var parts := String(k).split(":")
		if parts[0] == kind:
			out.append([int(parts[1]), int(parts[2])])
	out.sort_custom(func(a, b): return a[0] < b[0] or (a[0] == b[0] and a[1] > b[1]))
	return out


static func add_crates(n: int) -> void:
	ensure()
	crates += n
	save()


static func roll_tier(x: float) -> int:
	var acc := 0.0
	for i in ODDS.size():
		acc += ODDS[i]
		if x < acc:
			return i
	return 0


## Opens a crate: {"kind", "idx", "tier", "dup", "name"}; {} if none left.
static func open_crate() -> Dictionary:
	ensure()
	if crates <= 0:
		return {}
	crates -= 1
	var kind := "fx" if _rng.randf() < 0.5 else "cel"
	var idx := _rng.randi() % Player.FX_COUNT if kind == "fx" else 1 + _rng.randi() % Player.CELEB_COUNT
	var tier := roll_tier(_rng.randf() * 100.0)
	if not force.is_empty():
		var f: Array = force.pop_front()
		kind = f[0]
		idx = f[1]
		tier = f[2]
	var dup := has(kind, idx, tier)
	if dup:
		shards += 1
		if shards >= SHARDS_PER_CRATE:
			shards -= SHARDS_PER_CRATE
			crates += 1
	else:
		owned[_key(kind, idx, tier)] = true
	save()
	return {"kind": kind, "idx": idx, "tier": tier, "dup": dup, "name": item_name(kind, idx)}


static func item_name(kind: String, idx: int) -> String:
	return Player.FX_NAMES[idx] if kind == "fx" else Celebs.name_of(idx)
