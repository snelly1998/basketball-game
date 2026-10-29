extends RefCounted
## CPU basketball brain. It only ever produces a PlayerInput, the same thing a
## human produces, so CPU players obey exactly the same rules and animations.

const PlayerInput = preload("res://scripts/player_input.gd")
const Court = preload("res://scripts/court.gd")

# Player.State values
const S_NORMAL := 0
const S_SHOOTING := 1

# Offence: a 1-3-1 set. Spots are (distance out from the rim along the
# court, sideline offset), by position: the point guard up top, the two wings
# and the centre across the free-throw line extended (the centre at the high
# post), and the power forward running the baseline to the ball's side.
const SPOTS := [Vector2(7.4, 0.0), Vector2(4.4, 5.0), Vector2(4.4, -5.0), Vector2(0.7, 3.6), Vector2(4.2, 0.0)]
const BASELINE_RUNNER := 3
# Defence: a 2-3 zone, the same way round: two guards up at the elbows
# extended, the forwards on the blocks out toward the short corners, and
# the centre in front of the rim.
const ZONE := [Vector2(5.6, 2.0), Vector2(5.6, -2.0), Vector2(1.9, 3.7), Vector2(1.9, -3.7), Vector2(1.1, 0.0)]

var _mem := {}


func _m(p) -> Dictionary:
	if not _mem.has(p):
		_mem[p] = {
			"decide": randf_range(0.2, 0.6), "target": p.pos, "drive": false,
			"wants_shot": false, "wants_pass": -1, "release_at": 0.72, "hold": 0.0,
			"cut": randf_range(2.0, 6.0), "cutting": 0.0, "cut_target": Vector3.ZERO,
			"contest_delay": -1.0, "steal_cd": randf_range(1.0, 3.0), "drift": Vector3.ZERO,
			"guard": p.pos, "cross": false, "flick": Vector3.ZERO, "call_screen": 0.0,
			"spread": 1.0, "rel_set": false, "fake": false, "post": 0.0, "post_move": "",
			"alley": false, "intense": false,
		}
	return _mem[p]


static func flat_dist(a: Vector3, b: Vector3) -> float:
	return Vector2(a.x - b.x, a.z - b.z).length()


## Under or behind the backboard, where a shot would go up into the glass.
static func behind_board(pos: Vector3, side: float) -> bool:
	return pos.x * side > Court.BOARD_X - 0.25 and absf(pos.z) < Court.BOARD_HALF_W + 0.25


static func flat(v: Vector3) -> Vector3:
	return Vector3(v.x, 0.0, v.z)


func spot_for(team: int, i: int, g) -> Vector3:
	var s: float = g.attack_side(team)
	var sp: Vector2 = SPOTS[i]
	var z := sp.y * s
	if i == BASELINE_RUNNER and g.ball.holder != null:
		# the baseline man runs under the rim to whichever side the ball is on
		var bz: float = g.ball.position.z
		z = 3.6 * (1.0 if bz >= 0.0 else -1.0) if absf(bz) > 1.0 else z
	return Vector3((Court.RIM_X - sp.x) * s, 0.0, z)


## A defender's spot in the 2-3 zone against the team attacking `att`. The
## whole zone shades toward the ball and sinks as it gets nearer the rim.
func zone_spot(att: int, i: int, g) -> Vector3:
	var s: float = g.attack_side(att)
	var sp: Vector2 = ZONE[i]
	var bp: Vector3 = g.ball.position
	var shade := clampf(bp.z * 0.3, -1.4, 1.4)
	var out := sp.x
	var ball_out := absf(Court.RIM_X * s - bp.x)
	if i < 2:
		out = clampf(lerpf(sp.x, ball_out - 1.2, 0.4), 3.8, 7.2)   # the top two step up toward the ball
	return Vector3((Court.RIM_X - out) * s, 0.0, sp.y + shade)


## Which zone spot is the ball in: that defender steps out to guard it.
func zone_ball_idx(def_team: int, g) -> int:
	var holder = g.ball.holder
	var att: int = 1 - def_team
	var best := 0
	var best_d := INF
	for t in g.teams[def_team]:
		var d := flat_dist(zone_spot(att, t.idx, g), holder.pos if holder != null else g.ball.position)
		if d < best_d:
			best_d = d
			best = t.idx
	return best


func think(p, g, dt: float):
	var inp = PlayerInput.new()
	var m := _m(p)
	if g.phase == "break" or g.phase == "final":
		return inp
	if g.phase == "dead":
		var team_ball: int = g.next_inbound.get("team", g.offense)
		if p.team == team_ball:
			_seek(p, spot_for(p.team, p.idx, g), inp, 0.6, 6.0)
		else:
			_seek(p, zone_spot(team_ball, p.idx, g), inp, 0.6, 6.0)
		return inp
	var holder = g.ball.holder
	if g.inbounder != null and holder == g.inbounder and holder.team == p.team and holder != p:
		var k := _inbound_role(p, g)
		if k >= 0:
			# the guards come back to the ball to take the inbound pass
			var spot: Vector3 = g.inbound_spot
			var into := Vector3(-signf(spot.x), 0.0, 0.0) if absf(spot.x) > Court.HALF_L else Vector3(0.0, 0.0, -signf(spot.z))
			var lat := Vector3(into.z, 0.0, -into.x)
			var tgt := spot + into * (3.2 + k * 1.5) + lat * (2.2 if k == 0 else -2.6)
			tgt.x = clampf(tgt.x, -Court.HALF_L + 0.8, Court.HALF_L - 0.8)
			tgt.z = clampf(tgt.z, -Court.HALF_W + 0.8, Court.HALF_W - 0.8)
			_seek(p, tgt, inp, 0.4, 3.0)
			return inp
	if holder == null and p.alley_t > 0.0:
		_alley_run(p, inp)
	elif holder == null:
		_loose_ball(p, g, inp, m)
	elif holder.team == p.team:
		if holder != p and (p.screen_t > 0.0 or p.roll_t > 0.0):
			_screener(p, g, inp, holder)
		elif holder == p:
			_handler(p, g, inp, m, dt)
		else:
			_off_ball(p, g, inp, m, dt)
	else:
		_defend(p, g, inp, m, dt)
	return inp


## 0 or 1 for the two lowest-numbered teammates of the inbounder (the guards
## who come back for the pass), else -1.
func _inbound_role(p, g) -> int:
	var k := 0
	for t in g.teams[p.team]:
		if t == g.inbounder:
			continue
		if t == p:
			return k if k < 2 else -1
		k += 1
	return -1


func _seek(p, target: Vector3, inp, arrive := 0.35, sprint_dist := 5.0) -> void:
	var d := Vector3(target.x - p.pos.x, 0.0, target.z - p.pos.z)
	var l := d.length()
	if l < arrive:
		inp.move = Vector2.ZERO
		return
	var mag := clampf(l / 1.2, 0.3, 1.0)
	inp.move = Vector2(d.x, d.z) / l * mag
	inp.sprint = l > sprint_dist


func _nearest_opp_dist(p, g, from := Vector3.INF) -> float:
	var at: Vector3 = p.pos if from == Vector3.INF else from
	var best := 999.0
	for o in g.teams[1 - p.team]:
		best = minf(best, flat_dist(at, o.pos))
	return best


static func _seg_dist(a: Vector3, b: Vector3, q: Vector3) -> float:
	var ab := Vector2(b.x - a.x, b.z - a.z)
	var aq := Vector2(q.x - a.x, q.z - a.z)
	var t := clampf(aq.dot(ab) / maxf(ab.length_squared(), 0.0001), 0.0, 1.0)
	return (aq - ab * t).length()


func _best_pass(p, g) -> Array:
	var best := -1
	var best_s := -999.0
	var best_open := 0.0
	var hoop: Vector3 = g.hoop_of(p.team)
	for t in g.teams[p.team]:
		if t == p:
			continue
		var open := _nearest_opp_dist(t, g)
		var lane := 0.0
		for o in g.teams[1 - p.team]:
			if _seg_dist(p.pos, t.pos, o.pos) < 0.9:
				lane += 1.0
		var dist := flat_dist(p.pos, t.pos)
		var sc := open - lane * 2.5 - maxf(0.0, dist - 9.0) * 0.4
		if flat_dist(t.pos, hoop) < 3.0:
			sc += 1.0
		if sc > best_s:
			best_s = sc
			best = t.idx
			best_open = open - lane * 2.5
	return [best, best_open]


# ---------------------------------------------------------------- offence

func _handler(p, g, inp, m: Dictionary, dt: float) -> void:
	var hoop: Vector3 = g.hoop_of(p.team)
	var s: float = g.attack_side(p.team)
	var d_hoop := flat_dist(p.pos, hoop)
	var near_def := _nearest_opp_dist(p, g)
	m["hold"] += dt

	# mid-shot: keep holding until the chosen release point on the meter
	if p.state == S_SHOOTING:
		if not m["rel_set"]:
			m["rel_set"] = true
			# the release lands a tick or two after the CPU lets go
			var lag: float = 1.5 / 60.0 / maxf(p.meter_time, 0.2)
			p.ai_release_at = g.GREEN_CENTER - lag + randfn(0.0, p.skill_sigma * m["spread"])
		if m["fake"]:
			# pump fake: let go before the shot commits, then go again
			inp.shoot = p.state_t < 0.06
			if p.state_t >= 0.06:
				m["fake"] = false
				m["decide"] = randf_range(0.2, 0.45)
				m["step_shot"] = randf() < 0.7
			return
		if p.tap_release:
			inp.shoot = p.shot_fill >= p.ai_release_at   # alley-oop finish: a timed tap
		else:
			inp.shoot = not p.shot_released and p.shot_fill < p.ai_release_at
		return
	m["rel_set"] = false
	if m["post"] > 0.0 and p.state == S_NORMAL:
		_post_up(p, g, inp, m, dt, hoop)
		return

	m["decide"] -= dt
	if m.get("step_shot", false) and m["decide"] <= 0.0:
		m["step_shot"] = false
		m["wants_shot"] = true
	if m["decide"] <= 0.0:
		m["decide"] = randf_range(0.3, 0.7)
		_handler_decide(p, g, m, d_hoop, near_def, hoop, s)
	# on a drive, pick it up early enough at speed for the two gather steps
	if m["drive"] and d_hoop < p.gather_dist() - 0.25:
		m["drive"] = false
		if near_def > 0.9 or randf() < 0.3:
			m["wants_shot"] = true
		else:
			var kick := _best_pass(p, g)
			if kick[0] >= 0 and kick[1] > 1.6:
				m["wants_pass"] = kick[0]
			else:
				m["wants_shot"] = true
	if m["cross"] and p.state == S_NORMAL:
		m["cross"] = false
		inp.cross_pressed = true
	var flick: Vector3 = m["flick"]
	if flick != Vector3.ZERO and p.state == S_NORMAL:
		m["flick"] = Vector3.ZERO
		inp.stick_flick = Vector2(flick.x, flick.z)
	if m["call_screen"] > 0.0:
		m["call_screen"] -= dt
		inp.screen = true
	# use a set screen: drive off the screener's shoulder
	var scr = g.screener_for(p.team)
	if scr != null and scr.screen_set and not m["drive"]:
		var past: Vector3 = flat(scr.pos) + flat(hoop - scr.pos).normalized() * 1.2 + flat(scr.pos - p.pos).normalized() * 1.0
		m["target"] = past
		m["drive"] = true

	if m["wants_shot"] and p.state == S_NORMAL and behind_board(p.pos, s):
		# no shot from under the glass: step back out in front of the rim first
		_seek(p, Vector3(hoop.x - s * 1.3, 0.0, clampf(p.pos.z, -1.0, 1.0)), inp, 0.3, 3.0)
		return
	if m["wants_shot"] and p.state == S_NORMAL:
		m["wants_shot"] = false
		m["drive"] = false
		m["hold"] = 0.0
		# CPU timing: aim for the green with some spread, worse when contested
		m["spread"] = 1.0 + 0.5 * clampf(1.5 - near_def, 0.0, 1.0)
		# sometimes sell a pump fake first when a defender is close
		m["fake"] = near_def < 1.3 and d_hoop < 7.5 and randf() < 0.14
		inp.shoot = true
		# attack the rim at full speed: wings and bigs throw it down
		inp.sprint = d_hoop < p.gather_dist() + 0.3 and (p.idx >= 2 or randf() < 0.3) and Vector2(p.vel.x, p.vel.z).length() > 3.5
		inp.move = Vector2(hoop.x - p.pos.x, hoop.z - p.pos.z).normalized() if inp.sprint else Vector2.ZERO
		return
	if m["alley"] and p.state == S_NORMAL:
		m["alley"] = false
		inp.pass_pressed = true
		inp.pass_kind = "alley"
		m["hold"] = 0.0
		return
	if m["wants_pass"] >= 0 and p.state == S_NORMAL:
		inp.pass_pressed = true
		inp.pass_target = m["wants_pass"]
		inp.pass_kind = _pass_kind(p, g, g.teams[p.team][m["wants_pass"]])
		m["wants_pass"] = -1
		m["hold"] = 0.0
		return
	_seek(p, m["target"], inp, 0.4, 3.0)
	inp.sprint = d_hoop > 10.0 or m["drive"]


func _handler_decide(p, g, m: Dictionary, d_hoop: float, near_def: float, hoop: Vector3, s: float) -> void:
	m["drive"] = false
	if d_hoop > 9.5:
		# bring it up the floor to the top of the key
		m["target"] = Vector3(hoop.x - s * 7.6, 0.0, randf_range(-2.5, 2.5))
		if near_def < 0.9 and randf() < 0.3:
			var bp := _best_pass(p, g)
			if bp[0] >= 0 and bp[1] > 2.0:
				m["wants_pass"] = bp[0]
		return
	var focus: int = g.coaching[p.team]["focus"]
	var range_ok := d_hoop < (7.9 if p.is_shooter else 5.2)
	# alley-oop to a cutter or roller with a step on his man
	var ar = g.alley_receiver(p)
	if ar != null and flat_dist(ar.pos, hoop) < 6.0 and (ar.roll_t > 0.0 or _m(ar)["cutting"] > 0.0) \
			and _nearest_opp_dist(ar, g) > 1.2 and randf() < 0.35:
		m["alley"] = true
		return
	# bigs back down in the post
	if p.is_big() and d_hoop < 5.5 and d_hoop > 2.2 and near_def < 1.8 and randf() < 0.4:
		m["post"] = randf_range(1.2, 2.6)
		m["post_move"] = ["shoot", "shoot", "spin", "face", "kick", "drop"][randi() % 6]
		m["aggr"] = randf() < 0.5
		return
	if d_hoop < 2.4 and (near_def > 1.1 or randf() < 0.25):
		m["wants_shot"] = true
		return
	if g.shot_clock < 3.0:
		m["wants_shot"] = true
		return
	if near_def > 1.6 and range_ok and randf() < 0.55:
		m["wants_shot"] = true
		return
	if near_def > 1.05 and range_ok and d_hoop > 4.0 and randf() < 0.22:
		m["wants_shot"] = true      # pull-up over a soft contest
		return
	var bp2 := _best_pass(p, g)
	if bp2[0] >= 0 and bp2[1] > 2.3 and randf() < 0.35 + m["hold"] * 0.1:
		m["wants_pass"] = bp2[0]
		return
	if near_def < 1.6 and d_hoop < 10.0 and g.screener_for(p.team) == null and randf() < 0.12:
		m["call_screen"] = randf_range(1.5, 2.5)
		return
	if near_def < 1.4 and randf() < 0.3:
		# a dribble move to shake the defender: pick a pro-stick direction
		var choices := [p.right_vec() * -p.dribble_side, p.right_vec() * p.dribble_side, -p.forward_vec(),
			(-p.forward_vec() - p.right_vec() * p.dribble_side).normalized(), p.forward_vec()]
		var pick: int = randi() % choices.size()
		m["flick"] = choices[pick]
		m["drive"] = randf() < 0.6 and pick != 2
		if pick == 2 and range_ok:
			m["decide"] = 0.35      # stepback, then let it fly
			m["step_shot"] = true
		m["target"] = Vector3(hoop.x - s * 1.4, 0.0, randf_range(-1.5, 1.5))
		return
	if near_def < 2.5 and randf() < (0.55 if focus == 1 else 0.35):
		m["drive"] = true
		m["cross"] = randf() < 0.5
		m["target"] = Vector3(hoop.x - s * 1.4, 0.0, randf_range(-1.5, 1.5))
		return
	# probe around the current spot
	var base := spot_for(p.team, p.idx, g)
	var t: Vector3 = flat(p.pos).lerp(base, 0.3) + Vector3(randf_range(-1.8, 1.8), 0.0, randf_range(-1.8, 1.8))
	t.x = clampf(t.x, -Court.HALF_L + 1.0, Court.HALF_L - 1.0)
	t.z = clampf(t.z, -Court.HALF_W + 0.6, Court.HALF_W - 0.6)
	m["target"] = t


## Lob or bounce it when a defender sits in the passing lane.
func _pass_kind(p, g, t) -> String:
	var lane := false
	for o in g.teams[1 - p.team]:
		if _seg_dist(p.pos, t.pos, o.pos) < 0.9:
			lane = true
	var dist := flat_dist(p.pos, t.pos)
	if lane and dist > 5.0:
		return "lob"
	if lane or (dist < 6.0 and randf() < 0.25):
		return "bounce"
	return "chest"


## Backing down in the post (LT), then a post move.
func _post_up(p, g, inp, m: Dictionary, dt: float, hoop: Vector3) -> void:
	m["post"] -= dt
	inp.lt = true
	var to_h := flat(hoop - p.pos).normalized()
	inp.move = Vector2(to_h.x, to_h.z) * 0.8
	inp.sprint = m.get("aggr", false)
	if m["post"] > 0.0 and p.hoop_dist() > 2.0:
		return
	m["post"] = 0.0
	m["decide"] = randf_range(0.3, 0.6)
	if behind_board(p.pos, signf(hoop.x)) and m["post_move"] in ["shoot", "drop"]:
		m["post_move"] = "spin"
	match m["post_move"]:
		"shoot":
			m["spread"] = 1.2
			inp.move = Vector2.ZERO
			inp.shoot = true
		"drop":
			m["spread"] = 1.1
			inp.shoot = true            # left stick at the rim: drop step
		"spin":
			inp.stick_spin = true
			m["drive"] = true
			m["target"] = flat(hoop) - Vector3(g.attack_side(p.team) * 1.4, 0.0, 0.0)
		"face":
			inp.stick_flick = Vector2(to_h.x, to_h.z)
			m["step_shot"] = randf() < 0.5
		"kick":
			var bp := _best_pass(p, g)
			if bp[0] >= 0:
				m["wants_pass"] = bp[0]
			else:
				inp.shoot = true


## Running onto an alley-oop lob: get to the spot and go up for it.
func _alley_run(p, inp) -> void:
	_seek(p, p.alley_spot, inp, 0.1, 0.5)
	inp.sprint = true
	if p.alley_t < 0.62 and flat_dist(p.pos, p.alley_spot) < 1.4:
		inp.jump_pressed = true


func _off_ball(p, g, inp, m: Dictionary, dt: float) -> void:
	var hoop: Vector3 = g.hoop_of(p.team)
	var s: float = g.attack_side(p.team)
	var handler = g.ball.holder
	var spot := spot_for(p.team, p.idx, g)
	if m["cutting"] > 0.0:
		m["cutting"] -= dt
		_seek(p, m["cut_target"], inp, 0.3, 2.0)
		inp.sprint = true
		return
	m["cut"] -= dt
	if m["cut"] <= 0.0:
		m["cut"] = randf_range(3.5, 7.0)
		m["drift"] = Vector3(randf_range(-0.8, 0.8), 0.0, randf_range(-0.8, 0.8))
		var focus: int = g.coaching[p.team]["focus"]
		var cut_p: float = [0.45, 0.65, 0.25][focus]
		if randf() < cut_p and flat_dist(handler.pos, hoop) < 9.0:
			m["cutting"] = 1.8
			m["cut_target"] = Vector3(hoop.x - s * 1.2, 0.0, randf_range(-1.0, 1.0))
	if g.coaching[p.team]["focus"] == 2 and p.idx < 4:
		spot = flat(hoop).lerp(spot, 1.12)       # spread the floor
		spot.z = clampf(spot.z, -Court.HALF_W + 0.4, Court.HALF_W - 0.4)
	# spacing: don't crowd the ball
	if flat_dist(spot, handler.pos) < 2.6:
		spot += flat(spot - handler.pos).normalized() * 2.2
	_seek(p, spot + m["drift"], inp, 0.4, 4.0)


func _screener(p, g, inp, holder) -> void:
	var hoop: Vector3 = g.hoop_of(p.team)
	if p.roll_t > 0.0 and p.screen_t <= 0.0:
		# pick and roll: dive to the rim
		_seek(p, Vector3(hoop.x - g.attack_side(p.team) * 1.4, 0.0, 0.4), inp, 0.3, 1.0)
		inp.sprint = true
		return
	if p.screen_set:
		return
	var defender = g.teams[1 - p.team][holder.idx]
	var d_to_h := flat(holder.pos - defender.pos)
	if d_to_h.length() < 0.01:
		d_to_h = flat(hoop - defender.pos)
	var n := d_to_h.normalized()
	var lat := Vector3(-n.z, 0.0, n.x)
	if lat.dot(flat(p.pos - defender.pos)) < 0.0:
		lat = -lat
	var spot: Vector3 = flat(defender.pos) + lat * 0.62 + n * 0.1
	if flat_dist(p.pos, spot) < 0.35:
		p.screen_set = true
		p.screen_spot = p.pos
		return
	_seek(p, spot, inp, 0.1, 1.5)


# ---------------------------------------------------------------- defence

func _guard_spot(p, g, man, on_ball: bool) -> Vector3:
	var hoop: Vector3 = g.hoop_of(man.team)
	var to_hoop := flat(hoop - man.pos)
	var man_d := to_hoop.length()
	var dirh := to_hoop / maxf(man_d, 0.01)
	var gap := clampf(0.85 + (man_d - 6.0) * 0.06, 0.7, 1.4) if on_ball else clampf(1.6 + man_d * 0.12, 1.6, 3.0)
	var pressure: int = g.coaching[p.team]["pressure"]
	gap *= [1.0, 0.75, 1.35][pressure]
	return flat(man.pos) + dirh * gap


func _defend(p, g, inp, m: Dictionary, dt: float) -> void:
	var holder = g.ball.holder
	var hoop: Vector3 = g.hoop_of(holder.team)
	# 2-3 zone: hold my spot; whoever's area the ball is in steps out to it
	var on_ball: bool = zone_ball_idx(p.team, g) == p.idx or g.scenario == "one_on_one"
	var spot := zone_spot(holder.team, p.idx, g)
	var man = holder
	if not on_ball:
		# the attacker nearest my spot is the one I'm watching
		var best_d := INF
		for o in g.teams[holder.team]:
			var d := flat_dist(o.pos, spot)
			if d < best_d:
				best_d = d
				man = o
	var target := _guard_spot(p, g, holder, true) if on_ball else spot.lerp(flat(man.pos), 0.25 if flat_dist(man.pos, spot) < 2.5 else 0.0)
	# react with a little lag so drives and crossovers can create space
	var lag := 4.5 if on_ball else 3.0
	m["guard"] = (m["guard"] as Vector3).lerp(target, 1.0 - exp(-lag * dt))
	_seek(p, m["guard"], inp, 0.25, 3.0)

	# on the ball: dig in with intense D, hands up on a stationary handler
	var close_to_man := flat_dist(p.pos, man.pos) < 1.7
	if on_ball and close_to_man:
		if randf() < 0.01:
			m["intense"] = randf() < 0.5
		inp.lt = m["intense"] or man.posting
		inp.hands_up = Vector2(man.vel.x, man.vel.z).length() < 1.5 and flat_dist(man.pos, hoop) < 8.5

	# close out and contest a shot
	if holder.state == S_SHOOTING and not holder.shot_released:
		var d := flat_dist(p.pos, holder.pos)
		if d < 3.0 and (on_ball or d < 1.8):
			if m["contest_delay"] < 0.0:
				m["contest_delay"] = randf_range(0.12, 0.4)
			# react first, then close out
			var to_s := flat(holder.pos - p.pos)
			if to_s.length() > 0.7 and m["contest_delay"] < 0.15:
				inp.move = Vector2(to_s.x, to_s.z).normalized()
				inp.sprint = true
			m["contest_delay"] -= dt
			if m["contest_delay"] <= 0.0 and holder.state_t > 0.12:
				inp.jump_pressed = true
				m["contest_delay"] = 99.0
	else:
		m["contest_delay"] = -1.0

	# reach for the ball now and then
	m["steal_cd"] -= dt
	if on_ball and g.grace <= 0.0 and m["steal_cd"] <= 0.0 and flat_dist(p.pos, man.pos) < 1.3 and man.state == S_NORMAL:
		m["steal_cd"] = randf_range(1.2, 3.0)
		if randf() < 0.2:
			inp.steal_pressed = true


# ---------------------------------------------------------------- loose ball

func _loose_ball(p, g, inp, m: Dictionary) -> void:
	var ball = g.ball
	var bp: Vector3 = ball.position
	var bv: Vector3 = ball.vel
	var land := Vector3(bp.x + bv.x * 0.45, 0.0, bp.z + bv.z * 0.45)
	if ball.in_shot and not ball.rim_touched:
		# crash the glass: aim for the rebound zone in front of the rim
		var st: int = ball.shot.get("team", g.offense)
		var hoop: Vector3 = g.hoop_of(st)
		land = Vector3(hoop.x - g.attack_side(st) * 1.6, 0.0, clampf(bp.z, -1.5, 1.5))
	var my_d := flat_dist(p.pos, land)
	var rank := 0
	for t in g.teams[p.team]:
		if t != p and flat_dist(t.pos, land) < my_d:
			rank += 1
	var crashers := 3 if g.coaching[p.team]["crash"] else 2
	if rank < crashers or my_d < 2.5:
		_seek(p, land, inp, 0.1, 2.0)
		if bp.y > 1.9 and bp.y < 3.4 and bv.y < 0.5 and flat_dist(p.pos, bp) < 1.1 and p.on_ground():
			inp.jump_pressed = true
		return
	# everyone else holds shape for the last possession
	if p.team == g.offense:
		_seek(p, spot_for(p.team, p.idx, g), inp, 0.5, 5.0)
	else:
		_seek(p, zone_spot(1 - p.team, p.idx, g), inp, 0.5, 5.0)
