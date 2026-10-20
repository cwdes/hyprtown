extends Node
## What Genesis says: one short line when something real happens while it walks with you ("Coach has moved in north of
## Home.", "The Agora server went offline."), and the line it says when it brings you its own request in person
## (scripts/couriers.gd). The words are fixed templates filled from the Agora server's records; no AI runs
## and nothing costs anything. Genesis follows behind you, out of view, so a line shows in the interface: a small
## capsule above the E prompt with Genesis' circle and name, the same brief glass as the prompt and the toasts
## (docs/DECISIONS.md, 39), for about five seconds, while Genesis talks with its hands where it stands.
## - Only while Genesis walks with you (and nothing is held still); otherwise what it would have said is let go.
## - At most one line every GAP seconds; what happens in between is merged into the next line, and no event is said
##   twice. A line waits while a window is open (the capsule would sit on it) and is dropped once it is stale.
## - A line said in person (say_now) may carry one action, a small button at its end ("Since you left" opens what
##   Genesis is summing up: scripts/away.gd); it then stays longer, and waits while the pointer is on it.
##   GenesisLine (PanelContainer, GlassCapsule) > LineRow [LineAvatar, LineName, LineText, LineAction]
const Tokens = preload("res://scripts/ui/tokens.gd")
const Kit = preload("res://scripts/ui/kit.gd")
const Records = preload("res://scripts/ui/records.gd")
const Chrome = preload("res://scripts/ui/chrome.gd")
const Motion = preload("res://scripts/ui/motion.gd")
const SPEAKER := "genesis"
## Seconds between two lines, a burst's gathering time, how long a line shows, and when an unsaid one is stale.
const GAP := 10.0
const GATHER := 1.5
const SHOW := 5.0
## A line with an action stays long enough to reach for it, as a toast with one does.
const SHOW_ACTION := 8.0
const STALE := 30.0
## Merged lines stop adding sentences at this length.
const MAX_CHARS := 96
const HEIGHT := 36.0
## Above the E prompt's place over the ornament.
const ABOVE_PROMPT := 8.0

var world: Node3D
var ui: CanvasLayer
var capsule: PanelContainer
var glass: ColorRect
var line_label: Label
var action_button: Button
## What the line's button does, while it shows one.
var action := Callable()
var avatar_holder: Control
var tween: Tween
## Lines waiting to be said: {key, text, weight, at}.
var queue: Array[Dictionary] = []
## Every event key already said (or merged into a line, or let go): never said again.
var said := {}
var clock := 0.0
var next_free := 0.0
var showing_left := 0.0
## The last line shown, for tests and tools.
var last_line := ""
## The key of the line said in person now (say_now), so it can go when what it is about changes.
var showing_key := ""
## The connection as last seen, so only a change is a notice; `was_ready` so the first connect is not "back".
var connection := "offline"
var was_ready := false
var drops := 0
## Real task runs already seen running, so each start is said once.
var started := {}
## Genesis' check-in notes already seen ("run id:milestone"), so only a new one is news (sidecar checkins.py).
var checkins_seen := {}

func setup(owner_world: Node3D) -> void:
	world = owner_world
	ui = world.ui
	build()
	world.sidecar.state_changed.connect(on_state)
	world.sidecar.received.connect(on_message)
	world.sidecar.approvals_changed.connect(on_approvals)
	ui.modal.visibility_changed.connect(func():
		if ui.modal.visible:
			hide_line(false))

func build() -> void:
	capsule = PanelContainer.new()
	capsule.name = "GenesisLine"
	capsule.theme_type_variation = "GlassCapsule"
	capsule.custom_minimum_size.y = HEIGHT
	capsule.mouse_filter = Control.MOUSE_FILTER_IGNORE
	capsule.visible = false
	ui.root.add_child(capsule)
	place()
	var row := Kit.row(capsule, 8)
	row.name = "LineRow"
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	avatar_holder = Control.new()
	avatar_holder.name = "LineAvatar"
	avatar_holder.custom_minimum_size = Vector2(22, 22)
	avatar_holder.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	avatar_holder.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_child(avatar_holder)
	var name_label := Kit.label(row, Records.contractor_name(world, SPEAKER), "CaptionStrong", Tokens.SECONDARY)
	name_label.name = "LineName"
	name_label.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	line_label = Kit.label(row, "", "Callout")
	line_label.name = "LineText"
	line_label.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	# Screen readers hear a line without focus moving to it, as with toasts.
	line_label.accessibility_live = AccessibilityServer.LIVE_POLITE
	action_button = Kit.button(row, "", run_action, "SmallPrimary")
	action_button.name = "LineAction"
	action_button.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	action_button.custom_minimum_size.y = 24
	action_button.visible = false
	# Brief, like the line: keyboard users reach the same page from Genesis' own (G), as with the E prompt.
	action_button.focus_mode = Control.FOCUS_NONE
	glass = ui.add_glass(capsule, HEIGHT * 0.5, "capsule")

# ---- what Genesis notices ------------------------------------------------------------------------------------

## A real event worth one line while Genesis walks with you. `key` names the event (said once); a higher `weight`
## leads a merged line.
func notice(key: String, text: String, weight: int = 1) -> void:
	if said.has(key) or queue.any(func(entry): return entry["key"] == key):
		return
	queue.append({"key": key, "text": text, "weight": weight, "at": clock})

## An event that is no longer true before it was said: it is not said.
func retract(key: String) -> void:
	queue = queue.filter(func(entry): return entry["key"] != key)

## A waiting line about the connection ("The Agora server is back.") is let go: Genesis has just said more, what
## happened while it was away (scripts/away.gd).
func retract_connection() -> void:
	queue = queue.filter(func(entry): return not str(entry["key"]).begins_with("connection:"))

## Genesis says this now, in person (bringing its own request, greeting you back): it does not wait its turn, but the
## next notice does. `action_text` and `on_action` add a button to the line.
func say_now(key: String, text: String, action_text: String = "", on_action: Callable = Callable()) -> void:
	if said.has(key):
		return
	said[key] = true
	queue = queue.filter(func(entry): return entry["key"] != key)
	show_line(text, action_text, on_action)
	showing_key = key
	next_free = clock + GAP

## A line that brought requests ("bring:approval:apr_1,…") goes once none of them waits any more, as their toasts do
## (usability fix 6): "It needs your approval" never stays up after you decided.
func on_approvals(approvals: Dictionary) -> void:
	if not showing_key.begins_with("bring:") or not is_showing():
		return
	var open := {}
	for item in approvals.get("items", []):
		if item.get("status") == "pending":
			open["approval:" + str(item.get("id", ""))] = true
	var brought := Array(showing_key.trim_prefix("bring:").split(",")).filter(func(key): return str(key).begins_with("approval:"))
	if not brought.is_empty() and not brought.any(func(key): return open.has(key)):
		hide_line()

func on_state(state: String, _detail: String) -> void:
	var now := "ready" if state == "ready" else "offline"
	if now == connection:
		return
	connection = now
	# Only the latest word on the connection is worth saying; offline, nothing the server said before still holds.
	queue = queue.filter(func(entry): return not str(entry["key"]).begins_with("connection:") and now == "ready")
	drops += 1
	if now == "offline" and was_ready:
		notice("connection:%d" % drops, "Hyprtown's helper program is restarting." if world.sidecar.restarting
			else "Hyprtown's helper program stopped, so I can't reach anyone just now.", 3)
	elif now == "ready":
		if was_ready:
			notice("connection:%d" % drops, "Hyprtown's helper program is running again.", 3)
		was_ready = true

## A real task that starts while the world watches (the labelled sample never counts). One that has already
## finished by the time Genesis would say so is not said, and one already running when the world connects (the
## server's "runs" snapshot) is not news: it is never said to have started. A note Genesis leaves on a task at one of
## its milestones is a line too ("I left a note on Builder's “…”."), once, only on the frame that brought it (its time is
## the run's latest), and never for notes the snapshot had.
func on_message(message: Dictionary) -> void:
	if message.get("type") == "runs":
		for run in message.get("items", []):
			if run.get("source") == "task" and run.get("status") == "running":
				started[str(run.get("id", ""))] = true
			for entry in run.get("checkins", []):
				checkins_seen["%s:%s" % [run.get("id", ""), entry.get("milestone", "")]] = true
		return
	if message.get("type") != "run" or message.get("source") != "task":
		return
	var id := str(message.get("id", ""))
	# Genesis left a note on the task (its words stay on the Work tab; the line only says there is one).
	for entry in message.get("checkins", []):
		var key := "%s:%s" % [id, entry.get("milestone", "")]
		if checkins_seen.has(key):
			continue
		checkins_seen[key] = true
		# An older run's frame (one the "runs" snapshot didn't list) can carry notes from long ago: not news.
		if str(entry.get("note", "")) != "" and str(entry.get("at", "")) == str(message.get("updated_at", "")):
			notice("checkin:" + key, "I left a note on %s's “%s”." % [Records.contractor_name(world, str(message.get("contractor_id", ""))),
				str(message.get("title", "")).trim_suffix(".")], 1)
	if message.get("status") != "running":
		retract("started:" + id)
		return
	if started.has(id):
		return
	started[id] = true
	var who := Records.contractor_name(world, str(message.get("contractor_id", "")))
	notice("started:" + id, "%s has started: %s." % [who, str(message.get("title", "")).trim_suffix(".")], 1)

# ---- saying it -----------------------------------------------------------------------------------------------

## Genesis is walking with you, so it can tell you (a held-still world, or Genesis away, says nothing).
func listening() -> bool:
	var residents = world.residents
	return residents != null and not residents.still and residents.is_following(SPEAKER)

func _process(delta: float) -> void:
	clock += delta
	if showing_left > 0.0:
		# A line with a button waits while the pointer is on it, as toasts do.
		if not (action_button.visible and capsule.get_global_rect().has_point(capsule.get_global_mouse_position())):
			showing_left -= delta
		if showing_left <= 0.0 or ui.photo_mode or ui.modal.visible:
			hide_line(not ui.modal.visible and not ui.photo_mode)
	if queue.is_empty():
		return
	# Breakpoint delivery (thesis move 7): while you are in the middle of something (a page, a seat, a screen, talking)
	# a line waits for the pause, and its time to go stale doesn't run meanwhile.
	var waiting := held()
	if waiting:
		for entry in queue:
			entry["at"] = float(entry["at"]) + delta
	queue = queue.filter(func(entry): return not said.has(entry["key"]) and clock - float(entry["at"]) <= STALE)
	if queue.is_empty():
		return
	if not listening() or ui.photo_mode:
		# Nobody to say it, or nothing may show: let it go rather than say it late.
		for entry in queue:
			said[entry["key"]] = true
		queue.clear()
		return
	if waiting or clock < next_free or clock - float(queue[0]["at"]) < GATHER:
		return
	var line := compose(queue)
	for entry in queue:
		said[entry["key"]] = true
	queue.clear()
	show_line(line)
	next_free = clock + GAP
	world.residents.speak()

## Whether a line waits for a pause now: a window is open, or (scripts/breakpoints.gd) you are seated, at a screen or
## talking.
func held() -> bool:
	var breakpoints = world.get("breakpoints")
	return ui.modal.visible or (breakpoints != null and breakpoints.busy_reason() not in ["", "meeting"])

## One line from what is waiting: the weightiest first, then others while the line stays short.
func compose(entries: Array[Dictionary]) -> String:
	var ordered := entries.duplicate()
	ordered.sort_custom(func(a, b): return a["weight"] > b["weight"] or (a["weight"] == b["weight"] and a["at"] < b["at"]))
	var text: String = ordered[0]["text"]
	for entry in ordered.slice(1):
		var more: String = entry["text"]
		if text.length() + 1 + more.length() <= MAX_CHARS:
			text += " " + more
	return text

func show_line(text: String, action_text: String = "", on_action: Callable = Callable()) -> void:
	last_line = text
	showing_key = ""
	if ui.photo_mode or ui.modal.visible:
		return
	action = on_action
	action_button.text = action_text
	action_button.visible = action_text != "" and on_action.is_valid()
	var record: Dictionary = world.contractor_record(SPEAKER)
	for child in avatar_holder.get_children():
		child.queue_free()
	if not record.is_empty():
		Kit.avatar(avatar_holder, record, 22)
	line_label.text = text
	capsule.tooltip_text = text
	place()
	showing_left = SHOW_ACTION if action_button.visible else SHOW
	if tween:
		tween.kill()
	capsule.visible = true
	var fade := Tokens.MOTION_REDUCED_FADE if Motion.reduced() else Tokens.MOTION_FADE
	for node: CanvasItem in [capsule, glass]:
		node.modulate.a = 0.0
	tween = ui.create_tween().set_parallel(true)
	for node: CanvasItem in [capsule, glass]:
		tween.tween_property(node, "modulate:a", 1.0, fade)

## Centred above the E prompt's place, at the size of its words (pinned afresh, so it shrinks to a shorter line).
func place() -> void:
	var bottom := Chrome.ORNAMENT_BOTTOM + Chrome.ORNAMENT_HEIGHT + Chrome.PROMPT_GAP + Chrome.PROMPT_HEIGHT + ABOVE_PROMPT
	Chrome.pin(capsule, Vector2(0.5, 1.0), Vector2(0.0, -bottom), Control.GROW_DIRECTION_BOTH, Control.GROW_DIRECTION_BEGIN)

## Fades the line out (or hides it at once: a window opening, photo mode).
func hide_line(animate: bool = true) -> void:
	showing_left = 0.0
	if tween:
		tween.kill()
	if not capsule.visible:
		return
	if not animate or Motion.reduced():
		capsule.visible = false
		return
	tween = ui.create_tween().set_parallel(true)
	for node: CanvasItem in [capsule, glass]:
		tween.tween_property(node, "modulate:a", 0.0, 0.4)
	tween.chain().tween_callback(func(): capsule.visible = false)

func is_showing() -> bool:
	return capsule.visible and showing_left > 0.0

## The line's button: the line goes, and its action runs.
func run_action() -> void:
	var callback := action
	hide_line(false)
	if callback.is_valid():
		callback.call()

## Photo mode (F8) hides the line at once, like the toasts.
func on_photo_mode(enabled: bool) -> void:
	if enabled:
		hide_line(false)
