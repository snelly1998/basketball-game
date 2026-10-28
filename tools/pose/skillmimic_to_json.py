"""SkillMimic BallPlay-M clips (.pt) to the game's joint format.

Writes assets/mocap/skillmimic/<name>.json: 60 fps world positions in metres,
y up, for the 18 stick-figure joints, plus the ball and the hand-ball
contact flag. scripts/mocap/clip.gd reads them like a BVH clip.

    python tools/pose/skillmimic_to_json.py DIR_WITH_PT_FILES OUT_DIR
"""
import glob, json, os, sys
import numpy as np
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from skillmimic_read import load

# body order from SkillMimic's mocap_humanoid.xml
J = {"pelvis": 0, "hip_l": 1, "knee_l": 2, "ankle_l": 3, "toe_l": 4, "hip_r": 5, "knee_r": 6,
     "ankle_r": 7, "toe_r": 8, "chest": 12, "neck": 13, "head": 14, "shoulder_l": 16,
     "elbow_l": 17, "hand_l": 18, "shoulder_r": 35, "elbow_r": 36, "hand_r": 37}


def y_up(p):
    # SkillMimic is z up; turn it to y up keeping it right-handed
    return [round(float(p[0]), 4), round(float(p[2]), 4), round(float(-p[1]), 4)]


def main(src, out):
    os.makedirs(out, exist_ok=True)
    for f in sorted(glob.glob(os.path.join(src, "*.pt"))):
        d = np.asarray(load(f))
        bp = d[:, 165:324].reshape(len(d), 53, 3)
        ball = d[:, 324:327]
        frames = []
        for i in range(len(d)):
            fr = {k: y_up(bp[i, v]) for k, v in J.items()}
            fr["ball"] = y_up(ball[i])
            fr["contact"] = int(d[i, 336] > 0.5)
            frames.append(fr)
        name = os.path.basename(f).split("__")[0]
        if os.path.basename(f).startswith("run__"):
            name = "run_" + os.path.basename(f).split("pickle_")[1].split(".")[0]
        if os.path.basename(f).startswith("turnlayup__"):
            name = "turnlayup_" + os.path.basename(f).split("__")[1][:6]
        with open(os.path.join(out, name + ".json"), "w") as fh:
            json.dump({"fps": 60, "source": "SkillMimic BallPlay-M " + os.path.basename(f), "frames": frames}, fh, separators=(",", ":"))
        print(name, len(frames))


if __name__ == "__main__":
    main(sys.argv[1], sys.argv[2])
