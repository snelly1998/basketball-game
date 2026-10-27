# Online play plan

Goal: play with friends online, peer to peer, with the CPU filling empty spots.
PC only, no Steam required, distributed on itch.io first. Steam can come later.

## Model: host-authoritative

One player hosts. The host's game runs `game.tick()` exactly as single-player
does today and is the only place the rules, the shot rolls and the CPU run.

- **Clients send inputs.** Each tick a client sends its `PlayerInput`
  (`to_dict()` is already there) to the host, tagged with a tick number.
- **Host sends snapshots.** 20 to 30 times a second the host broadcasts player
  positions, velocities, facing, state and timers, the ball, score and clocks.
- **Clients interpolate** between snapshots about 100 ms behind, and predict
  only their own player's movement so steering feels instant.
- **Events** (shot released with its grade and contest, makes, steals,
  banners) go out as reliable RPCs so every screen shows the same feedback.
- **CPU fill-in.** Every slot without a human is driven by `AIBrain` on the
  host. When a friend joins mid-game they take over a CPU slot; when they drop,
  the CPU takes it back.

The stick figure rig runs on every machine from replicated state. The contest
check uses defender hand positions, so the host computes those itself from the
same pose code (it already does, since it renders the game too).

## Transport

Godot's high-level multiplayer API (`MultiplayerAPI`, RPCs) sits on top of a
swappable peer:

1. **WebRTC (`WebRTCMultiplayerPeer`)** for the default path. Gets through most
   home routers using free public STUN servers. Needs a small signaling server
   to exchange connection offers.
2. **ENet (`ENetMultiplayerPeer`)** as the fallback: direct IP join when the
   host forwards a port, or for LAN.

## Lobby browser

The signaling server doubles as the lobby list:

- A host registers a lobby (name, players, open slots, region) and keeps it
  alive with a heartbeat.
- The game's lobby menu lists open lobbies, and also has join-by-code.
- Joining asks the server to broker the WebRTC handshake with that host.

The server is tiny (a WebSocket service; a few dollars a month or a free tier
host). Behind it the game talks to a `LobbyBackend` interface, so a Steam lobby
and relay backend (via the GodotSteam plugin) can be swapped in later without
touching gameplay.

## Work order

1. Fixed 60 Hz tick with a tick counter (main.gd already steps at 60 Hz).
2. Snapshot serialise/apply for players, ball and match state.
3. ENet host/join on LAN to prove the loop.
4. Signaling + lobby server, WebRTC peer, lobby browser menu.
5. Client prediction for the local player, reconciliation, latency tuning.
