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
