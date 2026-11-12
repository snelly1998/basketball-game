extends RefCounted
## CPU offence: the ball handler's decisions (shoot, drive, pass, post up,
## call a screen, a dribble move), off-ball cuts and spacing, screens and rolls.

const AIBrain = preload("res://scripts/ai.gd")
const Formations = preload("res://scripts/ai/formations.gd")
const Court = preload("res://scripts/court.gd")
const Geom = preload("res://scripts/util/geom.gd")

var brain: AIBrain


func _init(owner_node: AIBrain) -> void:
	brain = owner_node


func _best_pass(p, g) -> Array:
	var best := -1
	var best_s := -999.0
	var best_open := 0.0
	var hoop: Vector3 = g.hoop_of(p.team)
	var side: float = g.attack_side(p.team)
	for t in g.teams[p.team]:
		if t == p:
			continue
		if g.frontcourt and t.pos.x * side < 0.6:
			continue    # back over half court would be a backcourt violation
		var open := brain.nearest_opp_dist(t, g)
		var lane := 0.0
		for o in g.teams[1 - p.team]:
			if Geom.flat_seg_dist(p.pos, t.pos, o.pos) < 0.9:
				lane += 1.0
		var dist := Geom.flat_dist(p.pos, t.pos)
		var sc := open - lane * 2.5 - maxf(0.0, dist - 9.0) * 0.4
		if Geom.flat_dist(t.pos, hoop) < 3.0:
			sc += 1.0
		if sc > best_s:
			best_s = sc
			best = t.idx
			best_open = open - lane * 2.5
	return [best, best_open]


func handler(p, g, inp, m: Dictionary, dt: float) -> void:
	var hoop: Vector3 = g.hoop_of(p.team)
	var s: float = g.attack_side(p.team)
	var d_hoop := Geom.flat_dist(p.pos, hoop)
	var near_def := brain.nearest_opp_dist(p, g)
	m["hold"] += dt

	# mid-shot: keep holding until the chosen release point on the meter
	if p.state == AIBrain.S_SHOOTING:
		if not m["rel_set"]:
			m["rel_set"] = true
			# the release lands a tick or two after the CPU lets go
			var lag: float = 1.5 / 60.0 / maxf(p.meter_time, 0.2)
			p.ai_release_at = g.GREEN_CENTER - lag + randfn(0.0, p.skill_sigma * m["spread"])
		if m["fake"]:
			# pump fake: let go before the shot commits, then go again
			inp.shoot = p.state_t < 0.06
			if p.state_t >= 0.06:
				m["fake"] = false
				m["decide"] = randf_range(0.2, 0.45)
				m["step_shot"] = randf() < 0.7
			return
		if p.tap_release:
			inp.shoot = p.shot_fill >= p.ai_release_at   # alley-oop finish: a timed tap
		else:
			inp.shoot = not p.shot_released and p.shot_fill < p.ai_release_at
		return
	m["rel_set"] = false
	if p.lane_t > 1.9:
		m["post"] = minf(m["post"], 0.01)     # three seconds: make the post move now
	if m["post"] > 0.0 and p.state == AIBrain.S_NORMAL:
		_post_up(p, g, inp, m, dt, hoop)
		return

	m["decide"] -= dt
	if m.get("step_shot", false) and m["decide"] <= 0.0:
		m["step_shot"] = false
		m["wants_shot"] = true
	if m["decide"] <= 0.0:
		m["decide"] = randf_range(0.3, 0.7)
		_handler_decide(p, g, m, d_hoop, near_def, hoop, s)
	if p.lane_t > 2.0 and p.state == AIBrain.S_NORMAL and not m["wants_shot"] and m["wants_pass"] < 0:
		# nearly three seconds in the lane: put it up or move it
		var out := _best_pass(p, g)
		if Formations.no_shot_spot(p.pos, s) and out[0] >= 0:
			m["wants_pass"] = out[0]
		else:
			m["wants_shot"] = true
	if m["drive"] and d_hoop < 2.3:
		m["drive"] = false
		if near_def > 0.9 or randf() < 0.3:
			m["wants_shot"] = true
		else:
			var kick := _best_pass(p, g)
			if kick[0] >= 0 and kick[1] > 1.6:
				m["wants_pass"] = kick[0]
			else:
				m["wants_shot"] = true
	if m["cross"] and p.state == AIBrain.S_NORMAL:
		m["cross"] = false
		inp.cross_pressed = true
	var flick: Vector3 = m["flick"]
	if flick != Vector3.ZERO and p.state == AIBrain.S_NORMAL:
		m["flick"] = Vector3.ZERO
		inp.stick_flick = Vector2(flick.x, flick.z)
	if m["call_screen"] > 0.0:
		m["call_screen"] -= dt
		inp.screen = true
	# use a set screen: drive off the screener's shoulder
	var scr = g.screener_for(p.team)
	if scr != null and scr.screen_set and not m["drive"]:
		var past: Vector3 = Geom.flat(scr.pos) + Geom.flat(hoop - scr.pos).normalized() * 1.2 + Geom.flat(scr.pos - p.pos).normalized() * 1.0
		m["target"] = past
		m["drive"] = true

	if m["wants_shot"] and p.state == AIBrain.S_NORMAL and Formations.no_shot_spot(p.pos + p.vel * 0.2, s):
		# no shot from behind the glass or round the baseline: kick it out, or
		# step back out in front of the rim first
		m["bad_spot_t"] += dt
		var kick_out := _best_pass(p, g)
		if kick_out[0] >= 0 and (kick_out[1] > 1.2 or m["bad_spot_t"] > 0.8 or g.shot_clock < 2.0 or p.lane_t > 2.2):
			m["wants_shot"] = false
			m["wants_pass"] = kick_out[0]
		else:
			brain.seek(p, Formations.shot_spot(p.pos, s), inp, 0.3, 3.0)
			return
	else:
		m["bad_spot_t"] = 0.0
	if m["wants_shot"] and p.state == AIBrain.S_NORMAL:
		m["wants_shot"] = false
		m["drive"] = false
		m["hold"] = 0.0
		# CPU timing: aim for the green with some spread, worse when contested
		m["spread"] = 1.0 + 0.5 * clampf(1.5 - near_def, 0.0, 1.0)
		# sometimes sell a pump fake first when a defender is close
		m["fake"] = near_def < 1.3 and d_hoop < 7.5 and randf() < 0.14
		inp.shoot = true
		# attack the rim at full speed: wings and bigs throw it down
		inp.sprint = d_hoop < 3.0 and (p.idx >= 2 or randf() < 0.3) and Vector2(p.vel.x, p.vel.z).length() > 3.5
		inp.move = Vector2(hoop.x - p.pos.x, hoop.z - p.pos.z).normalized() if inp.sprint else Vector2.ZERO
		return
	if m["alley"] and p.state == AIBrain.S_NORMAL:
		m["alley"] = false
		inp.pass_pressed = true
		inp.pass_kind = "alley"
		m["hold"] = 0.0
		return
	if m["wants_pass"] >= 0 and p.state == AIBrain.S_NORMAL:
		inp.pass_pressed = true
		inp.pass_target = m["wants_pass"]
		inp.pass_kind = _pass_kind(p, g, g.teams[p.team][m["wants_pass"]])
		m["wants_pass"] = -1
		m["hold"] = 0.0
		return
	brain.seek(p, m["target"], inp, 0.4, 3.0)
	inp.sprint = d_hoop > 10.0 or m["drive"]


func _handler_decide(p, g, m: Dictionary, d_hoop: float, near_def: float, hoop: Vector3, s: float) -> void:
	m["drive"] = false
	if d_hoop > 9.5:
		# bring it up the floor to the top of the key
		m["target"] = Vector3(hoop.x - s * 7.6, 0.0, randf_range(-2.5, 2.5))
		if near_def < 0.9 and randf() < 0.3:
			var bp := _best_pass(p, g)
			if bp[0] >= 0 and bp[1] > 2.0:
				m["wants_pass"] = bp[0]
		return
	if Formations.no_shot_spot(p.pos, s):
		# round the back of the rim: get back out in front, or swing it
		var bp0 := _best_pass(p, g)
		if bp0[0] >= 0 and bp0[1] > 1.6 and randf() < 0.5:
			m["wants_pass"] = bp0[0]
		else:
			m["target"] = Formations.shot_spot(p.pos, s)
			m["drive"] = true
		return
	var focus: int = g.coaching[p.team]["focus"]
	var range_ok := d_hoop < (7.9 if p.is_shooter else 5.2)
	# alley-oop to a cutter or roller with a step on his man
	var ar = g.alley_receiver(p)
	if ar != null and Geom.flat_dist(ar.pos, hoop) < 6.0 and (ar.roll_t > 0.0 or brain.memory(ar)["cutting"] > 0.0) \
			and brain.nearest_opp_dist(ar, g) > 1.2 and randf() < 0.35:
		m["alley"] = true
		return
	# bigs back down in the post
	if p.is_big() and d_hoop < 5.5 and d_hoop > 2.2 and near_def < 1.8 and randf() < 0.4:
		m["post"] = randf_range(1.2, 2.6)
		m["post_move"] = ["shoot", "shoot", "spin", "face", "kick", "drop"][randi() % 6]
		m["aggr"] = randf() < 0.5
		return
	if d_hoop < 2.4 and (near_def > 1.1 or randf() < 0.25):
		m["wants_shot"] = true
		return
	if g.shot_clock < 3.0:
		m["wants_shot"] = true
		return
	if near_def > 1.6 and range_ok and randf() < 0.55:
		m["wants_shot"] = true
		return
	if near_def > 1.05 and range_ok and d_hoop > 4.0 and randf() < 0.22:
		m["wants_shot"] = true      # pull-up over a soft contest
		return
	var bp2 := _best_pass(p, g)
	if bp2[0] >= 0 and bp2[1] > 2.3 and randf() < 0.35 + m["hold"] * 0.1:
		m["wants_pass"] = bp2[0]
		return
	if near_def < 1.6 and d_hoop < 10.0 and g.screener_for(p.team) == null and randf() < 0.12:
		m["call_screen"] = randf_range(1.5, 2.5)
		return
	if near_def < 1.4 and randf() < 0.3:
		# a dribble move to shake the defender: pick a pro-stick direction
		var choices := [p.right_vec() * -p.dribble_side, p.right_vec() * p.dribble_side, -p.forward_vec(),
			(-p.forward_vec() - p.right_vec() * p.dribble_side).normalized(), p.forward_vec()]
		var pick: int = randi() % choices.size()
		m["flick"] = choices[pick]
		m["drive"] = randf() < 0.6 and pick != 2
		if pick == 2 and range_ok:
			m["decide"] = 0.35      # stepback, then let it fly
			m["step_shot"] = true
		m["target"] = Vector3(hoop.x - s * 1.4, 0.0, randf_range(-1.5, 1.5))
		return
	if near_def < 2.5 and randf() < (0.55 if focus == 1 else 0.35):
		m["drive"] = true
		m["cross"] = randf() < 0.5
		m["target"] = Vector3(hoop.x - s * 1.4, 0.0, randf_range(-1.5, 1.5))
		return
	# probe around the current spot
	var base := Formations.spot_for(p.team, p.idx, g)
	var t: Vector3 = Geom.flat(p.pos).lerp(base, 0.3) + Vector3(randf_range(-1.8, 1.8), 0.0, randf_range(-1.8, 1.8))
	t.x = clampf(t.x, -Court.HALF_L + 1.0, Court.HALF_L - 1.0)
	t.z = clampf(t.z, -Court.HALF_W + 0.6, Court.HALF_W - 0.6)
	m["target"] = Formations.in_front(t, s)


## Lob or bounce it when a defender sits in the passing lane.
func _pass_kind(p, g, t) -> String:
	var lane := false
	for o in g.teams[1 - p.team]:
		if Geom.flat_seg_dist(p.pos, t.pos, o.pos) < 0.9:
			lane = true
	var dist := Geom.flat_dist(p.pos, t.pos)
	if lane and dist > 5.0:
		return "lob"
	if lane or (dist < 6.0 and randf() < 0.25):
		return "bounce"
	return "chest"


## Backing down in the post (LT), then a post move.
func _post_up(p, g, inp, m: Dictionary, dt: float, hoop: Vector3) -> void:
	m["post"] -= dt
	inp.lt = true
	var to_h := Geom.flat(hoop - p.pos).normalized()
	inp.move = Vector2(to_h.x, to_h.z) * 0.8
	inp.sprint = m.get("aggr", false)
	if m["post"] > 0.0 and p.hoop_dist() > 2.0:
		return
	m["post"] = 0.0
	m["decide"] = randf_range(0.3, 0.6)
	var bad_spot := Formations.no_shot_spot(p.pos, signf(hoop.x))
	if bad_spot and m["post_move"] in ["shoot", "drop"]:
		m["post_move"] = "spin"
	match m["post_move"]:
		"shoot":
			m["spread"] = 1.2
			inp.move = Vector2.ZERO
			inp.shoot = true
		"drop":
			m["spread"] = 1.1
			inp.shoot = true            # left stick at the rim: drop step
		"spin":
			inp.stick_spin = true
			m["drive"] = true
			m["target"] = Geom.flat(hoop) - Vector3(g.attack_side(p.team) * 1.4, 0.0, 0.0)
		"face":
			inp.stick_flick = Vector2(to_h.x, to_h.z)
			m["step_shot"] = randf() < 0.5
		"kick":
			var bp := _best_pass(p, g)
			if bp[0] >= 0:
				m["wants_pass"] = bp[0]
			elif not bad_spot:
				inp.shoot = true


## Running onto an alley-oop lob: get to the spot and go up for it.
func alley_run(p, inp) -> void:
	brain.seek(p, p.alley_spot, inp, 0.1, 0.5)
	inp.sprint = true
	if p.alley_t < 0.62 and Geom.flat_dist(p.pos, p.alley_spot) < 1.4:
		inp.jump_pressed = true


func off_ball(p, g, inp, m: Dictionary, dt: float) -> void:
	var hoop: Vector3 = g.hoop_of(p.team)
	var s: float = g.attack_side(p.team)
	var handler = g.ball.holder
	var spot := Formations.spot_for(p.team, p.idx, g)
	if m["cutting"] > 0.0 and p.lane_t > 1.8:
		m["cutting"] = 0.0      # three seconds: clear out
	if m["cutting"] > 0.0:
		m["cutting"] -= dt
		brain.seek(p, m["cut_target"], inp, 0.3, 2.0)
		inp.sprint = true
		return
	m["cut"] -= dt
	if m["cut"] <= 0.0:
		m["cut"] = randf_range(3.5, 7.0)
		m["drift"] = Vector3(randf_range(-0.8, 0.8), 0.0, randf_range(-0.8, 0.8))
		var focus: int = g.coaching[p.team]["focus"]
		var cut_p: float = [0.45, 0.65, 0.25][focus]
		if randf() < cut_p and Geom.flat_dist(handler.pos, hoop) < 9.0:
			m["cutting"] = 1.8
			m["cut_target"] = Vector3(hoop.x - s * 1.2, 0.0, randf_range(-1.0, 1.0))
	if g.coaching[p.team]["focus"] == 2 and p.idx < 4:
		spot = Geom.flat(hoop).lerp(spot, 1.12)       # spread the floor
		spot.z = clampf(spot.z, -Court.HALF_W + 0.4, Court.HALF_W - 0.4)
	# spacing: don't crowd the ball
	if Geom.flat_dist(spot, handler.pos) < 2.6:
		spot += Geom.flat(spot - handler.pos).normalized() * 2.2
	spot = Formations.in_front(spot + m["drift"], s)
	if Formations.in_lane(spot, s) and p.lane_t > 1.2:
		spot = Formations.lane_exit(p.pos, s)
	brain.seek(p, spot, inp, 0.4, 4.0)


func screener(p, g, inp, holder) -> void:
	var hoop: Vector3 = g.hoop_of(p.team)
	if p.roll_t > 0.0 and p.screen_t <= 0.0:
		# pick and roll: dive to the rim
		brain.seek(p, Vector3(hoop.x - g.attack_side(p.team) * 1.4, 0.0, 0.4), inp, 0.3, 1.0)
		inp.sprint = true
		return
	if p.screen_set:
		return
	var defender = g.teams[1 - p.team][holder.idx]
	var d_to_h := Geom.flat(holder.pos - defender.pos)
	if d_to_h.length() < 0.01:
		d_to_h = Geom.flat(hoop - defender.pos)
	var n := d_to_h.normalized()
	var lat := Vector3(-n.z, 0.0, n.x)
	if lat.dot(Geom.flat(p.pos - defender.pos)) < 0.0:
		lat = -lat
	var spot: Vector3 = Geom.flat(defender.pos) + lat * 0.62 + n * 0.1
	if Geom.flat_dist(p.pos, spot) < 0.35:
		p.screen_set = true
		p.screen_spot = p.pos
		return
	brain.seek(p, spot, inp, 0.1, 1.5)
