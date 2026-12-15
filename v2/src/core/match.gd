class_name Match
## The whole game as a deterministic simulation: ten players, one ball, the
## rules and the clocks. It never touches the scene tree. Feed it one
## InputFrame per human-controlled player each tick and read its state back.

enum Ph { LIVE, DEAD, INBOUND, SCORED, OVER, FT }

const REACH_FOUL := 0.12     # share of swipes at a held ball that are whistled
const BONUS := 5            # from this team foul of a quarter on, every foul gives two shots


## Somebody playing: the person at this machine (id 0) or a network peer.
## Each seat drives one player of its team; the CPU plays the rest.
class Seat:
	var id := 0
	var team := 0
	var ctrl := -1
	var inp := InputFrame.new()
	var p_switch := false
	var live := true          # false: the seat exists but the CPU plays for it this tick
	var lock := -1            # 0..4: always play this position (PG..C) of the team; -1 follow the ball
	var p_pass := false

const DT := 1.0 / 60.0

var players: Array[Player] = []
var ball := Ball.new()
var rng := RandomNumberGenerator.new()
var ai: AI

var score: Array[int] = [0, 0]
var quarter := 1
var quarter_len := 180.0
var clock := 180.0
var shot_clock := 24.0
var phase: int = Ph.DEAD
var ph_t := 0.0
var off_team := 0
var tick_n := 0

var human_team := 0          # team of the person at this machine, -1: none
var ctrl := -1               # index of the player that person controls
var seats: Array[Seat] = []
var local_lock := -1         # position the person at this machine is locked to (-1 none)
var difficulty := 1.0        # CPU sharpness, 0.6 easy .. 1.3 hard
var zone := [false, false]   # team plays a 2-3 zone instead of man to man

var inbounder := -1
var inb_team := 0
var inb_t := 0.0
var _next_inb_team := 0
var _next_inb_spot := Vector3.ZERO
var _next_is_period := false
var front_est := false
var bc_t := 0.0
var reb_pending := false
var last_move_by := -1
var last_move := ""
var last_move_tick := -1000
var last_shot_tick := -1000
var poss_start_tick := 0
var passes_this_poss := 0

var banner := ""
var banner_t := 0.0
var events: Array[Dictionary] = []      # for the view: sounds, cuts, swishes
var stats: Array[Dictionary] = [{}, {}]

var team_fouls: Array[int] = [0, 0]
var ft_shooter := -1
var ft_left := 0
var ft_total := 0
var ft_gap := 0.0
var foul_pend := false       # shooting foul called while the shot is still in the air
var foul_victim := -1
var foul_pts := 2
var _next_ft := false
var net_green := -1.0       # set on a machine that only displays a remote match
var _next_sc := 24.0
var _last_foul_tick := -1000
var scenario := ""
var ast_by := -1             # the last completed pass: who threw it, who caught it, when
var ast_to := -1
var ast_tick := -1000
var my_idx := -1             # your own player (Career), -1: none in this match
var lock_my := false         # the person at this machine only ever plays my_idx


## Put your own player in this match: his ratings, and (optionally) you play only him.
func set_my_player(idx: int, rt: Ratings, lock := false) -> void:
	my_idx = idx
	lock_my = lock
	players[idx].apply_ratings(rt)
var scen_t := 0.0
var freeze_clock := false


func setup(home: String, away: String, seed_: int, minutes := 3.0) -> void:
	rng.seed = seed_
	quarter_len = minutes * 60.0
	clock = quarter_len
	players.clear()
	for t in 2:
		var lineup := home if t == 0 else away
		for s in 5:
			var p := Player.new()
			p.setup(self, t * 5 + s, t, s, lineup.substr(s, 1))
			players.append(p)
		stats[t] = {"fga": 0, "fgm": 0, "tpa": 0, "tpm": 0, "fta": 0, "ftm": 0, "to": 0, "reb": 0, "stl": 0, "blk": 0, "pf": 0, "dunk": 0, "layup": 0, "hook": 0, "pass": 0}
	ai = AI.new(self)
	score = [0, 0]
	team_fouls = [0, 0]
	quarter = 1
	_setup_inbound(0, Vector3(-Court.HALF_L * attack_sx(0), 0, 2.0), false)


func attack_sx(team: int) -> float:
	var s := 1.0 if team == 0 else -1.0
	if quarter == 3 or quarter == 4:
		s = -s
	return s


func ev(type: String, data := {}) -> void:
	data["t"] = type
	events.append(data)


func sfx(name: String, vol: float) -> void:
	ev("sfx", {"name": name, "vol": vol})


func show_banner(text: String, t := 1.6) -> void:
	banner = text
	banner_t = t


# =====================================================================
func tick(human_in: InputFrame) -> void:
	var dt := DT
	tick_n += 1
	scen_t += dt
	ball.begin_tick()
	banner_t = maxf(banner_t - dt, 0.0)
	_local_seat(human_in)
	_update_control()
	ai.begin_tick(dt)
	for p in players:
		var st := seat_of(p.idx)
		p.human = st != null
		if st != null and st.live:
			p.inp.copy_from(st.inp)
		else:
			p.inp.clear()
			ai.think(p, dt)
	for st in seats:
		if st.live and st.inp.screen and off_team == st.team and phase == Ph.LIVE:
			ai.call_screen(st.team)
		var e_pass := st.inp.pass_btn and not st.p_pass
		st.p_pass = st.inp.pass_btn
		if st.live and st.lock >= 0 and e_pass and off_team == st.team and phase == Ph.LIVE and ball.holder != st.team * 5 + st.lock:
			ai.call_pass(st.team, st.team * 5 + st.lock)
	if phase == Ph.FT:
		# nobody moves on a free throw; a slow shooter is made to shoot
		for p in players:
			if p.idx != ft_shooter:
				p.inp.clear()
			else:
				p.inp.move = Vector3.ZERO
				p.inp.pass_btn = false
				p.inp.pass_to = -1
				p.inp.jump = false
				if ball.state == Ball.St.HELD and ph_t > 9.0:
					p.inp.shoot = ph_t < 9.47
	if phase == Ph.DEAD or phase == Ph.OVER:
		for p in players:
			p.inp.shoot = false
			p.inp.pass_btn = false
			p.inp.pass_to = -1
			p.inp.jump = false
	for p in players:
		p.think(dt)
	_collide_players()
	for p in players:
		p.integrate(dt)
		_clamp(p)
	if ball.state != Ball.St.HELD:
		ball.step(dt)
		if ball.ev_floor > 1.0:
			sfx("bounce", clampf(ball.ev_floor / 7.0, 0.1, 1.0))
		if ball.ev_rim > 0.5:
			sfx("rim", clampf(ball.ev_rim / 6.0, 0.15, 1.0))
		if ball.ev_board > 0.5:
			sfx("board", clampf(ball.ev_board / 6.0, 0.15, 1.0))
	for p in players:
		p.solve_pose(dt)
	_contacts()
	_rules(dt)


# ------------------------------------------------------------ seats
func seat(id: int) -> Seat:
	for st in seats:
		if st.id == id:
			return st
	return null


func add_seat(id: int, team: int) -> Seat:
	var st := seat(id)
	if st == null:
		st = Seat.new()
		st.id = id
		seats.append(st)
	st.team = team
	st.ctrl = -1
	return st


func remove_seat(id: int) -> void:
	for i in seats.size():
		if seats[i].id == id:
			seats.remove_at(i)
			return


func seat_of(player_idx: int) -> Seat:
	for st in seats:
		if st.ctrl == player_idx:
			return st
	return null


func team_has_seat(team: int) -> bool:
	for st in seats:
		if st.team == team:
			return true
	return false


func _local_seat(human_in: InputFrame) -> void:
	var ls := seat(0)
	if human_team < 0:
		if ls != null:
			remove_seat(0)
		return
	if ls == null or ls.team != human_team:
		ls = add_seat(0, human_team)
	ls.lock = local_lock
	if ls.lock < 0 and lock_my and my_idx >= 0 and players[my_idx].team == human_team:
		ls.lock = my_idx % 5      # your own player: you play him and nobody else (the CPU inbounds for you)
	ls.live = human_in != null
	if human_in != null:
		ls.inp.copy_from(human_in)
	else:
		ls.inp.clear()


func _update_control() -> void:
	# seats locked to a position go first, so nobody else takes their man
	for st in seats:
		if st.lock >= 0:
			var li := st.team * 5 + clampi(st.lock, 0, 4)
			st.ctrl = -1 if (_locked_by_other(st, li) or (li == inbounder and phase == Ph.INBOUND)) else li
	for st in seats:
		if st.lock >= 0:
			st.p_switch = st.inp.switch_btn
			continue
		var want := st.ctrl
		if want >= 0 and (players[want].team != st.team or _other_has(st, want) or _locked_by_other(st, want)):
			want = -1
		var e_switch := st.inp.switch_btn and not st.p_switch
		st.p_switch = st.inp.switch_btn
		if off_team == st.team:
			var pick := -1
			if ball.holder >= 0 and players[ball.holder].team == st.team:
				pick = ball.holder
			elif ball.state == Ball.St.PASS and ball.pass_to >= 0 and players[ball.pass_to].team == st.team:
				pick = ball.pass_to
			if pick >= 0 and _locked_by_other(st, pick):
				pick = -1
				if want < 0:
					want = _nearest_free(st, ball.pos, -1)
			if pick >= 0:
				if _claimant(pick, st.team) == st:
					want = pick
			elif ball.state == Ball.St.LOOSE or ball.state == Ball.St.SHOT:
				if e_switch or want < 0:
					want = _nearest_free(st, ball.pos, -1)
			if want == inbounder and phase == Ph.INBOUND:
				want = -1
		else:
			if want < 0 or e_switch:
				var target := ball.pos
				if ball.state == Ball.St.PASS and ball.pass_to >= 0:
					target = players[ball.pass_to].pos
				want = _nearest_free(st, target, want if e_switch else -1)
		if want < 0:
			want = _nearest_free(st, ball.pos, -1)
		st.ctrl = want
	var ls := seat(0)
	ctrl = ls.ctrl if ls != null else -1


func _other_has(st: Seat, idx: int) -> bool:
	for o in seats:
		if o != st and o.ctrl == idx:
			return true
	return false


func _locked_by_other(st: Seat, idx: int) -> bool:
	for o in seats:
		if o != st and o.lock >= 0 and o.team * 5 + o.lock == idx:
			return true
	return false


## Which seat of a team follows the ball to player `idx`.
func _claimant(idx: int, team: int) -> Seat:
	var own := seat_of(idx)
	if own != null:
		return own
	var best: Seat = null
	var bd := 1e9
	for st in seats:
		if st.team != team or st.lock >= 0:
			continue
		var d := 50.0
		if st.ctrl >= 0:
			d = MathX.flat_dist(players[st.ctrl].pos, players[idx].pos)
			if st.ctrl == ball.passer and ball.state == Ball.St.PASS:
				d = -1.0      # the passer's seat goes with the pass
		if d < bd:
			bd = d
			best = st
	return best


func _nearest_free(st: Seat, pt: Vector3, skip: int) -> int:
	var best := -1
	var bd := 1e9
	for p in players:
		if p.team != st.team or p.idx == skip or p.idx == inbounder or _other_has(st, p.idx) or _locked_by_other(st, p.idx):
			continue
		var d := MathX.flat_dist(p.pos, pt)
		if d < bd:
			bd = d
			best = p.idx
	return best


func on_possession_change() -> void:
	# on defence a person takes the man guarding the ball
	if ball.holder < 0:
		return
	for st in seats:
		if st.team != off_team and st.lock < 0:
			var want := st.team * 5 + ai.matchup_of(ball.holder) % 5
			if not _other_has(st, want):
				st.ctrl = want
				if st.id == 0:
					ctrl = want
			return


# ------------------------------------------------------------ queries
## A number that changes every time the ball changes hands.
var gain_n := 0


func poss_tick_of(_p: Player) -> int:
	return gain_n


func holder() -> Player:
	if ball.holder >= 0:
		return players[ball.holder]
	return null


func nearest_opponent(p: Player) -> Player:
	var best: Player = null
	var bd := 1e9
	for o in players:
		if o.team == p.team:
			continue
		var d := MathX.flat_dist(o.pos, p.pos)
		if d < bd:
			bd = d
			best = o
	return best


func def_look(p: Player) -> Vector3:
	var h := holder()
	if h != null and h.team != p.team:
		return h.pos
	return ball.pos


func shooter_near(p: Player) -> bool:
	var h := holder()
	if h == null or h.team == p.team or h.state != Player.St.SHOT:
		return false
	return MathX.flat_dist(h.pos, p.pos) < 2.3


func lane_open(p: Player) -> bool:
	var hp := p.hoop()
	for o in players:
		if o.team == p.team:
			continue
		if MathX.flat_seg_dist(p.pos, hp, o.pos) < 0.75 and (o.pos - p.pos).dot(hp - p.pos) > 0.0:
			return false
	return true


func can_shoot(p: Player) -> bool:
	return phase == Ph.LIVE or is_ft_shooter(p)


func is_ft_shooter(p: Player) -> bool:
	return phase == Ph.FT and ft_shooter == p.idx


## True while the rules forbid touching the ball: a shot on its way down
## above the rim, or a ball on the rim.
func shot_protected() -> bool:
	var b := ball
	if phase != Ph.LIVE and phase != Ph.FT:
		return false
	if b.state == Ball.St.SHOT:
		return b.past_apex and b.pos.y > Court.RIM_H + Ball.R * 0.5
	if b.state == Ball.St.LOOSE and reb_pending:
		var c := Court.rim(signf(b.pos.x))
		return b.pos.y > Court.RIM_H - 0.02 and MathX.flat_dist(b.pos, c) < Court.RIM_R + Ball.R
	return false


func dead_ball_carry(_p: Player) -> bool:
	return false


func is_inbounder(p: Player) -> bool:
	return phase == Ph.INBOUND and inbounder == p.idx


func on_move(p: Player, name: String) -> void:
	last_move_by = p.idx
	last_move = name
	last_move_tick = tick_n


func on_shot_start(p: Player) -> void:
	last_shot_tick = tick_n


func green_window(p: Player) -> float:
	if net_green >= 0.0:
		return net_green
	var w := 0.036 * p.shot_k()
	if p.shot == Player.Shot.FREE:
		return 0.032 * p.shot_k()
	if p.shot == Player.Shot.HOOK:
		w *= 0.9
	if p.shot == Player.Shot.FADE:
		w *= 0.8
	if p.hop_t > 0.0:
		w *= 1.1
	var d := Court.hoop_dist(p.sh_origin, attack_sx(p.team))
	w *= 1.0 - 0.35 * MathX.remap01(d, 7.5, 11.0)
	w *= 1.0 - 0.45 * _contest(p, ball.pos)
	return w


func pick_pass_target(p: Player, dir: Vector3) -> int:
	var best := -1
	var bs := -1e9
	var hp := p.hoop()
	for o in players:
		if o.team != p.team or o.idx == p.idx:
			continue
		var to := MathX.flat(o.pos - p.pos)
		var d := to.length()
		if d < 0.5:
			continue
		var s := -d * 0.04
		if dir.length() > 0.3:
			s += to.normalized().dot(dir.normalized()) * 2.5
		else:
			s -= MathX.flat_dist(o.pos, hp) * 0.05
		if s > bs:
			bs = s
			best = o.idx
	return best


# ------------------------------------------------------------ ball in / out of hands
func give_ball(p: Player) -> void:
	var was_inbound := phase == Ph.INBOUND
	if ball.state == Ball.St.PASS and ball.passer >= 0 and players[ball.passer].team == p.team and ball.passer != p.idx:
		stats[p.team]["pass"] += 1
		passes_this_poss += 1
		ast_by = ball.passer
		ast_to = p.idx
		ast_tick = tick_n
	elif ast_to != p.idx:
		ast_by = -1
	if reb_pending:
		_box(p.idx, "reb")
	gain_n += 1
	ball.state = Ball.St.HELD
	ball.holder = p.idx
	ball.vel = p.vel
	p.body.ball_pos = ball.pos
	p.body._ball_was = false
	p.can_dribble = true
	var changed := p.team != off_team
	if changed or reb_pending:
		if changed:
			shot_clock = 24.0
			front_est = false
			bc_t = 0.0
			poss_start_tick = tick_n
			passes_this_poss = 0
		else:
			shot_clock = maxf(shot_clock, 14.0)
		stats[p.team]["reb"] += 1 if reb_pending else 0
	reb_pending = false
	off_team = p.team
	ball.last_touch = p.idx
	ball.last_team = p.team
	ball.shooter = -1
	p.gain_ball()
	if was_inbound and p.idx != inbounder:
		phase = Ph.LIVE
		inbounder = -1
		shot_clock = 24.0
		front_est = false
		bc_t = 0.0
		poss_start_tick = tick_n
		passes_this_poss = 0
	if changed:
		on_possession_change()


func throw_pass(p: Player, t: int) -> void:
	var r := players[t]
	var from := ball.pos
	var d := MathX.flat_dist(from, r.pos)
	var spd := (12.5 + minf(d, 12.0) * 0.35) * p.rat.k("pass")
	var T := maxf(d / spd, 0.12)
	var aim := r.pos + MathX.flat(r.vel) * T * 0.85
	aim = Court.clamp_in(aim, 0.5)
	ball.pass_aim = Vector3(aim.x, 0, aim.z)
	aim.y = r.pos.y + 1.30 * r.size
	T = maxf(MathX.flat_dist(from, aim) / spd, 0.12)
	var v := MathX.launch_T(from, aim, T)
	ball.release(Ball.St.PASS, v)
	ball.pass_to = t
	ball.passer = p.idx
	ball.last_touch = p.idx
	ball.last_team = p.team
	r.expect_pass = T + 0.5
	sfx("pass", 0.5)


func _contest(p: Player, from: Vector3) -> float:
	var hd := p.hoop_dir()
	var c := 0.0
	for o in players:
		if o.team == p.team:
			continue
		var fd := MathX.flat_dist(o.pos, p.pos)
		if fd > 2.6:
			continue
		var front := (o.pos - p.pos).dot(hd)
		var k := 0.0
		for i in 2:
			var h := o.body.hand(i)
			if (h - from).dot(hd) < -0.25:
				continue
			k = maxf(k, 1.0 - MathX.remap01(h.distance_to(from), 0.22, 1.25))
		if front > 0.0:
			k = maxf(k, 0.30 * (1.0 - MathX.remap01(fd, 0.7, 1.9)))
		k = minf(k * o.rat.k("defense"), 1.0)
		c = maxf(c, k)
		o.contest_k = k
	return c


func shot_prob(p: Player, contest: float) -> float:
	var sx := attack_sx(p.team)
	var d := Court.hoop_dist(p.sh_origin, sx)
	var base := 0.0
	match p.shot:
		Player.Shot.LAYUP:
			base = 0.80 * p.finish_k * p.shot_k()
		Player.Shot.FLOATER:
			base = 0.50 * p.shot_k()
		Player.Shot.HOOK:
			base = lerpf(0.58, 0.44, MathX.remap01(d, 1.5, 4.5)) * p.finish_k * p.shot_k()
		Player.Shot.FREE:
			base = minf(0.74 * p.shot_k(), 0.93)
		_:
			if d < 5.5:
				base = lerpf(0.60, 0.46, MathX.remap01(d, 1.5, 5.5))
			elif d < 7.6:
				base = lerpf(0.46, 0.39, MathX.remap01(d, 5.5, 7.6))
			else:
				base = lerpf(0.39, 0.03, MathX.remap01(d, 7.6, 13.0))
			base *= p.shot_k()
			if p.shot == Player.Shot.FADE:
				base *= 0.85
	var w := green_window(p)
	var q := absf(p.sh_quality)
	var prob := base
	if p.shot == Player.Shot.LAYUP:
		prob = base
	elif q <= w:
		prob = maxf(base + 0.42, 0.92 if p.shot != Player.Shot.FREE else 0.95)
	else:
		prob = base * (1.0 - 0.8 * MathX.remap01(q, w, 0.20))
	prob *= 1.0 - 0.55 * contest
	return clampf(prob, 0.0, 0.99)


func launch_shot(p: Player) -> void:
	var sx := attack_sx(p.team)
	var rimp := Court.rim(sx)
	var from := ball.pos
	var ft := p.shot == Player.Shot.FREE
	var contest := 0.0 if ft else _contest(p, from)
	if p.shot == Player.Shot.HOOK:
		contest *= 0.75
	var prob := shot_prob(p, contest)
	var make := rng.randf() < prob
	var pts := 3 if Court.is_three(p.sh_origin, sx) else 2
	if ft:
		pts = 1
	var entry := 0.84
	if p.shot == Player.Shot.LAYUP:
		entry = 1.12
	elif p.shot == Player.Shot.FLOATER or p.shot == Player.Shot.HOOK:
		entry = 1.02
	var d := MathX.flat_dist(from, rimp)
	if d > 8.5:
		entry = 0.78
	var hd := MathX.flat(rimp - from)
	if hd.length() < 0.05:
		hd = p.hoop_dir()
	hd = hd.normalized()
	var side := hd.cross(Vector3.UP)
	var v := Vector3.ZERO
	var best := Vector3.ZERO
	for n in 14:
		var off := Vector3.ZERO
		if make:
			off = hd * rng.randf_range(-0.03, 0.05) + side * rng.randf_range(-0.035, 0.035)
		else:
			var kind := rng.randi() % 4
			var big := rng.randf_range(0.17, 0.30) * (1.0 + minf(absf(p.sh_quality) * 2.0, 0.6))
			match kind:
				0: off = hd * -big
				1: off = hd * (big * 0.9)
				2: off = side * big + hd * rng.randf_range(-0.08, 0.1)
				_: off = side * -big + hd * rng.randf_range(-0.08, 0.1)
		v = MathX.launch_entry(from, rimp + off, entry)
		if v == Vector3.ZERO:
			v = MathX.launch_T(from, rimp + off + Vector3.UP * 0.1, 0.55)
		best = v
		var res := Ball.predict(from, v, sx)
		if (res == 1) == make:
			break
	ball.release(Ball.St.SHOT, best)
	if make and p.shot != Player.Shot.LAYUP and p.sh_rel_t >= 0.0 and absf(p.sh_quality) <= green_window(p):
		ball.green = true
		# the effect is a setting or a pick seeded by the tick (no draw from rng)
		var pk := p.pick_fx()
		var fx: int = pk[0]
		var tier: int = pk[1]
		p.on_green(fx, tier)
		ev("green", {"by": p.idx, "team": p.team, "ft": ft, "fx": fx, "tier": tier})
	ball.shooter = p.idx
	ball.shot_pts = pts
	ball.shot_side = sx
	ball.last_touch = p.idx
	ball.last_team = p.team
	if ft:
		stats[p.team]["fta"] += 1
		ft_left -= 1
		if ft_left <= 0:
			# the last one is live off the rim
			phase = Ph.LIVE
			ph_t = 0.0
			ft_shooter = -1
	else:
		stats[p.team]["fga"] += 1
		_box(p.idx, "fga")
	if pts == 3:
		stats[p.team]["tpa"] += 1
		_box(p.idx, "tpa")
	if p.shot == Player.Shot.LAYUP:
		stats[p.team]["layup"] += 1
	if p.shot == Player.Shot.HOOK:
		stats[p.team]["hook"] += 1
	ev("shot", {"by": p.idx, "pts": pts, "contest": contest, "prob": prob, "make": make, "kind": p.shot})
	sfx("shot", 0.4)


func dunk(p: Player) -> void:
	var sx := attack_sx(p.team)
	var rimp := Court.rim(sx)
	var hd := p.hoop_dir()
	ball.pos = Vector3(rimp.x - hd.x * 0.02, maxf(ball.pos.y, rimp.y + 0.13), rimp.z - hd.z * 0.02)
	ball.release(Ball.St.SHOT, Vector3(hd.x * 0.6, -6.5, hd.z * 0.6))
	ball.shooter = p.idx
	ball.shot_pts = 2
	ball.shot_side = sx
	ball.last_touch = p.idx
	ball.last_team = p.team
	stats[p.team]["fga"] += 1
	_box(p.idx, "fga")
	stats[p.team]["dunk"] += 1
	ev("shot", {"by": p.idx, "pts": 2, "contest": 0.0, "prob": 1.0, "make": true, "kind": Player.Shot.DUNK})
	sfx("dunk", 1.0)


# ------------------------------------------------------------ bodies
func _collide_players() -> void:
	for a_i in players.size():
		var a := players[a_i]
		for b_i in range(a_i + 1, players.size()):
			var b := players[b_i]
			var dx := b.pos.x - a.pos.x
			var dz := b.pos.z - a.pos.z
			var rr := 0.29 * (a.size + b.size)
			var d2 := dx * dx + dz * dz
			if d2 >= rr * rr:
				continue
			if absf(a.pos.y - b.pos.y) > 1.2:
				continue
			var d := sqrt(d2)
			var n := Vector3(1, 0, 0)
			if d > 1e-4:
				n = Vector3(dx / d, 0, dz / d)
			var over := rr - d
			var wa := _mass(a)
			var wb := _mass(b)
			var sa := wb / (wa + wb)
			var sb := wa / (wa + wb)
			a.pos -= n * over * sa
			b.pos += n * over * sb
			var va := a.vel.dot(n)
			var vb := b.vel.dot(n)
			var closing := va - vb
			if a.team != b.team and closing > 0.0:
				_contact_foul(a, b, n)
			if closing > 0.0:
				a.vel -= n * closing * sa * 0.9
				b.vel += n * closing * sb * 0.9
				if closing > 4.2 and a.team != b.team:
					sfx("bump", clampf(closing / 8.0, 0.2, 1.0))


func _mass(p: Player) -> float:
	var w := p.size * p.size
	if p.screening or p.inp.stance:
		w *= 2.4
	if p.idx == inbounder:
		w *= 50.0
	if not p.grounded():
		w *= 0.7
	return w


func _clamp(p: Player) -> void:
	var m := 1.6
	if phase == Ph.INBOUND:
		if p.idx == inbounder:
			return
		m = -0.25
	p.pos.x = clampf(p.pos.x, -Court.HALF_L - m, Court.HALF_L + m)
	p.pos.z = clampf(p.pos.z, -Court.HALF_W - m, Court.HALF_W + m)


# ------------------------------------------------------------ hands on the ball
func _contacts() -> void:
	var b := ball
	if b.state == Ball.St.HELD:
		var h := players[b.holder]
		if h.cmd.ball_held:
			b.pos = h.body.ball_pos
		b.vel = h.vel
		_strips(h)
		_arm_hits(h)
		return
	if b.state == Ball.St.DRIBBLE:
		var dr := players[b.holder]
		dr.dribble_contact()
		if b.state == Ball.St.HELD:
			return
	# nearest players first
	var order: Array[Player] = []
	for p in players:
		if MathX.flat_dist(p.pos, b.pos) < 2.2:
			order.append(p)
	if order.is_empty():
		return
	order.sort_custom(func(x: Player, y: Player) -> bool:
		return x.body.j[Body.CHEST].distance_squared_to(b.pos) < y.body.j[Body.CHEST].distance_squared_to(b.pos))
	for p in order:
		if _touch(p):
			return


## One player against the free ball. Returns true when the ball changed state.
func _touch(p: Player) -> bool:
	var b := ball
	var mine := b.state == Ball.St.DRIBBLE and b.holder == p.idx
	if mine:
		return false
	if p.state == Player.St.STUN or phase == Ph.SCORED or phase == Ph.DEAD or phase == Ph.FT:
		return false
	var protected := shot_protected()
	if protected and not p.human:
		return false   # the CPU knows the rule and keeps its hands off
	if b.state == Ball.St.SHOT and not protected:
		if p.idx == b.shooter or p.team == players[b.shooter].team:
			return false
		if b.shot_pts == 1:
			return false
	if b.state == Ball.St.PASS and p.idx == b.passer and b.t_free < 0.3:
		return false
	var same := b.last_team == p.team
	# hands
	for i in 2:
		var hp := p.body.hand(i)
		var d := hp.distance_to(b.pos)
		var reach := 0.10
		if b.state == Ball.St.SHOT:
			reach += p.rat.over("block") * 0.002
		elif b.state == Ball.St.LOOSE:
			reach += p.rat.over("rebound") * 0.002
		if d > Ball.R + reach:
			continue
		if protected:
			_goaltend(p)
			return true
		match b.state:
			Ball.St.LOOSE:
				if p.grab_cd <= 0.0 and (p.state == Player.St.FREE or p.state == Player.St.LEAP) and (b.vel - p.vel).length() < 13.0:
					if not p.grounded() and not same:
						stats[p.team]["reb"] += 0
					give_ball(p)
					return true
			Ball.St.PASS:
				if p.team == players[b.passer].team:
					if p.state == Player.St.FREE or p.state == Player.St.LEAP:
						give_ball(p)
						return true
				elif p.state == Player.St.FREE or p.state == Player.St.LEAP:
					if (b.vel - p.vel).length() < 9.0 or rng.randf() < 0.35 * difficulty_of(p) * p.rat.k("steal") / players[b.passer].rat.k("pass"):
						stats[p.team]["stl"] += 1
						stats[1 - p.team]["to"] += 1
						_box(p.idx, "stl")
						_box(b.passer, "to")
						ev("steal", {"by": p.idx})
						give_ball(p)
					else:
						_deflect(p, hp, 0.4)
					return true
			Ball.St.SHOT:
				stats[p.team]["blk"] += 1
				_box(p.idx, "blk")
				ev("block", {"by": p.idx})
				sfx("block", 0.9)
				_deflect(p, hp, 0.5)
				return true
			Ball.St.DRIBBLE:
				# a hand got to the dribble
				if p.steal_t <= 0.0:
					continue
				var chance := 0.6 * p.rat.k("steal") / _handle_k(players[b.holder])
				if p.steal_t > 0.0 and p.steal_hit:
					continue
				p.steal_hit = true
				if rng.randf() < chance:
					var dr := players[b.holder]
					stats[p.team]["stl"] += 1
					stats[dr.team]["to"] += 1
					_box(p.idx, "stl")
					_box(dr.idx, "to")
					ev("steal", {"by": p.idx})
					dr.lose_ball("poked")
					_deflect(p, hp, 0.45)
					sfx("poke", 0.8)
					return true
	# the pass receiver gathers a ball that comes within his arms
	if b.state == Ball.St.PASS and b.pass_to == p.idx and (p.state == Player.St.FREE or p.state == Player.St.LEAP):
		var prev := b.pos - b.vel * DT
		var ch := p.body.j[Body.CHEST] - Vector3(0, 0.15 * p.size, 0)
		var c := MathX.seg_closest(prev, b.pos, ch)
		if c.distance_to(ch) < 0.55 * p.size:
			b.pos = c
			give_ball(p)
			return true
	# bodies deflect
	if b.state == Ball.St.SHOT:
		return false
	if b.state == Ball.St.PASS and (p.idx == b.passer or p.team == players[b.passer].team):
		return false
	if b.state == Ball.St.DRIBBLE and p.team == players[b.holder].team:
		return false
	if b.state == Ball.St.LOOSE and b.pos.y > 2.4:
		return false
	var j := p.body.j
	var hit := false
	var segs := [[Body.PELVIS, Body.CHEST, 0.15], [Body.HIP_L, Body.KN_L, 0.07], [Body.KN_L, Body.AN_L, 0.06],
		[Body.HIP_R, Body.KN_R, 0.07], [Body.KN_R, Body.AN_R, 0.06]]
	for s in segs:
		# a live dribble only dies on a defender's trunk, not on a shin it grazes
		if b.state == Ball.St.DRIBBLE and s[0] != Body.PELVIS:
			continue
		var c := MathX.seg_closest(j[s[0]], j[s[1]], b.pos)
		var dv := b.pos - c
		var l := dv.length()
		var rr: float = float(s[2]) * p.size * (0.55 if b.state == Ball.St.DRIBBLE else 1.0) + Ball.R
		if l < rr and l > 1e-4:
			var n := dv / l
			var rv := b.vel - p.vel
			var vn := rv.dot(n)
			b.pos = c + n * rr
			if vn < 0.0:
				rv -= n * vn * 1.35
				b.vel = rv * 0.92 + p.vel
				hit = true
	if hit:
		if b.state == Ball.St.DRIBBLE:
			var dr2 := players[b.holder]
			stats[dr2.team]["to"] += 1
			_box(dr2.idx, "to")
			dr2.lose_ball("body")
		elif b.state == Ball.St.PASS:
			b.state = Ball.St.LOOSE
		b.last_touch = p.idx
		b.last_team = p.team
		sfx("poke", 0.4)
		return b.state == Ball.St.LOOSE
	return false


## How hard a ball handler is to strip: 1.0 at a 75 handle, more above it.
func _handle_k(h: Player) -> float:
	return maxf(1.0 + h.rat.over("handle") * 0.012, 0.3)


## Add to one player's line for this game.
func _box(idx: int, key: String, n := 1) -> void:
	if idx >= 0 and idx < players.size():
		players[idx].box[key] = int(players[idx].box.get(key, 0)) + n


func difficulty_of(p: Player) -> float:
	return 1.0 if team_has_seat(p.team) else difficulty


func _deflect(p: Player, hand_pos: Vector3, e: float) -> void:
	var b := ball
	var n := b.pos - hand_pos
	if n.length() < 1e-4:
		n = Vector3.UP
	n = n.normalized()
	var hv := p.vel
	if p.steal_t > 0.0:
		hv += n * 2.5
	var rv := b.vel - hv
	var vn := rv.dot(n)
	if vn < 0.0:
		rv -= n * vn * (1.0 + e)
	b.vel = rv * 0.8 + hv + n * 1.2
	b.state = Ball.St.LOOSE
	b.holder = -1
	b.bounces = 0
	b.last_touch = p.idx
	b.last_team = p.team


## A defender's swiping hand against a ball that is in the hands.
func _strips(h: Player) -> void:
	if phase != Ph.LIVE:
		return
	for p in players:
		if p.team == h.team or p.steal_t <= 0.0 or p.steal_hit:
			continue
		var hp := p.body.hand(p.steal_hand)
		if hp.distance_to(ball.pos) > Ball.R + 0.07:
			continue
		p.steal_hit = true
		var chance := 0.10
		if h.state == Player.St.DRIBBLE:
			chance = 0.30
		elif h.state == Player.St.SHOT:
			chance = 0.22 if not h.jumped else 0.0
		chance *= p.rat.k("steal") / _handle_k(h)
		var roll := rng.randf()
		if roll > 1.0 - REACH_FOUL and not foul_pend and h.shot != Player.Shot.FREE:
			# got arm instead of ball
			_foul(p, h, h.state == Player.St.SHOT and h.jumped, "REACH-IN FOUL")
			return
		if roll < chance:
			stats[p.team]["stl"] += 1
			stats[h.team]["to"] += 1
			_box(p.idx, "stl")
			_box(h.idx, "to")
			ev("steal", {"by": p.idx})
			h.lose_ball("strip")
			_deflect(p, hp, 0.3)
			sfx("poke", 0.9)
			return


# ------------------------------------------------------------ rules
func _rules(dt: float) -> void:
	ph_t += dt
	var b := ball
	match phase:
		Ph.LIVE:
			if freeze_clock:
				clock += dt
				shot_clock = 24.0
				bc_t = 0.0
			var ft_air := b.state == Ball.St.SHOT and b.shot_pts == 1
			if not ft_air:
				clock = maxf(clock - dt, 0.0)
			if b.state != Ball.St.SHOT and not reb_pending:
				shot_clock = maxf(shot_clock - dt, 0.0)
			if foul_pend:
				# the whistle has gone; wait to see whether the shot counts
				var v := players[foul_victim]
				if b.ev_score != 0.0:
					foul_pend = false
					_scored(b.ev_score)
					if not _next_is_period:
						_dead_for_ft(v.idx, 1, "AND ONE")
					return
				var in_flight := b.state == Ball.St.SHOT or (reb_pending and b.state == Ball.St.LOOSE and b.pos.y > 2.5 and b.t_free < 4.0)
				var still_up := b.state == Ball.St.HELD and b.holder == v.idx and v.state == Player.St.SHOT
				if not in_flight and not still_up:
					foul_pend = false
					_dead_for_ft(v.idx, foul_pts, "%d SHOTS" % foul_pts)
					return
			if b.ev_score != 0.0:
				_scored(b.ev_score)
				return
			if b.state == Ball.St.SHOT:
				if b.touched_rim:
					b.state = Ball.St.LOOSE
					reb_pending = true
				elif b.bounces > 0 or (b.past_apex and b.pos.y < 1.6):
					b.state = Ball.St.LOOSE
					reb_pending = true
			if b.state == Ball.St.PASS and b.bounces > 1:
				b.state = Ball.St.LOOSE
			# out of bounds
			if b.state != Ball.St.HELD and b.pos.y <= Ball.R + 0.03 and not Court.in_bounds(b.pos):
				ev("oob", {"kind": "ball", "state": b.state, "last": b.last_touch, "to": b.pass_to})
				_violation(b.last_team, b.pos, "OUT OF BOUNDS")
				return
			var h := holder()
			if h != null and h.grounded() and not Court.in_bounds(h.pos):
				ev("oob", {"kind": "step", "state": h.state, "by": h.idx, "slot": h.slot, "since": h.st_t})
				_violation(h.team, h.pos, "OUT OF BOUNDS")
				return
			# backcourt and eight seconds
			if h != null and off_team == h.team:
				var sx := attack_sx(off_team)
				var front := h.pos.x * sx > 0.15
				if front:
					front_est = true
				elif front_est and h.pos.x * sx < -0.15:
					_violation(h.team, Vector3(0, 0, h.pos.z), "BACKCOURT")
					return
				if not front_est:
					bc_t += dt
					if bc_t > 8.0:
						_violation(h.team, h.pos, "8 SECONDS")
						return
			if shot_clock <= 0.0 and b.state != Ball.St.SHOT:
				_violation(off_team, b.pos, "SHOT CLOCK")
				return
			if clock <= 0.0 and b.state != Ball.St.SHOT:
				_end_period()
		Ph.SCORED:
			if b.state == Ball.St.SHOT:
				b.state = Ball.St.LOOSE
			# a celebration after a green gets its moment before the inbound
			# (a green also holds a little longer so its effect can finish)
			var hold := 3.0 if b.green else 1.5
			if (ph_t > hold and not _anyone_celebrating()) or ph_t > 7.5:
				_setup_inbound(_next_inb_team, _next_inb_spot, true)
		Ph.DEAD:
			if b.state == Ball.St.SHOT or b.state == Ball.St.PASS or b.state == Ball.St.DRIBBLE:
				if b.holder >= 0 and b.state == Ball.St.DRIBBLE:
					players[b.holder].lose_ball()
				b.state = Ball.St.LOOSE
			if ph_t > 1.5:
				if _next_is_period:
					_next_period()
				elif _next_ft:
					_setup_ft(true)
				else:
					_setup_inbound(_next_inb_team, _next_inb_spot, true)
		Ph.INBOUND:
			inb_t -= dt
			if b.state == Ball.St.LOOSE or (b.state == Ball.St.PASS and b.bounces > 1):
				b.state = Ball.St.LOOSE
				if b.pos.y <= Ball.R + 0.03 and not Court.in_bounds(b.pos):
					_violation(inb_team, b.pos, "OUT OF BOUNDS")
					return
				if b.t_free > 0.3 and b.bounces > 0:
					phase = Ph.LIVE
					inbounder = -1
			if inb_t <= 0.0 and b.state == Ball.St.HELD and b.holder == inbounder:
				_violation(inb_team, _next_inb_spot, "5 SECONDS")
		Ph.FT:
			if b.state == Ball.St.HELD:
				return
			if ft_gap <= 0.0:
				if b.ev_score != 0.0:
					var t := players[ft_shooter].team
					score[t] += 1
					stats[t]["ftm"] += 1
					_box(ft_shooter, "pts")
					ev("score", {"team": t, "pts": 1, "sx": b.ev_score, "clean": not b.touched_rim, "by": ft_shooter, "green": b.green})
					sfx("swish" if not b.touched_rim else "net", 0.8)
					ft_gap = 1.0
				elif b.bounces > 0 or b.t_free > 3.0:
					ft_gap = 0.6
			else:
				ft_gap -= dt
				if ft_gap <= 0.0:
					_ft_give()
		Ph.OVER:
			pass


func _anyone_celebrating() -> bool:
	for p in players:
		if p.celebrating():
			return true
	return false


func _scored(sx: float) -> void:
	var team := 0 if attack_sx(0) == sx else 1
	var pts := 2
	if ball.shooter >= 0 and players[ball.shooter].team == team:
		pts = ball.shot_pts
	_award(team, pts, sx, not ball.touched_rim)


func _award(team: int, pts: int, sx: float, clean: bool) -> void:
	if ball.shooter >= 0 and players[ball.shooter].team == team:
		if pts == 1:
			stats[team]["ftm"] += 1
		else:
			stats[team]["fgm"] += 1
			_box(ball.shooter, "fgm")
			if ast_by >= 0 and ast_to == ball.shooter and players[ast_by].team == team and tick_n - ast_tick < 60 * 6:
				_box(ast_by, "ast")
		if pts == 3:
			stats[team]["tpm"] += 1
			_box(ball.shooter, "tpm")
		_box(ball.shooter, "pts", pts)
	ast_by = -1
	score[team] += pts
	ev("score", {"team": team, "pts": pts, "sx": sx, "clean": clean, "by": ball.shooter, "green": ball.green})
	sfx("swish" if clean else "net", 1.0)
	reb_pending = false
	phase = Ph.SCORED
	ph_t = 0.0
	_next_inb_team = 1 - team
	_next_inb_spot = Vector3(Court.HALF_L * sx, 0, 2.2 * (1.0 if rng.randf() < 0.5 else -1.0))
	_next_is_period = false
	if clock <= 0.0:
		_end_period()


func _violation(team: int, spot: Vector3, text: String, turnover := true) -> void:
	if team < 0:
		team = off_team
	if turnover:
		stats[team]["to"] += 1
	foul_pend = false
	_next_ft = false
	_next_sc = 24.0
	show_banner(text, 1.5)
	sfx("whistle", 1.0)
	phase = Ph.DEAD
	ph_t = 0.0
	reb_pending = false
	_next_inb_team = 1 - team
	_next_is_period = false
	# nearest boundary point
	var s := Court.clamp_in(spot, 0.0)
	var dxl := Court.HALF_L - absf(s.x)
	var dzl := Court.HALF_W - absf(s.z)
	if dxl < dzl:
		s.x = Court.HALF_L * signf(s.x)
		if absf(s.z) < 1.8:
			s.z = 2.2 * (1.0 if s.z >= 0.0 else -1.0)
	else:
		s.z = Court.HALF_W * (1.0 if s.z >= 0.0 else -1.0)
	_next_inb_spot = s


func _end_period() -> void:
	sfx("buzzer", 1.0)
	phase = Ph.DEAD
	ph_t = 0.0
	_next_is_period = true
	if quarter >= 4 and score[0] != score[1]:
		show_banner("FINAL", 4.0)
	else:
		show_banner("END OF Q%d" % quarter if quarter <= 4 else "END OF OT", 1.5)


func _next_period() -> void:
	if quarter >= 4 and score[0] != score[1]:
		phase = Ph.OVER
		show_banner("FINAL", 9999.0)
		ev("over")
		return
	quarter += 1
	team_fouls = [0, 0]
	clock = quarter_len if quarter <= 4 else 120.0
	var t := quarter % 2    # alternate who starts
	_setup_inbound(t, Vector3(-Court.HALF_L * attack_sx(t), 0, 2.2), true)


func period_name() -> String:
	return "Q%d" % quarter if quarter <= 4 else "OT%d" % (quarter - 4)


## Stop play and stand everyone up for a throw-in.
func _setup_inbound(team: int, spot: Vector3, cut: bool) -> void:
	inb_team = team
	off_team = team
	phase = Ph.INBOUND
	ph_t = 0.0
	inb_t = 5.0
	shot_clock = _next_sc
	_next_sc = 24.0
	_next_ft = false
	foul_pend = false
	ft_shooter = -1
	reb_pending = false
	front_est = false
	bc_t = 0.0
	_next_inb_spot = spot
	var sx := attack_sx(team)
	var baseline := absf(absf(spot.x) - Court.HALF_L) < 0.01
	var out := Vector3.ZERO
	if baseline:
		out = Vector3(signf(spot.x), 0, 0)
	else:
		out = Vector3(0, 0, signf(spot.z))
	var inb_slot := 3 if baseline else 2
	inbounder = team * 5 + inb_slot
	var ib := players[inbounder]
	ib.place(spot + out * 0.85, MathX.yaw_of(-out))
	var backcourt := spot.x * sx < 0.0
	# offence
	for s in 5:
		if s == inb_slot:
			continue
		var p := players[team * 5 + s]
		var pt := ai.set_spot(team, s)
		if backcourt:
			pt.x = pt.x - sx * 9.0
		if s == 0 or (s == 1 and not baseline):
			var infield := -out * (4.0 if s == 0 else 6.0) + Vector3(-sx if baseline else 0.0, 0, 0) * 0.0
			pt = spot + infield + Vector3(0, 0, -signf(spot.z) * 1.5 if baseline else 0.0) * (1.0 if s == 0 else -1.0)
			if not baseline:
				pt += Vector3(-sx * (2.5 if s == 0 else -2.5), 0, 0)
		pt = Court.clamp_in(pt, 0.8)
		p.place(pt, MathX.yaw_of(ib.pos - pt))
	# defence: goal side of each man
	var own_hoop := Court.hoop_floor(sx)
	for s in 5:
		var d := players[(1 - team) * 5 + s]
		var man := players[team * 5 + s]
		var mp := man.pos
		if s == inb_slot:
			mp = spot - out * 2.2
		var to_hoop := (own_hoop - mp)
		var gap := 1.6
		if backcourt:
			gap = minf(to_hoop.length() * 0.5, 7.0)
		var pt := mp + to_hoop.normalized() * minf(gap, to_hoop.length() * 0.8)
		pt = Court.clamp_in(pt, 0.8)
		d.place(pt, MathX.yaw_of(mp - pt))
	ball.state = Ball.St.HELD
	ball.holder = inbounder
	ball.vel = Vector3.ZERO
	ball.last_touch = inbounder
	ball.last_team = team
	ball.shooter = -1
	ib.set_state(Player.St.HOLD)
	ib.can_dribble = false
	ball.pos = ib.pos + Vector3(0, 1.3, 0)
	ib.body.ball_pos = ball.pos
	for p in players:
		p.cmd.reset()
		if p.idx == inbounder:
			p.cmd.ball_held = true
			p.cmd.ball_local = Vector3(0.20, 0.52, 0.0)
		p.solve_pose(DT)
	ball.pos = ib.body.ball_pos
	ai.on_dead_ball()
	if cut:
		ev("cut")
	for st in seats:
		st.ctrl = -1
	ctrl = -1


# ------------------------------------------------------------ fouls
## Two opponents ran into each other (n points from a to b).
func _contact_foul(a: Player, b: Player, n: Vector3) -> void:
	if phase != Ph.LIVE or foul_pend or tick_n - _last_foul_tick < 40:
		return
	var s: Player = null      # the man with the ball
	var d: Player = null
	var nd := n               # from the defender to him
	if a.has_ball() or (a.state == Player.St.SHOT and ball.shooter == a.idx and ball.state == Ball.St.SHOT):
		s = a
		d = b
		nd = -n
	elif b.has_ball() or (b.state == Player.St.SHOT and ball.shooter == b.idx and ball.state == Ball.St.SHOT):
		s = b
		d = a
	if s == null or d.state == Player.St.STUN:
		return
	var d_in := d.vel.dot(nd)          # the defender's speed into him
	var s_in := -s.vel.dot(nd)         # his speed into the defender
	var sx := attack_sx(s.team)
	var set_def := d.grounded() and d.speed() < 1.1 and Court.hoop_dist(d.pos, sx) > 1.25
	if s.state == Player.St.SHOT:
		if s.shot == Player.Shot.FREE:
			return
		var running := s.shot == Player.Shot.LAYUP or s.shot == Player.Shot.DUNK
		if running and set_def and s_in > 3.0 and d_in < 0.4:
			_foul(s, d, false, "CHARGE")
		elif (d.grounded() and d_in > 1.7 and d_in > s_in * 0.7) or (not d.grounded() and d_in > 0.85):
			_foul(d, s, s.jumped, "")
	elif s.state == Player.St.DRIBBLE:
		if d_in + s_in > 4.6 and d_in > 3.6 and d_in > s_in + 1.5:
			_foul(d, s, false, "BLOCKING FOUL")
		elif set_def and s_in > 5.0 and d_in < 0.3:
			_foul(s, d, false, "CHARGE")


## A jumping or swiping defender's hand on the shooter's arm.
func _arm_hits(h: Player) -> void:
	if phase != Ph.LIVE or foul_pend or h.state != Player.St.SHOT or not h.jumped or h.shot == Player.Shot.FREE:
		return
	var el := h.body.j[Body.EL_R if h.hand == 1 else Body.EL_L]
	var wr := h.body.j[Body.HA_R if h.hand == 1 else Body.HA_L]
	for p in players:
		if p.team == h.team or p.arm_hit_tick == last_shot_tick:
			continue
		if p.grounded() and p.steal_t <= 0.0:
			continue
		for i in 2:
			var hp := p.body.hand(i)
			if hp.distance_to(ball.pos) < Ball.R + 0.06:
				continue      # that is the ball
			var c := MathX.seg_closest(el, wr.lerp(el, 0.25), hp)
			if c.distance_to(hp) < 0.085:
				p.arm_hit_tick = last_shot_tick
				if rng.randf() < 0.55:
					_foul(p, h, true, "")
					return
				break


func _foul(by: Player, on: Player, shooting: bool, text: String) -> void:
	_last_foul_tick = tick_n
	by.pf += 1
	stats[by.team]["pf"] += 1
	team_fouls[by.team] += 1
	var offensive := by.team == off_team
	ev("foul", {"by": by.idx, "on": on.idx, "shooting": shooting, "off": offensive})
	if offensive:
		_violation(by.team, by.pos, text if text != "" else "OFFENSIVE FOUL")
		return
	if shooting:
		sfx("whistle", 1.0)
		show_banner("SHOOTING FOUL", 1.4)
		foul_pend = true
		foul_victim = on.idx
		foul_pts = 3 if Court.is_three(on.sh_origin, attack_sx(on.team)) else 2
		return
	if team_fouls[by.team] >= BONUS:
		sfx("whistle", 1.0)
		_dead_for_ft(on.idx, 2, (text if text != "" else "FOUL") + " - BONUS")
		return
	var sc := maxf(shot_clock, 14.0)
	_violation(by.team, on.pos, text if text != "" else "FOUL", false)
	_next_sc = sc
	# a foul on the floor is always taken from the side
	var z := Court.HALF_W * (1.0 if on.pos.z >= 0.0 else -1.0)
	_next_inb_spot = Vector3(clampf(on.pos.x, -Court.HALF_L + 2.0, Court.HALF_L - 2.0), 0, z)


func _dead_for_ft(shooter: int, n: int, text: String) -> void:
	phase = Ph.DEAD
	ph_t = 0.0
	reb_pending = false
	_next_is_period = false
	_next_ft = true
	ft_shooter = shooter
	ft_total = n
	ft_left = n
	if text != "":
		show_banner(text, 1.5)
	if ball.holder >= 0:
		players[ball.holder].lose_ball()


## Line everybody up for free throws.
func _setup_ft(cut: bool) -> void:
	var sh := players[ft_shooter]
	var team := sh.team
	var sx := attack_sx(team)
	phase = Ph.FT
	_next_ft = false
	off_team = team
	inbounder = -1
	reb_pending = false
	front_est = true
	shot_clock = 24.0
	var lz := Court.LANE_HALF_W + 0.45
	var d_spots := [Vector3(Court.HALF_L - 2.25, 0, lz), Vector3(Court.HALF_L - 2.25, 0, -lz), Vector3(Court.HALF_L - 4.35, 0, lz),
		Vector3(Court.FT_X - 3.6, 0, 1.6), Vector3(Court.FT_X - 5.2, 0, -2.4)]
	var o_spots := [Vector3(Court.HALF_L - 3.3, 0, lz), Vector3(Court.HALF_L - 3.3, 0, -lz),
		Vector3(Court.FT_X - 2.6, 0, -3.4), Vector3(Court.FT_X - 3.0, 0, 3.6)]
	var oi := 0
	var di := 0
	var rim_f := Court.hoop_floor(sx)
	for k in 5:
		var slot := 4 - k                 # bigs take the low spots
		var o := players[team * 5 + slot]
		if o.idx != ft_shooter:
			var pt: Vector3 = o_spots[oi]
			oi += 1
			pt = Vector3(pt.x * sx, 0, pt.z)
			o.place(pt, MathX.yaw_of(rim_f - pt))
		var d := players[(1 - team) * 5 + slot]
		var dp: Vector3 = d_spots[di]
		di += 1
		dp = Vector3(dp.x * sx, 0, dp.z)
		d.place(dp, MathX.yaw_of(rim_f - dp))
	var line := Vector3((Court.FT_X - 0.28) * sx, 0, 0)
	sh.place(line, MathX.yaw_of(rim_f - line))
	ai.on_dead_ball()
	for st in seats:
		st.ctrl = -1
	ctrl = -1
	_ft_give()
	for p in players:
		if p.idx != ft_shooter:
			p.cmd.reset()
			p.solve_pose(DT)
	if cut:
		ev("cut")


## Hand the shooter the ball for his next free throw.
func _ft_give() -> void:
	var sh := players[ft_shooter]
	ph_t = 0.0
	ft_gap = 0.0
	ball.state = Ball.St.HELD
	ball.holder = sh.idx
	ball.vel = Vector3.ZERO
	ball.last_touch = sh.idx
	ball.last_team = sh.team
	ball.shooter = -1
	sh.vel = Vector3.ZERO
	sh.pos.y = 0.0
	sh.set_state(Player.St.HOLD)
	sh.can_dribble = false
	sh.hand = 1
	ball.pos = sh.pos + Vector3(0, 1.1, 0)
	sh.body.ball_pos = ball.pos
	sh.body._ball_was = false
	sh.cmd.reset()
	sh.cmd.ball_held = true
	sh.cmd.ball_local = Vector3(0.24, 0.10, 0.13)
	sh.solve_pose(DT)
	ball.pos = sh.body.ball_pos
	show_banner("FREE THROW %d OF %d" % [ft_total - ft_left + 1, ft_total], 1.3)


## A hand on a shot that was on its way down, or on the rim.
func _goaltend(p: Player) -> void:
	var b := ball
	var sx := signf(b.pos.x)
	var sh_team := players[b.shooter].team if b.shooter >= 0 else off_team
	var ftp := phase == Ph.FT
	sfx("whistle", 1.0)
	ev("goaltend", {"by": p.idx})
	if p.team != sh_team:
		# on the defence: the basket counts
		var pts := maxi(b.shot_pts, 1)
		var pend := foul_pend
		var victim := foul_victim
		b.state = Ball.St.LOOSE
		b.vel = Vector3(-sx * 1.5, 1.0, 0.0)
		reb_pending = false
		show_banner("GOALTENDING", 1.6)
		if ftp:
			score[sh_team] += 1
			stats[sh_team]["ftm"] += 1
			_box(b.shooter, "pts")
			ev("score", {"team": sh_team, "pts": 1, "sx": sx, "clean": false, "by": b.shooter})
			ft_gap = 1.0
			return
		_award(sh_team, pts, sx, false)
		phase = Ph.SCORED
		ph_t = 0.0
		foul_pend = false
		_next_inb_team = 1 - sh_team
		_next_inb_spot = Vector3(Court.HALF_L * sx, 0, 2.2)
		_next_is_period = false
		if pend:
			_dead_for_ft(victim, 1, "GOALTENDING - AND ONE")
	else:
		b.state = Ball.St.LOOSE
		b.vel = Vector3(-sx * 1.5, 1.0, 0.0)
		if ftp:
			show_banner("BASKET INTERFERENCE", 1.6)
			ft_gap = 1.0 if ft_left > 0 else 0.0
			if ft_left <= 0:
				_violation(p.team, Vector3(Court.HALF_L * sx, 0, 2.2), "BASKET INTERFERENCE")
			return
		_violation(p.team, Vector3(Court.HALF_L * sx, 0, 2.2), "BASKET INTERFERENCE")
