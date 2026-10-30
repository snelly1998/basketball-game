extends RefCounted
## Two whole-body poses over everything else: hanging on the rim after a dunk
## (a damped pendulum from the hands) and sitting on the floor after a hard hit.

const StickFigure = preload("res://scripts/stick_figure.gd")
const RigFrame = preload("res://scripts/rig/rig_frame.gd")
const RigMath = preload("res://scripts/rig/rig_math.gd")

var rig: StickFigure


func _init(owner_node: StickFigure) -> void:
	rig = owner_node


## Hanging on the rim: a pendulum from the hands.
func hang(fr: RigFrame, dt: float) -> void:
	var p = rig.player
	rig._w_hang = RigMath.approach(rig._w_hang, 1.0 if p.hang_t > 0.0 else 0.0, 22.0 if p.hang_t > 0.0 else 7.0, dt)
	if rig._w_hang > 0.005:
		var hp := _hang_pose(dt, fr.xf, fr.to_local)
		var hw := rig._w_hang
		fr.pelvis = fr.pelvis.lerp(hp["pelvis"], hw)
		fr.chest = fr.chest.lerp(hp["chest"], hw)
		fr.neck = fr.neck.lerp(hp["neck"], hw)
		fr.head = fr.head.lerp(hp["head"], hw)
		for i in 2:
			fr.sh[i] = fr.sh[i].lerp(hp["sh"][i], hw)
			fr.hips[i] = fr.hips[i].lerp(hp["hips"][i], hw)
			var arm := RigMath.ik(fr.sh[i], fr.hands[i].lerp(hp["hands"][i], hw), StickFigure.UPPER_ARM * rig.arm_k, StickFigure.FOREARM * rig.arm_k, Vector3(0.0, 0.0, -1.0))
			fr.elbows[i] = arm[0]
			fr.hands[i] = arm[1]
			rig.hand_world[i] = fr.xf * fr.hands[i]
			var leg := RigMath.ik(fr.hips[i], fr.ankles[i].lerp(hp["feet"][i], hw), StickFigure.THIGH, StickFigure.SHIN, Vector3(0.0, 0.0, 1.0))
			fr.knees[i] = leg[0]
			fr.ankles[i] = leg[1]
			rig.ankle_world[i] = fr.xf * fr.ankles[i]
	else:
		rig._hang_on = false


## Hanging from the rim after a dunk: the body is a damped pendulum below the
## hands, started by the speed the player arrived with; the legs swing a
## beat behind the hips.
func _hang_pose(dt: float, xf: Transform3D, to_local: Transform3D) -> Dictionary:
	const L := 1.25          # hands to the body's centre of mass
	var p = rig.player
	if not rig._hang_on:
		rig._hang_on = true
		var fwd_v: float = (xf.basis.inverse() * p.vel).z
		rig._hang_th = -0.35                      # arrives with the body still behind the rim
		rig._hang_w = maxf(fwd_v, 2.2) / L
		rig._hang_leg = -0.6
	if p.hang_t > 0.0:
		rig._hang_w += (-(9.8 / L) * sin(rig._hang_th) - 2.2 * rig._hang_w) * dt
		rig._hang_th += rig._hang_w * dt
	rig._hang_leg = lerp_angle(rig._hang_leg, rig._hang_th * 1.3, 1.0 - exp(-5.0 * dt))
	var grip: Vector3 = to_local * p.hang_grip
	var hand_r: float = p.shot_hand
	var hands: Array[Vector3] = [grip + Vector3(-0.09 - (0.12 if hand_r > 0.0 else 0.0), 0.0, 0.0),
		grip + Vector3(0.09 + (0.12 if hand_r < 0.0 else 0.0), 0.0, 0.0)]
	var down := Vector3(0.0, -cos(rig._hang_th), sin(rig._hang_th))
	var top := (hands[0] + hands[1]) * 0.5
	var sh_c := top + down * 0.56
	var sh: Array[Vector3] = [sh_c + Vector3(-0.19, 0.0, 0.0), sh_c + Vector3(0.19, 0.0, 0.0)]
	var chest := sh_c + down * 0.03
	var neck := chest - down * 0.08 + Vector3(0.0, 0.0, 0.03)
	var head := neck - down * (StickFigure.HEAD_R + 0.02) + Vector3(0.0, 0.0, 0.05)
	var pelvis := chest + down * 0.52
	var hips: Array[Vector3] = [pelvis + Vector3(-0.11, 0.0, 0.0), pelvis + Vector3(0.11, 0.0, 0.0)]
	var leg_dir := Vector3(0.0, -cos(rig._hang_leg), sin(rig._hang_leg))
	var feet: Array[Vector3] = []
	for i in 2:
		var s := -1.0 if i == 0 else 1.0
		feet.append(hips[i] + leg_dir * 0.86 + Vector3(s * 0.04, 0.0, 0.06 * s))
	return {"pelvis": pelvis, "chest": chest, "neck": neck, "head": head, "sh": sh, "hips": hips,
		"hands": hands, "feet": feet}


## Knocked to the floor by a hit: sat down hard, leaning back on the hands
## away from the push, then up again.
func fall(fr: RigFrame, dt: float) -> void:
	var p = rig.player
	rig._w_fall = RigMath.approach(rig._w_fall, 1.0 if p.fall_t > 0.3 else 0.0, 10.0 if p.fall_t > 0.3 else 3.5, dt)
	if rig._w_fall > 0.005:
		var fd: Vector3 = fr.to_local.basis * p.fall_dir
		fd.y = 0.0
		fd = fd.normalized() if fd.length() > 0.01 else Vector3(0.0, 0.0, -1.0)
		var fz := -fd                                   # the way he faces sitting there
		var fb := Basis(Vector3.UP.cross(fz).normalized(), Vector3.UP, fz)
		var fpel := fb * Vector3(0.0, 0.17, -0.05)
		var fchest := fpel + fb * Vector3(0.0, 0.42, -0.2)
		var fneck := fchest + fb * Vector3(0.0, 0.08, -0.02)
		var fhead := fneck + fb * Vector3(0.0, StickFigure.HEAD_R + 0.04, 0.03)
		var fw := rig._w_fall * rig._w_fall * (3.0 - 2.0 * rig._w_fall)
		fr.pelvis = fr.pelvis.lerp(fpel, fw)
		fr.chest = fr.chest.lerp(fchest, fw)
		fr.neck = fr.neck.lerp(fneck, fw)
		fr.head = fr.head.lerp(fhead, fw)
		for i in 2:
			var s := -1.0 if i == 0 else 1.0
			fr.sh[i] = fr.sh[i].lerp(fchest + fb * Vector3(s * 0.19, 0.0, 0.0), fw)
			fr.hips[i] = fr.hips[i].lerp(fpel + fb * Vector3(s * 0.11, 0.0, 0.0), fw)
			var fhand := fb * Vector3(s * 0.34, 0.04, -0.44)
			var arm := RigMath.ik(fr.sh[i], fr.hands[i].lerp(fhand, fw), StickFigure.UPPER_ARM * rig.arm_k, StickFigure.FOREARM * rig.arm_k, fb * Vector3(s * 0.4, 0.0, -1.0))
			fr.elbows[i] = arm[0]
			fr.hands[i] = arm[1]
			rig.hand_world[i] = fr.xf * fr.hands[i]
			var ffoot := fb * Vector3(s * 0.17, 0.07, 0.6)
			var leg := RigMath.ik(fr.hips[i], fr.ankles[i].lerp(ffoot, fw), StickFigure.THIGH, StickFigure.SHIN, Vector3.UP.lerp(fz, 0.3))
			fr.knees[i] = leg[0]
			fr.ankles[i] = leg[1]
			rig.ankle_world[i] = fr.xf * fr.ankles[i]
			if fw > 0.5:
				# getting up, the feet start from where they lie
				rig._foot_lock[i] = Vector3(rig.ankle_world[i].x, 0.07, rig.ankle_world[i].z)
				rig._foot_swing[i] = -1.0
