extends Node
## The Agora server as a process the world can start: Start where it isn't running, and starting it again after it
## stops to restart once nothing is running (it closes the connection with 4012 first: scripts/sidecar_client.gd).
## Only the game itself starts anything: not a headless run (a test or tool), a capture or a preview window.
##
## How it starts:
## - With the login item installed for this Agora home and port (AGORA_HOME/login-item.json, which
##   `agora-sidecar --install-login-item` writes), through its service manager: on macOS launchd
##   (`launchctl kickstart gui/<uid>/org.agentagora.server`), on Linux systemd (`systemctl --user start
##   agora-sidecar.service`). Either brings a login item's server back by itself after a restart. If it can't start it
##   (turned off in Login Items, the unit removed), the world starts the server itself.
## - Otherwise the world runs `uv run --project <this checkout>/sidecar agora-sidecar` itself, detached (its own
##   process group, deaf to hangups, so it outlives the world), with AGORA_STARTED_BY=world and its output appended
##   to AGORA_HOME/logs/server.log. A server started this way, or by hand in a terminal, is started again this way
##   once it has stopped to restart.
## - The world never handles the API key: the server reads it from the user's keyring itself (or from ANTHROPIC_API_KEY,
##   when the world was started with one). The offline test model starts again when the server last seen ran it,
##   or when AGORA_FAKE=1 is set for the world.
##
## `state` is "" (nothing under way), "starting", "restarting" or "failed"; `detail` says it in words, and the log
## (log_tail()) has the rest. A start is done when the connection is ready, and has failed when what it wrote to the
## log says so (the port taken, a crash, uv's own error) or when it takes longer than its limit.
signal changed

const LABEL := "org.agentagora.server"
const UNIT := "agora-sidecar.service"
## Seconds a start may take (the first run of uv may install the server's packages first), and a restart through
## launchd (it waits 15 s between two starts of a login item) or systemd (5 s).
const START_LIMIT := 90.0
const RESTART_LIMIT := 60.0
## Seconds to wait for a server that stopped to restart to let go of its port before starting the next one.
const OLD_SERVER_WAIT := 8.0
const LOG_CHECK := 0.5
const UV_PLACES := ["~/.local/bin/uv", "~/.cargo/bin/uv", "/opt/homebrew/bin/uv", "/usr/local/bin/uv"]
const STANDARD_PATH := ["/opt/homebrew/bin", "/usr/local/bin", "/usr/bin", "/bin", "/usr/sbin", "/sbin"]
## Starts its arguments in the background in their own process group (set -m), ignoring hangups, with output
## appended to the log ($1); the shell itself exits at once. Every value is an argument, never part of the script.
const SPAWN := 'log=$1; shift; mkdir -p "$(dirname "$log")"; trap "" HUP; set -m; "$@" >>"$log" 2>&1 </dev/null &'
## What the server logs when it gives up at start (uv's own errors begin "error:", and a crash before the server could
## log anything ends in a traceback).
const GAVE_UP := ["The Hyprtown server stopped", "so this one is not starting"]
const LOG_LINES := 400

var world: Node3D
var sidecar: Node
var state := ""
var detail := ""
## "launchd", "systemd" or "world": how the start under way was made.
var how := ""
## Seconds since the world started (now()) when the start began, and how long it may take.
var began := 0.0
var limit := 0.0
## The log's length when the start began: only what came after is this start's.
var log_from := 0
var log_clock := 0.0
## launchctl or systemctl, or the shell that starts the server in the background: its process while it runs (each
## returns at once).
## They are started directly with their arguments, never through a shell's command line, so no value is parsed.
var job := 0
## A restart: the server that stopped (its pid) must let go of the port before the next one starts.
var old_pid := 0
var wait_old_until := -1.0
## The commit the server ran before a restart, to say what it runs now; the restart is announced on its next status.
var restarted_from := ""
var announce := false
## The server and files the "code changed" offer was made for, so it is made once.
var offered := ""
## How often the connection is tried when nothing is being started.
var normal_retry := 3.0
## The game starts the server by itself when it opens and none is answering, so opening the game is enough to have
## a server: once, a few seconds in, so a server already running is found first.
const AUTO_START_AFTER := 4.0
var opened_at := -1.0
var auto_start_done := false

func setup(owner_world: Node3D) -> void:
	world = owner_world
	sidecar = world.sidecar
	normal_retry = sidecar.retry_seconds
	sidecar.state_changed.connect(on_state)
	sidecar.server_changed.connect(on_server)

## The game itself may start the server: not a headless run, a capture, a preview window or a tool's copy of the world.
func active() -> bool:
	var options: Dictionary = world.launch_options()
	return DisplayServer.get_name() != "headless" and world == get_tree().current_scene and sidecar.enabled \
		and not options.has("capture") and not options.has("preview")

func busy() -> bool:
	return state in ["starting", "restarting"]

static func now() -> float:
	return Time.get_ticks_msec() / 1000.0

# ---- starting ------------------------------------------------------------------------------------------------------

## Start (the offline cards, the chat's caption, About): starts the server when it isn't running.
func start() -> void:
	if sidecar.is_ready() or busy():
		return
	if not active():
		world.ui.toast("Only the game itself starts the Hyprtown server.")
		return
	begin("starting", "Starting the Hyprtown server…", START_LIMIT)
	launch(true)

## Restart when idle (About, the code-changed offer): the server restarts once nothing is running.
func restart_when_idle() -> void:
	if sidecar.restart_when_idle():
		world.ui.toast("The Hyprtown server restarts once nothing is running.")
	else:
		world.ui.toast("Not sent: the Hyprtown server is offline.")

func call_off_restart() -> void:
	if not sidecar.restart_when_idle(true):
		world.ui.toast("Not sent: the Hyprtown server is offline.")

func begin(next: String, words: String, seconds: float) -> void:
	state = next
	detail = words
	began = now()
	limit = seconds
	log_from = log_size()
	log_clock = 0.0
	sidecar.retry_seconds = 1.0
	changed.emit()

## Through the login item's service manager when it is here (`login_ok`), otherwise the world starts it.
func launch(login_ok: bool) -> void:
	var item := login_item() if login_ok else {}
	if not item.is_empty():
		if item.get("kind", "") == "systemd":
			how = "systemd"
			run_job(systemctl(), PackedStringArray(["--user", "start", UNIT]))
		else:
			how = "launchd"
			run_job(launchctl(), PackedStringArray(["kickstart", "%s/%s" % [item["domain"], LABEL]]))
		return
	var uv := find_uv()
	if uv == "":
		fail("uv, which runs it, isn't installed where the world looks (%s)" % ", ".join(UV_PLACES))
		return
	how = "world"
	var arguments := PackedStringArray(["-c", SPAWN, "agora-server", log_path(), "/usr/bin/env", "PATH=" + search_path(uv),
		"AGORA_HOME=" + sidecar.home_dir(), "AGORA_PORT=%d" % sidecar.port, "AGORA_STARTED_BY=world", "PYTHONUNBUFFERED=1"])
	if fake():
		arguments.append("AGORA_FAKE=1")
	arguments.append_array([uv, "run", "--project", repo().path_join("sidecar"), "agora-sidecar"])
	run_job("/bin/sh", arguments)

func run_job(path: String, arguments: PackedStringArray) -> void:
	job = OS.create_process(path, arguments)
	if job <= 0:
		job = 0
		fail("%s couldn't be run" % path.get_file())

func check_job() -> void:
	var code := OS.get_process_exit_code(job)
	job = 0
	if code == 0 or not busy():
		return
	if how in ["launchd", "systemd"]:
		# The service manager couldn't start the login item (turned off in Login Items, the unit removed or failing):
		# the world starts it instead.
		print("%s exited %d; the world starts the Hyprtown server itself." % [
			"launchctl kickstart" if how == "launchd" else "systemctl --user start", code])
		launch(false)
		return
	fail("the shell that starts it exited %d" % code)

## Done: the server answers.
func finish() -> void:
	var was := state
	state = ""
	detail = ""
	wait_old_until = -1.0
	sidecar.retry_seconds = normal_retry
	announce = was == "restarting"
	changed.emit()

func fail(why: String) -> void:
	var restarting := state == "restarting"
	state = "failed"
	detail = ("The Hyprtown server didn't come back: %s" if restarting else "The Hyprtown server didn't start: %s") % why.trim_suffix(".")
	wait_old_until = -1.0
	sidecar.retry_seconds = normal_retry
	changed.emit()
	if restarting:
		world.ui.toast(detail + ".", "View log", world.ui.show_server_log, 12.0)

func _process(delta: float) -> void:
	if opened_at < 0.0:
		opened_at = now()
	if not auto_start_done and now() - opened_at >= AUTO_START_AFTER:
		auto_start_done = true
		if active() and state == "" and not sidecar.is_ready() and sidecar.state == "offline":
			start()
	if job > 0 and not OS.is_process_running(job):
		check_job()
	if not busy():
		return
	if wait_old_until >= 0.0 and (old_server_gone() or now() >= wait_old_until):
		wait_old_until = -1.0
		launch(true)
	log_clock -= delta
	if log_clock <= 0.0:
		log_clock = LOG_CHECK
		var gave_up := gave_up_line()
		if gave_up != "":
			fail(gave_up)
			return
	if now() - began > limit:
		fail("nothing answered on port %d after %d seconds" % [sidecar.port, int(limit)])

## The connection changed: a start is done when it is ready; a server that closed it to restart is expected back.
func on_state(next: String, _detail: String) -> void:
	if next == "ready":
		if state != "":
			finish()
		return
	if not sidecar.restarting or busy():
		return
	var last: Dictionary = sidecar.server
	var managed: bool = last.get("managed", false)
	if not managed and not active():
		return  # nobody here starts it again: the offline cards offer Start
	restarted_from = str(last.get("commit", ""))
	begin("restarting", "The Hyprtown server is restarting…", RESTART_LIMIT if managed else START_LIMIT)
	if managed:
		# launchd or systemd starts a login item's server again by itself.
		how = "systemd" if login_item().get("kind", "") == "systemd" else "launchd"
	else:
		# Started by the world or in a terminal: the world starts the next one, once this one has let go of the port.
		old_pid = int(last.get("pid", 0))
		wait_old_until = now() + OLD_SERVER_WAIT

## Each status from the server: the first after a restart says what it runs now; code changed since it started
## restarts it once nothing is running (once for the same files), with "Not now" to call that off.
func on_server(server: Dictionary) -> void:
	if announce:
		announce = false
		var commit := str(server.get("commit", ""))
		if commit != "" and commit != restarted_from:
			world.ui.toast("The Hyprtown server restarted: it runs %s now." % commit)
		else:
			world.ui.toast("The Hyprtown server restarted.")
	var code: Dictionary = server.get("code", {})
	if not code.get("changed", false) or str(server.get("restart", {}).get("state", "")) != "" or not active():
		return
	var key := "%s:%s" % [server.get("pid", ""), ",".join(code.get("files", []))]
	if key == offered:
		return
	offered = key
	# It restarts onto the new code by itself, once nothing is running; "Not now" calls it off.
	if sidecar.restart_when_idle():
		world.ui.toast("The Hyprtown server runs older code: it restarts onto the new code once nothing is running.",
			"Not now", call_off_restart, 12.0)

# ---- where things are ----------------------------------------------------------------------------------------------

func log_path() -> String:
	return sidecar.home_dir().path_join("logs").path_join("server.log")

## The login item, when it is installed for this Agora home and the port this world uses: its record, or {}. A
## LaunchAgent (macOS) names its launchd domain and plist; a systemd user service (Linux) its unit file.
func login_item() -> Dictionary:
	return login_record(read_json(sidecar.home_dir().path_join("login-item.json")), sidecar.port)

static func login_record(record: Variant, port: int) -> Dictionary:
	if not record is Dictionary or int(record.get("port", 8765)) != port:
		return {}
	if str(record.get("kind", "")) == "systemd":
		var unit := str(record.get("unit", ""))
		return record if unit.get_file() == UNIT and FileAccess.file_exists(unit) else {}
	var domain := str(record.get("domain", ""))
	if RegEx.create_from_string("^gui/[0-9]+$").search(domain) == null or not FileAccess.file_exists(str(record.get("plist", ""))):
		return {}
	return record

static func launchctl() -> String:
	var configured := OS.get_environment("AGORA_LAUNCHCTL")
	return configured if configured != "" else "/bin/launchctl"

static func systemctl() -> String:
	var configured := OS.get_environment("AGORA_SYSTEMCTL")
	return configured if configured != "" else "/usr/bin/systemctl"

## This checkout: the server the world starts runs the same code as the world.
static func repo() -> String:
	return ProjectSettings.globalize_path("res://").trim_suffix("/")

func fake() -> bool:
	return OS.get_environment("AGORA_FAKE") == "1" or bool(sidecar.server.get("fake", false))

## The uv the last server or the login item ran with, else the usual places (pip's own for each Python too), else the
## world's PATH: a world opened from the Dock has only the system's.
func find_uv() -> String:
	var candidates: Array = []
	for record_name in ["server.json", "login-item.json"]:
		var record = read_json(sidecar.home_dir().path_join(record_name))
		if record is Dictionary:
			candidates.append(str(record.get("uv", "")))
	var home := OS.get_environment("HOME")
	for place in UV_PLACES:
		candidates.append(home.path_join(place.trim_prefix("~/")))
	var pythons := home.path_join("Library/Python")
	if DirAccess.dir_exists_absolute(pythons):
		for version in DirAccess.get_directories_at(pythons):
			candidates.append(pythons.path_join(version).path_join("bin/uv"))
	for folder in OS.get_environment("PATH").split(":", false):
		candidates.append(folder.path_join("uv"))
	for candidate in candidates:
		if candidate.is_absolute_path() and FileAccess.file_exists(candidate):
			return candidate
	return ""

## PATH for the server: uv's folder, the world's own PATH, then the usual places (git and gh live in them).
static func search_path(uv: String) -> String:
	var folders := PackedStringArray([uv.get_base_dir()])
	for folder in OS.get_environment("PATH").split(":", false) + PackedStringArray(STANDARD_PATH):
		if not folders.has(folder):
			folders.append(folder)
	return ":".join(folders)

## The server that stopped to restart has gone: its record is gone or names another process.
func old_server_gone() -> bool:
	var record = read_json(sidecar.home_dir().path_join("server.json"))
	return not record is Dictionary or int(record.get("pid", 0)) != old_pid

## A JSON file's contents, or null when it is missing or doesn't parse (quietly: neither is an error here).
static func read_json(path: String) -> Variant:
	if not FileAccess.file_exists(path):
		return null
	var json := JSON.new()
	return json.data if json.parse(FileAccess.get_file_as_string(path)) == OK else null

# ---- the log -------------------------------------------------------------------------------------------------------

func log_size() -> int:
	var file := FileAccess.open(log_path(), FileAccess.READ) if FileAccess.file_exists(log_path()) else null
	return file.get_length() if file else 0

## What the log says from `from` on (at most the last 256 KB), or "".
func log_text(from: int = 0) -> String:
	var file := FileAccess.open(log_path(), FileAccess.READ) if FileAccess.file_exists(log_path()) else null
	if file == null:
		return ""
	var length := file.get_length()
	if from > length:
		from = 0  # set aside meanwhile (server.log.1): this is a new log
	var start := maxi(from, length - 256 * 1024)
	if start >= length:
		return ""
	file.seek(start)
	return file.get_buffer(length - start).get_string_from_utf8()

## The log's last `count` lines.
func log_tail(count: int = LOG_LINES) -> String:
	var lines := log_text().split("\n")
	if lines.size() > 0 and lines[-1] == "":
		lines.remove_at(lines.size() - 1)
	return "\n".join(lines.slice(maxi(0, lines.size() - count)))

## A line this start wrote that ends it: the server giving up, uv's own error, or a crash. "" while there is none.
func gave_up_line() -> String:
	var lines := log_text(log_from).split("\n", false)
	for line in lines:
		var text := line.strip_edges()
		if text.begins_with("error:"):
			return "uv said “%s”" % text.trim_prefix("error:").strip_edges().left(160)
		for words in GAVE_UP:
			if text.contains(words):
				# What it said, without the log's date and time.
				var parts := text.split(" ", true, 2)
				return (parts[2] if parts.size() == 3 and parts[0].length() == 10 else text).left(200)
		if text.begins_with("Traceback (most recent call last)"):
			return "it crashed: %s" % lines[-1].strip_edges().left(160)
	return ""
