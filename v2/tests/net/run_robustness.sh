#!/usr/bin/env bash
# Lobby, restart, drop-in, a cut connection and a wrong address, all on one
# machine. Run from v2/:  tests/net/run_robustness.sh
set -u
G=${GODOT:-godot}
LOG=$(mktemp -d)
# a relay that goes silent from 12 s to 30 s (a pulled cable)
python3 tests/net/lag_proxy.py --listen 24611 --delay 40 --jitter 10 --loss 0.01 --blackout 12:18 > "$LOG/proxy.txt" 2>&1 &
PROXY=$!
# the host waits for 2 people, plays, goes back to the lobby at 20 s and starts again
$G --headless res://main.tscn -- --host-wait=3 --spectate --restart-at=20 --quit-after=45 > "$LOG/host.txt" 2>&1 &
HOST=$!
sleep 1.5
$G --headless res://main.tscn -- --join=127.0.0.1 --name=STEADY --team=0 --net-bot --quit-after=50 > "$LOG/steady.txt" 2>&1 &
$G --headless res://main.tscn -- --join=127.0.0.1:24611 --name=CUTOFF --team=1 --net-bot --quit-after=60 > "$LOG/cutoff.txt" 2>&1 &
sleep 14
# somebody drops in during the game
$G --headless res://main.tscn -- --join=127.0.0.1 --name=LATE --team=1 --lock=2 --net-bot --quit-after=20 > "$LOG/late.txt" 2>&1 &
# and somebody types an address where nobody is hosting
$G --headless res://main.tscn -- --join=127.0.0.1:24690 --name=LOST --quit-after=30 > "$LOG/lost.txt" 2>&1 &
wait $HOST
sleep 8
kill $PROXY 2>/dev/null
for f in host steady cutoff late lost; do echo "== $f"; grep -h "NET" "$LOG/$f.txt"; grep -h "SCRIPT ERROR" -A2 "$LOG/$f.txt" | head -6; done
