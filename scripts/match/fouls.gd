extends RefCounted
## Fouls and free throws: shooting fouls and charges decided by the bodies,
## the and-one, and the trip to the line.

const Game = preload("res://scripts/game.gd")
const Court = preload("res://scripts/court.gd")
const Player = preload("res://scripts/player.gd")
const Geom = preload("res://scripts/util/geom.gd")

var g: Game


func _init(owner_node: Game) -> void:
	g = owner_node


## A body running or jumping into a shooter from any side. The bodies hit:
## the shooter is knocked along the push (out of the air if it's hard) and the
## defender who caused it is called for the foul. A defender who jumps
## straight up keeps his verticality; one who flies in sideways or runs
## through the shooter fouls him. A driver who runs over a defender already
## set outside the restricted area is the one called (a charge).
## n points from the shooter toward the other body.
func shooting_contact(shooter, other, n: Vector3) -> bool:
	if not g.phase_is_live() or not g.foul_shot.is_empty() or not g.ft.is_empty():
		return false
	if shooter.team == other.team or shooter.state != Player.State.SHOOTING:
		return false
	if shooter.shot_type == "FREE THROW":
		return false
	# the act of shooting: the gather, the release, and the landing after it
	if shooter.shot_released and shooter.on_ground() and shooter.state_t - shooter.release_t > 0.1:
		return false
	var def_into: float = maxf(-other.vel.dot(n), 0.0)       # the other body coming at the shooter
	var sh_into: float = maxf(shooter.vel.dot(n), 0.0)       # the shooter going into him
	var def_flat := Vector2(other.vel.x, other.vel.z).length()
	var def_air: bool = other.jump_y > 0.12
	var hit := def_into + sh_into
	var defender_foul := false
	if def_air and def_into > 1.1:
		defender_foul = true          # flew in sideways instead of going straight up
	elif def_into > 1.7 and def_into >= sh_into * 0.6:
		defender_foul = true          # ran through him
	var charge := false
	if not defender_foul and not shooter.shot_released and shooter.shot_params()["close"] \
			and sh_into > 2.6 and not def_air and def_flat < 0.7 \
			and Geom.flat_dist(other.pos, g.hoop_of(shooter.team)) > 1.25:
		charge = true
	if not defender_foul and not charge:
		return false
	var strength := clampf(hit / 5.0, 0.2, 1.0)
	# both bodies take the hit; the lighter one moves more
	var ms: float = pow(shooter.size, 3.0)
	var mo: float = pow(other.size, 3.0)
	shooter.knock(-n, strength * 2.0 * mo / (ms + mo))
	other.knock(n, strength * 2.0 * ms / (ms + mo) * 0.6)
	shooter.contact_cd = 0.8
	other.contact_cd = 0.8
	g.sfx.bounce(0.6)
	if charge:
		_call_foul(shooter, "OFFENSIVE FOUL")
		if g.autoplay:
			print("  charge t%d %s into %s %.1f m/s" % [shooter.team, shooter.role, other.role, sh_into])
		g.possession.dead_ball(other.team, _sideline_spot(shooter.pos), 1.6, "")
		return true
	_call_foul(other, "SHOOTING FOUL")
	g.foul_shot = {"shooter": shooter, "by": other, "t": 0.0}
	if not shooter.shot_released:
		shooter.shot_contact = clampf(shooter.shot_contact + 0.5 * strength + 0.2, 0.0, 1.0)
	if g.autoplay:
		print("  shooting foul on t%d %s (%s) %.1f m/s into the shooter, shooter %.1f m/s" % [other.team, other.role, "in the air" if def_air else "on the floor", def_into, sh_into])
	return true


func _call_foul(by, kind: String) -> void:
	g.personal_fouls[by] = int(g.personal_fouls.get(by, 0)) + 1
	g.team_fouls[by.team] += 1
	g.stats["fouls"] = g.stats.get("fouls", 0) + 1
	g.show_banner("%s  ·  %s %s (%d)" % [kind, Game.TEAM_NAMES[by.team], by.role, g.personal_fouls[by]], 1.8)


func _sideline_spot(at: Vector3) -> Vector3:
	return Vector3(clampf(at.x, -Court.HALF_L + 1.0, Court.HALF_L - 1.0), 0.0, Court.HALF_W * (signf(at.z) if at.z != 0.0 else 1.0))


## A shooting foul waits for the shot: made, it's an and-one; missed (or
## never got off), the shooter goes to the line for what the shot was worth.
func update_foul_shot(dt: float) -> void:
	if g.foul_shot.is_empty() or not g.phase_is_live():
		return
	g.foul_shot["t"] += dt
	var sh = g.foul_shot["shooter"]
	var pts := 3 if g.is_three_point(sh.pos, g.attack_side(sh.team)) else 2
	if not sh.shot_released:
		if sh.state != Player.State.SHOOTING or g.ball.holder != sh:
			start_free_throws(sh, pts, 1.2)     # stripped or the shot never came
		return
	var shot_pts: int = int(g.last_shot.get("points", pts)) if g.last_shot.get("shooter") == sh else pts
	var done: bool = g.ball.holder != null or (g.ball.rim_touched and g.ball.vel.y < 0.0 and g.ball.position.y < Court.RIM_H - 0.4) \
		or g.ball.position.y < 0.4 or g.foul_shot["t"] > 3.0
	if done and not g.ball.in_shot:
		start_free_throws(sh, shot_pts, 0.8)
	elif done and g.foul_shot["t"] > 3.0:
		start_free_throws(sh, shot_pts, 0.8)


func ft_shooter():
	return g.ft.get("shooter") if not g.ft.is_empty() else null


## Free throws: everyone lines up, the shooter takes them one at a time.
func start_free_throws(sh, n: int, delay: float) -> void:
	g.foul_shot = {}
	g.ft = {"shooter": sh, "left": n, "total": n, "t": 0.0, "released": false}
	g.phase = "ft_setup"
	g.phase_t = delay
	g.inbounder = null
	g.inbound_pass = false
	if g.ball.holder != null:
		var h = g.ball.holder
		g.ball.holder = null
		g.ball.vel = Vector3(0.0, 1.5, 0.0) + h.vel * 0.3
	g.ball.in_shot = false
	g.ball.shot = {}
	if n > 1 or not g.last_shot.get("made", false):
		g.show_banner("%d FREE THROW%s" % [n, "S" if n > 1 else ""], delay + 0.6)
	if g.autoplay:
		print("  free throws: t%d %s x%d" % [sh.team, sh.role, n])


func ft_line_up() -> void:
	var sh = g.ft["shooter"]
	var team: int = sh.team
	var s := float(g.attack_side(team))
	var hoop := g.hoop_of(team)
	g.offense = team
	sh.pos = Vector3(hoop.x - s * 4.19, 0.0, 0.0)
	# lane spots: defence gets the two nearest the rim, offence the next two
	var lane := []
	for k in 3:
		for side in [-1.0, 1.0]:
			lane.append(Vector3(hoop.x - s * (1.15 + k * 0.95), 0.0, side * 2.75))
	var d_spots := [lane[0], lane[1], lane[4], Vector3(hoop.x - s * 7.6, 0.0, 3.2), Vector3(hoop.x - s * 7.6, 0.0, -3.2)]
	var o_spots := [lane[2], lane[3], Vector3(hoop.x - s * 7.2, 0.0, 1.2), Vector3(hoop.x - s * 7.2, 0.0, -1.8)]
	var di := 0
	var oi := 0
	for p in g.players:
		if p != sh:
			if p.team == team:
				p.pos = o_spots[oi]
				oi += 1
			else:
				p.pos = d_spots[di]
				di += 1
		p.vel = Vector3.ZERO
		p.jump_y = 0.0
		p.vy = 0.0
		p.fall_t = 0.0
		p.state = Player.State.NORMAL
		var to := Vector3(hoop.x - p.pos.x, 0.0, hoop.z - p.pos.z)
		p.facing = atan2(to.x, to.z)
		p.sync_transform()
		p.rig._feet_ready = false
	g.ball.holder = sh
	g.ball.in_shot = false
	g.ball.is_pass = false
	g.ball.rim_touched = false
	g.ball.last_touch_team = team
	sh.from_pass = false
	sh.on_catch(sh.global_transform * Vector3(0.3, 1.0, 0.3))
	g.ft["t"] = 0.0
	g.ft["released"] = false
	g.phase = "live"
	if g.user_player != null:
		g.user_player = sh if team == g.human_team else g.closest_to_ball(g.human_team)


## During a free throw nobody moves but the shooter, until the ball is up
## (lane players may go once it's released, and box out for a miss).
func ft_inputs(inputs: Dictionary) -> void:
	if g.ft.is_empty() or g.phase != "live":
		return
	var sh = g.ft["shooter"]
	var last: bool = g.ft["left"] <= 1
	for p in g.players:
		var q = inputs[p]
		if p == sh and g.ball.holder == sh:
			q.move = Vector2.ZERO
			q.sprint = false
			q.pass_pressed = false
			q.stick_flick = Vector2.ZERO
			q.shot_stick = Vector2.ZERO
			q.jump_pressed = false
			if p != g.user_player or g.autoplay:
				# the CPU takes a breath, then shoots with its usual timing
				if sh.state == Player.State.SHOOTING:
					q.shoot = sh.shot_fill < sh.ai_release_at
				else:
					q.shoot = g.ft["t"] > 1.3
			continue
		if last and g.ft["released"] and g.ball.rim_touched:
			continue        # the last one's off the rim: play on
		q.move = Vector2.ZERO
		q.sprint = false
		q.jump_pressed = false
		q.steal_pressed = false
		q.shoot = false
		q.pass_pressed = false
		q.stick_flick = Vector2.ZERO


func update_ft(dt: float) -> void:
	if g.ft.is_empty() or g.phase != "live":
		return
	g.ft["t"] += dt
	var sh = g.ft["shooter"]
	if not g.ft["released"] and sh.shot_released and g.ball.holder == null:
		g.ft["released"] = true
		g.ft["rt"] = 0.0
	if not g.ft["released"]:
		return
	g.ft["rt"] += dt
	# a miss: off the rim and falling, or on the floor
	var missed: bool = (g.ball.rim_touched and g.ball.vel.y < 0.0 and g.ball.position.y < Court.RIM_H - 0.3) \
		or g.ball.position.y < 0.5 or g.ball.holder != null or g.ft["rt"] > 3.0
	if not missed:
		return
	g.ft["left"] -= 1
	if g.ft["left"] > 0:
		g.show_banner("MISSED  ·  %d TO GO" % g.ft["left"], 1.0)
		g.phase = "ft_setup"
		g.phase_t = 0.9
	else:
		g.ft = {}             # the last one missed: live ball


## The free throw went in.
func ft_made(team: int, side: int) -> void:
	g.score[team] += 1
	g.stats["ftm"] = g.stats.get("ftm", 0) + 1
	g.court.swish(side)
	g.sfx.swish(not g.ball.rim_touched)
	g.ball.vel = Vector3(g.ball.vel.x * 0.2, g.ball.vel.y * 0.4, g.ball.vel.z * 0.2)
	g.ball.in_shot = false
	g.ball.shot = {}
	var n: int = g.ft["total"] - g.ft["left"] + 1
	g.show_banner("FREE THROW  %d OF %d  ·  +1  %s" % [n, g.ft["total"], Game.TEAM_NAMES[team]], 1.4)
	g.ft["left"] -= 1
	if g.ft["left"] > 0:
		g.phase = "ft_setup"
		g.phase_t = 1.0
	else:
		g.ft = {}
		g.possession.dead_ball(1 - team, Vector3(side * (Court.HALF_L - 0.6), 0.0, 1.2), 1.5, "")
