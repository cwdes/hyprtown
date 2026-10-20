#!/bin/bash
# Run Godot with a hard timeout so a hung window never blocks a session.
#   tools/run_godot.sh <seconds> <logfile> <godot args...>
# e.g. tools/run_godot.sh 120 /tmp/shot.log --path . --resolution 1600x1000 --script tools/shot.gd -- --out=/tmp/x
. "$(dirname "$0")/godot_path.sh"
limit=$1; log=$2; shift 2
"$GODOT" "$@" > "$log" 2>&1 &
pid=$!
for _ in $(seq 1 "$limit"); do sleep 1; kill -0 $pid 2>/dev/null || { wait $pid; exit $?; }; done
kill $pid 2>/dev/null; echo "TIMEOUT after ${limit}s" >> "$log"; exit 124
