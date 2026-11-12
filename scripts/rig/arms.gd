extends RefCounted
## The arms: the free pose (run swing, defence, shots, passes, screens) with the
## clips' arms under it, the hands on the ball while dribbling and shooting, a
## swipe's path, a reach for a block, both hands out for a catch, then IK.

const StickFigure = preload("res://scripts/stick_figure.gd")
const RigFrame = preload("res://scripts/rig/rig_frame.gd")
const RigMath = preload("res://scripts/rig/rig_math.gd")

const BALL_R := 0.12
const ARM_REACH := StickFigure.UPPER_ARM + StickFigure.FOREARM
const PALM_HOLD := Vector3(0.02, -0.11, -0.07)    # the shooting hand under the ball on a jumper

var rig: StickFigure


func _init(owner_node: StickFigure) -> void:
	rig = owner_node


func place(fr: RigFrame, dt: float) -> void:
	var p = rig.player
	var g = p.game
	if fr.with_ball and fr.st == StickFigure.S_NORMAL:
		# with this frame's legs, the dribble still can't pass through them
		var toe := Vector3(0.0, -0.05, 0.15)
		var nb: Vector3 = p.keep_ball_off_legs(p.ball_local, [fr.hips[0], fr.knees[0], fr.ankles[0], fr.ankles[0] + toe,
			fr.hips[1], fr.knees[1], fr.ankles[1], fr.ankles[1] + toe])
		if not nb.is_equal_approx(p.ball_local) and not g.ball.dribble_free:
			p.ball_local = nb
			g.ball.position = p.held_ball_world()
	var ball_l: Vector3 = p.ball_local
	# a created jumper: the shooting hand goes where its path is, the ball
	# sits on that palm and the guide hand stays on the ball
	var on_palm: bool = fr.with_ball and fr.st == StickFigure.S_SHOOTING and not p.shot_released \
		and not p.custom_jumper().is_empty() and p.jumper_target.is_finite()
	var dhand: float = p.dribble_hand()
	fr.elbows = [Vector3.ZERO, Vector3.ZERO]
	fr.hands = [Vector3.ZERO, Vector3.ZERO]
	for i in 2:
		var s := -1.0 if i == 0 else 1.0
		var swing := cos(rig._gait) * s * 0.26       # opposite arm to the forward leg
		# arms hang loose standing; running they bend near 90 degrees and swing
		# from the shoulder, the hand rising as it comes forward
		var rest: Vector3 = fr.sh[i] + Vector3(s * 0.08, -0.52, 0.06)
		var run: Vector3 = fr.sh[i] + Vector3(s * 0.1, -0.34 + 0.14 * maxf(swing, 0.0) / 0.26, swing)
		var free: Vector3 = rest.lerp(run, rig._w_gait)
		# defence: lead hand up at the ball, trail hand low in the passing lane
		var def_hand: Vector3 = Vector3(0.3, 0.1, 0.36) if s > 0.0 else Vector3(-0.5, -0.3, 0.16)
		free = free.lerp(fr.sh[i] + def_hand + Vector3(0.0, 0.03 * sin(rig._gait * 0.5 + s), 0.0), rig._w_def)
		if fr.with_ball and fr.st == StickFigure.S_NORMAL:
			free = fr.sh[i] + Vector3(s * 0.16, -0.3, 0.3)     # off-hand guards the ball
		free = free.lerp(fr.sh[i] + Vector3(s * 0.55, -0.02, 0.32), rig._w_intense)   # wide, active hands
		if fr.with_ball and not is_equal_approx(s, dhand):
			# off arm: bar the defender behind in the post, shield out front when protecting
			free = free.lerp(fr.sh[i] + Vector3(s * 0.32, -0.18, -0.22), rig._w_post)
			free = free.lerp(fr.sh[i] + Vector3(s * 0.36, -0.12, 0.22), rig._w_protect)
		free = free.lerp(fr.sh[i] + Vector3(s * 0.07, 0.57, 0.1), rig._w_up)
		free = free.lerp(fr.sh[i] + Vector3(-s * 0.15, -0.25, 0.2), rig._w_screen)   # arms crossed on a screen
		if fr.one_hand and not is_equal_approx(s, fr.shot_hand):
			free = fr.sh[i] + Vector3(s * 0.25, 0.1, 0.3)     # off arm shields the ball
		var follow := Vector3(-0.03, 0.56, 0.24) if s > 0.0 else Vector3(0.06, 0.42, 0.2)
		if is_equal_approx(s, fr.shot_hand):
			match p.shot_type:
				"LAYUP", "HOP LAYUP", "FLOATER", "POST LAYUP", "DROP STEP", "STEP THROUGH":
					follow = Vector3(0.0, 0.55, 0.35)
				"DUNK", "POST DUNK", "ALLEY-OOP":
					follow = Vector3(0.0, 0.3, 0.5)
				"HOOK", "POST HOOK":
					follow = Vector3(s * 0.25, 0.58, 0.0)
		var cj: Dictionary = p.custom_jumper() if fr.st == StickFigure.S_SHOOTING else {}
		if not cj.is_empty() and s > 0.0:
			follow = cj["follow"]         # the created jumper's follow-through
		free = free.lerp(fr.sh[i] + follow, rig._w_follow)
		free = free.lerp(fr.sh[i] + Vector3(-s * 0.06, -0.08, 0.56), rig._w_pass)
		rig._hand_free[i] = rig._hand_free[i].lerp(free, 1.0 - exp(-11.0 * dt))
		var free_now: Vector3 = rig._hand_free[i]
		var arm_mw := 0.0
		if fr.mw > 0.001:
			var ov := maxf(maxf(maxf(rig._w_up, rig._w_pass), maxf(rig._w_follow, rig._w_shoot)),
				maxf(maxf(rig._w_reach, rig._w_screen), maxf(rig._w_intense, maxf(rig._w_post, rig._w_protect))))
			if rig._mo_mm and not fr.defending:
				ov = maxf(ov, rig._w_def * 0.75)    # off-ball capture walks with its arms down; a defender's are out
			if rig._js_on and rig._js_name != "jumper":
				ov = 0.0      # a layup or dunk from video: the real player's arms, ball and all
			arm_mw = fr.mw * (1.0 - ov)
			free_now = free_now.lerp(fr.mo["hand_l" if i == 0 else "hand_r"], arm_mw)

		# contact with the ball: the dribbling hand rides the top of the ball,
		# both hands cradle it through the gather and set point
		var want := 0.0
		if fr.with_ball:
			if fr.st == StickFigure.S_SHOOTING and not p.shot_released:
				if fr.one_hand:
					if is_equal_approx(s, fr.shot_hand):
						want = 1.0
						rig._contact_last[i] = ball_l + Vector3(0.0, -0.12, -0.04)
				else:
					want = 1.0
					if s > 0.0:
						rig._contact_last[i] = (p.jumper_target if on_palm else ball_l) + PALM_HOLD
					else:
						rig._contact_last[i] = ball_l + Vector3(-0.12, -0.01, -0.01)
			elif fr.st == StickFigure.S_NORMAL and is_equal_approx(dhand, s) and not p.spin_loose:
				want = 1.0
				# the ball away on its bounce, the palm waits where it will take it
				# back rather than shadowing it down to the floor
				var pb: Vector3 = p.dribble_palm_at if p.dribble_free else Vector3(ball_l.x, ball_l.y + p.dribble_palm_dy, ball_l.z)
				rig._contact_last[i] = pb + Vector3(0.0, BALL_R / p.size + 0.01, 0.0)
		rig._hold[i] = want > 0.0
		# letting go of the ball after a push or a hand switch, the arm follows
		# through and eases off; taking it is quick
		var om := 22.0 if want > rig._contact_w[i] else 10.0
		rig._contact_v[i] += (om * om * (want - rig._contact_w[i]) - 2.0 * om * rig._contact_v[i]) * dt
		rig._contact_w[i] = clampf(rig._contact_w[i] + rig._contact_v[i] * dt, 0.0, 1.0)
		if (rig._contact_w[i] >= 1.0 and rig._contact_v[i] > 0.0) or (rig._contact_w[i] <= 0.0 and rig._contact_v[i] < 0.0):
			rig._contact_v[i] = 0.0
		# a swipe: the hand goes for the ball along the steal path
		# long arms reach further for the same pose (targets on the ball stay put)
		free_now = fr.sh[i] + (free_now - fr.sh[i]) * rig.arm_k
		if fr.st == StickFigure.S_STEAL and is_equal_approx(s, p.steal_hand):
			free_now = free_now.lerp(fr.to_local * p.steal_reach_point(), rig._w_reach)
		# a block or contest in the air: the hand goes at the ball
		var bt := _ball_track(s, fr.sh[i], fr.to_local)
		if bt.w > 0.001:
			free_now = free_now.lerp(bt.pos, bt.w)
		# a pass or a rebound coming: both hands go out to meet the ball, either
		# side of it, at full stretch while it's still out of reach
		if i == 0:
			rig._catch_w = RigMath.approach(rig._catch_w, 1.0 if p.catch_target != Vector3.INF and not fr.with_ball else 0.0, 12.0, dt)
		if rig._catch_w > 0.001 and p.catch_target != Vector3.INF:
			var ct: Vector3 = fr.to_local * p.catch_target
			var side := (ct - (fr.sh[0] + fr.sh[1]) * 0.5)
			side = Vector3(side.z, 0.0, -side.x).normalized() if Vector2(side.x, side.z).length() > 0.05 else Vector3.RIGHT
			if side.x * s < 0.0:
				side = -side
			var tgt: Vector3 = ct + side * (BALL_R + 0.03) / p.size
			var dd := tgt.distance_to(fr.sh[i])
			var rr := ARM_REACH * rig.arm_k
			if dd > rr:
				tgt = fr.sh[i] + (tgt - fr.sh[i]) * (rr * 1.01 / dd)
			# a ball coming from behind: the hands wait at the side, not flung
			# back while running, and only go back for it in the last moment
			var behind := clampf((fr.sh[i].z - ct.z) / 0.6, 0.0, 1.0)
			var far := smoothstep(0.5, 1.4, ct.distance_to(fr.sh[i]))
			tgt.z = maxf(tgt.z, fr.sh[i].z - 0.25 - 0.6 * (1.0 - far))
			free_now = free_now.lerp(tgt, rig._catch_w * (1.0 - behind * far * 0.8))
		var hand := free_now.lerp(rig._contact_last[i], rig._contact_w[i])
		var pole := Vector3(s * 0.7, -0.5, -0.5).lerp(Vector3(s * 0.2, -0.3, -1.0), rig._w_gait * (1.0 - rig._w_def))
		var shoot_pole := Vector3(s * 0.3, -0.45, 0.6)
		if not cj.is_empty() and s > 0.0:
			# the created jumper's elbow: its flare and bend through the frames
			shoot_pole = cj["pole_release"] if p.shot_released or p.state_t > p.shooting.jump_time() + 0.06 \
				else (cj["pole_dip"] as Vector3).lerp(cj["pole_set"], clampf(p.state_t / maxf(p.shooting.jump_time(), 0.05), 0.0, 1.0))
		pole = pole.lerp(shoot_pole, maxf(rig._w_up, maxf(rig._w_shoot, rig._w_follow)))
		if arm_mw > 0.001:
			var me: Vector3 = fr.mo["elbow_l" if i == 0 else "elbow_r"]
			var out := me - (fr.sh[i] + hand) * 0.5
			if out.length() > 0.01:
				pole = pole.lerp(out.normalized(), arm_mw)
		# the elbow's bend direction turns over a few frames, never flips
		if not rig._feet_ready or rig._arm_pole[i] == Vector3.ZERO:
			rig._arm_pole[i] = pole.normalized()
		else:
			rig._arm_pole[i] = RigMath.turn_toward(rig._arm_pole[i], pole.normalized(), 1.0 - exp(-16.0 * dt), 9.0 * dt)
		var absorbed := rig.absorb(2 + i, hand, dt, 0.035)
		if not (p.dribble_free and fr.with_ball and is_equal_approx(dhand, s)):
			hand = absorbed     # reaching for the bounce the hand goes straight at the ball
		var arm := RigMath.ik(fr.sh[i], hand, StickFigure.UPPER_ARM * rig.arm_k, StickFigure.FOREARM * rig.arm_k, rig._arm_pole[i], rig._arm_bend[i])
		fr.elbows[i] = arm[0]
		fr.hands[i] = arm[1]
		if on_palm and i == 1:
			# where the shooting hand really got to (the reach, the snap
			# absorber) is where the ball is
			p.ball_local = p.jumper_target.lerp(arm[1] - PALM_HOLD, rig._contact_w[1])
			g.ball.position = p.held_ball_world()
		rig._arm_bend[i] = arm[0] - (fr.sh[i] + arm[1]) * 0.5
		rig.hand_prev[i] = rig.hand_world[i] if rig._feet_ready else fr.xf * fr.hands[i]
		rig.hand_world[i] = fr.xf * fr.hands[i]
		rig.hand_vel[i] = (rig.hand_world[i] - rig.hand_prev[i]) / dt


## A defender in the air (block or contest) reaches for the ball with the
## nearer hand when it's in reach: aimed at where the ball is going.
func _ball_track(s: float, shoulder: Vector3, to_local: Transform3D) -> Dictionary:
	var p = rig.player
	var g = p.game
	var none := {"w": 0.0, "pos": Vector3.ZERO}
	if p.state != StickFigure.S_CONTEST or p.jump_y < 0.05:
		rig._reach_side = 0.0
		return none
	var b = g.ball
	if b.holder != null and b.holder.team == p.team:
		return none
	# a hand takes about a tenth of a second to get there: aim that far ahead
	var at: Vector3 = to_local * p.predict_ball(0.1)
	var d := at.distance_to(shoulder)
	var reach := ARM_REACH * rig.arm_k
	if d > reach + 2.0:
		return none
	# the nearer hand goes, picked once per jump so it doesn't swap mid-air;
	# the other stays up
	if rig._reach_side == 0.0:
		rig._reach_side = 1.0 if at.x >= 0.0 else -1.0
	if not is_equal_approx(s, rig._reach_side):
		return none
	# out of reach the arm still points straight at it, at full stretch
	var tgt := at if d <= reach else shoulder + (at - shoulder) * (reach * 1.02 / d)
	return {"w": lerpf(0.65, 1.0, smoothstep(reach + 1.2, reach * 0.6, d)), "pos": tgt}
