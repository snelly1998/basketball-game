extends SceneTree
## Finds snaps: every tick, the second difference of each joint of every
## player near the ball, and of the ball, and prints the ones over a limit
## with what the player was doing.
## godot --headless --fixed-fps 60 --path . -s tests/snap_probe.gd -- --scenario=solo_dunk [--frames=600] [--limit=0.03] [--seed=N]

const Game = preload("res://scripts/game.gd")

const DT := 1.0 / 60.0

var game
var frames := 600
var limit := 0.03
var _f := 0
var _hist := {}      # key -> [p_prev2, p_prev]
var _counts := {}


func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	Engine.max_physics_steps_per_frame = 64
	Engine.time_scale = 30.0
	Engine.physics_ticks_per_second = 1800
	var sc := ""
	for a in args:
		if a.begins_with("--seed="):
			seed(int(a.substr(7)))
		if a.begins_with("--frames="):
			frames = int(a.substr(9))
		if a.begins_with("--limit="):
			limit = float(a.substr(8))
		if a.begins_with("--scenario="):
			sc = a.substr(11)
	var cam := Camera3D.new()
	root.add_child(cam)
	game = Game.new()
	root.add_child(game)
	game.setup(cam, true)
	if sc != "":
		game.start_scenario(sc)


func _physics_process(_delta: float) -> bool:
	if _f >= frames:
		var keys := _counts.keys()
		keys.sort_custom(func(a, b): return _counts[a] > _counts[b])
		for k in keys.slice(0, 15):
			print("TOTAL %s %d" % [k, _counts[k]])
		return true
	game.tick(DT)
	for p in game.players:
		p.rig.update_pose(DT)
	_f += 1
	_check("ball", game.ball._mesh.global_position, null)
	for p in game.players:
		var who: String = p.role + str(p.team)
		if p.global_position.distance_to(game.ball.global_position) > 3.0 and p.ragdoll == null:
			# out of sight of the probe: start its history afresh when it comes back
			for k in _hist.keys():
				if k.begins_with(who + "/"):
					_hist.erase(k)
			continue
		for n in p.rig._knobs:
			_check("%s/%s" % [p.role + str(p.team), n], p.rig._knobs[n].global_position, p)
		_check("%s/head" % [p.role + str(p.team)], p.rig._head.global_position, p)
	return false


func _check(key: String, at: Vector3, p) -> void:
	var h: Array = _hist.get(key, [])
	h.append(at)
	if h.size() > 3:
		h.pop_front()
	_hist[key] = h
	if h.size() < 3:
		return
	var acc: float = (h[2] - 2.0 * h[1] + h[0]).length()
	if acc < limit or game.sim_time < 0.4:
		return
	var part := key.get_slice("/", 1) if key.contains("/") else "ball"
	_counts[part] = _counts.get(part, 0) + 1
	var ctx := ""
	var b = game.ball
	if p != null:
		ctx = "st=%d %s t=%.2f jy=%.2f hang=%.2f fall=%.2f rag=%s js=%.2f mo=%.2f hangw=%.2f falw=%.2f" % [p.state, p.shot_type, p.state_t, p.jump_y, p.hang_t, p.fall_t, p.ragdoll != null, p.rig._js_w, p.rig._mo_w, p.rig._w_hang, p.rig._w_fall]
	else:
		ctx = "holder=%s free=%s shot=%s rim=%s y=%.2f" % [b.holder.role if b.holder else "-", b.dribble_free, b.in_shot, b.rim_touched, b.position.y]
	print("SNAP @%.2f %s acc %.3f %s" % [game.sim_time, key, acc, ctx])
