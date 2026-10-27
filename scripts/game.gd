extends Node3D
## The match: rules, possession, clocks, passing, steals, and the shot model
## (meter timing + defender hand contest + distance).
##
## Every player is driven by a PlayerInput each tick, whether it came from the
## keyboard (HumanInput) or the CPU (AIBrain). That keeps the simulation ready to
## run host-authoritative for online play: remote peers would send inputs, the
## host runs tick() and broadcasts state. See docs/NETWORKING.md.

const Court = preload("res://scripts/court.gd")
const Player = preload("res://scripts/player.gd")
const Ball = preload("res://scripts/ball.gd")
const AIBrain = preload("res://scripts/ai.gd")
const HumanInput = preload("res://scripts/human_input.gd")

const QUARTER_LEN := 180.0
const OT_LEN := 60.0
const SHOT_CLOCK := 24.0
const GREEN_CENTER := 0.72         # meter fill at the ideal release
const TEAM_NAMES := ["HOME", "CPU"]
const TEAM_COLORS := [Color(0.25, 0.55, 1.0), Color(0.95, 0.28, 0.25)]
const ROLES := ["PG", "SG", "SF", "PF", "C"]
const NUMBERS := [[3, 11, 23, 4, 34], [1, 7, 30, 15, 21]]
const SIGMA := [0.06, 0.055, 0.07, 0.09, 0.1]     # CPU release spread by role
const SHOOTERS := [true, true, true, false, false]

var court
var ball
var ai
var human
var camera: Camera3D
var players: Array = []
var teams: Array = [[], []]
var user_player = null
var human_team := 0
var autoplay := false              # CPU also drives the user's player (demo / soak test)

var offense := 0
var score := [0, 0]
var quarter := 1
var game_clock := QUARTER_LEN
var shot_clock := SHOT_CLOCK
var phase := "live"                # live, dead, buzzer, break, final
var phase_t := 0.0
var next_inbound := {}
var grace := 0.0                   # seconds after an inbound with no steal attempts

var last_shot := {}                # feedback for the HUD
var banner := ""
var banner_t := 0.0
var live_contest := 0.0            # contest on the user's shot while the meter runs
var stats := {"fga": [0, 0], "fgm": [0, 0], "greens": 0}


func setup(cam: Camera3D, p_autoplay := false) -> void:
	camera = cam
	autoplay = p_autoplay
	court = Court.new()
	add_child(court)
	ball = Ball.new()
	add_child(ball)
	ball.through_hoop.connect(_on_through_hoop)
	ball.hit_floor.connect(_on_ball_floor)
	ai = AIBrain.new()
	human = HumanInput.new()
	for t in 2:
		for i in 5:
			var p = Player.new()
			add_child(p)
			p.setup(t, i, self, TEAM_COLORS[t])
			p.role = ROLES[i]
			p.number = NUMBERS[t][i]
			p.skill_sigma = SIGMA[i]
			p.is_shooter = SHOOTERS[i]
			players.append(p)
			teams[t].append(p)
	user_player = teams[human_team][0]
	_reset_positions(0)
	_inbound(0, Vector3(-1.0, 0.0, 0.0))
	_show_banner("TIP-OFF  ·  HOME BALL", 2.0)


# ---------------------------------------------------------------- helpers

func attack_side(team: int) -> int:
	return 1 if team == 0 else -1


func hoop_of(team: int) -> Vector3:
	return Court.hoop_pos(attack_side(team))


func phase_is_live() -> bool:
	return phase == "live" or phase == "buzzer"


func is_three_point(p_pos: Vector3, side: int) -> bool:
	if absf(p_pos.z) >= Court.THREE_CORNER_Z:
		return true
	return Vector2(p_pos.x - Court.RIM_X * side, p_pos.z).length() >= Court.THREE_R


static func flat_dist(a: Vector3, b: Vector3) -> float:
	return Vector2(a.x - b.x, a.z - b.z).length()


func _show_banner(text: String, t: float) -> void:
	banner = text
	banner_t = t
	if autoplay:
		print("[%s %.0f] %s   %d-%d" % [_period_name(), game_clock, text, score[0], score[1]])


# ---------------------------------------------------------------- main tick

func tick(dt: float) -> void:
	if phase == "final":
		return
	banner_t = maxf(0.0, banner_t - dt)
	grace = maxf(0.0, grace - dt)
	if not last_shot.is_empty():
		last_shot["t"] = last_shot.get("t", 0.0) + dt

	var inputs := {}
	for p in players:
		if p == user_player and phase != "break" and not autoplay:
			inputs[p] = human.read(p, self, camera)
		else:
			inputs[p] = ai.think(p, self, dt)
	if user_player != null and human.switch_pressed and not autoplay:
		_switch_user()

	for p in players:
		if p == ball.holder and inputs[p].screen:
			call_screen(p)
	for p in players:
		p.sim(dt, inputs[p])
	_separate()

	if ball.holder != null:
		ball.position = ball.holder.held_ball_world()
		ball.vel = ball.holder.vel
	else:
		ball.step(dt)
		if phase_is_live():
			_check_catches()
			if phase_is_live():
				_check_out_of_bounds()

	_update_clocks(dt)
	_update_phase(dt)

	# the user always controls whoever has the ball on their team
	if user_player != null and ball.holder != null and ball.holder.team == human_team:
		user_player = ball.holder
	if user_player != null and user_player.state == Player.State.SHOOTING and not user_player.shot_released and ball.holder == user_player:
		live_contest = contest_at(user_player, user_player.held_ball_world())[0]


func _separate() -> void:
	var n := players.size()
	for i in n:
		var a = players[i]
		for j in range(i + 1, n):
			var b = players[j]
			var dx: float = b.pos.x - a.pos.x
			var dz: float = b.pos.z - a.pos.z
			var l := sqrt(dx * dx + dz * dz)
			if l < 0.62 and l > 0.0001:
				# a set screen doesn't give ground, and defenders who run into it get hung up
				var wa := 0.5
				var wb := 0.5
				if a.screen_set and b.team != a.team:
					wa = 0.0
					wb = 1.0
					b.stumble(0.12)
				elif b.screen_set and a.team != b.team:
					wa = 1.0
					wb = 0.0
					a.stumble(0.12)
				var push := 0.62 - l
				a.pos.x -= dx / l * push * wa
				a.pos.z -= dz / l * push * wa
				b.pos.x += dx / l * push * wb
				b.pos.z += dz / l * push * wb
	# nobody stands directly under the rim (keeps layups finishable)
	for p in players:
		for side in [-1, 1]:
			var hx: float = Court.RIM_X * side
			var dx: float = p.pos.x - hx
			var l := sqrt(dx * dx + p.pos.z * p.pos.z)
			if l < 1.0:
				var out: Vector2 = Vector2(-side, 0.0) if l < 0.001 else Vector2(dx, p.pos.z) / l
				p.pos.x = hx + out.x
				p.pos.z = out.y
		p.sync_transform()


func _switch_user() -> void:
	var best = null
	var best_d := 999.0
	for p in teams[human_team]:
		if p == user_player:
			continue
		var d := flat_dist(p.pos, ball.position)
		if d < best_d:
			best_d = d
			best = p
	if best != null and ball.holder != user_player:
		user_player = best


func _closest_to_ball(team: int):
	var best = null
	var best_d := 999.0
	for p in teams[team]:
		var d := flat_dist(p.pos, ball.position)
		if d < best_d:
			best_d = d
			best = p
	return best


# ---------------------------------------------------------------- possession

func _change_possession(team: int) -> void:
	offense = team
	shot_clock = SHOT_CLOCK
	for p in players:
		p.clear_screen()
	if user_player != null and team != human_team:
		user_player = _closest_to_ball(human_team)


func _grab(p) -> void:
	var was_pass: bool = ball.is_pass
	var off_rim: bool = ball.rim_touched
	var from_team: int = ball.last_touch_team
	ball.holder = p
	ball.in_shot = false
	ball.is_pass = false
	ball.vel = Vector3.ZERO
	ball.last_touch_team = p.team
	ball.rim_touched = false
	p.on_catch(ball.position)
	if p.team != offense:
		_change_possession(p.team)
		if was_pass and from_team != p.team:
			_show_banner("INTERCEPTED", 1.2)
		elif off_rim:
			_show_banner("REBOUND", 0.9)
	elif off_rim:
		shot_clock = maxf(shot_clock, 14.0)
		_show_banner("OFFENSIVE REBOUND", 0.9)


func _check_catches() -> void:
	if ball.in_shot and not ball.rim_touched:
		# a shot on its way up can't be caught; only once it drops off the rim area
		if not (ball.vel.y < 0.0 and ball.position.y < 2.4):
			return
	var best = null
	var best_d := 999.0
	for p in players:
		if p.catch_cd > 0.0 or p.state == Player.State.SHOOTING:
			continue
		var dxz := flat_dist(ball.position, p.pos)
		var reach: float = 2.3 + p.jump_y + (0.25 if p.state == Player.State.CONTEST else 0.0)
		if dxz > 0.65 or ball.position.y > reach:
			continue
		if ball.is_pass and p.team != ball.pass_team:
			if ball.interception_rolls.has(p):
				continue
			ball.interception_rolls[p] = true
			if randf() > 0.35:
				continue
		if dxz < best_d:
			best_d = dxz
			best = p
	if best != null:
		_grab(best)


func _check_out_of_bounds() -> void:
	var bp: Vector3 = ball.position
	if bp.y > 0.5:
		return
	if absf(bp.x) > Court.HALF_L + 0.1 or absf(bp.z) > Court.HALF_W + 0.1:
		var lt: int = ball.last_touch_team
		var team := 1 - (lt if lt >= 0 else offense)
		var spot := Vector3(clampf(bp.x, -Court.HALF_L + 0.5, Court.HALF_L - 0.5), 0.0, clampf(bp.z, -Court.HALF_W + 0.5, Court.HALF_W - 0.5))
		_dead_ball(team, spot, 1.0, "OUT OF BOUNDS")


func _dead_ball(team: int, spot: Vector3, delay: float, text: String) -> void:
	phase = "dead"
	phase_t = delay
	next_inbound = {"team": team, "spot": spot}
	if text != "":
		_show_banner(text, delay + 0.4)
	if ball.holder != null:
		var h = ball.holder
		ball.holder = null
		ball.vel = Vector3(0.0, 1.5, 0.0) + h.vel * 0.3
	ball.in_shot = false


func _inbound(team: int, spot: Vector3) -> void:
	phase = "live"
	offense = team
	for p in players:
		p.clear_screen()
	shot_clock = SHOT_CLOCK
	var best = null
	var best_d := 999.0
	for p in teams[team]:
		var d := flat_dist(p.pos, spot)
		if d < best_d:
			best_d = d
			best = p
	best.pos = spot
	best.vel = Vector3.ZERO
	best.jump_y = 0.0
	best.vy = 0.0
	best.facing = atan2(float(attack_side(team)), 0.0)
	best.state = Player.State.NORMAL
	best.sync_transform()
	ball.holder = best
	ball.in_shot = false
	ball.is_pass = false
	ball.rim_touched = false
	ball.last_touch_team = team
	best.on_catch(best.global_transform * Vector3(0.3, 1.0, 0.3))
	grace = 1.5
	if user_player != null:
		user_player = best if team == human_team else _closest_to_ball(human_team)


func _reset_positions(team_with_ball: int) -> void:
	var s := float(attack_side(team_with_ball))
	for p in players:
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


# ---------------------------------------------------------------- clocks / phases

func _update_clocks(dt: float) -> void:
	if phase != "live":
		return
	game_clock -= dt
	if not ball.in_shot and not ball.rim_touched:
		shot_clock -= dt
	if game_clock <= 0.0:
		game_clock = 0.0
		if ball.in_shot:
			phase = "buzzer"
		else:
			_end_quarter()
		return
	if shot_clock <= 0.0:
		shot_clock = 0.0
		var team := 1 - offense
		_dead_ball(team, Vector3(-attack_side(team) * (Court.HALF_L - 0.5), 0.0, 1.5), 1.2, "SHOT CLOCK VIOLATION")


func _update_phase(dt: float) -> void:
	match phase:
		"dead":
			phase_t -= dt
			if phase_t <= 0.0:
				_inbound(next_inbound["team"], next_inbound["spot"])
		"buzzer":
			if not ball.in_shot:
				_end_quarter()
		"break":
			phase_t -= dt
			if phase_t <= 0.0:
				game_clock = QUARTER_LEN if quarter <= 4 else OT_LEN
				var team := (quarter - 1) % 2
				_reset_positions(team)
				_inbound(team, Vector3(-attack_side(team) * 1.0, 0.0, 0.0))
				_show_banner("%s  ·  %s BALL" % [_period_name(), TEAM_NAMES[team]], 1.6)


func _period_name() -> String:
	return "Q%d" % quarter if quarter <= 4 else "OT%d" % (quarter - 4)


func _end_quarter() -> void:
	if ball.holder != null:
		ball.holder = null
		ball.vel = Vector3(0.0, 1.0, 0.0)
	ball.in_shot = false
	if quarter >= 4 and score[0] != score[1]:
		phase = "final"
		var winner: String = TEAM_NAMES[0] if score[0] > score[1] else TEAM_NAMES[1]
		_show_banner("FINAL  ·  %s WINS" % winner, 9999.0)
		return
	_show_banner("END OF %s" % _period_name(), 2.5)
	quarter += 1
	phase = "break"
	phase_t = 2.5


# ---------------------------------------------------------------- scoring

func _on_through_hoop(side: int) -> void:
	if not phase_is_live():
		return
	var team := 0 if side == attack_side(0) else 1
	var pts := 2
	var how := ""
	if ball.shot.get("team", -1) == team:
		pts = ball.shot.get("points", 2)
		stats["fgm"][team] += 1
		var kind: String = ball.shot.get("type", "")
		if kind == "DUNK":
			how = "  ·  SLAM!"
		elif kind in ["FLOATER", "HOOK", "FADEAWAY", "STEPBACK", "HOP SHOT", "HOP LAYUP"]:
			how = "  ·  " + kind
	score[team] += pts
	court.swish(side)
	ball.vel = Vector3(ball.vel.x * 0.2, ball.vel.y * 0.4, ball.vel.z * 0.2)
	ball.in_shot = false
	ball.shot = {}
	_show_banner("+%d  %s%s" % [pts, TEAM_NAMES[team], how], 1.6)
	if phase == "buzzer":
		_end_quarter()
		return
	var other := 1 - team
	_dead_ball(other, Vector3(side * (Court.HALF_L - 0.6), 0.0, 1.2), 1.5, "")


func _on_ball_floor() -> void:
	ball.in_shot = false


# ---------------------------------------------------------------- shooting

func on_shot_start(_p) -> void:
	live_contest = 0.0


## Returns [contest 0..1, closest defender]. Contest comes from the nearest
## defender hand to the ball at release; low hands and hands behind the shooter
## count for less.
func contest_at(shooter, ball_pos: Vector3) -> Array:
	var hoop := hoop_of(shooter.team)
	var to_hoop := Vector3(hoop.x - ball_pos.x, 0.0, hoop.z - ball_pos.z).normalized()
	var best := 0.0
	var who = null
	for d in teams[1 - shooter.team]:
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
	var dist := flat_dist(p.pos, hoop_of(p.team))
	var sp: Dictionary = p.shot_params()
	var hw: float = sp["hw"]
	hw *= 1.0 - 0.5 * contest * sp["contest"]
	if dist > 7.6:
		hw *= clampf(1.0 - (dist - 7.6) * 0.2, 0.3, 1.0)
	return hw


static func _range_mult(dist: float) -> float:
	if dist < 2.5:
		return 1.0
	if dist < 7.3:
		return lerpf(0.96, 0.88, (dist - 2.5) / 4.8)
	return maxf(0.03, 0.88 - (dist - 7.3) * 0.14)


static func launch_velocity(from: Vector3, to: Vector3, apex: float) -> Vector3:
	var g := 9.8
	var up := sqrt(2.0 * g * maxf(apex - from.y, 0.05))
	var t_up := up / g
	var t_down := sqrt(2.0 * maxf(apex - to.y, 0.05) / g)
	var t := t_up + t_down
	return Vector3((to.x - from.x) / t, up, (to.z - from.z) / t)


func release_shot(p, fill: float) -> void:
	var start: Vector3 = p.held_ball_world()
	var side := attack_side(p.team)
	var hoop := hoop_of(p.team)
	var dist := flat_dist(p.pos, hoop)
	var three := is_three_point(p.pos, side)
	var sp: Dictionary = p.shot_params()
	var kind: String = p.shot_type
	var close: bool = sp["close"]
	var cres := contest_at(p, start)
	var contest: float = cres[0]
	var blocker = cres[1]
	# how much the contest bites depends on the shot: fades, hooks, floaters
	# and dunks are harder to bother than a set jumper
	var eff: float = contest * sp["contest"]
	var hw := green_half_width(p, contest)
	var diff := fill - GREEN_CENTER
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
	if kind == "FLOATER" or kind == "HOOK":
		range_m = 0.9
	elif kind == "FADEAWAY":
		range_m *= 0.92
	var make_p := 0.0
	if grade == "GREEN":
		make_p = 1.0 - 0.6 * pow(eff, 1.3)
		if dist > 8.0:
			make_p *= range_m / 0.88
	else:
		make_p = timing * range_m * (1.0 - 0.75 * pow(eff, 1.2))
	make_p = clampf(make_p, 0.0, 1.0)

	ball.holder = null
	ball.position = start
	ball.last_touch_team = p.team
	ball.in_shot = true
	ball.rim_touched = false
	ball.is_pass = false
	ball.shot = {"team": p.team, "points": 3 if three else 2, "shooter": p, "type": kind}
	p.catch_cd = 0.6
	stats["fga"][p.team] += 1
	if grade == "GREEN" and p == user_player:
		stats["greens"] += 1

	last_shot = {
		"team": p.team, "grade": grade, "contest": contest, "label": contest_label(contest),
		"chance": make_p, "fill": fill, "hw": hw, "t": 0.0, "shooter": p,
		"user": p == user_player, "points": 3 if three else 2, "type": kind,
	}

	if autoplay:
		print("  shot t%d %s %s d=%.1f fill=%.2f %s c=%.2f p=%.2f" % [p.team, p.role, kind, dist, fill, grade, contest, make_p])

	# blocks: a high, close hand from a defender in the air
	if blocker != null and contest > 0.88 and blocker.jump_y > 0.15 and randf() < 0.18 * sp["contest"]:
		var away := Vector3(start.x - hoop.x, 0.0, start.z - hoop.z).normalized()
		ball.vel = away * randf_range(3.0, 5.0) + Vector3(randf_range(-1.5, 1.5), -0.5, randf_range(-1.5, 1.5))
		ball.in_shot = false
		ball.last_touch_team = blocker.team
		last_shot["grade"] = "BLOCKED"
		last_shot["chance"] = 0.0
		_show_banner("BLOCKED!", 1.2)
		return

	var made := randf() < make_p
	last_shot["made"] = made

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
		"DUNK":
			apex = maxf(start.y + 0.05, Court.RIM_H + 0.2)
		"LAYUP", "HOP LAYUP":
			apex += 0.55
		"FLOATER":
			apex += 2.0 + dist * 0.05
		"HOOK":
			apex += 1.4
		_:
			apex += 1.0 + dist * 0.1
	ball.vel = launch_velocity(start, target, apex)


# ---------------------------------------------------------------- passing / steals

func do_pass(p, target_idx: int, dir: Vector3) -> bool:
	var mates: Array = teams[p.team]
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
	var dist := flat_dist(start, best.pos)
	var t := clampf(dist / 13.0, 0.15, 1.3)
	var target: Vector3 = best.pos + best.vel * t + Vector3(0.0, 1.25, 0.0)
	ball.holder = null
	ball.position = start
	ball.vel = (target - start) / t + Vector3(0.0, 0.5 * 9.8 * t, 0.0)
	ball.is_pass = true
	ball.pass_team = p.team
	ball.in_shot = false
	ball.rim_touched = false
	ball.last_touch_team = p.team
	ball.interception_rolls = {}
	p.catch_cd = 0.4
	return true


## A dribble move right in front of a defender can leave them flat-footed.
func on_dribble_move(p, _kind: String, ankles: float) -> void:
	for d in teams[1 - p.team]:
		if flat_dist(d.pos, p.pos) < 1.5 and d.on_ground() and d.state == Player.State.NORMAL:
			var chance := (0.15 if d == user_player else 0.28) * ankles
			if randf() < chance:
				d.stumble(0.45)
				if p == user_player:
					_show_banner("ANKLES!", 0.9)


func screener_for(team: int):
	for p in teams[team]:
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
	if grace > 0.0 or not phase_is_live():
		return
	var best = null
	var best_s := 999.0
	for p in teams[handler.team]:
		if p == handler or p.roll_t > 0.0:
			continue
		var s := flat_dist(p.pos, handler.pos) - (2.0 if p.idx >= 3 else 0.0)
		if s < best_s:
			best_s = s
			best = p
	if best == null or flat_dist(best.pos, handler.pos) > 11.0:
		return
	best.screen_t = 3.5
	best.screen_set = false
	best.roll_t = 0.0
	if autoplay:
		print("  screen by t%d %s for %s" % [best.team, best.role, handler.role])


func try_steal(p) -> void:
	var h = ball.holder
	if h == null or h.team == p.team or grace > 0.0:
		return
	if h.state == Player.State.SHOOTING:
		return
	var reach: float = p.rig.hand_world[1].distance_to(ball.position)
	if reach > 0.9 and flat_dist(p.pos, ball.position) > 1.0:
		return
	var chance := 0.06
	var ball_side := Vector3(ball.position.x - h.pos.x, 0.0, ball.position.z - h.pos.z)
	var me_side := Vector3(p.pos.x - h.pos.x, 0.0, p.pos.z - h.pos.z)
	if ball_side.dot(me_side) > 0.0:
		chance += 0.14          # ball exposed on the defender's side
	if h.crossing:
		chance += 0.1           # caught mid-crossover
	if randf() < chance:
		ball.holder = null
		var poke: Vector3 = me_side.normalized() if me_side.length() > 0.01 else p.forward_vec()
		ball.vel = poke * 3.0 + Vector3(0.0, 1.5, 0.0)
		ball.is_pass = false
		ball.in_shot = false
		ball.last_touch_team = p.team
		h.catch_cd = 0.5
		_show_banner("STEAL!", 1.0)
