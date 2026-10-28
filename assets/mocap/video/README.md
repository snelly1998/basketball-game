# Moves from video

`dunk.json` was made from video of a real player with an open pose tracker,
because no motion capture with a dunk has been found yet. (The layup that
used to be here is replaced by SkillMimic motion capture.)

- Footage: supplementary videos S3 (one-leg layup) and S5 (two-foot dunk) of
  Erčulj F, Štrumbelj E (2015) "Basketball Shot Types and Shot Success in
  Different Levels of Competitive Basketball", PLOS ONE 10(6): e0128885,
  https://doi.org/10.1371/journal.pone.0128885, licensed CC BY 4.0
  (https://creativecommons.org/licenses/by/4.0/). Credit them in the game's
  credits.
- Tracker: Google MediaPipe Pose Landmarker (heavy), Apache 2.0.
- Pipeline: `tools/pose/extract.py` (video to 3D landmarks),
  `tools/pose/to_oneshot.py VIDEO.json OUT.json start takeoff land end`
  (video frame numbers; smooths, fixes bone lengths, fits to the stick
  figure, puts a ballistic arc between takeoff and landing),
  `tools/pose/viz.py` and `sheet.py` to check the result.
- Layup: frames 58, 75, 97, 102 of S3. Dunk: frames 30, 43, 61, 68 of S5, both
  with `--lift2d` (depth from the 2D track and fixed bone lengths, which is
  much sharper than the tracker's own depth).
- Other videos in the set: S1 above-head shot, S2 and S7 hooks, S4 tip-in,
  S6 two-foot layup, S8 layup past a defender, S9 jumper after a dribble.


## Dribble moves

The crossover, between the legs and hesitation are not made from video
poses: played straight, the tracked poses folded the spine and bent knees the
wrong way. Instead `DRIBBLE_KEYS` in `scripts/stick_figure.gd` keys a weight
shift, sink, lean and one step per move, layered on the dribbling motion
capture, with timings and stances read off real players (the Commons
dribbling demo and Pexels clips). No video data ships for them.

- `tools/pose/to_oneshot.py` has `--fwd=x,z` (a fixed facing when the hips
  can't give it) and `--depthk=K` (pull in the depth toward the camera), and
  `tools/pose/trim.py` cuts a window out of a tracked video, for future clips.
