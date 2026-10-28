# CMU motion capture clips

These BVH clips come from the CMU Graphics Lab Motion Capture Database
(http://mocap.cs.cmu.edu), via the BVH conversion at
https://github.com/una-dinosauria/cmu-mocap. CMU allows the data to be used
for any purpose, including commercial products, and asks for this credit:

> The data used in this project was obtained from mocap.cs.cmu.edu.
> The database was created with funding from NSF EIA-0196217.

| File | Subject | What it is (from the clip data) |
| --- | --- | --- |
| 06_13 | 6, basketball | 41 s of dribbling, about 2 bounces a second |
| 06_14 | 6, basketball | set shot, hands to 1.6 m |
| 06_15 | 6, basketball | jump shot, hips rise 0.2 m |
| 102_16-18 | 102, basketball | dribbling on the move, ~3 m/s, low stance |
| 102_20, 21, 29 | 102, basketball | moves ending in a shot |
| 102_28 | 102, basketball | 6 s dribbling around |
| 09_01, 16_35 | 9 and 16 | running, ~3-3.6 m/s |
| 08_01 | 8 | walk, 1.7 m/s |
| 35_17, 35_22, 02_03 | 35 and 2 | jogging, ~2.7-3.2 m/s |
| 09_02, 09_03 | 9 | running, ~3.5 m/s |
| 102_02, 102_05-07, 102_14 | 102, basketball | running and sprinting without dribbling, up to 4.9 m/s |
| 102_13, 102_19, 102_23-26, 102_30-33 | 102, basketball | dribbling on the move, 1.5-3.7 m/s |

The game uses a looped stretch of one clip per speed; `tests/motion_lib_report.gd`
prints which clip and stretch each one comes from.
