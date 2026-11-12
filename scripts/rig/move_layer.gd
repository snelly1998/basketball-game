extends RefCounted
## Dribble moves keyed from video and layered on the clips: the pelvis shift,
## lean and the one step each move takes.

const StickFigure = preload("res://scripts/stick_figure.gd")
const RigMath = preload("res://scripts/rig/rig_math.gd")

## Dribble moves, keyed from video of real players and layered on the
## motion capture: progress (0..1) against the pelvis shift (x toward the hand
## the ball started in), forward lean and side lean (+ toward that hand), and
## the one step the move takes. Only the crossover's lunge and the between
## the legs' jab step move a foot, so the ball always has room to go past.
const DRIBBLE_KEYS := {
	"CROSSOVER": {
		"pelvis": [[0.0, Vector3.ZERO], [0.45, Vector3(-0.07, -0.09, 0.03)], [1.0, Vector3(-0.09, -0.06, 0.02)]],
		"pitch": [[0.0, 0.0], [0.45, 0.24], [1.0, 0.14]],
		"roll": [[0.0, 0.0], [0.45, -0.12], [1.0, -0.07]],
		"step": {"foot": -1.0, "u0": 0.08, "u1": 0.5, "to": Vector3(-0.34, 0.0, 0.16)}},
	"BETWEEN THE LEGS": {
		"pelvis": [[0.0, Vector3.ZERO], [0.4, Vector3(-0.02, -0.11, -0.03)], [1.0, Vector3(-0.03, -0.08, 0.0)]],
		"pitch": [[0.0, 0.0], [0.4, 0.22], [1.0, 0.14]],
		"roll": [[0.0, 0.0], [0.5, 0.0], [1.0, -0.05]],
		"step": {"foot": -1.0, "u0": 0.0, "u1": 0.32, "to": Vector3(-0.24, 0.0, 0.38)}},
	# the body goes with the ball: a side step with the foot on the new hand's
	# side, so the legs stay apart and never scissor while the ball goes behind
	"BEHIND THE BACK": {
		"pelvis": [[0.0, Vector3.ZERO], [0.5, Vector3(-0.06, -0.08, 0.0)], [1.0, Vector3(-0.07, -0.05, 0.01)]],
		"pitch": [[0.0, 0.0], [0.5, 0.1], [1.0, 0.07]],
		"roll": [[0.0, 0.0], [0.5, -0.1], [1.0, -0.05]],
		"step": {"foot": -1.0, "u0": 0.05, "u1": 0.5, "to": Vector3(-0.32, 0.0, 0.12)}},
	# a spin, as it's done: drop low on a wide base, pivot on the ball of
	# one foot while the other swings back round behind it (the back turned
	# into the defender), land it, then pivot on that one while the first
	# foot comes round and steps out the new way. The body stays low, leaned
	# over the ball, the whole way round.
	"SPIN": {
		"pelvis": [[0.0, Vector3.ZERO], [0.12, Vector3(0.0, -0.11, 0.0)], [0.5, Vector3(0.0, -0.13, 0.0)],
			[0.85, Vector3(0.0, -0.1, 0.0)], [1.0, Vector3(0.0, -0.05, 0.0)]],
		"pitch": [[0.0, 0.0], [0.12, 0.2], [0.5, 0.24], [0.85, 0.2], [1.0, 0.1]],
		"roll": [[0.0, 0.0], [1.0, 0.0]],
		"swings": [[0.06, 0.5], [0.5, 0.9]]},
	"HESITATION": {
		"pelvis": [[0.0, Vector3.ZERO], [0.25, Vector3(0.0, 0.04, -0.04)], [0.4, Vector3(0.0, 0.03, -0.03)],
			[0.55, Vector3(0.0, -0.08, 0.05)], [1.0, Vector3(0.0, -0.03, 0.02)]],
		"pitch": [[0.0, 0.0], [0.25, -0.08], [0.4, -0.05], [0.55, 0.34], [1.0, 0.14]],
		"roll": [[0.0, 0.0], [1.0, 0.0]]},
}

var rig: StickFigure


## The move's keys: a created one equipped for it, else the stock keys.
func keys_for(kind: String) -> Dictionary:
	var cm: Dictionary = rig.player.custom_moves
	return cm[kind] if cm.has(kind) else DRIBBLE_KEYS[kind]


func _init(owner_node: StickFigure) -> void:
	rig = owner_node


## A dribble move, timed to the game's move: the crossover and between the
## legs run over the hand switch, the hesitation over its stop and burst.
func dribble_move(dt: float, st: int, air: bool) -> void:
	var p = rig.player
	var kind := ""
	var u := 0.0
	if st == StickFigure.S_NORMAL and not air and p.has_ball() and not p.posting and not p.protecting:
		if (p.crossing or p._cross_queued) and DRIBBLE_KEYS.has(p.cross_style):
			kind = p.cross_style
			if p.crossing:
				u = clampf((p.dribble_phase - p._cross_start) / maxf(1.0 - p._cross_start, 0.01), 0.0, 1.0)
		elif p.move_kind == "SPIN":
			kind = "SPIN"
			u = clampf(p.move_t / float(p.MOVES["SPIN"]["t"]), 0.0, 1.0)
		elif p.move_kind == "HESITATION":
			kind = "HESITATION"
			# the stop takes 0.35 s of the stock 0.85, the burst the rest
			var t: float = p.move_t
			if p.custom_moves.has("HESITATION"):
				t *= 0.85 / p.move_duration("HESITATION")
			u = 0.4 * t / 0.35 if t < 0.35 else lerpf(0.4, 1.0, clampf((t - 0.35) / 0.5, 0.0, 1.0))
	if kind != "":
		if not rig._dm_on or rig._dm_kind != kind:
			rig._dm_on = true
			rig._dm_kind = kind
			rig._dm_s = p.dribble_side
			rig._dm_u = 0.0
			# at speed the running feet carry on; near standing the move steps
			# (walking, the trailing foot catches up with a recovery step)
			rig._dm_feet = Vector2(p.vel.x, p.vel.z).length() < 2.0 and keys_for(kind).has("step")
			if kind == "SPIN":
				rig._dm_feet = true
				rig._sp_piv = -1
			rig._dm_to = [Vector3.INF, Vector3.INF]
			for i in 2:
				if rig._foot_swing[i] != -1.0:
					# a foot in the air plants where it is
					var w: Vector3 = p.global_transform.scaled_local(Vector3.ONE * p.size) * rig._foot_last_local[i]
					rig._foot_lock[i] = Vector3(w.x, 0.07, w.z)
					rig._foot_swing[i] = -1.0
		rig._dm_u = maxf(rig._dm_u, u)
	elif rig._dm_on:
		# a foot still taking its step finishes it before the gait takes over
		var stepping := false
		if rig._dm_feet:
			for i in 2:
				if rig._foot_swing[i] >= 0.0 and rig._foot_swing[i] < 0.99 and rig._dm_to[i] != Vector3.INF:
					stepping = true
		if not stepping:
			rig._dm_on = false
	rig._dm_w = RigMath.approach(rig._dm_w, 1.0 if rig._dm_on else 0.0, 9.0, dt)


## The move's pelvis shift and lean right now, sided to the start hand.
func dm_layer() -> Dictionary:
	var d: Dictionary = keys_for(rig._dm_kind) if DRIBBLE_KEYS.has(rig._dm_kind) else DRIBBLE_KEYS["HESITATION"]
	var pv: Vector3 = RigMath.key_at(d["pelvis"], rig._dm_u)
	return {"pelvis": Vector3(pv.x * rig._dm_s, pv.y, pv.z), "pitch": float(RigMath.key_at(d["pitch"], rig._dm_u)),
		"roll": float(RigMath.key_at(d["roll"], rig._dm_u)) * rig._dm_s}


## A foot during a dribble move near standing: planted, or taking the move's
## one step (lifted in an arc) to its spot beside or ahead of the body.
func dm_foot(i: int, s: float, xf: Transform3D, to_local: Transform3D) -> Vector3:
	if rig._dm_kind == "SPIN":
		return spin_foot(i, s, to_local)
	var st: Dictionary = keys_for(rig._dm_kind)["step"]
	var mine: bool = is_equal_approx(s, float(st["foot"]) * rig._dm_s)
	if mine and rig._dm_u >= float(st["u0"]):
		if rig._dm_to[i] == Vector3.INF:
			var to: Vector3 = st["to"]
			rig._dm_from[i] = rig._foot_lock[i]
			rig._dm_to[i] = xf * Vector3(to.x * rig._dm_s, 0.07, to.z)
			# the body is carried across by the move: land where it will be
			rig._dm_to[i] += Vector3(rig.player.vel.x, 0.0, rig.player.vel.z) * 0.2
		var k := clampf((rig._dm_u - float(st["u0"])) / maxf(float(st["u1"]) - float(st["u0"]), 0.01), 0.0, 1.0)
		var e := k * k * (3.0 - 2.0 * k)
		var w: Vector3 = rig._dm_from[i].lerp(rig._dm_to[i], e)
		w.y = 0.07 + sin(k * PI) * 0.09
		if k >= 1.0:
			if rig._foot_swing[i] != -1.0:
				rig.on_plant(s)
				rig._foot_lock[i] = rig._dm_to[i]
				rig._foot_swing[i] = -1.0
			return to_local * rig._foot_lock[i]     # down: it stays where it landed
		rig._foot_swing[i] = k * 0.99
		return to_local * w
	# the other foot: if the move carried the body away from it, it follows
	# with a quick recovery step once the move's own step is down
	if not mine and rig._dm_u > float(st["u1"]):
		var home := xf * Vector3(s * 0.17, 0.07, 0.02)
		if rig._dm_to[i] == Vector3.INF and Vector2(rig._foot_lock[i].x - home.x, rig._foot_lock[i].z - home.z).length() > 0.28:
			rig._dm_from[i] = rig._foot_lock[i]
			rig._dm_to[i] = home + Vector3(rig.player.vel.x, 0.0, rig.player.vel.z) * 0.12
			rig._dm_rec_u[i] = 0.0
		if rig._dm_to[i] != Vector3.INF:
			rig._dm_rec_u[i] += rig.frame_dt
			var k := clampf(rig._dm_rec_u[i] / 0.24, 0.0, 1.0)
			var e := k * k * (3.0 - 2.0 * k)
			var w: Vector3 = rig._dm_from[i].lerp(rig._dm_to[i], e)
			w.y = 0.07 + sin(k * PI) * 0.07
			if k >= 1.0:
				if rig._foot_swing[i] != -1.0:
					rig.on_plant(s)
					rig._foot_lock[i] = rig._dm_to[i]
					rig._foot_swing[i] = -1.0
			else:
				rig._foot_swing[i] = k * 0.99
				return to_local * w
	rig._foot_swing[i] = -1.0
	return to_local * rig._foot_lock[i]


## A foot through a spin: the first pivot foot is the one the turn would
## carry forward, so the other swings back first (a reverse pivot). A
## swinging foot goes round the planted one as the body turns, held a
## stance apart, lifted a little, and carried on with the body's travel.
func spin_foot(i: int, s: float, to_local: Transform3D) -> Vector3:
	var p = rig.player
	var sw: Array = DRIBBLE_KEYS["SPIN"]["swings"]
	if rig._sp_piv < 0:
		var turn := -signf(p.dribble_side) if p.dribble_side != 0.0 else 1.0
		var fwd: Vector3 = p.forward_vec()
		var d: Vector3 = rig._foot_lock[1] - rig._foot_lock[0]
		# foot 1 swung round foot 0 by a little of the turn: back means foot 0 pivots
		rig._sp_piv = 0 if (Basis(Vector3.UP, turn * 0.3) * d - d).dot(fwd) < 0.0 else 1
		rig._sp_turn = turn
		rig._sp_a0 = [INF, INF]
	# which swing this foot takes: the non-pivot foot first, then the pivot
	var n := 0 if i != rig._sp_piv else 1
	var u0: float = sw[n][0]
	var u1: float = sw[n][1]
	if rig._dm_u < u0 or rig._sp_a0[i] == -INF:
		rig._foot_swing[i] = -1.0
		return to_local * rig._foot_lock[i]
	var plant: Vector3 = rig._foot_lock[1 - i]
	if rig._sp_a0[i] == INF:
		rig._sp_a0[i] = p.spin_angle
		rig._dm_from[i] = rig._foot_lock[i] - plant
		rig._sp_pos0 = p.pos
	var k := clampf((rig._dm_u - u0) / maxf(u1 - u0, 0.01), 0.0, 1.0)
	var off: Vector3 = Basis(Vector3.UP, p.spin_angle - rig._sp_a0[i]) * rig._dm_from[i]
	off.y = 0.0
	var r := off.length()
	if r > 0.01:
		off *= lerpf(r, 0.36, minf(k * 2.0, 1.0)) / r
	var w: Vector3 = plant + off + (p.pos - rig._sp_pos0) * k * (0.0 if n == 0 else 1.0)
	w.y = 0.07 + sin(k * PI) * 0.1
	if k >= 1.0:
		rig.on_plant(s)
		rig._foot_lock[i] = Vector3(w.x, 0.07, w.z)
		rig._foot_swing[i] = -1.0
		rig._sp_a0[i] = -INF       # down: it stays, and pivots the other round
		return to_local * rig._foot_lock[i]
	rig._foot_swing[i] = k * 0.99
	return to_local * w
