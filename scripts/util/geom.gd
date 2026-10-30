extends RefCounted
## Small geometry and ballistics helpers shared by the match, the players and
## the CPU. All static: preload and call, e.g. Geom.flat_dist(a, b).


## Distance on the floor (ignores height).
static func flat_dist(a: Vector3, b: Vector3) -> float:
	return Vector2(a.x - b.x, a.z - b.z).length()


## The vector with its height dropped.
static func flat(v: Vector3) -> Vector3:
	return Vector3(v.x, 0.0, v.z)


## Distance from a point to the segment a-b.
static func seg_dist(pt: Vector3, a: Vector3, b: Vector3) -> float:
	var ab := b - a
	var l2 := ab.length_squared()
	if l2 < 0.000001:
		return pt.distance_to(a)
	var u := clampf((pt - a).dot(ab) / l2, 0.0, 1.0)
	return pt.distance_to(a + ab * u)


## The point on segment a-b closest to pt.
static func seg_closest(pt: Vector3, a: Vector3, b: Vector3) -> Vector3:
	var ab := b - a
	var l2 := ab.length_squared()
	if l2 < 0.000001:
		return a
	return a + ab * clampf((pt - a).dot(ab) / l2, 0.0, 1.0)


## Distance on the floor from q to the segment a-b (passing lanes).
static func flat_seg_dist(a: Vector3, b: Vector3, q: Vector3) -> float:
	var ab := Vector2(b.x - a.x, b.z - a.z)
	var aq := Vector2(q.x - a.x, q.z - a.z)
	var t := clampf(aq.dot(ab) / maxf(ab.length_squared(), 0.0001), 0.0, 1.0)
	return (aq - ab * t).length()


## Launch velocity for a ball thrown from `from` to land at `to`, peaking at
## height `apex` (gravity 9.8).
static func launch_velocity(from: Vector3, to: Vector3, apex: float) -> Vector3:
	var g := 9.8
	var up := sqrt(2.0 * g * maxf(apex - from.y, 0.05))
	var t_up := up / g
	var t_down := sqrt(2.0 * maxf(apex - to.y, 0.05) / g)
	var t := t_up + t_down
	return Vector3((to.x - from.x) / t, up, (to.z - from.z) / t)
