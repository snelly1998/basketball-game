extends Node3D
## Stick figure body. Moving and dribbling, the body comes from real motion
## capture (scripts/mocap/motion_lib.gd), blended by speed and kept in step
## with the feet; shots, passes, contests, defence and contact are built on
## top with two-bone IK, blending between poses with smoothed weights so every
## transition (dribble, crossover, gather, contest) is fluid.
## Local space matches the player node: +Z forward, +X to the player's right.

const MotionLib = preload("res://scripts/mocap/motion_lib.gd")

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
## Where the hands were the frame before, and how fast they move (world), so
## a swipe or a block can be tested along the hand's whole path.
var hand_prev: Array[Vector3] = [Vector3.ZERO, Vector3.ZERO]
var hand_vel: Array[Vector3] = [Vector3.ZERO, Vector3.ZERO]
var hand_target: Array[Vector3] = [Vector3.ZERO, Vector3.ZERO]   # where each hand was sent (world), for the tests
## Leg joints in the world, for the ball to collide with: hip, knee, ankle,
## toe for the left leg, then the right. leg_prev is the frame before.
var leg_world: Array[Vector3] = []
var leg_prev: Array[Vector3] = []
var frame_dt := 1.0 / 60.0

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
var _foot_mode: Array[int] = [-1, -1]      # which source placed the foot last frame
var _foot_blend_from: Array[Vector3] = [Vector3.ZERO, Vector3.ZERO]   # world, where it was when the source changed
var _foot_blend_t: Array[float] = [1.0, 1.0]
var _feet_ready := false
var _last_pos := Vector3.ZERO    # where the body was last frame (to notice it being moved)
var _since_step := 0.0
var step_interval := 0.35   # smoothed time between foot plants
var plants := 0             # foot plant counter
var last_plant_side := 1.0  # -1 left, +1 right
var ankle_world: Array[Vector3] = [Vector3.ZERO, Vector3.ZERO]
var _rhythm := false        # feet on the running rhythm (moving) or stepping only as needed
var _gphase := 0.0          # running cycle: 1.0 = two steps
var _hand_free: Array[Vector3] = [Vector3(-0.25, 0.9, 0.0), Vector3(0.25, 0.9, 0.0)]
var _contact_w: Array[float] = [0.0, 0.0]
var _contact_v: Array[float] = [0.0, 0.0]
var _arm_pole: Array[Vector3] = [Vector3.ZERO, Vector3.ZERO]
var _leg_pole: Array[Vector3] = [Vector3.ZERO, Vector3.ZERO]
var _foot_was_planted: Array[bool] = [false, false]
var _arm_bend: Array[Vector3] = [Vector3(-0.3, -0.3, -0.5), Vector3(0.3, -0.3, -0.5)]   # last frame's elbow direction
var _leg_bend: Array[Vector3] = [Vector3.ZERO, Vector3.ZERO]
# snap absorber on the limb targets: feet (world) 0-1, hands (body) 2-3
var _abs_last: Array[Vector3] = [Vector3.INF, Vector3.INF, Vector3.INF, Vector3.INF]
var _abs_vel: Array[Vector3] = [Vector3.ZERO, Vector3.ZERO, Vector3.ZERO, Vector3.ZERO]
var _abs_off: Array[Vector3] = [Vector3.ZERO, Vector3.ZERO, Vector3.ZERO, Vector3.ZERO]   # how fast each hand is taking or letting go of the ball
var _contact_last: Array[Vector3] = [Vector3.ZERO, Vector3.ZERO]
var arm_k := 1.0           # arm length against the standard body (Lumbering Larry's are long)
var gait_hz := 1.4          # running cycles (two steps) a second, for the dribble rhythm

## Motion capture layer
var use_mocap := true
var _mo_w := 0.0            # how much of the body comes from the clips
var _mo_wts := {}           # clip entry name -> blend weight
var _mo_gait_w := 0.0       # share of the blend that runs on a gait rhythm
var _mo_stand_f := 0.0      # frame in the standing clip
var _mo_angle := 0.0        # run direction against facing (radians)
var _mo_reverse := false    # backpedalling: the clips run backwards
var _mo_feet := false       # feet planted from the clips' foot contacts
var _mo_down: Array[bool] = [true, true]
var _mo_lift: Array[Vector3] = [Vector3.ZERO, Vector3.ZERO]   # foot offset from the clip at lift-off
var _mo_lift_t: Array[float] = [9.0, 9.0]
var _mo_lift_v: Array[Vector3] = [Vector3.ZERO, Vector3.ZERO]   # the offset's speed at lift-off (local)
var _mo_clip_prev: Array[Vector3] = [Vector3.INF, Vector3.INF]  # the clip's foot last frame (local)
const LIFT_T := 0.14       # seconds for a lifting foot to catch the clip's swing
var _mo_contact: Array[float] = [1.0, 1.0]
var _mo_wait: Array[bool] = [false, false]
var _w_reach_lean := 0.0
var _w_fall := 0.0        # knocked down: sitting on the floor
var _catch_w := 0.0      # hands out for a pass or rebound
var _reach_side := 0.0     # the hand a block or contest jump reaches with
var _track_w := 0.0        # how far the reaching hand has gone over to the ball
var _ds_w := 0.0     # how much of the on-the-spot dribble clip is playing: its feet are wide
var _js_w := 0.0            # jump shot clip weight
var _js_f := 0.0            # frame in the jump shot clip
var _js_vy0 := 0.0          # take-off speed of this jump
var _js_on := false
var _js_name := "jumper"    # which one-shot clip: the jumper, or the layup / dunk from video
var video_ball := Vector3.INF   # where the layup/dunk clip's hands hold the ball (rig units), or INF
var _js_down: Array[int] = [0, 0]   # per foot: 0 up, 1 planted at _foot_lock while the clip has it down, 2 let go early (out of reach)
var _js_lift: Array[Vector3] = [Vector3.ZERO, Vector3.ZERO]   # offset from the clip's foot when it left its lock
var _js_lift_t: Array[float] = [9.0, 9.0]
var _dm_w := 0.0            # dribble move layer weight
var _dm_on := false
var _dm_kind := ""          # which dribble move
var _dm_u := 0.0            # progress through it, 0..1
var _dm_s := 1.0            # the hand the ball started in (+1 right)
var _dm_feet := false       # the move places the feet (only near standing)
var _dm_from: Array[Vector3] = [Vector3.ZERO, Vector3.ZERO]   # world: foot before its step
var _dm_to: Array[Vector3] = [Vector3.INF, Vector3.INF]       # world: where the step lands
var _dm_rec_u: Array[float] = [0.0, 0.0]   # seconds into the trailing foot's recovery step
var _w_hang := 0.0
var _hang_th := 0.0         # body swing under the rim (radians, + toward the basket)
var _hang_w := 0.0
var _hang_leg := 0.0        # the legs trail the swing
var _hang_on := false
var mo_forced := 0          # early steps forced by a stretched leg (for the tests)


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


static func _ik(a: Vector3, t: Vector3, l1: float, l2: float, pole: Vector3, fallback := Vector3.ZERO) -> Array:
	var to := t - a
	var d := to.length()
	if d < 0.001:
		return [a + pole.normalized() * l1, t]
	var dir := to / d
	var dc := clampf(d, absf(l1 - l2) + 0.01, l1 + l2 - 0.002)
	var end := a + dir * dc
	var cos_a := clampf((l1 * l1 + dc * dc - l2 * l2) / (2.0 * l1 * dc), -1.0, 1.0)
	var sin_a := sqrt(1.0 - cos_a * cos_a)
	var pn := pole.normalized() if pole.length() > 0.001 else Vector3.FORWARD
	var perp := pn - dir * pn.dot(dir)
	var pl := perp.length()
	if fallback != Vector3.ZERO and pl < 0.5:
		# the bend direction lines up with the limb: keep bending the way the
		# joint went last frame, so it doesn't spin round the limb
		var pp := fallback - dir * fallback.dot(dir)
		if pp.length() > 0.001:
			pp = pp.normalized()
			perp = pp if pl < 0.001 else perp.normalized().slerp(pp, 1.0 - pl / 0.5)
	if perp.length() < 0.001:
		perp = dir.cross(Vector3.RIGHT)
	perp = perp.normalized()
	var mid := a + dir * (l1 * cos_a) + perp * (l1 * sin_a)
	return [mid, end]


## Forget where the feet were planted and what the limbs were doing: the
## next frame plants under the body and eases from there.
func _put_down() -> void:
	_feet_ready = false
	_foot_swing = [-1.0, -1.0]
	_foot_blend_t = [1.0, 1.0]
	_mo_feet = false
	_mo_down = [true, true]
	_mo_clip_prev = [Vector3.INF, Vector3.INF]
	_dm_on = false
	_dm_to = [Vector3.INF, Vector3.INF]
	_js_down = [0, 0]


## A limb target that jumps (a source handing over, a lock moving) keeps
## its motion and bleeds the jump off over a few frames instead.
func _absorb(c: int, target: Vector3, dt: float, thr: float) -> Vector3:
	if not _feet_ready or _abs_last[c] == Vector3.INF or dt <= 0.0:
		_abs_last[c] = target
		_abs_vel[c] = Vector3.ZERO
		_abs_off[c] = Vector3.ZERO
		return target
	var raw_last := _abs_last[c] - _abs_off[c]
	var jump := target - (raw_last + _abs_vel[c] * dt)
	if jump.length() > thr:
		_abs_off[c] -= jump - jump.limit_length(thr)
	_abs_off[c] *= exp(-14.0 * dt)
	var out := target + _abs_off[c]
	# the motion carried forward is the limb's own, so a hand that stops on a
	# still target settles on it instead of being held off it by the speed it
	# arrived with
	_abs_vel[c] = _abs_vel[c].lerp((out - _abs_last[c]) / dt, 0.5)
	_abs_last[c] = out
	return out


## The ball goes where the hand holding it actually got to: where the arm
## came up short of the ball, or the hand was taken elsewhere, the ball is
## moved by the difference (while that hand is on it), so it is never held in
## mid-air past the fingers. Returns the ball's new position (body units).
func _ball_to_hand(i: int, hands: Array[Vector3], ball_l: Vector3, touch: float) -> Vector3:
	var p = player
	if _contact_w[i] <= 0.5 or touch <= 0.0:
		return ball_l
	var short: Vector3 = hands[i] - _contact_last[i]
	if short.length() < 0.003:
		return ball_l
	var out := ball_l + short * smoothstep(0.5, 1.0, _contact_w[i]) * touch
	p.ball_local = out
	p.game.ball.position = p.held_ball_world()
	return out


## Turns direction a toward b by share k of the angle, at most max_ang
## radians, about a steady axis (never through zero).
static func _turn_toward(a: Vector3, b: Vector3, k: float, max_ang: float) -> Vector3:
	var ang := a.angle_to(b)
	if ang < 0.0001:
		return b
	var axis := a.cross(b)
	if axis.length() < 0.0001:
		axis = a.cross(Vector3.UP if absf(a.y) < 0.9 else Vector3.RIGHT)
	return a.rotated(axis.normalized(), minf(ang * k, max_ang)).normalized()


static func _approach(cur: float, target: float, rate: float, dt: float) -> float:
	return lerpf(cur, target, 1.0 - exp(-rate * dt))


func update_pose(dt: float) -> void:
	if dt <= 0.0:
		return
	var p = player
	var g = p.game
	# the body was put somewhere (a reset, a lineup, a throw-in): the feet
	# and the limb easing start again under it, instead of the legs reaching
	# back for a spot on the floor a court away
	var flat_pos := Vector3(p.pos.x, 0.0, p.pos.z)
	if _feet_ready and flat_pos.distance_to(_last_pos) > maxf(0.4, 9.0 * dt):
		_put_down()
	_last_pos = flat_pos
	# the rig works in a standard-size body; the node is scaled to the player's size
	var inv: Basis = p.global_transform.basis.scaled(Vector3.ONE * p.size).inverse()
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
		bump_target = inv * p.bump_dir * (p.bump_t / 0.3) * (0.7 + p.bump_k)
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

	# ---- motion capture body
	var mo := _mocap(dt, v_local, speed, with_ball, st, defending, air, holder)
	var mw := _mo_w if not mo.is_empty() else 0.0
	var js := _jump_shot(dt, st, air)
	if not js.is_empty():
		# a jumper, layup or dunk: the real shooter's dip, lift and landing
		# for body and legs, crossfaded with the running clips rather than
		# switched in, so the take-off doesn't jump between the two
		if mo.is_empty() or mw < 0.001:
			mo = js
		else:
			var s := _js_w / maxf(maxf(mw, _js_w), 0.001)
			var mixed := {}
			for j in mo:
				mixed[j] = (mo[j] as Vector3).lerp(js[j], s)
			mo = mixed
		mw = maxf(mw, _js_w)
	_dribble_move(dt, st, air)
	if mw > 0.001:
		var react := Vector3(_bump.x, 0.0, _bump.z) * 0.13
		pelvis = pelvis.lerp(mo["pelvis"] + Vector3(0.0, -_w_plant * 0.07, 0.0), mw)
		chest = chest.lerp(mo["chest"] + react, mw)
		neck = neck.lerp(mo["neck"] + react, mw)
		var up_dir: Vector3 = (mo["head"] - mo["neck"]).normalized()
		head = head.lerp(mo["head"] + up_dir * 0.07 + react, mw)
		sh[0] = sh[0].lerp(mo["shoulder_l"] + react, mw)
		sh[1] = sh[1].lerp(mo["shoulder_r"] + react, mw)
		hips[0] = hips[0].lerp(mo["hip_l"], mw)
		hips[1] = hips[1].lerp(mo["hip_r"], mw)
		if _w_fade > 0.01:
			var back := Vector3(0.0, 0.0, -0.16 * _w_fade * mw)
			chest += back
			neck += back
			head += back
			sh[0] += back
			sh[1] += back
	# ---- dribble move: weight shift, sink and lean layered on the clips
	if _dm_w > 0.001:
		var lay := _dm_layer()
		var off: Vector3 = lay["pelvis"] * _dm_w
		var rot := Basis(Vector3.RIGHT, lay["pitch"] * _dm_w) * Basis(Vector3.FORWARD, lay["roll"] * _dm_w)
		var piv := pelvis
		pelvis += off
		chest = pelvis + rot * (chest - piv)
		neck = pelvis + rot * (neck - piv)
		head = pelvis + rot * (head - piv)
		for i in 2:
			sh[i] = pelvis + rot * (sh[i] - piv)
			hips[i] += off

	# ---- two bodies up against each other: neither leans into the other's
	# half of the gap, so chests and heads stay apart (separation only keeps
	# the hips 0.6 m off)
	var inv0: Transform3D = p.global_transform.scaled_local(Vector3.ONE * p.size).affine_inverse()
	for o in g.players:
		if o == p or o.team == p.team:
			continue
		var gap: float = Vector2(o.pos.x - p.pos.x, o.pos.z - p.pos.z).length()
		if gap > 1.4:
			continue
		var ol: Vector3 = inv0 * Vector3(o.pos.x, p.global_position.y, o.pos.z)
		var dir := Vector3(ol.x, 0.0, ol.z).normalized()
		var lim: float = (gap * 0.5 - 0.15) / p.size
		var over := 0.0
		for q in [chest, neck, head, sh[0], sh[1]]:
			over = maxf(over, (q - pelvis).dot(dir) - lim)
		if over > 0.0:
			var back := -dir * over
			chest += back
			neck += back
			head += back
			sh[0] += back
			sh[1] += back
	# ---- in the air for a block or contest: the body leans out over the
	# ball's side and toward it, the way a reaching jumper's trunk follows the arm
	_w_reach_lean = _approach(_w_reach_lean, 1.0 if st == S_CONTEST and air else 0.0, 7.0, dt)
	if _w_reach_lean > 0.01 and g.ball.holder != p:
		var bl: Vector3 = inv0 * p.predict_ball(0.1)
		var off := Vector3(bl.x - chest.x, 0.0, bl.z - chest.z)
		if off.length() > 0.05:
			var ang := clampf(off.length() * 0.45, 0.0, 0.38) * _w_reach_lean
			var rot := Basis(Vector3.UP.cross(off.normalized()), ang)
			chest = pelvis + rot * (chest - pelvis)
			neck = pelvis + rot * (neck - pelvis)
			head = pelvis + rot * (head - pelvis)
			sh[0] = pelvis + rot * (sh[0] - pelvis)
			sh[1] = pelvis + rot * (sh[1] - pelvis)
	# ---- legs
	var stance := 0.12 + maxf(maxf(_w_def, _w_screen) * 0.16, _ds_w * 0.3)
	var knees: Array[Vector3] = [Vector3.ZERO, Vector3.ZERO]
	var ankles: Array[Vector3] = [Vector3.ZERO, Vector3.ZERO]
	var xf: Transform3D = p.global_transform.scaled_local(Vector3.ONE * p.size)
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
	# feet from the clips while running forward on a clip's rhythm
	var mo_feet_on := mw > 0.6 and spd_w > 1.0 and _mo_gait_w > 0.6
	var mo_feet_stay := mw > 0.35 and spd_w > 0.6 and _mo_gait_w > 0.4
	if not air and not mo.is_empty() and (mo_feet_on or (_mo_feet and mo_feet_stay)):
		if not _mo_feet:
			_mo_feet = true
			for i in 2:
				_mo_down[i] = _foot_swing[i] == -1.0
				_mo_lift_t[i] = 9.0
				_mo_lift[i] = Vector3.ZERO
				if not _mo_down[i]:
					_mo_lift[i] = _foot_last_local[i] - (mo["ankle_l"] if i == 0 else mo["ankle_r"])
					_mo_lift_t[i] = 0.0
		_rhythm = true
	elif _mo_feet:
		_mo_feet = false
		for i in 2:
			if _foot_swing[i] != -1.0:
				_foot_swing[i] = -2.0     # plant where the foot is and carry on stepping
	if _mo_feet:
		pass
	elif air:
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
	if _rhythm and not _mo_feet:
		# if the body is running away from a planted foot (braking, a sharp
		# cut), hurry the next step instead of letting the leg stretch
		var hurry := 1.0
		for i in 2:
			if _foot_swing[i] < 0.0:
				var hip_w := xf * hips[i]
				var from_hip := Vector2(_foot_lock[i].x - hip_w.x, _foot_lock[i].z - hip_w.z).length()
				if from_hip > max_r * 0.85:
					hurry = 3.0 if from_hip < max_r else 6.0
		_gphase = fmod(_gphase + dt * cad * 0.5 * hurry, 64.0)
		_gait = _gphase * TAU
		gait_hz = cad * 0.5
	_since_step += dt
	for i in 2:
		var s := -1.0 if i == 0 else 1.0
		var home_l := Vector3(s * stance, 0.07, 0.04 + _w_def * 0.03 * s)
		var f := home_l
		var pole_leg := Vector3(s * 0.15, 0.0, 1.0)
		var mode := 0
		if _js_w > 0.01 and _js_on and not js.is_empty():
			# jumper feet: planted through the dip, the clip's tuck in the air
			if air:
				f = _reach_floor(js["ankle_l" if i == 0 else "ankle_r"], s)
				_foot_swing[i] = -2.0
				_js_down[i] = 0
			else:
				# the dip of a jumper, the last steps into a layup or dunk: a
				# foot the clip has down stays where it landed while the body
				# carries on over it
				f = _video_foot(i, s, js["ankle_l" if i == 0 else "ankle_r"], xf, to_local, hips[i], max_r, dt)
		elif _dm_on and _dm_feet and not air:
			mode = 1
			f = _dm_foot(i, s, xf, to_local)
		elif _mo_feet and not air:
			mode = 2
			f = _mocap_foot(i, s, mo, xf, to_local, hips[i], max_r, dt, v_local)
			var mk: Vector3 = mo["knee_l" if i == 0 else "knee_r"]
			var mh: Vector3 = mo["hip_l" if i == 0 else "hip_r"]
			var ma: Vector3 = mo["ankle_l" if i == 0 else "ankle_r"]
			var bend := mk - (mh + ma) * 0.5
			if bend.length() > 0.01:
				pole_leg = pole_leg.lerp(bend.normalized(), 0.8)
		elif air:
			mode = 3
			# tuck in the air; layups and dunks drive the off knee up
			if knee_drive and is_equal_approx(s, -shot_hand):
				f = _foot_last_local[i].lerp(Vector3(s * 0.1, 0.62, 0.3), _w_air * 0.9)
			else:
				f = _foot_last_local[i].lerp(Vector3(s * 0.13, 0.2, -0.06), _w_air * 0.7)
			f = _reach_floor(f, s)
			_foot_swing[i] = -2.0
		else:
			mode = 4 if _rhythm else 5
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
					# settling into the wide dribble stance takes a smaller step
					if (err > (0.2 if _ds_w < 0.5 else 0.1) and other_down) or err > 0.36:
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
		# a foot handed from one source to another (clip, move, gait, air)
		# eases over instead of jumping to where the new source has it
		var mode_changed := mode != _foot_mode[i] and _foot_mode[i] >= 0 and _feet_ready
		if mode != _foot_mode[i]:
			if _foot_mode[i] >= 0 and _feet_ready:
				_foot_blend_from[i] = xf * _foot_last_local[i]
				_foot_blend_t[i] = 0.0
			_foot_mode[i] = mode
		if _foot_blend_t[i] < 1.0:
			_foot_blend_t[i] = minf(1.0, _foot_blend_t[i] + dt / 0.16)
			var bk := _foot_blend_t[i]
			f = to_local * _foot_blend_from[i].lerp(xf * f, bk * bk * (3.0 - 2.0 * bk))
		var raw_w := xf * f
		var prev_out := _abs_last[i]
		var fw_out := _absorb(i, raw_w, dt, 0.035)
		var planted := _foot_swing[i] == -1.0 and mode != 3
		if planted:
			if mode_changed and _foot_was_planted[i] and prev_out != Vector3.INF:
				# a planted foot handed to another source stays where it is
				_foot_lock[i] = Vector3(prev_out.x, 0.07, prev_out.z)
				fw_out = Vector3(prev_out.x, raw_w.y, prev_out.z)
			elif not _foot_was_planted[i] and (_foot_blend_t[i] < 1.0 or _abs_off[i].length() > 0.002):
				# a foot coming down while a handover or a jump is still being
				# eased plants where it actually is
				_foot_lock[i] = Vector3(fw_out.x, 0.07, fw_out.z)
			else:
				fw_out = Vector3(_foot_lock[i].x, raw_w.y, _foot_lock[i].z)
			# planted feet hold still: nothing left to ease
			_foot_blend_t[i] = 1.0
			_abs_off[i] = Vector3.ZERO
			_abs_last[i] = fw_out
			_abs_vel[i] = Vector3.ZERO
		_foot_was_planted[i] = planted
		f = to_local * fw_out
		_foot_last_local[i] = f
		# knees bend forward of the hips, and turn over a few frames when the
		# source's bend direction changes, never flipping through the leg
		pole_leg.z = maxf(pole_leg.z, 0.35)
		pole_leg = pole_leg.normalized()
		if not _feet_ready or _leg_pole[i] == Vector3.ZERO:
			_leg_pole[i] = pole_leg
		else:
			_leg_pole[i] = _turn_toward(_leg_pole[i], pole_leg, 1.0 - exp(-14.0 * dt), 9.0 * dt)
		var leg := _ik(hips[i], f, THIGH, SHIN, _leg_pole[i], _leg_bend[i] if _leg_bend[i] != Vector3.ZERO else Vector3(s * 0.15, 0.0, 1.0))
		knees[i] = leg[0]
		ankles[i] = leg[1]
		ankle_world[i] = xf * ankles[i]

	# ---- arms
	if with_ball and st == S_NORMAL and not p.chest_hold:
		# with this frame's legs, the dribble still can't pass through them
		var toe := Vector3(0.0, -0.05, 0.15)
		var nb: Vector3 = p._keep_ball_off_legs(p.ball_local, [hips[0], knees[0], ankles[0], ankles[0] + toe,
			hips[1], knees[1], ankles[1], ankles[1] + toe])
		if not nb.is_equal_approx(p.ball_local):
			p.ball_local = nb
			g.ball.position = p.held_ball_world()
	var ball_l: Vector3 = p.ball_local
	var dhand: float = p.dribble_hand()
	var elbows: Array[Vector3] = [Vector3.ZERO, Vector3.ZERO]
	var hands: Array[Vector3] = [Vector3.ZERO, Vector3.ZERO]
	_catch_w = _approach(_catch_w, 1.0 if p.catch_target != Vector3.INF and not with_ball else 0.0, 12.0, dt)
	# the hand holding the ball is solved first: where its arm comes up short
	# of the ball, the ball comes to the hand (the other hand's spot on it
	# moving with it), so the ball is never held in mid-air past the fingers
	var primary := 1
	if with_ball and st == S_SHOOTING:
		primary = 1 if shot_hand > 0.0 else 0
	elif with_ball and st == S_NORMAL and not p.chest_hold:
		primary = 1 if dhand > 0.0 else 0
	for i in ([1, 0] if primary == 1 else [0, 1]):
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
		_hand_free[i] = _hand_free[i].lerp(free, 1.0 - exp(-11.0 * dt))
		var free_now: Vector3 = _hand_free[i]
		var arm_mw := 0.0
		if mw > 0.001:
			var ov := maxf(maxf(maxf(_w_up, _w_pass), maxf(_w_follow, _w_shoot)),
				maxf(maxf(_w_reach, _w_screen), maxf(_w_intense, maxf(_w_post, _w_protect))))
			if _js_on and _js_name != "jumper":
				ov = 0.0      # a layup or dunk from video: the real player's arms, ball and all
			arm_mw = mw * (1.0 - ov)
			free_now = free_now.lerp(mo["hand_l" if i == 0 else "hand_r"], arm_mw)

		# contact with the ball: the dribbling hand rides the top of the ball,
		# both hands cradle it through the gather and set point
		var want := 0.0
		var touch := 1.0
		if with_ball:
			if st == S_SHOOTING and not p.shot_released:
				if one_hand:
					if is_equal_approx(s, shot_hand):
						want = 1.0
						_contact_last[i] = ball_l + Vector3(0.0, -0.12, -0.04)
				else:
					want = 1.0
					_contact_last[i] = ball_l + (Vector3(0.02, -0.11, -0.07) if s > 0.0 else Vector3(-0.12, -0.01, -0.01))
			elif p.chest_hold and (st == S_NORMAL or st == S_CONTEST):
				# held to the chest: a hand either side of it
				want = 1.0
				_contact_last[i] = ball_l + Vector3(s * 0.11, -0.03, -0.04)
			elif st == S_NORMAL and is_equal_approx(dhand, s) and not p.spin_loose:
				want = 1.0
				_contact_last[i] = Vector3(ball_l.x, ball_l.y + p.dribble_palm_dy + BALL_R / p.size + 0.01, ball_l.z)
				# out of the hand (the palm waiting above it) the bounce is its own
				touch = clampf(1.0 - p.dribble_palm_dy / 0.03, 0.0, 1.0)
		# letting go of the ball after a push or a hand switch, the arm follows
		# through and eases off; taking it is quick
		var om := 22.0 if want > _contact_w[i] else 10.0
		_contact_v[i] += (om * om * (want - _contact_w[i]) - 2.0 * om * _contact_v[i]) * dt
		_contact_w[i] = clampf(_contact_w[i] + _contact_v[i] * dt, 0.0, 1.0)
		if (_contact_w[i] >= 1.0 and _contact_v[i] > 0.0) or (_contact_w[i] <= 0.0 and _contact_v[i] < 0.0):
			_contact_v[i] = 0.0
		# a swipe: the hand goes for the ball along the steal path
		# long arms reach further for the same pose (targets on the ball stay put)
		free_now = sh[i] + (free_now - sh[i]) * arm_k
		if st == S_STEAL and is_equal_approx(s, p.steal_hand):
			free_now = free_now.lerp(to_local * p.steal_reach_point(), _w_reach)
		# a block or contest in the air: the hand goes at the ball
		var bt := _ball_track(s, sh[i], to_local)
		if bt.w > 0.001:
			free_now = free_now.lerp(bt.pos, bt.w)
		# a pass or a rebound coming: both hands go out to meet the ball, either
		# side of it, at full stretch while it's still out of reach
		if _catch_w > 0.001 and p.catch_target != Vector3.INF:
			var ct: Vector3 = to_local * p.catch_target
			var side := (ct - (sh[0] + sh[1]) * 0.5)
			side = Vector3(side.z, 0.0, -side.x).normalized() if Vector2(side.x, side.z).length() > 0.05 else Vector3.RIGHT
			if side.x * s < 0.0:
				side = -side
			var tgt: Vector3 = ct + side * (BALL_R + 0.03) / p.size
			var dd := tgt.distance_to(sh[i])
			var rr := ARM_REACH * arm_k
			if dd > rr:
				tgt = sh[i] + (tgt - sh[i]) * (rr * 1.01 / dd)
			# a ball coming from behind: the hands wait at the side, not flung
			# back while running, and only go back for it in the last moment
			var behind := clampf((sh[i].z - ct.z) / 0.6, 0.0, 1.0)
			var far := smoothstep(0.5, 1.4, ct.distance_to(sh[i]))
			tgt.z = maxf(tgt.z, sh[i].z - 0.25 - 0.6 * (1.0 - far))
			free_now = free_now.lerp(tgt, _catch_w * (1.0 - behind * far * 0.8))
		var hand := free_now.lerp(_contact_last[i], _contact_w[i])
		var pole := Vector3(s * 0.7, -0.5, -0.5).lerp(Vector3(s * 0.2, -0.3, -1.0), _w_gait * (1.0 - _w_def))
		pole = pole.lerp(Vector3(s * 0.3, -0.45, 0.6), maxf(_w_up, maxf(_w_shoot, _w_follow)))
		if arm_mw > 0.001:
			var me: Vector3 = mo["elbow_l" if i == 0 else "elbow_r"]
			var out := me - (sh[i] + hand) * 0.5
			if out.length() > 0.01:
				pole = pole.lerp(out.normalized(), arm_mw)
		# the elbow's bend direction turns over a few frames, never flips
		if not _feet_ready or _arm_pole[i] == Vector3.ZERO:
			_arm_pole[i] = pole.normalized()
		else:
			_arm_pole[i] = _turn_toward(_arm_pole[i], pole.normalized(), 1.0 - exp(-16.0 * dt), 9.0 * dt)
		hand = _absorb(2 + i, hand, dt, 0.07)
		var arm := _ik(sh[i], hand, UPPER_ARM * arm_k, FOREARM * arm_k, _arm_pole[i], _arm_bend[i])
		elbows[i] = arm[0]
		hands[i] = arm[1]
		if i == primary:
			ball_l = _ball_to_hand(i, hands, ball_l, touch)
		_arm_bend[i] = arm[0] - (sh[i] + arm[1]) * 0.5
		hand_prev[i] = hand_world[i] if _feet_ready else xf * hands[i]
		hand_world[i] = xf * hands[i]
		hand_target[i] = xf * hand
		hand_vel[i] = (hand_world[i] - hand_prev[i]) / dt
	_feet_ready = true

	# ---- hanging on the rim: a pendulum from the hands
	_w_hang = _approach(_w_hang, 1.0 if p.hang_t > 0.0 else 0.0, 22.0 if p.hang_t > 0.0 else 7.0, dt)
	if _w_hang > 0.005:
		var hp := _hang_pose(dt, xf, to_local)
		var hw := _w_hang
		pelvis = pelvis.lerp(hp["pelvis"], hw)
		chest = chest.lerp(hp["chest"], hw)
		neck = neck.lerp(hp["neck"], hw)
		head = head.lerp(hp["head"], hw)
		for i in 2:
			sh[i] = sh[i].lerp(hp["sh"][i], hw)
			hips[i] = hips[i].lerp(hp["hips"][i], hw)
			var arm := _ik(sh[i], hands[i].lerp(hp["hands"][i], hw), UPPER_ARM * arm_k, FOREARM * arm_k, Vector3(0.0, 0.0, -1.0))
			elbows[i] = arm[0]
			hands[i] = arm[1]
			hand_world[i] = xf * hands[i]
			var leg := _ik(hips[i], ankles[i].lerp(hp["feet"][i], hw), THIGH, SHIN, Vector3(0.0, 0.0, 1.0))
			knees[i] = leg[0]
			ankles[i] = leg[1]
			ankle_world[i] = xf * ankles[i]
	else:
		_hang_on = false

	# ---- knocked to the floor by a hit: sat down hard, leaning back on the
	# hands away from the push, then up again
	_w_fall = _approach(_w_fall, 1.0 if p.fall_t > 0.3 else 0.0, 10.0 if p.fall_t > 0.3 else 3.5, dt)
	if _w_fall > 0.005:
		var fd: Vector3 = to_local.basis * p.fall_dir
		fd.y = 0.0
		fd = fd.normalized() if fd.length() > 0.01 else Vector3(0.0, 0.0, -1.0)
		var fz := -fd                                   # the way he faces sitting there
		var fb := Basis(Vector3.UP.cross(fz).normalized(), Vector3.UP, fz)
		var fpel := fb * Vector3(0.0, 0.17, -0.05)
		var fchest := fpel + fb * Vector3(0.0, 0.42, -0.2)
		var fneck := fchest + fb * Vector3(0.0, 0.08, -0.02)
		var fhead := fneck + fb * Vector3(0.0, HEAD_R + 0.04, 0.03)
		var fw := _w_fall * _w_fall * (3.0 - 2.0 * _w_fall)
		pelvis = pelvis.lerp(fpel, fw)
		chest = chest.lerp(fchest, fw)
		neck = neck.lerp(fneck, fw)
		head = head.lerp(fhead, fw)
		for i in 2:
			var s := -1.0 if i == 0 else 1.0
			sh[i] = sh[i].lerp(fchest + fb * Vector3(s * 0.19, 0.0, 0.0), fw)
			hips[i] = hips[i].lerp(fpel + fb * Vector3(s * 0.11, 0.0, 0.0), fw)
			var fhand := fb * Vector3(s * 0.34, 0.04, -0.44)
			var arm := _ik(sh[i], hands[i].lerp(fhand, fw), UPPER_ARM * arm_k, FOREARM * arm_k, fb * Vector3(s * 0.4, 0.0, -1.0))
			elbows[i] = arm[0]
			hands[i] = arm[1]
			hand_world[i] = xf * hands[i]
			var ffoot := fb * Vector3(s * 0.17, 0.07, 0.6)
			var leg := _ik(hips[i], ankles[i].lerp(ffoot, fw), THIGH, SHIN, Vector3.UP.lerp(fz, 0.3))
			knees[i] = leg[0]
			ankles[i] = leg[1]
			ankle_world[i] = xf * ankles[i]
			if fw > 0.5:
				# getting up, the feet start from where they lie
				_foot_lock[i] = Vector3(ankle_world[i].x, 0.07, ankle_world[i].z)
				_foot_swing[i] = -1.0
	if with_ball and (_w_hang > 0.005 or _w_fall > 0.005):
		# the hands went with the body: the ball goes with them
		_ball_to_hand(primary, hands, p.ball_local, 1.0)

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
	var toe_l := Vector3(0.0, -0.05, 0.15)
	var toe_r := toe_l
	if _mo_feet and not mo.is_empty():
		toe_l = toe_l.lerp(mo["toe_l"] - mo["ankle_l"], mw)
		toe_r = toe_r.lerp(mo["toe_r"] - mo["ankle_r"], mw)
	_seg("foot_l", ankles[0], ankles[0] + toe_l, LIMB_R * 0.9)
	_seg("foot_r", ankles[1], ankles[1] + toe_r, LIMB_R * 0.9)
	var lw: Array[Vector3] = [xf * hips[0], xf * knees[0], xf * ankles[0], xf * (ankles[0] + toe_l),
		xf * hips[1], xf * knees[1], xf * ankles[1], xf * (ankles[1] + toe_r)]
	leg_prev = lw if leg_world.is_empty() else leg_world
	leg_world = lw
	frame_dt = dt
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


## Hanging from the rim after a dunk: the body is a damped pendulum below the
## hands, started by the speed the player arrived with; the legs swing a
## beat behind the hips.
func _hang_pose(dt: float, xf: Transform3D, to_local: Transform3D) -> Dictionary:
	const L := 1.25          # hands to the body's centre of mass
	var p = player
	if not _hang_on:
		_hang_on = true
		var fwd_v: float = (xf.basis.inverse() * p.vel).z
		_hang_th = -0.35                      # arrives with the body still behind the rim
		_hang_w = maxf(fwd_v, 2.2) / L
		_hang_leg = -0.6
	if p.hang_t > 0.0:
		_hang_w += (-(9.8 / L) * sin(_hang_th) - 2.2 * _hang_w) * dt
		_hang_th += _hang_w * dt
	_hang_leg = lerp_angle(_hang_leg, _hang_th * 1.3, 1.0 - exp(-5.0 * dt))
	var grip: Vector3 = to_local * p.hang_grip
	var hand_r: float = p.shot_hand
	var hands: Array[Vector3] = [grip + Vector3(-0.09 - (0.12 if hand_r > 0.0 else 0.0), 0.0, 0.0),
		grip + Vector3(0.09 + (0.12 if hand_r < 0.0 else 0.0), 0.0, 0.0)]
	var down := Vector3(0.0, -cos(_hang_th), sin(_hang_th))
	var top := (hands[0] + hands[1]) * 0.5
	var sh_c := top + down * 0.56
	var sh: Array[Vector3] = [sh_c + Vector3(-0.19, 0.0, 0.0), sh_c + Vector3(0.19, 0.0, 0.0)]
	var chest := sh_c + down * 0.03
	var neck := chest - down * 0.08 + Vector3(0.0, 0.0, 0.03)
	var head := neck - down * (HEAD_R + 0.02) + Vector3(0.0, 0.0, 0.05)
	var pelvis := chest + down * 0.52
	var hips: Array[Vector3] = [pelvis + Vector3(-0.11, 0.0, 0.0), pelvis + Vector3(0.11, 0.0, 0.0)]
	var leg_dir := Vector3(0.0, -cos(_hang_leg), sin(_hang_leg))
	var feet: Array[Vector3] = []
	for i in 2:
		var s := -1.0 if i == 0 else 1.0
		feet.append(hips[i] + leg_dir * 0.86 + Vector3(s * 0.04, 0.0, 0.06 * s))
	return {"pelvis": pelvis, "chest": chest, "neck": neck, "head": head, "sh": sh, "hips": hips,
		"hands": hands, "feet": feet}
const ARM_REACH := UPPER_ARM + FOREARM


## A defender in the air (block or contest) reaches for the ball with the
## nearer hand when it's in reach: aimed at where the ball is going.
func _ball_track(s: float, shoulder: Vector3, to_local: Transform3D) -> Dictionary:
	var p = player
	var g = p.game
	var none := {"w": 0.0, "pos": Vector3.ZERO}
	if p.state != S_CONTEST or p.jump_y < 0.05:
		_reach_side = 0.0
		_track_w = 0.0
		return none
	var b = g.ball
	if b.holder != null and b.holder.team == p.team:
		return none
	# a hand takes about a tenth of a second to get there: aim that far ahead
	var at: Vector3 = to_local * p.predict_ball(0.1)
	var d := at.distance_to(shoulder)
	var reach := ARM_REACH * arm_k
	if d > reach + 2.0:
		return none
	# the nearer hand goes, picked once per jump so it doesn't swap mid-air;
	# the other stays up
	if _reach_side == 0.0:
		_reach_side = 1.0 if at.x >= 0.0 else -1.0
	if not is_equal_approx(s, _reach_side):
		return none
	# out of reach the arm still points straight at it, at full stretch
	var tgt := at if d <= reach else shoulder + (at - shoulder) * (reach * 1.02 / d)
	# the hand goes over to the ball over a few frames, not in one
	_track_w = _approach(_track_w, 1.0, 16.0, frame_dt)
	return {"w": lerpf(0.65, 1.0, smoothstep(reach + 1.2, reach * 0.6, d)) * _track_w, "pos": tgt}
const LEG_JOINTS := ["knee_l", "ankle_l", "toe_l", "knee_r", "ankle_r", "toe_r"]
const JUMP_SHOTS := ["JUMPER", "RHYTHM SHOT", "STEPBACK", "FADEAWAY", "HOP SHOT", "SPIN JUMPER",
	"POST FADE", "POST HOP"]
## Shots played from the moves made from video, and how long before the
## take-off they start (the last plant and knee drive).
const VIDEO_SHOTS := {"LAYUP": "layup", "HOP LAYUP": "layup", "DUNK": "dunk"}
const VIDEO_LEAD := 0.3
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
	"HESITATION": {
		"pelvis": [[0.0, Vector3.ZERO], [0.25, Vector3(0.0, 0.04, -0.04)], [0.4, Vector3(0.0, 0.03, -0.03)],
			[0.55, Vector3(0.0, -0.08, 0.05)], [1.0, Vector3(0.0, -0.03, 0.02)]],
		"pitch": [[0.0, 0.0], [0.25, -0.08], [0.4, -0.05], [0.55, 0.34], [1.0, 0.14]],
		"roll": [[0.0, 0.0], [1.0, 0.0]]},
}


## The jump shot clip, timed to the game's shot: the dip runs over the
## gather, the flight follows the game's own jump (rising, top, falling) and
## the landing plays out after. The game's jump height lifts the body, so
## the clip's own lift is taken out.
func _jump_shot(dt: float, st: int, air: bool) -> Dictionary:
	var lib = MotionLib.get_lib() if use_mocap else null
	if lib == null or not lib.entries.has("jumper"):
		_js_w = 0.0
		return {}
	var p = player
	var want_name := ""
	if st == S_SHOOTING and p.shot_type in JUMP_SHOTS:
		want_name = "jumper"
	elif st == S_SHOOTING and VIDEO_SHOTS.has(p.shot_type) and lib.entries.has(VIDEO_SHOTS[p.shot_type]):
		want_name = VIDEO_SHOTS[p.shot_type]
	var shooting := want_name != ""
	var video := want_name != "" and want_name != "jumper"
	if shooting and not _js_on and not air:
		# the video moves start on the last plant, not at the start of the gather
		if not video or p.state_t >= p.jump_time() - VIDEO_LEAD or p.shot_jumped:
			_js_on = true
			_js_vy0 = 0.0
			_js_name = want_name
			_js_down = [0, 0]
	var e: Dictionary = lib.entries[_js_name]
	if _js_on:
		var take: float = e["takeoff"]
		var land: float = e["land"]
		if air:
			_js_vy0 = maxf(_js_vy0, p.vy)
			var v0 := maxf(_js_vy0, 0.5)
			var u: float = 0.5 * (1.0 - p.vy / v0) if p.vy > 0.0 else 0.5 + 0.5 * minf(1.0, -p.vy / v0)
			_js_f = lerpf(take, land, clampf(u, 0.0, 1.0))
		elif shooting and _js_vy0 == 0.0 and _js_name != "jumper":
			var lead := minf(VIDEO_LEAD, take / MotionLib.FPS)
			_js_f = take - clampf(p.jump_time() - p.state_t, 0.0, lead) * MotionLib.FPS
		elif shooting and _js_vy0 == 0.0:
			_js_f = take * clampf(p.state_t / maxf(p.jump_time(), 0.05), 0.0, 1.0)
		else:
			_js_f = minf(_js_f + dt * MotionLib.FPS, e["len"] - 1.0)   # landing
			if _js_f >= e["len"] - 1.0 or (st != S_SHOOTING and p.land_t <= 0.0 and _js_f > land + 6.0):
				_js_on = false
	_js_w = _approach(_js_w, 1.0 if _js_on else 0.0, 14.0 if _js_on else 6.0, dt)
	if _js_w < 0.005:
		video_ball = Vector3.INF
		return {}
	var a := int(_js_f)
	var b := mini(a + 1, e["len"] - 1)
	var k := _js_f - a
	var pose := {}
	for j in MotionLib.JOINTS:
		pose[j] = (e["poses"][a][j] as Vector3).lerp(e["poses"][b][j], k)
	var lift: float = lerpf(e["lift"][a], e["lift"][b], k)
	for j in MotionLib.JOINTS:
		pose[j].y -= lift
	var clip_ball := Vector3.INF
	if e["poses"][a].has("ball"):
		clip_ball = (e["poses"][a]["ball"] as Vector3).lerp(e["poses"][b]["ball"], k) - Vector3(0.0, lift, 0.0)
	if not is_equal_approx(p.shot_hand, e["hand"]):
		pose = MotionLib.mirror_pose(pose)
		clip_ball.x = -clip_ball.x
	video_ball = Vector3.INF
	if _js_name != "jumper" and _js_on and clip_ball.is_finite():
		# the real ball from the motion capture, where the player's hands had it
		video_ball = clip_ball
	elif _js_name != "jumper" and _js_on:
		# the ball sits just past the shooting hand, or between both hands
		var side := "r" if p.shot_hand > 0.0 else "l"
		var hs: Vector3 = pose["hand_" + side]
		var es: Vector3 = pose["elbow_" + side]
		var ho: Vector3 = pose["hand_" + ("l" if side == "r" else "r")]
		var palm := hs + (hs - es).normalized() * 0.1
		if ho.distance_to(hs) < 0.35:
			palm = (hs + ho) * 0.5 + ((hs - es).normalized() + (ho - pose["elbow_" + ("l" if side == "r" else "r")]).normalized()) * 0.05
		video_ball = palm
	return pose


## A dribble move, timed to the game's move: the crossover and between the
## legs run over the hand switch, the hesitation over its stop and burst.
func _dribble_move(dt: float, st: int, air: bool) -> void:
	var p = player
	var kind := ""
	var u := 0.0
	if st == S_NORMAL and not air and p.has_ball() and not p.posting and not p.protecting:
		if (p.crossing or p._cross_queued) and DRIBBLE_KEYS.has(p.cross_style):
			kind = p.cross_style
			if p.crossing:
				u = clampf((p.dribble_phase - p._cross_start) / maxf(1.0 - p._cross_start, 0.01), 0.0, 1.0)
		elif p.move_kind == "HESITATION":
			kind = "HESITATION"
			var t: float = p.move_t
			u = 0.4 * t / 0.35 if t < 0.35 else lerpf(0.4, 1.0, clampf((t - 0.35) / 0.5, 0.0, 1.0))
	if kind != "":
		if not _dm_on or _dm_kind != kind:
			_dm_on = true
			_dm_kind = kind
			_dm_s = p.dribble_side
			_dm_u = 0.0
			# at speed the running feet carry on; near standing the move steps
			# (walking, the trailing foot catches up with a recovery step)
			_dm_feet = Vector2(p.vel.x, p.vel.z).length() < 2.0 and DRIBBLE_KEYS[kind].has("step")
			_dm_to = [Vector3.INF, Vector3.INF]
			for i in 2:
				if _foot_swing[i] != -1.0:
					# a foot in the air plants where it is
					var w: Vector3 = p.global_transform.scaled_local(Vector3.ONE * p.size) * _foot_last_local[i]
					_foot_lock[i] = Vector3(w.x, 0.07, w.z)
					_foot_swing[i] = -1.0
		_dm_u = maxf(_dm_u, u)
	elif _dm_on:
		# a foot still taking its step finishes it before the gait takes over.
		# The move itself is over, so the step runs on by time: left to the
		# move's progress it never finished when the move was cut short (a
		# pass, a catch), and the foot stayed locked to a spot on the floor the
		# player had long run away from.
		var stepping := false
		if _dm_feet:
			_dm_u = minf(1.0, _dm_u + dt / 0.2)
			for i in 2:
				if _foot_swing[i] >= 0.0 and _foot_swing[i] < 0.99 and _dm_to[i] != Vector3.INF:
					stepping = true
		if not stepping:
			_dm_on = false
	_dm_w = _approach(_dm_w, 1.0 if _dm_on else 0.0, 9.0, dt)


static func _key_at(keys: Array, u: float):
	if u <= keys[0][0]:
		return keys[0][1]
	for k in range(keys.size() - 1):
		var a: Array = keys[k]
		var b: Array = keys[k + 1]
		if u <= b[0]:
			var t := (u - float(a[0])) / maxf(float(b[0]) - float(a[0]), 0.001)
			t = t * t * (3.0 - 2.0 * t)
			return lerp(a[1], b[1], t)
	return keys[-1][1]


## The move's pelvis shift and lean right now, sided to the start hand.
func _dm_layer() -> Dictionary:
	var d: Dictionary = DRIBBLE_KEYS.get(_dm_kind, DRIBBLE_KEYS["HESITATION"])
	var pv: Vector3 = _key_at(d["pelvis"], _dm_u)
	return {"pelvis": Vector3(pv.x * _dm_s, pv.y, pv.z), "pitch": float(_key_at(d["pitch"], _dm_u)),
		"roll": float(_key_at(d["roll"], _dm_u)) * _dm_s}


## A foot during a dribble move near standing: planted, or taking the move's
## one step (lifted in an arc) to its spot beside or ahead of the body.
func _dm_foot(i: int, s: float, xf: Transform3D, to_local: Transform3D) -> Vector3:
	var st: Dictionary = DRIBBLE_KEYS[_dm_kind]["step"]
	var mine: bool = is_equal_approx(s, float(st["foot"]) * _dm_s)
	if mine and _dm_u >= float(st["u0"]):
		var k := clampf((_dm_u - float(st["u0"])) / maxf(float(st["u1"]) - float(st["u0"]), 0.01), 0.0, 1.0)
		if _dm_to[i] == Vector3.INF:
			_dm_from[i] = _foot_lock[i]
		if _dm_to[i] == Vector3.INF or k < 1.0:
			# the body is carried across by the move (and may burst out of it):
			# while the foot is up it keeps aiming for the spot beside the body
			var to: Vector3 = st["to"]
			_dm_to[i] = xf * Vector3(to.x * _dm_s, 0.07, to.z) + Vector3(player.vel.x, 0.0, player.vel.z) * 0.2
		var e := k * k * (3.0 - 2.0 * k)
		var w: Vector3 = _dm_from[i].lerp(_dm_to[i], e)
		w.y = 0.07 + sin(k * PI) * 0.09
		if k >= 1.0:
			if _foot_swing[i] != -1.0:
				_on_plant(s)
				_foot_lock[i] = _dm_to[i]
				_foot_swing[i] = -1.0
			return to_local * _foot_lock[i]     # down: it stays where it landed
		_foot_swing[i] = k * 0.99
		return to_local * w
	# the other foot: if the move carried the body away from it, it follows
	# with a quick recovery step once the move's own step is down
	if not mine and _dm_u > float(st["u1"]):
		var home := xf * Vector3(s * 0.17, 0.07, 0.02)
		if _dm_to[i] == Vector3.INF and Vector2(_foot_lock[i].x - home.x, _foot_lock[i].z - home.z).length() > 0.28:
			_dm_from[i] = _foot_lock[i]
			_dm_to[i] = home + Vector3(player.vel.x, 0.0, player.vel.z) * 0.12
			_dm_rec_u[i] = 0.0
		if _dm_to[i] != Vector3.INF:
			_dm_rec_u[i] += frame_dt
			var k := clampf(_dm_rec_u[i] / 0.24, 0.0, 1.0)
			if k < 1.0:
				_dm_to[i] = home + Vector3(player.vel.x, 0.0, player.vel.z) * 0.12
			var e := k * k * (3.0 - 2.0 * k)
			var w: Vector3 = _dm_from[i].lerp(_dm_to[i], e)
			w.y = 0.07 + sin(k * PI) * 0.07
			if k >= 1.0:
				if _foot_swing[i] != -1.0:
					_on_plant(s)
					_foot_lock[i] = _dm_to[i]
					_foot_swing[i] = -1.0
			else:
				_foot_swing[i] = k * 0.99
				return to_local * w
	_foot_swing[i] = -1.0
	return to_local * _foot_lock[i]


## The clip pose for this frame, in the player's local space: the clips
## nearest the player's speed from the dribbling or free set, in step on one
## shared gait phase. Sets _mo_w, how much of the body should use it.
func _mocap(dt: float, v_local: Vector3, speed: float, with_ball: bool, st: int, defending: bool,
		air: bool, holder) -> Dictionary:
	_ds_w = 0.0
	var lib = MotionLib.get_lib() if use_mocap else null
	if lib == null or not lib.ok:
		_mo_w = 0.0
		return {}
	var p = player
	var want := 1.0
	var gather: bool = st == S_SHOOTING and not p.shot_jumped and not air \
		and p.shot_type in ["LAYUP", "HOP LAYUP", "DUNK", "FLOATER"]
	if air or not (st == S_NORMAL or st == S_PASSING or st == S_STEAL or gather):
		want = 0.0
	if p.posting or p.screen_set or p.protecting:
		want = 0.0
	# guarding the ball: a real defender's stance and slides
	var side_step: bool = speed > 0.3 and speed < 3.2 and absf(wrapf(atan2(v_local.x, v_local.z), -PI, PI)) > 0.9 \
		and absf(wrapf(atan2(v_local.x, v_local.z), -PI, PI)) < 2.3
	var def_mode: bool = defending and not lib.sets["def"].is_empty() \
		and (Vector2(p.pos.x - holder.pos.x, p.pos.z - holder.pos.z).length() < 4.5 or side_step)
	if not with_ball and not def_mode:
		want *= smoothstep(0.5, 1.3, speed)    # there's no standing clip without the ball
	# the clips run one way (forward, or sideways for slides): other
	# directions fall back to the built steps
	var cands := []
	var travel_dir := Vector3(0, 0, 1)
	if def_mode:
		for e in lib.sets["def"]:
			if e["stand"]:
				if not e["mirror"]:
					cands.append(e)
			elif (e["dir"].x > 0.0) == (v_local.x >= 0.0):
				cands.append(e)
				travel_dir = e["dir"]
	var ang := 0.0
	if speed > 0.3:
		ang = wrapf(atan2(v_local.x, v_local.z) - atan2(travel_dir.x, travel_dir.z), -PI, PI)
	# backpedalling (a defender dropping back): the walking and jogging
	# clips run backwards, legs toward the way he goes, instead of the
	# built steps. With some give, so it doesn't flicker on the edge.
	if not def_mode and speed > 0.6 and absf(ang) > (2.0 if _mo_reverse else 2.4):
		if not _mo_reverse:
			_mo_reverse = true
			_mo_angle = wrapf(_mo_angle - PI, -PI, PI)
	elif _mo_reverse:
		_mo_reverse = false
		_mo_angle = wrapf(_mo_angle + PI, -PI, PI)
	if _mo_reverse:
		ang = wrapf(ang - PI, -PI, PI)
	# kept in -PI..PI: lerp_angle drifts by whole turns otherwise, and a
	# player who had turned round a few times lost the clips for good
	_mo_angle = wrapf(lerp_angle(_mo_angle, ang, 1.0 - exp(-10.0 * dt)), -PI, PI)
	if speed > 0.6:
		want *= 1.0 - smoothstep(1.1, 1.7, absf(_mo_angle))
	_mo_w = _approach(_mo_w, want, 6.0, dt)

	# target weights: the two entries either side of the speed
	var hand: float = p.dribble_hand() if with_ball else 0.0
	if not def_mode:
		for e in lib.sets["ball" if with_ball else "free"]:
			if with_ball and not is_equal_approx(e["ball_hand"], hand):
				continue
			if not with_ball and e["mirror"]:
				continue
			cands.append(e)
	var target := {}
	if not cands.is_empty():
		var speeds := []
		for e in cands:
			speeds.append(0.0 if e["stand"] else e["speed"])
		if speed <= speeds[0]:
			target[cands[0]["name"]] = 1.0
		elif speed >= speeds[-1]:
			target[cands[-1]["name"]] = 1.0
		else:
			for k in range(cands.size() - 1):
				var a: float = speeds[k]
				var b: float = speeds[k + 1]
				if speed >= a and speed < b:
					var u := (speed - a) / maxf(b - a, 0.01)
					if cands[k]["stand"]:
						# a standing clip and a stepping one don't average: a
						# mix is neither, so hand over to the steps by a slow walk.
						# A defender shuffling under 0.6 m/s stays in his stance
						# (small steps come from the game), not a slide at half
						# speed with its long strides and bob
						u = clampf((speed - 0.6) / 0.6, 0.0, 1.0) if def_mode else clampf((speed - 0.3) / 0.45, 0.0, 1.0)
					target[cands[k]["name"]] = 1.0 - u
					target[cands[k + 1]["name"]] = u
	var wts := {}
	for n in _mo_wts:
		wts[n] = _approach(_mo_wts[n], target.get(n, 0.0), 8.0, dt)
	for n in target:
		if not wts.has(n):
			wts[n] = _approach(0.0, target[n], 8.0, dt)
	_mo_wts = {}
	var tot := 0.0
	for n in wts:
		if wts[n] > 0.004:
			_mo_wts[n] = wts[n]
			tot += wts[n]
	if tot < 0.001:
		return {}

	# advance the shared gait phase at the blended clips' cadence
	var gsum := 0.0
	var hz := 0.0
	for n in _mo_wts:
		var e: Dictionary = lib.entries[n]
		if e["cycles"] > 0:
			# faster than the clip is mostly a longer stride, a little quicker
			# cadence: a sprint at 6.3 m/s is about 3.6 steps a second
			var rate := clampf(pow(speed / maxf(e["speed"], 0.1), 0.4), 0.55, 1.6)
			hz += _mo_wts[n] * MotionLib.cycle_hz(e) * rate
			gsum += _mo_wts[n]
	_mo_gait_w = gsum / tot
	if _mo_feet and gsum > 0.0:
		gait_hz = hz / gsum
		_gphase = fmod(_gphase + dt * gait_hz, 64.0)
		_gait = _gphase * TAU
	_mo_stand_f += dt * MotionLib.FPS

	# blend
	var out := {}
	for j in MotionLib.JOINTS:
		out[j] = Vector3.ZERO
	_mo_contact = [0.0, 0.0]
	for n in _mo_wts:
		var e: Dictionary = lib.entries[n]
		var w: float = _mo_wts[n] / tot
		var f: float = MotionLib.frame_at_phase(e, -_gphase if _mo_reverse else _gphase) if e["cycles"] > 0 else _mo_stand_f
		var ps := MotionLib.pose_at(e, f)
		if e["cycles"] > 0:
			# longer or shorter strides for speeds between and beyond the clips
			var sf := clampf(pow(speed / maxf(e["speed"], 0.1), 0.6), 0.75, 1.45)
			var pz: float = ps["pelvis"].z
			for j in LEG_JOINTS:
				var k := sf if not j.begins_with("knee") else lerpf(1.0, sf, 0.5)
				var v: Vector3 = ps[j]
				v.z = pz + (v.z - pz) * k
				ps[j] = v
			for side in 2:
				_mo_contact[side] += w * (1.0 if MotionLib.contact_at(e, f, side) else 0.0)
		else:
			_mo_contact[0] += w
			_mo_contact[1] += w
		for j in MotionLib.JOINTS:
			out[j] += ps[j] * w
	# legs turn toward the way they run, the hips part of the way
	if absf(_mo_angle) > 0.01 and speed > 0.3:
		var piv: Vector3 = out["pelvis"]
		var rot := Basis(Vector3.UP, _mo_angle)
		var half_rot := Basis(Vector3.UP, _mo_angle * 0.5)
		for j in LEG_JOINTS:
			out[j] = piv + rot * (out[j] - piv)
		for j in ["hip_l", "hip_r"]:
			out[j] = piv + half_rot * (out[j] - piv)
	if with_ball and not def_mode:
		for n in _mo_wts:
			if lib.entries[n]["stand"]:
				_ds_w += _mo_wts[n] / tot
		_ds_w *= _mo_w
	return out


## Coming down from a jump the legs reach for the floor, so the feet are
## nearly there when he lands instead of dropping from the tuck in one frame.
func _reach_floor(f: Vector3, s: float) -> Vector3:
	var p = player
	if p.vy >= 0.0:
		return f
	var down := clampf(1.0 - p.jump_y / 0.4, 0.0, 1.0)
	down = down * down
	var floor_l := Vector3(s * 0.15, (0.07 - p.jump_y) / p.size, 0.04)
	return f.lerp(floor_l, down)


## Where a foot goes when the clips drive the feet: locked to the floor while
## the clip has it down, following the clip's swing (with the offset it left
## the floor at fading out) while it's up.
func _mocap_foot(i: int, s: float, mo: Dictionary, xf: Transform3D, to_local: Transform3D,
		hip: Vector3, max_r: float, dt: float, v_local: Vector3) -> Vector3:
	var clip_f: Vector3 = mo["ankle_l" if i == 0 else "ankle_r"]
	var clip_v := (clip_f - _mo_clip_prev[i]) / dt if _mo_clip_prev[i] != Vector3.INF else Vector3.ZERO
	_mo_clip_prev[i] = clip_f
	var down := _mo_contact[i] > 0.5
	if not down:
		_mo_wait[i] = false
	if _mo_down[i]:
		# never let a planted leg stretch past its reach: step early, and wait
		# for the clip's next step before planting again
		var hip_w := xf * hip
		if hip_w.distance_to(Vector3(_foot_lock[i].x, clip_f.y, _foot_lock[i].z)) > (THIGH + SHIN) * 0.86:
			down = false
			_mo_wait[i] = true
			mo_forced += 1
	elif _mo_wait[i]:
		down = false
	if down and not _mo_down[i]:
		# touchdown where the foot is now
		var k := clampf(_mo_lift_t[i] / 0.22, 0.0, 1.0)
		var now := clip_f + _mo_lift[i] * (1.0 - k * k * (3.0 - 2.0 * k))
		_foot_lock[i] = xf * now
		_foot_swing[i] = -1.0
		_mo_down[i] = true
		_on_plant(s)
	elif not down and _mo_down[i]:
		# from where the foot was drawn (over the lock, the heel up with the clip)
		_mo_lift[i] = (to_local * _foot_lock[i]) - clip_f
		_mo_lift[i].y = 0.0
		_mo_lift_t[i] = 0.0
		# it leaves the floor from rest: the offset starts off cancelling the
		# clip foot's speed (and the body's, which the lock moved against)
		_mo_lift_v[i] = -(clip_v + Vector3(v_local.x, 0.0, v_local.z))
		_mo_down[i] = false
	if _mo_down[i]:
		# the foot stays put over the floor; the heel still rises with the clip
		_foot_swing[i] = -1.0
		var lw := _foot_lock[i]
		var l := to_local * Vector3(lw.x, 0.0, lw.z)
		return Vector3(l.x, clip_f.y, l.z)
	_mo_lift_t[i] += dt
	var k2 := clampf(_mo_lift_t[i] / LIFT_T, 0.0, 1.0)
	_foot_swing[i] = k2 * 0.99
	# a cubic from the lift-off offset (with its speed) to none: the foot
	# picks up the swing over LIFT_T instead of jumping to it
	var k3 := k2 * k2 * k2
	var h00 := 2.0 * k3 - 3.0 * k2 * k2 + 1.0
	var h10 := k3 - 2.0 * k2 * k2 + k2
	return clip_f + _mo_lift[i] * h00 + _mo_lift_v[i] * (LIFT_T * h10)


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


## A foot on a video move: locked to the floor where it landed while the clip
## has it down (unless the body has moved too far off it), following the clip
## while it's up.
func _video_foot(i: int, s: float, cf: Vector3, xf: Transform3D, to_local: Transform3D,
		hip: Vector3, max_r: float, dt: float) -> Vector3:
	if cf.y < 0.13:
		if _js_down[i] == 0:
			if not (_foot_swing[i] == -1.0 and _feet_ready):
				# a foot in the air comes down where the clip has it
				_foot_lock[i] = xf * Vector3(cf.x, 0.07, cf.z)
				_on_plant(s)
			# already planted when the clip takes over: it stays put
			_js_down[i] = 1
		if _js_down[i] == 1:
			var lk: Vector3 = to_local * _foot_lock[i]
			if Vector2(lk.x - hip.x, lk.z - hip.z).length() < max_r * 0.97:
				_foot_swing[i] = -1.0
				_js_lift_t[i] = 9.0
				return Vector3(lk.x, cf.y, lk.z)
			# the body has run past it: it comes off the floor early, and
			# only plants again once the clip has lifted it
			_js_down[i] = 2
			_js_lift[i] = Vector3(lk.x - cf.x, 0.0, lk.z - cf.z)
			_js_lift_t[i] = 0.0
	elif _js_down[i] == 1:
		# off the lock: carry the offset from the clip and bleed it off, so
		# the foot leaves from where it stood instead of jumping to the clip
		var lk: Vector3 = to_local * _foot_lock[i]
		_js_lift[i] = Vector3(lk.x - cf.x, 0.0, lk.z - cf.z)
		_js_lift_t[i] = 0.0
		_js_down[i] = 0
	else:
		_js_down[i] = 0
	_js_lift_t[i] += dt
	var k := clampf(_js_lift_t[i] / 0.18, 0.0, 1.0)
	_foot_swing[i] = 0.5
	return cf + _js_lift[i] * (1.0 - k * k * (3.0 - 2.0 * k))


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

