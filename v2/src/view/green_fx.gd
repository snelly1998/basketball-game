class_name GreenFx
extends Node3D
## The look of a green release, picked separately from the celebration
## (Player.Fx). Starts when the ball leaves the hand (`start`) and gets its
## big moment when the ball drops (`scored`). View only: the match picks the
## effect and sends it with the "green" event, so every machine shows the same.

const GREEN := Color(0.30, 1.0, 0.45)
const LIME := Color(0.70, 1.0, 0.30)
const MINT := Color(0.55, 1.0, 0.80)
const PALE := Color(0.85, 1.0, 0.88)

var rig: RigView
var shake := 0.0              # camera shake the main view adds
var focus := -1               # a player the camera should hold on (-1 none)

var _runs: Array = []         # one Dictionary per effect in progress
var _spark_tex: Texture2D
var _rng := RandomNumberGenerator.new()


func setup(r: RigView) -> void:
	rig = r
	_rng.seed = 7
	var g := Gradient.new()
	g.set_color(0, Color(1, 1, 1, 1))
	g.set_color(1, Color(1, 1, 1, 0))
	g.add_point(0.35, Color(1, 1, 1, 0.75))
	var gt := GradientTexture2D.new()
	gt.gradient = g
	gt.fill = GradientTexture2D.FILL_RADIAL
	gt.fill_from = Vector2(0.5, 0.5)
	gt.fill_to = Vector2(0.5, 0.0)
	gt.width = 64
	gt.height = 64
	_spark_tex = gt


func clear() -> void:
	for r in _runs:
		_free_run(r)
	_runs.clear()
	shake = 0.0
	focus = -1
	if rig != null:
		rig.lift.fill(0.0)


## The ball just left the hand on a green.
func start(by: int, fx: int) -> void:
	for r in _runs:
		if r["by"] == by:
			_free_run(r)
	_runs = _runs.filter(func(r): return r["by"] != by)
	var run := {"by": by, "fx": fx, "t": 0.0, "st": -1.0, "nodes": [], "parts": [], "bolts": [], "rockets": []}
	_runs.append(run)
	match fx:
		Player.Fx.FLAMES:
			_flames_begin(run)
		Player.Fx.ORBITAL:
			_orbital_begin(run)


## The green dropped through the net.
func scored(by: int) -> void:
	for r in _runs:
		if r["by"] == by and r["st"] < 0.0:
			r["st"] = 0.0
			focus = by
			match int(r["fx"]):
				Player.Fx.ASCEND:
					_ascend_begin(r)
				Player.Fx.ORBITAL:
					_orbital_strike(r)
				Player.Fx.FIREWORKS:
					_fireworks_begin(r)


func step(dt: float, alpha: float) -> void:
	shake = maxf(shake - dt * 2.2, 0.0)
	var any_focus := false
	for n in range(_runs.size() - 1, -1, -1):
		var r: Dictionary = _runs[n]
		r["t"] += dt
		if r["st"] >= 0.0:
			r["st"] += dt
			if r["st"] < 4.2:
				any_focus = true
		var done := false
		match int(r["fx"]):
			Player.Fx.CLASSIC:
				done = r["st"] > 1.0 or r["t"] > 6.0
			Player.Fx.ASCEND:
				done = _ascend(r, dt, alpha)
			Player.Fx.FLAMES:
				done = _flames(r, dt, alpha)
			Player.Fx.ORBITAL:
				done = _orbital(r, dt, alpha)
			Player.Fx.LIGHTNING:
				done = _lightning(r, dt, alpha)
			Player.Fx.FIREWORKS:
				done = _fireworks(r, dt, alpha)
		if done or r["t"] > 12.0:
			_free_run(r)
			_runs.remove_at(n)
	if not any_focus:
		focus = -1


func _free_run(r: Dictionary) -> void:
	for nd in r["nodes"]:
		if is_instance_valid(nd):
			nd.queue_free()
	r["nodes"].clear()
	if rig != null and int(r["fx"]) == Player.Fx.ASCEND:
		rig.lift[r["by"]] = 0.0


# ------------------------------------------------------------- helpers
func _add_mat(col: Color, a := 1.0) -> StandardMaterial3D:
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	mat.no_depth_test = false
	mat.albedo_color = Color(col.r, col.g, col.b, a)
	return mat


func _mesh(run: Dictionary, mesh: Mesh, mat: Material) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	mi.material_override = mat
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(mi)
	run["nodes"].append(mi)
	return mi


func _cyl(run: Dictionary, r: float, h: float, col: Color, a: float) -> MeshInstance3D:
	var cm := CylinderMesh.new()
	cm.top_radius = r
	cm.bottom_radius = r
	cm.height = h
	cm.radial_segments = 24
	cm.rings = 1
	cm.cap_top = false
	cm.cap_bottom = false
	return _mesh(run, cm, _add_mat(col, a))


func _ring(run: Dictionary, r: float, w: float, col: Color, a: float) -> MeshInstance3D:
	var tm := TorusMesh.new()
	tm.inner_radius = r - w
	tm.outer_radius = r
	tm.rings = 48
	tm.ring_segments = 6
	var mi := _mesh(run, tm, _add_mat(col, a))
	mi.scale = Vector3(1, 0.05, 1)
	return mi


func _light(run: Dictionary, col: Color, rng_m: float) -> OmniLight3D:
	var l := OmniLight3D.new()
	l.light_color = col
	l.omni_range = rng_m
	l.light_energy = 0.0
	l.shadow_enabled = false
	add_child(l)
	run["nodes"].append(l)
	return l


## Glowing sparks. `burst` makes them all come out at once.
func _sparks(run: Dictionary, amount: int, life: float, col_a: Color, col_b: Color, size: float, burst := false) -> CPUParticles3D:
	var p := CPUParticles3D.new()
	p.amount = amount
	p.lifetime = life
	p.one_shot = burst
	p.explosiveness = 1.0 if burst else 0.0
	p.local_coords = false
	var qm := QuadMesh.new()
	qm.size = Vector2(size, size)
	p.mesh = qm
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	mat.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
	mat.vertex_color_use_as_albedo = true
	mat.albedo_texture = _spark_tex
	p.material_override = mat
	var g := Gradient.new()
	g.set_color(0, col_a)
	g.set_color(1, Color(col_b.r, col_b.g, col_b.b, 0.0))
	p.color_ramp = g
	var c := Curve.new()
	c.add_point(Vector2(0, 1))
	c.add_point(Vector2(1, 0.2))
	p.scale_amount_curve = c
	p.emitting = false
	add_child(p)
	run["nodes"].append(p)
	run["parts"].append(p)
	return p


func _joint(by: int, n: int, alpha: float) -> Vector3:
	return rig.joint(by, n, alpha)


func _feet(by: int, alpha: float) -> Vector3:
	var p := _joint(by, Body.PELVIS, alpha)
	return Vector3(p.x, 0.0, p.z)


# ------------------------------------------------------------- ASCEND
## The shooter floats up inside a column of green light, then sets down.
func _ascend_begin(r: Dictionary) -> void:
	r["col"] = _cyl(r, 0.62, 1.0, GREEN, 0.0)
	r["core"] = _cyl(r, 0.24, 1.0, PALE, 0.0)
	r["disc"] = _ring(r, 0.9, 0.35, GREEN, 0.0)
	var sp := _sparks(r, 70, 1.3, PALE, GREEN, 0.10)
	sp.direction = Vector3.UP
	sp.spread = 12.0
	sp.initial_velocity_min = 1.2
	sp.initial_velocity_max = 2.6
	sp.gravity = Vector3(0, 0.6, 0)
	sp.emission_shape = CPUParticles3D.EMISSION_SHAPE_RING
	sp.emission_ring_axis = Vector3.UP
	sp.emission_ring_radius = 0.55
	sp.emission_ring_inner_radius = 0.2
	sp.emission_ring_height = 0.05
	sp.emitting = true
	r["sp"] = sp
	r["light"] = _light(r, GREEN, 5.0)


func _ascend(r: Dictionary, _dt: float, alpha: float) -> bool:
	var st: float = r["st"]
	if st < 0.0:
		return r["t"] > 6.0
	var by: int = r["by"]
	var up := MathX.smooth(MathX.remap01(st, 0.0, 0.8)) * (1.0 - MathX.smooth(MathX.remap01(st, 2.4, 3.0)))
	rig.lift[by] = up * (1.15 + 0.06 * sin(st * 3.4))
	rig.glow[by] = maxf(rig.glow[by], up)
	var base := _feet(by, alpha)
	var vis := MathX.smooth(MathX.remap01(st, 0.0, 0.3)) * (1.0 - MathX.smooth(MathX.remap01(st, 2.5, 3.1)))
	var h := 7.0
	for key in ["col", "core"]:
		var mi: MeshInstance3D = r[key]
		mi.position = base + Vector3.UP * h * 0.5
		mi.scale = Vector3(1, h, 1)
		var mat: StandardMaterial3D = mi.material_override
		mat.albedo_color.a = vis * (0.20 if key == "col" else 0.30) * (0.85 + 0.15 * sin(st * 9.0))
	var disc: MeshInstance3D = r["disc"]
	disc.position = base + Vector3.UP * 0.02
	disc.rotation.y = st * 1.5
	(disc.material_override as StandardMaterial3D).albedo_color.a = vis * 0.8
	var sp: CPUParticles3D = r["sp"]
	sp.position = base
	sp.emitting = st < 2.6
	var l: OmniLight3D = r["light"]
	l.position = base + Vector3.UP * (1.2 + rig.lift[by])
	l.light_energy = 1.8 * vis
	return st > 4.2


# ------------------------------------------------------------- FLAMES
const FLAME_JOINTS := [Body.HEAD, Body.CHEST, Body.SPINE, Body.PELVIS, Body.HA_L, Body.HA_R, Body.EL_L, Body.EL_R, Body.KN_L, Body.KN_R, Body.AN_L, Body.AN_R]


## Green fire licks up off the whole body from the release until it cools.
func _flames_begin(r: Dictionary) -> void:
	var list: Array = []
	for n in FLAME_JOINTS:
		var big: bool = n == Body.CHEST or n == Body.SPINE or n == Body.HEAD or n == Body.PELVIS
		var f := _sparks(r, 34 if big else 18, 0.45 if big else 0.36, Color(0.92, 1.0, 0.55), Color(0.05, 0.85, 0.25), 0.34 if big else 0.22)
		f.direction = Vector3.UP
		f.spread = 18.0
		f.initial_velocity_min = 0.4
		f.initial_velocity_max = 1.1
		f.gravity = Vector3(0, 3.4, 0)
		f.emission_shape = CPUParticles3D.EMISSION_SHAPE_SPHERE
		f.emission_sphere_radius = 0.09 if big else 0.05
		f.emitting = true
		list.append(f)
	r["flames"] = list
	r["light"] = _light(r, Color(0.35, 1.0, 0.4), 4.0)
	r["scorch"] = _ring(r, 0.75, 0.5, GREEN, 0.0)


func _flames(r: Dictionary, _dt: float, alpha: float) -> bool:
	var by: int = r["by"]
	var t: float = r["t"]
	var st: float = r["st"]
	var on := st < 0.0 and t < 6.0 or st >= 0.0 and st < 2.9
	var k := MathX.smooth(MathX.remap01(t, 0.0, 0.25))
	if st >= 0.0:
		k *= 1.0 - MathX.smooth(MathX.remap01(st, 2.3, 2.9))
	var list: Array = r["flames"]
	for i in list.size():
		var f: CPUParticles3D = list[i]
		f.position = _joint(by, FLAME_JOINTS[i], alpha)
		f.emitting = on
		# the fire roars up when the ball drops
		var boost := 1.0 + (0.8 * (1.0 - MathX.remap01(st, 0.0, 1.2)) if st >= 0.0 else 0.0)
		f.initial_velocity_max = 1.1 * boost
		f.gravity = Vector3(0, 3.4 * boost, 0)
	rig.glow[by] = maxf(rig.glow[by], 0.55 * k)
	var l: OmniLight3D = r["light"]
	l.position = _joint(by, Body.CHEST, alpha)
	l.light_energy = k * (1.6 + 0.6 * sin(t * 23.0) + 0.4 * sin(t * 37.0))
	var sc: MeshInstance3D = r["scorch"]
	sc.position = _feet(by, alpha) + Vector3.UP * 0.02
	(sc.material_override as StandardMaterial3D).albedo_color.a = 0.35 * k * (0.8 + 0.2 * sin(t * 15.0))
	return not on and (st > 4.4 or t > 7.0)


# ------------------------------------------------------------- ORBITAL
## A targeting ring locks on at the release; when the ball drops a beam
## comes down from the sky onto the shooter.
func _orbital_begin(r: Dictionary) -> void:
	r["ret_a"] = _ring(r, 1.6, 0.07, GREEN, 0.0)
	r["ret_b"] = _ring(r, 1.1, 0.04, LIME, 0.0)
	var ticks: Array = []
	for i in 4:
		var bm := BoxMesh.new()
		bm.size = Vector3(0.5, 0.01, 0.05)
		var mi := _mesh(r, bm, _add_mat(GREEN, 0.0))
		ticks.append(mi)
	r["ticks"] = ticks


func _orbital_strike(r: Dictionary) -> void:
	r["beam"] = _cyl(r, 1.0, 1.0, GREEN, 0.0)
	r["beam_core"] = _cyl(r, 1.0, 1.0, PALE, 0.0)
	r["wave"] = _ring(r, 1.0, 0.12, GREEN, 0.0)
	r["wave2"] = _ring(r, 1.0, 0.06, PALE, 0.0)
	var d := _sparks(r, 110, 1.1, PALE, GREEN, 0.14, true)
	d.direction = Vector3.UP
	d.spread = 70.0
	d.initial_velocity_min = 3.0
	d.initial_velocity_max = 7.5
	d.gravity = Vector3(0, -9.0, 0)
	d.emission_shape = CPUParticles3D.EMISSION_SHAPE_RING
	d.emission_ring_axis = Vector3.UP
	d.emission_ring_radius = 0.9
	d.emission_ring_inner_radius = 0.3
	d.emission_ring_height = 0.05
	r["debris"] = d
	r["light"] = _light(r, GREEN, 9.0)
	r["hit"] = false


func _orbital(r: Dictionary, _dt: float, alpha: float) -> bool:
	var by: int = r["by"]
	var t: float = r["t"]
	var st: float = r["st"]
	var base := _feet(by, alpha)
	# the lock-on: rings spin and close in until the strike
	var lock := MathX.smooth(MathX.remap01(t, 0.0, 0.9))
	var ret_vis := MathX.smooth(MathX.remap01(t, 0.0, 0.2))
	if st >= 0.0:
		ret_vis *= 1.0 - MathX.smooth(MathX.remap01(st, 0.4, 0.8))
	var blink := 0.75 + 0.25 * signf(sin(t * 18.0))
	for key in ["ret_a", "ret_b"]:
		var mi: MeshInstance3D = r[key]
		var sc := lerpf(1.6, 0.75, lock) if key == "ret_a" else lerpf(1.9, 0.9, lock)
		mi.position = base + Vector3.UP * 0.03
		mi.scale = Vector3(sc, 0.05, sc)
		mi.rotation.y = t * (2.0 if key == "ret_a" else -3.0)
		(mi.material_override as StandardMaterial3D).albedo_color.a = 0.85 * ret_vis * blink
	var ticks: Array = r["ticks"]
	for i in ticks.size():
		var mi2: MeshInstance3D = ticks[i]
		var ang := TAU * i / 4.0 + t * 2.0
		var rad := lerpf(2.2, 1.05, lock)
		mi2.position = base + Vector3(cos(ang) * rad, 0.03, sin(ang) * rad)
		mi2.rotation.y = -ang
		(mi2.material_override as StandardMaterial3D).albedo_color.a = 0.9 * ret_vis * blink
	if st < 0.0:
		return t > 6.0
	if not r["hit"]:
		r["hit"] = true
		var d: CPUParticles3D = r["debris"]
		d.position = base
		d.restart()
		d.emitting = true
		shake = 1.0
		rig.glow[by] = 1.0
	# the beam slams in fast, then thins out
	var w := MathX.smooth(MathX.remap01(st, 0.0, 0.07)) * (1.0 - MathX.smooth(MathX.remap01(st, 0.35, 1.5)))
	var h := 60.0
	var beam: MeshInstance3D = r["beam"]
	var core: MeshInstance3D = r["beam_core"]
	var drop := 1.0 - MathX.smooth(MathX.remap01(st, 0.0, 0.06))
	for mi3 in [beam, core]:
		var rad2 := (1.05 if mi3 == beam else 0.38) * w * (1.0 + 0.06 * sin(st * 40.0))
		mi3.position = base + Vector3.UP * (h * 0.5 + drop * h)
		mi3.scale = Vector3(maxf(rad2, 0.001), h, maxf(rad2, 0.001))
		(mi3.material_override as StandardMaterial3D).albedo_color.a = (0.45 if mi3 == beam else 0.9) * minf(w * 1.5, 1.0)
	for key in ["wave", "wave2"]:
		var wv: MeshInstance3D = r[key]
		var u := MathX.remap01(st - (0.0 if key == "wave" else 0.12), 0.0, 0.8)
		var rr := lerpf(0.4, 5.0, MathX.smooth(u))
		wv.position = base + Vector3.UP * 0.04
		wv.scale = Vector3(rr, 0.05, rr)
		(wv.material_override as StandardMaterial3D).albedo_color.a = 0.9 * (1.0 - u) if u > 0.0 else 0.0
	var l: OmniLight3D = r["light"]
	l.position = base + Vector3.UP * 1.5
	l.light_energy = 3.5 * w
	return st > 2.6


# ------------------------------------------------------------- LIGHTNING
## Bolts crack down around the shooter as the ball drops.
const BOLT_AT := [0.0, 0.22, 0.45, 0.75, 1.05, 1.35]


func _lightning(r: Dictionary, dt: float, alpha: float) -> bool:
	var by: int = r["by"]
	var st: float = r["st"]
	if st < 0.0:
		return r["t"] > 6.0
	if not r.has("light"):
		r["light"] = _light(r, Color(0.5, 1.0, 0.6), 10.0)
		r["next"] = 0
		r["flash"] = 0.0
	var base := _feet(by, alpha)
	var nx: int = r["next"]
	if nx < BOLT_AT.size() and st >= BOLT_AT[nx]:
		r["next"] = nx + 1
		var tgt := base + Vector3.UP * 0.02
		if nx > 0:
			var a := _rng.randf() * TAU
			tgt = base + Vector3(cos(a), 0.0, sin(a)) * _rng.randf_range(0.8, 1.8)
		else:
			tgt = _joint(by, Body.HEAD, alpha) + Vector3.UP * 0.12
		_bolt(r, tgt)
		r["flash"] = 1.0
		shake = maxf(shake, 0.45)
		rig.glow[by] = 1.0
		var sp := _sparks(r, 36, 0.55, PALE, GREEN, 0.10, true)
		sp.direction = Vector3.UP
		sp.spread = 80.0
		sp.initial_velocity_min = 1.5
		sp.initial_velocity_max = 4.0
		sp.gravity = Vector3(0, -8.0, 0)
		sp.position = Vector3(tgt.x, maxf(tgt.y - 0.1, 0.02), tgt.z)
		sp.emitting = true
	r["flash"] = maxf(r["flash"] - dt * 5.0, 0.0)
	var bolts: Array = r["bolts"]
	for i in range(bolts.size() - 1, -1, -1):
		var b: Dictionary = bolts[i]
		b["t"] += dt
		var life := 0.26
		var a2: float = 1.0 - b["t"] / life
		var flick := 1.0 if int(b["t"] * 40.0) % 3 != 1 else 0.35
		for mi in b["segs"]:
			(mi.material_override as StandardMaterial3D).albedo_color.a = maxf(a2, 0.0) * flick * float(mi.get_meta("a"))
		if b["t"] > life:
			for mi in b["segs"]:
				mi.queue_free()
			bolts.remove_at(i)
	var l: OmniLight3D = r["light"]
	l.position = base + Vector3.UP * 3.0
	l.light_energy = 4.0 * r["flash"]
	return st > 2.4 and bolts.is_empty()


func _bolt(r: Dictionary, to: Vector3) -> void:
	var from := to + Vector3(_rng.randf_range(-2.5, 2.5), 16.0, _rng.randf_range(-1.5, 1.5))
	var pts: Array[Vector3] = [from]
	var n := 11
	for i in range(1, n):
		var u := float(i) / n
		var p := from.lerp(to, u)
		var j := 0.55 * (1.0 - u * 0.6)
		p += Vector3(_rng.randf_range(-j, j), 0.0, _rng.randf_range(-j, j))
		pts.append(p)
	pts.append(to)
	var segs: Array = []
	_bolt_line(r, pts, segs, 1.0)
	# one or two forks off the main bolt
	for k in 2:
		var at := _rng.randi_range(2, n - 4)
		var fp: Array[Vector3] = [pts[at]]
		var dir := (pts[at + 1] - pts[at]).normalized()
		dir = (dir + Vector3(_rng.randf_range(-0.9, 0.9), -0.2, _rng.randf_range(-0.9, 0.9))).normalized()
		for i in 4:
			fp.append(fp[-1] + dir * _rng.randf_range(0.6, 1.1) + Vector3(_rng.randf_range(-0.25, 0.25), 0, _rng.randf_range(-0.25, 0.25)))
		_bolt_line(r, fp, segs, 0.55)
	r["bolts"].append({"t": 0.0, "segs": segs})


func _bolt_line(r: Dictionary, pts: Array[Vector3], segs: Array, k: float) -> void:
	for i in pts.size() - 1:
		for layer in 2:
			var rad := (0.035 if layer == 0 else 0.14) * k
			var cm := CylinderMesh.new()
			cm.top_radius = 1.0
			cm.bottom_radius = 1.0
			cm.height = 1.0
			cm.radial_segments = 6
			cm.rings = 1
			var mi := MeshInstance3D.new()
			mi.mesh = cm
			mi.material_override = _add_mat(PALE if layer == 0 else GREEN, 1.0)
			mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			mi.set_meta("a", 1.0 if layer == 0 else 0.45)
			add_child(mi)
			r["nodes"].append(mi)
			mi.transform = _seg_xf(pts[i], pts[i + 1], rad)
			segs.append(mi)


func _seg_xf(p0: Vector3, p1: Vector3, rad: float) -> Transform3D:
	var d := p1 - p0
	var l := maxf(d.length(), 1e-4)
	var y := d / l
	var x := y.cross(Vector3.UP)
	if x.length_squared() < 1e-6:
		x = y.cross(Vector3.RIGHT)
	x = x.normalized()
	var z := x.cross(y)
	return Transform3D(Basis(x * rad, y * l, z * rad), (p0 + p1) * 0.5)


# ------------------------------------------------------------- FIREWORKS
## Rockets go up around the shooter and burst green over his head.
func _fireworks_begin(r: Dictionary) -> void:
	var cols := [GREEN, LIME, MINT, PALE, GREEN]
	var offs := [Vector3(-1.6, 0, -1.2), Vector3(1.7, 0, -1.4), Vector3(-0.6, 0, -2.2), Vector3(0.9, 0, -2.6), Vector3(0.0, 0, -1.8)]
	for i in 5:
		var trail := _sparks(r, 30, 0.35, PALE, cols[i], 0.09)
		trail.direction = Vector3.DOWN
		trail.spread = 10.0
		trail.initial_velocity_min = 0.3
		trail.initial_velocity_max = 0.8
		trail.gravity = Vector3(0, -1.0, 0)
		var burst := _sparks(r, 110, 1.4, cols[i].lerp(PALE, 0.4), cols[i], 0.2, true)
		burst.direction = Vector3.UP
		burst.spread = 180.0
		burst.initial_velocity_min = 2.6
		burst.initial_velocity_max = 3.3
		burst.gravity = Vector3(0, -2.2, 0)
		burst.damping_min = 1.5
		burst.damping_max = 2.0
		var l := _light(r, cols[i], 8.0)
		r["rockets"].append({"at": 0.05 + i * 0.28, "off": offs[i], "h": 3.3 + 0.45 * (i % 3), "trail": trail, "burst": burst, "light": l, "pop": false, "fl": 0.0})


func _fireworks(r: Dictionary, dt: float, alpha: float) -> bool:
	var st: float = r["st"]
	if st < 0.0:
		return r["t"] > 6.0
	var by: int = r["by"]
	var base := _feet(by, alpha)
	var rise := 0.75
	for k in r["rockets"]:
		var u: float = (st - k["at"]) / rise
		var trail: CPUParticles3D = k["trail"]
		var top: Vector3 = base + k["off"] + Vector3.UP * k["h"]
		if u > 0.0 and u < 1.0:
			trail.emitting = true
			var e := 1.0 - (1.0 - u) * (1.0 - u)
			trail.position = base + k["off"] + Vector3.UP * (0.2 + (k["h"] - 0.2) * e) + Vector3(sin(u * 20.0) * 0.04, 0, 0)
		else:
			trail.emitting = false
		var l: OmniLight3D = k["light"]
		if u >= 1.0 and not k["pop"]:
			k["pop"] = true
			k["fl"] = 1.0
			var b: CPUParticles3D = k["burst"]
			b.position = top
			b.restart()
			b.emitting = true
			shake = maxf(shake, 0.25)
			rig.glow[by] = maxf(rig.glow[by], 0.8)
		k["fl"] = maxf(k["fl"] - dt * 2.5, 0.0)
		l.position = top
		l.light_energy = 3.0 * k["fl"]
	return st > 4.0
