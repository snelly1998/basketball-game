extends RefCounted
## A motion-capture clip fitted to the stick figure: every frame becomes the
## stick figure's joints in the player's own frame (+Z forward, +X right,
## feet on y = 0), scaled to the stick figure's height. The rig can then pose
## from a clip instead of from hand-made curves.

const Bvh = preload("res://scripts/mocap/bvh.gd")

## Stick joints and the BVH joint names that can feed them (CMU, Mixamo and
## common exporter spellings; Mixamo's "mixamorig:" prefix is stripped).
const MAP := {
	"pelvis": ["Hips", "hip", "pelvis", "Root"],
	"chest": ["Spine1", "Spine2", "Chest", "chest", "Spine"],
	"neck": ["Neck", "neck", "Neck1"],
	"head": ["Head", "head"],
	"shoulder_l": ["LeftArm", "LeftUpperArm", "lShldr", "l_shoulder"],
	"elbow_l": ["LeftForeArm", "LeftLowerArm", "lForeArm", "l_elbow"],
	"hand_l": ["LeftHand", "lHand", "l_wrist"],
	"shoulder_r": ["RightArm", "RightUpperArm", "rShldr", "r_shoulder"],
	"elbow_r": ["RightForeArm", "RightLowerArm", "rForeArm", "r_elbow"],
	"hand_r": ["RightHand", "rHand", "r_wrist"],
	"hip_l": ["LeftUpLeg", "LeftThigh", "lThigh", "l_hip"],
	"knee_l": ["LeftLeg", "LeftShin", "lShin", "l_knee"],
	"ankle_l": ["LeftFoot", "lFoot", "l_ankle"],
	"hip_r": ["RightUpLeg", "RightThigh", "rThigh", "r_hip"],
	"knee_r": ["RightLeg", "RightShin", "rShin", "r_knee"],
	"ankle_r": ["RightFoot", "rFoot", "r_ankle"],
	"toe_l": ["LeftToeBase", "LeftToe", "lToe"],
	"toe_r": ["RightToeBase", "RightToe", "rToe"],
}
const PELVIS_H := 0.98       # stick figure standing pelvis height

var name := ""
var fps := 120.0
var poses: Array = []        # per frame: {joint: Vector3} in the body frame
var world: Array = []        # per frame: {joint: Vector3} in metres, floor at y = 0, starting at the origin
var root_speed: PackedFloat32Array = PackedFloat32Array()   # m/s along the ground
var missing: PackedStringArray = PackedStringArray()


static func from_bvh(b, clip_name: String):
	var c = load("res://scripts/mocap/clip.gd").new()
	c.name = clip_name
	c._fit(b)
	return c


func _find(b, names: Array) -> int:
	for n in names:
		for j in b.joints.size():
			var jn: String = b.joints[j]["name"]
			if jn.get_slice(":", jn.get_slice_count(":") - 1) == n:
				return j
	return -1


func _fit(b) -> void:
	fps = 1.0 / b.frame_time
	var idx := {}
	for k in MAP:
		idx[k] = _find(b, MAP[k])
		if idx[k] < 0:
			missing.append(k)
	if idx["pelvis"] < 0 or idx["hip_l"] < 0 or idx["hip_r"] < 0:
		return
	# scale: standing pelvis height in the first frame against the stick figure's
	var p0: PackedVector3Array = b.positions(0)
	var floor_y := minf(p0[maxi(idx["ankle_l"], 0)].y, p0[maxi(idx["ankle_r"], 0)].y)
	var scale := PELVIS_H / maxf(p0[idx["pelvis"]].y - floor_y, 0.001)
	var prev_root := Vector3.INF
	var origin := Vector3(p0[idx["pelvis"]].x, floor_y, p0[idx["pelvis"]].z)
	for fi in b.frame_count():
		var wp: PackedVector3Array = b.positions(fi)
		var root: Vector3 = wp[idx["pelvis"]]
		# heading: forward is perpendicular to the hip line, on the side the toes face
		var across: Vector3 = wp[idx["hip_r"]] - wp[idx["hip_l"]]
		across.y = 0.0
		var right := across.normalized()
		var fwd := Vector3.UP.cross(across).normalized()
		if fwd.length() < 0.5:
			fwd = Vector3.BACK
			right = Vector3.RIGHT
		var pose := {}
		for k in MAP:
			if idx[k] < 0:
				continue
			var d: Vector3 = (wp[idx[k]] - root) * scale
			pose[k] = Vector3(d.dot(right), (wp[idx[k]].y - floor_y) * scale, d.dot(fwd))
		poses.append(pose)
		var wpose := {}
		for k in MAP:
			if idx[k] >= 0:
				wpose[k] = (wp[idx[k]] - origin) * scale
		world.append(wpose)
		var flat := Vector3(root.x, 0.0, root.z) * scale
		root_speed.append(0.0 if prev_root == Vector3.INF else (flat - prev_root).length() * fps)
		prev_root = flat


func frame_count() -> int:
	return poses.size()


## Pose at a time in seconds (looping), blended between frames.
func sample(t: float) -> Dictionary:
	if poses.is_empty():
		return {}
	var f := fposmod(t * fps, float(poses.size()))
	var a := int(f)
	var b := (a + 1) % poses.size()
	var k := f - a
	var out := {}
	for key in poses[a]:
		out[key] = (poses[a][key] as Vector3).lerp(poses[b].get(key, poses[a][key]), k)
	return out


func mean_speed() -> float:
	var s := 0.0
	for v in root_speed:
		s += v
	return s / maxf(root_speed.size(), 1.0)
