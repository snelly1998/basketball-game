extends RefCounted
## A loose ball or a shot in the air: the nearest few crash for it, the rest
## hold their spots.

const AIBrain = preload("res://scripts/ai.gd")
const Formations = preload("res://scripts/ai/formations.gd")
const Geom = preload("res://scripts/util/geom.gd")
const Court = preload("res://scripts/court.gd")

var brain: AIBrain


func _init(owner_node: AIBrain) -> void:
	brain = owner_node


func loose_ball(p, g, inp, m: Dictionary) -> void:
	var ball = g.ball
	var bp: Vector3 = ball.position
	var bv: Vector3 = ball.vel
	var land := Vector3(bp.x + bv.x * 0.45, 0.0, bp.z + bv.z * 0.45)
	if ball.in_shot and not ball.rim_touched:
		# crash the glass: aim for the rebound zone in front of the rim
		var st: int = ball.shot.get("team", g.offense)
		var hoop: Vector3 = g.hoop_of(st)
		land = Vector3(hoop.x - g.attack_side(st) * 1.6, 0.0, clampf(bp.z, -1.5, 1.5))
	if ball.in_shot and not ball.rim_touched:
		var st2: int = ball.shot.get("team", g.offense)
		if p.team != st2 and _box_out(p, g, inp, g.hoop_of(st2)):
			return
		if p.team == st2 and _get_back(p, g, inp, land):
			return
	var my_d := Geom.flat_dist(p.pos, land)
	var rank := 0
	for t in g.teams[p.team]:
		if t != p and Geom.flat_dist(t.pos, land) < my_d:
			rank += 1
	var crashers := 3 if g.coaching[p.team]["crash"] else 2
	if rank < crashers or my_d < 2.5:
		brain.seek(p, land, inp, 0.1, 2.0)
		# a shot that hasn't hit the rim is left alone above the ring (goaltending)
		var top := Court.RIM_H - 0.1 if ball.in_shot and not ball.rim_touched else 3.4
		if bp.y > 1.9 and bp.y < top and bv.y < 0.5 and Geom.flat_dist(p.pos, bp) < 1.1 and p.on_ground():
			inp.jump_pressed = true
		return
	# everyone else holds shape for the last possession
	if p.team == g.offense:
		brain.seek(p, Formations.spot_for(p.team, p.idx, g), inp, 0.5, 5.0)
	else:
		brain.seek(p, Formations.zone_spot(1 - p.team, p.idx, g), inp, 0.5, 5.0)


## The shot is up: find the man nearest you and put your body between him
## and the rim (a box-out). Bodies don't overlap, so he has to go round you.
## Returns false when nobody is close enough to box.
func _box_out(p, g, inp, hoop: Vector3) -> bool:
	var man = null
	var best := 3.2
	for o in g.teams[1 - p.team]:
		if o.state == AIBrain.S_SHOOTING:
			continue
		var d := Geom.flat_dist(o.pos, p.pos)
		# a teammate already nearer him has him
		var taken := false
		for t in g.teams[p.team]:
			if t != p and Geom.flat_dist(t.pos, o.pos) < d - 0.3:
				taken = true
		if not taken and d < best:
			best = d
			man = o
	if man == null:
		return false
	var to_rim := Geom.flat(hoop - man.pos)
	if to_rim.length() < 0.8:
		return false
	var spot: Vector3 = Geom.flat(man.pos) + to_rim.normalized() * 0.62
	brain.seek(p, spot, inp, 0.08, 1.2)
	return true


## The shot is up and you're not one of the crashers: leak back so a long
## rebound isn't a free run the other way. The guards sprint back to half
## court; the rest hold their spot.
func _get_back(p, g, inp, land: Vector3) -> bool:
	var my_d := Geom.flat_dist(p.pos, land)
	var rank := 0
	for t in g.teams[p.team]:
		if t != p and Geom.flat_dist(t.pos, land) < my_d:
			rank += 1
	var crashers := 3 if g.coaching[p.team]["crash"] else 2
	if rank < crashers or my_d < 2.5:
		return false
	if p.idx > 1:
		return false
	var s: float = g.attack_side(p.team)
	brain.seek(p, Vector3(-s * 1.5, 0.0, -2.0 if p.idx == 0 else 2.0), inp, 0.5, 3.0)
	return true
