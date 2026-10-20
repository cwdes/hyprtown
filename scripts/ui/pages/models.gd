extends RefCounted
## The Models section of About, and the same choice on each agent's Profile: which Claude model an agent uses for its
## conversations with you ("Chats") and for what it does on its own ("Background": Genesis' check-ins and triage, one
## agent asking another, sorting mail). It shows only the server's `models` report
## (sidecar/agora_sidecar/models.py, DECISIONS 141); a press is a request, and the buttons show what the server's next
## report says, never the press itself. A model is not a permission: the charter's daily budgets still apply, priced at
## each model's own list price.
##   Models > ModelsIntro, ModelRow_<id> [Chat_<id>, Background_<id>], ModelPrices
const Kit = preload("res://scripts/ui/kit.gd")

var ui: CanvasLayer
var holder: VBoxContainer

func setup(owner_ui: CanvasLayer) -> void:
	ui = owner_ui
	ui.sidecar.models_changed.connect(func(_models: Dictionary): refresh())

## Adds the section to About's column.
func build(parent: Node) -> void:
	holder = Kit.column(parent, 8)
	holder.name = "Models"
	fill()

## The server's report changed while About is open: the section follows, in place.
func refresh() -> void:
	if ui.current_view != "about" or not is_instance_valid(holder):
		return
	for child in holder.get_children():
		holder.remove_child(child)
		child.queue_free()
	fill()

func fill() -> void:
	var heading := Kit.column(holder, 4)
	Kit.label(heading, "Models", "Subhead")
	Kit.paragraph(heading, "Which Claude model each agent uses: Chats for talking with you, Background for what it does on its own (check-ins, one agent asking another, sorting mail). A change applies from its next call; daily budgets are counted at each model's own price.").name = "ModelsIntro"
	var report: Dictionary = ui.sidecar.models
	if not ui.sidecar.is_ready() or report.is_empty():
		Kit.paragraph(holder, "Not connected", "Callout").name = "ModelsOffline"
		return
	for agent in report.get("agents", []):
		agent_rows(holder, ui, report, agent)
	Kit.paragraph(holder, prices_line(report), "Caption").name = "ModelPrices"

## One agent's two choices, as segmented controls (About and the agent's Profile both use this).
static func agent_rows(parent: Node, owner_ui: CanvasLayer, report: Dictionary, agent: Dictionary, titled: bool = true) -> void:
	var box := Kit.column(parent, 4)
	var id := str(agent.get("id", ""))
	box.name = "ModelRow_" + id
	if titled:
		Kit.label(box, str(agent.get("name", id)), "Body")
	var choices: Array = report.get("choices", [])
	for purpose in ["chat", "background"]:
		var row := Kit.flow(box, 8)
		row.add_theme_constant_override("h_separation", 12)
		var current := str(agent.get(purpose, ""))
		var words := "Chats" if purpose == "chat" else "Background"
		if agent.get(purpose + "_default", true):
			words += " (default)"
		Kit.label(row, words, "Callout").size_flags_vertical = Control.SIZE_SHRINK_CENTER
		var ids: Array = choices.map(func(choice): return str(choice.get("id", "")))
		Kit.segmented(row, PackedStringArray(choices.map(func(choice): return str(choice.get("label", "")))),
			ids.find(current), func(index: int): pick(owner_ui, id, purpose, ids[index]),
			PackedStringArray(ids.map(func(model): return "%s_%s_%s" % [purpose.capitalize(), id, model]))).name = "%s_%s" % [purpose.capitalize(), id]

static func pick(owner_ui: CanvasLayer, agent_id: String, purpose: String, model: String) -> void:
	if not owner_ui.sidecar.models_settings(agent_id, purpose, model):
		owner_ui.toast("Not saved: the Hyprtown server is offline.")
	# Until the server answers, the buttons go back to what it last said.
	owner_ui.sidecar.call_deferred("emit_signal", "models_changed", owner_ui.sidecar.models)

## "Opus 5.5 $4 in / $20 out · ..." per million tokens, from the server's price table.
static func prices_line(report: Dictionary) -> String:
	var prices: Dictionary = report.get("prices", {})
	var parts: Array = []
	for choice in report.get("choices", []):
		var price: Dictionary = prices.get(choice.get("id", ""), {})
		if price.is_empty():
			continue
		var text := "%s %s in / %s out" % [choice.get("label", ""), money(price.get("input", 0.0)), money(price.get("output", 0.0))]
		var long: Dictionary = price.get("long", {})
		if not long.is_empty():
			text += " (%s / %s past %dk tokens)" % [money(long.get("input", 0.0)), money(long.get("output", 0.0)), int(long.get("above", 0)) / 1000]
		parts.append(text)
	return "List prices per million tokens: " + " · ".join(parts) + "."

static func money(value: Variant) -> String:
	var usd := float(value)
	return ("$%d" % int(usd)) if usd == floorf(usd) else ("$%.2f" % usd)
