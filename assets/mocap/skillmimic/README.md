# SkillMimic BallPlay motion capture

These clips come from the BallPlay-M set released with SkillMimic
(https://github.com/wyhuai/SkillMimic): optical motion capture of a real
basketball player together with the ball, at 60 fps. The data is released
under the Apache License 2.0 (`LICENSE-Apache-2.0.txt`), which allows
commercial use. Credit it in the game's credits:

> Basketball motion capture from SkillMimic BallPlay-M (Wang et al.,
> "SkillMimic: Learning Basketball Interaction Skills from Demonstrations",
> CVPR 2025), Apache License 2.0.

Each JSON file holds per-frame world positions of the joints the game uses,
the ball's position and whether the hand is touching it, converted from the
dataset's `.pt` files by `tools/pose/skillmimic_to_json.py` (read with
`tools/pose/skillmimic_read.py`, numpy only).

| File | Used for |
| --- | --- |
| back | dribbling on the spot |
| run_pick2run_3, lrun | jogging dribble |
| run_run_3 | running dribble |
| shot_style1 | jump shot (also stepbacks, fades, hop shots) |
| layup | layup |
| shot_style2/3, legturn, lleg_style1/2, rrun, rturn2lhand, run_run2_3, turnlayup_034_01/02, pass, rebound | kept for later moves (between the legs, spin, turnaround finish), not used yet |
