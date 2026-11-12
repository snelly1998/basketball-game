extends RefCounted
## Created dribble moves and jumpshots: the templates they start from, saving
## them (user://custom_anims.json), which ones are equipped, and turning them
## into what the game plays (a dribble move layer like MoveLayer.DRIBBLE_KEYS,
## and the jumper's ball path, arm, legs and timing).
##
## Only realistic ones can be saved or equipped: see realism.gd.

const Realism = preload("res://scripts/creator/realism.gd")
const MoveLayer = preload("res://scripts/rig/move_layer.gd")

const PATH := "user://custom_anims.json"
const BASES := ["CROSSOVER", "BETWEEN THE LEGS", "BEHIND THE BACK", "HESITATION"]
const JUMPSHOT := "JUMPSHOT"

## The jump shot types a created jumpshot is used for.
const JUMP_SHOTS := ["JUMPER", "RHYTHM SHOT", "STEPBACK", "FADEAWAY", "HOP SHOT", "SPIN JUMPER",
	"POST FADE", "POST HOP"]


## A new move, starting from the game's own keys for that base move.
static func new_move(base: String) -> Dictionary:
	var d: Dictionary = MoveLayer.DRIBBLE_KEYS[base]
	var keys := []
	var us := {}
	for k in d["pelvis"]:
		us[float(k[0])] = true
	for k in d["pitch"]:
		us[float(k[0])] = true
	var ul := us.keys()
	ul.sort()
	for u in ul:
		var pv: Vector3 = _key(d["pelvis"], u)
		keys.append({"u": u, "shift": snappedf(pv.x, 0.005), "sink": snappedf(-pv.y, 0.005), "fwd": snappedf(pv.z, 0.005),
			"lean": snappedf(rad_to_deg(_key(d["pitch"], u)), 1.0), "tilt": snappedf(rad_to_deg(_key(d["roll"], u)), 1.0)})
	var mv := {"type": "move", "name": "My " + base.to_lower(), "base": base, "duration": 0.85, "keys": keys,
		"step": {"on": false, "u0": 0.1, "u1": 0.45, "side": -0.32, "fwd": 0.14}}
	if d.has("step"):
		var st: Dictionary = d["step"]
		var to: Vector3 = st["to"]
		mv["step"] = {"on": true, "u0": st["u0"], "u1": st["u1"], "side": to.x, "fwd": to.z}
	return mv


static func _key(keys: Array, u: float):
	for k in keys:
		if is_equal_approx(float(k[0]), u):
			return k[1]
	return _lin(keys, u)


static func _lin(keys: Array, u: float):
	for i in range(keys.size() - 1):
		if u <= keys[i + 1][0]:
			var t := (u - float(keys[i][0])) / maxf(float(keys[i + 1][0]) - float(keys[i][0]), 0.001)
			return lerp(keys[i][1], keys[i + 1][1], t)
	return keys[-1][1]


## A new jumpshot, close to the stock jumper.
static func new_shot() -> Dictionary:
	return {"type": "jumpshot", "name": "My jumper",
		"frames": {
			"dip": {"elev": 8.0, "flare": 8.0, "elbow": 105.0},
			"set": {"elev": 100.0, "flare": 8.0, "elbow": 85.0},
			"release": {"elev": 135.0, "flare": 6.0, "elbow": 35.0},
			"follow": {"elev": 145.0, "flare": 5.0, "elbow": 8.0}},
		"gather": 0.26, "jump": 3.0, "release_at": 1.15, "knee_dip": 50.0, "base_width": 0.34, "kick": 0.0}


# ---------------------------------------------------------------- saving

static func load_all(path := PATH) -> Dictionary:
	var data := {"moves": [], "jumpshots": [], "equipped": {}}
	if not FileAccess.file_exists(path):
		return data
	var f := FileAccess.open(path, FileAccess.READ)
	if f == null:
		return data
	var j = JSON.parse_string(f.get_as_text())
	if typeof(j) != TYPE_DICTIONARY:
		return data
	for k in data:
		if j.has(k) and typeof(j[k]) == typeof(data[k]):
			data[k] = j[k]
	# anything edited by hand into something unrealistic is dropped
	data["moves"] = data["moves"].filter(func(m): return _well_formed_move(m) and Realism.check_move(m).is_empty())
	data["jumpshots"] = data["jumpshots"].filter(func(s): return _well_formed_shot(s) and Realism.check_shot(s).is_empty())
	return data


static func save_all(data: Dictionary, path := PATH) -> bool:
	var f := FileAccess.open(path, FileAccess.WRITE)
	if f == null:
		return false
	f.store_string(JSON.stringify(data, "\t"))
	return true


static func _well_formed_move(m) -> bool:
	if typeof(m) != TYPE_DICTIONARY or not m.has("keys") or not m.has("base") or not (m["base"] in BASES):
		return false
	for k in m["keys"]:
		for f in ["u", "shift", "sink", "fwd", "lean", "tilt"]:
			if typeof(k) != TYPE_DICTIONARY or not k.has(f):
				return false
	return m.has("step") and m.has("duration") and m.has("name")


static func _well_formed_shot(s) -> bool:
	if typeof(s) != TYPE_DICTIONARY or not s.has("frames") or not s.has("name"):
		return false
	for f in Realism.SHOT_FRAMES:
		if not s["frames"].has(f):
			return false
		for a in ["elev", "flare", "elbow"]:
			if not s["frames"][f].has(a):
				return false
	for a in ["gather", "jump", "release_at", "knee_dip", "base_width", "kick"]:
		if not s.has(a):
			return false
	return true


static func find(list: Array, name: String) -> Dictionary:
	for m in list:
		if m["name"] == name:
			return m
	return {}


# ---------------------------------------------------------------- in the game

## The game's dribble move layer for a created move (MoveLayer.DRIBBLE_KEYS'
## format), with its duration.
static func compile_move(mv: Dictionary) -> Dictionary:
	var pelvis := []
	var pitch := []
	var roll := []
	for k in mv["keys"]:
		pelvis.append([float(k["u"]), Vector3(k["shift"], -float(k["sink"]), k["fwd"])])
		pitch.append([float(k["u"]), deg_to_rad(float(k["lean"]))])
		roll.append([float(k["u"]), deg_to_rad(float(k["tilt"]))])
	var out := {"pelvis": pelvis, "pitch": pitch, "roll": roll, "dur": float(mv["duration"]), "name": mv["name"]}
	var st: Dictionary = mv["step"]
	if st.get("on", false):
		out["step"] = {"foot": -1.0, "u0": float(st["u0"]), "u1": float(st["u1"]),
			"to": Vector3(float(st["side"]), 0.0, float(st["fwd"]))}
	return out


## The game's jumper from a created jumpshot: the ball at each frame (the
## arm's own reach), the elbow's bend direction, the timing and the legs.
static func compile_shot(js: Dictionary) -> Dictionary:
	var tm := Realism.shot_times(js)
	var out := {"name": js["name"], "gather": float(js["gather"]), "jump": float(js["jump"]),
		"release_at": float(js["release_at"]), "kick": deg_to_rad(float(js["kick"])),
		"base_width": float(js["base_width"])}
	# the ball against the standing body: the game lifts the body itself
	for f in ["dip", "set", "release"]:
		var p := Realism.shot_pose(js, float(tm[f]) - 0.0001)
		var b: Vector3 = p["ball"]
		out["ball_" + f] = Vector3(b.x, b.y - float(p["jump"]), b.z)
		var sh: Vector3 = p["sh"][1]
		var e: Vector3 = p["elbows"][1]
		var h: Vector3 = p["hands"][1]
		out["pole_" + f] = (e - (sh + h) * 0.5).normalized()
	var pf := Realism.shot_pose(js, tm["follow"])
	out["follow"] = pf["hands"][1] - pf["sh"][1]
	# how much deeper (or shallower) than the stock dip the hips go
	out["dip_dy"] = Realism.pelvis_height(50.0) - Realism.pelvis_height(float(js["knee_dip"]))
	out.merge(Realism.shot_effects(js))
	return out


## What each player on the user's team plays: base move -> layer, plus the
## jumper ("" when nothing is equipped).
static func equipped(data: Dictionary) -> Dictionary:
	var out := {"moves": {}, "shot": {}}
	var eq: Dictionary = data.get("equipped", {})
	for base in BASES:
		var m := find(data["moves"], eq.get(base, ""))
		if not m.is_empty() and m["base"] == base:
			out["moves"][base] = compile_move(m)
	var s := find(data["jumpshots"], eq.get(JUMPSHOT, ""))
	if not s.is_empty():
		out["shot"] = compile_shot(s)
	return out
