extends Node3D
## NBA-sized court, hoops, nets and a simple arena, all generated in code.
## The court runs along X (baselines at +/-HALF_L), sidelines at +/-HALF_W.

const LENGTH := 28.65
const WIDTH := 15.24
const HALF_L := LENGTH * 0.5
const HALF_W := WIDTH * 0.5
const RIM_H := 3.05
const RIM_R := 0.2286
const RIM_X := HALF_L - 1.575          # rim centre distance from mid court
const BOARD_X := HALF_L - 1.22         # front face of the backboard
const BOARD_HALF_W := 0.915
const BOARD_BOTTOM := 2.90
const BOARD_TOP := 3.97
const THREE_R := 7.24
const THREE_CORNER_Z := 6.71
const LANE_HALF_W := 2.44
const LANE_LEN := 5.79

const PPM := 40.0       # floor texture pixels per metre
const APRON := 2.5      # floor margin outside the lines

var _nets := {}         # side -> MeshInstance3D
var _swish_t := {-1: 9.0, 1: 9.0}


static func hoop_pos(side: int) -> Vector3:
	return Vector3(RIM_X * side, RIM_H, 0.0)


func _ready() -> void:
	_build_floor()
	for side in [-1, 1]:
		_build_hoop(side)
	_build_arena()


func swish(side: int) -> void:
	_swish_t[side] = 0.0


func _process(delta: float) -> void:
	for side in _nets:
		_swish_t[side] += delta
		var t: float = _swish_t[side]
		var net: MeshInstance3D = _nets[side]
		var k := exp(-t * 4.0)
		net.scale = Vector3(1.0 - 0.12 * k * absf(sin(t * 14.0)), 1.0 + 0.3 * k * sin(t * 11.0), 1.0 - 0.12 * k * absf(sin(t * 14.0)))


# ---------------------------------------------------------------- floor

func _px(x: float, z: float) -> Vector2i:
	return Vector2i(int((x + HALF_L + APRON) * PPM), int((z + HALF_W + APRON) * PPM))


func _line(img: Image, x0: float, z0: float, x1: float, z1: float, col: Color) -> void:
	var a := _px(minf(x0, x1), minf(z0, z1))
	var b := _px(maxf(x0, x1), maxf(z0, z1))
	var t := 2
	img.fill_rect(Rect2i(a.x - 1, a.y - 1, maxi(b.x - a.x, 0) + t, maxi(b.y - a.y, 0) + t), col)


func _arc(img: Image, cx: float, cz: float, r: float, a0: float, a1: float, col: Color) -> void:
	var steps := int(r * PPM * absf(a1 - a0) * 1.5) + 8
	for i in steps + 1:
		var a := lerpf(a0, a1, float(i) / steps)
		var p := _px(cx + cos(a) * r, cz + sin(a) * r)
		img.fill_rect(Rect2i(p.x - 1, p.y - 1, 3, 3), col)


func _build_floor() -> void:
	var w := int((LENGTH + APRON * 2.0) * PPM)
	var h := int((WIDTH + APRON * 2.0) * PPM)
	var img := Image.create(w, h, false, Image.FORMAT_RGB8)
	img.fill(Color(0.13, 0.16, 0.22))

	# maple planks running the length of the court
	var rng := RandomNumberGenerator.new()
	rng.seed = 23
	var wood := Color(0.80, 0.60, 0.38)
	var row_h := 4
	var top := _px(-HALF_L, -HALF_W)
	var bot := _px(HALF_L, HALF_W)
	var y := top.y
	while y < bot.y:
		var x := top.x
		while x < bot.x:
			var seg := int(rng.randf_range(1.2, 3.6) * PPM)
			var shade := rng.randf_range(-0.05, 0.05)
			var c := Color(wood.r + shade, wood.g + shade * 0.9, wood.b + shade * 0.7)
			img.fill_rect(Rect2i(x, y, mini(seg, bot.x - x), mini(row_h, bot.y - y)), c)
			x += seg
		y += row_h

	var paint := Color(0.16, 0.30, 0.62)
	var line := Color(0.97, 0.97, 0.95)
	for side in [-1, 1]:
		var base := HALF_L * float(side)
		var ft := (HALF_L - LANE_LEN) * float(side)
		var a := _px(minf(base, ft), -LANE_HALF_W)
		var b := _px(maxf(base, ft), LANE_HALF_W)
		img.fill_rect(Rect2i(a.x, a.y, b.x - a.x, b.y - a.y), paint)
	# centre circle fill
	for i in 80:
		var r := 1.83 * float(i) / 80.0
		_arc(img, 0.0, 0.0, r, 0.0, TAU, paint)

	# boundary and half court
	_line(img, -HALF_L, -HALF_W, HALF_L, -HALF_W, line)
	_line(img, -HALF_L, HALF_W, HALF_L, HALF_W, line)
	_line(img, -HALF_L, -HALF_W, -HALF_L, HALF_W, line)
	_line(img, HALF_L, -HALF_W, HALF_L, HALF_W, line)
	_line(img, 0.0, -HALF_W, 0.0, HALF_W, line)
	_arc(img, 0.0, 0.0, 1.83, 0.0, TAU, line)
	_arc(img, 0.0, 0.0, 0.61, 0.0, TAU, line)

	for side in [-1, 1]:
		var s := float(side)
		var base := HALF_L * s
		var ft := (HALF_L - LANE_LEN) * s
		var hx := RIM_X * s
		# lane
		_line(img, base, -LANE_HALF_W, ft, -LANE_HALF_W, line)
		_line(img, base, LANE_HALF_W, ft, LANE_HALF_W, line)
		_line(img, ft, -LANE_HALF_W, ft, LANE_HALF_W, line)
		# free throw circle (faces mid court)
		var mid := PI if side > 0 else 0.0
		_arc(img, ft, 0.0, 1.83, mid - PI * 0.5, mid + PI * 0.5, line)
		# three point line: straight corners then the arc
		var dx := sqrt(THREE_R * THREE_R - THREE_CORNER_Z * THREE_CORNER_Z)
		var brk := hx - dx * s
		_line(img, base, -THREE_CORNER_Z, brk, -THREE_CORNER_Z, line)
		_line(img, base, THREE_CORNER_Z, brk, THREE_CORNER_Z, line)
		var half_ang := asin(THREE_CORNER_Z / THREE_R)
		_arc(img, hx, 0.0, THREE_R, mid - half_ang, mid + half_ang, line)
		# restricted area
		_arc(img, hx, 0.0, 1.22, mid - PI * 0.5, mid + PI * 0.5, line)

	img.generate_mipmaps()
	var tex := ImageTexture.create_from_image(img)
	var mat := StandardMaterial3D.new()
	mat.albedo_texture = tex
	mat.roughness = 0.32
	mat.metallic_specular = 0.6
	mat.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
	var plane := PlaneMesh.new()
	plane.size = Vector2(LENGTH + APRON * 2.0, WIDTH + APRON * 2.0)
	var floor_mi := MeshInstance3D.new()
	floor_mi.mesh = plane
	floor_mi.material_override = mat
	add_child(floor_mi)


# ---------------------------------------------------------------- hoops

func _mat(c: Color, rough := 0.6, metal := 0.0) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = c
	m.roughness = rough
	m.metallic = metal
	return m


func _box(size: Vector3, pos: Vector3, mat: Material) -> MeshInstance3D:
	var bm := BoxMesh.new()
	bm.size = size
	var mi := MeshInstance3D.new()
	mi.mesh = bm
	mi.material_override = mat
	mi.position = pos
	add_child(mi)
	return mi


func _build_hoop(side: int) -> void:
	var s := float(side)
	var steel := _mat(Color(0.15, 0.17, 0.2), 0.4, 0.6)
	var pad := _mat(Color(0.10, 0.22, 0.48), 0.8)
	# stanchion behind the baseline, arm out to the board
	_box(Vector3(0.9, 1.2, 1.4), Vector3((HALF_L + 1.6) * s, 0.6, 0.0), pad)
	_box(Vector3(0.22, 3.4, 0.22), Vector3((HALF_L + 1.6) * s, 2.3, 0.0), steel)
	_box(Vector3(2.5, 0.18, 0.18), Vector3((HALF_L + 0.45) * s, 3.55, 0.0), steel)

	# glass backboard with the shooter's square
	var glass := StandardMaterial3D.new()
	glass.albedo_color = Color(0.85, 0.92, 1.0, 0.28)
	glass.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	glass.roughness = 0.05
	glass.metallic_specular = 1.0
	var bh := BOARD_TOP - BOARD_BOTTOM
	_box(Vector3(0.04, bh, BOARD_HALF_W * 2.0), Vector3((BOARD_X + 0.02) * s, BOARD_BOTTOM + bh * 0.5, 0.0), glass)
	var trim := _mat(Color(0.95, 0.95, 0.95), 0.5)
	var fx := (BOARD_X + 0.005) * s
	_box(Vector3(0.02, 0.05, BOARD_HALF_W * 2.0), Vector3(fx, BOARD_TOP - 0.025, 0.0), trim)
	_box(Vector3(0.02, 0.05, BOARD_HALF_W * 2.0), Vector3(fx, BOARD_BOTTOM + 0.025, 0.0), trim)
	_box(Vector3(0.02, bh, 0.05), Vector3(fx, BOARD_BOTTOM + bh * 0.5, BOARD_HALF_W - 0.025), trim)
	_box(Vector3(0.02, bh, 0.05), Vector3(fx, BOARD_BOTTOM + bh * 0.5, -BOARD_HALF_W + 0.025), trim)
	var sq_b := RIM_H + 0.15
	_box(Vector3(0.02, 0.45, 0.05), Vector3(fx, sq_b + 0.225, 0.3), trim)
	_box(Vector3(0.02, 0.45, 0.05), Vector3(fx, sq_b + 0.225, -0.3), trim)
	_box(Vector3(0.02, 0.05, 0.6), Vector3(fx, sq_b + 0.45, 0.0), trim)
	_box(Vector3(0.02, 0.05, 0.6), Vector3(fx, sq_b, 0.0), trim)

	# rim
	var orange := _mat(Color(1.0, 0.36, 0.08), 0.35, 0.4)
	var torus := TorusMesh.new()
	torus.inner_radius = RIM_R - 0.01
	torus.outer_radius = RIM_R + 0.01
	torus.rings = 32
	torus.ring_segments = 8
	var rim := MeshInstance3D.new()
	rim.mesh = torus
	rim.material_override = orange
	rim.position = hoop_pos(side)
	add_child(rim)
	_box(Vector3(BOARD_X - RIM_X - RIM_R, 0.03, 0.08), Vector3((RIM_X + RIM_R + (BOARD_X - RIM_X - RIM_R) * 0.5) * s, RIM_H, 0.0), orange)

	# net: a lattice of lines that bounces on a make
	var net := MeshInstance3D.new()
	net.mesh = _make_net()
	var nm := StandardMaterial3D.new()
	nm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	nm.albedo_color = Color(0.95, 0.95, 0.95)
	net.material_override = nm
	net.position = hoop_pos(side)
	add_child(net)
	_nets[side] = net


func _make_net() -> ArrayMesh:
	var rings := 5
	var segs := 14
	var depth := 0.44
	var pts: Array = []
	for r in rings + 1:
		var t := float(r) / rings
		var rad := lerpf(RIM_R, 0.13, t)
		var row := PackedVector3Array()
		for i in segs:
			var a := TAU * (float(i) + 0.5 * (r % 2)) / segs
			row.append(Vector3(cos(a) * rad, -depth * t, sin(a) * rad))
		pts.append(row)
	var verts := PackedVector3Array()
	for r in rings:
		var cur: PackedVector3Array = pts[r]
		var nxt: PackedVector3Array = pts[r + 1]
		for i in segs:
			var j := i if r % 2 == 0 else (i + segs - 1) % segs
			verts.append(cur[i]); verts.append(nxt[j])
			verts.append(cur[i]); verts.append(nxt[(j + 1) % segs])
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = verts
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_LINES, arrays)
	return mesh


# ---------------------------------------------------------------- arena

## Muted shirt colours so the crowd sits back and the players read first.
static func _fan_color(palette: Array, rng: RandomNumberGenerator) -> Color:
	var c: Color = palette[rng.randi() % palette.size()]
	return c.lerp(Color(0.12, 0.13, 0.17), 0.55) * rng.randf_range(0.7, 1.0)

func _build_arena() -> void:
	var tier_mat := _mat(Color(0.07, 0.08, 0.11), 0.9)
	var rows := 9
	var gap := 3.2
	var crowd_xf: Array[Transform3D] = []
	var crowd_col: Array[Color] = []
	var rng := RandomNumberGenerator.new()
	rng.seed = 5
	var palette := [Color(0.9, 0.9, 0.9), Color(0.2, 0.4, 0.9), Color(0.85, 0.2, 0.2), Color(0.95, 0.75, 0.2), Color(0.15, 0.15, 0.18), Color(0.4, 0.8, 0.5)]
	for r in rows:
		var out := gap + r * 0.85
		var hgt := 0.45 + r * 0.5
		# long sides
		for zs in [-1.0, 1.0]:
			_box(Vector3(LENGTH + out * 2.0, hgt, 0.85), Vector3(0.0, hgt * 0.5, zs * (HALF_W + out)), tier_mat)
			var n := int((LENGTH + out * 2.0) / 0.6)
			for i in n:
				if rng.randf() < 0.12:
					continue
				var x := -(LENGTH * 0.5 + out) + (i + 0.5) * 0.6
				crowd_xf.append(Transform3D(Basis().rotated(Vector3.UP, rng.randf_range(-0.2, 0.2)), Vector3(x, hgt + 0.3, zs * (HALF_W + out))))
				crowd_col.append(_fan_color(palette, rng))
		# ends
		for xs in [-1.0, 1.0]:
			_box(Vector3(0.85, hgt, WIDTH + out * 2.0), Vector3(xs * (HALF_L + out + 1.5), hgt * 0.5, 0.0), tier_mat)
			var n2 := int((WIDTH + out * 2.0) / 0.6)
			for i in n2:
				if rng.randf() < 0.12:
					continue
				var z := -(WIDTH * 0.5 + out) + (i + 0.5) * 0.6
				crowd_xf.append(Transform3D(Basis(), Vector3(xs * (HALF_L + out + 1.5), hgt + 0.3, z)))
				crowd_col.append(_fan_color(palette, rng))

	var fan := BoxMesh.new()
	fan.size = Vector3(0.4, 0.6, 0.35)
	var fm := StandardMaterial3D.new()
	fm.vertex_color_use_as_albedo = true
	fm.roughness = 0.9
	fan.material = fm
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_colors = true
	mm.mesh = fan
	mm.instance_count = crowd_xf.size()
	for i in crowd_xf.size():
		mm.set_instance_transform(i, crowd_xf[i])
		mm.set_instance_color(i, crowd_col[i])
	var mmi := MultiMeshInstance3D.new()
	mmi.multimesh = mm
	add_child(mmi)

	# scorer's table and benches on the near sideline
	_box(Vector3(6.0, 0.8, 0.7), Vector3(0.0, 0.4, HALF_W + 1.6), _mat(Color(0.08, 0.12, 0.24), 0.7))
	for xs in [-1.0, 1.0]:
		_box(Vector3(5.0, 0.45, 0.5), Vector3(xs * 7.0, 0.225, HALF_W + 1.9), tier_mat)
