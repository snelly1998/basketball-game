extends RefCounted
## The body a created move or jumpshot would put the player in, frame by
## frame, and the checks that keep it to what a real player can do: joint
## limits, balance over the feet, how fast a body part can move, and the
## basketball itself (the ball has to fit through the legs, a jumper is
## released on the way up with the elbow extending).
##
## The editor's preview draws these same poses, so what it shows is what the
## checks judged. Poses are in the rig's local space for the standard body
## (+Z forward, +X the player's right), the move started from the right hand
## and the jumper shot right-handed.

const THIGH := 0.47
const SHIN := 0.47
const UPPER_ARM := 0.31
const FOREARM := 0.30
const ANKLE_Y := 0.07
const BALL_R := 0.12
const G := 9.8

## The dribble stance a move starts from: hips back, knees bent, the ball low.
const STANCE_PELVIS := Vector3(0.0, 0.86, -0.05)
const STANCE_LEAN := 0.17           # radians forward, from the crouch
const FOOT_HOME := 0.17             # feet this far either side of the middle
const HIP_W := 0.11

## Moves: limits on the keyed offsets, from video of real handles.
const MAX_SHIFT := 0.14             # hips across, m
const MAX_SINK := 0.18              # deeper than this and the knees pass 120 degrees
const MAX_RISE := 0.05              # the legs are nearly straight already
const MAX_FWD := 0.12
const MAX_LEAN_F := 0.45            # rad, on top of the stance's lean
const MAX_LEAN_B := -0.15
const MAX_TILT := 0.22
const MAX_HIP_SPEED := 2.2          # m/s the hips can be thrown across
const MAX_LEAN_RATE := 6.0          # rad/s
const MAX_FOOT_SPEED := 5.5         # m/s for a quick step
const MIN_SWING := 0.08             # s a foot needs to come up and down
const MAX_KNEE := 120.0             # degrees of bend in a move
const MAX_HIP_ABD := 45.0
const BALANCE_MARGIN := 0.06        # m past the feet the hips can lean (moving)
const OFF_BALANCE_T := 0.2          # s on one foot with the weight outside it before he falls

## Rough time a hand switch takes at a standing dribble (the bounce is faster
## through the move; behind the back slower), used to check the speeds.
const SWITCH_TIME := {"CROSSOVER": 0.25, "BETWEEN THE LEGS": 0.25, "BEHIND THE BACK": 0.33}


# ---------------------------------------------------------------- moves

static func _key_at(keys: Array, u: float, field: String) -> float:
	if keys.is_empty():
		return 0.0
	if u <= float(keys[0]["u"]):
		return float(keys[0][field])
	for i in range(keys.size() - 1):
		var a: Dictionary = keys[i]
		var b: Dictionary = keys[i + 1]
		if u <= float(b["u"]):
			var t := (u - float(a["u"])) / maxf(float(b["u"]) - float(a["u"]), 0.001)
			t = t * t * (3.0 - 2.0 * t)
			return lerpf(float(a[field]), float(b[field]), t)
	return float(keys[-1][field])


## The keyed layer at u: pelvis offset (m) and lean / tilt (rad).
static func move_layer(mv: Dictionary, u: float) -> Dictionary:
	var k: Array = mv["keys"]
	return {"pelvis": Vector3(_key_at(k, u, "shift"), -_key_at(k, u, "sink"), _key_at(k, u, "fwd")),
		"pitch": deg_to_rad(_key_at(k, u, "lean")), "roll": deg_to_rad(_key_at(k, u, "tilt"))}


## How long the move takes, s.
static func move_time(mv: Dictionary) -> float:
	if mv["base"] == "HESITATION":
		return float(mv["duration"])
	return SWITCH_TIME.get(mv["base"], 0.25)


## Where each foot is at u, and whether it's on the floor. The step is taken
## by the foot on the side the ball is going to (the left, started right).
static func move_feet(mv: Dictionary, u: float) -> Array:
	var home := [Vector3(-FOOT_HOME, ANKLE_Y, 0.02), Vector3(FOOT_HOME, ANKLE_Y, 0.02)]
	var down := [true, true]
	var st: Dictionary = mv.get("step", {})
	if st.get("on", false):
		var to := Vector3(float(st["side"]), ANKLE_Y, float(st["fwd"]))
		var u0 := float(st["u0"])
		var u1 := float(st["u1"])
		if u >= u1:
			home[0] = to
		elif u > u0:
			var k := (u - u0) / maxf(u1 - u0, 0.001)
			var e := k * k * (3.0 - 2.0 * k)
			var w: Vector3 = home[0].lerp(to, e)
			w.y = ANKLE_Y + sin(k * PI) * 0.09
			home[0] = w
			down[0] = false
	return [home, down]


## The whole body at u through a move, with the ball.
static func move_pose(mv: Dictionary, u: float) -> Dictionary:
	var lay := move_layer(mv, u)
	var pelvis: Vector3 = STANCE_PELVIS + lay["pelvis"]
	var rot := Basis(Vector3.RIGHT, STANCE_LEAN + lay["pitch"]) * Basis(Vector3.FORWARD, lay["roll"])
	var chest := pelvis + rot * Vector3(0.0, 0.52, 0.0)
	var neck := pelvis + rot * Vector3(0.0, 0.60, 0.015)
	var head := pelvis + rot * Vector3(0.0, 0.745, 0.025)
	var sh := [pelvis + rot * Vector3(-0.19, 0.49, -0.05), pelvis + rot * Vector3(0.19, 0.49, -0.05)]
	var hips := [pelvis + Vector3(-HIP_W, 0.0, 0.0), pelvis + Vector3(HIP_W, 0.0, 0.0)]
	var fd := move_feet(mv, u)
	var ankles: Array = fd[0]
	var knees := []
	var reach := []
	for i in 2:
		var leg := _ik(hips[i], ankles[i], THIGH, SHIN, Vector3(0.0, 0.0, 1.0))
		knees.append(leg[0])
		reach.append(hips[i].distance_to(ankles[i]))
		ankles[i] = leg[1]
	var ball := _move_ball(mv["base"], u, ankles)
	# the dribbling hand rides the top of the ball, the other guards it
	var hand_side := 1.0 if _ball_hand(mv["base"], u) > 0.0 else 0.0
	var hands := [Vector3.ZERO, Vector3.ZERO]
	var elbows := [Vector3.ZERO, Vector3.ZERO]
	for i in 2:
		var s := -1.0 if i == 0 else 1.0
		var tgt: Vector3 = sh[i] + Vector3(s * 0.16, -0.3, 0.3)
		if (i == 1) == (hand_side > 0.5) and ball.y > 0.45:
			tgt = ball + Vector3(0.0, BALL_R + 0.01, 0.0)
		var arm := _ik(sh[i], tgt, UPPER_ARM, FOREARM, Vector3(s * 0.7, -0.5, -0.5))
		elbows[i] = arm[0]
		hands[i] = arm[1]
	return {"pelvis": pelvis, "chest": chest, "neck": neck, "head": head, "sh": sh, "hips": hips,
		"knees": knees, "ankles": ankles, "elbows": elbows, "hands": hands, "ball": ball,
		"down": fd[1], "reach": reach}


## +1 while the ball is in the right hand, -1 after the switch.
static func _ball_hand(base: String, u: float) -> float:
	if base == "HESITATION":
		return 1.0
	return 1.0 if u < 0.45 else -1.0


## A sketch of the ball's path for the preview: two quick bounces, across in
## front, through the legs or round the back at the switch.
static func _move_ball(base: String, u: float, ankles: Array) -> Vector3:
	var y := BALL_R + absf(cos(u * PI * 2.0)) * 0.62
	if base == "HESITATION":
		return Vector3(0.32, y, 0.28 + 0.06 * sin(u * PI))
	var k := smoothstep(0.25, 0.65, u)
	var x := lerpf(0.32, -0.32, k)
	var z := 0.3
	match base:
		"BETWEEN THE LEGS":
			# through the gap between the feet
			var mid: Vector3 = (ankles[0] + ankles[1]) * 0.5
			z = lerpf(0.3, mid.z, sin(k * PI))
			x = lerpf(0.32, -0.32, k)
			x = lerpf(x, mid.x, sin(k * PI) * 0.8)
		"BEHIND THE BACK":
			z = lerpf(0.3, -0.32, sin(k * PI))
	return Vector3(x, y, z)


## Centre of mass, roughly: hips, trunk and head.
static func com(pose: Dictionary) -> Vector3:
	return pose["pelvis"] * 0.55 + pose["chest"] * 0.37 + pose["head"] * 0.08


## The floor under the planted feet, heel to toe, as points on (x, z).
static func support(pose: Dictionary) -> PackedVector2Array:
	var pts := PackedVector2Array()
	for i in 2:
		if not pose["down"][i]:
			continue
		var a: Vector3 = pose["ankles"][i]
		for c in [Vector2(-0.05, -0.06), Vector2(0.05, -0.06), Vector2(-0.05, 0.18), Vector2(0.05, 0.18)]:
			pts.append(Vector2(a.x, a.z) + c)
	return Geometry2D.convex_hull(pts)


## How far the centre of mass is outside the support (0 when inside).
static func outside_support(pose: Dictionary) -> float:
	var hull := support(pose)
	var c3 := com(pose)
	var c := Vector2(c3.x, c3.z)
	if hull.size() < 3:
		return 9.0
	if Geometry2D.is_point_in_polygon(c, hull):
		return 0.0
	var best := INF
	for i in hull.size():
		var q := Geometry2D.get_closest_point_to_segment(c, hull[i], hull[(i + 1) % hull.size()])
		best = minf(best, q.distance_to(c))
	return best


## Problems with a created dribble move. Empty: it's realistic.
static func check_move(mv: Dictionary) -> Array:
	var out := []
	var keys: Array = mv["keys"]
	if keys.size() < 2:
		return ["A move needs at least two keyframes."]
	for i in keys.size():
		var k: Dictionary = keys[i]
		var tag := "Keyframe %d" % (i + 1)
		if i > 0 and float(k["u"]) <= float(keys[i - 1]["u"]) + 0.04:
			out.append("%s comes too soon after the one before it (keyframes need room between them)." % tag)
		if absf(k["shift"]) > MAX_SHIFT:
			out.append("%s: hips shifted %.0f cm across, more than %d cm takes the weight off the feet." % [tag, absf(k["shift"]) * 100.0, int(MAX_SHIFT * 100.0)])
		if k["sink"] > MAX_SINK:
			out.append("%s: sinking %.0f cm bends the knees past %d degrees, too deep to dribble out of." % [tag, k["sink"] * 100.0, int(MAX_KNEE)])
		if k["sink"] < -MAX_RISE:
			out.append("%s: the hips can't rise %.0f cm, the legs would be past straight." % [tag, -k["sink"] * 100.0])
		if absf(k["fwd"]) > MAX_FWD:
			out.append("%s: the hips can't move %.0f cm %s of the feet without stepping." % [tag, absf(k["fwd"]) * 100.0, "ahead" if k["fwd"] > 0.0 else "behind"])
		var lean := deg_to_rad(float(k["lean"]))
		if lean > MAX_LEAN_F:
			out.append("%s: leaning %d degrees forward on top of the stance folds the back over." % [tag, int(k["lean"])])
		if lean < MAX_LEAN_B:
			out.append("%s: leaning back %d degrees while dribbling puts him on his heels." % [tag, int(-k["lean"])])
		if absf(deg_to_rad(float(k["tilt"]))) > MAX_TILT:
			out.append("%s: a %d degree side lean bends the spine further than it goes." % [tag, int(absf(k["tilt"]))])
	if absf(float(keys[0]["u"])) > 0.001:
		out.append("The first keyframe has to be at the start of the move.")
	if absf(float(keys[-1]["u"]) - 1.0) > 0.001:
		out.append("The last keyframe has to be at the end of the move.")
	var last: Dictionary = keys[-1]
	if absf(last["shift"]) > 0.11 or last["sink"] > 0.12 or absf(deg_to_rad(float(last["lean"]))) > 0.3:
		out.append("The move has to end in a stance he can keep dribbling from (ease the last keyframe back).")
	if mv["base"] == "HESITATION":
		var d := float(mv["duration"])
		if d < 0.45 or d > 1.4:
			out.append("A hesitation takes between 0.45 and 1.4 seconds (this one is %.2f)." % d)
	var st: Dictionary = mv.get("step", {})
	if st.get("on", false):
		var u0 := float(st["u0"])
		var u1 := float(st["u1"])
		var swing := (u1 - u0) * move_time(mv)
		if u1 <= u0:
			out.append("The step has to land after it starts.")
		elif swing < MIN_SWING:
			out.append("The step is %.2f s in the air; a foot needs at least %.2f s to come up and down." % [swing, MIN_SWING])
		var to := Vector3(float(st["side"]), ANKLE_Y, float(st["fwd"]))
		var dist := Vector2(to.x + FOOT_HOME, to.z - 0.02).length()
		if swing > 0.0 and dist / swing > MAX_FOOT_SPEED:
			out.append("The step covers %.0f cm in %.2f s, faster than a foot can move (%.1f m/s)." % [dist * 100.0, swing, MAX_FOOT_SPEED])
		if to.x > -0.04:
			out.append("The stepping foot crosses over the other one: the legs would scissor.")
		if Vector2(to.x - FOOT_HOME, to.z - 0.02).length() < 0.2:
			out.append("The step lands on top of the other foot.")
		if dist > 0.7:
			out.append("A %.0f cm step from a dribble stance is a lunge further than the legs reach." % (dist * 100.0))
	elif mv["base"] == "BETWEEN THE LEGS":
		out.append("Between the legs needs a step to split the legs, or the ball goes through the knees.")
	out.append_array(_sample_move(mv))
	return _dedupe(out)


## Steps through the move checking the legs, the speeds and the balance.
static func _sample_move(mv: Dictionary) -> Array:
	var out := []
	var T := move_time(mv)
	var n := 50
	var du := 1.0 / n
	var prev := {}
	var off_t := 0.0
	for j in n + 1:
		var u := j * du
		var pose := move_pose(mv, u)
		var lay := move_layer(mv, u)
		var pct := "%d%% through" % int(u * 100.0)
		for i in 2:
			if float(pose["reach"][i]) > THIGH + SHIN - 0.004:
				out.append("%s the %s leg is stretched past its length: the hips are too far from that foot." % [pct, "left" if i == 0 else "right"])
				break
			var kn := _angle_at(pose["hips"][i], pose["knees"][i], pose["ankles"][i])
			if 180.0 - kn > MAX_KNEE:
				out.append("%s the knees bend %d degrees, deeper than a player can stay quick in." % [pct, int(180.0 - kn)])
				break
			var thigh: Vector3 = pose["knees"][i] - pose["hips"][i]
			var abd := rad_to_deg(atan2(absf(thigh.x), -thigh.y))
			if abd > MAX_HIP_ABD and signf(thigh.x) == (-1.0 if i == 0 else 1.0):
				out.append("%s the legs are spread wider than the hips open (%d degrees)." % [pct, int(abd)])
				break
		# the ankles mustn't hit each other
		var a0: Vector3 = pose["ankles"][0]
		var a1: Vector3 = pose["ankles"][1]
		if Vector2(a0.x - a1.x, a0.z - a1.z).length() < 0.14:
			out.append("%s the feet run into each other." % pct)
		if a0.x > a1.x - 0.03 and absf(a0.z - a1.z) < 0.3:
			out.append("%s the legs cross over (scissor)." % pct)
		if mv["base"] == "BETWEEN THE LEGS" and u >= 0.4 and u <= 0.55:
			var gap := absf(a0.z - a1.z)
			if gap < 0.28:
				out.append("Between the legs: at the hand switch the feet are only %.0f cm apart front to back; the ball needs about 28 cm to go through." % (gap * 100.0))
		# balance: on two feet the weight is over them; on one foot it can be
		# outside only for a moment, as he falls into the step
		var off := outside_support(pose)
		var both: bool = pose["down"][0] and pose["down"][1]
		if both and off > BALANCE_MARGIN:
			out.append("%s he's off balance: the weight is %.0f cm outside the feet." % [pct, off * 100.0])
		if not both:
			off_t = off_t + du * T if off > BALANCE_MARGIN else 0.0
			if off_t > OFF_BALANCE_T:
				out.append("%s he's on one foot with the weight outside it for too long and would fall." % pct)
				off_t = -INF
		if not prev.is_empty():
			var v: float = (lay["pelvis"] - prev["pelvis"]).length() / (du * T)
			if v > MAX_HIP_SPEED:
				out.append("%s the hips are thrown across at %.1f m/s, faster than a body moves (%.1f)." % [pct, v, MAX_HIP_SPEED])
			var w := maxf(absf(lay["pitch"] - prev["pitch"]), absf(lay["roll"] - prev["roll"])) / (du * T)
			if w > MAX_LEAN_RATE:
				out.append("%s the upper body snaps over at %d degrees a second." % [pct, int(rad_to_deg(w))])
		prev = lay
	return out


# ---------------------------------------------------------------- jumpshots

const SHOT_FRAMES := ["dip", "set", "release", "follow"]


## Shooting-arm forward kinematics. elev: the upper arm raised forward from
## hanging (0) through level (90) to straight up (180); flare: the elbow out
## from in front of the shoulder; elbow: bend (0 straight).
static func arm_fk(shoulder: Vector3, elev: float, flare: float, elbow: float) -> Array:
	var yaw := Basis(Vector3.UP, deg_to_rad(flare))       # out to the right
	var up_dir := yaw * (Basis(Vector3.RIGHT, deg_to_rad(-elev)) * Vector3.DOWN)
	var fore := yaw * (Basis(Vector3.RIGHT, deg_to_rad(-(elev + elbow))) * Vector3.DOWN)
	var e := shoulder + up_dir * UPPER_ARM
	var h := e + fore * FOREARM
	return [e, h]


## The ball on the shooting hand: on the palm, the wrist cocked back (the
## same hold the game's arms use, scripts/rig/arms.gd).
static func ball_on_hand(hand: Vector3) -> Vector3:
	return hand + Vector3(-0.02, 0.11, 0.07)


## The jumper's timeline, s from the start of the shot.
static func shot_times(js: Dictionary) -> Dictionary:
	var gth := float(js["gather"])
	var vy := float(js["jump"])
	var rel := gth + vy / G * float(js["release_at"])
	return {"dip": gth * 0.6, "takeoff": gth, "set": gth + 0.06, "release": rel,
		"follow": rel + 0.15, "land": gth + 2.0 * vy / G, "end": gth + 2.0 * vy / G + 0.3}


static func _knee_at(js: Dictionary, t: float, tm: Dictionary) -> float:
	var stance := 30.0
	var deep := float(js["knee_dip"])
	if t < tm["dip"]:
		return lerpf(stance, deep, smoothstep(0.0, tm["dip"], t))
	if t < tm["takeoff"]:
		return lerpf(deep, 8.0, smoothstep(tm["dip"], tm["takeoff"], t))
	if t < tm["land"]:
		return 8.0
	return lerpf(8.0, 40.0, sin(clampf((t - tm["land"]) / 0.3, 0.0, 1.0) * PI))


static func _arm_at(js: Dictionary, t: float, tm: Dictionary) -> Dictionary:
	var fr: Dictionary = js["frames"]
	var seq := [[0.0, {"elev": 25.0, "flare": 10.0, "elbow": 80.0}], [tm["dip"], fr["dip"]], [tm["set"], fr["set"]],
		[tm["release"], fr["release"]], [tm["follow"], fr["follow"]]]
	if t >= tm["follow"]:
		return fr["follow"]
	for i in range(seq.size() - 1):
		if t <= seq[i + 1][0]:
			var k := (t - float(seq[i][0])) / maxf(float(seq[i + 1][0]) - float(seq[i][0]), 0.001)
			k = k * k * (3.0 - 2.0 * k)
			var a: Dictionary = seq[i][1]
			var b: Dictionary = seq[i + 1][1]
			return {"elev": lerpf(a["elev"], b["elev"], k), "flare": lerpf(a["flare"], b["flare"], k),
				"elbow": lerpf(a["elbow"], b["elbow"], k)}
	return fr["follow"]


static func pelvis_height(knee_deg: float) -> float:
	return ANKLE_Y + (THIGH + SHIN) * cos(deg_to_rad(knee_deg) * 0.5)


## The whole body t seconds into the jumper (feet on the floor at y 0 under
## the jump; jump is the height the body is lifted).
static func shot_pose(js: Dictionary, t: float) -> Dictionary:
	var tm := shot_times(js)
	var knee := _knee_at(js, t, tm)
	var jump := 0.0
	if t > tm["takeoff"] and t < tm["land"]:
		var a := t - float(tm["takeoff"])
		jump = float(js["jump"]) * a - 0.5 * G * a * a
	var air := clampf(jump / 0.1, 0.0, 1.0)
	var pelvis := Vector3(0.0, pelvis_height(knee) + jump, -0.04 * (knee - 8.0) / 40.0)
	var lean := deg_to_rad(knee * 0.25)
	var rot := Basis(Vector3.RIGHT, lean)
	var chest := pelvis + rot * Vector3(0.0, 0.52, 0.0)
	var neck := pelvis + rot * Vector3(0.0, 0.60, 0.015)
	var head := pelvis + rot * Vector3(0.0, 0.745, 0.03)
	var sh := [pelvis + rot * Vector3(-0.19, 0.49, -0.02), pelvis + rot * Vector3(0.19, 0.49, -0.02)]
	var hips := [pelvis + Vector3(-HIP_W, 0.0, 0.0), pelvis + Vector3(HIP_W, 0.0, 0.0)]
	var half := float(js["base_width"]) * 0.5
	var ankles := [Vector3(-half, ANKLE_Y + jump * 0.92, 0.04), Vector3(half, ANKLE_Y + jump * 0.92, 0.0)]
	# the off leg kicks forward in the air
	var kick := deg_to_rad(float(js["kick"])) * air
	if kick > 0.0:
		var hp: Vector3 = hips[0]
		var down := Vector3(0.0, -(hp.y - ankles[0].y), ankles[0].z - hp.z)
		ankles[0] = hp + Basis(Vector3.RIGHT, -kick) * down
	var knees := []
	for i in 2:
		var leg := _ik(hips[i], ankles[i], THIGH, SHIN, Vector3(0.0, 0.0, 1.0))
		knees.append(leg[0])
		ankles[i] = leg[1]
	var arm := _arm_at(js, t, tm)
	var a_r := arm_fk(sh[1], arm["elev"], arm["flare"], arm["elbow"])
	var ball := ball_on_hand(a_r[1])
	var released: bool = t >= float(tm["release"])
	if released:
		var dt := t - float(tm["release"])
		ball = ball_on_hand_at(js, "release", tm) + Vector3(0.0, 5.0 * dt - 0.5 * G * dt * dt, 6.0 * dt)
	# the guide hand sits on the side of the ball until the release, then comes off
	var guide := ball + Vector3(-BALL_R - 0.02, -0.02, -0.01)
	if released:
		guide = sh[0] + Vector3(-0.08, 0.32, 0.22)
	var a_l := _ik(sh[0], guide, UPPER_ARM, FOREARM, Vector3(-0.6, -0.4, -0.3))
	return {"pelvis": pelvis, "chest": chest, "neck": neck, "head": head, "sh": sh, "hips": hips,
		"knees": knees, "ankles": ankles, "elbows": [a_l[0], a_r[0]], "hands": [a_l[1], a_r[1]],
		"ball": ball, "jump": jump, "knee": knee, "arm": arm, "released": released,
		"down": [jump < 0.005, jump < 0.005]}


static func ball_on_hand_at(js: Dictionary, frame: String, tm: Dictionary) -> Vector3:
	return shot_pose_arm_only(js, float(tm[frame]) - 0.0001)


static func shot_pose_arm_only(js: Dictionary, t: float) -> Vector3:
	var tm := shot_times(js)
	var knee := _knee_at(js, t, tm)
	var jump := 0.0
	if t > tm["takeoff"] and t < tm["land"]:
		var a := t - float(tm["takeoff"])
		jump = float(js["jump"]) * a - 0.5 * G * a * a
	var pelvis := Vector3(0.0, pelvis_height(knee) + jump, -0.04 * (knee - 8.0) / 40.0)
	var rot := Basis(Vector3.RIGHT, deg_to_rad(knee * 0.25))
	var sh: Vector3 = pelvis + rot * Vector3(0.19, 0.49, -0.02)
	var arm := _arm_at(js, t, tm)
	var a_r := arm_fk(sh, arm["elev"], arm["flare"], arm["elbow"])
	return ball_on_hand(a_r[1])


## Problems with a created jumpshot. Empty: it's realistic.
static func check_shot(js: Dictionary) -> Array:
	var out := []
	var fr: Dictionary = js["frames"]
	var names := {"dip": "Dip", "set": "Set point", "release": "Release", "follow": "Follow-through"}
	for f in SHOT_FRAMES:
		var a: Dictionary = fr[f]
		if a["elev"] < 0.0 or a["elev"] > 175.0:
			out.append("%s: the shoulder raises the arm from 0 to 175 degrees (this is %d)." % [names[f], int(a["elev"])])
		if a["elbow"] < 0.0:
			out.append("%s: the elbow is bent backwards (hyperextended)." % names[f])
		if a["elbow"] > 150.0:
			out.append("%s: the elbow only bends to about 150 degrees." % names[f])
		if a["flare"] < -10.0:
			out.append("%s: the elbow is pulled in across the face." % names[f])
		if a["flare"] > 45.0:
			out.append("%s: a %d degree elbow flare points the ball sideways off the target." % [names[f], int(a["flare"])])
	var gth := float(js["gather"])
	if gth < 0.16 or gth > 0.5:
		out.append("The gather takes 0.16 to 0.5 s from the catch to the jump (this is %.2f)." % gth)
	var vy := float(js["jump"])
	if vy < 2.2 or vy > 3.6:
		out.append("A jumper lifts the body %d to %d cm; %d cm is %s." % [int(2.2 * 2.2 / (2.0 * G) * 100.0), int(3.6 * 3.6 / (2.0 * G) * 100.0),
			int(vy * vy / (2.0 * G) * 100.0), "a set shot, not a jump" if vy < 2.2 else "a dunk jump, not a shot"])
	var k := float(js["release_at"])
	if k < 0.6:
		out.append("Released at %d%% of the way up the legs are still pushing: that throws the ball, not shoots it." % int(k * 100.0))
	if k > 1.35:
		out.append("Released that late he's already falling; the release has to come by just after the top of the jump.")
	var knee := float(js["knee_dip"])
	if knee < 20.0 or knee > 80.0:
		out.append("The dip bends the knees 20 to 80 degrees (this is %d)." % int(knee))
	var bw := float(js["base_width"])
	if bw < 0.2:
		out.append("Feet %.0f cm apart is too narrow a base to go straight up." % (bw * 100.0))
	if bw > 0.6:
		out.append("Feet %.0f cm apart is wider than the legs can jump from." % (bw * 100.0))
	if float(js["kick"]) < 0.0 or float(js["kick"]) > 35.0:
		out.append("The leg kick goes from 0 to 35 degrees.")
	var tm := shot_times(js)
	# the frames against each other and the body
	var p_dip := shot_pose(js, tm["dip"])
	var p_set := shot_pose(js, tm["set"])
	var p_rel := shot_pose(js, tm["release"] - 0.0001)
	var p_fol := shot_pose(js, tm["follow"])
	var sh_set: Vector3 = p_set["sh"][1]
	var b_set: Vector3 = p_set["ball"]
	if b_set.y - p_dip["ball"].y < 0.25:
		out.append("The ball has to come up from the dip to the set point (only %.0f cm here)." % ((b_set.y - p_dip["ball"].y) * 100.0))
	if b_set.y < sh_set.y + 0.15:
		out.append("The set point is %.0f cm over the shoulder; a jumper is set at least 15 cm above it." % ((b_set.y - sh_set.y) * 100.0))
	var head: Vector3 = p_set["head"]
	if b_set.z < head.z - 0.1:
		out.append("The set point is behind the head: he'd be shooting it backwards.")
	if b_set.distance_to(head) < BALL_R + 0.125 + 0.01:
		out.append("At the set point the ball is inside the head.")
	if p_dip["ball"].z < p_dip["pelvis"].z - 0.05:
		out.append("At the dip the ball is behind the body.")
	if p_dip["ball"].y < BALL_R + 0.3:
		out.append("At the dip the ball is down by the ankles.")
	var r: Dictionary = fr["release"]
	var s: Dictionary = fr["set"]
	if r["elbow"] > s["elbow"] - 25.0:
		out.append("The release has to extend the elbow (at least 25 degrees straighter than the set point).")
	if r["elev"] < s["elev"] - 5.0:
		out.append("The arm drops from the set point to the release; it has to keep going up.")
	if absf(r["flare"] - s["flare"]) > 25.0:
		out.append("The elbow swings %d degrees sideways through the release." % int(absf(r["flare"] - s["flare"])))
	if p_rel["ball"].y < b_set.y - 0.02:
		out.append("The ball goes down from the set point to the release.")
	var f: Dictionary = fr["follow"]
	if f["elbow"] > 35.0:
		out.append("The follow-through finishes with the arm extended (elbow under 35 degrees).")
	if f["elev"] < 95.0:
		out.append("The follow-through finishes with the arm up toward the rim, not down.")
	# speeds between the frames
	var segs := [["dip", "set"], ["set", "release"], ["release", "follow"]]
	for sg in segs:
		var t0 := float(tm[sg[0]])
		var t1 := float(tm[sg[1]])
		var dtt := maxf(t1 - t0, 0.001)
		var h0: Vector3 = shot_pose(js, t0)["hands"][1]
		var h1: Vector3 = shot_pose(js, t1 - 0.0001)["hands"][1]
		var hv := h0.distance_to(h1) / dtt
		if hv > 9.0:
			out.append("From the %s to the %s the hand moves at %.1f m/s, faster than a shooting arm (9)." % [names[sg[0]].to_lower(), names[sg[1]].to_lower(), hv])
		var ew := absf(float(fr[sg[1]]["elbow"]) - float(fr[sg[0]]["elbow"])) / dtt
		if ew > 1400.0:
			out.append("From the %s to the %s the elbow snaps at %d degrees a second." % [names[sg[0]].to_lower(), names[sg[1]].to_lower(), int(ew)])
	var kd := (knee - 30.0) / maxf(tm["dip"], 0.001)
	var ku := (knee - 8.0) / maxf(tm["takeoff"] - tm["dip"], 0.001)
	if maxf(kd, ku) > 900.0:
		out.append("A %d degree dip in a %.2f s gather bends and straightens the knees faster than legs can." % [int(knee), gth])
	return _dedupe(out)


## What a jumpshot changes in the game, with the trade-off: a higher release
## is harder to contest, a quicker one has a smaller green window.
static func shot_effects(js: Dictionary) -> Dictionary:
	var tm := shot_times(js)
	var rel := shot_pose(js, tm["release"] - 0.0001)
	var ref_h := 2.57       # the template jumper's ball at release, jump included
	var h: float = rel["ball"].y
	var contest_k := clampf(1.0 - (h - ref_h) * 0.6, 0.85, 1.15)
	var ref_t := 0.26 + 3.0 / G * 1.15
	var hw_k := clampf(1.0 + (float(tm["release"]) - ref_t) * 0.6, 0.88, 1.12)
	return {"contest_k": contest_k, "hw_k": hw_k, "release_h": h, "release_t": float(tm["release"])}


# ---------------------------------------------------------------- helpers

static func _ik(a: Vector3, t: Vector3, l1: float, l2: float, pole: Vector3) -> Array:
	var to := t - a
	var d := to.length()
	if d < 0.001:
		return [a + pole.normalized() * l1, t]
	var dir := to / d
	var dc := clampf(d, absf(l1 - l2) + 0.01, l1 + l2 - 0.002)
	var end := a + dir * dc
	var cos_a := clampf((l1 * l1 + dc * dc - l2 * l2) / (2.0 * l1 * dc), -1.0, 1.0)
	var perp := pole.normalized() - dir * pole.normalized().dot(dir)
	if perp.length() < 0.001:
		perp = dir.cross(Vector3.RIGHT)
	perp = perp.normalized()
	return [a + dir * (l1 * cos_a) + perp * (l1 * sqrt(1.0 - cos_a * cos_a)), end]


## The angle at b between a and c, degrees (180 = straight).
static func _angle_at(a: Vector3, b: Vector3, c: Vector3) -> float:
	return rad_to_deg((a - b).angle_to(c - b))


static func _dedupe(a: Array) -> Array:
	# one line per kind of problem: the first place it happens in the move
	var digits := RegEx.create_from_string("[0-9.]+")
	var seen := {}
	var out := []
	for s in a:
		var key: String = s
		if key.contains("% through "):
			key = key.substr(key.find("% through ") + 10)
		key = digits.sub(key, "#", true)
		if not seen.has(key):
			seen[key] = true
			out.append(s)
	return out
