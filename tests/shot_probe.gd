extends SceneTree
## Prints the driver's path through a set play, tick by tick: distance to
## the rim, speed toward it, state, jump height and where the ball goes.
## godot --headless --path . -s tests/shot_probe.gd -- --scenario=solo_layup [--every=3]

const Game = preload("res://scripts/game.gd")

var game
var _t := 0.0
var _every := 3
var _n := 0
var _scn := "solo_layup"
var _secs := 4.5


func _initialize() -> void:
	seed(3)
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--scenario="):
			_scn = a.substr(11)
		if a.begins_with("--every="):
			_every = int(a.substr(8))
		if a.begins_with("--secs="):
			_secs = float(a.substr(7))
		if a.begins_with("--seed="):
			seed(int(a.substr(7)))
	var cam := Camera3D.new()
	root.add_child(cam)
	game = Game.new()
	root.add_child(game)
	game.setup(cam, true, [["malcolm", "malcolm", "malcolm", "malcolm", "malcolm"], ["malcolm", "malcolm", "malcolm", "malcolm", "malcolm"]])
	game.start_scenario(_scn)


func _process(_delta: float) -> bool:
	for k in 4:
		game.tick(1.0 / 60.0)
		for p in game.players:
			p.rig.update_pose(1.0 / 60.0)
		_t += 1.0 / 60.0
		_n += 1
		var d = game._sc.get("drv", game.teams[0][1])
		if _n % _every == 0:
			var h: Vector3 = game.hoop_of(d.team)
			var to_h := Vector3(h.x - d.pos.x, 0.0, h.z - d.pos.z)
			var dist := to_h.length()
			var vt: float = d.vel.dot(to_h / maxf(dist, 0.001))
			var b: Vector3 = game.ball.position
			var feet := ""
			for i in 2:
				feet += "%s" % ("D" if d.rig._foot_swing[i] == -1.0 else ("a" if d.rig._foot_swing[i] == -2.0 else "s"))
			print("%5.2f st=%d %-9s d=%.2f vt=%5.2f v=%.2f y=%.2f ball(%5.2f,%4.2f,%5.2f) held=%s fill=%.2f feet=%s js=%.2f mo=%.2f" % [
				_t, d.state, d.shot_type if d.state == 1 else "", dist, vt, Vector2(d.vel.x, d.vel.z).length(), d.jump_y,
				b.x - h.x, b.y, b.z - h.z, "y" if game.ball.holder == d else "n", d.shot_fill, feet, d.rig._js_w, d.rig._mo_w])
		if _t > _secs:
			return true
	return false
