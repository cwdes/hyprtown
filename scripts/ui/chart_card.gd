extends PanelContainer
## A chart's card (sidecar/agora_sidecar/charts.py, DECISIONS 203 and this branch's entry), in a conversation under
## make_chart's chip and in a board entry whose refs name it: the chart drawn here from its record (chart_plot.gd:
## bars, lines, timelines), live: hover or keyboard focus on a point gives its exact value, its label and its source;
## Chart / Table switches to every value in a sortable table; its sources are chips that open the record (a page in
## the agora's Browser, a board entry on the Board, a job in Jobs) or show it;
## ⤢ opens the card large in the window, and Esc (or ‹) comes back. A network, or an old record without its series,
## stays the server's picture (decoded by sidecar_client.gd).
##
## Its marks are enforcement (workspace.GAME_CODE_OFF_LIMITS): every value on it was looked up by the server in the
## record the point names; a value it couldn't find is drawn hollow and hatched with a dagger, its tooltip and the
## table say "not found in its source", a footnote names it and a chip counts it; "From other people's words" and
## "Private to its lane" keep their chips. Nothing here computes a value. The server decides what the card may have
## (Charts.view_for): a private lane's chart outside its lane (any place but its maker's own conversation) arrives as
## counts only, and the card shows just those counts.
##
##   ChartCard > Column > [Head [Titles [Title, Subtitle], Views (Chart | Table), Expand], Plot | Table | Picture |
##     Counts | Waiting, Legend, Footnote, Marks (chips), Sources (chips), Shown]
const Tokens = preload("res://scripts/ui/tokens.gd")
const UiTheme = preload("res://scripts/ui/theme.gd")
const Kit = preload("res://scripts/ui/kit.gd")
const ChartPlot = preload("res://scripts/ui/chart_plot.gd")
const Client = preload("res://scripts/sidecar_client.gd")

## The card's width in a column (0: it fills what it is given, as on the expanded page).
var width := 460.0
var chart_id := ""
## Where the card shows: the agent whose conversation it is in, or "board". The server sends a private chart whole
## only in its own lane.
var place := ""
## Where ‹ and Esc return to from the expanded page (the conversation, or the board item).
var back := Callable()
var large := false
var sidecar: Node

## "chart" or "table", and the table's sort: a column and its direction. Kept per chart and place, so a page that is
## redrawn (the board on each update) keeps what the reader chose.
static var remembered := {}
var view := "chart"
var sort_column := -1
var sort_ascending := true

var _column: VBoxContainer

## A card for `id`, asking `client` (the world's sidecar_client) for the chart when it doesn't have it yet.
static func make(parent: Control, id: String, client: Node, card_width: float = 460.0, where: String = "",
		back_to: Callable = Callable()) -> PanelContainer:
	var card: PanelContainer = load("res://scripts/ui/chart_card.gd").new()
	card.name = "ChartCard"
	card.chart_id = id
	card.sidecar = client
	card.width = card_width
	card.place = where
	card.back = back_to
	card.set_meta("chart", id)
	parent.add_child(card)
	return card

func key() -> String:
	return Client.chart_key(chart_id, place)

func _ready() -> void:
	add_theme_stylebox_override("panel", UiTheme.box(Tokens.FILL_CARD, Tokens.RADIUS_READING, 12, 10, Tokens.HAIRLINE, 1))
	size_flags_horizontal = Control.SIZE_EXPAND_FILL if width <= 0.0 else Control.SIZE_SHRINK_BEGIN
	mouse_filter = Control.MOUSE_FILTER_PASS
	var kept: Dictionary = remembered.get(key(), {})
	view = str(kept.get("view", "chart"))
	sort_column = int(kept.get("sort", -1))
	sort_ascending = bool(kept.get("ascending", true))
	_column = Kit.column(self, 8)
	_column.name = "Column"
	if sidecar != null:
		sidecar.chart_received.connect(_on_chart)
		sidecar.state_changed.connect(_on_state)
		if not sidecar.charts.has(key()) or sidecar.charts[key()].has("pending"):
			sidecar.chart_open(chart_id, place)
	fill()

func _exit_tree() -> void:
	if sidecar != null:
		if sidecar.chart_received.is_connected(_on_chart):
			sidecar.chart_received.disconnect(_on_chart)
		if sidecar.state_changed.is_connected(_on_state):
			sidecar.state_changed.disconnect(_on_state)

func _on_chart(which: String) -> void:
	if which == key():
		fill()

func _on_state(_state: String, _detail: String) -> void:
	if sidecar.is_ready() and not sidecar.charts.has(key()):
		sidecar.chart_open(chart_id, place)
	fill()

func known() -> Dictionary:
	return sidecar.charts.get(key(), {}) if sidecar != null else {}

func record() -> Dictionary:
	var here := known()
	return here.get("chart", {}) if here.get("chart") is Dictionary else {}

## The counts-only view the server sends for a private chart outside its lane (charts.outside): no series, no refs.
static func counts_only(chart: Dictionary) -> bool:
	return chart.get("private", false) and not chart.has("series") and not chart.has("nodes")

## Draws what is known now: the chart, or why it isn't here.
func fill() -> void:
	if _column == null:
		return
	var focus_owner := get_viewport().gui_get_focus_owner() if is_inside_tree() else null
	var refocus := focus_owner != null and is_ancestor_of(focus_owner) and focus_owner.name in ["Plot", "ViewChart", "ViewTable"]
	var refocus_name := str(focus_owner.name) if refocus else ""
	for child in _column.get_children():
		_column.remove_child(child)
		child.queue_free()
	if width > 0.0:
		_column.custom_minimum_size.x = width
	var chart := record()
	if chart.is_empty():
		var here := known()
		var words := "Loading the chart…"
		if here.get("missing", false):
			words = "This chart isn't on the Hyprtown server any more."
		elif sidecar == null or not sidecar.is_ready():
			words = "The chart comes from the Hyprtown server, which isn't connected."
		Kit.paragraph(_column, words, "Caption", Tokens.SECONDARY).name = "Waiting"
		return
	if counts_only(chart):
		draw_counts(chart)
		return
	var native := ChartPlot.draws(chart)
	var tabular := str(chart.get("kind", "")) == "table" and chart.get("series") is Array and not (chart["series"] as Array).is_empty()
	if tabular:
		view = "table"
	elif not native:
		view = "chart"
	head(chart, native and not tabular)
	if view == "table" and (native or tabular):
		table(chart)
	elif native:
		plot(chart)
	else:
		picture()
	if view == "chart" and native and (chart["series"] as Array).size() >= 2 and str(chart.get("kind", "")) != "timeline":
		legend(chart)
	footnote(chart)
	marks(chart)
	sources(chart)
	if refocus_name != "":
		var again := _column.find_child(refocus_name, true, false) as Control
		if again != null:
			again.grab_focus.call_deferred()

func head(chart: Dictionary, switchable: bool) -> void:
	var row := Kit.row(_column, 8)
	row.name = "Head"
	var titles := Kit.column(row, 2)
	titles.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	if not large:  # large, the window's title is the chart's
		Kit.paragraph(titles, str(chart.get("title", "")), "Label", Tokens.PRIMARY).name = "Title"
	if str(chart.get("subtitle", "")) != "":
		Kit.paragraph(titles, str(chart["subtitle"]), "Caption", Tokens.SECONDARY).name = "Subtitle"
	if switchable:
		var views := Kit.segmented(row, PackedStringArray(["Chart", "Table"]), 0 if view == "chart" else 1,
			func(index: int): set_view("chart" if index == 0 else "table"), PackedStringArray(["ViewChart", "ViewTable"]))
		views.get_parent().name = "Views"
		views.get_parent().size_flags_vertical = Control.SIZE_SHRINK_BEGIN
		for segment in views.get_children():
			(segment as Button).theme_type_variation = "Segment"
			(segment as Button).custom_minimum_size.y = 28
		(views.get_child(0) as Button).tooltip_text = "The chart: hover or use the arrow keys for each value"
		(views.get_child(1) as Button).tooltip_text = "Every value in a table, sortable by column"
	if not large and back.is_valid():
		var grow := Kit.icon_button(row, "⤢", expand, "Open large", "Open the chart large · Esc comes back")
		grow.name = "Expand"
		grow.theme_type_variation = "IconGhost"
		grow.size_flags_vertical = Control.SIZE_SHRINK_BEGIN

func set_view(which: String) -> void:
	var changed := which != view
	view = which
	remember()
	if changed:
		fill()

func remember() -> void:
	remembered[key()] = {"view": view, "sort": sort_column, "ascending": sort_ascending}

func plot(chart: Dictionary) -> void:
	var drawn: Control = ChartPlot.new()
	drawn.name = "Plot"
	drawn.record = chart
	drawn.names = known().get("names", {})
	drawn.large = large
	drawn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	drawn.custom_minimum_size.x = width if width > 0.0 else 0.0
	drawn.source_asked.connect(open_ref)
	_column.add_child(drawn)
	drawn.custom_minimum_size.y = drawn.height_for(drawn.custom_minimum_size.x if width > 0.0 else 720.0)

## The server's picture, for a kind not drawn here (a network) or a record without its data.
func picture() -> void:
	var texture: Texture2D = known().get("texture")
	if texture == null:
		return
	var shown := TextureRect.new()
	shown.name = "Picture"
	shown.texture = texture
	shown.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	shown.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT
	var across := width if width > 0.0 else 900.0
	shown.custom_minimum_size = Vector2(across, across * texture.get_height() / maxf(texture.get_width(), 1.0))
	shown.tooltip_text = "Drawn by the Hyprtown server from the chart's record; each value was looked up in its source."
	_column.add_child(shown)

## Two or more series: a key per series, a swatch beside its name (the name in ink, never in the hue).
func legend(chart: Dictionary) -> void:
	var keys := Kit.flow(_column, 14)
	keys.name = "Legend"
	var series: Array = chart["series"]
	for s in series.size():
		var item := Kit.row(keys, 6)
		var swatch := ColorRect.new()
		swatch.color = ChartPlot.SERIES[s % ChartPlot.SERIES.size()]
		swatch.custom_minimum_size = Vector2(14, 2) if str(chart.get("kind", "")) == "line" else Vector2(10, 10)
		swatch.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		item.add_child(swatch)
		Kit.label(item, str(series[s].get("name", "")), "Caption", Tokens.SECONDARY)

## The values the server couldn't find, by name, in words (the marks on the chart say which).
func footnote(chart: Dictionary) -> void:
	var missing: Array = chart.get("unverified", []) if chart.get("unverified") is Array else []
	if missing.is_empty():
		return
	var named := PackedStringArray()
	for path in missing.slice(0, 4):
		named.append(point_name(chart, str(path)))
	var words := "† Not found in its source, so drawn hollow: " + ", ".join(named) + (" …" if missing.size() > 4 else "")
	Kit.paragraph(_column, words, "Caption", ChartPlot.WARN).name = "Footnote"

static func point_name(chart: Dictionary, path: String) -> String:
	var found := RegEx.create_from_string("^series\\[(\\d+)\\]\\.points\\[(\\d+)\\]$").search(path)
	if found == null or not chart.get("series") is Array:
		return path
	var s := found.get_string(1).to_int()
	var p := found.get_string(2).to_int()
	if s >= (chart["series"] as Array).size() or p >= (chart["series"][s]["points"] as Array).size():
		return path
	var series: Dictionary = chart["series"][s]
	return str(series["points"][p].get("x", "")) + (" (%s)" % series.get("name", "") if (chart["series"] as Array).size() > 1 else "")

func marks(chart: Dictionary) -> void:
	var chips := Kit.flow(_column, 6)
	chips.name = "Marks"
	var missing := int(chart.get("unverified_count", 0)) if counts_only(chart) else \
		(chart.get("unverified", []) as Array).size() if chart.get("unverified") is Array else 0
	if missing == 0:
		Kit.chip(chips, "Every value found in its source", Tokens.SUCCESS,
			"The Hyprtown server looked each value up in the record it names.").name = "Verified"
	else:
		Kit.chip(chips, "† %d not found in %s" % [missing, "their sources" if missing != 1 else "its source"],
			Tokens.NEEDS_YOU, "Drawn hollow with a dagger: the server couldn't find the value in the record the point names."
		).name = "Unverified"
	if chart.get("tainted", false):
		Kit.chip(chips, "From other people's words", Tokens.OFFLINE,
			"Built from records that hold other people's words (the web, the project's data).").name = "Tainted"
	if chart.get("private", false):
		Kit.chip(chips, "Private to its lane", Tokens.INFO, "Outside its lane (other agents, the phone) it is counts only.").name = "Private"
	if chart.get("sample", false):
		Kit.chip(chips, "Sample", Tokens.OFFLINE, "Made by a throwaway test server: not a real chart.").name = "Sample"

## Its sources, each a chip that opens the record where the game can (or shows it), named in words.
func sources(chart: Dictionary) -> void:
	var refs: Array = chart.get("sources", []) if chart.get("sources") is Array else []
	if refs.is_empty():
		return
	var chips := Kit.flow(_column, 6)
	chips.name = "Sources"
	Kit.label(chips, "Sources", "CaptionStrong", Tokens.SECONDARY).size_flags_vertical = Control.SIZE_SHRINK_CENTER
	var names: Dictionary = known().get("names", {})
	for ref in refs.slice(0, 6 if not large else 12):
		var text := str(ref)
		var said: Dictionary = names.get(text, {}) if names.get(text) is Dictionary else {}
		var chip := Kit.button(chips, glyph(text) + short_name(text, said), open_ref.bind(text), "Small")
		chip.name = "Source_" + text.left(24).validate_node_name()
		chip.tooltip_text = "%s%s\n%s" % [str(said.get("what", "Record")) + ": " if said.has("what") else "",
			str(said.get("name", text)), opens(text)]
	if refs.size() > (6 if not large else 12):
		Kit.label(chips, "+%d more" % (refs.size() - (6 if not large else 12)), "Caption", Tokens.TERTIARY)

static func glyph(ref: String) -> String:
	return "↗ " if ref.begins_with("url:") else ""

## A ref as a chip says it: its name from the server (a note's title, a page's site), else short().
static func short_name(ref: String, said: Dictionary) -> String:
	if ref.begins_with("url:") or said.is_empty():
		return short(ref)
	var name := str(said.get("name", ref))
	return name if name.length() <= 34 else name.left(33) + "…"

## What pressing a source does, in words, for its tooltip.
static func opens(ref: String) -> String:
	if ref.begins_with("url:"):
		return "Opens the page in Hyprtown's Browser."
	if ref.begins_with("le_"):
		return "Opens its board item."
	if ref.begins_with("jb_"):
		return "Opens it in Jobs."
	return "Shows where it is (the game can't open this kind)."

## A ref as a chip says it: a page by its site and the end of its address, anything else as written.
static func short(ref: String) -> String:
	if ref.begins_with("url:"):
		var address := ref.trim_prefix("url:").get_slice("://", 1)
		var tail := address.get_slice("/", address.get_slice_count("/") - 1)
		return address.get_slice("/", 0) + ("/…/" + tail.left(24) if tail != "" and address.contains("/") else "")
	return ref.left(40)

## The interface (scripts/interface.gd) this card is in, or null in a bare test holder.
func interface() -> Node:
	var node := get_parent()
	while node != null and not node.has_method("show_board_item"):
		node = node.get_parent()
	return node

## Opens a source where the game already can; anything else is shown under the chips.
func open_ref(ref: String) -> void:
	var ui := interface()
	var said: Dictionary = known().get("names", {}).get(ref, {}) if known().get("names", {}).get(ref) is Dictionary else {}
	if ui != null:
		if ref.begins_with("url:"):
			var address := ref.trim_prefix("url:")
			if address.begins_with("https://") or address.begins_with("http://"):
				ui.show_browser()
				await ui.get_tree().process_frame
				await ui.get_tree().process_frame
				ui.browser_page.navigate(address)
				return
		elif ref.begins_with("le_") and str(said.get("item", "")) != "":
			ui.show_board_item(str(said["item"]))
			return
		elif ref.begins_with("jb_"):
			ui.show_jobs(true, ref)
			return
	show_ref(ref, said)

func show_ref(ref: String, said: Dictionary) -> void:
	var line := _column.find_child("Shown", false, false) as Label
	if line == null:
		line = Kit.paragraph(_column, "", "Caption", Tokens.SECONDARY)
		line.name = "Shown"
		line.autowrap_mode = TextServer.AUTOWRAP_ARBITRARY
	line.text = "%s: %s" % [str(said.get("what", "Source")), ref.trim_prefix("file:") if said.has("name") else ref]

## ⤢: the card large in the window (scripts/ui/pages/chart_page.gd); ‹ or Esc comes back.
func expand() -> void:
	var ui := interface()
	if ui != null and ui.has_method("show_chart"):
		ui.show_chart(chart_id, place, back)

# ---- the table ---------------------------------------------------------------------------------------------------

## The table's columns and rows from the record: {columns: [names], numeric: [bool], rows: [[{text, sort, warn, tip}]]}.
static func table_of(chart: Dictionary, names: Dictionary = {}) -> Dictionary:
	var series: Array = chart["series"]
	var unit := str(chart.get("unit", ""))
	var why: Dictionary = chart.get("why", {}) if chart.get("why") is Dictionary else {}
	# Values are exact; the unit is said once, in each value column's head (a percentage keeps its sign).
	var percent := unit.strip_edges().to_lower() in ["%", "percent", "per cent", "pct"]
	var headed := func(name: String) -> String:
		return name + (" (%s)" % unit if unit != "" and not percent else "")
	var cell := func(s: int, p: int) -> Dictionary:
		var point: Dictionary = series[s]["points"][p]
		var hollow := ChartPlot.missing(chart, s, p)
		var ref := str(point.get("ref", ""))
		var said: Dictionary = names.get(ref, {}) if names.get(ref) is Dictionary else {}
		var tip := "Source: " + (str(said.get("name", ref)) if not said.is_empty() else ref)
		if hollow:
			tip = "† Not found in its source" + ChartPlot.said_why(why.get("series[%d].points[%d]" % [s, p], "")) + "\n" + tip
		return {"text": ChartPlot.exact(float(point["y"]), unit if percent else "") + (" †" if hollow else ""), "sort": float(point["y"]),
			"warn": hollow, "tip": tip, "ref": ref}
	if str(chart.get("kind", "")) == "timeline":
		var columns := ["Date", "Event"]
		var numeric := [false, false]
		var valued := series.any(func(one): return (one["points"] as Array).any(func(p): return p.has("y")))
		if series.size() > 1:
			columns.append("Series")
			numeric.append(false)
		if valued:
			columns.append(headed.call("Value"))
			numeric.append(true)
		var rows: Array = []
		for s in series.size():
			for p in (series[s]["points"] as Array).size():
				var point: Dictionary = series[s]["points"][p]
				var hollow := ChartPlot.missing(chart, s, p)
				var row: Array = [{"text": str(point["x"]), "sort": str(point["x"])},
					{"text": str(point.get("label", "")) + (" †" if hollow else ""), "sort": str(point.get("label", "")), "warn": hollow,
						"tip": cell.call(s, p)["tip"] if point.has("y") else ("† Not found in its source" if hollow else "Source: " + str(point.get("ref", ""))),
						"ref": str(point.get("ref", ""))}]
				if series.size() > 1:
					row.append({"text": str(series[s]["name"]), "sort": str(series[s]["name"])})
				if valued:
					row.append(cell.call(s, p) if point.has("y") else {"text": "–", "sort": -INF})
				rows.append(row)
		rows.sort_custom(func(a, b): return str(a[0]["sort"]) < str(b[0]["sort"]))
		return {"columns": columns, "numeric": numeric, "rows": rows}
	var labels := ChartPlot.categories(chart)
	var columns := [str(chart.get("x_label", "")) if str(chart.get("x_label", "")) != "" else ""]
	var numeric := [false]
	for one in series:
		columns.append(headed.call(str(one.get("name", ""))))
		numeric.append(true)
	var rows: Array = []
	for x in labels:
		var row: Array = [{"text": str(x), "sort": str(x)}]
		for s in series.size():
			var at := -1
			var points: Array = series[s]["points"]
			for p in points.size():
				if str(points[p]["x"]) == str(x):
					at = p
					break
			row.append(cell.call(s, at) if at >= 0 else {"text": "–", "sort": -INF})
		rows.append(row)
	return {"columns": columns, "numeric": numeric, "rows": rows}

func table(chart: Dictionary) -> void:
	var data := table_of(chart, known().get("names", {}))
	var rows: Array = data["rows"]
	if sort_column >= 0 and sort_column < (data["columns"] as Array).size():
		var c := sort_column
		var up := sort_ascending
		var numeric: bool = data["numeric"][c]
		rows.sort_custom(func(a, b):
			var x = a[c]["sort"]
			var y = b[c]["sort"]
			if not numeric:
				x = str(x).to_lower()
				y = str(y).to_lower()
			return x < y if up else x > y)
	var holder := PanelContainer.new()
	holder.name = "Table"
	holder.add_theme_stylebox_override("panel", UiTheme.box(Tokens.READING, 10, 10, 6))
	_column.add_child(holder)
	var grid := GridContainer.new()
	grid.columns = (data["columns"] as Array).size()
	grid.add_theme_constant_override("h_separation", 14)
	grid.add_theme_constant_override("v_separation", 0)
	holder.add_child(grid)
	for c in (data["columns"] as Array).size():
		var title := str(data["columns"][c])
		var arrow := (" ▲" if sort_ascending else " ▼") if c == sort_column else ""
		var head := Kit.button(grid, (title if title != "" else "Label") + arrow, sort_by.bind(c), "InlineQuiet")
		head.name = "Sort_%d" % c
		head.alignment = HORIZONTAL_ALIGNMENT_RIGHT if data["numeric"][c] else HORIZONTAL_ALIGNMENT_LEFT
		head.size_flags_horizontal = Control.SIZE_EXPAND_FILL if c == 0 else Control.SIZE_FILL
		head.tooltip_text = "Sort by %s" % (title if title != "" else "label")
		head.accessibility_name = head.tooltip_text + (", sorted ascending" if c == sort_column and sort_ascending else ", sorted descending" if c == sort_column else "")
	for r in rows.size():
		for c in (rows[r] as Array).size():
			var cell: Dictionary = rows[r][c]
			var text := Kit.label(grid, str(cell["text"]), "Callout", ChartPlot.WARN if cell.get("warn", false) else Tokens.PRIMARY)
			text.name = "Cell_%d_%d" % [r, c]
			text.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT if data["numeric"][c] else HORIZONTAL_ALIGNMENT_LEFT
			text.custom_minimum_size.y = 28
			text.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
			if c == 0:
				text.size_flags_horizontal = Control.SIZE_EXPAND_FILL
				text.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
				text.clip_text = true
			if str(cell.get("tip", "")) != "":
				text.tooltip_text = str(cell["tip"])
				text.mouse_filter = Control.MOUSE_FILTER_STOP

func sort_by(column: int) -> void:
	if sort_column == column:
		sort_ascending = not sort_ascending
	else:
		sort_column = column
		sort_ascending = true
	remember()
	fill()
	var head := _column.find_child("Sort_%d" % column, true, false) as Control
	if head != null:
		head.grab_focus.call_deferred()

## The column's text in the order shown (for tests and screen readers).
func column_text(column: int) -> PackedStringArray:
	var out := PackedStringArray()
	var grid := find_child("Table", true, false)
	if grid == null:
		return out
	var r := 0
	while true:
		var cell := grid.find_child("Cell_%d_%d" % [r, column], true, false) as Label
		if cell == null:
			break
		out.append(cell.text)
		r += 1
	return out

# ---- a private chart outside its lane ------------------------------------------------------------------------------

## Counts only: what the chart is and, for counts, their total; never a title, label, value or source.
func draw_counts(chart: Dictionary) -> void:
	var box := Kit.column(_column, 2)
	box.name = "Counts"
	Kit.paragraph(box, str(chart.get("title", "A chart in a private lane")), "Label", Tokens.PRIMARY).name = "Title"
	var big := ChartPlot.compact(float(chart["total"])) if chart.has("total") else str(int(chart.get("points", 0)))
	Kit.label(box, big, "Title", Tokens.PRIMARY).name = "Figure"
	var what := "in all, over %d values" % int(chart.get("points", 0)) if chart.has("total") else \
		"values in a %s chart" % str(chart.get("kind", ""))
	Kit.paragraph(box, what, "Caption", Tokens.SECONDARY).name = "What"
	Kit.paragraph(box, "Its labels, values and sources stay in its lane: it shows whole in %s's own conversation." %
		str(chart.get("title", "")).trim_prefix("A chart in ").trim_suffix("'s lane"), "Caption", Tokens.TERTIARY).name = "Why"
	marks(chart)
