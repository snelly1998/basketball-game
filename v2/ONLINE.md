# Playing online with friends

One person **hosts** and everyone else **joins**. The host's computer runs the game; friends send their controller and see what the host's game sends back. Every spot nobody plays is CPU, so 1v1 up to 5v5 with friends all work. Everyone needs the same build of the game.

## Quick start

1. **Host**: on the title screen set the line-ups, quarter length and difficulty, then pick **HOST ONLINE GAME**. A lobby opens with a **code** (like `3K9F-2QA`) and your addresses under TELL YOUR FRIENDS.
2. **Friends**: pick **JOIN ONLINE GAME**, type your name and the host's code (or address), choose a team and position, and press **CONNECT**. Games on the same home network show up in the list by themselves, so no typing is needed there.
3. Everyone shows up in the host's PLAYERS list with their ping. Anyone can change team or position in the lobby.
4. The host presses **START GAME**. People can still join (or leave) after the start; the CPU takes over a spot when someone leaves.
5. When the game ends (or the host quits it from pause), everyone goes back to the lobby, still connected, ready for the next one.

**POSITION**: ANY means control follows the ball like in single player. PG, SG, SF, PF or C locks you to that player for the whole game, like a pro-am. Two teammates cannot lock the same position.

## Friends who are not in your house

Your home router blocks people from outside by default. There are three ways around it, easiest first.

### 1. Automatic (UPnP): nothing to do, when it works

When you host, the game asks your router to open its port by itself. The lobby says **"Router opened port 24601"** and shows an **INTERNET** code: give your friends that one. Many home routers allow this. If the lobby says the router did not open the port, use Tailscale below. It also will not work if your internet provider shares one address between many homes (CGNAT), which is common on mobile and some fiber or satellite plans.

### 2. Tailscale: works almost everywhere, free, about 5 minutes once

Tailscale puts your computers on a private network over the internet, so the game sees your friends as if they were in the same house. No router settings.

1. Everyone installs Tailscale from https://tailscale.com/download and signs in.
2. The host invites friends to their tailnet: in the Tailscale admin console, **Users > Invite users** (or share just the host's computer with **Share** on the Machines page).
3. Host the game. The lobby shows a **TAILSCALE** address (it starts with `100.`) and its code at the top of TELL YOUR FRIENDS. Friends join with that code or address.

ZeroTier or Radmin VPN work the same way: join the same network and use the address the lobby shows for it.

### 3. Port forwarding by hand

In your router's settings, forward **UDP port 24601** to the host computer's home address (the HOME NETWORK address in the lobby). Friends then join with your public address, which you can find by searching "what is my IP".

## Windows Firewall

The first time you host, Windows asks whether to let the game use the network. Tick **Private networks** (and **Public** if you play over Tailscale on a network Windows calls public) and press **Allow**. If you clicked Cancel by mistake: Start > "Allow an app through Windows Firewall" > find the game (or Godot) and tick both boxes.

## If something goes wrong

| What you see | What to do |
| --- | --- |
| "No game answered at ..." | Check the code or address, that the host is in the lobby or a game, and the firewall prompt above. Friends outside the house need one of the three ways above. |
| "different version of the game" | Everyone needs the same build: send your friends the same export. |
| "Could not host: port 24601 is in use" | Another copy of the game is already hosting on this computer. Close it. |
| A friend's ping is red (over 160 ms) | It is playable, but the shot meter only allows for up to about 0.4 s of total delay, and a shot released after the shooter lands goes up as a bad release. Tailscale picks a direct route when it can, which is usually the fastest. |
| "Lost the connection to the host" | The host quit or someone's internet dropped. A friend whose connection goes quiet for about 6 seconds is removed and the CPU takes their player. |

## How it works (for the curious)

- The host runs the real match at 60 ticks a second and sends each friend 30 snapshots a second (about 1.3 kB each, so about 40 kB/s per friend upload for the host). Friends send their input 60 times a second (each packet repeats the last 4 frames, so a lost packet loses no button press).
- Friends' screens show the game a few ticks behind the newest snapshot and blend between two real snapshots. The gap grows by itself when packets arrive unevenly, so movement stays smooth instead of stuttering.
- **Shot meter**: what you see on your screen is what counts. Your release carries the meter time you saw, and the host allows for your delay. In tests with a simulated 150 ms ping, a bot that releases at the top of the meter on its screen got 10 PERFECT out of 10. Without this it got 0 of 11, and even on a home network it got 0 of 10.
- Everything is in `src/net`. The connection is one `MultiplayerPeer` (ENet), so Steam or WebRTC can replace it later for a lobby browser and join codes that need no address at all. That needs a small server or Steam, which is why it is not done yet.

## Testing it on one computer

From the `v2` folder:

```
tests/net/run_meter_test.sh 60 20        # shot meter with 60 ms each way, 20 ms jitter (add --no-lag-comp to compare)
tests/net/run_lag_test.sh 60 25 0.03     # a lobby, 3 friends (2 through the laggy relay), a full game
tests/net/run_robustness.sh              # restart to the lobby, a late joiner, a pulled cable, a wrong address
python3 tests/net/lag_proxy.py --listen 24611 --delay 50 --jitter 20 --loss 0.02   # play through it yourself:
godot res://main.tscn -- --join=127.0.0.1:24611
```

Command line options: `--host` (start at once, no lobby), `--host-wait=N` (lobby, start when N people are in), `--join=ADDRESS_OR_CODE`, `--name=`, `--team=0|1`, `--lock=-1..4`, `--port=`, `--spectate` (the host only watches), `--net-bot[=walk|shooter]`, `--net-log`, `--net-drill`, `--restart-at=SECONDS`, `--no-lag-comp`, `--no-upnp`.
