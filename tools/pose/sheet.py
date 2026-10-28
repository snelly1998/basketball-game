# draw a one-shot's poses from the side and the front, every few frames
import sys, json, cv2, numpy as np
d = json.load(open(sys.argv[1])); step = int(sys.argv[3])
E = [("pelvis","chest"),("chest","head"),("chest","shoulder_l"),("shoulder_l","elbow_l"),("elbow_l","hand_l"),
     ("chest","shoulder_r"),("shoulder_r","elbow_r"),("elbow_r","hand_r"),("pelvis","hip_l"),("hip_l","knee_l"),
     ("knee_l","ankle_l"),("ankle_l","toe_l"),("pelvis","hip_r"),("hip_r","knee_r"),("knee_r","ankle_r"),("ankle_r","toe_r")]
fr = list(range(0, len(d["poses"]), step)); cols = 8; rows = (len(fr) + cols - 1) // cols
img = np.full((rows * 2 * 220, cols * 160, 3), 25, np.uint8)
for n, i in enumerate(fr):
    p = d["poses"][i]; ox = (n % cols) * 160 + 80; oy = (n // cols) * 440
    for v, (ax, base) in enumerate([(2, oy + 200), (0, oy + 420)]):
        for a, b in E:
            pa, pb = p[a], p[b]
            col = (90, 90, 255) if a.endswith("_r") or b.endswith("_r") else (255, 200, 90)
            cv2.line(img, (int(ox + pa[ax] * 80), int(base - pa[1] * 80)), (int(ox + pb[ax] * 80), int(base - pb[1] * 80)), col, 2)
    tag = "T" if abs(i - d["takeoff"]) < step / 2 else ("L" if abs(i - d["land"]) < step / 2 else "")
    cv2.putText(img, "%d%s" % (i, tag), (ox - 70, oy + 20), cv2.FONT_HERSHEY_SIMPLEX, 0.5, (220, 220, 220), 1)
cv2.imwrite(sys.argv[2], img)
