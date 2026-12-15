class_name AI
## The CPU. It plays every player nobody is controlling, and it only ever
## writes an InputFrame, exactly like a person on a pad would.
##
## Team play, worked out once a tick (see _team_tick):
## - matchups: who guards whom. Natural matchups (slot for slot) reset at
##   every dead ball; transition pick-ups and pick-and-roll switches swap them.
## - spacing: the attackers off the ball share out five perimeter spots and a
##   dunker spot, so the floor stays spread wherever the ball goes.
## - pick and roll: a CPU team calls a screen for its handler now and then.
## Each player then reads the play from those (_handler, _off_ball, _defend,
## _loose).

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
	var pop_t := 0.0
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
	var spot_id := -1
	var help := false
	var post_t := 0.0
	var probe_dir := 1.0
	var attacker := true
	var post_ok := false
	var denied_t := 0.0
	var drive_pend := 0.0
	var shoot_pend := 0.0          # a shot has been asked for and not started yet
	var shoot_kind := ""
	var float_ok := false

# Spots of the half-court offence, in "hoop frame": x is metres out from the
# rim toward half court, z across the floor (mirrored with the end of the floor).
const SPOTS := [
	Vector2(7.9, 0.0),     # 0 top of the key
	Vector2(5.4, 5.4),     # 1 wing
	Vector2(5.4, -5.4),    # 2 wing
	Vector2(0.5, 6.95),    # 3 corner
	Vector2(0.5, -6.95),   # 4 corner
	Vector2(0.3, 2.9),     # 5 dunker spot
	Vector2(0.3, -2.9),    # 6 dunker spot
]
const SLOT_SPOT := [0, 1, 2, 4, 5]

var m: Match
var mem: Array[Mem] = []
var screen_call := [0.0, 0.0]       # time left on a called screen, per team
var screener := [-1, -1]
var pass_call := [-1, -1]           # a person calling for the ball, per team
var pass_call_t := [0.0, 0.0]
var guard: Array[int] = []          # defender idx -> the attacker he guards
var poss_t := 0.0                   # seconds since the ball changed teams
var _last_off := -1
var _assign_cd := 0.0
var _swap_cd := 0.0
var _cpu_screen_cd := [5.0, 5.0]
var explore := OS.get_environment("PASS_EXPLORE") != ""   # tests/pass_probe.gd: throw risky passes too
var shot_why := {}                  # why the CPU shot, for tests/ai_stats.gd
var _hist: Array[Vector3] = []      # ball handler position history (reaction delay)
var _hist_v: Array[Vector3] = []


func _init(match_: Match) -> void:
	m = match_
	for i in 10:
		mem.append(Mem.new())
		guard.append(matchup_of(i))
	for i in 40:
		_hist.append(Vector3.ZERO)
		_hist_v.append(Vector3.ZERO)


func on_dead_ball() -> void:
	for me in mem:
		me.cut_t = 0.0
		me.drive_t = 0.0
		me.screen_t = 0.0
		me.roll_t = 0.0
		me.pop_t = 0.0
		me.freeze_t = 0.0
		me.jump_at = -1.0
		me.help = false
		me.spot_id = -1
		me.post_t = 0.0
	for p in m.players:
		p.screening = false
	screen_call = [0.0, 0.0]
	screener = [-1, -1]
	# everybody finds his own man again
	for i in 10:
		guard[i] = matchup_of(i)


func call_screen(team: int) -> void:
	if screen_call[team] > 0.0:
		return
	var h := m.holder()
	if h == null or h.team != team:
		return
	# the big comes to set it; a guard sets it when the big has the ball
	var pick := team * 5 + 4
	if h.idx == pick:
		pick = team * 5 + 3
	screen_call[team] = 6.0
	screener[team] = pick


func matchup_of(idx: int) -> int:
	return (1 - idx / 5) * 5 + idx % 5


## The defender who has this attacker right now.
func defender_of(att: int) -> Player:
	var t0 := (1 - att / 5) * 5
	for d in range(t0, t0 + 5):
		if guard[d] == att:
			return m.players[d]
	return m.players[matchup_of(att)]


func _spot_world(team: int, id: int) -> Vector3:
	var sx := m.attack_sx(team)
	var s: Vector2 = SPOTS[id]
	return Vector3((Court.RIM_X - s.x) * sx, 0, s.y * sx)


## Half-court spots of the offence (top, two wings, corner, dunker spot).
func set_spot(team: int, slot: int) -> Vector3:
	return _spot_world(team, SLOT_SPOT[slot])


## Once a tick, before anyone thinks (also when people control some players).
func begin_tick(dt: float) -> void:
	for t in 2:
		pass_call_t[t] = maxf(pass_call_t[t] - dt, 0.0)
	_team_tick(dt)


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
	me.pop_t = maxf(me.pop_t - dt, 0.0)
	me.freeze_t = maxf(me.freeze_t - dt, 0.0)
	me.steal_cd = maxf(me.steal_cd - dt, 0.0)
	me.pass_cd = maxf(me.pass_cd - dt, 0.0)
	me.drive_pend = maxf(me.drive_pend - dt, 0.0)
	me.shoot_pend = maxf(me.shoot_pend - dt, 0.0)
	p.screening = false
	if m.scenario != "" and Scenarios.drive(m, p):
		return
	if m.phase == Match.Ph.SCORED and m.ph_t > 0.2 and p.can_celebrate():
		# most CPU shooters celebrate a green; the pick is random
		if p.celeb_pref != 0:
			p.inp.celebrate = p.pick_celeb()
		elif m.rng.randf() < 0.75:
			p.inp.celebrate = 1 + m.rng.randi() % Player.CELEB_COUNT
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


# ----------------------------------------------------------- team play
func _team_tick(dt: float) -> void:
	_record()
	poss_t += dt
	_swap_cd = maxf(_swap_cd - dt, 0.0)
	for t in 2:
		screen_call[t] = maxf(screen_call[t] - dt, 0.0)
		_cpu_screen_cd[t] = maxf(_cpu_screen_cd[t] - dt, 0.0)
	if m.off_team != _last_off:
		_last_off = m.off_team
		poss_t = 0.0
		for me in mem:
			me.spot_id = -1
	if m.phase != Match.Ph.LIVE or m.off_team < 0:
		return
	_assign_cd -= dt
	if _assign_cd <= 0.0:
		_assign_cd = 0.25
		_assign_spots(m.off_team)
	_stop_the_ball()
	_cpu_screens()
	_screen_switch()


## Share the spots out among the attackers who don't have the ball: the
## handler's area is left to him, the big takes the dunker spot on the far
## side and the rest fill the perimeter spots nearest to them.
func _assign_spots(team: int) -> void:
	var h := m.holder()
	if h == null or h.team != team:
		return
	var free: Array[int] = []
	for id in 5:
		if MathX.flat_dist(_spot_world(team, id), h.pos) > 3.4:
			free.append(id)
	var movers: Array[Player] = []
	var big := -1
	for p in m.players:
		if p.team != team or p.idx == h.idx:
			continue
		if p.slot == 4 and big < 0:
			big = p.idx
			continue
		movers.append(p)
	if big >= 0:
		var a := _spot_world(team, 5)
		var c := _spot_world(team, 6)
		var pick := 5 if MathX.flat_dist(a, h.pos) > MathX.flat_dist(c, h.pos) else 6
		mem[big].spot_id = pick
	else:
		free.append(5 if MathX.flat_dist(_spot_world(team, 5), h.pos) > MathX.flat_dist(_spot_world(team, 6), h.pos) else 6)
	while free.size() < movers.size():
		free.append(6 if not free.has(6) else 5)
	# best assignment by total distance; keeping one's spot is cheaper
	var best_cost := 1e9
	var best: Array = []
	for perm in _perms(free, movers.size()):
		var c := 0.0
		for i in movers.size():
			var sp := _spot_world(team, perm[i])
			c += MathX.flat_dist(movers[i].pos, sp)
			if mem[movers[i].idx].spot_id != perm[i]:
				c += 1.5
		if c < best_cost:
			best_cost = c
			best = perm
	for i in movers.size():
		mem[movers[i].idx].spot_id = best[i]


static func _perms(items: Array, k: int) -> Array:
	if k == 0:
		return [[]]
	var out := []
	for i in items.size():
		var rest := items.duplicate()
		rest.remove_at(i)
		for tail in _perms(rest, k - 1):
			out.append([items[i]] + tail)
	return out


## In transition the first man back stops the ball, whoever he was guarding.
func _stop_the_ball() -> void:
	var h := m.holder()
	if h == null or poss_t > 9.0 or _swap_cd > 0.0:
		return
	var dteam := 1 - h.team
	var hoop := Court.hoop_floor(m.attack_sx(h.team))
	var hd := MathX.flat_dist(h.pos, hoop)
	var cur := defender_of(h.idx)
	var cur_back := MathX.flat_dist(cur.pos, hoop) < hd + 0.5
	if cur_back and MathX.flat_dist(cur.pos, h.pos) < 4.5:
		return
	var best: Player = null
	var bd := 1e9
	for o in m.players:
		if o.team != dteam or o.idx == cur.idx or m.players[o.idx].human:
			continue
		if MathX.flat_dist(o.pos, hoop) > hd - 0.5:
			continue    # not back yet
		var d := MathX.flat_dist(o.pos, h.pos)
		if d < bd:
			bd = d
			best = o
	if best != null and bd < 7.0 and not cur.human:
		_swap(best.idx, cur.idx)


func _swap(d1: int, d2: int) -> void:
	var t := guard[d1]
	guard[d1] = guard[d2]
	guard[d2] = t
	_swap_cd = 1.5


## A CPU team runs a pick and roll for its handler now and then.
func _cpu_screens() -> void:
	var t := m.off_team
	if m.team_has_seat(t) or screen_call[t] > 0.0 or _cpu_screen_cd[t] > 0.0:
		return
	var h := m.holder()
	if h == null or h.team != t or h.state != Player.St.DRIBBLE:
		return
	var d := Court.hoop_dist(h.pos, m.attack_sx(t))
	if poss_t < 4.0 or m.shot_clock > 20.5 or m.shot_clock < 6.0 or d < 6.5 or d > 10.5:
		return
	if m.rng.randf() < 0.012:
		call_screen(t)
		_cpu_screen_cd[t] = m.rng.randf_range(7.0, 12.0)


## Pick and roll defence: the screener's man drops; if the handler's man is
## caught on the screen and the drop man is right there, they switch.
func _screen_switch() -> void:
	var t := m.off_team
	if screen_call[t] <= 0.0 or _swap_cd > 0.0:
		return
	var h := m.holder()
	var s: int = screener[t]
	if h == null or h.team != t or s < 0 or mem[s].screen_t <= 0.0:
		return
	var hdef := defender_of(h.idx)
	var sdef := defender_of(s)
	if hdef.human or sdef.human:
		return
	var hoop := Court.hoop_floor(m.attack_sx(t))
	var caught := MathX.flat_dist(hdef.pos, m.players[s].pos) < 1.1 and MathX.flat_dist(hdef.pos, h.pos) > 1.9
	var behind := MathX.flat_dist(hdef.pos, hoop) > MathX.flat_dist(h.pos, hoop) + 0.6
	if (caught or behind) and MathX.flat_dist(sdef.pos, h.pos) < 2.6:
		_swap(hdef.idx, sdef.idx)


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


# ----------------------------------------------------------- helpers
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


## How open a shot at pt would be: the distance of the nearest defender,
## less what he will close while the shot goes up; a man behind the shooter
## (on the far side from the hoop) counts for less.
func _open_at(p: Player, pt: Vector3) -> float:
	var hoop := p.hoop()
	var hd := MathX.flat(hoop - pt).normalized()
	var best := 99.0
	for o in m.players:
		if o.team == p.team:
			continue
		var rel := MathX.flat(o.pos - pt)
		var d := rel.length()
		var closing := 0.0
		if d > 0.05:
			closing = maxf(-MathX.flat(o.vel).dot(rel / d), 0.0)
		var e := d - closing * 0.28
		if rel.dot(hd) < -0.3:
			e = e * 1.5 + 0.3
		best = minf(best, maxf(e, 0.0))
	return best


## Lane check for a pass: could a defender get a hand on the ball on its way?
## Everybody keeps moving while the pass winds up, so the check is made from
## where people will be at the release, both where each defender is and where
## he is heading. The distances come from tests/pass_probe.gd: 9,000 risky
## passes, and how close a defender had to be to tip or steal them. Next to
## the passer a defender within about 1 m gets a hand on it; further out the
## ball is quicker than he is, and at the catch it is almost never touched.
const PASS_CLEAR_NEAR := 1.1
const PASS_CLEAR_MID := 1.25
const PASS_CLEAR_CATCH := 0.6
# the receiver's own man jumps the pass as soon as it is thrown
const PASS_CLEAR_MID_MAN := 1.5
const PASS_CLEAR_CATCH_MAN := 0.9

func _pass_safe(p: Player, r: Player) -> bool:
	const WIND := 0.13
	var from := p.pos + MathX.flat(p.vel) * WIND
	var d := MathX.flat_dist(from, r.pos)
	var spd := 12.5 + minf(d, 12.0) * 0.35
	var T := maxf(d / spd, 0.12)
	var to := Court.clamp_in(r.pos + MathX.flat(r.vel) * (T + WIND) * 0.85, 0.5)
	var len := MathX.flat_dist(from, to)
	if len < 0.5:
		return false
	# a pass to a man on a line can sail out
	if not Court.in_bounds(r.pos, 0.7) and len > 4.0:
		_dbg_fail("line")
		return false
	var a := MathX.flat(from)
	var bpt := MathX.flat(to)
	for o in m.players:
		if o.team == p.team:
			continue
		var op := MathX.flat(o.pos + o.vel * WIND)
		var c := MathX.seg_closest(a, bpt, op)
		var along := MathX.flat_dist(c, a)
		var lat := MathX.flat_dist(c, op)
		var opp := op + MathX.flat(o.vel) * (along / spd)
		var latp := MathX.flat_dist(MathX.seg_closest(a, bpt, opp), opp)
		var his_man := guard[o.idx] == r.idx
		var clear := PASS_CLEAR_MID_MAN if his_man else PASS_CLEAR_MID
		if along < 1.5:
			clear = PASS_CLEAR_NEAR
		elif along > len - 1.0:
			clear = PASS_CLEAR_CATCH_MAN if his_man else PASS_CLEAR_CATCH
		# a harder CPU reads the lanes a little better
		clear *= o.size * lerpf(1.1, 1.0, clampf(m.difficulty_of(p), 0.0, 1.0))
		if minf(lat, latp) < clear:
			_dbg_fail("near" if along < 1.5 else ("catch" if along > len - 1.0 else "mid"))
			return false
	return true


func _dbg_fail(k: String) -> void:
	if OS.get_environment("SWING_DEBUG") != "":
		shot_why["fail_" + k] = shot_why.get("fail_" + k, 0) + 1


func _shot_value(p: Player, pt: Vector3, open_d: float) -> float:
	var sx := m.attack_sx(p.team)
	var d := Court.hoop_dist(pt, sx)
	var three := Court.is_three(pt, sx)
	var base := 0.0
	if d < 2.2:
		base = 0.62 * p.finish_k
	elif d < 5.5:
		base = lerpf(0.48, 0.40, MathX.remap01(d, 2.2, 5.5))
	elif not three:
		base = 0.37
	elif d < 8.3:
		base = 0.375 * p.shoot_k * p.rat.k("three")
	else:
		base = lerpf(0.32, 0.02, MathX.remap01(d, 8.3, 12.0)) * p.rat.k("three")
	if not three and d >= 2.2:
		base *= lerpf(p.rat.k("close"), p.shoot_k * p.rat.k("mid"), MathX.remap01(d, 2.0, 5.0))
	elif d < 2.2:
		base *= p.rat.k("close")
	var open := MathX.remap01(open_d, 0.7, 2.0)
	return base * lerpf(0.40, 1.0, open) * (3.0 if three else 2.0)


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
		if not _pass_safe(p, o):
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
	var def := defender_of(p.idx)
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
	# waiting for the dribble to come up into the shot: square up for a
	# jumper (no drift, so it isn't a fade or a hook), keep going for a drive
	if me.shoot_pend > 0.0 and p.state == Player.St.DRIBBLE:
		p.inp.shoot = true
		if me.shoot_kind == "rim" or me.shoot_kind == "floater":
			p.inp.move = p.hoop_dir()
			p.inp.sprint = me.shoot_kind == "rim"
		else:
			p.inp.move = Vector3.ZERO
		return
	if me.got_tick != m.poss_tick_of(p):
		# just got the ball
		me.got_tick = m.poss_tick_of(p)
		me.caught_tick = m.tick_n
		me.pass_cd = 0.35
		me.hold_for = m.rng.randf_range(1.0, 3.0)
		me.drive_t = 0.0
		me.move_cd = m.rng.randf_range(0.5, 1.4)
		me.cut_t = 0.0
		me.roll_t = 0.0
		me.post_t = 0.0
		me.probe_dir = 1.0 if m.rng.randf() < 0.5 else -1.0
		# not every catch is a drive: guards look to attack more than the rest
		# a big only goes to work in the post now and then; mostly he kicks it out
		me.post_ok = m.rng.randf() < 0.35
		if p.slot >= 3:
			me.hold_for = minf(me.hold_for, 1.4)
		me.attacker = m.rng.randf() < (0.5 if p.slot <= 1 else (0.3 if p.slot <= 3 else 0.15))
		# catching on a closeout: attack it
		if def.speed() > 3.0 and MathX.flat(def.vel).dot(MathX.flat(p.pos - def.pos).normalized()) > 2.5 \
				and MathX.flat_dist(def.pos, p.pos) < 3.5 and Court.is_three(p.pos, sx) and m.rng.randf() < 0.45:
			me.drive_t = 1.4
			me.drive_side = 1.0 if (def.pos - p.pos).dot(hd.cross(Vector3.UP)) < 0.0 else -1.0
	var since := (m.tick_n - me.caught_tick) * Match.DT
	if me.drive_pend > 0.0 and (mem[def.idx].freeze_t > 0.0 or def.human and MathX.flat_dist(def.pos, p.pos) > 1.9):
		me.drive_pend = 0.0
		me.drive_t = 1.3
		me.float_ok = m.rng.randf() < 0.2

	# ---- a teammate is calling for it ----
	var caller: int = pass_call[p.team]
	if pass_call_t[p.team] > 0.0 and caller >= 0 and caller != p.idx and b.state == Ball.St.HELD and m.phase == Match.Ph.LIVE:
		pass_call_t[p.team] = 0.0
		p.inp.pass_to = caller
		me.pass_cd = 0.6
		return

	var in_front := p.pos.x * sx > 0.4
	var sc := m.shot_clock
	var hurry := MathX.remap01(24.0 - sc, 6.0, 16.0)
	var stuck := p.state == Player.St.HOLD and not p.can_dribble
	var toward := MathX.flat(p.vel).dot(hd)
	var driving := toward > 2.3 and d < 6.5
	var transition := poss_t < 7.0 and _defenders_back(p) < 4
	var open_here := _open_at(p, p.pos)

	# ---- shoot? ----
	var sv := _shot_value(p, p.pos, open_here)
	var three := Court.is_three(p.pos, sx)
	var at_rim := d < 3.4 and toward > 2.3 and p.pos.x * sx < Court.RIM_X - 0.3
	# a jumper needs set feet, and no drift toward a sideline he is next to
	var set_feet := p.speed() < 2.0 or (since < 0.8 and p.speed() < 2.8 and toward > -0.5)
	if absf(p.pos.z) > Court.HALF_W - 1.6 and p.vel.z * signf(p.pos.z) > 0.6:
		set_feet = false
	if absf(p.pos.x) > Court.HALF_L - 1.4 and p.vel.x * signf(p.pos.x) > 0.6:
		set_feet = false
	if p.hop_t > 0.0:
		sv *= 1.12
		set_feet = true
	# early in the clock only a good look; late, anything decent
	var want_shot := lerpf(0.99, 0.66, hurry)
	if since < 0.9 and three and open_here > 2.2:
		want_shot -= 0.06       # catch and shoot, wide open
	if m.phase == Match.Ph.LIVE and in_front and since > 0.25:
		var go := ""
		if at_rim and (front_d > 1.0 or d < 1.7 or (front_d > 0.6 and hurry > 0.6)):
			go = "rim"
		elif driving and me.float_ok and p.slot <= 2 and d < 4.4 and d > 3.4 and front_d < 1.9 and front_d > 0.9:
			go = "floater"      # floater over the help
		elif sv >= want_shot and set_feet and toward < 2.0 and toward > -1.0:
			go = "good look"
		elif three and since < 1.0 and open_here > 1.7 and p.shoot_k >= 1.0 and set_feet and sv > 0.82:
			go = "catch and shoot"
		elif p.slot == 4 and d < 4.6 and me.post_t > 1.8 and front_d < 1.4 and sv > 0.55:
			go = "post"         # post move: the hook over the man on his back
		elif stuck and p.st_t > 1.0 and sv > 0.55:
			go = "stuck"
		elif sc < 1.6 or (m.clock < 1.4 and d < 12.0):
			go = "clock"
		if go == "" and sv >= want_shot and toward < 2.0 and p.state == Player.St.DRIBBLE:
			# open, but drifting: stop and square up, shoot next
			p.inp.move = Vector3.ZERO
			_keep_in(p)
			return
		if go != "":
			if OS.get_environment("SHOT_DEBUG") != "":
				print("%.2f SHOOT p%d %s d=%.1f front=%.1f open=%.1f sv=%.2f toward=%.1f spd=%.1f st=%d sc=%.1f" % [m.tick_n / 60.0, p.idx, go, d, front_d, open_here, sv, toward, p.speed(), p.state, sc])
			shot_why[go] = shot_why.get(go, 0) + 1
			me.shoot_kind = go
			me.shoot_pend = 0.7 if p.state == Player.St.DRIBBLE else 0.0
			if go != "rim" and go != "floater":
				p.inp.move = Vector3.ZERO
			_start_shot(p, me, k)
			return

	# ---- pass? ----
	if me.pass_cd <= 0.0 and b.state == Ball.St.HELD:
		var pick := _choose_pass(p, me, sv, since, in_front, driving, stuck, front_d, near_d, hurry, transition)
		if pick >= 0:
			if OS.get_environment("PASS_DEBUG") != "":
				var o := m.players[pick]
				var ds := ""
				for q in m.players:
					if q.team != p.team:
						ds += " p%d(%.1f,%.1f v%.1f,%.1f)" % [q.idx, q.pos.x, q.pos.z, q.vel.x, q.vel.z]
				print("%.2f PASS p%d (%.1f,%.1f) -> p%d (%.1f,%.1f) st=%d safe=%s |%s" % [m.tick_n / 60.0, p.idx, p.pos.x, p.pos.z, o.idx, o.pos.x, o.pos.z, p.state, _pass_safe(p, o), ds])
			p.inp.pass_to = pick
			me.pass_cd = 0.6
			return

	# ---- move ----
	var side_v := hd.cross(Vector3.UP)
	if p.state == Player.St.HOLD:
		if p.can_dribble and since > 0.3 and not stuck:
			# start the dribble away from the defender
			var away := side_v * (1.0 if (near.pos - p.pos).dot(side_v) < 0.0 else -1.0)
			p.inp.move = (hd * 0.6 + away * 0.8).normalized() if front_d < 1.8 else hd
			if me.drive_t > 0.0:
				p.inp.move = (hd + side_v * me.drive_side * 0.7).normalized()
				p.inp.sprint = true
		return
	if not in_front or (transition and d > 9.0):
		# bring it up: push it in transition, walk it up against a set defence
		var up := Vector3((Court.RIM_X - 7.0) * sx, 0, clampf(p.pos.z * 0.5, -3.0, 3.0))
		if transition:
			up = hoop - hd * 1.0
		_go(p, up, transition or (near_d > 3.5 and front_d > 4.0), 0.5)
		_steer(p, 0.9)
		_keep_in(p)
		return
	var beaten := (def.pos - p.pos).dot(hd) < 0.2 or MathX.flat_dist(def.pos, p.pos) > 2.8
	var open_lane := m.lane_open(p)
	# ---- use a screen ----
	var s: int = screener[p.team]
	if screen_call[p.team] > 0.0 and s >= 0 and s != p.idx and me.drive_t <= 0.0:
		var sp := m.players[s]
		if mem[s].screen_t > 0.0:
			# come off the screener's shoulder, away from my man
			var rnd := (sp.pos - def.pos)
			rnd.y = 0.0
			rnd = rnd.normalized() if rnd.length() > 0.05 else side_v
			var aim := sp.pos + rnd * 1.3 + hd * 0.6
			if MathX.flat_dist(p.pos, sp.pos) < 1.4 or (sp.pos - p.pos).dot(hd) < 0.0:
				me.drive_t = 1.3
				me.drive_side = signf(rnd.dot(side_v))
			_go(p, aim, true, 0.4)
			_keep_in(p)
			return
		# wait for the screen: hold the ball up top, keep the dribble alive
		var wait := p.pos + side_v * sin(m.tick_n * 0.05) * 0.4
		_go(p, wait, false, 1.5)
		if p.inp.move.length() < 0.25:
			p.inp.move = side_v * me.probe_dir * 0.3
		_keep_in(p)
		return
	if me.drive_t > 0.0 or (open_lane and me.attacker and d < 7.5 and d > 1.5 and def.speed() < 3.0 and since > 0.8) or (beaten and d < 8.5 and front_d > 1.8):
		# attack the rim
		var aim2 := hoop - hd * 0.4
		if me.drive_t > 0.0 and not open_lane and not beaten:
			aim2 = p.pos + hd * 2.2 + side_v * me.drive_side * 2.4
		_go(p, aim2, true, 0.3)
		if not open_lane:
			_steer(p, 0.6)
		if d < 4.4 and front_d < 1.2 and toward > 1.5 and me.move_cd <= 0.0 and b.state == Ball.St.HELD and _room_for_move(p):
			# a defender has stepped in: spin off him or step back
			p.inp.stick = (p.fwd() if m.rng.randf() < 0.6 else -p.fwd())
			me.move_cd = 1.8
		_keep_in(p)
		return
	# ---- a big with the ball near the basket backs his man down ----
	if p.slot == 4 and me.post_ok and d < 5.2:
		me.post_t += dt
		var back_to := hoop - hd * 1.6
		_go(p, back_to, false, 1.2)
		p.inp.move *= 0.55
		_keep_in(p)
		return
	# probing: hold my area, size the defender up, then make a move
	var home := p.pos
	if me.spot_id >= 0:
		home = _spot_world(p.team, me.spot_id)
	if d > 9.0 or absf(home.z) > 5.0:
		home = _spot_world(p.team, 0) + side_v * clampf(p.pos.z * sx * 0.3, -2.5, 2.5)
	var sway := sin(m.tick_n * 0.03 + p.idx * 1.7)
	var amp := 1.4 if since < me.hold_for else 2.2     # nothing on: move to make an angle
	_go(p, home + side_v * sway * amp, false, 1.5)
	if p.inp.move.length() < 0.3:
		p.inp.move = side_v * signf(sway) * 0.35
	_steer(p, 1.0)
	if me.move_cd <= 0.0 and near_d < 2.4 and d < 10.5 and b.state == Ball.St.HELD and p.state == Player.St.DRIBBLE \
			and _room_for_move(p):
		var r := m.rng.randf()
		var sd := p.side_sign()
		var right := MathX.right(p.yaw)
		var stick := Vector3.ZERO
		var new_side := -sd     # which way we go after the move
		if r < 0.32:
			stick = right * -sd                      # crossover
		elif r < 0.48:
			stick = (right * -sd - p.fwd()).normalized()   # between the legs
		elif r < 0.62:
			stick = (right * sd - p.fwd()).normalized()    # behind the back
			new_side = -sd
		elif r < 0.80:
			stick = right * sd                       # hesitation
			new_side = sd
		elif r < 0.88:
			stick = p.fwd()                          # spin
		else:
			stick = -p.fwd()                         # step back
			new_side = 0.0
		p.inp.stick = stick
		me.move_cd = m.rng.randf_range(1.2, 2.6)
		if new_side != 0.0:
			# only go if the move gets the defender leaning (see below)
			me.drive_pend = 0.7
			# drive_side is in "hoop frame": + = hd x up
			me.drive_side = signf(right.dot(side_v)) * new_side
	_keep_in(p)


## Who gets the ball, if anyone. Returns a player index or -1.
func _choose_pass(p: Player, me: Mem, sv: float, since: float, in_front: bool, driving: bool, stuck: bool,
		front_d: float, near_d: float, hurry: float, transition: bool) -> int:
	var sx := m.attack_sx(p.team)
	var best := -1
	var bv := -1e9
	var safest := -1
	var sv_best := -1e9
	var ahead := -1
	for o in m.players:
		if o.team != p.team or o.idx == p.idx:
			continue
		var od := MathX.flat_dist(o.pos, p.pos)
		if od < 2.4 or od > 13.0:
			continue
		if in_front and o.pos.x * sx < 0.4:
			continue    # no passes back over half court
		if o.state != Player.St.FREE:
			continue
		var open := _open_at(o, o.pos)
		if not _pass_safe(p, o) and not (explore and m.rng.randf() < 0.5):
			continue
		var v := _shot_value(o, o.pos, open)
		var ohd := Court.hoop_dist(o.pos, sx)
		if (mem[o.idx].cut_t > 0.0 or mem[o.idx].roll_t > 0.0) and ohd < 4.5 and open > 1.1:
			v = maxf(v, 1.3)      # a cutter or a roller with a step on his man
		elif ohd < 2.9 and open > 1.7:
			v = maxf(v, 1.15)     # the dump-off to a big left alone by the rim
		if mem[o.idx].pop_t > 0.0 and open > 2.0:
			v += 0.08
		# a man whose defender is far away can attack the closeout
		if open > 3.5 and ohd < 9.0:
			v += 0.06
		if v > bv:
			bv = v
			best = o.idx
		var safe := minf(open, 4.0) - od * 0.08 + (0.5 if o.slot <= 1 else 0.0)
		if not in_front:
			safe += (o.pos.x - p.pos.x) * sx * 0.1
		if safe > sv_best:
			sv_best = safe
			safest = o.idx
		# transition: a man ahead of the play with nobody near him
		if transition and (o.pos.x - p.pos.x) * sx > 5.0 and open > 3.2 and ohd < 8.0:
			ahead = o.idx
	if ahead >= 0 and since > 0.15:
		return ahead
	if best >= 0 and in_front:
		var edge := 1.04 - 0.28 * hurry
		# a driver who has drawn a second defender kicks it out
		var margin := 0.18
		if driving and front_d < 1.7:
			edge -= 0.35
			margin = 0.05
		if bv >= edge and bv > sv + margin:
			return best
	if in_front and since > me.hold_for and OS.get_environment("SWING_DEBUG") != "":
		var why := "nosafe" if safest < 0 else ("driving" if driving or me.drive_t > 0.0 else ("screen" if screen_call[p.team] > 0.0 else ("low%.0f" % sv_best if sv_best <= 0.5 else ("hurry" if hurry >= 0.9 else "ok"))))
		shot_why["swing_" + why] = shot_why.get("swing_" + why, 0) + 1
	if safest >= 0:
		if stuck and p.st_t > 0.5:
			return safest
		if in_front and since > me.hold_for and not driving and me.drive_t <= 0.0 and screen_call[p.team] <= 0.0 \
				and sv_best > 0.5 and hurry < 0.9:
			return safest       # nothing here: swing it
		if not in_front and near_d < 1.6 and since > 0.6 and sv_best > 2.0:
			return safest       # pressured in the backcourt
	return -1


## How many defenders are back between the ball and the hoop.
func _defenders_back(p: Player) -> int:
	var hoop := p.hoop()
	var hd := MathX.flat_dist(p.pos, hoop)
	var n := 0
	for o in m.players:
		if o.team != p.team and MathX.flat_dist(o.pos, hoop) < hd + 0.5:
			n += 1
	return n


## A dribble move swings the ball wide: not next to a line, not at full speed.
func _room_for_move(p: Player) -> bool:
	var edge := minf(Court.HALF_W - absf(p.pos.z), Court.HALF_L - absf(p.pos.x))
	return edge > 2.2 and p.speed() < 4.6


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
	var look := p.pos + MathX.flat(p.vel) * 0.55
	var mz := Court.HALF_W - 1.5
	var mx := Court.HALF_L - 1.3
	if absf(look.z) > mz:
		var out := signf(look.z)
		var over := MathX.remap01(absf(look.z), mz, mz + 0.8)
		if mv.z * out > -over:
			mv.z = -out * over
	if absf(look.x) > mx:
		var outx := signf(look.x)
		var overx := MathX.remap01(absf(look.x), mx, mx + 0.8)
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
		if p.slot <= 2 and p.idx != m.inbounder:
			# come to the ball and shake free
			var infield := -Vector3(signf(ib.pos.x) if absf(ib.pos.x) > Court.HALF_L else 0.0, 0, signf(ib.pos.z) if absf(ib.pos.z) > Court.HALF_W else 0.0)
			# three of them, each working free in his own lane
			var off := (p.slot - 1) * 3.0
			var depth := 4.0 + (1.5 if p.slot == 2 else 0.0)
			var tgt := ib.pos + infield * depth + infield.cross(Vector3.UP) * (off + 1.3 * sin(m.tick_n * 0.05 + p.slot * 2.0))
			_go(p, Court.clamp_in(tgt, 1.0), false)
		else:
			_go(p, spot, false)
		return
	var spot2 := set_spot(p.team, p.slot)
	if me.spot_id >= 0:
		spot2 = _spot_world(p.team, me.spot_id)
	if h != null and h.team == p.team:
		var hd := Court.hoop_dist(h.pos, sx)
		var driving := hd < 6.5 and MathX.flat(h.vel).dot(h.hoop_dir()) > 2.0
		var h_front := h.pos.x * sx > 0.4
		# ---- transition: run the lanes ----
		if not h_front or (poss_t < 6.0 and _defenders_back(h) < 4):
			var lane := spot2
			if p.slot == 4 or me.spot_id >= 5:
				lane = hoop - Vector3(sx * 1.2, 0, 0) + Vector3(0, 0, signf(p.pos.z + 0.01) * 1.5)   # rim run
			_go(p, Court.clamp_in(lane, 0.7), MathX.flat_dist(p.pos, lane) > 3.0)
			return
		# ---- a called screen ----
		if screener[p.team] == p.idx and screen_call[p.team] > 0.0:
			var hdef := defender_of(h.idx)
			var side := (hdef.pos - h.pos).cross(Vector3.UP).normalized()
			if side.dot(p.pos - hdef.pos) < 0.0:
				side = -side
			var sp := hdef.pos + side * 0.62 + (hoop - hdef.pos).normalized() * 0.1
			var dist := _go(p, sp, true, 0.5)
			if dist < 0.45 or me.screen_t > 0.0:
				p.screening = true
				p.inp.move = Vector3.ZERO
				p.inp.sprint = false
				me.screen_t = maxf(me.screen_t, 0.1)
			# the handler has come off it: roll (a big) or pop (a shooter)
			if me.screen_t > 0.0 and MathX.flat_dist(h.pos, p.pos) < 1.7 and h.speed() > 2.3:
				screen_call[p.team] = 0.0
				if p.kind == "L" or p.slot == 4:
					me.roll_t = 2.4
				else:
					me.pop_t = 2.5
			return
		if me.roll_t > 0.0:
			p.screening = false
			_go(p, hoop - (hoop - p.pos).normalized() * 1.3, true)
			return
		if me.pop_t > 0.0:
			_go(p, spot2, true)
			return
		# ---- cuts ----
		if me.cut_t > 0.0:
			var tgt2 := hoop + Vector3(-sx * 0.9, 0, 0)
			if _go(p, tgt2, true) < 1.0:
				me.cut_t = 0.0
				me.cut_cd = m.rng.randf_range(4.0, 8.0)
			return
		if me.cut_cd <= 0.0 and h.state == Player.St.DRIBBLE and not driving and p.slot != 4 and screen_call[p.team] <= 0.0:
			me.cut_cd = m.rng.randf_range(5.0, 11.0)
			var mydef := defender_of(p.idx)
			var dd := MathX.flat_dist(mydef.pos, p.pos)
			# backdoor: my man is overplaying me or watching the ball
			var denied := (mydef.pos - p.pos).dot(h.pos - p.pos) > 0.4 and (mydef.pos - p.pos).dot(hoop - p.pos) < 0.3
			var ball_watch := (mydef.pos - p.pos).dot(hoop - p.pos) < 0.5
			if (dd > 2.4 or denied or ball_watch or m.rng.randf() < 0.2) and Court.hoop_dist(p.pos, sx) > 4.0 and not Court.in_lane(h.pos, sx):
				me.cut_t = 1.8
				return
		if driving:
			# drive and kick: a man on the drive side drifts to the corner,
			# the big slides to the far dunker spot, everybody else holds
			var dside := signf(h.pos.z * sx)
			var corner := 3 if dside > 0.0 else 4
			if me.spot_id == (1 if dside > 0.0 else 2) and absf(h.pos.z) < 4.0 and not _spot_taken(p, corner):
				spot2 = _spot_world(p.team, corner)
		else:
			# small moves so the defence has to keep adjusting
			spot2 += Vector3(sin(m.tick_n * 0.012 + p.idx * 2.1) * 0.6, 0, cos(m.tick_n * 0.010 + p.idx * 1.3) * 0.4)
			# my man is sitting in the passing lane: step off the line to get
			# an angle for the pass
			var mydef2 := defender_of(p.idx)
			var lane_a := MathX.flat(h.pos)
			var lane_b := MathX.flat(p.pos)
			var cl := MathX.seg_closest(lane_a, lane_b, MathX.flat(mydef2.pos))
			var denied := MathX.flat_dist(cl, mydef2.pos) < 1.3 and MathX.flat_dist(cl, lane_b) < 3.0
			me.denied_t = me.denied_t + Match.DT if denied else 0.0
			if denied and me.denied_t > 1.1 and p.slot != 4 and Court.hoop_dist(p.pos, sx) > 4.0 \
					and (mydef2.pos - p.pos).dot(hoop - p.pos) < 0.6 and MathX.flat_dist(h.pos, p.pos) < 9.0:
				# he is overplaying me: go backdoor
				me.denied_t = 0.0
				me.cut_t = 1.8
				me.cut_cd = m.rng.randf_range(4.0, 8.0)
				return
			if denied:
				var ldir := (lane_b - lane_a).normalized()
				var perp := ldir.cross(Vector3.UP)
				if perp.dot(mydef2.pos - p.pos) > 0.0:
					perp = -perp
				var step := Court.clamp_in(p.pos + perp * 1.5 + ldir * 0.3, 1.2)
				var crowded := false
				for t in m.players:
					if t.team == p.team and t.idx != p.idx and MathX.flat_dist(t.pos, step) < 2.6:
						crowded = true
				if not crowded:
					spot2 = step
	var far := MathX.flat_dist(p.pos, spot2) > 5.0
	_go(p, Court.clamp_in(spot2, 0.55), far, 1.2)


func _spot_taken(p: Player, id: int) -> bool:
	for o in m.players:
		if o.team == p.team and o.idx != p.idx and mem[o.idx].spot_id == id:
			return true
	return false


# ----------------------------------------------------------- loose balls, rebounds
func _loose(p: Player, me: Mem) -> void:
	var b := m.ball
	var my_hoop_sx := -m.attack_sx(p.team)      # the hoop I defend
	var shot_up := b.state == Ball.St.SHOT
	var off_rim := b.state == Ball.St.LOOSE and m.reb_pending
	# where the ball will be reachable
	var land := b.pos
	var t := 0.0
	var v := b.vel
	var pt := b.pos
	for n in 40:
		v.y -= MathX.G * 0.05
		pt += v * 0.05
		t += 0.05
		if pt.y < 2.6 and v.y < 0.0:
			break
		if pt.y < Ball.R:
			break
	land = pt
	if shot_up:
		# it will come off the rim: a long shot comes off long
		var rimp := Court.rim(b.shot_side)
		var sh := m.players[b.shooter] if b.shooter >= 0 else null
		var dir := -Vector3(b.shot_side, 0, 0)
		var long := 1.4
		if sh != null:
			dir = MathX.flat(sh.sh_origin - rimp).normalized()
			long = clampf(Court.hoop_dist(sh.sh_origin, b.shot_side) * 0.25, 1.0, 2.4)
		land = rimp + dir * long
	land.y = 0.0
	land = Court.clamp_in(land, 0.5)
	var hoop_sx := b.shot_side if (shot_up or off_rim) else my_hoop_sx
	var hoop := Court.hoop_floor(hoop_sx)
	var defending := (shot_up or off_rim) and b.shooter >= 0 and m.players[b.shooter].team != p.team

	# ---- the shot is up: box out, crash or get back ----
	if shot_up or (off_rim and b.pos.y > 2.9 and t > 0.2):
		if b.shooter == p.idx:
			if Court.hoop_dist(p.pos, b.shot_side) < 4.0:
				_go(p, land, true, 0.4)     # follow his own shot
			else:
				_go(p, Vector3(0, 0, p.pos.z * 0.4), false)
			return
		if defending:
			var man := m.players[guard[p.idx]]
			var md := Court.hoop_dist(man.pos, b.shot_side)
			if md < 6.5 and (man.state == Player.St.FREE or man.state == Player.St.LEAP):
				# find him, get between him and the rim, sit on him
				# sit between him and where the ball is coming down
				var to_ball := MathX.flat(land - man.pos)
				if to_ball.length() < 0.3:
					to_ball = MathX.flat(hoop - man.pos)
				var bx := man.pos + to_ball.normalized() * 0.7
				_go(p, Court.clamp_in(bx, 0.4), true, 0.3)
				p.inp.stance = MathX.flat_dist(p.pos, bx) < 0.8
			else:
				# my man is staying out: go to where it will come down
				var zone_pt := hoop + MathX.flat(land - hoop).normalized() * 1.9
				_go(p, Court.clamp_in(zone_pt, 0.5), true, 0.5)
			return
		# the shooting team: bigs crash, the guards get back
		if p.slot <= 1:
			_go(p, Vector3(-b.shot_side * 1.0, 0, p.pos.z * 0.4), false)
			return
		# the big crashes; a wing only if he is already right there
		if p.slot == 4 or (Court.hoop_dist(p.pos, b.shot_side) < 2.6 and p.slot == 3):
			var crash := land + Vector3(0, 0, signf(p.pos.z - land.z) * 0.6)
			_go(p, Court.clamp_in(crash, 0.5), true, 0.4)
			return
		var long_pt := hoop + MathX.flat(land - hoop).normalized() * 5.0
		_go(p, Court.clamp_in(long_pt, 0.8), false)
		return

	# ---- a free ball: the nearest go for it ----
	var rank := 0
	var myd := MathX.flat_dist(p.pos, land)
	for o in m.players:
		if o.team == p.team and o.idx != p.idx and MathX.flat_dist(o.pos, land) < myd:
			rank += 1
	var under_hoop := absf(land.x) > Court.RIM_X - 4.5 and absf(land.z) < 4.0
	var go := rank < 2 or (under_hoop and p.slot >= 3 and rank < 3)
	if off_rim and m.off_team != p.team and rank < 3:
		go = true      # the defence owns its glass
	if go:
		var aim := land
		if b.state == Ball.St.LOOSE and b.pos.y < 1.2:
			aim = b.pos + MathX.flat(b.vel) * 0.25
		aim = Court.clamp_in(aim, 0.3)
		var dist := _go(p, aim, true, 0.35)
		# near a line, slow down so the catch doesn't carry him out
		var edge := minf(Court.HALF_W - absf(p.pos.z), Court.HALF_L - absf(p.pos.x))
		if edge < 1.6 and dist < 2.0:
			p.inp.sprint = false
			p.inp.move *= 0.6
		# jump for it when it is coming down within reach
		var reach := p.body.stand_h + p.body.spine + p.body.arm_len
		var fd := MathX.flat_dist(b.pos, p.pos)
		var land_at := p.pos + MathX.flat(p.vel) * 0.75
		if b.state == Ball.St.LOOSE and fd < 1.1 and b.pos.y > reach - 0.1 and b.pos.y < reach + 0.75 and b.vel.y < 1.0 \
				and p.state == Player.St.FREE and not m.shot_protected() and Court.in_bounds(land_at, 0.25):
			p.inp.jump = true
			p.inp.move = Vector3.ZERO
	else:
		# get back or hold a spot
		if m.off_team == p.team:
			if off_rim and p.slot <= 1:
				_go(p, Vector3(-b.shot_side * 1.0, 0, p.pos.z * 0.4), false)
			else:
				var sp := set_spot(p.team, p.slot) if me.spot_id < 0 else _spot_world(p.team, me.spot_id)
				_go(p, sp, false)
		else:
			_defend_spot(p, me)


# ----------------------------------------------------------- defence
func _defend(p: Player, me: Mem, dt: float) -> void:
	var b := m.ball
	var sx := -m.attack_sx(p.team)                  # hoop being defended
	var hoop := Court.hoop_floor(sx)
	var h := m.holder()
	var man := m.players[guard[p.idx]]
	var k := m.difficulty_of(p)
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
	var bp := b.pos
	if h != null:
		bp = h.pos
	# ---- transition: the ball is past me, sprint back first ----
	if m.phase == Match.Ph.LIVE and poss_t < 8.0:
		var my_h := MathX.flat_dist(p.pos, hoop)
		var ball_h := MathX.flat_dist(bp, hoop)
		if my_h > ball_h + 1.0 and not (on_ball and MathX.flat_dist(p.pos, bp) < 2.5):
			# fan out across the paint and the elbows, not all on one line
			var line := MathX.flat(bp - hoop).normalized()
			var across := line.cross(Vector3.UP)
			const BACK := [Vector2(5.0, 0.0), Vector2(4.0, 2.6), Vector2(4.0, -2.6), Vector2(1.8, -1.6), Vector2(1.5, 1.6)]
			var bk: Vector2 = BACK[p.slot]
			var back := hoop + line * minf(bk.x, ball_h * 0.7) + across * bk.y * signf(-m.attack_sx(p.team))
			_go(p, Court.clamp_in(back, 0.6), true, 0.6)
			return
	if on_ball:
		_on_ball(p, me, man, hoop, k, dt)
		return
	# ---- pick and roll: the screener's man drops to protect the rim ----
	var ot := 1 - p.team
	if h != null and screen_call[ot] > 0.0 and screener[ot] == man.idx and MathX.flat_dist(h.pos, man.pos) < 3.2:
		var hd0 := MathX.flat_dist(h.pos, hoop)
		var drop := hoop + MathX.flat(h.pos - hoop).normalized() * clampf(hd0 * 0.55, 2.4, 4.6)
		_go(p, Court.clamp_in(drop, 0.5), true, 0.4)
		p.inp.stance = MathX.flat_dist(p.pos, drop) < 1.0
		_contest(p, me, h, k)
		return
	# ---- off the ball: ball - me - man ----
	var mp := man.pos
	var to_hoop := MathX.flat(hoop - mp)
	var md := to_hoop.length()
	var to_ball := MathX.flat(bp - mp)
	var ball_d := to_ball.length()
	var pt := mp
	if md < 3.2:
		# a man in the post: three-quarter him on the ball side
		pt = mp + to_ball.normalized() * 0.55 + to_hoop.normalized() * 0.35
	elif ball_d < 7.0:
		# one pass away: up the line, a hand in the passing lane
		pt = mp + to_ball.normalized() * 0.35 + to_hoop.normalized() * 1.1
	else:
		# two passes away: help side, toward the ball and the lane
		pt = mp + to_ball * 0.26 + to_hoop * 0.18
		if MathX.flat_dist(pt, mp) > 4.2:
			pt = mp + MathX.flat(pt - mp).normalized() * 4.2
	# cutters and rollers are followed closely
	if mem[man.idx].cut_t > 0.0 or mem[man.idx].roll_t > 0.0:
		pt = mp + to_hoop.normalized() * 0.8 + to_ball.normalized() * 0.3
	# ---- help on a drive ----
	me.help = false
	if h != null and h.team != p.team:
		var hdist := MathX.flat_dist(h.pos, hoop)
		var hdef := defender_of(h.idx)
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
	var dist := _go(p, Court.clamp_in(pt, 0.5), MathX.flat_dist(p.pos, pt) > 3.0, 0.7)
	p.inp.stance = dist < 1.5 and ball_d < 7.5 and p.speed() < 3.5


func _defend_spot(p: Player, me: Mem) -> void:
	var sx := -m.attack_sx(p.team)
	var hoop := Court.hoop_floor(sx)
	var man := m.players[guard[p.idx]]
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
	if b.state == Ball.St.PASS or b.holder != man.idx:
		op = man.pos
		ov = man.vel
	var mp := op + MathX.flat(ov) * (delay * Match.DT) * 0.8
	var to_hoop := hoop - mp
	var md := to_hoop.length()
	# tight on a shooter in range, off a man far from the basket
	var gap := 1.25
	if md > 9.5:
		gap = 2.1
	elif md > 7.6:
		gap = lerpf(1.15, 1.55, MathX.remap01(md, 7.6, 9.5)) / clampf(man.shoot_k, 0.85, 1.15)
	elif md < 4.0:
		gap = 0.95
	if man.state == Player.St.HOLD and not man.can_dribble:
		gap = 0.85     # dribble used: crowd him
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
	if err > 2.0:
		# closeout: sprint, then chop the feet with a hand high
		var approach := MathX.flat_dist(p.pos, man.pos)
		_go(p, pt, approach > 2.6, 0.35)
		if approach < 3.2 and Court.is_three(man.pos, -m.attack_sx(p.team)):
			p.inp.stick = Vector3(1, 0, 0)
			if approach < 2.4:
				p.inp.sprint = false
	else:
		_go(p, pt, false, 0.35)
	p.inp.stance = err < 1.9
	_contest(p, me, man, k)
	# reach for an exposed ball
	if me.steal_cd <= 0.0 and man.state == Player.St.DRIBBLE and m.phase == Match.Ph.LIVE:
		var bd := b.pos.distance_to(p.body.j[Body.CHEST])
		if bd < 0.95 * p.size and m.rng.randf() < 0.03 * k:
			p.inp.steal = true
			me.steal_cd = m.rng.randf_range(1.8, 3.8)


## Hands up or a jump when the man in front of me shoots.
func _contest(p: Player, me: Mem, shooter: Player, k: float) -> void:
	if shooter.state != Player.St.SHOT or shooter.sh_launched:
		me.jump_at = -1.0
		return
	var fd := MathX.flat_dist(p.pos, shooter.pos)
	if fd > 2.8:
		return
	p.inp.stick = Vector3(1, 0, 0)     # hands up
	# close to an arm's length in front of him, under control: running into
	# a shooter is a foul
	var front_pt := shooter.pos + MathX.flat(p.pos - shooter.pos).normalized() * 0.95
	if fd > 1.05:
		_go(p, front_pt, false, 0.9)
		p.inp.stance = fd < 1.6
	else:
		p.inp.move = Vector3.ZERO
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
	if me.jump_at >= 0.0 and shooter.st_t >= me.jump_at - 0.09 and p.state == Player.St.FREE \
			and (p.speed() < 1.6 or fd > 1.6):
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
