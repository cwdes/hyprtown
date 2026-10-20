extends RefCounted
## Questions up the org chart, as the Approvals page shows them (sidecar/agora_sidecar/questions.py): a contractor
## asked Genesis during its work, and Genesis brought it to you. Each waiting question is a card with the asker's own
## words, Genesis' note, until when it waits, a button per suggested answer and a field for your own. Answering is a
## request to the server: the card says it is sending and changes only when the server's next report arrives. Under
## them, the last few closed questions and who answered. Owned by approvals.gd.
##   Question_<id> > Asker, QuestionText, WorkingOn, GenesisNote, Deadline, Answers [Answer_0..2], OwnAnswer
##                   [AnswerText, SendAnswer], AnswerSending
##   RecentQuestions > ClosedQuestion_<id>
const Tokens = preload("res://scripts/ui/tokens.gd")
const Kit = preload("res://scripts/ui/kit.gd")
const Records = preload("res://scripts/ui/records.gd")
## Closed questions listed under the waiting ones.
const RECENT := 4
const PHONE := "you (phone)"

var ui: CanvasLayer
## What you typed into a question's answer field, by question id, kept while the page redraws.
var drafts := {}

func setup(owner_ui: CanvasLayer) -> void:
	ui = owner_ui

## Questions waiting for your answer, oldest first. A job's question (its `job_id`, DECISIONS 256) is drawn with its job
## on Work (work.gd asks_card), so it isn't a card of its own here.
func waiting() -> Array:
	var items: Array = ui.sidecar.questions.get("items", [])
	return items.filter(func(q): return q.get("status", "") == "with_you" and str(q.get("job_id", "")) == "")

## The waiting questions' cards; returns how many.
func cards(content: Control) -> int:
	var asked := waiting()
	for q in asked:
		card(content, q)
	for question_id in drafts.keys():
		if not asked.any(func(q): return q.get("id", "") == question_id):
			drafts.erase(question_id)
	return asked.size()

func card(content: Control, q: Dictionary) -> void:
	var question_id: String = str(q.get("id", ""))
	var asker: String = str(q.get("asker", ""))
	var who := Records.contractor_name(ui.world, asker)
	var genesis := Records.contractor_name(ui.world, "genesis")
	var box := Kit.card(content)
	box.get_parent().name = "Question_" + question_id
	var line := Kit.row(box, 8)
	line.name = "Asker"
	var record: Dictionary = ui.world.contractor_record(asker)
	if not record.is_empty():
		Kit.avatar(line, record, 24)
	var said := Kit.label(line, "%s asks, through %s" % [who, genesis], "Caption", Tokens.SECONDARY)
	said.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	said.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	Kit.label(line, Records.format_time(str(q.get("asked_at", ""))), "Caption", Tokens.TERTIARY).size_flags_vertical = Control.SIZE_SHRINK_CENTER
	Kit.label(box, "%s words" % possessive(who), "Caption", Tokens.SECONDARY)
	Kit.paragraph(box, str(q.get("text", "")), "Headline", Tokens.PRIMARY).name = "QuestionText"
	if str(q.get("run_title", "")) != "":
		Kit.paragraph(box, "Working on: " + str(q["run_title"]), "Callout").name = "WorkingOn"
	var triage = q.get("triage")
	var note: String = str(triage.get("note", "")) if triage is Dictionary else ""
	if note != "":
		var said_by := Kit.row(box, 8)
		said_by.name = "GenesisNote"
		var genesis_record: Dictionary = ui.world.contractor_record("genesis")
		if not genesis_record.is_empty():
			Kit.avatar(said_by, genesis_record, 22).size_flags_vertical = Control.SIZE_SHRINK_BEGIN
		var words := Kit.column(said_by, 2)
		words.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		Kit.label(words, "%s note" % possessive(genesis), "Caption", Tokens.SECONDARY)
		Kit.paragraph(words, note, "Callout", Tokens.PRIMARY)
	var until := clock(str(q.get("deadline", "")))
	Kit.paragraph(box, ("Waits until %s; then %s uses its best judgment." % [until, who]) if until != ""
		else "If no one answers in time, %s uses its best judgment." % who, "Caption").name = "Deadline"
	var sending := Kit.label(box, "", "Callout", Tokens.SECONDARY)
	sending.visible = false  # no empty line under the field until there is something to say
	var buttons: Array[Control] = []
	var options: Array = q.get("options", []) if q.get("options") is Array else []
	if not options.is_empty():
		var answers := Kit.flow(box)
		answers.name = "Answers"
		for index in options.size():
			var button := Kit.button(answers, str(options[index]), Callable(), "SmallPrimary" if index == 0 else "Small")
			button.name = "Answer_%d" % index
			buttons.append(button)
	var own := Kit.row(box, 8)
	own.name = "OwnAnswer"
	var field := LineEdit.new()
	field.name = "AnswerText"
	field.placeholder_text = "Or answer in your own words" if not options.is_empty() else "Your answer"
	field.max_length = 600
	field.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	field.accessibility_name = "Your answer to %s" % who
	field.text = drafts.get(question_id, "")
	field.text_changed.connect(func(text: String): drafts[question_id] = text)
	own.add_child(field)
	var send := Kit.button(own, "Send", Callable(), "Small" if not options.is_empty() else "SmallPrimary")
	send.name = "SendAnswer"
	buttons.append(field)
	buttons.append(send)
	sending.name = "AnswerSending"
	box.move_child(sending, box.get_child_count() - 1)
	for index in options.size():
		(buttons[index] as Button).pressed.connect(answer.bind(question_id, index, "", buttons, sending))
	send.pressed.connect(func(): answer(question_id, -1, field.text, buttons, sending))
	field.text_submitted.connect(func(text: String): answer(question_id, -1, text, buttons, sending))

## Everything on the card waits while the answer goes out; nothing claims it arrived.
func answer(question_id: String, option: int, text: String, controls: Array, sending: Label) -> void:
	if option < 0 and text.strip_edges() == "":
		sending.text = "Type an answer first, or pick one of the answers."
		sending.visible = true
		return
	for control in controls:
		if control is Button:
			control.disabled = true
		elif control is LineEdit:
			control.editable = false
	sending.text = "Sending your answer…"
	sending.visible = true
	if ui.sidecar.answer_question(question_id, option, text.strip_edges() if option < 0 else ""):
		drafts.erase(question_id)
		return  # the server's next report redraws the page
	sending.text = "Not sent: the Hyprtown server is offline"
	sending.visible = true
	ui.toast("Not sent: the Hyprtown server is offline.")
	for control in controls:
		if not is_instance_valid(control):
			continue
		if control is Button:
			control.disabled = false
		elif control is LineEdit:
			control.editable = true

## The last few closed questions, and who answered.
func recent(content: Control) -> void:
	var items: Array = ui.sidecar.questions.get("items", [])
	var closed := items.filter(func(q): return q.get("status", "") in ["answered", "expired", "withdrawn"])
	if closed.is_empty():
		return
	closed.reverse()
	var box := Kit.card(content)
	box.get_parent().name = "RecentQuestions"
	Kit.label(box, "Recent questions", "Subhead")
	for q in closed.slice(0, RECENT):
		var row := Kit.column(box, 2)
		row.name = "ClosedQuestion_" + str(q.get("id", ""))
		var who := Records.contractor_name(ui.world, str(q.get("asker", "")))
		Kit.paragraph(row, "%s asked: %s" % [who, str(q.get("text", ""))], "Callout", Tokens.PRIMARY)
		Kit.paragraph(row, outcome(q), "Caption")

## How a question ended, in words.
static func outcome(q: Dictionary) -> String:
	var answered = q.get("answer")
	var words: String = str(answered.get("text", "")) if answered is Dictionary else ""
	var by: String = str(answered.get("by", "")) if answered is Dictionary else ""
	match q.get("status", ""):
		"answered":
			match by:
				"you":
					return "You answered: " + words
				PHONE:
					return "You answered from your phone: " + words
			return "Genesis answered: " + words
		"expired":
			return "No answer in time; it used its best judgment."
		"withdrawn":
			return "Withdrawn (the Hyprtown server restarted)" if q.get("closed_reason", "") == "restart" else "Withdrawn (the task stopped)"
	return "Waiting"

## "Builder's", "Genesis'".
static func possessive(name: String) -> String:
	return name + ("'" if name.ends_with("s") else "'s")

## A server time (UTC ISO-8601) as a local clock, "08:29"; "" if it can't be read.
static func clock(iso: String) -> String:
	if iso.length() < 16:
		return ""
	var bias: int = Time.get_time_zone_from_system().get("bias", 0)
	var at := Time.get_datetime_dict_from_unix_time(Time.get_unix_time_from_datetime_string(iso.left(19)) + bias * 60)
	return "%02d:%02d" % [at["hour"], at["minute"]]
