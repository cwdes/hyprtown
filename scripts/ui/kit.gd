extends RefCounted
## Builders for the pieces pages are made of: text in the named styles, capsule buttons, cards, chips,
## segmented controls, keycaps and avatars, all drawn by the theme (scripts/ui/theme.gd). Each adds its
## node to `parent` and returns it. Actions connect on `pressed`, so tests can press with pressed.emit().
const Tokens = preload("res://scripts/ui/tokens.gd")
const Records = preload("res://scripts/ui/records.gd")
const Markdown = preload("res://scripts/ui/markdown.gd")

static var _chip_styles := {}
## An empty state is at least this tall, its words centred in it.
const EMPTY_MIN_HEIGHT := 136.0

## A single-line label in a type style (Tokens.TYPE); `tone` recolours it (e.g. Tokens.SECONDARY), null keeps the style's.
static func label(parent: Node, text: String, style: String = "Body", tone: Variant = Tokens.PRIMARY) -> Label:
	var node := Label.new()
	node.text = text
	node.theme_type_variation = Tokens.variation(style)
	if tone is Color and tone != Tokens.PRIMARY:
		node.add_theme_color_override("font_color", Tokens.resolve(tone))
	parent.add_child(node)
	return node

## Wrapping text, secondary by default.
static func paragraph(parent: Node, text: String, style: String = "Body", tone: Variant = Tokens.SECONDARY) -> Label:
	var node := label(parent, text, style, tone)
	node.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	return node

## Selectable text (with a copy menu), optionally from markdown. It wraps and grows to fit; the caller
## gives it a maximum width (custom_maximum_size.x, or propagate_maximum_size on its parent).
static func rich(parent: Node, text: String, style: String = "BodyText", markdown: bool = false) -> RichTextLabel:
	var node := RichTextLabel.new()
	node.theme_type_variation = style
	node.fit_content = true
	node.scroll_active = false
	node.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	node.selection_enabled = true
	node.context_menu_enabled = true
	# Clicking selects and copies; Tab skips text, which is not an action.
	node.focus_mode = Control.FOCUS_CLICK
	node.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	node.bbcode_enabled = markdown
	node.text = Markdown.to_bbcode(text) if markdown else text
	parent.add_child(node)
	return node

## A button; `kind` is "Capsule" (default), "Primary", "Ghost", "Destructive", "Small" or "Segment".
static func button(parent: Node, title: String, action: Callable, kind: String = "Capsule") -> Button:
	var node := Button.new()
	node.text = title
	if kind != "Capsule":
		node.theme_type_variation = kind
	node.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	if action.is_valid():
		node.pressed.connect(action)
	parent.add_child(node)
	return node

## A 32 px circle holding one glyph (‹ × ⤢ ↑ ?). Screen readers get `accessibility_name`; the tooltip
## says it too unless `tip` gives more. Switch to "IconPrimary" or "IconGhost" with theme_type_variation.
static func icon_button(parent: Node, glyph: String, action: Callable, accessibility_name: String, tip: String = "") -> Button:
	var node := button(parent, glyph, action, "IconButton")
	node.custom_minimum_size = Vector2(32, 32)
	node.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	node.accessibility_name = accessibility_name
	node.tooltip_text = tip if tip != "" else accessibility_name
	return node

## A panel in a PanelContainer variation ("Card", "Surface", "Bubble"...) with a column inside; returns the column.
static func card(parent: Node, variant: String = "Card") -> VBoxContainer:
	var box := PanelContainer.new()
	box.theme_type_variation = variant
	parent.add_child(box)
	return column(box, Tokens.CARD_INNER)

## A capsule of status: tinted fill, a dot and the text, all from one colour. A tooltip makes it hoverable.
static func chip(parent: Node, text: String, color: Color, tooltip: String = "") -> PanelContainer:
	var tint := Tokens.resolve(color)
	var box := PanelContainer.new()
	if not _chip_styles.has(tint):
		var style := StyleBoxFlat.new()
		style.bg_color = Color(tint, 0.16)
		style.set_corner_radius_all(Tokens.CAPSULE)
		style.corner_detail = Tokens.CORNER_DETAIL
		style.content_margin_left = 10
		style.content_margin_right = 10
		style.content_margin_top = 4
		style.content_margin_bottom = 4
		_chip_styles[tint] = style
	box.add_theme_stylebox_override("panel", _chip_styles[tint])
	box.tooltip_text = tooltip
	box.mouse_filter = Control.MOUSE_FILTER_STOP if tooltip != "" else Control.MOUSE_FILTER_IGNORE
	var line := row(box, 6)
	status_dot(line, tint)
	label(line, text, "CaptionStrong", Tokens.chip_text(color))
	parent.add_child(box)
	return box

## A status dot and a wrapping line of text, for states such as "Not yet: …".
static func status_line(parent: Node, text: String, color: Color, style: String = "Callout", tone: Variant = Tokens.SECONDARY) -> HBoxContainer:
	var line := row(parent, 8)
	# The dot sits level with the first line of text, however many lines the text wraps to.
	var holder := Control.new()
	holder.custom_minimum_size = Vector2(8, 8)
	holder.mouse_filter = Control.MOUSE_FILTER_IGNORE
	line.add_child(holder)
	status_dot(holder, color, 8).position = Vector2(0, 5)
	var words := paragraph(line, text, style, tone)
	words.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	return line

## The Agora server isn't running, said plainly: a card titled exactly "Not connected", centred in whatever
## room the window has left, like an empty state.
static func not_connected(parent: Node, body: String) -> VBoxContainer:
	var inside := card(parent)
	inside.get_parent().name = "NotConnected"
	inside.get_parent().size_flags_vertical = Control.SIZE_EXPAND | Control.SIZE_SHRINK_CENTER
	var top := row(inside, 8)
	status_dot(top, Tokens.OFFLINE, 8)
	label(top, "Not connected", "Subhead")
	paragraph(inside, body, "Callout")
	return inside

## A command in mono on a quiet fill, selectable to copy.
static func code_chip(parent: Node, text: String) -> PanelContainer:
	var holder := PanelContainer.new()
	holder.theme_type_variation = "CodeChip"
	parent.add_child(holder)
	var words := rich(holder, "`%s`" % text, "BodyText", true)
	# A long command breaks anywhere rather than pushing a narrow window wider (selecting it still copies it whole).
	words.autowrap_mode = TextServer.AUTOWRAP_ARBITRARY
	return holder

## A small filled circle, for status.
static func status_dot(parent: Node, color: Color, size: int = 6) -> Panel:
	var dot := Panel.new()
	dot.custom_minimum_size = Vector2(size, size)
	dot.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	dot.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var style := StyleBoxFlat.new()
	style.bg_color = Tokens.resolve(color)
	style.set_corner_radius_all(Tokens.CAPSULE)
	style.corner_detail = Tokens.CORNER_DETAIL
	dot.add_theme_stylebox_override("panel", style)
	parent.add_child(dot)
	return dot

static func flow(parent: Node, gap: int = Tokens.CHIP_GAP) -> HFlowContainer:
	var node := HFlowContainer.new()
	node.add_theme_constant_override("h_separation", gap)
	node.add_theme_constant_override("v_separation", gap)
	parent.add_child(node)
	return node

static func row(parent: Node, gap: int = 8) -> HBoxContainer:
	var node := HBoxContainer.new()
	node.add_theme_constant_override("separation", gap)
	parent.add_child(node)
	return node

static func column(parent: Node, gap: int = 8) -> VBoxContainer:
	var node := VBoxContainer.new()
	node.add_theme_constant_override("separation", gap)
	parent.add_child(node)
	return node

## A whole-row button in a list ("Row"): put its content in row_content(), then click_through() that, so
## the whole row is one target.
static func row_button(parent: Node, row_name: String, action: Callable, height: int = 64) -> Button:
	var node := button(parent, "", action, "Row")
	node.name = row_name
	node.custom_minimum_size.y = height
	return node

## A row button's content, laid over it with padding.
static func row_content(target: Button, gap: int = 12) -> HBoxContainer:
	var line := row(target, gap)
	line.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	line.offset_left = 12
	line.offset_right = -14
	return line

## The "›" at the end of a whole-row button: quiet at rest, brighter while the row is hovered or has the keyboard focus,
## so the row answers the pointer as well as its fill does.
static func disclosure(line: Control, target: Button) -> Label:
	var more := label(line, "›", "Headline", Tokens.TERTIARY)
	more.name = "Disclosure"
	more.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	var lit := func(on: bool):
		if is_instance_valid(more):
			more.add_theme_color_override("font_color", Tokens.resolve(Tokens.SECONDARY if on else Tokens.TERTIARY))
	target.mouse_entered.connect(lit.bind(true))
	target.mouse_exited.connect(func(): lit.call(target.has_focus()))
	target.focus_entered.connect(lit.bind(true))
	target.focus_exited.connect(lit.bind(false))
	return more

## Makes `control` and everything in it pass the mouse on, so the button under it takes every click.
static func click_through(control: Control) -> void:
	control.propagate_call("set_mouse_filter", [Control.MOUSE_FILTER_IGNORE])

## Takes up the free space in a row or column.
static func spacer(parent: Node) -> Control:
	var node := Control.new()
	node.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	node.size_flags_vertical = Control.SIZE_EXPAND_FILL
	node.mouse_filter = Control.MOUSE_FILTER_IGNORE
	parent.add_child(node)
	return node

## A 1 px hairline, used sparingly; `vertical` for one between items in a row.
static func separator(parent: Node, vertical: bool = false) -> ColorRect:
	var node := ColorRect.new()
	node.color = Tokens.SEPARATOR
	node.custom_minimum_size = Vector2(1, 0) if vertical else Vector2(0, 1)
	node.mouse_filter = Control.MOUSE_FILTER_IGNORE
	parent.add_child(node)
	return node

## Mutually exclusive choices on a track, as toggle buttons in one ButtonGroup. `on_select` gets the
## index; `selected` -1 selects none; `names` names the buttons. Returns the row of buttons (its parent
## is the track). The selection is one fill on the track that slides to the chosen segment (SegmentSlider).
static func segmented(parent: Node, items: PackedStringArray, selected: int, on_select: Callable, names: PackedStringArray = PackedStringArray()) -> HBoxContainer:
	var track := PanelContainer.new()
	track.theme_type_variation = "Track"
	parent.add_child(track)
	var line := row(track, 2)
	var group := ButtonGroup.new()
	for index in items.size():
		var segment := button(line, items[index], on_select.bind(index), "Segment")
		segment.toggle_mode = true
		segment.button_group = group
		segment.button_pressed = index == selected
		segment.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		if index < names.size():
			segment.name = names[index]
	SegmentSlider.new().attach(track, line)
	return line

## A setting with many choices: its name, and under it the choices (a segmented control built in the returned column,
## made shrinkable()), so a narrow window trims them a little rather than the row pushing the window wider.
static func setting(parent: Node, title: String) -> VBoxContainer:
	var box := column(parent, 6)
	label(box, title, "Body")
	return box

## Lets a segmented control whose track fills its row give way in a narrow window: each segment takes room in
## proportion to its words, and when there isn't room for all of them they all give a little (trimmed, whole in the
## tooltip) rather than pushing the window wider. Returns `line`.
static func shrinkable(line: HBoxContainer) -> HBoxContainer:
	for segment: Button in line.get_children():
		segment.size_flags_stretch_ratio = segment.text.length() + 4.0
		segment.clip_text = true
		segment.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		if segment.tooltip_text == "":
			segment.tooltip_text = segment.text
	(line.get_parent() as Control).size_flags_horizontal = Control.SIZE_EXPAND_FILL
	return line

## A key as it looks on the keyboard, for shortcut lists and prompts.
static func keycap(parent: Node, text: String) -> PanelContainer:
	var cap := PanelContainer.new()
	cap.theme_type_variation = "Keycap"
	cap.custom_minimum_size = Vector2(24, 22)
	cap.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	cap.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var glyph := label(cap, text, "KeycapText")
	glyph.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	glyph.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	parent.add_child(cap)
	return cap

## A contractor's circle: its own colour with its initial.
static func avatar(parent: Node, record: Dictionary, size: int = 36) -> PanelContainer:
	var badge := PanelContainer.new()
	badge.custom_minimum_size = Vector2(size, size)
	badge.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	badge.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var style := StyleBoxFlat.new()
	style.bg_color = Records.contractor_color(record)
	style.set_corner_radius_all(Tokens.CAPSULE)
	style.corner_detail = Tokens.CORNER_DETAIL
	badge.add_theme_stylebox_override("panel", style)
	var style_name := "Title" if size >= 44 else ("Headline" if size >= 32 else "Label")
	var initial := label(badge, str(record.get("name", "?")).left(1), style_name, Tokens.ACCENT_INK)
	initial.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	initial.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	parent.add_child(badge)
	return badge

## A centred "nothing here" message: an optional 48 px avatar, a headline and a secondary line.
static func empty_state(parent: Node, title: String, body: String = "", record: Dictionary = {}) -> VBoxContainer:
	var box := column(parent, 8)
	box.name = "EmptyState"
	box.alignment = BoxContainer.ALIGNMENT_CENTER
	# Room around it even in a window that fits its page, so "nothing here" never sits jammed under the title.
	box.custom_minimum_size.y = EMPTY_MIN_HEIGHT
	if not record.is_empty():
		avatar(box, record, 48).size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	label(box, title, "Headline").horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	if body != "":
		paragraph(box, body, "Callout").horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	return box

## What a finished task's review says, as chips: "2 files · +1 −1", then the checks as they ran
## ("Bake ✓ 6s"), or "Checks not run (offline test model)" when no real checks ran.
static func review_chips(parent: Node, stat: Dictionary, checks: Dictionary) -> void:
	var files: Array = stat.get("files", [])
	chip(parent, "%s · +%d −%d" % [Records.files_text(files.size()), stat.get("added", 0), stat.get("removed", 0)],
		Tokens.INK, "\n".join(PackedStringArray(files)))
	if checks.get("fake", false):
		chip(parent, "Checks not run (offline test model)", Tokens.OFFLINE, "The offline test model scripted this task; no bake or tests ran.")
		return
	if not checks.get("ran", true):
		chip(parent, "Checks did not run", Tokens.FAILED)
		return
	var steps: Array = checks.get("steps", [])
	if steps.is_empty() and not checks.has("passed"):
		chip(parent, "Checks unknown", Tokens.OFFLINE, "The review carries no record of its checks.")
		return
	if steps.is_empty():
		chip(parent, "Checks passed" if checks.get("passed", false) else "Checks failed", Tokens.SUCCESS if checks.get("passed", false) else Tokens.FAILED)
	for step in steps:
		var passed: bool = step.get("passed", false)
		chip(parent, "%s %s %ds" % [str(step.get("name", "")).capitalize(), "✓" if passed else "✗", roundi(step.get("seconds", 0.0))],
			Tokens.SUCCESS if passed else Tokens.FAILED, str(step.get("summary", "")))

## The evidence for a task's change, as small capsules in one row: ViewChange ("View the change →"),
## ViewPictures ("Before and after →") and, until it is merged or rejected, TryChange ("Try in a window →").
## `back` is where the change's page returns to.
static func evidence_row(parent: Node, ui: CanvasLayer, run: Dictionary, back: Callable) -> HFlowContainer:
	var line := flow(parent, Tokens.CHIP_GAP)
	line.name = "Evidence"
	var run_id: String = run.get("id", "")
	var change := Records.artifact_of(run, "diff")
	if not change.is_empty():
		button(line, "View the change →", ui.show_artifact.bind(run_id, change["id"], back), "Small").name = "ViewChange"
	var pictures := Records.artifact_of(run, "pictures")
	if not pictures.is_empty():
		button(line, "Before and after →", ui.show_artifact.bind(run_id, pictures["id"], back), "Small").name = "ViewPictures"
	if run_id != "" and run.get("merge", {}).is_empty():
		button(line, "Try in a window →", ui.try_change.bind(run_id), "Small").name = "TryChange"
	return line

## The selected segment's fill, drawn by the track under the segments, that slides from one segment to the next when
## the choice changes (a tab, a setting, the place you travelled to): quick and eased, a plain jump with Reduce Motion.
## It follows the buttons' pressed state however it was set (a click, a key, set_pressed_no_signal), and snaps when the
## row is laid out again. Presentation only.
class SegmentSlider:
	extends Node
	const Motion = preload("res://scripts/ui/motion.gd")
	const SLIDE := 0.22
	var track: Control
	var line: Container
	## Where the fill is drawn now, and where it is going.
	var rect := Rect2()
	var target := Rect2()
	var selected: Button
	var tween: Tween

	func attach(owner_track: Control, owner_line: Container) -> void:
		name = "SegmentSlider"
		track = owner_track
		line = owner_line
		track.add_child(self)
		track.draw.connect(draw_fill)
		line.sort_children.connect(sync.bind(false))
		for button: Button in line.get_children():
			# A button redraws whenever its pressed state changes, by whatever means.
			button.draw.connect(queue_sync)

	func queue_sync() -> void:
		sync.call_deferred(true)

	func pressed() -> Button:
		for button: Button in line.get_children():
			if button.button_pressed and button.visible:
				return button
		return null

	func sync(animate: bool) -> void:
		if not is_instance_valid(track) or not is_instance_valid(line):
			return
		var button := pressed()
		if button == null:
			if selected != null:
				selected = null
				stop()
				track.queue_redraw()
			return
		var to := Rect2(line.position + button.position, button.size)
		if button == selected and to.is_equal_approx(target):
			return
		var from_none := selected == null or rect.size.x <= 0.0
		# Moved by a layout (the same button, somewhere else): follow at once.
		var relaid := button == selected
		target = to
		selected = button
		stop()
		if not animate or from_none or relaid or Motion.reduced() or not track.is_visible_in_tree():
			move(to)
			return
		var start := rect
		tween = track.create_tween()
		tween.tween_method(func(t: float): move(Rect2(start.position.lerp(to.position, t), start.size.lerp(to.size, t))),
			0.0, 1.0, SLIDE).set_trans(Tween.TRANS_QUART).set_ease(Tween.EASE_OUT)

	func stop() -> void:
		if tween and tween.is_valid():
			tween.kill()
		tween = null

	func move(to: Rect2) -> void:
		rect = to
		track.queue_redraw()

	func draw_fill() -> void:
		if selected != null and rect.size.x > 0.0:
			track.draw_style_box(track.get_theme_stylebox("slider"), rect)
