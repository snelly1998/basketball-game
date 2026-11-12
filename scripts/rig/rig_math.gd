extends RefCounted
## Rig math: two-bone IK, turning a direction smoothly, easing, keyframes,
## and running cadence and ground contact from real gait numbers.


## soft > 0: the last `soft` metres of reach are eased into (the limb never
## quite locks straight), so the middle joint doesn't pop sideways as a limb
## at full stretch gains or loses a centimetre.
static func ik(a: Vector3, t: Vector3, l1: float, l2: float, pole: Vector3, fallback := Vector3.ZERO, soft := 0.0) -> Array:
	var to := t - a
	var d := to.length()
	if d < 0.001:
		return [a + pole.normalized() * l1, t]
	var dir := to / d
	var dc := clampf(d, absf(l1 - l2) + 0.01, l1 + l2 - 0.002)
	if soft > 0.0:
		var knee_at := l1 + l2 - soft
		if d > knee_at:
			dc = knee_at + (soft - 0.002) * (1.0 - exp(-(d - knee_at) / soft))
	var end := a + dir * dc
	var cos_a := clampf((l1 * l1 + dc * dc - l2 * l2) / (2.0 * l1 * dc), -1.0, 1.0)
	var sin_a := sqrt(1.0 - cos_a * cos_a)
	var pn := pole.normalized() if pole.length() > 0.001 else Vector3.FORWARD
	var perp := pn - dir * pn.dot(dir)
	var pl := perp.length()
	if fallback != Vector3.ZERO and pl < 0.5:
		# the bend direction lines up with the limb: keep bending the way the
		# joint went last frame, so it doesn't spin round the limb
		var pp := fallback - dir * fallback.dot(dir)
		if pp.length() > 0.001:
			pp = pp.normalized()
			perp = pp if pl < 0.001 else perp.normalized().slerp(pp, 1.0 - pl / 0.5)
	if perp.length() < 0.001:
		perp = dir.cross(Vector3.RIGHT)
	perp = perp.normalized()
	var mid := a + dir * (l1 * cos_a) + perp * (l1 * sin_a)
	return [mid, end]


## Turns direction a toward b by share k of the angle, at most max_ang
## radians, about a steady axis (never through zero).
static func turn_toward(a: Vector3, b: Vector3, k: float, max_ang: float) -> Vector3:
	var ang := a.angle_to(b)
	if ang < 0.0001:
		return b
	var axis := a.cross(b)
	if axis.length() < 0.0001:
		axis = a.cross(Vector3.UP if absf(a.y) < 0.9 else Vector3.RIGHT)
	return a.rotated(axis.normalized(), minf(ang * k, max_ang)).normalized()


## How far to push something out of a surface it is `l` from when it needs to
## be `need` away: nothing beyond need + m, the full overlap well inside, and a
## smooth start between, so touching doesn't jolt.
static func soft_push(l: float, need: float, m: float) -> float:
	if l >= need + m:
		return 0.0
	if l <= need - m:
		return need - l
	var x := need + m - l
	return x * x / (4.0 * m)


static func approach(cur: float, target: float, rate: float, dt: float) -> float:
	return lerpf(cur, target, 1.0 - exp(-rate * dt))


static func key_at(keys: Array, u: float):
	if u <= keys[0][0]:
		return keys[0][1]
	for k in range(keys.size() - 1):
		var a: Array = keys[k]
		var b: Array = keys[k + 1]
		if u <= b[0]:
			var t := (u - float(a[0])) / maxf(float(b[0]) - float(a[0]), 0.001)
			t = t * t * (3.0 - 2.0 * t)
			return lerp(a[1], b[1], t)
	return keys[-1][1]


## Steps per second by speed. Recreational runners land around 160-180
## steps/min; the slow end is a walk, the fast end a sprint.
static func cadence(v: float) -> float:
	if v < 1.0:
		return 1.7
	if v < 4.3:
		return lerpf(1.7, 2.85, (v - 1.0) / 3.3)
	return lerpf(2.85, 3.3, clampf((v - 4.3) / 2.5, 0.0, 1.0))


## Fraction of the cycle a foot spends on the floor: over half when walking,
## about a quarter at a sprint (where both feet leave the floor between steps).
static func duty(v: float) -> float:
	if v < 1.0:
		return 0.62
	if v < 4.3:
		return lerpf(0.62, 0.4, (v - 1.0) / 3.3)
	return lerpf(0.4, 0.28, clampf((v - 4.3) / 2.5, 0.0, 1.0))
