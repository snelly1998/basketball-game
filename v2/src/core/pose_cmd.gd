class_name PoseCmd
## What the player's action asks of the body this tick. The body solver turns
## it into joints. Everything here is a target; the solver eases toward it.

enum Hand { SWING, LOCAL, WORLD, BALL }

var crouch := 0.0             # 0 standing .. 1 deep
var lean := 0.0               # extra forward pitch, radians
var roll := 0.0               # extra sideways lean, radians (+ = to the right)
var twist := 0.0              # upper body yaw relative to the hips, radians
var stance_w := 0.0           # extra half width of the stance, metres
var stagger := 0.0            # left foot forward (+) or right foot forward (-), metres
var pelvis_off := Vector3.ZERO  # local (forward, up, right) shift of the hips

var hand_mode: Array[int] = [Hand.SWING, Hand.SWING]
var hand_pos: Array[Vector3] = [Vector3.ZERO, Vector3.ZERO]   # LOCAL: (fwd, up, right) from the chest. WORLD: world point
var hand_hl: Array[float] = [0.06, 0.06]
var hand_normal: Array[Vector3] = [Vector3.UP, Vector3.UP]    # BALL: unit vector ball centre -> palm
var hand_pole: Array[Vector3] = [Vector3.ZERO, Vector3.ZERO]  # optional elbow direction (local)

var ball_held := false        # the body carries the ball: it sits at ball_local
var ball_local := Vector3.ZERO  # (fwd, up, right) from the hips
var ball_hl := 0.05
var ball_world_w := 0.0       # blend toward ball_world (dunks, hand-offs)
var ball_world := Vector3.ZERO

var tuck := 0.0               # airborne: knees up
var knee_drive := 0           # airborne: -1 left knee up, +1 right knee up
var split := 0.0              # airborne: legs apart front/back
var arm_swing := 1.0          # scale of the natural arm swing
var bend_to_reach := false    # crouch and lean so a WORLD hand target near the floor can be reached
# dribbling on the move: lock the steps to the bounce rhythm
var gait_lock_hz := 0.0       # dribble cycles per second (0 = no lock)
var gait_lock_u := 0.0        # where in the dribble cycle we are, 0 = the push
var gait_lock_phase := 0.0    # gait phase wanted at the push (the opposite foot lands)
var ball_side := 0            # -1 left / +1 right hand dribbling, 0 none


func reset() -> void:
	crouch = 0.0
	lean = 0.0
	roll = 0.0
	twist = 0.0
	stance_w = 0.0
	stagger = 0.0
	pelvis_off = Vector3.ZERO
	for i in 2:
		hand_mode[i] = Hand.SWING
		hand_hl[i] = 0.06
		hand_pole[i] = Vector3.ZERO
		hand_normal[i] = Vector3.UP
	ball_held = false
	ball_hl = 0.05
	ball_world_w = 0.0
	tuck = 0.0
	knee_drive = 0
	split = 0.0
	arm_swing = 1.0
	bend_to_reach = false
	gait_lock_hz = 0.0
	gait_lock_u = 0.0
	gait_lock_phase = 0.0
	ball_side = 0
