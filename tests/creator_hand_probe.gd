extends SceneTree
## How far the ball sits from the shooting hand through a created jumper
## (solo_jumper scenario): the ball should ride the palm until the release.
## godot --headless --path . -s tests/creator_hand_probe.gd -- [--stock]

const Game = preload("res://scripts/game.gd")
const Store = preload("res://scripts/creator/anim_store.gd")

var game
var _f := 0
var worst := 0.0
var sum := 0.0
var n := 0
var stock := false


func _initialize() -> void:
	stock = OS.get_cmdline_user_args().has("--stock")
	seed(3)
	var cam := Camera3D.new()
	root.add_child(cam)
	game = Game.new()
	root.add_child(game)
	game.setup(cam, true)
	game.start_scenario("solo_jumper")


func _shot() -> Dictionary:
	var s := Store.new_shot()
	s["frames"]["set"] = {"elev": 118.0, "flare": 8.0, "elbow": 75.0}
	s["frames"]["release"] = {"elev": 160.0, "flare": 6.0, "elbow": 20.0}
	s["frames"]["follow"] = {"elev": 165.0, "flare": 5.0, "elbow": 5.0}
	s["kick"] = 25.0
	s["base_width"] = 0.44
	return s


func _physics_process(_d: float) -> bool:
	if _f == 0 and not stock:
		game.apply_custom(0, {"moves": {}, "shot": Store.compile_shot(_shot())})
	_f += 1
	game.tick(1.0 / 60.0)
	for p in game.players:
		p.rig.update_pose(1.0 / 60.0)
		if p.state == 1 and p.has_ball() and not p.shot_released and p.shot_type in Store.JUMP_SHOTS:
			# the palm under the ball: the shooting hand plus the hold offset
			# both hands on the ball: the shooting palm under it, the guide hand
			# on its side (the ball centre is about 0.13 m off each)
			var d: float = maxf(p.rig.hand_world[0].distance_to(game.ball.position), p.rig.hand_world[1].distance_to(game.ball.position)) / p.size
			var gap := maxf(d - 0.135, 0.0)
			worst = maxf(worst, gap)
			sum += gap
			n += 1
			if _f % 3 == 0:
				print("t=%.2f %s gap %.3f m" % [p.state_t, p.shot_type, gap])
	if _f >= 60 * 8:
		print("%s: frames %d, mean gap %.3f m, worst %.3f m" % ["stock" if stock else "created", n, sum / maxf(n, 1), worst])
		quit()
		return true
	return false
