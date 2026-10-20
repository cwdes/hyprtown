extends RefCounted
## The contractors directory and the charter, two of the three tabs of one window (the org chart between them is
## scripts/ui/pages/org.gd): who is here and what each is doing, and what each may do as the Agora server enforces it. Everything shown comes from the server's own
## records (the charter, the approvals queue and run snapshots), never from local guesses: a contractor is
## "Working" only while a run it leads is reported running, and "Needs you" counts its pending approvals.
const Tokens = preload("res://scripts/ui/tokens.gd")
const Kit = preload("res://scripts/ui/kit.gd")
const Records = preload("res://scripts/ui/records.gd")
## The board moved to Work (DECISIONS 248): the directory is about who is here and what each may do.
## The first tab is everyone here: the window's title already says "Contractors".
const TABS := ["Everyone", "Org", "Charter", "Permissions"]
const TAB_NAMES := ["TabContractors", "TabOrg", "TabCharter", "TabPermissions"]
const TAB_VIEWS := ["directory", "org", "charter", "permissions"]

var ui: CanvasLayer
## The status words the open directory shows, per contractor, to notice when a run changes them.
var shown := {}

func setup(owner_ui: CanvasLayer) -> void:
	ui = owner_ui
	# Run snapshots are not routed to the directory; it follows them itself so "Working" never goes stale.
	ui.sidecar.run_changed.connect(on_run)

func show_directory(animate: bool = true) -> void:
	var records: Array = ui.world.contractor_records()
	ui.shell.begin("Contractors", {"subtitle": "%d contractors" % records.size(), "view": "directory", "animate": animate})
	tabs(0)
	shown.clear()
	var list := Kit.column(ui.content, 6)
	list.name = "ContractorList"
	for record in records:
		contractor_row(list, record)
	Kit.paragraph(ui.content, Records.connection_summary(ui.sidecar), "Caption").name = "Connection"

## A run started or stopped: redraw the open directory if what it says about anyone changed.
func on_run(_run: Dictionary) -> void:
	if ui.current_view != "directory":
		return
	for id in shown:
		if status_words(id) != shown[id]:
			ui.refresh_view()
			return

## Contractors | Org | Charter | Permissions, under the window's title, across its width.
func tabs(selected: int) -> void:
	var line := Kit.shrinkable(Kit.segmented(ui.shell.header_slot(), PackedStringArray(TABS), selected, select_tab, PackedStringArray(TAB_NAMES)))
	line.get_parent().name = "Tabs"
	line.get_parent().size_flags_horizontal = Control.SIZE_EXPAND_FILL
	# Five segments, each as wide as its name and sharing what room is left equally: as wide as the longest name
	# each, five no longer fit a narrow docked window.
	for button in line.get_children():
		button.size_flags_horizontal = Control.SIZE_EXPAND_FILL

func select_tab(index: int) -> void:
	if ui.current_view == TAB_VIEWS[index]:
		return
	match TAB_VIEWS[index]:
		"directory": show_directory()
		"org": ui.show_org()
		"charter": show_charter()
		"permissions": ui.show_permissions()

## One contractor as a single button: its circle, name and role, what it is doing now, and "›".
func contractor_row(list: Control, record: Dictionary) -> void:
	var id: String = record["id"]
	# The row and, beside it (never inside it: one control, one action), "Go there".
	var holder := Kit.row(list, 8)
	holder.name = "Line_" + id
	var row := Kit.row_button(holder, "Open_" + id, ui.show_contractor.bind(id))
	row.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	go_there_button(holder, id)
	var line := Kit.row_content(row)
	Kit.avatar(line, record, 36)
	var names := Kit.column(line, 1)
	names.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	names.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	Kit.label(names, record["name"], "Subhead")
	var role: String = str(record.get("role", ""))
	if record.get("origin") == "created":
		role += " · drafted by %s" % Records.contractor_name(ui.world, record["created_by"])
	var role_label := Kit.label(names, role, "Caption", Tokens.SECONDARY)
	role_label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	# The label shrinks to its row: a long status line is trimmed, never pushing the row wider than the window.
	role_label.custom_minimum_size.x = 1.0
	role_label.clip_text = true
	var states := status_chips(line, id)
	# What it is doing, in its words, takes the role's line while there is something to say (the role stays in the
	# tooltip); the chip keeps to a word or two.
	var detail := status_detail(states)
	if detail != "":
		role_label.text = detail
		role_label.tooltip_text = "%s\n%s" % [role, detail]
		role_label.mouse_filter = Control.MOUSE_FILTER_PASS
	Kit.disclosure(line, row)
	Kit.click_through(line)
	# The row has no text of its own; screen readers get the whole line.
	var said := PackedStringArray([record["name"], role])
	said.append_array(states)
	row.accessibility_name = ". ".join(said) + ". Open"
	row.tooltip_text = "Open %s" % record["name"]

## "Go there" (usability fix 10): travels to stand by the contractor, as its stop on the bar does; none for one that
## walks with you (it is already here) or has no stop. Returns the button, or null.
func go_there_button(parent: Control, id: String) -> Button:
	var world: Node3D = ui.world
	var stop: int = world.stop_of(id)
	if stop < 0 or (world.residents != null and world.residents.is_following(id)):
		return null
	var go := Kit.button(parent, "Go there", world.travel.bind(stop), "Small")
	go.name = "GoThere_" + id
	go.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	go.tooltip_text = "%s%s" % [world.travel_stops()[stop]["tooltip"], ". Where you stand doesn't change what anyone may do."]
	return go

## What the Agora server reports about a contractor right now, as chips; returns their words.
func status_chips(line: Control, contractor_id: String) -> PackedStringArray:
	var chips := Kit.row(line, 6)
	chips.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	var words := status_words(contractor_id)
	shown[contractor_id] = words
	var said := {}
	for word in words:
		# A chip says the state in a word or two ("Needs you · 1", "Working"); what it is about goes on the row's second
		# line (status_detail()). One chip per state.
		var short := word.get_slice(":", 0).strip_edges()
		var state := short.get_slice(" · ", 0).trim_suffix(" (sample)")
		if said.has(state):
			if short.contains(" · "):
				(said[state] as Label).text = short
			continue
		var color := Tokens.OFFLINE if word == "Offline" else (Tokens.NEEDS_YOU if word.begins_with("Needs you") else Tokens.INFO)
		var chip := Kit.chip(chips, short, color, word if word != short else "")
		said[state] = chip.get_child(0).get_child(1)
	return words

## The words after the first status's colon ("Working: Run 1: baking…" says "Run 1: baking…"), capitalised; "" for none.
static func status_detail(words: PackedStringArray) -> String:
	for word in words:
		if word.contains(": "):
			var detail := word.substr(word.find(": ") + 2).strip_edges()
			return detail.left(1).to_upper() + detail.substr(1)
	return ""

## The status of the agent's newest live job, in a few words ("" for none): "Needs you: …", "Working: …", "Being
## checked", "Paused: …", "Queued: …". A private lane's job says only its state.
func job_status_words(contractor_id: String) -> String:
	var newest := {}
	for job in ui.sidecar.jobs.get("items", []):
		if job is Dictionary and str(job.get("agent_id", "")) == contractor_id \
				and str(job.get("state", "")) in ["proposed", "running", "waiting", "paused"] \
				and (newest.is_empty() or str(job.get("created_at", "")) > str(newest.get("created_at", ""))):
			newest = job
	var said: Dictionary = newest.get("status", {}) if newest.get("status") is Dictionary else {}
	if said.is_empty():
		return ""
	var state := str(said.get("state", ""))
	var label: String = {"needs_you": "Needs you", "working": "Working", "checking": "Being checked",
		"paused": "Paused", "queued": "Queued"}.get(state, "")
	if label == "":
		return ""
	var why := str(said.get("why", "")).trim_prefix("Paused: ")
	if bool(newest.get("private", false)) or state == "checking" or why == "":
		return label
	return "%s: %s" % [label, why.left(72)]

## Its live job's status first (job_status_words); "Needs you · N" counts its pending approvals; "Working" means a run
## it leads is reported running; else its live board items say "Working: <title>", "Supervising: <title>" or
## "Blocked: <title>" (sidecar board.py `work`).
func status_words(contractor_id: String) -> PackedStringArray:
	var words := PackedStringArray()
	if not ui.sidecar.is_ready():
		# Its runs and requests are unknowable while the server is down; don't show stale ones.
		words.append("Offline")
		return words
	# Its live job's one status (sidecar jobs.py `status_of`, DECISIONS 231): the words the world's signs and the phone
	# show too.
	var told := job_status_words(contractor_id)
	if told != "":
		words.append(told)
	var waiting := 0
	for item in ui.sidecar.approvals.get("items", []):
		if item["status"] == "pending" and item.get("requested_by", "") == contractor_id:
			waiting += 1
	if waiting > 0:
		words.append("Needs you · %d" % waiting)
	for run in ui.sidecar.runs.values():
		if told == "" and run.get("contractor_id", "") == contractor_id and run.get("status", "") == "running":
			words.append("Working (sample)" if run.get("source", "") == "sample" else "Working")
			break
	var item: Dictionary = ui.sidecar.board_work(contractor_id) if ui.sidecar.has_method("board_work") else {}
	var label: String = {"working": "Working", "supervising": "Supervising", "blocked": "Blocked"}.get(str(item.get("state", "")), "")
	if label != "" and not (label == "Working" and words.size() > 0 and words[-1].begins_with("Working")):
		words.append("%s: %s%s" % [label, str(item.get("title", "")).left(48), " (sample)" if bool(item.get("sample", false)) else ""])
	return words

# ---- charter --------------------------------------------------------------------------------

func show_charter(animate: bool = true) -> void:
	ui.shell.begin("Charter", {"subtitle": "What each contractor may do", "view": "charter", "animate": animate})
	tabs(2)
	var content: VBoxContainer = ui.content
	var sidecar: Node = ui.sidecar
	var intro := Kit.column(content, 2)
	Kit.paragraph(intro, "The Hyprtown server gives a contractor a tool only if it holds it here, and checks again every time the tool is used.", "Callout")
	Kit.paragraph(intro, "Only you can change it (data/charter.json).", "Caption")
	if sidecar.charter.is_empty():
		ui.not_connected(content, "The charter is kept by %s, which isn't running. Start it to see what each contractor may do." % Records.HELPER)
		return
	if not sidecar.is_ready():
		Kit.status_line(content, "%s isn't running: showing the charter as last seen." % Records.HELPER, Tokens.OFFLINE).name = "Stale"
	var records: Array = sidecar.charter["contractors"]
	for capability in sidecar.charter["capabilities"]:
		capability_card(content, capability, records)
	var lineage := records.filter(func(record): return record.get("origin") == "created")
	if not lineage.is_empty():
		var card := Kit.card(content)
		card.get_parent().name = "CreatedThroughApprovals"
		Kit.label(card, "Created through approvals", "Subhead")
		for record in lineage:
			Kit.paragraph(card, "%s — drafted by %s, approved %s" % [record["name"], Records.contractor_name(ui.world, record["created_by"]),
				Records.format_time(str(record.get("approved_at", "")))], "Body", Tokens.PRIMARY)
	Kit.paragraph(content, "Each contractor's conversation and memory notebook are private to it. Genesis organizes Hyprtown but cannot read them.",
		"Caption").name = "Privacy"

## One capability: whether it exists yet, what it does, who holds it and how.
func capability_card(content: Control, capability: Dictionary, records: Array) -> void:
	var id: String = capability["id"]
	var built: bool = capability.get("status", "") == "active"
	var card := Kit.card(content)
	card.get_parent().name = "Capability_" + id.replace(".", "_")
	var top := Kit.row(card, 8)
	var title := Kit.label(top, capability["label"], "Subhead")
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	title.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	Kit.chip(top, "Active" if built else "Not built yet", Tokens.SUCCESS if built else Tokens.OFFLINE).size_flags_vertical = Control.SIZE_SHRINK_CENTER
	Kit.paragraph(card, capability.get("summary", ""), "Body")
	var holders := Kit.flow(card)
	holders.name = "Holders"
	for record in records:
		if not record["grants"].has(id):
			continue
		var mode: String = record["grants"][id]
		if built:
			Kit.chip(holders, "%s · %s" % [record["name"], Records.mode_text(mode)], Tokens.SUCCESS if mode == "allow" else Tokens.NEEDS_YOU)
		else:
			# Granted, but no tool exists: it does nothing yet, so it must not look like a working grant.
			Kit.chip(holders, "%s · granted, not built" % record["name"], Tokens.OFFLINE,
				"The charter grants it, but the Hyprtown server has no tool for it yet, so it does nothing.")
	if holders.get_child_count() == 0:
		Kit.chip(holders, "No one", Tokens.OFFLINE)
	var delegated: Dictionary = ui.sidecar.charter.get("delegation", {}).get(id, {})
	if delegated.has("may_grant"):
		var labels := PackedStringArray()
		for granted in delegated["may_grant"]:
			labels.append(ui.sidecar.capability(granted).get("label", granted))
		Kit.paragraph(card, "New contractors may be given only: %s. You approve each draft." % ", ".join(labels), "Caption")
