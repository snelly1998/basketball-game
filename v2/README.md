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
| Celebrate after a green (shimmy, flex, night night, dance) | 1-4 or arrow keys | D-pad |
| Change camera (broadcast or Drive) | V | Back |
| Pause and help | Esc | Start |

A **green** is a release right in the green part of the meter that goes in: the meter and the label turn green, the shooter lights up and holds the follow-through (and turns away before it lands if you let go of the stick), the ball leaves a green trail, and the net flashes green with a ring off the rim. Once a green is in the air or has dropped, press 1-4 (D-pad up, right, down, left) to celebrate: shimmy, flex, night night or a side-step dance. The inbound waits for the celebration. CPU shooters celebrate most of their greens too.

The shot you get depends on where you are and how you are moving: jumper, fadeaway, floater, layup, dunk, or a hook when you shoot while moving across the lane.

## Rules

Twos and threes, shot clock, out of bounds, backcourt, 8 and 5 second counts, quarters and overtime. Fouls: shooting fouls (with and-ones), charges, blocking and reach-in fouls, team fouls with two shots from the fifth of a quarter, and free throws with the shot meter. Goaltending and basket interference are called when a person touches a shot on its way down or on the rim.

## Online play

- **Host**: pick HOST ONLINE GAME in the menu. You play for HOME and the game starts right away. Your address is shown at the bottom left of the screen.
- **Join**: pick JOIN ONLINE GAME, type the host's address and choose to play with or against the host. Games on your own network are listed by themselves.
- People can join and leave at any time. Up to five a team; the CPU plays every spot nobody holds.
- Over the internet the host has to forward UDP port 24601 on the router (or use a VPN such as Tailscale or Hamachi). There is no central server.

The host runs the match (`Match.tick`) and sends 30 snapshots a second; everyone else sends their `InputFrame`. All of it is in `src/net`, and the transport is one `MultiplayerPeer` created in `net_game.gd`, so ENet can be swapped for WebRTC or Steam later.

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
python3 tests/ai_stats.py --seeds 1-8 --minutes 3           # how realistic the CPU plays, averaged over seeds
godot res://main.tscn -- --autoplay --seed=3               # watch CPU vs CPU
godot res://main.tscn -- --autoplay --scenario=one_on_one --camera=close:9 --follow=0
godot --headless res://main.tscn -- --host --quit-after=14          # online test: a host ...
godot --headless res://main.tscn -- --join=127.0.0.1 --net-bot --quit-after=8   # ... and a joining bot
```

Other options for `main.tscn`: `--home=MTMML --away=TTMML` (body types T, M, L per position), `--minutes=3`, `--difficulty=`, `--camera=drive`, `--slowmo=`, `--scenario=solo|run|layup|dunk|jumper|hook|ft|one_on_one|green1..green4` (a green three and celebration 1-4), `--meter=N` (show player N's meter while watching).

## The CPU

`src/core/ai/ai.gd` plays every spot nobody controls. Team play is worked out once a tick: who guards whom (natural matchups, a transition pick-up by the first man back, switches on pick and rolls), and which spot each attacker without the ball fills (top, two wings, two corners, the big on the far dunker spot), so the floor stays spread wherever the ball goes. On top of that:

- Offence: transition lanes and hit-ahead passes, a walked-up half court, pick and rolls (the big rolls, a guard pops), backdoor cuts against a defender who overplays, drive and kick with the wing drifting to the corner, post-ups for the bigs, catch-and-shoot threes, and shots picked by how open they are and how much shot clock is left. Passes are only thrown through lanes no defender can get a hand into, counting where the defenders are heading.
- Defence: sprint back in transition and fan out across the paint, ball - you - man positioning (up the line one pass away, help side two passes away, three-quarter the post), closeouts with a hand up, help on a drive, drop coverage by the screener's man.
- Rebounds: defenders find their man and box out; the bigs crash, the guards get back.

When watching CPU vs CPU every shooter's meter is shown, with the green window and the grade on the release.

## Not rebuilt yet

Three seconds, the move and jumpshot creator, and ragdoll falls. Animation is fully procedural; the mocap and motion matching from the old game are not used.
