extends RefCounted
## The Board (DECISIONS 201), reached from Work (248): the task board from the Agora server's records
## (sidecar/agora_sidecar/board.py). Work is posted here, claimed and tracked; every conversation between agents, every
## finding and every steer is an entry in one item's log. The list says where each item stands, who has it and how much
## of its envelope it has used; an item opens whole: its goal, what counts as done, its scope and who supervises it, then
## every entry as it was logged (the owner reads them all), each marked when it was written after reading other people's
## words (tainted: a tainted done or finding is a claim, never evidence). Under the log the owner steers, asks, extends or
## stops; a refused action shows the server's own words. Nothing here is made up: while the server is away the board is
## unknown and says so.
##   Content > [NotConnected], Council, Post [PostTitle, PostGoal, PostDoneWhen, PostAssignee, PostScope > Verb_<v>...,
##             PostSend], [PostRefused], [NoItems], Live > Item_<id>..., Ended > Item_<id>...
##   (an item) Content > [Offline], [Refused], About [Goal, DoneWhen, Scope, People, Envelope, Facts], Log > Entry_<id>
##             [Kind, Tainted, Claim, To, Counts, Refs]..., Controls [Words, Steer, Say, Extend, Stop] | Ended
const Tokens = preload("res://scripts/ui/tokens.gd")
const Kit = preload("res://scripts/ui/kit.gd")
const Records = preload("res://scripts/ui/records.gd")
const ChartCard = preload("res://scripts/ui/chart_card.gd")
const RULES := "Every task an agent takes on, and every word agents say to each other about it, is here with its whole log: you can read all of it. A line written after reading other people's words (mail, the web) is marked, and agents treat it as a claim to check, never as evidence. A job's answer is on its page in Work."
const LIVE := ["open", "claimed", "working", "blocked", "claimed_done"]
const STATES := {"open": "Open", "claimed": "Claimed", "working": "Working", "blocked": "Blocked",
	"claimed_done": "Says it's done", "verified": "Verified", "failed": "Failed", "declined": "Declined",
	"stopped": "Stopped"}
const KINDS := {"plan": "Plan", "progress": "Progress", "finding": "Finding", "question": "Question", "answer": "Answer",
	"steer": "Steer", "extend": "Extend", "stop": "Stop", "done": "Done", "failed": "Failed", "blocked": "Blocked",
	"declined": "Declined", "verdict": "Verdict"}
## The scope's verbs (board.py VERBS), in words, for the Post form.
const VERBS := {"report": "Report back", "read_mail": "Read mail", "draft_mail": "Draft mail", "tidy_mail": "Tidy mail",
	"change_world": "Change the world", "analyse_project": "Analyse a project",
	"assign": "Assign", "steer": "Steer", "watch": "Watch"}
const AUTHORS := {"owner": "You", "board": "The board", "grader": "The grader"}
## The taint mark in your view (DECISIONS 248): a fact about where words came from, not an alarm. Agents still treat a
## tainted "done" as a claim (board.py); for you it says what the agent read.
const TAINT_WORDS := "Written after reading other people's words (mail, files or the web). Agents treat what it says as a claim to check, never as evidence; its judge checked the work against your words."
## A progress line that only says a run ended ("Run 1 completed."): shown small, as the log's punctuation.
const RUN_LINE := "^Run \\d+ [a-z ]+\\.?$"

var ui: CanvasLayer
## The item open on the page ("" for the list), and the whole of it as the server last sent it.
var open_id := ""
var item := {}
## The server's words for the last refused action on the open item, and on a post.
var refused := ""
var post_refused := ""
## The owner's unsent words under an item, and the Post form (kept across redraws).
var draft := ""
var post_open := false
var post := {"title": "", "goal": "", "done_when": "", "assignee": "", "verbs": []}
## A post went out: the item the server answers with opens.
var posting := false
## Where ‹ on an item returns to: the page it was opened from (a job's page, Work), else the board's list.
var back_to := Callable()

func setup(owner_ui: CanvasLayer) -> void:
	ui = owner_ui
	ui.sidecar.board_changed.connect(on_board)
	ui.sidecar.received.connect(on_message)

# ---- the list ----------------------------------------------------------------------------------------------------

func show(animate: bool = true) -> void:
	open_id = ""
	var board: Dictionary = ui.sidecar.board
	var items: Array = board.get("items", [])
	var live := items.filter(func(card): return str(card.get("state", "")) in LIVE)
	var ended := items.filter(func(card): return not str(card.get("state", "")) in LIVE)
	var subtitle := "%d under way" % int(board.get("live", live.size())) if not live.is_empty() else "Tasks agents take on"
	ui.shell.begin("Board", {"subtitle": subtitle, "view": "board", "animate": animate, "back": ui.show_work})
	var content: VBoxContainer = ui.content
	council_row(content)
	if board.is_empty() and not ui.sidecar.is_ready():
		ui.not_connected(content, "The task board is kept by %s, which isn't running. Start it to see what agents are working on." % Records.HELPER)
		return
	Kit.paragraph(content, RULES, "Caption").name = "Rules"
	post_card(content)
	if items.is_empty():
		Kit.empty_state(content, "Nothing on the board yet",
			"Post a task above, or ask an agent for something: each request it takes on shows here with its log.").name = "NoItems"
		return
	if not live.is_empty():
		var box := Kit.column(content, 6)
		box.name = "Live"
		Kit.label(box, "Under way", "Subhead")
		for card in live:
			row(box, card)
	if not ended.is_empty():
		var box := Kit.column(content, 6)
		box.name = "Ended"
		Kit.label(box, "Ended", "Subhead")
		for card in ended:
			row(box, card)

## The owner's council (DECISIONS 189): its own page, its own caps.
func council_row(content: Control) -> void:
	var council := Kit.row_button(content, "Council", ui.show_council, 52)
	var line := Kit.row_content(council)
	var words := Kit.label(line, "Your council: put a question or a project to it", "Callout", Tokens.PRIMARY)
	words.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	words.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	words.custom_minimum_size.x = 1.0
	words.clip_text = true
	Kit.disclosure(line, council)
	Kit.click_through(line)

## One item as a single button: its assignee's circle, its title, who has it and its envelope, its state and "›".
func row(list: Control, card: Dictionary) -> void:
	var id := str(card.get("id", ""))
	var button := Kit.row_button(list, "Item_" + id, show_item.bind(id), 76)
	var line := Kit.row_content(button)
	var record: Dictionary = ui.world.contractor_record(str(card.get("assignee", "")))
	if not record.is_empty():
		Kit.avatar(line, record, 28)
	var texts := Kit.column(line, 2)
	texts.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	texts.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	var title := Kit.label(texts, str(card.get("title", "")), "Callout", Tokens.PRIMARY)
	title.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	var who := Kit.label(texts, caption_of(card), "Caption", Tokens.SECONDARY)
	who.name = "Who"
	who.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	# A job's item has no room of its own: its job's limits are its meter (DECISIONS 229, 232), so none is shown.
	var envelope := Kit.label(texts, "" if is_job(card) else envelope_words(card.get("envelope", {})), "Caption", Tokens.TERTIARY)
	envelope.name = "Envelope"
	envelope.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	var chips := Kit.column(line, 4)
	chips.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	var state := state_of(card)
	var state_chip := Kit.chip(chips, state[0], state[1])
	state_chip.name = "State"
	state_chip.size_flags_horizontal = Control.SIZE_SHRINK_END
	if card.get("tainted", false):
		var taint := Kit.chip(chips, "Read outside words", Tokens.INK, TAINT_WORDS)
		taint.name = "Tainted"
		taint.size_flags_horizontal = Control.SIZE_SHRINK_END
	Kit.disclosure(line, button)
	Kit.click_through(line)
	button.accessibility_name = "%s. %s. %s. %s%s. Open" % [card.get("title", ""), state[0], caption_of(card),
		envelope.text, ". Read outside words" if card.get("tainted", false) else ""]

## "The Mason · your request · 4 entries": who has it, whose authority it carries, how long its log is.
func caption_of(card: Dictionary) -> String:
	var parts := PackedStringArray()
	var assignee := str(card.get("assignee", ""))
	parts.append(name_of(assignee) if assignee != "" else "Not claimed yet")
	if str(card.get("authority", "")) == "owner":
		parts.append("your request")
	var count := int(card.get("entries", 0))
	parts.append("%d entr%s" % [count, "y" if count == 1 else "ies"])
	if card.get("private", false):
		parts.append("private")
	if card.get("sample", false):
		parts.append("offline test model")
	return " · ".join(parts)

## [words, colour] for where an item stands, from its record only (unknown while the server is away).
func state_of(card: Dictionary) -> Array:
	var state := str(card.get("state", ""))
	if state in LIVE and not ui.sidecar.is_ready():
		return ["Unknown", Tokens.OFFLINE]
	if state == "blocked" and card.get("envelope", {}).get("paused", false):
		return ["Paused", Tokens.NEEDS_YOU]
	var tone: Color = {"open": Tokens.INFO, "claimed": Tokens.INFO, "working": Tokens.INFO, "blocked": Tokens.NEEDS_YOU,
		"claimed_done": Tokens.NEEDS_YOU, "verified": Tokens.SUCCESS, "failed": Tokens.FAILED}.get(state, Tokens.OFFLINE)
	return [STATES.get(state, state.capitalize()), tone]

## "$0.12 of $0.50 · 14 of 120 min · runs 1 of 3", and "paused" when its envelope ran out.
## Whether a board item is a job's conversation page (its job, not the item, holds the limits).
static func is_job(card: Dictionary) -> bool:
	return str(card.get("job_id", "")) != ""


static func envelope_words(envelope: Dictionary) -> String:
	if envelope.is_empty():
		return ""
	var used: Dictionary = envelope.get("used", {})
	var words := "%s of %s · %d of %d min · runs %d of %d" % [money(used.get("dollars", 0.0)), money(envelope.get("dollars", 0.0)),
		roundi(float(used.get("minutes", 0))), roundi(float(envelope.get("minutes", 0))), int(used.get("runs", 0)), int(envelope.get("runs", 0))]
	if envelope.get("paused", false):
		words += " · paused"
	return words

# ---- posting -----------------------------------------------------------------------------------------------------

## "Post a task", and under it, once pressed, the form: title, goal, done when, who, and what it may do.
func post_card(content: Control) -> void:
	if post_refused != "":
		Kit.status_line(content, "Not posted: " + post_refused, Tokens.FAILED).name = "PostRefused"
	if not post_open:
		var line := Kit.row(content, 8)
		var open_form := Kit.button(line, "Post a task", open_post.bind(true), "Primary")
		open_form.name = "Post"
		open_form.disabled = not ui.sidecar.is_ready()
		return
	var card := Kit.card(content)
	card.get_parent().name = "PostForm"
	Kit.label(card, "Post a task", "Subhead")
	field(card, "PostTitle", "A short title", "title", "The task's title")
	field(card, "PostGoal", "What you want, in your words", "goal", "The task's goal")
	field(card, "PostDoneWhen", "Done when… (optional)", "done_when", "What counts as done")
	var who := Kit.row(card, 8)
	Kit.label(who, "Who", "Body").size_flags_vertical = Control.SIZE_SHRINK_CENTER
	var picker := OptionButton.new()
	picker.name = "PostAssignee"
	picker.accessibility_name = "Who takes it"
	picker.add_item("Open: anyone may claim it")
	picker.set_item_metadata(0, "")
	for record in agents():
		picker.add_item(str(record.get("name", record["id"])))
		picker.set_item_metadata(picker.item_count - 1, str(record["id"]))
		if str(record["id"]) == str(post["assignee"]):
			picker.select(picker.item_count - 1)
	picker.item_selected.connect(func(index: int): post["assignee"] = str(picker.get_item_metadata(index)))
	picker.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	who.add_child(picker)
	Kit.label(card, "It may", "Caption", Tokens.SECONDARY)
	var verbs := Kit.flow(card, 6)
	verbs.name = "PostScope"
	for verb in VERBS:
		var toggle := Kit.button(verbs, VERBS[verb], Callable(), "Small")
		toggle.name = "Verb_" + verb
		toggle.toggle_mode = true
		toggle.button_pressed = (post["verbs"] as Array).has(verb)
		toggle.toggled.connect(func(on: bool):
			var chosen: Array = post["verbs"]
			if on and not chosen.has(verb):
				chosen.append(verb)
			elif not on:
				chosen.erase(verb))
	var line := Kit.row(card, 8)
	var send := Kit.button(line, "Post", send_post, "Primary")
	send.name = "PostSend"
	send.disabled = not ui.sidecar.is_ready()
	Kit.button(line, "Cancel", open_post.bind(false), "Small").name = "PostCancel"
	Kit.paragraph(card, "Posted by you, it carries your authority within what you tick here; anything outside it still asks you.", "Caption")

func open_post(on: bool) -> void:
	post_open = on
	ui.refresh_view()

func field(parent: Control, field_name: String, placeholder: String, key: String, said: String) -> LineEdit:
	var line := LineEdit.new()
	line.name = field_name
	line.placeholder_text = placeholder
	line.accessibility_name = said
	line.text = str(post[key])
	line.editable = ui.sidecar.is_ready()
	line.text_changed.connect(func(text: String): post[key] = text)
	line.text_submitted.connect(func(_text: String): send_post())
	parent.add_child(line)
	return line

## The agents the server knows (the charter's), as the world's records name them.
func agents() -> Array:
	var records: Array = ui.world.contractor_records()
	var known := records.filter(func(record): return not ui.sidecar.charter_record(str(record["id"])).is_empty())
	return known if not known.is_empty() else records

func send_post() -> void:
	var title := str(post["title"]).strip_edges()
	var goal := str(post["goal"]).strip_edges()
	if title.length() < 3 or goal.length() < 8:
		ui.toast("A task needs a title and a goal of a few words.")
		return
	var fields := {"title": title, "goal": goal}
	if str(post["done_when"]).strip_edges() != "":
		fields["done_when"] = str(post["done_when"]).strip_edges()
	if str(post["assignee"]) != "":
		fields["assignee"] = str(post["assignee"])
	if not (post["verbs"] as Array).is_empty():
		fields["scope"] = {"verbs": (post["verbs"] as Array).duplicate()}
	if not ui.sidecar.board_post(fields):
		ui.toast("Not posted: the Hyprtown server is offline.")
		return
	posting = true
	post_refused = ""
	ui.toast("Posting…")

# ---- one item ----------------------------------------------------------------------------------------------------

## Opens an item: asks the server for it whole, and draws it when it comes (or at once, if it already did). `back` is
## where ‹ returns to (a job's page, Work); the board's list by default.
func show_item(item_id: String, animate: bool = true, back: Callable = Callable()) -> void:
	if item_id != open_id:
		refused = ""
		draft = ""
	if item_id != open_id or back.is_valid():
		back_to = back
	open_id = item_id
	if str(item.get("id", "")) != item_id:
		item = {}
	ui.sidecar.board_open(item_id)
	draw(animate)

func draw(animate: bool = true) -> void:
	var brief := brief_of(open_id)
	var whole := item if str(item.get("id", "")) == open_id else {}
	var record: Dictionary = whole if not whole.is_empty() else brief
	var state: Array = state_of(record) if not record.is_empty() else ["", Tokens.OFFLINE]
	ui.shell.begin(str(record.get("title", "A task")), {"subtitle": state[0], "view": "board_item", "animate": animate,
		"back": back_to if back_to.is_valid() else show})
	var content: VBoxContainer = ui.content
	if record.is_empty():
		Kit.paragraph(content, "This task isn't on the server's board any more." if ui.sidecar.is_ready()
			else "The Hyprtown server is offline, so this task can't be read now.", "Callout").name = "Missing"
		return
	if not ui.sidecar.is_ready():
		Kit.status_line(content, "The Hyprtown server is offline: this is what it last said.", Tokens.OFFLINE).name = "Offline"
	if refused != "":
		Kit.status_line(content, "Refused: " + refused, Tokens.FAILED).name = "Refused"
	job_link(content, record)
	about(content, record, whole.get("names", {}))
	if whole.is_empty():
		Kit.paragraph(content, "Loading the log…" if ui.sidecar.is_ready() else
			"The Hyprtown server is offline, so the log can't be read now.", "Callout").name = "Loading"
		return
	var list := Kit.column(content, 12)
	list.name = "Log"
	Kit.label(list, "The log", "Subhead")
	var entries: Array = whole.get("entries", [])
	if entries.is_empty():
		Kit.paragraph(list, "Nothing logged yet.", "Callout").name = "NoEntries"
	for entry in entries:
		entry_row(list, entry, whole.get("names", {}))
	controls(content, record)

## The goal (the poster's words), what counts as done, what it may do, who posted, has and supervises it, its envelope.
func about(content: Control, record: Dictionary, shown_names: Dictionary) -> void:
	var card := Kit.card(content)
	card.get_parent().name = "About"
	var facts := Kit.flow(card)
	facts.name = "Facts"
	var state := state_of(record)
	Kit.chip(facts, state[0], state[1]).name = "State"
	if str(record.get("authority", "")) == "owner":
		Kit.chip(facts, "Your request", Tokens.INK, "Posted from your own words: it carries your authority within its scope.").name = "Yours"
	if record.get("tainted", false):
		Kit.chip(facts, "Read outside words", Tokens.INK, TAINT_WORDS).name = "Tainted"
	if record.get("private", false):
		Kit.chip(facts, "Private", Tokens.INK).name = "Private"
	if record.get("sample", false):
		Kit.chip(facts, "Offline test model", Tokens.OFFLINE).name = "Sample"
	for flag in record.get("flags", []):
		Kit.chip(facts, str(flag.get("kind", flag) if flag is Dictionary else flag).replace("_", " ").capitalize(), Tokens.NEEDS_YOU)
	Kit.paragraph(card, "“%s”" % str(record.get("goal", "")), "Body", Tokens.PRIMARY).name = "Goal"
	if str(record.get("done_when", "")) != "":
		Kit.paragraph(card, "Done when: " + str(record["done_when"]), "Callout").name = "DoneWhen"
	var scope: Dictionary = record.get("scope", {}) if record.get("scope") is Dictionary else {}
	var scope_words := PackedStringArray()
	for verb in scope.get("verbs", []):
		scope_words.append(str(VERBS.get(str(verb), str(verb))).to_lower())
	for key in ["targets", "recipients", "domains"]:
		for value in scope.get(key, []):
			scope_words.append(str(value))
	Kit.paragraph(card, "It may: " + (", ".join(scope_words) if not scope_words.is_empty() else "report back only"), "Callout").name = "Scope"
	var people := PackedStringArray()
	people.append("Posted by " + author(str(record.get("poster", "")), shown_names))
	var assignee := str(record.get("assignee", ""))
	people.append(("Assigned to " + author(assignee, shown_names)) if assignee != "" else "Not claimed yet")
	if str(record.get("supervisor", "")) != "":
		people.append("supervised by " + author(str(record["supervisor"]), shown_names))
	people.append(Records.format_time(str(record.get("created_at", ""))))
	Kit.paragraph(card, " · ".join(people), "Caption").name = "People"
	var envelope: Dictionary = record.get("envelope", {}) if record.get("envelope") is Dictionary else {}
	if not envelope.is_empty() and not is_job(record):
		var words := envelope_words(envelope)
		if envelope.get("extended_by_genesis", false):
			words += " · Genesis extended it once"
		Kit.paragraph(card, words, "Caption", Tokens.SECONDARY).name = "Envelope"

## One entry: who wrote it, its kind, when, to whom, its words, the taint mark, its counts and the records it points at.
func entry_row(list: Control, entry: Dictionary, shown_names: Dictionary) -> void:
	var who := str(entry.get("from", ""))
	var kind := str(entry.get("kind", ""))
	var text := str(entry.get("text", ""))
	if kind == "progress" and RegEx.create_from_string(RUN_LINE).search(text.strip_edges()) != null and (entry.get("refs", []) as Array).size() <= 1 \
			and (entry.get("counts", []) as Array).is_empty():
		# "Run 1 completed.": a line of the log's punctuation, not an entry to read.
		var quiet := Kit.label(list, "%s · %s · %s" % [author(who, shown_names), text.strip_edges().trim_suffix("."),
			Records.format_time(str(entry.get("at", "")))], "Caption", Tokens.TERTIARY)
		quiet.name = "Entry_" + str(entry.get("id", list.get_child_count()))
		return
	var box := Kit.column(list, 4)
	box.name = "Entry_" + str(entry.get("id", list.get_child_count()))
	var top := Kit.flow(box, 8)
	var record: Dictionary = ui.world.contractor_record(who)
	if not record.is_empty():
		Kit.avatar(top, record, 24)
	Kit.label(top, author(who, shown_names), "CaptionStrong", Tokens.PRIMARY).size_flags_vertical = Control.SIZE_SHRINK_CENTER
	var verdict := verdict_of(entry)
	Kit.chip(top, verdict[0] if not verdict.is_empty() else KINDS.get(kind, kind.capitalize()),
		verdict[1] if not verdict.is_empty() else kind_color(kind)).name = "Kind"
	var tainted := bool(entry.get("tainted", false))
	if tainted and kind != "verdict":
		var from_whom := PackedStringArray((entry.get("contributors", []) as Array).map(func(c): return author(str(c), shown_names)))
		Kit.chip(top, "Read outside words", Tokens.INK, "Written after reading other people's words%s. Agents treat it as a claim to check, never as evidence." % (
			(": " + ", ".join(from_whom)) if not from_whom.is_empty() else "")).name = "Tainted"
		# Until its judge has passed the work, a tainted "done" is a claim to check; after, the verdict says it was.
		if (entry.get("claim", false) or kind in ["done", "finding"]) and str(item.get("state", "")) != "verified":
			Kit.chip(top, "Claim, not evidence", Tokens.NEEDS_YOU).name = "Claim"
	if str(entry.get("flag", "")) != "":
		Kit.chip(top, str(entry["flag"]).replace("_", " ").capitalize(), Tokens.NEEDS_YOU).name = "Flag"
	Kit.label(top, Records.format_time(str(entry.get("at", ""))), "Caption", Tokens.TERTIARY).size_flags_vertical = Control.SIZE_SHRINK_CENTER
	var to: Array = entry.get("to", [])
	if not to.is_empty():
		var named := PackedStringArray(to.map(func(id): return "everyone" if str(id) == "all" else author(str(id), shown_names)))
		Kit.label(box, "to " + ", ".join(named), "Caption", Tokens.SECONDARY).name = "To"
	if not verdict.is_empty():
		Kit.paragraph(box, verdict[2], "Body" if verdict[2] != PRIVATE_REASON else "Caption",
			Tokens.PRIMARY if verdict[2] != PRIVATE_REASON else Tokens.SECONDARY).name = "Text"
	else:
		Kit.paragraph(box, text, "Body", Tokens.PRIMARY).name = "Text"
	var counts: Array = entry.get("counts", []) if entry.get("counts") is Array else []
	if not counts.is_empty():
		var chips := Kit.flow(box)
		chips.name = "Counts"
		for count in counts:
			Kit.chip(chips, "%s %s" % [str(snappedf(float(count.get("n", 0)), 0.01)).trim_suffix(".0"), str(count.get("what", ""))], Tokens.INFO)
	var refs: Array = entry.get("refs", [])
	if not refs.is_empty():
		var chips := Kit.flow(box)
		chips.name = "Refs"
		for ref in refs:
			if str(ref).begins_with("ch_"):
				# A chart the entry carries (charts.py, DECISIONS 203): drawn here from its record (chart_card.gd), as
				# the board may have it (a private lane's chart counts only).
				ChartCard.make(box, str(ref), ui.sidecar, 440.0, "board", ui.show_board_item.bind(str(entry.get("item", "")), false))
				continue
			Kit.chip(chips, str(ref), Tokens.INK, "A record it points at: opened, it is checked against the reader's own grants.")

## The judge's verdict in your words: [chip, colour, its reason], or [] for any other entry. A private lane's reason is
## kept in its lane by the board (board.py); the line says so plainly instead of "(the reason stays in its lane)".
const PRIVATE_REASON := "Its reason stays in the project's private lane."

static func verdict_of(entry: Dictionary) -> Array:
	if str(entry.get("kind", "")) != "verdict":
		return []
	var text := str(entry.get("text", "")).strip_edges()
	var head := text.get_slice(":", 0).strip_edges().to_lower()
	var reason := text.substr(text.find(":") + 1).strip_edges() if text.find(":") >= 0 else ""
	if reason == "" or reason.begins_with("(the reason stays"):
		reason = PRIVATE_REASON if reason != "" else ""
	match head:
		"pass", "passed":
			return ["Passed its check", Tokens.SUCCESS, reason if reason != "" else "The work matches what you asked for."]
		"fail", "failed":
			return ["Failed its check", Tokens.FAILED, reason]
		"needs you", "needs_you":
			return ["Needs you", Tokens.NEEDS_YOU, reason]
	return ["Verdict", Tokens.INK, text]

## A job's item is that job's conversation (work model v2): its page, with the answer and what changed, is one click up.
func job_link(content: Control, record: Dictionary) -> void:
	var id := str(record.get("job_id", ""))
	if id == "" or ui.get("work_page") == null or ui.work_page.job_of(id).is_empty():
		return
	if back_to.is_valid() and ui.work_page.job_id == id:
		return  # ‹ already goes back to it
	var go := Kit.button(content, "This is the log of a job: open the job ›", ui.show_job.bind(id, true), "InlineQuiet")
	go.name = "OpenJob"
	go.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN

## A colour per group of kinds: the work (plan, progress), what it found or finished, talk, the supervisor's hand,
## where it stuck, and the grader's verdict.
static func kind_color(kind: String) -> Color:
	match kind:
		"plan", "progress":
			return Tokens.INFO
		"finding", "done":
			return Tokens.SUCCESS
		"question", "answer":
			return Tokens.ACCENT
		"steer", "extend", "stop", "blocked":
			return Tokens.NEEDS_YOU
		"failed":
			return Tokens.FAILED
		"declined":
			return Tokens.OFFLINE
	return Tokens.INK

## Under the log, while the item is live: the owner's words with Steer and Ask, and Extend and Stop.
func controls(content: Control, record: Dictionary) -> void:
	var state := str(record.get("state", ""))
	if not state in LIVE:
		Kit.paragraph(content, "This task has ended: %s." % STATES.get(state, state).to_lower(), "Caption").name = "Ended"
		return
	if not ui.sidecar.is_ready():
		return  # where it stands is unknown while the server is away: nothing to steer
	var box := Kit.card(content)
	box.get_parent().name = "Controls"
	var words := LineEdit.new()
	words.name = "Words"
	words.placeholder_text = "Steer it, or ask a question"
	words.accessibility_name = "Your words on this task"
	words.text = draft
	words.text_changed.connect(func(text: String): draft = text)
	words.text_submitted.connect(func(_text: String): steer())
	box.add_child(words)
	var line := Kit.flow(box, 8)
	var steer_button := Kit.button(line, "Steer", steer, "Primary")
	steer_button.name = "Steer"
	steer_button.tooltip_text = "A new direction for whoever works on it; it goes into the log as yours."
	var ask := Kit.button(line, "Ask", say)
	ask.name = "Say"
	ask.tooltip_text = "A question in the log, to whoever has it."
	var extend := Kit.button(line, "Extend 1.5×", extend_item)
	extend.name = "Extend"
	extend.tooltip_text = "Half as much time, runs and money again."
	var stop := Kit.button(line, "Stop", stop_item, "Destructive")
	stop.name = "Stop"

func steer() -> void:
	var text := draft.strip_edges()
	if text == "":
		ui.toast("Write how to steer it first.")
		return
	if act(ui.sidecar.board_steer(open_id, text), "Steered."):
		draft = ""

func say() -> void:
	var text := draft.strip_edges()
	if text == "":
		ui.toast("Write your question first.")
		return
	var assignee := str(brief_of(open_id).get("assignee", item.get("assignee", "")))
	if act(ui.sidecar.board_say(open_id, text, [assignee] if assignee != "" and assignee != "owner" else [], "question"), "Asked."):
		draft = ""

func extend_item() -> void:
	act(ui.sidecar.board_extend(open_id), "Asked for half as much room again.")

func stop_item() -> void:
	act(ui.sidecar.board_stop(open_id), "Stopping it…")

## A request sent (the next board_item shows what took), or said plainly that it wasn't.
func act(sent: bool, words: String) -> bool:
	if not sent:
		ui.toast("Not sent: the Hyprtown server is offline.")
		return false
	refused = ""
	ui.toast(words)
	return true

# ---- following the server ---------------------------------------------------------------------------------------

func on_board(_board: Dictionary) -> void:
	if not ui.modal.visible:
		return
	if ui.current_view in ["board", "directory"]:  # the directory's status chips follow the board too
		ui.refresh_view()
	elif ui.current_view == "board_item" and open_id != "":
		var brief := brief_of(open_id)
		if brief.is_empty() or not ui.sidecar.is_ready():
			draw(false)
		elif int(brief.get("entries", 0)) != item.get("entries", []).size() or str(brief.get("state", "")) != str(item.get("state", "")) \
				or str(brief.get("updated_at", "")) != str(item.get("updated_at", "")):
			# Something changed: ask for it whole again (the list carries only the last entry).
			ui.sidecar.board_open(open_id)

func on_message(message: Dictionary) -> void:
	match str(message.get("type", "")):
		"board_item":
			var id := str(message.get("id", ""))
			if posting:
				# The server answers a post with the new item: it opens.
				posting = false
				post_open = false
				post = {"title": "", "goal": "", "done_when": "", "assignee": "", "verbs": []}
				open_id = id
				refused = ""
				draft = ""
			if id != open_id:
				return
			item = message
			if ui.modal.visible and ui.current_view in ["board_item", "board"]:
				draw(false)
		"board_entry":
			if str(message.get("item", "")) != open_id or str(item.get("id", "")) != open_id:
				return
			var entry: Dictionary = message.get("entry", {})
			var entries: Array = item.get("entries", [])
			if entries.any(func(e): return str(e.get("id", "")) == str(entry.get("id", ""))):
				return
			entries.append(entry)
			item["entries"] = entries
			if ui.modal.visible and ui.current_view == "board_item":
				draw(false)
		"board_refused":
			var id := str(message.get("id", ""))
			var words := str(message.get("message", "Refused."))
			if posting and (id == "" or id != open_id):
				posting = false
				post_refused = words
				ui.toast("Not posted: " + words)
				if ui.modal.visible and ui.current_view == "board":
					ui.refresh_view()
			elif id == open_id and open_id != "":
				refused = words
				ui.toast("Refused: " + words)
				if ui.modal.visible and ui.current_view == "board_item":
					draw(false)

func brief_of(item_id: String) -> Dictionary:
	for card in ui.sidecar.board.get("items", []):
		if str(card.get("id", "")) == item_id:
			return card
	return {}

# ---- words --------------------------------------------------------------------------------------------------------

## An entry's author or an item's person: the server's own names first ("You", "The board"), then the world's.
func author(who: String, shown_names: Dictionary = {}) -> String:
	if shown_names.has(who):
		return str(shown_names[who])
	if AUTHORS.has(who):
		return AUTHORS[who]
	return name_of(who)

func name_of(contractor_id: String) -> String:
	if AUTHORS.has(contractor_id):
		return AUTHORS[contractor_id]
	return Records.contractor_name(ui.world, contractor_id)

static func money(value: Variant) -> String:
	return "$%.2f" % float(value)
