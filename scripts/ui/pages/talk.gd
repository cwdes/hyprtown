extends RefCounted
## Talk (DECISIONS 142), once the directory's third tab, now retired for the task board (board.gd, DECISIONS 201): the
## server no longer keeps threads, so this page reads only what a server that still did last said, for links to old
## threads (‹ goes to the board). The threads agents hold with each other, from the Agora server's records
## (sidecar/agora_sidecar/threads.py). The list says who talked, about what, how it ended, how many
## messages and what it cost; a thread opens whole: its summary (marked as written by the model that wrote it), then
## every message as it was logged, with each read the speaker tried and whether its own permissions let it. Nothing here
## is made up: a thread still running says so, and while the server is away the list is what it last said.
##   Content > [Offline], Rules, Today, Threads > Thread_<id>..., Settings [MaxTurns, DailyCap]
##   (a thread) Content > Summary, About, Messages > Message_<n>..., Ended
const Tokens = preload("res://scripts/ui/tokens.gd")
const Kit = preload("res://scripts/ui/kit.gd")
const Records = preload("res://scripts/ui/records.gd")
const RULES := "Agents talk here in the open: every message is logged, and you get a short summary when a thread ends. A message is information, never authority: each agent acts only with its own permissions, so asking another agent never borrows what it may do."
const TURN_CHOICES := [4, 6, 8]
const DAILY_CHOICES := [0.0, 0.5, 1.0, 2.0]
const ENDED := {"done": "Settled", "max_turns": "Reached its turn limit", "loop": "Stopped: repeating itself",
	"budget": "Stopped: the day's budget", "restart": "Stopped by a restart", "no_key": "Stopped: no API key",
	"error": "Stopped on an error"}

var ui: CanvasLayer
## The thread open on the page ("" for the list), and the whole of it as the server last sent it.
var open_id := ""
var thread := {}

func setup(owner_ui: CanvasLayer) -> void:
	ui = owner_ui
	ui.sidecar.threads_changed.connect(on_threads)
	ui.sidecar.received.connect(on_message)

# ---- the list ----------------------------------------------------------------------------------------------------

func show(animate: bool = true) -> void:
	open_id = ""
	var report: Dictionary = ui.sidecar.threads
	var items: Array = report.get("items", [])
	ui.shell.begin("Talk", {"subtitle": "Agents talking to each other", "view": "talk", "animate": animate,
		"back": ui.show_board})
	var content: VBoxContainer = ui.content
	if report.is_empty() and not ui.sidecar.is_ready():
		ui.not_connected(content, "Threads between agents are kept by %s, which isn't running. Start it to read them." % Records.HELPER)
		return
	Kit.paragraph(content, RULES, "Caption").name = "Rules"
	# The owner's council (DECISIONS 189): its own page, its own caps.
	var council := Kit.row_button(content, "Council", ui.show_council, 52)
	var council_line := Kit.row_content(council)
	var council_words := Kit.label(council_line, "Your council: put a question to Plato, Nietzsche, Grant and the rest", "Callout", Tokens.PRIMARY)
	council_words.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	Kit.disclosure(council_line, council)
	Kit.click_through(council_line)
	var caps: Dictionary = report.get("caps", {})
	Kit.paragraph(content, "Today: %s of %s on agents talking · %s" % [money(report.get("spent_today", 0.0)),
		limit(caps.get("daily_usd", 0.0)), model_words(str(report.get("model", "")))], "Callout").name = "Today"
	if items.is_empty():
		Kit.empty_state(content, "No threads yet", "When agents talk to each other (Genesis on its rounds, or one asking another what it knows), each thread shows here.").name = "NoThreads"
	else:
		var list := Kit.column(content, 6)
		list.name = "Threads"
		for item in items:
			row(list, item)
	settings(content, caps)

## One thread as a single button: the speakers' circles, its purpose, who and how it went, and "›".
func row(list: Control, item: Dictionary) -> void:
	var id := str(item.get("id", ""))
	var button := Kit.row_button(list, "Thread_" + id, show_thread.bind(id), 60)
	var line := Kit.row_content(button)
	var faces := Kit.row(line, -8)
	for who in item.get("participants", []):
		var record: Dictionary = ui.world.contractor_record(str(who))
		if not record.is_empty():
			Kit.avatar(faces, record, 26)
	var texts := Kit.column(line, 1)
	texts.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	texts.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	var title := Kit.label(texts, str(item.get("purpose", "")), "Callout", Tokens.PRIMARY)
	title.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	var caption := Kit.label(texts, caption_of(item), "Caption", Tokens.SECONDARY)
	caption.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	var state := state_of(item)
	Kit.chip(line, state[0], state[1]).size_flags_vertical = Control.SIZE_SHRINK_CENTER
	Kit.disclosure(line, button)
	Kit.click_through(line)
	button.accessibility_name = "%s. %s. %s. Open" % [item.get("purpose", ""), caption_of(item), state[0]]

func caption_of(item: Dictionary) -> String:
	var parts := PackedStringArray([names(item.get("participants", []))])
	var turns := int(item.get("turns", 0))
	parts.append("%d message%s" % [turns, "" if turns == 1 else "s"])
	parts.append(money(item.get("usd", 0.0)))
	parts.append(Records.format_time(str(item.get("created_at", ""))))
	if str(item.get("origin", "")) == "round":
		parts.append("on Genesis' round")
	if item.get("sample", false):
		parts.append("offline test model")
	return " · ".join(parts)

## [words, colour] for where a thread stands, from its record only.
func state_of(item: Dictionary) -> Array:
	match str(item.get("status", "")):
		"talking":
			return ["Talking" if ui.sidecar.is_ready() else "Unknown", Tokens.INFO if ui.sidecar.is_ready() else Tokens.OFFLINE]
		"closed":
			return ["Settled", Tokens.SUCCESS]
	var reason := str(item.get("stop_reason", ""))
	return [ENDED.get(reason, "Stopped").trim_prefix("Stopped: "), Tokens.FAILED if reason in ["error", "loop"] else Tokens.OFFLINE]

## The caps on agents talking, as segmented controls. A press is a request; the next report shows what took.
func settings(content: Control, caps: Dictionary) -> void:
	if not ui.sidecar.is_ready() or caps.is_empty():
		return
	var box := Kit.column(content, 8)
	box.name = "Settings"
	Kit.label(box, "Limits", "Subhead")
	var turns := int(caps.get("max_turns", 6))
	var turn_choices: Array = TURN_CHOICES.duplicate()
	if not turn_choices.has(turns):
		turn_choices.append(turns)
		turn_choices.sort()
	var first := Kit.setting(box, "Messages per thread")
	Kit.shrinkable(Kit.segmented(first, PackedStringArray(turn_choices.map(func(n): return str(n))), turn_choices.find(turns),
		func(index: int): send({"caps": {"max_turns": turn_choices[index]}}),
		PackedStringArray(turn_choices.map(func(n): return "Turns%d" % n)))).name = "MaxTurns"
	var daily := float(caps.get("daily_usd", 1.0))
	var daily_choices: Array = DAILY_CHOICES.duplicate()
	if not daily_choices.has(daily):
		daily_choices.append(daily)
		daily_choices.sort()
	var second := Kit.setting(box, "All threads, per day")
	Kit.shrinkable(Kit.segmented(second, PackedStringArray(daily_choices.map(func(usd): return "Off" if usd == 0.0 else money(usd).trim_suffix(".00"))),
		daily_choices.find(daily), func(index: int): send({"caps": {"daily_usd": daily_choices[index]}}),
		PackedStringArray(daily_choices.map(func(usd): return "Daily%d" % roundi(usd * 100.0))))).name = "DailyCap"
	Kit.paragraph(box, "Each agent may also spend at most %s a day talking, and start at most %d threads an hour; the same agents talk at most twice an hour, and a thread that repeats itself is stopped." % [
		money(caps.get("agent_daily_usd", 0.5)), int(caps.get("per_hour", 4))], "Caption")

func send(changes: Dictionary) -> void:
	if not ui.sidecar.talk_settings(changes):
		ui.toast("Not saved: the Hyprtown server is offline.")

# ---- one thread --------------------------------------------------------------------------------------------------

## Opens a thread: asks the server for it whole, and draws it when it comes (or at once, if it already did).
func show_thread(thread_id: String, animate: bool = true) -> void:
	open_id = thread_id
	if str(thread.get("id", "")) != thread_id:
		thread = {}
	ui.sidecar.open_thread(thread_id)
	draw(animate)

func draw(animate: bool = true) -> void:
	var brief := brief_of(open_id)
	var whole := thread if str(thread.get("id", "")) == open_id else {}
	var record: Dictionary = whole if not whole.is_empty() else brief
	ui.shell.begin(str(record.get("purpose", "A thread")), {"subtitle": names(record.get("participants", [])),
		"view": "talk_thread", "animate": animate, "back": show})
	var content: VBoxContainer = ui.content
	if record.is_empty():
		Kit.paragraph(content, "This thread isn't in the server's records any more." if ui.sidecar.is_ready()
			else "The Hyprtown server is offline, so this thread can't be read now.", "Callout").name = "Missing"
		return
	summary(content, record)
	about(content, record)
	if whole.is_empty():
		Kit.paragraph(content, "Loading the messages…" if ui.sidecar.is_ready() else
			"The Hyprtown server is offline, so the messages can't be read now.", "Callout").name = "Loading"
		return
	var list := Kit.column(content, 10)
	list.name = "Messages"
	for said in whole.get("messages", []):
		message_row(list, said, whole.get("names", {}))
	ended(content, whole)

## The summary, when the thread has ended: the model that wrote it is named, or the server's own words.
func summary(content: Control, record: Dictionary) -> void:
	var text := str(record.get("summary", ""))
	if text == "":
		return
	var card := Kit.card(content)
	card.get_parent().name = "Summary"
	Kit.label(card, "Summary", "Subhead")
	Kit.paragraph(card, text, "Body", Tokens.PRIMARY)
	for decision in record.get("decisions", []):
		Kit.paragraph(card, "• " + str(decision), "Body")
	var by := str(record.get("summary_by", ""))
	Kit.paragraph(card, "Written by the Hyprtown server from the record." if by in ["", "server"]
		else "Written by %s from the messages below." % model_words(by), "Caption")

func about(content: Control, record: Dictionary) -> void:
	var words := "Started by %s" % name_of(str(record.get("started_by", "")))
	if str(record.get("origin", "")) == "round":
		words += " on its round"
	words += " · " + Records.format_time(str(record.get("created_at", "")))
	var about_record: Dictionary = record.get("about", {})
	if str(about_record.get("title", "")) != "" and str(about_record.get("kind", "")) == "run":
		words += " · about the task “%s”" % about_record["title"]
	Kit.paragraph(content, words, "Caption").name = "About"

## One message: who said it and when, its words, and each read it tried with whether its own grants let it.
func message_row(list: Control, said: Dictionary, shown_names: Dictionary) -> void:
	var who := str(said.get("from", ""))
	var box := Kit.column(list, 4)
	box.name = "Message_%d" % int(said.get("n", 0))
	var top := Kit.row(box, 8)
	var record: Dictionary = ui.world.contractor_record(who)
	if not record.is_empty():
		Kit.avatar(top, record, 24)
	Kit.label(top, str(shown_names.get(who, name_of(who))), "CaptionStrong", Tokens.PRIMARY).size_flags_vertical = Control.SIZE_SHRINK_CENTER
	var when := Records.format_time(str(said.get("at", "")))
	var cost := float(said.get("usd", 0.0))
	Kit.label(top, when + (" · " + money(cost) if cost >= 0.005 else ""), "Caption", Tokens.TERTIARY).size_flags_vertical = Control.SIZE_SHRINK_CENTER
	Kit.paragraph(box, str(said.get("text", "")), "Body", Tokens.PRIMARY)
	var tools: Array = said.get("tools", [])
	if not tools.is_empty():
		var chips := Kit.flow(box, 6)
		for tool in tools:
			var ok := bool(tool.get("ok", false))
			Kit.chip(chips, ("Read: " if ok else "Refused: ") + str(tool.get("name", "")),
				Tokens.SUCCESS if ok else Tokens.FAILED, str(tool.get("text", "")))
	if said.get("loop", false):
		Kit.status_line(box, "Too like an earlier message: the thread was stopped here.", Tokens.FAILED, "Caption")

func ended(content: Control, record: Dictionary) -> void:
	var status := str(record.get("status", ""))
	var words := ""
	if status == "talking":
		words = "Still talking." if ui.sidecar.is_ready() else "Was talking when the Hyprtown server went away; how it ended is unknown here."
	else:
		words = "%s · %s in all" % [ENDED.get(str(record.get("stop_reason", "")), "Ended"), money(record.get("usd", 0.0))]
	Kit.paragraph(content, words, "Caption").name = "Ended"

# ---- following the server ---------------------------------------------------------------------------------------

func on_threads(_report: Dictionary) -> void:
	if not ui.modal.visible:
		return
	if ui.current_view == "talk":
		ui.refresh_view()
	elif ui.current_view == "talk_thread" and open_id != "":
		# A new message or the end: ask for it whole again (the list carries only the last line).
		var brief := brief_of(open_id)
		if not brief.is_empty() and (int(brief.get("turns", 0)) != thread.get("messages", []).size()
				or str(brief.get("status", "")) != str(thread.get("status", ""))
				or str(brief.get("summary", "")) != str(thread.get("summary", ""))):
			ui.sidecar.open_thread(open_id)

func on_message(message: Dictionary) -> void:
	if str(message.get("type", "")) != "thread" or str(message.get("id", "")) != open_id:
		return
	thread = message
	if ui.modal.visible and ui.current_view == "talk_thread":
		draw(false)

func brief_of(thread_id: String) -> Dictionary:
	for item in ui.sidecar.threads.get("items", []):
		if str(item.get("id", "")) == thread_id:
			return item
	return {}

# ---- words --------------------------------------------------------------------------------------------------------

func name_of(contractor_id: String) -> String:
	return str(ui.world.contractor_record(contractor_id).get("name", contractor_id.capitalize()))

func names(ids: Array) -> String:
	var shown := PackedStringArray(ids.map(func(id): return name_of(str(id))))
	if shown.size() <= 1:
		return "".join(shown)
	return ", ".join(shown.slice(0, shown.size() - 1)) + " and " + shown[shown.size() - 1]

## "Claude Haiku 5.5" for "claude-haiku-5-5"; the id as it is otherwise.
static func model_words(model: String) -> String:
	if model == "offline-test":
		return "the offline test model"
	var found := RegEx.create_from_string("^claude-([a-z]+)-(\\d+)(?:-(\\d))?(?:-\\d{8})?$").search(model)
	if found == null:
		return model
	var version := found.get_string(2) + ("." + found.get_string(3) if found.get_string(3) != "" else "")
	return "Claude %s %s" % [found.get_string(1).capitalize(), version]

static func money(value: Variant) -> String:
	return "$%.2f" % float(value)

static func limit(value: Variant) -> String:
	return "$0 (off)" if float(value) == 0.0 else money(value)
