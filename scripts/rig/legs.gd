extends RefCounted
## The legs: where each foot goes this frame (the clips' feet, a dribble move's
## step, the jump shot, the air, or the built gait that plants a foot and steps
## only as needed), handed between sources without a jump, planted feet never
## sliding, then two-bone IK with knees that never flip.

const StickFigure = preload("res://scripts/stick_figure.gd")
const RigFrame = preload("res://scripts/rig/rig_frame.gd")
const RigMath = preload("res://scripts/rig/rig_math.gd")

var rig: StickFigure


func _init(owner_node: StickFigure) -> void:
	rig = owner_node


func place(fr: RigFrame, dt: float) -> void:
	var p = rig.player
	var stance := 0.12 + maxf(maxf(rig._w_def, rig._w_screen) * 0.16, rig._ds_w * 0.3)
	fr.knees = [Vector3.ZERO, Vector3.ZERO]
	fr.ankles = [Vector3.ZERO, Vector3.ZERO]
	fr.xf = p.global_transform.scaled_local(Vector3.ONE * p.size)
	fr.to_local = fr.xf.affine_inverse()
	var vel_w := Vector3(p.vel.x, 0.0, p.vel.z)
	var spd_w := vel_w.length()
	# Moving: a running rhythm from real gait numbers. Cadence and ground
	# contact depend on speed; the feet are half a cycle apart. Slow or
	# standing: feet stay put and only step when the body has moved off them.
	var cad := RigMath.cadence(spd_w)
	var cycle := 2.0 / cad
	var hip_h := maxf(fr.pelvis.y - 0.07, 0.3)
	var max_r := sqrt(maxf((StickFigure.THIGH + StickFigure.SHIN) * (StickFigure.THIGH + StickFigure.SHIN) * 0.97 - hip_h * hip_h, 0.01))
	var duty := RigMath.duty(spd_w)
	if spd_w > 0.1:
		duty = minf(duty, 1.8 * max_r / (spd_w * cycle))   # never stretch a planted leg
	var stance_t := duty * cycle
	var both_down: bool = rig._foot_swing[0] < 0.0 and rig._foot_swing[1] < 0.0
	# feet from the clips while running forward on a clip's rhythm
	var mo_feet_on := fr.mw > 0.6 and spd_w > 1.0 and rig._mo_gait_w > 0.6
	var mo_feet_stay := fr.mw > 0.35 and spd_w > 0.6 and rig._mo_gait_w > 0.4
	if rig._mo_mm and not fr.with_ball:
		# motion matching has real starts, stops and standing feet
		mo_feet_on = fr.mw > 0.6
		mo_feet_stay = fr.mw > 0.35
	if not fr.air and not fr.mo.is_empty() and (mo_feet_on or (rig._mo_feet and mo_feet_stay)):
		if not rig._mo_feet:
			rig._mo_feet = true
			for i in 2:
				rig._mo_down[i] = rig._foot_swing[i] == -1.0
				rig._mo_lift_t[i] = 9.0
				rig._mo_lift[i] = Vector3.ZERO
				if not rig._mo_down[i]:
					rig._mo_lift[i] = rig._foot_last_local[i] - (fr.mo["ankle_l"] if i == 0 else fr.mo["ankle_r"])
					rig._mo_lift_t[i] = 0.0
		rig._rhythm = true
	elif rig._mo_feet:
		rig._mo_feet = false
		for i in 2:
			if rig._foot_swing[i] != -1.0:
				rig._foot_swing[i] = -2.0     # plant where the foot is and carry on stepping
	if rig._mo_feet:
		pass
	elif fr.air:
		rig._rhythm = false
	elif not rig._rhythm and spd_w > 0.8:
		rig._rhythm = true
		# start the rhythm with the foot that's further ahead just planted
		var ahead0 := (rig._foot_lock[0] - rig._foot_lock[1]).dot(vel_w) > 0.0
		rig._gphase = 0.0 if ahead0 else 0.5
		for i in 2:
			rig._foot_swing[i] = -1.0 if rig._foot_swing[i] != -2.0 else -2.0
	elif rig._rhythm and spd_w < 0.5 and both_down:
		rig._rhythm = false
	if rig._rhythm and not rig._mo_feet:
		# if the body is running away from a planted foot (braking, a sharp
		# cut), hurry the next step instead of letting the leg stretch
		var hurry := 1.0
		for i in 2:
			if rig._foot_swing[i] < 0.0:
				var hip_w := fr.xf * fr.hips[i]
				var from_hip := Vector2(rig._foot_lock[i].x - hip_w.x, rig._foot_lock[i].z - hip_w.z).length()
				if from_hip > max_r * 0.85:
					hurry = 3.0
		rig._gphase = fmod(rig._gphase + dt * cad * 0.5 * hurry, 64.0)
		rig._gait = rig._gphase * TAU
		rig.gait_hz = cad * 0.5
	rig._since_step += dt
	for i in 2:
		var s := -1.0 if i == 0 else 1.0
		var home_l := Vector3(s * stance, 0.07, 0.04 + rig._w_def * 0.03 * s)
		var f := home_l
		var pole_leg := Vector3(s * 0.15, 0.0, 1.0)
		var mode := 0
		if rig._js_w > 0.01 and rig._js_on and not fr.js.is_empty():
			# jumper feet: planted through the dip, the clip's tuck in the air
			if fr.air:
				f = fr.js["ankle_l" if i == 0 else "ankle_r"]
				rig._foot_swing[i] = -2.0
				rig._js_lock[i] = Vector3.INF
			elif rig._js_name != "jumper":
				# last steps into a layup or dunk: a foot the clip has down stays
				# where it landed while the body carries on over it
				f = rig.shot_clip.video_foot(i, s, fr.js["ankle_l" if i == 0 else "ankle_r"], fr.xf, fr.to_local, fr.hips[i], max_r)
		elif rig._dm_on and rig._dm_feet and not fr.air:
			mode = 1
			f = rig.move_clip.dm_foot(i, s, fr.xf, fr.to_local)
		elif rig._mo_feet and not fr.air:
			mode = 2
			f = rig.mocap.mocap_foot(i, s, fr.mo, fr.xf, fr.to_local, fr.hips[i], max_r, dt)
			var mk: Vector3 = fr.mo["knee_l" if i == 0 else "knee_r"]
			var mh: Vector3 = fr.mo["hip_l" if i == 0 else "hip_r"]
			var ma: Vector3 = fr.mo["ankle_l" if i == 0 else "ankle_r"]
			var bend := mk - (mh + ma) * 0.5
			if bend.length() > 0.01:
				pole_leg = pole_leg.lerp(bend.normalized(), 0.8)
		elif fr.air:
			mode = 3
			# tuck in the air; layups and dunks drive the off knee up
			if fr.knee_drive and is_equal_approx(s, -fr.shot_hand):
				f = rig._foot_last_local[i].lerp(Vector3(s * 0.1, 0.62, 0.3), rig._w_air * 0.9)
			else:
				f = rig._foot_last_local[i].lerp(Vector3(s * 0.13, 0.2, -0.06), rig._w_air * 0.7)
			rig._foot_swing[i] = -2.0
		else:
			mode = 4 if rig._rhythm else 5
			var home_w := fr.xf * home_l
			home_w.y = 0.07
			if not rig._feet_ready or rig._foot_swing[i] == -2.0:
				# first frame or landing from a jump: plant where the foot is
				var land := fr.xf * (home_l if not rig._feet_ready else rig._foot_last_local[i])
				land.y = 0.07
				rig._foot_lock[i] = land
				rig._foot_swing[i] = -1.0
			var fw: Vector3 = rig._foot_lock[i]
			# the heel kicks up behind at speed before the knee drives through
			var lift := (0.05 + spd_w * 0.04) * (1.0 - 0.5 * rig._w_def)
			if rig._rhythm:
				var u := fmod(rig._gphase + (0.5 if i == 1 else 0.0), 1.0)
				if u < duty:
					if rig._foot_swing[i] >= 0.0:
						rig._foot_lock[i] = home_w + vel_w * (stance_t * 0.5)
						rig._foot_swing[i] = -1.0
						rig.on_plant(s)
					fw = rig._foot_lock[i]
				else:
					if rig._foot_swing[i] < 0.0:
						rig._foot_from[i] = rig._foot_lock[i]
					var k := (u - duty) / maxf(1.0 - duty, 0.01)
					rig._foot_swing[i] = k
					# aim where the hip will be at touchdown, half a stance ahead
					var remaining := (1.0 - k) * (1.0 - duty) * cycle
					var target_w := home_w + vel_w * (remaining + stance_t * 0.5)
					fw = rig._foot_from[i].lerp(target_w, k * k * (3.0 - 2.0 * k))
					fw.y = 0.07 + sin(pow(k, 0.7) * PI) * lift
			else:
				var target_w := home_w
				if rig._foot_swing[i] < 0.0:
					var err := Vector2(rig._foot_lock[i].x - target_w.x, rig._foot_lock[i].z - target_w.z).length()
					var other_down: bool = rig._foot_swing[1 - i] < 0.0
					# settling into the wide dribble stance takes a smaller step
					if (err > (0.2 if rig._ds_w < 0.5 else 0.1) and other_down) or err > 0.36:
						rig._foot_from[i] = rig._foot_lock[i]
						rig._foot_swing[i] = 0.0
						rig._foot_dur[i] = 0.3
				if rig._foot_swing[i] >= 0.0:
					rig._foot_swing[i] = minf(rig._foot_swing[i] + dt / rig._foot_dur[i], 1.0)
					var k2: float = rig._foot_swing[i]
					fw = rig._foot_from[i].lerp(target_w, k2 * k2 * (3.0 - 2.0 * k2))
					fw.y = 0.07 + sin(k2 * PI) * lift
					if k2 >= 1.0:
						rig._foot_lock[i] = target_w
						rig._foot_swing[i] = -1.0
						rig.on_plant(s)
			f = fr.to_local * fw
		# a foot handed from one source to another (clip, move, gait, air)
		# eases over instead of jumping to where the new source has it
		var mode_changed := mode != rig._foot_mode[i] and rig._foot_mode[i] >= 0 and rig._feet_ready
		if mode != rig._foot_mode[i]:
			if rig._foot_mode[i] >= 0 and rig._feet_ready:
				rig._foot_blend_from[i] = fr.xf * rig._foot_last_local[i]
				rig._foot_blend_t[i] = 0.0
			rig._foot_mode[i] = mode
		if rig._foot_blend_t[i] < 1.0:
			rig._foot_blend_t[i] = minf(1.0, rig._foot_blend_t[i] + dt / 0.16)
			var bk := rig._foot_blend_t[i]
			f = fr.to_local * rig._foot_blend_from[i].lerp(fr.xf * f, bk * bk * (3.0 - 2.0 * bk))
		var raw_w := fr.xf * f
		var prev_out := rig._abs_last[i]
		var fw_out := rig.absorb(i, raw_w, dt, 0.035)
		var planted := rig._foot_swing[i] == -1.0 and mode != 3
		if planted:
			if mode_changed and rig._foot_was_planted[i] and prev_out != Vector3.INF:
				# a planted foot handed to another source stays where it is
				rig._foot_lock[i] = Vector3(prev_out.x, 0.07, prev_out.z)
				fw_out = Vector3(prev_out.x, raw_w.y, prev_out.z)
			elif not rig._foot_was_planted[i] and (rig._foot_blend_t[i] < 1.0 or rig._abs_off[i].length() > 0.002):
				# a foot coming down while a handover or a jump is still being
				# eased plants where it actually is
				rig._foot_lock[i] = Vector3(fw_out.x, 0.07, fw_out.z)
			else:
				fw_out = Vector3(rig._foot_lock[i].x, raw_w.y, rig._foot_lock[i].z) if mode != 0 else raw_w
			# planted feet hold still: nothing left to ease
			rig._foot_blend_t[i] = 1.0
			rig._abs_off[i] = Vector3.ZERO
			rig._abs_last[i] = fw_out
			rig._abs_vel[i] = Vector3.ZERO
		rig._foot_was_planted[i] = planted
		# whatever placed it, the ankle never goes into the floor
		fw_out.y = maxf(fw_out.y, StickFigure.LIMB_R * p.size)
		f = fr.to_local * fw_out
		rig._foot_last_local[i] = f
		# knees bend forward of the hips, and turn over a few frames when the
		# source's bend direction changes, never flipping through the leg
		pole_leg.z = maxf(pole_leg.z, 0.35)
		pole_leg = pole_leg.normalized()
		if not rig._feet_ready or rig._leg_pole[i] == Vector3.ZERO:
			rig._leg_pole[i] = pole_leg
		else:
			rig._leg_pole[i] = RigMath.turn_toward(rig._leg_pole[i], pole_leg, 1.0 - exp(-14.0 * dt), 9.0 * dt)
		var leg := RigMath.ik(fr.hips[i], f, StickFigure.THIGH, StickFigure.SHIN, rig._leg_pole[i], rig._leg_bend[i] if rig._leg_bend[i] != Vector3.ZERO else Vector3(s * 0.15, 0.0, 1.0))
		fr.knees[i] = leg[0]
		fr.ankles[i] = leg[1]
		rig.ankle_world[i] = fr.xf * fr.ankles[i]
