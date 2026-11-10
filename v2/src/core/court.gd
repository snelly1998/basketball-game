class_name Court
## Court geometry (metres). X runs along the court, Z across, Y is up.

const HALF_L := 14.33          # baseline at x = +-HALF_L
const HALF_W := 7.62           # sideline at z = +-HALF_W
const RIM_H := 3.05
const RIM_R := 0.2286
const RIM_TUBE := 0.012
const RIM_X := HALF_L - 1.60   # rim centre
const BOARD_X := HALF_L - 1.22 # glass plane (front face)
const BOARD_HALF_W := 0.915
const BOARD_BOTTOM := 2.90
const BOARD_TOP := 3.97
const BOARD_THICK := 0.04
const THREE_R := 7.24
const THREE_CORNER_Z := 6.70
const LANE_HALF_W := 2.44
const FT_DIST := 4.57          # free throw line from the backboard
const FT_X := BOARD_X - FT_DIST
const RESTRICTED_R := 1.25
const BALL_R := 0.12


## Rim centre of the hoop at side `sx` (+1 or -1).
static func rim(sx: float) -> Vector3:
	return Vector3(RIM_X * sx, RIM_H, 0.0)


static func hoop_floor(sx: float) -> Vector3:
	return Vector3(RIM_X * sx, 0.0, 0.0)


static func in_bounds(p: Vector3, margin := 0.0) -> bool:
	return absf(p.x) <= HALF_L - margin and absf(p.z) <= HALF_W - margin


static func clamp_in(p: Vector3, margin: float) -> Vector3:
	return Vector3(clampf(p.x, -HALF_L + margin, HALF_L - margin), p.y, clampf(p.z, -HALF_W + margin, HALF_W - margin))


## True when a shot from p at the hoop on side sx is worth three.
static func is_three(p: Vector3, sx: float) -> bool:
	if absf(p.z) >= THREE_CORNER_Z and p.x * sx > RIM_X - 4.3:
		return true
	return MathX.flat_dist(p, hoop_floor(sx)) >= THREE_R


static func hoop_dist(p: Vector3, sx: float) -> float:
	return MathX.flat_dist(p, hoop_floor(sx))


static func in_lane(p: Vector3, sx: float) -> bool:
	var x := p.x * sx
	return x > FT_X and x < HALF_L and absf(p.z) < LANE_HALF_W
