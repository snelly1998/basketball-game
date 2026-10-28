# Moves from video

`layup.json` and `dunk.json` were made from video of a real player with an
open pose tracker, because the CMU database has no layups or dunks.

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

## Dribble moves (share-alike)

`crossover.json`, `between_legs.json` and `hesitation.json` come from
"Basketball-Basic Types of Dribbling.webm" on Wikimedia Commons
(https://commons.wikimedia.org/wiki/File:Basketball-Basic_Types_of_Dribbling.webm),
by Emmanuel Martinez and Law Murray (en:User:mart570), licensed CC BY-SA 3.0
(https://creativecommons.org/licenses/by-sa/3.0/). These three files are
adapted from that video (tracked, smoothed and refitted to the stick figure)
and are themselves released under CC BY-SA 3.0. Credit the video in the
game's credits. The share-alike licence covers these three animation files,
not the rest of the game.

- Video times: crossover 23.4-24.2 s (front on, `--fwd=0,1 --depthk=0.6`),
  between the legs 27.3-28.2 s (side on, `--fwd=-1,0 --depthk=0.6`),
  hesitation 19.9-20.7 s (all `--lift2d`). `tools/pose/trim.py` cuts the
  window out of the tracked video first.
- `--fwd` fixes the facing when the hips can't give it; `--depthk` pulls in
  the depth toward the camera, the least certain direction.
- In game (`stick_figure.gd`, `_dribble_move`): the clip takes over the body
  and legs for the move, timed to the hand switch (crossover, between the
  legs) or the stop and burst (hesitation), mirrored when the ball starts in
  the left hand. The ball and the dribbling hand stay the game's.
