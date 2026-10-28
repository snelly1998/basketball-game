extends Node3D
## Procedural stick figure. Builds a pose every frame from the player's state
## with two-bone IK for arms and legs, blending between poses with smoothed
## weights so every transition (dribble, crossover, gather, contest) is fluid.
## Local space matches the player node: +Z forward, +X to the player's right.

const UPPER_ARM := 0.31
const FOREARM := 0.30
const THIGH := 0.47
const SHIN := 0.47
const LIMB_R := 0.042
const SPINE_R := 0.055
const HEAD_R := 0.125
const BALL_R := 0.12

const S_NORMAL := 0
const S_SHOOTING := 1
const S_CONTEST := 2
const S_STEAL := 3
const S_PASSING := 4

var player
var color := Color.WHITE

## World-space hand positions [left, right], read by the contest system.
var hand_world: Array[Vector3] = [Vector3.ZERO, Vector3.ZERO]

var _segs := {}
var _knobs := {}
var _head: MeshInstance3D

var _gait := 0.0
var _gdir := Vector3(0, 0, 1)
var _w_gait := 0.0
var _w_crouch := 0.15
var _w_def := 0.0
var _w_up := 0.0
var _w_reach := 0.0
var _w_pass := 0.0
var _w_follow := 0.0
var _w_shoot := 0.0
var _w_air := 0.0
var _w_fade := 0.0
var _w_screen := 0.0
var _w_intense := 0.0
var _w_post := 0.0
var _w_protect := 0.0
var _bump := Vector3.ZERO
var _w_plant := 0.0

## Planted feet: each foot stays locked to the floor until the body has moved
## far enough past it, then swings to the next spot. Strides come out of the
## real movement, so nothing slides. The player reads the step rhythm to keep
## the dribble in time with the feet.
var _foot_lock: Array[Vector3] = [Vector3.ZERO, Vector3.ZERO]   # world, while planted
var _foot_from: Array[Vector3] = [Vector3.ZERO, Vector3.ZERO]
var _foot_swing: Array[float] = [-1.0, -1.0]   # -1 planted, -2 in the air, else 0..1 through a step
var _foot_dur: Array[float] = [0.25, 0.25]
var _foot_last_local: Array[Vector3] = [Vector3.ZERO, Vector3.ZERO]
var _feet_ready := false
var _since_step := 0.0
var step_interval := 0.35   # smoothed time between foot plants
var plants := 0             # foot plant counter
var last_plant_side := 1.0  # -1 left, +1 right
var ankle_world: Array[Vector3] = [Vector3.ZERO, Vector3.ZERO]
var _rhythm := false        # feet on the running rhythm (moving) or stepping only as needed
var _gphase := 0.0          # running cycle: 1.0 = two steps
var _hand_free: Array[Vector3] = [Vector3(-0.25, 0.9, 0.0), Vector3(0.25, 0.9, 0.0)]
var _contact_w: Array[float] = [0.0, 0.0]
var _contact_last: Array[Vector3] = [Vector3.ZERO, Vector3.ZERO]


func _ready() -> void:
	var mat := StandardMaterial3D.new()
	mat.albedo_color = color
	mat.roughness = 0.5
	var head_mat := StandardMaterial3D.new()
	head_mat.albedo_color = color.lightened(0.35)
	head_mat.roughness = 0.45
	var cyl := CylinderMesh.new()
	cyl.top_radius = 1.0
	cyl.bottom_radius = 1.0
	cyl.height = 1.0
	cyl.radial_segments = 10
	cyl.rings = 1
	var sph := SphereMesh.new()
	sph.radius = 1.0
	sph.height = 2.0
	sph.radial_segments = 12
	sph.rings = 6
	for n in ["spine", "neck", "shoulders", "hips", "uarm_l", "farm_l", "uarm_r", "farm_r",
			"thigh_l", "shin_l", "thigh_r", "shin_r", "foot_l", "foot_r"]:
		var mi := MeshInstance3D.new()
		mi.mesh = cyl
		mi.material_override = mat
		add_child(mi)
		_segs[n] = mi
	for n in ["shoulder_l", "shoulder_r", "elbow_l", "elbow_r", "hand_l", "hand_r", "hip_l", "hip_r",
			"knee_l", "knee_r", "ankle_l", "ankle_r", "pelvis", "chest"]:
		var mi := MeshInstance3D.new()
		mi.mesh = sph
		mi.material_override = mat
		add_child(mi)
		_knobs[n] = mi
	_head = MeshInstance3D.new()
	_head.mesh = sph
	_head.material_override = head_mat
	add_child(_head)


static func _ik(a: Vector3, t: Vector3, l1: float, l2: float, pole: Vector3) -> Array:
	var to := t - a
	var d := to.length()
	if d < 0.001:
		return [a + pole.normalized() * l1, t]
	var dir := to / d
	var dc := clampf(d, absf(l1 - l2) + 0.01, l1 + l2 - 0.002)
	var end := a + dir * dc
	var cos_a := clampf((l1 * l1 + dc * dc - l2 * l2) / (2.0 * l1 * dc), -1.0, 1.0)
	var sin_a := sqrt(1.0 - cos_a * cos_a)
	var perp := pole - dir * pole.dot(dir)
	if perp.length() < 0.001:
		perp = dir.cross(Vector3.RIGHT)
	perp = perp.normalized()
	var mid := a + dir * (l1 * cos_a) + perp * (l1 * sin_a)
	return [mid, end]


static func _approach(cur: float, target: float, rate: float, dt: float) -> float:
	return lerpf(cur, target, 1.0 - exp(-rate * dt))


func update_pose(dt: float) -> void:
	if dt <= 0.0:
		return
	var p = player
	var g = p.game
	var inv: Basis = p.global_transform.basis.inverse()
	var v_local: Vector3 = inv * p.vel
	var speed := Vector2(v_local.x, v_local.z).length()
	var air: bool = p.jump_y > 0.02
	var with_ball: bool = p.has_ball()
	var st: int = p.state
	var holder = g.ball.holder
	var defending: bool = holder != null and holder.team != p.team

	# ---- blend weights
	var t_gait := clampf(speed / 2.2, 0.0, 1.0)
	var t_crouch := 0.22        # players in a game are rarely bolt upright
	var t_def := 0.0
	if defending:
		t_def = 1.0
		t_crouch = 0.8 if Vector2(p.pos.x - holder.pos.x, p.pos.z - holder.pos.z).length() < 4.0 else 0.45
		if p.intense:
			t_crouch = 1.0
	elif with_ball and st == S_NORMAL:
		t_crouch = 0.5          # low with the ball: knees bent, hips back
		if p.posting or p.protecting:
			t_crouch = 0.7
	if st == S_SHOOTING:
		t_def = 0.0
		t_crouch = 0.55 if (p.state_t < JUMP_DIP and not air) else 0.0
	if p.land_t > 0.0 and not air:
		t_crouch = maxf(t_crouch, 0.7)       # absorb the landing
	if p.plant_t > 0.0:
		t_crouch = maxf(t_crouch, 0.5)
	if air:
		t_gait = 0.0
		t_crouch = 0.0
	var t_up := 1.0 if st == S_CONTEST else 0.0
	if p.hands_up and st == S_NORMAL:
		t_up = 0.85
	if defending and holder.state == S_SHOOTING and not holder.shot_released \
			and Vector2(p.pos.x - holder.pos.x, p.pos.z - holder.pos.z).length() < 2.5:
		t_up = maxf(t_up, 0.75)
	var t_reach := 1.0 if (st == S_STEAL and p.state_t < 0.3) else 0.0
	var t_pass := 1.0 if (st == S_PASSING and p.state_t < 0.2) else 0.0
	var t_follow := 1.0 if (st == S_SHOOTING and p.shot_released) else 0.0
	var t_shoot := 1.0 if (st == S_SHOOTING and not p.shot_released) else 0.0

	_w_gait = _approach(_w_gait, t_gait, 6.0, dt)
	_w_crouch = _approach(_w_crouch, t_crouch, 6.0, dt)
	_w_def = _approach(_w_def, t_def, 6.0, dt)
	_w_up = _approach(_w_up, t_up, 9.0, dt)
	_w_reach = _approach(_w_reach, t_reach, 13.0, dt)
	_w_pass = _approach(_w_pass, t_pass, 12.0, dt)
	_w_follow = _approach(_w_follow, t_follow, 10.0, dt)
	_w_shoot = _approach(_w_shoot, t_shoot, 10.0, dt)
	_w_air = _approach(_w_air, 1.0 if air else 0.0, 9.0, dt)
	var fading: bool = st == S_SHOOTING and (p.shot_type == "FADEAWAY" or p.shot_type == "POST FADE") and air
	_w_fade = _approach(_w_fade, 1.0 if fading else 0.0, 10.0, dt)
	_w_screen = _approach(_w_screen, 1.0 if p.screen_set else 0.0, 10.0, dt)
	_w_intense = _approach(_w_intense, 1.0 if p.intense and not p.hands_up else 0.0, 8.0, dt)
	_w_post = _approach(_w_post, 1.0 if p.posting and st == S_NORMAL else 0.0, 8.0, dt)
	_w_protect = _approach(_w_protect, 1.0 if p.protecting and st == S_NORMAL else 0.0, 8.0, dt)
	# body contact: the torso gives in the direction of the hit
	var bump_target := Vector3.ZERO
	if p.bump_t > 0.0:
		bump_target = inv * p.bump_dir * (p.bump_t / 0.3)
	_bump = _bump.lerp(bump_target, 1.0 - exp(-14.0 * dt))
	_w_plant = _approach(_w_plant, 1.0 if p.plant_t > 0.0 else 0.0, 16.0, dt)
	var one_hand: bool = st == S_SHOOTING and p.is_one_hand_shot()
	var knee_drive: bool = st == S_SHOOTING and p.shot_type in ["LAYUP", "HOP LAYUP", "DUNK", "FLOATER",
		"POST LAYUP", "DROP STEP", "STEP THROUGH", "POST DUNK", "ALLEY-OOP"]
	var shot_hand: float = p.shot_hand

	# ---- gait
	var gdir := Vector3(v_local.x, 0.0, v_local.z)
	if gdir.length() > 0.2:
		_gdir = _gdir.lerp(gdir.normalized(), 1.0 - exp(-10.0 * dt)).normalized()

	# ---- torso
	var bob := absf(sin(_gait)) * 0.045 * _w_gait
	# weight shifts over the planted foot each step
	var sway := -cos(_gait) * 0.028 * _w_gait * (1.0 - _w_def)
	var pelvis := Vector3(sway, 0.98 - _w_crouch * 0.24 - bob, -_w_crouch * 0.1)
	var lean_f := clampf(v_local.z * 0.045, -0.15, 0.32) * (1.0 - _w_shoot) + _w_crouch * 0.34 - _w_fade * 0.32
	var lean_s := clampf(v_local.x * 0.025, -0.12, 0.12)
	lean_f += _bump.z * 0.25 + _w_post * 0.1 - _w_plant * 0.3   # sit back into a plant
	lean_s += _bump.x * 0.25
	var chest := pelvis + Vector3(sin(lean_s), 1.0, sin(lean_f)).normalized() * 0.52
	var neck := chest + Vector3(0.0, 0.08, 0.015)
	var head := neck + Vector3(0.0, HEAD_R + 0.02, 0.01)
	# shoulders turn against the hips as the arms swing
	var twist := cos(_gait) * _w_gait * (1.0 - _w_def) * (1.0 - _w_shoot)
	var sh: Array[Vector3] = [chest + Vector3(-0.19, -0.03, -0.05 * twist), chest + Vector3(0.19, -0.03, 0.05 * twist)]
	var hips: Array[Vector3] = [pelvis + Vector3(-0.11, 0.0, 0.03 * twist), pelvis + Vector3(0.11, 0.0, -0.03 * twist)]

	# ---- legs
	var stance := 0.12 + maxf(_w_def, _w_screen) * 0.16
	var knees: Array[Vector3] = [Vector3.ZERO, Vector3.ZERO]
	var ankles: Array[Vector3] = [Vector3.ZERO, Vector3.ZERO]
	var xf: Transform3D = p.global_transform
	var to_local := xf.affine_inverse()
	var vel_w := Vector3(p.vel.x, 0.0, p.vel.z)
	var spd_w := vel_w.length()
	# Moving: a running rhythm from real gait numbers. Cadence and ground
	# contact depend on speed; the feet are half a cycle apart. Slow or
	# standing: feet stay put and only step when the body has moved off them.
	var cad := _cadence(spd_w)
	var cycle := 2.0 / cad
	var hip_h := maxf(pelvis.y - 0.07, 0.3)
	var max_r := sqrt(maxf((THIGH + SHIN) * (THIGH + SHIN) * 0.97 - hip_h * hip_h, 0.01))
	var duty := _duty(spd_w)
	if spd_w > 0.1:
		duty = minf(duty, 1.8 * max_r / (spd_w * cycle))   # never stretch a planted leg
	var stance_t := duty * cycle
	var both_down: bool = _foot_swing[0] < 0.0 and _foot_swing[1] < 0.0
	if air:
		_rhythm = false
	elif not _rhythm and spd_w > 0.8:
		_rhythm = true
		# start the rhythm with the foot that's further ahead just planted
		var ahead0 := (_foot_lock[0] - _foot_lock[1]).dot(vel_w) > 0.0
		_gphase = 0.0 if ahead0 else 0.5
		for i in 2:
			_foot_swing[i] = -1.0 if _foot_swing[i] != -2.0 else -2.0
	elif _rhythm and spd_w < 0.5 and both_down:
		_rhythm = false
	if _rhythm:
		# if the body is running away from a planted foot (braking, a sharp
		# cut), hurry the next step instead of letting the leg stretch
		var hurry := 1.0
		for i in 2:
			if _foot_swing[i] < 0.0:
				var hip_w := xf * hips[i]
				var from_hip := Vector2(_foot_lock[i].x - hip_w.x, _foot_lock[i].z - hip_w.z).length()
				if from_hip > max_r * 0.85:
					hurry = 3.0
		_gphase = fmod(_gphase + dt * cad * 0.5 * hurry, 64.0)
		_gait = _gphase * TAU
	_since_step += dt
	for i in 2:
		var s := -1.0 if i == 0 else 1.0
		var home_l := Vector3(s * stance, 0.07, 0.04 + _w_def * 0.03 * s)
		var f := home_l
		if air:
			# tuck in the air; layups and dunks drive the off knee up
			if knee_drive and is_equal_approx(s, -shot_hand):
				f = _foot_last_local[i].lerp(Vector3(s * 0.1, 0.62, 0.3), _w_air * 0.9)
			else:
				f = _foot_last_local[i].lerp(Vector3(s * 0.13, 0.2, -0.06), _w_air * 0.7)
			_foot_swing[i] = -2.0
		else:
			var home_w := xf * home_l
			home_w.y = 0.07
			if not _feet_ready or _foot_swing[i] == -2.0:
				# first frame or landing from a jump: plant where the foot is
				var land := xf * (home_l if not _feet_ready else _foot_last_local[i])
				land.y = 0.07
				_foot_lock[i] = land
				_foot_swing[i] = -1.0
			var fw: Vector3 = _foot_lock[i]
			# the heel kicks up behind at speed before the knee drives through
			var lift := (0.05 + spd_w * 0.04) * (1.0 - 0.5 * _w_def)
			if _rhythm:
				var u := fmod(_gphase + (0.5 if i == 1 else 0.0), 1.0)
				if u < duty:
					if _foot_swing[i] >= 0.0:
						_foot_lock[i] = home_w + vel_w * (stance_t * 0.5)
						_foot_swing[i] = -1.0
						_on_plant(s)
					fw = _foot_lock[i]
				else:
					if _foot_swing[i] < 0.0:
						_foot_from[i] = _foot_lock[i]
					var k := (u - duty) / maxf(1.0 - duty, 0.01)
					_foot_swing[i] = k
					# aim where the hip will be at touchdown, half a stance ahead
					var remaining := (1.0 - k) * (1.0 - duty) * cycle
					var target_w := home_w + vel_w * (remaining + stance_t * 0.5)
					fw = _foot_from[i].lerp(target_w, k * k * (3.0 - 2.0 * k))
					fw.y = 0.07 + sin(pow(k, 0.7) * PI) * lift
			else:
				var target_w := home_w
				if _foot_swing[i] < 0.0:
					var err := Vector2(_foot_lock[i].x - target_w.x, _foot_lock[i].z - target_w.z).length()
					var other_down: bool = _foot_swing[1 - i] < 0.0
					if (err > 0.2 and other_down) or err > 0.36:
						_foot_from[i] = _foot_lock[i]
						_foot_swing[i] = 0.0
						_foot_dur[i] = 0.3
				if _foot_swing[i] >= 0.0:
					_foot_swing[i] = minf(_foot_swing[i] + dt / _foot_dur[i], 1.0)
					var k2: float = _foot_swing[i]
					fw = _foot_from[i].lerp(target_w, k2 * k2 * (3.0 - 2.0 * k2))
					fw.y = 0.07 + sin(k2 * PI) * lift
					if k2 >= 1.0:
						_foot_lock[i] = target_w
						_foot_swing[i] = -1.0
						_on_plant(s)
			f = to_local * fw
		_foot_last_local[i] = f
		var leg := _ik(hips[i], f, THIGH, SHIN, Vector3(s * 0.15, 0.0, 1.0))
		knees[i] = leg[0]
		ankles[i] = leg[1]
		ankle_world[i] = xf * ankles[i]

	# ---- arms
	var ball_l: Vector3 = p.ball_local
	var dhand: float = p.dribble_hand()
	var elbows: Array[Vector3] = [Vector3.ZERO, Vector3.ZERO]
	var hands: Array[Vector3] = [Vector3.ZERO, Vector3.ZERO]
	for i in 2:
		var s := -1.0 if i == 0 else 1.0
		var swing := cos(_gait) * s * 0.26       # opposite arm to the forward leg
		# arms hang loose standing; running they bend near 90 degrees and swing
		# from the shoulder, the hand rising as it comes forward
		var rest: Vector3 = sh[i] + Vector3(s * 0.08, -0.52, 0.06)
		var run: Vector3 = sh[i] + Vector3(s * 0.1, -0.34 + 0.14 * maxf(swing, 0.0) / 0.26, swing)
		var free: Vector3 = rest.lerp(run, _w_gait)
		# defence: lead hand up at the ball, trail hand low in the passing lane
		var def_hand: Vector3 = Vector3(0.3, 0.1, 0.36) if s > 0.0 else Vector3(-0.5, -0.3, 0.16)
		free = free.lerp(sh[i] + def_hand + Vector3(0.0, 0.03 * sin(_gait * 0.5 + s), 0.0), _w_def)
		if with_ball and st == S_NORMAL:
			free = sh[i] + Vector3(s * 0.16, -0.3, 0.3)     # off-hand guards the ball
		free = free.lerp(sh[i] + Vector3(s * 0.55, -0.02, 0.32), _w_intense)   # wide, active hands
		if with_ball and not is_equal_approx(s, dhand):
			# off arm: bar the defender behind in the post, shield out front when protecting
			free = free.lerp(sh[i] + Vector3(s * 0.32, -0.18, -0.22), _w_post)
			free = free.lerp(sh[i] + Vector3(s * 0.36, -0.12, 0.22), _w_protect)
		free = free.lerp(sh[i] + Vector3(s * 0.07, 0.57, 0.1), _w_up)
		free = free.lerp(sh[i] + Vector3(-s * 0.15, -0.25, 0.2), _w_screen)   # arms crossed on a screen
		if one_hand and not is_equal_approx(s, shot_hand):
			free = sh[i] + Vector3(s * 0.25, 0.1, 0.3)     # off arm shields the ball
		var follow := Vector3(-0.03, 0.56, 0.24) if s > 0.0 else Vector3(0.06, 0.42, 0.2)
		if is_equal_approx(s, shot_hand):
			match p.shot_type:
				"LAYUP", "HOP LAYUP", "FLOATER", "POST LAYUP", "DROP STEP", "STEP THROUGH":
					follow = Vector3(0.0, 0.55, 0.35)
				"DUNK", "POST DUNK", "ALLEY-OOP":
					follow = Vector3(0.0, 0.3, 0.5)
				"HOOK", "POST HOOK":
					follow = Vector3(s * 0.25, 0.58, 0.0)
		free = free.lerp(sh[i] + follow, _w_follow)
		free = free.lerp(sh[i] + Vector3(-s * 0.06, -0.08, 0.56), _w_pass)
		if s > 0.0:
			free = free.lerp(sh[i] + Vector3(-0.12, -0.38, 0.56), _w_reach)
		_hand_free[i] = _hand_free[i].lerp(free, 1.0 - exp(-11.0 * dt))

		# contact with the ball: the dribbling hand rides the top of the ball,
		# both hands cradle it through the gather and set point
		var want := 0.0
		if with_ball:
			if st == S_SHOOTING and not p.shot_released:
				if one_hand:
					if is_equal_approx(s, shot_hand):
						want = 1.0
						_contact_last[i] = ball_l + Vector3(0.0, -0.12, -0.04)
				else:
					want = 1.0
					_contact_last[i] = ball_l + (Vector3(0.02, -0.11, -0.07) if s > 0.0 else Vector3(-0.12, -0.01, -0.01))
			elif st == S_NORMAL and is_equal_approx(dhand, s):
				want = 1.0
				_contact_last[i] = Vector3(ball_l.x, maxf(ball_l.y + BALL_R + 0.02, 0.62), ball_l.z)
		_contact_w[i] = _approach(_contact_w[i], want, 18.0, dt)
		var hand := _hand_free[i].lerp(_contact_last[i], _contact_w[i])
		var pole := Vector3(s * 0.7, -0.5, -0.5).lerp(Vector3(s * 0.2, -0.3, -1.0), _w_gait * (1.0 - _w_def))
		pole = pole.lerp(Vector3(s * 0.3, -0.45, 0.6), maxf(_w_up, maxf(_w_shoot, _w_follow)))
		var arm := _ik(sh[i], hand, UPPER_ARM, FOREARM, pole)
		elbows[i] = arm[0]
		hands[i] = arm[1]
		hand_world[i] = p.global_transform * hands[i]
	_feet_ready = true

	# ---- place meshes
	_seg("spine", pelvis, chest, SPINE_R)
	_seg("neck", chest, neck + Vector3(0, 0.03, 0), LIMB_R)
	_seg("shoulders", sh[0], sh[1], LIMB_R)
	_seg("hips", hips[0], hips[1], LIMB_R)
	_seg("uarm_l", sh[0], elbows[0], LIMB_R)
	_seg("farm_l", elbows[0], hands[0], LIMB_R * 0.9)
	_seg("uarm_r", sh[1], elbows[1], LIMB_R)
	_seg("farm_r", elbows[1], hands[1], LIMB_R * 0.9)
	_seg("thigh_l", hips[0], knees[0], LIMB_R * 1.1)
	_seg("shin_l", knees[0], ankles[0], LIMB_R)
	_seg("thigh_r", hips[1], knees[1], LIMB_R * 1.1)
	_seg("shin_r", knees[1], ankles[1], LIMB_R)
	_seg("foot_l", ankles[0], ankles[0] + Vector3(0.0, -0.05, 0.15), LIMB_R * 0.9)
	_seg("foot_r", ankles[1], ankles[1] + Vector3(0.0, -0.05, 0.15), LIMB_R * 0.9)
	_knob("shoulder_l", sh[0], LIMB_R)
	_knob("shoulder_r", sh[1], LIMB_R)
	_knob("elbow_l", elbows[0], LIMB_R)
	_knob("elbow_r", elbows[1], LIMB_R)
	_knob("hand_l", hands[0], LIMB_R * 1.35)
	_knob("hand_r", hands[1], LIMB_R * 1.35)
	_knob("hip_l", hips[0], LIMB_R * 1.1)
	_knob("hip_r", hips[1], LIMB_R * 1.1)
	_knob("knee_l", knees[0], LIMB_R * 1.05)
	_knob("knee_r", knees[1], LIMB_R * 1.05)
	_knob("ankle_l", ankles[0], LIMB_R)
	_knob("ankle_r", ankles[1], LIMB_R)
	_knob("pelvis", pelvis, SPINE_R)
	_knob("chest", chest, SPINE_R)
	_head.transform = Transform3D(Basis.from_scale(Vector3.ONE * HEAD_R), head)


const JUMP_DIP := 0.18


## Steps per second by speed. Recreational runners land around 160-180
## steps/min; the slow end is a walk, the fast end a sprint.
static func _cadence(v: float) -> float:
	if v < 1.0:
		return 1.7
	if v < 4.3:
		return lerpf(1.7, 2.85, (v - 1.0) / 3.3)
	return lerpf(2.85, 3.3, clampf((v - 4.3) / 2.5, 0.0, 1.0))


## Fraction of the cycle a foot spends on the floor: over half when walking,
## about a quarter at a sprint (where both feet leave the floor between steps).
static func _duty(v: float) -> float:
	if v < 1.0:
		return 0.62
	if v < 4.3:
		return lerpf(0.62, 0.4, (v - 1.0) / 3.3)
	return lerpf(0.4, 0.28, clampf((v - 4.3) / 2.5, 0.0, 1.0))


func _on_plant(side: float) -> void:
	step_interval = lerpf(step_interval, clampf(_since_step, 0.12, 0.8), 0.35)
	_since_step = 0.0
	plants += 1
	last_plant_side = side


func _seg(n: String, a: Vector3, b: Vector3, r: float) -> void:
	var mi: MeshInstance3D = _segs[n]
	var d := b - a
	var l := d.length()
	if l < 0.0001:
		mi.visible = false
		return
	mi.visible = true
	var y := d / l
	var x := y.cross(Vector3.FORWARD)
	if x.length() < 0.01:
		x = y.cross(Vector3.RIGHT)
	x = x.normalized()
	var z := x.cross(y)
	mi.transform = Transform3D(Basis(x * r, y * l, z * r), (a + b) * 0.5)


func _knob(n: String, p: Vector3, r: float) -> void:
	var mi: MeshInstance3D = _knobs[n]
	mi.transform = Transform3D(Basis.from_scale(Vector3.ONE * r), p)
