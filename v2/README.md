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
| Pass / switch player on defense (MY PLAYER ONLY: call for the ball) | E | A / Cross |
| Jump, block, rebound | Q | Y / Triangle |
| Defensive stance / protect the ball | C | Left trigger |
| Call for a screen | F | B / Circle |
| Celebrate after a green (shimmy, flex, night night, dance) | 1-4 or arrow keys | D-pad |
| Change camera (broadcast or Drive) | V | Back |
| Pause and help | Esc | Start |

A **green** is a release right in the green part of the meter that goes in: the meter and the label turn green, the shooter lights up and holds the follow-through (and turns away before it lands if you let go of the stick), the ball leaves a green trail, and the net flashes green with a ring off the rim. Once a green is in the air or has dropped, press 1-4 (D-pad up, right, down, left) to celebrate: shimmy, flex, night night or a side-step dance. The inbound waits for the celebration. CPU shooters celebrate most of their greens too.

The shot you get depends on where you are and how you are moving: jumper, fadeaway, floater, layup, dunk, or a hook when you shoot while moving across the lane.

## My Player

You have your own player. He starts at **60 overall** and you take him to **99** by playing.

- **MY PLAYER** in the menu: name, build (T, M or L), position on the home five, and 14 ratings: close shot, mid-range, three point, free throw, dunk, ball handle, passing, speed, vertical, stamina, perimeter D, steal, block, rebound. Overall is their average.
- Every finished game pays **upgrade points**: 15 for the game and 10 for a win (at 3-minute quarters; shorter games pay less, longer ones more, up to double), plus 1 per point, 1.5 per rebound and 2 per assist, steal and block by your player. ROOKIE pays x0.8, ALL-STAR x1.3. The final screen shows what you earned.
- Spend them on the MY PLAYER screen: Right / Enter adds one (hold it to keep going), Left undoes what you added this visit. +1 costs 1 point up to 70, 2 up to 80, 3 up to 90 and 4 to 99, so all of it takes 1344 points: about 30 to 40 games of 3-minute quarters.
- **YOU CONTROL**: WHOLE TEAM switches players like before (your player is marked ME); MY PLAYER ONLY keeps you on your guy all game, the CPU plays the other four, and Pass / A calls for the ball.
- Every CPU player is 75 in everything, which is exactly how the game played before ratings. So a 60 is a rookie next to them and a 99 is the best player on the floor.
- Saved in `user://my_player.json` (on Windows `%APPDATA%\Godot\app_userdata\Stick Ball 5v5\`). Your player plays in your offline games and in games you host; joining somebody else's game does not use him yet.

The ratings are in `src/core/ratings.gd` (each turns into a multiplier that is 1.0 at 75), the save and the pay-out in `src/career/career.gd`.

## Career

**CAREER** in the menu takes your My Player from high school to the pros. Saved in `user://career_mode.json` (next to `my_player.json`); the ratings are the same My Player ratings, so career games and sims pay upgrade points too.

- **High school**: a 16-team state tournament, up to 4 games. A big enough showing (draft stock 62+) gets you drafted straight to the pros; otherwise you sign with a college picked by your stock.
- **College**: each year is a 64-team national tournament, up to 6 games. After a year with draft stock 40+ you choose DECLARE FOR THE DRAFT or STAY IN SCHOOL; after year 4 you are drafted.
- **Draft stock** (0 to 100): your overall, your average game score (per 3-minute quarters), rounds won and a title. Stock 80+ is the first pick, 0 the 60th; better picks go to worse teams.
- **Pro**: a 16-team league, 16-game seasons (every team plays once per game day), then the top 8 play best-of-3 series. Seasons repeat; team ratings drift a little each year.
- **PLAY NEXT GAME** plays it with the menu's quarter length, difficulty and YOU CONTROL. Every CPU player plays at his team's overall (high school teams 50 to 66, college 60 to 76, pro 72 to 85), so a high school game really is easier. **SIM NEXT GAME** sims it from team ratings and your overall; it pays half the game and win points.
- Leaving a game early (pause, Enter) does not count it: it is still your next game.

## Rules

Twos and threes, shot clock, out of bounds, backcourt, 8 and 5 second counts, quarters and overtime. Fouls: shooting fouls (with and-ones), charges, blocking and reach-in fouls, team fouls with two shots from the fifth of a quarter, and free throws with the shot meter. Goaltending and basket interference are called when a person touches a shot on its way down or on the rim.

## Online play

- **Host**: pick HOST ONLINE GAME. A lobby opens with a short code for your friends, the list of who has joined and their ping, and your own team and position. Press START GAME when everyone is in. People can still join and leave during the game.
- **Join**: pick JOIN ONLINE GAME, type your name and the host's code or address, pick a team and a position (ANY follows the ball; PG to C locks you to one player). Games on your own network are listed by themselves.
- Up to five people a team; the CPU plays every spot nobody holds. After a game everyone returns to the lobby, still connected.
- Over the internet the game asks the router to open its port by itself (UPnP). If the router says no, use Tailscale: see **[ONLINE.md](ONLINE.md)** for the steps, firewall notes and troubleshooting.

The host runs the match (`Match.tick`) and sends 30 snapshots a second; everyone else sends their `InputFrame`. Friends' screens blend between buffered snapshots, input packets repeat their last frames, and the shot meter is judged on what the shooter saw. All of it is in `src/net`, and the transport is one `MultiplayerPeer` created in `net_game.gd`, so ENet can be swapped for WebRTC or Steam later.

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
godot --headless -s tests/career_test.gd                   # My Player: ratings, points, save and load
godot --headless -s tests/career_test.gd -- --games=4      # plus games with your player at 60 and at 99 (--team: whole five)
godot --headless -s tests/career_mode_test.gd              # career: brackets, draft, schedule, standings, save and load (-- --careers=200: draft spread)
python3 tests/ai_stats.py --seeds 1-8 --minutes 3           # how realistic the CPU plays, averaged over seeds
godot res://main.tscn -- --autoplay --seed=3               # watch CPU vs CPU
godot res://main.tscn -- --autoplay --scenario=one_on_one --camera=close:9 --follow=0
godot --headless res://main.tscn -- --host --quit-after=14          # online test: a host ...
godot --headless res://main.tscn -- --join=127.0.0.1 --net-bot --quit-after=8   # ... and a joining bot
tests/net/run_meter_test.sh 60 20                          # online with simulated lag (see ONLINE.md)
```

My Player options for `main.tscn`: `--career=path.json` (another save), `--no-career`, `--lock` (MY PLAYER ONLY), `--my-player-screen`. Career: `--career-mode=path.json`, `--career-screen`, `--career-game` (straight into your next career game at `--minutes` / `--difficulty`).

Other options for `main.tscn`: `--home=MTMML --away=TTMML` (body types T, M, L per position), `--minutes=3`, `--difficulty=`, `--camera=drive`, `--slowmo=`, `--scenario=solo|run|layup|dunk|jumper|hook|ft|one_on_one|green1..green4` (a green three and celebration 1-4), `--meter=N` (show player N's meter while watching).

## The CPU

`src/core/ai/ai.gd` plays every spot nobody controls. Team play is worked out once a tick: who guards whom (natural matchups, a transition pick-up by the first man back, switches on pick and rolls), and which spot each attacker without the ball fills (top, two wings, two corners, the big on the far dunker spot), so the floor stays spread wherever the ball goes. On top of that:

- Offence: transition lanes and hit-ahead passes, a walked-up half court, pick and rolls (the big rolls, a guard pops), backdoor cuts against a defender who overplays, drive and kick with the wing drifting to the corner, post-ups for the bigs, catch-and-shoot threes, and shots picked by how open they are and how much shot clock is left. Passes are only thrown through lanes no defender can get a hand into, counting where the defenders are heading.
- Defence: sprint back in transition and fan out across the paint, ball - you - man positioning (up the line one pass away, help side two passes away, three-quarter the post), closeouts with a hand up, help on a drive, drop coverage by the screener's man.
- Rebounds: defenders find their man and box out; the bigs crash, the guards get back.

When watching CPU vs CPU every shooter's meter is shown, with the green window and the grade on the release.

## Not rebuilt yet

Three seconds, the move and jumpshot creator, and ragdoll falls. Animation is fully procedural; the mocap and motion matching from the old game are not used.
