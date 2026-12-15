class_name InputFrame
## One tick of intent for one player. People, the CPU and (later) remote
## players all drive the simulation through this and nothing else.

var move := Vector3.ZERO      # world direction on the floor, length 0..1
var sprint := false
var stick := Vector3.ZERO     # right stick, world direction, length 0..1
var shoot := false            # held
var pass_btn := false         # held
var steal := false
var jump := false
var stance := false
var screen := false           # call for a screen
var switch_btn := false
var pass_to := -1             # explicit pass target (CPU, icon pass)
var cam_toggle := false
var celebrate := 0            # 1..10: a celebration after a green (0 none)
var rel_st := -1.0            # online: shot time the remote person saw on release (-1: use the host's)
var lag := 0.0                # online: how far behind the host that person sees the game, seconds


func clear() -> void:
	move = Vector3.ZERO
	sprint = false
	stick = Vector3.ZERO
	shoot = false
	pass_btn = false
	steal = false
	jump = false
	stance = false
	screen = false
	switch_btn = false
	pass_to = -1
	cam_toggle = false
	celebrate = 0
	rel_st = -1.0
	lag = 0.0


func copy_from(o: InputFrame) -> void:
	move = o.move
	sprint = o.sprint
	stick = o.stick
	shoot = o.shoot
	pass_btn = o.pass_btn
	steal = o.steal
	jump = o.jump
	stance = o.stance
	screen = o.screen
	switch_btn = o.switch_btn
	pass_to = o.pass_to
	cam_toggle = o.cam_toggle
	celebrate = o.celebrate
	rel_st = o.rel_st
	lag = o.lag
