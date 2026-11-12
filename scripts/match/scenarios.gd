extends RefCounted
## Set plays for testing one situation and recording it (--scenario=NAME).
## The scripted players only press buttons; the outcome is still decided by
## the simulation.

const Game = preload("res://scripts/game.gd")
const Ball = preload("res://scripts/ball.gd")
const Court = preload("res://scripts/court.gd")
const Player = preload("res://scripts/player.gd")
const Geom = preload("res://scripts/util/geom.gd")

var g: Game


func _init(owner_node: Game) -> void:
	g = owner_node


## A set play the CPU runs from a fixed start, for testing one situation and
## recording it. The scripted players only press buttons; the outcome is
## still decided by the simulation (a block only happens if a hand meets the
## ball). block_layup: a wing drives baseline-side past his man and lays it up
## into a rim protector waiting at the restricted area.
func start_scenario(name: String) -> void:
	g.scenario = name
	if name == "lineup":
		# the home five side by side at centre court, for comparing body types
		g.possession.reset_positions(0)
		for p in g.teams[1]:
			p.pos = Vector3(-11.0, 0.0, (p.idx - 2) * 1.5)
			p.sync_transform()
		for p in g.teams[0]:
			p.pos = Vector3((p.idx - 2) * 1.1, 0.0, 0.0)
		g.possession.inbound(0, g.teams[0][2].pos)
		for p in g.teams[0]:
			p.facing = 0.0
			p.sync_transform()
		g.phase = "dead"
		g.phase_t = 9999.0
		g._sc = {"lineup": true}
		return
	if name in ["dribble_moves", "walk_dribble", "still_moves", "guarded_moves", "solo_moves"]:
		# the point guard alone at the top, running through the dribble moves
		g.possession.reset_positions(0)
		var pg = g.teams[0][0]
		var k0 := 0
		for p in g.players:
			if p != pg:
				p.pos = Vector3(-Court.RIM_X * float(g.attack_side(0)) * 0.55, 0.0, (k0 - 4.5) * 1.4)
				p.sync_transform()
				k0 += 1
		g._sc = {"moves": true, "walk": name == "walk_dribble", "still": not name in ["dribble_moves", "walk_dribble", "solo_moves"], "drv": pg, "t": 0.0, "i": -1,
			"order": ["CROSSOVER", "BETWEEN THE LEGS", "BEHIND THE BACK", "HESITATION", "SPIN", "TURN AROUND"] if name == "solo_moves" else ["CROSSOVER", "BETWEEN THE LEGS", "HESITATION"],
			"spot": Vector3(Court.RIM_X * float(g.attack_side(0)) - float(g.attack_side(0)) * 8.5, 0.0, 0.0)}
		pg.pos = g._sc["spot"]
		pg.sync_transform()
		g.possession.inbound(0, pg.pos)
		if name == "guarded_moves":
			# one defender up on him in his stance, sliding with the ball
			g._sc["guard"] = g.teams[1][0]
		g.grace = 99.0
		return
	if name == "one_on_one":
		_one_on_one_setup()
		return
	if name == "off_ball" or name == "on_ball":
		_off_ball_setup(name == "on_ball")
		return
	if not name in ["block_layup", "solo_layup", "solo_dunk", "solo_jumper", "contest_jumper", "foul_layup", "foul_jumper"]:
		return
	var s := float(g.attack_side(0))
	var hx: float = Court.RIM_X * s
	g.possession.reset_positions(0)
	var side := 1.0 if randf() < 0.5 else -1.0
	var drv = g.teams[0][1]
	var big = g.teams[1][4]
	var trail = g.teams[1][1]
	var spots := [Vector3(hx - s * 7.5, 0.0, -side * 1.5), Vector3(hx - s * 6.5, 0.0, -side * 6.2),
		Vector3(hx - s * 1.0, 0.0, -side * 6.8), Vector3(hx - s * 4.5, 0.0, -side * 4.0)]
	var k := 0
	for p in g.teams[0]:
		if p != drv:
			p.pos = spots[k]
			k += 1
	k = 0
	for p in g.teams[1]:
		if p != big and p != trail:
			p.pos = spots[[0, 1, 3][k]].lerp(Vector3(hx, 0.0, 0.0), 0.2)
			k += 1
	drv.pos = Vector3(hx - s * randf_range(6.2, 7.0), 0.0, side * randf_range(2.6, 3.6))
	trail.pos = drv.pos + Vector3(-s * 0.9, 0.0, -side * 0.5)
	big.pos = Vector3(hx - s * randf_range(1.2, 1.7), 0.0, side * randf_range(0.0, 0.7))
	for p in g.players:
		p.facing = atan2(s if p.team == 0 else -s, 0.0)
		p.sync_transform()
	g.possession.inbound(0, drv.pos)
	g.grace = 99.0
	g._sc = {"drv": drv, "big": big, "t": 0.0, "shot": false, "jumped": false,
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
	if g._sc["solo"]:
		# everyone else waits at the other end, so the move can be seen on its own
		k = 0
		for p in g.players:
			if p != drv:
				p.pos = Vector3(-hx * 0.55, 0.0, (k - 4.5) * 1.4)
				p.sync_transform()
				k += 1


## off_ball: one player without the ball runs a fixed route of jogs, stops,
## cuts, reversals and sprints near centre court, and his man shadows him
## facing the ball (so he slides and backpedals). The ball handler stands
## with it far off; everyone else waits at the other end. For looking at the
## motion matching (--mm=off shows the old loop blends on the same route).
## on_ball: the same route with the ball, his man guarding it.
const OFF_BALL_ROUTE := [
	# seconds, stick (court x, z), sprint
	[1.5, Vector2.ZERO, false],
	[2.0, Vector2(1, 0), false],
	[1.0, Vector2.ZERO, false],
	[1.2, Vector2(0, 1), true],
	[1.4, Vector2(0, -1), true],
	[1.0, Vector2.ZERO, false],
	[2.0, Vector2(-0.35, 0.3), false],
	[1.8, Vector2(-1, 0), true],
	[0.9, Vector2(0.7, -0.7), false],
	[1.2, Vector2.ZERO, false],
]


func _off_ball_setup(with_ball: bool) -> void:
	g.possession.reset_positions(0)
	var holder = g.teams[0][0]
	var runner = g.teams[0][1]
	var shadow = g.teams[1][1]
	var k := 0
	for p in g.players:
		if p != holder and p != runner and p != shadow:
			p.pos = Vector3(-11.0, 0.0, (k - 3.0) * 1.6)
			p.sync_transform()
			k += 1
	holder.pos = Vector3(9.0, 0.0, 5.5)
	holder.sync_transform()
	runner.pos = Vector3(-5.0, 0.0, -3.5)
	runner.facing = PI * 0.5
	runner.sync_transform()
	shadow.pos = runner.pos + Vector3(1.4, 0.0, 0.4)
	shadow.facing = -PI * 0.5
	shadow.sync_transform()
	g.possession.inbound(0, holder.pos)
	if with_ball:
		holder.pos = Vector3(-11.0, 0.0, 6.0)
		holder.sync_transform()
		g.possession.inbound(0, runner.pos)
		holder = runner
	g.grace = 99.0
	g._sc = {"off_ball": true, "t": 0.0, "holder": holder, "runner": runner, "shadow": shadow}


func _scenario_off_ball(inputs: Dictionary, dt: float) -> void:
	g._sc["t"] += dt
	for p in g.players:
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
		q.screen = false
	if OS.get_environment("MM_TAKES") != "" and Engine.get_physics_frames() % 15 == 0:
		for p in [g._sc["runner"], g._sc["shadow"]]:
			if p.rig._mm != null:
				print("t=%.2f %s %s" % [g._sc["t"], p.name, p.rig._mm.take_name()])
	var total := 0.0
	for leg in OFF_BALL_ROUTE:
		total += leg[0]
	var t: float = fmod(g._sc["t"], total)
	var ri = inputs[g._sc["runner"]]
	for leg in OFF_BALL_ROUTE:
		if t < leg[0]:
			ri.move = (leg[1] as Vector2).limit_length(1.0)
			ri.sprint = leg[2]
			break
		t -= leg[0]
	# his man stays between him and the ball, a step off
	var r = g._sc["runner"]
	var hp: Vector3 = g._sc["holder"].pos
	var spot: Vector3 = r.pos + (hp - r.pos).normalized() * 1.3
	if g._sc["holder"] == r:
		# on the ball: between him and the rim, a step and a half off
		var hoop := g.hoop_of(0)
		spot = r.pos + (Vector3(hoop.x, 0.0, hoop.z) - r.pos).normalized() * 1.5
	var sh = g._sc["shadow"]
	var to := Vector2(spot.x - sh.pos.x, spot.z - sh.pos.z)
	inputs[sh].move = to.normalized() * clampf(to.length() * 1.5, 0.0, 1.0) if to.length() > 0.1 else Vector2.ZERO
	inputs[sh].sprint = to.length() > 2.0


## one_on_one: a guard with the ball at the top against one defender, both
## played by the CPU as in a game; everyone else waits at the other end. When
## the possession ends (a basket, a stop, a turnover) they go again.
func _one_on_one_setup() -> void:
	var s := float(g.attack_side(0))
	var hx: float = Court.RIM_X * s
	g.possession.reset_positions(0)
	var att = g.teams[0][g._sc.get("next_att", 0)]
	var dfn = g.teams[1][g._sc.get("next_att", 0)]
	var k := 0
	for p in g.players:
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
	var reps: int = g._sc.get("reps", 0)
	g.possession.inbound(0, att.pos)
	g.grace = 0.8
	g._sc = {"one": true, "att": att, "dfn": dfn, "t": 0.0, "end_t": -1.0, "reps": reps + 1,
		"next_att": (reps + 1) % 5}
	if g.autoplay:
		print("  1v1 #%d @%.2f %s (%s) vs %s (%s)" % [reps + 1, g.sim_time, att.role, att.body, dfn.role, dfn.body])


func _scenario_one(inputs: Dictionary, dt: float) -> void:
	g._sc["t"] += dt
	var att = g._sc["att"]
	var dfn = g._sc["dfn"]
	for p in g.players:
		if p != att and p != dfn:
			var q = inputs[p]
			q.move = Vector2.ZERO
			q.sprint = false
			q.jump_pressed = false
			q.steal_pressed = false
			q.hands_up = false
	inputs[att].pass_pressed = false      # nobody to pass to
	inputs[att].screen = false
	var over: bool = g.phase != "live" or (g.ball.holder != null and g.ball.holder.team != att.team) \
		or (g.ball.holder == null and not g.ball.in_shot and g._sc["t"] > 1.0 and g.ball.position.y < 0.3) or g._sc["t"] > 12.0
	if over and g._sc["end_t"] < 0.0:
		g._sc["end_t"] = g._sc["t"]
	if g._sc["end_t"] >= 0.0 and g._sc["t"] - g._sc["end_t"] > 1.2:
		g.phase = "live"
		_one_on_one_setup()


func scenario_inputs(inputs: Dictionary, dt: float) -> void:
	if g._sc.is_empty():
		return
	if g._sc.has("off_ball"):
		_scenario_off_ball(inputs, dt)
		return
	if g._sc.has("one"):
		_scenario_one(inputs, dt)
		return
	if g._sc.has("lineup"):
		for p in g.players:
			inputs[p].move = Vector2.ZERO
			inputs[p].sprint = false
			inputs[p].jump_pressed = false
			inputs[p].steal_pressed = false
			inputs[p].hands_up = p.team == 0
		return
	if g._sc.has("moves"):
		_scenario_moves(inputs, dt)
		return
	g._sc["t"] += dt
	var drv = g._sc["drv"]
	var big = g._sc["big"]
	var hoop := g.hoop_of(0)
	var ind = inputs[drv]
	var inb = inputs[big]
	if g.ball.holder == drv and drv.state == Player.State.NORMAL and not g._sc["shot"]:
		# attack the rim, aiming a little off the defender
		var aim := Vector3(hoop.x, 0.0, g._sc["aim_z"])
		var to := Vector2(aim.x - drv.pos.x, aim.z - drv.pos.z)
		ind.move = to.normalized()
		ind.sprint = true
		ind.shoot = false
		ind.pass_pressed = false
		ind.stick_flick = Vector2.ZERO
		ind.shot_stick = Vector2.ZERO
		ind.screen = false
		ind.lt = false
		if g._sc["jumper"] and Geom.flat_dist(drv.pos, hoop) < 5.6:
			# pull up: stop, square up, then rise
			ind.move = Vector2.ZERO
			ind.sprint = false
			if Vector2(drv.vel.x, drv.vel.z).length() < 0.6:
				g._sc["shot"] = true
				ind.shoot = true
		elif not g._sc["jumper"] and Geom.flat_dist(drv.pos, hoop) < 2.45:
			g._sc["shot"] = true
			ind.shoot = true
			ind.sprint = g._sc["dunk"]
	elif g._sc["shot"] and drv.state == Player.State.SHOOTING and not drv.shot_released:
		# hold through the gather, let it go at the top of the jump
		ind.shoot = drv.state_t < float(drv.shot_params()["jump_at"]) + (0.34 if g._sc["dunk"] else 0.16)
		ind.sprint = g._sc["dunk"]
	if g._sc["solo"]:
		for p in g.players:
			if p != drv:
				var q = inputs[p]
				q.move = Vector2.ZERO
				q.sprint = false
				q.jump_pressed = false
				q.steal_pressed = false
				q.hands_up = false
		return
		ind.move = Vector2(hoop.x - drv.pos.x, hoop.z - drv.pos.z).normalized()
	if g._sc["foul"]:
		_scenario_foul(inputs, drv, big)
		return
	# the rim protector holds his ground between ball and rim, then goes up
	if not g._sc["jumped"]:
		var guard := Vector3(hoop.x, 0.0, 0.0).lerp(drv.pos, 0.3)
		var to_g := Vector2(guard.x - big.pos.x, guard.z - big.pos.z)
		inb.move = to_g.normalized() * clampf(to_g.length() * 2.0, 0.0, 1.0) if to_g.length() > 0.15 else Vector2.ZERO
		inb.sprint = false
		inb.steal_pressed = false
		inb.hands_up = true
		inb.jump_pressed = false
		if drv.state == Player.State.SHOOTING:
			var jt: float = float(drv.shot_params()["jump_at"])
			if drv.state_t >= jt - 0.12 + g._sc["lead"]:
				g._sc["jumped"] = true
				inb.jump_pressed = true
				var to_b := Vector2(drv.pos.x - big.pos.x, drv.pos.z - big.pos.z)
				inb.move = to_b.normalized()


## foul_layup / foul_jumper: a late help defender flies sideways into the
## layup, or the beaten defender chases and runs into the pull-up from
## behind. The collision, the knock and the call all come from the bodies.
func _scenario_foul(inputs: Dictionary, drv, big) -> void:
	var inb = inputs[big]
	var trail = g._sc["trail"]
	var it = inputs[trail]
	for q in [inb, it]:
		q.steal_pressed = false
		q.hands_up = true
		q.jump_pressed = false
		q.move = Vector2.ZERO
		q.sprint = false
	if g._sc["jumper"]:
		var to := Vector2(drv.pos.x - trail.pos.x, drv.pos.z - trail.pos.z)
		it.move = to.normalized()
		it.sprint = true
		return
	trail.vel *= 0.9
	if not g._sc["jumped"]:
		var to := Vector2(drv.pos.x - big.pos.x, drv.pos.z - big.pos.z)
		inb.move = to.normalized()
		inb.sprint = drv.state == Player.State.SHOOTING or Geom.flat_dist(drv.pos, g.hoop_of(0)) < 4.5
		if drv.state == Player.State.SHOOTING and to.length() < 2.3:
			g._sc["jumped"] = true
			inb.jump_pressed = true


## MOVES_DEBUG=3: per-frame joint acceleration spikes (snaps) in the rig's
## own frame, and the gap between the dribbling palm and the ball.
func _probe_rig(pg, mv: String, tc: float) -> void:
	var names := ["elbow_l", "elbow_r", "hand_l", "hand_r", "knee_l", "knee_r", "ankle_l", "ankle_r", "pelvis", "hip_l"]
	var hist: Dictionary = g._sc.get("hist", {})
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
	g._sc["hist"] = hist
	var hi := 0 if pg.dribble_hand() < 0.0 else 1
	var gap: float = pg.rig.hand_world[hi].distance_to(g.ball.global_position) - Ball.R
	var u: float = fmod(pg.dribble_phase, 1.0)
	if int(tc * 60.0) % 3 == 0:
		print("  GAP %s t=%.2f u=%.2f gap %.3f bally %.2f handy %.2f" % [mv, tc, u, gap, g.ball.global_position.y, pg.rig.hand_world[hi].y])


## dribble_moves: every 2.4 s the point guard is put back at the top and taps
## the stick for the next move: crossover, between the legs, hesitation.
## still_moves: the same moves without walking forward; guarded_moves adds a
## defender in front of him. walk_dribble: he just walks the ball up slowly.
func _scenario_moves(inputs: Dictionary, dt: float) -> void:
	const CYCLE := 2.4
	var ORDER: Array = g._sc["order"]
	var pg = g._sc["drv"]
	var t0: float = g._sc["t"]
	g._sc["t"] += dt
	var n := int(g._sc["t"] / CYCLE)
	if g._sc["walk"]:
		n = 0     # walk_dribble: one long walk up the floor with the ball, no moves
	var tc: float = fmod(g._sc["t"], CYCLE)
	if OS.get_environment("MOVES_DEBUG") != "" and g.ball.holder == pg and pg.rig.leg_world.size() == 8 and tc > 0.25:
		# closest the ball comes to the dribbler's own legs (centre to leg surface),
		# once he has settled after being put back on his spot
		var bp: Vector3 = g.ball.global_position
		for leg in 2:
			for k in 3:
				var c := Geometry3D.get_closest_point_to_segment(bp, pg.rig.leg_world[leg * 4 + k], pg.rig.leg_world[leg * 4 + k + 1])
				var dd: float = bp.distance_to(c) - 0.042 * pg.size
				if dd < 0.12 and dd < g._sc.get("near", 9.0) and OS.get_environment("MOVES_DEBUG") == "2":
					var lg: Array = pg.legs_local()
					print("  near %.3f leg %d seg %d t=%.2f prog %.2f ball %s legs %s" % [dd, leg, k, tc, pg.dribble_phase, pg.ball_local, lg])
				g._sc["near"] = minf(g._sc.get("near", 9.0), dd)
	if OS.get_environment("MOVES_DEBUG") in ["3", "4"] and g.ball.holder == pg and tc > 0.25:
		_probe_rig(pg, ORDER[n % ORDER.size()], tc)
	if n != g._sc["i"]:
		if g._sc["i"] >= 0 and g._sc.has("near"):
			print("move %s: ball centre to leg surface min %.3f m" % [ORDER[g._sc["i"] % ORDER.size()], g._sc["near"]])
			g._sc["near"] = 9.0
		g._sc["i"] = n
		if pg.dribble_free:
			pg.dribble.take_back(Vector3.ZERO)     # back on his spot with the ball in hand
		pg.pos = g._sc["spot"]
		pg.vel = Vector3.ZERO
		pg.facing = atan2(float(g.attack_side(0)), 0.0)
		pg.sync_transform()
		pg.rig._feet_ready = false      # feet start under him again
		if g._sc.has("guard"):
			var gd = g._sc["guard"]
			gd.pos = pg.pos + Vector3(float(g.attack_side(0)) * 1.4, 0.0, 0.0)
			gd.vel = Vector3.ZERO
			gd.facing = atan2(-float(g.attack_side(0)), 0.0)
			gd.sync_transform()
			gd.rig._feet_ready = false
	for p in g.players:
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
	var hoop := g.hoop_of(0)
	var to := Vector2(hoop.x - pg.pos.x, hoop.z - pg.pos.z).normalized()
	if g._sc.has("guard"):
		# stay between the ball and the rim, a step and a half off
		var gd = g._sc["guard"]
		if OS.get_environment("MOVES_DEBUG") != "" and tc > 0.25:
			var hd: float = pg.rig._head.global_position.distance_to(gd.rig._head.global_position)
			g._sc["head_gap"] = minf(g._sc.get("head_gap", 9.0), hd)
			if int(g._sc["t"] * 60.0) % 144 == 140:
				print("closest heads %.2f m, hips %.2f m" % [g._sc["head_gap"], Geom.flat_dist(pg.pos, gd.pos)])
		var bx: Vector3 = g.ball.global_position
		var want := Vector2(pg.pos.x, bx.z * 0.6 + pg.pos.z * 0.4) + to * 1.4
		var d := want - Vector2(gd.pos.x, gd.pos.z)
		inputs[gd].move = d * 3.0 if d.length() < 0.33 else d.normalized()
	ind.move = to * 0.35 if tc > 0.3 and not g._sc["still"] else Vector2.ZERO
	if ORDER[n % ORDER.size()] == "TURN AROUND" and tc > 0.9:
		ind.move = -to * 0.6      # back the way he came: pull it back, then turn
	if g._sc["walk"]:
		ind.move = to * 0.22
		if OS.get_environment("MOVES_DEBUG") != "" and int(g._sc["t"] * 2.0) != int(t0 * 2.0):
			print("walk %.1fs speed %.2f clips %s pelvis %.2f" % [g._sc["t"], Vector2(pg.vel.x, pg.vel.z).length(), pg.rig._mo_wts, pg.rig._mo_w])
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
