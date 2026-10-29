extends SceneTree
## Movement and timing measurements for one player with scripted inputs.
## godot --headless --path . -s tests/feel_test.gd
## Prints time to jog / sprint speed, stopping distance, how long a hard cut
## takes, dribble move timings and shot gather / jump numbers.

const Game = preload("res://scripts/game.gd")
const PlayerInput = preload("res://scripts/player_input.gd")

const DT := 1.0 / 60.0

var game
var p


func _initialize() -> void:
	var cam := Camera3D.new()
	root.add_child(cam)
	game = Game.new()
	root.add_child(game)
	game.setup(cam, true)


var _done := false


func _process(_delta: float) -> bool:
	if _done:
		return true
	_done = true
	p = game.teams[0][0]
	# park everyone else out of the way
	for o in game.players:
		if o != p:
			o.pos = Vector3(-12.0, 0.0, -6.0 + o.idx)
	_accel()
	_stop()
	_cut()
	_moves()
	_shots()
	_finishes()
	_feet()
	_gait()
	_defence()
	return true


func _reset(with_ball := true) -> void:
	p.pos = Vector3(-6.0, 0.0, 0.0)
	p.vel = Vector3.ZERO
	p.facing = PI * 0.5
	p.jump_y = 0.0
	p.vy = 0.0
	p.state = 0
	p.move_kind = ""
	p.move_cd = 0.0
	p.land_t = 0.0
	game.ball.holder = p if with_ball else null
	for i in 30:
		_step(Vector2.ZERO, false)


func _inp(move: Vector2, sprint: bool):
	var inp = PlayerInput.new()
	inp.move = move
	inp.sprint = sprint
	return inp


func _step(move: Vector2, sprint: bool, inp = null) -> void:
	if inp == null:
		inp = _inp(move, sprint)
	p.sim(DT, inp)
	if game.ball.holder == p:
		game.ball.position = p.held_ball_world()
	p.rig.update_pose(DT)


func _speed() -> float:
	return Vector2(p.vel.x, p.vel.z).length()


func _accel() -> void:
	for sprint in [false, true]:
		_reset()
		var t := 0.0
		var t90 := -1.0
		var top: float = (p.SPRINT_SPEED if sprint else p.RUN_SPEED) * 0.92
		while t < 3.0:
			_step(Vector2(1, 0), sprint)
			t += DT
			if t90 < 0.0 and _speed() >= top * 0.9:
				t90 = t
		print("accel %s: 90%% of %.1f m/s in %.2fs, after 3s %.2f m/s" % ["sprint" if sprint else "jog", top, t90, _speed()])


func _stop() -> void:
	for sprint in [false, true]:
		_reset()
		for i in 180:
			_step(Vector2(1, 0), sprint)
		var x0: float = p.pos.x
		var t := 0.0
		while _speed() > 0.1 and t < 3.0:
			_step(Vector2.ZERO, false)
			t += DT
		print("stop from %s: %.2fs, %.2f m" % ["sprint" if sprint else "jog", t, p.pos.x - x0])


func _cut() -> void:
	for ang in [45.0, 90.0, 180.0]:
		_reset()
		for i in 120:
			_step(Vector2(1, 0), true)
		var dir := Vector2(1, 0).rotated(deg_to_rad(ang))
		var t := 0.0
		var min_spd := 99.0
		while t < 2.0:
			_step(dir, true)
			t += DT
			min_spd = minf(min_spd, _speed())
			var v := Vector2(p.vel.x, p.vel.z)
			if v.length() > 3.0 and v.normalized().dot(dir) > 0.97:
				break
		print("cut %3.0f deg at sprint: heading after %.2fs, slowest %.2f m/s, now %.2f m/s" % [ang, t, min_spd, _speed()])


func _moves() -> void:
	# a crossover into a hesitation, buffered while the cross is still happening
	_reset()
	for i in 60:
		_step(Vector2(1, 0), false)
	var log := []
	var t := 0.0
	for i in 150:
		var inp = _inp(Vector2(1, 0), false)
		if i == 0:
			inp.stick_flick = Vector2(p.right_vec().x, p.right_vec().z) * -p.dribble_side
		if i == 12:
			inp.stick_flick = Vector2(p.right_vec().x, p.right_vec().z) * p.dribble_side
		_step(Vector2.ZERO, false, inp)
		t += DT
		var tag: String = p.move_kind if p.move_kind != "" else ("CROSSING" if p.crossing else "")
		if log.is_empty() or log[-1][0] != tag:
			log.append([tag, t, _speed(), p.pos.z])
	var parts := []
	for e in log:
		parts.append("%s@%.2fs(%.1fm/s z%.2f)" % [e[0] if e[0] != "" else "-", e[1], e[2], e[3]])
	print("combo: " + " > ".join(parts))


func _shots() -> void:
	for kind in ["JUMPER", "LAYUP", "DUNK", "FLOATER", "HOP SHOT"]:
		_reset()
		p.pos = Vector3(game.hoop_of(0).x - (6.0 if kind in ["JUMPER", "HOP SHOT"] else 2.4), 0.0, 0.0)
		for i in 20:
			_step(Vector2(1, 0), true)
		p._begin_shot(kind, false)
		var t := 0.0
		var top := 0.0
		var leave := -1.0
		var land := -1.0
		while t < 2.5:
			var inp = _inp(Vector2.ZERO, false)
			inp.shoot = p.shot_fill < 0.7
			_step(Vector2.ZERO, false, inp)
			t += DT
			top = maxf(top, p.jump_y)
			if leave < 0.0 and p.jump_y > 0.0:
				leave = t
			if leave > 0.0 and land < 0.0 and p.jump_y <= 0.0:
				land = t
				break
		game.ball.holder = null
		print("%-9s gather %.2fs, meter %.2fs, jump %.2f m, air %.2fs" % [kind, leave, p.meter_time, top, land - leave])


## Driving finishes: a jog or a sprint at the rim, the finish started where
## the shot button would start it. Where the ball is picked up, where the
## feet leave the floor and how fast, how far short of the rim the ball goes,
## and where the glide comes down.
func _finishes() -> void:
	for kind in ["LAYUP", "DUNK"]:
		for sprint in [false, true]:
			_reset()
			var hoop: Vector3 = game.hoop_of(0)
			p.pos = Vector3(hoop.x - 11.0, 0.0, 0.0)
			var t := 0.0
			while p.hoop_dist() > p.gather_dist() and t < 4.0:
				_step(Vector2(1, 0), sprint)
				t += DT
			var gather: float = p.hoop_dist()
			var v0 := _speed()
			p._begin_shot(kind, false)
			var off := -1.0
			var off_v := 0.0
			var rel := -1.0
			var rel_h := 0.0
			t = 0.0
			while t < 2.5:
				var inp = _inp(Vector2.ZERO, false)
				inp.shoot = p.shot_fill < 0.7
				var had: bool = game.ball.holder == p
				_step(Vector2.ZERO, false, inp)
				t += DT
				if off < 0.0 and p.jump_y > 0.0:
					off = p.hoop_dist()
					off_v = _speed()
				if had and game.ball.holder != p and rel < 0.0:
					rel = Vector2(game.ball.position.x - hoop.x, game.ball.position.z - hoop.z).length()
					rel_h = game.ball.position.y
				if off >= 0.0 and p.on_ground() and p.hang_t <= 0.0:
					break
			var past: float = p.pos.x - hoop.x      # + beyond the rim's centre
			game.ball.holder = null
			print("%-6s %-6s at %.1f m/s: gather %.2f m out, take-off %.2f m out at %.1f m/s, ball away %.2f m from the rim at %.2f m high, lands %+.2f m past it" % [
				kind, "sprint" if sprint else "jog", v0, gather, off, off_v, rel, rel_h, past])


## Foot sliding and dribble rhythm over a scripted run: jog, sprint, cut,
## stop, defensive slide. A planted foot should not move at all; slip is how
## far the drawn ankle is from where the foot is planted (leg over-stretched).
func _feet() -> void:
	_reset()
	var rig = p.rig
	var slip := 0.0
	var slide := 0.0
	var prev := [rig.ankle_world[0], rig.ankle_world[1]]
	var was_planted := [true, true]
	var bounce_err := []
	var last_floor := -1.0
	var t := 0.0
	var plan := [[Vector2(1, 0), false, 1.0], [Vector2(1, 0), true, 1.2], [Vector2(0, 1), true, 0.8],
		[Vector2(-1, 0), true, 1.0], [Vector2.ZERO, false, 0.8], [Vector2(0, -0.6), false, 1.0]]
	var prev_phase: float = p.dribble_phase
	for seg in plan:
		var n := int(seg[2] / DT)
		for k in n:
			_step(seg[0], seg[1])
			t += DT
			for i in 2:
				var planted: bool = rig._foot_swing[i] == -1.0
				if planted:
					slip = maxf(slip, Vector2(rig.ankle_world[i].x - rig._foot_lock[i].x, rig.ankle_world[i].z - rig._foot_lock[i].z).length())
					if was_planted[i]:
						var a: Vector3 = prev[i]
						var b: Vector3 = rig.ankle_world[i]
						slide = maxf(slide, Vector2(b.x - a.x, b.z - a.z).length() / DT)
				was_planted[i] = planted
				prev[i] = rig.ankle_world[i]
			# ball hits the floor at phase 0.42
			if prev_phase < p.dribble_floor_u and p.dribble_phase >= p.dribble_floor_u and _speed() > 2.0:
				last_floor = t
			prev_phase = p.dribble_phase
			if last_floor == t:
				bounce_err.append(rig._since_step if rig.last_plant_side == p.dribble_side else -1.0)
	var synced := 0
	for e in bounce_err:
		if e >= 0.0 and e < 0.07:
			synced += 1
	print("feet: max slip %.3f m, max planted-foot speed %.2f m/s, steps %d, step interval %.2fs, early steps %d" % [slip, slide, rig.plants, rig.step_interval, rig.mo_forced])
	print("dribble: %d of %d bounces on the move landed within 0.07s of the ball-side foot" % [synced, bounce_err.size()])


## Motion-capture gait at steady speeds, with and without the ball: steps a
## second, how many steps a stretched leg forced early, and how much of the
## body the clips drive.
func _gait() -> void:
	for with_ball in [true, false]:
		for spd in [1.5, 3.0, 4.3, 6.3]:
			_reset(with_ball)
			var rig = p.rig
			var dir := Vector2(1, 0)
			for i in 90:
				_step(dir * (spd / p.SPRINT_SPEED), true)
			var plants0: int = rig.plants
			var forced0: int = rig.mo_forced
			var mw := 0.0
			var feet := 0
			var v := 0.0
			for i in 180:
				_step(dir * (spd / p.SPRINT_SPEED), true)
				mw += rig._mo_w
				feet += 1 if rig._mo_feet else 0
				v += _speed()
			print("gait %s %.1f m/s (at %.1f): %.1f steps/s, early %d, clip body %.2f, clip feet %d%%" % [
				"ball" if with_ball else "free", spd, v / 180.0, (rig.plants - plants0) / 3.0,
				rig.mo_forced - forced0, mw / 180.0, feet * 100 / 180])


## A defender sliding in front of the ball: how much of the body the defensive
## clips drive, and the steps they take.
func _defence() -> void:
	var o = game.teams[1][0]
	for dir in [1.0, -1.0, 0.0]:
		_reset(false)
		o.pos = p.pos + Vector3(0.0, 0.0, 1.6)
		o.vel = Vector3.ZERO
		game.ball.holder = o
		p.facing = 0.0
		var rig = p.rig
		var plants0: int = rig.plants
		var forced0: int = rig.mo_forced
		var mw := 0.0
		var feet := 0
		var ang := 0.0
		for i in 120:
			o.pos = p.pos + Vector3(0.0, 0.0, 1.6)
			o.position = o.pos
			o.rotation = Vector3(0.0, PI, 0.0)
			game.ball.position = o.held_ball_world()
			_step(Vector2(dir, 0.0) * (2.6 / p.RUN_SPEED), false)
			mw += rig._mo_w
			feet += 1 if rig._mo_feet else 0
			ang += absf(rig._mo_angle)
		print("defence slide %+.0f: %.1f m/s, facing %.0f deg, %.1f steps/s, early %d, clip body %.2f, clip feet %d%%, angle off clip %.0f deg" % [
			dir, _speed(), rad_to_deg(p.facing), (rig.plants - plants0) / 2.0, rig.mo_forced - forced0, mw / 120.0, feet * 100 / 120, rad_to_deg(ang / 120.0)])
	game.ball.holder = null
