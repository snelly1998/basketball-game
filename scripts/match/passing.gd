extends RefCounted
## Passes (chest, bounce, lob, no-look, alley-oop) and the pick a ball
## handler calls for.

const Game = preload("res://scripts/game.gd")
const Ball = preload("res://scripts/ball.gd")
const Geom = preload("res://scripts/util/geom.gd")
const Court = preload("res://scripts/court.gd")

var g: Game


func _init(owner_node: Game) -> void:
	g = owner_node


## Pass kinds: chest (A), bounce (B), lob (Y), alley (double Y), flashy
## (RB + right stick). target_idx picks a teammate (icon pass); -1 picks the
## one most in line with dir.
func do_pass(p, target_idx: int, dir: Vector3, kind := "chest") -> bool:
	if p.dribble_free:
		# the ball is on its bounce: it can only be thrown once it's in his hand
		p.ball_act = {"kind": "pass", "target": target_idx, "dir": dir, "pass": kind, "at": g.sim_time}
		return false
	var mates: Array = g.teams[p.team]
	if kind == "alley":
		return _alley_pass(p)
	var best = null
	if target_idx >= 0 and target_idx != p.idx:
		best = mates[target_idx]
	else:
		var aim: Vector3 = dir if dir.length() > 0.2 else p.forward_vec()
		aim = aim.normalized()
		var best_s := -INF
		for m in mates:
			if m == p:
				continue
			var to := Vector3(m.pos.x - p.pos.x, 0.0, m.pos.z - p.pos.z)
			var l := to.length()
			if l < 0.5:
				continue
			var s := aim.dot(to / l) * 2.0 - l * 0.05
			if s > best_s:
				best_s = s
				best = m
	if best == null:
		return false
	var start: Vector3 = p.held_ball_world()
	var dist := Geom.flat_dist(start, best.pos)
	var v := Vector3.ZERO
	var intercept := 0.35
	match kind:
		"bounce":
			# off the floor a little past halfway, up into the receiver's hands
			var t := clampf(dist / 10.0, 0.25, 1.2)
			var aim_b := _in_court(best.pos + best.vel * t)
			g.ball.pass_aim = aim_b
			var to: Vector3 = aim_b - start
			to.y = 0.0
			var t1 := t * 0.55
			v = to / t
			v.y = (Ball.R - start.y + 0.5 * 9.8 * t1 * t1) / t1
			intercept = 0.2
		"lob":
			var lead: Vector3 = _in_court(best.pos + best.vel * clampf(dist / 9.0, 0.5, 1.6))
			g.ball.pass_aim = lead
			var target := lead + Vector3(0.0, 2.0, 0.0)
			v = Geom.launch_velocity(start, target, maxf(start.y, target.y) + 1.6 + dist * 0.12)
			intercept = 0.15
		"flashy":
			var t := clampf(dist / 15.0, 0.12, 1.0)
			var target: Vector3 = _in_court(best.pos + best.vel * t) + Vector3(0.0, 1.2, 0.0)
			g.ball.pass_aim = Geom.flat(target)
			v = (target - start) / t + Vector3(0.0, 0.5 * 9.8 * t, 0.0)
			intercept = 0.3
			if p == g.user_player or g.autoplay:
				g.show_banner("NO-LOOK PASS", 0.8)
		_:
			var t := clampf(dist / 13.0, 0.15, 1.3)
			# chest high and a forearm out in front of him, toward the passer:
			# his hands come out to take it there
			var meet: Vector3 = _in_court(best.pos + best.vel * t)
			g.ball.pass_aim = meet
			var back := Vector3(start.x - meet.x, 0.0, start.z - meet.z).normalized()
			var target: Vector3 = meet + back * 0.4 * best.size + Vector3(0.0, 1.2 * best.size, 0.0)
			v = (target - start) / t + Vector3(0.0, 0.5 * 9.8 * t, 0.0)
	_launch_pass(p, start, v, intercept)
	g.ball.pass_to = best
	return true


## A lead pass never sends the receiver over a line to catch it.
static func _in_court(at: Vector3) -> Vector3:
	return Vector3(clampf(at.x, -Court.HALF_L + 0.5, Court.HALF_L - 0.5), 0.0, clampf(at.z, -Court.HALF_W + 0.5, Court.HALF_W - 0.5))


func _launch_pass(p, start: Vector3, v: Vector3, intercept: float) -> void:
	g.ball.holder = null
	g.ball.position = start
	g.ball.vel = v
	g.ball.is_pass = true
	g.ball.pass_team = p.team
	g.ball.intercept_p = intercept
	g.ball.in_shot = false
	g.ball.rim_touched = false
	g.ball.last_touch_team = p.team
	g.ball.interception_rolls = {}
	g.ball.pass_to = null
	g.ball.prev_pos = start
	g.last_passer = p
	p.catch_cd = 0.4
	g.stats["passes"] = g.stats.get("passes", 0) + 1


## The teammate best placed to finish at the rim for an alley-oop.
func alley_receiver(p):
	var hoop := g.hoop_of(p.team)
	var best = null
	var best_s := 999.0
	for m in g.teams[p.team]:
		if m == p or m.screen_set:
			continue
		var d := Geom.flat_dist(m.pos, hoop)
		var s: float = d - (1.0 if m.roll_t > 0.0 else 0.0) - (0.6 if m.is_big() else 0.0)
		if d < 9.5 and s < best_s:
			best_s = s
			best = m
	return best


## Double tap Y: lob it up by the rim; the receiver runs onto it and finishes
## in the air with a timed tap of shoot.
func _alley_pass(p) -> bool:
	var r = alley_receiver(p)
	if r == null:
		return false
	var hoop := g.hoop_of(p.team)
	var from := Vector3(r.pos.x - hoop.x, 0.0, r.pos.z - hoop.z)
	if from.length() < 0.1:
		from = Vector3(-g.attack_side(p.team), 0.0, 0.0)
	# the lob comes down in front of the rim, never behind the glass
	var out := Vector3(-g.attack_side(p.team), 0.0, 0.0)
	var dir := from.normalized()
	if dir.dot(out) < 0.45:
		var zs := signf(dir.z) if absf(dir.z) > 0.01 else 1.0
		dir = out * 0.45 + Vector3(0.0, 0.0, zs * sqrt(1.0 - 0.45 * 0.45))
	var spot := Vector3(hoop.x, 0.0, hoop.z) + dir * 1.1
	var start: Vector3 = p.held_ball_world()
	var target := spot + Vector3(0.0, 3.1, 0.0)
	# float it long enough for the receiver to get there and go up
	var need := Geom.flat_dist(r.pos, spot) / 6.5 + 0.45
	var apex := maxf(start.y, target.y) + 0.6
	var v := Vector3.ZERO
	var t := 0.0
	for i in 20:
		v = Geom.launch_velocity(start, target, apex)
		t = (v.y + sqrt(2.0 * 9.8 * maxf(apex - target.y, 0.05))) / 9.8
		if t >= need:
			break
		apex += 0.3
	_launch_pass(p, start, v, 0.12)
	r.alley_t = t + 0.25
	r.alley_spot = spot
	if p == g.user_player or g.autoplay:
		g.show_banner("ALLEY-OOP LOB", 0.8)
	return true


func screener_for(team: int):
	for p in g.teams[team]:
		if p.screen_t > 0.0:
			return p
	return null


## The ball handler calls for a pick: the nearest big comes to set it. Holding
## the button keeps the screen up; let go and the screener rolls to the rim.
func call_screen(handler) -> void:
	var current = screener_for(handler.team)
	if current != null:
		current.screen_t = maxf(current.screen_t, 0.5 if current.screen_set else 1.5)
		return
	if g.grace > 0.0 or not g.phase_is_live():
		return
	var best = null
	var best_s := 999.0
	for p in g.teams[handler.team]:
		if p == handler or p.roll_t > 0.0:
			continue
		var s := Geom.flat_dist(p.pos, handler.pos) - (2.0 if p.idx >= 3 else 0.0)
		if s < best_s:
			best_s = s
			best = p
	if best == null or Geom.flat_dist(best.pos, handler.pos) > 11.0:
		return
	best.screen_t = 3.5
	best.screen_set = false
	best.roll_t = 0.0
	if g.autoplay:
		print("  screen by t%d %s for %s" % [best.team, best.role, handler.role])
