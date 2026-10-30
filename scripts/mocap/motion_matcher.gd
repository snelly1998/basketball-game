extends RefCounted
## Motion matching: the body's pose comes from about fifteen minutes of real
## capture (walks, runs, backpedals, side steps, starts, stops, cuts,
## dribbling, defensive slides), not from blended loops. A few times a second each player searches
## the capture for the frame whose next second of travel and facing best
## matches where the game is taking him, and whose feet and hips are moving
## the way his are now, then plays on from there. Jumps between frames are
## hidden by inertialization: the old pose's offset and speed decay away on a
## spring instead of crossfading. The game still moves the player (the
## simulation owns position and facing); the capture only poses the body.
##
## The database is baked by tools/mocap/build_mm_db.py into
## assets/mocap/mm_db.bin. Each frame is the stick figure's joints in the
## root's frame (+Z forward, +X toward the right hip), and its features:
##   0-5   root position 1/3, 2/3 and 1 s ahead (x, z)
##   6-11  facing direction at the same times (x, z)
##   12-17 left and right ankle positions
##   18-23 left and right ankle velocities
##   24-26 hip velocity
##   27    which hand dribbles (-1 left, +1 right, 0 none): with the ball,
##         takes with the right hand bouncing it match first
## Each take is tagged for who may use it (TAG_FREE off the ball, TAG_BALL
## with it, TAG_DEF guarding it); every frame also has its gait phase (whole
## numbers at a left landing, halves at a right one) and cadence, so the
## dribble can keep time with the feet.
## Mirror images are made here: rows n..2n-1 are rows 0..n-1 mirrored.

const MotionMatcher = preload("res://scripts/mocap/motion_matcher.gd")
const PATH := "res://assets/mocap/mm_db.bin"
const DIMS := 28
const TAG_FREE := 1
const TAG_BALL := 2
const TAG_DEF := 4
const BOX := 16
const BIG := 128              # rows per outer box (8 inner boxes)
## how much each feature group counts, after scaling each to unit spread
const WEIGHTS := [[0, 6, 1.0], [6, 12, 1.5], [12, 18, 0.75], [18, 24, 1.0], [24, 27, 1.0]]
const HAND_W := 1.4           # the dribbling hand: not scaled by spread (it's -1, 0 or 1)
const SEARCH_EVERY := 0.1     # s between searches
const HALFLIFE := 0.1         # s, inertialization offset decay
const SWITCH_GAIN := 0.15     # share of the current frame's cost a new one must save
const SWITCH_MIN := 0.05
const SAME_CLIP := 0.25       # s: a match this close ahead in the same take is just carrying on
const END_ROOM := 12          # frames: a match needs this much of its take left to play

static var _db = null
static var stat_searches := 0
static var stat_us := 0
static var stat_jumps := 0
static var stat_why := [0, 0, 0]   # fresh, end of take (or off its tags), timer
static var _debug := OS.get_environment("MM_DEBUG") != ""

var ok := false
var fps := 30.0
var joints: PackedStringArray = PackedStringArray()
var nj := 0
var n := 0                    # frames (unmirrored)
var traj_t: Array = []
var poses := PackedFloat32Array()      # n * nj * 3
var contact := PackedFloat32Array()    # n * 2
var feats := PackedFloat32Array()      # 2n * DIMS, normalized and weighted
var mean := PackedFloat32Array()
var scale := PackedFloat32Array()      # multiply a raw feature minus mean by this
var clip_end := PackedInt32Array()     # per frame: one past its clip's last frame
var hip_speed := PackedFloat32Array()  # per frame: m/s over the floor
var phase := PackedFloat32Array()      # per frame: gait phase in [0, 1)
var cadence := PackedFloat32Array()    # per frame: gait cycles a second
var tags := PackedByteArray()          # per frame: TAG_* bits of its take
var clips: Array = []                  # the takes: {name, start, end, tags}
var box_tags := PackedByteArray()
var big_tags := PackedByteArray()
var box_lo := PackedFloat32Array()
var box_hi := PackedFloat32Array()
var big_lo := PackedFloat32Array()
var big_hi := PackedFloat32Array()
var swap := PackedInt32Array()         # joint index of the mirror-side joint


static func get_db():
	if _db == null:
		_db = load("res://scripts/mocap/motion_matcher.gd").new()
		_db._load()
	return _db


func _load() -> void:
	if not FileAccess.file_exists(PATH):
		return
	var f := FileAccess.open(PATH, FileAccess.READ)
	if f == null or f.get_buffer(4).get_string_from_ascii() != "MMDB":
		return
	var hl := f.get_32()
	var raw_len := f.get_32()
	var z_len := f.get_32()
	var head = JSON.parse_string(f.get_buffer(hl).get_string_from_utf8())
	var body := f.get_buffer(z_len).decompress(raw_len, FileAccess.COMPRESSION_DEFLATE)
	if typeof(head) != TYPE_DICTIONARY or body.size() != raw_len:
		return
	fps = head["fps"]
	traj_t = head["traj"]
	n = int(head["frames"])
	for j in head["joints"]:
		joints.append(j)
	nj = joints.size()
	var all := body.to_float32_array()
	var a := n * nj * 3
	poses = all.slice(0, a)
	contact = all.slice(a, a + n * 2)
	var rawf := all.slice(a + n * 2, a + n * 2 + n * DIMS)
	var ph := all.slice(a + n * 2 + n * DIMS, a + n * 2 + n * DIMS + n * 2)
	if int(head.get("dims", 0)) != DIMS or ph.size() != n * 2:
		return
	phase.resize(n)
	cadence.resize(n)
	for i in n:
		phase[i] = ph[i * 2]
		cadence[i] = ph[i * 2 + 1]
	clips = head["clips"]
	clip_end.resize(n)
	tags.resize(n)
	for c in head["clips"]:
		for i in range(int(c["start"]), int(c["end"])):
			clip_end[i] = int(c["end"])
			tags[i] = int(c["tags"])
	swap.resize(nj)
	for j in nj:
		var nm: String = joints[j]
		var other := nm
		if nm.ends_with("_l"):
			other = nm.trim_suffix("_l") + "_r"
		elif nm.ends_with("_r"):
			other = nm.trim_suffix("_r") + "_l"
		swap[j] = joints.find(other)
	# mirrored rows, then the scaling: each dim's mean, each group's spread
	var both := PackedFloat32Array()
	both.resize(2 * n * DIMS)
	hip_speed.resize(n)
	for i in n:
		var o := i * DIMS
		var row := rawf.slice(o, o + DIMS)
		for d in DIMS:
			both[o + d] = row[d]
		var m := mirror_row(row)
		for d in DIMS:
			both[(n + i) * DIMS + d] = m[d]
		hip_speed[i] = Vector2(row[24], row[26]).length()
	mean.resize(DIMS)
	scale.resize(DIMS)
	for d in DIMS:
		var s := 0.0
		for i in 2 * n:
			s += both[i * DIMS + d]
		mean[d] = s / (2 * n)
	for g in WEIGHTS:
		var v := 0.0
		for d in range(g[0], g[1]):
			for i in 2 * n:
				var x := both[i * DIMS + d] - mean[d]
				v += x * x
		var sd := sqrt(v / (2 * n * (g[1] - g[0])))
		for d in range(g[0], g[1]):
			scale[d] = g[2] / maxf(sd, 0.0001)
	mean[27] = 0.0
	scale[27] = HAND_W
	feats.resize(2 * n * DIMS)
	for i in 2 * n:
		for d in DIMS:
			feats[i * DIMS + d] = (both[i * DIMS + d] - mean[d]) * scale[d]
	# bounding boxes over runs of BOX rows, to skip most of the search
	var nb := (2 * n + BOX - 1) / BOX
	box_lo.resize(nb * DIMS)
	box_hi.resize(nb * DIMS)
	box_tags.resize(nb)
	for b in nb:
		var bt := 0
		for i in range(b * BOX, mini(2 * n, (b + 1) * BOX)):
			bt |= tags[i if i < n else i - n]
		box_tags[b] = bt
		for d in DIMS:
			var lo := INF
			var hi := -INF
			for i in range(b * BOX, mini(2 * n, (b + 1) * BOX)):
				var x := feats[i * DIMS + d]
				lo = minf(lo, x)
				hi = maxf(hi, x)
			box_lo[b * DIMS + d] = lo
			box_hi[b * DIMS + d] = hi
	var ng := (2 * n + BIG - 1) / BIG
	big_lo.resize(ng * DIMS)
	big_hi.resize(ng * DIMS)
	var per := BIG / BOX
	big_tags.resize(ng)
	for g in ng:
		var gt := 0
		for b in range(g * per, mini(nb, (g + 1) * per)):
			gt |= box_tags[b]
		big_tags[g] = gt
		for d in DIMS:
			var lo := INF
			var hi := -INF
			for b in range(g * per, mini(nb, (g + 1) * per)):
				lo = minf(lo, box_lo[b * DIMS + d])
				hi = maxf(hi, box_hi[b * DIMS + d])
			big_lo[g * DIMS + d] = lo
			big_hi[g * DIMS + d] = hi
	ok = n > 0


static func mirror_row(r: PackedFloat32Array) -> PackedFloat32Array:
	var m := r.duplicate()
	for d in [0, 2, 4, 6, 8, 10, 24, 27]:
		m[d] = -r[d]
	for base in [12, 18]:
		m[base] = -r[base + 3]
		m[base + 1] = r[base + 4]
		m[base + 2] = r[base + 5]
		m[base + 3] = -r[base]
		m[base + 4] = r[base + 1]
		m[base + 5] = r[base + 2]
	return m


## Raw features (game units) to the search's scaled ones.
func normalize(raw: PackedFloat32Array) -> PackedFloat32Array:
	var q := PackedFloat32Array()
	q.resize(DIMS)
	for d in DIMS:
		q[d] = (raw[d] - mean[d]) * scale[d]
	return q


func cost(q: PackedFloat32Array, row: int) -> float:
	var o := row * DIMS
	var c := 0.0
	for d in DIMS:
		var x := q[d] - feats[o + d]
		c += x * x
	return c


## The best row for a query among the takes tagged in mask, skipping frames
## too near the end of their take.
func search(q: PackedFloat32Array, best_cost: float, mask: int) -> Array:
	var best := -1
	var nb := box_lo.size() / DIMS
	var per := BIG / BOX
	for g in big_lo.size() / DIMS:
		if big_tags[g] & mask == 0 or _bound(q, big_lo, big_hi, g * DIMS, best_cost) >= best_cost:
			continue
		for b in range(g * per, mini(nb, (g + 1) * per)):
			if box_tags[b] & mask == 0 or _bound(q, box_lo, box_hi, b * DIMS, best_cost) >= best_cost:
				continue
			for i in range(b * BOX, mini(2 * n, (b + 1) * BOX)):
				var fi := i if i < n else i - n
				if tags[fi] & mask == 0 or clip_end[fi] - fi < END_ROOM:
					continue          # too near the end of a take to play on
				var o := i * DIMS
				var c := 0.0
				for d in DIMS:
					var x := q[d] - feats[o + d]
					c += x * x
					if c >= best_cost:
						break
				if c < best_cost:
					best_cost = c
					best = i
	return [best, best_cost]


## Lower bound of the cost of any row in a box.
static func _bound(q: PackedFloat32Array, lo_a: PackedFloat32Array, hi_a: PackedFloat32Array, o: int, cap: float) -> float:
	var lb := 0.0
	for d in DIMS:
		var x := q[d]
		var lo := lo_a[o + d]
		if x < lo:
			lb += (lo - x) * (lo - x)
		else:
			var hi := hi_a[o + d]
			if x > hi:
				lb += (x - hi) * (x - hi)
		if lb >= cap:
			return lb
	return lb


## Joint j of frame f (float, interpolated, within its clip), mirrored or not.
func joint_at(f: float, j: int, mirrored: bool) -> Vector3:
	var a := int(f)
	var b := mini(a + 1, clip_end[a] - 1)
	var k := f - a
	var jj := swap[j] if mirrored else j
	var oa := (a * nj + jj) * 3
	var ob := (b * nj + jj) * 3
	var v := Vector3(lerpf(poses[oa], poses[ob], k), lerpf(poses[oa + 1], poses[ob + 1], k),
		lerpf(poses[oa + 2], poses[ob + 2], k))
	if mirrored:
		v.x = -v.x
	return v


func contact_at(f: float, side: int, mirrored: bool) -> bool:
	var s := (1 - side) if mirrored else side
	return contact[int(f) * 2 + s] > 0.5


## One player's place in the database and the transition offsets.
class Player:
	var db
	var f := -1.0             # frame being played (30 fps units); -1 before the first search
	var mirrored := false
	var search_t := 0.0
	var off: Array[Vector3] = []
	var off_v: Array[Vector3] = []
	var last: Array[Vector3] = []     # last output pose
	var last_v: Array[Vector3] = []
	var jumps := 0

	func _init(d, stagger: float) -> void:
		db = d
		search_t = stagger
		for j in db.nj:
			off.append(Vector3.ZERO)
			off_v.append(Vector3.ZERO)
			last.append(Vector3.ZERO)
			last_v.append(Vector3.ZERO)

	func row() -> int:
		return int(f) + (db.n if mirrored else 0)

	## The query from the game: where the player will be and face (in his
	## frame now, rig units) at the database's trajectory times, plus the
	## current frame's own feet and hips.
	## With sync_phase (0..1) the take is played faster or slower to keep its
	## steps on that gait phase, for when someone else's legs set the beat.
	func step(dt: float, traj_pos: Array, traj_dir: Array, speed: float, hand: float, mask: int,
			sync_phase := -1.0) -> Dictionary:
		var raw := PackedFloat32Array()
		raw.resize(DIMS)
		for k in 3:
			raw[k * 2] = traj_pos[k].x
			raw[k * 2 + 1] = traj_pos[k].z
			raw[6 + k * 2] = traj_dir[k].x
			raw[6 + k * 2 + 1] = traj_dir[k].z
		raw[27] = hand
		var q: PackedFloat32Array = db.normalize(raw)
		search_t -= dt
		# a take this player may no longer use (he caught the ball, or lost
		# it) has to go at once, like the end of one
		var near_end: bool = f >= 0.0 and (db.clip_end[int(f)] - f < 3.0 or db.tags[int(f)] & mask == 0)
		if f < 0.0 or near_end or search_t <= 0.0:
			search_t = SEARCH_EVERY
			if MotionMatcher._debug:
				MotionMatcher.stat_why[0 if f < 0.0 else (1 if near_end else 2)] += 1
			var cur_cost := INF
			if f >= 0.0 and not near_end:
				# pose part of the query: the frame playing now
				var o: int = row() * DIMS
				for d in range(12, 27):
					q[d] = db.feats[o + d]
				cur_cost = db.cost(q, row())
			else:
				for d in range(12, 27):
					q[d] = 0.0 if f < 0.0 else db.feats[row() * DIMS + d]
			var t0 := Time.get_ticks_usec()
			# carrying on is free: another frame has to be clearly better
			var res: Array = db.search(q, cur_cost * (1.0 - SWITCH_GAIN) - SWITCH_MIN, mask)
			MotionMatcher.stat_us += Time.get_ticks_usec() - t0
			MotionMatcher.stat_searches += 1
			if MotionMatcher._debug and MotionMatcher.stat_searches % 1000 == 0:
				print("MM %d searches, %.2f ms each, %d jumps, cur cost %.2f best %.2f" % [MotionMatcher.stat_searches,
					MotionMatcher.stat_us / 1000.0 / MotionMatcher.stat_searches, MotionMatcher.stat_jumps, cur_cost, res[1]], MotionMatcher.stat_why)
			if res[0] >= 0:
				var nf: int = res[0] if res[0] < db.n else res[0] - db.n
				var nm: bool = res[0] >= db.n
				var same: bool = f >= 0.0 and nm == mirrored and db.clip_end[nf] == db.clip_end[int(f)] \
					and nf >= f - 1.0 and nf - f < SAME_CLIP * db.fps
				if not same:
					_jump(nf, nm)
		# play on, a little faster or slower to fit the game's speed
		var cs: float = db.hip_speed[int(f)]
		var rate := 1.0
		if cs > 0.5 and speed > 0.5:
			rate = clampf(speed / cs, 0.8, 1.3)
		if sync_phase >= 0.0:
			rate = clampf(rate * (1.0 + 2.5 * wrapf(sync_phase - gait_phase(), -0.5, 0.5)), 0.6, 1.5)
		f = minf(f + dt * db.fps * rate, db.clip_end[int(f)] - 1.001)
		# the pose, with the transition offsets decaying away
		var y := 2.0 * 0.6931 / HALFLIFE
		var eydt := exp(-y * dt)
		var out := {}
		for j in db.nj:
			var j1: Vector3 = off_v[j] + off[j] * y
			off[j] = eydt * (off[j] + j1 * dt)
			off_v[j] = eydt * (off_v[j] - j1 * y * dt)
			var v: Vector3 = db.joint_at(f, j, mirrored) + off[j]
			last_v[j] = (v - last[j]) / maxf(dt, 0.001)
			last[j] = v
			out[db.joints[j]] = v
		return out

	func _jump(nf: int, nm: bool) -> void:
		var first := f < 0.0
		f = nf
		mirrored = nm
		jumps += 1
		MotionMatcher.stat_jumps += 1
		if first:
			return
		for j in db.nj:
			var dst: Vector3 = db.joint_at(f, j, mirrored)
			var dst_v: Vector3 = (db.joint_at(minf(f + 1.0, db.clip_end[nf] - 1.0), j, mirrored) - dst) * db.fps
			off[j] = last[j] - dst
			off_v[j] = last_v[j] - dst_v

	func contact(side: int) -> bool:
		return db.contact_at(f, side, mirrored)

	func clip_speed() -> float:
		return db.hip_speed[int(f)]

	## Gait phase now: a mirror image swaps the feet, so it is half a cycle on.
	func gait_phase() -> float:
		return fmod(db.phase[int(f)] + (0.5 if mirrored else 0.0), 1.0)

	## Which take is playing, for debugging.
	func take_name() -> String:
		for c in db.clips:
			if int(f) >= int(c["start"]) and int(f) < int(c["end"]):
				return "%s%s@%.1f" % [c["name"], " (mirror)" if mirrored else "", (f - int(c["start"])) / db.fps]
		return "?"

	func gait_hz() -> float:
		return db.cadence[int(f)]

	## The dribbling hand of the frame playing (-1, 0 or 1), mirrored too.
	func frame_hand() -> float:
		return db.feats[row() * DIMS + 27] / HAND_W
