#!/bin/bash
# Runs the world's tests and fails if any of them fails. A Godot run keeps going after a failed assert(): it
# prints SCRIPT ERROR and skips the rest of that function. Each test ends with Wait.done() (tests/wait.gd), which
# prints PASS and exits 0 only when the run logged no error; the verdict here is also the log's: exit 0, a PASS
# line, and no SCRIPT ERROR or ERROR line.
#   tools/run_tests.sh                 # smoke, reload, navigation, pages, chat, voice, walks, browser, behaviors,
#                                      # the Nordic buildings, characters and interiors (the Workshop's too), the Nordic world, its sky display and its judging
#                                      # views and its places, that nothing in it floats, its seating, its life and its weather, the thesis prototypes, the agent screen
#                                      # and how its bodies move, agents talking and Genesis on its rounds, and the agents seen at
#                                      # their work only from their records, agents coming to find you, the task board and charts (headless, offline)
#   tools/run_tests.sh chat_test       # just these
#   tools/run_tests.sh --all           # also the walk probe
# The world's baked scene is generated, not committed: when it is missing, it is baked first.
#   tools/run_tests.sh --all --e2e     # and the end-to-end conversation test against a throwaway --fake server, and that
#                                      # the world keeps hearing it after a change loads in place (connection_reload_test)
# Every run stays off the user's live Agora server: the tests set AGORA_PORT=1 themselves, and --e2e starts
# its own offline server on a spare port with a throwaway home and a throwaway clone of this repository.
cd "$(dirname "$0")/.." || exit 1
. tools/godot_path.sh
logs=$(mktemp -d "${TMPDIR:-/tmp}/agora-tests.XXXXXX")
all=false
e2e=false
names=()
for arg in "$@"; do
	case $arg in
		--all) all=true ;;
		--e2e) e2e=true ;;
		*) names+=("${arg%.gd}") ;;
	esac
done
[ ${#names[@]} -eq 0 ] && names=(smoke_test reload_test navigation_test pages_test permissions_test chat_test voice_test walks_test browser_test behaviors_test nameplate_test nordic_buildings_test nordic_characters_test character_fit_test nordic_interiors_test nordic_test nordic_views_test places_test nordic_grounded_test sky_display_test world_browser_test seating_test nordic_life_test nordic_life_2_test nordic_life_3_test nordic_weather_test thesis_protos_test usability_2_test thesis_leftovers_test agent_screens_test mailman_test work_poses_test lab_test claude_code_test claude_code_terminal_test mason_buildings_test movement_test agent_walks_test ground_contact_test talk_test council_test finds_test board_page_test charts_test)
failed=0

# Runs Godot on one script and returns its exit code. A failed assert() abandons the rest of its function,
# quit() included, so a failing test can hang until its own watchdog: stop it a few seconds after its first
# SCRIPT ERROR instead (the verdict is FAIL either way, and the log keeps the error and what followed).
run_godot() {  # seconds, log, godot args...
	local limit=$1 log=$2
	shift 2
	"$GODOT" "$@" > "$log" 2>&1 &
	local pid=$! grace=-1
	for _ in $(seq 1 "$limit"); do
		sleep 1
		kill -0 $pid 2>/dev/null || { wait $pid; return $?; }
		if [ $grace -lt 0 ] && grep -q '^SCRIPT ERROR' "$log"; then grace=3; fi
		if [ $grace -ge 0 ]; then
			[ $grace -eq 0 ] && { kill $pid 2>/dev/null; wait $pid 2>/dev/null; echo "STOPPED after a SCRIPT ERROR" >> "$log"; return 1; }
			grace=$((grace - 1))
		fi
	done
	kill $pid 2>/dev/null
	wait $pid 2>/dev/null
	echo "TIMEOUT after ${limit}s" >> "$log"
	return 124
}

# A log passes when the run exited 0, printed PASS (or the probe's all-clear), and printed no error.
verdict() {  # name, exit code, log, pass pattern
	local name=$1 code=$2 log=$3 pass=$4
	local errors
	errors=$(grep -cE '^(SCRIPT )?ERROR' "$log")
	if [ "$code" -ne 0 ] || [ "$errors" -gt 0 ] || ! grep -qE "$pass" "$log"; then
		echo "FAIL  $name  (exit $code, $errors error lines)  $log"
		grep -E -A4 '^(SCRIPT )?ERROR' "$log" | head -24 | sed 's/^/      /'
		grep -qE "$pass" "$log" || echo "      (no line matching: $pass)"
		failed=$((failed + 1))
	else
		echo "ok    $name"
	fi
}

# The world's scene, baked if missing, before anything that loads it (every test that opens the world).
nordic_baked() {
	[ -f scenes/nordic_environment.scn ] && return 0
	echo "Baking the world first (scenes/nordic_environment.scn)..."
	"$GODOT" --headless --path . --script tools/bake_environment.gd > "$logs/nordic_bake.log" 2>&1
}
nordic_baked || echo "      (the bake failed: $logs/nordic_bake.log)"

for name in "${names[@]}"; do
	log="$logs/$name.log"
	# The movement test watches minutes of routines in simulated time: a fixed 1/60 s a frame, as fast as the machine runs.
	fixed=()
	[ "$name" = movement_test ] || [ "$name" = agent_walks_test ] && fixed=(--fixed-fps 60)
	run_godot 300 "$log" --headless "${fixed[@]}" --path . --script "tests/$name.gd"
	verdict "$name" $? "$log" '^PASS'
done

# The world browser's pictures on the GPU (mipmaps, the main thread's cost of an animating 4K page) need a window:
# where the browser is built and there is a display, world_browser_test runs once more in one (`-- --gpu`), through
# gpu-slot when this machine has it (a few GPU-heavy runs at a time). Elsewhere it is said to be skipped.
if [[ " ${names[*]} " == *" world_browser_test "* ]]; then
	if [ -f addons/agora_browser/bin/linux/libagora_browser.so ] && { [ -n "${WAYLAND_DISPLAY:-}" ] || [ -n "${DISPLAY:-}" ]; }; then
		slot=$(command -v gpu-slot || { [ -x "$HOME/.local/bin/gpu-slot" ] && echo "$HOME/.local/bin/gpu-slot"; } || true)
		log="$logs/world_browser_gpu.log"
		$slot timeout 300 "$GODOT" --path . --script tests/world_browser_test.gd -- --gpu > "$log" 2>&1
		verdict world_browser_gpu $? "$log" '^PASS'
	else
		echo "skip  world_browser_gpu  (needs the browser built and a display)"
	fi
fi

if $all; then
	log="$logs/walk_probe.log"
	run_godot 300 "$log" --headless --fixed-fps 60 --path . --script tools/walk_probe.gd
	verdict walk_probe $? "$log" '^WALK done: 0 of'
fi

if $e2e; then
	# The throwaway home and clone live in this run's folder, and the clone goes as soon as the test ends.
	home="$logs/e2e"
	mkdir -p "$home"
	git clone -q . "$home/repo"
	# A free port, so runs in parallel (several agents at once) never meet on one server.
	port=$(python3 -c 'import socket; s = socket.socket(); s.bind(("127.0.0.1", 0)); print(s.getsockname()[1]); s.close()')
	AGORA_HOME="$home" AGORA_PORT=$port AGORA_REPO="$home/repo" AGORA_RUN_SPEED=8 \
		uv run --project sidecar agora-sidecar --fake > "$logs/e2e_server.log" 2>&1 &
	server=$!
	sleep 5
	log="$logs/conversation_test.log"
	AGORA_HOME="$home" AGORA_PORT=$port AGORA_REPO="$home/repo" \
		run_godot 600 "$log" --headless --path . --script tests/conversation_test.gd
	code=$?
	verdict conversation_test $code "$log" '^PASS'
	# A change loading in place keeps the world hearing the same server: greeted again, and what it says next arrives.
	log="$logs/connection_reload_test.log"
	AGORA_HOME="$home" AGORA_PORT=$port AGORA_REPO="$home/repo" \
		run_godot 300 "$log" --headless --path . --script tests/connection_reload_test.gd
	verdict connection_reload_test $? "$log" '^PASS'
	# Builder's hall's agent screen against the same server: the pages it would load are the server's, from its records.
	log="$logs/agent_screens_server.log"
	AGORA_HOME="$home" AGORA_PORT=$port AGORA_REPO="$home/repo" \
		run_godot 300 "$log" --headless --path . --script tests/agent_screens_test.gd -- --server
	code=$?
	kill $server 2>/dev/null
	wait $server 2>/dev/null
	rm -rf "$home/repo" "$home/worktrees"
	verdict agent_screens_server $code "$log" '^PASS'
fi

if [ $failed -gt 0 ]; then
	echo "$failed failed. Logs: $logs"
	exit 1
fi
# Nothing to read when everything passed: leave no folder behind (a day of runs used to fill the disk).
rm -rf "$logs"
echo "All passed."
