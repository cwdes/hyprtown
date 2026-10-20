extends RefCounted
## The council (DECISIONS 189, 192): the owner seats figures who deliberate a question as people in a room: openings at
## the table, research on the web (read-only, with sources), side conversations in small groups, then they reconvene to
## report and debate, and the chair brings a synthesis with its sources that the owner decides on. Everything here is the Agora server's record
## (sidecar/agora_sidecar/council.py): who sits, each session's transcript as it was said, the chair's words, the owner's
## own, the outcome with its dissents, and what it cost. The council never acts: a next action becomes a request only
## when the owner presses Do it, which sends that one line to Genesis as the owner's own words.
##   Content > Live, Ask [QuestionField, Convene], Members > Member_<id> [Remove], Others > Candidate_<id> [Seat],
##             Budget, Sessions > Session_<id>...
##   (a session) Content > About, Hold [Continue, Anyway], Controls [Interject, Send, Reconvene, Extend, Synthesize,
##             EndRound, Stop | Resume], Outcome [Thesis, Evidence, Options, Arguments, Objection, Dissents, Missing,
##             Checks, Actions > Do_<n>], Room [Reading_<id>..., Group_<id>...], Sources, Transcript > Line_<n>...
const Tokens = preload("res://scripts/ui/tokens.gd")
const Kit = preload("res://scripts/ui/kit.gd")
const Records = preload("res://scripts/ui/records.gd")
const RULES := "Put a question or a project to your council. They walk to the table and give their openings; some go and read the web for facts (read-only, every finding with its source); they break into side conversations around their sharpest disagreements; then they reconvene, report and debate, and the chair brings you a synthesis with its evidence, the objection still standing and every dissent by name. Step in at any time, at the table, by a group, here or by text: ask a member, send one to look something up, reconvene, give them more time, or wrap up. The council only advises: it never acts, posts, buys or signs up for anything."
const PHASES := {"convene": "Convening at the table", "research": "Research", "breakouts": "Side conversations",
	"reconvene": "Reconvened", "synthesis": "Synthesis", "opening": "Opening positions", "challenge": "Challenges",
	"rebuttal": "Rebuttals"}
const KINDS := {"question": "your question", "opening": "opening", "findings": "what they found", "breakout": "side conversation",
	"report": "reporting for the group", "challenge": "challenge", "rebuttal": "rebuttal", "reply": "reply",
	"answer": "answering you", "chair": "the chair", "comment": "you", "constraint": "you", "redirect": "you, redirecting",
	"ask_member": "you, asking", "end_round": "you", "synthesize": "you", "research": "you, sending them to read",
	"move": "you, moving them", "reconvene": "you", "extend": "you", "shorten": "you", "continue": "you"}

var ui: CanvasLayer
var report := {}
## The session open on the page ("" for the overview) and the whole of it as the server last sent it.
var open_id := ""
var session := {}
var asking := ""
var saying := ""

func setup(owner_ui: CanvasLayer) -> void:
	ui = owner_ui
	ui.sidecar.received.connect(on_message)

# ---- the overview -------------------------------------------------------------------------------------------------

func show(animate: bool = true) -> void:
	open_id = ""
	from_bell = false
	ui.shell.begin("Council", {"subtitle": "Your council, one speaker at a time", "view": "council", "animate": animate})
	var content: VBoxContainer = ui.content
	if report.is_empty():
		if ui.sidecar.is_ready():
			Kit.paragraph(content, "Waiting for the council's record…", "Callout").name = "Loading"
		else:
			ui.not_connected(content, "The council is kept by %s, which isn't running. Start it to convene it." % Records.HELPER)
		return
	if not report.get("on", false):
		Kit.paragraph(content, "Hyprtown's charter has no council (“Convenes your council”).", "Callout").name = "Off"
		return
	Kit.paragraph(content, RULES, "Caption").name = "Rules"
	var live := brief_of(str(report.get("live", "")))
	if not live.is_empty():
		live_card(content, live)
	else:
		ask_card(content)
	members(content)
	budget(content)
	sessions(content)

func live_card(content: Control, live: Dictionary) -> void:
	var card := Kit.card(content)
	card.get_parent().name = "Live"
	Kit.label(card, "Sitting now", "Subhead")
	Kit.paragraph(card, "“%s”" % live.get("question", ""), "Body", Tokens.PRIMARY)
	Kit.paragraph(card, "%s · %s" % [phase_words(live), names(live.get("members", []), live)], "Caption")
	if live.get("hold") is Dictionary:
		Kit.status_line(card, "Waiting for you: continue, or wrap up anyway.", Tokens.NEEDS_YOU, "Caption")
	Kit.button(card, "Open the session", show_session.bind(str(live.get("id", "")))).name = "OpenLive"

func ask_card(content: Control) -> void:
	var card := Kit.card(content)
	card.get_parent().name = "Ask"
	Kit.label(card, "Convene the council", "Subhead")
	var field := LineEdit.new()
	field.name = "QuestionField"
	field.placeholder_text = "A question, an idea or a project to put to them"
	field.accessibility_name = "The question for the council"
	field.text = asking
	field.editable = ui.sidecar.is_ready()
	field.text_changed.connect(func(text: String): asking = text)
	field.text_submitted.connect(func(_text: String): convene())
	card.add_child(field)
	var line := Kit.row(card, 8)
	var button := Kit.button(line, "Convene", convene, "Primary")
	button.name = "Convene"
	button.size_flags_vertical = Control.SIZE_SHRINK_CENTER  # its own height, not the row's
	var note := Kit.paragraph(line, "Or tell Genesis: “convene the council on …”, here, aloud or by text.", "Caption")
	note.size_flags_horizontal = Control.SIZE_EXPAND_FILL  # the note takes the rest of the row and wraps there
	note.size_flags_vertical = Control.SIZE_SHRINK_CENTER

## Opened from the bell at the round table (scripts/council.gd ring()): once the question is sent, the page closes and
## you sit down in your chair for the members to walk in.
var from_bell := false

func focus_question() -> void:
	var field := ui.content.find_child("QuestionField", true, false) as LineEdit
	if field and field.editable:
		field.grab_focus.call_deferred()

func convene() -> void:
	if asking.strip_edges().length() < 8:
		ui.toast("Put a question of at least a few words to the council.")
		return
	if ui.sidecar.send({"type": "council", "action": "start", "question": asking.strip_edges()}):
		asking = ""
		if from_bell:
			from_bell = false
			ui.close_panel()
			if ui.world != null and ui.world.get("council") != null:
				ui.world.council.sit_owner()
	else:
		ui.toast("Not convened: the Hyprtown server is offline.")

## Who sits on the council (one card each, with Remove), and who could (with Seat).
func members(content: Control) -> void:
	var seated: Array = report.get("roster", [])
	var box := Kit.column(content, 6)
	box.name = "Members"
	Kit.label(box, "At the table (%d of at most %d)" % [seated.size(), int(report.get("most_seated", 6))], "Subhead")
	for member_id in seated:
		member_card(box, member_of(str(member_id)), true)
	var others: Array = report.get("catalogue", []).filter(func(m): return not seated.has(m.get("id", "")))
	if not others.is_empty():
		var more := Kit.column(content, 6)
		more.name = "Others"
		Kit.label(more, "Could sit", "Subhead")
		for member in others:
			member_card(more, member, false)

func member_card(parent: Control, member: Dictionary, seated: bool) -> void:
	if member.is_empty():
		return
	var id := str(member.get("id", ""))
	var card := Kit.card(parent)
	card.get_parent().name = ("Member_" if seated else "Candidate_") + id
	var top := Kit.row(card, 10)
	Kit.avatar(top, {"name": member.get("name", id), "accent": member.get("accent", "8a8f96")}, 30)
	var texts := Kit.column(top, 1)
	texts.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var lived := str(member.get("lived", ""))
	Kit.label(texts, str(member.get("name", id)) + (" (%s)" % lived if lived != "" else ""), "CaptionStrong", Tokens.PRIMARY)
	Kit.paragraph(texts, str(member.get("role", "")), "Caption", Tokens.SECONDARY)
	if member.get("lens", false):
		Kit.chip(texts, "A lens, never voiced as the person", Tokens.INFO).size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
		Kit.paragraph(texts, "A method drawn from public sources, not the person; no connection to this project.", "Caption", Tokens.SECONDARY).name = "LensNote"
	var change := Kit.button(top, "Remove" if seated else "Seat", roster.bind({"remove": id} if seated else {"add": id}))
	change.name = "Remove" if seated else "Seat"
	change.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	var card_text := str(member.get("card", ""))
	if card_text != "":
		Kit.paragraph(card, card_text.trim_prefix(str(member.get("name", "")) + ": "), "Caption")

func roster(change: Dictionary) -> void:
	if not ui.sidecar.send({"type": "council", "action": "roster"}.merged(change)):
		ui.toast("Not changed: the Hyprtown server is offline.")

func budget(content: Control) -> void:
	var caps: Dictionary = report.get("caps", {})
	var models: Dictionary = report.get("models", {})
	Kit.paragraph(content, "Today: %s of %s on the council · about %d minutes, at most %s and %d speeches a session · members on %s, the chair on %s, the synthesis on %s · %s · limits on the Permissions page" % [
		money(report.get("spent_today", 0.0)), money(caps.get("daily_usd", 0.0)), int(caps.get("minutes", 20)),
		money(caps.get("session_usd", 0.0)), int(caps.get("max_speeches", 0)), model_words(str(models.get("members", ""))),
		model_words(str(models.get("chair", ""))), model_words(str(models.get("synthesis", models.get("members", "")))),
		"they may read the web" if report.get("research", false) else "no web reading (Genesis doesn't hold “Lets your council read the web”)"],
		"Caption").name = "Budget"

func sessions(content: Control) -> void:
	var items: Array = report.get("sessions", [])
	if items.is_empty():
		Kit.empty_state(content, "No sessions yet", "Each session you convene is kept here whole: every speech, your words, the thesis and the dissents.").name = "NoSessions"
		return
	var list := Kit.column(content, 6)
	list.name = "Sessions"
	Kit.label(list, "Sessions", "Subhead")
	for item in items:
		var id := str(item.get("id", ""))
		var button := Kit.row_button(list, "Session_" + id, show_session.bind(id), 56)
		var line := Kit.row_content(button)
		var texts := Kit.column(line, 1)
		texts.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		var title := Kit.label(texts, str(item.get("question", "")), "Callout", Tokens.PRIMARY)
		title.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		var caption := Kit.label(texts, "%s · %d speeches · %s · %s" % [names(item.get("members", []), item), int(item.get("speeches", 0)),
			money(item.get("usd", 0.0)), Records.format_time(str(item.get("created_at", "")))], "Caption", Tokens.SECONDARY)
		caption.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		var state := state_of(item)
		Kit.chip(line, state[0], state[1]).size_flags_vertical = Control.SIZE_SHRINK_CENTER
		Kit.disclosure(line, button)
		Kit.click_through(line)

# ---- one session --------------------------------------------------------------------------------------------------

func show_session(session_id: String, animate: bool = true) -> void:
	open_id = session_id
	if str(session.get("id", "")) != session_id:
		session = {}
	ui.sidecar.send({"type": "council", "action": "session", "id": session_id})
	draw(animate)

func draw(animate: bool = true) -> void:
	var brief := brief_of(open_id)
	var record: Dictionary = session if str(session.get("id", "")) == open_id else brief
	ui.shell.begin("The council", {"subtitle": str(record.get("question", "")), "view": "council_session", "animate": animate,
		"back": show})
	var content: VBoxContainer = ui.content
	if record.is_empty():
		Kit.paragraph(content, "This session isn't in the server's records." if ui.sidecar.is_ready()
			else "The Hyprtown server is offline, so this session can't be read now.", "Callout").name = "Missing"
		return
	Kit.paragraph(content, "“%s” · %s · %s" % [record.get("question", ""), names(record.get("members", []), record), phase_words(record)],
		"Caption").name = "About"
	hold(content, record)
	controls(content, record)
	if session.is_empty():
		Kit.paragraph(content, "Loading the transcript…", "Callout").name = "Loading"
		return
	outcome(content, session)
	if str(session.get("status", "")) in ["in_session", "synthesizing"]:
		where_now(content, session)
	sources_list(content, session)
	var list := Kit.column(content, 10)
	list.name = "Transcript"
	Kit.label(list, "As it was said", "Subhead")
	for said in session.get("transcript", []):
		line_row(list, said)

## While it sits: your words (they take the floor next), and Synthesis now, End this round, Dismiss. Paused: Resume.
func controls(content: Control, record: Dictionary) -> void:
	var status := str(record.get("status", ""))
	var id := str(record.get("id", ""))
	if status == "in_session":
		var box := Kit.card(content)
		box.get_parent().name = "Controls"
		var field := LineEdit.new()
		field.name = "Interject"
		field.placeholder_text = "Step in: a constraint, a new direction, or a member's name and a question"
		field.accessibility_name = "Your words to the council"
		field.text = saying
		field.editable = ui.sidecar.is_ready()
		field.text_changed.connect(func(text: String): saying = text)
		field.text_submitted.connect(func(_text: String): interject())
		box.add_child(field)
		var line := Kit.flow(box, 8)
		Kit.button(line, "Say it", interject, "Primary").name = "Send"
		Kit.button(line, "Reconvene now", command.bind("reconvene")).name = "Reconvene"
		Kit.button(line, "5 more minutes", command.bind("extend")).name = "Extend"
		Kit.button(line, "Move on", command.bind("end_round")).name = "EndRound"
		Kit.button(line, "Wrap up", command.bind("synthesize")).name = "Synthesize"
		Kit.button(line, "Dismiss", command.bind("stop")).name = "Stop"
		Kit.paragraph(box, "Say “send Grant to research …”, “move Plato to Grant's group”, a member's name and a question, or a constraint. In the world, what you say by a side conversation goes to that group.", "Caption")
	elif status == "synthesizing":
		Kit.status_line(content, "The chair is writing the synthesis; then each member checks it.", Tokens.INFO, "Caption").name = "Controls"
	elif status == "paused":
		var line := Kit.flow(content, 8)
		line.name = "Controls"
		Kit.paragraph(line, "Paused when the Hyprtown server restarted.", "Caption").size_flags_vertical = Control.SIZE_SHRINK_CENTER
		Kit.button(line, "Resume", command.bind("resume")).name = "Resume"
		Kit.button(line, "Synthesis now", command.bind("synthesize")).name = "Synthesize"
	if id == "":
		return

## A wrap-up asked for before the council had researched or held its side conversations waits on the owner: it says what
## is missing; Continue lets them work, Wrap up anyway gives a provisional outcome that names it.
func hold(content: Control, record: Dictionary) -> void:
	var held: Variant = record.get("hold")
	if not held is Dictionary or str(record.get("status", "")) != "in_session":
		return
	var card := Kit.card(content)
	card.get_parent().name = "Hold"
	Kit.label(card, "Not ready to wrap up", "Subhead")
	for missing in held.get("missing", []):
		var words := str(missing)
		Kit.paragraph(card, "• " + words.left(1).to_upper() + words.substr(1) + ".", "Body")
	var line := Kit.flow(card, 8)
	Kit.button(line, "Continue", command.bind("continue"), "Primary").name = "Continue"
	Kit.button(line, "Wrap up anyway", command.bind("anyway")).name = "Anyway"

## Where everyone is now, from the record: who reads what at the reading spot, and the side conversations.
func where_now(content: Control, record: Dictionary) -> void:
	var research: Array = record.get("research", [])
	var groups: Array = record.get("groups", [])
	if research.is_empty() and groups.is_empty():
		return
	var box := Kit.column(content, 6)
	box.name = "Room"
	var left := str(record.get("phase_until", ""))
	Kit.label(box, str(PHASES.get(str(record.get("phase", "")), "Now")) + (" · until " + Records.format_time(left) if left != "" else ""), "Subhead")
	var states := {"reading": "at the reading spot", "done": "back with findings", "failed": "came back with nothing",
		"stopped": "stopped", "queued": "about to go and read"}
	for task in research:
		var state := str(task.get("state", ""))
		var row := Kit.column(box, 2)
		row.name = "Reading_" + str(task.get("id", ""))
		Kit.label(row, "%s · %s" % [name_in(str(task.get("who", "")), record), states.get(state, state)], "CaptionStrong", Tokens.PRIMARY)
		Kit.paragraph(row, str(task.get("question", "")), "Caption")
		if state == "reading" and str(task.get("doing", "")) != "":
			Kit.status_line(row, str(task.get("doing", "")), Tokens.INFO, "Caption")
	var group_states := {"walking": "walking to their spot", "talking": "talking", "done": "done", "forming": "forming"}
	for group in groups:
		var row := Kit.column(box, 2)
		row.name = "Group_" + str(group.get("id", ""))
		Kit.label(row, "Side conversation: %s" % names(group.get("members", []), record), "CaptionStrong", Tokens.PRIMARY)
		Kit.paragraph(row, "On %s · %s" % [group.get("topic", ""), group_states.get(str(group.get("state", "")), str(group.get("state", "")))], "Caption")

## Every source the members read and kept, with its address and dates: other people's words.
func sources_list(content: Control, record: Dictionary) -> void:
	var evidence: Array = record.get("evidence", [])
	if evidence.is_empty():
		return
	var box := Kit.column(content, 4)
	box.name = "Sources"
	Kit.label(box, "What they read (%d sources)" % evidence.size(), "Subhead")
	Kit.paragraph(box, "Other people's words, found by the members on the open web, read-only. Each quote was checked against the page; read them before you rely on them.", "Caption")
	for item in evidence:
		var line := Kit.column(box, 1)
		line.name = "Source_" + str(item.get("id", ""))
		Kit.paragraph(line, "[%s] %s" % [item.get("id", ""), item.get("claim", "")], "Callout", Tokens.PRIMARY)
		var dated := str(item.get("published", ""))
		Kit.paragraph(line, "%s · %s%s · read %s · found by %s%s" % [item.get("title", item.get("site", "")), item.get("url", ""),
			(" · published " + dated) if dated != "" else "", str(item.get("read_at", "")).left(10), name_in(str(item.get("by", "")), record),
			("" if item.get("quoted", false) else " · its quote wasn't found on the page")], "Caption")

func interject() -> void:
	if saying.strip_edges() == "":
		return
	if ui.sidecar.send({"type": "council", "action": "interject", "id": open_id, "text": saying.strip_edges()}):
		saying = ""
		ui.refresh_view()
	else:
		ui.toast("Not said: the Hyprtown server is offline.")

func command(action: String) -> void:
	if not ui.sidecar.send({"type": "council", "action": action, "id": open_id}):
		ui.toast("Not done: the Hyprtown server is offline.")

func line_row(list: Control, said: Dictionary) -> void:
	var who := str(said.get("from", ""))
	var box := Kit.column(list, 3)
	box.name = "Line_%d" % int(said.get("n", 0))
	var top := Kit.row(box, 8)
	if who != "owner" and who != "chair":
		var member := member_of(who)
		Kit.avatar(top, {"name": name_in(who, session), "accent": session.get("accents", {}).get(who, member.get("accent", "8a8f96"))}, 22)
	Kit.label(top, name_in(who, session), "CaptionStrong", Tokens.PRIMARY).size_flags_vertical = Control.SIZE_SHRINK_CENTER
	var kind := str(said.get("kind", ""))
	var to := str(said.get("to", ""))
	var words: String = KINDS.get(kind, kind)
	if to != "" and kind == "challenge":
		words += " → " + name_in(to, session)
	var place := str(said.get("place", "table"))
	var where := "" if place == "table" else (" · at the reading spot" if place == "reading" else " · side conversation " + place.trim_prefix("g"))
	Kit.label(top, words + where + " · " + Records.format_time(str(said.get("at", ""))), "Caption", Tokens.TERTIARY).size_flags_vertical = Control.SIZE_SHRINK_CENTER
	Kit.paragraph(box, str(said.get("text", "")), "Body", Tokens.PRIMARY if who != "chair" else Tokens.SECONDARY)

## The outcome: the thesis, its strongest arguments, the objection still standing, every dissent by name, each member's
## check, and the next actions with Do it (one request to Genesis each, once).
func outcome(content: Control, record: Dictionary) -> void:
	var result: Variant = record.get("outcome")
	if not result is Dictionary or result.is_empty():
		return
	var card := Kit.card(content)
	card.get_parent().name = "Outcome"
	if str(result.get("type", "")) != "thesis":
		Kit.label(card, "No thesis", "Subhead")
		Kit.paragraph(card, str(result.get("why", "")), "Body")
		for position in result.get("positions", []):
			Kit.paragraph(card, "• %s: %s" % [name_in(str(position.get("member", "")), record), position.get("text", "")], "Body")
		Kit.paragraph(card, "Written by the Hyprtown server from the record.", "Caption")
		return
	Kit.label(card, "A provisional thesis" if result.get("provisional", false) else "The thesis", "Subhead")
	Kit.paragraph(card, str(result.get("thesis", "")), "Body", Tokens.PRIMARY).name = "Thesis"
	var evidence: Array = result.get("evidence", [])
	if not evidence.is_empty():
		var box := Kit.column(card, 4)
		box.name = "Evidence"
		Kit.label(box, "The evidence behind it", "CaptionStrong")
		for point in evidence:
			Kit.paragraph(box, "• %s%s" % [point.get("text", ""), cited(point.get("sources", []))], "Body")
	var options: Array = result.get("options", [])
	if not options.is_empty():
		var box := Kit.column(card, 4)
		box.name = "Options"
		Kit.label(box, "Options, with their numbers", "CaptionStrong")
		for option in options:
			Kit.paragraph(box, "• %s — %s. Risks: %s%s" % [option.get("text", ""), option.get("numbers", ""), option.get("risks", ""),
				cited(option.get("sources", []))], "Body")
	var arguments: Array = result.get("arguments", [])
	if not arguments.is_empty():
		Kit.label(card, "Strongest arguments", "CaptionStrong")
		for argument in arguments:
			Kit.paragraph(card, "• %s: %s" % [name_in(str(argument.get("by", "")), record), argument.get("text", "")], "Body")
	var objection: Dictionary = result.get("objection", {})
	if str(objection.get("text", "")) != "":
		Kit.label(card, "Still standing against it", "CaptionStrong")
		Kit.paragraph(card, "%s: %s" % [name_in(str(objection.get("by", "")), record), objection.get("text", "")], "Body").name = "Objection"
	var dissents: Array = result.get("dissents", [])
	Kit.label(card, "Dissent" if not dissents.is_empty() else "No dissent", "CaptionStrong")
	for dissent in dissents:
		Kit.paragraph(card, "• %s: %s" % [name_in(str(dissent.get("member", "")), record), dissent.get("text", "")], "Body")
	var missing: Array = result.get("missing", [])
	if not missing.is_empty():
		Kit.label(card, "What the council couldn't establish", "CaptionStrong")
		var gaps := Kit.column(card, 2)
		gaps.name = "Missing"
		for item in missing:
			Kit.paragraph(gaps, "• " + str(item), "Body")
	var checks: Array = result.get("checks", [])
	if not checks.is_empty():
		var chips := Kit.flow(card, 6)
		chips.name = "Checks"
		for check in checks:
			var stance := str(check.get("stance", ""))
			Kit.chip(chips, "%s: %s" % [name_in(str(check.get("member", "")), record), stance],
				Tokens.SUCCESS if stance == "agree" else (Tokens.FAILED if stance == "dissent" else Tokens.INFO), str(check.get("text", "")))
	var actions: Array = result.get("actions", [])
	if not actions.is_empty():
		Kit.label(card, "What you could do", "CaptionStrong")
		var list := Kit.column(card, 6)
		list.name = "Actions"
		for action in actions:
			var line := Kit.row(list, 8)
			var words := Kit.paragraph(line, "%d. %s" % [int(action.get("n", 0)), action.get("text", "")], "Body", Tokens.PRIMARY)
			words.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			# Done only when Genesis actually filed something for it; an action only the owner can do has no button
			# (sidecar council.py, DECISIONS 220).
			var asked: Dictionary = action.get("asked") if action.get("asked") is Dictionary else {}
			var state := ""
			if action.get("done") is Dictionary:
				state = "Filed by Genesis"
			elif action.get("owner", false):
				state = "Yours to do"
			elif asked.get("pending", false):
				state = "Asked Genesis…"
			if state != "":
				var said := Kit.label(line, state, "Caption", Tokens.SUCCESS if action.get("done") is Dictionary else Tokens.SECONDARY)
				said.name = "State_%d" % int(action.get("n", 0))
				said.size_flags_vertical = Control.SIZE_SHRINK_CENTER
			else:
				if asked.has("filed"):
					Kit.label(line, "Genesis filed nothing", "Caption", Tokens.SECONDARY).size_flags_vertical = Control.SIZE_SHRINK_CENTER
				Kit.button(line, "Do it", do_it.bind(int(action.get("n", 0)))).name = "Do_%d" % int(action.get("n", 0))
	Kit.paragraph(card, "Written by %s from the session; the council only advises, with options and numbers, never promises or buy/sell advice. Do it sends that line to Genesis as your own request, and the charter decides what it may start%s. %s in all." % [
		model_words(str(result.get("by", ""))), "; because the members read the web, what Genesis files from it waits for your OK" if result.get("tainted", false) else "",
		money(record.get("usd", 0.0))], "Caption")

## " (E1, E3: site, site)": a point's sources, by their ids and sites.
static func cited(sources: Array) -> String:
	if sources.is_empty():
		return " (the members' judgement; no source)"
	var ids := PackedStringArray(sources.map(func(s): return str(s.get("id", ""))))
	var sites := PackedStringArray(sources.map(func(s): return str(s.get("site", "")) if str(s.get("site", "")) != "" else str(s.get("url", ""))))
	return " (%s: %s)" % [", ".join(ids), ", ".join(sites)]

func do_it(n: int) -> void:
	if not ui.sidecar.send({"type": "council", "action": "do", "id": open_id, "n": n}):
		ui.toast("Not sent: the Hyprtown server is offline.")

# ---- following the server -------------------------------------------------------------------------------------------

func on_message(message: Dictionary) -> void:
	match str(message.get("type", "")):
		"council":
			report = message
			if ui.modal.visible and ui.current_view == "council":
				ui.refresh_view()
			elif ui.modal.visible and ui.current_view == "council_session" and open_id != "":
				var brief := brief_of(open_id)
				if not brief.is_empty() and (int(brief.get("lines", 0)) != session.get("transcript", []).size()
						or str(brief.get("status", "")) != str(session.get("status", ""))):
					ui.sidecar.send({"type": "council", "action": "session", "id": open_id})
				elif session.get("outcome") is Dictionary and str(brief.get("outcome_type", "")) != "":
					ui.sidecar.send({"type": "council", "action": "session", "id": open_id})  # a Do it was pressed
		"council_session":
			if str(message.get("id", "")) != open_id:
				return
			session = message
			if ui.modal.visible and ui.current_view == "council_session":
				draw(false)
				if session.get("outcome") is Dictionary and not session.get("seen", false):
					ui.sidecar.send({"type": "council", "action": "seen", "id": open_id})
		"council_note":
			ui.toast(str(message.get("text", "")))

func brief_of(session_id: String) -> Dictionary:
	for item in report.get("sessions", []):
		if str(item.get("id", "")) == session_id:
			return item
	return {}

func member_of(member_id: String) -> Dictionary:
	for member in report.get("catalogue", []):
		if str(member.get("id", "")) == member_id:
			return member
	return {}

# ---- words --------------------------------------------------------------------------------------------------------

func name_in(who: String, record: Dictionary) -> String:
	if who == "owner":
		return "You"
	if who == "chair":
		return "The chair"
	return str(record.get("names", {}).get(who, member_of(who).get("name", who.capitalize())))

func names(ids: Array, record: Dictionary) -> String:
	var shown := PackedStringArray(ids.map(func(id): return name_in(str(id), record)))
	if shown.size() <= 1:
		return "".join(shown)
	return ", ".join(shown.slice(0, shown.size() - 1)) + " and " + shown[shown.size() - 1]

func phase_words(record: Dictionary) -> String:
	match str(record.get("status", "")):
		"in_session":
			if not ui.sidecar.is_ready():
				return "Was sitting (offline)"
			if record.get("hold") is Dictionary:
				return "Waiting for you"
			return "Sitting: " + str(PHASES.get(str(record.get("phase", "")), record.get("phase", ""))).to_lower()
		"synthesizing":
			return "Writing the synthesis"
		"paused":
			return "Paused"
		"closed":
			return "Thesis ready"
	return "Ended without a thesis"

## [words, colour] for where a session stands, from its record only.
func state_of(item: Dictionary) -> Array:
	match str(item.get("status", "")):
		"in_session", "synthesizing":
			return ["Sitting" if ui.sidecar.is_ready() else "Unknown", Tokens.INFO if ui.sidecar.is_ready() else Tokens.OFFLINE]
		"closed":
			return ["Thesis" if item.get("seen", false) else "New thesis", Tokens.SUCCESS]
		"paused":
			return ["Paused", Tokens.OFFLINE]
	return ["Stopped", Tokens.OFFLINE]

static func model_words(model: String) -> String:
	if model == "offline-test":
		return "the offline test model"
	if model == "" or model == "server":
		return "the Hyprtown server"
	var found := RegEx.create_from_string("^claude-([a-z]+)-(\\d+)(?:-(\\d))?(?:-\\d{8})?$").search(model)
	if found == null:
		return model
	var version := found.get_string(2) + ("." + found.get_string(3) if found.get_string(3) != "" else "")
	return "Claude %s %s" % [found.get_string(1).capitalize(), version]

static func money(value: Variant) -> String:
	return "$%.2f" % float(value)
