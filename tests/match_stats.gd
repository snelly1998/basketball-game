extends SceneTree
## Box-score style numbers for CPU vs CPU basketball, to compare how real the
## game plays before and after a change (shot diet, contests, pace, running).
## godot --headless --fixed-fps 60 --path . -s tests/match_stats.gd -- --seed=1 --minutes=12
## Prints shots by zone (rim, short mid, long two, three) with FG%, how
## contested they were, assisted catch-and-shoots, rebounds, turnovers,
## possessions and how much of the time players sprint.

const Game = preload("res://scripts/game.gd")

const DT := 1.0 / 60.0

var game
var frames := 43200
var _f := 0
var _last_banner := ""
var _tf := {}
var _to_where := {}
var _last_bucket := ""
var _snap := ""
var _shots := []                 # [zone, contest, made?, shooter, catch_and_shoot]
var _pending := {}
var _last_shot_ref := {}
var _sprint_frames := 0
var _move_frames := 0
var _poss := 0
var _last_offense := -1
var _orb := 0
var _drb := 0
var _shot_in_air := false
var _shot_team := -1
var _energy_min := 1.0
var _energy_sum := 0.0
var _energy_n := 0
var _hold_frames := 0
var _crowd_frames := 0
var _legs := 0
var _turnovers := {}


func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	Engine.max_physics_steps_per_frame = 64
	Engine.time_scale = 50.0
	Engine.physics_ticks_per_second = 3000
	for a in args:
		if a.begins_with("--seed="):
			seed(int(a.substr(7)))
		if a.begins_with("--minutes="):
			frames = int(float(a.substr(10)) * 3600.0)
	var cam := Camera3D.new()
	root.add_child(cam)
	game = Game.new()
	root.add_child(game)
	game.setup(cam, true, [["tim", "tim", "malcolm", "malcolm", "larry"], ["tim", "tim", "malcolm", "malcolm", "larry"]])


static func _zone(d: float, three: bool) -> String:
	if three:
		return "three"
	if d < 2.5:
		return "rim"
	if d < 5.0:
		return "short2"
	return "long2"


func _physics_process(_delta: float) -> bool:
	if _f >= frames or game.phase == "final":
		_report()
		return true
	var before_shot: Dictionary = game.last_shot
	var holder_before = game.ball.holder
	game.tick(DT)
	for p in game.players:
		p.rig.update_pose(DT)
	_f += 1
	# a new shot went up
	if game.last_shot != before_shot and not game.last_shot.is_empty() and game.last_shot.get("type", "") != "FREE THROW":
		var ls: Dictionary = game.last_shot
		var sh = ls["shooter"]
		var d: float = sh.hoop_dist()
		var z := _zone(d, ls["points"] == 3)
		_shots.append([z, ls["contest"], ls.get("made", false), ls.get("cas", false)])
		_shot_in_air = true
		_shot_team = ls["team"]
	# rebounds: first grab after a shot that missed
	if _shot_in_air and game.ball.holder != null and game.ball.holder != holder_before:
		if game.ball.holder.team == _shot_team:
			if game.last_shot.get("made", true) == false:
				_orb += 1
		else:
			if game.last_shot.get("made", true) == false:
				_drb += 1
		_shot_in_air = false
	if game.phase == "dead":
		_shot_in_air = false
	if game.offense != _last_offense:
		_last_offense = game.offense
		_poss += 1
	var h = game.ball.holder
	var bucket := "dead"
	if game.phase_is_live():
		if game.inbounder != null:
			bucket = "inbound"
		elif h == null:
			bucket = "shot" if game.ball.in_shot else ("pass" if game.ball.is_pass else "loose")
		else:
			var dh: float = h.hoop_dist()
			bucket = "back" if dh > 14.0 else ("far" if dh > 9.5 else "half")
	_tf[bucket] = _tf.get(bucket, 0) + 1
	if bucket in ["back", "far", "half", "inbound"]:
		_last_bucket = bucket
		if h != null and OS.get_environment("TO_DEBUG") != "":
			var m: Dictionary = game.ai.memory(h)
			_snap = "%s t%d d=%.1f def=%.2f still=%s held=%.1f v=%.1f drive=%s tgt=%s pos=%s" % [h.role, h.team, h.hoop_dist(), game.nearest_opponent_dist(h), h.ball_still, h.held_t, Vector2(h.vel.x, h.vel.z).length(), m["drive"], str(m["target"]), str(h.pos)]
	if game.phase_is_live() and h != null and game.inbounder == null and h.state == 0:
		_hold_frames += 1
		if game.nearest_opponent_dist(h) < 0.7:
			_crowd_frames += 1
	if game.banner_t > 0.0 and game.banner != _last_banner:
		for k in ["OFF THE LEG!", "OFF THE FOOT!", "INTERCEPTED", "OUT OF BOUNDS", "LOST THE HANDLE", "BACKCOURT VIOLATION", "STRIPPED!", "POKED LOOSE!", "SHOT CLOCK VIOLATION", "8 SECOND VIOLATION", "5 SECOND VIOLATION", "3 SECONDS"]:
			if game.banner.begins_with(k):
				_turnovers[k] = _turnovers.get(k, 0) + 1
				_to_where[_last_bucket] = _to_where.get(_last_bucket, 0) + 1
				if OS.get_environment("TO_DEBUG") != "":
					print("   TO %s in %s: %s" % [k, _last_bucket, _snap])
	_last_banner = game.banner if game.banner_t > 0.0 else ""
	if game.phase_is_live():
		for p in game.players:
			var v := Vector2(p.vel.x, p.vel.z).length()
			if v > 0.5:
				_move_frames += 1
				if v > 5.0:
					_sprint_frames += 1
			if "energy" in p:
				_energy_min = minf(_energy_min, p.energy)
				_energy_sum += p.energy
				_energy_n += 1
	return false


func _report() -> void:
	var secs := _f / 60.0
	print("== %.1f min of match, score %s, possessions %d (%.1f per 12 min)" % [secs / 60.0, str(game.score), _poss, _poss / (secs / 720.0)])
	var zones := {"rim": [0, 0, 0.0], "short2": [0, 0, 0.0], "long2": [0, 0, 0.0], "three": [0, 0, 0.0]}
	var cas := 0
	for s in _shots:
		zones[s[0]][0] += 1
		if s[2]:
			zones[s[0]][1] += 1
		zones[s[0]][2] += s[1]
		if s[3]:
			cas += 1
	var n := maxi(_shots.size(), 1)
	for z in ["rim", "short2", "long2", "three"]:
		var a: Array = zones[z]
		print("  %-7s FGA %3d (%4.1f%%)  FG %4.1f%%  avg contest %.2f" % [z, a[0], 100.0 * a[0] / n, 100.0 * a[1] / maxi(a[0], 1), a[2] / maxi(a[0], 1)])
	print("  shots %d, catch-and-shoot %d, ORB %d DRB %d (OREB%% %.0f)" % [_shots.size(), cas, _orb, _drb, 100.0 * _orb / maxi(_orb + _drb, 1)])
	print("  steals/loose %d, blocks %d, fouls %s" % [game.stats.get("steals", 0), game.stats.get("blocks", 0), str(game.team_fouls)])
	print("  sprinting %.0f%% of moving time" % [100.0 * _sprint_frames / maxi(_move_frames, 1)])
	var tf := ""
	for k in _tf:
		tf += "%s %.0f%%  " % [k, 100.0 * _tf[k] / maxi(_f, 1)]
	print("  time: " + tf)
	print("  passes %d caught %d" % [game.stats.get("passes", 0), game.stats.get("passes_caught", 0)])
	print("  handler crowded (defender < 0.7 m) %.1f%% of dribbling time" % [100.0 * _crowd_frames / maxi(_hold_frames, 1)])
	var tot := 0
	for k in _turnovers:
		tot += _turnovers[k]
	print("  turnovers %d: %s" % [tot, str(_turnovers)])
	print("  turnovers by where the ball last was held: %s" % str(_to_where))
	print("  RESULT shots=%d to=%d crowd=%.1f threes=%d long2=%d rim=%d pts=%d" % [_shots.size(), tot, 100.0 * _crowd_frames / maxi(_hold_frames, 1), zones["three"][0], zones["long2"][0], zones["rim"][0], game.score[0] + game.score[1]])
	if _energy_n > 0:
		print("  energy avg %.2f min %.2f" % [_energy_sum / _energy_n, _energy_min])
