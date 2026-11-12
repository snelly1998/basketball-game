extends Node3D
## The match: the state of the game (score, clocks, possession, phase) and the
## order things happen in each tick. What happens is in the components under
## scripts/match/, each working on this node's state:
##
##   bodies       players never overlapping, bumps between opponents
##   fouls        shooting fouls, charges, free throws
##   possession   catches, rebounds, dead balls, throw-ins
##   court_rules  out of bounds, 8 seconds, over-and-back, shot clock, quarters
##   scoring      baskets and goaltending
##   shot_model   the meter, the contest and the make chance
##   passing      passes, alley-oops and calling for a screen
##   defense      swipes, legs and blocks touching the ball, defenders fooled
##   coach        on-the-fly coaching from the D-pad
##   scenarios    set plays for testing and recording (--scenario=NAME)
##
## All state lives here, not in the components, so one place holds the whole
## match (for a host to send to its peers).
##
## Every player is driven by a PlayerInput each tick, whether it came from the
## keyboard (HumanInput) or the CPU (AIBrain). That keeps the simulation ready to
## run host-authoritative for online play: remote peers would send inputs, the
## host runs tick() and broadcasts state. See docs/NETWORKING.md.

const Court = preload("res://scripts/court.gd")
const Sfx = preload("res://scripts/sfx.gd")
const Player = preload("res://scripts/player.gd")
const Ball = preload("res://scripts/ball.gd")
const AIBrain = preload("res://scripts/ai.gd")
const HumanInput = preload("res://scripts/human_input.gd")
const Bodies = preload("res://scripts/match/bodies.gd")
const Fouls = preload("res://scripts/match/fouls.gd")
const Possession = preload("res://scripts/match/possession.gd")
const CourtRules = preload("res://scripts/match/court_rules.gd")
const Scoring = preload("res://scripts/match/scoring.gd")
const ShotModel = preload("res://scripts/match/shot_model.gd")
const Passing = preload("res://scripts/match/passing.gd")
const Defense = preload("res://scripts/match/defense.gd")
const Coaching = preload("res://scripts/match/coaching.gd")
const Scenarios = preload("res://scripts/match/scenarios.gd")
const Geom = preload("res://scripts/util/geom.gd")
const AnimStore = preload("res://scripts/creator/anim_store.gd")
const PhysWorld = preload("res://scripts/physics/phys_world.gd")
const Ragdolls = preload("res://scripts/physics/ragdolls.gd")
const BodyColliders = preload("res://scripts/physics/body_colliders.gd")

const QUARTER_LEN := 180.0
const SHOT_CLOCK := 24.0
const GREEN_CENTER := 0.72         # meter fill at the ideal release
const TEAM_NAMES := ["HOME", "CPU"]
const TEAM_COLORS := [Color(0.25, 0.55, 1.0), Color(0.95, 0.28, 0.25)]
const ROLES := ["PG", "SG", "SF", "PF", "C"]
const NUMBERS := [[3, 11, 23, 4, 34], [1, 7, 30, 15, 21]]
const SIGMA := [0.06, 0.055, 0.07, 0.09, 0.1]     # CPU release spread by role
const SHOOTERS := [true, true, true, false, false]

var court
var sfx
var ball
var ai
var human
var camera: Camera3D
var players: Array = []
var teams: Array = [[], []]
var user_player = null
var human_team := 0
var autoplay := false              # CPU also drives the user's player (demo / soak test)

var offense := 0
var score := [0, 0]
var quarter := 1
var game_clock := QUARTER_LEN
var shot_clock := SHOT_CLOCK
var phase := "live"                # live, dead, buzzer, break, final
var phase_t := 0.0
var next_inbound := {}
var sim_time := 0.0                # seconds of match simulated (for finding moments to record)
var scenario := ""                 # a set play for testing and recording (--scenario=NAME)
var _sc := {}
var grace := 0.0                   # seconds after an inbound with no steal attempts
var inbounder = null               # player passing the ball in from out of bounds
var inbound_spot := Vector3.ZERO
var inbound_t := 0.0
var inbound_pass := false          # the throw-in is in the air
var frontcourt := false            # the offence has brought the ball over half court
var count8_on := true              # the 8-second count runs (new possession in the backcourt)
var count_8 := 0.0

var personal_fouls := {}           # personal fouls by player
var team_fouls := [0, 0]
var foul_shot := {}                # a shooting foul waiting on the shot: {"shooter", "by", "t"}
var ft := {}                       # free throws: {"shooter", "left", "total", "t", "released"}
var last_shot := {}                # feedback for the HUD
var last_passer = null             # who threw the last pass (the CPU won't swing it straight back)
var banner := ""
var banner_t := 0.0
var live_contest := 0.0            # contest on the user's shot while the meter runs
var stats := {"fga": [0, 0], "fgm": [0, 0], "greens": 0}

## On-the-fly coaching (D-pad), one set per team.
var coaching := [
	{"focus": 0, "pressure": 0, "crash": false, "help": true},
	{"focus": 0, "pressure": 0, "crash": false, "help": true},
]

# the components (scripts/match/)
var bodies: Bodies
var fouls: Fouls
var possession: Possession
var court_rules: CourtRules
var scoring: Scoring
var shot_model: ShotModel
var passing: Passing
var defense: Defense
var coach: Coaching
var scenarios: Scenarios
var ragdolls: Ragdolls
var phys_world: PhysWorld            # the solid court for the physics engine
var body_colliders: BodyColliders    # the players' bodies, solid to a loose ball


func _init() -> void:
	bodies = Bodies.new(self)
	fouls = Fouls.new(self)
	possession = Possession.new(self)
	court_rules = CourtRules.new(self)
	scoring = Scoring.new(self)
	shot_model = ShotModel.new(self)
	passing = Passing.new(self)
	defense = Defense.new(self)
	coach = Coaching.new(self)
	scenarios = Scenarios.new(self)
	ragdolls = Ragdolls.new(self)


## body_types: [home, away], each five body type names (empty = all Malcolms).
func setup(cam: Camera3D, p_autoplay := false, body_types := [[], []]) -> void:
	camera = cam
	autoplay = p_autoplay
	court = Court.new()
	add_child(court)
	phys_world = PhysWorld.new()
	add_child(phys_world)
	ball = Ball.new()
	ball.world = phys_world
	body_colliders = BodyColliders.new()
	add_child(body_colliders)
	add_child(ball)
	court.ball = ball
	sfx = Sfx.new()
	add_child(sfx)
	ball.through_hoop.connect(scoring.on_through_hoop)
	ball.hit_floor.connect(scoring.on_ball_floor)
	ball.hit_rim.connect(func(_s): sfx.rim(ball.last_impact / 5.0))
	ball.hit_board.connect(func(sp): sfx.board(sp / 6.0))
	ai = AIBrain.new()
	add_child(ai)
	human = HumanInput.new()
	for t in 2:
		for i in 5:
			var p = Player.new()
			add_child(p)
			p.setup(t, i, self, TEAM_COLORS[t])
			p.role = ROLES[i]
			p.number = NUMBERS[t][i]
			p.skill_sigma = SIGMA[i]
			p.is_shooter = SHOOTERS[i]
			if body_types[t].size() == 5:
				p.set_body(body_types[t][i])
			players.append(p)
			body_colliders.add_player(p, phys_world)
			teams[t].append(p)
	user_player = teams[human_team][0]
	if not autoplay:
		# the moves and jumpshot made in the creator, for the user's team
		apply_custom(human_team, AnimStore.equipped(AnimStore.load_all()))
	possession.reset_positions(0)
	possession.inbound(0, Vector3(-1.0, 0.0, 0.0))
	show_banner("TIP-OFF  ·  HOME BALL", 2.0)


## Created dribble moves and a jumpshot (AnimStore.equipped) for a team.
func apply_custom(team: int, eq: Dictionary) -> void:
	for p in teams[team]:
		p.set_custom(eq)


# ---------------------------------------------------------------- helpers

func attack_side(team: int) -> int:
	return 1 if team == 0 else -1


func hoop_of(team: int) -> Vector3:
	return Court.hoop_pos(attack_side(team))


func phase_is_live() -> bool:
	return phase == "live" or phase == "buzzer"


func is_three_point(p_pos: Vector3, side: int) -> bool:
	if absf(p_pos.z) >= Court.THREE_CORNER_Z:
		return true
	return Vector2(p_pos.x - Court.RIM_X * side, p_pos.z).length() >= Court.THREE_R


func show_banner(text: String, t: float) -> void:
	if autoplay:
		print("@%.2f %s" % [sim_time, text])
	banner = text
	banner_t = t
	if autoplay:
		print("[%s %.0f] %s   %d-%d" % [court_rules.period_name(), game_clock, text, score[0], score[1]])


# ---------------------------------------------------------------- main tick

func tick(dt: float) -> void:
	if phase == "final":
		return
	sim_time += dt
	ball.pull(dt)             # where the physics engine's last step left the ball
	banner_t = maxf(0.0, banner_t - dt)
	grace = maxf(0.0, grace - dt)
	if not last_shot.is_empty():
		last_shot["t"] = last_shot.get("t", 0.0) + dt

	var inputs := {}
	for p in players:
		if p == user_player and phase != "break" and not autoplay:
			inputs[p] = human.read(p, self, camera)
		else:
			inputs[p] = ai.think(p, self, dt)
	if user_player != null and human.switch_pressed and not autoplay:
		_switch_user()
	if scenario != "":
		scenarios.scenario_inputs(inputs, dt)

	possession.inbound_inputs(inputs, dt)
	fouls.ft_inputs(inputs)
	court_rules.cpu_line_sense(inputs)
	for p in players:
		if p == ball.holder and inputs[p].screen:
			passing.call_screen(p)
		if inputs[p].coach >= 0:
			coach.press(p.team, inputs[p].coach)
	for p in players:
		p.sim(dt, inputs[p])
	if inbounder != null:
		# the inbounder stays put out of bounds until the ball is in
		inbounder.pos = inbound_spot
		inbounder.vel = Vector3.ZERO
		inbounder.sync_transform()
	bodies.separate()

	if ball.holder != null:
		if not ball.dribble_free:
			var was: Vector3 = ball.position
			ball.position = ball.holder.held_ball_world()
			ball.vel = (ball.position - was) / dt if (ball.position - was).length() < 0.5 else ball.holder.vel
		if phase_is_live():
			defense.hand_contacts()
	else:
		# free, the ball flies in the physics engine between ticks (ball.pull / push)
		if phase_is_live() and ball.in_shot and not ball.rim_touched:
			defense.block_contacts()
		if phase_is_live():
			possession.check_catches()
			if phase_is_live():
				court_rules.check_out_of_bounds()

	if phase_is_live() and ft.is_empty():
		court_rules.check_court_rules(dt)
	fouls.update_foul_shot(dt)
	fouls.update_ft(dt)
	court_rules.update_clocks(dt)
	court_rules.update_phase(dt)

	# the user always controls whoever has the ball on their team
	if user_player != null and ball.holder != null and ball.holder.team == human_team:
		user_player = ball.holder
	if user_player != null and user_player.state == Player.State.SHOOTING and not user_player.shot_released and ball.holder == user_player:
		live_contest = shot_model.contest_at(user_player, user_player.held_ball_world())[0]
	ragdolls.step(dt)
	body_colliders.step()
	ball.push(dt)             # what the match did to the ball, for the engine's next step


# ---------------------------------------------------------------- queries

func nearest_opponent_dist(p) -> float:
	var best := 999.0
	for d in teams[1 - p.team]:
		best = minf(best, Geom.flat_dist(d.pos, p.pos))
	return best


## Which side (+1 right / -1 left, facing the rim) the closest defender is on.
func defender_side(p) -> float:
	var dirh: Vector3 = p.hoop_dir()
	var side := Vector3(-dirh.z, 0.0, dirh.x)
	var best = null
	var best_d := 999.0
	for d in teams[1 - p.team]:
		var dd := Geom.flat_dist(d.pos, p.pos)
		if dd < best_d:
			best_d = dd
			best = d
	if best == null:
		return 1.0
	var s: float = (best.pos - p.pos).dot(side)
	return 1.0 if s >= 0.0 else -1.0


func _switch_user() -> void:
	var best = null
	var best_d := 999.0
	for p in teams[human_team]:
		if p == user_player:
			continue
		var d := Geom.flat_dist(p.pos, ball.position)
		if d < best_d:
			best_d = d
			best = p
	if best != null and ball.holder != user_player:
		user_player = best


func closest_to_ball(team: int):
	var best = null
	var best_d := 999.0
	for p in teams[team]:
		var d := Geom.flat_dist(p.pos, ball.position)
		if d < best_d:
			best_d = d
			best = p
	return best


# ---------------------------------------------------------------- forwarded to the components
# (the calls players, the CPU, the HUD and main.gd make into the match)

func period_name() -> String:
	return court_rules.period_name()


func ft_shooter():
	return fouls.ft_shooter()


func on_shot_start(p) -> void:
	shot_model.on_shot_start(p)


static func contest_label(c: float) -> String:
	return ShotModel.contest_label(c)


func green_half_width(p, contest: float) -> float:
	return shot_model.green_half_width(p, contest)


func release_shot(p, fill: float) -> void:
	shot_model.release_shot(p, fill)


func do_pass(p, target_idx: int, dir: Vector3, kind := "chest") -> bool:
	return passing.do_pass(p, target_idx, dir, kind)


func alley_receiver(p):
	return passing.alley_receiver(p)


func screener_for(team: int):
	return passing.screener_for(team)


func on_pump_fake(p) -> void:
	defense.on_pump_fake(p)


func on_dribble_move(p, kind: String, ankles: float) -> void:
	defense.on_dribble_move(p, kind, ankles)


func coaching_text(team: int) -> String:
	return coach.coaching_text(team)


func start_scenario(name: String) -> void:
	scenarios.start_scenario(name)
