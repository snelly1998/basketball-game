class_name Ball
## The ball. When nobody holds it, it is a real projectile: gravity, floor,
## rim, glass and net are solved here in small sub-steps, the same code for
## every dribble bounce, pass, shot and loose ball. It is deterministic, so
## the match can also run it ahead of time to see where a shot will land.

enum St { HELD, DRIBBLE, PASS, SHOT, LOOSE }

const R := Court.BALL_R
const SUB := 4
const E_FLOOR := 0.80
const KEEP_FLOOR := 0.90
const E_RIM := 0.52
const E_BOARD := 0.62

var pos := Vector3(0, R, 0)
var vel := Vector3.ZERO
var state: int = St.LOOSE
var holder := -1            # player index while HELD or DRIBBLE
var last_touch := -1        # player index
var last_team := -1
var shooter := -1
var shot_pts := 0
var shot_side := 0.0        # hoop the shot is aimed at
var pass_to := -1
var pass_aim := Vector3.ZERO   # floor point the pass is thrown to
var passer := -1
var t_free := 0.0           # seconds since it left a hand
var bounces := 0            # floor bounces since it left a hand
var past_apex := false
var touched_rim := false
var green := false          # this shot was a green release

# events of this tick (cleared by begin_tick)
var ev_floor := 0.0         # impact speed
var ev_rim := 0.0
var ev_board := 0.0
var ev_score := 0.0         # side of the hoop it went through, or 0
var ev_net := false

var _in_net := 0.0


func begin_tick() -> void:
	ev_floor = 0.0
	ev_rim = 0.0
	ev_board = 0.0
	ev_score = 0.0
	ev_net = false


func release(new_state: int, v: Vector3) -> void:
	state = new_state
	vel = v
	holder = -1
	t_free = 0.0
	bounces = 0
	past_apex = false
	touched_rim = false
	green = false


func step(dt: float) -> void:
	var h := dt / SUB
	t_free += dt
	for n in SUB:
		_sub(h)
	if vel.y < 0.0:
		past_apex = true


func _sub(h: float) -> void:
	var prev_y := pos.y
	vel.y -= MathX.G * h
	pos += vel * h
	# ---- floor ----
	if pos.y < R:
		pos.y = R
		if vel.y < 0.0:
			var imp := -vel.y
			if imp < 0.7:
				vel.y = 0.0
			else:
				vel.y = imp * E_FLOOR
				vel.x *= KEEP_FLOOR
				vel.z *= KEEP_FLOOR
				bounces += 1
				ev_floor = maxf(ev_floor, imp)
	if pos.y <= R + 0.001 and absf(vel.y) < 0.01:
		# rolling
		var sp := sqrt(vel.x * vel.x + vel.z * vel.z)
		if sp > 0.0:
			var ns := maxf(sp - 1.2 * h, 0.0)
			vel.x *= ns / sp
			vel.z *= ns / sp
	# ---- hoops ----
	if pos.y > 2.2 and absf(pos.x) > Court.RIM_X - 1.0:
		var sx := signf(pos.x)
		_board(sx)
		_rim(sx, prev_y, h)


func _board(sx: float) -> void:
	# glass as a box; x is mirrored so the court side is always the low face
	var bx := pos.x * sx
	var x0 := Court.BOARD_X
	var x1 := Court.BOARD_X + Court.BOARD_THICK
	var cx := clampf(bx, x0, x1)
	var cy := clampf(pos.y, Court.BOARD_BOTTOM, Court.BOARD_TOP)
	var cz := clampf(pos.z, -Court.BOARD_HALF_W, Court.BOARD_HALF_W)
	var d := Vector3(bx - cx, pos.y - cy, pos.z - cz)
	var l := d.length()
	if l >= R:
		return
	var n: Vector3
	if l < 1e-5:
		n = Vector3(-1, 0, 0)   # centre inside the glass: push back onto the court
		l = 0.0
	else:
		n = d / l
	var v := Vector3(vel.x * sx, vel.y, vel.z)
	var p := Vector3(cx, cy, cz) + n * R
	var vn := v.dot(n)
	if vn < 0.0:
		ev_board = maxf(ev_board, -vn)
		var vt := v - n * vn
		v = vt * 0.94 - n * vn * E_BOARD
	pos = Vector3(p.x * sx, p.y, p.z)
	vel = Vector3(v.x * sx, v.y, v.z)
	touched_rim = true


func _rim(sx: float, prev_y: float, h: float) -> void:
	var c := Court.rim(sx)
	var dx := pos.x - c.x
	var dz := pos.z - c.z
	var fd := sqrt(dx * dx + dz * dz)
	# the ring
	if fd > 1e-4 and absf(pos.y - c.y) < R + Court.RIM_TUBE:
		var q := Vector3(c.x + dx / fd * Court.RIM_R, c.y, c.z + dz / fd * Court.RIM_R)
		var d := pos - q
		var l := d.length()
		var rr := R + Court.RIM_TUBE
		if l < rr and l > 1e-5:
			var n := d / l
			pos = q + n * rr
			var vn := vel.dot(n)
			if vn < 0.0:
				ev_rim = maxf(ev_rim, -vn)
				var vt := vel - n * vn
				vel = vt * 0.96 - n * vn * E_RIM
			touched_rim = true
	# the bracket between ring and glass
	var bx := pos.x * sx
	if bx > Court.RIM_X + Court.RIM_R and absf(pos.z) < 0.08 + R and absf(pos.y - c.y) < R + 0.02 and bx < Court.BOARD_X:
		if pos.y >= c.y:
			pos.y = c.y + R + 0.02
			if vel.y < 0.0:
				vel.y = -vel.y * E_RIM
		else:
			pos.y = c.y - R - 0.02
			if vel.y > 0.0:
				vel.y = -vel.y * E_RIM
		touched_rim = true
	# through the ring from above
	if prev_y >= c.y and pos.y < c.y and vel.y < 0.0 and fd < Court.RIM_R - 0.01:
		ev_score = sx
		_in_net = 0.35
	# the net slows it and keeps it in the funnel
	if _in_net > 0.0:
		_in_net -= h
		if pos.y < c.y and pos.y > c.y - 0.50 and fd < Court.RIM_R + 0.05:
			ev_net = true
			var kd := 1.0 - 9.0 * h
			vel.x *= kd
			vel.z *= kd
			if vel.y < -3.2:
				vel.y = lerpf(vel.y, -3.2, 14.0 * h)
			# funnel toward the centre line
			pos.x = lerpf(pos.x, c.x, 5.0 * h)
			pos.z = lerpf(pos.z, c.z, 5.0 * h)


## Fly a shot ahead of time. Returns 1 when it goes in, 0 when it misses.
## `out` (optional, size 1) receives true when it touched rim or glass.
static var _scratch: Ball


static func predict(p0: Vector3, v0: Vector3, sx: float, out: Array = []) -> int:
	if _scratch == null:
		_scratch = Ball.new()
	var b := _scratch
	b.pos = p0
	b.vel = v0
	b.bounces = 0
	b.touched_rim = false
	b._in_net = 0.0
	var dt := 1.0 / 60.0
	for n in 240:
		b.ev_score = 0.0
		b.step(dt)
		if b.ev_score != 0.0:
			if out.size() > 0:
				out[0] = b.touched_rim
			return 1 if b.ev_score == sx else 0
		if b.bounces > 0 or (b.pos.y < 2.0 and b.vel.y < 0.0):
			break
	if out.size() > 0:
		out[0] = b.touched_rim
	return 0


## Downward speed to push a dribble from height y0 so that, after one floor
## bounce, it is back up at height y1 after T seconds. Returns
## [v_down, t_to_floor, t_floor_to_catch].
static func solve_bounce(y0: float, y1: float, T: float) -> Array:
	var h0 := maxf(y0 - R, 0.01)
	var h1 := maxf(y1 - R, 0.01)
	var g := MathX.G
	var vi_min := sqrt(2.0 * g * h1) / E_FLOOR + 0.05
	var lo := sqrt(maxf(vi_min * vi_min - 2.0 * g * h0, 0.0))
	var hi := 16.0
	var t1 := 0.0
	var t2 := 0.0
	for n in 22:
		var v0 := (lo + hi) * 0.5
		var vi := sqrt(v0 * v0 + 2.0 * g * h0)
		t1 = (vi - v0) / g
		var vu := vi * E_FLOOR
		t2 = (vu - sqrt(maxf(vu * vu - 2.0 * g * h1, 0.0))) / g
		if t1 + t2 > T:
			lo = v0
		else:
			hi = v0
	var v := (lo + hi) * 0.5
	var vi2 := sqrt(v * v + 2.0 * g * h0)
	t1 = (vi2 - v) / g
	var vu2 := vi2 * E_FLOOR
	t2 = (vu2 - sqrt(maxf(vu2 * vu2 - 2.0 * g * h1, 0.0))) / g
	return [v, t1, t2]
