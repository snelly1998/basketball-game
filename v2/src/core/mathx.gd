class_name MathX
## Small maths helpers shared by the simulation and the view.

const G := 9.81


static func flat(v: Vector3) -> Vector3:
	return Vector3(v.x, 0.0, v.z)


static func fwd(yaw: float) -> Vector3:
	return Vector3(cos(yaw), 0.0, sin(yaw))


static func right(yaw: float) -> Vector3:
	return Vector3(-sin(yaw), 0.0, cos(yaw))


static func yaw_of(v: Vector3) -> float:
	return atan2(v.z, v.x)


static func flat_dist(a: Vector3, b: Vector3) -> float:
	var dx := a.x - b.x
	var dz := a.z - b.z
	return sqrt(dx * dx + dz * dz)


## Frame-rate independent approach factor.
static func k(rate: float, dt: float) -> float:
	return 1.0 - exp(-rate * dt)


static func approach(a: float, b: float, step: float) -> float:
	if a < b:
		return minf(a + step, b)
	return maxf(a - step, b)


static func approach_v(a: Vector3, b: Vector3, step: float) -> Vector3:
	var d := b - a
	var l := d.length()
	if l <= step or l < 1e-6:
		return b
	return a + d * (step / l)


static func turn_toward(yaw: float, target: float, step: float) -> float:
	var d := wrapf(target - yaw, -PI, PI)
	if absf(d) <= step:
		return target
	return yaw + signf(d) * step


static func smooth(t: float) -> float:
	t = clampf(t, 0.0, 1.0)
	return t * t * (3.0 - 2.0 * t)


static func smoother(t: float) -> float:
	t = clampf(t, 0.0, 1.0)
	return t * t * t * (t * (6.0 * t - 15.0) + 10.0)


static func remap01(x: float, a: float, b: float) -> float:
	if absf(b - a) < 1e-9:
		return 0.0
	return clampf((x - a) / (b - a), 0.0, 1.0)


## Two-bone IK. Returns the middle joint; the end joint is written to
## `out_end[0]`. The reach is limited softly so a limb never pops straight.
static func ik2(a: Vector3, t: Vector3, l1: float, l2: float, pole: Vector3, out_end: Array) -> Vector3:
	var d := t - a
	var dist := d.length()
	var maxr := (l1 + l2) * 0.999
	var minr := absf(l1 - l2) + 0.02
	if dist < 1e-5:
		d = Vector3.DOWN
		dist = 1e-5
	var dir := d / dist
	var soft := maxr * 0.94
	if dist > soft:
		var over := dist - soft
		var room := maxr - soft
		dist = soft + room * (1.0 - exp(-over / room))
	dist = maxf(dist, minr)
	var cos_a := (l1 * l1 + dist * dist - l2 * l2) / (2.0 * l1 * dist)
	cos_a = clampf(cos_a, -1.0, 1.0)
	var proj := l1 * cos_a
	var h := sqrt(maxf(l1 * l1 - proj * proj, 0.0))
	var pp := pole - dir * pole.dot(dir)
	if pp.length_squared() < 1e-8:
		pp = Vector3.UP - dir * dir.y
		if pp.length_squared() < 1e-8:
			pp = Vector3.RIGHT
	pp = pp.normalized()
	out_end[0] = a + dir * dist
	return a + dir * proj + pp * h


## Closest point on segment ab to p.
static func seg_closest(a: Vector3, b: Vector3, p: Vector3) -> Vector3:
	var ab := b - a
	var l2 := ab.length_squared()
	if l2 < 1e-9:
		return a
	var t := clampf((p - a).dot(ab) / l2, 0.0, 1.0)
	return a + ab * t


## Distance from point p to the flat segment ab (ignores height).
static func flat_seg_dist(a: Vector3, b: Vector3, p: Vector3) -> float:
	return flat_dist(seg_closest(flat(a), flat(b), flat(p)), p)


## Launch velocity to go from p0 to p1 in time T under gravity.
static func launch_T(p0: Vector3, p1: Vector3, T: float) -> Vector3:
	var d := p1 - p0
	return Vector3(d.x / T, d.y / T + 0.5 * G * T, d.z / T)


## Launch velocity that arrives at p1 descending at `entry` radians.
## Returns Vector3.ZERO when impossible.
static func launch_entry(p0: Vector3, p1: Vector3, entry: float) -> Vector3:
	var dist := flat_dist(p0, p1)
	if dist < 0.01:
		return Vector3.ZERO
	var dy := p1.y - p0.y
	var t2 := 2.0 * (dy + tan(entry) * dist) / G
	if t2 <= 0.0001:
		return Vector3.ZERO
	return launch_T(p0, p1, sqrt(t2))
