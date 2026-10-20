extends Control
## A chart drawn in the panel from its record (sidecar/agora_sidecar/charts.py, DECISIONS 203 and this branch's entry):
## bars (upright, or lying down when the labels are long or many, as chart_render.py decides), lines and timelines,
## in vectors, so it is sharp at any width. The chart card (chart_card.gd) holds it; a network stays the server's
## picture there. Every number it draws is the record's; it computes only positions and tick marks.
##
## Its marks are the record's (enforcement, as the card's are: workspace.GAME_CODE_OFF_LIMITS): a value the server
## couldn't find in its source is drawn hollow and hatched with a dagger (†), and its tooltip says "not found in its
## source" with the server's reason. Hover or keyboard focus on a point shows one tooltip: the exact value with its
## unit, its label and series, and its source in words; nothing is told by colour alone (a legend names every series
## of two or more, the marks carry the dagger, the table view holds every value).
##
## Look (the dataviz skill's specs, the UI's tokens): an opaque reading plate (Tokens.READING) so the palette is
## checked against one surface whatever the glass shows; four series hues, the ones the server's pictures use (glacier
## blue, rust, moss, brass), validated on the plate and on Solid (lightness band, chroma floor, adjacent CVD >= 8,
## normal vision >= 15, 3:1: all pass; the first three all-pairs); bars at most 24 px with a 4 px rounded data-end,
## square at the baseline, a 2 px gap; 2 px lines; 9 px markers with a 2 px plate ring; hairline grid; ink for text.
##
## Keys while focused: ← → move along the points, ↑ ↓ between series, Home / End, Enter opens the point's source.

signal source_asked(ref: String)

const Tokens = preload("res://scripts/ui/tokens.gd")
const UiTheme = preload("res://scripts/ui/theme.gd")
const Fonts = preload("res://scripts/ui/fonts.gd")

## The series hues (chart_render.py's DARK series): validated on the plate (#0c1013) and on Solid (#171b1f).
const SERIES: Array[Color] = [Color("4f86c9"), Color("cf6a37"), Color("2f9a72"), Color("bf8a22")]
const PLATE := Tokens.READING
const GRID := Color(1, 1, 1, 0.07)
const AXIS := Color(1, 1, 1, 0.22)
const TICK := Color(Tokens.INK, 0.62)
const VALUE := Tokens.SECONDARY
## The dagger's colour: the needs-you status as text (its chip's ink), never a series hue.
static var WARN: Color = Tokens.chip_text(Tokens.NEEDS_YOU)
const PAD := 12.0
const FONT_SIZE := 12
const HIT := 24.0

var record: Dictionary = {}
## The chart's refs in words, from the server ({ref: {name, what, item?}}).
var names: Dictionary = {}
## Bigger type and taller proportions, for the expanded page.
var large := false

## Laid out on each resize: every point's hit area, anchor and its place in the record.
## [{s, p, rect: Rect2, at: Vector2, x: String (the category or date), slot: int}]
var targets: Array = []
## The point under the pointer or keyboard focus (an index into targets), or -1.
var focused := -1
var _horizontal := false
var _labels: Array = []
var _low := 0.0
var _high := 1.0
var _plot := Rect2()
var _tooltip: PanelContainer
var _line_samples: Array = []

func _init() -> void:
	focus_mode = Control.FOCUS_ALL
	mouse_filter = Control.MOUSE_FILTER_STOP
	clip_contents = false

func _ready() -> void:
	resized.connect(_layout)
	mouse_exited.connect(func():
		if not has_focus():
			set_focus(-1))
	focus_entered.connect(func():
		if focused < 0 and not targets.is_empty():
			set_focus(0))
	focus_exited.connect(func(): set_focus(-1))
	accessibility_name = str(record.get("title", "Chart"))
	accessibility_description = "Use the arrow keys to read each value; Enter opens its source."
	_measure()
	_layout()

## The kinds drawn here; others (a network) are the server's picture.
static func draws(chart: Dictionary) -> bool:
	if not chart.get("series") is Array or (chart["series"] as Array).is_empty():
		return false
	for series in chart["series"]:
		if not series is Dictionary or not series.get("points") is Array or (series["points"] as Array).is_empty():
			return false
	return str(chart.get("kind", "")) in ["bar", "line", "timeline"]

## chart_render.py's rule: bars lie down when there are more than ten labels or one is longer than nine letters.
static func lies_down(chart: Dictionary) -> bool:
	var labels := categories(chart)
	return labels.size() > 10 or labels.any(func(x): return str(x).length() > 9)

## The record's categories in order of first appearance (dates sorted).
static func categories(chart: Dictionary) -> Array:
	var seen: Array = []
	for series in chart.get("series", []):
		for point in series.get("points", []):
			var x := str(point.get("x", ""))
			if not seen.has(x):
				seen.append(x)
	if seen.all(func(x): return is_date(str(x))):
		seen.sort()
	return seen

static func is_date(x: String) -> bool:
	return x.length() == 10 and x[4] == "-" and x[7] == "-" and x.left(4).is_valid_int()

static func missing(chart: Dictionary, s: int, p: int) -> bool:
	return (chart.get("unverified", []) as Array).has("series[%d].points[%d]" % [s, p])

static func point(chart: Dictionary, s: int, p: int) -> Dictionary:
	return chart["series"][s]["points"][p]

# ---- numbers as the chart prints them (charts.compact, ported) ----------------------------------------------------

## 1,284 / 12.9K / $4.2M / 45.2%; with a unit in billions, 12.87 is $12.87B (as charts.compact).
static func compact(value: float, unit: String = "") -> String:
	var words := unit.strip_edges().to_lower()
	var money := words.begins_with("usd") or words.contains("$") or words.contains("dollar")
	var scale := ""
	for pair in [["trillion", "T"], ["billion", "B"], ["bn", "B"], ["million", "M"], ["mn", "M"], ["thousand", "K"]]:
		if words.contains(pair[0]):
			scale = pair[1]
			break
	if value == 0.0:
		return "0"
	if words in ["%", "percent", "per cent", "pct"]:
		return _trim(grouped(value, 1)) + "%"
	var text := ""
	if scale != "":
		text = _trim(grouped(value, 2)) + scale
	else:
		for pair in [[1e12, "T"], [1e9, "B"], [1e6, "M"], [1e4, "K"]]:
			if absf(value) >= pair[0]:
				text = _trim(grouped(value / pair[0], 2)) + pair[1]
				break
		if text == "":
			text = grouped(value, 0) if value == floorf(value) else _trim(grouped(value, 2))
	if money:
		return "-$" + text.substr(1) if text.begins_with("-") else "$" + text
	return text

## The value exactly as the record holds it, grouped, with its unit: "19.41 USD bn", "1,204 rows", "45.2%".
static func exact(value: float, unit: String = "") -> String:
	var decimals := 0
	while decimals < 6 and absf(value * pow(10.0, decimals) - roundf(value * pow(10.0, decimals))) > 1e-9 * maxf(1.0, absf(value)):
		decimals += 1
	var text := grouped(value, decimals)
	var words := unit.strip_edges()
	if words.to_lower() in ["%", "percent", "per cent", "pct"]:
		return text + "%"
	return text + (" " + words if words != "" else "")

## A number with thousands separators and a fixed count of decimals.
static func grouped(value: float, decimals: int) -> String:
	var text := String.num(absf(value), decimals)
	if decimals > 0 and not text.contains("."):
		text += "." + "0".repeat(decimals)
	elif decimals > 0:
		var have := text.length() - text.find(".") - 1
		if have < decimals:
			text += "0".repeat(decimals - have)
	var whole := text.get_slice(".", 0)
	var rest := text.substr(whole.length())
	var out := ""
	while whole.length() > 3:
		out = "," + whole.right(3) + out
		whole = whole.left(whole.length() - 3)
	return ("-" if value < 0 and text.strip_edges() != "0" else "") + whole + out + rest

static func _trim(text: String) -> String:
	if not text.contains("."):
		return text
	return text.rstrip("0").trim_suffix(".")

## Round limits and a step for the value axis (chart_render.nice_limits): [low, high, step].
static func nice(values: Array) -> Array:
	var low := minf(0.0, values.reduce(func(a, b): return minf(a, b), INF))
	var high := maxf(0.0, values.reduce(func(a, b): return maxf(a, b), -INF))
	if low == high:
		high = low + 1.0
	var span := high - low
	var step := pow(10.0, floorf(log(span / 4.0) / log(10.0)))
	for mult in [1.0, 2.0, 2.5, 5.0, 10.0]:
		if span / (step * mult) <= 5.0:
			step *= mult
			break
	return [floorf(low / step) * step, ceilf(high / step) * step, step]

# ---- layout ----------------------------------------------------------------------------------------------------

func font(strong: bool = false) -> Font:
	return Fonts.ui(590 if strong else 400, text_size())

func text_size() -> int:
	return FONT_SIZE + (1 if large else 0)

func text_width(text: String, strong: bool = false) -> float:
	return font(strong).get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, text_size()).x

## The height the chart wants at a width: proportional for bars and lines, by rows for lying bars.
func height_for(width: float) -> float:
	var kind := str(record.get("kind", ""))
	if kind == "timeline":
		return clampf(width * 0.42, 210.0, 300.0 if not large else 380.0)
	if kind == "bar" and lies_down(record):
		var k := (record["series"] as Array).size()
		var band := 12.0 + k * (14.0 + 2.0) + (4.0 if large else 0.0)
		return PAD * 2 + 26.0 + categories(record).size() * band
	return clampf(width * (0.52 if not large else 0.46), 190.0, 300.0 if not large else 540.0)

func _measure() -> void:
	custom_minimum_size.y = height_for(maxf(size.x, custom_minimum_size.x))

func _layout() -> void:
	if record.is_empty():
		return
	var want := height_for(size.x)
	if absf(custom_minimum_size.y - want) > 0.5:
		custom_minimum_size.y = want
	_labels = categories(record)
	_horizontal = str(record.get("kind", "")) == "bar" and lies_down(record)
	targets = []
	match str(record.get("kind", "")):
		"bar":
			_layout_bars()
		"line":
			_layout_lines()
		"timeline":
			_layout_timeline()
	if focused >= targets.size():
		focused = -1
	_place_tooltip()
	queue_redraw()

func _values() -> Array:
	var values: Array = []
	for series in record["series"]:
		for p in series["points"]:
			if p.has("y"):
				values.append(float(p["y"]))
	return values if not values.is_empty() else [0.0]

func _value_range() -> void:
	var limits := nice(_values())
	_low = limits[0]
	_high = limits[1]

func _ticks() -> Array:
	var limits := nice(_values())
	var ticks: Array = []
	var v: float = limits[0]
	while v <= float(limits[1]) + float(limits[2]) * 0.01:
		ticks.append(v)
		v += float(limits[2])
	return ticks

func _unit() -> String:
	return str(record.get("unit", ""))

func _tick_width() -> float:
	var widest := 0.0
	for tick in _ticks():
		widest = maxf(widest, text_width(compact(tick, _unit())))
	return widest

## Where a value sits along the value axis, in local pixels.
func _along(value: float) -> float:
	var span := maxf(_high - _low, 1e-9)
	if _horizontal:
		return _plot.position.x + (value - _low) / span * _plot.size.x
	return _plot.end.y - (value - _low) / span * _plot.size.y

func _layout_bars() -> void:
	_value_range()
	var head := (_high - _low) * 0.1
	if _high > 0:
		_high += head  # room for the value at a bar's tip
	var k := (record["series"] as Array).size()
	var n := _labels.size()
	if _horizontal:
		var label_w := 0.0
		for x in _labels:
			label_w = maxf(label_w, text_width(str(x)))
		label_w = minf(label_w, minf(200.0, size.x * 0.38))
		_plot = Rect2(PAD + label_w + 10.0, PAD, maxf(40.0, size.x - PAD * 2 - label_w - 10.0 - 44.0), size.y - PAD * 2 - 22.0)
		var slot := _plot.size.y / maxf(1, n)
		var thick := minf(24.0, (slot - 12.0 - 2.0 * (k - 1)) / k)
		for s in k:
			var points: Array = record["series"][s]["points"]
			for p in points.size():
				var at := _labels.find(str(points[p]["x"]))
				var centre := _plot.position.y + slot * (at + 0.5) - (k - 1) * (thick + 2.0) / 2.0 + s * (thick + 2.0)
				var y := float(points[p]["y"])
				var x0 := _along(0.0)
				var x1 := _along(y)
				var bar := Rect2(minf(x0, x1), centre - thick / 2.0, absf(x1 - x0), thick)
				var hit := Rect2(_plot.position.x, centre - maxf(thick, HIT) / 2.0, _plot.size.x + 44.0, maxf(thick + 2.0, HIT))
				targets.append({"s": s, "p": p, "rect": hit, "bar": bar, "at": Vector2(x1, centre), "x": str(points[p]["x"]), "slot": at})
	else:
		var tick_w := _tick_width()
		_plot = Rect2(PAD + tick_w + 10.0, PAD + 6.0, maxf(40.0, size.x - PAD * 2 - tick_w - 10.0), size.y - PAD * 2 - 6.0 - 22.0)
		var slot := _plot.size.x / maxf(1, n)
		var thick := minf(24.0, (slot * 0.72 - 2.0 * (k - 1)) / k)
		for s in k:
			var points: Array = record["series"][s]["points"]
			for p in points.size():
				var at := _labels.find(str(points[p]["x"]))
				var centre := _plot.position.x + slot * (at + 0.5) - (k - 1) * (thick + 2.0) / 2.0 + s * (thick + 2.0)
				var y := float(points[p]["y"])
				var y0 := _along(0.0)
				var y1 := _along(y)
				var bar := Rect2(centre - thick / 2.0, minf(y0, y1), thick, absf(y1 - y0))
				var wide := maxf(thick + 2.0, minf(HIT, slot / k))
				var hit := Rect2(centre - wide / 2.0, _plot.position.y - 6.0, wide, _plot.size.y + 6.0)
				targets.append({"s": s, "p": p, "rect": hit, "bar": bar, "at": Vector2(centre, y1), "x": str(points[p]["x"]), "slot": at})
	# Keyboard order: along the categories, then the series.
	targets.sort_custom(func(a, b): return a["slot"] < b["slot"] or (a["slot"] == b["slot"] and a["s"] < b["s"]))

## A line's x position: by date when every x is one, else evenly by category.
func _x_of(x: String) -> float:
	if _labels.all(func(l): return is_date(str(l))) and _labels.size() > 1:
		var first := _day(str(_labels[0]))
		var last := _day(str(_labels[-1]))
		return _plot.position.x + (_day(x) - first) / maxf(last - first, 1.0) * _plot.size.x
	var n := _labels.size()
	if n <= 1:
		return _plot.position.x + _plot.size.x / 2.0
	return _plot.position.x + _labels.find(x) / float(n - 1) * _plot.size.x

static func _day(x: String) -> float:
	return Time.get_unix_time_from_datetime_string(x) / 86400.0

func _layout_lines() -> void:
	_value_range()
	var tick_w := _tick_width()
	var last_w := 0.0
	for series in record["series"]:
		var points: Array = series["points"]
		last_w = maxf(last_w, text_width(compact(float(points[-1]["y"]), _unit())))
	_plot = Rect2(PAD + tick_w + 10.0, PAD + 8.0, maxf(40.0, size.x - PAD * 2 - tick_w - 10.0 - last_w - 14.0), size.y - PAD * 2 - 8.0 - 22.0)
	for s in (record["series"] as Array).size():
		var points: Array = record["series"][s]["points"]
		for p in points.size():
			var at := Vector2(_x_of(str(points[p]["x"])), _along(float(points[p]["y"])))
			targets.append({"s": s, "p": p, "rect": Rect2(at - Vector2(HIT, HIT) / 2.0, Vector2(HIT, HIT)), "at": at,
				"x": str(points[p]["x"]), "slot": _labels.find(str(points[p]["x"]))})
	targets.sort_custom(func(a, b): return a["slot"] < b["slot"] or (a["slot"] == b["slot"] and a["s"] < b["s"]))

func _layout_timeline() -> void:
	_plot = Rect2(PAD + 8.0, PAD, maxf(40.0, size.x - PAD * 2 - 16.0), size.y - PAD * 2)
	var events: Array = []
	for s in (record["series"] as Array).size():
		var points: Array = record["series"][s]["points"]
		for p in points.size():
			events.append({"s": s, "p": p, "x": str(points[p]["x"])})
	events.sort_custom(func(a, b): return a["x"] < b["x"] or (a["x"] == b["x"] and a["s"] < b["s"]))
	var first := _day(str(events[0]["x"]))
	var last := _day(str(events[-1]["x"]))
	var inset := minf(70.0, _plot.size.x * 0.12)
	var mid := _plot.position.y + _plot.size.y / 2.0
	for i in events.size():
		var e: Dictionary = events[i]
		var x := _plot.position.x + inset + ((_day(e["x"]) - first) / maxf(last - first, 1.0) if last > first else 0.5) * (_plot.size.x - inset * 2)
		var up := i % 2 == 0
		var level := (0.30 + 0.32 * ((i / 2) % 2)) * _plot.size.y / 2.0
		e["at"] = Vector2(x, mid)
		e["level"] = mid - level if up else mid + level
		e["up"] = up
		e["rect"] = Rect2(Vector2(x, mid) - Vector2(HIT, HIT) / 2.0, Vector2(HIT, HIT))
		e["slot"] = i
		targets.append(e)

# ---- drawing ---------------------------------------------------------------------------------------------------

func _draw() -> void:
	if record.is_empty():
		return
	var plate := UiTheme.box(PLATE, 10)
	draw_style_box(plate, Rect2(Vector2.ZERO, size))
	match str(record.get("kind", "")):
		"bar":
			_draw_bars()
		"line":
			_draw_lines()
		"timeline":
			_draw_timeline()
	if has_focus():
		draw_style_box(UiTheme.ring(10), Rect2(Vector2.ZERO, size).grow(-1.0))

func _text(at: Vector2, text: String, color: Color, align: int = HORIZONTAL_ALIGNMENT_LEFT, strong: bool = false, width: float = -1.0) -> void:
	# `at` is the text's left (or centre, or right) on its baseline.
	var w := text_width(text, strong)
	var x := at.x - (w / 2.0 if align == HORIZONTAL_ALIGNMENT_CENTER else w if align == HORIZONTAL_ALIGNMENT_RIGHT else 0.0)
	draw_string(font(strong), Vector2(x, at.y), text, HORIZONTAL_ALIGNMENT_LEFT, width, text_size(), color)

## A text cut to a width with an ellipsis.
func fit(text: String, width: float) -> String:
	if text_width(text) <= width:
		return text
	var cut := text
	while cut.length() > 1 and text_width(cut + "…") > width:
		cut = cut.left(cut.length() - 1)
	return cut + "…"

func _baseline(y: float) -> float:
	# A text's baseline so that its middle sits at y.
	return y + (font().get_ascent(text_size()) - font().get_descent(text_size())) / 2.0

func _value_grid() -> void:
	for tick in _ticks():
		var at := _along(tick)
		if _horizontal:
			draw_line(Vector2(at, _plot.position.y), Vector2(at, _plot.end.y), GRID, 1.0)
			_text(Vector2(at, _plot.end.y + 16.0), compact(tick, _unit()), TICK, HORIZONTAL_ALIGNMENT_CENTER)
		else:
			draw_line(Vector2(_plot.position.x, at), Vector2(_plot.end.x, at), GRID, 1.0)
			_text(Vector2(_plot.position.x - 8.0, _baseline(at)), compact(tick, _unit()), TICK, HORIZONTAL_ALIGNMENT_RIGHT)
	var zero := _along(0.0)
	if _horizontal:
		draw_line(Vector2(zero, _plot.position.y), Vector2(zero, _plot.end.y), AXIS, 1.0)
	else:
		draw_line(Vector2(_plot.position.x, zero), Vector2(_plot.end.x, zero), AXIS, 1.0)

## Category labels under the plot (or beside it), thinned so none overlaps another.
func _category_labels(x_of: Callable) -> void:
	if _horizontal:
		var slot := _plot.size.y / maxf(1, _labels.size())
		for n in _labels.size():
			_text(Vector2(_plot.position.x - 10.0, _baseline(_plot.position.y + slot * (n + 0.5))),
				fit(str(_labels[n]), _plot.position.x - PAD - 10.0), TICK, HORIZONTAL_ALIGNMENT_RIGHT)
		return
	var shown := _shown_labels()
	var every := maxi(1, ceili(_labels.size() / float(maxi(1, shown.size()))))
	for n in _labels.size():
		if n % every != 0 and n != _labels.size() - 1:
			continue
		var words := shown_label(str(_labels[n]))
		if n == _labels.size() - 1 and n % every != 0 and _labels.size() > 2:
			continue
		_text(Vector2(x_of.call(n), _plot.end.y + 17.0), words, TICK, HORIZONTAL_ALIGNMENT_CENTER)

## How many category labels fit under the plot side by side.
func _shown_labels() -> Array:
	var widest := 0.0
	for x in _labels:
		widest = maxf(widest, text_width(shown_label(str(x))))
	var room := int(_plot.size.x / (widest + 14.0))
	return _labels.slice(0, maxi(1, room))

## A date as an axis says it: "Oct 13" within a year, "Oct 2024" across years; anything else as written.
func shown_label(x: String) -> String:
	if not is_date(x):
		return x
	var months := ["Jan", "Feb", "Mar", "Apr", "May", "Jun", "Jul", "Aug", "Sep", "Oct", "Nov", "Dec"]
	var month: String = months[clampi(x.substr(5, 2).to_int() - 1, 0, 11)]
	var dates := _labels.filter(func(l): return is_date(str(l)))
	var span := _day(str(dates[-1])) - _day(str(dates[0])) if dates.size() > 1 else 0.0
	return "%s %s" % [month, x.left(4)] if span > 330.0 else "%s %d" % [month, x.substr(8, 2).to_int()]

func _draw_bars() -> void:
	_value_grid()
	var slot := (_plot.size.y if _horizontal else _plot.size.x) / maxf(1, _labels.size())
	if focused >= 0:
		# The hovered category's band, faintly, so the reader sees the chart answer.
		var t: Dictionary = targets[focused]
		var band := Rect2(_plot.position.x, _plot.position.y + slot * t["slot"], _plot.size.x, slot) if _horizontal \
			else Rect2(_plot.position.x + slot * t["slot"], _plot.position.y, slot, _plot.size.y)
		draw_rect(band, Tokens.FILL_ROW)
	_category_labels(func(n): return _plot.position.x + slot * (n + 0.5))
	var k := (record["series"] as Array).size()
	var label_all := _labels.size() * k <= 12
	for i in targets.size():
		var t: Dictionary = targets[i]
		var value := float(point(record, t["s"], t["p"])["y"])
		var hollow := missing(record, t["s"], t["p"])
		var color: Color = SERIES[t["s"] % SERIES.size()]
		if i == focused:
			color = color.lightened(0.18)
		var side := ("right" if value >= 0 else "left") if _horizontal else ("top" if value >= 0 else "bottom")
		draw_bar(t["bar"], color, side, hollow)
		if label_all or hollow or i == focused:
			var words := compact(value, _unit()) + (" †" if hollow else "")
			var ink := WARN if hollow else VALUE
			if _horizontal:
				var at: Vector2 = t["at"]
				_text(Vector2(at.x + (6.0 if value >= 0 else -6.0), _baseline(at.y)), words, ink,
					HORIZONTAL_ALIGNMENT_LEFT if value >= 0 else HORIZONTAL_ALIGNMENT_RIGHT, i == focused)
			else:
				var bar: Rect2 = t["bar"]
				if text_width(words) <= slot - 2.0 or k == 1 or hollow or i == focused:
					_text(Vector2(bar.get_center().x, bar.position.y - 5.0 if value >= 0 else bar.end.y + 15.0), words, ink,
						HORIZONTAL_ALIGNMENT_CENTER, i == focused)

## One bar: its data end rounded (4 px), square at the baseline. Hollow: outlined, hatched at 45°, never filled.
func draw_bar(rect: Rect2, color: Color, side: String, hollow: bool) -> void:
	if rect.size.x <= 0.0 or rect.size.y <= 0.0:
		return
	var radius := minf(4.0, minf(rect.size.x, rect.size.y) / 2.0)
	var shape := rounded_end(rect, radius, side)
	if not hollow:
		draw_colored_polygon(shape, color)
		return
	draw_colored_polygon(shape, PLATE)
	for segment in hatch(rect.grow(-1.0), 5.0):
		draw_line(segment[0], segment[1], Color(color, 0.85), 1.2, true)
	var closed := shape.duplicate()
	closed.append(shape[0])
	draw_polyline(closed, color, 1.5, true)

## A rectangle as a polygon with the corners on `side` rounded.
static func rounded_end(rect: Rect2, radius: float, side: String) -> PackedVector2Array:
	var corners := {"tl": 0.0, "tr": 0.0, "br": 0.0, "bl": 0.0}
	for corner in {"top": ["tl", "tr"], "bottom": ["bl", "br"], "right": ["tr", "br"], "left": ["tl", "bl"]}[side]:
		corners[corner] = radius
	var out := PackedVector2Array()
	var specs := [["tl", rect.position + Vector2(corners["tl"], corners["tl"]), PI],
		["tr", Vector2(rect.end.x - corners["tr"], rect.position.y + corners["tr"]), PI * 1.5],
		["br", rect.end - Vector2(corners["br"], corners["br"]), 0.0],
		["bl", Vector2(rect.position.x + corners["bl"], rect.end.y - corners["bl"]), PI * 0.5]]
	for spec in specs:
		var r: float = corners[spec[0]]
		if r <= 0.0:
			out.append(spec[1])
			continue
		for step in 7:
			var angle: float = spec[2] + PI * 0.5 * step / 6.0
			out.append(spec[1] + Vector2(cos(angle), sin(angle)) * r)
	return out

## 45° hatch lines across a rectangle, `gap` apart, clipped to it: [[from, to], ...].
static func hatch(rect: Rect2, gap: float) -> Array:
	var lines: Array = []
	var c := rect.position.x - rect.size.y
	while c < rect.end.x:
		# The line from (c, bottom) going up-right at 45°: x - c = bottom - y.
		var a := Vector2(c, rect.end.y)
		var b := Vector2(c + rect.size.y, rect.position.y)
		if a.x < rect.position.x:
			a = Vector2(rect.position.x, rect.end.y - (rect.position.x - c))
		if b.x > rect.end.x:
			b = Vector2(rect.end.x, rect.end.y - (rect.end.x - c))
		if b.x > a.x:
			lines.append([a, b])
		c += gap
	return lines

func _draw_lines() -> void:
	_value_grid()
	_category_labels(func(n): return _x_of(str(_labels[n])))
	var crosshair := -1.0
	if focused >= 0:
		crosshair = (targets[focused]["at"] as Vector2).x
		draw_line(Vector2(crosshair, _plot.position.y), Vector2(crosshair, _plot.end.y), Color(Tokens.INK, 0.35), 1.0)
	for s in (record["series"] as Array).size():
		var color: Color = SERIES[s % SERIES.size()]
		var mine := targets.filter(func(t): return t["s"] == s)
		mine.sort_custom(func(a, b): return (a["at"] as Vector2).x < (b["at"] as Vector2).x)
		var line := PackedVector2Array(mine.map(func(t): return t["at"]))
		if line.size() > 1:
			draw_polyline(line, color, 2.0, true)
		for t in mine:
			var hollow := missing(record, s, t["p"])
			var on := focused >= 0 and absf((t["at"] as Vector2).x - crosshair) < 0.5
			if hollow or mine.size() <= 16 or t == mine[-1] or on:
				var r := 4.5 + (1.5 if on else 0.0)
				draw_circle(t["at"], r + 2.0, PLATE)
				if hollow:
					draw_circle(t["at"], r - 0.75, color, false, 1.5, true)
				else:
					draw_circle(t["at"], r, color, true, -1.0, true)
			if hollow:
				_text(t["at"] + Vector2(0, -10.0), "†", WARN, HORIZONTAL_ALIGNMENT_CENTER, true)
		if not mine.is_empty():
			var end: Dictionary = mine[-1]
			var value := float(point(record, s, end["p"])["y"])
			_text(Vector2((end["at"] as Vector2).x + 9.0, _baseline((end["at"] as Vector2).y)), compact(value, _unit()), VALUE)

func _draw_timeline() -> void:
	var mid := _plot.position.y + _plot.size.y / 2.0
	draw_line(Vector2(_plot.position.x, mid), Vector2(_plot.end.x, mid), AXIS, 1.5)
	var spacing := _plot.size.x / maxf(1.0, targets.size()) * 2.0
	var room := clampf(spacing * 1.9, 70.0, 220.0 if not large else 300.0)
	for i in targets.size():
		var t: Dictionary = targets[i]
		var p := point(record, t["s"], t["p"])
		var hollow := missing(record, t["s"], t["p"])
		var color: Color = SERIES[t["s"] % SERIES.size()]
		var at: Vector2 = t["at"]
		var level: float = t["level"]
		draw_line(at, Vector2(at.x, level + (6.0 if t["up"] else -6.0)), Color(1, 1, 1, 0.24), 1.0)
		var r := 5.0 + (1.5 if i == focused else 0.0)
		draw_circle(at, r + 2.0, PLATE)
		if hollow:
			draw_circle(at, r - 0.75, color, false, 1.5, true)
		else:
			draw_circle(at, r, color.lightened(0.18) if i == focused else color, true, -1.0, true)
		var words := str(p.get("label", "")) + (" · " + compact(float(p["y"]), _unit()) if p.has("y") else "")
		words = fit(words, room) + (" †" if hollow else "")
		var x := clampf(at.x, _plot.position.x + text_width(words) / 2.0, _plot.end.x - text_width(words) / 2.0)
		var date_x := clampf(at.x, _plot.position.x + text_width(t["x"]) / 2.0, _plot.end.x - text_width(t["x"]) / 2.0)
		if t["up"]:
			_text(Vector2(x, level), words, WARN if hollow else Tokens.PRIMARY, HORIZONTAL_ALIGNMENT_CENTER, i == focused)
			_text(Vector2(date_x, level - 17.0), t["x"], TICK, HORIZONTAL_ALIGNMENT_CENTER)
		else:
			_text(Vector2(x, level + 12.0), words, WARN if hollow else Tokens.PRIMARY, HORIZONTAL_ALIGNMENT_CENTER, i == focused)
			_text(Vector2(date_x, level + 29.0), t["x"], TICK, HORIZONTAL_ALIGNMENT_CENTER)

# ---- hover, focus and the tooltip --------------------------------------------------------------------------------

func _gui_input(event: InputEvent) -> void:
	if event is InputEventMouseMotion:
		hover_at(event.position)
	elif event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
		hover_at(event.position)
		if focused >= 0:
			open_focused()
			accept_event()
	elif event is InputEventKey and event.pressed:
		var moves := {KEY_RIGHT: 1, KEY_LEFT: -1, KEY_DOWN: 100, KEY_UP: -100, KEY_HOME: -10000, KEY_END: 10000}
		if moves.has(event.keycode):
			step(moves[event.keycode])
			accept_event()
		elif event.keycode in [KEY_ENTER, KEY_KP_ENTER, KEY_SPACE] and focused >= 0:
			open_focused()
			accept_event()

## The point under `at` (local), nearest first; for lines, the nearest position along x (the crosshair finds the x).
func hover_at(at: Vector2) -> void:
	var best := -1
	var best_d := INF
	for i in targets.size():
		var t: Dictionary = targets[i]
		var rect: Rect2 = t["rect"]
		var d: float
		if str(record.get("kind", "")) == "line":
			if at.x < _plot.position.x - HIT or at.x > _plot.end.x + HIT or at.y < 0 or at.y > size.y:
				continue
			d = absf(at.x - (t["at"] as Vector2).x) * 4.0 + absf(at.y - (t["at"] as Vector2).y) * 0.25
		elif rect.has_point(at):
			d = at.distance_to(t["at"])
		else:
			continue
		if d < best_d:
			best_d = d
			best = i
	set_focus(best)

## Moves the keyboard's point: ±1 along the points, ±100 between series at the same place, ±10000 to an end.
func step(by: int) -> void:
	if targets.is_empty():
		return
	if focused < 0:
		set_focus(0 if by > 0 else targets.size() - 1)
		return
	if absi(by) >= 10000:
		set_focus(0 if by < 0 else targets.size() - 1)
	elif absi(by) >= 100:
		var here: Dictionary = targets[focused]
		var same := range(targets.size()).filter(func(i): return targets[i]["slot"] == here["slot"])
		var at := same.find(focused)
		set_focus(same[clampi(at + signi(by), 0, same.size() - 1)])
	else:
		set_focus(clampi(focused + by, 0, targets.size() - 1))

func set_focus(index: int) -> void:
	if index == focused:
		return
	focused = index
	_fill_tooltip()
	queue_redraw()

func open_focused() -> void:
	if focused < 0:
		return
	var ref := str(point(record, targets[focused]["s"], targets[focused]["p"]).get("ref", ""))
	if ref != "":
		source_asked.emit(ref)

## A ref in words: its name and what it is, from the server's names; else the ref as written.
func ref_words(ref: String) -> String:
	var known: Dictionary = names.get(ref, {}) if names.get(ref) is Dictionary else {}
	if known.is_empty():
		return ref
	var name := str(known.get("name", ref))
	return "%s · %s" % [str(known.get("what", "")), name] if str(known.get("what", "")) != "" else name

## What the tooltip says for the focused point, line by line: [[text, colour, style], ...]. Values lead.
func tooltip_lines() -> Array:
	if focused < 0:
		return []
	var t: Dictionary = targets[focused]
	var series: Array = record["series"]
	var p := point(record, t["s"], t["p"])
	var lines: Array = []
	var kind := str(record.get("kind", ""))
	var why: Dictionary = record.get("why", {}) if record.get("why") is Dictionary else {}
	if kind == "timeline":
		lines.append([str(p.get("label", "")), Tokens.PRIMARY, "Label", -1])
		lines.append([str(p["x"]) + (" · " + exact(float(p["y"]), _unit()) if p.has("y") else ""), Tokens.SECONDARY, "Caption", -1])
	elif kind == "line" and series.size() > 1:
		# One tooltip, every series at that x; each value the server couldn't find says so under them.
		lines.append([str(p["x"]), Tokens.SECONDARY, "Caption", -1])
		var unfound: Array = []
		for s in series.size():
			var points: Array = series[s]["points"]
			for n in points.size():
				if str(points[n]["x"]) == str(p["x"]):
					var mark := " †" if missing(record, s, n) else ""
					lines.append([exact(float(points[n]["y"]), _unit()) + mark + "   " + str(series[s]["name"]),
						WARN if mark != "" else Tokens.PRIMARY, "Label" if s == t["s"] else "Callout", s])
					if mark != "":
						unfound.append([s, n])
		for pair in unfound:
			lines.append(["† %s: not found in its source%s" % [str(series[pair[0]]["name"]), said_why(why.get("series[%d].points[%d]" % pair, ""))],
				WARN, "Caption", -1])
		if not unfound.is_empty():
			why = {}  # said above
	else:
		lines.append([exact(float(p["y"]), _unit()) + (" †" if missing(record, t["s"], t["p"]) else ""),
			WARN if missing(record, t["s"], t["p"]) else Tokens.PRIMARY, "Subhead", -1])
		var what := str(p["x"])
		if series.size() > 1:
			what += " · " + str(series[t["s"]]["name"])
		lines.append([what, Tokens.SECONDARY, "Caption", t["s"] if series.size() > 1 else -1])
	if missing(record, t["s"], t["p"]) and not (kind == "line" and series.size() > 1):
		lines.append(["† Not found in its source" + said_why(why.get("series[%d].points[%d]" % [t["s"], t["p"]], "")), WARN, "Caption", -1])
	var ref := str(p.get("ref", ""))
	if ref != "":
		var named := ref_words(ref)
		lines.append(["Source: " + (named if named.length() <= 90 else named.left(89) + "…"), Tokens.SECONDARY, "Caption", -1])
	return lines

## The server's reason after "not found in its source", unless it only says that again.
static func said_why(reason: Variant) -> String:
	var words := str(reason if reason != null else "").strip_edges()
	if words == "" or words.contains("isn't in the source") or words.contains("not found"):
		return ""
	return ": " + words

## The tooltip's words, as one string (for screen readers and tests).
func tooltip_text_now() -> String:
	return "\n".join(tooltip_lines().map(func(line): return str(line[0])))

func _fill_tooltip() -> void:
	if _tooltip != null:
		_tooltip.queue_free()
		remove_child(_tooltip)
		_tooltip = null
	if focused < 0:
		accessibility_description = "Use the arrow keys to read each value; Enter opens its source."
		return
	_tooltip = PanelContainer.new()
	_tooltip.name = "Tooltip"
	_tooltip.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var style := UiTheme.box(Color(Tokens.POPUP, 0.97), 10, 10, 8, Tokens.HAIRLINE, 1)
	style.shadow_color = Color(0, 0, 0, 0.35)
	style.shadow_size = 10
	style.shadow_offset = Vector2(0, 3)
	_tooltip.add_theme_stylebox_override("panel", style)
	var column := VBoxContainer.new()
	column.add_theme_constant_override("separation", 2)
	column.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_tooltip.add_child(column)
	var most := clampf(size.x * 0.5, 170.0, 250.0)
	for line in tooltip_lines():
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 6)
		row.mouse_filter = Control.MOUSE_FILTER_IGNORE
		column.add_child(row)
		if int(line[3]) >= 0:
			# A line key in the series' hue: identity beside the words, never in them.
			var key := ColorRect.new()
			key.color = SERIES[int(line[3]) % SERIES.size()]
			key.custom_minimum_size = Vector2(12, 2)
			key.size_flags_vertical = Control.SIZE_SHRINK_CENTER
			key.mouse_filter = Control.MOUSE_FILTER_IGNORE
			row.add_child(key)
		var label := Label.new()
		label.text = str(line[0])
		label.theme_type_variation = Tokens.variation(str(line[2]))
		label.add_theme_color_override("font_color", line[1])
		label.mouse_filter = Control.MOUSE_FILTER_IGNORE
		var style_name := str(line[2])
		var wide := Fonts.style(style_name).get_string_size(label.text, HORIZONTAL_ALIGNMENT_LEFT, -1, Tokens.TYPE[style_name][0]).x
		if wide > most:
			label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
			label.custom_minimum_size.x = most
		row.add_child(label)
	add_child(_tooltip)
	accessibility_description = tooltip_text_now() + "\nEnter opens its source."
	_place_tooltip.call_deferred()

## Beside the point, where it hides the fewest other marks: to its right or left, level with it or against the plot's
## top or bottom (a timeline's above or below its event). Always inside the plate.
func _place_tooltip() -> void:
	if _tooltip == null or focused < 0 or focused >= targets.size():
		return
	_tooltip.reset_size()
	var box := _tooltip.get_combined_minimum_size()
	_tooltip.size = box
	var t: Dictionary = targets[focused]
	var at: Vector2 = t["at"]
	var candidates: Array = []
	if str(record.get("kind", "")) == "timeline":
		candidates = [Vector2(at.x - box.x / 2.0, at.y + 18.0 if t.get("up", true) else at.y - box.y - 18.0)]
	else:
		var reach := 16.0
		if t.has("bar") and not _horizontal:
			at = Vector2((t["bar"] as Rect2).get_center().x, (t["bar"] as Rect2).position.y)
			reach = (t["bar"] as Rect2).size.x / 2.0 + 10.0
		var right := at.x < size.x * 0.55
		for side in ([1.0, -1.0] if right else [-1.0, 1.0]):
			var x: float = at.x + reach if side > 0.0 else at.x - box.x - reach
			for y in [at.y - box.y / 2.0, _plot.position.y - 4.0, _plot.end.y - box.y + 4.0]:
				candidates.append(Vector2(x, y))
	_line_samples = []
	if str(record.get("kind", "")) == "line":
		# The lines themselves, every 10 px, so the tooltip keeps off them where it can.
		for series in (record["series"] as Array).size():
			var mine := targets.filter(func(o): return o["s"] == series)
			mine.sort_custom(func(a, b): return (a["at"] as Vector2).x < (b["at"] as Vector2).x)
			for n in range(1, mine.size()):
				var a: Vector2 = mine[n - 1]["at"]
				var b: Vector2 = mine[n]["at"]
				var steps := maxi(1, int(a.distance_to(b) / 10.0))
				for k in steps:
					_line_samples.append(a.lerp(b, k / float(steps)))
	var best := Vector2.ZERO
	var best_cost := INF
	for n in candidates.size():
		var c: Vector2 = candidates[n]
		var place := Vector2(clampf(c.x, 4.0, maxf(4.0, size.x - box.x - 4.0)), clampf(c.y, 4.0, maxf(4.0, size.y - box.y - 4.0)))
		var area := Rect2(place, box)
		var cost := n * 0.01  # nearer candidates first among equals
		for other in targets:
			if other == t:
				continue
			if other.has("bar"):
				cost += (other["bar"] as Rect2).intersection(area).get_area() / 400.0
			elif area.grow(6.0).has_point(other["at"]):
				cost += 1.0
		for point in _line_samples:
			if area.has_point(point):
				cost += 0.25
		if area.grow(4.0).has_point(at):
			cost += 100.0  # never over its own point
		if cost < best_cost:
			best_cost = cost
			best = place
	_tooltip.position = best
