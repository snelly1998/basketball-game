extends RefCounted
## Minimal BVH motion-capture reader. Parses the joint hierarchy and frames,
## and gives world-space joint positions per frame (forward kinematics), so a
## clip can be fitted to the stick figure skeleton.
##
## Works with the CMU Motion Capture Database BVH conversions and most other
## BVH exports (any rotation channel order, Y up).

var joints: Array = []        # [{name, parent, offset: Vector3, channels: PackedStringArray, ch0: int}]
var frame_time := 1.0 / 120.0
var frames: Array = []        # Array[PackedFloat64Array], one per frame
var _index := {}


static func load_file(path: String):
	var f := FileAccess.open(path, FileAccess.READ)
	if f == null:
		push_error("BVH: can't open %s" % path)
		return null
	var b = load("res://scripts/mocap/bvh.gd").new()
	if not b.parse(f.get_as_text()):
		return null
	return b


func frame_count() -> int:
	return frames.size()


func duration() -> float:
	return frames.size() * frame_time


func has_joint(n: String) -> bool:
	return _index.has(n)


func joint_index(n: String) -> int:
	return _index.get(n, -1)


func parse(text: String) -> bool:
	var tok := text.replace("\t", " ").replace("\r", " ").replace("\n", " \n ").split(" ", false)
	var i := 0
	var stack: Array = []
	var nch := 0
	var pending_name := ""
	while i < tok.size():
		var t: String = tok[i]
		if t == "\n":
			i += 1
			continue
		if t == "ROOT" or t == "JOINT":
			pending_name = tok[i + 1]
			i += 2
		elif t == "End":
			pending_name = "%s_end" % (joints[stack[-1]]["name"] if not stack.is_empty() else "root")
			i += 2
		elif t == "{":
			var parent: int = stack[-1] if not stack.is_empty() else -1
			joints.append({"name": pending_name, "parent": parent, "offset": Vector3.ZERO,
				"channels": PackedStringArray(), "ch0": nch})
			_index[pending_name] = joints.size() - 1
			stack.append(joints.size() - 1)
			i += 1
		elif t == "}":
			stack.pop_back()
			i += 1
		elif t == "OFFSET":
			joints[stack[-1]]["offset"] = Vector3(float(tok[i + 1]), float(tok[i + 2]), float(tok[i + 3]))
			i += 4
		elif t == "CHANNELS":
			var n := int(tok[i + 1])
			var ch := PackedStringArray()
			for k in n:
				ch.append(tok[i + 2 + k])
			joints[stack[-1]]["channels"] = ch
			joints[stack[-1]]["ch0"] = nch
			nch += n
			i += 2 + n
		elif t == "MOTION":
			i += 1
			break
		else:
			i += 1
	# MOTION section: "Frames: N", "Frame Time: t", then N lines of nch floats
	var lines := text.substr(text.find("MOTION")).split("\n", false)
	var n_frames := 0
	var li := 0
	while li < lines.size():
		var line := lines[li].strip_edges()
		li += 1
		if line.begins_with("Frames:"):
			n_frames = int(line.get_slice(":", 1))
		elif line.begins_with("Frame Time:"):
			frame_time = float(line.get_slice(":", 1))
			break
	while li < lines.size() and frames.size() < n_frames:
		var vals := lines[li].strip_edges().split_floats(" ", false)
		li += 1
		if vals.size() >= nch:
			frames.append(vals)
	return not joints.is_empty() and not frames.is_empty()


static func _axis_rot(axis: String, deg: float) -> Basis:
	var a := deg_to_rad(deg)
	match axis:
		"X": return Basis(Vector3.RIGHT, a)
		"Y": return Basis(Vector3.UP, a)
	return Basis(Vector3.BACK, a)


## World positions of every joint at a frame, in BVH units.
func positions(fi: int) -> PackedVector3Array:
	var vals: PackedFloat64Array = frames[clampi(fi, 0, frames.size() - 1)]
	var out := PackedVector3Array()
	out.resize(joints.size())
	var xforms: Array[Transform3D] = []
	xforms.resize(joints.size())
	for j in joints.size():
		var jt: Dictionary = joints[j]
		var pos: Vector3 = jt["offset"]
		var rot := Basis.IDENTITY
		var ch: PackedStringArray = jt["channels"]
		var c0: int = jt["ch0"]
		var tr := Vector3.ZERO
		for k in ch.size():
			var name: String = ch[k]
			var v: float = vals[c0 + k]
			if name.ends_with("position"):
				match name[0]:
					"X": tr.x = v
					"Y": tr.y = v
					"Z": tr.z = v
			else:
				rot = rot * _axis_rot(name[0], v)
		if ch.size() > 0 and jt["parent"] < 0:
			pos = tr
		var local := Transform3D(rot, pos)
		var parent: int = jt["parent"]
		xforms[j] = local if parent < 0 else xforms[parent] * local
		out[j] = xforms[j].origin
	return out
