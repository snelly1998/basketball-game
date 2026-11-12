extends RefCounted
## Who has the ball: catches and rebounds, changes of possession, dead balls
## and throw-ins (the inbounder can only pass, 5 seconds to do it).

const Game = preload("res://scripts/game.gd")
const Ball = preload("res://scripts/ball.gd")
const Court = preload("res://scripts/court.gd")
const Player = preload("res://scripts/player.gd")
const Geom = preload("res://scripts/util/geom.gd")

var g: Game


func _init(owner_node: Game) -> void:
	g = owner_node


func _change_possession(team: int) -> void:
	g.offense = team
	g.shot_clock = Game.SHOT_CLOCK
	g.frontcourt = false
	g.count8_on = true
	g.count_8 = 0.0
	for p in g.players:
		p.clear_screen()
		p.lane_t = 0.0
	if g.user_player != null and team != g.human_team:
		g.user_player = g.closest_to_ball(g.human_team)


func _grab(p) -> void:
	var was_pass: bool = g.ball.is_pass
	var off_rim: bool = g.ball.rim_touched
	if was_pass:
		g.stats["passes_caught"] = g.stats.get("passes_caught", 0) + 1
	var from_team: int = g.ball.last_touch_team
	g.inbound_pass = false
	g.ball.holder = p
	g.ball.in_shot = false
	g.ball.is_pass = false
	g.ball.vel = Vector3.ZERO
	g.ball.last_touch_team = p.team
	g.ball.rim_touched = false
	p.from_pass = was_pass
	p.on_catch(g.ball.position)
	if p.team != g.offense:
		_change_possession(p.team)
		if was_pass and from_team != p.team:
			g.show_banner("INTERCEPTED", 1.2)
		elif off_rim:
			g.show_banner("REBOUND", 0.9)
	elif off_rim:
		g.shot_clock = maxf(g.shot_clock, 14.0)
		g.show_banner("OFFENSIVE REBOUND", 0.9)


func check_catches() -> void:
	for p in g.players:
		p.catch_target = Vector3.INF
	if g.ball.prev_pos.distance_to(g.ball.position) > 0.6:
		g.ball.prev_pos = g.ball.position     # just let go of: nothing to sweep yet
	if g.ball.in_shot and not g.ball.rim_touched:
		# a shot on its way up can't be caught; only once it drops off the rim area
		if not (g.ball.vel.y < 0.0 and g.ball.position.y < 2.4):
			g.ball.prev_pos = g.ball.position
			return
	# whoever the ball is coming to reaches for it; it's theirs once it's in
	# their hands (or trapped against the chest), never snatched from a distance
	var best = null
	var best_d := 999.0
	for p in g.players:
		if p.catch_cd > 0.0 or p.state == Player.State.SHOOTING:
			continue
		var dxz := Geom.flat_dist(g.ball.position, p.pos)
		var reach: float = 2.3 * p.size * lerpf(1.0, p.rig.arm_k, 0.4) + p.jump_y + (0.25 if p.state == Player.State.CONTEST else 0.0)
		var grab_r: float = 0.9 if p.alley_t > 0.0 else 0.65
		var mine: bool = g.ball.is_pass and g.ball.pass_to == p
		# where the ball's path comes closest to his chest: that's where the
		# hands go to take it
		var chest_pt: Vector3 = p.pos + p.vel * 0.1 + Vector3(0.0, 1.15 * p.size + p.jump_y, 0.0)
		var v2: float = maxf(g.ball.vel.length_squared(), 0.01)
		var tt := clampf((chest_pt - g.ball.position).dot(g.ball.vel) / v2, 0.0, 0.6 if mine else 0.25)
		var meet: Vector3 = g.ball.position + g.ball.vel * tt + Vector3(0.0, -4.9 * tt * tt, 0.0)
		if mine and dxz < 9.0:
			# the man it's thrown to gets his hands up for it as soon as it's coming
			p.catch_target = meet
		if dxz > grab_r + 0.9 or g.ball.position.y > reach + 0.6:
			continue
		p.catch_target = meet
		# swept: a fast pass covers a fifth of a metre a tick
		var in_hand := 9.0
		for h in p.rig.hand_world:
			var c := Geometry3D.get_closest_point_to_segment(h, g.ball.prev_pos, g.ball.position)
			in_hand = minf(in_hand, h.distance_to(c))
		var chest: Vector3 = p.global_position + Vector3(0.0, (1.25 + p.jump_y / p.size) * p.size, 0.0)
		# a ball on or near the floor is scooped up from right at his feet
		var held: bool = in_hand < Ball.R + 0.1 or g.ball.position.distance_to(chest) < 0.3 * p.size \
			or (g.ball.position.y < 0.6 and dxz < 0.45)
		if not held or dxz > grab_r or g.ball.position.y > reach:
			continue
		if g.ball.is_pass and p.team != g.ball.pass_team:
			if g.ball.interception_rolls.has(p):
				continue
			g.ball.interception_rolls[p] = true
			if randf() > g.ball.intercept_p:
				continue
		if dxz < best_d:
			best_d = dxz
			best = p
	g.ball.prev_pos = g.ball.position
	if best != null:
		_grab(best)


func dead_ball(team: int, spot: Vector3, delay: float, text: String) -> void:
	g.phase = "dead"
	g.inbound_pass = false
	g.inbounder = null
	g.phase_t = delay
	g.next_inbound = {"team": team, "spot": spot}
	if text != "":
		g.show_banner(text, delay + 0.4)
	if g.ball.holder != null:
		var h = g.ball.holder
		g.ball.holder = null
		g.ball.vel = Vector3(0.0, 1.5, 0.0) + h.vel * 0.3
	g.ball.in_shot = false


func inbound(team: int, spot: Vector3, from_oob := false) -> void:
	g.phase = "live"
	g.offense = team
	for p in g.players:
		p.clear_screen()
		p.lane_t = 0.0
	g.shot_clock = Game.SHOT_CLOCK
	g.frontcourt = false
	g.count_8 = 0.0
	g.inbounder = null
	if from_oob:
		spot = _oob_spot(spot)
	g.count8_on = spot.x * g.attack_side(team) < 0.0
	var best = null
	var best_d := 999.0
	for p in g.teams[team]:
		var d := Geom.flat_dist(p.pos, spot)
		if d < best_d:
			best_d = d
			best = p
	best.pos = spot
	best.vel = Vector3.ZERO
	best.jump_y = 0.0
	best.vy = 0.0
	best.facing = atan2(float(g.attack_side(team)), 0.0)
	if from_oob:
		# face into the court to throw it in
		var into := Vector3(-spot.x * 0.4, 0.0, -spot.z)
		if absf(spot.z) <= Court.HALF_W:
			into = Vector3(-signf(spot.x), 0.0, -spot.z * 0.1)
		best.facing = atan2(into.x, into.z)
		g.inbounder = best
		g.inbound_spot = spot
		g.inbound_t = 0.0
	best.state = Player.State.NORMAL
	best.sync_transform()
	g.ball.holder = best
	g.ball.in_shot = false
	g.ball.is_pass = false
	g.ball.rim_touched = false
	g.ball.last_touch_team = team
	best.from_pass = false
	best.on_catch(best.global_transform * Vector3(0.3, 1.0, 0.3))
	g.grace = 99.0 if from_oob else 1.5
	if g.user_player != null:
		g.user_player = best if team == g.human_team else g.closest_to_ball(g.human_team)


## Where the ball is thrown in from: just outside the nearest line to where
## it went dead (behind the baseline, clear of the stanchion, or the sideline).
func _oob_spot(spot: Vector3) -> Vector3:
	if absf(spot.x) > Court.HALF_L - 1.2:
		var z := clampf(spot.z, -Court.HALF_W + 0.6, Court.HALF_W - 0.6)
		if absf(z) < 1.6:
			z = 1.6 * (signf(z) if z != 0.0 else 1.0)
		return Vector3(signf(spot.x) * (Court.HALF_L + 0.45), 0.0, z)
	var sz := signf(spot.z) if spot.z != 0.0 else 1.0
	return Vector3(clampf(spot.x, -Court.HALF_L + 1.0, Court.HALF_L - 1.0), 0.0, sz * (Court.HALF_W + 0.45))


## The inbounder can only pass: no stepping, dribbling or shooting. The CPU
## throws it in once a teammate gets open (or before the 5 seconds run out).
func inbound_inputs(inputs: Dictionary, dt: float) -> void:
	if g.inbounder == null:
		return
	if g.ball.holder != g.inbounder:
		g.inbounder = null
		g.inbound_pass = g.ball.holder == null
		g.grace = 0.6
		return
	g.inbound_t += dt
	var inp = inputs[g.inbounder]
	inp.move = Vector2.ZERO
	inp.sprint = false
	inp.shoot = false
	inp.shot_stick = Vector2.ZERO
	inp.stick_flick = Vector2.ZERO
	inp.stick_spin = false
	inp.lt = false
	inp.cross_pressed = false
	inp.screen = false
	if inp.pass_pressed:
		inp.pass_kind = "chest"
	var cpu: bool = g.autoplay or g.inbounder != g.user_player
	if cpu and g.inbound_t > 0.9:
		# a short throw to the most open teammate close by; never a long bomb
		var best = null
		var best_open := -1.0
		for t in g.teams[g.inbounder.team]:
			if t == g.inbounder or Geom.flat_dist(t.pos, g.inbounder.pos) > 8.0 or g.ai.inbound_role(t, g) < 0:
				continue
			if Vector2(t.vel.x, t.vel.z).length() > 2.0 and g.inbound_t < 3.5:
				continue    # wait for him to come back and show his hands
			var open: float = g.ai.nearest_opp_dist(t, g)
			if open > best_open:
				best_open = open
				best = t
		inp.pass_pressed = false
		if best != null and (best_open > 1.3 or g.inbound_t > 2.6):
			inp.pass_pressed = true
			inp.pass_target = best.idx
			inp.pass_kind = "chest"
	if g.inbound_t >= 5.0:
		var team: int = 1 - g.inbounder.team
		var spot := g.inbound_spot
		g.inbounder = null
		dead_ball(team, spot, 1.0, "5 SECOND VIOLATION")


func reset_positions(team_with_ball: int) -> void:
	var s := float(g.attack_side(team_with_ball))
	for p in g.players:
		var i: int = p.idx
		if p.team == team_with_ball:
			p.pos = Vector3(-s * (1.5 + i * 0.7), 0.0, (i - 2) * 2.8)
		else:
			p.pos = Vector3(s * (3.0 + i * 0.6), 0.0, (i - 2) * 2.8)
		p.vel = Vector3.ZERO
		p.jump_y = 0.0
		p.vy = 0.0
		p.state = Player.State.NORMAL
		p.facing = atan2(s if p.team == team_with_ball else -s, 0.0)
		p.sync_transform()
