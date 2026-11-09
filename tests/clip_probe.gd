extends SceneTree
## Finds clipping in what is drawn: every tick it takes the meshes exactly as
## they are placed (each bone as a capsule, the head and the ball as spheres)
## and measures how far things are inside each other:
##   ball/own     the ball inside the body of the player who has it (not his hands)
##   ball/other   the ball inside anybody else
##   ball/free    a loose ball, a pass or a shot inside a body
##   ball/floor, ball/rim, ball/board
##   float        a held ball more than a few cm off both hands
##   body/body    two players' bones inside each other
##   self         a forearm through the same player's trunk or head, legs crossed through
##   stretch      a drawn bone longer or shorter than the bone is
## godot --headless --fixed-fps 60 --path . -s tests/clip_probe.gd -- [--scenario=X] [--frames=7200] [--seed=N] [--limit=0.03] [--verbose]

const Game = preload("res://scripts/game.gd")
const Court = preload("res://scripts/court.gd")
const StickFigure = preload("res://scripts/stick_figure.gd")
const Geom = preload("res://scripts/util/geom.gd")

const DT := 1.0 / 60.0
const BALL_R := 0.12
const ARMS := ["uarm_l", "farm_l", "uarm_r", "farm_r"]
const BONE_LEN := {"uarm_l": StickFigure.UPPER_ARM, "uarm_r": StickFigure.UPPER_ARM,
	"farm_l": StickFigure.FOREARM, "farm_r": StickFigure.FOREARM,
	"thigh_l": StickFigure.THIGH, "thigh_r": StickFigure.THIGH,
	"shin_l": StickFigure.SHIN, "shin_r": StickFigure.SHIN}

var game
var frames := 7200
var limit := 0.03
var verbose := false
var _f := 0
var _frames := {}      # category -> frames over the limit
var _worst := {}       # category -> worst depth
var _why := {}         # "category what" -> frames
var _held_frames := 0
var _last_print := {}


func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	Engine.max_physics_steps_per_frame = 64
	Engine.time_scale = 30.0
	Engine.physics_ticks_per_second = 1800
	var sc := ""
	for a in args:
		if a.begins_with("--seed="):
			seed(int(a.substr(7)))
		if a.begins_with("--frames="):
			frames = int(a.substr(9))
		if a.begins_with("--limit="):
			limit = float(a.substr(8))
		if a.begins_with("--scenario="):
			sc = a.substr(11)
		if a == "--verbose":
			verbose = true
		if a == "--mm=off":
			StickFigure.use_mm = false
	var cam := Camera3D.new()
	root.add_child(cam)
	game = Game.new()
	root.add_child(game)
	game.setup(cam, true)
	if sc != "":
		game.start_scenario(sc)


func _physics_process(_delta: float) -> bool:
	if _f >= frames:
		_report()
		return true
	game.tick(DT)
	for p in game.players:
		p.rig.update_pose(DT)
	_f += 1
	if game.sim_time < 0.5:
		return false
	_measure()
	return false


func _report() -> void:
	print("CLIP over %d frames (%.0f s), limit %.3f m, ball held %d frames" % [_f, _f * DT, limit, _held_frames])
	var cats := _frames.keys()
	cats.sort()
	for c in cats:
		print("CAT %-12s %6d frames  %5.2f%%  worst %.3f" % [c, _frames[c], 100.0 * _frames[c] / maxf(_f, 1), _worst[c]])
	var keys := _why.keys()
	keys.sort_custom(func(a, b): return _why[a] > _why[b])
	for k in keys.slice(0, 40):
		print("WHY %-58s %6d" % [k, _why[k]])


## One capsule per drawn bone: [a, b, radius, name], in the world.
func _caps(p) -> Array:
	var out := []
	var rig = p.rig
	for n in rig._segs:
		var mi: MeshInstance3D = rig._segs[n]
		if not mi.visible:
			continue
		var t := mi.global_transform
		out.append([t.origin - t.basis.y * 0.5, t.origin + t.basis.y * 0.5, t.basis.x.length(), n])
	var h: Transform3D = rig._head.global_transform
	out.append([h.origin, h.origin, h.basis.x.length(), "head"])
	return out


func _hit(cat: String, depth: float, what: String, ctx: String) -> void:
	if depth < limit:
		return
	_frames[cat] = _frames.get(cat, 0) + 1
	_worst[cat] = maxf(_worst.get(cat, 0.0), depth)
	var k := "%s %s" % [cat, what]
	_why[k] = _why.get(k, 0) + 1
	if verbose and game.sim_time - _last_print.get(k, -9.0) > 0.5:
		_last_print[k] = game.sim_time
		print("HIT @%.2f %s depth %.3f %s" % [game.sim_time, k, depth, ctx])


func _doing(p) -> String:
	var s := "st%d" % p.state
	if p.state == 1:
		s = "shoot:" + str(p.shot_type)
	elif p.has_ball():
		s = "ball"
		if p.move_kind != "":
			s += ":" + str(p.move_kind)
		elif p.crossing:
			s += ":" + str(p.cross_style)
		if p.game.ball.dribble_free:
			s += ":free"
	elif p.ragdoll != null:
		s = "ragdoll"
	elif p.jump_y > 0.02:
		s += ":air"
	return s


func _measure() -> void:
	var b = game.ball
	var bp: Vector3 = b._mesh.global_position
	var held: bool = b.holder != null and not b.dribble_free
	var caps := {}
	for p in game.players:
		caps[p] = _caps(p)
	# ---- the ball against the court
	if bp.y < BALL_R:
		_hit("ball/floor", BALL_R - bp.y, "held" if held else "free", "y=%.3f" % bp.y)
	for side in [-1, 1]:
		var c: Vector3 = Court.hoop_pos(side)
		var flat := Vector2(bp.x - c.x, bp.z - c.z)
		var ring := Vector2(flat.length() - Court.RIM_R, bp.y - c.y).length()
		_hit("ball/rim", BALL_R + 0.012 - ring, _ball_state(), "")
		var bx: float = Court.BOARD_X * side
		if absf(bp.z) < Court.BOARD_HALF_W and bp.y > Court.BOARD_BOTTOM and bp.y < Court.BOARD_TOP:
			var front: float = (bx - bp.x) * side        # > 0 in front of the glass
			if front > -0.04 - BALL_R:
				_hit("ball/board", BALL_R - front if front > -0.02 else BALL_R + 0.04 + front, _ball_state(), "")
	# ---- the ball against bodies
	if held:
		_held_frames += 1
	var worst_cat := {}
	for p in game.players:
		var mine: bool = b.holder == p
		for cp in caps[p]:
			var n: String = cp[3]
			if mine and n in ARMS:
				continue       # his arms bring the hands to it
			var d: float = Geom.seg_closest(bp, cp[0], cp[1]).distance_to(bp)
			var depth: float = BALL_R + cp[2] - d
			if depth < limit:
				continue
			var cat := "ball/free"
			if mine:
				cat = "ball/own"
			elif held:
				cat = "ball/other"
			var what := "%s %s" % [n.get_slice("_", 0), _doing(p) if (mine or held) else _ball_state() + " " + _doing(p)]
			if not worst_cat.has(cat) or worst_cat[cat][0] < depth:
				worst_cat[cat] = [depth, what, "%s%d take=%.2f hold=%s cw=%.2f/%.2f ball=%v mesh=%v" % [p.role, p.team, p.rig._take_t, p.rig._hold, p.rig._contact_w[0], p.rig._contact_w[1], b.position, bp]]
	for cat in worst_cat:
		_hit(cat, worst_cat[cat][0], worst_cat[cat][1], worst_cat[cat][2])
	# ---- a held ball off the hands
	if held:
		var h = b.holder
		var gap := 9.0
		for i in 2:
			var hm: MeshInstance3D = h.rig._knobs["hand_l" if i == 0 else "hand_r"]
			gap = minf(gap, hm.global_position.distance_to(bp) - BALL_R - hm.global_transform.basis.x.length())
		# a scripted bounce (the free-throw routine) has the palm off the ball on purpose
		var meant := 9.0
		var hx: Transform3D = h.global_transform.scaled_local(Vector3.ONE * h.size)
		for i in 2:
			if h.rig._hold[i]:
				meant = minf(meant, (hx * h.rig._contact_last[i]).distance_to(b.position) - BALL_R - 0.057 * h.size)
		if meant > 0.02 and meant < 8.0:
			gap = 0.0
		_hit("float", gap, _doing(h), "%s%d gap %.3f phase=%s ball=%v mesh=%v pos=%v hl=%v hr=%v cw=%.2f/%.2f take=%.2f" % [h.role, h.team, gap, game.phase, b.position, bp, h.pos,
			h.rig._knobs["hand_l"].global_position, h.rig._knobs["hand_r"].global_position, h.rig._contact_w[0], h.rig._contact_w[1], h.rig._take_t])
		_hit("sunk", -gap - 0.03, _doing(h), "%s%d" % [h.role, h.team])
	# ---- bodies against bodies
	var ps: Array = game.players
	for i in ps.size():
		for j in range(i + 1, ps.size()):
			var a = ps[i]
			var c2 = ps[j]
			if Geom.flat_dist(a.pos, c2.pos) > 2.2:
				continue
			var best := 0.0
			var what := ""
			for ca in caps[a]:
				for cb in caps[c2]:
					var depth: float = ca[2] + cb[2] - _seg_seg(ca[0], ca[1], cb[0], cb[1])
					if depth > best:
						best = depth
						what = "%s-%s" % [ca[3].get_slice("_", 0), cb[3].get_slice("_", 0)]
			if a.ragdoll != null or c2.ragdoll != null:
				what += " ragdoll"
			_hit("body/body", best, what, "%s%d %s / %s%d %s" % [a.role, a.team, _doing(a), c2.role, c2.team, _doing(c2)])
	# ---- a body through itself, and bones off their length
	for p in ps:
		var by := {}
		for cp in caps[p]:
			by[cp[3]] = cp
		if p.ragdoll == null:
			for arm in ["farm_l", "farm_r"]:
				if not by.has(arm):
					continue
				for trunk in ["spine", "head", "thigh_l", "thigh_r"]:
					if by.has(trunk):
						var depth: float = by[arm][2] + by[trunk][2] - _seg_seg(by[arm][0], by[arm][1], by[trunk][0], by[trunk][1])
						_hit("self", depth, "arm-%s %s" % [trunk.get_slice("_", 0), _doing(p)], "%s%d" % [p.role, p.team])
			for pr in [["shin_l", "shin_r"], ["thigh_l", "shin_r"], ["thigh_r", "shin_l"]]:
				if by.has(pr[0]) and by.has(pr[1]):
					var depth2: float = by[pr[0]][2] + by[pr[1]][2] - _seg_seg(by[pr[0]][0], by[pr[0]][1], by[pr[1]][0], by[pr[1]][1])
					_hit("self", depth2, "legs %s" % _doing(p), "%s%d" % [p.role, p.team])
			for n in BONE_LEN:
				if by.has(n):
					var want: float = BONE_LEN[n] * p.size * (p.rig.arm_k if n in ARMS else 1.0)
					var l: float = (by[n][1] - by[n][0]).length()
					_hit("stretch", absf(l - want), "%s %s" % [n.get_slice("_", 0), _doing(p)], "%s%d %.3f vs %.3f" % [p.role, p.team, l, want])


func _ball_state() -> String:
	var b = game.ball
	if b.holder != null:
		return "dribble" if b.dribble_free else "held"
	if b.in_shot:
		return "shot"
	if b.is_pass:
		return "pass"
	return "loose"


## Closest distance between two segments.
static func _seg_seg(p1: Vector3, q1: Vector3, p2: Vector3, q2: Vector3) -> float:
	var d1 := q1 - p1
	var d2 := q2 - p2
	var r := p1 - p2
	var a := d1.dot(d1)
	var e := d2.dot(d2)
	var f := d2.dot(r)
	var s := 0.0
	var t := 0.0
	if a <= 1e-9 and e <= 1e-9:
		return r.length()
	if a <= 1e-9:
		t = clampf(f / e, 0.0, 1.0)
	else:
		var c := d1.dot(r)
		if e <= 1e-9:
			s = clampf(-c / a, 0.0, 1.0)
		else:
			var bb := d1.dot(d2)
			var den := a * e - bb * bb
			if den > 1e-9:
				s = clampf((bb * f - c * e) / den, 0.0, 1.0)
			t = (bb * s + f) / e
			if t < 0.0:
				t = 0.0
				s = clampf(-c / a, 0.0, 1.0)
			elif t > 1.0:
				t = 1.0
				s = clampf((bb - c) / a, 0.0, 1.0)
	return ((p1 + d1 * s) - (p2 + d2 * t)).length()
