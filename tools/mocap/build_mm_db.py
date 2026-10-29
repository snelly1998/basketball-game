"""Motion matching database: real locomotion capture in the stick figure's
body frame, plus the features the game searches it by.

    python tools/mocap/build_mm_db.py PATH_TO_100STYLE CMU_DIR [OUT]

PATH_TO_100STYLE is the unzipped 100STYLE dataset (Mason et al. 2022,
CC BY 4.0, https://zenodo.org/records/8127870); only its Neutral style is
used. CMU_DIR holds the CMU clips in CMU_CLIPS (the game's own
assets/mocap/cmu has some of them), for the jogs, runs, cuts and stops that
100STYLE's small capture room has no space for. Writes assets/mocap/mm_db.bin (the default OUT),
read by scripts/mocap/motion_matcher.gd.

Each frame is the 18 stick joints relative to the "root" (the pelvis over the
floor, smoothed) and turned to the way the hips face (+Z forward, +X toward
the right hip), at 30 fps. The features say what a frame is doing: where the
root goes and faces 1/3, 2/3 and 1 s later, where the feet are and how they
move, and how the hips move. Mirror images are made by the game.
"""
import csv, json, os, struct, sys, zlib
import numpy as np

HERE = os.path.dirname(os.path.abspath(__file__))
REPO = os.path.normpath(os.path.join(HERE, "..", ".."))

JOINTS = ["pelvis", "chest", "neck", "head", "shoulder_l", "elbow_l", "hand_l", "shoulder_r",
          "elbow_r", "hand_r", "hip_l", "knee_l", "ankle_l", "hip_r", "knee_r", "ankle_r",
          "toe_l", "toe_r"]   # same order as MotionLib.JOINTS
LEG = 0.9          # hip to ankle, as MotionLib.LEG
FPS = 60
OUT_STEP = 2       # stored at 30 fps
TRAJ = [20, 40, 60]   # trajectory samples, frames at 60 fps

STYLE_MAP = {"pelvis": "Hips", "chest": "Chest4", "head": "Head",
             "shoulder_l": "LeftShoulder", "elbow_l": "LeftElbow", "hand_l": "LeftWrist",
             "shoulder_r": "RightShoulder", "elbow_r": "RightElbow", "hand_r": "RightWrist",
             "hip_l": "LeftHip", "knee_l": "LeftKnee", "ankle_l": "LeftAnkle", "toe_l": "LeftToe",
             "hip_r": "RightHip", "knee_r": "RightKnee", "ankle_r": "RightAnkle", "toe_r": "RightToe"}
CMU_MAP = {"pelvis": "Hips", "chest": "Spine1", "head": "Head",
           "shoulder_l": "LeftArm", "elbow_l": "LeftForeArm", "hand_l": "LeftHand",
           "shoulder_r": "RightArm", "elbow_r": "RightForeArm", "hand_r": "RightHand",
           "hip_l": "LeftUpLeg", "knee_l": "LeftLeg", "ankle_l": "LeftFoot", "toe_l": "LeftToeBase",
           "hip_r": "RightUpLeg", "knee_r": "RightLeg", "ankle_r": "RightFoot", "toe_r": "RightToeBase"}
# 100STYLE Neutral: forward / backward / sideways walks and runs, standing,
# and the transitions take (starts, stops, turns between them)
STYLE_CLIPS = ["ID", "FW", "FR", "BW", "BR", "SW", "SR", "TR1"]
# CMU (any use, credit asked): subject 16's jogs and runs with veers,
# 90-degree cuts and sudden stops, subject 35's jogs, subject 9's runs,
# subject 38 running a circle. They come from
# https://raw.githubusercontent.com/una-dinosauria/cmu-mocap/master/data/SSS/SS_NN.bvh
FREE, BALL, DEF = 1, 2, 4     # which players may use a take: off the ball, with it, guarding it
CMU_CLIPS = ["16_08", "16_35", "16_36", "16_37", "16_38", "16_39", "16_40", "16_41", "16_42",
             "16_43", "16_44", "16_45", "16_46", "16_48", "16_49", "16_50", "16_51", "16_52",
             "16_53", "16_54", "16_55", "16_56", "16_57", "35_17", "35_22", "09_01", "09_02",
             "09_03", "38_03", "08_01"]
# with the ball: CMU subject 6 (forward, backward, sideways dribbles, 90-degree
# turns, the low dribble) and subject 102 (a basketball player: dribbling
# turns, drives, evasive walks, feints, pivots); SkillMimic dribble runs and
# turns (assets/mocap/skillmimic, Apache 2.0)
BALL_CMU = ["06_02", "06_03", "06_04", "06_05", "06_06", "06_07", "06_08", "06_09", "06_10",
            "06_11", "06_12", "06_13", "102_01", "102_02", "102_03", "102_04", "102_06", "102_07",
            "102_08", "102_13", "102_14", "102_16", "102_17", "102_18", "102_19", "102_29",
            "102_30", "102_31", "102_32", "102_33"]
BALL_SM = ["back", "lrun", "rrun", "run_pick2run_3", "run_run_3", "run_run2_3", "legturn",
           "rturn2lhand", "lleg_style1", "lleg_style2"]
# guarding the ball: subject 102's defensive slides, stops and zig-zags
DEF_CMU = ["102_22", "102_23", "102_24", "102_25", "102_26", "102_27", "102_28"]
HAND_GAP = 0.08    # m: the dribbling hand rides at least this much lower on average


def read_bvh(path):
    txt = open(path).read().split()
    joints = []      # (name, parent, offset, channels)
    stack, i, ch = [], 0, 0
    while True:
        t = txt[i]
        if t in ("ROOT", "JOINT"):
            joints.append([txt[i + 1], stack[-1] if stack else -1, None, [], 0])
            i += 2
        elif t == "End":
            joints.append(["_end", stack[-1], None, [], 0])
            i += 2
        elif t == "{":
            stack.append(len(joints) - 1)
            i += 1
        elif t == "}":
            stack.pop()
            i += 1
        elif t == "OFFSET":
            joints[stack[-1]][2] = np.array([float(x) for x in txt[i + 1:i + 4]])
            i += 4
        elif t == "CHANNELS":
            n = int(txt[i + 1])
            joints[stack[-1]][3] = txt[i + 2:i + 2 + n]
            joints[stack[-1]][4] = ch
            ch += n
            i += 2 + n
        elif t == "MOTION":
            break
        else:
            i += 1
    nf = int(txt[i + 2])
    ft = float(txt[i + 5])
    data = np.array(txt[i + 6:i + 6 + nf * ch], dtype=np.float64).reshape(nf, ch)
    return joints, data, ft


def rot(axis, deg):
    a = np.radians(deg)
    c, s = np.cos(a), np.sin(a)
    n = len(a)
    m = np.zeros((n, 3, 3))
    if axis == "X":
        m[:, 0, 0] = 1; m[:, 1, 1] = c; m[:, 1, 2] = -s; m[:, 2, 1] = s; m[:, 2, 2] = c
    elif axis == "Y":
        m[:, 1, 1] = 1; m[:, 0, 0] = c; m[:, 0, 2] = s; m[:, 2, 0] = -s; m[:, 2, 2] = c
    else:
        m[:, 2, 2] = 1; m[:, 0, 0] = c; m[:, 0, 1] = -s; m[:, 1, 0] = s; m[:, 1, 1] = c
    return m


def fk(joints, data):
    n = len(data)
    gp, gr = [], []
    for name, parent, off, chans, c0 in joints:
        r = np.tile(np.eye(3), (n, 1, 1))
        pos = np.tile(off, (n, 1))
        for k, cn in enumerate(chans):
            v = data[:, c0 + k]
            if cn.endswith("position"):
                pos[:, "XYZ".index(cn[0])] += v
            else:
                r = r @ rot(cn[0], v)
        if parent < 0:
            gp.append(pos)
            gr.append(r)
        else:
            gp.append(gp[parent] + np.einsum("nij,nj->ni", gr[parent], pos))
            gr.append(gr[parent] @ r)
    return {joints[k][0]: gp[k] for k in range(len(joints))}


def from_points(path):
    """SkillMimic clips converted by tools/pose/skillmimic_to_json.py (metres, y up, 60 fps)."""
    d = json.load(open(path))
    step = max(1, int(round(d["fps"] / FPS)))
    p = np.array([[fr[j] for j in JOINTS] for fr in d["frames"]], np.float64)[::step]
    p[:, 0] = (p[:, JOINTS.index("hip_l")] + p[:, JOINTS.index("hip_r")]) * 0.5
    ch, hd = JOINTS.index("chest"), JOINTS.index("head")
    p[:, 2] = p[:, ch] + (p[:, hd] - p[:, ch]) * 0.45
    return p


def to_stick(path, jmap, t0=0, t1=None):
    joints, data, ft = read_bvh(path)
    data = data[t0:t1]
    wp = fk(joints, data)
    step = max(1, int(round(1.0 / ft / FPS)))
    p = np.stack([wp[jmap[j]] if j in jmap else np.zeros((len(data), 3)) for j in JOINTS], 1)[::step]
    p[:, 0] = (p[:, JOINTS.index("hip_l")] + p[:, JOINTS.index("hip_r")]) * 0.5
    ch, hd = JOINTS.index("chest"), JOINTS.index("head")
    p[:, 2] = p[:, ch] + (p[:, hd] - p[:, ch]) * 0.45
    return p


def gauss(x, sigma):
    r = int(sigma * 3)
    k = np.exp(-0.5 * (np.arange(-r, r + 1) / sigma) ** 2)
    k /= k.sum()
    pad = np.concatenate([np.repeat(x[:1], r, 0), x, np.repeat(x[-1:], r, 0)], 0)
    return np.stack([np.convolve(pad[:, d], k, "valid") for d in range(x.shape[1])], 1)


def J(n):
    return JOINTS.index(n)


def gait_phase(contact):
    """Gait phase per frame from the foot landings: whole numbers at a left
    landing, halves at a right one (as MotionLib._phase), and cycles a second."""
    n = len(contact)
    ev = []
    for side in range(2):
        c = contact[:, side] > 0.5
        for i in range(1, n):
            if c[i] and not c[i - 1]:
                ev.append((i, side))
    ev.sort()
    if len(ev) < 2:
        return np.zeros(n, np.float32), np.zeros(n, np.float32)
    xs, vs = [], []
    v = 0.0 if ev[0][1] == 0 else 0.5
    for k, (i, side) in enumerate(ev):
        if k > 0:
            v += 0.5 if side != ev[k - 1][1] else 1.0
        xs.append(i)
        vs.append(v)
    xs, vs = np.array(xs, float), np.array(vs)
    ph = np.interp(np.arange(n), xs, vs)
    # carry on at the nearest step's rate before the first and after the last landing
    r0 = (vs[1] - vs[0]) / max(xs[1] - xs[0], 1)
    r1 = (vs[-1] - vs[-2]) / max(xs[-1] - xs[-2], 1)
    ph[: int(xs[0])] = vs[0] - (xs[0] - np.arange(int(xs[0]))) * r0
    ph[int(xs[-1]):] = vs[-1] + (np.arange(int(xs[-1]), n) - xs[-1]) * r1
    hz = np.gradient(ph) * FPS
    return np.mod(ph, 1.0).astype(np.float32), np.clip(hz, 0.0, 3.5).astype(np.float32)


def ball_hand(poses):
    """Which hand bounces the ball around each frame: -1 left, +1 right, 0
    neither (the dribbling hand rides lower than the other one)."""
    n = len(poses)
    k = np.ones(min(61, n | 1)) / min(61, n | 1)
    yl = np.convolve(poses[:, J("hand_l"), 1], k, "same")
    yr = np.convolve(poses[:, J("hand_r"), 1], k, "same")
    h = np.where(yr < yl, 1.0, -1.0)
    h[np.abs(yr - yl) < HAND_GAP] = 0.0
    return h


def process(p, with_ball=False):
    """World positions (n, 18, 3), y up -> local poses, contacts, features at 60 fps."""
    ank = np.minimum(p[:, J("ankle_l"), 1], p[:, J("ankle_r"), 1])
    p = p.copy()
    p[:, :, 1] -= np.percentile(ank, 2)
    leg = np.mean([np.linalg.norm(p[:, J("hip" + s)] - p[:, J("knee" + s)], axis=1)
                   + np.linalg.norm(p[:, J("knee" + s)] - p[:, J("ankle" + s)], axis=1) for s in ("_l", "_r")])
    p *= LEG / leg
    n = len(p)
    root = gauss(p[:, 0] * [1, 0, 1], 6.0)
    across = (p[:, J("hip_r")] - p[:, J("hip_l")]) + 0.5 * (p[:, J("shoulder_r")] - p[:, J("shoulder_l")])
    fwd = np.stack([across[:, 2], np.zeros(n), -across[:, 0]], 1)      # UP x across
    fwd = gauss(fwd / np.linalg.norm(fwd, axis=1, keepdims=True), 6.0)
    fwd /= np.linalg.norm(fwd, axis=1, keepdims=True)
    right = np.stack([-fwd[:, 2], np.zeros(n), fwd[:, 0]], 1)

    def local(v, i):     # world vectors (.., 3) into frame i
        return np.stack([np.einsum("...j,j->...", v, right[i]), v[..., 1], np.einsum("...j,j->...", v, fwd[i])], -1)

    rel = p - root[:, None, :] * [1, 0, 1]
    poses = np.stack([np.einsum("njk,nk->nj", rel, right), p[:, :, 1], np.einsum("njk,nk->nj", rel, fwd)], -1)
    assert np.mean(poses[:, J("hip_l"), 0] < poses[:, J("hip_r"), 0]) > 0.95
    # feet on the floor: low and not moving over the ground (as MotionLib)
    contact = np.zeros((n, 2), np.float32)
    floor_a = np.percentile(np.minimum(p[:, J("ankle_l"), 1], p[:, J("ankle_r"), 1]), 2)
    floor_t = np.percentile(np.minimum(p[:, J("toe_l"), 1], p[:, J("toe_r"), 1]), 2)
    vel = np.gradient(p, axis=0) * FPS
    for side, s in enumerate(("_l", "_r")):
        for part, fl, tol in (("ankle", floor_a, 0.06), ("toe", floor_t, 0.04)):
            k = J(part + s)
            hs = np.linalg.norm(vel[:, k] * [1, 0, 1], axis=1)
            contact[:, side] = np.maximum(contact[:, side], (p[:, k, 1] < fl + tol) & (hs < 1.2))
    # features. Short takes (CMU runs last about a second, the capture room
    # is small) carry on past their end at their last speed and heading.
    last = n - 4
    end_v = (root[last] - root[last - 10]) / 10.0
    def root_at(i):
        return root[i] if i <= last else root[last] + end_v * (i - last)
    feats = []
    for i in range(last):
        f = []
        for k in TRAJ:
            d = local(root_at(i + k) - root[i], i)
            f += [d[0], d[2]]
        for k in TRAJ:
            d = local(fwd[min(i + k, last)], i)
            f += [d[0], d[2]]
        for s in ("ankle_l", "ankle_r"):
            f += list(poses[i, J(s)])
        for s in ("ankle_l", "ankle_r"):
            f += list(local(vel[i, J(s)], i))
        f += list(local(vel[i, 0], i))
        feats.append(f)
    feats = np.array(feats, np.float32)
    hand = ball_hand(poses[:last]) if with_ball else np.zeros(last)
    feats = np.concatenate([feats, hand[:, None].astype(np.float32)], 1)
    ph, hz = gait_phase(contact[:last])
    return poses[:last], contact[:last], feats, np.stack([ph, hz], 1)


def main():
    style = sys.argv[1]
    cmu = sys.argv[2]
    out = sys.argv[3] if len(sys.argv) > 3 else os.path.join(REPO, "assets/mocap/mm_db.bin")
    cuts = {}
    with open(os.path.join(style, "Frame_Cuts.csv")) as f:
        for row in csv.DictReader(f):
            cuts[row["STYLE_NAME"]] = row
    sources = []    # name, loader, tags
    for c in STYLE_CLIPS:
        t0, t1 = int(cuts["Neutral"][c + "_START"]), int(cuts["Neutral"][c + "_STOP"])
        path = os.path.join(style, "Neutral", "Neutral_%s.bvh" % c)
        sources.append(("100style:Neutral_" + c, lambda path=path, t0=t0, t1=t1: to_stick(path, STYLE_MAP, t0, t1), FREE | BALL | DEF))
    for c in CMU_CLIPS:
        path = os.path.join(cmu, c + ".bvh")
        sources.append(("cmu:" + c, lambda path=path: to_stick(path, CMU_MAP), FREE | BALL | DEF))
    for c in BALL_CMU:
        path = os.path.join(cmu, c + ".bvh")
        sources.append(("cmu:" + c, lambda path=path: to_stick(path, CMU_MAP), BALL))
    for c in BALL_SM:
        path = os.path.join(REPO, "assets/mocap/skillmimic", c + ".json")
        sources.append(("sm:" + c, lambda path=path: from_points(path), BALL))
    for c in DEF_CMU:
        path = os.path.join(cmu, c + ".bvh")
        sources.append(("cmu:" + c, lambda path=path: to_stick(path, CMU_MAP), DEF))
    P, C, F, PH, clips = [], [], [], [], []
    at = 0
    for name, loader, tags in sources:
        poses, contact, feats, ph = process(loader(), tags == BALL)
        poses, contact, feats, ph = poses[::OUT_STEP], contact[::OUT_STEP], feats[::OUT_STEP], ph[::OUT_STEP]
        speed = np.median(np.linalg.norm(feats[:, 24:27] * [1, 0, 1], axis=1))
        clips.append({"name": name, "start": at, "end": at + len(poses), "tags": tags})
        print("%-22s %5d frames  %4.1f s  hip %.2f m/s  steps %.2f Hz  hand %+.2f" % (name, len(poses), len(poses) / 30,
              speed, np.median(ph[:, 1]), np.mean(feats[:, 27])))
        at += len(poses)
        P.append(poses)
        C.append(contact)
        F.append(feats)
        PH.append(ph)
    P = np.concatenate(P).astype(np.float32)
    C = np.concatenate(C).astype(np.float32)
    F = np.concatenate(F).astype(np.float32)
    PH = np.concatenate(PH).astype(np.float32)
    head = {"version": 2, "fps": FPS // OUT_STEP, "joints": JOINTS, "frames": len(P), "dims": F.shape[1],
            "traj": [t / FPS for t in TRAJ], "clips": clips,
            "credit": "100STYLE (Mason, Starke, Komura 2022, CC BY 4.0), the CMU Graphics Lab Motion Capture Database, SkillMimic BallPlay (Apache 2.0)"}
    body = np.concatenate([P.reshape(-1), C.reshape(-1), F.reshape(-1), PH.reshape(-1)]).tobytes()
    hj = json.dumps(head).encode()
    z = zlib.compress(body, 9)
    with open(out, "wb") as f:
        f.write(b"MMDB")
        f.write(struct.pack("<III", len(hj), len(body), len(z)))
        f.write(hj)
        f.write(z)
    print("%d frames, %.1f min, %.1f MB -> %s" % (len(P), len(P) / 30 / 60, (len(hj) + len(z)) / 1e6, out))


if __name__ == "__main__":
    main()
