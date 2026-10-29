extends RefCounted
## The motion library the players move with in game: looping stretches of
## real motion capture (CMU), each turned into the player's own frame (+Z the
## way they travel, +X to their right, feet on y = 0). For every frame it
## knows which feet are on the floor and where in the running cycle it is
## (gait phase 0 = left foot lands, 0.5 = right foot lands), so clips at
## different speeds can be blended in step with each other.
##
## Loaded once and shared by every player: MotionLib.get_lib().

const Bvh = preload("res://scripts/mocap/bvh.gd")
const Clip = preload("res://scripts/mocap/clip.gd")

const JOINTS := ["pelvis", "chest", "neck", "head", "shoulder_l", "elbow_l", "hand_l", "shoulder_r",
	"elbow_r", "hand_r", "hip_l", "knee_l", "ankle_l", "toe_l", "hip_r", "knee_r", "ankle_r", "toe_r"]
const LEG := 0.9            # clip hip-to-ankle length: a little under the stick figure's 0.94, so a planted leg has room
const FPS := 60.0           # library frames are resampled to this rate
const FADE := 0.12          # seconds crossfaded where a loop wraps
const STAND_TRAVEL := 3.0   # loop cost per metre the root wanders in a standing loop

## name, candidate clips (the cleanest loop wins; "clip@start-end" narrows
## the search window for that clip), set ("ball", "free" or "def"), search
## window start, end (s, -1 = clip end), shortest loop (s), and options:
## "face" keeps the frame on the way the hips face (defensive slides move
## sideways) instead of the way they travel. Names ending in "stand" are
## played by time, the feet placed by the game.
const SPECS := [
	# with the ball: SkillMimic basketball capture where it has the move (on
	# the spot, jog, run); its clips have no walking dribble, so that stays CMU
	["ball_stand", "sm:back", "ball", 0.2, -1.0, 2.5, {}],
	["ball_walk", "06_04|06_05|06_03|06_02", "ball", 0.3, -1.0, 0.9, {}],
	["ball_jog", "sm:run_pick2run_3|sm:lrun", "ball", 0.1, -1.0, 0.65, {}],
	["ball_run", "sm:run_run_3", "ball", 0.1, -1.0, 0.55, {}],
	["free_walk", "08_01", "free", 0.1, -1.0, 0.8, {}],
	["free_jog", "35_17|35_22|16_35", "free", 0.1, -1.0, 0.6, {}],
	["free_run", "09_01|09_02|09_03", "free", 0.05, -1.0, 0.55, {}],
	["free_sprint", "102_05", "free", 0.05, -1.0, 0.45, {}],
	# defence (CMU 102_22-28 are a basketball player's defensive moves)
	["def_stand", "102_24@1.85-2.75|102_25@2.0-2.6", "def", 0.0, -1.0, 0.3, {"face": true}],
	["def_slide", "102_28@2.7-3.8|102_28@1.4-2.3|102_27@0.3-1.35", "def", 0.0, -1.0, 0.35, {"face": true}],
]

## One-shot moves from real basketball motion capture with the ball
## (SkillMimic BallPlay-M, "sm:" clips in assets/mocap/skillmimic): clip, then
## clip times (s) for the start, take-off, landing and back on balance, and
## whether the game supplies the travel (a layup's last steps and glide: the
## clip's own travel is taken out, so the body stays over the player).
const ONESHOTS := {
	"jumper": ["sm:shot_style1", 0.13, 0.633, 1.15, 1.65, false],
	"layup": ["sm:layup", 1.45, 2.017, 2.417, 2.65, true],
}

## Moves turned into 3D from video (tools/pose, see assets/mocap/video/README.md),
## kept only where there's no motion capture yet: the two-foot dunk.
const VIDEO_MOVES := ["dunk"]

static var _lib = null

var entries := {}            # name -> entry Dictionary (and name + "_m" for the mirror image)
var sets := {"ball": [], "free": [], "def": []}   # entries per set, sorted by speed (both hands for "ball")
var ok := false


const BAKED := "res://assets/mocap/motion_lib.bin"
const VERSION := 11


## The shared library: read from the baked file when it matches these specs,
## otherwise built from the BVH clips (a few seconds). Bake with
## godot --headless --path . -s tests/bake_motion_lib.gd
static func get_lib():
	if _lib == null:
		_lib = load("res://scripts/mocap/motion_lib.gd").new()
		if not _lib._load_baked():
			_lib._build()
	return _lib


static func _key() -> String:
	return "%d %s %s %s %s %s" % [VERSION, str(SPECS), str(ONESHOTS), LEG, FPS, FADE]


func save_baked(path: String = BAKED) -> bool:
	var f := FileAccess.open(path, FileAccess.WRITE)
	if f == null:
		return false
	var names := {}
	for k in sets:
		names[k] = []
		for e in sets[k]:
			names[k].append(e["name"])
	f.store_var({"key": _key(), "entries": entries, "sets": names})
	return true


func _load_baked() -> bool:
	if not FileAccess.file_exists(BAKED):
		return false
	var f := FileAccess.open(BAKED, FileAccess.READ)
	if f == null:
		return false
	var d = f.get_var()
	if typeof(d) != TYPE_DICTIONARY or d.get("key", "") != _key():
		return false
	entries = d["entries"]
	for k in d["sets"]:
		sets[k] = []
		for n in d["sets"][k]:
			sets[k].append(entries[n])
	ok = not sets["ball"].is_empty() and not sets["free"].is_empty()
	return ok


func _build() -> void:
	for sp in SPECS:
		var e := {}
		for cand_spec in sp[1].split("|"):
			var clip_name: String = cand_spec.get_slice("@", 0)
			var t0: float = sp[3]
			var t1: float = sp[4]
			if cand_spec.contains("@"):
				var r: PackedFloat64Array = cand_spec.get_slice("@", 1).split_floats("-")
				t0 = r[0]
				t1 = r[1]
			var c = _load_clip(clip_name)
			if c == null:
				continue
			if c.missing.has("ankle_l"):
				continue
			var t_start := Time.get_ticks_msec()
			var cand := _make_entry(sp[0], c, sp[2], t0, t1, sp[5], sp[6])
			if OS.get_environment("LIB_DEBUG") != "":
				print("  %s from %s: %d ms, %s" % [sp[0], cand_spec, Time.get_ticks_msec() - t_start, "ok" if not cand.is_empty() else "none"])
			if cand.is_empty() or (not cand["stand"] and cand["cycles"] == 0):
				continue
			if e.is_empty() or cand["loop_err"] < e["loop_err"]:
				e = cand
		if e.is_empty():
			continue
		if sp[2] == "free" and not e["stand"] and e["cycles"] > 0:
			_sym_arms(e)
		var m := _mirror(e)
		entries[e["name"]] = e
		entries[m["name"]] = m
		sets[sp[2]].append(e)
		sets[sp[2]].append(m)
	for k in sets:
		sets[k].sort_custom(func(a, b): return a["speed"] < b["speed"])
	for nm in ONESHOTS:
		var os := _make_oneshot(nm, ONESHOTS[nm])
		if not os.is_empty():
			entries[nm] = os
	for nm in VIDEO_MOVES:
		var vm := _load_video_move(nm)
		if not vm.is_empty():
			entries[nm] = vm
	ok = not sets["ball"].is_empty() and not sets["free"].is_empty()


## A clip by name: "sm:NAME" is SkillMimic basketball motion capture,
## anything else a CMU BVH file.
static func _load_clip(clip_name: String):
	if clip_name.begins_with("sm:"):
		return Clip.from_points("res://assets/mocap/skillmimic/%s.json" % clip_name.substr(3), clip_name)
	var b = Bvh.load_file("res://assets/mocap/cmu/%s.bvh" % clip_name)
	return Clip.from_bvh(b, clip_name) if b != null else null


## Resample the clip to FPS in world metres, keeping the joints we draw.
static func _resample(c) -> Array:
	var out := []
	var dur: float = c.world.size() / c.fps
	var n := int(dur * FPS)
	for i in n:
		var f: float = clampf(i / FPS * c.fps, 0.0, c.world.size() - 1.001)
		var a := int(f)
		var k := f - a
		var d := {}
		for j in JOINTS:
			if c.world[a].has(j):
				d[j] = (c.world[a][j] as Vector3).lerp(c.world[a + 1][j], k)
		out.append(d)
	return out


func _make_entry(nm: String, c, set_name: String, t0: float, t1: float, min_len: float, opts: Dictionary) -> Dictionary:
	var w := _resample(c)
	var n := w.size()
	if n < 20:
		return {}
	for j in JOINTS:
		if not w[0].has(j):
			return {}
	# fit to the stick figure's legs: same hip-to-ankle length, the figure's
	# pelvis at the hip joints, a neck between the shoulders and the head
	var leg := 0.0
	for d in w:
		for lr in ["_l", "_r"]:
			leg += d["hip" + lr].distance_to(d["knee" + lr]) + d["knee" + lr].distance_to(d["ankle" + lr])
	leg /= w.size() * 2.0
	var k_fit := LEG / maxf(leg, 0.1)
	for d in w:
		for j in JOINTS:
			d[j] = (d[j] as Vector3) * k_fit
		d["pelvis"] = (d["hip_l"] + d["hip_r"]) * 0.5
		d["neck"] = d["chest"].lerp(d["head"], 0.45)
	# smoothed root (pelvis over the ground) and heading: the way they travel
	# when moving, the way the hips face when they stay put
	var half := int(0.35 * FPS)
	var root: Array[Vector3] = []
	for i in n:
		var s := Vector3.ZERO
		var cnt := 0
		for k in range(maxi(0, i - half), mini(n, i + half + 1)):
			s += Vector3(w[k]["pelvis"].x, 0.0, w[k]["pelvis"].z)
			cnt += 1
		root.append(s / cnt)
	var heading: Array[Vector3] = []
	for i in n:
		var vel := (root[mini(n - 1, i + 3)] - root[maxi(0, i - 3)]) * (FPS / 6.0)
		var face := Vector3.ZERO
		for k in range(maxi(0, i - half), mini(n, i + half + 1)):
			var across: Vector3 = w[k]["hip_r"] - w[k]["hip_l"]
			face += Vector3.UP.cross(Vector3(across.x, 0.0, across.z)).normalized()
		face = face.normalized()
		var hd := face
		# a standing clip still shuffles about: keep it on the way the hips
		# face, or a sidestep turns its forward lean into a sideways one
		if vel.length() > 0.6 and not opts.get("face", false) and not nm.ends_with("stand"):
			hd = vel.normalized()
		heading.append(hd)
	# body-frame poses
	var poses := []
	for i in n:
		var fwd: Vector3 = heading[i]
		var right := Vector3(-fwd.z, 0.0, fwd.x)
		var d := {}
		for j in JOINTS:
			var rel: Vector3 = w[i][j] - root[i]
			d[j] = Vector3(rel.dot(right), w[i][j].y, rel.dot(fwd))
		poses.append(d)
	# fix handedness: the left hip must be on -X
	var sign_fix := 1.0 if poses[n / 2]["hip_l"].x < poses[n / 2]["hip_r"].x else -1.0
	if sign_fix < 0.0:
		for d in poses:
			for j in JOINTS:
				d[j] = Vector3(-d[j].x, d[j].y, d[j].z)
	# best loop: two frames far enough apart that look and move the most alike
	var a0 := maxi(int(t0 * FPS), int(FADE * FPS) + 1)
	var a1 := n - 2 if t1 < 0.0 else mini(n - 2, int(t1 * FPS))
	var min_f := int(min_len * FPS)
	var best := INF
	var la := -1
	var lb := -1
	var stand := nm.ends_with("stand")
	var step := 3 if stand else 1
	for a in range(a0, a1 - min_f, step):
		var b_max := a1 if not stand else mini(a1, a + int(min_len * 2.0 * FPS))
		for b in range(a + min_f, b_max, step):
			var dd := _pose_dist(poses, a, b)
			if stand:
				# in place: the root should hardly move over the loop
				dd += _root_travel(root, a, b) * STAND_TRAVEL
			if dd < best:
				best = dd
				la = a
				lb = b
	if la < 0:
		return {}
	var loop := []
	var L := lb - la
	var fade := mini(int(FADE * FPS), L / 3)
	for i in L:
		var d: Dictionary = poses[la + i].duplicate()
		var into := i - (L - fade)
		if into >= 0:
			var k := float(into + 1) / float(fade + 1)
			var src: Dictionary = poses[la - fade + into]
			for j in JOINTS:
				d[j] = (d[j] as Vector3).lerp(src[j], k)
		loop.append(d)
	# feet on the floor: low and not moving over the ground
	var contact := [PackedByteArray(), PackedByteArray()]
	var floor_a := INF
	var floor_t := INF
	for i in range(la, lb):
		floor_a = minf(floor_a, minf(w[i]["ankle_l"].y, w[i]["ankle_r"].y))
		floor_t = minf(floor_t, minf(w[i]["toe_l"].y, w[i]["toe_r"].y))
	for side in 2:
		var lr := "_l" if (side == 0) == (sign_fix > 0.0) else "_r"
		var arr := PackedByteArray()
		for i in L:
			var fi := la + i
			var down := 0
			for part in [["ankle", floor_a, 0.06], ["toe", floor_t, 0.04]]:
				var key: String = part[0] + lr
				var p0: Vector3 = w[maxi(fi - 1, 0)][key]
				var p1: Vector3 = w[mini(fi + 1, n - 1)][key]
				var hs := Vector2(p1.x - p0.x, p1.z - p0.z).length() * FPS * 0.5
				if w[fi][key].y < part[1] + part[2] and hs < 1.2:
					down = 1
			arr.append(down)
		contact[side] = _clean(arr)
	var speed := _root_travel(root, la, lb) / (L / FPS)
	# the way the loop travels, in its own frame (+Z forward, +X right)
	var mid := (la + lb) / 2
	var trav: Vector3 = root[lb] - root[la]
	var hf: Vector3 = heading[mid]
	var dir := Vector3(trav.dot(Vector3(-hf.z, 0.0, hf.x)) * sign_fix, 0.0, trav.dot(hf))
	dir = dir.normalized() if dir.length() > 0.05 else Vector3(0, 0, 1)
	var e := {"name": nm, "set": set_name, "poses": loop, "contact": contact, "speed": speed,
		"len": L, "stand": stand, "mirror": false, "loop_err": best, "src": c.name, "from": la / FPS,
		"dir": dir}
	# which hand bounces the ball
	var lows := [0, 0]
	for d in loop:
		if d["hand_l"].y < 0.72:
			lows[0] += 1
		if d["hand_r"].y < 0.72:
			lows[1] += 1
	e["ball_hand"] = 0.0 if set_name != "ball" else (-1.0 if lows[0] > lows[1] else 1.0)
	_phase(e)
	return e


## A one-off move (the jump shot) in the shooter's frame: facing where the
## hips face through the move, the pelvis starting over the origin. Floor
## contact is left out in the air: "lift" is how high the lower foot is, so
## the game's own jump height can replace it.
func _make_oneshot(nm: String, spec: Array) -> Dictionary:
	var c = _load_clip(spec[0])
	if c == null:
		return {}
	var w := _resample(c)
	if w.is_empty():
		return {}
	var leg := 0.0
	for d in w:
		leg += d["hip_l"].distance_to(d["knee_l"]) + d["knee_l"].distance_to(d["ankle_l"])
	var k_fit := LEG / maxf(leg / w.size(), 0.1)
	var f0 := int(spec[1] * FPS)
	var f1 := mini(int(spec[4] * FPS), w.size() - 1)
	var face := Vector3.ZERO
	for i in range(f0, f1):
		var across: Vector3 = w[i]["hip_r"] - w[i]["hip_l"]
		face += Vector3.UP.cross(Vector3(across.x, 0.0, across.z)).normalized()
	var fwd := face.normalized()
	var right := Vector3(-fwd.z, 0.0, fwd.x)
	var org: Vector3 = (w[f0]["hip_l"] + w[f0]["hip_r"]) * 0.5
	org.y = 0.0
	var floor_y := INF
	for i in range(f0, f1):
		floor_y = minf(floor_y, minf(w[i]["ankle_l"].y, w[i]["ankle_r"].y))
	var poses := []
	var lift := PackedFloat32Array()
	for i in range(f0, f1):
		var d := {}
		for j in JOINTS:
			var rel: Vector3 = w[i][j] - org
			d[j] = Vector3(rel.dot(right), w[i][j].y, rel.dot(fwd)) * k_fit
		d["pelvis"] = (d["hip_l"] + d["hip_r"]) * 0.5
		d["neck"] = d["chest"].lerp(d["head"], 0.45)
		if not c.ball.is_empty():
			# the real ball, in the same frame (SkillMimic tracks it)
			var bf: float = clampf(i / FPS * c.fps, 0.0, c.ball.size() - 1.001)
			var bw: Vector3 = (c.ball[int(bf)] as Vector3).lerp(c.ball[int(bf) + 1], bf - int(bf)) - org
			d["ball"] = Vector3(bw.dot(right), c.ball[int(bf)].y, bw.dot(fwd)) * k_fit
		poses.append(d)
		lift.append(maxf(0.0, (minf(w[i]["ankle_l"].y, w[i]["ankle_r"].y) - floor_y) * k_fit - 0.02))
	if poses[0]["hip_l"].x > poses[0]["hip_r"].x:
		for d in poses:
			for j in d:
				d[j] = Vector3(-d[j].x, d[j].y, d[j].z)
	# a move that travels: the game carries the player along, so the clip's
	# own travel (its smoothed root) comes out of every frame, leaving the body
	# over its feet; "pace" is how fast it was going into the take-off, so the
	# last steps can be played faster on a faster drive
	var pace := 0.0
	if spec.size() > 5 and spec[5]:
		var n := poses.size()
		var root: Array[Vector3] = []
		for i in n:
			var s := Vector3.ZERO
			var cnt := 0
			for k in range(maxi(0, i - 12), mini(n, i + 13)):
				s += Vector3(poses[k]["pelvis"].x, 0.0, poses[k]["pelvis"].z)
				cnt += 1
			root.append(s / cnt)
		var tk := mini(int((spec[2] - spec[1]) * FPS), n - 1)
		var a := maxi(0, tk - int(0.3 * FPS))
		pace = (root[tk] - root[a]).length() / maxf((tk - a) / FPS, 0.01)
		for i in n:
			var d: Dictionary = poses[i]
			for j in d.keys():
				d[j] = (d[j] as Vector3) - root[i]
	# which hand shoots: the one higher at the top
	var top: Dictionary = poses[int((spec[3] - spec[1]) * FPS * 0.5 + (spec[2] - spec[1]) * FPS * 0.5)]
	return {"name": nm, "poses": poses, "len": poses.size(), "lift": lift, "src": c.name,
		"takeoff": (spec[2] - spec[1]) * FPS, "land": (spec[3] - spec[1]) * FPS,
		"hand": 1.0 if top["hand_r"].y >= top["hand_l"].y else -1.0, "pace": pace}


## A one-shot move made from video by tools/pose/to_oneshot.py.
func _load_video_move(nm: String) -> Dictionary:
	var path := "res://assets/mocap/video/%s.json" % nm
	if not FileAccess.file_exists(path):
		return {}
	var d = JSON.parse_string(FileAccess.get_file_as_string(path))
	if typeof(d) != TYPE_DICTIONARY:
		return {}
	var poses := []
	for fr in d["poses"]:
		var p := {}
		for j in JOINTS:
			var v: Array = fr[j]
			p[j] = Vector3(v[0], v[1], v[2])
		poses.append(p)
	var lift := PackedFloat32Array()
	for v in d["lift"]:
		lift.append(v)     # the flight arc added between take-off and landing
	return {"name": nm, "poses": poses, "len": poses.size(), "lift": lift, "src": "video:" + nm,
		"takeoff": float(d["takeoff"]), "land": float(d["land"]), "hand": float(d["hand"])}


## A pose with left and right swapped (a left-handed shot from a right-handed clip).
## Running arms swing in turn, each the mirror of the other half a stride
## later. Some captures hold one arm still or carry it behind the back, so
## the arm that swings more drives both.
func _sym_arms(e: Dictionary) -> void:
	var poses: Array = e["poses"]
	var n := poses.size()
	var half := int(round(float(n) / (2.0 * e["cycles"])))
	var rng := [0.0, 0.0]
	for h in 2:
		var sd := "l" if h == 0 else "r"
		var lo := 9.0
		var hi := -9.0
		for d in poses:
			var b: float = (d["hand_" + sd] - d["shoulder_" + sd]).z
			lo = minf(lo, b)
			hi = maxf(hi, b)
		rng[h] = hi - lo
	var src := "l" if rng[0] >= rng[1] else "r"
	var dst := "r" if src == "l" else "l"
	var out: Array = []
	for i in n:
		var d: Dictionary = poses[i].duplicate()
		var j: Dictionary = poses[(i + half) % n]
		for part in ["elbow_", "hand_"]:
			var off: Vector3 = j[part + src] - j["shoulder_" + src]
			d[part + dst] = d["shoulder_" + dst] + Vector3(-off.x, off.y, off.z)
		out.append(d)
	e["poses"] = out


static func mirror_pose(d: Dictionary) -> Dictionary:
	var o := {}
	for j in JOINTS:
		var src: String = j
		if j.ends_with("_l"):
			src = j.substr(0, j.length() - 2) + "_r"
		elif j.ends_with("_r"):
			src = j.substr(0, j.length() - 2) + "_l"
		var v: Vector3 = d[src]
		o[j] = Vector3(-v.x, v.y, v.z)
	return o


static func _root_travel(root: Array, a: int, b: int) -> float:
	var s := 0.0
	for i in range(a, b):
		s += (root[i + 1] - root[i]).length()
	return s


static func _pose_dist(poses: Array, a: int, b: int) -> float:
	var s := 0.0
	for j in ["pelvis", "hand_l", "hand_r", "ankle_l", "ankle_r", "knee_l", "knee_r", "chest"]:
		s += (poses[a][j] - poses[b][j]).length_squared()
		var va: Vector3 = poses[a + 1][j] - poses[a - 1][j]
		var vb: Vector3 = poses[b + 1][j] - poses[b - 1][j]
		s += (va - vb).length_squared() * 40.0
	return s


## Drop flickers: contact or lift runs shorter than 3 frames (cyclic).
static func _clean(arr: PackedByteArray) -> PackedByteArray:
	var n := arr.size()
	var out := arr.duplicate()
	for pass_i in 2:
		var i := 0
		while i < n:
			var v := out[i]
			var j := i
			while j < n and out[j] == v:
				j += 1
			if j - i < 3 and i > 0:
				for k in range(i, j):
					out[k] = 1 - v
			i = j
	return out


## Gait phase per frame: left foot lands at whole numbers, right at halves.
## Rotates the loop so it starts with the left foot landing. Entries without
## a clean left-right rhythm (standing) get no phase and play by time.
func _phase(e: Dictionary) -> void:
	e["cycles"] = 0
	if e["stand"]:
		return
	var L: int = e["len"]
	var events := []     # [frame, side]
	for side in 2:
		var c: PackedByteArray = e["contact"][side]
		for i in L:
			if c[i] == 1 and c[(i - 1 + L) % L] == 0:
				events.append([i, side])
	events.sort_custom(func(x, y): return x[0] < y[0])
	if events.size() < 2:
		return
	# start at the first left landing
	var start := -1
	for k in events.size():
		if events[k][1] == 0:
			start = k
			break
	if start < 0:
		return
	var ordered := []
	for k in events.size():
		var ev: Array = events[(start + k) % events.size()]
		if ordered.is_empty() or ordered[-1][1] != ev[1]:
			ordered.append(ev)      # a foot that re-lands without the other one landing: same step
	if ordered.size() > 1 and ordered[-1][1] == 0:
		ordered.pop_back()
	for k in ordered.size():
		if ordered[k][1] != (k % 2):
			return          # not alternating: no clean rhythm
	if ordered.size() % 2 != 0:
		return
	var off: int = ordered[0][0]
	# rotate poses and contacts so frame 0 is the left landing
	var poses := []
	var c0 := PackedByteArray()
	var c1 := PackedByteArray()
	for i in L:
		var src := (i + off) % L
		poses.append(e["poses"][src])
		c0.append(e["contact"][0][src])
		c1.append(e["contact"][1][src])
	e["poses"] = poses
	e["contact"] = [c0, c1]
	var marks := []      # [frame, phase]
	for k in ordered.size():
		marks.append([(ordered[k][0] - off + L) % L, k * 0.5])
	marks.append([L, ordered.size() * 0.5])
	var ph := PackedFloat32Array()
	ph.resize(L)
	for k in range(marks.size() - 1):
		var fa: int = marks[k][0]
		var fb: int = marks[k + 1][0]
		for i in range(fa, fb):
			ph[i] = lerpf(marks[k][1], marks[k + 1][1], float(i - fa) / float(maxi(fb - fa, 1)))
	e["phase"] = ph
	e["cycles"] = ordered.size() / 2


func _mirror(e: Dictionary) -> Dictionary:
	var m := e.duplicate()
	m["name"] = e["name"] + "_m"
	m["mirror"] = true
	var poses := []
	for d in e["poses"]:
		var o := {}
		for j in JOINTS:
			var src: String = j
			if j.ends_with("_l"):
				src = j.substr(0, j.length() - 2) + "_r"
			elif j.ends_with("_r"):
				src = j.substr(0, j.length() - 2) + "_l"
			var v: Vector3 = d[src]
			o[j] = Vector3(-v.x, v.y, v.z)
		poses.append(o)
	m["poses"] = poses
	m["contact"] = [e["contact"][1], e["contact"][0]]
	m["ball_hand"] = -e["ball_hand"]
	m["dir"] = Vector3(-e["dir"].x, 0.0, e["dir"].z)
	if e["cycles"] > 0:
		# the mirror lands right first: shift by half a cycle so it starts on the left
		var L: int = e["len"]
		var ph: PackedFloat32Array = e["phase"]
		var start := 0
		for i in L:
			if fposmod(ph[i], 1.0) >= 0.5:
				start = i
				break
		var p2 := []
		var c0 := PackedByteArray()
		var c1 := PackedByteArray()
		var ph2 := PackedFloat32Array()
		var base: float = ph[start]
		for i in L:
			var src := (i + start) % L
			p2.append(poses[src])
			c0.append(m["contact"][0][src])
			c1.append(m["contact"][1][src])
			var v := ph[src] - base
			if src < start:
				v += e["cycles"]
			ph2.append(v)
		m["poses"] = p2
		m["contact"] = [c0, c1]
		m["phase"] = ph2
	return m


## Frame (float) where an entry is at gait phase g (any real number).
static func frame_at_phase(e: Dictionary, g: float) -> float:
	var cyc: int = e["cycles"]
	var ph: PackedFloat32Array = e["phase"]
	var L: int = e["len"]
	var want := fposmod(g, float(cyc))
	# binary search the last frame with phase <= want
	var lo := 0
	var hi := L - 1
	while lo < hi:
		var mid := (lo + hi + 1) / 2
		if ph[mid] <= want:
			lo = mid
		else:
			hi = mid - 1
	var p0 := ph[lo]
	var p1 := ph[lo + 1] if lo + 1 < L else float(cyc)
	return lo + clampf((want - p0) / maxf(p1 - p0, 0.0001), 0.0, 1.0)


static func pose_at(e: Dictionary, f: float) -> Dictionary:
	var L: int = e["len"]
	var ff := fposmod(f, float(L))
	var a := int(ff)
	var b := (a + 1) % L
	var k := ff - a
	var pa: Dictionary = e["poses"][a]
	var pb: Dictionary = e["poses"][b]
	var out := {}
	for j in JOINTS:
		out[j] = (pa[j] as Vector3).lerp(pb[j], k)
	return out


static func contact_at(e: Dictionary, f: float, side: int) -> bool:
	var L: int = e["len"]
	return e["contact"][side][int(fposmod(f, float(L))) % L] == 1


## Gait cycles per second when played at normal speed.
static func cycle_hz(e: Dictionary) -> float:
	return e["cycles"] / (e["len"] / FPS)
