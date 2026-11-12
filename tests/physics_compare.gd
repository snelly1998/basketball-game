extends SceneTree
## Plays a seeded CPU-vs-CPU match and counts what the ball physics (Jolt) did:
## godot --headless --fixed-fps 60 --path . -s tests/physics_compare.gd -- --seed=1 --frames=21600
## Planned make / miss is the shot model's roll; the ball then has to go in
## for real, so "rimmed in" is a planned miss that dropped and "rimmed out"
## a planned make that didn't.

const Game = preload("res://scripts/game.gd")

const DT := 1.0 / 60.0

var game
var frames := 21600
var _f := 0
var _shot := {}
var _planned := false
var _fgm := 0
var _c := {"shots": 0, "planned_makes": 0, "made": 0, "rimmed_in": 0, "rimmed_out": 0, "rim_hits": 0,
	"board_hits": 0, "stuck": 0, "ragdolls": 0, "loose_low_s": 0.0}
var _stuck_t := 0.0
var _tick_us := 0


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
	var cam := Camera3D.new()
	root.add_child(cam)
	game = Game.new()
	root.add_child(game)
	game.setup(cam, true)
	game.ball.hit_rim.connect(func(_s): _c["rim_hits"] += 1)
	game.ball.hit_board.connect(func(_s): _c["board_hits"] += 1)


func _physics_process(_delta: float) -> bool:
	if _f >= frames or game.phase == "final":
		_report()
		return true
	var t0 := Time.get_ticks_usec()
	game.tick(DT)
	for p in game.players:
		p.rig.update_pose(DT)
	_tick_us += Time.get_ticks_usec() - t0
	_f += 1
	var b = game.ball
	if not b.shot.is_empty() and b.shot != _shot and b.shot.get("type", "") != "FREE THROW":
		_resolve()
		_shot = b.shot
		_planned = game.last_shot.get("made", false)
		_c["shots"] += 1
		if _planned:
			_c["planned_makes"] += 1
		_fgm = game.stats["fgm"][0] + game.stats["fgm"][1]
	if not _shot.is_empty() and game.stats["fgm"][0] + game.stats["fgm"][1] > _fgm:
		_fgm = game.stats["fgm"][0] + game.stats["fgm"][1]
		_c["made"] += 1
		if not _planned:
			_c["rimmed_in"] += 1
		_shot = {"done": true}
	if b.holder == null and b.position.y > 2.4 and b.vel.length() < 0.4:
		_stuck_t += DT
		if _stuck_t > 1.0 and _stuck_t - DT <= 1.0:
			_c["stuck"] += 1
			print("  STUCK ball at %s @%.1f" % [b.position, game.sim_time])
	else:
		_stuck_t = 0.0
	if b.holder == null and b.position.y < 0.5 and game.phase_is_live():
		_c["loose_low_s"] += DT       # loose on (or just off) the floor
	for p in game.players:
		if p.ragdoll != null and p.ragdoll.age <= DT * 1.5:
			_c["ragdolls"] += 1
	return false


func _resolve() -> void:
	if not _shot.is_empty() and not _shot.has("done") and _planned:
		_c["rimmed_out"] += 1


func _report() -> void:
	_resolve()
	print("RESULT frames=%d score=%s  %s  ms/tick=%.3f" % [_f, str(game.score), str(_c), _tick_us / 1000.0 / maxf(_f, 1)])
	print("STATS %s" % str(game.stats))
