extends SceneTree
## Charts in the owner's panels (scripts/ui/chart_card.gd, chart_plot.gd; DECISIONS 203 and the interactive cards'
## entry), fed the Agora server's own message shapes (sidecar/agora_sidecar/charts.py) with the socket paused
## (headless, offline):
##   - make_chart's result in a conversation is a "Made a chart" chip with the chart's card under it, which asks the
##     server for the chart for that conversation and says it's loading until the answer comes;
##   - fed the chart, the card draws it from its series: hover and keyboard focus give each point's exact value,
##     label and source in words; the unverified point keeps its † and says "not found in its source"; the tainted
##     mark stays; Chart / Table switches to a table sortable by column; sources are chips named in words;
##   - each kind is drawn (upright and lying bars, lines, a timeline, a table); a network and an old record without
##     its series show the server's picture;
##   - a private lane's counts-only view shows only its counts;
##   - a board entry's chart ref asks for the board's view and draws the same card;
##   - ⤢ opens it large and Esc comes back; a chart the server no longer has says so.
##   godot --headless --path . --script tests/charts_test.gd
const Levels = preload("res://scripts/charter_levels.gd")
const Wait = preload("res://tests/wait.gd")
const ChartCard = preload("res://scripts/ui/chart_card.gd")

const CHART := "ch_0123abcd"
const JOB := "jb_0a1b2c3d"
const EDGAR := "url:https://data.sec.gov/api/xbrl/companyfacts/CIK0000796343.json"
var finished := false
var scene: Node3D
var ui: CanvasLayer

func _initialize() -> void:
	OS.set_environment("AGORA_PORT", "1")
	run.call_deferred()
	watchdog.call_deferred()

func watchdog() -> void:
	await create_timer(60.0).timeout
	if not finished:
		push_error("Charts test timed out after an assertion.")
		quit(1)

func frames(count: int = 2) -> void:
	for i in count:
		await process_frame

func feed(message: Dictionary) -> void:
	scene.sidecar.handle(JSON.stringify(message))

func text_of(control: Node) -> String:
	return " ".join(control.find_children("*", "Label", true, false).map(func(label): return label.text)) + " " + \
		" ".join(control.find_children("*", "Button", true, false).map(func(button): return button.text))

func asked() -> Array:
	return scene.sidecar.outbox.filter(func(m): return str(m.get("type", "")) == "chart")

func png(w: int = 64, h: int = 40) -> String:
	var image := Image.create(w, h, false, Image.FORMAT_RGB8)
	image.fill(Color("1d1c1a"))
	return Marshalls.raw_to_base64(image.save_png_to_buffer())

func adobe() -> Dictionary:
	return {"id": CHART, "by": "genesis", "kind": "bar", "title": "Adobe revenue by fiscal year", "unit": "USD bn",
		"x_label": "Fiscal year", "tainted": true, "private": false, "sample": false,
		"series": [{"name": "Revenue", "points": [{"x": "FY2023", "y": 19.41, "ref": JOB}, {"x": "FY2024", "y": 25.0, "ref": JOB},
			{"x": "FY2022", "y": 17.61, "ref": EDGAR}]}],
		"unverified": ["series[0].points[1]"], "why": {"series[0].points[1]": "25 isn't in the note"},
		"sources": [JOB, EDGAR]}

func run() -> void:
	assert(ResourceLoader.exists("res://scenes/nordic_environment.scn"), "Bake the Nordic world first.")
	scene = load("res://scenes/nordic.tscn").instantiate()
	root.add_child(scene)
	await process_frame
	root.content_scale_size = Vector2i.ZERO
	root.size = Vector2i(1440, 900)
	ui = scene.ui
	scene.sidecar.set_process(false)
	var policy: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://data/charter.json"))
	var records: Array = []
	for record in scene.seed["contractors"]:
		if policy["grants"].has(record["id"]):
			records.append({"id": record["id"], "name": record["name"], "role": record["role"],
				"description": record["description"], "accent": record["accent"], "home_place_id": record["home_place_id"],
				"origin": "seed", "style": record["style"], "slot": -1, "created_by": null, "approved_at": null,
				"grants": Levels.modes(policy["grants"][record["id"]], policy["capabilities"])})
	feed({"type": "ready", "live": true, "model": "test", "contractors": records.map(func(r): return r["id"])})
	feed({"type": "charter", "capabilities": policy["capabilities"], "delegation": policy["delegation"], "contractors": records})
	scene.sidecar.outbox = []
	await in_the_chat()
	await expand_and_back()
	await every_kind()
	await counts_only()
	await on_the_board()
	await missing()
	finished = true
	scene.queue_free()
	await process_frame
	Wait.done(self, "PASS: make_chart's chip with a live card drawn from the record (hover and keyboard tooltips with exact value, label and source; the † point says not found; tainted kept; a sortable table; sources in words), each kind drawn, a network and an old record as the server's picture, a private chart's counts only, the board's card, ⤢ and Esc back, and a chart the server no longer has")

func in_the_chat() -> void:
	ui.show_contractor("genesis")
	ui.finish_transitions()
	feed({"type": "history", "contractor_id": "genesis", "busy": false, "notes": [], "messages": [
		{"role": "user", "text": "Chart Adobe's revenue."},
		{"role": "event", "tool": "make_chart", "error": false, "text": CHART + ": bar chart “Adobe revenue by fiscal year” by Genesis; 3 values from 2 sources; 1 not found in its source: drawn marked, with a footnote."},
		{"role": "assistant", "text": "Here it is: revenue rose from $17.61B to $19.41B."}]})
	await frames(3)
	var card: Control = ui.chat_log.find_child("ChartCard", true, false)
	assert(card != null, "make_chart's result carries the chart's card.")
	assert(text_of(ui.chat_log).contains("Made a chart"), "Its chip says what happened.")
	assert(asked() == [{"type": "chart", "id": CHART, "in": "genesis"}], "The card asks for the chart as this conversation may have it, once: %s" % str(asked()))
	assert(card.find_child("Waiting", true, false) != null and text_of(card).contains("Loading"), "Until it comes, it says so.")
	feed({"type": "chart", "id": CHART, "in": "genesis", "png": png(), "chart": adobe(),
		"names": {JOB: {"name": "Adobe's revenue, as filed", "what": "Job"},
			EDGAR: {"name": EDGAR.trim_prefix("url:"), "what": "Web page"}}})
	await frames(3)
	card = ui.chat_log.find_child("ChartCard", true, false)
	var plot: Control = card.find_child("Plot", true, false)
	assert(plot != null and card.find_child("Picture", true, false) == null, "Drawn here from its series, not the picture.")
	assert(plot.size.x > 200.0 and plot.size.y > 150.0, "It has room: %s" % str(plot.size))
	assert(plot.targets.size() == 3, "A target per point.")
	assert((card.find_child("Title", true, false) as Label).text == "Adobe revenue by fiscal year", "Its title.")
	# Hover: the first point (FY2023), its exact value, label and source in words.
	var first: Dictionary = plot.targets.filter(func(t): return t["x"] == "FY2023")[0]
	plot.hover_at((first["bar"] as Rect2).get_center())
	await frames()
	var tip: Control = plot.find_child("Tooltip", true, false)
	assert(tip != null and tip.visible, "Hovering a bar shows its tooltip.")
	var words := text_of(tip)
	assert(words.contains("19.41 USD bn") and words.contains("FY2023") and words.contains("Job · Adobe's revenue, as filed"),
		"Exact value with unit, label and the source in words: " + words)
	assert(not words.contains("Not found"))
	# Keyboard: the arrow keys move along the points; the unverified one says so with the server's reason.
	plot.grab_focus()
	plot.set_focus(-1)
	var right := InputEventKey.new()
	right.keycode = KEY_RIGHT
	right.pressed = true
	for i in 3:
		plot._gui_input(right)
		await frames(1)
		if plot.tooltip_text_now().contains("FY2024"):
			break
	words = plot.tooltip_text_now()
	assert(words.contains("25 USD bn †") and words.contains("† Not found in its source: 25 isn't in the note"), "The † point says it: " + words)
	assert(text_of(plot.find_child("Tooltip", true, false)).contains("Not found in its source"), "And its tooltip shows it.")
	assert(card.find_child("Unverified", true, false) != null and (card.find_child("Footnote", true, false) as Label).text.contains("FY2024"),
		"The unverified chip and its footnote stay.")
	assert(card.find_child("Tainted", true, false) != null, "Built from other people's words is marked.")
	assert(card.find_child("Verified", true, false) == null)
	var sources := text_of(card.find_child("Sources", true, false))
	assert(sources.contains("Adobe's revenue, as filed") and sources.contains("data.sec.gov"), "Its sources show in words: " + sources)
	# Chart / Table, and sorting by a column.
	(card.find_child("ViewTable", true, false) as Button).pressed.emit()
	await frames()
	card = ui.chat_log.find_child("ChartCard", true, false)
	assert(card.find_child("Table", true, false) != null and card.find_child("Plot", true, false) == null, "The table view.")
	assert(card.column_text(0) == PackedStringArray(["FY2023", "FY2024", "FY2022"]), "In the record's order: %s" % str(card.column_text(0)))
	card.sort_by(1)
	await frames()
	assert(card.column_text(0) == PackedStringArray(["FY2022", "FY2023", "FY2024"]), "Sorted by value: %s" % str(card.column_text(0)))
	card.sort_by(1)
	await frames()
	assert(card.column_text(1)[0] == "25 †", "Descending, the † value marked in the table too: %s" % str(card.column_text(1)))
	card.sort_by(0)
	await frames()
	assert(card.column_text(0)[0] == "FY2022", "Sorted by label.")
	card.set_view("chart")
	await frames()

func expand_and_back() -> void:
	var card: Control = ui.chat_log.find_child("ChartCard", true, false)
	(card.find_child("Expand", true, false) as Button).pressed.emit()
	await frames(3)
	assert(ui.current_view == "chart" and ui.expanded, "⤢ opens it large in the window.")
	var large: Control = ui.content.find_child("ChartCard", true, false)
	assert(large != null and large.large and large.find_child("Plot", true, false) != null, "The card, large.")
	ui.escape()
	await frames(3)
	assert(ui.current_view == "contractor" and not ui.expanded, "Esc comes back to the conversation, docked again.")

## A card in a holder on the page, fed one record for one place.
func card_for(chart: Dictionary, place: String, picture: bool = false) -> Control:
	var holder := VBoxContainer.new()
	ui.content.add_child(holder)
	var card := ChartCard.make(holder, str(chart["id"]), scene.sidecar, 460.0, place)
	feed({"type": "chart", "id": chart["id"], "in": place, "chart": chart, "png": png() if picture else ""})
	await frames(2)
	return card

func every_kind() -> void:
	var long := {"id": "ch_00000001", "by": "genesis", "kind": "bar", "title": "Revenue by segment", "unit": "USD bn",
		"series": [{"name": "2024", "points": [{"x": "Digital Media", "y": 15.86, "ref": JOB}, {"x": "Digital Experience", "y": 5.37, "ref": JOB}]},
			{"name": "2023", "points": [{"x": "Digital Media", "y": 14.22, "ref": JOB}, {"x": "Digital Experience", "y": 4.89, "ref": JOB}]}],
		"unverified": [], "sources": [JOB], "tainted": true}
	var card := await card_for(long, "test")
	var plot: Control = card.find_child("Plot", true, false)
	assert(plot != null and plot._horizontal and plot.targets.size() == 4, "Long labels lie the bars down.")
	assert(card.find_child("Legend", true, false) != null and text_of(card.find_child("Legend", true, false)).contains("2023"), "Two series, a legend.")
	assert(card.find_child("Verified", true, false) != null, "Every value found says so.")
	var line := {"id": "ch_00000002", "by": "genesis", "kind": "line", "title": "Price", "unit": "%",
		"series": [{"name": "A", "points": [{"x": "2026-01-01", "y": 4.5, "ref": JOB}, {"x": "2026-02-01", "y": 4.75, "ref": JOB}]},
			{"name": "B", "points": [{"x": "2026-01-01", "y": 3.25, "ref": JOB}, {"x": "2026-02-01", "y": 3.5, "ref": JOB}]}],
		"unverified": ["series[1].points[0]"], "sources": [JOB]}
	card = await card_for(line, "test")
	plot = card.find_child("Plot", true, false)
	assert(plot != null and plot.targets.size() == 4, "A line chart.")
	plot.hover_at(plot.targets[0]["at"])
	var said: String = plot.tooltip_text_now()
	assert(said.contains("4.5%") and said.contains("3.25% †") and said.contains("B: not found in its source"), "One tooltip, every series at that x: " + said)
	var timeline := {"id": "ch_00000003", "by": "genesis", "kind": "timeline", "title": "Filings",
		"series": [{"name": "Events", "points": [{"x": "2024-11-29", "label": "Fiscal year ends", "ref": JOB},
			{"x": "2025-01-13", "label": "10-K filed", "ref": JOB}]}], "unverified": [], "sources": [JOB]}
	card = await card_for(timeline, "test")
	plot = card.find_child("Plot", true, false)
	assert(plot != null and plot.targets.size() == 2, "A timeline.")
	plot.hover_at(plot.targets[1]["at"])
	assert(plot.tooltip_text_now().contains("10-K filed") and plot.tooltip_text_now().contains("2025-01-13"), "Its event and date.")
	var table := {"id": "ch_00000004", "by": "genesis", "kind": "table", "title": "Margins", "unit": "%",
		"series": [{"name": "Gross", "points": [{"x": "FY2023", "y": 87.9, "ref": JOB}, {"x": "FY2024", "y": 89.0, "ref": JOB}]}],
		"unverified": [], "sources": [JOB]}
	card = await card_for(table, "test")
	assert(card.find_child("Table", true, false) != null and card.find_child("ViewChart", true, false) == null, "A table chart is its table.")
	assert(card.column_text(1) == PackedStringArray(["87.9%", "89%"]), str(card.column_text(1)))
	var network := {"id": "ch_00000005", "by": "genesis", "kind": "network", "title": "Who owns whom",
		"nodes": [{"id": "a", "label": "A", "ref": JOB}, {"id": "b", "label": "B", "ref": JOB}], "edges": [{"from": "a", "to": "b", "ref": JOB}],
		"unverified": [], "sources": [JOB]}
	card = await card_for(network, "test", true)
	assert(card.find_child("Picture", true, false) != null and card.find_child("Plot", true, false) == null, "A network is the server's picture.")
	var old := {"id": "ch_00000006", "by": "genesis", "kind": "bar", "title": "An old chart", "unverified": [], "sources": [JOB]}
	card = await card_for(old, "test", true)
	assert(card.find_child("Picture", true, false) != null and card.find_child("Plot", true, false) == null, "A record without its series: the picture.")

func counts_only() -> void:
	var outside := {"id": "ch_0000000a", "by": "lab", "kind": "bar", "private": true, "title": "A chart in Analyst's lane",
		"series_count": 1, "points": 2, "unverified_count": 0, "tainted": true, "created_at": "2026-10-13T10:00:00+00:00",
		"sample": false, "total": 2184.0}
	var card := await card_for(outside, "board", true)
	assert(card.find_child("Counts", true, false) != null and card.find_child("Plot", true, false) == null
		and card.find_child("Picture", true, false) == null and card.find_child("Sources", true, false) == null, "Counts only.")
	assert(text_of(card).contains("2,184") and text_of(card).contains("over 2 values"), text_of(card))
	assert(card.find_child("Private", true, false) != null and card.find_child("Tainted", true, false) != null, "Its marks stay.")

func on_the_board() -> void:
	var item := {"id": "bi_1", "title": "Chart Adobe's revenue", "goal": "Show Adobe's revenue by year as a chart.",
		"done_when": "", "state": "working", "poster": "owner", "assignee": "genesis", "supervisor": "genesis",
		"parent": "", "job_id": "", "authority": "owner", "tainted": true, "private": false,
		"created_at": "2026-10-13T10:00:00+00:00", "updated_at": "2026-10-13T10:01:00+00:00",
		"scope": {"verbs": ["report"], "targets": [], "recipients": [], "domains": []}, "children": [], "flags": [],
		"sample": false, "entries": 1, "envelope": {"minutes": 120, "runs": 3, "dollars": 0.5,
		"used": {"minutes": 1.0, "runs": 0, "dollars": 0.01, "turns": 1}, "paused": false, "fraction": 0.01,
		"extended_by_genesis": false}}
	feed({"type": "board", "items": [item], "live": 1, "spent_today": 0.0})
	ui.show_board_item("bi_1", false)
	await frames()
	var whole := item.duplicate(true)
	whole.merge({"type": "board_item", "names": {"owner": "You", "genesis": "Genesis"},
		"entries": [{"id": "e1", "at": "2026-10-13T10:01:00+00:00", "item": "bi_1", "from": "genesis", "to": [],
			"kind": "finding", "text": "Chart: Adobe revenue by fiscal year", "refs": [CHART, JOB],
			"tainted": true, "contributors": ["genesis"], "claim": true}]}, true)
	feed(whole)
	await frames(2)
	var entry: Node = ui.content.find_child("Entry_e1", true, false)
	assert(entry != null, "The entry is shown.")
	assert(asked().back() == {"type": "chart", "id": CHART, "in": "board"}, "The board asks for the board's view.")
	feed({"type": "chart", "id": CHART, "in": "board", "png": png(), "chart": adobe(), "names": {}})
	await frames(2)
	var card: Node = entry.find_child("ChartCard", true, false)
	assert(card != null and card.find_child("Plot", true, false) != null, "Its chart ref is drawn as the chart's card.")
	assert(text_of(entry.find_child("Refs", true, false)).contains(JOB), "Other refs stay chips.")

func missing() -> void:
	var holder := VBoxContainer.new()
	ui.content.add_child(holder)
	var card := ChartCard.make(holder, "ch_ffffffff", scene.sidecar)
	await frames()
	assert(asked().back() == {"type": "chart", "id": "ch_ffffffff", "in": ""})
	feed({"type": "chart", "id": "ch_ffffffff", "in": "", "missing": true})
	await frames()
	assert(text_of(card).contains("isn't on the Hyprtown server"), "A chart the server no longer has says so.")
