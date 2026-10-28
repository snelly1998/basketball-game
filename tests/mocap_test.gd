extends SceneTree
## Checks the BVH reader and the clip fitting on a small hand-written clip:
## a figure facing +Z, then the same figure turned 90 degrees, should give
## the same body-frame pose.
## godot --headless --path . -s tests/mocap_test.gd

const Bvh = preload("res://scripts/mocap/bvh.gd")
const Clip = preload("res://scripts/mocap/clip.gd")

const TEXT := """HIERARCHY
ROOT Hips
{
	OFFSET 0 0 0
	CHANNELS 6 Xposition Yposition Zposition Zrotation Xrotation Yrotation
	JOINT LeftUpLeg
	{
		OFFSET 2 0 0
		CHANNELS 3 Zrotation Xrotation Yrotation
		JOINT LeftLeg
		{
			OFFSET 0 -10 0
			CHANNELS 3 Zrotation Xrotation Yrotation
			JOINT LeftFoot
			{
				OFFSET 0 -10 0
				CHANNELS 3 Zrotation Xrotation Yrotation
				End Site
				{
					OFFSET 0 0 2
				}
			}
		}
	}
	JOINT RightUpLeg
	{
		OFFSET -2 0 0
		CHANNELS 3 Zrotation Xrotation Yrotation
		JOINT RightLeg
		{
			OFFSET 0 -10 0
			CHANNELS 3 Zrotation Xrotation Yrotation
			JOINT RightFoot
			{
				OFFSET 0 -10 0
				CHANNELS 3 Zrotation Xrotation Yrotation
			}
		}
	}
}
MOTION
Frames: 2
Frame Time: 0.008333
0 20 0 0 0 0  0 30 0  0 -40 0  0 0 0  0 0 0  0 0 0  0 0 0
5 20 5 0 0 90  0 30 0  0 -40 0  0 0 0  0 0 0  0 0 0  0 0 0
"""


func _initialize() -> void:
	var b = Bvh.new()
	var ok: bool = b.parse(TEXT)
	print("parsed %s: %d joints, %d frames, %.0f fps" % [ok, b.joints.size(), b.frame_count(), 1.0 / b.frame_time])
	var c = Clip.from_bvh(b, "test")
	var a: Dictionary = c.poses[0]
	var r: Dictionary = c.poses[1]
	var worst := 0.0
	for k in a:
		worst = maxf(worst, (a[k] - r[k]).length())
	print("pelvis height %.2f (want 0.98)" % a["pelvis"].y)
	print("left knee %s, right knee %s" % [str(a["knee_l"]), str(a["knee_r"])])
	print("left hip on the -X side: %s" % (a["hip_l"].x < 0.0))
	print("turned 90 degrees: largest body-frame difference %.4f m" % worst)
	print("missing joints: %s" % ", ".join(c.missing))
	quit()

