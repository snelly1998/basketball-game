extends SceneTree
## Plays a seeded CPU-vs-CPU match headless and counts the moments that look
## wrong: the ball held but not in anyone's hand, a loose ball hanging in the
## air, the ball or a limb jumping between ticks.
## godot --headless --path . -s tests/motion_audit.gd [-- --secs=120 --seed=1 --verbose]

const Game = preload("res://scripts/game.gd")
const Player = preload("res://scripts/player.gd")

const DT := 1.0 / 60.0

var game
var secs := 120.0
var verbose := false
var _done := false


func _initialize() -> void:
	var sd := 1
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--secs="):
			secs = float(a.substr(7))
		if a.begins_with("--seed="):
			sd = int(a.substr(7))
		if a == "--verbose":
			verbose = true
	seed(sd)
	var cam := Camera3D.new()
	root.add_child(cam)
	game = Game.new()
	root.add_child(game)
	game.setup(cam, true, [["malcolm", "tim", "malcolm", "larry", "larry"], ["tim", "malcolm", "malcolm", "larry", "larry"]])


func _process(_delta: float) -> bool:
	if _done:
		return true
	_done = true
	_run()
	return true


func _hand_gap(p) -> float:
	# distance from the ball's surface to the nearest hand of p (negative: inside)
	var best := 9.0
	for h in p.rig.hand_world:
		best = minf(best, h.distance_to(game.ball.position) - game.ball.R)
	return best


func _run() -> void:
	var ball = game.ball
	var n := int(secs / DT)
	var held := 0
	var counts := {}        # tag -> ticks
	var worst := {}         # tag -> worst gap
	var prev_ball: Vector3 = ball.position
	var prev_hands := {}
	var prev_feet := {}
	var prev_chest := {}
	var limb_jumps := {}    # tag -> count
	var hover := 0
	var teleports := 0
	var resets := 0
	var slip_ticks := 0
	var slip_max := 0.0
	var no_clip := 0        # running on the built gait with no clip body (should be rare)
	var moving := 0
	var torso_overlap := 0   # opponents' chests or heads drawn through each other
	var torso_min := 9.0
	var off_clip := {}      # moving faster than 1.5 m/s with no clip body, by direction against facing
	var examples := {}
	var prev_pos := {}
	for f in n:
		game.tick(DT)
		for p in game.players:
			p.rig.update_pose(DT)
		if game.phase == "final":
			break
		var h = ball.holder
		# ---- the ball and the hands
		if h != null:
			held += 1
			var gap: float = _hand_gap(h)
			var air: bool = h.jump_y > 0.02
			var tag := ""
			match h.state:
				Player.State.NORMAL:
					if air:
						tag = "held: NORMAL in the air, no hand on it" if gap > 0.1 else ""
					elif h._ball_in_palm() and not h.spin_loose and not h.crossing and h._catch_t >= 1.0 and gap > 0.08:
						tag = "held: NORMAL, ball at the top of the bounce but not in the hand"
					elif gap > 0.45 and not h.spin_loose:
						tag = "held: NORMAL, ball far from both hands"
				Player.State.SHOOTING:
					if not h.shot_released and gap > 0.12 and h.state_t > 0.12:
						tag = "held: SHOOTING, ball away from the hands"
				Player.State.CONTEST:
					tag = "held: in CONTEST state (rebound / block grab)" if gap > 0.1 else ""
				Player.State.STEAL:
					tag = "held: in STEAL state"
				Player.State.PASSING:
					tag = "held: in PASSING state" if gap > 0.12 else ""
			if tag != "":
				counts[tag] = counts.get(tag, 0) + 1
				worst[tag] = maxf(worst.get(tag, 0.0), gap)
				if verbose and examples.get(tag, []).size() < 6 and (examples.get(tag, []).is_empty() or f % 7 == 0):
					if not examples.has(tag):
						examples[tag] = []
					var hw: Array = h.rig.hand_world
					var ht: Array = h.rig.hand_target
					examples[tag].append("@%.2f t%d %s %s gap=%.2f air=%s phase=%.2f move=%s cross=%s catch_t=%.2f pass=%s ball_l=%s cw=%.2f/%.2f short=%.2f/%.2f hand-ball=%.2f/%.2f" % [
						game.sim_time, h.team, h.role, h.body, gap, air, h.dribble_phase, h.move_kind, h.crossing, h._catch_t, game.inbounder == h, h.ball_local, h.rig._contact_w[0], h.rig._contact_w[1],
						hw[0].distance_to(ht[0]), hw[1].distance_to(ht[1]), hw[0].distance_to(ball.position), hw[1].distance_to(ball.position)] + " ballpos-held=%.3f tgt-ball=%.2f/%.2f" % [ball.position.distance_to(h.held_ball_world()), ht[0].distance_to(ball.position), ht[1].distance_to(ball.position)])
			if (ball.position - prev_ball).length() > 0.6:
				teleports += 1
				if verbose:
					print("  teleport @%.2f held by t%d %s state=%d d=%.2f" % [game.sim_time, h.team, h.role, h.state, (ball.position - prev_ball).length()])
		else:
			if ball.position.y > ball.R + 0.05 and ball.vel.length() < 0.15 and game.phase_is_live():
				hover += 1
			if (ball.position - prev_ball).length() > 0.6:
				teleports += 1
				if verbose:
					print("  teleport @%.2f loose d=%.2f" % [game.sim_time, (ball.position - prev_ball).length()])
		prev_ball = ball.position
		# ---- bodies drawn through each other
		for a in game.teams[0]:
			for b in game.teams[1]:
				if Vector2(a.pos.x - b.pos.x, a.pos.z - b.pos.z).length() > 1.2:
					continue
				var ca: Vector3 = a.rig._knobs["chest"].global_position
				var cb: Vector3 = b.rig._knobs["chest"].global_position
				var ha: Vector3 = a.rig._head.global_position
				var hb: Vector3 = b.rig._head.global_position
				var dd := minf(ca.distance_to(cb), ha.distance_to(hb) - 0.15)
				torso_min = minf(torso_min, dd)
				if dd < 0.2:
					torso_overlap += 1
		# ---- limbs snapping between ticks: a jump in speed no body part really
		# makes in a sixtieth of a second (a planted foot excepted: it stops dead)
		for p in game.players:
			var rig = p.rig
			var chest: Vector3 = rig._knobs["chest"].global_position
			var pk := "%d" % (p.team * 5 + p.idx)
			var moved: bool = prev_pos.has(pk) and (p.pos - prev_pos[pk]).length() > 0.2
			prev_pos[pk] = p.pos
			var cur := {"c": chest, "h0": rig.hand_world[0], "h1": rig.hand_world[1],
				"a0": rig.ankle_world[0], "a1": rig.ankle_world[1]}
			if moved or not prev_hands.has(pk):
				# the body was put somewhere (a reset, a lineup): not a pose snap
				if moved:
					resets += 1
				prev_hands[pk] = cur
				prev_feet[pk] = {}
				continue
			if p.state == 0 and p.jump_y < 0.02 and Vector2(p.vel.x, p.vel.z).length() > 2.0 and rig._mo_w < 0.2 \
					and not p.posting and not p.protecting and not p.screen_set and absf(rig._mo_angle) < 0.6:
				no_clip += 1
			if p.state == 0 and p.jump_y < 0.02 and Vector2(p.vel.x, p.vel.z).length() > 1.5:
				moving += 1
				if rig._mo_w < 0.3:
					var ang := absf(rig._mo_angle)
					var bucket := "forward" if ang < 0.8 else ("sideways" if ang < 2.3 else "backwards")
					off_clip[bucket] = off_clip.get(bucket, 0) + 1
			for i in 2:
				if rig._foot_swing[i] == -1.0 and rig._foot_mode[i] != 3 and rig._foot_mode[i] != 0:
					var sl: float = Vector2(rig.ankle_world[i].x - rig._foot_lock[i].x, rig.ankle_world[i].z - rig._foot_lock[i].z).length()
					if sl > 0.02:
						slip_ticks += 1
						slip_max = maxf(slip_max, sl)
						if verbose and sl > 0.25 and slip_ticks % 20 == 1:
							print("  slip @%.2f t%d %s foot%d %.2f m mode=%d state=%d air=%s mo_feet=%s mo_down=%s js=%s dm=%s hang=%.2f fall=%.2f" % [game.sim_time, p.team, p.role, i, sl, rig._foot_mode[i], p.state, p.jump_y > 0.02, rig._mo_feet, rig._mo_down[i], rig._js_on, rig._dm_on, p.hang_t, p.fall_t])
			var last: Dictionary = prev_hands[pk]
			var lastv: Dictionary = prev_feet[pk]
			var vnow := {}
			for k in cur:
				vnow[k] = (cur[k] - last[k]) / DT
			for k in cur:
				var thr := 7.0 if k.begins_with("h") else (6.0 if k.begins_with("a") else 4.0)
				if lastv.has(k):
					var dv: float = (vnow[k] - lastv[k]).length()
					if dv > thr:
						var what := "hand" if k.begins_with("h") else ("ankle" if k.begins_with("a") else "chest")
						var t := "%s snaps > %.0f m/s per tick (state %d%s)" % [what, thr, p.state, " air" if p.jump_y > 0.02 else ""]
						if what == "ankle":
							var fi := int(k.substr(1))
							var sw: float = rig._foot_swing[fi]
							t += " mode %d %s" % [rig._foot_mode[fi], "planted" if sw < 0.0 else ("lift" if sw < 0.3 else "swing")]
						limb_jumps[t] = limb_jumps.get(t, 0) + 1
						if verbose and limb_jumps[t] <= 12:
							var extra := ""
							if what == "chest":
								extra = " opp=%.2f mo=%.2f dm=%.2f fall=%.2f bump=%.2f plant=%.2f spd=%.1f" % [game.nearest_opponent_dist(p), rig._mo_w, rig._dm_w, rig._w_fall, p.bump_t, p.plant_t, Vector2(p.vel.x, p.vel.z).length()]
							if what == "ankle":
								extra = " mode=%d swing=%.2f" % [rig._foot_mode[int(k.substr(1))], rig._foot_swing[int(k.substr(1))]]
							if what == "hand":
								extra = " cw=%.2f catch=%s ball=%s def=%.2f up=%.2f int=%.2f mo=%.2f wts=%s spd=%.1f" % [rig._contact_w[int(k.substr(1))], p.catch_target != Vector3.INF, p.has_ball(), rig._w_def, rig._w_up, rig._w_intense, rig._mo_w, rig._mo_wts.keys(), Vector2(p.vel.x, p.vel.z).length()]
							print("  %s snap @%.2f t%d %s %s dv=%.1f v=%.1f state=%d%s" % [what, game.sim_time, p.team, p.role, k, dv, vnow[k].length(), p.state, extra])
			prev_hands[pk] = cur
			prev_feet[pk] = vnow
	print("audit: %.0f s simulated, ball held %d ticks (%.0f%%)" % [game.sim_time, held, 100.0 * held / maxf(n, 1)])
	var keys := counts.keys()
	keys.sort()
	for k in keys:
		print("  %5d ticks  worst gap %.2f m   %s" % [counts[k], worst[k], k])
		for e in examples.get(k, []):
			print("         e.g. " + e)
	print("  %5d ticks  loose ball hovering (above the floor, not moving)" % hover)
	print("  %5d ticks  ball jumped more than 0.6 m in one tick" % teleports)
	print("  %5d player-ticks  body put somewhere (resets, lineups; limb checks skipped)" % resets)
	print("  %5d player-ticks  planted foot drawn over 2 cm off its spot (leg over-stretched), worst %.2f m" % [slip_ticks, slip_max])
	print("  %5d player-ticks  running straight with no motion-capture body" % no_clip)
	print("  %5d player-ticks  moving over 1.5 m/s; of those with no clip body: %s" % [moving, off_clip])
	print("  %5d pair-ticks  opponents' chests or heads drawn through each other (closest %.2f m)" % [torso_overlap, torso_min])
	var lk := limb_jumps.keys()
	lk.sort()
	for k in lk:
		print("  %5d ticks  %s" % [limb_jumps[k], k])
	print("score %d-%d, fga %s" % [game.score[0], game.score[1], game.stats["fga"]])
