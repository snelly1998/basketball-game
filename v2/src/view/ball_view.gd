class_name BallView
extends Node3D
## The drawn ball: blends between ticks and spins from its motion.

const SHADER := """
shader_type spatial;
uniform vec3 base : source_color = vec3(0.86, 0.38, 0.10);
uniform vec3 seam : source_color = vec3(0.07, 0.05, 0.04);
varying vec3 lp;
void vertex() { lp = normalize(VERTEX); }
float seam_d(vec3 p) {
	float d = min(abs(p.x), abs(p.y));
	// two curved channels
	float c1 = abs(length(vec2(p.x - 1.25, p.z)) - 1.0);
	float c2 = abs(length(vec2(p.x + 1.25, p.z)) - 1.0);
	return min(d, min(c1, c2));
}
void fragment() {
	float d = seam_d(lp);
	float m = smoothstep(0.012, 0.03, d);
	ALBEDO = mix(seam, base, m);
	ROUGHNESS = 0.7;
}
"""

var _mesh := MeshInstance3D.new()
var _prev := Vector3.ZERO
var _cur := Vector3.ZERO
var _vel := Vector3.ZERO
var _spin := Vector3.ZERO
var green_on := false               # a green is in the air: draw its trail
const TRAIL_N := 18
var _trail := MultiMesh.new()
var _trail_pts: Array[Vector3] = []
var _trail_a := 0.0


func _ready() -> void:
	var sm := SphereMesh.new()
	sm.radius = Court.BALL_R
	sm.height = Court.BALL_R * 2.0
	sm.radial_segments = 32
	sm.rings = 16
	_mesh.mesh = sm
	var sh := Shader.new()
	sh.code = SHADER
	var mat := ShaderMaterial.new()
	mat.shader = sh
	_mesh.material_override = mat
	add_child(_mesh)
	var tsm := SphereMesh.new()
	tsm.radius = 1.0
	tsm.height = 2.0
	tsm.radial_segments = 12
	tsm.rings = 6
	var tmat := StandardMaterial3D.new()
	tmat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	tmat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	tmat.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	tmat.vertex_color_use_as_albedo = true
	_trail.transform_format = MultiMesh.TRANSFORM_3D
	_trail.use_colors = true
	_trail.mesh = tsm
	_trail.instance_count = TRAIL_N
	var tmi := MultiMeshInstance3D.new()
	tmi.multimesh = _trail
	tmi.material_override = tmat
	tmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	tmi.extra_cull_margin = 100.0
	add_child(tmi)
	for n in TRAIL_N:
		_trail.set_instance_transform(n, Transform3D(Basis.from_scale(Vector3.ONE * 1e-4), Vector3.ZERO))


func snapshot(ball: Ball, teleported := false) -> void:
	_prev = _cur
	_cur = ball.pos
	_vel = ball.vel
	if teleported or _prev.distance_squared_to(_cur) > 4.0:
		_prev = _cur
	var target := Vector3.ZERO
	match ball.state:
		Ball.St.SHOT:
			var fd := MathX.flat(ball.vel)
			if fd.length() > 0.1:
				target = fd.normalized().cross(Vector3.UP) * 11.0   # backspin
		Ball.St.HELD:
			target = Vector3.ZERO
		_:
			var fv := MathX.flat(ball.vel)
			target = Vector3.UP.cross(fv) / Court.BALL_R * 0.6
	_spin = _spin.lerp(target, 0.2)


func draw(alpha: float, dt: float) -> void:
	_mesh.position = _prev.lerp(_cur, alpha)
	_draw_trail(dt)
	var w := _spin.length()
	if w > 0.01:
		_mesh.basis = (Basis(_spin / w, w * dt) * _mesh.basis).orthonormalized()


func _draw_trail(dt: float) -> void:
	_trail_a = MathX.approach(_trail_a, 1.0 if green_on else 0.0, dt * (8.0 if green_on else 2.5))
	if green_on:
		_trail_pts.push_front(_mesh.position)
	elif not _trail_pts.is_empty():
		_trail_pts.pop_back()
	while _trail_pts.size() > TRAIL_N:
		_trail_pts.pop_back()
	for n in TRAIL_N:
		if n >= _trail_pts.size() or _trail_a <= 0.0:
			_trail.set_instance_transform(n, Transform3D(Basis.from_scale(Vector3.ONE * 1e-4), Vector3.ZERO))
			continue
		var k := 1.0 - float(n) / TRAIL_N
		var r := Court.BALL_R * (0.35 + 0.75 * k)
		_trail.set_instance_transform(n, Transform3D(Basis.from_scale(Vector3(r, r, r)), _trail_pts[n]))
		_trail.set_instance_color(n, Color(0.3, 1.0, 0.45, 0.55 * k * _trail_a))


func drawn_pos() -> Vector3:
	return _mesh.position
