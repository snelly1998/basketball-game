extends Node3D
## The players' bodies as solid shapes in the physics engine, for a loose
## ball: a ball nobody has (a deflection, a rebound off the rim, a fumble)
## bounces off legs, trunks and heads instead of passing through them. Each
## player has one body whose capsules are put on his drawn pose every tick.
## Passes and shots on their way are left alone (hands, blocks and
## interceptions are the match's own), and so is a ball in somebody's hands.

const PhysWorld = preload("res://scripts/physics/phys_world.gd")
const StickFigure = preload("res://scripts/stick_figure.gd")

## a trunk is wider than the line the stick figure draws for it
const TRUNK_R := 0.11

var _bodies := {}      # player -> StaticBody3D
var _shapes := {}      # player -> [CollisionShape3D]


func add_player(p, world: PhysWorld) -> void:
	var sb := StaticBody3D.new()
	sb.collision_layer = PhysWorld.L_PLAYER
	sb.collision_mask = 0
	var m := PhysicsMaterial.new()
	m.bounce = 0.35        # a body is soft: the ball comes off it dead
	m.friction = 0.6
	sb.physics_material_override = m
	sb.top_level = true
	add_child(sb)
	var list := []
	for i in 6:
		var cs := CollisionShape3D.new()
		cs.shape = CapsuleShape3D.new()
		cs.disabled = true
		sb.add_child(cs)
		list.append(cs)
	_bodies[p] = sb
	_shapes[p] = list
	world.tags[sb] = {"kind": "player", "side": 0, "team": p.team, "player": p}


## Puts every player's shapes on the pose he was last drawn in.
func step() -> void:
	for p in _bodies:
		var list: Array = _shapes[p]
		var w: Dictionary = p.rig.final_pose if p.rig != null else {}
		var on: bool = not w.is_empty() and p.ragdoll == null
		if on:
			var k: float = p.size
			_capsule(list[0], w["pelvis"], w["chest"], TRUNK_R * k)
			_capsule(list[1], w["head"], w["head"] + Vector3(0.0, 0.001, 0.0), StickFigure.HEAD_R * k)
			for i in 2:
				_capsule(list[2 + i * 2], w["hips"][i], w["knees"][i], StickFigure.LIMB_R * 1.4 * k)
				_capsule(list[3 + i * 2], w["knees"][i], w["ankles"][i], StickFigure.LIMB_R * 1.2 * k)
		for cs in list:
			if cs.disabled == on:
				cs.disabled = not on


func _capsule(cs: CollisionShape3D, a: Vector3, b: Vector3, r: float) -> void:
	var d := b - a
	var l := d.length()
	var cap: CapsuleShape3D = cs.shape
	cap.radius = r
	cap.height = l + r * 2.0
	var y := d / l if l > 0.001 else Vector3.UP
	var x := y.cross(Vector3.FORWARD)
	if x.length() < 0.01:
		x = y.cross(Vector3.RIGHT)
	x = x.normalized()
	cs.global_transform = Transform3D(Basis(x, y, x.cross(y)), (a + b) * 0.5)
