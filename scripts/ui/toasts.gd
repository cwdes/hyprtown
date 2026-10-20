extends RefCounted
## Toasts: short status messages at the top of the window that go away by themselves (they replace the
## old always-on hint line). Two pooled glass capsules, Toast0 and Toast1, newest on top; each holds
## Callout text and at most one action ("Review"). They keep to the world's part of the window: between the
## identity capsule and a docked window (below the capsule where that strip is too narrow), otherwise centred,
## and only one shows (on one line) over an expanded window, in the band above it, so a toast never lies over a
## window. Photo mode hides them. A toast waits while the pointer is on it, as macOS notifications do.
##   Toasts (Control) > Toast0Glass, Toast0 [ToastRow [ToastText, ToastAction]], Toast1Glass, Toast1
const Tokens = preload("res://scripts/ui/tokens.gd")
const Kit = preload("res://scripts/ui/kit.gd")
const Motion = preload("res://scripts/ui/motion.gd")
const POOL := 2
const HEIGHT := 36.0
const MAX_WIDTH := 480.0
const GAP := 8.0
## Room around a toast's text when it wraps to two lines.
const WRAPPED_PAD_V := 9.0
## A toast keeps this far from the identity capsule and from a docked window.
const CLEARANCE := 16.0
## Beside the identity capsule only when the strip there is at least this wide; else below the capsule.
const MIN_BAND := 280.0
## With an action, a toast stays long enough to reach for it.
const ACTION_SECONDS := 8.0

var ui: CanvasLayer
var layer: Control
## One per pooled toast: {panel, glass, label, action, callback, remaining, tween, key}. `key` names the record a
## toast is about ("approval:<id>", "question:<id>"), so it can go when that record changes (usability fix 6).
var slots: Array[Dictionary] = []
## Slots on screen, newest first.
var shown: Array[Dictionary] = []

func setup(owner_ui: CanvasLayer) -> void:
	ui = owner_ui
	layer = Control.new()
	layer.name = "Toasts"
	layer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	ui.root.add_child(layer)
	layer.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	for index in POOL:
		slots.append(build(index))

func build(index: int) -> Dictionary:
	var panel := PanelContainer.new()
	panel.name = "Toast%d" % index
	panel.theme_type_variation = "GlassCapsule"
	panel.custom_minimum_size.y = HEIGHT
	# Clicks on a toast stay on it rather than reaching the world behind.
	panel.mouse_filter = Control.MOUSE_FILTER_STOP
	panel.visible = false
	layer.add_child(panel)
	var row := Kit.row(panel, 10)
	row.name = "ToastRow"
	var label := Kit.label(row, "", "Callout")
	label.name = "ToastText"
	label.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	# Screen readers announce a new toast without moving focus to it.
	label.accessibility_live = AccessibilityServer.LIVE_POLITE
	var slot := {"panel": panel, "label": label, "callback": Callable(), "remaining": 0.0, "tween": null, "key": ""}
	var action := Kit.button(row, "", run_action.bind(slot))
	action.name = "ToastAction"
	action.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	action.theme_type_variation = "SmallPrimary"
	action.custom_minimum_size.y = 24
	slot["action"] = action
	slot["glass"] = ui.add_glass(panel, HEIGHT * 0.5, "capsule")
	return slot

## A message for a few seconds; `action_text` adds a button that runs `action` and dismisses the toast.
## The same message again restarts its time instead of stacking a copy. `key` names the record it is about, for
## dismiss_where().
func show(text: String, action_text: String = "", action: Callable = Callable(), seconds: float = 4.0, key: String = "") -> void:
	if ui.photo_mode or text == "":
		return
	var has_action := action_text != "" and action.is_valid()
	var duration := maxf(seconds, ACTION_SECONDS) if has_action else seconds
	for slot in shown:
		if slot["label"].text == text and slot["action"].text == action_text:
			slot["remaining"] = duration
			slot["callback"] = action
			slot["key"] = key
			return
	var slot: Dictionary = slots.filter(func(candidate): return not shown.has(candidate)).front() if shown.size() < POOL else shown.back()
	shown.erase(slot)
	stop(slot)
	slot["label"].text = text
	# The whole text, for a toast cut short over a panel.
	slot["panel"].tooltip_text = text
	slot["action"].text = action_text
	slot["action"].visible = has_action
	slot["callback"] = action
	slot["remaining"] = duration
	slot["key"] = key
	shown.push_front(slot)
	layout(slot)

## Counts down, except while the pointer rests on a toast.
func process(delta: float) -> void:
	for slot in shown.duplicate():
		var panel: PanelContainer = slot["panel"]
		if panel.get_global_rect().has_point(panel.get_global_mouse_position()):
			continue
		slot["remaining"] -= delta
		if slot["remaining"] <= 0.0:
			dismiss(slot)

func run_action(slot: Dictionary) -> void:
	var callback: Callable = slot["callback"]
	dismiss(slot, false)
	if callback.is_valid():
		callback.call()

## Fades a toast out; the others close up.
func dismiss(slot: Dictionary, animate: bool = true) -> void:
	if not shown.has(slot):
		return
	shown.erase(slot)
	stop(slot)
	if animate and not Motion.reduced():
		var tween := ui.create_tween().set_parallel(true)
		tween.tween_property(slot["panel"], "modulate:a", 0.0, Tokens.MOTION_FADE)
		tween.tween_property(slot["glass"], "modulate:a", 0.0, Tokens.MOTION_FADE)
		tween.chain().tween_callback(hide_now.bind(slot))
		slot["tween"] = tween
	else:
		hide_now(slot)
	layout()

## The toasts on screen about records, by key ("approval:apr_1"), newest first.
func keys() -> PackedStringArray:
	var out := PackedStringArray()
	for slot in shown:
		if str(slot["key"]) != "":
			out.append(slot["key"])
	return out

## Takes down every toast whose key `stale` says no longer holds (a request decided, a question answered); returns
## how many went.
func dismiss_where(stale: Callable) -> int:
	var gone := 0
	for slot in shown.duplicate():
		if str(slot["key"]) != "" and stale.call(str(slot["key"])):
			dismiss(slot)
			gone += 1
	return gone

## Photo mode: every toast goes at once.
func clear() -> void:
	for slot in shown.duplicate():
		shown.erase(slot)
		stop(slot)
		hide_now(slot)

func visible_count() -> int:
	return slots.filter(func(slot): return slot["panel"].visible).size()

func stop(slot: Dictionary) -> void:
	var tween: Tween = slot["tween"]
	if tween and tween.is_valid():
		tween.kill()
	slot["tween"] = null

func hide_now(slot: Dictionary) -> void:
	for node: CanvasItem in [slot["panel"], slot["glass"]]:
		node.visible = false
		node.modulate.a = 1.0
	slot.erase("target")
	slot["key"] = ""

## Places the toasts on screen, newest on top. `entering` is a toast just shown, which slides in; the
## others move to their new places. Called whenever a toast comes or goes, and when the panel or the
## window changes.
func layout(entering: Dictionary = {}) -> void:
	var band := horizontal_band()
	# Over a centred or expanded panel only the newest toast stays, on one line, clear of the panel.
	var crowded := blocking_panel_open()
	if crowded:
		for slot in shown.slice(1):
			shown.erase(slot)
			stop(slot)
			hide_now(slot)
	var y: float = ui.hud.toast_top()
	if docked_open() and band.x < ui.identity_panel.get_global_rect().end.x:
		y = maxf(y, ui.identity_panel.get_global_rect().end.y + GAP)
	for slot in shown:
		var panel: PanelContainer = slot["panel"]
		fit(slot, minf(MAX_WIDTH, band.y - band.x), 1 if crowded else 2)
		var target := Vector2(roundf((band.x + band.y - panel.size.x) * 0.5), y)
		y += panel.size.y + GAP
		if slot == entering:
			slide_in(slot, target)
		elif slot.get("target", Vector2.INF) != target:
			move(slot, target)
		slot["target"] = target

## Sizes a toast to its text: one line if it fits, otherwise wrapped to `lines` with an ellipsis.
func fit(slot: Dictionary, width: float, lines: int) -> void:
	var panel: PanelContainer = slot["panel"]
	var label: Label = slot["label"]
	var action: Button = slot["action"]
	var padding := panel.get_theme_stylebox("panel").get_minimum_size().x
	var action_width := action.get_combined_minimum_size().x + 10.0 if action.visible else 0.0
	var room := maxf(width - padding - action_width, 80.0)
	var font := label.get_theme_font("font")
	var size := label.get_theme_font_size("font_size")
	var natural := ceilf(font.get_string_size(label.text, HORIZONTAL_ALIGNMENT_LEFT, -1, size).x) + 1.0
	var wraps := natural > room and lines > 1
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART if wraps else TextServer.AUTOWRAP_OFF
	label.max_lines_visible = lines if wraps else -1
	label.custom_minimum_size.x = minf(natural, room)
	var text_height := font.get_height(size) * 2.0 + label.get_theme_constant("line_spacing") if wraps else 0.0
	panel.custom_minimum_size.y = maxf(HEIGHT, text_height + WRAPPED_PAD_V * 2.0)
	panel.size = Vector2.ZERO  # shrink to the new minimum

## In: from 8 above its place while it fades in (a plain fade with Reduce Motion).
func slide_in(slot: Dictionary, target: Vector2) -> void:
	var panel: PanelContainer = slot["panel"]
	var glass: ColorRect = slot["glass"]
	stop(slot)
	panel.position = target
	panel.visible = true
	panel.modulate.a = 0.0
	glass.modulate.a = 0.0
	var tween := ui.create_tween().set_parallel(true)
	if not Motion.reduced():
		panel.position.y = target.y - 8.0
		tween.tween_property(panel, "position:y", target.y, Tokens.MOTION_FADE).set_trans(Tween.TRANS_QUART).set_ease(Tween.EASE_OUT)
	var fade := Tokens.MOTION_REDUCED_FADE if Motion.reduced() else Tokens.MOTION_FADE
	tween.tween_property(panel, "modulate:a", 1.0, fade)
	tween.tween_property(glass, "modulate:a", 1.0, fade)
	tween.chain().tween_callback(func(): slot["tween"] = null)
	slot["tween"] = tween

func move(slot: Dictionary, target: Vector2) -> void:
	var panel: PanelContainer = slot["panel"]
	stop(slot)
	panel.modulate.a = 1.0
	slot["glass"].modulate.a = 1.0
	if Motion.reduced() or not panel.visible:
		panel.position = target
		return
	var tween := ui.create_tween()
	tween.tween_property(panel, "position", target, Tokens.MOTION_FADE).set_trans(Tween.TRANS_QUART).set_ease(Tween.EASE_OUT)
	tween.tween_callback(func(): slot["tween"] = null)
	slot["tween"] = tween

## x from and to: in the world's part of the window while a window is docked (between the identity capsule
## and the window, or from the side margin below the capsule where that strip is narrow), otherwise the
## window's middle (still clear of the identity capsule on a narrow window).
func horizontal_band() -> Vector2:
	var width: float = ui.root.size.x
	var left: float = ui.identity_panel.get_global_rect().end.x + CLEARANCE
	if docked_open():
		var right: float = ui.modal.get_global_rect().position.x - CLEARANCE
		if right - left < MIN_BAND:
			left = Tokens.CHROME_SIDE
		return Vector2(left, maxf(right, left + 80.0))
	var half := minf(width * 0.5 - left, MAX_WIDTH * 0.5)
	return Vector2(width * 0.5 - half, width * 0.5 + half)

func docked_open() -> bool:
	return ui.modal.visible and not ui.expanded

## A window that spans the band under the toasts: an expanded one.
func blocking_panel_open() -> bool:
	return ui.modal.visible and not docked_open()
