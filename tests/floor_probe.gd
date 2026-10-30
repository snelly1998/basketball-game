extends SceneTree
## Finds feet through the floor: every tick, how far the bottom of each
## player's feet (ankle and toe, less the foot's radius) is below the floor,
## with what the player was doing. Prints the worst and a count per cause.
## godot --headless --fixed-fps 60 --path . -s tests/floor_probe.gd -- --scenario=solo_moves [--frames=1800] [--limit=0.01]

const Game = preload("res://scripts/game.gd")
const StickFigure = preload("res://scripts/stick_figure.gd")

const DT := 1.0 / 60.0

var game
var frames := 1800
var limit := 0.01
var _f := 0
var _counts := {}
var _worst := {}
var _n := 0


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
		if a == "--mm=off":
			StickFigure.use_mm = false
	var cam := Camera3D.new()
	root.add_child(cam)
	game = Game.new()
	root.add_child(game)
	game.setup(cam, true)
	if sc != "":
		game.start_scenario(sc)


func _physics_process(_delta: float) -> bool:
	if _f >= frames:
		print("FLOOR %d foot-frames, %d under by more than %.3f" % [_n, _sum(), limit])
		var keys := _counts.keys()
		keys.sort_custom(func(a, b): return _counts[a] > _counts[b])
		for k in keys.slice(0, 15):
			print("TOTAL %-28s %5d  worst %.3f" % [k, _counts[k], _worst[k]])
		return true
	game.tick(DT)
	for p in game.players:
		p.rig.update_pose(DT)
	_f += 1
	if game.sim_time < 0.4:
		return false
	for p in game.players:
		if p.ragdoll != null or p.rig.leg_world.size() < 8:
			continue
		var r: float = StickFigure.LIMB_R * 0.9 * p.size
		for side in 2:
			_n += 1
			var lw: Array = p.rig.leg_world
			var ank: float = lw[side * 4 + 2].y - StickFigure.LIMB_R * p.size
			var toe: float = lw[side * 4 + 3].y - r
			var under := -minf(ank, toe)
			if under < limit:
				continue
			var why := "%s st%d %s" % ["ankle" if ank < toe else "toe", p.state, p.move_kind if p.move_kind != "" else "-"]
			if p.rig._mo_feet:
				why += " clipfeet"
			if p.rig._mo_mm:
				why += " mm"
			_counts[why] = _counts.get(why, 0) + 1
			_worst[why] = maxf(_worst.get(why, 0.0), under)
	return false


func _sum() -> int:
	var t := 0
	for k in _counts:
		t += _counts[k]
	return t
