extends SceneTree
## Determinism trace for refactors: runs a seeded match (or a scenario) at a
## fixed 60 Hz and prints a running hash of every body part, the ball and the
## score once a second. Two builds that print the same lines play the same game.
## godot --headless --fixed-fps 60 --path . -s tests/regress_trace.gd -- --seed=1 --frames=3600 [--scenario=NAME] [--home=MMMMM --away=TLMML]
## The match ticks once per physics engine step (60 engine steps a second of
## match), run 50 steps a frame so it goes fast.

const Game = preload("res://scripts/game.gd")

const DT := 1.0 / 60.0

var game
var frames := 3600
var _h := ""


func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	Engine.max_physics_steps_per_frame = 64
	Engine.time_scale = 50.0
	Engine.physics_ticks_per_second = 3000
	for a in args:
		if a.begins_with("--seed="):
			seed(int(a.substr(7)))
		if a.begins_with("--frames="):
			frames = int(a.substr(9))
	var bodies := [[], []]
	for a in args:
		for k in [["--home=", 0], ["--away=", 1]]:
			if a.begins_with(k[0]):
				var names := {"L": "larry", "M": "malcolm", "T": "tim"}
				for c in a.substr(k[0].length()):
					bodies[k[1]].append(names[c])
	var cam := Camera3D.new()
	root.add_child(cam)
	game = Game.new()
	root.add_child(game)
	game.setup(cam, true, bodies)
	for a in args:
		if a.begins_with("--scenario="):
			game.start_scenario(a.substr(11))


var _f := 0


func _physics_process(_delta: float) -> bool:
	if _f >= frames:
		print("END %s" % _h)
		return true
	game.tick(DT)
	for p in game.players:
		p.rig.update_pose(DT)
	_h = (_h + _state()).md5_text()
	_f += 1
	if _f % 60 == 0:
		print("t=%d %s score=%s phase=%s q=%d clock=%.3f" % [_f / 60, _h.substr(0, 10), str(game.score), game.phase,
				game.quarter, game.game_clock])
	return false


func _state() -> String:
	var parts := [game.score, game.phase, game.offense, game.shot_clock, game.game_clock,
			game.ball.position, game.ball.velocity if "velocity" in game.ball else 0]
	for p in game.players:
		parts.append([p.pos, p.vel, p.facing, p.jump_y, p.state, p.dribble_phase, p.ball_local])
		var stack: Array = [p.rig]
		while not stack.is_empty():
			var n = stack.pop_back()
			if n is Node3D:
				parts.append(n.transform)
			for c in n.get_children():
				stack.append(c)
	return var_to_str(parts)
