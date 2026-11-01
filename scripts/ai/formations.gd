extends RefCounted
## Where the CPU stands: a 1-3-1 set on offence (point, two wings, a baseline
## runner on the ball side, high post) and a 2-3 zone on defence that shades
## toward the ball. All static: Formations.spot_for(team, i, g).

const Court = preload("res://scripts/court.gd")
const Geom = preload("res://scripts/util/geom.gd")

# Offence: a 1-3-1 set. Spots are (distance out from the rim along the
# court, sideline offset), by position: the point guard up top, the two wings
# and the centre across the free-throw line extended (the centre at the high
# post), and the power forward running the baseline to the ball's side.
# The point and the wings stand a step outside the arc (7.24 m), where a
# catch is a three, not a long two.
const SPOTS := [Vector2(8.0, 0.0), Vector2(5.4, 5.4), Vector2(5.4, -5.4), Vector2(0.7, 3.6), Vector2(4.2, 0.0)]
const BASELINE_RUNNER := 3
# Defence: a 2-3 zone, the same way round: two guards up at the elbows
# extended, the forwards on the blocks out toward the short corners, and
# the centre in front of the rim.
const ZONE := [Vector2(5.6, 2.0), Vector2(5.6, -2.0), Vector2(1.9, 3.7), Vector2(1.9, -3.7), Vector2(1.1, 0.0)]


## Under or behind the backboard, where a shot would go up into the glass.
static func behind_board(pos: Vector3, side: float) -> bool:
	return pos.x * side > Court.BOARD_X - 0.25 and absf(pos.z) < Court.BOARD_HALF_W + 0.25


static func spot_for(team: int, i: int, g) -> Vector3:
	var s: float = g.attack_side(team)
	var sp: Vector2 = SPOTS[i]
	var z := sp.y * s
	if i == BASELINE_RUNNER and g.ball.holder != null:
		# the baseline man runs under the rim to whichever side the ball is on
		var bz: float = g.ball.position.z
		z = 3.6 * (1.0 if bz >= 0.0 else -1.0) if absf(bz) > 1.0 else z
	return Vector3((Court.RIM_X - sp.x) * s, 0.0, z)


## A defender's spot in the 2-3 zone against the team attacking `att`. The
## whole zone shades toward the ball and sinks as it gets nearer the rim.
static func zone_spot(att: int, i: int, g) -> Vector3:
	var s: float = g.attack_side(att)
	var sp: Vector2 = ZONE[i]
	var bp: Vector3 = g.ball.position
	var shade := clampf(bp.z * 0.3, -1.4, 1.4)
	var out := sp.x
	var ball_out := absf(Court.RIM_X * s - bp.x)
	if i < 2:
		out = clampf(lerpf(sp.x, ball_out - 1.2, 0.4), 3.8, 7.2)   # the top two step up toward the ball
	return Vector3((Court.RIM_X - out) * s, 0.0, sp.y + shade)


## Which zone spot is the ball in: that defender steps out to guard it.
static func zone_ball_idx(def_team: int, g) -> int:
	var holder = g.ball.holder
	var att: int = 1 - def_team
	var best := 0
	var best_d := INF
	for t in g.teams[def_team]:
		var d := Geom.flat_dist(zone_spot(att, t.idx, g), holder.pos if holder != null else g.ball.position)
		if d < best_d:
			best_d = d
			best = t.idx
	return best
