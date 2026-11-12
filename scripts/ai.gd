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


func seek(p, target: Vector3, inp, arrive := 0.35, sprint_dist := 5.0) -> void:
	var d := Vector3(target.x - p.pos.x, 0.0, target.z - p.pos.z)
	var l := d.length()
	if l < arrive:
		inp.move = Vector2.ZERO
		return
	var mag := clampf(l / 1.2, 0.3, 1.0)
	inp.move = Vector2(d.x, d.z) / l * mag
	inp.sprint = l > sprint_dist


func nearest_opp_dist(p, g, from := Vector3.INF) -> float:
	var at: Vector3 = p.pos if from == Vector3.INF else from
	var best := 999.0
	for o in g.teams[1 - p.team]:
		best = minf(best, Geom.flat_dist(at, o.pos))
	return best
