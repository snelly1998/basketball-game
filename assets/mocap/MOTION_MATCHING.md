# Motion matching database (mm_db.bin)

Players are posed by motion matching (`scripts/mocap/motion_matcher.gd`)
over this database: 14.7 minutes of real capture at 30 fps, with mirror
images made at load. Each take is tagged for players off the ball, with it,
or guarding it.

Sources:

- **100STYLE**, Neutral style: forward, backward and sideways walks and runs,
  standing, and the transitions take. Ian Mason, Sebastian Starke and Taku
  Komura, "Real-Time Style Modelling of Human Locomotion via Feature-Wise
  Transformations and Local Motion Phases", 2022.
  https://zenodo.org/records/8127870, licensed **CC BY 4.0** (credit required,
  commercial use allowed).
- **CMU Graphics Lab Motion Capture Database**: subject 16's jogs and runs
  with veers, 90-degree cuts and sudden stops, subject 35's jogs, subject 9's
  runs, subject 38 running a circle, 08_01 (off the ball); subject 6's
  forward, backward and sideways dribbles, turns and low dribble, and subject
  102's (a basketball player) dribbling turns, drives, evasive walks, feints
  and pivots (with the ball); subject 102's defensive slides, stops and
  zig-zags (guarding it). "The data used in this project was
  obtained from mocap.cs.cmu.edu. The database was created with funding from
  NSF EIA-0196217."

- **SkillMimic BallPlay-M** dribble runs and turns (`skillmimic/`, Apache 2.0).

Rebuild with `python tools/mocap/build_mm_db.py PATH_TO_100STYLE CMU_DIR`
(see the script for where the clips come from).
