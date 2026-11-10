class_name CourtView
extends Node3D
## The arena: floor with painted lines, two hoops with nets, lights.

const FLOOR_SHADER := """
shader_type spatial;
render_mode diffuse_burley, specular_schlick_ggx;
uniform vec3 wood_a : source_color = vec3(0.60, 0.42, 0.25);
uniform vec3 wood_b : source_color = vec3(0.55, 0.37, 0.21);
uniform vec3 paint : source_color = vec3(0.10, 0.20, 0.42);
uniform vec3 apron : source_color = vec3(0.07, 0.11, 0.22);
uniform vec3 line_col : source_color = vec3(0.96, 0.96, 0.94);
uniform float half_l = 14.33;
uniform float half_w = 7.62;
uniform float rim_x = 12.73;
uniform float ft_x = 8.54;
varying vec3 wp;

float hash(vec2 p) { return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453); }

float ln(float d, float w) {
	float fw = fwidth(d) * 1.2;
	return 1.0 - smoothstep(w - fw, w + fw, abs(d));
}

void vertex() { wp = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz; }

void fragment() {
	float x = wp.x; float z = wp.z;
	float ax = abs(x); float az = abs(z);
	// planks run along the court
	float plank = floor(z / 0.09);
	float seg = floor((x + hash(vec2(plank, 3.0)) * 2.4) / 2.4);
	float tone = hash(vec2(plank, seg));
	vec3 col = mix(wood_a, wood_b, tone);
	col *= 0.96 + 0.04 * hash(vec2(plank * 7.0, seg * 3.0));
	float gap = 1.0 - smoothstep(0.0, 0.006, abs(fract(z / 0.09) - 0.5) * 0.09 - 0.042);
	col *= 1.0 - 0.10 * (1.0 - gap);
	bool inside = ax <= half_l && az <= half_w;
	float w = 0.05;
	float l = 0.0;
	if (!inside) {
		col = apron;
	} else {
		// lane
		if (ax > ft_x && az < 2.44) { col = mix(col, paint, 0.92); }
		// centre circle fill
		if (length(vec2(x, z)) < 1.8) { col = mix(col, paint, 0.85); }
		l = max(l, ln(x, w));
		l = max(l, ln(length(vec2(x, z)) - 1.8, w));
		l = max(l, ln(length(vec2(x, z)) - 0.6, w));
		// lane outline and free throw circle
		if (ax >= ft_x - w) {
			if (az <= 2.44 + w) { l = max(l, ln(ax - ft_x, w)); }
			l = max(l, ln(az - 2.44, w));
		}
		float dft = length(vec2(ax - ft_x, z));
		if (ax <= ft_x) { l = max(l, ln(dft - 1.8, w)); }
		else { l = max(l, ln(dft - 1.8, w) * step(0.5, fract(atan(z, ax - ft_x) * 5.0))); }
		// three point line
		float xm = rim_x - 2.743;
		if (ax >= xm) { l = max(l, ln(az - 6.70, w)); }
		else { l = max(l, ln(length(vec2(ax - rim_x, z)) - 7.24, w)); }
		// restricted area
		if (ax <= rim_x) { l = max(l, ln(length(vec2(ax - rim_x, z)) - 1.25, w)); }
		else if (ax < rim_x + 0.38) { l = max(l, ln(az - 1.25, w)); }
	}
	// boundary
	float bw = 0.06;
	if (az <= half_w + bw) { l = max(l, ln(ax - half_l, bw)); }
	if (ax <= half_l + bw) { l = max(l, ln(az - half_w, bw)); }
	col = mix(col, line_col, l);
	ALBEDO = col;
	ROUGHNESS = inside ? 0.32 : 0.6;
	SPECULAR = 0.45;
}
"""

const NET_SHADER := """
shader_type spatial;
render_mode cull_disabled, unshaded;
uniform float swish = 0.0;
uniform float time_s = 0.0;
uniform float glow = 0.0;
void vertex() {
	float t = 1.0 - UV.y;
	float k = (1.0 - t);
	VERTEX.x += sin(time_s * 22.0 + VERTEX.y * 9.0) * 0.035 * swish * k;
	VERTEX.z += cos(time_s * 19.0 + VERTEX.y * 7.0) * 0.035 * swish * k;
	VERTEX.y -= swish * 0.07 * k;
	VERTEX.xz *= 1.0 + swish * 0.25 * sin(k * 3.14159);
}
void fragment() {
	vec2 uv = UV * vec2(14.0, 5.0);
	float a = abs(fract(uv.x + uv.y) - 0.5);
	float b = abs(fract(uv.x - uv.y) - 0.5);
	float d = min(a, b);
	float m = 1.0 - smoothstep(0.05, 0.11, d);
	ALBEDO = mix(vec3(0.97), vec3(0.35, 1.0, 0.5), glow);
	ALPHA = m * 0.95;
}
"""

var nets: Array[ShaderMaterial] = []
var net_swish: Array[float] = [0.0, 0.0]
var net_glow: Array[float] = [0.0, 0.0]
var _time := 0.0
var _bursts: Array[MeshInstance3D] = []
var _burst_t: Array[float] = []


func _ready() -> void:
	_floor()
	for sx in [-1.0, 1.0]:
		_hoop(sx)
	_lights()
	_stands()


func _floor() -> void:
	var m := MeshInstance3D.new()
	var pm := PlaneMesh.new()
	pm.size = Vector2(Court.HALF_L * 2 + 8.0, Court.HALF_W * 2 + 7.0)
	m.mesh = pm
	var sh := Shader.new()
	sh.code = FLOOR_SHADER
	var mat := ShaderMaterial.new()
	mat.shader = sh
	mat.set_shader_parameter("half_l", Court.HALF_L)
	mat.set_shader_parameter("half_w", Court.HALF_W)
	mat.set_shader_parameter("rim_x", Court.RIM_X)
	mat.set_shader_parameter("ft_x", Court.FT_X)
	m.material_override = mat
	add_child(m)
	# dark ground beyond the apron
	var g := MeshInstance3D.new()
	var gp := PlaneMesh.new()
	gp.size = Vector2(120, 90)
	g.mesh = gp
	g.position.y = -0.02
	var gm := StandardMaterial3D.new()
	gm.albedo_color = Color(0.05, 0.055, 0.07)
	gm.roughness = 0.9
	g.material_override = gm
	add_child(g)


func _mat(c: Color, rough := 0.5, metal := 0.0) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = c
	m.roughness = rough
	m.metallic = metal
	return m


func _box(size: Vector3, pos: Vector3, mat: Material) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = size
	mi.mesh = bm
	mi.position = pos
	mi.material_override = mat
	add_child(mi)
	return mi


func _hoop(sx: float) -> void:
	var glass := StandardMaterial3D.new()
	glass.albedo_color = Color(0.92, 0.96, 1.0, 0.30)
	glass.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	glass.roughness = 0.1
	glass.cull_mode = BaseMaterial3D.CULL_DISABLED
	var bh := Court.BOARD_TOP - Court.BOARD_BOTTOM
	var bc := Vector3((Court.BOARD_X + Court.BOARD_THICK * 0.5) * sx, Court.BOARD_BOTTOM + bh * 0.5, 0)
	_box(Vector3(Court.BOARD_THICK, bh, Court.BOARD_HALF_W * 2), bc, glass)
	var white := _mat(Color(0.95, 0.95, 0.95), 0.5)
	white.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	var fx := (Court.BOARD_X - 0.004) * sx
	# border and shooter's square
	var t := 0.05
	_box(Vector3(0.008, t, Court.BOARD_HALF_W * 2), Vector3(fx, Court.BOARD_TOP - t * 0.5, 0), white)
	_box(Vector3(0.008, t, Court.BOARD_HALF_W * 2), Vector3(fx, Court.BOARD_BOTTOM + t * 0.5, 0), white)
	for zz in [-1.0, 1.0]:
		_box(Vector3(0.008, bh, t), Vector3(fx, bc.y, zz * (Court.BOARD_HALF_W - t * 0.5)), white)
		_box(Vector3(0.008, 0.45, t), Vector3(fx, Court.RIM_H + 0.225, zz * 0.30), white)
	_box(Vector3(0.008, t, 0.6 + t), Vector3(fx, Court.RIM_H + 0.45, 0), white)
	_box(Vector3(0.008, t, 0.6 + t), Vector3(fx, Court.RIM_H + 0.02, 0), white)
	# rim
	var rim := MeshInstance3D.new()
	var tm := TorusMesh.new()
	tm.inner_radius = Court.RIM_R - 0.012
	tm.outer_radius = Court.RIM_R + 0.012
	tm.rings = 48
	tm.ring_segments = 10
	rim.mesh = tm
	rim.position = Court.rim(sx)
	var orange := _mat(Color(0.95, 0.33, 0.08), 0.4, 0.3)
	rim.material_override = orange
	add_child(rim)
	_box(Vector3(Court.BOARD_X - Court.RIM_X - Court.RIM_R, 0.03, 0.10),
		Vector3((Court.RIM_X + Court.RIM_R + (Court.BOARD_X - Court.RIM_X - Court.RIM_R) * 0.5) * sx, Court.RIM_H - 0.01, 0), orange)
	# net
	var net := MeshInstance3D.new()
	var cm := CylinderMesh.new()
	cm.top_radius = Court.RIM_R
	cm.bottom_radius = 0.135
	cm.height = 0.42
	cm.radial_segments = 28
	cm.rings = 8
	cm.cap_top = false
	cm.cap_bottom = false
	net.mesh = cm
	net.position = Court.rim(sx) - Vector3(0, 0.21, 0)
	var nsh := Shader.new()
	nsh.code = NET_SHADER
	var nm := ShaderMaterial.new()
	nm.shader = nsh
	net.material_override = nm
	net.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(net)
	nets.append(nm)
	# stanchion
	var dark := _mat(Color(0.10, 0.11, 0.13), 0.6)
	var px := (Court.HALF_L + 1.1) * sx
	_box(Vector3(0.28, 3.3, 0.28), Vector3(px, 1.65, 0), dark)
	var arm := _box(Vector3(2.2, 0.22, 0.22), Vector3((Court.HALF_L + 0.05) * sx, 3.38, 0), dark)
	arm.rotation.z = 0.10 * sx
	_box(Vector3(0.9, 0.5, 1.1), Vector3(px, 0.25, 0), _mat(Color(0.16, 0.2, 0.3), 0.7))


func _lights() -> void:
	var env := Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color(0.035, 0.04, 0.055)
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color(0.62, 0.66, 0.74)
	env.ambient_light_energy = 0.42
	env.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	env.tonemap_white = 1.3
	var we := WorldEnvironment.new()
	we.environment = env
	add_child(we)
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-62, 28, 0)
	sun.light_energy = 0.85
	sun.light_color = Color(1.0, 0.97, 0.92)
	sun.shadow_enabled = true
	sun.shadow_opacity = 0.62
	sun.shadow_blur = 1.6
	sun.directional_shadow_mode = DirectionalLight3D.SHADOW_ORTHOGONAL
	sun.directional_shadow_max_distance = 60.0
	add_child(sun)
	var fill := DirectionalLight3D.new()
	fill.rotation_degrees = Vector3(-40, -150, 0)
	fill.light_energy = 0.22
	fill.light_color = Color(0.8, 0.88, 1.0)
	add_child(fill)


func _stands() -> void:
	# simple dark tiers so the court does not float in nothing
	var mat := _mat(Color(0.075, 0.085, 0.11), 0.9)
	var mat2 := _mat(Color(0.10, 0.115, 0.15), 0.9)
	for i in 5:
		var d := Court.HALF_W + 4.2 + i * 1.5
		var hgt := 0.5 + i * 0.75
		var m: Material = mat if i % 2 == 0 else mat2
		_box(Vector3(Court.HALF_L * 2 + 12.0, hgt, 1.5), Vector3(0, hgt * 0.5, -d), m)
		var dx := Court.HALF_L + 4.6 + i * 1.5
		for sx in [-1.0, 1.0]:
			_box(Vector3(1.5, hgt, Court.HALF_W * 2 + 8.0), Vector3(dx * sx, hgt * 0.5, 0), m)


func swish(sx: float, amount := 1.0) -> void:
	net_swish[0 if sx < 0.0 else 1] = amount


## A made green: the net lights up and two green rings spread from the rim.
func green_burst(sx: float) -> void:
	net_glow[0 if sx < 0.0 else 1] = 1.0
	for n in 2:
		var mi := MeshInstance3D.new()
		var tm := TorusMesh.new()
		tm.inner_radius = 0.95
		tm.outer_radius = 1.0
		tm.rings = 48
		tm.ring_segments = 6
		mi.mesh = tm
		var mat := StandardMaterial3D.new()
		mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		mat.albedo_color = Color(0.3, 1.0, 0.45, 0.9)
		mat.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
		mi.material_override = mat
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		mi.position = Court.rim(sx) - Vector3.UP * 0.12 * n
		add_child(mi)
		_bursts.append(mi)
		_burst_t.append(-0.12 * n)


func _process(dt: float) -> void:
	_time += dt
	for i in 2:
		net_swish[i] = maxf(net_swish[i] - dt * 1.6, 0.0)
		nets[i].set_shader_parameter("swish", net_swish[i] * net_swish[i])
		nets[i].set_shader_parameter("time_s", _time)
		net_glow[i] = maxf(net_glow[i] - dt * 0.8, 0.0)
		nets[i].set_shader_parameter("glow", net_glow[i])
	for n in range(_bursts.size() - 1, -1, -1):
		_burst_t[n] += dt
		var u := _burst_t[n] / 0.7
		var mi := _bursts[n]
		if u >= 1.0:
			mi.queue_free()
			_bursts.remove_at(n)
			_burst_t.remove_at(n)
			continue
		mi.visible = u > 0.0
		var r := lerpf(0.25, 1.6, MathX.smooth(clampf(u, 0.0, 1.0)))
		mi.scale = Vector3(r, 0.06, r)
		var mat: StandardMaterial3D = mi.material_override
		mat.albedo_color.a = 0.9 * (1.0 - clampf(u, 0.0, 1.0))
