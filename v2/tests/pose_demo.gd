extends Node3D
## Visual check of the body solver: figures walk, run, strafe and stop.
## Run: godot --path . res://tests/pose_demo.tscn -- --shots=DIR

var bodies: Array[Body] = []
var pos: Array[Vector3] = []
var vel: Array[Vector3] = []
var yaw: Array[float] = []
var cmds: Array[PoseCmd] = []
var rig := RigView.new()
var cam := Camera3D.new()
var t := 0.0
var frame := 0
var shots_dir := ""
var shot_every := 10
var focus := -1


func _ready() -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--shots="):
			shots_dir = a.substr(8)
		if a.begins_with("--focus="):
			focus = int(a.substr(8))
		if a.begins_with("--every="):
			shot_every = int(a.substr(8))
	add_child(CourtView.new())
	var cols: Array[Color] = []
	var accs: Array[Color] = []
	for i in 6:
		var b := Body.new()
		b.setup([1.0, 0.92, 1.1, 1.0, 1.0, 1.0][i])
		bodies.append(b)
		pos.append(Vector3(-6 + i * 0.2, 0, -3.0 + i * 1.3))
		vel.append(Vector3.ZERO)
		yaw.append(0.0)
		cmds.append(PoseCmd.new())
		b.place(pos[i], 0.0)
		cols.append(Color(0.95, 0.95, 0.95) if i % 2 == 0 else Color(0.09, 0.09, 0.11))
		accs.append(Color(0.15, 0.4, 0.9) if i % 2 == 0 else Color(0.85, 0.15, 0.12))
	rig.setup(bodies, cols, accs)
	add_child(rig)
	add_child(cam)
	cam.fov = 38
	cam.position = Vector3(0, 3.2, 11)
	cam.look_at(Vector3(0, 1.0, 0))


func _physics_process(dt: float) -> void:
	t += dt
	for i in bodies.size():
		var target := Vector3.ZERO
		var face := 0.0
		match i:
			0:  # walk
				target = Vector3(1.5, 0, 0)
			1:  # run, then stop, then run back
				var ph := fmod(t, 6.0)
				target = Vector3(7.0, 0, 0) if ph < 2.2 else (Vector3.ZERO if ph < 3.5 else Vector3(-7.0, 0, 0) if ph < 5.5 else Vector3.ZERO)
				face = 0.0 if ph < 3.5 else PI
			2:  # jog
				target = Vector3(4.0, 0, 0)
			3:  # defensive slide left/right, facing the camera
				target = Vector3(3.6 * signf(sin(t * 1.6)), 0, 0)
				face = PI * 0.5
				cmds[i].crouch = 0.5
				cmds[i].stance_w = 0.12
			4:  # backpedal
				target = Vector3(2.8, 0, 0)
				face = PI
			5:  # idle, turning on the spot
				face = t * 1.2
		vel[i] = MathX.approach_v(vel[i], target, 14.0 * dt)
		pos[i] += vel[i] * dt
		if pos[i].x > 7.5:
			pos[i].x = -7.5
			bodies[i].place(pos[i], yaw[i])
		yaw[i] = MathX.turn_toward(yaw[i], face, 9.0 * dt)
		bodies[i].solve(pos[i], vel[i], yaw[i], cmds[i], dt)
	rig.snapshot()
	frame += 1


func _process(_dt: float) -> void:
	rig.draw(1.0)
	cam.position.x = pos[1].x * 0.3
	if focus >= 0:
		cam.position = pos[focus] + Vector3(0.6, 1.3, 4.6)
		cam.look_at(pos[focus] + Vector3(0, 1.0, 0))
	if shots_dir != "" and frame % shot_every == 0 and frame > 0:
		await RenderingServer.frame_post_draw
		get_viewport().get_texture().get_image().save_png("%s/f%04d.png" % [shots_dir, frame])
	if shots_dir != "" and frame > 400:
		get_tree().quit()
