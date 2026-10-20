extends RefCounted
## Talking with one member of the council alone, in its corner of the council hall (DECISIONS 195): E near it opens
## this page. Each reply is one call to the member's model at low effort with its dossier, today's last turns and your
## words; it holds no tools, nothing it says is carried out, and it costs about a cent, under the chat's own daily caps
## on the Permissions page (sidecar/agora_sidecar/council.py `chat`). A member at the table in a session can't be
## talked to alone until it ends.
##   Content > About, Cost, Log > Turn_<n>..., Composer [Field, Send], Council [OpenCouncil]
const Tokens = preload("res://scripts/ui/tokens.gd")
const Kit = preload("res://scripts/ui/kit.gd")
const Records = preload("res://scripts/ui/records.gd")

var ui: CanvasLayer
## The member whose page is open ("" for none), and the turns said this session, by member.
var open_id := ""
var logs := {}
var saying := ""
var waiting := false

func setup(owner_ui: CanvasLayer) -> void:
	ui = owner_ui
	ui.sidecar.received.connect(on_message)

func show(member_id: String, animate: bool = true) -> void:
	open_id = member_id
	var member := member_of(member_id)
	var display := str(member.get("name", member_id.capitalize()))
	ui.shell.begin(display, {"subtitle": "One-on-one, in the council hall", "view": "member:" + member_id, "animate": animate})
	var content: VBoxContainer = ui.content
	var about := Kit.card(content)
	about.get_parent().name = "About"
	var role := str(member.get("role", ""))
	var lived := str(member.get("lived", ""))
	Kit.paragraph(about, role + (" · " + lived if lived != "" else ""), "Caption")
	if str(member.get("card", "")) != "":
		Kit.paragraph(about, str(member.get("card", "")), "Body", Tokens.PRIMARY)
	if member.get("lens", false):
		Kit.paragraph(about, "A lens, never voiced as the person. A method drawn from public sources, not the person; no connection to this project.", "Caption").name = "LensNote"
	if not ui.sidecar.is_ready():
		ui.not_connected(content, "Talking to a member goes through %s, which isn't running. Start it to talk." % Records.HELPER)
		return
	cost_line(content)
	var log := Kit.card(content)
	log.get_parent().name = "Log"
	var turns: Array = logs.get(member_id, [])
	if turns.is_empty():
		Kit.paragraph(log, "Say something to %s. It answers in its own voice from its dossier; it can't act, look anything up or remember past days." % display, "Caption").name = "Empty"
	for index in turns.size():
		var turn: Dictionary = turns[index]
		var row := Kit.paragraph(log, ("You: " if turn["role"] == "you" else display + ": ") + str(turn["text"]), "Body",
			Tokens.SECONDARY if turn["role"] == "you" else Tokens.PRIMARY)
		row.name = "Turn_%d" % (index + 1)
	if waiting:
		Kit.status_line(log, "%s is answering…" % display, Tokens.INFO, "Caption").name = "Waiting"
	var composer := Kit.card(content)
	composer.get_parent().name = "Composer"
	var field := LineEdit.new()
	field.name = "Field"
	field.placeholder_text = "Your words to " + display
	field.accessibility_name = "Your words to " + display
	field.text = saying
	field.max_length = 600
	field.editable = not waiting and not busy(member_id)
	field.text_changed.connect(func(text: String): saying = text)
	field.text_submitted.connect(func(_text: String): say())
	composer.add_child(field)
	var line := Kit.row(composer, 8)
	var send := Kit.button(line, "Say it", say, "Primary")
	send.name = "Send"
	send.disabled = waiting or busy(member_id)
	if busy(member_id):
		Kit.paragraph(composer, "%s is at the table in a session; talk to it there, or wait for the session to end." % display, "Caption").name = "Busy"
	var council := Kit.row(content, 8)
	council.name = "Council"
	Kit.button(council, "Open the Council page", func(): ui.show_council()).name = "OpenCouncil"

## What a reply costs and what today has cost, from the council report's `chat` figures.
func cost_line(content: Control) -> void:
	var chat: Dictionary = report().get("chat", {})
	var caps: Dictionary = chat.get("caps", {})
	var words := "One reply is one call to %s at low effort with the member's dossier: about a cent." % model_words(str(report().get("models", {}).get("members", "")))
	if not caps.is_empty():
		words += " Today: $%.2f of $%.2f, %d of %d replies (Permissions page)." % [float(chat.get("spent_today", 0.0)),
			float(caps.get("chat_usd", 0.0)), int(chat.get("replies_today", 0)), int(caps.get("chat_replies", 0))]
	Kit.paragraph(content, words, "Caption").name = "Cost"

func say() -> void:
	var text := saying.strip_edges()
	if text == "" or open_id == "" or waiting:
		return
	if ui.sidecar.send({"type": "council", "action": "chat", "member": open_id, "text": text}):
		logs.get_or_add(open_id, []).append({"role": "you", "text": text})
		saying = ""
		waiting = true
		ui.refresh_view()
	else:
		ui.toast("Not said: the Hyprtown server is offline.")

func on_message(message: Dictionary) -> void:
	if str(message.get("type", "")) != "council_chat":
		return
	var member_id := str(message.get("member", ""))
	waiting = false
	if message.get("error", false):
		ui.toast(str(message.get("text", "Not answered.")))
	else:
		logs.get_or_add(member_id, []).append({"role": "member", "text": str(message.get("text", ""))})
	if open_id == member_id and ui.current_view == "member:" + member_id:
		ui.refresh_view()

## Whether the member sits in a session now (its body is at the table, not in its corner).
func busy(member_id: String) -> bool:
	var live := str(report().get("live", ""))
	if live == "":
		return false
	for item in report().get("sessions", []):
		if str(item.get("id", "")) == live and str(item.get("status", "")) in ["in_session", "synthesizing"]:
			return member_id in Array(item.get("members", []))
	return false

func report() -> Dictionary:
	return ui.council_page.report if ui.get("council_page") != null else {}

func member_of(member_id: String) -> Dictionary:
	for item in report().get("catalogue", []):
		if str(item.get("id", "")) == member_id:
			return item
	return {"id": member_id, "name": member_id.capitalize()}

static func model_words(model: String) -> String:
	if model.begins_with("claude-sonnet"):
		return "Sonnet"
	if model.begins_with("claude-haiku"):
		return "Haiku"
	if model.begins_with("claude-opus"):
		return "Opus"
	return model if model != "" else "the member's model"
