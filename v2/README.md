# Stick figure basketball, rebuilt (v2)

A from-scratch rebuild of the game. The old game is untouched in the repository root; this folder is a separate Godot project.

## Run it

Open the `v2` folder in Godot 4.4 or newer (built and tested on 4.5.1) and press Play. No add-ons or imported assets are needed.

## Controls

| Action | Keyboard | Gamepad |
| --- | --- | --- |
| Move | WASD | Left stick |
| Sprint | Shift | Right trigger |
| Dribble moves (crossover, between the legs, behind the back, hesi, spin, stepback) | Arrow keys | Right stick |
| Hop step | Sprint + arrow to the side | Sprint + right stick to the side |
| Shoot (hold, release in the green) | Space | X / Square |
| Pass / switch player on defense | E | A / Cross |
| Jump, block, rebound | Q | Y / Triangle |
| Defensive stance / protect the ball | C | Left trigger |
| Call for a screen | F | B / Circle |
| Change camera (broadcast or Drive) | V | Back |
| Pause and help | Esc | Start |

The shot you get depends on where you are and how you are moving: jumper, fadeaway, floater, layup or dunk.

## How it is built

- `src/core` is the whole game as a pure, deterministic simulation: fixed 60 ticks a second, seeded random numbers, no scene nodes. It can run headless many times faster than real time.
- `src/view` only draws the simulation (court, stick figures, ball, HUD, sounds) and interpolates between ticks.
- Every player, human or CPU, is driven only by an `InputFrame`. A network layer can feed the same frames from a remote player, so online play can be added without touching gameplay. A host runs `Match.tick` and sends state; nothing else needs to change.
- One body solver (`src/core/body.gd`) produces the joints both for gameplay and for drawing, so the ball sits in the hand the screen shows and steals, blocks and contests use the real hand positions.
- The dribble is a real bounce: the hand pushes the ball, the ball flies as a projectile, and the hand meets it on the way up.

## Tests and tools

```
godot --headless -s tests/sim_test.gd -- --seed=1          # full CPU vs CPU game, prints box score
godot --headless -s tests/sim_test.gd -- --seed=1 --bot    # same, with a bot using the human control path
godot --headless -s tests/trace.gd -- --seed=1             # play-by-play of the opening minutes
godot res://main.tscn -- --autoplay --seed=3               # watch CPU vs CPU
godot res://main.tscn -- --autoplay --scenario=one_on_one --camera=close:9 --follow=0
```

Other options for `main.tscn`: `--home=MTMML --away=TTMML` (body types T, M, L per position), `--minutes=3`, `--difficulty=`, `--camera=drive`, `--slowmo=`, `--scenario=solo|run|layup|dunk|jumper|one_on_one`.

## Not rebuilt yet

Fouls and free throws, goaltending, three seconds, hook shots, the move and jumpshot creator, ragdoll falls, and online play. Animation is fully procedural; the mocap and motion matching from the old game are not used.
