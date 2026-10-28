# overlay the 2D landmarks on the video, and draw the 3D (world) skeleton from the side and front
import sys, json, cv2, numpy as np
src, js, out = sys.argv[1], sys.argv[2], sys.argv[3]
d = json.load(open(js))
E = [(11,12),(11,13),(13,15),(12,14),(14,16),(11,23),(12,24),(23,24),(23,25),(25,27),(27,31),(24,26),(26,28),(28,32),(0,11),(0,12)]
cap = cv2.VideoCapture(src)
vw = cv2.VideoWriter(out, cv2.VideoWriter_fourcc(*"mp4v"), d["fps"], (1280+720, 720))
i = 0
while True:
    ok, img = cap.read()
    if not ok: break
    img = cv2.resize(img, (1280, 720))
    f = d["frames"][i] if i < len(d["frames"]) else None
    panel = np.full((720, 720, 3), 30, np.uint8)
    if f:
        P = [(int(x*1280), int(y*720)) for x,y,z,v in f["img"]]
        for a,b in E: cv2.line(img, P[a], P[b], (0,255,255), 3)
        W = np.array(f["world"])
        for k, (ax, ox) in enumerate([(2, 180), (0, 540)]):   # side (z) and front (x)
            Q = [(int(ox + p[ax]*250), int(360 + p[1]*250)) for p in W]
            for a,b in E: cv2.line(panel, Q[a], Q[b], (120,200,255) if k==0 else (255,200,120), 3)
        cv2.putText(panel, "side            front", (100, 60), cv2.FONT_HERSHEY_SIMPLEX, 1, (220,220,220), 2)
    vw.write(np.hstack([img, panel]))
    i += 1
vw.release()
