extends Node3D
## The basketball. While held, the holder places it every tick (dribble, shot
## pocket). While free it flies in the physics engine (Jolt): a rigid body
## with spin that bounces off the floor, the rim, the glass and the bodies on
## the floor. The match still reads and writes position and vel; pull() takes
## them from the engine at the start of a tick and push() hands back whatever
## the match changed (a shot, a pass, a deflection) at the end of it.

const Court = preload("res://scripts/court.gd")
const BallBody = preload("res://scripts/physics/ball_body.gd")
const PhysWorld = preload("res://scripts/physics/phys_world.gd")
const SnapGuard = preload("res://scripts/util/snap_guard.gd")

const R := 0.12
const G := 9.8

signal hit_rim(side: int)
signal hit_board(speed: float)
signal through_hoop(side: int)
signal hit_floor

var vel := Vector3.ZERO
var holder = null              # player node or null
var dribble_free := false      # the holder's dribble is out of his hand, flying in the engine
var last_touch_team := -1
var in_shot := false           # a shot is in the air and nobody may catch it yet
var shot := {}                 # {team, points, shooter}
var last_impact := 0.0          # speed into the rim on the last hit
var rim_touched := false       # rim or board touched since the last shot
var is_pass := false
var pass_team := -1
var pass_to = null               # who a pass is thrown to
var pass_aim := Vector3.INF      # where on the floor the passer aimed it (the receiver goes there)
var prev_pos := Vector3.ZERO     # last tick's position, for swept catches
var interception_rolls := {}   # player -> true once that defender has had a go
var intercept_p := 0.35        # chance a defender in reach picks off this pass

var _mesh: Node3D
var body: BallBody             # the engine's rigid body
var world: PhysWorld
var spin := Vector3.ZERO       # angular velocity to give the body on the next push
var _pulled_pos := Vector3.INF
var _pulled_vel := Vector3.ZERO
var _frozen := true
var _was_in_hand := false
var _guard := SnapGuard.new()     # eases the drawn ball over a jump of the holder's hands


func _ready() -> void:
	_mesh = Node3D.new()
	add_child(_mesh)
	var sph := SphereMesh.new()
	sph.radius = R
	sph.height = R * 2.0
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color(0.93, 0.42, 0.13)
	mat.roughness = 0.75
	var mi := MeshInstance3D.new()
	mi.mesh = sph
	mi.material_override = mat
	_mesh.add_child(mi)
	# black seams so the spin reads
	var seam_mat := StandardMaterial3D.new()
	seam_mat.albedo_color = Color(0.08, 0.05, 0.04)
	for rot in [Vector3.ZERO, Vector3(PI * 0.5, 0, 0), Vector3(0, 0, PI * 0.5)]:
		var t := TorusMesh.new()
		t.inner_radius = R * 0.985
		t.outer_radius = R * 1.02
		t.rings = 24
		t.ring_segments = 4
		var s := MeshInstance3D.new()
		s.mesh = t
		s.material_override = seam_mat
		s.rotation = rot
		_mesh.add_child(s)
	body = BallBody.new()
	body.top_level = true
	body.freeze = true
	body.freeze_mode = RigidBody3D.FREEZE_MODE_KINEMATIC
	add_child(body)


## Physics engine: read the ball back after the engine's step, turn the
## contacts it reported into rim, glass and floor events, and check for a make.
func pull(dt: float) -> void:
	if holder != null and not dribble_free or _frozen:
		return
	var prev := position
	position = body.global_position
	vel = body.linear_velocity
	# the engine integrates gravity a step at a time (symplectic Euler), which
	# would run the ball low by half a step's gravity: push() lifts it by that
	# and this takes it off again, so the match sees the true arc
	if position.y > R + 0.02:
		vel.y -= G * dt * 0.5
	var rolling := position.y < R + 0.01 and absf(vel.y) < 0.4
	for c in body.contacts:
		var tag: Dictionary = world.tag_of(c["obj"]) if world != null else {}
		var vn: float = -(c["v"] as Vector3).dot(c["n"])
		match tag.get("kind", ""):
			"rim":
				if not rim_touched or vn > 1.0:
					last_impact = vn
					hit_rim.emit(tag["side"])
				rim_touched = true
			"board":
				if vn > 0.8:
					hit_board.emit(vn)
				rim_touched = true
			"floor":
				if vn > 1.0:
					hit_floor.emit()
			"player":
				last_touch_team = tag["team"]     # off somebody's leg or body
	body.contacts.clear()
	if rolling:
		# rolling on the boards: the floor's grip slows it, as before
		vel.y = 0.0
		vel.x *= 1.0 - 1.2 * dt
		vel.z *= 1.0 - 1.2 * dt
		body.linear_velocity = vel
	_mesh.global_basis = body.global_basis
	for side in [-1, 1]:
		_through_check(side, prev)
	_pulled_pos = position
	_pulled_vel = vel


## Physics engine: hand the body whatever the match did to the ball this tick.
func push(dt: float) -> void:
	if holder == null:
		dribble_free = false
	# the drawn ball: in the hand the holder's rig places it on his hands
	# (draw_held, after his arms are solved); in flight the engine owns it,
	# and it eases off whatever offset the hands left it with
	var in_hand: bool = holder != null and not dribble_free
	if not in_hand:
		var at := _guard.carry(0, position, vel, dt) if _was_in_hand else _guard.filter(0, position, dt, false)
		at.y = maxf(at.y, R)
		_mesh.global_position = at
	_was_in_hand = in_hand
	if holder != null and not dribble_free:
		if not _frozen:
			body.freeze = true
			_frozen = true
		body.global_position = position
		_pulled_pos = Vector3.INF
		return
	# nobody's ball (not a pass or a shot on its way): bodies are solid to it
	var loose: bool = holder == null and not is_pass and (not in_shot or rim_touched)
	var mask: int = PhysWorld.L_WORLD | PhysWorld.L_RAGDOLL | (PhysWorld.L_PLAYER if loose else 0)
	if body.collision_mask != mask:
		body.collision_mask = mask
	var changed: bool = _frozen or position != _pulled_pos or vel != _pulled_vel
	if _frozen:
		body.freeze = false
		_frozen = false
		body.global_basis = _mesh.global_basis.orthonormalized()
	if changed or spin != Vector3.ZERO:
		var v := vel
		if position.y > R + 0.02:
			v.y += G * dt * 0.5     # so the engine's steps follow the true arc
		body.global_position = position
		body.linear_velocity = v
		body._v_before = v
		if spin != Vector3.ZERO:
			body.angular_velocity = spin
			spin = Vector3.ZERO
		elif changed and position != _pulled_pos:
			body.angular_velocity *= 0.5
		_pulled_pos = position
		_pulled_vel = vel

## The held ball as drawn: where the holder's hands have it this frame. A
## jump (a catch, a hand taking over) is eased, and it never dips into the floor.
func draw_held(at: Vector3, dt: float) -> Vector3:
	var out := _guard.filter(0, at, dt, true)
	out.y = maxf(out.y, R)
	return out


func place_drawn(at: Vector3) -> void:
	_mesh.global_position = at


func drawn_position() -> Vector3:
	return _mesh.global_position


## Where the ball is drawn on this frame, between two steps of the match.
func drawn_now() -> Vector3:
	return _mesh.get_global_transform_interpolated().origin


func spin_visual(axis: Vector3, rate: float, dt: float) -> void:
	if axis.length() > 0.001:
		_mesh.rotate(axis.normalized(), rate * dt)


func _through_check(side: int, prev: Vector3) -> void:
	var c := Court.hoop_pos(side)
	# made basket: crossing the rim plane downward inside the ring
	if prev.y >= Court.RIM_H and position.y < Court.RIM_H and vel.y < 0.0:
		if Vector2(position.x - c.x, position.z - c.z).length() < Court.RIM_R - 0.02:
			through_hoop.emit(side)
