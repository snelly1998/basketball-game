extends Node3D
## A stick figure posed straight from a motion-capture clip, with a ball that
## follows the real hand: it leaves the palm at the bottom of each push, hits
## the floor and comes back up to wherever the next push starts. On a shot
## clip the ball stays between the hands until the top of the release.

const Clip = preload("res://scripts/mocap/clip.gd")
const LIMB_R := 0.042
const SPINE_R := 0.055
const HEAD_R := 0.125
const BALL_R := 0.12

var clip
var color := Color.WHITE
var t := 0.0
var rate := 1.0
var loop := true
var with_ball := true
var shot_target := Vector3.INF   # set for a shot clip: the ball flies here after release
var start_at := 0.0              # clip time to start from
var end_at := -1.0               # clip time to loop at (-1: the end)

var _segs := {}
var _knobs := {}
var _head: MeshInstance3D
var _ball: MeshInstance3D
var _pushes: Array = []          # [time, hand key] for every dribble push
var _release_t := -1.0
var _flight := Vector3.ZERO
var _flight_from := Vector3.ZERO

const SEGS := [["pelvis", "chest", SPINE_R], ["chest", "neck", LIMB_R], ["shoulder_l", "shoulder_r", LIMB_R],
	["hip_l", "hip_r", LIMB_R], ["shoulder_l", "elbow_l", LIMB_R], ["elbow_l", "hand_l", LIMB_R * 0.9],
	["shoulder_r", "elbow_r", LIMB_R], ["elbow_r", "hand_r", LIMB_R * 0.9], ["hip_l", "knee_l", LIMB_R * 1.1],
	["knee_l", "ankle_l", LIMB_R], ["hip_r", "knee_r", LIMB_R * 1.1], ["knee_r", "ankle_r", LIMB_R],
	["ankle_l", "toe_l", LIMB_R * 0.9], ["ankle_r", "toe_r", LIMB_R * 0.9]]
const KNOBS := ["shoulder_l", "shoulder_r", "elbow_l", "elbow_r", "hand_l", "hand_r", "hip_l", "hip_r",
	"knee_l", "knee_r", "ankle_l", "ankle_r", "pelvis", "chest"]


func setup(p_clip, p_color: Color) -> void:
	clip = p_clip
	color = p_color
	_find_pushes()
	_find_release()


func _ready() -> void:
	var mat := StandardMaterial3D.new()
	mat.albedo_color = color
	mat.roughness = 0.5
	var head_mat := StandardMaterial3D.new()
	head_mat.albedo_color = color.lightened(0.35)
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
	for i in SEGS.size():
		var mi := MeshInstance3D.new()
		mi.mesh = cyl
		mi.material_override = mat
		add_child(mi)
		_segs[i] = mi
	for n in KNOBS:
		var mi := MeshInstance3D.new()
		mi.mesh = sph
		mi.material_override = mat
		add_child(mi)
		_knobs[n] = mi
	_head = MeshInstance3D.new()
	_head.mesh = sph
	_head.material_override = head_mat
	add_child(_head)
	var bm := StandardMaterial3D.new()
	bm.albedo_color = Color(0.93, 0.42, 0.13)
	bm.roughness = 0.75
	var bs := SphereMesh.new()
	bs.radius = BALL_R
	bs.height = BALL_R * 2.0
	_ball = MeshInstance3D.new()
	_ball.mesh = bs
	_ball.material_override = bm
	_ball.visible = with_ball
	add_child(_ball)
	t = start_at


func _frame(time: float) -> Dictionary:
	var f: float = clampf(time * clip.fps, 0.0, clip.world.size() - 1.001)
	var a := int(f)
	var k := f - a
	var out := {}
	for key in clip.world[a]:
		out[key] = (clip.world[a][key] as Vector3).lerp(clip.world[a + 1].get(key, clip.world[a][key]), k)
	return out


## Pushes are the low points of a hand that is below the hips, at least
## 0.25 s apart: that's where a dribbler lets go of the ball.
func _find_pushes() -> void:
	var dt: float = 1.0 / clip.fps
	for key in ["hand_l", "hand_r"]:
		var last := -9.0
		for fi in range(1, clip.world.size() - 1):
			var y: float = clip.world[fi][key].y
			if y < 0.85 and y <= clip.world[fi - 1][key].y and y < clip.world[fi + 1][key].y:
				var tt: float = fi * dt
				if tt - last > 0.25:
					_pushes.append([tt, key])
					last = tt
	_pushes.sort_custom(func(a, b): return a[0] < b[0])


func _find_release() -> void:
	# a shot: the moment both hands are highest, above the head
	var best := 0.0
	for fi in clip.world.size():
		var h: float = minf(clip.world[fi]["hand_l"].y, clip.world[fi]["hand_r"].y)
		if h > best:
			best = h
			_release_t = fi / clip.fps
	if best < 1.45:
		_release_t = -1.0


func _ball_at(pose: Dictionary, time: float) -> Vector3:
	var both: Vector3 = (pose["hand_l"] + pose["hand_r"]) * 0.5
	var fwd := Vector3((pose["hip_r"] - pose["hip_l"]).z, 0.0, -(pose["hip_r"] - pose["hip_l"]).x).normalized()
	if _release_t > 0.0 and shot_target != Vector3.INF:
		if time < _release_t:
			return both + fwd * 0.1 + Vector3(0.0, 0.08, 0.0)
		if _flight == Vector3.ZERO:
			_flight_from = both + fwd * 0.1 + Vector3(0.0, 0.12, 0.0)
			var to := to_local(shot_target)
			var apex := maxf(_flight_from.y, to.y) + 1.2
			var up := sqrt(2.0 * 9.8 * (apex - _flight_from.y))
			var tt := up / 9.8 + sqrt(2.0 * (apex - to.y) / 9.8)
			_flight = Vector3((to.x - _flight_from.x) / tt, up, (to.z - _flight_from.z) / tt)
		var dt := minf(time - _release_t, 2.0)
		return _flight_from + _flight * dt + Vector3(0.0, -4.9 * dt * dt, 0.0)
	# dribble: between two pushes the ball goes down to the floor and back up
	for i in range(_pushes.size() - 1):
		var a: Array = _pushes[i]
		var b: Array = _pushes[i + 1]
		if time >= a[0] and time < b[0] and b[0] - a[0] < 0.9:
			var pa: Dictionary = _frame(a[0])
			var pb: Dictionary = _frame(b[0])
			var s: Vector3 = pa[a[1]] + Vector3(0.0, -0.13, 0.0)
			var e: Vector3 = pb[b[1]] + Vector3(0.0, -0.13, 0.0)
			var u: float = (time - a[0]) / (b[0] - a[0])
			var xz := s.lerp(e, u)
			var y := 0.0
			if u < 0.42:
				var k: float = u / 0.42
				y = lerpf(s.y, BALL_R, k * k)
			else:
				var k2: float = (u - 0.42) / 0.58
				y = lerpf(BALL_R, e.y, 1.0 - (1.0 - k2) * (1.0 - k2))
			return Vector3(xz.x, y, xz.z)
	# holding it
	return both + fwd * 0.12


func _process(delta: float) -> void:
	if clip == null:
		return
	t += delta * rate
	var end: float = end_at if end_at > 0.0 else float(clip.world.size()) / clip.fps - 0.02
	if t > end:
		if loop:
			t = start_at
			_flight = Vector3.ZERO
		else:
			t = end
	var pose := _frame(t)
	for i in SEGS.size():
		var sg: Array = SEGS[i]
		if pose.has(sg[0]) and pose.has(sg[1]):
			_seg(_segs[i], pose[sg[0]], pose[sg[1]], sg[2])
	for n in KNOBS:
		if pose.has(n):
			_knobs[n].transform = Transform3D(Basis.from_scale(Vector3.ONE * LIMB_R * (1.35 if n.begins_with("hand") else 1.1)), pose[n])
	var neck: Vector3 = pose["neck"]
	var head: Vector3 = pose.get("head", neck + Vector3(0, 0.15, 0))
	_head.transform = Transform3D(Basis.from_scale(Vector3.ONE * HEAD_R), neck.lerp(head, 0.5) + Vector3(0, 0.08, 0))
	if with_ball:
		_ball.position = _ball_at(pose, t)


func _seg(mi: MeshInstance3D, a: Vector3, b: Vector3, r: float) -> void:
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
