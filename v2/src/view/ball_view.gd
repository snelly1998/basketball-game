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
	var w := _spin.length()
	if w > 0.01:
		_mesh.basis = (Basis(_spin / w, w * dt) * _mesh.basis).orthonormalized()


func drawn_pos() -> Vector3:
	return _mesh.position
