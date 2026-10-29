extends RigidBody3D
## The ball's rigid body in the physics engine. It records every contact the
## engine reports during a step, so the match can turn them into rim, glass
## and floor events (sounds, rim_touched) the next time it reads the ball.

const PhysWorld = preload("res://scripts/physics/phys_world.gd")

## [{"obj", "n" (normal from the surface to the ball), "v" (ball velocity before the step)}]
var contacts: Array = []
var _v_before := Vector3.ZERO


func _init() -> void:
	mass = 0.62
	var r: float = 0.12
	# a hollow shell spins more easily than a solid ball would
	inertia = Vector3.ONE * (2.0 / 3.0) * mass * r * r
	collision_layer = PhysWorld.L_BALL
	collision_mask = PhysWorld.L_WORLD | PhysWorld.L_RAGDOLL
	continuous_cd = true          # a fast shot must not tunnel through the thin rim
	contact_monitor = true
	max_contacts_reported = 6
	can_sleep = false
	# no air drag: the shot model's arcs are exact parabolas (the project's
	# default damping would drop every shot short)
	linear_damp_mode = RigidBody3D.DAMP_MODE_REPLACE
	linear_damp = 0.0
	angular_damp_mode = RigidBody3D.DAMP_MODE_REPLACE
	angular_damp = 0.05
	custom_integrator = false
	var m := PhysicsMaterial.new()
	m.bounce = 0.0                # the surfaces carry the bounce
	m.friction = 0.9
	physics_material_override = m
	var sph := SphereShape3D.new()
	sph.radius = r
	var cs := CollisionShape3D.new()
	cs.shape = sph
	add_child(cs)


func _integrate_forces(state: PhysicsDirectBodyState3D) -> void:
	for i in state.get_contact_count():
		contacts.append({"obj": state.get_contact_collider_object(i),
			"n": state.get_contact_local_normal(i), "v": _v_before})
	_v_before = state.linear_velocity
