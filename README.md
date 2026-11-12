# Stick Ball 5v5

A 3D stick figure basketball game in Godot 4: full-court 5v5 against the CPU,
with procedural dribbling animations, a shot meter with a green release window,
and a contest system driven by how close the defenders' hands are to the ball
when you let it go.

Everything (court, hoops, players, arena, HUD) is generated from code, so there
are no art assets to import.

## Run it

1. Install **Godot 4.4 or newer**, the standard build (the .NET build isn't needed).
   The ball and the knockdowns run in Jolt, the physics engine built into 4.4+.
2. Open Godot, click **Import**, and pick `project.godot` in this folder.
3. Press **F5** (or the Play button).

Before tip-off you pick your five from three body types, any mix:
**Lumbering Larry** (tall, long arms, slow), **Middling Malcolm** (all-round)
and **Tiny Tim** (small and fast). Up/down picks a spot, left/right changes
who plays it, Enter or A starts. The body really changes: height, arm
length (so contests, blocks, steals and rebounds reach further), speed,
acceleration, and how much room a player takes in a crowd. The CPU picks a
mix too, smallest at the point and biggest inside.

To watch the CPU play both sides (your player's meter still shows), run from a
terminal:

```
godot --path . -- --autoplay
```

More options after `--`: `--seed=N` replays the same game (run with
`--fixed-fps 60`), `--skip=S` jumps S seconds into it, `--camera=close` or
`--camera=drive` picks the camera, `--clean` hides the help text, and
`--home=TMMLL` / `--away=...` sets the body types (T Tim, M Malcolm,
L Larry; skips the picker), `--scenario=block_layup`, `solo_layup`, `dribble_moves`,
`still_moves`, `guarded_moves`, `walk_dribble`, `solo_dunk`, `solo_jumper`, `contest_jumper`,
`solo_moves` (every dribble move, nobody guarding, then a turn-around),
`off_ball` / `on_ball` (one player without, or with, the ball jogs, stops, cuts, reverses and sprints while his man shadows him; add `--mm=off` for the old loop blends and `--camera=follow --follow=1` to stay on him), `foul_layup` (late help flies into a layup), `foul_jumper` (the beaten man
runs into a pull-up from behind), `one_on_one` (CPU against
CPU, one possession at a time, rotating through the lineup) or `lineup` runs a
set play, and `--zoom=F` tightens the camera. For recordings,
`--slowmo=0.34@A-B` plays match time A to B seconds in slow motion (the match
still steps at 60 Hz, so it is the same play; the engine blends every body
part between steps), and `--camera=fixed:x,y,z,lx,ly,lz` holds a still
camera.

## Rules

- Out of bounds is the ball touching the floor outside the lines, or a player
  with the ball stepping on or over a line. The other team throws it in.
- Throw-ins are real: the inbounder stands outside the line, can't move,
  dribble or shoot, and has 5 seconds to pass it in (the CPU's guards come
  back to the ball for it). After a basket it comes in from behind the
  baseline. The game and shot clocks start when the ball is in.
- 24-second shot clock (back to 14 on an offensive rebound off the rim),
  8 seconds to get the ball over half court, and no going back over it once
  the offence has brought it into the frontcourt (a defensive touch or a shot
  ends that).
- Three seconds: an attacker can't stay in the lane longer than 3 seconds
  while his team has the ball in the frontcourt. A shot clears the count, a
  pass in the air pauses it, and the shooter is let off while he shoots. The
  other team throws it in from the sideline at the free-throw line extended.
- Goaltending: a defender touching a shot on its way down above the rim near
  the basket counts the basket.
- The backboard is solid glass, front, back and edges.
- The CPU plays by the rules: it never shoots from behind the backboard, under
  it, or round the baseline behind the rim (it steps back out in front or
  kicks it out), and alley-oop lobs come down in front of the rim. It clears
  out of the lane before three seconds, never passes back over half court once
  it's in the frontcourt, doesn't jump at a shot above the rim before it hits
  the ring (goaltending), and keeps the handler off the lines.
- Shooting fouls come from the bodies. A defender who runs into a shooter, or
  flies into him sideways on a contest or block, from any side, is called for
  the foul; one who goes straight up keeps his verticality and isn't. The hit
  moves both bodies (the lighter one more), whips the shooter's upper body
  along it, and a hard one in the air puts him on the floor when he lands.
  The CPU's defenders go up straight at a shooter close by; with the user's
  defender it's up to you.
- A driver who runs over a defender already set outside the restricted area
  is called for an offensive foul (a charge): the other team's ball.
- Fouled on a miss, or before the shot gets off, the shooter takes two free
  throws (three on a three). Made through the foul, it's an and-one: the
  basket counts and he takes one. Everyone lines up on the lane, the clocks
  stop, and a missed last free throw is a live rebound. Free throws use the
  shot meter (X / J).
- Not yet: non-shooting fouls, foul limits and the bonus, three seconds in the
  lane, travelling.

## Controls

The layout follows 2K. On the keyboard, IJKL are the four face buttons
(I = Y / Triangle, J = X / Square, K = A / Cross, L = B / Circle), the arrow
keys are the right stick, U is LT, O is RB, Q is LB and 1-4 are the D-pad.

### Offence

| Action | Gamepad (Xbox / PlayStation) | Keyboard |
| --- | --- | --- |
| Move | Left stick | WASD |
| Sprint | RT / R2 | Shift |
| Dribble moves, post moves | Right stick, tap | Arrow keys, tap |
| Shot stick | Right stick, hold | Arrow keys, hold |
| Jump shot (hold, release in the green) | X / Square | J or Space |
| Pump fake | Tap X / Square | Tap J |
| Pass | A / Cross | K or E |
| Bounce pass | B / Circle | L |
| Lob pass | Y / Triangle | I |
| Alley-oop | Double tap Y / Triangle | I I |
| Icon pass | Hold RB / R1 + the teammate's button | Hold O + I/J/K/L |
| No-look / flashy pass | Hold RB / R1 + right stick | Hold O + arrow |
| Post up / protect the ball | Hold LT / L2 | Hold U |
| Call play (pick and roll) | Hold LB / L1 | Hold Q |
| Coaching | D-pad | 1-4 |

### Defence

| Action | Gamepad | Keyboard |
| --- | --- | --- |
| Intense D, post defence | Hold LT / L2 | Hold U |
| Hands up | Hold right stick down | Hold Down arrow (or H) |
| Block, contest, rebound | Y / Triangle | I or Space |
| Steal | X / Square | J or F |
| Switch player | A / Cross or LB | K or Q |

Camera: Back / Select or V switches Broadcast, Drive and Close. P or Esc pauses, and
R plays again after the final.

**Dribble moves (tap the right stick).** Directions are relative to your
player and the hand the ball is in:

| Tap | Move |
| --- | --- |
| Toward your off hand | Crossover |
| Toward your ball hand | Hesitation (freeze, then burst) |
| Back while driving | Stepback (a shot right after is a stepback jumper) |
| Back and toward your off hand | Behind the back |
| Back and toward your ball hand | Between the legs |
| Forward | Spin move |

Moves right in front of a defender can freeze them for a moment (ankles).
Intense D (LT) makes that much harder. Cutting hard toward your off hand also
switches hands on its own.

**Shooting.** X / Square picks a shot from the situation. The shot stick
(hold the right stick) picks it from the direction you push, relative to the
basket. Either way you let go in the green.

| Input | Shot |
| --- | --- |
| X while sprinting at the rim | Dunk (timed like every other shot) |
| X close to the rim | Layup |
| X driving from 2.6 to 4.8 m | Floater |
| X side-on inside 4.2 m | Hook |
| Hold the left stick sideways (escape direction) + X | Hop shot / hop layup |
| RT + double tap X while driving | Spin jumper |
| X after a pump fake near the rim | Step through (up and under) |
| Shot stick toward the rim | Layup, dunk with RT, floater or jumper by distance |
| Tap shot stick down, then hold it up | Rhythm shot (wider green) |
| RT + hold shot stick down | Stepback jumper |
| Shot stick down and to the side | Fadeaway |
| Shot stick to the side | Hop shot |

Pump fakes work on both the button and the stick: let go quickly before the
jump. CPU defenders close by sometimes bite and leave their feet. Dunks, hops,
spin jumpers and alley-oop finishes commit once you start them.

**Alley-oops.** Double tap Y. The ball goes up by the rim to your teammate
best placed to finish (a cutter or the roll man). He runs onto it, catches it
in the air, and you tap X with the meter to throw it down.

**Post game (hold LT near the basket with a defender on you).**

| Input | Move |
| --- | --- |
| Left stick into the defender | Back down (RT for an aggressive backdown) |
| Left stick toward the hoop + X | Drop step |
| Rotate the right stick, or left stick toward the baseline | Spin |
| Flick right stick up | Face up |
| RT + flick right stick down | Step-away |
| Left stick neutral + hold right stick up | Go-to shot (post hook for bigs, post fade for guards) |
| Right stick diagonal up | Post hook |
| Right stick diagonal down | Post fade |
| RT + right stick down and to the side | Post hop |
| Left stick toward the hoop + right stick up | Post layup |
| LT + RT + right stick up | Post dunk |
| Pump fake, then hold the right stick again | Up and under |

Away from the basket, LT protects the ball instead: a low dribble shielded by
your body that is much harder to steal.

**Contact.** Players can't pass through each other. Running into someone at
speed is a bump: both lose speed and the runner is knocked off his line, or
stumbles if he did all the running. Contact on a shooter during the gather
tightens the green and lowers the make chance (the HUD shows BUMPED). Set
screens don't give ground, and a post player backing down moves the defender,
more so with RT.

**Coaching (D-pad / 1-4).** Up cycles the offence (Balanced, Attack the Rim,
Spread the Floor), down cycles the defence (Normal, Tight, Sag Off), left
toggles crashing the boards and right toggles help defence. The current
settings sit at the bottom of the screen.

**Screens.** Hold LB / L1 (Q) to call the pick and roll. The nearest big runs
over and sets it beside your defender. Defenders who run into a set screen get
hung up. Let go and the screener rolls to the rim, so you can hit him with a
pass or throw the lob.

**Cameras.** Broadcast is the side-on TV view. Drive sits behind the team with
the ball and looks down the court at the basket they attack, so the court runs
up and down the screen. It swings to the other end when possession changes.
Close is low on the sideline and tight on the ball, to see the players move.
Controls follow the camera, so up is always "into the screen".

On offence you always control the ball handler. On defence, A / Cross switches
you to the teammate closest to the ball.

## How it moves

### Motion capture

Movement comes from recordings of real people. Dribbling on the spot,
jogging and running with the ball, the jump shot and the layup come from
SkillMimic BallPlay, optical capture of a basketball player together with the
ball (see `assets/mocap/skillmimic/README.md`, Apache 2.0, credit required).
The walking dribble, running without the ball and the defensive stance and
slides come from the CMU Graphics Lab Motion Capture Database (see
`assets/mocap/cmu/README.md` for the clips and the credit CMU asks for).

- `scripts/mocap/motion_lib.gd` cuts a clean loop out of each clip (walk, jog,
  run and sprint without the ball; standing, walking, jogging and running
  dribbles with it, in both hands), fits it to the stick figure, and marks
  when each foot is on the floor.
- `scripts/rig/mocap_layer.gd` blends the two clips nearest the player's speed,
  kept in step on one shared footstep rhythm, and plants each foot on the floor
  while the clip has it down, so feet don't slide. The dribble bounce follows
  the clip's footsteps.
- Jumpers, stepbacks, fades and hop shots play SkillMimic's jump shot, and
  layups its layup, the ball following the captured ball's path out of the
  hands, timed to the game's jump.
- Guarding the ball uses the CMU basketball player's defensive stance and
  slides (102_24, 102_27, 102_28), mirrored for sliding the other way.
- Backpedalling, posting up and screens still use hand-built poses, and
  passes and bumps are layered on top of the clips.
- No motion capture with a dunk has been found yet, so the dunk comes from
  video of a real player turned into 3D with an open pose tracker (see
  `assets/mocap/video/README.md`). Dunks then grab the rim and hang (a damped
  pendulum) before the drop.
- Arms reach with physics on top of the clips: a defender jumping to block
  picks the hand nearer the ball, aims at where the ball will be, drifts
  toward it and leans the chest in. Passes are thrown to where the receiver's
  chest will be when the ball arrives, and both hands reach out to meet it;
  a pass or rebound is only caught when a hand actually gets to the ball.
- The crossover, between the legs and hesitation are keyed moves (weight
  shift, sink, lean and one step, timed from real players) layered on the
  dribbling motion capture. The ball takes one bounce from hand to hand
  through a spot clear of the legs, and is pushed out of any leg it would
  touch. `--scenario=dribble_moves` runs through them on loop while walking,
  `still_moves` on the spot and `guarded_moves` with a defender up on him
  (`MOVES_DEBUG=1` prints how close the ball came to the legs, and how close
  the two heads came).
- Dribbling on the spot uses the captured player's own wide, low base.
  Opponents up against each
  other never lean into the other's half of the gap, so chests and heads
  stay apart.
- The clips are baked into `assets/mocap/motion_lib.bin` so the game starts
  quickly. After changing clips or `SPECS`, re-bake with
  `godot --headless --path . -s tests/bake_motion_lib.gd`. When you export
  the game, add `*.bin, *.bvh` to the export's "Filters to export non-resource
  files".
- `godot --path . res://mocap_demo.tscn -- --clips=06_02,102_28` plays raw
  clips side by side on the court.

### Physics engine (Jolt)

The free ball and knocked-down bodies run in Jolt, Godot's built-in physics
engine (`project.godot` picks it). Everything a player does on purpose stays
hand-built, because a 2K-style player has to go exactly where the stick says.

- **The ball** is a rigid body (`scripts/physics/ball_body.gd`): 0.62 kg, a
  hollow-shell spin inertia, no air drag. The rim is a ring of 32 thin
  capsules with the bracket to the glass, the glass is a solid slab, and the
  stanchion and its arm are solid too (`scripts/physics/phys_world.gd`).
  Bounce: floor 0.74, rim and glass 0.55. Continuous collision keeps a fast
  shot from tunnelling through the thin rim.
- **Spin**: a jumper leaves the hand with about 2.5 turns a second of
  backspin (layups and hooks less, dunks none), so it checks up off the
  glass and gets a softer roll on the rim.
- The match still reads and writes `ball.position` and `ball.vel`:
  `ball.pull()` reads the body at the start of a tick (turning the engine's
  contacts into the rim, glass and floor events) and `ball.push()` hands back
  whatever the match changed at the end of it (a shot, a pass, a deflection).
  The engine's step-by-step gravity is corrected at both ends so the shot
  model's arcs land where it aims.
- **The dribble** is real too (`scripts/player/dribble.gd`). The hand holds
  the ball only while it's in the palm. At the push it lets go with the
  speed that brings it to the floor in time with the rhythm and on up to
  where the hand will be. The floor grips it at the bounce (it keeps 60% of
  its speed along the floor), so on the run it's pushed out ahead, bounces in
  front and comes back as the body catches up; while it's away the palm
  waits where it will take it back. The
  engine flies and bounces it, and the hand takes it back where it really is
  (within 0.75 m of the pocket), bringing it in from there. Further away it's
  a lost handle. A crossover, between the legs or behind the back aims across
  to the other hand; a spin pounds it down for one free bounce. While the
  ball is away the body can't change its velocity by more than 1.3 m/s (you
  can't cut away from your own dribble), and a shot or pass called mid-bounce
  picks it up from wherever it is.
- **Ragdolls** (`scripts/physics/ragdoll.gd`, `ragdolls.gd`): a player
  knocked off his feet (a hard shooting foul, a charge, a hit in the air)
  goes limp as ten bodies (torso, head, upper and lower arms and legs) on
  joints with limits: cone joints at the neck, shoulders and hips, hinges at
  the elbows and knees. A shooter hit before the release gets the shot away
  first. The match follows his body where it lands, and when it settles the
  pose blends back into the get-up (`scripts/rig/ragdoll_layer.gd`). The ball
  bounces off a body lying on the floor.
- The match ticks in `_physics_process`, once per engine step at 60 Hz.
  Slow motion and `--skip` change how many steps run per real second, never
  the step, so seeded games and replays are still the same play (Jolt is
  deterministic on one machine). `tests/physics_compare.gd` plays a seeded
  match and counts makes, rim-ins, rim-outs, rim and glass hits, stuck balls
  and ragdolls.

### Nothing through anything

What is drawn is kept solid, and `tests/clip_probe.gd` measures it: every
tick it takes the meshes as placed (each bone a capsule, the head and the ball
spheres) and counts frames where the ball is inside a body, the floor, the rim
or the glass, a held ball is off the hands, two players' bones overlap, a
forearm cuts through its own trunk or the legs cross through each other, or a
bone is drawn longer or shorter than it is.

```
godot --headless --fixed-fps 60 --path . -s tests/clip_probe.gd -- --seed=1 --frames=7200 [--verbose] [--scenario=X]
```

- **Bones keep their length.** The snap guard eases a limb's two ends and the
  way it bends; the elbow or knee is then solved between them at the bones'
  own lengths (`StickFigure._smooth_snaps`). The last 3 cm of a limb's reach
  is eased into (`RigMath.ik`'s `soft`), so a knee doesn't pop as a leg
  straightens.
- **Limbs stay out of bodies** (`StickFigure._limbs_clear`). A forearm that
  would cut through the player's own trunk, head or thigh, or through anyone
  against him, is held out at the surface; a leg swinging through the other
  leg, another player's leg or his own dribble goes round it. A planted foot
  never moves: the knee gives instead. The push is eased in and out so
  touching doesn't jolt.
- **The held ball is in the hand** (`StickFigure._ball_in_hands`). It is drawn
  on the hand that has it (an arm that lags or can't reach takes the ball with
  it), kept out of the floor and the holder's own body, and the hands are then
  put on the ball where it's drawn. A catch eases the ball into the hands and
  a release eases it off them (`SnapGuard.carry`).
- **A loose ball hits bodies** (`scripts/physics/body_colliders.gd`). A ball
  nobody has (a deflection, a rebound, a fumble) bounces off legs, trunks and
  heads in the physics engine, and whoever it came off touched it last.
  Passes and shots on their way are left to the match's own hands, blocks and
  interceptions.
- **Every frame is drawn between steps.** The match steps 60 times a second;
  with physics interpolation on (`project.godot`) the engine blends every body
  part and the ball from the last step to the next for each frame it draws,
  so a 144 Hz screen shows 144 different frames a second, and slow motion is
  the same blend stretched out. The camera follows the blended picture.

### Contact physics

Steals, deflections and blocks are decided by real contact, not dice:

- A steal swipes the defender's hand down and across through where the ball
  will be. Only if the hand segment actually meets the ball does anything
  happen: the ball bounces off the hand (restitution and friction against the
  hand's velocity). A ball in the dribbler's palm needs a hard enough hit to
  come loose ("STRIPPED!"); a ball on its way to the floor just gets poked.
- Dribbling into a defender: the ball is tested against each defender's
  thigh, shin and foot every tick and bounces off the part it hits, with that
  part's speed and direction ("OFF THE LEG!", "OFF THE FOOT!").
- Blocks: in the air the defender's nearer hand reaches for where the ball
  will be, and a block only happens if the hand meets the ball in flight.
- The net is a small cloth: knots on springs, cords that only stretch so far.
  The ball shoves the cords aside and drags them down on the way through, and
  as it drops out of the bottom they whip back up, so a swish snaps the net.
- Sounds are made in code (`scripts/sfx.gd`, no audio files): the swish, rim
  and glass hits, the ball on the floor and every dribble.
- Running without the ball, both arms swing in turn: each is the mirror of
  the other half a stride later, driven by the capture's better-swinging arm
  (`tests/arm_swing_report.gd` prints the swing per clip). Hands only go back
  for a pass coming from behind in the last moment.
- Rates (how often each happens) are not tuned yet.

`--scenario=block_layup` runs a set play: a wing drives past his man into a
rim protector who goes up with the layup. The players only press buttons; the
contact decides whether it's blocked.

### Numbers

The motion is tuned to measurements of real players rather than to feel alone.

- **Speeds.** A jog is 4.3 m/s (about 10 mph) and a full sprint 6.8 m/s
  (about 15 mph, a fast break). Reaching a jog takes about 0.35 s and the
  sprint builds over another 0.5 s. Letting go of the stick brakes over a
  couple of steps (0.65 m from a jog, 1.65 m from a sprint). The faster you
  go, the wider you turn, and a hard reversal plants a foot first.
- **Footsteps.** The feet run on a real gait rhythm: about 1.7 steps a second
  walking, 2.85 at a jog (170 a minute, the usual running cadence) and 3.3 at a
  sprint. A foot stays on the floor for over half the cycle when walking and
  about a quarter at a sprint, so both feet leave the floor between sprint
  steps. Planted feet never slide. When braking or cutting outruns the
  rhythm, the next step comes early instead of the leg stretching.
- **Dribble.** On the move the ball bounces once every two steps (1.4 to 1.65
  bounces a second) and hits the floor as the ball-side foot lands. A control
  dribble standing still is about 1.7 a second. Each bounce is real physics:
  the palm pushes the ball down, it falls under gravity, comes off the floor
  with 80% of its speed and rises back into the palm, which meets it still on
  its way up. The push is solved so the bounce fits the rhythm. Out of the
  hand, the palm stops just after the push and comes back up to meet the
  ball. A crossover is one quick, harder dribble of about 0.35 s; it, the
  between the legs and the behind the back all carry the body across to the
  new hand, square to the play. Behind the back, the palm wraps the ball round
  the hip before letting it go.
- **Turning round with the ball.** Going back the way you came, the dribbler
  first pulls the ball back to his hip and backpedals (no faster than 2.6 m/s)
  for a beat, then turns with it, instead of spinning on the spot.
- **No snapping limbs.** A hand or foot target that jumps (one animation
  source handing over to another, a step's landing spot moving) keeps its
  motion and eases the jump off over a few frames. Planted feet still never
  move. Elbows and knees turn their bend direction over a few frames instead
  of flipping through the limb.
- **Chaining moves.** A dribble move pressed while another is still playing is
  queued for up to 0.7 s and starts as soon as the first one ends.
- **Bodies.** Players are solid. Nobody passes through anyone, in the open
  floor, in the paint or during moves.
- **Jumps and releases.** Jumpers leave the floor about 0.45 m and release
  around 0.6 s after the gather starts. Layups take a two-step gather of about
  0.45 s and rise 0.6 m; dunks rise 0.9 m. Big jumps take a beat to land and
  recover from.
- **Blending.** Poses blend in and out over roughly 0.1 to 0.2 s, and players
  turn their bodies a little slower with the ball than without it.

`tests/feel_test.gd` measures all of this with scripted inputs:

```
godot --headless --path . -s tests/feel_test.gd
```

## Create a move / create a jumpshot

On the team picker press **C** (or **Y** on a pad) to open the creator.

- **Create a move** starts from the game's own crossover, between the legs,
  behind the back or hesitation. You key the hips (across, sink, forward), the
  forward and side lean at up to six keyframes, and the one step the move
  takes (when the foot lifts and lands, and where). A hesitation also sets its
  length; the hand switches run at the dribble's own speed.
- **Create a jumpshot** sets the shooting arm (how far the shoulder raises it,
  the elbow bend and flare) at four frames: the dip, the set point, the
  release and the follow-through. Then the gather time, the jump height, the
  release point (100% is the top of the jump), the knee dip, how far apart the
  feet are and the off leg's kick.

The stick figure plays it from behind, the side and above as you edit, with
the feet's support and the balance point drawn from above. Every change is
checked for realism (`scripts/creator/realism.gd`), and anything a real body
can't do is listed with the reason and can't be saved: knees past 120 degrees,
hips thrown faster than 2.2 m/s, a spine folded or bent sideways too far, the
weight outside the feet, legs that scissor or a lunge further than they reach,
a step faster than a foot moves, between the legs without the feet split far
enough for the ball, a move that doesn't end in a dribble stance, an elbow
bent backwards or past 150 degrees, a chicken wing, a set point below the
shoulder or behind the head, a release that doesn't extend the elbow or comes
on the way down, a dunk-height jump, or a dip too deep for the gather.

Saving equips it for your team (one move per base move, one jumpshot); the
list on the first screen equips (E) and deletes (X) saved ones. They're kept in
`user://custom_anims.json`. A created jumpshot changes the shot a little in
both directions: a higher release point is harder to contest (up to 15%), and
a quicker shot has a smaller green window (up to 12%), a slower one a bigger
one. To watch them with the CPU playing, run with `-- --autoplay --custom`.

![Create a move](docs/screenshots/create-a-move.png)

## How the CPU plays

The CPU tries to play the way real teams do, and `tests/match_stats.gd`
measures it over seeded CPU-vs-CPU games (shots by zone, FG%, contests,
turnovers by type and where they happened, offensive rebound rate, how much
players sprint, stamina):

```
godot --headless --fixed-fps 60 --path . -s tests/match_stats.gd -- --seed=1 --minutes=6
```

- **Passes in the air.** The man it's thrown to goes to meet it where it was
  aimed (a lead pass never leads him over a line). His teammates hold their
  spots and the defence holds the zone; only a defender near the ball's path
  goes for it, and the zone man whose area the catch is in closes out, chopping
  his steps at the end so he doesn't fly by or run into the catcher.
- **Ball security.** A caught ball (or a rebound) stays in the hands until the
  player starts to dribble, moves or makes a move: no travel, and no dribble
  in traffic. With a defender on top of him the CPU chins it and looks for the
  outlet. Dribbling, it goes round a defender's shoulder instead of into his
  legs, pulls up rather than charging into a man square in its way, switches
  the ball to the hand away from him when there's room, and backs out with a
  retreat dribble when he's right on top of it. With a defender close in front,
  the ball is kept back by the hip, out wide.
- **Shot selection.** Each look is judged by its expected points (rim, short
  two, long two and three, how open, how tired, catch-and-shoot or not), against
  a bar that drops as the shot clock runs down. A teammate with a clearly
  better shot gets the ball; the CPU won't swing it straight back to the man
  who just passed it. A hard closeout gets attacked off the dribble when the
  lane to the rim is open. The 1-3-1's point and wings stand a step outside the
  arc.
- **Defence.** The zone picks the ball up around the top of the key, not in the
  backcourt (TIGHT D presses further up). The man on the ball stays about an
  arm's length off, plays where the handler is going, and gives ground at once
  when the handler gets into his body.
- **Rebounds.** When a shot goes up, defenders box out the nearest man (body
  between him and the rim); the offence's guards who aren't crashing leak back
  to half court.
- **Stamina.** Sprinting drains it (about 20 s flat out empties it), dribble
  moves and jumps cost a little, jogging, standing and dead balls give it back.
  Below 55% a player loses up to 12% of his top speed, 25% of his burst, 8% of
  his jump and 22% of his green window. The bar sits under your player's tag;
  tired CPU players stop sprinting except over long distances.
- **Shooting off the move.** A catch-and-shoot jumper (off a pass, no dribble
  move first) gets a 12% wider green window; a pull-up started at a run loses
  up to 20% of it.

## How shooting works

Hold shoot and the player gathers, rises and the meter fills. Release with the
fill inside the green band.

- **Green window.** About ±0.05 of the meter for jumpers, ±0.066 for rhythm
  shots and ±0.075 for layups and dunks. It shrinks while a defender's hands
  are close (up to half as wide), when you take contact in the gather, and on
  deep shots past 7.6 m. You can watch it tighten as a defender closes out.
- **Contest.** At release, every defender hand is measured against the ball.
  A hand 0.2 m away is a full contest, 1.1 m or more is none. Hands well below
  the ball, or behind the shooter, count for much less. The HUD reads this as
  Wide Open, Lightly Contested, Contested or Smothered.
- **Make chance.** A wide-open green always goes in. A contested green drops to
  as low as 40%. Off-green releases are scaled by how early or late they were,
  the shot distance and the contest. A defender who is in the air with a hand
  right on the ball can block it.

After every shot the HUD shows the release grade, the contest level and the
make chance that was rolled.

## Project layout

The four big pieces (the match, a player, the stick figure and the CPU) each
keep all their state in one node or object and hand the work to small
components in a folder of the same name. A component holds a reference back to
its owner and works on the owner's state, so one place always has the whole
match, ready to send to network peers later.

| File | What it does |
| --- | --- |
| `scripts/main.gd` | Entry point: lighting, cameras, HUD, fixed 60 Hz sim steps, slow-mo replays |
| `scripts/game.gd` | The match: score, clocks, possession and phase, and the order of each tick |
| `scripts/match/bodies.gd` | Players never overlapping, nobody under the rim, bumps between opponents |
| `scripts/match/fouls.gd` | Shooting fouls, charges, the and-one, free throws |
| `scripts/match/possession.gd` | Catches and rebounds, changes of possession, dead balls, throw-ins |
| `scripts/match/court_rules.gd` | Out of bounds, 8 seconds, over-and-back, three seconds, the shot clock, quarters |
| `scripts/match/scoring.gd` | Baskets, goaltending, the ball hitting the floor |
| `scripts/match/shot_model.gd` | The green window, the contest and the make chance |
| `scripts/match/passing.gd` | Chest, bounce, lob, no-look and alley-oop passes; calling for a screen |
| `scripts/match/defense.gd` | Swipes, legs and blocks touching the ball; defenders biting on fakes and moves |
| `scripts/match/coaching.gd` | D-pad coaching |
| `scripts/match/scenarios.gd` | Set plays for testing and recording (`--scenario=NAME`) |
| `scripts/player.gd` | One player: state, the per-tick sim, body types, contact reactions |
| `scripts/player/locomotion.gd` | Running with momentum, braking, plants, facing |
| `scripts/player/moves.gd` | Right-stick dribble moves and post moves |
| `scripts/player/dribble.gd` | The bounce as real physics, the ball through every move |
| `scripts/player/shooting.gd` | Picking the shot, the gather, the jump, the release, pump fakes, rim hangs |
| `scripts/player/guarding.gd` | Swipes for the ball, block and contest jumps |
| `scripts/stick_figure.gd` | The rig: state, the stages of `update_pose`, torso, meshes |
| `scripts/rig/` | Legs and arms (feet, plants, IK), the mocap, jump shot and dribble move layers, the rim hang and knockdown, `rig_math.gd` (IK) |
| `scripts/mocap/` | Motion capture: BVH reader, clip fitting, the in-game motion library, the clip demo |
| `scripts/ai.gd` | The CPU brain: what each player is doing, and its memory between ticks |
| `scripts/ai/` | `formations.gd` (the 1-3-1 set, the 2-3 zone), `offense.gd` (handler decisions, cuts, screens), `defense.gd`, `rebounding.gd` |
| `scripts/util/geom.gd` | Shared geometry and ballistics helpers |
| `scripts/ball.gd` | The ball: hands it to and from the physics engine, rim / glass / floor events, made-basket detection |
| `scripts/physics/` | Jolt: the solid court (`phys_world.gd`), the ball's rigid body, the ragdolls |
| `scripts/court.gd` | NBA-sized court texture, hoops, the cloth nets, arena |
| `scripts/sfx.gd` | Swish, rim, glass and bounce sounds generated in code |
| `scripts/human_input.gd` | Keyboard and gamepad mapping |
| `scripts/player_input.gd` | The input struct shared by humans, CPU and (later) network peers |
| `scripts/hud.gd` | Scoreboard, shot meter, contest readout, banners |
| `scripts/team_menu.gd` | Picking your five before tip-off |
| `scripts/creator/` | Create a move / create a jumpshot: the editor (`creator_menu.gd`), the realism checks and preview poses (`realism.gd`), saving and equipping (`anim_store.gd`) |

Tuning lives at the top of each file: top speeds in `player.gd`, momentum in
`player/locomotion.gd`, the green window and make chances in
`match/shot_model.gd` (`green_half_width`, `release_shot`), CPU shot selection
in `ai/offense.gd` (`_handler_decide`).

`tests/regress_trace.gd` plays a seeded match (or a scenario) at a fixed 60 Hz
and prints a running hash of every body part, the ball and the score each
second. Run it before and after a change that shouldn't change the game: the
same lines mean the same game, frame for frame.

```
godot --headless --fixed-fps 60 --path . -s tests/regress_trace.gd -- --seed=1 --frames=3600 [--scenario=foul_layup]
```

`tests/creator_test.gd` checks that every creator template passes the
realism checks, that each kind of unrealistic edit is caught, and plays two
minutes with created moves and a jumpshot equipped.

## Online play

Not built yet. The game is structured for it: every player, human or CPU, is
driven by a `PlayerInput` each tick, so a host can run the match and peers only
send inputs. See [docs/NETWORKING.md](docs/NETWORKING.md) for the plan.

## Motion matching

Every player is posed by motion matching, the technique behind the movement
in sports games like 2K and FIFA: a few times a second each player searches
about fifteen minutes of real motion capture (walks, jogs, runs, backpedals,
side steps, starts, stops and cuts; dribbling forward, back, sideways, through
turns, drives and feints; defensive slides and zig-zags) for the frame whose
next second of travel and facing best fits where the game is taking him, and
whose feet are moving the way his are, then plays on from there. Takes are
tagged for who may use them (off the ball, with it, guarding it); with the
ball, takes bouncing it in the same hand match first, and the dribble keeps
time with the capture's footsteps. Switches between frames are hidden by
inertialization (the old pose's offset decays away on a spring), so there is
no crossfade mush. The game still moves the player; the capture only poses
the body, and physics, IK, dribble moves and shots work as before.
Defenders and dribblers keep their low stance on top of it.
See `scripts/mocap/motion_matcher.gd` and `assets/mocap/MOTION_MATCHING.md`
(sources and credits). `--mm=off` turns it off to compare.
