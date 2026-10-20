extends RefCounted
## The Agora server in the interface: its status and controls under About's connection line, Start wherever it isn't
## running (the offline cards), and its log in the 2D reader. Everything shown comes from the server's own status
## (sidecar_client.gd's `server`) or from what the world is doing to start it (scripts/agora_server.gd); each part
## follows them in place.
##   About > … Connection > ServerDetails [ServerFacts, KeyLine, LoginLine, CodeChanged, RestartWaiting, ServerActions
##                                         [RestartWhenIdle | CallOffRestart, ViewLog]]   (connected)
##                                        [StartServer, TerminalStart, ViewLog]             (offline)
##   an offline card > StartServer [Start | TryAgain, StartState, ViewLog]
##   Agora server log (a page) > ServerLog, LogActions [Refresh]
##   About > … Connection > GitHub (scripts/ui/pages/github.gd: main against GitHub, Check GitHub, Publish)
const Tokens = preload("res://scripts/ui/tokens.gd")
const Kit = preload("res://scripts/ui/kit.gd")
const Records = preload("res://scripts/ui/records.gd")
const AgoraServer = preload("res://scripts/agora_server.gd")
const GitHub = preload("res://scripts/ui/pages/github.gd")
const START_COMMAND := "uv run --project sidecar agora-sidecar"
const INSTALL_COMMAND := "uv run --project sidecar agora-sidecar --install-login-item"
const STARTED_BY := {"login-item": "by the login item", "world": "by the world", "terminal": "in a terminal"}

var ui: CanvasLayer
## About's part, rebuilt in place while About is open.
var details: VBoxContainer
## GitHub's part of About and the Approvals card for publishing (its own column, not rebuilt with the status above).
var github := GitHub.new()

func setup(owner_ui: CanvasLayer) -> void:
	ui = owner_ui
	github.setup(owner_ui)
	ui.sidecar.server_changed.connect(func(_server: Dictionary): refresh())
	ui.sidecar.state_changed.connect(func(_state: String, _detail: String): refresh())
	starter().changed.connect(refresh)

func starter() -> Node:
	return ui.world.agora_server

# ---- About ---------------------------------------------------------------------------------------------------------

## The server's own part of About, under the connection line in `parent`.
func build(parent: Node) -> void:
	details = Kit.column(parent, 10)
	details.name = "ServerDetails"
	fill()
	github.build(parent)

func refresh() -> void:
	if ui.current_view == "about" and is_instance_valid(details):
		fill()

func fill() -> void:
	for child in details.get_children():
		details.remove_child(child)
		child.queue_free()
	var server: Dictionary = ui.sidecar.server
	if not ui.sidecar.is_ready():
		offline(details)
		return
	if server.is_empty():
		return  # a server from before it reported its status: the connection line says what is known
	# The facts line up with the words of the status lines around them (after their dot), so they read as one list.
	var inset := MarginContainer.new()
	inset.add_theme_constant_override("margin_left", 16)
	details.add_child(inset)
	var facts := Kit.column(inset, 2)
	facts.name = "ServerFacts"
	var started := "Started %s %s." % [Records.format_time(str(server.get("started_at", ""))),
		STARTED_BY.get(str(server.get("started_by", "")), "in a terminal")]
	Kit.paragraph(facts, started, "Callout")
	if str(server.get("commit", "")) != "":
		var code := "Running %s · %s" % [server["commit"], str(server.get("subject", ""))]
		if server.get("dirty", false):
			code += " (with uncommitted changes)"
		var running := Kit.paragraph(facts, code, "Callout")
		running.tooltip_text = str(server.get("repo", ""))
		running.mouse_filter = Control.MOUSE_FILTER_PASS
	key_line(details, server.get("key", {}))
	login_line(details, server.get("login_item", {}))
	var changed: Dictionary = server.get("code", {})
	if changed.get("changed", false):
		var files: Array = changed.get("files", []).map(func(path): return str(path).get_file())
		var listed := ", ".join(files.slice(0, 4)) + (" and %d more" % (files.size() - 4) if files.size() > 4 else "")
		Kit.status_line(details, "Its code changed since it started (%s): restart it to run the new code." % listed,
			Tokens.NEEDS_YOU).name = "CodeChanged"
	var restart: Dictionary = server.get("restart", {})
	var waiting := str(restart.get("state", "")) == "waiting"
	if waiting:
		var reasons: Array = restart.get("waiting_for", [])
		var words := "It restarts once nothing is running"
		words += (": waiting for %s." % "; ".join(reasons)) if not reasons.is_empty() else "."
		Kit.status_line(details, words, Tokens.INFO).name = "RestartWaiting"
	var actions := Kit.row(details, 8)
	actions.name = "ServerActions"
	if waiting:
		Kit.button(actions, "Call off the restart", starter().call_off_restart, "Small").name = "CallOffRestart"
	else:
		var urgent: bool = changed.get("changed", false) or ui.sidecar.key_state() == "missing"
		var restart_button := Kit.button(actions, "Restart when idle", starter().restart_when_idle, "Primary" if urgent else "Small")
		restart_button.name = "RestartWhenIdle"
		restart_button.tooltip_text = "Restarts the Hyprtown server once no reply, task or preview is under way. Nothing running is cut short."
		# Buttons in a row share a height: beside a primary (32) the log's button is a full capsule too.
		if urgent:
			view_log_button(actions, "Capsule")
			return
	view_log_button(actions)

## The API key, as the server reports it: where it comes from, or how to add one. The key itself never reaches the world.
func key_line(parent: Node, key: Dictionary) -> void:
	match str(key.get("state", "")):
		"ok":
			var source := "the %s" % str(key.get("place", "Keychain")) if key.get("source", "") == "keychain" else "ANTHROPIC_API_KEY"
			Kit.status_line(parent, "The API key comes from %s." % source, Tokens.SUCCESS).name = "KeyLine"
		"missing":
			var box := Kit.column(parent, 6)
			box.name = "KeyLine"
			# The server's own words say why ("No API key: there is no keyring item named …").
			var why := str(key.get("detail", "")).strip_edges()
			Kit.status_line(box, "%s Contractors can't answer until there is one." % (why if why != "" else "No API key."),
				Tokens.FAILED, "Callout", Tokens.PRIMARY)
			Kit.paragraph(box, "Add it in a terminal (it asks for the key, so the key never lands in your shell history), then restart the server:", "Callout")
			var command := Kit.code_chip(box, str(key.get("add_command", 'security add-generic-password -U -a "$USER" -s anthropic-api-key -w')))
			command.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN

func login_line(parent: Node, item: Dictionary) -> void:
	if item.get("installed", false):
		var what := "a systemd user service" if str(item.get("kind", "")) == "systemd" else "a login item"
		Kit.status_line(parent, "It starts at login, and again if it stops (%s)." % what, Tokens.SUCCESS).name = "LoginLine"
		return
	var box := Kit.column(parent, 6)
	box.name = "LoginLine"
	# On macOS this installs a LaunchAgent (launchd), on Linux a systemd user service: the same command for both.
	Kit.status_line(box, "It doesn't start at login. To start it at login and keep it running, run this once in a terminal, in the project folder:",
		Tokens.OFFLINE)
	Kit.code_chip(box, INSTALL_COMMAND).size_flags_horizontal = Control.SIZE_SHRINK_BEGIN

## Offline: Start (or what the world is doing to start it), the terminal's way, and the log.
func offline(parent: Node) -> void:
	start_row(parent, false)
	if starter().busy():
		return  # starting it, or waiting for it to come back: the line above says so
	var terminal := Kit.column(parent, 6)
	terminal.name = "TerminalStart"
	Kit.paragraph(terminal, "Or start it in a terminal, in the project folder:", "Callout")
	Kit.code_chip(terminal, START_COMMAND).size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	if FileAccess.file_exists(starter().log_path()):
		view_log_button(Kit.row(parent, 8))

func view_log_button(parent: Node, kind: String = "Small") -> Button:
	var button := Kit.button(parent, "View log", func(): show_log(func(): ui.show_about()), kind)
	button.name = "ViewLog"
	button.tooltip_text = "The Hyprtown server's log, in the reader. It never holds the API key."
	return button

# ---- Start, where the server isn't running ---------------------------------------------------------------------------

## Start, or what the world is doing about it: "Starting the Agora server…", or why it didn't start (Try again,
## View log). It follows scripts/agora_server.gd in place. `log_button` adds View log after a failure.
func start_row(parent: Node, log_button: bool = true) -> HBoxContainer:
	var row := Kit.row(parent, 8)
	row.name = "StartServer"
	var update := func(): fill_start_row(row, log_button)
	update.call()
	var source := starter()
	source.changed.connect(update)
	row.tree_exiting.connect(func():
		if source.changed.is_connected(update):
			source.changed.disconnect(update))
	return row

func fill_start_row(row: HBoxContainer, log_button: bool) -> void:
	if not is_instance_valid(row):
		return
	for child in row.get_children():
		row.remove_child(child)
		child.queue_free()
	var source := starter()
	match source.state:
		"starting", "restarting":
			var line := Kit.status_line(row, source.detail, Tokens.INFO, "Callout", Tokens.PRIMARY)
			line.name = "StartState"
			line.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		"failed":
			var again := Kit.button(row, "Try again", source.start, "Primary")
			again.name = "TryAgain"
			again.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
			var line := Kit.status_line(row, source.detail + ".", Tokens.FAILED)
			line.name = "StartState"
			line.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			if log_button:
				view_log_button(row, "Capsule").size_flags_vertical = Control.SIZE_SHRINK_BEGIN
		_:
			var start := Kit.button(row, "Start %s" % Records.HELPER, source.start, "Primary")
			start.name = "Start"
			start.tooltip_text = start_tip()

## What Start does, said before it is pressed.
func start_tip() -> String:
	var item: Dictionary = starter().login_item()
	if not item.is_empty():
		return "Starts the login item's Hyprtown server (through %s)." % ("systemd" if item.get("kind", "") == "systemd" else "launchd")
	return "Runs %s from this project folder, in the background; its output goes to the server's log." % START_COMMAND

# ---- the log ---------------------------------------------------------------------------------------------------------

## The Agora server's log in the reader: its last lines, newest at the bottom. `back` is where ‹ returns to.
func show_log(back: Callable = Callable()) -> void:
	var path: String = starter().log_path()
	var home := OS.get_environment("HOME")
	var shown := "~" + path.trim_prefix(home) if home != "" and path.begins_with(home + "/") else path
	ui.shell.begin("Hyprtown server log", {"subtitle": shown, "view": "server_log", "back": back, "placement": "wide", "layout": "fill", "wide": true})
	var content: VBoxContainer = ui.content
	var text: String = starter().log_tail()
	if text == "":
		var empty := Kit.empty_state(content, "No log yet", "The Hyprtown server writes its log here once it has run.")
		empty.size_flags_vertical = Control.SIZE_EXPAND_FILL
		return
	var count := mini(text.count("\n") + 1, AgoraServer.LOG_LINES)
	Kit.label(content, "The last %d lines, newest at the bottom. The server keeps the API key out of it." % count,
		"Callout", Tokens.SECONDARY).name = "LogNote"
	var reader: CodeEdit = ui.artifact_pages.reading_view(text, false)
	reader.name = "ServerLog"
	reader.accessibility_name = "The Hyprtown server's log"
	content.add_child(reader)
	var actions := Kit.row(content, 8)
	actions.name = "LogActions"
	Kit.button(actions, "Refresh", func(): show_log(back), "Small").name = "Refresh"
	# The newest lines in view, once the reader knows its size.
	(func():
		if is_instance_valid(reader):
			reader.set_line_as_last_visible(reader.get_line_count() - 1)).call_deferred()
