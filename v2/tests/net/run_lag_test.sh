#!/usr/bin/env bash
# Plays a hosted game with three joiners on one machine, two of them through a
# laggy relay, and prints what each side saw. Run from v2/:
#   tests/net/run_lag_test.sh [delay_ms] [jitter_ms] [loss] [extra host args]
# Shooter bots release when the meter they see is full, so a good result is
# mostly PERFECT grades for them even with lag.
set -u
DELAY=${1:-60}; JITTER=${2:-25}; LOSS=${3:-0.03}; shift $(( $# < 3 ? $# : 3 ))
G=${GODOT:-godot}
LOG=$(mktemp -d)
python3 tests/net/lag_proxy.py --listen 24611 --delay "$DELAY" --jitter "$JITTER" --loss "$LOSS" > "$LOG/proxy.txt" 2>&1 &
PROXY=$!
$G --headless res://main.tscn -- --host-wait=4 --spectate --name=HOST --net-log --minutes=1 --quit-after=70 "$@" > "$LOG/host.txt" 2>&1 &
HOST=$!
sleep 1.5
$G --headless res://main.tscn -- --join=127.0.0.1:24611 --name=LAGGY1 --team=1 --net-bot=shooter --quit-after=66 > "$LOG/c1.txt" 2>&1 &
$G --headless res://main.tscn -- --join=127.0.0.1:24611 --name=LAGGY2 --team=0 --lock=4 --net-bot=shooter --quit-after=66 > "$LOG/c2.txt" 2>&1 &
$G --headless res://main.tscn -- --join=127.0.0.1 --name=LOCAL --team=1 --net-bot=shooter --quit-after=66 > "$LOG/c3.txt" 2>&1 &
wait $HOST
sleep 2
kill $PROXY 2>/dev/null
grep -h "NET" "$LOG"/host.txt "$LOG"/c*.txt
grep -h "SCRIPT ERROR" -A2 "$LOG"/*.txt | head -20
echo "logs: $LOG"
