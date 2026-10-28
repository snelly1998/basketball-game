# CMU motion capture clips

These BVH clips come from the CMU Graphics Lab Motion Capture Database
(http://mocap.cs.cmu.edu), via the BVH conversion at
https://github.com/una-dinosauria/cmu-mocap. CMU allows the data to be used
for any purpose, including commercial products, and asks for this credit:

> The data used in this project was obtained from mocap.cs.cmu.edu.
> The database was created with funding from NSF EIA-0196217.

| File | Subject | What the game uses it for |
| --- | --- | --- |
| 06_02-05 | 6, basketball | walking dribble (SkillMimic has none) |
| 08_01 | 8 | walk without the ball |
| 35_17, 35_22, 16_35 | 35 and 16 | jog without the ball |
| 09_01-03 | 9 | run without the ball |
| 102_05-07 | 102, basketball | sprint without the ball |
| 102_24, 102_25 | 102, basketball | defensive stance |
| 102_27, 102_28 | 102, basketball | defensive slides |

Dribbling on the spot, jogging and running with the ball, the jump shot and
the layup now come from SkillMimic basketball capture
(`../skillmimic/README.md`); the CMU clips they replaced were removed.

The game uses a looped stretch of one clip per speed; `tests/motion_lib_report.gd`
prints which clip and stretch each one comes from.
