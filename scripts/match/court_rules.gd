extends RefCounted
## Lines and clocks: out of bounds, the 8-second count, over-and-back, three
## seconds in the lane, the shot clock, quarters and overtime.

const Game = preload("res://scripts/game.gd")
const Ball = preload("res://scripts/ball.gd")
const Court = preload("res://scripts/court.gd")
const Player = preload("res://scripts/player.gd")
const Formations = preload("res://scripts/ai/formations.gd")

const OT_LEN := 60.0

var g: Game


func _init(owner_node: Game) -> void:
	g = owner_node


func check_out_of_bounds() -> void:
	var bp: Vector3 = g.ball.position
	if bp.y > Ball.R + 0.03:
		return      # out of bounds is the ball touching the floor out there
	if absf(bp.x) > Court.HALF_L + 0.1 or absf(bp.z) > Court.HALF_W + 0.1:
		var lt: int = g.ball.last_touch_team
		var team := 1 - (lt if lt >= 0 else g.offense)
		var spot := Vector3(clampf(bp.x, -Court.HALF_L + 0.5, Court.HALF_L - 0.5), 0.0, clampf(bp.z, -Court.HALF_W + 0.5, Court.HALF_W - 0.5))
		if g.autoplay:
			print("  ball out at %.1f,%.1f vel %s pass %s inbound %s off rim %s last t%d" % [bp.x, bp.z, g.ball.vel, g.ball.is_pass, g.inbound_pass, g.ball.rim_touched, g.ball.last_touch_team])
		g.possession.dead_ball(team, spot, 1.0, "OUT OF BOUNDS")


## The CPU ball handler knows the lines: it never dribbles out of bounds or
## back over half court once the ball is in the frontcourt.
func cpu_line_sense(inputs: Dictionary) -> void:
	var h = g.ball.holder
	if h == null or h == g.inbounder or (h == g.user_player and not g.autoplay):
		return
	var inp = inputs[h]
	var m := Vector2(inp.move.x, inp.move.y)
	var lim_x := Court.HALF_L - 0.9
	var lim_z := Court.HALF_W - 0.9
	# where his momentum is taking him, not just where he is
	var ahead: Vector3 = h.pos + Vector3(h.vel.x, 0.0, h.vel.z) * 0.3
	if absf(ahead.x) > lim_x and m.x * signf(ahead.x) >= 0.0:
		m.x = -signf(ahead.x) * 0.5
	if absf(ahead.z) > lim_z and m.y * signf(ahead.z) >= 0.0:
		m.y = -signf(ahead.z) * 0.5
	var side := float(g.attack_side(h.team))
	if g.frontcourt and h.team == g.offense and h.pos.x * side < 1.2 and m.x * side < 0.0:
		m.x = side * 0.3
	inp.move = m


## Stepping out with the ball, the 8-second count and over-and-back.
func check_court_rules(dt: float) -> void:
	var h = g.ball.holder
	if h != null and h != g.inbounder and h.jump_y < 0.02:
		if absf(h.pos.x) > Court.HALF_L - 0.05 or absf(h.pos.z) > Court.HALF_W - 0.05:
			if g.autoplay:
				print("  stepped out t%d %s at %.2f,%.2f state %s move %s held %.2f still %s vel %s tgt %s" % [h.team, h.role, h.pos.x, h.pos.z, h.state, h.move_kind, h.held_t, h.ball_still, str(h.vel), str(g.ai.memory(h)["target"])])
			g.possession.dead_ball(1 - h.team, h.pos, 1.0, "OUT OF BOUNDS")
			return
	if g.inbounder != null:
		return
	var side := float(g.attack_side(g.offense))
	if h == null and g.ball.last_touch_team != g.offense:
		# the defence got a hand on it: no backcourt rules until it's settled
		g.frontcourt = false
		g.count8_on = false
	if h != null and h.team == g.offense:
		var x: float = h.pos.x * side
		if not g.frontcourt and x > 0.15 and g.ball.position.x * side > 0.0:
			g.frontcourt = true
			g.count8_on = false
		elif g.frontcourt and x < -0.1:
			if g.autoplay:
				print("  backcourt t%d %s at %.2f,%.2f vel %s state %s" % [h.team, h.role, h.pos.x, h.pos.z, h.vel, h.state])
			g.possession.dead_ball(1 - g.offense, Vector3(h.pos.x, 0.0, h.pos.z), 1.0, "BACKCOURT VIOLATION")
			return
	if g.count8_on and not g.frontcourt and not g.ball.in_shot:
		g.count_8 += dt
		if g.count_8 > 8.0:
			g.count8_on = false
			g.possession.dead_ball(1 - g.offense, Vector3(-side * 2.0, 0.0, Court.HALF_W), 1.0, "8 SECOND VIOLATION")
			return
	check_three_seconds(dt)


## Three seconds: an attacker can't stay in the lane for more than three
## seconds while his team has the ball in the frontcourt. A shot going up
## clears the count, it waits while a pass is in the air, and a player is let
## off while he's shooting. Set plays (scenarios) other than 1-on-1 skip it.
func check_three_seconds(dt: float) -> void:
	if g.scenario != "" and g.scenario != "one_on_one":
		return
	var side := float(g.attack_side(g.offense))
	for p in g.players:
		if p.team != g.offense or not g.frontcourt or g.ball.in_shot or not Formations.in_lane(p.pos, side):
			p.lane_t = 0.0
			continue
		if g.ball.holder == null or p.state == Player.State.SHOOTING:
			continue
		p.lane_t += dt
		if p.lane_t > 3.0:
			if g.autoplay:
				print("  three seconds t%d %s at %.2f,%.2f" % [p.team, p.role, p.pos.x, p.pos.z])
			for q in g.players:
				q.lane_t = 0.0
			g.possession.dead_ball(1 - g.offense, Vector3(side * (Court.HALF_L - Court.LANE_LEN), 0.0, Court.HALF_W), 1.0, "3 SECONDS")
			return


func update_clocks(dt: float) -> void:
	if g.phase != "live" or not g.ft.is_empty():
		return
	if g.inbounder != null and g.ball.holder == g.inbounder:
		return      # the clock starts when the ball is touched in bounds
	g.game_clock -= dt
	if not g.ball.in_shot and not g.ball.rim_touched:
		g.shot_clock -= dt
	if g.game_clock <= 0.0:
		g.game_clock = 0.0
		if g.ball.in_shot:
			g.phase = "buzzer"
		else:
			end_quarter()
		return
	if g.shot_clock <= 0.0:
		g.shot_clock = 0.0
		var team := 1 - g.offense
		g.possession.dead_ball(team, Vector3(-g.attack_side(team) * (Court.HALF_L - 0.5), 0.0, 1.5), 1.2, "SHOT CLOCK VIOLATION")


func update_phase(dt: float) -> void:
	match g.phase:
		"dead":
			g.phase_t -= dt
			if g.phase_t <= 0.0:
				g.possession.inbound(g.next_inbound["team"], g.next_inbound["spot"], true)
		"buzzer":
			if not g.ball.in_shot:
				end_quarter()
		"ft_setup":
			g.phase_t -= dt
			if g.phase_t <= 0.0:
				g.fouls.ft_line_up()
		"break":
			g.phase_t -= dt
			if g.phase_t <= 0.0:
				g.game_clock = Game.QUARTER_LEN if g.quarter <= 4 else OT_LEN
				var team := (g.quarter - 1) % 2
				g.possession.reset_positions(team)
				g.possession.inbound(team, Vector3(-g.attack_side(team) * 1.0, 0.0, 0.0))
				g.show_banner("%s  ·  %s BALL" % [period_name(), Game.TEAM_NAMES[team]], 1.6)


func period_name() -> String:
	return "Q%d" % g.quarter if g.quarter <= 4 else "OT%d" % (g.quarter - 4)


func end_quarter() -> void:
	if g.ball.holder != null:
		g.ball.holder = null
		g.ball.vel = Vector3(0.0, 1.0, 0.0)
	g.ball.in_shot = false
	if g.quarter >= 4 and g.score[0] != g.score[1]:
		g.phase = "final"
		var winner: String = Game.TEAM_NAMES[0] if g.score[0] > g.score[1] else Game.TEAM_NAMES[1]
		g.show_banner("FINAL  ·  %s WINS" % winner, 9999.0)
		if g.autoplay:
			print("  bodies: closest %.2f m, ticks with an overlap under 0.5 m: %d" % [g.stats.get("closest", 9.0), g.stats.get("overlaps", 0)])
		return
	g.show_banner("END OF %s" % period_name(), 2.5)
	if g.autoplay:
		print("  bodies: closest %.2f m, ticks with an overlap under 0.5 m: %d" % [g.stats.get("closest", 9.0), g.stats.get("overlaps", 0)])
		print("  passes: %d thrown, %d caught" % [g.stats.get("passes", 0), g.stats.get("passes_caught", 0)])
	g.quarter += 1
	g.phase = "break"
	g.phase_t = 2.5
