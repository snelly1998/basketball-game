extends RefCounted
## The last stage before the meshes: records the finished pose in the world
## (a ragdoll starts from it), and while the player lies in the physics
## engine as a ragdoll, puts every joint where the ragdoll's bodies are. When
## it ends the body blends from the ragdoll back to the built pose.

const StickFigure = preload("res://scripts/stick_figure.gd")
const RigFrame = preload("res://scripts/rig/rig_frame.gd")

const BLEND_OUT := 0.45

var rig: StickFigure
var _last := {}           # the ragdoll's pose when it let go (world)
var _w := 0.0


func _init(owner_node: StickFigure) -> void:
	rig = owner_node


func release(blend: bool) -> void:
	var r = rig.player.ragdoll
	_last = r.pose() if blend and r != null else {}
	_w = 1.0 if blend else 0.0


func apply(fr: RigFrame, dt: float) -> void:
	rig.world_pose_prev = rig.world_pose
	rig.world_pose = _world(fr)
	var r = rig.player.ragdoll
	var pose := {}
	var w := 0.0
	if r != null:
		pose = r.pose()
		w = 1.0
	elif _w > 0.0 and not _last.is_empty():
		_w = maxf(0.0, _w - dt / BLEND_OUT)
		pose = _last
		w = _w * _w * (3.0 - 2.0 * _w)
	if w <= 0.0:
		return
	var tl := fr.to_local
	fr.pelvis = fr.pelvis.lerp(tl * pose["pelvis"], w)
	fr.chest = fr.chest.lerp(tl * pose["chest"], w)
	fr.neck = fr.neck.lerp(tl * pose["neck"], w)
	fr.head = fr.head.lerp(tl * pose["head"], w)
	for i in 2:
		fr.sh[i] = fr.sh[i].lerp(tl * pose["sh"][i], w)
		fr.elbows[i] = fr.elbows[i].lerp(tl * pose["elbows"][i], w)
		fr.hands[i] = fr.hands[i].lerp(tl * pose["hands"][i], w)
		fr.hips[i] = fr.hips[i].lerp(tl * pose["hips"][i], w)
		fr.knees[i] = fr.knees[i].lerp(tl * pose["knees"][i], w)
		fr.ankles[i] = fr.ankles[i].lerp(tl * pose["ankles"][i], w)
		rig.hand_world[i] = fr.xf * fr.hands[i]
		rig.ankle_world[i] = fr.xf * fr.ankles[i]
		if r != null:
			# getting up, the feet start from where they lie
			rig._foot_lock[i] = Vector3(rig.ankle_world[i].x, 0.07, rig.ankle_world[i].z)
			rig._foot_swing[i] = -1.0


func _world(fr: RigFrame) -> Dictionary:
	var x := fr.xf
	var d := {"pelvis": x * fr.pelvis, "chest": x * fr.chest, "neck": x * fr.neck, "head": x * fr.head}
	for k in ["sh", "elbows", "hands", "hips", "knees", "ankles"]:
		var a: Array = fr.get(k)
		d[k] = [x * a[0], x * a[1]]
	return d
