extends RefCounted
## Takes the snap out of a point that jumps between two frames, the way
## games "inertialize" a cut between animations: when a point's speed changes
## by more than a body could in one frame, the drawn point carries on from
## where it was going and an offset eases it onto the new place over a tenth
## of a second or so (a critically damped spring, so it never overshoots).
## Teleports (a reset, an inbound) are let through.

## a change of speed over this in one frame (metres per frame per frame) is a snap
const LIMIT := 0.045
## the spring's rate: the offset is mostly gone in 2.5 / K seconds
const K := 20.0
## a jump this far in one frame is a teleport, not a snap
const TELEPORT := 1.5
const MAX_OFF := 0.9

var _raw := {}       # key -> [prev raw, prev raw velocity]
var _out := {}       # key -> [prev drawn, prev drawn velocity]
var _off := {}       # key -> [offset, offset velocity]


func reset() -> void:
	_raw.clear()
	_out.clear()
	_off.clear()


## The point to draw for `key` this frame, given where it really is.
## watch false: only ease off an offset already there (the physics owns it).
func filter(key, r: Vector3, dt: float, watch: bool = true) -> Vector3:
	if not _raw.has(key):
		_raw[key] = [r, Vector3.ZERO]
		_out[key] = [r, Vector3.ZERO]
		_off[key] = [Vector3.ZERO, Vector3.ZERO]
		return r
	var rp: Array = _raw[key]
	var op: Array = _out[key]
	var of: Array = _off[key]
	var rv: Vector3 = (r - rp[0]) / dt
	var o: Vector3 = of[0]
	var ov: Vector3 = of[1]
	if (r - rp[0]).length() > TELEPORT:
		_raw[key] = [r, Vector3.ZERO]
		_out[key] = [r, Vector3.ZERO]
		_off[key] = [Vector3.ZERO, Vector3.ZERO]
		return r
	if watch and (rv - rp[1]).length() * dt > LIMIT:
		# carry on from the drawn point's own path, and ease onto the real one
		var pred: Vector3 = op[0] + op[1] * dt
		o = (pred - r).limit_length(MAX_OFF)
		ov = op[1] - rv
		if o.length() >= MAX_OFF:
			ov = Vector3.ZERO
	else:
		var acc := -K * K * o - 2.0 * K * ov
		ov += acc * dt
		o += ov * dt
	var out := r + o
	_raw[key] = [r, rv]
	_out[key] = [out, (out - op[0]) / dt]
	_off[key] = [o, ov]
	return out
