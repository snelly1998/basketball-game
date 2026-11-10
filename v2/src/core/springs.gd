class_name Springs
## Critically damped springs (exact integration, stable at any step).


class F:
	var x := 0.0
	var v := 0.0

	func _init(x0 := 0.0) -> void:
		x = x0

	func step(goal: float, halflife: float, dt: float) -> float:
		var y := 2.772588722 / maxf(halflife, 1e-4)
		var j0 := x - goal
		var j1 := v + j0 * y
		var e := exp(-y * dt)
		x = e * (j0 + j1 * dt) + goal
		v = e * (v - j1 * y * dt)
		return x

	func reset(x0: float) -> void:
		x = x0
		v = 0.0


class V:
	var x := Vector3.ZERO
	var v := Vector3.ZERO

	func _init(x0 := Vector3.ZERO) -> void:
		x = x0

	func step(goal: Vector3, halflife: float, dt: float) -> Vector3:
		var y := 2.772588722 / maxf(halflife, 1e-4)
		var j0 := x - goal
		var j1 := v + j0 * y
		var e := exp(-y * dt)
		x = e * (j0 + j1 * dt) + goal
		v = e * (v - j1 * y * dt)
		return x

	func reset(x0: Vector3, v0 := Vector3.ZERO) -> void:
		x = x0
		v = v0
