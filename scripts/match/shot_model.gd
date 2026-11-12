extends RefCounted
## The shot model: meter timing against the green window, the defenders'
## hands on the ball at release, distance, and where the ball goes.

const Game = preload("res://scripts/game.gd")
const Court = preload("res://scripts/court.gd")
const Geom = preload("res://scripts/util/geom.gd")

## Jump shots that the feet under you matter for (not finishes or hooks).
const PULL_UPS := ["JUMPER", "RHYTHM SHOT", "FADEAWAY", "SPIN JUMPER"]

var g: Game


func _init(owner_node: Game) -> void:
	g = owner_node


func on_shot_start(_p) -> void:
	g.live_contest = 0.0
	# a shot ends the backcourt rules for this trip: an offensive rebound
	# can be taken anywhere
	g.frontcourt = false
	g.count8_on = false


## Returns [contest 0..1, closest defender]. Contest comes from the nearest
## defender hand to the ball at release; low hands and hands behind the shooter
## count for less.
func contest_at(shooter, ball_pos: Vector3) -> Array:
	var hoop := g.hoop_of(shooter.team)
	var to_hoop := Vector3(hoop.x - ball_pos.x, 0.0, hoop.z - ball_pos.z).normalized()
	var best := 0.0
	var who = null
	for d in g.teams[1 - shooter.team]:
		for h in d.rig.hand_world:
			var dist: float = h.distance_to(ball_pos)
			var c := clampf(1.0 - (dist - 0.2) / 0.9, 0.0, 1.0)
			var below: float = ball_pos.y - h.y
			if below > 0.2:
				c *= clampf(1.0 - (below - 0.2) / 0.8, 0.15, 1.0)
			var to_hand := Vector3(h.x - ball_pos.x, 0.0, h.z - ball_pos.z)
			if to_hand.dot(to_hoop) < -0.15:
				c *= 0.5
			if c > best:
				best = c
				who = d
	return [best, who]


static func contest_label(c: float) -> String:
	if c < 0.12:
		return "WIDE OPEN"
	if c < 0.4:
		return "LIGHTLY CONTESTED"
	if c < 0.7:
		return "CONTESTED"
	return "SMOTHERED"


## Half-width of the green window in meter units. Tighter when contested and
## when shooting from well beyond the arc.
func green_half_width(p, contest: float) -> float:
	var dist := Geom.flat_dist(p.pos, g.hoop_of(p.team))
	var sp: Dictionary = p.shot_params()
	var hw: float = sp["hw"]
	hw *= 1.0 - 0.5 * contest * sp["contest"]
	hw *= 1.0 - 0.3 * p.shot_contact
	var cj: Dictionary = p.custom_jumper()
	if not cj.is_empty():
		hw *= cj["hw_k"]          # a created jumper: quicker shots, smaller window
	if dist > 7.6:
		hw *= clampf(1.0 - (dist - 7.6) * 0.2, 0.3, 1.0)
	# tired legs: a shorter, shakier shot
	hw *= p.stamina.release_mult()
	if p.shot_type in PULL_UPS:
		# set feet off a pass is the easiest jumper there is; pulling up off a
		# hard run with the body still going is the hardest
		if p.shot_cas:
			hw *= 1.12
		hw *= 1.0 - 0.2 * clampf((p.shot_speed - 3.0) / 3.0, 0.0, 1.0)
	return hw


static func _range_mult(dist: float) -> float:
	if dist < 2.5:
		return 1.0
	if dist < 7.3:
		return lerpf(0.96, 0.88, (dist - 2.5) / 4.8)
	return maxf(0.03, 0.88 - (dist - 7.3) * 0.14)


func release_shot(p, fill: float) -> void:
	var start: Vector3 = p.held_ball_world()
	var side := g.attack_side(p.team)
	var hoop := g.hoop_of(p.team)
	var dist := Geom.flat_dist(p.pos, hoop)
	var three := g.is_three_point(p.pos, side)
	var sp: Dictionary = p.shot_params()
	var kind: String = p.shot_type
	var close: bool = sp["close"]
	var cres := contest_at(p, start)
	var contest: float = cres[0]
	var blocker = cres[1]
	# how much the contest bites depends on the shot: fades, hooks, floaters
	# and dunks are harder to bother than a set jumper
	var contact: float = p.shot_contact
	var cj: Dictionary = p.custom_jumper()
	var ck: float = cj["contest_k"] if not cj.is_empty() else 1.0     # a higher release is harder to bother
	var eff: float = clampf(contest * sp["contest"] * ck + contact * 0.45, 0.0, 1.0)
	var hw := green_half_width(p, contest)
	var diff := fill - Game.GREEN_CENTER
	var ad := absf(diff)

	var grade := ""
	var timing := 1.0
	if ad <= hw:
		grade = "GREEN"
	elif ad <= hw + 0.07:
		grade = "SLIGHTLY EARLY" if diff < 0.0 else "SLIGHTLY LATE"
		timing = 0.65 if close else 0.55
	elif ad <= hw + 0.17:
		grade = "EARLY" if diff < 0.0 else "LATE"
		timing = 0.45 if close else 0.28
	else:
		grade = "VERY EARLY" if diff < 0.0 else "VERY LATE"
		timing = 0.25 if close else 0.08

	var range_m := _range_mult(dist)
	if kind in ["FLOATER", "HOOK", "POST HOOK"]:
		range_m = 0.9
	elif kind in ["FADEAWAY", "POST FADE", "POST HOP"]:
		range_m *= 0.92
	elif kind == "SPIN JUMPER":
		range_m *= 0.95
	var make_p := 0.0
	if grade == "GREEN":
		make_p = 1.0 - 0.6 * pow(eff, 1.3)
		if dist > 8.0:
			make_p *= range_m / 0.88
	else:
		make_p = timing * range_m * (1.0 - 0.75 * pow(eff, 1.2))
	make_p = clampf(make_p, 0.0, 1.0)
	var free_throw := kind == "FREE THROW"
	if free_throw:
		# nobody contesting, from 4.2 m: timing is everything
		three = false
		contest = 0.0
		make_p = {"GREEN": 0.92}.get(grade, 0.72 if grade.begins_with("SLIGHTLY") else (0.15 if grade.begins_with("VERY") else 0.45))

	g.ball.holder = null
	g.ball.position = start
	g.ball.last_touch_team = p.team
	g.ball.in_shot = true
	g.ball.rim_touched = false
	g.ball.is_pass = false
	g.ball.shot = {"team": p.team, "points": 1 if free_throw else (3 if three else 2), "shooter": p, "type": kind, "bumped": contact > 0.3}
	p.catch_cd = 0.6
	if not free_throw:
		g.stats["fga"][p.team] += 1
	if grade == "GREEN" and p == g.user_player:
		g.stats["greens"] += 1

	g.last_shot = {
		"team": p.team, "grade": grade, "contest": contest, "label": contest_label(contest),
		"chance": make_p, "fill": fill, "hw": hw, "t": 0.0, "shooter": p,
		"user": p == g.user_player, "points": 1 if free_throw else (3 if three else 2), "type": kind,
		"bumped": contact > 0.15, "cas": p.shot_cas, "energy": p.energy,
	}

	if g.autoplay:
		print("  @%.2f shot t%d %s %s d=%.1f fill=%.2f/%.2f %s c=%.2f hit=%.2f p=%.2f" % [g.sim_time, p.team, p.role, kind, dist, fill, p.ai_release_at, grade, contest, contact, make_p])

	var made := randf() < make_p
	g.last_shot["made"] = made

	var target := hoop
	if not made:
		var to_shooter := Vector3(start.x - hoop.x, 0.0, start.z - hoop.z).normalized()
		var lat := Vector3(-to_shooter.z, 0.0, to_shooter.x)
		var off := Vector3.ZERO
		match randi() % 4:
			0: off = to_shooter * randf_range(0.2, 0.27)                         # front rim
			1: off = -to_shooter * randf_range(0.22, 0.3)                        # back rim
			2: off = lat * randf_range(0.2, 0.28) * (1.0 if randf() < 0.5 else -1.0)
			_: off = to_shooter * randf_range(-0.22, 0.22) + lat * randf_range(-0.22, 0.22)
		if grade.begins_with("VERY") and randf() < 0.4:
			off = to_shooter * randf_range(-0.9, 0.6) + lat * randf_range(-0.4, 0.4)   # airball
		target = hoop + off
	var apex := maxf(start.y, Court.RIM_H)
	match kind:
		"DUNK", "POST DUNK", "ALLEY-OOP":
			apex = maxf(start.y + 0.05, Court.RIM_H + 0.2)
		"LAYUP", "HOP LAYUP", "POST LAYUP", "DROP STEP", "STEP THROUGH":
			apex += 0.55
		"FLOATER":
			apex += 2.0 + dist * 0.05
		"HOOK", "POST HOOK":
			apex += 1.4
		_:
			apex += 1.0 + dist * 0.1
	g.ball.vel = Geom.launch_velocity(start, target, apex)
	# backspin off the fingertips (about 2.5 turns a second on a jumper), which
	# the physics engine turns into a soft touch on the rim and the glass
	var spin_rate: float = {"DUNK": 0.0, "POST DUNK": 0.0, "ALLEY-OOP": 0.0, "LAYUP": 8.0, "HOP LAYUP": 8.0,
		"POST LAYUP": 8.0, "DROP STEP": 6.0, "STEP THROUGH": 8.0, "HOOK": 10.0, "POST HOOK": 10.0}.get(kind, 16.0)
	var flat_v := Vector3(g.ball.vel.x, 0.0, g.ball.vel.z)
	if flat_v.length() > 0.1:
		g.ball.spin = flat_v.normalized().cross(Vector3.UP) * spin_rate
