# cut a window out of a MediaPipe JSON, filling frames with no pose from the nearest one
import sys, json
src, out, a, b = sys.argv[1], sys.argv[2], int(sys.argv[3]), int(sys.argv[4])
d = json.load(open(src))
fr = d["frames"][a:b + 1]
last = next(f for f in fr if f)
for i, f in enumerate(fr):
    if f: last = f
    else: fr[i] = last
d["frames"] = fr
json.dump(d, open(out, "w"))
print(out, len(fr), "frames")
