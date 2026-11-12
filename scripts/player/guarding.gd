extends RefCounted
## Defensive actions: aiming a swipe and the hand's path through it, and
## jumping at the ball to block or contest (keeping verticality on a shooter).

const Player = preload("res://scripts/player.gd")

const STEAL_AIM_ERR := 0.13       # metres: how far off a swipe's aim typically is

var p: Player


func _init(owner_node: Player) -> void:
	p = owner_node


## A swipe goes where the ball will be when the hand gets there, judged by
## eye: a few centimetres off, less with intense defence. Whether it touches
## the ball is up to the hand's actual path (game._hand_contacts).
func aim_steal() -> void:
	var b = p.game.ball
	var err := Vector3(randfn(0.0, 1.0), randfn(0.0, 0.7), randfn(0.0, 1.0)) * (STEAL_AIM_ERR * (0.8 if p.intense else 1.0))
	p.steal_aim = b.position + b.vel * 0.12 + err
	p.steal_aim.y = clampf(p.steal_aim.y, 0.25, 1.6)
	var rel := p.steal_aim - p.pos
	p.steal_hand = 1.0 if rel.dot(p.right_vec()) >= 0.0 else -1.0
	p.steal_hit = false


## The swiping hand's path (world): from up and outside, down and across
## through the aim point, so a swipe sweeps through the space the ball is in.
func steal_reach_point() -> Vector3:
	var u := clampf((p.state_t - 0.02) / 0.24, 0.0, 1.0)
	var e := u * u * (3.0 - 2.0 * u)
	var side := p.right_vec() * p.steal_hand
	var a := p.steal_aim + Vector3.UP * 0.3 + side * 0.22 - p.forward_vec() * 0.12
	var b := p.steal_aim - Vector3.UP * 0.14 - side * 0.2 + p.forward_vec() * 0.12
	return a.lerp(b, e)


## Where the ball will be in t seconds: on its flight if it's loose or shot,
## carried up with a shooter still in the air, or moved with whoever has it.
func predict_ball(t: float) -> Vector3:
	var b = p.game.ball
	var h = b.holder
	if h == null:
		return b.position + b.vel * t + Vector3(0.0, -0.5 * Player.GRAVITY * t * t, 0.0)
	var up := 0.0
	if h.state == Player.State.SHOOTING and (h.vy > 0.0 or h.jump_y > 0.0):
		up = maxf(h.vy * t - 0.5 * Player.GRAVITY * t * t, -h.jump_y)
	return b.position + Vector3(h.vel.x * t, up, h.vel.z * t)


## Leave the floor to block or contest: a real defender jumps at the ball,
## not straight up. Pick the moment in the jump when the hand can get closest
## to where the ball will be, and carry the body toward that spot.
func contest_jump() -> void:
	p.set_state(Player.State.CONTEST)
	p.vy = 3.6 * (1.0 - 0.08 * p.stamina.tired())   # tired legs jump lower
	p.stamina.spend(p.stamina.JUMP_COST)
	var top := 2.3 * p.size * lerpf(1.0, p.rig.arm_k if p.rig else 1.0, 0.4)
	var best := INF
	p.contest_aim = Vector3.INF
	for k in range(3, 13):
		var t := k * 0.05
		var bp := predict_ball(t)
		var hand_y := top + p.vy * t - 0.5 * Player.GRAVITY * t * t
		var flat := Vector2(bp.x - p.pos.x, bp.z - p.pos.z)
		# the hand can be about an arm's length out to the side of the body
		var miss := Vector2(maxf(flat.length() - 0.55 * p.size, 0.0), maxf(bp.y - hand_y, 0.0)).length()
		if miss < best:
			best = miss
			p.contest_aim = bp
			p._contest_t = t
	if p.contest_aim == Vector3.INF:
		return
	var to := Vector3(p.contest_aim.x - p.pos.x, 0.0, p.contest_aim.z - p.pos.z)
	var need := maxf(to.length() - 0.45 * p.size, 0.0)
	var drift := to.normalized() * minf(need / p._contest_t, 1.8) if to.length() > 0.01 else Vector3.ZERO
	# take-off keeps some of the run and adds the push toward the ball
	p.vel = Vector3(p.vel.x, 0.0, p.vel.z) * 0.5 + drift
	# a CPU defender goes up straight at a shooter close by instead of flying
	# into his body (the user has to keep his own verticality)
	var h = p.game.ball.holder
	if (p.game.user_player != p or p.game.autoplay) and not p.reckless and h != null and h.team != p.team:
		var at := Vector3(h.pos.x - p.pos.x, 0.0, h.pos.z - p.pos.z)
		var d := at.length()
		if d > 0.01:
			var dir := at / d
			var air := 2.0 * p.vy / Player.GRAVITY
			var room := maxf(d - 0.34 * (p.size + h.size) - 0.05, 0.0)
			var into := p.vel.dot(dir)
			var cap := room / air
			if into > cap:
				p.vel -= dir * (into - cap)
