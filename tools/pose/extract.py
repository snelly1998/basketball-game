# video -> per-frame MediaPipe pose (image + world landmarks), as JSON
import sys, json, cv2, mediapipe as mp
from mediapipe.tasks import python as mpt
from mediapipe.tasks.python import vision
src, out, model = sys.argv[1], sys.argv[2], sys.argv[3]
opts = vision.PoseLandmarkerOptions(
    base_options=mpt.BaseOptions(model_asset_path=model),
    running_mode=vision.RunningMode.VIDEO, num_poses=1,
    min_pose_detection_confidence=0.3, min_tracking_confidence=0.3)
lm = vision.PoseLandmarker.create_from_options(opts)
cap = cv2.VideoCapture(src)
fps = cap.get(cv2.CAP_PROP_FPS)
W = int(cap.get(cv2.CAP_PROP_FRAME_WIDTH)); H = int(cap.get(cv2.CAP_PROP_FRAME_HEIGHT))
frames = []
i = 0
while True:
    ok, img = cap.read()
    if not ok:
        break
    rgb = cv2.cvtColor(img, cv2.COLOR_BGR2RGB)
    r = lm.detect_for_video(mp.Image(image_format=mp.ImageFormat.SRGB, data=rgb), int(i * 1000 / fps))
    if r.pose_landmarks:
        frames.append({"img": [[p.x, p.y, p.z, p.visibility] for p in r.pose_landmarks[0]],
                       "world": [[p.x, p.y, p.z] for p in r.pose_world_landmarks[0]]})
    else:
        frames.append(None)
    i += 1
json.dump({"fps": fps, "w": W, "h": H, "frames": frames}, open(out, "w"))
print(src, i, "frames", sum(1 for f in frames if f), "with pose", fps)
