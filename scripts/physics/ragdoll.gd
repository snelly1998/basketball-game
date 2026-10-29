extends Node3D
## A knocked-down body as a real ragdoll in the physics engine: the torso,
## head, upper and lower arms and legs are rigid bodies joined at the neck,
## shoulders, elbows, hips and knees with limits, started from the pose and
## the speed the body had when it was hit. The rig reads the joint points
## back every frame while it lies there (StickFigure.update_pose).

const PhysWorld = preload("res://scripts/physics/phys_world.gd")
const StickFigure = preload("res://scripts/stick_figure.gd")

var player
var age := 0.0
var _bodies := {}          # name -> RigidBody3D
var _pts := {}             # joint point name -> [body name, local offset]


## pose: world points from the rig (pelvis, chest, neck, head, and the two-
## element sh / elbows / hands / hips / knees / ankles arrays); vel the same
## points' velocities; push the extra kick from the hit.
func build(p, pose: Dictionary, vel: Dictionary, push: Vector3) -> void:
	player = p
	var s: float = p.size
	var m := s * s * s
	var up: Vector3 = (pose["chest"] - pose["pelvis"]).normalized()
	var right: Vector3 = pose["sh"][1] - pose["sh"][0]
	right = (right - up * right.dot(up)).normalized()
	var fwd := right.cross(up)
	# torso: a box from the pelvis to the chest, the shoulders and hips on it
	var tl: float = pose["pelvis"].distance_to(pose["chest"]) + 0.12 * s
	var torso := _body("torso", 32.0 * m, Transform3D(Basis(right, up, fwd), (pose["pelvis"] + pose["chest"]) * 0.5), vel, ["pelvis", "chest"])
	var bx := BoxShape3D.new()
	bx.size = Vector3(0.34 * s, tl, 0.2 * s)
	_add_shape(torso, bx)
	for k in ["pelvis", "chest", "neck"]:
		_pin(k, "torso", pose[k])
	for i in 2:
		_pin("sh%d" % i, "torso", pose["sh"][i])
		_pin("hips%d" % i, "torso", pose["hips"][i])
	# head
	var head := _body("head", 5.0 * m, Transform3D(Basis(right, up, fwd), pose["head"]), vel, ["head"])
	var hs := SphereShape3D.new()
	hs.radius = StickFigure.HEAD_R * s
	_add_shape(head, hs)
	_pin("head", "head", pose["head"])
	_cone("torso", "head", pose["neck"], up, deg_to_rad(35.0), deg_to_rad(30.0))
	# limbs
	for i in 2:
		_limb("uarm%d" % i, pose["sh"][i], pose["elbows"][i], StickFigure.LIMB_R * 1.4 * s, 2.5 * m, vel, ["sh", "elbows"], i)
		_pin("elbows%d" % i, "uarm%d" % i, pose["elbows"][i])
		_limb("farm%d" % i, pose["elbows"][i], pose["hands"][i], StickFigure.LIMB_R * 1.3 * s, 1.6 * m, vel, ["elbows", "hands"], i)
		_pin("hands%d" % i, "farm%d" % i, pose["hands"][i])
		_limb("thigh%d" % i, pose["hips"][i], pose["knees"][i], StickFigure.LIMB_R * 1.6 * s, 9.0 * m, vel, ["hips", "knees"], i)
		_pin("knees%d" % i, "thigh%d" % i, pose["knees"][i])
		_limb("shin%d" % i, pose["knees"][i], pose["ankles"][i], StickFigure.LIMB_R * 1.4 * s, 4.5 * m, vel, ["knees", "ankles"], i)
		_pin("ankles%d" % i, "shin%d" % i, pose["ankles"][i])
		var ua: Vector3 = (pose["elbows"][i] - pose["sh"][i]).normalized()
		var th: Vector3 = (pose["knees"][i] - pose["hips"][i]).normalized()
		_cone("torso", "uarm%d" % i, pose["sh"][i], ua, deg_to_rad(75.0), deg_to_rad(40.0))
		_cone("torso", "thigh%d" % i, pose["hips"][i], th, deg_to_rad(60.0), deg_to_rad(20.0))
		# elbows bend forward, knees back, 0 to 145 degrees
		_hinge("uarm%d" % i, "farm%d" % i, pose["sh"][i], pose["elbows"][i], pose["hands"][i], fwd)
		_hinge("thigh%d" % i, "shin%d" % i, pose["hips"][i], pose["knees"][i], pose["ankles"][i], -fwd)
	for b in _bodies.values():
		b.linear_velocity += push


## Where a joint point is now (world).
func point(k: String) -> Vector3:
	var e: Array = _pts[k]
	return (_bodies[e[0]] as RigidBody3D).global_transform * (e[1] as Vector3)


## The pose read back off the bodies, in the same shape build() takes.
func pose() -> Dictionary:
	var d := {}
	for k in ["pelvis", "chest", "neck", "head"]:
		d[k] = point(k)
	for k in ["sh", "elbows", "hands", "hips", "knees", "ankles"]:
		d[k] = [point(k + "0"), point(k + "1")]
	return d


func speed() -> float:
	return (_bodies["torso"] as RigidBody3D).linear_velocity.length()


func pelvis_velocity() -> Vector3:
	return (_bodies["torso"] as RigidBody3D).linear_velocity


func _body(n: String, mass: float, xf: Transform3D, vel: Dictionary, vel_keys: Array) -> RigidBody3D:
	var b := RigidBody3D.new()
	b.name = n
	b.mass = mass
	b.collision_layer = PhysWorld.L_RAGDOLL
	b.collision_mask = PhysWorld.L_WORLD | PhysWorld.L_BALL
	b.linear_damp_mode = RigidBody3D.DAMP_MODE_REPLACE
	b.linear_damp = 0.05
	b.angular_damp_mode = RigidBody3D.DAMP_MODE_REPLACE
	b.angular_damp = 1.5
	b.can_sleep = false
	var mat := PhysicsMaterial.new()
	mat.friction = 0.8
	mat.bounce = 0.0
	b.physics_material_override = mat
	b.transform = xf
	var v := Vector3.ZERO
	for k in vel_keys:
		v += vel[k]
	b.linear_velocity = v / vel_keys.size()
	add_child(b)
	_bodies[n] = b
	return b


func _add_shape(b: RigidBody3D, sh: Shape3D) -> void:
	var cs := CollisionShape3D.new()
	cs.shape = sh
	b.add_child(cs)


func _limb(n: String, a: Vector3, b: Vector3, r: float, mass: float, vel: Dictionary, keys: Array, i: int) -> void:
	var y := (b - a).normalized()
	var x := y.cross(Vector3.FORWARD)
	if x.length() < 0.1:
		x = y.cross(Vector3.RIGHT)
	x = x.normalized()
	var body := _body(n, mass, Transform3D(Basis(x, y, x.cross(y)), (a + b) * 0.5), {"a": vel[keys[0]][i], "b": vel[keys[1]][i]}, ["a", "b"])
	var cap := CapsuleShape3D.new()
	cap.radius = r
	cap.height = maxf(a.distance_to(b), r * 2.0 + 0.01)
	_add_shape(body, cap)


func _pin(k: String, body: String, at: Vector3) -> void:
	_pts[k] = [body, (_bodies[body] as RigidBody3D).global_transform.affine_inverse() * at]


func _joint_at(j: Joint3D, a: String, b: String, xf: Transform3D) -> void:
	j.transform = xf
	j.node_a = NodePath("../" + a)
	j.node_b = NodePath("../" + b)
	add_child(j)


## A ball joint that swings up to `swing` from the way the limb points now
## (its twist axis) and twists up to `twist` round it.
func _cone(a: String, b: String, at: Vector3, axis: Vector3, swing: float, twist: float) -> void:
	var x := axis.normalized()
	var y := x.cross(Vector3.UP if absf(x.y) < 0.9 else Vector3.RIGHT).normalized()
	var j := ConeTwistJoint3D.new()
	j.set_param(ConeTwistJoint3D.PARAM_SWING_SPAN, swing)
	j.set_param(ConeTwistJoint3D.PARAM_TWIST_SPAN, twist)
	_joint_at(j, a, b, Transform3D(Basis(x, y, x.cross(y)), at))


## A hinge that lets the lower limb bend toward `bend_dir` from straight to
## 145 degrees, wherever it is bent now.
func _hinge(a: String, b: String, root: Vector3, mid: Vector3, tip: Vector3, bend_dir: Vector3) -> void:
	var u := (mid - root).normalized()
	var l := (tip - mid).normalized()
	var axis := u.cross(l)
	if axis.length() < 0.15:
		axis = u.cross(bend_dir)
	axis = axis.normalized()
	var bent := u.angle_to(l)
	var y := u
	var x := y.cross(axis).normalized()
	var j := HingeJoint3D.new()
	j.set_flag(HingeJoint3D.FLAG_USE_LIMIT, true)
	# the engine counts the hinge angle against the turn about its axis
	j.set_param(HingeJoint3D.PARAM_LIMIT_LOWER, -(deg_to_rad(145.0) - bent))
	j.set_param(HingeJoint3D.PARAM_LIMIT_UPPER, bent)
	_joint_at(j, a, b, Transform3D(Basis(x, y, axis), mid))
