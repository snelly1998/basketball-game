extends Node3D
## The match: rules, possession, clocks, passing, steals, and the shot model
## (meter timing + defender hand contest + distance).
##
## Every player is driven by a PlayerInput each tick, whether it came from the
## keyboard (HumanInput) or the CPU (AIBrain). That keeps the simulation ready to
## run host-authoritative for online play: remote peers would send inputs, the
## host runs tick() and broadcasts state. See docs/NETWORKING.md.

const Court = preload("res://scripts/court.gd")
const Sfx = preload("res://scripts/sfx.gd")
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
var sfx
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
var sim_time := 0.0                # seconds of match simulated (for finding moments to record)
var scenario := ""                 # a set play for testing and recording (--scenario=NAME)
var _sc := {}
var grace := 0.0                   # seconds after an inbound with no steal attempts
var inbounder = null               # player passing the ball in from out of bounds
var inbound_spot := Vector3.ZERO
var inbound_t := 0.0
var inbound_pass := false          # the throw-in is in the air
var frontcourt := false            # the offence has brought the ball over half court
var count8_on := true              # the 8-second count runs (new possession in the backcourt)
var count_8 := 0.0

var fouls := {}                    # personal fouls by player
var team_fouls := [0, 0]
var foul_shot := {}                # a shooting foul waiting on the shot: {"shooter", "by", "t"}
var ft := {}                       # free throws: {"shooter", "left", "total", "t", "released"}
var last_shot := {}                # feedback for the HUD
var banner := ""
var banner_t := 0.0
var live_contest := 0.0            # contest on the user's shot while the meter runs
var stats := {"fga": [0, 0], "fgm": [0, 0], "greens": 0}

## On-the-fly coaching (D-pad), one set per team.
const FOCUS_NAMES := ["BALANCED", "ATTACK THE RIM", "SPREAD THE FLOOR"]
const PRESSURE_NAMES := ["NORMAL D", "TIGHT D", "SAG OFF"]
var coaching := [
	{"focus": 0, "pressure": 0, "crash": false, "help": true},
	{"focus": 0, "pressure": 0, "crash": false, "help": true},
]


## bodies: [home, away], each five body type names (empty = all Malcolms).
func setup(cam: Camera3D, p_autoplay := false, bodies := [[], []]) -> void:
	camera = cam
	autoplay = p_autoplay
	court = Court.new()
	add_child(court)
	ball = Ball.new()
	add_child(ball)
	court.ball = ball
	sfx = Sfx.new()
	add_child(sfx)
	ball.through_hoop.connect(_on_through_hoop)
	ball.hit_floor.connect(_on_ball_floor)
	ball.hit_rim.connect(func(_s): sfx.rim(ball.last_impact / 5.0))
	ball.hit_board.connect(func(sp): sfx.board(sp / 6.0))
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
			if bodies[t].size() == 5:
				p.set_body(bodies[t][i])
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
	if autoplay:
		print("@%.2f %s" % [sim_time, text])
	banner = text
	banner_t = t
	if autoplay:
		print("[%s %.0f] %s   %d-%d" % [_period_name(), game_clock, text, score[0], score[1]])


# ---------------------------------------------------------------- main tick

func tick(dt: float) -> void:
	if phase == "final":
		return
	sim_time += dt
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
	if scenario != "":
		_scenario_inputs(inputs, dt)

	_inbound_inputs(inputs, dt)
	_ft_inputs(inputs)
	_cpu_line_sense(inputs)
	for p in players:
		if p == ball.holder and inputs[p].screen:
			call_screen(p)
		if inputs[p].coach >= 0:
			_coach(p.team, inputs[p].coach)
	for p in players:
		p.sim(dt, inputs[p])
	if inbounder != null:
		# the inbounder stays put out of bounds until the ball is in
		inbounder.pos = inbound_spot
		inbounder.vel = Vector3.ZERO
		inbounder.sync_transform()
	_separate()

	if ball.holder != null:
		var was: Vector3 = ball.position
		ball.position = ball.holder.held_ball_world()
		ball.vel = (ball.position - was) / dt if (ball.position - was).length() < 0.5 else ball.holder.vel
		if phase_is_live():
			_hand_contacts()
	else:
		ball.step(dt)
		if phase_is_live() and ball.in_shot and not ball.rim_touched:
			_block_contacts()
		if phase_is_live():
			_check_catches()
			if phase_is_live():
				_check_out_of_bounds()

	if phase_is_live() and ft.is_empty():
		_check_court_rules(dt)
	_update_foul_shot(dt)
	_update_ft(dt)
	_update_clocks(dt)
	_update_phase(dt)

	# the user always controls whoever has the ball on their team
	if user_player != null and ball.holder != null and ball.holder.team == human_team:
		user_player = ball.holder
	if user_player != null and user_player.state == Player.State.SHOOTING and not user_player.shot_released and ball.holder == user_player:
		live_contest = contest_at(user_player, user_player.held_ball_world())[0]


func _separate() -> void:
	# a few passes so a crowd in the paint settles without anyone overlapping
	for it in 3:
		_separate_pass(it == 0)
	_rim_exclusion()
	_separate_pass(false)
	var worst := 9.0
	for i in players.size():
		for j in range(i + 1, players.size()):
			worst = minf(worst, flat_dist(players[i].pos, players[j].pos))
	if worst < 0.5:
		stats["overlaps"] = stats.get("overlaps", 0) + 1
	stats["closest"] = minf(stats.get("closest", 9.0), worst)
	for p in players:
		p.sync_transform()


func _separate_pass(first: bool) -> void:
	var n := players.size()
	for i in n:
		var a = players[i]
		for j in range(i + 1, n):
			var b = players[j]
			var dx: float = b.pos.x - a.pos.x
			var dz: float = b.pos.z - a.pos.z
			var l := sqrt(dx * dx + dz * dz)
			var md: float = 0.31 * (a.size + b.size)      # bigger bodies take up more floor
			if l < md and l > 0.0001:
				var nrm := Vector3(dx / l, 0.0, dz / l)     # from a to b
				var opp: bool = a.team != b.team
				# the heavier body gives less ground
				var ma: float = pow(a.size, 3.0)
				var mb: float = pow(b.size, 3.0)
				var wa := mb / (ma + mb)
				var wb := ma / (ma + mb)
				# a set screen doesn't give ground, and defenders who run into it get hung up
				if a.screen_set and opp:
					wa = 0.0
					wb = 1.0
					b.stumble(0.12)
				elif b.screen_set and opp:
					wa = 1.0
					wb = 0.0
					a.stumble(0.12)
				elif opp and (a.posting or b.posting):
					# backing down: the post player moves the defender, harder with RT
					var poster = a if a.posting else b
					var into: float = poster.vel.dot(nrm if poster == a else -nrm)
					if into > 0.3:
						var w: float = 0.25 if poster.aggressive else 0.4
						if (b if poster == a else a).intense:
							w += 0.1          # a defender digging in gives up less
						wa = w if poster == a else 1.0 - w
						wb = 1.0 - wa
				if opp and first:
					_contact(a, b, nrm)
				var push := md - l
				a.pos.x -= dx / l * push * wa
				a.pos.z -= dz / l * push * wa
				b.pos.x += dx / l * push * wb
				b.pos.z += dz / l * push * wb
	if first:
		for p in players:
			p.contact_cd = maxf(0.0, p.contact_cd - 1.0 / 60.0)


func _rim_exclusion() -> void:
	# nobody camps directly under the rim (keeps layups finishable). A finisher
	# in the act (the gather, the flight, the landing) goes right in under it,
	# and anyone left inside walks out of it rather than being snapped out.
	for p in players:
		if p.state == Player.State.SHOOTING or not p.on_ground() or p.land_t > 0.0 or p.hang_t > 0.0:
			continue
		for side in [-1, 1]:
			var hx: float = Court.RIM_X * side
			var dx: float = p.pos.x - hx
			var l := sqrt(dx * dx + p.pos.z * p.pos.z)
			if l < 1.0:
				var out: Vector2 = Vector2(-side, 0.0) if l < 0.001 else Vector2(dx, p.pos.z) / l
				# no further in, and back out at a walk
				var o3 := Vector3(out.x, 0.0, out.y)
				var inward: float = p.vel.dot(o3)
				if inward < 0.0:
					p.vel -= o3 * inward
					p.pos -= o3 * inward / 60.0
				var step := minf(1.0 - l, 2.6 / 60.0)
				p.pos.x += out.x * step
				p.pos.z += out.y * step
		p.sync_transform()


## Body contact between two opponents who are touching. Running into someone
## at speed is a bump: both lose speed and the runner is knocked off line.
## Any contact on a shooter during the gather bothers the shot.
func _contact(a, b, nrm: Vector3) -> void:
	var closing: float = (a.vel - b.vel).dot(nrm)    # > 0: moving into each other
	if _shooting_contact(a, b, nrm) or _shooting_contact(b, a, -nrm):
		return
	for me in [a, b]:
		if me.state == Player.State.SHOOTING and not me.shot_released and me.has_ball():
			# leaning on a shooter adds a little; a real collision (below) adds more
			if me.shot_contact < 0.35:
				me.shot_contact = minf(me.shot_contact + 0.004 + maxf(closing, 0.0) * 0.004, 0.35)
		if not me.on_ground():
			me.vel *= 0.92
	if closing < 3.0 or a.contact_cd > 0.0 or b.contact_cd > 0.0:
		return
	var strength := clampf((closing - 3.0) / 4.0 + 0.15, 0.15, 0.6)
	# the one doing the running gets moved; a set defender holds his ground
	var a_run: float = maxf(a.vel.dot(nrm), 0.0)
	var b_run: float = maxf(-b.vel.dot(nrm), 0.0)
	for pair in [[a, nrm, a_run, b_run], [b, -nrm, b_run, a_run]]:
		var me = pair[0]
		var n: Vector3 = pair[1]
		var mine: float = pair[2]
		var theirs: float = pair[3]
		var share := 0.5
		if mine + theirs > 0.01:
			share = mine / (mine + theirs)
		# lose the speed going into the other player, and get turned off line
		var into: float = me.vel.dot(n)
		if into > 0.0:
			me.vel -= n * into * (0.5 + 0.4 * share)
		var off := Vector3(-n.z, 0.0, n.x) * (1.0 if randf() < 0.5 else -1.0)
		me.vel += off * share * closing * 0.25
		me.bump(-n, strength * (0.3 + 0.7 * share))
		me.contact_cd = 0.8
		if share > 0.75 and me.on_ground() and me.state == Player.State.NORMAL:
			me.stumble(0.08 + 0.12 * share)
	if autoplay and strength > 0.45:
		print("  contact %s vs %s %.2f" % [a.role, b.role, strength])


## A body running or jumping into a shooter from any side. The bodies hit:
## the shooter is knocked along the push (out of the air if it's hard) and the
## defender who caused it is called for the foul. A defender who jumps
## straight up keeps his verticality; one who flies in sideways or runs
## through the shooter fouls him. A driver who runs over a defender already
## set outside the restricted area is the one called (a charge).
## n points from the shooter toward the other body.
func _shooting_contact(shooter, other, n: Vector3) -> bool:
	if not phase_is_live() or not foul_shot.is_empty() or not ft.is_empty():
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
			and flat_dist(other.pos, hoop_of(shooter.team)) > 1.25:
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
	sfx.bounce(0.6)
	if charge:
		_call_foul(shooter, "OFFENSIVE FOUL")
		if autoplay:
			print("  charge t%d %s into %s %.1f m/s" % [shooter.team, shooter.role, other.role, sh_into])
		_dead_ball(other.team, _sideline_spot(shooter.pos), 1.6, "")
		return true
	_call_foul(other, "SHOOTING FOUL")
	foul_shot = {"shooter": shooter, "by": other, "t": 0.0}
	if not shooter.shot_released:
		shooter.shot_contact = clampf(shooter.shot_contact + 0.5 * strength + 0.2, 0.0, 1.0)
	if autoplay:
		print("  shooting foul on t%d %s (%s) %.1f m/s into the shooter, shooter %.1f m/s" % [other.team, other.role, "in the air" if def_air else "on the floor", def_into, sh_into])
	return true


func _call_foul(by, kind: String) -> void:
	fouls[by] = int(fouls.get(by, 0)) + 1
	team_fouls[by.team] += 1
	stats["fouls"] = stats.get("fouls", 0) + 1
	_show_banner("%s  ·  %s %s (%d)" % [kind, TEAM_NAMES[by.team], by.role, fouls[by]], 1.8)


func _sideline_spot(at: Vector3) -> Vector3:
	return Vector3(clampf(at.x, -Court.HALF_L + 1.0, Court.HALF_L - 1.0), 0.0, Court.HALF_W * (signf(at.z) if at.z != 0.0 else 1.0))


## A shooting foul waits for the shot: made, it's an and-one; missed (or
## never got off), the shooter goes to the line for what the shot was worth.
func _update_foul_shot(dt: float) -> void:
	if foul_shot.is_empty() or not phase_is_live():
		return
	foul_shot["t"] += dt
	var sh = foul_shot["shooter"]
	var pts := 3 if is_three_point(sh.pos, attack_side(sh.team)) else 2
	if not sh.shot_released:
		if sh.state != Player.State.SHOOTING or ball.holder != sh:
			_start_free_throws(sh, pts, 1.2)     # stripped or the shot never came
		return
	var shot_pts: int = int(last_shot.get("points", pts)) if last_shot.get("shooter") == sh else pts
	var done: bool = ball.holder != null or (ball.rim_touched and ball.vel.y < 0.0 and ball.position.y < Court.RIM_H - 0.4) \
		or ball.position.y < 0.4 or foul_shot["t"] > 3.0
	if done and not ball.in_shot:
		_start_free_throws(sh, shot_pts, 0.8)
	elif done and foul_shot["t"] > 3.0:
		_start_free_throws(sh, shot_pts, 0.8)


func ft_shooter():
	return ft.get("shooter") if not ft.is_empty() else null


## Free throws: everyone lines up, the shooter takes them one at a time.
func _start_free_throws(sh, n: int, delay: float) -> void:
	foul_shot = {}
	ft = {"shooter": sh, "left": n, "total": n, "t": 0.0, "released": false}
	phase = "ft_setup"
	phase_t = delay
	inbounder = null
	inbound_pass = false
	if ball.holder != null:
		var h = ball.holder
		ball.holder = null
		ball.vel = Vector3(0.0, 1.5, 0.0) + h.vel * 0.3
	ball.in_shot = false
	ball.shot = {}
	if n > 1 or not last_shot.get("made", false):
		_show_banner("%d FREE THROW%s" % [n, "S" if n > 1 else ""], delay + 0.6)
	if autoplay:
		print("  free throws: t%d %s x%d" % [sh.team, sh.role, n])


func _ft_line_up() -> void:
	var sh = ft["shooter"]
	var team: int = sh.team
	var s := float(attack_side(team))
	var hoop := hoop_of(team)
	offense = team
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
	for p in players:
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
	ball.holder = sh
	ball.in_shot = false
	ball.is_pass = false
	ball.rim_touched = false
	ball.last_touch_team = team
	sh.on_catch(sh.global_transform * Vector3(0.3, 1.0, 0.3))
	ft["t"] = 0.0
	ft["released"] = false
	phase = "live"
	if user_player != null:
		user_player = sh if team == human_team else _closest_to_ball(human_team)


## During a free throw nobody moves but the shooter, until the ball is up
## (lane players may go once it's released, and box out for a miss).
func _ft_inputs(inputs: Dictionary) -> void:
	if ft.is_empty() or phase != "live":
		return
	var sh = ft["shooter"]
	var last: bool = ft["left"] <= 1
	for p in players:
		var q = inputs[p]
		if p == sh and ball.holder == sh:
			q.move = Vector2.ZERO
			q.sprint = false
			q.pass_pressed = false
			q.stick_flick = Vector2.ZERO
			q.shot_stick = Vector2.ZERO
			q.jump_pressed = false
			if p != user_player or autoplay:
				# the CPU takes a breath, then shoots with its usual timing
				if sh.state == Player.State.SHOOTING:
					q.shoot = sh.shot_fill < sh.ai_release_at
				else:
					q.shoot = ft["t"] > 1.3
			continue
		if last and ft["released"] and ball.rim_touched:
			continue        # the last one's off the rim: play on
		q.move = Vector2.ZERO
		q.sprint = false
		q.jump_pressed = false
		q.steal_pressed = false
		q.shoot = false
		q.pass_pressed = false
		q.stick_flick = Vector2.ZERO


func _update_ft(dt: float) -> void:
	if ft.is_empty() or phase != "live":
		return
	ft["t"] += dt
	var sh = ft["shooter"]
	if not ft["released"] and sh.shot_released and ball.holder == null:
		ft["released"] = true
		ft["rt"] = 0.0
	if not ft["released"]:
		return
	ft["rt"] += dt
	# a miss: off the rim and falling, or on the floor
	var missed: bool = (ball.rim_touched and ball.vel.y < 0.0 and ball.position.y < Court.RIM_H - 0.3) \
		or ball.position.y < 0.5 or ball.holder != null or ft["rt"] > 3.0
	if not missed:
		return
	ft["left"] -= 1
	if ft["left"] > 0:
		_show_banner("MISSED  ·  %d TO GO" % ft["left"], 1.0)
		phase = "ft_setup"
		phase_t = 0.9
	else:
		ft = {}             # the last one missed: live ball


## The free throw went in.
func _ft_made(team: int, side: int) -> void:
	score[team] += 1
	stats["ftm"] = stats.get("ftm", 0) + 1
	court.swish(side)
	sfx.swish(not ball.rim_touched)
	ball.vel = Vector3(ball.vel.x * 0.2, ball.vel.y * 0.4, ball.vel.z * 0.2)
	ball.in_shot = false
	ball.shot = {}
	var n: int = ft["total"] - ft["left"] + 1
	_show_banner("FREE THROW  %d OF %d  ·  +1  %s" % [n, ft["total"], TEAM_NAMES[team]], 1.4)
	ft["left"] -= 1
	if ft["left"] > 0:
		phase = "ft_setup"
		phase_t = 1.0
	else:
		ft = {}
		_dead_ball(1 - team, Vector3(side * (Court.HALF_L - 0.6), 0.0, 1.2), 1.5, "")


func nearest_opponent_dist(p) -> float:
	var best := 999.0
	for d in teams[1 - p.team]:
		best = minf(best, flat_dist(d.pos, p.pos))
	return best


## Which side (+1 right / -1 left, facing the rim) the closest defender is on.
func defender_side(p) -> float:
	var dirh: Vector3 = p.hoop_dir()
	var side := Vector3(-dirh.z, 0.0, dirh.x)
	var best = null
	var best_d := 999.0
	for d in teams[1 - p.team]:
		var dd := flat_dist(d.pos, p.pos)
		if dd < best_d:
			best_d = dd
			best = d
	if best == null:
		return 1.0
	var s: float = (best.pos - p.pos).dot(side)
	return 1.0 if s >= 0.0 else -1.0


## A pump fake: nearby CPU defenders may bite and leave their feet.
func on_pump_fake(p) -> void:
	for d in teams[1 - p.team]:
		if d == user_player and not autoplay:
			continue
		if flat_dist(d.pos, p.pos) > 2.4 or not d.on_ground() or d.state != Player.State.NORMAL:
			continue
		var chance := 0.45 if d.intense else 0.38
		if randf() < chance:
			d.contest_jump()
			if p == user_player or autoplay:
				_show_banner("BIT ON THE FAKE", 0.8)


func _coach(team: int, button: int) -> void:
	var c: Dictionary = coaching[team]
	var text := ""
	match button:
		0:
			c["focus"] = (int(c["focus"]) + 1) % FOCUS_NAMES.size()
			text = "OFFENCE: " + FOCUS_NAMES[c["focus"]]
		1:
			c["pressure"] = (int(c["pressure"]) + 1) % PRESSURE_NAMES.size()
			text = "DEFENCE: " + PRESSURE_NAMES[c["pressure"]]
		2:
			c["crash"] = not c["crash"]
			text = "CRASH THE BOARDS" if c["crash"] else "GET BACK ON D"
		3:
			c["help"] = not c["help"]
			text = "HELP DEFENCE ON" if c["help"] else "STAY HOME ON SHOOTERS"
	if team == human_team or autoplay:
		_show_banner(text, 1.2)


func coaching_text(team: int) -> String:
	var c: Dictionary = coaching[team]
	return "%s  ·  %s  ·  %s  ·  %s" % [FOCUS_NAMES[c["focus"]], PRESSURE_NAMES[c["pressure"]],
		"CRASH" if c["crash"] else "GET BACK", "HELP" if c["help"] else "NO HELP"]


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
	frontcourt = false
	count8_on = true
	count_8 = 0.0
	for p in players:
		p.clear_screen()
	if user_player != null and team != human_team:
		user_player = _closest_to_ball(human_team)


func _grab(p) -> void:
	var was_pass: bool = ball.is_pass
	var off_rim: bool = ball.rim_touched
	if was_pass:
		stats["passes_caught"] = stats.get("passes_caught", 0) + 1
	var from_team: int = ball.last_touch_team
	inbound_pass = false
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
	for p in players:
		p.catch_target = Vector3.INF
	if ball.prev_pos.distance_to(ball.position) > 0.6:
		ball.prev_pos = ball.position     # just let go of: nothing to sweep yet
	if ball.in_shot and not ball.rim_touched:
		# a shot on its way up can't be caught; only once it drops off the rim area
		if not (ball.vel.y < 0.0 and ball.position.y < 2.4):
			ball.prev_pos = ball.position
			return
	# whoever the ball is coming to reaches for it; it's theirs once it's in
	# their hands (or trapped against the chest), never snatched from a distance
	var best = null
	var best_d := 999.0
	for p in players:
		if p.catch_cd > 0.0 or p.state == Player.State.SHOOTING:
			continue
		var dxz := flat_dist(ball.position, p.pos)
		var reach: float = 2.3 * p.size * lerpf(1.0, p.rig.arm_k, 0.4) + p.jump_y + (0.25 if p.state == Player.State.CONTEST else 0.0)
		var grab_r: float = 0.9 if p.alley_t > 0.0 else 0.65
		var mine: bool = ball.is_pass and ball.pass_to == p
		# where the ball's path comes closest to his chest: that's where the
		# hands go to take it
		var chest_pt: Vector3 = p.pos + p.vel * 0.1 + Vector3(0.0, 1.15 * p.size + p.jump_y, 0.0)
		var v2: float = maxf(ball.vel.length_squared(), 0.01)
		var tt := clampf((chest_pt - ball.position).dot(ball.vel) / v2, 0.0, 0.6 if mine else 0.25)
		var meet: Vector3 = ball.position + ball.vel * tt + Vector3(0.0, -4.9 * tt * tt, 0.0)
		if mine and dxz < 9.0:
			# the man it's thrown to gets his hands up for it as soon as it's coming
			p.catch_target = meet
		if dxz > grab_r + 0.9 or ball.position.y > reach + 0.6:
			continue
		p.catch_target = meet
		# swept: a fast pass covers a fifth of a metre a tick
		var in_hand := 9.0
		for h in p.rig.hand_world:
			var c := Geometry3D.get_closest_point_to_segment(h, ball.prev_pos, ball.position)
			in_hand = minf(in_hand, h.distance_to(c))
		var chest: Vector3 = p.global_position + Vector3(0.0, (1.25 + p.jump_y / p.size) * p.size, 0.0)
		# a ball on or near the floor is scooped up from right at his feet
		var held: bool = in_hand < Ball.R + 0.1 or ball.position.distance_to(chest) < 0.3 * p.size \
			or (ball.position.y < 0.6 and dxz < 0.45)
		if not held or dxz > grab_r or ball.position.y > reach:
			continue
		if ball.is_pass and p.team != ball.pass_team:
			if ball.interception_rolls.has(p):
				continue
			ball.interception_rolls[p] = true
			if randf() > ball.intercept_p:
				continue
		if dxz < best_d:
			best_d = dxz
			best = p
	ball.prev_pos = ball.position
	if best != null:
		_grab(best)


func _check_out_of_bounds() -> void:
	var bp: Vector3 = ball.position
	if bp.y > Ball.R + 0.03:
		return      # out of bounds is the ball touching the floor out there
	if absf(bp.x) > Court.HALF_L + 0.1 or absf(bp.z) > Court.HALF_W + 0.1:
		var lt: int = ball.last_touch_team
		var team := 1 - (lt if lt >= 0 else offense)
		var spot := Vector3(clampf(bp.x, -Court.HALF_L + 0.5, Court.HALF_L - 0.5), 0.0, clampf(bp.z, -Court.HALF_W + 0.5, Court.HALF_W - 0.5))
		if autoplay:
			print("  ball out at %.1f,%.1f vel %s pass %s inbound %s off rim %s last t%d" % [bp.x, bp.z, ball.vel, ball.is_pass, inbound_pass, ball.rim_touched, ball.last_touch_team])
		_dead_ball(team, spot, 1.0, "OUT OF BOUNDS")


func _dead_ball(team: int, spot: Vector3, delay: float, text: String) -> void:
	phase = "dead"
	inbound_pass = false
	inbounder = null
	phase_t = delay
	next_inbound = {"team": team, "spot": spot}
	if text != "":
		_show_banner(text, delay + 0.4)
	if ball.holder != null:
		var h = ball.holder
		ball.holder = null
		ball.vel = Vector3(0.0, 1.5, 0.0) + h.vel * 0.3
	ball.in_shot = false


func _inbound(team: int, spot: Vector3, from_oob := false) -> void:
	phase = "live"
	offense = team
	for p in players:
		p.clear_screen()
	shot_clock = SHOT_CLOCK
	frontcourt = false
	count_8 = 0.0
	inbounder = null
	if from_oob:
		spot = _oob_spot(spot)
	count8_on = spot.x * attack_side(team) < 0.0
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
	if from_oob:
		# face into the court to throw it in
		var into := Vector3(-spot.x * 0.4, 0.0, -spot.z)
		if absf(spot.z) <= Court.HALF_W:
			into = Vector3(-signf(spot.x), 0.0, -spot.z * 0.1)
		best.facing = atan2(into.x, into.z)
		inbounder = best
		inbound_spot = spot
		inbound_t = 0.0
	best.state = Player.State.NORMAL
	best.sync_transform()
	ball.holder = best
	ball.in_shot = false
	ball.is_pass = false
	ball.rim_touched = false
	ball.last_touch_team = team
	best.on_catch(best.global_transform * Vector3(0.3, 1.0, 0.3))
	grace = 99.0 if from_oob else 1.5
	if user_player != null:
		user_player = best if team == human_team else _closest_to_ball(human_team)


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
func _inbound_inputs(inputs: Dictionary, dt: float) -> void:
	if inbounder == null:
		return
	if ball.holder != inbounder:
		inbounder = null
		inbound_pass = ball.holder == null
		grace = 0.6
		return
	inbound_t += dt
	var inp = inputs[inbounder]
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
	var cpu: bool = autoplay or inbounder != user_player
	if cpu and inbound_t > 0.9:
		# a short throw to the most open teammate close by; never a long bomb
		var best = null
		var best_open := -1.0
		for t in teams[inbounder.team]:
			if t == inbounder or flat_dist(t.pos, inbounder.pos) > 8.0 or ai._inbound_role(t, self) < 0:
				continue
			if Vector2(t.vel.x, t.vel.z).length() > 2.0 and inbound_t < 3.5:
				continue    # wait for him to come back and show his hands
			var open: float = ai._nearest_opp_dist(t, self)
			if open > best_open:
				best_open = open
				best = t
		inp.pass_pressed = false
		if best != null and (best_open > 1.3 or inbound_t > 2.6):
			inp.pass_pressed = true
			inp.pass_target = best.idx
			inp.pass_kind = "chest"
	if inbound_t >= 5.0:
		var team: int = 1 - inbounder.team
		var spot := inbound_spot
		inbounder = null
		_dead_ball(team, spot, 1.0, "5 SECOND VIOLATION")


## The CPU ball handler knows the lines: it never dribbles out of bounds or
## back over half court once the ball is in the frontcourt.
func _cpu_line_sense(inputs: Dictionary) -> void:
	var h = ball.holder
	if h == null or h == inbounder or (h == user_player and not autoplay):
		return
	var inp = inputs[h]
	var m := Vector2(inp.move.x, inp.move.y)
	var lim_x := Court.HALF_L - 0.9
	var lim_z := Court.HALF_W - 0.9
	if absf(h.pos.x) > lim_x and m.x * signf(h.pos.x) > 0.0:
		m.x = -signf(h.pos.x) * 0.3
	if absf(h.pos.z) > lim_z and m.y * signf(h.pos.z) > 0.0:
		m.y = -signf(h.pos.z) * 0.3
	var side := float(attack_side(h.team))
	if frontcourt and h.team == offense and h.pos.x * side < 1.2 and m.x * side < 0.0:
		m.x = side * 0.3
	inp.move = m


## Stepping out with the ball, the 8-second count and over-and-back.
func _check_court_rules(dt: float) -> void:
	var h = ball.holder
	if h != null and h != inbounder and h.jump_y < 0.02:
		if absf(h.pos.x) > Court.HALF_L - 0.05 or absf(h.pos.z) > Court.HALF_W - 0.05:
			if autoplay:
				print("  stepped out t%d %s at %.2f,%.2f state %s move %s" % [h.team, h.role, h.pos.x, h.pos.z, h.state, h.move_kind])
			_dead_ball(1 - h.team, h.pos, 1.0, "OUT OF BOUNDS")
			return
	if inbounder != null:
		return
	var side := float(attack_side(offense))
	if h == null and ball.last_touch_team != offense:
		# the defence got a hand on it: no backcourt rules until it's settled
		frontcourt = false
		count8_on = false
	if h != null and h.team == offense:
		var x: float = h.pos.x * side
		if not frontcourt and x > 0.15 and ball.position.x * side > 0.0:
			frontcourt = true
			count8_on = false
		elif frontcourt and x < -0.1:
			if autoplay:
				print("  backcourt t%d %s at %.2f,%.2f vel %s state %s" % [h.team, h.role, h.pos.x, h.pos.z, h.vel, h.state])
			_dead_ball(1 - offense, Vector3(h.pos.x, 0.0, h.pos.z), 1.0, "BACKCOURT VIOLATION")
			return
	if count8_on and not frontcourt and not ball.in_shot:
		count_8 += dt
		if count_8 > 8.0:
			count8_on = false
			_dead_ball(1 - offense, Vector3(-side * 2.0, 0.0, Court.HALF_W), 1.0, "8 SECOND VIOLATION")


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
	if phase != "live" or not ft.is_empty():
		return
	if inbounder != null and ball.holder == inbounder:
		return      # the clock starts when the ball is touched in bounds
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
				_inbound(next_inbound["team"], next_inbound["spot"], true)
		"buzzer":
			if not ball.in_shot:
				_end_quarter()
		"ft_setup":
			phase_t -= dt
			if phase_t <= 0.0:
				_ft_line_up()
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
		if autoplay:
			print("  bodies: closest %.2f m, ticks with an overlap under 0.5 m: %d" % [stats.get("closest", 9.0), stats.get("overlaps", 0)])
		return
	_show_banner("END OF %s" % _period_name(), 2.5)
	if autoplay:
		print("  bodies: closest %.2f m, ticks with an overlap under 0.5 m: %d" % [stats.get("closest", 9.0), stats.get("overlaps", 0)])
		print("  passes: %d thrown, %d caught" % [stats.get("passes", 0), stats.get("passes_caught", 0)])
	quarter += 1
	phase = "break"
	phase_t = 2.5


# ---------------------------------------------------------------- scoring

func _on_through_hoop(side: int) -> void:
	if not phase_is_live():
		return
	var team := 0 if side == attack_side(0) else 1
	if not ft.is_empty() and ball.shot.get("type", "") == "FREE THROW":
		_ft_made(team, side)
		return
	var pts := 2
	var how := ""
	if ball.shot.get("team", -1) == team:
		pts = ball.shot.get("points", 2)
		stats["fgm"][team] += 1
		var kind: String = ball.shot.get("type", "")
		if kind == "DUNK" or kind == "POST DUNK":
			how = "  ·  SLAM!"
		elif kind == "ALLEY-OOP":
			how = "  ·  ALLEY-OOP!"
		elif kind != "JUMPER" and kind != "LAYUP":
			how = "  ·  " + kind
		if ball.shot.get("bumped", false):
			how += "  ·  THROUGH CONTACT"
	var clean: bool = not ball.rim_touched
	if clean and how == "":
		how = "  ·  SWISH"
	score[team] += pts
	court.swish(side)
	sfx.swish(clean)
	ball.vel = Vector3(ball.vel.x * 0.2, ball.vel.y * 0.4, ball.vel.z * 0.2)
	ball.in_shot = false
	ball.shot = {}
	_show_banner("+%d  %s%s" % [pts, TEAM_NAMES[team], how], 1.6)
	if not foul_shot.is_empty() and foul_shot["shooter"].team == team:
		# counts, and he goes to the line for one more
		_show_banner("AND ONE!  ·  +%d  %s%s" % [pts, TEAM_NAMES[team], how], 1.8)
		_start_free_throws(foul_shot["shooter"], 1, 1.6)
		return
	if phase == "buzzer":
		_end_quarter()
		return
	var other := 1 - team
	_dead_ball(other, Vector3(side * (Court.HALF_L - 0.6), 0.0, 1.2), 1.5, "")


## Goaltending: the basket counts and the other team takes it out.
func _goaltend(team: int, by) -> void:
	var pts: int = ball.shot.get("points", 2)
	score[team] += pts
	stats["fgm"][team] += 1
	last_shot["grade"] = "GOALTENDING"
	last_shot["made"] = true
	ball.shot = {}
	_show_banner("GOALTENDING  ·  +%d  %s" % [pts, TEAM_NAMES[team]], 1.6)
	if autoplay:
		print("  goaltending by t%d %s" % [by.team, by.role])
	var side := attack_side(team)
	_dead_ball(1 - team, Vector3(side * (Court.HALF_L - 0.6), 0.0, 1.2), 1.5, "")


func _on_ball_floor() -> void:
	ball.in_shot = false
	sfx.bounce(ball.vel.y / 5.0)


# ---------------------------------------------------------------- shooting

func on_shot_start(_p) -> void:
	live_contest = 0.0
	# a shot ends the backcourt rules for this trip: an offensive rebound
	# can be taken anywhere
	frontcourt = false
	count8_on = false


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
	hw *= 1.0 - 0.3 * p.shot_contact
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
	if kind in ["DUNK", "POST DUNK"] and flat_dist(start, hoop) > 0.75:
		kind = "LAYUP"      # held up short of the rim: it goes up soft, not thrown down
	var close: bool = sp["close"]
	var cres := contest_at(p, start)
	var contest: float = cres[0]
	var blocker = cres[1]
	# how much the contest bites depends on the shot: fades, hooks, floaters
	# and dunks are harder to bother than a set jumper
	var contact: float = p.shot_contact
	var eff: float = clampf(contest * sp["contest"] + contact * 0.45, 0.0, 1.0)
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

	ball.holder = null
	ball.position = start
	ball.last_touch_team = p.team
	ball.in_shot = true
	ball.rim_touched = false
	ball.is_pass = false
	ball.shot = {"team": p.team, "points": 1 if free_throw else (3 if three else 2), "shooter": p, "type": kind, "bumped": contact > 0.3}
	p.catch_cd = 0.6
	if not free_throw:
		stats["fga"][p.team] += 1
	if grade == "GREEN" and p == user_player:
		stats["greens"] += 1

	last_shot = {
		"team": p.team, "grade": grade, "contest": contest, "label": contest_label(contest),
		"chance": make_p, "fill": fill, "hw": hw, "t": 0.0, "shooter": p,
		"user": p == user_player, "points": 1 if free_throw else (3 if three else 2), "type": kind,
		"bumped": contact > 0.15,
	}

	if autoplay:
		print("  @%.2f shot t%d %s %s d=%.1f fill=%.2f/%.2f %s c=%.2f hit=%.2f p=%.2f" % [sim_time, p.team, p.role, kind, dist, fill, p.ai_release_at, grade, contest, contact, make_p])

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
		"DUNK", "POST DUNK", "ALLEY-OOP":
			apex = maxf(start.y + 0.05, Court.RIM_H + 0.2)
		"LAYUP", "HOP LAYUP", "POST LAYUP", "DROP STEP", "STEP THROUGH":
			# laid in soft off the fingertips: only just up over the front of
			# the rim from close in, a little more arc from further out
			apex += 0.24 + 0.16 * flat_dist(start, target)
		"FLOATER":
			apex += 2.0 + dist * 0.05
		"HOOK", "POST HOOK":
			apex += 1.4
		_:
			apex += 1.0 + dist * 0.1
	if made:
		ball.vel = _plan_make(kind, start, side, apex)
	else:
		ball.vel = launch_velocity(start, target, apex)


const BANK_SHOTS := ["LAYUP", "HOP LAYUP", "POST LAYUP", "DROP STEP", "STEP THROUGH", "FLOATER", "HOOK", "POST HOOK"]


## The path a make takes in. Straight at the rim (jumpers a touch off the
## middle now and then, so not every make is a swish), or for a layup or
## hook from an angle, off the glass. Every path is flown with the ball's
## own physics before it's used, so a make really drops: if the first idea
## would catch the front of the rim, a higher arc or the glass is tried.
func _plan_make(kind: String, start: Vector3, side: int, apex: float) -> Vector3:
	var hoop := Court.hoop_pos(side)
	var cands := []      # [target, apex]
	var rel := Vector2(start.x - hoop.x, start.z - hoop.z)
	# from the side of the rim rather than in front of it
	var angle := atan2(absf(rel.y), absf(rel.x))
	var bank := kind in BANK_SHOTS and rel.length() < 3.2 and angle > deg_to_rad(28.0) and rel.length() > 0.35
	var direct := []
	if kind in ["JUMPER", "RHYTHM SHOT", "STEPBACK", "FADEAWAY", "HOP SHOT", "SPIN JUMPER", "POST FADE", "POST HOP"] and randf() < 0.45:
		var r := randf_range(0.03, 0.075)
		var a := randf() * TAU
		direct.append([hoop + Vector3(cos(a) * r, 0.0, sin(a) * r), apex])
	for up in [0.0, 0.12, 0.25, 0.4, 0.6]:
		direct.append([hoop, apex + up])
	var glass := []
	if kind in BANK_SHOTS and rel.length() > 0.35:
		# off the glass: high on the square, on the shooter's side, so it
		# comes off toward the middle of the rim
		var bx: float = (Court.BOARD_X - Ball.R - 0.005) * side
		var dx: float = absf(bx - start.x)
		var zb0: float = 0.385 * start.z / (dx + 0.385)
		for yb in [3.28, 3.38, 3.5, 3.2]:
			for zk in [1.0, 0.7, 1.3]:
				for up in [0.05, 0.18, 0.32]:
					glass.append([Vector3(bx, yb, zb0 * zk), maxf(start.y, yb) + up])
	cands = (glass + direct) if bank and randf() < 0.8 else (direct + glass)
	for c in cands:
		var v := launch_velocity(start, c[0], c[1])
		if Ball.fly(start, v, side)["in"]:
			return v
	return launch_velocity(start, hoop, apex)


# ---------------------------------------------------------------- passing / steals

## Pass kinds: chest (A), bounce (B), lob (Y), alley (double Y), flashy
## (RB + right stick). target_idx picks a teammate (icon pass); -1 picks the
## one most in line with dir.
func do_pass(p, target_idx: int, dir: Vector3, kind := "chest") -> bool:
	var mates: Array = teams[p.team]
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
	var dist := flat_dist(start, best.pos)
	var v := Vector3.ZERO
	var intercept := 0.35
	match kind:
		"bounce":
			# off the floor a little past halfway, up into the receiver's hands
			var t := clampf(dist / 10.0, 0.25, 1.2)
			var to: Vector3 = best.pos + best.vel * t - start
			to.y = 0.0
			var t1 := t * 0.55
			v = to / t
			v.y = (Ball.R - start.y + 0.5 * 9.8 * t1 * t1) / t1
			intercept = 0.2
		"lob":
			var lead: Vector3 = best.pos + best.vel * clampf(dist / 9.0, 0.5, 1.6)
			var target := lead + Vector3(0.0, 2.0, 0.0)
			v = launch_velocity(start, target, maxf(start.y, target.y) + 1.6 + dist * 0.12)
			intercept = 0.15
		"flashy":
			var t := clampf(dist / 15.0, 0.12, 1.0)
			var target: Vector3 = best.pos + best.vel * t + Vector3(0.0, 1.2, 0.0)
			v = (target - start) / t + Vector3(0.0, 0.5 * 9.8 * t, 0.0)
			intercept = 0.3
			if p == user_player or autoplay:
				_show_banner("NO-LOOK PASS", 0.8)
		_:
			var t := clampf(dist / 13.0, 0.15, 1.3)
			# chest high and a forearm out in front of him, toward the passer:
			# his hands come out to take it there
			var meet: Vector3 = best.pos + best.vel * t
			var back := Vector3(start.x - meet.x, 0.0, start.z - meet.z).normalized()
			var target: Vector3 = meet + back * 0.4 * best.size + Vector3(0.0, 1.2 * best.size, 0.0)
			v = (target - start) / t + Vector3(0.0, 0.5 * 9.8 * t, 0.0)
	_launch_pass(p, start, v, intercept)
	ball.pass_to = best
	return true


func _launch_pass(p, start: Vector3, v: Vector3, intercept: float) -> void:
	ball.holder = null
	ball.position = start
	ball.vel = v
	ball.is_pass = true
	ball.pass_team = p.team
	ball.intercept_p = intercept
	ball.in_shot = false
	ball.rim_touched = false
	ball.last_touch_team = p.team
	ball.interception_rolls = {}
	ball.pass_to = null
	ball.prev_pos = start
	p.catch_cd = 0.4
	stats["passes"] = stats.get("passes", 0) + 1


## The teammate best placed to finish at the rim for an alley-oop.
func alley_receiver(p):
	var hoop := hoop_of(p.team)
	var best = null
	var best_s := 999.0
	for m in teams[p.team]:
		if m == p or m.screen_set:
			continue
		var d := flat_dist(m.pos, hoop)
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
	var hoop := hoop_of(p.team)
	var from := Vector3(r.pos.x - hoop.x, 0.0, r.pos.z - hoop.z)
	if from.length() < 0.1:
		from = Vector3(-attack_side(p.team), 0.0, 0.0)
	var spot := Vector3(hoop.x, 0.0, hoop.z) + from.normalized() * 1.1
	var start: Vector3 = p.held_ball_world()
	var target := spot + Vector3(0.0, 3.1, 0.0)
	# float it long enough for the receiver to get there and go up
	var need := flat_dist(r.pos, spot) / 6.5 + 0.45
	var apex := maxf(start.y, target.y) + 0.6
	var v := Vector3.ZERO
	var t := 0.0
	for i in 20:
		v = launch_velocity(start, target, apex)
		t = (v.y + sqrt(2.0 * 9.8 * maxf(apex - target.y, 0.05))) / 9.8
		if t >= need:
			break
		apex += 0.3
	_launch_pass(p, start, v, 0.12)
	r.alley_t = t + 0.25
	r.alley_spot = spot
	if p == user_player or autoplay:
		_show_banner("ALLEY-OOP LOB", 0.8)
	return true


## A dribble move right in front of a defender can leave them flat-footed.
func on_dribble_move(p, _kind: String, ankles: float) -> void:
	for d in teams[1 - p.team]:
		if flat_dist(d.pos, p.pos) < 1.5 and d.on_ground() and d.state == Player.State.NORMAL:
			var chance := (0.15 if d == user_player else 0.28) * ankles
			if d.intense:
				chance *= 0.4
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


## Distance from a point to the segment a hand moved along this frame.
static func _seg_dist(pt: Vector3, a: Vector3, b: Vector3) -> float:
	var ab := b - a
	var l2 := ab.length_squared()
	if l2 < 0.000001:
		return pt.distance_to(a)
	var u := clampf((pt - a).dot(ab) / l2, 0.0, 1.0)
	return pt.distance_to(a + ab * u)


const HAND_R := 0.06          # a hand's reach around its centre for touching the ball
const LIMB_MAX_V := 9.0       # m/s: fastest a leg segment really moves (filters pose snaps)
const GRIP := 2.2             # m/s: a hit on a ball in the palm has to change its speed this much


## The ball is only lost to what touches it, and goes where the touch sends
## it. A swipe that meets the ball knocks it along the hand's motion; one that
## meets it in the dribbler's palm has to hit hard enough to beat their grip.
## A dribble that meets a defender's shin, knee or foot bounces off that leg.
func _hand_contacts() -> void:
	var h = ball.holder
	if h.state == Player.State.SHOOTING or grace > 0.0:
		return
	var bp: Vector3 = ball.position
	var in_palm: bool = h.dribble_phase < 0.1 or h.dribble_phase > 0.9 or h.protecting or h.posting
	for p in teams[1 - h.team]:
		if p.state == Player.State.STEAL and not p.steal_hit and p.state_t > 0.04 and p.state_t < 0.34:
			var k: int = 1 if p.steal_hand > 0.0 else 0
			var a: Vector3 = p.rig.hand_prev[k]
			var b: Vector3 = p.rig.hand_world[k]
			var hit := _seg_closest(bp, a, b)
			if bp.distance_to(hit) < Ball.R + HAND_R:
				p.steal_hit = true
				var nv := _bounce(ball.vel, p.rig.hand_vel[k].limit_length(14.0), _normal(bp, hit, p.rig.hand_vel[k]), 0.45, 0.35)
				# held in the palm, the dribbler's hand moves with the ball: the
				# hit has to change its speed by more than the grip can hold
				var grip := GRIP if in_palm else 0.0
				if (nv - ball.vel).length() > grip:
					_knock_loose(h, p, nv, "STRIPPED!" if in_palm else "POKED LOOSE!")
					return
		if not in_palm:
			var leg := _leg_contact(p, bp)
			if not leg.is_empty():
				var nv2 := _bounce(ball.vel, leg["v"], leg["n"], 0.55, 0.25)
				if OS.get_environment("LEG_DEBUG") != "":
					print("    leg %s: ball %.2f,%.2f,%.2f  def-hold %.2f  ball-def %.2f  ball-hold %.2f  phase %.2f  legv %.1f" % [leg["part"], bp.x, bp.y, bp.z, flat_dist(p.pos, h.pos), flat_dist(bp, p.pos), flat_dist(bp, h.pos), h.dribble_phase, leg["v"].length()])
				_knock_loose(h, p, nv2, "OFF THE LEG!" if leg["part"] != "foot" else "OFF THE FOOT!")
				ball.position = leg["at"] + leg["n"] * (Ball.R + leg["r"] + 0.005)
				return


static func _seg_closest(pt: Vector3, a: Vector3, b: Vector3) -> Vector3:
	var ab := b - a
	var l2 := ab.length_squared()
	if l2 < 0.000001:
		return a
	return a + ab * clampf((pt - a).dot(ab) / l2, 0.0, 1.0)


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
			var at := _seg_closest(bp, a, b)
			if bp.distance_to(at) < Ball.R + sg[2]:
				var ab := b - a
				var u := 0.0 if ab.length_squared() < 0.000001 else clampf((at - a).dot(ab) / ab.length_squared(), 0.0, 1.0)
				var was: Vector3 = (lp[o + sg[0]] as Vector3).lerp(lp[o + sg[1]], u)
				var v: Vector3 = ((at - was) / maxf(p.rig.frame_dt, 0.001)).limit_length(LIMB_MAX_V)
				return {"at": at, "n": _normal(bp, at, v), "v": v, "r": sg[2], "part": sg[3]}
	return {}


func _knock_loose(h, by, v: Vector3, text: String) -> void:
	ball.holder = null
	ball.vel = v
	ball.is_pass = false
	ball.in_shot = false
	ball.last_touch_team = by.team
	h.catch_cd = 0.5
	by.catch_cd = 0.12
	stats["steals"] = stats.get("steals", 0) + 1
	_show_banner(text, 1.0)
	if autoplay:
		print("  loose t%d %s by %s: %s" % [h.team, h.role, by.role, text])


## A shot on its way up meets a defender's hand: it bounces off the hand,
## taking some of the hand's speed. Nothing is decided by dice.
func _block_contacts() -> void:
	var bp: Vector3 = ball.position
	var st: int = ball.shot.get("team", -1)
	if st < 0:
		return
	for p in teams[1 - st]:
		if p.jump_y < 0.05 and bp.y > 2.2:
			continue
		for k in 2:
			var a: Vector3 = p.rig.hand_prev[k]
			var b: Vector3 = p.rig.hand_world[k]
			if _seg_dist(bp, a, b) < Ball.R + HAND_R:
				var at := _seg_closest(bp, a, b)
				var hv: Vector3 = p.rig.hand_vel[k]
				var nrm := _normal(bp, at, hv)
				if (ball.vel - hv).dot(nrm) >= 0.0:
					continue
				# on its way down above the rim with a chance to go in: goaltending
				var hoop := hoop_of(st)
				var goaltend: bool = ball.vel.y < 0.0 and bp.y > Court.RIM_H + 0.05 and flat_dist(bp, hoop) < 1.6
				ball.vel = _bounce(ball.vel, hv, nrm, 0.4, 0.3)
				ball.position = at + nrm * (Ball.R + HAND_R + 0.005)
				ball.in_shot = false
				ball.last_touch_team = p.team
				if goaltend:
					_goaltend(st, p)
					return
				last_shot["grade"] = "BLOCKED"
				last_shot["chance"] = 0.0
				last_shot["made"] = false
				stats["blocks"] = stats.get("blocks", 0) + 1
				_show_banner("BLOCKED!", 1.2)
				if autoplay:
					print("  blocked t%d by %s" % [st, p.role])
				return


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
	if p.intense:
		chance += 0.03
	if h.protecting or h.posting:
		chance *= 0.4           # ball shielded with the body
	if randf() < chance:
		ball.holder = null
		var poke: Vector3 = me_side.normalized() if me_side.length() > 0.01 else p.forward_vec()
		ball.vel = poke * 3.0 + Vector3(0.0, 1.5, 0.0)
		ball.is_pass = false
		ball.in_shot = false
		ball.last_touch_team = p.team
		h.catch_cd = 0.5
		_show_banner("STEAL!", 1.0)


# ---------------------------------------------------------------- set plays

## A set play the CPU runs from a fixed start, for testing one situation and
## recording it. The scripted players only press buttons; the outcome is
## still decided by the simulation (a block only happens if a hand meets the
## ball). block_layup: a wing drives baseline-side past his man and lays it up
## into a rim protector waiting at the restricted area.
func start_scenario(name: String) -> void:
	scenario = name
	if name == "lineup":
		# the home five side by side at centre court, for comparing body types
		_reset_positions(0)
		for p in teams[1]:
			p.pos = Vector3(-11.0, 0.0, (p.idx - 2) * 1.5)
			p.sync_transform()
		for p in teams[0]:
			p.pos = Vector3((p.idx - 2) * 1.1, 0.0, 0.0)
		_inbound(0, teams[0][2].pos)
		for p in teams[0]:
			p.facing = 0.0
			p.sync_transform()
		phase = "dead"
		phase_t = 9999.0
		_sc = {"lineup": true}
		return
	if name in ["dribble_moves", "walk_dribble", "still_moves", "guarded_moves", "solo_moves"]:
		# the point guard alone at the top, running through the dribble moves
		_reset_positions(0)
		var pg = teams[0][0]
		var k0 := 0
		for p in players:
			if p != pg:
				p.pos = Vector3(-Court.RIM_X * float(attack_side(0)) * 0.55, 0.0, (k0 - 4.5) * 1.4)
				p.sync_transform()
				k0 += 1
		_sc = {"moves": true, "walk": name == "walk_dribble", "still": not name in ["dribble_moves", "walk_dribble", "solo_moves"], "drv": pg, "t": 0.0, "i": -1,
			"order": ["CROSSOVER", "BETWEEN THE LEGS", "BEHIND THE BACK", "HESITATION", "SPIN", "TURN AROUND"] if name == "solo_moves" else ["CROSSOVER", "BETWEEN THE LEGS", "HESITATION"],
			"spot": Vector3(Court.RIM_X * float(attack_side(0)) - float(attack_side(0)) * 8.5, 0.0, 0.0)}
		pg.pos = _sc["spot"]
		pg.sync_transform()
		_inbound(0, pg.pos)
		if name == "guarded_moves":
			# one defender up on him in his stance, sliding with the ball
			_sc["guard"] = teams[1][0]
		grace = 99.0
		return
	if name == "one_on_one":
		_one_on_one_setup()
		return
	if not name in ["block_layup", "solo_layup", "solo_dunk", "solo_jumper", "contest_jumper", "foul_layup", "foul_jumper"]:
		return
	var s := float(attack_side(0))
	var hx: float = Court.RIM_X * s
	_reset_positions(0)
	var side := 1.0 if randf() < 0.5 else -1.0
	var drv = teams[0][1]
	var big = teams[1][4]
	var trail = teams[1][1]
	var spots := [Vector3(hx - s * 7.5, 0.0, -side * 1.5), Vector3(hx - s * 6.5, 0.0, -side * 6.2),
		Vector3(hx - s * 1.0, 0.0, -side * 6.8), Vector3(hx - s * 4.5, 0.0, -side * 4.0)]
	var k := 0
	for p in teams[0]:
		if p != drv:
			p.pos = spots[k]
			k += 1
	k = 0
	for p in teams[1]:
		if p != big and p != trail:
			p.pos = spots[[0, 1, 3][k]].lerp(Vector3(hx, 0.0, 0.0), 0.2)
			k += 1
	drv.pos = Vector3(hx - s * randf_range(6.2, 7.0), 0.0, side * randf_range(2.6, 3.6))
	trail.pos = drv.pos + Vector3(-s * 0.9, 0.0, -side * 0.5)
	big.pos = Vector3(hx - s * randf_range(1.2, 1.7), 0.0, side * randf_range(0.0, 0.7))
	for p in players:
		p.facing = atan2(s if p.team == 0 else -s, 0.0)
		p.sync_transform()
	_inbound(0, drv.pos)
	grace = 99.0
	_sc = {"drv": drv, "big": big, "t": 0.0, "shot": false, "jumped": false,
		"lead": randf_range(0.0, 0.12), "aim_z": randf_range(-0.4, 0.4),
		"solo": name.begins_with("solo"),
		"dunk": name == "solo_dunk", "jumper": name.ends_with("jumper"),
		"foul": name.begins_with("foul"), "trail": trail}
	if name == "foul_layup":
		# the help comes late from the weak side and flies in at the layup
		big.pos = Vector3(hx - s * 2.6, 0.0, -side * 3.4)
		big.reckless = true
		big.sync_transform()
	elif name == "foul_jumper":
		# the man he beat chases from behind and runs into him on the pull-up
		big.pos = Vector3(hx - s * 0.6, 0.0, -side * 5.0)
		trail.pos = drv.pos + Vector3(-s * 2.2, 0.0, -side * 0.3)
		big.sync_transform()
		trail.sync_transform()
	if _sc["solo"]:
		# everyone else waits at the other end, so the move can be seen on its own
		k = 0
		for p in players:
			if p != drv:
				p.pos = Vector3(-hx * 0.55, 0.0, (k - 4.5) * 1.4)
				p.sync_transform()
				k += 1


## one_on_one: a guard with the ball at the top against one defender, both
## played by the CPU as in a game; everyone else waits at the other end. When
## the possession ends (a basket, a stop, a turnover) they go again.
func _one_on_one_setup() -> void:
	var s := float(attack_side(0))
	var hx: float = Court.RIM_X * s
	_reset_positions(0)
	var att = teams[0][_sc.get("next_att", 0)]
	var dfn = teams[1][_sc.get("next_att", 0)]
	var k := 0
	for p in players:
		if p != att and p != dfn:
			p.pos = Vector3(-hx * 0.6, 0.0, (k - 3.5) * 1.6)
			p.vel = Vector3.ZERO
			p.sync_transform()
			k += 1
	var z := randf_range(-2.0, 2.0)
	att.pos = Vector3(hx - s * 8.2, 0.0, z)
	dfn.pos = Vector3(hx - s * 6.7, 0.0, z * 0.8)
	att.facing = atan2(s, 0.0)
	dfn.facing = atan2(-s, 0.0)
	for p in [att, dfn]:
		p.vel = Vector3.ZERO
		p.sync_transform()
		p.rig._feet_ready = false
	var reps: int = _sc.get("reps", 0)
	_inbound(0, att.pos)
	grace = 0.8
	_sc = {"one": true, "att": att, "dfn": dfn, "t": 0.0, "end_t": -1.0, "reps": reps + 1,
		"next_att": (reps + 1) % 5}
	if autoplay:
		print("  1v1 #%d @%.2f %s (%s) vs %s (%s)" % [reps + 1, sim_time, att.role, att.body, dfn.role, dfn.body])


func _scenario_one(inputs: Dictionary, dt: float) -> void:
	_sc["t"] += dt
	var att = _sc["att"]
	var dfn = _sc["dfn"]
	for p in players:
		if p != att and p != dfn:
			var q = inputs[p]
			q.move = Vector2.ZERO
			q.sprint = false
			q.jump_pressed = false
			q.steal_pressed = false
			q.hands_up = false
	inputs[att].pass_pressed = false      # nobody to pass to
	inputs[att].screen = false
	var over: bool = phase != "live" or (ball.holder != null and ball.holder.team != att.team) \
		or (ball.holder == null and not ball.in_shot and _sc["t"] > 1.0 and ball.position.y < 0.3) or _sc["t"] > 12.0
	if over and _sc["end_t"] < 0.0:
		_sc["end_t"] = _sc["t"]
	if _sc["end_t"] >= 0.0 and _sc["t"] - _sc["end_t"] > 1.2:
		phase = "live"
		_one_on_one_setup()


func _scenario_inputs(inputs: Dictionary, dt: float) -> void:
	if _sc.is_empty():
		return
	if _sc.has("one"):
		_scenario_one(inputs, dt)
		return
	if _sc.has("lineup"):
		for p in players:
			inputs[p].move = Vector2.ZERO
			inputs[p].sprint = false
			inputs[p].jump_pressed = false
			inputs[p].steal_pressed = false
			inputs[p].hands_up = p.team == 0
		return
	if _sc.has("moves"):
		_scenario_moves(inputs, dt)
		return
	_sc["t"] += dt
	var drv = _sc["drv"]
	var big = _sc["big"]
	var hoop := hoop_of(0)
	var ind = inputs[drv]
	var inb = inputs[big]
	if ball.holder == drv and drv.state == Player.State.NORMAL and not _sc["shot"]:
		# attack the rim, aiming a little off the defender
		var aim := Vector3(hoop.x, 0.0, _sc["aim_z"])
		var to := Vector2(aim.x - drv.pos.x, aim.z - drv.pos.z)
		ind.move = to.normalized()
		ind.sprint = true
		ind.shoot = false
		ind.pass_pressed = false
		ind.stick_flick = Vector2.ZERO
		ind.shot_stick = Vector2.ZERO
		ind.screen = false
		ind.lt = false
		if _sc["jumper"] and flat_dist(drv.pos, hoop) < 5.6:
			# pull up: stop, square up, then rise
			ind.move = Vector2.ZERO
			ind.sprint = false
			if Vector2(drv.vel.x, drv.vel.z).length() < 0.6:
				_sc["shot"] = true
				ind.shoot = true
		elif not _sc["jumper"] and flat_dist(drv.pos, hoop) < drv.gather_dist() - 0.15:
			_sc["shot"] = true
			ind.shoot = true
			ind.sprint = _sc["dunk"]
	elif _sc["shot"] and drv.state == Player.State.SHOOTING and not drv.shot_released:
		# hold through the gather, let it go at the top of the jump
		ind.shoot = drv.shot_fill < GREEN_CENTER - 0.03
		ind.sprint = _sc["dunk"]
	if _sc["solo"]:
		for p in players:
			if p != drv:
				var q = inputs[p]
				q.move = Vector2.ZERO
				q.sprint = false
				q.jump_pressed = false
				q.steal_pressed = false
				q.hands_up = false
		return
		ind.move = Vector2(hoop.x - drv.pos.x, hoop.z - drv.pos.z).normalized()
	if _sc["foul"]:
		_scenario_foul(inputs, drv, big)
		return
	# the rim protector holds his ground between ball and rim, then goes up
	if not _sc["jumped"]:
		var guard := Vector3(hoop.x, 0.0, 0.0).lerp(drv.pos, 0.3)
		var to_g := Vector2(guard.x - big.pos.x, guard.z - big.pos.z)
		inb.move = to_g.normalized() * clampf(to_g.length() * 2.0, 0.0, 1.0) if to_g.length() > 0.15 else Vector2.ZERO
		inb.sprint = false
		inb.steal_pressed = false
		inb.hands_up = true
		inb.jump_pressed = false
		if drv.state == Player.State.SHOOTING:
			var jt: float = float(drv.shot_params()["jump_at"])
			if drv.state_t >= jt - 0.12 + _sc["lead"]:
				_sc["jumped"] = true
				inb.jump_pressed = true
				var to_b := Vector2(drv.pos.x - big.pos.x, drv.pos.z - big.pos.z)
				inb.move = to_b.normalized()


## foul_layup / foul_jumper: a late help defender flies sideways into the
## layup, or the beaten defender chases and runs into the pull-up from
## behind. The collision, the knock and the call all come from the bodies.
func _scenario_foul(inputs: Dictionary, drv, big) -> void:
	var inb = inputs[big]
	var trail = _sc["trail"]
	var it = inputs[trail]
	for q in [inb, it]:
		q.steal_pressed = false
		q.hands_up = true
		q.jump_pressed = false
		q.move = Vector2.ZERO
		q.sprint = false
	if _sc["jumper"]:
		var to := Vector2(drv.pos.x - trail.pos.x, drv.pos.z - trail.pos.z)
		it.move = to.normalized()
		it.sprint = true
		return
	trail.vel *= 0.9
	if not _sc["jumped"]:
		var to := Vector2(drv.pos.x - big.pos.x, drv.pos.z - big.pos.z)
		inb.move = to.normalized()
		inb.sprint = drv.state == Player.State.SHOOTING or flat_dist(drv.pos, hoop_of(0)) < 4.5
		if drv.state == Player.State.SHOOTING and to.length() < 2.3:
			_sc["jumped"] = true
			inb.jump_pressed = true


## MOVES_DEBUG=3: per-frame joint acceleration spikes (snaps) in the rig's
## own frame, and the gap between the dribbling palm and the ball.
func _probe_rig(pg, mv: String, tc: float) -> void:
	var names := ["elbow_l", "elbow_r", "hand_l", "hand_r", "knee_l", "knee_r", "ankle_l", "ankle_r", "pelvis", "hip_l"]
	var hist: Dictionary = _sc.get("hist", {})
	for nm in names:
		var cur: Vector3 = pg.rig._knobs[nm].position * pg.size
		var h: Array = hist.get(nm, [])
		h.append(cur)
		if h.size() > 3:
			h.pop_front()
		hist[nm] = h
		if h.size() == 3:
			var acc: float = (h[2] - 2.0 * h[1] + h[0]).length()
			if acc > 0.03:
				if OS.get_environment("MOVES_DEBUG") == "4":
					print("  SNAP %s %s t=%.2f acc %.3f %s %s %s u %.2f sw %.2f/%.2f dm %s %s" % [mv, nm, tc, acc, h[0], h[1], h[2], pg.rig._dm_u, pg.rig._foot_swing[0], pg.rig._foot_swing[1], pg.rig._dm_on, pg.rig._foot_mode])
				else:
					print("  SNAP %s %s t=%.2f acc %.3f" % [mv, nm, tc, acc])
	_sc["hist"] = hist
	var hi := 0 if pg.dribble_hand() < 0.0 else 1
	var gap: float = pg.rig.hand_world[hi].distance_to(ball.global_position) - Ball.R
	var u: float = fmod(pg.dribble_phase, 1.0)
	if int(tc * 60.0) % 3 == 0:
		print("  GAP %s t=%.2f u=%.2f gap %.3f bally %.2f handy %.2f" % [mv, tc, u, gap, ball.global_position.y, pg.rig.hand_world[hi].y])


## dribble_moves: every 2.4 s the point guard is put back at the top and taps
## the stick for the next move: crossover, between the legs, hesitation.
## still_moves: the same moves without walking forward; guarded_moves adds a
## defender in front of him. walk_dribble: he just walks the ball up slowly.
func _scenario_moves(inputs: Dictionary, dt: float) -> void:
	const CYCLE := 2.4
	var ORDER: Array = _sc["order"]
	var pg = _sc["drv"]
	var t0: float = _sc["t"]
	_sc["t"] += dt
	var n := int(_sc["t"] / CYCLE)
	if _sc["walk"]:
		n = 0     # walk_dribble: one long walk up the floor with the ball, no moves
	var tc: float = fmod(_sc["t"], CYCLE)
	if OS.get_environment("MOVES_DEBUG") != "" and ball.holder == pg and pg.rig.leg_world.size() == 8 and tc > 0.25:
		# closest the ball comes to the dribbler's own legs (centre to leg surface),
		# once he has settled after being put back on his spot
		var bp: Vector3 = ball.global_position
		for leg in 2:
			for k in 3:
				var c := Geometry3D.get_closest_point_to_segment(bp, pg.rig.leg_world[leg * 4 + k], pg.rig.leg_world[leg * 4 + k + 1])
				var dd: float = bp.distance_to(c) - 0.042 * pg.size
				if dd < 0.12 and dd < _sc.get("near", 9.0) and OS.get_environment("MOVES_DEBUG") == "2":
					var lg: Array = pg._legs_local()
					print("  near %.3f leg %d seg %d t=%.2f prog %.2f ball %s legs %s" % [dd, leg, k, tc, pg.dribble_phase, pg.ball_local, lg])
				_sc["near"] = minf(_sc.get("near", 9.0), dd)
	if OS.get_environment("MOVES_DEBUG") in ["3", "4"] and ball.holder == pg and tc > 0.25:
		_probe_rig(pg, ORDER[n % ORDER.size()], tc)
	if n != _sc["i"]:
		if _sc["i"] >= 0 and _sc.has("near"):
			print("move %s: ball centre to leg surface min %.3f m" % [ORDER[_sc["i"] % ORDER.size()], _sc["near"]])
			_sc["near"] = 9.0
		_sc["i"] = n
		pg.pos = _sc["spot"]
		pg.vel = Vector3.ZERO
		pg.facing = atan2(float(attack_side(0)), 0.0)
		pg.sync_transform()
		pg.rig._feet_ready = false      # feet start under him again
		if _sc.has("guard"):
			var gd = _sc["guard"]
			gd.pos = pg.pos + Vector3(float(attack_side(0)) * 1.4, 0.0, 0.0)
			gd.vel = Vector3.ZERO
			gd.facing = atan2(-float(attack_side(0)), 0.0)
			gd.sync_transform()
			gd.rig._feet_ready = false
	for p in players:
		var q = inputs[p]
		q.move = Vector2.ZERO
		q.sprint = false
		q.jump_pressed = false
		q.steal_pressed = false
		q.hands_up = false
		q.shoot = false
		q.pass_pressed = false
		q.stick_flick = Vector2.ZERO
		q.shot_stick = Vector2.ZERO
	var ind = inputs[pg]
	var hoop := hoop_of(0)
	var to := Vector2(hoop.x - pg.pos.x, hoop.z - pg.pos.z).normalized()
	if _sc.has("guard"):
		# stay between the ball and the rim, a step and a half off
		var gd = _sc["guard"]
		if OS.get_environment("MOVES_DEBUG") != "" and tc > 0.25:
			var hd: float = pg.rig._head.global_position.distance_to(gd.rig._head.global_position)
			_sc["head_gap"] = minf(_sc.get("head_gap", 9.0), hd)
			if int(_sc["t"] * 60.0) % 144 == 140:
				print("closest heads %.2f m, hips %.2f m" % [_sc["head_gap"], flat_dist(pg.pos, gd.pos)])
		var bx: Vector3 = ball.global_position
		var want := Vector2(pg.pos.x, bx.z * 0.6 + pg.pos.z * 0.4) + to * 1.4
		var d := want - Vector2(gd.pos.x, gd.pos.z)
		inputs[gd].move = d * 3.0 if d.length() < 0.33 else d.normalized()
	ind.move = to * 0.35 if tc > 0.3 and not _sc["still"] else Vector2.ZERO
	if ORDER[n % ORDER.size()] == "TURN AROUND" and tc > 0.9:
		ind.move = -to * 0.6      # back the way he came: pull it back, then turn
	if _sc["walk"]:
		ind.move = to * 0.22
		if OS.get_environment("MOVES_DEBUG") != "" and int(_sc["t"] * 2.0) != int(t0 * 2.0):
			print("walk %.1fs speed %.2f clips %s pelvis %.2f" % [_sc["t"], Vector2(pg.vel.x, pg.vel.z).length(), pg.rig._mo_wts, pg.rig._mo_w])
		return
	var at := 0.8
	if fmod(t0, CYCLE) < at and tc >= at:
		var r: Vector3 = pg.right_vec() * pg.dribble_side
		var f: Vector3 = pg.forward_vec()
		var flick := Vector3.ZERO
		match ORDER[n % ORDER.size()]:
			"CROSSOVER":
				flick = -r
			"BETWEEN THE LEGS":
				flick = (r - f).normalized()
			"HESITATION":
				flick = r
			"BEHIND THE BACK":
				flick = (-r - f).normalized()
			"SPIN":
				flick = f
		ind.stick_flick = Vector2(flick.x, flick.z)
