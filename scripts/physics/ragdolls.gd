extends RefCounted
## Starts, runs and ends the ragdolls: a player knocked off his feet (a hard
## foul, a charge, a hit in the air) goes limp in the physics engine and the
## match follows his body where it lands; he gets up from where it lies.

const Game = preload("res://scripts/game.gd")
const Player = preload("res://scripts/player.gd")
const Ragdoll = preload("res://scripts/physics/ragdoll.gd")

var g: Game
var _set_pos := {}       # player -> where the ragdoll last put him


func _init(owner_node: Game) -> void:
	g = owner_node


func step(dt: float) -> void:
	for p in g.players:
		if p.ragdoll_req and p.ragdoll == null:
			_try_start(p)
		if p.ragdoll != null:
			_follow(p, dt)


func _try_start(p) -> void:
	if p.fall_t <= 0.0 and p.fall_on_land <= 0.0:
		p.ragdoll_req = false        # he has already got up
		return
	# a shooter hit before he lets go still gets the shot away first
	if p.state == Player.State.SHOOTING and not p.shot_released and p.has_ball():
		return
	var rig = p.rig
	if rig.world_pose.is_empty() or rig.world_pose_prev.is_empty():
		return
	p.ragdoll_req = false
	var vel := {}
	var dt: float = maxf(rig.frame_dt, 1.0 / 120.0)
	for k in rig.world_pose:
		var a = rig.world_pose[k]
		var b = rig.world_pose_prev[k]
		if a is Array:
			vel[k] = [((a[0] - b[0]) / dt).limit_length(9.0), ((a[1] - b[1]) / dt).limit_length(9.0)]
		else:
			vel[k] = ((a - b) / dt).limit_length(9.0)
	var r := Ragdoll.new()
	g.add_child(r)
	r.build(p, rig.world_pose, vel, p.ragdoll_push)
	p.ragdoll = r
	_set_pos[p] = p.pos
	if g.autoplay:
		print("  @%.2f ragdoll t%d %s push %.1f m/s %s" % [g.sim_time, p.team, p.role, p.ragdoll_push.length(), "in the air" if not p.on_ground() else "on the floor"])


func _follow(p, dt: float) -> void:
	var r = p.ragdoll
	r.age += dt
	# the match moved him somewhere else (a dead ball, a new possession): let go
	if p.pos.distance_to(_set_pos.get(p, p.pos)) > 0.5:
		_end(p, false)
		return
	var pel: Vector3 = r.point("pelvis")
	var pv: Vector3 = r.pelvis_velocity()
	p.pos = Vector3(pel.x, 0.0, pel.z)
	p.vel = Vector3(pv.x, 0.0, pv.z)
	_set_pos[p] = p.pos
	p.sync_transform()
	var done: bool = r.age > 0.6 and p.on_ground() and p.fall_on_land <= 0.0 and p.fall_t < 0.45 and r.speed() < 1.5
	if done or r.age > 4.0 or p.fall_t <= 0.0 and p.fall_on_land <= 0.0 and r.age > 0.3:
		_end(p, true)


func _end(p, blend: bool) -> void:
	p.rig.ragdoll_release(blend)
	p.ragdoll.queue_free()
	p.ragdoll = null
	_set_pos.erase(p)
