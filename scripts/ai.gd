extends Node
## CPU basketball brain. It only ever produces a PlayerInput, the same thing a
## human produces, so CPU players obey exactly the same rules and animations.
## think() picks what each player is doing; the decisions are in scripts/ai/:
## formations (the 1-3-1 set and the 2-3 zone), offense, defense and
## rebounding. Each player's memory between ticks lives here (memory()).

const PlayerInput = preload("res://scripts/player_input.gd")
const Court = preload("res://scripts/court.gd")
const Formations = preload("res://scripts/ai/formations.gd")
const Offense = preload("res://scripts/ai/offense.gd")
const Defense = preload("res://scripts/ai/defense.gd")
const Rebounding = preload("res://scripts/ai/rebounding.gd")
const Geom = preload("res://scripts/util/geom.gd")

# Player.State values
const S_NORMAL := 0
const S_SHOOTING := 1

var _mem := {}

# the components
var offense: Offense
var defense: Defense
var rebounding: Rebounding


func _init() -> void:
	offense = Offense.new(self)
	defense = Defense.new(self)
	rebounding = Rebounding.new(self)


func memory(p) -> Dictionary:
	if not _mem.has(p):
		_mem[p] = {
			"decide": randf_range(0.2, 0.6), "target": p.pos, "drive": false,
			"wants_shot": false, "wants_pass": -1, "release_at": 0.72, "hold": 0.0,
			"cut": randf_range(2.0, 6.0), "cutting": 0.0, "cut_target": Vector3.ZERO,
			"contest_delay": -1.0, "steal_cd": randf_range(1.0, 3.0), "drift": Vector3.ZERO,
			"guard": p.pos, "cross": false, "flick": Vector3.ZERO, "call_screen": 0.0,
			"spread": 1.0, "rel_set": false, "fake": false, "post": 0.0, "post_move": "",
			"alley": false, "intense": false, "bad_spot_t": 0.0,
		}
	return _mem[p]


func think(p, g, dt: float):
	var inp = PlayerInput.new()
	var m := memory(p)
	if g.phase == "break" or g.phase == "final":
		return inp
	if g.phase == "dead":
		var team_ball: int = g.next_inbound.get("team", g.offense)
		if p.team == team_ball:
			seek(p, Formations.spot_for(p.team, p.idx, g), inp, 0.6, 6.0)
		else:
			seek(p, Formations.zone_spot(team_ball, p.idx, g), inp, 0.6, 6.0)
		return inp
	var holder = g.ball.holder
	if g.inbounder != null and holder == g.inbounder and holder.team == p.team and holder != p:
		var k := inbound_role(p, g)
		if k >= 0:
			# the guards come back to the ball to take the inbound pass
			var spot: Vector3 = g.inbound_spot
			var into := Vector3(-signf(spot.x), 0.0, 0.0) if absf(spot.x) > Court.HALF_L else Vector3(0.0, 0.0, -signf(spot.z))
			var lat := Vector3(into.z, 0.0, -into.x)
			var tgt := spot + into * (3.2 + k * 1.5) + lat * (2.2 if k == 0 else -2.6)
			tgt.x = clampf(tgt.x, -Court.HALF_L + 0.8, Court.HALF_L - 0.8)
			tgt.z = clampf(tgt.z, -Court.HALF_W + 0.8, Court.HALF_W - 0.8)
			seek(p, tgt, inp, 0.4, 3.0)
			return inp
	if holder == null and p.alley_t > 0.0:
		offense.alley_run(p, inp)
	elif holder == null and g.ball.is_pass and g.ball.pass_to != null and not g.ball.in_shot:
		_pass_in_air(p, g, inp)
	elif holder == null:
		rebounding.loose_ball(p, g, inp, m)
	elif holder.team == p.team:
		if holder != p and p.lane_t > 2.0 and p.alley_t <= 0.0:
			# three seconds in the lane: whatever he was doing, get out
			p.clear_screen()
			seek(p, Formations.lane_exit(p.pos, g.attack_side(p.team)), inp, 0.1, 0.5)
			inp.sprint = true
		elif holder != p and (p.screen_t > 0.0 or p.roll_t > 0.0):
			offense.screener(p, g, inp, holder)
		elif holder == p:
			offense.handler(p, g, inp, m, dt)
		else:
			offense.off_ball(p, g, inp, m, dt)
	else:
		defense.defend(p, g, inp, m, dt)
	return inp


## 0 or 1 for the two lowest-numbered teammates of the inbounder (the guards
## who come back for the pass), else -1.
func inbound_role(p, g) -> int:
	var k := 0
	for t in g.teams[p.team]:
		if t == g.inbounder:
			continue
		if t == p:
			return k if k < 2 else -1
		k += 1
	return -1


## Run to target. With chop = true he gets there under control: once his
## stopping distance reaches the target he stops pushing and chops his steps
## (a closeout that doesn't fly past, or into, the man).
func seek(p, target: Vector3, inp, arrive := 0.35, sprint_dist := 5.0, chop := false) -> void:
	var d := Vector3(target.x - p.pos.x, 0.0, target.z - p.pos.z)
	var l := d.length()
	if l < arrive:
		inp.move = Vector2.ZERO
		return
	var mag := clampf(l / 1.2, 0.3, 1.0)
	inp.move = Vector2(d.x, d.z) / l * mag
	# tired legs pace themselves: only a long way off is worth a sprint
	inp.sprint = l > sprint_dist * (1.0 if p.energy > 0.35 else 1.8)
	if chop:
		var spd := Vector2(p.vel.x, p.vel.z).length()
		if spd * spd / (2.0 * 11.0) > l - arrive:
			inp.sprint = false
			inp.move *= 0.25


func nearest_opp_dist(p, g, from := Vector3.INF) -> float:
	var at: Vector3 = p.pos if from == Vector3.INF else from
	var best := 999.0
	for o in g.teams[1 - p.team]:
		best = minf(best, Geom.flat_dist(at, o.pos))
	return best


## A pass in the air is not a loose ball: the man it's thrown to goes to meet
## it where it was aimed, his teammates keep their spots, and only a defender
## close to its path goes for it; the rest of the defence holds the zone.
func _pass_in_air(p, g, inp) -> void:
	var r = g.ball.pass_to
	var ball = g.ball
	if p == r:
		var aim: Vector3 = ball.pass_aim if ball.pass_aim != Vector3.INF else p.pos
		seek(p, aim, inp, 0.15, 3.0)
		return
	if p.team == r.team:
		seek(p, Formations.spot_for(p.team, p.idx, g), inp, 0.5, 5.0)
		return
	# defence: jump the lane if the ball's path comes within reach in time
	var a := Geom.flat(ball.position)
	var b: Vector3 = Geom.flat(ball.pass_aim) if ball.pass_aim != Vector3.INF else Geom.flat(r.pos)
	var ab := b - a
	var u := 0.0 if ab.length_squared() < 0.01 else clampf((Geom.flat(p.pos) - a).dot(ab) / ab.length_squared(), 0.0, 1.0)
	var on_path: Vector3 = a + ab * u
	var fv := Vector2(ball.vel.x, ball.vel.z).length()
	var t_ball := (ab.length() * u) / maxf(fv, 1.0)
	var gap := Geom.flat_dist(p.pos, on_path)
	if gap < 0.6 + t_ball * 4.0 and u < 0.95:
		seek(p, on_path, inp, 0.05, 0.5)
		return
	# the zone man whose area the catch is in closes out on the catch: sprint,
	# then chop the steps at the end so he doesn't fly by
	var closer := 0
	var cbest := INF
	for t in g.teams[p.team]:
		var dz := Geom.flat_dist(Formations.zone_spot(r.team, t.idx, g), b)
		if dz < cbest:
			cbest = dz
			closer = t.idx
	if closer == p.idx and Geom.flat_dist(b, g.hoop_of(r.team)) < 10.5:
		var dh := Geom.flat(g.hoop_of(r.team) - b).normalized()
		seek(p, b + dh * 1.1, inp, 0.2, 2.0, true)
		return
	seek(p, Formations.zone_spot(r.team, p.idx, g), inp, 0.5, 4.0)
