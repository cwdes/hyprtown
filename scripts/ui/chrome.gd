extends Node
## The interface around the world, kept to two glass capsules so the world stays in view:
## - Identity (top left): "Hyprtown" and the connection as a coloured dot and a word; it opens About.
## - Ornament (bottom centre): the places, Contractors, Work (what needs you counted, a dot while something is under way;
##   DECISIONS 248), Browser and "?". While a window
##   is docked at the right it slides to the middle of the world's part of the window, where it has room
##   (scripts/ui/shell.gd), so the window can run the full height and the world stays clear in the middle.
## Around them come and go a context prompt ("E  Talk to Builder", only while E would do something), the screen key's
## ("C  Use screen", only while a browser screen is in view to use, over E's when both show; DECISIONS 128),
## toasts for status, and in a preview window a banner saying it is not your world. It owns the
## window-level keys: F8 (hide interface), F11 (fullscreen), "?" (the controls sheet), B (the browser) and J (Work). Hotkeys are
## taught by tooltips, the "?" sheet and the prompt, not by a line of tips on the world.
## A Node, child of the Interface, so it can own input and the timers in _process.
##   Identity > [IdentityButton, IdentityMargin > IdentityRow [StatusDot, Brand, StatusChip]]
##   Ornament > OrnamentRow [Places [Place0..2], spacer, OrnamentDivider, Contractors, Work [WorkDot], Browser, Help]
##   ContextPrompt > [PromptButton, PromptMargin > PromptRow [Keycap, PromptText]]
##   ScreenPrompt > [ScreenPromptButton, ScreenPromptMargin > ScreenPromptRow [Keycap, ScreenPromptText]]
const Tokens = preload("res://scripts/ui/tokens.gd")
const Kit = preload("res://scripts/ui/kit.gd")
const Records = preload("res://scripts/ui/records.gd")
const Toasts = preload("res://scripts/ui/toasts.gd")
const Settings = preload("res://scripts/ui/settings.gd")
const Motion = preload("res://scripts/ui/motion.gd")
const AsksChips = preload("res://scripts/ui/asks_chips.gd")
## The ornament slides aside and back over this long.
const ORNAMENT_SLIDE := 0.42
## How often the glass checks where the scene's light is (interface.gd's update_glass_light()).
const LIGHT_INTERVAL := 0.25
const IDENTITY_HEIGHT := 32.0
const ORNAMENT_HEIGHT := 48.0
## The ornament floats this far above the window's bottom edge (as far as the identity from the top).
const ORNAMENT_BOTTOM := 20.0
## The mock's width; the gap between the places and the buttons takes up what the content leaves.
const ORNAMENT_WIDTH := 660.0
const PROMPT_HEIGHT := 36.0
const PROMPT_MIN_WIDTH := 184.0
## The prompt floats this far above the ornament, fades in quickly and out a little slower.
const PROMPT_GAP := 12.0
const PROMPT_FADE_IN := 0.15
## The places control marks where you are: the nearest place whose Arrival is this close (m, level).
const PLACE_RANGE := 10.0
const PLACE_INTERVAL := 0.25
const PROMPT_INTERVAL := 0.1
const BANNER_WIDTH := 560.0
const WORK_TIP := "Work · J: what needs you (approvals and questions), what's under way, and what came back"
## The connection as the identity capsule shows it: a word and a colour, distinct for each state.
const STATES := {
	"live": ["Live", Tokens.SUCCESS],
	"test": ["Test model", Tokens.NEEDS_YOU],
	"offline": ["Offline", Tokens.OFFLINE],
	"preview": ["Preview", Tokens.ACCENT],
	# The world starting the Agora server, or waiting for it to come back from a restart (scripts/agora_server.gd).
	"starting": ["Starting", Tokens.INFO],
	"restarting": ["Restarting", Tokens.INFO],
}

var ui: CanvasLayer
var identity: PanelContainer
var identity_button: Button
var status_dot: Panel
var ornament: PanelContainer
## The place buttons, Place0..2.
var places: HBoxContainer
var contractors_button: Button
var browser_button: Button
var help_button: Button
var prompt: PanelContainer
var prompt_glass: ColorRect
var prompt_label: Label
## "What can I ask you?" chips after the prompt's words while it says "Talk to …" (scripts/ui/asks_chips.gd).
var asks_chips: AsksChips
var prompt_tween: Tween
## The prompt is showing, or fading in (false while it fades out).
var prompt_on := false
## The screen key's prompt (scripts/browser/screen_use.gd offer()): its capsule, keycap and words.
var screen_prompt: PanelContainer
var screen_prompt_key: Label
var screen_prompt_label: Label
var toasts: Toasts
var banner: PanelContainer
var banner_title: Label
## "live", "test", "offline", "preview", "starting" or "restarting".
var status_state := "offline"
var previous_window_mode := Window.MODE_MAXIMIZED
## Requests already announced with a toast, by id: each is announced once, whatever else arrives or is decided.
var announced_approvals := {}
## Questions up the chart already announced with a toast (questions.py), by id.
var announced_questions := {}
var place_clock := 0.0
var prompt_clock := 0.0
var toasts_dirty := false
var light_clock := 0.0
## How far the ornament is (or is going) from the window's centre, and its slide.
var ornament_shift := 0.0
var ornament_tween: Tween
## A small blue dot on Work while something is under way (and nothing needs you).
var work_dot: Panel

func setup(owner_ui: CanvasLayer) -> void:
	ui = owner_ui
	# Solid or frosted before any glass exists, so every surface starts in the chosen mode.
	ui.set_reduced_transparency(Settings.solid_glass())
	build_identity()
	build_ornament()
	ui.sidecar.questions_changed.connect(on_questions)
	ui.sidecar.jobs_changed.connect(func(_jobs: Dictionary): update_work())
	ui.sidecar.board_changed.connect(func(_board: Dictionary): update_work())
	ui.sidecar.run_changed.connect(func(_run: Dictionary): update_work())

## Overlays that must draw above the window; built after the shell.
func setup_overlays() -> void:
	build_prompt()
	toasts = Toasts.new()
	toasts.setup(ui)
	# The window opening, closing, moving or growing changes where the prompt and toasts may go.
	ui.modal.visibility_changed.connect(on_panel_changed)
	ui.modal.item_rect_changed.connect(on_panel_changed)
	ui.get_viewport().size_changed.connect(on_panel_changed)
	show_first_launch_hint()

## The first launch, once per install and only in the game itself: Genesis introduces itself and the one key that
## teaches the rest (world.meet_genesis(); "Press ? for controls" when Genesis isn't with you). Not in captures,
## previews, or tools that load the world themselves (bench, shots), which would use up the one showing. Returns
## whether it showed.
func show_first_launch_hint() -> bool:
	var options: Dictionary = ui.world.launch_options()
	var the_game: bool = ui.world == ui.get_tree().current_scene
	if not Settings.controls_hint_due() or not the_game or options.has("capture") or options.has("preview"):
		return false
	Settings.mark_controls_hint_shown()
	# A newcomer first meets Genesis (usability fix 1): it turns you to face it and says what it's for; the keys come
	# with that line. Without Genesis walking with you, the plain hint.
	if not ui.world.meet_genesis():
		ui.toast("Press ? for controls", "", Callable(), 6.0)
	return true

# ---- building ------------------------------------------------------------------------

## Keeps `control` at its minimum size, fixed to a point of the window: `anchor` is that point as a
## fraction of the window, `offset` the distance from it, and the grow directions say which way the
## control extends from it. It then follows its own content and stays in place as the window resizes.
static func pin(control: Control, anchor: Vector2, offset: Vector2, grow_h: Control.GrowDirection, grow_v: Control.GrowDirection) -> void:
	# Pushing the opposite anchor along: otherwise a left anchor past the right one is clamped back to it.
	control.set_anchor_and_offset(SIDE_LEFT, anchor.x, offset.x, true)
	control.set_anchor_and_offset(SIDE_RIGHT, anchor.x, offset.x, true)
	control.set_anchor_and_offset(SIDE_TOP, anchor.y, offset.y, true)
	control.set_anchor_and_offset(SIDE_BOTTOM, anchor.y, offset.y, true)
	control.grow_horizontal = grow_h
	control.grow_vertical = grow_v

## A glass capsule that is one big button: the button fills it (hover fill, focus ring, a real button for
## screen readers) and the content sits on top with `pad_h` on each side. Returns the content's margin.
func capsule_button(capsule: PanelContainer, button_name: String, action: Callable, pad_h: int) -> MarginContainer:
	capsule.theme_type_variation = "GlassButtonHolder"
	var button := Kit.button(capsule, "", action, "Ghost")
	button.name = button_name
	var margin := MarginContainer.new()
	margin.name = button_name.replace("Button", "Margin")
	margin.mouse_filter = Control.MOUSE_FILTER_IGNORE
	for side in ["left", "right"]:
		margin.add_theme_constant_override("margin_" + side, pad_h)
	capsule.add_child(margin)
	return margin

func build_identity() -> void:
	identity = PanelContainer.new()
	identity.name = "Identity"
	identity.custom_minimum_size.y = IDENTITY_HEIGHT
	ui.root.add_child(identity)
	pin(identity, Vector2.ZERO, Vector2(Tokens.CHROME_SIDE, Tokens.CHROME_TOP), Control.GROW_DIRECTION_END, Control.GROW_DIRECTION_END)
	var margin := capsule_button(identity, "IdentityButton", ui.show_about, 14)
	identity_button = identity.get_node("IdentityButton")
	var row := Kit.row(margin, 8)
	row.name = "IdentityRow"
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	status_dot = Kit.status_dot(row, Tokens.OFFLINE, 8)
	status_dot.name = "StatusDot"
	Kit.label(row, "Hyprtown", "Label").name = "Brand"
	ui.status_chip = Kit.label(row, "", "Caption", Tokens.SECONDARY)
	ui.status_chip.name = "StatusChip"
	ui.identity_panel = identity
	ui.chrome.append(identity)
	ui.add_glass(identity, IDENTITY_HEIGHT * 0.5, "capsule")
	show_status()

func build_ornament() -> void:
	ornament = PanelContainer.new()
	ornament.name = "Ornament"
	ornament.theme_type_variation = "GlassOrnament"
	ornament.custom_minimum_size = Vector2(ORNAMENT_WIDTH, ORNAMENT_HEIGHT)
	ui.root.add_child(ornament)
	place_ornament(0.0)
	var row := Kit.row(ornament, 6)
	row.name = "OrnamentRow"
	build_places(row)
	Kit.spacer(row)
	var divider := Kit.separator(row, true)
	divider.name = "OrnamentDivider"
	divider.custom_minimum_size.y = 20
	divider.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	contractors_button = Kit.button(row, "Contractors", ui.show_directory, "OrnamentGhost")
	contractors_button.name = "Contractors"
	contractors_button.tooltip_text = "Everyone here, and the charter of what each may do"
	# Work (DECISIONS 248): one place for what needs you, what's under way and what came back. `approvals_button` keeps
	# its name for the code that counts on it.
	ui.approvals_button = Kit.button(row, "Work", toggle_work, "OrnamentGhost")
	ui.approvals_button.name = "Work"
	ui.approvals_button.tooltip_text = WORK_TIP
	work_dot = Kit.status_dot(ui.approvals_button, Tokens.INFO, 6)
	work_dot.name = "WorkDot"
	work_dot.visible = false
	ui.approvals_button.resized.connect(place_work_dot)
	browser_button = Kit.button(row, "Browser", toggle_browser, "OrnamentGhost")
	browser_button.name = "Browser"
	browser_button.tooltip_text = "Your own web browser, on this computer · B"
	help_button = Kit.icon_button(row, "?", toggle_controls, "Controls and settings", "Controls and settings · ?")
	help_button.name = "Help"
	help_button.theme_type_variation = "IconGhost"
	help_button.custom_minimum_size = Vector2(36, 36)
	for button: Control in [contractors_button, ui.approvals_button, browser_button]:
		button.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	ui.chrome.append(ornament)
	ui.add_glass(ornament, ORNAMENT_HEIGHT * 0.5, "capsule")

## The travel stops (world.travel_stops()), named by who you'll meet there rather than by the building (usability fix
## 2): "Home · Genesis · Builder · Mailman", then each contractor created since. The places carry no digits; the keys
## live in their tooltips and the "?" sheet, and the building is in the tooltip.
func build_places(row: HBoxContainer, at: int = 0) -> void:
	var stops: Array[Dictionary] = ui.world.travel_stops()
	var names := PackedStringArray()
	var node_names := PackedStringArray()
	for index in stops.size():
		names.append(stops[index]["label"])
		node_names.append("Place%d" % index)
	places = Kit.segmented(row, names, -1, select_place, node_names)
	var track: Control = places.get_parent()
	track.name = "Places"
	row.move_child(track, at)
	track.theme_type_variation = "OrnamentTrack"
	track.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	for index in names.size():
		var place: Button = places.get_child(index)
		place.size_flags_horizontal = Control.SIZE_FILL
		place.theme_type_variation = "OrnamentSegment"
		place.accessibility_name = "Travel to " + names[index]
		# Location, focus and permissions are separate things (AGENTS.md): travelling grants nothing.
		place.tooltip_text = "%s. Where you stand doesn't change what anyone may do." % stops[index]["tooltip"]

## A contractor moved in (world.spawn_created_contractors()): the bar gains its stop.
func rebuild_places() -> void:
	if places == null:
		return
	var track: Control = places.get_parent()
	var row := track.get_parent() as HBoxContainer
	var at := track.get_index()
	row.remove_child(track)
	track.queue_free()
	build_places(row, at)
	update_place()

## Slides the ornament to `shift` from the window's centre (the shell asks, as a window docks or leaves).
func slide_ornament(shift: float, animate: bool) -> void:
	var running := ornament_tween != null and ornament_tween.is_running()
	# Already there, or already on its way there.
	if is_equal_approx(shift, ornament_shift) and ((running and animate) or (not running and is_equal_approx(ornament_offset(), shift))):
		return
	ornament_shift = shift
	if ornament_tween:
		ornament_tween.kill()
		ornament_tween = null
	if not animate or Motion.reduced() or not ornament.is_visible_in_tree():
		place_ornament(shift)
		return
	ornament_tween = ui.create_tween()
	ornament_tween.tween_method(place_ornament, ornament_offset(), shift, ORNAMENT_SLIDE).set_trans(Tween.TRANS_QUART).set_ease(Tween.EASE_OUT)

func place_ornament(shift: float) -> void:
	pin(ornament, Vector2(0.5, 1.0), Vector2(shift, -ORNAMENT_BOTTOM), Control.GROW_DIRECTION_BOTH, Control.GROW_DIRECTION_BEGIN)
	for control in followers:
		if is_instance_valid(control):
			pin(control, Vector2(0.5, 1.0), Vector2(shift, -float(followers[control])), Control.GROW_DIRECTION_BOTH, Control.GROW_DIRECTION_BEGIN)

## Capsules that float over the ornament (the voice bar), by their distance from the window's bottom: they move aside
## with it while a window is docked, so they never sit over the window.
var followers := {}

func follow_ornament(control: Control, bottom: float) -> void:
	followers[control] = bottom
	pin(control, Vector2(0.5, 1.0), Vector2(ornament_offset(), -bottom), Control.GROW_DIRECTION_BOTH, Control.GROW_DIRECTION_BEGIN)

## The width the world's part of the window leaves for a capsule over the ornament.
func room_beside_window() -> float:
	var width: float = ui.root.size.x
	if is_instance_valid(ui.shell) and ui.shell.docked():
		width = ui.modal.position.x
	return maxf(240.0, width - 2.0 * Tokens.CHROME_SIDE)

## Where the ornament's centre is now, from the window's centre.
func ornament_offset() -> float:
	return (ornament.offset_left + ornament.offset_right) * 0.5

func build_prompt() -> void:
	prompt = PanelContainer.new()
	prompt.name = "ContextPrompt"
	prompt.custom_minimum_size.y = PROMPT_HEIGHT
	prompt.visible = false
	ui.root.add_child(prompt)
	var bottom := ORNAMENT_BOTTOM + ORNAMENT_HEIGHT + PROMPT_GAP
	pin(prompt, Vector2(0.5, 1.0), Vector2(0.0, -bottom), Control.GROW_DIRECTION_BOTH, Control.GROW_DIRECTION_BEGIN)
	# Clicking the prompt does what E would; keyboard users have E itself, so it takes no focus.
	var margin := capsule_button(prompt, "PromptButton", func(): ui.world.interact_nearest(), 14)
	prompt.get_node("PromptButton").focus_mode = Control.FOCUS_NONE
	prompt.custom_minimum_size.x = PROMPT_MIN_WIDTH
	var row := Kit.row(margin, 10)
	row.name = "PromptRow"
	row.alignment = BoxContainer.ALIGNMENT_CENTER
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	Kit.keycap(row, "E")
	prompt_label = Kit.label(row, "", "Label")
	prompt_label.name = "PromptText"
	asks_chips = AsksChips.new()
	asks_chips.setup(ui, row)
	prompt_glass = ui.add_glass(prompt, PROMPT_HEIGHT * 0.5, "capsule")
	# The screen key's, in the same place (over E's while both show).
	screen_prompt = PanelContainer.new()
	screen_prompt.name = "ScreenPrompt"
	screen_prompt.custom_minimum_size = Vector2(PROMPT_MIN_WIDTH, PROMPT_HEIGHT)
	screen_prompt.visible = false
	ui.root.add_child(screen_prompt)
	var screen_margin := capsule_button(screen_prompt, "ScreenPromptButton", func(): ui.world.use_screen(), 14)
	screen_prompt.get_node("ScreenPromptButton").focus_mode = Control.FOCUS_NONE
	var screen_row := Kit.row(screen_margin, 10)
	screen_row.name = "ScreenPromptRow"
	screen_row.alignment = BoxContainer.ALIGNMENT_CENTER
	screen_row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	screen_prompt_key = Kit.keycap(screen_row, Settings.screen_key_name()).get_child(0) as Label
	screen_prompt_key.name = "ScreenPromptKey"
	screen_prompt_label = Kit.label(screen_row, "", "Label")
	screen_prompt_label.name = "ScreenPromptText"
	ui.add_glass(screen_prompt, PROMPT_HEIGHT * 0.5, "capsule")
	place_screen_prompt(false)

# ---- status ----------------------------------------------------------------------------

## The connection in the identity capsule. A preview window stays "Preview" whatever the server does.
func on_state(state: String) -> void:
	if is_instance_valid(banner):
		status_state = "preview"
	elif state != "ready":
		var starting: String = ui.world.agora_server.state if ui.world.get("agora_server") != null else ""
		status_state = starting if starting in ["starting", "restarting"] else "offline"
	elif ui.sidecar.live:
		status_state = "live"
	else:
		status_state = "test"
	show_status()
	review_offline(state == "ready")
	update_work()

## Offline, nothing can be reviewed: the "Review" and "Answer" toasts give way to one that says so, and that one goes
## when the connection is back (usability fix 6).
func review_offline(connected: bool) -> void:
	if toasts == null:
		return
	if connected:
		toasts.dismiss_where(func(key: String) -> bool: return key == "offline:review")
		return
	var gone := toasts.dismiss_where(func(key: String) -> bool: return key.begins_with("approval:") or key.begins_with("question:"))
	if gone > 0:
		ui.toast("Requests can't be reviewed while %s isn't running" % Records.HELPER, "", Callable(), 8.0, "offline:review")

## The status colour, as the identity capsule's dot shows it (About repeats it).
func status_color() -> Color:
	return Tokens.resolve(STATES[status_state][1])

func show_status() -> void:
	var word: String = STATES[status_state][0]
	ui.status_chip.text = word
	(status_dot.get_theme_stylebox("panel") as StyleBoxFlat).bg_color = status_color()
	identity_button.accessibility_name = "Hyprtown status: %s. Open About" % word
	identity_button.tooltip_text = ("A preview window: a sandboxed copy of the world with one change, not connected to the Hyprtown server."
		if status_state == "preview" else ui.world.agora_server.detail if status_state in ["starting", "restarting"]
		else Records.connection_summary(ui.sidecar))

## Toasts follow the record (usability fix 6): a request's "Review" toast goes as soon as the request is decided or
## withdrawn; each new request is announced once, by identity rather than by count (one can be decided as another
## arrives), and one replacing a request already announced not at all; several arriving together are one toast; and
## none is announced while the Approvals page is open, where it already shows.
func on_approvals(approvals: Dictionary) -> void:
	count_waiting(approvals.get("pending", 0))
	var waiting: Array = approvals.get("items", []).filter(func(item): return item.get("status") == "pending")
	var open := {}
	for item in waiting:
		open[str(item.get("id", ""))] = true
	if toasts:
		toasts.dismiss_where(func(key: String) -> bool:
			return key.begins_with("approval:") and not Array(key.trim_prefix("approval:").split("|")).any(func(id): return open.has(id)))
	var fresh := waiting.filter(func(item): return not announced_approvals.has(str(item.get("id", ""))))
	for item in fresh:
		announced_approvals[str(item.get("id", ""))] = true
	# A request that replaces one already announced (the same publish asked again on newer commits) isn't news: the
	# Work count says it, no toast (DECISIONS 259).
	fresh = fresh.filter(func(item): return not announced_approvals.has(replaced_by(item)))
	if fresh.is_empty() or (ui.current_view == "work" and ui.modal.visible):
		return
	var key := "approval:" + "|".join(PackedStringArray(fresh.map(func(item): return str(item.get("id", "")))))
	if fresh.size() > 1:
		ui.toast("%d requests are waiting for you" % fresh.size(), "Review", ui.show_work, 8.0, key)
		return
	ui.toast(approval_words(fresh[0]), "Review", ui.show_work.bind(true, str(fresh[0].get("id", ""))), 8.0, key)

## The request a card replaces (its payload's `replaces`), or "".
static func replaced_by(item: Dictionary) -> String:
	var payload = item.get("payload", {})
	return str(payload.get("replaces", "")) if payload is Dictionary else ""

## A new request as its toast says it, in plain words; the card holds the exact facts.
func approval_words(item: Dictionary) -> String:
	var who := Records.contractor_name(ui.world, item.get("requested_by", ""))
	match str(item.get("kind", "")):
		"lab.merge":
			# Another desk's card names its own project (lab_tasks.py `project_name`); only the Lab's says the data project.
			var project := str(item.get("payload", {}).get("project_name", "the data project"))
			return "%s finished a change to %s: ready for you to look at" % [who, "your " + project.trim_prefix("the ") if project.begins_with("the ") else project]
		"task.merge":
			return "%s finished “%s”: ready for you to look at" % [who, str(item.get("payload", {}).get("title", "")).trim_suffix(".")]
		"repo.publish":
			return "%s's change can go to GitHub, your online copy, whenever you like" % who
		"repo.sync":
			return "Your online copy on GitHub has changes this computer doesn't have yet"
	return "%s is asking for your approval: %s" % [who, item.get("summary", "")]

## The Work button counts what waits for you (work.gd waiting_count(): cards, questions, and jobs that wait on you without
## a card); `_pending` is kept for callers that pass the approvals' count. While nothing waits but something is under way,
## a small blue dot says so.
func count_waiting(_pending: int = 0) -> void:
	update_work()

func update_work() -> void:
	if ui.approvals_button == null or ui.get("work_page") == null or ui.work_page == null:
		return
	var waiting: int = ui.work_page.waiting_count()
	var working: int = ui.work_page.working_count()
	ui.approvals_button.text = "Work" if waiting == 0 else "Work · %d" % waiting
	var said := PackedStringArray()
	if waiting > 0:
		said.append("%d waiting for you" % waiting)
	if working > 0:
		said.append("%d under way" % working)
	ui.approvals_button.accessibility_name = "Work" + ((", " + ", ".join(said)) if not said.is_empty() else "")
	ui.approvals_button.tooltip_text = WORK_TIP + ((".\nNow: " + ", ".join(said) + ".") if not said.is_empty() else ".")
	tint_approvals(waiting > 0)
	if work_dot != null:
		work_dot.visible = waiting == 0 and working > 0
		place_work_dot()

## The dot sits at the button's top right, like a badge.
func place_work_dot() -> void:
	if work_dot != null and ui.approvals_button != null:
		work_dot.position = Vector2(ui.approvals_button.size.x - 9.0, 7.0)

## J, or the Work button: opens Work, or closes it when it is what's open.
func toggle_work() -> void:
	if ui.modal.visible and ui.current_view in ["work", "job", "decisions"]:
		ui.close_panel()
	else:
		ui.show_work()

## A question for you (questions.py: one Genesis brought you, or a job's, DECISIONS 256): announced once and never held
## for a pause, saying the question itself; Answer opens it in Work (a job's question, on its job's page).
func on_questions(questions: Dictionary) -> void:
	count_waiting(int(ui.sidecar.approvals.get("pending", 0)))
	for q in questions.get("items", []):
		var question_id := str(q.get("id", ""))
		if q.get("status", "") != "with_you" or announced_questions.has(question_id):
			continue
		announced_questions[question_id] = true
		var who := Records.contractor_name(ui.world, str(q.get("asker", "")))
		var job_id := str(q.get("job_id", ""))
		var words := "%s has a question about %s" % [who, q.get("run_title", "")] if q.get("private", false) \
			else "%s asks: %s" % [who, str(q.get("text", ""))]
		ui.toast(words, "Answer", ui.show_work.bind(true, job_id if job_id != "" else question_id), 8.0,
			"question:" + question_id)
	# An answered (or withdrawn) question's toast goes with it.
	var open := {}
	for q in questions.get("items", []):
		if q.get("status", "") == "with_you":
			open["question:" + str(q.get("id", ""))] = true
	if toasts:
		toasts.dismiss_where(func(key: String) -> bool: return key.begins_with("question:") and not open.has(key))

## Waiting approvals tint the button orange, so the count is seen without being read.
func tint_approvals(waiting: bool) -> void:
	ui.approvals_button.theme_type_variation = "OrnamentAttention" if waiting else "OrnamentGhost"

# ---- toasts and the preview banner -----------------------------------------------------------

func toast(text: String, action_text: String = "", action: Callable = Callable(), seconds: float = 4.0, key: String = "") -> void:
	if toasts:
		toasts.show(text, action_text, action, seconds, key)

## Toasts start at the top of the window, or below the preview banner where there is one.
func toast_top() -> float:
	if is_instance_valid(banner) and banner.visible:
		return banner.get_global_rect().end.y + Toasts.GAP
	return Tokens.CHROME_TOP

## In a preview window: says plainly that this is a sandboxed copy with the change, not the user's world.
## It stands aside while a panel is open (the identity capsule still reads "Preview").
func show_preview_banner(title: String) -> void:
	if not is_instance_valid(banner):
		banner = PanelContainer.new()
		banner.name = "PreviewBanner"
		banner.theme_type_variation = "GlassPanel"
		banner.custom_minimum_size.x = BANNER_WIDTH
		ui.root.add_child(banner)
		pin(banner, Vector2(0.5, 0.0), Vector2(0.0, Tokens.CHROME_TOP), Control.GROW_DIRECTION_BOTH, Control.GROW_DIRECTION_END)
		var column := Kit.column(banner, 4)
		var line := Kit.row(column, 8)
		line.alignment = BoxContainer.ALIGNMENT_CENTER
		Kit.status_dot(line, Tokens.ACCENT, 8)
		Kit.label(line, "Preview · not your world yet", "CaptionStrong", Tokens.ACCENT)
		banner_title = Kit.label(column, "", "Subhead")
		banner_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		banner_title.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		for note in ["A sandboxed copy with this change, not connected to the Hyprtown server.", "Close the window to go back."]:
			Kit.paragraph(column, note, "Caption").horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		ui.add_glass(banner, 20, "panel")
	banner_title.text = title
	on_state(ui.sidecar.state)
	update_banner()

func update_banner() -> void:
	if is_instance_valid(banner):
		banner.visible = not ui.photo_mode and not ui.modal.visible

# ---- the context prompt ------------------------------------------------------------------

## E does nothing while a panel is open, so the prompt only shows over the bare world (nor while a screen is in use:
## the page has the keys; nor while the view is framed on a screen's glass).
func prompt_allowed() -> bool:
	var screen_use = ui.world.get("screen_use")
	return not ui.modal.visible and not ui.photo_mode and ui.world.player.window_has_focus \
		and not (screen_use != null and (screen_use.in_use() or is_instance_valid(screen_use.get("framed_by"))))

## Asks the world what E would act on and says so, or fades the prompt when nothing is in reach.
func update_prompt() -> void:
	if not prompt_allowed():
		hide_prompt(false)
		update_screen_prompt({})
		return
	var nearest: Dictionary = ui.world.nearest_interaction()
	update_screen_prompt(ui.world.screen_offer() if ui.world.has_method("screen_offer") else {}, not nearest.is_empty())
	if nearest.is_empty():
		hide_prompt(true)
		return
	prompt_label.text = nearest["prompt"]
	asks_chips.update(str(nearest.get("contractor", "")))
	prompt.accessibility_name = "%s: press E" % nearest["prompt"]
	if not prompt_on:
		show_prompt()

## The screen key's prompt: "C  Use screen" while a screen is in view to use (`offer`, screen_use.gd offer()), over
## E's prompt when that shows too (`stacked`), else in its place.
func update_screen_prompt(offer: Dictionary, stacked := false) -> void:
	if screen_prompt == null:
		return
	if offer.is_empty():
		screen_prompt.visible = false
		return
	var key := Settings.screen_key_name()
	screen_prompt_key.text = key
	screen_prompt_label.text = str(offer["prompt"])
	screen_prompt.accessibility_name = "%s: press %s" % [offer["prompt"], key]
	place_screen_prompt(stacked)
	screen_prompt.visible = true

func place_screen_prompt(stacked: bool) -> void:
	var bottom := ORNAMENT_BOTTOM + ORNAMENT_HEIGHT + PROMPT_GAP + (PROMPT_HEIGHT + 8.0 if stacked else 0.0)
	pin(screen_prompt, Vector2(0.5, 1.0), Vector2(0.0, -bottom), Control.GROW_DIRECTION_BOTH, Control.GROW_DIRECTION_BEGIN)

func show_prompt() -> void:
	prompt_on = true
	if prompt_tween:
		prompt_tween.kill()
	if not prompt.visible:
		prompt.modulate.a = 0.0
		prompt_glass.modulate.a = 0.0
		prompt.visible = true
	prompt_tween = ui.create_tween().set_parallel(true)
	for node: CanvasItem in [prompt, prompt_glass]:
		prompt_tween.tween_property(node, "modulate:a", 1.0, PROMPT_FADE_IN)

## `animate` fades it out; otherwise (a panel opening, photo mode) it goes at once.
func hide_prompt(animate: bool) -> void:
	if not prompt_on and (animate or not prompt.visible):
		return
	prompt_on = false
	if prompt_tween:
		prompt_tween.kill()
	if not animate:
		prompt.visible = false
		return
	prompt_tween = ui.create_tween().set_parallel(true)
	for node: CanvasItem in [prompt, prompt_glass]:
		prompt_tween.tween_property(node, "modulate:a", 0.0, Tokens.MOTION_FADE)
	prompt_tween.chain().tween_callback(func(): prompt.visible = false)

# ---- places --------------------------------------------------------------------------------

func select_place(index: int) -> void:
	ui.world.travel(index)
	set_selected_place(index)

## Marks the stop you are at: the nearest place whose Arrival (or created contractor) is within PLACE_RANGE, or none.
func update_place() -> void:
	var player: Node3D = ui.world.player
	var nearest := -1
	var best := PLACE_RANGE
	var stops: Array[Dictionary] = ui.world.travel_stops()
	for index in stops.size():
		var stop: Dictionary = stops[index]
		var mark: Node3D = null
		if int(stop["place"]) >= 0:
			mark = ui.world.destinations[int(stop["place"])].get_node_or_null("Arrival")
		else:
			mark = ui.world.bodies.get(stop["contractor"])
		if mark == null or not is_instance_valid(mark):
			continue
		var offset := mark.global_position - player.global_position
		var distance := Vector2(offset.x, offset.z).length()
		if distance <= best:
			best = distance
			nearest = index
	set_selected_place(nearest)

func set_selected_place(index: int) -> void:
	for place: Button in places.get_children():
		place.set_pressed_no_signal(place.get_index() == index)

# ---- view ------------------------------------------------------------------------------------

## Photo mode (F8): only the world. The chrome, toasts, prompt and banner all go, and come back after.
func set_photo_mode(enabled: bool) -> void:
	for control in ui.chrome:
		control.visible = not enabled
	if enabled:
		if toasts:
			toasts.clear()
		if prompt:
			hide_prompt(false)
			update_screen_prompt({})
	update_banner()

## Returns whether the window is now fullscreen.
func toggle_fullscreen() -> bool:
	var window := ui.get_window()
	var leaving := is_fullscreen()
	if leaving:
		window.mode = previous_window_mode
	else:
		previous_window_mode = window.mode
		window.mode = Window.MODE_FULLSCREEN
	return not leaving

func is_fullscreen() -> bool:
	var mode := ui.get_window().mode
	return mode == Window.MODE_FULLSCREEN or mode == Window.MODE_EXCLUSIVE_FULLSCREEN

## "?": the controls sheet, or back to the world if it is already open.
func toggle_controls() -> void:
	if ui.current_view == "controls" and ui.modal.visible:
		ui.close_panel()
	else:
		ui.show_controls()

## B: the browser, or back to the world if it is already open.
func toggle_browser() -> void:
	if ui.current_view == "browser" and ui.modal.visible:
		ui.close_panel()
	else:
		ui.show_browser()

func on_panel_changed() -> void:
	if prompt and not prompt_allowed():
		hide_prompt(false)
		update_screen_prompt({})
	update_banner()
	# A window moving or growing reports every frame of it: the toasts follow once per frame.
	if toasts and not toasts_dirty:
		toasts_dirty = true
		relayout_toasts.call_deferred()

func relayout_toasts() -> void:
	toasts_dirty = false
	toasts.layout()

# ---- input and timers -----------------------------------------------------------------------

## F8 and F11 are not characters, so they work even while typing.
func _input(event: InputEvent) -> void:
	var key := event as InputEventKey
	if key == null or not key.pressed or key.echo:
		return
	if ui.controls_sheet.rebinding and ui.controls_sheet.take_key(key):
		get_viewport().set_input_as_handled()  # the "?" sheet's Screen key or Talk key: this press is the new key
		return
	if key.keycode == KEY_F11:
		var screen_use = ui.world.get("screen_use") if ui.world != null else null
		if screen_use != null and screen_use.in_use():
			return  # A browser screen in use takes F11: its page fills the window (scripts/browser/screen_use.gd).
		ui.controls_sheet.refresh(toggle_fullscreen())
		get_viewport().set_input_as_handled()
	elif key.keycode == KEY_F8:
		ui.set_photo_mode(not ui.photo_mode)
		get_viewport().set_input_as_handled()

## "?" by the character it types, so it works on any keyboard layout; B by its place, like the walking keys. A
## text field or the browser's page with the keyboard types them instead (and takes the key before it gets here);
## the busy check covers the rest.
func _unhandled_key_input(event: InputEvent) -> void:
	var key := event as InputEventKey
	if key == null or not key.pressed or key.echo or ui.world.player.keyboard_is_busy():
		return
	if key.unicode == 63:
		toggle_controls()
		get_viewport().set_input_as_handled()
	elif key.physical_keycode == KEY_B and not (key.ctrl_pressed or key.meta_pressed or key.alt_pressed):
		toggle_browser()
		get_viewport().set_input_as_handled()
	elif key.physical_keycode == KEY_J and not (key.ctrl_pressed or key.meta_pressed or key.alt_pressed):
		toggle_work()
		get_viewport().set_input_as_handled()

func _process(delta: float) -> void:
	if toasts == null:
		return
	toasts.process(delta)
	light_clock -= delta
	if light_clock <= 0.0:
		light_clock = LIGHT_INTERVAL
		ui.update_glass_light()
	place_clock -= delta
	if place_clock <= 0.0:
		place_clock = PLACE_INTERVAL
		update_place()
	prompt_clock -= delta
	if prompt_clock <= 0.0:
		prompt_clock = PROMPT_INTERVAL
		update_prompt()
