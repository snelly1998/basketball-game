class_name RigView
extends Node3D
## Draws every stick figure from the simulation's joints with two
## multimeshes (limbs and joints), blending between the last two ticks.

const LIMB_R := 0.047
const TORSO_R := 0.072

var bodies: Array[Body] = []
var colors: Array[Color] = []       # limbs
var accents: Array[Color] = []      # trunk and shoes
var _prev: Array[PackedVector3Array] = []
var _cur: Array[PackedVector3Array] = []
var _cyl := MultiMesh.new()
var _sph := MultiMesh.new()
var _n_bones := 0
var _n_sph := 0
var glow: Array[float] = []          # 0..1: a green release lights the player up
const GLOW_COL := Color(0.35, 1.0, 0.5)
var lift: Array[float] = []          # metres: a green effect floats the player up (drawing only)


func setup(b: Array[Body], limb_cols: Array[Color], accent_cols: Array[Color]) -> void:
	bodies = b
	colors = limb_cols
	accents = accent_cols
	_n_bones = Body.BONES.size()
	_n_sph = Body.COUNT
	var cm := CylinderMesh.new()
	cm.top_radius = 1.0
	cm.bottom_radius = 1.0
	cm.height = 1.0
	cm.radial_segments = 12
	cm.rings = 1
	var sm := SphereMesh.new()
	sm.radius = 1.0
	sm.height = 2.0
	sm.radial_segments = 16
	sm.rings = 8
	var mat := StandardMaterial3D.new()
	mat.vertex_color_use_as_albedo = true
	mat.roughness = 0.55
	for pair in [[_cyl, cm], [_sph, sm]]:
		var mm: MultiMesh = pair[0]
		mm.transform_format = MultiMesh.TRANSFORM_3D
		mm.use_colors = true
		mm.mesh = pair[1]
		var mi := MultiMeshInstance3D.new()
		mi.multimesh = mm
		mi.material_override = mat
		mi.extra_cull_margin = 100.0
		add_child(mi)
	_cyl.instance_count = bodies.size() * _n_bones
	_sph.instance_count = bodies.size() * _n_sph
	_prev.clear()
	_cur.clear()
	glow.clear()
	glow.resize(bodies.size())
	glow.fill(0.0)
	lift.clear()
	lift.resize(bodies.size())
	lift.fill(0.0)
	for body in bodies:
		_prev.append(body.j.duplicate())
		_cur.append(body.j.duplicate())


## Call once after every simulation tick.
func snapshot(teleported := false) -> void:
	for i in bodies.size():
		_prev[i] = _cur[i]
		_cur[i] = bodies[i].j.duplicate()
		if teleported or _prev[i][0].distance_squared_to(_cur[i][0]) > 1.0:
			_prev[i] = _cur[i]


func draw(alpha: float) -> void:
	var jt := PackedVector3Array()
	jt.resize(Body.COUNT)
	for i in bodies.size():
		var b := bodies[i]
		var a := _prev[i]
		var c := _cur[i]
		var up := Vector3.UP * lift[i]
		for n in Body.COUNT:
			jt[n] = a[n].lerp(c[n], alpha) + up
		var s := b.s
		var gl := glow[i]
		var lr := LIMB_R * (0.55 + 0.45 * s)
		for n in _n_bones:
			var bone: Array = Body.BONES[n]
			var p0 := jt[bone[0]]
			var p1 := jt[bone[1]]
			var rad := lr
			var col := colors[i]
			if n < 5:
				rad = TORSO_R * s if n < 2 else lr * 1.15
				col = accents[i]
			if n == 2:
				col = colors[i]
				rad = lr
			if n == 11 or n == 14:
				col = accents[i]
				rad = lr * 1.12
			_cyl.set_instance_transform(i * _n_bones + n, _bone_xf(p0, p1, rad))
			_cyl.set_instance_color(i * _n_bones + n, col.lerp(GLOW_COL, gl) if gl > 0.0 else col)
		for n in Body.COUNT:
			var rad2 := lr
			var col2 := colors[i]
			match n:
				Body.HEAD:
					rad2 = b.head_r
				Body.PELVIS, Body.SPINE, Body.CHEST:
					rad2 = TORSO_R * s
					col2 = accents[i]
				Body.SH_L, Body.SH_R, Body.HIP_L, Body.HIP_R:
					rad2 = lr * 1.15
					col2 = accents[i]
				Body.HA_L, Body.HA_R:
					rad2 = lr * 1.25
				Body.TOE_L, Body.TOE_R, Body.AN_L, Body.AN_R:
					rad2 = lr * 1.12
					col2 = accents[i] if (n == Body.TOE_L or n == Body.TOE_R) else colors[i]
			_sph.set_instance_transform(i * _n_sph + n, Transform3D(Basis.from_scale(Vector3(rad2, rad2, rad2)), jt[n]))
			_sph.set_instance_color(i * _n_sph + n, col2.lerp(GLOW_COL, gl) if gl > 0.0 else col2)


func fade_glow(dt: float) -> void:
	for i in glow.size():
		glow[i] = maxf(glow[i] - dt * 0.9, 0.0)


func _bone_xf(p0: Vector3, p1: Vector3, rad: float) -> Transform3D:
	var d := p1 - p0
	var l := d.length()
	if l < 1e-5:
		return Transform3D(Basis.from_scale(Vector3(rad, 1e-4, rad)), p0)
	var y := d / l
	var x := y.cross(Vector3.UP)
	if x.length_squared() < 1e-6:
		x = y.cross(Vector3.RIGHT)
	x = x.normalized()
	var z := x.cross(y)
	return Transform3D(Basis(x * rad, y * l, z * rad), (p0 + p1) * 0.5)


## Interpolated joint of a player (for the camera and markers).
func joint(i: int, n: int, alpha: float) -> Vector3:
	return _prev[i][n].lerp(_cur[i][n], alpha) + Vector3.UP * lift[i]
