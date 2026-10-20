extends RefCounted
## An explainer's 2D twin (docs/research/hci_thesis.md §7.1, P1; DECISIONS 112's "not built yet"): the same `explainer`
## message the object on its maker's table is built from (scripts/explainers/explainer.gd), drawn flat as a page, so
## what it shows can be read without walking to the table, by a screen reader, or at any size. Nothing here is drawn
## that the object doesn't draw: bars from zero on one baseline in proportion to their values (never area), the value
## printed on each and "unknown" for one that didn't resolve, never a guess; tokens counted, one per thing; its
## narration as text; who made it and when, or that it is an illustration and not your data. For now every explainer
## is an illustration (the offline test server's demo, the tests): no contractor holds `world.explain`.
##   Content > Provenance, Chart > (Bar_<i> | Tokens_<i>), Narration
const Tokens = preload("res://scripts/ui/tokens.gd")
const Kit = preload("res://scripts/ui/kit.gd")
const Records = preload("res://scripts/ui/records.gd")
const Explainer = preload("res://scripts/explainers/explainer.gd")

## The longest bar's width in the page, and the widest label column.
const BAR_SPAN := 360.0
const LABEL_WIDTH := 150.0
const BAR_HEIGHT := 18.0
## Chalk: the illustration's ink in 2D, as the object is chalk on slate in 3D (scripts/provenance.gd).
const CHALK := Color(0.86, 0.86, 0.82)

var ui: CanvasLayer
## The explainer on the page (its message), for a redraw.
var shown := {}

func setup(owner_ui: CanvasLayer) -> void:
	ui = owner_ui

func show(message: Dictionary, animate: bool = true) -> void:
	shown = message
	var illustration := is_illustration(message)
	var maker := str(message.get("by", ""))
	var record: Dictionary = ui.world.contractor_record(maker) if ui.world else {}
	var options := {"subtitle": made_words(message), "view": "explainer", "animate": animate}
	if not record.is_empty():
		options["avatar"] = record
	ui.shell.begin(str(message.get("title", "Explainer")), options)
	var provenance := Kit.status_line(ui.content, "An illustration: not your data. Its values were written for the example, not read from your records."
		if illustration else "Drawn from your records (%s)." % made_words(message), Tokens.OFFLINE if illustration else Tokens.SUCCESS)
	provenance.name = "Provenance"
	var card := Kit.card(ui.content)
	card.get_parent().name = "Chart"
	var items: Array = message.get("items", [])
	match str(message.get("kind", "")):
		"bars":
			bars(card, items.slice(0, Explainer.MAX_BARS), str(message.get("unit", "")), illustration)
		"tokens":
			tokens(card, items, illustration)
		_:
			Kit.paragraph(card, "This kind of explainer can't be drawn yet.", "Callout")
	var lines: Array = message.get("narration", [])
	if not lines.is_empty():
		var said := Kit.column(ui.content, 6)
		said.name = "Narration"
		Kit.label(said, "What %s says" % Records.contractor_name(ui.world, maker), "Subhead")
		for line in lines:
			Kit.paragraph(said, str(line), "Body", Tokens.PRIMARY)

static func is_illustration(message: Dictionary) -> bool:
	return str(message.get("mode", "")) != "data"

## "by Genesis · illustration", or "by Genesis · as of Today 14:32".
func made_words(message: Dictionary) -> String:
	var who := Records.contractor_name(ui.world, str(message.get("by", ""))) if ui.world else str(message.get("by", "")).capitalize()
	if is_illustration(message):
		return "by %s · illustration" % who
	if str(message.get("freshness", "")) == "live":
		return "by %s · live" % who
	return "by %s · as of %s" % [who, Records.format_time(str(message.get("made_at", "")))]

## Bars from zero on one baseline, each in proportion to the largest value; the value printed beside it.
func bars(card: VBoxContainer, items: Array, unit: String, illustration: bool) -> void:
	var top := 0.0
	for item in items:
		if item.get("value") != null:
			top = maxf(top, float(item["value"]))
	for index in items.size():
		var item: Dictionary = items[index]
		var value = item.get("value")
		var line := Kit.row(card, 10)
		line.name = "Bar_%d" % index
		var label := Kit.label(line, str(item.get("label", "")), "Callout", Tokens.PRIMARY)
		label.custom_minimum_size.x = LABEL_WIDTH
		label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		var figure := "unknown" if value == null else Explainer.number_words(float(value), unit)
		if value == null:
			# Unknown: an empty outline at the baseline, as on the table, never a guessed length.
			var outline := Panel.new()
			outline.name = "Unknown"
			var box := StyleBoxFlat.new()
			box.bg_color = Color(0, 0, 0, 0)
			box.border_color = Tokens.TERTIARY
			box.set_border_width_all(1)
			outline.add_theme_stylebox_override("panel", box)
			outline.custom_minimum_size = Vector2(BAR_HEIGHT, BAR_HEIGHT)
			line.add_child(outline)
		else:
			var bar := ColorRect.new()
			bar.name = "Fill"
			bar.color = CHALK if illustration else Tokens.ACCENT
			bar.custom_minimum_size = Vector2(BAR_SPAN * float(value) / top if top > 0.0 else 0.0, BAR_HEIGHT)
			bar.size_flags_vertical = Control.SIZE_SHRINK_CENTER
			line.add_child(bar)
		var said := Kit.label(line, figure, "Callout", Tokens.SECONDARY)
		said.name = "Value"
		line.set_meta("value", value)
		line.set_meta("length", 0.0 if value == null or top <= 0.0 else BAR_SPAN * float(value) / top)
		label.accessibility_name = "%s: %s" % [item.get("label", ""), figure]

## One row per label, a dot per thing counted (as the table lays one token per thing), and the count in figures.
func tokens(card: VBoxContainer, items: Array, illustration: bool) -> void:
	var drawn := 0
	for index in items.size():
		var item: Dictionary = items[index]
		var value = item.get("value")
		var line := Kit.row(card, 10)
		line.name = "Tokens_%d" % index
		var label := Kit.label(line, str(item.get("label", "")), "Callout", Tokens.PRIMARY)
		label.custom_minimum_size.x = LABEL_WIDTH
		var count := 0 if value == null else mini(int(value), Explainer.MAX_TOKENS - drawn)
		drawn += count
		var dots := Kit.label(line, "●".repeat(count) if value != null else "", "Callout",
			(Tokens.FAILED if str(item.get("label", "")).to_lower().contains("fail") else (CHALK if illustration else Tokens.ACCENT)))
		dots.name = "Dots"
		dots.autowrap_mode = TextServer.AUTOWRAP_ARBITRARY
		dots.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		Kit.label(line, "unknown" if value == null else str(int(value)), "Callout", Tokens.SECONDARY).name = "Value"
		line.set_meta("count", count)
