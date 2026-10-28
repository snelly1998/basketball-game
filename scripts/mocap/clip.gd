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


var ball: Array = []         # per frame, when the source tracked it: the ball in `world` coordinates
var contact: PackedByteArray = PackedByteArray()   # per frame, when tracked: a hand on the ball


static func from_bvh(b, clip_name: String):
	var c = load("res://scripts/mocap/clip.gd").new()
	c.name = clip_name
	var idx := {}
	for k in MAP:
		idx[k] = c._find(b, MAP[k])
	var frames := []
	for fi in b.frame_count():
		var wp: PackedVector3Array = b.positions(fi)
		var fr := {}
		for k in MAP:
			if idx[k] >= 0:
				fr[k] = wp[idx[k]]
		frames.append(fr)
	c._fit(1.0 / b.frame_time, frames)
	return c


## A clip of joint positions already in metres, y up (the SkillMimic
## basketball clips, converted by tools/pose/skillmimic_to_json.py).
static func from_points(path: String, clip_name: String):
	if not FileAccess.file_exists(path):
		return null
	var d = JSON.parse_string(FileAccess.get_file_as_string(path))
	if typeof(d) != TYPE_DICTIONARY:
		return null
	var c = load("res://scripts/mocap/clip.gd").new()
	c.name = clip_name
	var frames := []
	var balls := []
	for fr in d["frames"]:
		var p := {}
		for k in MAP:
			if fr.has(k):
				p[k] = Vector3(fr[k][0], fr[k][1], fr[k][2])
		frames.append(p)
		if fr.has("ball"):
			balls.append(Vector3(fr["ball"][0], fr["ball"][1], fr["ball"][2]))
			c.contact.append(int(fr.get("contact", 0)))
	c._fit(float(d["fps"]), frames, true)
	if balls.size() == frames.size():
		for b in balls:
			c.ball.append((b - c._origin) * c._scale)
	return c


func _find(b, names: Array) -> int:
	for n in names:
		for j in b.joints.size():
			var jn: String = b.joints[j]["name"]
			if jn.get_slice(":", jn.get_slice_count(":") - 1) == n:
				return j
	return -1


var _origin := Vector3.ZERO
var _scale := 1.0


func _fit(rate: float, frames: Array, scale_by_leg := false) -> void:
	fps = rate
	for k in MAP:
		if frames.is_empty() or not frames[0].has(k):
			missing.append(k)
	if frames.is_empty() or not frames[0].has("pelvis") or not frames[0].has("hip_l") or not frames[0].has("hip_r"):
		return
	# scale: standing pelvis height in the first frame against the stick figure's
	var p0: Dictionary = frames[0]
	var floor_y := minf(p0.get("ankle_l", p0["pelvis"]).y, p0.get("ankle_r", p0["pelvis"]).y)
	var scale := PELVIS_H / maxf(p0["pelvis"].y - floor_y, 0.001)
	if scale_by_leg:
		# a clip that doesn't start standing tall: size it by its leg length
		# (standing pelvis height is the leg plus the ankle's height)
		var leg := 0.0
		for wp in frames:
			leg += wp["hip_l"].distance_to(wp["knee_l"]) + wp["knee_l"].distance_to(wp["ankle_l"])
		scale = PELVIS_H / (leg / frames.size() + 0.08)
		for wp in frames:
			floor_y = minf(floor_y, minf(wp["ankle_l"].y, wp["ankle_r"].y))
	var prev_root := Vector3.INF
	var origin := Vector3(p0["pelvis"].x, floor_y, p0["pelvis"].z)
	_origin = origin
	_scale = scale
	for wp in frames:
		var root: Vector3 = wp["pelvis"]
		# heading: forward is perpendicular to the hip line, on the side the toes face
		var across: Vector3 = wp["hip_r"] - wp["hip_l"]
		across.y = 0.0
		var right := across.normalized()
		var fwd := Vector3.UP.cross(across).normalized()
		if fwd.length() < 0.5:
			fwd = Vector3.BACK
			right = Vector3.RIGHT
		var pose := {}
		for k in wp:
			var d: Vector3 = (wp[k] - root) * scale
			pose[k] = Vector3(d.dot(right), (wp[k].y - floor_y) * scale, d.dot(fwd))
		poses.append(pose)
		var wpose := {}
		for k in wp:
			wpose[k] = (wp[k] - origin) * scale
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
