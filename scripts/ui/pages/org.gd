extends RefCounted
## The org chart, the middle tab of the directory: who reports to whom, what each may do and what each is doing
## now. The lines come from the charter's org chart (data/charter.json, validated when the Agora server starts),
## the grants from the same charter it enforces, and every state from the server's records: pending approvals,
## questions (questions.py) and run snapshots. A reporting line grants nothing; the page says so. Builder's crew
## is drawn only from a running run's helpers, never from a fixed list.
const Tokens = preload("res://scripts/ui/tokens.gd")
const Kit = preload("res://scripts/ui/kit.gd")
const Records = preload("res://scripts/ui/records.gd")
## How far each level of the chart sits in from the one above it.
const INDENT := 26
const RULES := "Requests for help go up the chart: a contractor asks Genesis, and Genesis answers, brings it to you, or says to use best judgment. Only Genesis contacts you. A reporting line grants nothing: what each may do is on the Charter tab, and only you change it (data/charter.json)."

var ui: CanvasLayer
## What the open chart says about each contractor (its state and its crew line), to notice when a run changes it.
var shown := {}
## What the open chart says about how Genesis reaches you, to notice when the phone line changes it.
var shown_reach := ""

func setup(owner_ui: CanvasLayer) -> void:
	ui = owner_ui
	# Run snapshots are not routed to pages; the chart follows them itself so "Working" and the crew never go stale.
	ui.sidecar.run_changed.connect(on_run)
	ui.sidecar.phone_changed.connect(on_phone)

func show(animate: bool = true) -> void:
	ui.shell.begin("Organization", {"subtitle": "Who reports to whom", "view": "org", "animate": animate})
	ui.directory_page.tabs(1)
	shown.clear()
	var content: VBoxContainer = ui.content
	var sidecar: Node = ui.sidecar
	if sidecar.charter.is_empty():
		ui.not_connected(content, "The org chart is kept by %s, which isn't running. Start it to see it." % Records.HELPER)
		return
	if not sidecar.is_ready():
		Kit.status_line(content, "%s isn't running: showing the chart as last seen." % Records.HELPER, Tokens.OFFLINE).name = "Stale"
	var org: Dictionary = sidecar.charter.get("org", {})
	var root_id := str(org.get("root", "you"))
	var chart := Kit.column(content, 10)
	chart.name = "OrgChart"
	you_row(chart, root_id)
	var drawn := {}
	reports_block(chart, root_id, managers(org), drawn)
	Kit.paragraph(content, RULES, "Caption").name = "OrgRules"

## Each contractor's manager: the chart's line, else the one on its record, else its creator, else the right hand
## (and the right hand reports to you). The server validates the chart; this only keeps everyone on the page when
## a record arrives without its line (an older server, or a contractor created a moment ago).
func managers(org: Dictionary) -> Dictionary:
	var lines: Dictionary = org.get("lines", {})
	var root_id := str(org.get("root", "you"))
	var right_hand := str(org.get("right_hand", "genesis"))
	var records: Array = ui.world.contractor_records()
	var known: Array = records.map(func(record): return record["id"])
	var result := {}
	for record in records:
		var id: String = record["id"]
		var line = lines.get(id, record.get("reports_to", ""))
		var boss := "" if line == null else str(line)
		if boss == "" and record.get("origin") == "created" and record.get("created_by") != null:
			boss = str(record["created_by"])
		if boss != root_id and (boss == id or not known.has(boss)):
			boss = root_id if id == right_hand else right_hand
		result[id] = boss
	return result

## You, at the top: the only one who decides, and how Genesis reaches you.
func you_row(parent: Control, root_id: String) -> void:
	var line := Kit.row(parent, 12)
	line.name = "Org_" + root_id
	line.custom_minimum_size.y = 52
	Kit.avatar(line, {"name": "You", "accent": Tokens.YOU.to_html(false)}, 36)
	var names := Kit.column(line, 1)
	names.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	names.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	Kit.label(names, "You", "Subhead")
	shown_reach = reach_text()
	var caption := Kit.paragraph(names, "Decide what needs deciding. " + shown_reach, "Caption")
	caption.name = "YouCaption"

## How Genesis reaches you, as the phone line last reported it. The client forgets the phone when the connection
## drops, so offline says it is unknown rather than "doesn't message phones"; a refused bot token is not "not paired".
func reach_text() -> String:
	var reach := "Genesis reaches you here"
	if not ui.sidecar.is_ready():
		return reach + "; whether it can reach your phone is unknown while the Hyprtown server is offline."
	var phone: Dictionary = ui.sidecar.phone
	if phone.is_empty():
		return reach + "; this Hyprtown server doesn't message phones."
	var words := {"paired": "paired", "pairing": "pairing", "unpaired": "not paired", "off": "off",
		"error": "not working: see About"}
	return reach + ", or on your phone (%s)." % words.get(str(phone.get("state", "")), "state unknown")

## The phone line changed: redraw the open chart only if what it says about reaching you changed.
func on_phone(_phone: Dictionary) -> void:
	if ui.current_view == "org" and ui.modal.visible and reach_text() != shown_reach:
		ui.refresh_view()

## The contractors who report to `manager_id`, each with its own reports under it, set in by one level with a rule
## down the left.
func reports_block(parent: Control, manager_id: String, lines: Dictionary, drawn: Dictionary) -> void:
	var records: Array = ui.world.contractor_records().filter(func(record): return lines.get(record["id"], "") == manager_id and not drawn.has(record["id"]))
	if records.is_empty():
		return
	var block := Kit.row(parent, 0)
	block.name = "Reports_" + manager_id
	var gutter := Control.new()
	gutter.custom_minimum_size.x = INDENT
	gutter.mouse_filter = Control.MOUSE_FILTER_IGNORE
	block.add_child(gutter)
	var rule := ColorRect.new()
	rule.color = Tokens.HAIRLINE
	rule.mouse_filter = Control.MOUSE_FILTER_IGNORE
	rule.anchor_left = 0.0
	rule.anchor_right = 0.0
	rule.anchor_bottom = 1.0
	rule.offset_left = 17
	rule.offset_right = 19
	gutter.add_child(rule)
	var column := Kit.column(block, 10)
	column.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	for record in records:
		drawn[record["id"]] = true
		member(column, record)
		reports_block(column, record["id"], lines, drawn)

## One contractor: a row that opens it (circle, name, role, what it is doing now), what it may do, and its crew.
func member(parent: Control, record: Dictionary) -> void:
	var id: String = record["id"]
	var node := Kit.column(parent, 4)
	node.name = "Node_" + id
	var row := Kit.row_button(node, "Org_" + id, ui.show_contractor.bind(id), 56)
	var line := Kit.row_content(row)
	Kit.avatar(line, record, 32)
	var names := Kit.column(line, 1)
	names.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	names.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	Kit.label(names, record["name"], "Subhead")
	var role := Kit.label(names, str(record.get("role", "")), "Caption", Tokens.SECONDARY)
	role.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	var state := state_word(id)
	var chip := Kit.chip(line, state, state_color(state))
	chip.name = "State"
	chip.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	Kit.disclosure(line, row)
	Kit.click_through(line)
	row.accessibility_name = ". ".join(PackedStringArray([record["name"], str(record.get("role", "")), state])) + ". Open"
	row.tooltip_text = "Open %s" % record["name"]
	# What it may do and its crew sit under the name, not under the circle.
	var inset := MarginContainer.new()
	inset.add_theme_constant_override("margin_left", 56)
	inset.mouse_filter = Control.MOUSE_FILTER_IGNORE
	node.add_child(inset)
	var below := Kit.column(inset, 4)
	below.name = "About_" + id
	grants_line(below, record)
	var crew := ""
	if int(ui.world.place_record(str(record.get("home_place_id", ""))).get("workbenches", 0)) > 0:
		crew = crew_text(id)
		Kit.paragraph(below, crew, "Caption", Tokens.SECONDARY).name = "Crew_" + id
	shown[id] = [state, crew]

## What it may do, as the charter grants it: built ones with how (on its own / asks you first), unbuilt ones grey.
func grants_line(parent: Control, record: Dictionary) -> void:
	var flow := Kit.flow(parent, 10)
	flow.add_theme_constant_override("v_separation", 0)
	flow.name = "Grants_" + str(record["id"])
	var grants: Dictionary = record.get("grants", {})
	if grants.is_empty():
		Kit.label(flow, "May: nothing beyond conversation", "Caption", Tokens.TERTIARY)
		return
	Kit.label(flow, "May:", "Caption", Tokens.TERTIARY)
	for capability_id in grants:
		var capability: Dictionary = ui.sidecar.capability(capability_id)
		var label := str(capability.get("label", capability_id))
		if capability.get("status", "") == "active":
			Kit.label(flow, "%s (%s)" % [label, Records.mode_text(str(grants[capability_id]))], "Caption", Tokens.SECONDARY)
		else:
			var words := Kit.label(flow, "%s (not built)" % label, "Caption", Tokens.TERTIARY)
			words.tooltip_text = "The charter grants it, but the Hyprtown server has no tool for it yet, so it does nothing."
			words.mouse_filter = Control.MOUSE_FILTER_STOP

## One word for what the server reports about a contractor now; the first that holds wins.
func state_word(contractor_id: String) -> String:
	var sidecar: Node = ui.sidecar
	if not sidecar.is_ready():
		# Its runs, requests and questions are unknowable while the server is down; don't show stale ones.
		return "Offline"
	var waiting := 0
	for item in sidecar.approvals.get("items", []):
		if item.get("status", "") == "pending" and item.get("requested_by", "") == contractor_id:
			waiting += 1
	var asking := false
	for question in sidecar.questions.get("items", []):
		if question.get("asker", "") != contractor_id:
			continue
		match str(question.get("status", "")):
			"with_you":
				waiting += 1
			"open", "with_genesis":
				asking = true
	if waiting > 0:
		return "Needs you · %d" % waiting
	if asking:
		return "Asking Genesis"
	var run := running_run(contractor_id)
	if not run.is_empty():
		return "Working (sample)" if run.get("source", "") == "sample" else "Working"
	return "Idle"

func state_color(state: String) -> Color:
	if state.begins_with("Needs you"):
		return Tokens.NEEDS_YOU
	if state == "Asking Genesis" or state.begins_with("Working"):
		return Tokens.INFO
	return Tokens.OFFLINE

## A run it leads that the server reports running, or {}.
func running_run(contractor_id: String) -> Dictionary:
	if not ui.sidecar.is_ready():
		return {}
	for run in ui.sidecar.runs.values():
		if run.get("contractor_id", "") == contractor_id and run.get("status", "") == "running":
			return run
	return {}

## Its crew, only as a running run reports it: helpers join for each task and leave when it ends.
func crew_text(contractor_id: String) -> String:
	var words := PackedStringArray()
	for helper in running_run(contractor_id).get("helpers", []):
		var state := str(helper.get("state", ""))
		if state == "gone":
			continue
		words.append("%s (%s)" % [str(helper.get("label", "Helper")), Records.HELPER_WORDS.get(state, state)])
	if words.is_empty():
		return "Helpers join for each task; none at work now."
	return "Crew now: " + ", ".join(words)

## A run started, changed or stopped: redraw the open chart if what it says about anyone changed.
func on_run(_run: Dictionary) -> void:
	if ui.current_view != "org":
		return
	for id in shown:
		var crew: String = shown[id][1]
		if state_word(id) != shown[id][0] or (crew != "" and crew_text(id) != crew):
			ui.refresh_view()
			return
