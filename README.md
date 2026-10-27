# Stick Ball 5v5

A 3D stick figure basketball game in Godot 4: full-court 5v5 against the CPU,
with procedural dribbling animations, a shot meter with a green release window,
and a contest system driven by how close the defenders' hands are to the ball
when you let it go.

Everything (court, hoops, players, arena, HUD) is generated from code, so there
are no art assets to import.

## Run it

1. Install **Godot 4.3 or newer**, the standard build (the .NET build isn't needed).
2. Open Godot, click **Import**, and pick `project.godot` in this folder.
3. Press **F5** (or the Play button).

To watch the CPU play both sides (your player's meter still shows), run from a
terminal:

```
godot --path . -- --autoplay
```

## Controls

The layout follows 2K. Keyboard keys mirror the gamepad: IJKL are the four face
buttons and the arrow keys are the right stick.

| Action | Gamepad (Xbox / PlayStation) | Keyboard |
| --- | --- | --- |
| Move | Left stick | WASD |
| Sprint | RT / R2 | Shift |
| Dribble moves | Right stick flick | Arrow keys |
| Shoot (hold, release in the green) | X / Square | J or Space |
| Pass (toward where you're steering) | A / Cross | K or E |
| Call a screen (hold) | B / Circle | L |
| Steal (defence) | X / Square | J or F |
| Jump, block, rebound (defence) | Y / Triangle | I or Space |
| Switch player (defence) | A / Cross or LB | K or Q |
| Camera: Broadcast / Drive | Back / Select | V |
| Pause | | P or Esc |
| Play again (after the final) | | R |

**Dribble moves (right stick).** Directions are relative to your player and the
hand the ball is in:

| Flick | Move |
| --- | --- |
| Toward your off hand | Crossover |
| Toward your ball hand | Hesitation (freeze, then burst) |
| Back, away from where you face | Stepback (a shot right after is a stepback jumper) |
| Back and toward your off hand | Behind the back |
| Back and toward your ball hand | Between the legs |
| Forward | Spin move |

Moves right in front of a defender can freeze them for a moment (ankles).
Cutting hard toward your off hand also switches hands on its own.

**Shots are contextual, like 2K's shot button.** What you get depends on where
you are and what you're doing when you press shoot:

| Situation | Shot |
| --- | --- |
| Sprinting at the rim from close | Dunk |
| Close to the rim | Layup |
| Sprint + left stick to the side | Hop shot (hop layup when close) |
| Driving downhill from 2.6 to 4.8 m | Floater |
| Back or side to the basket inside 4.2 m | Hook shot |
| Holding the stick away from the basket | Fadeaway |
| Within a moment of a stepback | Stepback jumper |
| Anything else | Jump shot |

Each shot has its own timing, green window and arc. Fades, hooks, floaters and
dunks are harder to contest than a set jumper, but fades, floaters and hooks
are a little less accurate than an open jumper.

**Screens.** Hold B / Circle (L) to call for a pick. The nearest big runs over
and sets it beside your defender. Defenders who run into a set screen get hung
up. Let go and the screener rolls to the rim, so you can hit them for the
pick and roll.

**Cameras.** Broadcast is the side-on TV view. Drive sits behind the team with
the ball and looks down the court at the basket they attack, so the court runs
up and down the screen. It swings to the other end when possession changes.
Controls follow the camera, so up is always "into the screen".

On offence you always control the ball handler. On defence, A / Cross switches
you to the teammate closest to the ball.

## How shooting works

Hold shoot and the player gathers, rises and the meter fills. Release with the
fill inside the green band.

- **Green window.** About ±0.05 of the meter for jumpers, ±0.075 for layups and
  ±0.1 for dunks. It shrinks while a defender's hands are close (up to half as wide) and on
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

| File | What it does |
| --- | --- |
| `scripts/main.gd` | Entry point: lighting, broadcast camera, HUD, fixed 60 Hz sim steps |
| `scripts/game.gd` | Rules, possession, clocks, passing, steals, the shot and contest model |
| `scripts/player.gd` | Movement, dribble cycle and crossovers, the jump shot, defensive actions |
| `scripts/stick_figure.gd` | Procedural rig: two-bone IK arms and legs, blended poses |
| `scripts/ai.gd` | CPU offence (spacing, cuts, drives, kick-outs), man defence, rebounding |
| `scripts/ball.gd` | Ball physics: rim torus, backboard, floor, made-basket detection |
| `scripts/court.gd` | NBA-sized court texture, hoops, nets, arena |
| `scripts/human_input.gd` | Keyboard and gamepad mapping |
| `scripts/player_input.gd` | The input struct shared by humans, CPU and (later) network peers |
| `scripts/hud.gd` | Scoreboard, shot meter, contest readout, banners |

Tuning lives at the top of each file: speeds in `player.gd`, the green window
and make chances in `game.gd` (`green_half_width`, `release_shot`), CPU shot
selection in `ai.gd` (`_handler_decide`).

## Online play

Not built yet. The game is structured for it: every player, human or CPU, is
driven by a `PlayerInput` each tick, so a host can run the match and peers only
send inputs. See [docs/NETWORKING.md](docs/NETWORKING.md) for the plan.
