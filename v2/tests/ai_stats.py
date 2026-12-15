#!/usr/bin/env python3
"""Average tests/ai_stats.gd over seeds, scaled to one 48-minute game for both teams.
   python3 tests/ai_stats.py --seeds 1-8 [--minutes 3] [--zone] [--godot godot]"""
import argparse, json, subprocess, concurrent.futures as cf, os

ap = argparse.ArgumentParser()
ap.add_argument("--seeds", default="1-8")
ap.add_argument("--minutes", default="3")
ap.add_argument("--zone", action="store_true")
ap.add_argument("--godot", default="godot")
ap.add_argument("--jobs", type=int, default=os.cpu_count() or 4)
a = ap.parse_args()
lo, hi = (a.seeds.split("-") + [a.seeds])[:2]
seeds = range(int(lo), int(hi) + 1)
here = os.path.dirname(os.path.abspath(__file__))

def run(seed):
    cmd = [a.godot, "--headless", "--path", os.path.dirname(here), "-s", "tests/ai_stats.gd", "--",
           f"--seed={seed}", f"--minutes={a.minutes}"] + (["--zone"] if a.zone else [])
    out = subprocess.run(cmd, capture_output=True, text=True, timeout=900).stdout
    for line in out.splitlines():
        if line.startswith("AISTATS "):
            return json.loads(line[8:])
    raise SystemExit(f"seed {seed}: no result\n{out[-2000:]}")

with cf.ThreadPoolExecutor(a.jobs) as ex:
    runs = list(ex.map(run, seeds))
tot = {}
for r in runs:
    for k, v in r.items():
        if isinstance(v, (int, float)):
            tot[k] = tot.get(k, 0) + v
g = tot["game_min"] / 48.0  # number of 48-minute games played
per2 = lambda k: tot[k] / g / 2.0  # per team per 48
fga = max(tot["fga"], 1)
print(f"seeds {list(seeds)}  scores {[r['score'] for r in runs]}")
print(f"per team per 48 min (NBA ~): possessions {per2('poss'):.0f} (~100)  FGA {per2('fga'):.0f} (~88)  "
      f"FTA {per2('fta'):.0f} (~22)  TO {per2('to'):.1f} (~14)  points {per2('pts'):.0f} (~114)")
print(f"FG% {tot['fgm']/fga:.1%} (~47%)  pts/poss {tot['pts']/max(tot['poss'],1):.2f} (~1.14)")
print("shot mix (NBA ~ rim 32%, short 14%, mid 12%, corner3 10%, above3 30%):")
for z in ["rim", "short", "mid", "corner3", "above3"]:
    n = tot["fga_" + z]
    print(f"   {z:8s} {n/fga:5.1%} of FGA   FG% {tot['fgm_'+z]/max(n,1):5.1%}")
print("shot kinds: " + "  ".join(f"{k[5:]} {v/fga:.0%}" for k, v in sorted(tot.items()) if k.startswith("kind_")))
print("why the CPU shot: " + "  ".join(f"{k[4:]} {v}" for k, v in sorted(tot.items()) if k.startswith("why_")))
print(f"avg contest at release {tot['shot_contest']/fga:.2f}  open {tot['open_shots']/fga:.0%}  heavily contested {tot['heavily_contested']/fga:.0%}")
print(f"seconds into possession at shot {tot['shot_poss_t']/fga:.1f} (~14)  passes before shot {tot['passes']/fga:.1f} (~2.5)  fast-break FGA {tot['fast_break_fga']/fga:.0%} (~13%)")
print(f"OREB% {tot['oreb']/max(tot['miss_reb'],1):.0%} (~25%)  shot clock violations/48 {per2('shot_clock_viol'):.1f}")
print(f"TO causes /team/48: oob ball {per2('to_oob_ball'):.1f}  oob step {per2('to_oob_step'):.1f}  pass steal {per2('to_pass_steal'):.1f}  "
      f"strip/poke {per2('to_strip'):.1f}  dribble off body {per2('to_body'):.1f}  violations {per2('to_viol'):.1f}")
print("ball out of bounds after: " + "  ".join(f"{k[9:]} {v}" for k, v in sorted(tot.items()) if k.startswith("oob_from_")))
ss = max(tot["spacing_samples"], 1)
print(f"half-court spacing: nearest teammate {tot['mate_gap']/ss:.1f} m (~4.5)  teammate pairs within 2.8 m {tot['crowd_pairs']/ss:.2f} (~0.2)  "
      f"offense in paint {tot['paint_off']/ss:.2f} (~0.8)  on-ball defender gap {tot['onball_gap']/max(tot['onball_samples'],1):.2f} m")
