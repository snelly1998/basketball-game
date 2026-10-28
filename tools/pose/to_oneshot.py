# MediaPipe JSON -> a one-shot motion (layup / dunk) for the game, in the
# stick figure's frame: 60 fps, legs fitted, flight from the takeoff and
# landing frames picked off the video (ballistic between them).
import sys, json, numpy as np
src, out, f0, ft, fl, f1 = sys.argv[1], sys.argv[2], *map(int, sys.argv[3:7])
d = json.load(open(src))
fps = d["fps"]
W = np.array([f["world"] for f in d["frames"]], float)          # (n, 33, 3)
W = W * np.array([1.0, -1.0, -1.0])                               # y up, still right-handed
n = len(W)
def gauss(a, sig):
    if sig <= 0: return a
    r = int(3 * sig) + 1
    k = np.exp(-0.5 * (np.arange(-r, r + 1) / sig) ** 2); k /= k.sum()
    p = np.concatenate([np.repeat(a[:1], r, 0), a, np.repeat(a[-1:], r, 0)])
    return np.apply_along_axis(lambda v: np.convolve(v, k, "valid"), 0, p)
W = gauss(W.reshape(n, -1), 0.9).reshape(n, 33, 3)
mid = lambda a, b: (W[:, a] + W[:, b]) * 0.5
J = {
    "pelvis": mid(23, 24), "head": mid(7, 8),
    "shoulder_l": W[:, 11], "elbow_l": W[:, 13], "hand_l": W[:, 15],
    "shoulder_r": W[:, 12], "elbow_r": W[:, 14], "hand_r": W[:, 16],
    "hip_l": W[:, 23], "knee_l": W[:, 25], "ankle_l": W[:, 27], "toe_l": W[:, 31],
    "hip_r": W[:, 24], "knee_r": W[:, 26], "ankle_r": W[:, 28], "toe_r": W[:, 32],
}
J["chest"] = mid(11, 12) * 0.92 + J["pelvis"] * 0.08
# constant bone lengths (depth noise stretches limbs), solved outward from the hips
chains = [("hip_l", "knee_l"), ("knee_l", "ankle_l"), ("ankle_l", "toe_l"), ("hip_r", "knee_r"),
          ("knee_r", "ankle_r"), ("ankle_r", "toe_r"), ("shoulder_l", "elbow_l"), ("elbow_l", "hand_l"),
          ("shoulder_r", "elbow_r"), ("elbow_r", "hand_r")]
for a, b in chains:
    v = J[b] - J[a]
    L = np.linalg.norm(v, axis=1)
    m = np.median(L)
    # keep both sides the same length too
    J[b] = J[a] + v / L[:, None] * m
for (a, b), (c, e) in [(("hip_l", "knee_l"), ("hip_r", "knee_r"))]:
    pass
# resample to 60 fps over [f0, f1]
t = np.arange(f0, f1 + 1e-6, fps / 60.0)
def rs(a):
    i = np.clip(np.floor(t).astype(int), 0, n - 2); k = (t - i)[:, None]
    return a[i] * (1 - k) + a[i + 1] * k
J = {k: rs(v) for k, v in J.items()}
m = len(t)
take = (ft - f0) * 60.0 / fps
land = (fl - f0) * 60.0 / fps
# leg length fitted to the game's clips
leg = np.mean(np.linalg.norm(J["hip_l"] - J["knee_l"], axis=1) + np.linalg.norm(J["knee_l"] - J["ankle_l"], axis=1))
k_fit = 0.9 / leg
# heading per frame from the hips, smoothed (the camera pans to follow him)
across = J["hip_r"] - J["hip_l"]; across[:, 1] = 0
fwd = np.cross(np.array([0.0, 1.0, 0.0]), across)
fwd = gauss(fwd / np.linalg.norm(fwd, axis=1)[:, None], 12.0)
fwd /= np.linalg.norm(fwd, axis=1)[:, None]
right = np.stack([-fwd[:, 2], np.zeros(m), fwd[:, 0]], 1)
# flight: lowest foot at the floor on the ground, a ballistic arc in the air
low = np.minimum(np.minimum(J["ankle_l"][:, 1], J["ankle_r"][:, 1]), np.minimum(J["toe_l"][:, 1], J["toe_r"][:, 1]) + 0.03)
T = (land - take) / 60.0
lift = np.zeros(m)
for i in range(m):
    if take < i < land:
        s = (i - take) / 60.0
        lift[i] = 9.81 * s * (T - s) / 2.0
poses = []
for i in range(m):
    p = {}
    for k, v in J.items():
        rel = (v[i] - J["pelvis"][i])
        y = (v[i][1] - low[i]) * k_fit + lift[i]
        p[k] = [float(rel @ right[i]) * k_fit, float(y), float(rel @ fwd[i]) * k_fit]
    p["pelvis"] = [(p["hip_l"][j] + p["hip_r"][j]) * 0.5 for j in range(3)]
    p["neck"] = [p["chest"][j] + (p["head"][j] - p["chest"][j]) * 0.45 for j in range(3)]
    poses.append(p)
if poses[0]["hip_l"][0] > poses[0]["hip_r"][0]:
    for p in poses:
        for k in p: p[k][0] = -p[k][0]
top = poses[int((take + land) * 0.5)]
hand = 1.0 if top["hand_r"][1] >= top["hand_l"][1] else -1.0
json.dump({"fps": 60, "takeoff": take, "land": land, "hand": hand, "lift": lift.tolist(), "poses": poses,
           "source": d.get("source", "")}, open(out, "w"))
print(out, m, "frames  takeoff", round(take, 1), "land", round(land, 1), "air %.2fs apex %.2fm" % (T, 9.81 * T * T / 8), "hand", hand,
      "pelvis h0 %.2f" % poses[0]["pelvis"][1])
