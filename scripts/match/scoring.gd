extends RefCounted
## Points: a ball through the hoop, goaltending, and the ball hitting the floor.

const Game = preload("res://scripts/game.gd")
const Court = preload("res://scripts/court.gd")

var g: Game


func _init(owner_node: Game) -> void:
	g = owner_node


func on_through_hoop(side: int) -> void:
	if not g.phase_is_live():
		return
	var team := 0 if side == g.attack_side(0) else 1
	if not g.ft.is_empty() and g.ball.shot.get("type", "") == "FREE THROW":
		g.fouls.ft_made(team, side)
		return
	var pts := 2
	var how := ""
	if g.ball.shot.get("team", -1) == team:
		pts = g.ball.shot.get("points", 2)
		g.stats["fgm"][team] += 1
		var kind: String = g.ball.shot.get("type", "")
		if kind == "DUNK" or kind == "POST DUNK":
			how = "  ·  SLAM!"
		elif kind == "ALLEY-OOP":
			how = "  ·  ALLEY-OOP!"
		elif kind != "JUMPER" and kind != "LAYUP":
			how = "  ·  " + kind
		if g.ball.shot.get("bumped", false):
			how += "  ·  THROUGH CONTACT"
	var clean: bool = not g.ball.rim_touched
	if clean and how == "":
		how = "  ·  SWISH"
	g.score[team] += pts
	g.court.swish(side)
	g.sfx.swish(clean)
	g.ball.vel = Vector3(g.ball.vel.x * 0.2, g.ball.vel.y * 0.4, g.ball.vel.z * 0.2)
	g.ball.in_shot = false
	g.ball.shot = {}
	g.show_banner("+%d  %s%s" % [pts, Game.TEAM_NAMES[team], how], 1.6)
	if not g.foul_shot.is_empty() and g.foul_shot["shooter"].team == team:
		# counts, and he goes to the line for one more
		g.show_banner("AND ONE!  ·  +%d  %s%s" % [pts, Game.TEAM_NAMES[team], how], 1.8)
		g.fouls.start_free_throws(g.foul_shot["shooter"], 1, 1.6)
		return
	if g.phase == "buzzer":
		g.court_rules.end_quarter()
		return
	var other := 1 - team
	g.possession.dead_ball(other, Vector3(side * (Court.HALF_L - 0.6), 0.0, 1.2), 1.5, "")


## Goaltending: the basket counts and the other team takes it out.
func goaltend(team: int, by) -> void:
	var pts: int = g.ball.shot.get("points", 2)
	g.score[team] += pts
	g.stats["fgm"][team] += 1
	g.last_shot["grade"] = "GOALTENDING"
	g.last_shot["made"] = true
	g.ball.shot = {}
	g.show_banner("GOALTENDING  ·  +%d  %s" % [pts, Game.TEAM_NAMES[team]], 1.6)
	if g.autoplay:
		print("  goaltending by t%d %s" % [by.team, by.role])
	var side := g.attack_side(team)
	g.possession.dead_ball(1 - team, Vector3(side * (Court.HALF_L - 0.6), 0.0, 1.2), 1.5, "")


func on_ball_floor() -> void:
	g.ball.in_shot = false
	g.sfx.bounce(g.ball.vel.y / 5.0)
