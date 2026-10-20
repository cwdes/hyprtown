extends RefCounted
## "What can I ask you?" beside the E prompt (docs/research/hci_thesis.md move 5): while the prompt says "Talk to
## Builder", a few small chips after it name what you can ask Builder, from its grants (scripts/asks.gd): "What can you
## do?" and one per grant with a question ("Build …"). Clicking one opens its chat with it: a question that only reads
## is sent, one that would write something is put in the box to finish, and nothing else is sent. Nothing shows while
## the charter isn't known (it would be a guess). Built into the prompt's row (scripts/ui/chrome.gd).
##   ContextPrompt > PromptMargin > PromptRow [Keycap, PromptText, AskChips [AskDivider, Ask0..2]]
const Asks = preload("res://scripts/asks.gd")
const Kit = preload("res://scripts/ui/kit.gd")
const Tokens = preload("res://scripts/ui/tokens.gd")
## How many chips at most.
const COUNT := 3

var ui: CanvasLayer
var box: HBoxContainer
## Whose chips show now ("" for none), and what they say.
var contractor := ""
var shown: Array = []

func setup(owner_ui: CanvasLayer, row: HBoxContainer) -> void:
	ui = owner_ui
	box = Kit.row(row, 6)
	box.name = "AskChips"
	box.visible = false
	var divider := Kit.separator(box, true)
	divider.name = "AskDivider"
	divider.custom_minimum_size.y = 18
	divider.size_flags_vertical = Control.SIZE_SHRINK_CENTER

## The prompt now acts on `contractor_id` ("" when it acts on something else): its chips, or none.
func update(contractor_id: String) -> void:
	var wanted: Array = Asks.suggestions(ui.sidecar, contractor_id, COUNT) if contractor_id != "" and Asks.known(ui.sidecar, contractor_id) else []
	if contractor_id == contractor and wanted == shown:
		return
	contractor = contractor_id if not wanted.is_empty() else ""
	shown = wanted
	for child in box.get_children():
		if child.name != "AskDivider":
			box.remove_child(child)
			child.queue_free()
	box.visible = not wanted.is_empty()
	for index in wanted.size():
		var words: String = wanted[index][0]
		var sends: bool = wanted[index][1]
		var chip := Kit.button(box, words, ask.bind(contractor_id, words, sends), "Small")
		chip.name = "Ask%d" % index
		chip.focus_mode = Control.FOCUS_NONE
		chip.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		chip.custom_minimum_size.y = 24
		chip.tooltip_text = ("Asks %s this" if sends else "Opens %s's chat with this to finish; nothing is sent until you send it") % \
			ui.world.contractor_record(contractor_id).get("name", contractor_id)

## The words, in its chat: sent once the conversation has loaded (a question that only reads), or left in the box.
func ask(contractor_id: String, words: String, sends: bool) -> void:
	if not sends:
		ui.chat.drafts[contractor_id] = words.trim_suffix("…").strip_edges(false, true) + " "
		ui.show_contractor(contractor_id)
		return
	ui.show_contractor(contractor_id)
	var tree := ui.get_tree()
	var deadline := Time.get_ticks_msec() + 10000
	while Time.get_ticks_msec() < deadline:
		if ui.chat.contractor == contractor_id and ui.history_loaded and is_instance_valid(ui.chat.input) and ui.chat.input.editable:
			ui.chat.use_suggestion(words, true)
			return
		await tree.process_frame

## The chips' words as they show (tests).
func words() -> PackedStringArray:
	var out := PackedStringArray()
	if box.visible:
		for child in box.get_children():
			if child is Button:
				out.append((child as Button).text)
	return out
