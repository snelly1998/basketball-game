extends RefCounted
## One tick of intent for one player.
## Humans, the CPU and (later) remote peers all produce this same struct, so the
## match simulation never needs to know who is driving a player.

var move := Vector2.ZERO      # world XZ direction, length 0..1
var sprint := false
var shoot := false            # held: press to start the shot, release to let it go
var pass_pressed := false
var pass_target := -1         # teammate index, or -1 to pick by direction
var steal_pressed := false
var jump_pressed := false     # contest / rebound jump when not holding the ball
var cross_pressed := false    # crossover to the other hand
var stick_flick := Vector2.ZERO  # right-stick flick, world XZ direction (dribble moves)
var screen := false           # held: call for a screen


func to_dict() -> Dictionary:
	return {
		"m": [move.x, move.y], "sp": sprint, "sh": shoot, "pa": pass_pressed,
		"pt": pass_target, "st": steal_pressed, "j": jump_pressed, "x": cross_pressed,
		"fl": [stick_flick.x, stick_flick.y], "sc": screen,
	}


static func from_dict(d: Dictionary):
	var inp = load("res://scripts/player_input.gd").new()
	var m: Array = d.get("m", [0.0, 0.0])
	inp.move = Vector2(m[0], m[1])
	inp.sprint = d.get("sp", false)
	inp.shoot = d.get("sh", false)
	inp.pass_pressed = d.get("pa", false)
	inp.pass_target = d.get("pt", -1)
	inp.steal_pressed = d.get("st", false)
	inp.jump_pressed = d.get("j", false)
	inp.cross_pressed = d.get("x", false)
	var fl: Array = d.get("fl", [0.0, 0.0])
	inp.stick_flick = Vector2(fl[0], fl[1])
	inp.screen = d.get("sc", false)
	return inp
