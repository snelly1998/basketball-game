class_name AI
## The CPU. It plays every player nobody is controlling, and it only ever
## writes an InputFrame, exactly like a person on a pad would.

class Mem:
	var think_t := 0.0
	var release_at := 0.0
	var rel_err := 0.0
	var rel_set := true
	var caught_tick := 0
	var got_tick := -1
	var hold_for := 3.0
	var move_cd := 1.0
	var drive_t := 0.0
	var drive_side := 1.0
	var cut_t := 0.0
	var cut_cd := 3.0
	var screen_t := 0.0
	var roll_t := 0.0
	var freeze_t := 0.0
	var freeze_dir := Vector3.ZERO
	var seen_move_tick := -1
	var seen_shot_tick := -1
	var jump_at := -1.0
	var steal_cd := 1.0
	var pass_cd := 0.0
	var obs_pos := Vector3.ZERO
	var obs_vel := Vector3.ZERO
	var spot := Vector3.ZERO
	var help := false

var m: Match
var mem: Array[Mem] = []
var screen_call := [0.0, 0.0]       # time left on a called screen, per team
var screener := [-1, -1]
var pass_call := [-1, -1]           # a person calling for the ball, per team
var pass_call_t := [0.0, 0.0]
var _hist: Array[Vector3] = []      # ball handler position history (reaction delay)
var _hist_v: Array[Vector3] = []


func _init(match_: Match) -> void:
	m = match_
	for i in 10:
		mem.append(Mem.new())
	for i in 40:
		_hist.append(Vector3.ZERO)
		_hist_v.append(Vector3.ZERO)


func on_dead_ball() -> void:
	for me in mem:
		me.cut_t = 0.0
		me.drive_t = 0.0
		me.screen_t = 0.0
		me.roll_t = 0.0
		me.freeze_t = 0.0
		me.jump_at = -1.0
		me.help = false
	for p in m.players:
		p.screening = false
	screen_call = [0.0, 0.0]
	screener = [-1, -1]


func call_screen(team: int) -> void:
	if screen_call[team] > 0.0:
		return
	screen_call[team] = 5.0
	var h := m.holder()
	var pick := team * 5 + 4
	if h != null and h.idx == pick:
		pick = team * 5 + 3
	screener[team] = pick


func matchup_of(idx: int) -> int:
	return (1 - idx / 5) * 5 + idx % 5


## Half-court spots of the offence (4 out, 1 in).
func set_spot(team: int, slot: int) -> Vector3:
	var sx := m.attack_sx(team)
	var rx := Court.RIM_X
	var l := Vector3.ZERO
	match slot:
		0: l = Vector3(rx - 8.2, 0, 0.6)
		1: l = Vector3(rx - 4.6, 0, 6.3)
		2: l = Vector3(rx - 4.6, 0, -6.3)
		3: l = Vector3(rx - 0.3, 0, -6.9)
		_: l = Vector3(rx - 0.7, 0, 2.7)
	return Vector3(l.x * sx, 0, l.z * sx)


## Once a tick, before anyone thinks (also when people control some players).
func begin_tick(dt: float) -> void:
	_record()
	for t in 2:
		screen_call[t] = maxf(screen_call[t] - dt, 0.0)
		pass_call_t[t] = maxf(pass_call_t[t] - dt, 0.0)


## A person locked to one player asks the teammate with the ball for it.
func call_pass(team: int, idx: int) -> void:
	pass_call[team] = idx
	pass_call_t[team] = 1.2


func think(p: Player, dt: float) -> void:
	var me := mem[p.idx]
	me.move_cd = maxf(me.move_cd - dt, 0.0)
	me.drive_t = maxf(me.drive_t - dt, 0.0)
	me.cut_cd = maxf(me.cut_cd - dt, 0.0)
	me.cut_t = maxf(me.cut_t - dt, 0.0)
	me.screen_t = maxf(me.screen_t - dt, 0.0)
	me.roll_t = maxf(me.roll_t - dt, 0.0)
	me.freeze_t = maxf(me.freeze_t - dt, 0.0)
	me.steal_cd = maxf(me.steal_cd - dt, 0.0)
	me.pass_cd = maxf(me.pass_cd - dt, 0.0)
	p.screening = false
	if m.scenario != "" and Scenarios.drive(m, p):
		return
	if m.phase == Match.Ph.SCORED and m.ph_t > 0.2 and p.can_celebrate():
		# most CPU shooters celebrate a green; the pick is random
		if m.rng.randf() < 0.75:
			p.inp.celebrate = 1 + m.rng.randi() % 4
		else:
			p.celeb_used = true
	if m.phase == Match.Ph.DEAD or m.phase == Match.Ph.OVER or m.phase == Match.Ph.SCORED:
		return
	var b := m.ball
	if m.phase == Match.Ph.FT:
		if p.idx == m.ft_shooter:
			_free_throw(p, me)
		return
	if b.holder == p.idx:
		if m.is_inbounder(p):
			_inbound(p, me)
		else:
			_handler(p, me, dt)
		return
	if b.state == Ball.St.LOOSE or (b.state == Ball.St.SHOT):
		_loose(p, me)
		return
	if m.off_team == p.team:
		_off_ball(p, me, dt)
	else:
		_defend(p, me, dt)


func _record() -> void:
	var h := m.holder()
	var pos := m.ball.pos
	var vel := Vector3.ZERO
	if h != null:
		pos = h.pos
		vel = h.vel
	elif m.ball.state == Ball.St.PASS and m.ball.pass_to >= 0:
		pos = m.players[m.ball.pass_to].pos
	_hist.push_back(pos)
	_hist_v.push_back(vel)
	_hist.pop_front()
	_hist_v.pop_front()


func _go(p: Player, target: Vector3, sprint: bool, slow_r := 0.9) -> float:
	var d := MathX.flat(target - p.pos)
	var l := d.length()
	if l < 0.12:
		p.inp.move = Vector3.ZERO
		return l
	p.inp.move = d / l * clampf(l / slow_r, 0.0, 1.0)
	p.inp.sprint = sprint and l > 2.0
	return l


func _nearest_def(p: Player, pt: Vector3) -> float:
	var bd := 99.0
	for o in m.players:
		if o.team == p.team:
			continue
		bd = minf(bd, MathX.flat_dist(o.pos, pt))
	return bd


func _lane_clear(p: Player, to: Vector3) -> bool:
	var a := p.pos
	var len := MathX.flat_dist(a, to)
	for o in m.players:
		if o.team == p.team:
			continue
		var c := MathX.seg_closest(MathX.flat(a), MathX.flat(to), MathX.flat(o.pos))
		var along := MathX.flat_dist(c, a)
		if along < 0.3:
			continue
		var w := 0.8 + 0.07 * along
		if along > len - 0.3:
			w = 0.7
		if MathX.flat_dist(c, o.pos) < w:
			return false
	return true


func _shot_value(p: Player, pt: Vector3, open_d: float) -> float:
	var sx := m.attack_sx(p.team)
	var d := Court.hoop_dist(pt, sx)
	var three := Court.is_three(pt, sx)
	var base := 0.0
	if d < 2.2:
		base = 0.62
	elif d < 5.5:
		base = lerpf(0.50, 0.43, MathX.remap01(d, 2.2, 5.5))
	elif not three:
		base = 0.39
	elif d < 8.3:
		base = 0.385 * p.shoot_k * p.rat.k("three")
	else:
		base = lerpf(0.33, 0.02, MathX.remap01(d, 8.3, 12.0)) * p.rat.k("three")
	if not three:
		base *= lerpf(p.rat.k("close"), p.shoot_k * p.rat.k("mid"), MathX.remap01(d, 2.0, 5.0))
	var open := MathX.remap01(open_d, 0.9, 2.5)
	return base * lerpf(0.42, 1.0, open) * (3.0 if three else 2.0)


# ----------------------------------------------------------- inbound
func _inbound(p: Player, me: Mem) -> void:
	if p.st_t < 0.9:
		return
	var best := -1
	var bs := -1e9
	for o in m.players:
		if o.team != p.team or o.idx == p.idx:
			continue
		var d := MathX.flat_dist(o.pos, p.pos)
		if d > 11.0 or d < 1.5:
			continue
		var open := _nearest_def(o, o.pos)
		var s := open * 1.0 - d * 0.25
		if not _lane_clear(p, o.pos):
			s -= 4.0
		if o.human:
			s += 1.5
		if o.slot <= 1:
			s += 0.8
		if s > bs:
			bs = s
			best = o.idx
	if best >= 0 and (bs > 0.0 or m.inb_t < 2.2):
		p.inp.pass_to = best


# ----------------------------------------------------------- ball handler
func _handler(p: Player, me: Mem, dt: float) -> void:
	var b := m.ball
	var sx := m.attack_sx(p.team)
	var hoop := p.hoop()
	var d := Court.hoop_dist(p.pos, sx)
	var hd := p.hoop_dir()
	var def := m.players[matchup_of(p.idx)]
	var near := m.nearest_opponent(p)
	var near_d := MathX.flat_dist(near.pos, p.pos)
	var front_d := 99.0     # nearest defender who is between me and the hoop
	for o in m.players:
		if o.team == p.team:
			continue
		var rel := o.pos - p.pos
		if rel.dot(hd) > -0.2:
			front_d = minf(front_d, MathX.flat(rel).length())
	var k := m.difficulty_of(p)

	# ---- in the shot: hold the button until the release ----
	if p.state == Player.St.SHOT:
		if not me.rel_set:
			me.rel_set = true
			me.release_at = p.sh_ideal + me.rel_err
		p.inp.shoot = p.st_t < me.release_at
		return
	if p.state == Player.St.PASS:
		return
	if me.got_tick != m.poss_tick_of(p):
		# just got the ball
		me.got_tick = m.poss_tick_of(p)
		me.caught_tick = m.tick_n
		me.pass_cd = 0.45
		me.hold_for = m.rng.randf_range(2.5, 5.5)
		me.drive_t = 0.0
		me.move_cd = m.rng.randf_range(0.5, 1.4)
	var since := (m.tick_n - me.caught_tick) * Match.DT

	# ---- a teammate is calling for it ----
	var caller: int = pass_call[p.team]
	if pass_call_t[p.team] > 0.0 and caller >= 0 and caller != p.idx and b.state == Ball.St.HELD and m.phase == Match.Ph.LIVE:
		pass_call_t[p.team] = 0.0
		p.inp.pass_to = caller
		me.pass_cd = 0.6
		return

	var in_front := p.pos.x * sx > 0.4
	var sc := m.shot_clock
	var hurry := MathX.remap01(24.0 - sc, 8.0, 20.0)
	var want_shot := 0.93 - 0.45 * hurry
	var stuck := p.state == Player.St.HOLD and not p.can_dribble
	var toward := MathX.flat(p.vel).dot(hd)
	var driving := toward > 2.3 and d < 6.5

	# ---- shoot? ----
	var sv := _shot_value(p, p.pos, front_d)
	var at_rim := d < 3.4 and toward > 2.3 and p.pos.x * sx < Court.RIM_X - 0.3
	if p.hop_t > 0.0:
		sv *= 1.15
	if m.phase == Match.Ph.LIVE and in_front and since > 0.25:
		var go := false
		if at_rim and (front_d > 0.85 or d < 2.6):
			go = true
		elif driving and d < 4.3 and d > 3.5 and front_d < 1.6 and front_d > 0.8:
			go = true       # floater over the help
		elif sv >= want_shot and p.speed() < 3.4 and toward < 2.0:
			go = true
		elif stuck and p.st_t > 1.4 and sv > 0.5:
			go = true
		elif sc < 1.5 or (m.clock < 1.3 and d < 11.0):
			go = true
		if go:
			_start_shot(p, me, k)
			return

	# ---- pass? ----
	if me.pass_cd <= 0.0 and b.state == Ball.St.HELD:
		var best := -1
		var bv := -1e9
		var safest := -1
		var sv_best := -1e9
		for o in m.players:
			if o.team != p.team or o.idx == p.idx:
				continue
			var od := MathX.flat_dist(o.pos, p.pos)
			if od < 2.2 or od > 12.0:
				continue
			if in_front and o.pos.x * sx < 0.4:
				continue    # no passes back over half court
			if not _lane_clear(p, o.pos + MathX.flat(o.vel) * 0.25):
				continue
			var open := _nearest_def(o, o.pos)
			var v := _shot_value(o, o.pos, open)
			var ohd := Court.hoop_dist(o.pos, sx)
			if (mem[o.idx].cut_t > 0.0 or mem[o.idx].roll_t > 0.0) and ohd < 5.0 and open > 1.0:
				v = maxf(v, 1.25)
			if v > bv:
				bv = v
				best = o.idx
			var safe := open - od * 0.08 + (0.6 if o.slot <= 1 else 0.0)
			if not in_front:
				safe += (o.pos.x - p.pos.x) * sx * 0.1
			if safe > sv_best:
				sv_best = safe
				safest = o.idx
		var pick := -1
		if best >= 0 and in_front:
			var edge := 1.02 - 0.3 * hurry
			# a driver who has drawn a second defender kicks it out
			if driving and front_d < 1.6:
				edge -= 0.2
			if bv >= edge and bv > sv + 0.15:
				pick = best
		if pick < 0 and safest >= 0:
			if stuck and p.st_t > 0.5:
				pick = safest
			elif in_front and since > me.hold_for and not driving and me.drive_t <= 0.0:
				pick = safest       # nothing here: swing it
			elif not in_front and near_d < 1.6 and since > 0.6 and sv_best > 2.0:
				pick = safest       # pressured in the backcourt
		if pick >= 0:
			p.inp.pass_to = pick
			me.pass_cd = 0.6
			return

	# ---- move ----
	var side_v := hd.cross(Vector3.UP)
	if p.state == Player.St.HOLD:
		if p.can_dribble and since > 0.35 and not stuck:
			# start the dribble away from the defender
			var away := side_v * (1.0 if (near.pos - p.pos).dot(side_v) < 0.0 else -1.0)
			p.inp.move = (hd * 0.6 + away * 0.8).normalized() if front_d < 1.8 else hd
		return
	if not in_front:
		var up_spot := set_spot(p.team, 0)
		_go(p, up_spot, near_d > 3.5 and front_d > 4.0, 0.5)
		_steer(p, 0.9)
		_keep_in(p)
		return
	var beaten := (def.pos - p.pos).dot(hd) < 0.2 or MathX.flat_dist(def.pos, p.pos) > 2.8
	var open_lane := m.lane_open(p)
	if me.drive_t > 0.0 or (open_lane and d < 9.5 and d > 1.5) or (beaten and d < 8.5 and front_d > 1.5):
		# attack the rim
		var aim := hoop - hd * 0.4
		if me.drive_t > 0.0 and not open_lane and not beaten:
			aim = p.pos + hd * 2.2 + side_v * me.drive_side * 2.6
		_go(p, aim, true, 0.3)
		if not open_lane:
			_steer(p, 0.6)
		if d < 4.4 and front_d < 1.2 and toward > 1.5 and me.move_cd <= 0.0 and b.state == Ball.St.HELD:
			# a defender has stepped in: spin off him or step back
			p.inp.stick = (p.fwd() if m.rng.randf() < 0.6 else -p.fwd())
			me.move_cd = 1.8
		_keep_in(p)
		return
	# probing: hold a spot, size the defender up, then make a move
	var home := set_spot(p.team, p.slot)
	if d > 9.5 or p.slot >= 3:
		home = set_spot(p.team, 0)
	home.z = clampf(home.z, -5.0, 5.0)
	var sway := sin(m.tick_n * 0.03 + p.idx * 1.7)
	_go(p, home + side_v * sway * 1.2, false, 1.5)
	if p.inp.move.length() < 0.3:
		p.inp.move = side_v * signf(sway) * 0.35
	_steer(p, 1.0)
	if me.move_cd <= 0.0 and near_d < 2.4 and d < 10.5 and b.state == Ball.St.HELD and p.state == Player.St.DRIBBLE:
		var r := m.rng.randf()
		var sd := p.side_sign()
		var right := MathX.right(p.yaw)
		var stick := Vector3.ZERO
		var new_side := -sd     # which way we go after the move
		if r < 0.34:
			stick = right * -sd                      # crossover
		elif r < 0.52:
			stick = (right * -sd - p.fwd()).normalized()   # between the legs
		elif r < 0.66:
			stick = (right * sd - p.fwd()).normalized()    # behind the back
			new_side = -sd
		elif r < 0.80:
			stick = right * sd                       # hesitation
			new_side = sd
		elif r < 0.90:
			stick = p.fwd()                          # spin
		else:
			stick = -p.fwd()                         # step back
			new_side = 0.0
		p.inp.stick = stick
		me.move_cd = m.rng.randf_range(1.0, 2.2)
		if new_side != 0.0:
			me.drive_t = 1.2
			# drive_side is in "hoop frame": + = hd x up
			me.drive_side = signf(right.dot(side_v)) * new_side
	_keep_in(p)


## Bend the wanted direction around defenders standing in the way.
func _steer(p: Player, strength: float) -> void:
	var mv := p.inp.move
	var l := mv.length()
	if l < 0.1:
		return
	var dir := mv / l
	var push := Vector3.ZERO
	for o in m.players:
		if o.team == p.team:
			continue
		var rel := MathX.flat(o.pos - p.pos)
		var dist := rel.length()
		if dist > 2.2 or dist < 0.01:
			continue
		var ahead := rel.dot(dir)
		if ahead < 0.0:
			continue
		var lat := rel - dir * ahead
		var ll := lat.length()
		if ll > 1.0:
			continue
		var away := -lat / ll if ll > 0.05 else dir.cross(Vector3.UP)
		push += away * (1.0 - ll / 1.0) * (1.0 - dist / 2.2) * 2.2
	if push != Vector3.ZERO:
		var nd := (dir + push * strength)
		if nd.length() > 0.05:
			p.inp.move = nd.normalized() * l


func _keep_in(p: Player) -> void:
	# the ball handler never drifts onto a line
	var mv := p.inp.move
	var look := p.pos + MathX.flat(p.vel) * 0.45
	var mz := Court.HALF_W - 1.5
	var mx := Court.HALF_L - 1.3
	if absf(look.z) > mz:
		var out := signf(look.z)
		var over := MathX.remap01(absf(look.z), mz, mz + 0.9)
		if mv.z * out > -over:
			mv.z = -out * over
	if absf(look.x) > mx:
		var outx := signf(look.x)
		var overx := MathX.remap01(absf(look.x), mx, mx + 0.9)
		if mv.x * outx > -overx:
			mv.x = -outx * overx
	if mv.length() > 1.0:
		mv = mv.normalized()
	p.inp.move = mv


func _start_shot(p: Player, me: Mem, k: float) -> void:
	p.inp.shoot = true
	# the CPU's release timing: a small error around perfect
	var err := m.rng.randfn(0.0, 0.040 / k)
	# the shot has not started yet, so its ideal time is estimated here and
	# corrected on the next tick
	me.release_at = 0.47 + err
	me.rel_err = err
	me.rel_set = false


func _free_throw(p: Player, me: Mem) -> void:
	if p.state == Player.St.SHOT:
		if not me.rel_set:
			me.rel_set = true
			me.release_at = p.sh_ideal + me.rel_err
		p.inp.shoot = p.st_t < me.release_at
	elif p.state == Player.St.HOLD and m.ph_t > 1.7:
		_start_shot(p, me, m.difficulty_of(p))
		me.rel_err *= 1.3


# ----------------------------------------------------------- off the ball
func _off_ball(p: Player, me: Mem, dt: float) -> void:
	var b := m.ball
	var sx := m.attack_sx(p.team)
	var h := m.holder()
	var hoop := p.hoop()
	# a pass is on its way to me: meet it
	if b.state == Ball.St.PASS and b.pass_to == p.idx:
		_go(p, b.pass_aim, false, 0.5)
		return
	if m.phase == Match.Ph.INBOUND:
		var ib := m.players[m.inbounder]
		var spot := set_spot(p.team, p.slot)
		if p.pos.x * sx < 0.0 or spot.x * sx > 0.0:
			pass
		if p.slot == 0 or (p.slot == 1 and m.inbounder % 5 == 0):
			# come to the ball and shake free
			var infield := -Vector3(signf(ib.pos.x) if absf(ib.pos.x) > Court.HALF_L else 0.0, 0, signf(ib.pos.z) if absf(ib.pos.z) > Court.HALF_W else 0.0)
			var tgt := ib.pos + infield * 4.5 + infield.cross(Vector3.UP) * 2.0 * sin(m.tick_n * 0.05)
			_go(p, Court.clamp_in(tgt, 1.0), false)
		else:
			_go(p, spot, false)
		return
	var spot2 := set_spot(p.team, p.slot)
	if h != null:
		var hd := Court.hoop_dist(h.pos, sx)
		var driving := hd < 6.0 and MathX.flat(h.vel).dot(h.hoop_dir()) > 2.0
		# ---- a called screen ----
		if screener[p.team] == p.idx and screen_call[p.team] > 0.0:
			var hdef := m.players[matchup_of(h.idx)]
			var side := (hdef.pos - h.pos).cross(Vector3.UP).normalized()
			if side.dot(p.pos - hdef.pos) < 0.0:
				side = -side
			var sp := hdef.pos + side * 0.62 + (hoop - hdef.pos).normalized() * 0.1
			var dist := _go(p, sp, true, 0.5)
			if dist < 0.45:
				p.screening = true
				p.inp.move = Vector3.ZERO
				me.screen_t = maxf(me.screen_t, 0.1)
			# the handler has come off it: roll
			if me.screen_t > 0.0 and MathX.flat_dist(h.pos, p.pos) < 1.6 and h.speed() > 2.5:
				screen_call[p.team] = 0.0
				me.roll_t = 2.2
			return
		if me.roll_t > 0.0:
			p.screening = false
			_go(p, hoop - (hoop - p.pos).normalized() * 1.3, true)
			return
		# ---- cuts ----
		if me.cut_t > 0.0:
			var tgt2 := hoop + Vector3(-sx * 0.9, 0, 0)
			if _go(p, tgt2, true) < 1.0:
				me.cut_t = 0.0
			return
		if me.cut_cd <= 0.0 and h.state == Player.St.DRIBBLE and not driving and p.slot != 0:
			me.cut_cd = m.rng.randf_range(5.0, 11.0)
			var mydef := m.players[matchup_of(p.idx)]
			var dd := MathX.flat_dist(mydef.pos, p.pos)
			var ball_watch := (mydef.pos - p.pos).dot(hoop - p.pos) < 0.5
			if (dd > 2.2 or ball_watch or m.rng.randf() < 0.25) and Court.hoop_dist(p.pos, sx) > 4.0 and not Court.in_lane(h.pos, sx):
				me.cut_t = 1.8
				return
		if driving:
			# space the floor for the drive: the big slides to the far side
			if p.slot == 4:
				var z := -signf(h.pos.z) * 2.6
				if absf(h.pos.z) < 0.5:
					z = 2.6
				spot2 = Vector3((Court.RIM_X - 0.6) * sx, 0, z)
		else:
			# drift a little so the defence has to keep moving
			spot2 += Vector3(sin(m.tick_n * 0.012 + p.idx * 2.1) * 0.8, 0, cos(m.tick_n * 0.010 + p.idx * 1.3) * 0.6)
		# the handler is next to my spot: clear to another one
		if MathX.flat_dist(h.pos, spot2) < 2.6 and p.slot != 0:
			spot2 = set_spot(p.team, 0) if h.slot != 0 else spot2 + (spot2 - h.pos).normalized() * 2.0
	var far := MathX.flat_dist(p.pos, spot2) > 7.0
	_go(p, Court.clamp_in(spot2, 0.7), far)


# ----------------------------------------------------------- loose balls, rebounds
func _loose(p: Player, me: Mem) -> void:
	var b := m.ball
	var sx_def := -m.attack_sx(p.team)      # the hoop I defend
	# where the ball will be reachable
	var land := b.pos
	var t := 0.0
	var v := b.vel
	var pt := b.pos
	for n in 40:
		v.y -= MathX.G * 0.05
		pt += v * 0.05
		t += 0.05
		if pt.y < 2.3 and v.y < 0.0:
			break
		if pt.y < Ball.R:
			break
	land = pt
	if b.state == Ball.St.SHOT:
		# it will come off the rim: guess a spot in front of the hoop
		var rimp := Court.rim(b.shot_side)
		land = rimp + (b.pos - rimp).normalized() * 0.2 - Vector3(b.shot_side, 0, 0) * 1.5
	land.y = 0.0
	land = Court.clamp_in(land, 0.4)
	# who goes: the two nearest of each team, bigs first under the hoop
	var rank := 0
	var myd := MathX.flat_dist(p.pos, land)
	for o in m.players:
		if o.team == p.team and o.idx != p.idx and MathX.flat_dist(o.pos, land) < myd:
			rank += 1
	var under_hoop := absf(land.x) > Court.RIM_X - 4.5 and absf(land.z) < 4.0
	var go := rank < 2 or (under_hoop and p.slot >= 3 and rank < 3)
	if b.state == Ball.St.SHOT and p.idx == b.shooter:
		go = false
	if go:
		var aim := land
		if b.state == Ball.St.LOOSE and b.pos.y < 1.2:
			aim = b.pos + MathX.flat(b.vel) * 0.25
		_go(p, aim, true, 0.35)
		# jump for it when it is coming down within reach
		var reach := p.body.stand_h + p.body.spine + p.body.arm_len
		var fd := MathX.flat_dist(b.pos, p.pos)
		if b.state == Ball.St.LOOSE and fd < 1.1 and b.pos.y > reach - 0.1 and b.pos.y < reach + 0.75 and b.vel.y < 1.0 \
				and p.state == Player.St.FREE and not m.shot_protected():
			p.inp.jump = true
	else:
		# get back or hold a spot
		if m.off_team == p.team:
			if b.state == Ball.St.SHOT and p.slot <= 1:
				_go(p, Vector3(0, 0, p.pos.z * 0.5), false)   # guards get back
			else:
				_go(p, set_spot(p.team, p.slot), false)
		else:
			_defend_spot(p, me)


# ----------------------------------------------------------- defence
func _defend(p: Player, me: Mem, dt: float) -> void:
	var b := m.ball
	var sx := -m.attack_sx(p.team)                  # hoop being defended
	var hoop := Court.hoop_floor(sx)
	var h := m.holder()
	var man := m.players[matchup_of(p.idx)]
	var k := m.difficulty_of(p)
	var target_idx := man.idx
	var on_ball := h != null and h.idx == man.idx
	if b.state == Ball.St.PASS and b.pass_to == man.idx:
		on_ball = true
	if m.zone[p.team]:
		_zone(p, me, hoop, sx)
		return
	if m.phase == Match.Ph.INBOUND:
		if man.idx == m.inbounder:
			var ib := m.players[m.inbounder]
			var spot := Court.clamp_in(ib.pos, 2.4)
			_go(p, spot, false)
			return
	if on_ball:
		_on_ball(p, me, man, hoop, k, dt)
		return
	# ---- off the ball: between man and hoop, sagging toward the ball ----
	var mp := man.pos
	var bp := b.pos
	if h != null:
		bp = h.pos
	var to_hoop := hoop - mp
	var md := to_hoop.length()
	var ball_d := MathX.flat_dist(mp, bp)
	var k1 := 0.17
	var k2 := 0.10
	if ball_d > 6.5:
		k1 = 0.26
		k2 = 0.2
	if md < 3.0:
		k1 = 0.25
		k2 = 0.05
	var pt := mp + to_hoop * k1 + MathX.flat(bp - mp) * k2
	# cutters are followed closely
	if mem[man.idx].cut_t > 0.0 or mem[man.idx].roll_t > 0.0:
		pt = mp + to_hoop.normalized() * 0.7
	# ---- help on a drive ----
	me.help = false
	if h != null and h.team != p.team:
		var hdist := MathX.flat_dist(h.pos, hoop)
		var hdef := m.players[matchup_of(h.idx)]
		var beaten := (hdef.pos - h.pos).dot(hoop - h.pos) < 0.3 or MathX.flat_dist(hdef.pos, h.pos) > 2.2
		var attacking := MathX.flat(h.vel).dot((hoop - h.pos).normalized()) > 1.8
		if hdist < 6.8 and beaten and attacking and hdef.idx != p.idx:
			# the helper is the defender nearest the driver's path to the rim
			var my := MathX.flat_seg_dist(h.pos, hoop, p.pos) + MathX.flat_dist(p.pos, hoop) * 0.35
			var best := true
			for o in m.players:
				if o.team != p.team or o.idx == p.idx or o.idx == hdef.idx:
					continue
				var oth := MathX.flat_seg_dist(h.pos, hoop, o.pos) + MathX.flat_dist(o.pos, hoop) * 0.35
				if oth < my:
					best = false
			if best:
				me.help = true
				var line := (h.pos - hoop).normalized()
				pt = hoop + line * minf(1.7, hdist * 0.5)
				_go(p, pt, true, 0.4)
				p.inp.stance = MathX.flat_dist(p.pos, pt) < 1.2
				_contest(p, me, h, k)
				return
	var dist := _go(p, Court.clamp_in(pt, 0.5), MathX.flat_dist(p.pos, pt) > 3.0)
	p.inp.stance = dist < 1.5 and ball_d < 7.5 and p.speed() < 3.5


func _defend_spot(p: Player, me: Mem) -> void:
	var sx := -m.attack_sx(p.team)
	var hoop := Court.hoop_floor(sx)
	var man := m.players[matchup_of(p.idx)]
	var pt := man.pos + (hoop - man.pos) * 0.3
	_go(p, Court.clamp_in(pt, 0.5), MathX.flat_dist(p.pos, pt) > 3.5)


func _on_ball(p: Player, me: Mem, man: Player, hoop: Vector3, k: float, dt: float) -> void:
	var b := m.ball
	# what the defender sees is a little old; a good move makes it older
	var delay := clampi(int(round(9.0 / k)), 3, 30)
	if m.last_move_by == man.idx and me.seen_move_tick != m.last_move_tick:
		me.seen_move_tick = m.last_move_tick
		var bite := 0.55 / k
		if m.last_move == "hesi":
			bite = 0.45 / k
		if m.rng.randf() < bite:
			me.freeze_t = m.rng.randf_range(0.20, 0.38) / k
			me.freeze_dir = MathX.flat(p.vel)
	var op := _hist[_hist.size() - 1 - delay]
	var ov := _hist_v[_hist_v.size() - 1 - delay]
	if b.state == Ball.St.PASS:
		op = man.pos
		ov = man.vel
	var mp := op + MathX.flat(ov) * (delay * Match.DT) * 0.8
	var to_hoop := hoop - mp
	var md := to_hoop.length()
	var gap := 1.3
	if md > 9.0:
		gap = 2.0
	elif md > 7.6:
		gap = 1.45
	if man.state == Player.St.HOLD and not man.can_dribble:
		gap = 0.95
	if b.state == Ball.St.PASS:
		gap = 1.3
	gap = minf(gap, md * 0.6)
	var pt := mp + to_hoop.normalized() * gap
	if me.freeze_t > 0.0:
		# bit on the move: keep sliding the wrong way
		p.inp.move = me.freeze_dir.normalized() * 0.8 if me.freeze_dir.length() > 0.3 else Vector3.ZERO
		p.inp.stance = true
		return
	var err := MathX.flat_dist(p.pos, pt)
	_go(p, pt, err > 2.2, 0.35)
	p.inp.stance = err < 1.9
	# stay out of a throw-in
	_contest(p, me, man, k)
	# reach for an exposed ball
	if me.steal_cd <= 0.0 and man.state == Player.St.DRIBBLE and m.phase == Match.Ph.LIVE:
		var bd := b.pos.distance_to(p.body.j[Body.CHEST])
		if bd < 0.95 * p.size and m.rng.randf() < 0.035 * k:
			p.inp.steal = true
			me.steal_cd = m.rng.randf_range(1.5, 3.5)


## Hands up or a jump when the man in front of me shoots.
func _contest(p: Player, me: Mem, shooter: Player, k: float) -> void:
	if shooter.state != Player.St.SHOT or shooter.sh_launched:
		me.jump_at = -1.0
		return
	var fd := MathX.flat_dist(p.pos, shooter.pos)
	if fd > 2.6:
		return
	p.inp.stick = Vector3(1, 0, 0)     # hands up
	if me.seen_shot_tick != m.last_shot_tick:
		me.seen_shot_tick = m.last_shot_tick
		me.jump_at = -1.0
		var chance := 0.38
		if shooter.shot == Player.Shot.LAYUP or shooter.shot == Player.Shot.DUNK:
			chance = 0.7
		if fd < 1.9 and m.rng.randf() < chance * k:
			# leave the floor just after the shooter does
			me.jump_at = shooter.sh_gather + m.rng.randf_range(0.0, 0.10) / k
			if shooter.shot == Player.Shot.LAYUP or shooter.shot == Player.Shot.DUNK:
				me.jump_at = shooter.sh_gather + 0.02
	if me.jump_at >= 0.0 and shooter.st_t >= me.jump_at - 0.09 and p.state == Player.St.FREE:
		p.inp.jump = true
		p.inp.move = Vector3.ZERO     # straight up
		me.jump_at = -1.0


func _zone(p: Player, me: Mem, hoop: Vector3, sx: float) -> void:
	var b := m.ball
	var bp := b.pos
	var h := m.holder()
	if h != null:
		bp = h.pos
	# 2-3: two up top, three along the back
	var l := Vector3.ZERO
	match p.slot:
		0: l = Vector3(-5.2, 0, 1.9)
		1: l = Vector3(-5.2, 0, -1.9)
		2: l = Vector3(-1.6, 0, 4.2)
		3: l = Vector3(-1.6, 0, -4.2)
		_: l = Vector3(-1.5, 0, 0)
	var spot := hoop + Vector3(l.x * sx, 0, l.z)
	# the whole zone shifts toward the ball
	spot += MathX.flat(bp - hoop) * 0.22
	var k := m.difficulty_of(p)
	if h != null and MathX.flat_dist(h.pos, spot) < 3.2:
		# the ball is in my area: play it
		var best := true
		for o in m.players:
			if o.team == p.team and o.idx != p.idx and MathX.flat_dist(o.pos, h.pos) < MathX.flat_dist(p.pos, h.pos) - 0.3:
				best = false
		if best:
			_on_ball(p, me, h, hoop, k, Match.DT)
			return
	var dist := _go(p, Court.clamp_in(spot, 0.5), false)
	p.inp.stance = dist < 1.2
	if h != null:
		_contest(p, me, h, k)
