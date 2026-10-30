extends RefCounted
## The jump shot clip and the layup and dunk from video, timed to the game's
## shot, with the last steps' feet planted where they land.

const StickFigure = preload("res://scripts/stick_figure.gd")
const MotionLib = preload("res://scripts/mocap/motion_lib.gd")
const RigMath = preload("res://scripts/rig/rig_math.gd")

const JUMP_SHOTS := ["JUMPER", "RHYTHM SHOT", "STEPBACK", "FADEAWAY", "HOP SHOT", "SPIN JUMPER",
	"POST FADE", "POST HOP"]
## Shots played from the moves made from video, and how long before the
## take-off they start (the last plant and knee drive).
const VIDEO_SHOTS := {"LAYUP": "layup", "HOP LAYUP": "layup", "DUNK": "dunk"}
const VIDEO_LEAD := 0.3

var rig: StickFigure


func _init(owner_node: StickFigure) -> void:
	rig = owner_node


## The jump shot clip, timed to the game's shot: the dip runs over the
## gather, the flight follows the game's own jump (rising, top, falling) and
## the landing plays out after. The game's jump height lifts the body, so
## the clip's own lift is taken out.
func jump_shot(dt: float, st: int, air: bool) -> Dictionary:
	var lib = MotionLib.get_lib() if rig.use_mocap else null
	if lib == null or not lib.entries.has("jumper"):
		rig._js_w = 0.0
		return {}
	var p = rig.player
	var want_name := ""
	if st == StickFigure.S_SHOOTING and p.shot_type in JUMP_SHOTS:
		want_name = "jumper"
	elif st == StickFigure.S_SHOOTING and VIDEO_SHOTS.has(p.shot_type) and lib.entries.has(VIDEO_SHOTS[p.shot_type]):
		want_name = VIDEO_SHOTS[p.shot_type]
	var shooting := want_name != ""
	var video := want_name != "" and want_name != "jumper"
	if shooting and not rig._js_on and not air:
		# the video moves start on the last plant, not at the start of the gather
		if not video or p.state_t >= p.jump_time() - VIDEO_LEAD or p.shot_jumped:
			rig._js_on = true
			rig._js_vy0 = 0.0
			rig._js_name = want_name
			rig._js_lock = [Vector3.INF, Vector3.INF]
	var e: Dictionary = lib.entries[rig._js_name]
	if rig._js_on:
		var take: float = e["takeoff"]
		var land: float = e["land"]
		if air:
			rig._js_vy0 = maxf(rig._js_vy0, p.vy)
			var v0 := maxf(rig._js_vy0, 0.5)
			var u: float = 0.5 * (1.0 - p.vy / v0) if p.vy > 0.0 else 0.5 + 0.5 * minf(1.0, -p.vy / v0)
			rig._js_f = lerpf(take, land, clampf(u, 0.0, 1.0))
		elif shooting and rig._js_vy0 == 0.0 and rig._js_name != "jumper":
			var lead := minf(VIDEO_LEAD, take / MotionLib.FPS)
			rig._js_f = take - clampf(p.jump_time() - p.state_t, 0.0, lead) * MotionLib.FPS
		elif shooting and rig._js_vy0 == 0.0:
			rig._js_f = take * clampf(p.state_t / maxf(p.jump_time(), 0.05), 0.0, 1.0)
		else:
			rig._js_f = minf(rig._js_f + dt * MotionLib.FPS, e["len"] - 1.0)   # landing
			if rig._js_f >= e["len"] - 1.0 or (st != StickFigure.S_SHOOTING and p.land_t <= 0.0 and rig._js_f > land + 6.0):
				rig._js_on = false
	rig._js_w = RigMath.approach(rig._js_w, 1.0 if rig._js_on else 0.0, 14.0 if rig._js_on else 6.0, dt)
	if rig._js_w < 0.005:
		rig.video_ball = Vector3.INF
		return {}
	var a := int(rig._js_f)
	var b := mini(a + 1, e["len"] - 1)
	var k := rig._js_f - a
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
	if rig._js_name == "jumper" and not p.custom_jumper().is_empty():
		_custom_legs(pose, p.custom_jumper(), e, p.shot_hand)
	rig.video_ball = Vector3.INF
	if rig._js_name != "jumper" and rig._js_on and clip_ball.is_finite():
		# the real ball from the motion capture, where the player's hands had it
		rig.video_ball = clip_ball
	elif rig._js_name != "jumper" and rig._js_on:
		# the ball sits just past the shooting hand, or between both hands
		var side := "r" if p.shot_hand > 0.0 else "l"
		var hs: Vector3 = pose["hand_" + side]
		var es: Vector3 = pose["elbow_" + side]
		var ho: Vector3 = pose["hand_" + ("l" if side == "r" else "r")]
		var palm := hs + (hs - es).normalized() * 0.1
		if ho.distance_to(hs) < 0.35:
			palm = (hs + ho) * 0.5 + ((hs - es).normalized() + (ho - pose["elbow_" + ("l" if side == "r" else "r")]).normalized()) * 0.05
		rig.video_ball = palm
	return pose


## A created jumper on the clip: its base (feet wider or narrower), a deeper
## or shallower dip before the take-off, and the off leg's kick in the air.
func _custom_legs(pose: Dictionary, cj: Dictionary, e: Dictionary, hand: float) -> void:
	var half := clampf((float(cj["base_width"]) - 0.34) * 0.5, -0.12, 0.14)
	for j in ["ankle", "toe", "knee"]:
		var k := 0.5 if j == "knee" else 1.0
		pose[j + "_l"].x -= half * k
		pose[j + "_r"].x += half * k
	var take: float = e["takeoff"]
	var land: float = e["land"]
	var f := rig._js_f
	if f < take:
		var dy: float = float(cj["dip_dy"]) * sin(clampf(f / maxf(take, 1.0), 0.0, 1.0) * PI)
		for j in ["pelvis", "chest", "neck", "head", "shoulder_l", "elbow_l", "hand_l", "shoulder_r",
				"elbow_r", "hand_r", "hip_l", "hip_r"]:
			pose[j].y -= dy
	elif f < land and float(cj["kick"]) > 0.0:
		var w := sin(clampf((f - take) / maxf(land - take, 1.0), 0.0, 1.0) * PI)
		var side := "_l" if hand > 0.0 else "_r"
		var hip: Vector3 = pose["hip" + side]
		var rot := Basis(Vector3.RIGHT, -float(cj["kick"]) * w)
		for j in ["knee", "ankle", "toe"]:
			pose[j + side] = hip + rot * (pose[j + side] - hip)


## A foot on a video move: locked to the floor where it landed while the clip
## has it down (unless the body has moved too far off it), following the clip
## while it's up.
func video_foot(i: int, s: float, cf: Vector3, xf: Transform3D, to_local: Transform3D,
		hip: Vector3, max_r: float) -> Vector3:
	if cf.y < 0.13:
		if rig._js_lock[i] == Vector3.INF:
			rig._js_lock[i] = xf * Vector3(cf.x, 0.07, cf.z)
			rig.on_plant(s)
		var lk: Vector3 = to_local * rig._js_lock[i]
		if Vector2(lk.x - hip.x, lk.z - hip.z).length() < max_r * 0.97:
			rig._foot_swing[i] = -1.0
			return lk
	rig._js_lock[i] = Vector3.INF
	rig._foot_swing[i] = 0.5
	return cf
