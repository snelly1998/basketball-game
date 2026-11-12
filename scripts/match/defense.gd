extends RefCounted
## The defence touching the ball: swipes, legs and blocks decided by where
## hands and legs really are, and defenders fooled by fakes and moves.

const Game = preload("res://scripts/game.gd")
const Ball = preload("res://scripts/ball.gd")
const Court = preload("res://scripts/court.gd")
const Player = preload("res://scripts/player.gd")
const Geom = preload("res://scripts/util/geom.gd")

const HAND_R := 0.06          # a hand's reach around its centre for touching the ball
const LIMB_MAX_V := 9.0       # m/s: fastest a leg segment really moves (filters pose snaps)
const GRIP := 2.2             # m/s: a hit on a ball in the palm has to change its speed this much

var g: Game


func _init(owner_node: Game) -> void:
	g = owner_node


## A pump fake: nearby CPU defenders may bite and leave their feet.
func on_pump_fake(p) -> void:
	for d in g.teams[1 - p.team]:
		if d == g.user_player and not g.autoplay:
			continue
		if Geom.flat_dist(d.pos, p.pos) > 2.4 or not d.on_ground() or d.state != Player.State.NORMAL:
			continue
		var chance := 0.45 if d.intense else 0.38
		if randf() < chance:
			d.contest_jump()
			if p == g.user_player or g.autoplay:
				g.show_banner("BIT ON THE FAKE", 0.8)


## A dribble move right in front of a defender can leave them flat-footed.
func on_dribble_move(p, _kind: String, ankles: float) -> void:
	for d in g.teams[1 - p.team]:
		if Geom.flat_dist(d.pos, p.pos) < 1.5 and d.on_ground() and d.state == Player.State.NORMAL:
			var chance := (0.15 if d == g.user_player else 0.28) * ankles
			if d.intense:
				chance *= 0.4
			if randf() < chance:
				d.stumble(0.45)
				if p == g.user_player:
					g.show_banner("ANKLES!", 0.9)


## The ball is only lost to what touches it, and goes where the touch sends
## it. A swipe that meets the ball knocks it along the hand's motion; one that
## meets it in the dribbler's palm has to hit hard enough to beat their grip.
## A dribble that meets a defender's shin, knee or foot bounces off that leg.
func hand_contacts() -> void:
	var h = g.ball.holder
	if h.state == Player.State.SHOOTING or g.grace > 0.0:
		return
	var bp: Vector3 = g.ball.position
	var in_palm: bool = h.dribble_phase < 0.1 or h.dribble_phase > 0.9 or h.protecting or h.posting
	for p in g.teams[1 - h.team]:
		if p.state == Player.State.STEAL and not p.steal_hit and p.state_t > 0.04 and p.state_t < 0.34:
			var k: int = 1 if p.steal_hand > 0.0 else 0
			var a: Vector3 = p.rig.hand_prev[k]
			var b: Vector3 = p.rig.hand_world[k]
			var hit := Geom.seg_closest(bp, a, b)
			if bp.distance_to(hit) < Ball.R + HAND_R:
				p.steal_hit = true
				var nv := _bounce(g.ball.vel, p.rig.hand_vel[k].limit_length(14.0), _normal(bp, hit, p.rig.hand_vel[k]), 0.45, 0.35)
				# held in the palm, the dribbler's hand moves with the ball: the
				# hit has to change its speed by more than the grip can hold
				var grip := GRIP if in_palm else 0.0
				if (nv - g.ball.vel).length() > grip:
					_knock_loose(h, p, nv, "STRIPPED!" if in_palm else "POKED LOOSE!")
					return
		if not in_palm:
			var leg := _leg_contact(p, bp)
			if not leg.is_empty():
				var nv2 := _bounce(g.ball.vel, leg["v"], leg["n"], 0.55, 0.25)
				if OS.get_environment("LEG_DEBUG") != "":
					print("    leg %s: ball %.2f,%.2f,%.2f  def-hold %.2f  ball-def %.2f  ball-hold %.2f  phase %.2f  legv %.1f" % [leg["part"], bp.x, bp.y, bp.z, Geom.flat_dist(p.pos, h.pos), Geom.flat_dist(bp, p.pos), Geom.flat_dist(bp, h.pos), h.dribble_phase, leg["v"].length()])
					var rel := Vector3(p.pos.x - h.pos.x, 0.0, p.pos.z - h.pos.z)
					print("      hv %.1f (into %.1f) dv %.1f (into %.1f) held %.1f move '%s' cross %s side %.0f lat %.2f fwd %.2f dstate %d" % [Vector2(h.vel.x, h.vel.z).length(), h.vel.dot(rel.normalized()), Vector2(p.vel.x, p.vel.z).length(), -p.vel.dot(rel.normalized()), h.held_t, h.move_kind, h.crossing, h.dribble_side, rel.dot(h.right_vec()), rel.dot(h.forward_vec()), p.state])
				_knock_loose(h, p, nv2, "OFF THE LEG!" if leg["part"] != "foot" else "OFF THE FOOT!")
				g.ball.position = leg["at"] + leg["n"] * (Ball.R + leg["r"] + 0.005)
				return


## Contact normal from the body part to the ball centre (falls back to the
## part's motion if the centres coincide).
static func _normal(ball_p: Vector3, at: Vector3, part_v: Vector3) -> Vector3:
	var n := ball_p - at
	if n.length() > 0.001:
		return n.normalized()
	return part_v.normalized() if part_v.length() > 0.01 else Vector3.UP


## Ball off a body part much heavier than it: the speed into the surface
## comes back scaled by restitution e, the speed along it keeps (1 - mu),
## all measured against the part's own motion.
static func _bounce(ball_v: Vector3, part_v: Vector3, n: Vector3, e: float, mu: float) -> Vector3:
	var rel := ball_v - part_v
	var vn := rel.dot(n)
	if vn >= 0.0:
		# touching but already separating: the part still drags it along
		return ball_v + n * maxf(0.0, part_v.dot(n) - ball_v.dot(n))
	var rel_t := rel - n * vn
	return part_v + n * (-vn * e) + rel_t * (1.0 - mu)


## The first leg segment (thigh, shin, foot) of player p the ball overlaps,
## with the contact point, normal, the segment's velocity there and radius.
func _leg_contact(p, bp: Vector3) -> Dictionary:
	var lw: Array = p.rig.leg_world
	var lp: Array = p.rig.leg_prev
	if lw.size() < 8 or bp.y > 1.1:
		return {}
	for side in 2:
		var o := side * 4
		for sg in [[0, 1, 0.075, "thigh"], [1, 2, 0.055, "shin"], [2, 3, 0.05, "foot"]]:
			var a: Vector3 = lw[o + sg[0]]
			var b: Vector3 = lw[o + sg[1]]
			var at := Geom.seg_closest(bp, a, b)
			if bp.distance_to(at) < Ball.R + sg[2]:
				var ab := b - a
				var u := 0.0 if ab.length_squared() < 0.000001 else clampf((at - a).dot(ab) / ab.length_squared(), 0.0, 1.0)
				var was: Vector3 = (lp[o + sg[0]] as Vector3).lerp(lp[o + sg[1]], u)
				var v: Vector3 = ((at - was) / maxf(p.rig.frame_dt, 0.001)).limit_length(LIMB_MAX_V)
				return {"at": at, "n": _normal(bp, at, v), "v": v, "r": sg[2], "part": sg[3]}
	return {}


func _knock_loose(h, by, v: Vector3, text: String) -> void:
	g.ball.holder = null
	g.ball.vel = v
	g.ball.is_pass = false
	g.ball.in_shot = false
	g.ball.last_touch_team = by.team
	h.catch_cd = 0.5
	by.catch_cd = 0.12
	g.stats["steals"] = g.stats.get("steals", 0) + 1
	g.show_banner(text, 1.0)
	if g.autoplay:
		print("  loose t%d %s by %s: %s" % [h.team, h.role, by.role, text])


## A shot on its way up meets a defender's hand: it bounces off the hand,
## taking some of the hand's speed. Nothing is decided by dice.
func block_contacts() -> void:
	var bp: Vector3 = g.ball.position
	var st: int = g.ball.shot.get("team", -1)
	if st < 0:
		return
	for p in g.teams[1 - st]:
		if p.jump_y < 0.05 and bp.y > 2.2:
			continue
		for k in 2:
			var a: Vector3 = p.rig.hand_prev[k]
			var b: Vector3 = p.rig.hand_world[k]
			if Geom.seg_dist(bp, a, b) < Ball.R + HAND_R:
				var at := Geom.seg_closest(bp, a, b)
				var hv: Vector3 = p.rig.hand_vel[k]
				var nrm := _normal(bp, at, hv)
				if (g.ball.vel - hv).dot(nrm) >= 0.0:
					continue
				# on its way down above the rim with a chance to go in: goaltending
				var hoop := g.hoop_of(st)
				var goaltend: bool = g.ball.vel.y < 0.0 and bp.y > Court.RIM_H + 0.05 and Geom.flat_dist(bp, hoop) < 1.6
				g.ball.vel = _bounce(g.ball.vel, hv, nrm, 0.4, 0.3)
				g.ball.position = at + nrm * (Ball.R + HAND_R + 0.005)
				g.ball.in_shot = false
				g.ball.last_touch_team = p.team
				if goaltend:
					g.scoring.goaltend(st, p)
					return
				g.last_shot["grade"] = "BLOCKED"
				g.last_shot["chance"] = 0.0
				g.last_shot["made"] = false
				g.stats["blocks"] = g.stats.get("blocks", 0) + 1
				g.show_banner("BLOCKED!", 1.2)
				if g.autoplay:
					print("  blocked t%d by %s" % [st, p.role])
				return


func try_steal(p) -> void:
	var h = g.ball.holder
	if h == null or h.team == p.team or g.grace > 0.0:
		return
	if h.state == Player.State.SHOOTING:
		return
	var reach: float = p.rig.hand_world[1].distance_to(g.ball.position)
	if reach > 0.9 and Geom.flat_dist(p.pos, g.ball.position) > 1.0:
		return
	var chance := 0.06
	var ball_side := Vector3(g.ball.position.x - h.pos.x, 0.0, g.ball.position.z - h.pos.z)
	var me_side := Vector3(p.pos.x - h.pos.x, 0.0, p.pos.z - h.pos.z)
	if ball_side.dot(me_side) > 0.0:
		chance += 0.14          # ball exposed on the defender's side
	if h.crossing:
		chance += 0.1           # caught mid-crossover
	if p.intense:
		chance += 0.03
	if h.protecting or h.posting:
		chance *= 0.4           # ball shielded with the body
	if randf() < chance:
		g.ball.holder = null
		var poke: Vector3 = me_side.normalized() if me_side.length() > 0.01 else p.forward_vec()
		g.ball.vel = poke * 3.0 + Vector3(0.0, 1.5, 0.0)
		g.ball.is_pass = false
		g.ball.in_shot = false
		g.ball.last_touch_team = p.team
		h.catch_cd = 0.5
		g.show_banner("STEAL!", 1.0)
