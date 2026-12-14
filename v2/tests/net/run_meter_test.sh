#!/usr/bin/env bash
# Shot meter over a laggy connection: the host keeps giving two remote shooter
# bots the ball; they release when the meter on THEIR screen is full. Prints
# how the host graded them. Run from v2/:  tests/net/run_meter_test.sh [delay] [jitter] [host args]
set -u
DELAY=${1:-60}; JITTER=${2:-20}; shift $(( $# < 2 ? $# : 2 ))
G=${GODOT:-godot}
LOG=$(mktemp -d)
python3 tests/net/lag_proxy.py --listen 24611 --delay "$DELAY" --jitter "$JITTER" --loss 0.02 > "$LOG/proxy.txt" 2>&1 &
PROXY=$!
$G --headless res://main.tscn -- --host-wait=3 --spectate --net-log --net-drill --quit-after=75 "$@" > "$LOG/host.txt" 2>&1 &
HOST=$!
sleep 1.5
$G --headless res://main.tscn -- --join=127.0.0.1:24611 --name=LAGGY --team=1 --net-bot=shooter --quit-after=72 > "$LOG/c1.txt" 2>&1 &
$G --headless res://main.tscn -- --join=127.0.0.1 --name=LOCAL --team=0 --net-bot=shooter --quit-after=72 > "$LOG/c2.txt" 2>&1 &
wait $HOST
sleep 1
kill $PROXY 2>/dev/null
grep -h "shots=" "$LOG"/host.txt
grep -h "snaps=" "$LOG"/c*.txt
grep -h "SCRIPT ERROR" -A2 "$LOG"/*.txt | head -20
