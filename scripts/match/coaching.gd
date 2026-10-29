extends RefCounted
## On-the-fly coaching from the D-pad: offensive focus, defensive pressure,
## crashing the boards and help defence.

const Game = preload("res://scripts/game.gd")

const FOCUS_NAMES := ["BALANCED", "ATTACK THE RIM", "SPREAD THE FLOOR"]
const PRESSURE_NAMES := ["NORMAL D", "TIGHT D", "SAG OFF"]

var g: Game


func _init(owner_node: Game) -> void:
	g = owner_node


func press(team: int, button: int) -> void:
	var c: Dictionary = g.coaching[team]
	var text := ""
	match button:
		0:
			c["focus"] = (int(c["focus"]) + 1) % FOCUS_NAMES.size()
			text = "OFFENCE: " + FOCUS_NAMES[c["focus"]]
		1:
			c["pressure"] = (int(c["pressure"]) + 1) % PRESSURE_NAMES.size()
			text = "DEFENCE: " + PRESSURE_NAMES[c["pressure"]]
		2:
			c["crash"] = not c["crash"]
			text = "CRASH THE BOARDS" if c["crash"] else "GET BACK ON D"
		3:
			c["help"] = not c["help"]
			text = "HELP DEFENCE ON" if c["help"] else "STAY HOME ON SHOOTERS"
	if team == g.human_team or g.autoplay:
		g.show_banner(text, 1.2)


func coaching_text(team: int) -> String:
	var c: Dictionary = g.coaching[team]
	return "%s  ·  %s  ·  %s  ·  %s" % [FOCUS_NAMES[c["focus"]], PRESSURE_NAMES[c["pressure"]],
		"CRASH" if c["crash"] else "GET BACK", "HELP" if c["help"] else "NO HELP"]
