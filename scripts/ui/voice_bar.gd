extends RefCounted
## The voice bar (DECISIONS 97): one glass capsule above the context prompt that says what push-to-talk is doing,
## only while it is doing it: "Listening" while the microphone is open (its mark moves with the sound it hears),
## "Hearing" while the server transcribes, the words and who they are for during the moment you can cancel or edit
## them, "Nobody heard that" for words said to no one (then gone), "<Agent> is answering" while the server reports
## the reply running, and the spoken words while they play. Nothing shows when nothing is happening. A chat open
## for the agent concerned shows its own states in the composer instead (scripts/ui/chat_view.gd).
##   VoiceBar > VoiceRow [VoiceMark, VoiceText, VoiceCancel, VoiceEdit, VoiceStop]
const Tokens = preload("res://scripts/ui/tokens.gd")
const Kit = preload("res://scripts/ui/kit.gd")
const MicIcon = preload("res://scripts/ui/mic_icon.gd")
const HEIGHT := 40.0
const MAX_WIDTH := 640.0
## Above the context prompt, which sits above the ornament (scripts/ui/chrome.gd).
const BOTTOM := 20.0 + 48.0 + 12.0 + 36.0 + 10.0

var ui: CanvasLayer
var panel: PanelContainer
var glass: ColorRect
var mark: Control
var label: Label
var cancel: Button
var edit: Button
var stop: Button
## After a spoken reply: the chat, where the whole reply is (usability fix 20).
var open_chat: Button
## "Choose microphone": the "?" sheet's picker.
var picker: Button
var use_last: Button

func setup(owner_ui: CanvasLayer, voice: Node) -> void:
	ui = owner_ui
	panel = PanelContainer.new()
	panel.name = "VoiceBar"
	panel.theme_type_variation = "GlassCapsule"
	panel.custom_minimum_size.y = HEIGHT
	panel.mouse_filter = Control.MOUSE_FILTER_STOP
	panel.visible = false
	ui.root.add_child(panel)
	# Over the ornament, moving aside with it while a window is docked (never over the window).
	ui.hud.follow_ornament(panel, BOTTOM)
	var row := Kit.row(panel, 10)
	row.name = "VoiceRow"
	mark = MicIcon.new()
	mark.name = "VoiceMark"
	mark.custom_minimum_size = Vector2(22, 22)
	mark.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	row.add_child(mark)
	label = Kit.label(row, "", "Callout")
	label.name = "VoiceText"
	label.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	label.accessibility_live = AccessibilityServer.LIVE_POLITE
	cancel = small(row, "VoiceCancel", "Cancel", voice.cancel)
	cancel.tooltip_text = "Don't send it · Esc"
	edit = small(row, "VoiceEdit", "Edit", voice.edit_heard)
	edit.tooltip_text = "Put it in the chat to change before sending"
	stop = small(row, "VoiceStop", "Stop", voice.stop_speaking)
	stop.tooltip_text = "Stop speaking · Esc. The whole reply stays in the chat."
	open_chat = small(row, "VoiceOpenChat", "Open the chat", voice.open_reply_chat)
	open_chat.tooltip_text = "The whole reply, in the chat"
	picker = small(row, "VoiceMicPicker", "Choose microphone", voice.open_picker)
	picker.tooltip_text = "Open the ? sheet's microphone picker"
	use_last = small(row, "VoiceUseLast", "Use last working", voice.use_last_working)
	use_last.tooltip_text = "Go back to the microphone that last recorded sound"
	glass = ui.add_glass(panel, HEIGHT * 0.5, "capsule")

func small(row: Control, node_name: String, title: String, action: Callable) -> Button:
	var button := Kit.button(row, title, action, "Small")
	button.name = node_name
	button.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	button.custom_minimum_size.y = 26
	button.focus_mode = Control.FOCUS_NONE
	return button

## `view` is {text, tone, live, level, buttons: [names]}; an empty text hides the bar.
func show_view(view: Dictionary) -> void:
	var text := str(view.get("text", ""))
	var shown: bool = text != "" and not ui.photo_mode
	panel.visible = shown
	glass.visible = shown
	if not shown:
		return
	label.text = text
	panel.tooltip_text = text
	label.add_theme_color_override("font_color", Tokens.resolve(view.get("tone", Tokens.PRIMARY)))
	mark.live = bool(view.get("live", false))
	mark.level = float(view.get("level", 0.0))
	mark.tone = view.get("tone", Tokens.SECONDARY)
	var buttons: Array = view.get("buttons", [])
	cancel.visible = buttons.has("cancel")
	edit.visible = buttons.has("edit")
	stop.visible = buttons.has("stop")
	open_chat.visible = buttons.has("open")
	picker.visible = buttons.has("picker")
	use_last.visible = buttons.has("last")
	if view.has("tooltip"):
		panel.tooltip_text = text + "\nDetails: " + str(view["tooltip"])
	label.custom_minimum_size.x = 0
	var font := label.get_theme_font("font")
	var natural := font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, label.get_theme_font_size("font_size")).x
	# The words give way first (trimmed, whole in the tooltip) where the world beside a docked window is narrow.
	var buttons_width := panel.get_combined_minimum_size().x - label.get_combined_minimum_size().x
	label.custom_minimum_size.x = maxf(80.0, minf(natural + 2.0, minf(MAX_WIDTH, ui.hud.room_beside_window() - buttons_width)))
	# Pinned again rather than reset_size(), which keeps the left edge: the bar stays centred over the ornament.
	ui.hud.follow_ornament(panel, BOTTOM)

func set_level(level: float) -> void:
	if panel.visible:
		mark.level = level
