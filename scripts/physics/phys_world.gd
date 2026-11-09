extends Node3D
## The solid court for the physics engine (Jolt): the floor, both rims, the
## brackets, the glass and the stanchions. The ball and the knocked-down
## bodies collide with these; the players' own feet and hands stay scripted.

const Court = preload("res://scripts/court.gd")

# collision layers
const L_WORLD := 1
const L_BALL := 2
const L_RAGDOLL := 4
const L_PLAYER := 8       # the players' bodies, solid to a loose ball

const RIM_SEGS := 32
const RIM_TUBE := 0.012

## Which static body a contact was with: {"kind": "rim"|"board"|"floor"|"post", "side": -1|1}
var tags := {}


func _ready() -> void:
	_floor()
	for side in [-1, 1]:
		_hoop(side)


func tag_of(obj: Object) -> Dictionary:
	return tags.get(obj, {})


func _mat(bounce: float, friction: float) -> PhysicsMaterial:
	var m := PhysicsMaterial.new()
	m.bounce = bounce        # Godot adds the two bodies' bounce: the ball has none
	m.friction = friction    # and takes the lower friction of the two
	return m


func _static(kind: String, side: int, mat: PhysicsMaterial) -> StaticBody3D:
	var sb := StaticBody3D.new()
	sb.collision_layer = L_WORLD
	sb.collision_mask = 0
	sb.physics_material_override = mat
	add_child(sb)
	tags[sb] = {"kind": kind, "side": side}
	return sb


func _shape(body: CollisionObject3D, shape: Shape3D, xf: Transform3D) -> void:
	var cs := CollisionShape3D.new()
	cs.shape = shape
	cs.transform = xf
	body.add_child(cs)


func _box(body: CollisionObject3D, size: Vector3, at: Vector3) -> void:
	var b := BoxShape3D.new()
	b.size = size
	_shape(body, b, Transform3D(Basis.IDENTITY, at))


func _floor() -> void:
	var f := _static("floor", 0, _mat(0.78, 0.7))
	_shape(f, WorldBoundaryShape3D.new(), Transform3D.IDENTITY)


func _hoop(side: int) -> void:
	var s := float(side)
	var c := Court.hoop_pos(side)
	# the rim: a ring of thin capsules round the torus
	var rim := _static("rim", side, _mat(0.55, 0.55))
	for i in RIM_SEGS:
		var a0 := TAU * i / RIM_SEGS
		var a1 := TAU * (i + 1) / RIM_SEGS
		var p0 := c + Vector3(cos(a0), 0.0, sin(a0)) * Court.RIM_R
		var p1 := c + Vector3(cos(a1), 0.0, sin(a1)) * Court.RIM_R
		var cap := CapsuleShape3D.new()
		cap.radius = RIM_TUBE
		cap.height = p0.distance_to(p1) + RIM_TUBE * 2.0
		var y := (p1 - p0).normalized()
		var x := y.cross(Vector3.UP).normalized()
		_shape(rim, cap, Transform3D(Basis(x, y, x.cross(y)), (p0 + p1) * 0.5))
	# the bracket from the back of the rim to the glass
	var br_len := Court.BOARD_X - Court.RIM_X - Court.RIM_R
	_box(rim, Vector3(br_len, 0.03, 0.08), Vector3((Court.RIM_X + Court.RIM_R + br_len * 0.5) * s, Court.RIM_H, 0.0))
	# the glass, solid from the front, the back and the edges
	var board := _static("board", side, _mat(0.55, 0.3))
	var bh := Court.BOARD_TOP - Court.BOARD_BOTTOM
	_box(board, Vector3(0.04, bh, Court.BOARD_HALF_W * 2.0), Vector3((Court.BOARD_X + 0.02) * s, Court.BOARD_BOTTOM + bh * 0.5, 0.0))
	# stanchion: padded base, pole and the arm out to the board
	var post := _static("post", side, _mat(0.3, 0.6))
	_box(post, Vector3(0.9, 1.2, 1.4), Vector3((Court.HALF_L + 1.6) * s, 0.6, 0.0))
	_box(post, Vector3(0.22, 3.4, 0.22), Vector3((Court.HALF_L + 1.6) * s, 2.3, 0.0))
	_box(post, Vector3(2.5, 0.18, 0.18), Vector3((Court.HALF_L + 0.45) * s, 3.55, 0.0))
