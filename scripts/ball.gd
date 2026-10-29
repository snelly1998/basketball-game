extends Node3D
## The basketball. While held, the holder places it every tick (dribble, shot
## pocket). While free it runs its own little physics: gravity, floor bounce,
## rim torus and backboard collisions, and a through-the-hoop check.

const Court = preload("res://scripts/court.gd")

const R := 0.12
const G := 9.8
const RIM_TUBE := 0.012

signal hit_rim(side: int)
signal hit_board(speed: float)
signal through_hoop(side: int)
signal hit_floor

var vel := Vector3.ZERO
var holder = null              # player node or null
var last_touch_team := -1
var in_shot := false           # a shot is in the air and nobody may catch it yet
var shot := {}                 # {team, points, shooter}
const BOARD_T := 0.04           # glass thickness
var last_impact := 0.0          # speed into the rim on the last hit
var rim_touched := false       # rim or board touched since the last shot
var is_pass := false
var pass_team := -1
var pass_to = null               # who a pass is thrown to
var prev_pos := Vector3.ZERO     # last tick's position, for swept catches
var interception_rolls := {}   # player -> true once that defender has had a go
var intercept_p := 0.35        # chance a defender in reach picks off this pass

var _mesh: Node3D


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


func spin_visual(axis: Vector3, rate: float, dt: float) -> void:
	if axis.length() > 0.001:
		_mesh.rotate(axis.normalized(), rate * dt)


func step(dt: float) -> void:
	var n := 4
	var h := dt / n
	for i in n:
		var prev := position
		vel.y -= G * h
		position += vel * h
		_collide_floor(h)
		for side in [-1, 1]:
			_collide_hoop(side, prev)
	# roll / backspin visual
	var flat := Vector3(vel.x, 0.0, vel.z)
	if flat.length() > 0.05:
		var axis := Vector3.UP.cross(flat)
		spin_visual(axis, (-1.0 if in_shot else 1.0) * flat.length() / R, dt)


func _collide_floor(h: float) -> void:
	if position.y >= R:
		return
	position.y = R
	if vel.y < 0.0:
		if vel.y < -1.0:
			hit_floor.emit()
		vel.y = -vel.y * 0.74
		vel.x *= 0.9
		vel.z *= 0.9
	if absf(vel.y) < 0.35:
		vel.y = 0.0
		vel.x *= 1.0 - 1.2 * h
		vel.z *= 1.0 - 1.2 * h


func _collide_hoop(side: int, prev: Vector3) -> void:
	var c := hoop_contact(position, vel, prev, side)
	position = c["pos"]
	vel = c["vel"]
	var vn: float = c["rim_vn"]
	if vn < 0.0:
		if not rim_touched or vn < -1.0:
			last_impact = -vn
			hit_rim.emit(side)
		rim_touched = true
	if c["board"]:
		if float(c["board_vn"]) < -0.8:
			hit_board.emit(-float(c["board_vn"]))
		rim_touched = true
	if c["through"]:
		through_hoop.emit(side)


## The ball against one hoop: the rim (a thin ring), the glass (solid from the
## front, the back and the edges), and the made-basket check (crossing the
## rim plane downward inside the ring). Pure: the live ball and the shot
## planner (fly) both use it, so a planned make flies the same physics.
## rim_vn is the speed into the rim on a hit (negative), else 0.
static func hoop_contact(pos: Vector3, v: Vector3, prev: Vector3, side: int) -> Dictionary:
	var out := {"rim_vn": 0.0, "board": false, "board_vn": 0.0, "through": false}
	var c := Court.hoop_pos(side)
	# rim: closest point on the ring circle, then sphere vs tube
	var rel := pos - c
	var flat := Vector2(rel.x, rel.z)
	var fl := flat.length()
	if fl > 0.0001:
		var ring := c + Vector3(flat.x / fl * Court.RIM_R, 0.0, flat.y / fl * Court.RIM_R)
		var d := pos - ring
		var dist := d.length()
		var min_d := R + RIM_TUBE
		if dist < min_d and dist > 0.0001:
			var nrm := d / dist
			pos = ring + nrm * min_d
			var vn := v.dot(nrm)
			if vn < 0.0:
				v -= nrm * vn * 1.55
				v *= 0.9
				out["rim_vn"] = vn

	# backboard: a glass slab, solid from the front, the back and the edges
	var x0 := Court.BOARD_X * side
	var x1 := (Court.BOARD_X + BOARD_T) * side
	var q := Vector3(clampf(pos.x, minf(x0, x1), maxf(x0, x1)),
		clampf(pos.y, Court.BOARD_BOTTOM, Court.BOARD_TOP),
		clampf(pos.z, -Court.BOARD_HALF_W, Court.BOARD_HALF_W))
	var bd := pos - q
	var bl := bd.length()
	if bl < R:
		var bn: Vector3
		if bl > 0.0001:
			bn = bd / bl
		else:
			# centre inside the glass: back out the way it came
			bn = Vector3(-side if prev.x * side < Court.BOARD_X + BOARD_T * 0.5 else side, 0.0, 0.0)
		pos = q + bn * R
		var bvn := v.dot(bn)
		if bvn < 0.0:
			v -= bn * bvn * 1.55
			var tang := v - bn * v.dot(bn)
			v = bn * v.dot(bn) + tang * 0.9
		out["board"] = true
		out["board_vn"] = bvn

	# made basket: crossing the rim plane downward inside the ring
	if prev.y >= Court.RIM_H and pos.y < Court.RIM_H and v.y < 0.0:
		if Vector2(pos.x - c.x, pos.z - c.z).length() < Court.RIM_R - 0.02:
			out["through"] = true
	out["pos"] = pos
	out["vel"] = v
	return out


## Flies a free ball on its own, with nobody in the way, for up to t_max
## seconds at the live ball's substep: whether it drops through the hoop at
## `side`, and whether it touched the rim or glass on the way.
static func fly(pos: Vector3, v: Vector3, side: int, t_max := 2.5) -> Dictionary:
	var h := 1.0 / 240.0
	var touched := false
	var t := 0.0
	while t < t_max:
		var prev := pos
		v.y -= G * h
		pos += v * h
		if pos.y < R:
			break
		var c := hoop_contact(pos, v, prev, side)
		pos = c["pos"]
		v = c["vel"]
		if float(c["rim_vn"]) < 0.0 or c["board"]:
			touched = true
		if c["through"]:
			return {"in": true, "touched": touched, "t": t}
		t += h
	return {"in": false, "touched": touched, "t": t}
