extends SceneTree
## The move and jumpshot creator's realism checks: every template passes,
## and each kind of unrealistic edit is caught with a reason. Then a match
## runs with created moves and a jumpshot equipped on the home team.
## godot --headless --path . -s tests/creator_test.gd

const Realism = preload("res://scripts/creator/realism.gd")
const Store = preload("res://scripts/creator/anim_store.gd")
const Game = preload("res://scripts/game.gd")

var fails := 0


func _expect(label: String, problems: Array, want_ok: bool) -> void:
	var ok := problems.is_empty()
	var good := ok == want_ok
	if not good:
		fails += 1
	print("%s %-44s %s" % ["PASS" if good else "FAIL", label, "realistic" if ok else str(problems[0]) + ("" if problems.size() == 1 else "  (+%d more)" % (problems.size() - 1))])
	if not good and not ok:
		for p in problems:
			print("        ", p)


func _move(base: String, edit: Callable) -> Dictionary:
	var m := Store.new_move(base)
	edit.call(m)
	return m


func _shot(edit: Callable) -> Dictionary:
	var s := Store.new_shot()
	edit.call(s)
	return s


func _initialize() -> void:
	for base in Store.BASES:
		_expect("template " + base, Realism.check_move(Store.new_move(base)), true)
	_expect("template jumpshot", Realism.check_shot(Store.new_shot()), true)

	# moves that should be allowed
	_expect("deeper crossover", Realism.check_move(_move("CROSSOVER", func(m): m["keys"][1]["sink"] = 0.13)), true)
	_expect("long hesitation", Realism.check_move(_move("HESITATION", func(m): m["duration"] = 1.2)), true)
	# and ones that shouldn't
	_expect("knees through the floor (sink 30 cm)", Realism.check_move(_move("CROSSOVER", func(m): m["keys"][1]["sink"] = 0.3)), false)
	_expect("hips flung 25 cm", Realism.check_move(_move("CROSSOVER", func(m): m["keys"][1]["shift"] = -0.25)), false)
	_expect("folded over 50 degrees", Realism.check_move(_move("HESITATION", func(m): m["keys"][3]["lean"] = 50.0)), false)
	_expect("leaning back 20", Realism.check_move(_move("HESITATION", func(m): m["keys"][1]["lean"] = -20.0)), false)
	_expect("side lean 25", Realism.check_move(_move("CROSSOVER", func(m): m["keys"][1]["tilt"] = -25.0)), false)
	_expect("legs scissor (step across)", Realism.check_move(_move("CROSSOVER", func(m): m["step"]["side"] = 0.2)), false)
	_expect("lunge 90 cm", Realism.check_move(_move("CROSSOVER", func(m): m["step"]["side"] = -0.9)), false)
	_expect("teleport step (tiny swing)", Realism.check_move(_move("CROSSOVER", func(m): m["step"]["u1"] = m["step"]["u0"] + 0.1)), false)
	_expect("between the legs, no step", Realism.check_move(_move("BETWEEN THE LEGS", func(m): m["step"]["on"] = false)), false)
	_expect("between the legs, feet together", Realism.check_move(_move("BETWEEN THE LEGS", func(m): m["step"]["fwd"] = 0.05)), false)
	_expect("hesi in 0.2 s", Realism.check_move(_move("HESITATION", func(m): m["duration"] = 0.2)), false)
	_expect("ends off balance", Realism.check_move(_move("CROSSOVER", func(m):
		m["keys"][-1]["shift"] = -0.14
		m["keys"][-1]["tilt"] = -12.0)), false)
	_expect("hesi on one foot leaning out", Realism.check_move(_move("HESITATION", func(m):
		m["step"] = {"on": true, "u0": 0.05, "u1": 0.9, "side": -0.4, "fwd": 0.1}
		m["keys"][2]["shift"] = 0.12)), false)

	# jumpshots
	_expect("high release", Realism.check_shot(_shot(func(s): s["frames"]["set"]["elev"] = 118.0; s["frames"]["set"]["elbow"] = 75.0; s["frames"]["release"]["elev"] = 160.0; s["frames"]["release"]["elbow"] = 20.0; s["frames"]["follow"]["elev"] = 165.0)), true)
	_expect("quick one-motion", Realism.check_shot(_shot(func(s): s["gather"] = 0.2; s["release_at"] = 0.85)), true)
	_expect("elbow bent backwards", Realism.check_shot(_shot(func(s): s["frames"]["follow"]["elbow"] = -15.0)), false)
	_expect("arm past straight up", Realism.check_shot(_shot(func(s): s["frames"]["release"]["elev"] = 200.0)), false)
	_expect("chicken wing 60", Realism.check_shot(_shot(func(s): s["frames"]["set"]["flare"] = 60.0)), false)
	_expect("set below the shoulder", Realism.check_shot(_shot(func(s): s["frames"]["set"]["elev"] = 45.0)), false)
	_expect("set behind the head", Realism.check_shot(_shot(func(s): s["frames"]["set"]["elev"] = 150.0; s["frames"]["set"]["elbow"] = 120.0)), false)
	_expect("release doesn't extend", Realism.check_shot(_shot(func(s): s["frames"]["release"]["elbow"] = 100.0)), false)
	_expect("released on the way down", Realism.check_shot(_shot(func(s): s["release_at"] = 1.6)), false)
	_expect("thrown before the jump", Realism.check_shot(_shot(func(s): s["release_at"] = 0.3)), false)
	_expect("dunk-height jump", Realism.check_shot(_shot(func(s): s["jump"] = 4.5)), false)
	_expect("snap gather 0.1", Realism.check_shot(_shot(func(s): s["gather"] = 0.1)), false)
	_expect("deep dip in a quick gather", Realism.check_shot(_shot(func(s): s["gather"] = 0.17; s["knee_dip"] = 78.0)), false)
	_expect("feet together", Realism.check_shot(_shot(func(s): s["base_width"] = 0.1)), false)
	_expect("follow-through pointing down", Realism.check_shot(_shot(func(s): s["frames"]["follow"]["elev"] = 60.0)), false)

	var fx := Realism.shot_effects(Store.new_shot())
	print("stock-like jumpshot effects: contest x%.2f, green x%.2f, release %.2f m at %.2f s" % [fx["contest_k"], fx["hw_k"], fx["release_h"], fx["release_t"]])

	# a match with them equipped
	var data := {"moves": [], "jumpshots": [], "equipped": {}}
	for base in Store.BASES:
		var m := Store.new_move(base)
		m["name"] = "test " + base
		if base == "CROSSOVER":
			m["keys"][1]["sink"] = 0.13
		data["moves"].append(m)
		data["equipped"][base] = m["name"]
	var js := _shot(func(s): s["frames"]["set"]["elev"] = 118.0; s["frames"]["set"]["elbow"] = 75.0; s["frames"]["release"]["elev"] = 160.0; s["frames"]["release"]["elbow"] = 20.0; s["frames"]["follow"]["elev"] = 165.0)
	data["jumpshots"].append(js)
	data["equipped"][Store.JUMPSHOT] = js["name"]
	var path := "user://creator_test.json"
	Store.save_all(data, path)
	var back := Store.load_all(path)
	if back["moves"].size() != 4 or back["jumpshots"].size() != 1:
		fails += 1
		print("FAIL save/load round trip")
	var eq := Store.equipped(back)
	_eq = Store.equipped(back)
	var cam := Camera3D.new()
	root.add_child(cam)
	game = Game.new()
	root.add_child(game)
	game.setup(cam, true)


var _eq := {}
var game
var _f := 0
var shots := 0
var moves := 0


func _physics_process(_d: float) -> bool:
	if _f == 0:
		game.apply_custom(0, _eq)
	if _f >= 60 * 120:
		print("120 s match with created moves equipped: %d home jumpers, %d dribble move frames starting, score %s" % [shots, moves, str(game.score)])
		if shots + moves == 0:
			fails += 1
			print("FAIL nothing was played in the match")
		print("FAILURES: %d" % fails)
		quit(1 if fails > 0 else 0)
		return true
	_f += 1
	game.tick(1.0 / 60.0)
	for p in game.players:
		p.rig.update_pose(1.0 / 60.0)
		if p.team == 0 and p.state == 1 and p.state_t < 0.017 and p.shot_type in Store.JUMP_SHOTS:
			shots += 1
		if p.team == 0 and p.rig._dm_on and p.rig._dm_w < 0.2:
			moves += 1
	return false
