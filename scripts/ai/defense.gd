extends RefCounted
## CPU defence: the zone spot or the man on the ball, intense D, closing out
## and contesting shots, and the odd reach for a steal.

const AIBrain = preload("res://scripts/ai.gd")
const Formations = preload("res://scripts/ai/formations.gd")
const Geom = preload("res://scripts/util/geom.gd")

var brain: AIBrain


func _init(owner_node: AIBrain) -> void:
	brain = owner_node


func _guard_spot(p, g, man, on_ball: bool) -> Vector3:
	var hoop: Vector3 = g.hoop_of(man.team)
	var to_hoop := Geom.flat(hoop - man.pos)
	var man_d := to_hoop.length()
	var dirh := to_hoop / maxf(man_d, 0.01)
	# on the ball: about an arm's length, more as he gets further out, so a
	# first step doesn't run straight into you
	var gap := clampf(1.05 + (man_d - 6.0) * 0.05, 0.95, 1.5) if on_ball else clampf(1.6 + man_d * 0.12, 1.6, 3.0)
	var pressure: int = g.coaching[p.team]["pressure"]
	gap *= [1.0, 0.85, 1.35][pressure]
	# play where he's going, not where he was
	var lead: Vector3 = Geom.flat(man.vel) * (0.2 if on_ball else 0.1)
	return Geom.flat(man.pos) + lead + dirh * gap


func defend(p, g, inp, m: Dictionary, dt: float) -> void:
	var holder = g.ball.holder
	var hoop: Vector3 = g.hoop_of(holder.team)
	# 2-3 zone: hold my spot; whoever's area the ball is in steps out to it
	var on_ball: bool = Formations.zone_ball_idx(p.team, g) == p.idx or g.scenario == "one_on_one"
	# a half-court defence picks the ball up around the top of the key, not
	# in the backcourt: until then everyone gets back to the zone (tight D
	# presses up the floor)
	var pick_up := 10.5 if g.coaching[p.team]["pressure"] != 1 else 16.0
	if holder.hoop_dist() > pick_up and g.scenario != "one_on_one":
		on_ball = false
	var spot := Formations.zone_spot(holder.team, p.idx, g)
	var man = holder
	if not on_ball:
		# the attacker nearest my spot is the one I'm watching
		var best_d := INF
		for o in g.teams[holder.team]:
			var d := Geom.flat_dist(o.pos, spot)
			if d < best_d:
				best_d = d
				man = o
	var target := _guard_spot(p, g, holder, true) if on_ball else spot.lerp(Geom.flat(man.pos), 0.25 if Geom.flat_dist(man.pos, spot) < 2.5 else 0.0)
	# react with a little lag so drives and crossovers can create space
	var lag := 4.5 if on_ball else 3.0
	if on_ball and Geom.flat_dist(p.pos, man.pos) < 0.9:
		lag = 12.0       # he's into your body: give ground at once
	m["guard"] = (m["guard"] as Vector3).lerp(target, 1.0 - exp(-lag * dt))
	brain.seek(p, m["guard"], inp, 0.25, 3.0, on_ball)

	# on the ball: dig in with intense D, hands up on a stationary handler
	var close_to_man := Geom.flat_dist(p.pos, man.pos) < 1.7
	if on_ball and close_to_man:
		if randf() < 0.01:
			m["intense"] = randf() < 0.5
		inp.lt = m["intense"] or man.posting
		inp.hands_up = Vector2(man.vel.x, man.vel.z).length() < 1.5 and Geom.flat_dist(man.pos, hoop) < 8.5

	# close out and contest a shot
	if holder.state == AIBrain.S_SHOOTING and not holder.shot_released:
		var d := Geom.flat_dist(p.pos, holder.pos)
		if d < 3.0 and (on_ball or d < 1.8):
			if m["contest_delay"] < 0.0:
				m["contest_delay"] = randf_range(0.12, 0.4)
			# react first, then close out
			var to_s := Geom.flat(holder.pos - p.pos)
			if to_s.length() > 0.7 and m["contest_delay"] < 0.15:
				inp.move = Vector2(to_s.x, to_s.z).normalized()
				inp.sprint = true
			m["contest_delay"] -= dt
			if m["contest_delay"] <= 0.0 and holder.state_t > 0.12:
				inp.jump_pressed = true
				m["contest_delay"] = 99.0
	else:
		m["contest_delay"] = -1.0

	# reach for the ball now and then
	m["steal_cd"] -= dt
	if on_ball and g.grace <= 0.0 and m["steal_cd"] <= 0.0 and Geom.flat_dist(p.pos, man.pos) < 1.3 and man.state == AIBrain.S_NORMAL:
		m["steal_cd"] = randf_range(1.2, 3.0)
		if randf() < 0.2:
			inp.steal_pressed = true
