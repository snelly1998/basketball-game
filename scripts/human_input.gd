extends RefCounted
## Keyboard and gamepad -> PlayerInput for the local user, laid out like 2K.
## Movement and the sticks are camera-relative: up is "into the screen".
##
##   Gamepad (Xbox / PlayStation)   Offence                         Defence
##   Left stick                     move                            move
##   Right stick                    tap: dribble / post move        hold down: hands up
##                                  hold: shot stick
##   X / Square                     shoot (hold), tap: pump fake    steal
##   A / Cross                      pass                            switch player
##   B / Circle                     bounce pass
##   Y / Triangle                   lob, double tap: alley-oop      jump, block, rebound
##   RT / R2                        sprint                          sprint
##   LT / L2                        post up / protect ball          intense D
##   RB / R1                        hold + face button: icon pass,
##                                  hold + right stick: flashy pass
##   LB / L1                        call play (pick and roll)       switch player
##   D-pad                          coaching                        coaching
##
##   Keyboard: WASD left stick, arrows right stick, Shift RT, J X, K A, L B, I Y,
##   U LT, O RB, Q LB, 1-4 D-pad. Space shoots on offence and jumps on defence,
##   E is a second pass key.

const PlayerInput = preload("res://scripts/player_input.gd")

const S_SHOOTING := 1
const DEADZONE := 0.2
const STICK_ON := 0.6
const STICK_OFF := 0.3
const HOLD_TICKS := 9          # right stick held longer than this is the shot stick
const ALLEY_TICKS := 18        # second Y press inside this window is an alley-oop
const ICON_BUTTONS := ["A", "B", "X", "Y"]

var switch_pressed := false
var icon_mode := false         # RB held on offence: the HUD shows button icons over teammates
var icon_targets: Array = []   # teammate idx for A, B, X, Y while icon_mode is on

var _prev := {}
var _rs_ticks := 0             # ticks the right stick has been pushed
var _rs_best := Vector2.ZERO   # strongest direction seen during this push
var _rs_angle := 0.0
var _rs_turn := 0.0            # accumulated rotation for the spin gesture
var _rs_spun := false
var _y_wait := -1              # ticks left to see a second Y press


func _edge(id: String, down: bool) -> bool:
	var was: bool = _prev.get(id, false)
	_prev[id] = down
	return down and not was


static func _key(k: Key) -> bool:
	return Input.is_physical_key_pressed(k)


static func _pad(b: JoyButton) -> bool:
	return Input.is_joy_button_pressed(0, b)


static func _to_world(v: Vector2, cam: Camera3D) -> Vector2:
	var right := cam.global_basis.x
	right.y = 0.0
	right = right.normalized()
	var fwd := -cam.global_basis.z
	fwd.y = 0.0
	fwd = fwd.normalized()
	var m := right * v.x + fwd * v.y
	if m.length() > 1.0:
		m = m.normalized()
	return Vector2(m.x, m.z)


func _right_stick() -> Vector2:
	var rs := Vector2.ZERO
	if _key(KEY_RIGHT):
		rs.x += 1.0
	if _key(KEY_LEFT):
		rs.x -= 1.0
	if _key(KEY_UP):
		rs.y += 1.0
	if _key(KEY_DOWN):
		rs.y -= 1.0
	var pad_rs := Vector2(Input.get_joy_axis(0, JOY_AXIS_RIGHT_X), -Input.get_joy_axis(0, JOY_AXIS_RIGHT_Y))
	if pad_rs.length() > rs.length():
		rs = pad_rs
	return rs


## Picks the teammate most in line with a world direction.
static func _mate_toward(p, g, dir: Vector2) -> int:
	var best := -1
	var best_s := -INF
	for m in g.teams[p.team]:
		if m == p:
			continue
		var to := Vector2(m.pos.x - p.pos.x, m.pos.z - p.pos.z)
		if to.length() < 0.5:
			continue
		var s := dir.normalized().dot(to.normalized()) * 2.0 - to.length() * 0.05
		if s > best_s:
			best_s = s
			best = m.idx
	return best


func read(p, g, cam: Camera3D):
	var inp = PlayerInput.new()
	var offence: bool = p.has_ball() or p.state == S_SHOOTING

	# left stick / WASD
	var mv := Vector2.ZERO
	if _key(KEY_D):
		mv.x += 1.0
	if _key(KEY_A):
		mv.x -= 1.0
	if _key(KEY_W):
		mv.y += 1.0
	if _key(KEY_S):
		mv.y -= 1.0
	var ls := Vector2(Input.get_joy_axis(0, JOY_AXIS_LEFT_X), -Input.get_joy_axis(0, JOY_AXIS_LEFT_Y))
	if ls.length() > DEADZONE:
		mv += ls
	inp.move = _to_world(mv, cam)

	inp.sprint = _key(KEY_SHIFT) or Input.get_joy_axis(0, JOY_AXIS_TRIGGER_RIGHT) > 0.4
	inp.lt = _key(KEY_U) or Input.get_joy_axis(0, JOY_AXIS_TRIGGER_LEFT) > 0.4
	var rb := _key(KEY_O) or _pad(JOY_BUTTON_RIGHT_SHOULDER)
	var lb := _key(KEY_Q) or _pad(JOY_BUTTON_LEFT_SHOULDER)

	# right stick: a quick tap is a move, a hold is the shot stick, a circle is a spin
	var rs := _right_stick()
	var flick := Vector2.ZERO
	if rs.length() > STICK_ON or (_rs_ticks > 0 and rs.length() > STICK_OFF):
		_rs_ticks += 1
		if rs.length() >= _rs_best.length() - 0.01:
			_rs_best = rs
		var a := rs.angle()
		if _rs_ticks > 1:
			_rs_turn += wrapf(a - _rs_angle, -PI, PI)
		_rs_angle = a
		if absf(_rs_turn) > PI * 1.3 and not _rs_spun:
			_rs_spun = true
			inp.stick_spin = true
	else:
		if _rs_ticks > 0 and _rs_ticks <= HOLD_TICKS and not _rs_spun:
			flick = _rs_best.normalized()
		_rs_ticks = 0
		_rs_best = Vector2.ZERO
		_rs_turn = 0.0
		_rs_spun = false
	var stick_held := _rs_ticks > HOLD_TICKS and not _rs_spun

	var square := _key(KEY_J) or _pad(JOY_BUTTON_X)
	var cross := _key(KEY_K) or _key(KEY_E) or _pad(JOY_BUTTON_A)
	var circle := _key(KEY_L) or _pad(JOY_BUTTON_B)
	var triangle := _key(KEY_I) or _pad(JOY_BUTTON_Y)
	var space := _key(KEY_SPACE)
	var square_edge := _edge("square", square)
	var cross_edge := _edge("cross", cross)
	var circle_edge := _edge("circle", circle)
	var tri_edge := _edge("triangle", triangle)
	var space_edge := _edge("space", space)
	var lb_edge := _edge("lb", lb)

	# D-pad / 1-4: on-the-fly coaching
	var dpad := [
		_key(KEY_1) or _pad(JOY_BUTTON_DPAD_UP),
		_key(KEY_2) or _pad(JOY_BUTTON_DPAD_DOWN),
		_key(KEY_3) or _pad(JOY_BUTTON_DPAD_LEFT),
		_key(KEY_4) or _pad(JOY_BUTTON_DPAD_RIGHT),
	]
	for i in 4:
		if _edge("dpad%d" % i, dpad[i]):
			inp.coach = i

	switch_pressed = false
	icon_mode = false
	if offence:
		icon_mode = rb and p.has_ball() and p.state != S_SHOOTING
		if icon_mode:
			# RB + face button: pass straight to that teammate
			icon_targets = []
			for m in g.teams[p.team]:
				if m != p:
					icon_targets.append(m.idx)
			var faces := [cross_edge, circle_edge, square_edge, tri_edge]
			for i in 4:
				if faces[i] and i < icon_targets.size():
					inp.pass_pressed = true
					inp.pass_kind = "chest"
					inp.pass_target = icon_targets[i]
			# RB + right stick: no-look / flashy pass toward the stick
			if flick != Vector2.ZERO or stick_held:
				var dir := _to_world(flick if flick != Vector2.ZERO else rs.normalized(), cam)
				inp.pass_pressed = true
				inp.pass_kind = "flashy"
				inp.pass_target = _mate_toward(p, g, dir)
				_rs_ticks = -1000     # swallow the rest of this push
			_y_wait = -1
		else:
			inp.shoot = square or space
			if flick != Vector2.ZERO:
				inp.stick_flick = _to_world(flick, cam).normalized()
			if stick_held:
				inp.shot_stick = _to_world(rs.normalized(), cam).normalized()
			if cross_edge:
				inp.pass_pressed = true
				inp.pass_kind = "chest"
			elif circle_edge:
				inp.pass_pressed = true
				inp.pass_kind = "bounce"
			# Y: lob, unless a second press comes quickly (alley-oop)
			if tri_edge:
				if _y_wait >= 0:
					_y_wait = -1
					inp.pass_pressed = true
					inp.pass_kind = "alley"
				else:
					_y_wait = ALLEY_TICKS
			elif _y_wait >= 0:
				_y_wait -= 1
				if _y_wait < 0:
					inp.pass_pressed = true
					inp.pass_kind = "lob"
			inp.screen = lb
	else:
		_y_wait = -1
		if _rs_ticks < 0:
			_rs_ticks = 0
		inp.steal_pressed = square_edge or _edge("f", _key(KEY_F))
		inp.jump_pressed = tri_edge or space_edge
		inp.hands_up = rs.y < -0.5 or _key(KEY_H)
		switch_pressed = cross_edge or lb_edge
	inp.cross_pressed = _edge("c", _key(KEY_C))
	return inp
