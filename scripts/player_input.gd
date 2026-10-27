extends RefCounted
## One tick of intent for one player.
## Humans, the CPU and (later) remote peers all produce this same struct, so the
## match simulation never needs to know who is driving a player.

var move := Vector2.ZERO        # left stick, world XZ direction, length 0..1
var sprint := false             # RT / R2
var shoot := false              # X / Square, held: press to start, release to let go
var shot_stick := Vector2.ZERO  # right stick held (shot stick), world XZ; zero when released
var stick_flick := Vector2.ZERO # right stick tapped (dribble move / post move), world XZ
var stick_spin := false         # right stick rotated in a circle (post spin)
var pass_pressed := false       # A / Cross
var pass_kind := "chest"        # chest, bounce, lob, alley, flashy
var pass_target := -1           # teammate index, or -1 to pick by direction
var lt := false                 # LT / L2 held: post up, protect ball, intense D
var steal_pressed := false      # X / Square on defence
var jump_pressed := false       # Y / Triangle on defence: block, contest, rebound
var hands_up := false           # right stick held down on defence
var cross_pressed := false      # keyboard-only quick crossover
var screen := false             # LB / L1 held: call the pick and roll
var coach := -1                 # D-pad press this tick: 0 up, 1 down, 2 left, 3 right


func to_dict() -> Dictionary:
	return {
		"m": [move.x, move.y], "sp": sprint, "sh": shoot, "ss": [shot_stick.x, shot_stick.y],
		"fl": [stick_flick.x, stick_flick.y], "spn": stick_spin, "pa": pass_pressed,
		"pk": pass_kind, "pt": pass_target, "lt": lt, "st": steal_pressed, "j": jump_pressed,
		"hu": hands_up, "x": cross_pressed, "sc": screen, "co": coach,
	}


static func from_dict(d: Dictionary):
	var inp = load("res://scripts/player_input.gd").new()
	var m: Array = d.get("m", [0.0, 0.0])
	var ss: Array = d.get("ss", [0.0, 0.0])
	var fl: Array = d.get("fl", [0.0, 0.0])
	inp.move = Vector2(m[0], m[1])
	inp.sprint = d.get("sp", false)
	inp.shoot = d.get("sh", false)
	inp.shot_stick = Vector2(ss[0], ss[1])
	inp.stick_flick = Vector2(fl[0], fl[1])
	inp.stick_spin = d.get("spn", false)
	inp.pass_pressed = d.get("pa", false)
	inp.pass_kind = d.get("pk", "chest")
	inp.pass_target = d.get("pt", -1)
	inp.lt = d.get("lt", false)
	inp.steal_pressed = d.get("st", false)
	inp.jump_pressed = d.get("j", false)
	inp.hands_up = d.get("hu", false)
	inp.cross_pressed = d.get("x", false)
	inp.screen = d.get("sc", false)
	inp.coach = d.get("co", -1)
	return inp
