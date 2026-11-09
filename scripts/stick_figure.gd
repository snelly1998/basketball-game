extends Node3D
## Stick figure body. Moving and dribbling, the body comes from real motion
## capture (scripts/mocap/motion_lib.gd), blended by speed and kept in step
## with the feet; shots, passes, contests, defence and contact are built on
## top with two-bone IK, blending between poses with smoothed weights so every
## transition (dribble, crossover, gather, contest) is fluid.
## Local space matches the player node: +Z forward, +X to the player's right.
##
## update_pose() builds the frame in stages (a RigFrame carries the pose from
## one to the next): blend weights, the torso, the clips under it, legs, arms,
## the rim hang and knockdown, then the meshes. The rig's state lives here; the
## big stages are components under scripts/rig/ (legs, arms, the mocap, jump
## shot and dribble move layers, hang and fall), and RigMath has the IK.

const MotionLib = preload("res://scripts/mocap/motion_lib.gd")
const RigFrame = preload("res://scripts/rig/rig_frame.gd")
const Legs = preload("res://scripts/rig/legs.gd")
const Arms = preload("res://scripts/rig/arms.gd")
const MocapLayer = preload("res://scripts/rig/mocap_layer.gd")
const ShotLayer = preload("res://scripts/rig/shot_layer.gd")
const MoveLayer = preload("res://scripts/rig/move_layer.gd")
const HangAndFall = preload("res://scripts/rig/hang_and_fall.gd")
const RigMath = preload("res://scripts/rig/rig_math.gd")
const RagdollLayer = preload("res://scripts/rig/ragdoll_layer.gd")
const SnapGuard = preload("res://scripts/util/snap_guard.gd")

const UPPER_ARM := 0.31
const FOREARM := 0.30
const THIGH := 0.47
const SHIN := 0.47
const LIMB_R := 0.042
const SPINE_R := 0.055
const HEAD_R := 0.125
const SOFT_REACH := 0.03     # the last of a limb's reach is eased into (RigMath.ik)
const TOUCH := 0.02          # limbs start giving way this far from a surface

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
var _hold: Array[bool] = [false, false]    # this hand is on the ball this frame
var _hb_off: Array[Vector3] = [Vector3.ZERO, Vector3.ZERO]   # how far the drawn ball has moved each hand
var _take_t := 0.0                         # seconds since the ball came into the hands
var arm_k := 1.0           # arm length against the standard body (Lumbering Larry's are long)
var gait_hz := 1.4          # running cycles (two steps) a second, for the dribble rhythm

## Motion capture layer
var use_mocap := true
static var use_mm := true   # motion matching (--mm=off for the old loop blends)
var _mo_mm := false         # this frame's clip pose came from motion matching
var _mm = null              # MotionMatcher.Player: where in the capture this body is
var _mm_ball := false       # a dribbler: hips and legs from the loops, upper body from motion matching
var _mm_up_w := 0.0         # how much of his upper body motion matching has
var _mm_sink := 0.0         # how far the matched pose is lowered (a defender's stance, a dribbler's crouch)
var _mo_prev := {}          # last frame's clip pose, to hand between sources without a jump
var _mo_off := {}           # joint -> [offset, offset velocity] left by a handover
var _mo_w := 0.0            # how much of the body comes from the clips
var _mo_wts := {}           # clip entry name -> blend weight
var _mo_gait_w := 0.0       # share of the blend that runs on a gait rhythm
var _mo_stand_f := 0.0      # frame in the standing clip
var _mo_angle := 0.0        # run direction against facing (radians)
var _mo_feet := false       # feet planted from the clips' foot contacts
var _mo_down: Array[bool] = [true, true]
var _mo_lift: Array[Vector3] = [Vector3.ZERO, Vector3.ZERO]   # foot offset from the clip at lift-off
var _mo_lift_t: Array[float] = [9.0, 9.0]
var _mo_contact: Array[float] = [1.0, 1.0]
var _mo_wait: Array[bool] = [false, false]
var _w_reach_lean := 0.0
var _w_fall := 0.0        # knocked down: sitting on the floor
var _catch_w := 0.0      # hands out for a pass or rebound
var _reach_side := 0.0     # the hand a block or contest jump reaches with
var _ds_w := 0.0     # how much of the on-the-spot dribble clip is playing: its feet are wide
var _js_w := 0.0            # jump shot clip weight
var _js_f := 0.0            # frame in the jump shot clip
var _js_vy0 := 0.0          # take-off speed of this jump
var _js_on := false
var _js_name := "jumper"    # which one-shot clip: the jumper, or the layup / dunk from video
var video_ball := Vector3.INF   # where the layup/dunk clip's hands hold the ball (rig units), or INF
var _js_lock: Array[Vector3] = [Vector3.INF, Vector3.INF]   # planted foot (world) on the last steps
var _dm_w := 0.0            # dribble move layer weight
var _dm_on := false
var _dm_kind := ""          # which dribble move
var _dm_u := 0.0            # progress through it, 0..1
var _dm_s := 1.0            # the hand the ball started in (+1 right)
var _dm_feet := false       # the move places the feet (only near standing)
var _dm_from: Array[Vector3] = [Vector3.ZERO, Vector3.ZERO]   # world: foot before its step
var _dm_to: Array[Vector3] = [Vector3.INF, Vector3.INF]       # world: where the step lands
var _dm_rec_u: Array[float] = [0.0, 0.0]   # seconds into the trailing foot's recovery step
var _sp_piv := -1           # spin: the foot it pivots on first (-1 before it picks)
var _sp_turn := 1.0
var _sp_a0: Array = [INF, INF]   # spin angle as each foot started its swing (-INF: done)
var _sp_pos0 := Vector3.ZERO
var _w_hang := 0.0
var _hang_th := 0.0         # body swing under the rim (radians, + toward the basket)
var _hang_w := 0.0
var _hang_leg := 0.0        # the legs trail the swing
var _hang_on := false
var mo_forced := 0          # early steps forced by a stretched leg (for the tests)

# the components
var legs: Legs
var arms: Arms
var mocap: MocapLayer
var shot_clip: ShotLayer
var move_clip: MoveLayer
var hang_fall: HangAndFall
var ragdoll_layer: RagdollLayer
var snap_guard := SnapGuard.new()
var _w_dribble_lean := 0.0
## The finished pose in the world, this frame and the one before (a ragdoll
## starts from them): the RigFrame point names, sides as [left, right].
var world_pose := {}
var world_pose_prev := {}
## The pose as drawn (after the snap guard and the clipping passes), in the world.
var final_pose := {}
var _ankle_drawn: Array[Vector3] = [Vector3.INF, Vector3.INF]
var _pole_e: Array[Vector3] = [Vector3.ZERO, Vector3.ZERO]     # eased elbow and knee bend directions
var _pole_k: Array[Vector3] = [Vector3.ZERO, Vector3.ZERO]
# how far each limb is held out of a body it would cut through (eased, rig space)
var _clr_hand: Array[Vector3] = [Vector3.ZERO, Vector3.ZERO]
var _clr_elbow: Array[Vector3] = [Vector3.ZERO, Vector3.ZERO]
var _clr_foot: Array[Vector3] = [Vector3.ZERO, Vector3.ZERO]
var _clr_knee: Array[Vector3] = [Vector3.ZERO, Vector3.ZERO]


func _init() -> void:
	legs = Legs.new(self)
	arms = Arms.new(self)
	mocap = MocapLayer.new(self)
	shot_clip = ShotLayer.new(self)
	move_clip = MoveLayer.new(self)
	hang_fall = HangAndFall.new(self)
	ragdoll_layer = RagdollLayer.new(self)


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


## A limb target that jumps (a source handing over, a lock moving) keeps
## its motion and bleeds the jump off over a few frames instead.
func absorb(c: int, target: Vector3, dt: float, thr: float) -> Vector3:
	if not _feet_ready or _abs_last[c] == Vector3.INF or dt <= 0.0:
		_abs_last[c] = target
		_abs_vel[c] = Vector3.ZERO
		_abs_off[c] = Vector3.ZERO
		return target
	var raw_last := _abs_last[c] - _abs_off[c]
	var jump := target - (raw_last + _abs_vel[c] * dt)
	if jump.length() > thr:
		_abs_off[c] -= jump - jump.limit_length(thr)
	else:
		_abs_vel[c] = _abs_vel[c].lerp((target - raw_last) / dt, 0.5)
	_abs_off[c] *= exp(-14.0 * dt)
	var out := target + _abs_off[c]
	_abs_last[c] = out
	return out


## Poses the whole body for this frame from what the player is doing.
func update_pose(dt: float) -> void:
	if dt <= 0.0:
		return
	var fr := RigFrame.new()
	_frame_start(fr)
	_blend_weights(fr, dt)
	_torso(fr)
	_clip_body(fr, dt)
	_keep_bodies_apart(fr)
	_reach_lean(fr, dt)
	legs.place(fr, dt)
	arms.place(fr, dt)
	_feet_ready = true
	hang_fall.hang(fr, dt)
	hang_fall.fall(fr, dt)
	ragdoll_layer.apply(fr, dt)
	_smooth_snaps(fr, dt)
	_limbs_clear(fr, dt)
	_ball_in_hands(fr, dt)
	final_pose = ragdoll_layer._world(fr)
	_feet_over_floor(fr)
	_place_meshes(fr, dt)


## Last word on the legs: an ankle the layers above left in the floor (the
## snap guard easing a step down, a fall's feet) is lifted onto it, the knee
## bending the way it was.
func _feet_over_floor(fr: RigFrame) -> void:
	var lo: float = LIMB_R * player.size
	for i in 2:
		var aw := fr.xf * fr.ankles[i]
		if aw.y >= lo:
			continue
		var t := fr.to_local * Vector3(aw.x, lo, aw.z)
		var leg := RigMath.ik(fr.hips[i], t, THIGH, SHIN, fr.knees[i] - (fr.hips[i] + fr.ankles[i]) * 0.5)
		fr.knees[i] = leg[0]
		fr.ankles[i] = leg[1]
		ankle_world[i] = fr.xf * fr.ankles[i]


## Limbs don't pass through bodies. A forearm that would cut through this
## player's own trunk, head or thighs, or through anyone standing against him,
## is moved out to the surface (the hand goes, the elbow follows); a leg that
## swings through the other leg, or through another player's, goes round it.
## A planted foot is never moved: the knee gives instead.
func _limbs_clear(fr: RigFrame, dt: float) -> void:
	var p = player
	if p.ragdoll != null:
		return
	var pad := 0.006
	# other bodies close enough to touch, in this rig's space
	var others := []      # [a, b, radius, is_leg]
	for o in p.game.players:
		if o == p or o.rig == null or o.rig.final_pose.is_empty():
			continue
		if Vector2(o.pos.x - p.pos.x, o.pos.z - p.pos.z).length() > 1.5:
			continue
		var k: float = o.size / p.size
		var w: Dictionary = o.rig.final_pose
		var tl := fr.to_local
		others.append([tl * w["pelvis"], tl * w["chest"], SPINE_R * k, false])
		others.append([tl * w["head"], tl * w["head"], HEAD_R * k, false])
		for i in 2:
			others.append([tl * w["sh"][i], tl * w["elbows"][i], LIMB_R * k, false])
			others.append([tl * w["elbows"][i], tl * w["hands"][i], LIMB_R * k, false])
			others.append([tl * w["hips"][i], tl * w["knees"][i], LIMB_R * 1.1 * k, true])
			others.append([tl * w["knees"][i], tl * w["ankles"][i], LIMB_R * k, true])
	var ease := 1.0 - exp(-28.0 * dt)
	# his own dribble on its bounce: a leg swinging at it goes round it
	var own_dribble := Vector3.INF
	var bl2 = p.game.ball
	if bl2.holder == p and bl2.dribble_free:
		own_dribble = fr.to_local * (bl2.position + bl2.vel * dt)
	# ---- arms
	var own := [[fr.pelvis, fr.chest, SPINE_R], [fr.head, fr.head, HEAD_R],
		[fr.hips[0], fr.knees[0], LIMB_R * 1.1], [fr.hips[1], fr.knees[1], LIMB_R * 1.1]]
	for i in 2:
		var ua := UPPER_ARM * arm_k
		var fa := FOREARM * arm_k
		# where the arm would be with the push it already has, then what more (or less) it needs
		var h0 := fr.hands[i] + _clr_hand[i]
		var e0 := fr.elbows[i] + _clr_elbow[i]
		var push := Vector3.ZERO
		var bend := Vector3.ZERO
		for c in own + others:
			var cp := Geometry3D.get_closest_points_between_segments(e0, h0, c[0], c[1])
			push += _push_out(cp[0] - cp[1], LIMB_R + float(c[2]) + pad, false)
		for c in others:
			var cp2 := Geometry3D.get_closest_points_between_segments(fr.sh[i], e0, c[0], c[1])
			var d2: Vector3 = cp2[0] - cp2[1]
			var l2 := d2.length()
			var amt2 := RigMath.soft_push(l2, LIMB_R + float(c[2]) + pad, TOUCH)
			if amt2 > 0.0 and l2 > 0.002:
				bend += d2 / l2 * amt2 * 1.5
		# held out as far as it takes, let back as soon as there's room
		_clr_hand[i] = (_clr_hand[i] * (1.0 - 0.12 * ease) + push * ease).limit_length(0.3)
		_clr_elbow[i] = (_clr_elbow[i] * (1.0 - 0.12 * ease) + (push + bend) * ease).limit_length(0.3)
		if _clr_hand[i].length() < 0.0005 and _clr_elbow[i].length() < 0.0005:
			continue
		var hand := fr.hands[i] + _clr_hand[i]
		var elbow := fr.elbows[i] + _clr_elbow[i]
		var arm := RigMath.ik(fr.sh[i], hand, ua, fa, elbow - (fr.sh[i] + hand) * 0.5, _arm_bend[i], SOFT_REACH)
		fr.elbows[i] = arm[0]
		fr.hands[i] = arm[1]
	# ---- legs
	for i in 2:
		var j := 1 - i
		var aw := fr.xf * fr.ankles[i]
		var planted: bool = _ankle_drawn[i] != Vector3.INF and aw.y < 0.14 * p.size \
			and Vector2(aw.x - _ankle_drawn[i].x, aw.z - _ankle_drawn[i].z).length() < 0.004
		_ankle_drawn[i] = aw
		var obst := [[fr.hips[j], fr.knees[j], LIMB_R * 1.1, true], [fr.knees[j], fr.ankles[j], LIMB_R, true]]
		for c in others:
			if c[3]:
				obst.append(c)
		if own_dribble != Vector3.INF:
			obst.append([own_dribble, own_dribble, 0.12 / p.size, true])
		var a0 := fr.ankles[i] + _clr_foot[i]
		var k0 := fr.knees[i] + _clr_knee[i]
		var foot := Vector3.ZERO
		var knee := Vector3.ZERO
		for c in obst:
			var cp := Geometry3D.get_closest_points_between_segments(k0, a0, c[0], c[1])
			foot += _push_out(cp[0] - cp[1], LIMB_R + float(c[2]) + pad, true)
			var cq := Geometry3D.get_closest_points_between_segments(fr.hips[i], k0, c[0], c[1])
			var e: Vector3 = cq[0] - cq[1]
			var amt_e := RigMath.soft_push(e.length(), LIMB_R * 1.1 + float(c[2]) + pad, TOUCH)
			e.y = 0.0
			if amt_e > 0.0 and e.length() > 0.002:
				knee += e.normalized() * amt_e
		# the shin moves out as one; a planted foot stays and the knee gives
		knee += foot
		_clr_knee[i] = (_clr_knee[i] * (1.0 - 0.12 * ease) + knee * ease).limit_length(0.25)
		if planted:
			_clr_foot[i] = Vector3.ZERO
		else:
			_clr_foot[i] = (_clr_foot[i] * (1.0 - 0.12 * ease) + foot * ease).limit_length(0.2)
		if _clr_foot[i].length() < 0.0005 and _clr_knee[i].length() < 0.0005:
			continue
		var ankle := fr.ankles[i] + _clr_foot[i]
		var kn := fr.knees[i] + _clr_knee[i] * 1.3
		var leg := RigMath.ik(fr.hips[i], ankle, THIGH, SHIN, kn - (fr.hips[i] + ankle) * 0.5, _leg_bend[i], SOFT_REACH)
		fr.knees[i] = leg[0]
		fr.ankles[i] = leg[1]


## The push that takes a limb `d` from a surface out to `need` from it.
func _push_out(d: Vector3, need: float, flat: bool) -> Vector3:
	var amt := RigMath.soft_push(d.length(), need, TOUCH)
	if amt <= 0.0:
		return Vector3.ZERO
	if flat:
		d.y = 0.0
	return d.normalized() * amt if d.length() > 0.002 else Vector3.ZERO


## The held ball is drawn in the hand that has it, not where the hand was
## meant to be: an arm that lags, can't reach or is eased over a snap takes the
## ball with it. The drawn ball is then kept out of the floor and out of his
## own body, and the hands are put back on it, so nothing floats or sinks in.
func _ball_in_hands(fr: RigFrame, dt: float) -> void:
	var p = player
	var b = p.game.ball
	if b.holder != p or b.dribble_free or p.ragdoll != null:
		_take_t = 0.0
		# the ball gone, the hands ease back from where it had them
		for i in 2:
			_hb_off[i] *= exp(-20.0 * dt)
			if _hb_off[i].length() > 0.0005 and p.ragdoll == null:
				var back := RigMath.ik(fr.sh[i], fr.hands[i] + _hb_off[i], UPPER_ARM * arm_k, FOREARM * arm_k, fr.elbows[i] - (fr.sh[i] + fr.hands[i]) * 0.5, _arm_bend[i], SOFT_REACH)
				fr.elbows[i] = back[0]
				fr.hands[i] = back[1]
		return
	_take_t += dt
	var bl: Vector3 = fr.to_local * b.position
	var k := -1
	for i in 2:
		if _hold[i] and (k == -1 or _contact_w[i] > _contact_w[k]):
			k = i
	var at := bl
	if k >= 0:
		at = fr.hands[k] + (bl - _contact_last[k])
	var dl: Vector3 = fr.to_local * b.draw_held(fr.xf * at, dt)
	dl = _ball_off_body(fr, dl)
	var dw := fr.xf * dl
	dw.y = maxf(dw.y, 0.12)
	b.place_drawn(dw)
	dl = fr.to_local * dw
	# the hands go onto the ball where it's drawn; taking it they close on it
	var kk := smoothstep(0.0, 0.07, _take_t)
	for i in 2:
		if _hold[i]:
			var w := kk * (1.0 if i == k else _contact_w[i])
			_hb_off[i] = (dl + (_contact_last[i] - bl) - fr.hands[i]) * w
		else:
			_hb_off[i] *= exp(-20.0 * dt)
		if _hb_off[i].length() < 0.0005:
			continue
		var tgt := fr.hands[i] + _hb_off[i]
		var arm := RigMath.ik(fr.sh[i], tgt, UPPER_ARM * arm_k, FOREARM * arm_k, fr.elbows[i] - (fr.sh[i] + fr.hands[i]) * 0.5, _arm_bend[i], SOFT_REACH)
		fr.elbows[i] = arm[0]
		fr.hands[i] = arm[1]


## Moves a ball position (rig units) out of this body's trunk, head and legs.
func _ball_off_body(fr: RigFrame, at: Vector3) -> Vector3:
	var br: float = 0.12 / player.size
	var toe := Vector3(0.0, -0.05, 0.15)
	var caps := [[fr.pelvis, fr.chest, SPINE_R], [fr.head, fr.head, HEAD_R], [fr.hips[0], fr.hips[1], LIMB_R], [fr.sh[0], fr.sh[1], LIMB_R]]
	for i in 2:
		caps.append([fr.hips[i], fr.knees[i], LIMB_R * 1.1])
		caps.append([fr.knees[i], fr.ankles[i], LIMB_R])
		caps.append([fr.ankles[i], fr.ankles[i] + toe, LIMB_R])
	var t := at
	for pass_i in 3:
		var moved := false
		for c in caps:
			var q := Geometry3D.get_closest_point_to_segment(t, c[0], c[1])
			var d := t - q
			var need: float = br + float(c[2]) + 0.004
			var l := d.length()
			if l >= need:
				continue
			# out the way it's already going, or away from the middle of the body
			var dir := d / l if l > 0.005 else Vector3(signf(at.x - fr.pelvis.x) if absf(at.x - fr.pelvis.x) > 0.01 else 1.0, 0.0, 0.3).normalized()
			t += dir * (need - l)
			moved = true
		if not moved:
			break
	return t


## Every joint through the snap guard, in the world (so the body's own
## running and jumping is not taken for a snap): a pose that jumps between
## two frames (a foot lock letting go, a clip cutting in) eases over instead.
func _smooth_snaps(fr: RigFrame, dt: float) -> void:
	var x := fr.xf
	var tl := fr.to_local
	fr.pelvis = tl * snap_guard.filter("pelvis", x * fr.pelvis, dt)
	fr.chest = tl * snap_guard.filter("chest", x * fr.chest, dt)
	fr.neck = tl * snap_guard.filter("neck", x * fr.neck, dt)
	fr.head = tl * snap_guard.filter("head", x * fr.head, dt)
	# a limb's two ends are eased like the rest; its middle joint is then put
	# back between them at the bones' own lengths, bending the way it was
	# (that direction turning at a limited rate), so easing a snap never
	# stretches an arm or a leg
	var raw_e: Array[Vector3] = [fr.elbows[0] - (fr.sh[0] + fr.hands[0]) * 0.5, fr.elbows[1] - (fr.sh[1] + fr.hands[1]) * 0.5]
	var raw_k: Array[Vector3] = [fr.knees[0] - (fr.hips[0] + fr.ankles[0]) * 0.5, fr.knees[1] - (fr.hips[1] + fr.ankles[1]) * 0.5]
	for k in ["sh", "hands", "hips", "ankles"]:
		var a: Array = fr.get(k)
		for i in 2:
			a[i] = tl * snap_guard.filter(k + str(i), x * a[i], dt)
	if player.ragdoll != null or ragdoll_layer._w > 0.0:
		# lying in the physics engine the joints are the ragdoll's own
		for k in ["elbows", "knees"]:
			var a2: Array = fr.get(k)
			for i in 2:
				a2[i] = tl * snap_guard.filter(k + str(i), x * a2[i], dt)
		_pole_e = [Vector3.ZERO, Vector3.ZERO]
		_pole_k = [Vector3.ZERO, Vector3.ZERO]
		return
	for i in 2:
		_pole_e[i] = _ease_pole(_pole_e[i], raw_e[i], dt)
		var arm := RigMath.ik(fr.sh[i], fr.hands[i], UPPER_ARM * arm_k, FOREARM * arm_k, _pole_e[i], _arm_bend[i], SOFT_REACH)
		fr.elbows[i] = arm[0]
		fr.hands[i] = arm[1]
		_pole_k[i] = _ease_pole(_pole_k[i], raw_k[i], dt)
		var leg := RigMath.ik(fr.hips[i], fr.ankles[i], THIGH, SHIN, _pole_k[i], _leg_bend[i], SOFT_REACH)
		fr.knees[i] = leg[0]
		fr.ankles[i] = leg[1]


## The way a limb bends, eased: it turns toward this frame's bend at a
## limited rate, and holds while the limb is too straight to say.
func _ease_pole(prev: Vector3, raw: Vector3, dt: float) -> Vector3:
	if raw.length() < 0.03:
		return prev if prev != Vector3.ZERO else raw.normalized()
	if prev == Vector3.ZERO:
		return raw.normalized()
	return RigMath.turn_toward(prev, raw.normalized(), 1.0 - exp(-40.0 * dt), 14.0 * dt)


func ragdoll_release(blend: bool) -> void:
	ragdoll_layer.release(blend)


## What the player is doing this frame.
func _frame_start(fr: RigFrame) -> void:
	var p = player
	var g = p.game
	# the rig works in a standard-size body; the node is scaled to the player's size
	fr.inv = p.global_transform.basis.scaled(Vector3.ONE * p.size).inverse()
	fr.v_local = fr.inv * p.vel
	fr.speed = Vector2(fr.v_local.x, fr.v_local.z).length()
	fr.air = p.jump_y > 0.02
	fr.with_ball = p.has_ball()
	fr.st = p.state
	fr.holder = g.ball.holder
	fr.defending = fr.holder != null and fr.holder.team != p.team


## Blend weights for this frame's poses, eased toward their targets.
func _blend_weights(fr: RigFrame, dt: float) -> void:
	var p = player
	var t_gait := clampf(fr.speed / 2.2, 0.0, 1.0)
	var t_crouch := 0.22        # players in a game are rarely bolt upright
	var t_def := 0.0
	if fr.defending:
		t_def = 1.0
		t_crouch = 0.8 if Vector2(p.pos.x - fr.holder.pos.x, p.pos.z - fr.holder.pos.z).length() < 4.0 else 0.45
		if p.intense:
			t_crouch = 1.0
	elif fr.with_ball and fr.st == S_NORMAL:
		t_crouch = 0.5          # low with the ball: knees bent, hips back
		if p.posting or p.protecting:
			t_crouch = 0.7
		# a low dribble takes him down to it, so the hand can meet the bounce
		t_crouch = maxf(t_crouch, clampf(remap(p.dribble_top, p.DRIBBLE_TOP, 0.68, 0.5, 0.95), 0.5, 0.95))
	if fr.st == S_SHOOTING:
		t_def = 0.0
		t_crouch = 0.55 if (p.state_t < JUMP_DIP and not fr.air) else 0.0
	if p.land_t > 0.0 and not fr.air:
		t_crouch = maxf(t_crouch, 0.7)       # absorb the landing
	if p.plant_t > 0.0:
		t_crouch = maxf(t_crouch, 0.5)
	if fr.air:
		t_gait = 0.0
		t_crouch = 0.0
	var t_up := 1.0 if fr.st == S_CONTEST else 0.0
	if p.hands_up and fr.st == S_NORMAL:
		t_up = 0.85
	if fr.defending and fr.holder.state == S_SHOOTING and not fr.holder.shot_released \
			and Vector2(p.pos.x - fr.holder.pos.x, p.pos.z - fr.holder.pos.z).length() < 2.5:
		t_up = maxf(t_up, 0.75)
	var t_reach := 1.0 if (fr.st == S_STEAL and p.state_t < 0.3) else 0.0
	var t_pass := 1.0 if (fr.st == S_PASSING and p.state_t < 0.2) else 0.0
	var t_follow := 1.0 if (fr.st == S_SHOOTING and p.shot_released) else 0.0
	var t_shoot := 1.0 if (fr.st == S_SHOOTING and not p.shot_released) else 0.0

	_w_gait = RigMath.approach(_w_gait, t_gait, 6.0, dt)
	_w_crouch = RigMath.approach(_w_crouch, t_crouch, 6.0, dt)
	_w_def = RigMath.approach(_w_def, t_def, 6.0, dt)
	_w_up = RigMath.approach(_w_up, t_up, 9.0, dt)
	_w_reach = RigMath.approach(_w_reach, t_reach, 13.0, dt)
	_w_pass = RigMath.approach(_w_pass, t_pass, 12.0, dt)
	_w_follow = RigMath.approach(_w_follow, t_follow, 10.0, dt)
	_w_shoot = RigMath.approach(_w_shoot, t_shoot, 10.0, dt)
	_w_air = RigMath.approach(_w_air, 1.0 if fr.air else 0.0, 9.0, dt)
	var fading: bool = fr.st == S_SHOOTING and (p.shot_type == "FADEAWAY" or p.shot_type == "POST FADE") and fr.air
	_w_fade = RigMath.approach(_w_fade, 1.0 if fading else 0.0, 10.0, dt)
	_w_screen = RigMath.approach(_w_screen, 1.0 if p.screen_set else 0.0, 10.0, dt)
	_w_intense = RigMath.approach(_w_intense, 1.0 if p.intense and not p.hands_up else 0.0, 8.0, dt)
	_w_post = RigMath.approach(_w_post, 1.0 if p.posting and fr.st == S_NORMAL else 0.0, 8.0, dt)
	_w_protect = RigMath.approach(_w_protect, 1.0 if p.protecting and fr.st == S_NORMAL else 0.0, 8.0, dt)
	# body contact: the torso gives in the direction of the hit
	var bump_target := Vector3.ZERO
	if p.bump_t > 0.0:
		bump_target = fr.inv * p.bump_dir * (p.bump_t / 0.3) * (0.7 + p.bump_k)
	_bump = _bump.lerp(bump_target, 1.0 - exp(-14.0 * dt))
	_w_plant = RigMath.approach(_w_plant, 1.0 if p.plant_t > 0.0 else 0.0, 16.0, dt)
	fr.one_hand = fr.st == S_SHOOTING and p.is_one_hand_shot()
	fr.knee_drive = fr.st == S_SHOOTING and p.shot_type in ["LAYUP", "HOP LAYUP", "DUNK", "FLOATER",
		"POST LAYUP", "DROP STEP", "STEP THROUGH", "POST DUNK", "ALLEY-OOP"]
	fr.shot_hand = p.shot_hand

	# ---- gait
	var gdir := Vector3(fr.v_local.x, 0.0, fr.v_local.z)
	if gdir.length() > 0.2:
		_gdir = _gdir.lerp(gdir.normalized(), 1.0 - exp(-10.0 * dt)).normalized()


## The built torso: pelvis, chest, head, shoulders and hips, with the gait's bob,
## sway and twist and the lean into the run.
func _torso(fr: RigFrame) -> void:
	var bob := absf(sin(_gait)) * 0.045 * _w_gait
	# weight shifts over the planted foot each step
	var sway := -cos(_gait) * 0.028 * _w_gait * (1.0 - _w_def)
	fr.pelvis = Vector3(sway, 0.98 - _w_crouch * 0.24 - bob, -_w_crouch * 0.1)
	var lean_f := clampf(fr.v_local.z * 0.045, -0.15, 0.32) * (1.0 - _w_shoot) + _w_crouch * 0.34 - _w_fade * 0.32
	var lean_s := clampf(fr.v_local.x * 0.025, -0.12, 0.12)
	lean_f += _bump.z * 0.25 + _w_post * 0.1 - _w_plant * 0.3   # sit back into a plant
	lean_s += _bump.x * 0.25
	fr.chest = fr.pelvis + Vector3(sin(lean_s), 1.0, sin(lean_f)).normalized() * 0.52
	fr.neck = fr.chest + Vector3(0.0, 0.08, 0.015)
	fr.head = fr.neck + Vector3(0.0, HEAD_R + 0.02, 0.01)
	# shoulders turn against the hips as the arms swing
	var twist := cos(_gait) * _w_gait * (1.0 - _w_def) * (1.0 - _w_shoot)
	fr.sh = [fr.chest + Vector3(-0.19, -0.03, -0.05 * twist), fr.chest + Vector3(0.19, -0.03, 0.05 * twist)]
	fr.hips = [fr.pelvis + Vector3(-0.11, 0.0, 0.03 * twist), fr.pelvis + Vector3(0.11, 0.0, -0.03 * twist)]


## The clips under the built torso: motion capture while moving, the jump shot
## or video move while shooting, then a dribble move's weight shift on top.
func _clip_body(fr: RigFrame, dt: float) -> void:
	fr.mo = mocap.mocap(dt, fr.v_local, fr.speed, fr.with_ball, fr.st, fr.defending, fr.air, fr.holder)
	fr.mw = _mo_w if not fr.mo.is_empty() else 0.0
	fr.js = shot_clip.jump_shot(dt, fr.st, fr.air)
	if not fr.js.is_empty() and _js_w > fr.mw:
		# a jumper: the real shooter's dip, lift and landing for body and legs
		fr.mo = fr.js
		fr.mw = _js_w
	move_clip.dribble_move(dt, fr.st, fr.air)
	if fr.mw > 0.001:
		var react := Vector3(_bump.x, 0.0, _bump.z) * 0.13
		fr.pelvis = fr.pelvis.lerp(fr.mo["pelvis"] + Vector3(0.0, -_w_plant * 0.07, 0.0), fr.mw)
		fr.chest = fr.chest.lerp(fr.mo["chest"] + react, fr.mw)
		fr.neck = fr.neck.lerp(fr.mo["neck"] + react, fr.mw)
		var up_dir: Vector3 = (fr.mo["head"] - fr.mo["neck"]).normalized()
		fr.head = fr.head.lerp(fr.mo["head"] + up_dir * 0.07 + react, fr.mw)
		fr.sh[0] = fr.sh[0].lerp(fr.mo["shoulder_l"] + react, fr.mw)
		fr.sh[1] = fr.sh[1].lerp(fr.mo["shoulder_r"] + react, fr.mw)
		fr.hips[0] = fr.hips[0].lerp(fr.mo["hip_l"], fr.mw)
		fr.hips[1] = fr.hips[1].lerp(fr.mo["hip_r"], fr.mw)
		if _w_fade > 0.01:
			var back := Vector3(0.0, 0.0, -0.16 * _w_fade * fr.mw)
			fr.chest += back
			fr.neck += back
			fr.head += back
			fr.sh[0] += back
			fr.sh[1] += back
	# ---- dribble move: weight shift, sink and lean layered on the clips
	if _dm_w > 0.001:
		var lay := move_clip.dm_layer()
		var off: Vector3 = lay["pelvis"] * _dm_w
		var rot := Basis(Vector3.RIGHT, lay["pitch"] * _dm_w) * Basis(Vector3.FORWARD, lay["roll"] * _dm_w)
		var piv := fr.pelvis
		fr.pelvis += off
		fr.chest = fr.pelvis + rot * (fr.chest - piv)
		fr.neck = fr.pelvis + rot * (fr.neck - piv)
		fr.head = fr.pelvis + rot * (fr.head - piv)
		for i in 2:
			fr.sh[i] = fr.pelvis + rot * (fr.sh[i] - piv)
			fr.hips[i] += off



## Two bodies up against each other: neither leans into the other's half of
## the gap, so chests and heads stay apart (separation only keeps the hips
## 0.6 m off).
func _keep_bodies_apart(fr: RigFrame) -> void:
	var p = player
	var g = p.game
	fr.inv0 = p.global_transform.scaled_local(Vector3.ONE * p.size).affine_inverse()
	for o in g.players:
		if o == p or o.team == p.team:
			continue
		var gap: float = Vector2(o.pos.x - p.pos.x, o.pos.z - p.pos.z).length()
		if gap > 1.4:
			continue
		var ol: Vector3 = fr.inv0 * Vector3(o.pos.x, p.global_position.y, o.pos.z)
		var dir := Vector3(ol.x, 0.0, ol.z).normalized()
		var lim: float = (gap * 0.5 - 0.15) / p.size
		var over := 0.0
		for q in [fr.chest, fr.neck, fr.head, fr.sh[0], fr.sh[1]]:
			over = maxf(over, (q - fr.pelvis).dot(dir) - lim)
		if over > 0.0:
			var back := -dir * over
			fr.chest += back
			fr.neck += back
			fr.head += back
			fr.sh[0] += back
			fr.sh[1] += back


## In the air for a block or contest: the body leans out over the ball's side
## and toward it, the way a reaching jumper's trunk follows the arm.
func _reach_lean(fr: RigFrame, dt: float) -> void:
	var p = player
	var g = p.game
	_w_reach_lean = RigMath.approach(_w_reach_lean, 1.0 if fr.st == S_CONTEST and fr.air else 0.0, 7.0, dt)
	_w_dribble_lean = RigMath.approach(_w_dribble_lean, p.dribble_reach if p.dribble_free else 0.0, 14.0, dt)
	if _w_dribble_lean > 0.01:
		# a bounce coming up out of reach: he leans and drops the shoulder to it
		var k := 1 if p.dribble_hand() > 0.0 else 0
		var bl2: Vector3 = fr.inv0 * g.ball.position
		var off2 := Vector3(bl2.x - fr.sh[k].x, 0.0, bl2.z - fr.sh[k].z)
		var past := off2.length() - 0.3
		if past > 0.0:
			var ang2 := clampf(past * 0.9, 0.0, 0.45) * _w_dribble_lean
			var rot2 := Basis(Vector3.UP.cross(off2.normalized()), ang2)
			fr.chest = fr.pelvis + rot2 * (fr.chest - fr.pelvis)
			fr.neck = fr.pelvis + rot2 * (fr.neck - fr.pelvis)
			fr.head = fr.pelvis + rot2 * (fr.head - fr.pelvis)
			fr.sh[0] = fr.pelvis + rot2 * (fr.sh[0] - fr.pelvis)
			fr.sh[1] = fr.pelvis + rot2 * (fr.sh[1] - fr.pelvis)
	if _w_reach_lean > 0.01 and g.ball.holder != p:
		var bl: Vector3 = fr.inv0 * p.predict_ball(0.1)
		var off := Vector3(bl.x - fr.chest.x, 0.0, bl.z - fr.chest.z)
		if off.length() > 0.05:
			var ang := clampf(off.length() * 0.45, 0.0, 0.38) * _w_reach_lean
			var rot := Basis(Vector3.UP.cross(off.normalized()), ang)
			fr.chest = fr.pelvis + rot * (fr.chest - fr.pelvis)
			fr.neck = fr.pelvis + rot * (fr.neck - fr.pelvis)
			fr.head = fr.pelvis + rot * (fr.head - fr.pelvis)
			fr.sh[0] = fr.pelvis + rot * (fr.sh[0] - fr.pelvis)
			fr.sh[1] = fr.pelvis + rot * (fr.sh[1] - fr.pelvis)


## The segment and joint meshes on the finished pose, and the legs in world
## space for the ball to bounce off.
func _place_meshes(fr: RigFrame, dt: float) -> void:
	_seg("spine", fr.pelvis, fr.chest, SPINE_R)
	_seg("neck", fr.chest, fr.neck + Vector3(0, 0.03, 0), LIMB_R)
	_seg("shoulders", fr.sh[0], fr.sh[1], LIMB_R)
	_seg("hips", fr.hips[0], fr.hips[1], LIMB_R)
	_seg("uarm_l", fr.sh[0], fr.elbows[0], LIMB_R)
	_seg("farm_l", fr.elbows[0], fr.hands[0], LIMB_R * 0.9)
	_seg("uarm_r", fr.sh[1], fr.elbows[1], LIMB_R)
	_seg("farm_r", fr.elbows[1], fr.hands[1], LIMB_R * 0.9)
	_seg("thigh_l", fr.hips[0], fr.knees[0], LIMB_R * 1.1)
	_seg("shin_l", fr.knees[0], fr.ankles[0], LIMB_R)
	_seg("thigh_r", fr.hips[1], fr.knees[1], LIMB_R * 1.1)
	_seg("shin_r", fr.knees[1], fr.ankles[1], LIMB_R)
	var toe_l := Vector3(0.0, -0.05, 0.15)
	var toe_r := toe_l
	if _mo_feet and not fr.mo.is_empty():
		toe_l = toe_l.lerp(fr.mo["toe_l"] - fr.mo["ankle_l"], fr.mw)
		toe_r = toe_r.lerp(fr.mo["toe_r"] - fr.mo["ankle_r"], fr.mw)
	toe_l = _toe_over_floor(fr, fr.ankles[0], toe_l)
	toe_r = _toe_over_floor(fr, fr.ankles[1], toe_r)
	_seg("foot_l", fr.ankles[0], fr.ankles[0] + toe_l, LIMB_R * 0.9)
	_seg("foot_r", fr.ankles[1], fr.ankles[1] + toe_r, LIMB_R * 0.9)
	var lw: Array[Vector3] = [fr.xf * fr.hips[0], fr.xf * fr.knees[0], fr.xf * fr.ankles[0], fr.xf * (fr.ankles[0] + toe_l),
		fr.xf * fr.hips[1], fr.xf * fr.knees[1], fr.xf * fr.ankles[1], fr.xf * (fr.ankles[1] + toe_r)]
	leg_prev = lw if leg_world.is_empty() else leg_world
	leg_world = lw
	frame_dt = dt
	_knob("shoulder_l", fr.sh[0], LIMB_R)
	_knob("shoulder_r", fr.sh[1], LIMB_R)
	_knob("elbow_l", fr.elbows[0], LIMB_R)
	_knob("elbow_r", fr.elbows[1], LIMB_R)
	_knob("hand_l", fr.hands[0], LIMB_R * 1.35)
	_knob("hand_r", fr.hands[1], LIMB_R * 1.35)
	_knob("hip_l", fr.hips[0], LIMB_R * 1.1)
	_knob("hip_r", fr.hips[1], LIMB_R * 1.1)
	_knob("knee_l", fr.knees[0], LIMB_R * 1.05)
	_knob("knee_r", fr.knees[1], LIMB_R * 1.05)
	_knob("ankle_l", fr.ankles[0], LIMB_R)
	_knob("ankle_r", fr.ankles[1], LIMB_R)
	_knob("pelvis", fr.pelvis, SPINE_R)
	_knob("chest", fr.chest, SPINE_R)
	_head.transform = Transform3D(Basis.from_scale(Vector3.ONE * HEAD_R), fr.head)


## The foot from the ankle, tipped up about the ankle as far as it takes to
## keep the toe on top of the floor (a clip's toes, or a heel lifted
## low over it, would go through).
func _toe_over_floor(fr: RigFrame, ankle: Vector3, toe: Vector3) -> Vector3:
	var r: float = LIMB_R * 0.9 * player.size
	var aw := fr.xf * ankle
	var tw := fr.xf * (ankle + toe)
	if tw.y >= r:
		return toe
	var d := tw - aw
	var l := d.length()
	var flat := Vector3(d.x, 0.0, d.z)
	if l < 0.001 or flat.length() < 0.001:
		return toe
	var dy := clampf(r - aw.y, -l, l)
	tw = aw + flat.normalized() * sqrt(l * l - dy * dy) + Vector3(0.0, dy, 0.0)
	return fr.to_local * tw - ankle


const JUMP_DIP := 0.18


func on_plant(side: float) -> void:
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

