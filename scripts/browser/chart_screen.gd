extends "res://scripts/browser/agent_screen.gd"
## A chart screen (DECISIONS 204): an agent screen (agent_screen.gd: the agents' own browser profile, no script, the
## Agora server's pages only) showing one agent's newest chart as the chart engine's page for it
## (`/screen/<key>/charts/latest?by=<agent>&view=wall`, charts.py, DECISIONS 203; on a wall, the dark picture fitted to
## the glass): drawn by fixed server code from the chart's record, every value from a record, the values the server
## couldn't find in their source marked. With no chart the page says "No charts yet"; with the server away the glass says so. The page is static (no script, nothing moves), so
## once drawn it costs nothing more; it is reloaded only when the agent's newest chart changes (the server's `charts`
## message, `latest` by agent), never on a timer.
##
## The Lab's is pinned on the pin board's left end (lab.gd CHART_AT, pin_board.gd CHART_STRIP).
##
## The Lab's charts may be private (outside the Lab only counts may appear), so the Lab's screen (`private_room` set)
## shows its page only while the player is inside the room: from the path, through the glass, it shows no page, only
## the words "The Lab's charts are shown inside the Lab." (or "No charts yet."), and no browser starts for it there.

## The room the page may be seen from (the Lab), or null: anywhere.
var private_room: Node3D
## The room's floor plan in its own frame, where "inside" is measured.
var private_box := AABB()
## Whether the player is inside `private_room` now.
var inside := true
## Tests: a fixed answer for "is the player inside" (-1 measures it).
var inside_now := -1
## The agent's newest chart's id as the server last said (its `charts` message), "" for none or not yet said.
var latest := ""
## Whether the server has said who made the newest charts (an older server never does).
var told := false

func _init() -> void:
	super._init()
	label = "the chart screen"

## Listens to the world's connection: the server coming and going, and the newest charts.
func bind(owner_world: Node3D) -> void:
	sidecar = owner_world.get("sidecar")
	if world == null:
		world = owner_world
	if sidecar != null:
		sidecar.state_changed.connect(func(_state: String, _detail: String): follow())
		sidecar.received.connect(_on_message)
	inside = _measure_inside()
	follow()

func _on_message(message: Dictionary) -> void:
	match str(message.get("type", "")):
		"ready":
			follow()
		"charts":
			take_latest(message.get("latest", {}) if message.get("latest") is Dictionary else {})

## The server's `charts` message: {agent: its newest chart's id}.
func take_latest(by_agent: Dictionary) -> void:
	told = true
	var id := str(by_agent.get(contractor_id, ""))
	if id == latest:
		return
	latest = id
	follow()

## What the screen should show now, from the records alone: {"url", "notice", "drawn_from"}.
func wanted() -> Dictionary:
	if sidecar == null or not sidecar.is_ready():
		return {"url": "", "notice": "The Hyprtown server isn't connected,\nso there's nothing to show here.", "drawn_from": ""}
	var base := str(sidecar.screen_pages)
	if base == "" or not base.begins_with(BrowserEngine.agent_pages()):
		return {"url": "", "notice": "This Hyprtown server doesn't serve agent screens.\nRestarting it brings them.", "drawn_from": ""}
	if private_room != null and not inside:
		# Outside the Lab: never the chart; whether there is one at most.
		return {"url": "", "notice": "No charts yet." if told and latest == "" else "The Lab's charts are shown inside the Lab.",
			"drawn_from": ""}
	return {"url": base + "charts/latest?by=" + contractor_id.uri_encode() + "&view=wall", "notice": "", "drawn_from": latest}

func _process(delta: float) -> void:
	super._process(delta)
	if private_room != null:
		var now := _measure_inside()
		if now != inside:
			inside = now
			follow()

## Whether the player stands inside `private_room` (always true without one).
func _measure_inside() -> bool:
	if private_room == null:
		return true
	if inside_now >= 0:
		return inside_now == 1
	var player = world.get("player") if world != null else null
	if player == null or not is_instance_valid(player) or not private_room.is_inside_tree():
		return false
	var local: Vector3 = private_room.global_transform.affine_inverse() * (player as Node3D).global_position
	return private_box.has_point(local + Vector3(0, 0.5, 0))

func address_words() -> String:
	var names := {"lab": "The Analyst"}
	return "%s's charts · the newest" % names.get(contractor_id, contractor_id.capitalize())
