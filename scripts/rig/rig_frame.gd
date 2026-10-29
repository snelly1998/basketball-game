extends RefCounted
## One frame of the rig's pose, handed from stage to stage of
## StickFigure.update_pose: what the player is doing this frame, then the
## skeleton built up from it. Points are in the rig's local space (the
## standard-size body; the node is scaled to the player's size), left then right.

# ---- what the player is doing
var inv: Basis                   # world to rig rotation
var v_local: Vector3             # velocity in the rig's frame
var speed := 0.0
var air := false
var with_ball := false
var st := 0                      # Player.State
var holder                       # who has the ball
var defending := false
var one_hand := false            # a one-handed finish
var knee_drive := false          # a layup or dunk drives the off knee up
var shot_hand := 1.0

# ---- the clips under the built body
var mo := {}                     # this frame's clip pose (empty: none)
var mw := 0.0                    # how much of the body comes from it
var js := {}                     # the jump shot or video move pose

# ---- transforms
var inv0: Transform3D            # world to rig, for the body gap and the reach lean
var xf: Transform3D              # rig to world
var to_local: Transform3D        # world to rig

# ---- the skeleton
var pelvis: Vector3
var chest: Vector3
var neck: Vector3
var head: Vector3
var sh: Array[Vector3] = []      # shoulders
var hips: Array[Vector3] = []
var knees: Array[Vector3] = []
var ankles: Array[Vector3] = []
var elbows: Array[Vector3] = []
var hands: Array[Vector3] = []
