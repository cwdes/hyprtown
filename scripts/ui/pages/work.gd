extends RefCounted
## Work (DECISIONS 248): the one place to follow what you asked for, from the ornament's Work button or J. It answers
## the owner's three questions in this order, on one page, from the server's records only:
## - Needs you: every decision that waits on you, wherever it was filed: questions up the chart (questions.gd), cards
##   (approvals.gd draws each one, exactly as before), and a job that waits on you without a card (its check asks you).
## - Under way: each live job in a row (who, what, its one status from sidecar jobs.py `status_of`, how long it has run),
##   then the board's live conversations that aren't a job's, and runs that belong to no job.
## - Came back: finished jobs, newest first, each leading with its answer. Attempts at the same request by the same agent
##   within two days fold into the newest (its page lists them); a job's own steps live on its page. What an agent did
##   on its own that belongs to no job ("Done and told you") is listed after.
## A job opens whole on its own page (show_job): where it stands, with the decision when one waits; the answer first,
## then what changed (with Undo and the before-and-after pictures), what's next and the whole outcome one click away;
## your words; how it went (earlier attempts, runs, steps); and its log, its run log and its agent. Folding attempts
## together is presentation only: every attempt is still its own record and opens on its own page.
## What this page puts in front of you, it reports as opened (DECISIONS 256): the list its Needs you cards, questions
## and jobs, a job's page that job with its card and question; their notices then need not be brought (nobody walks
## over to say what you are looking at). It settles nothing: what waits on you still waits and is still counted.
##   Content > [Offline], NeedsYou [Question_<id>..., Approval_<id> [OpenJob | OpenItem, AlreadyEnded]..., Asks_<job>
##             [Why, AnswerText, Actions [SendAnswer, TellAgent, AnswerInLog, OpenJob]]...], UnderWay [Live_<id>...],
##             CameBack [Done_<id>..., Older], [OnTheirOwn > Report_<id>...], More [OpenBoard, OpenDecisions, OpenSince]
##   (a job) Content > [Offline], Status, [Approval_<id> | Reply [AnswerText, Actions [SendAnswer, TellAgent, AnswerInLog]]],
##             [Answer [Lead, Counts, Changed, Next, WholeOutcome, Whole]], Asked,
##             HowItWent [Attempt_<id>..., Run<n>..., Steps], Links [OpenLog, OpenRunLog, TalkTo, GoThere]
const Tokens = preload("res://scripts/ui/tokens.gd")
const Kit = preload("res://scripts/ui/kit.gd")
const Records = preload("res://scripts/ui/records.gd")
const BoardPage = preload("res://scripts/ui/pages/board.gd")
const LIVE := ["proposed", "running", "waiting", "paused"]
## The one status's states (sidecar jobs.py STATUS_STATES) in words and colour; a stuck or failed job "didn't finish".
const STATUS := {"needs_you": ["Needs you", Tokens.NEEDS_YOU], "working": ["Working", Tokens.INFO],
	"checking": ["Being checked", Tokens.INFO], "paused": ["Paused", Tokens.OFFLINE], "queued": ["Queued", Tokens.OFFLINE],
	"done": ["Done", Tokens.SUCCESS], "check_failed": ["Didn't pass its check", Tokens.FAILED],
	"failed": ["Didn't finish", Tokens.FAILED], "stopped": ["Stopped", Tokens.OFFLINE]}
## A run's verdict from the job's one judge (jobs.py) in words and colour.
const VERDICTS := {"done": ["passed its check", Tokens.SUCCESS], "again": ["its check sent it round again", Tokens.OFFLINE],
	"stuck": ["its check found it stuck", Tokens.FAILED], "check_failed": ["failed its check", Tokens.FAILED],
	"needs_you": ["its check asked you", Tokens.NEEDS_YOU], "rejected": ["you said no", Tokens.OFFLINE]}
## Finished requests shown before "Show older".
const SHOWN := 8
## Attempts at one request fold together when they are this close in time (seconds) and their titles this alike.
const ATTEMPT_WINDOW := 172800.0
const ALIKE := 0.7
## Words too small to say two titles name the same request (sidecar away.py STOP_WORDS, which folds the coming-back page
## the same way).
const STOP_WORDS := ["a", "an", "and", "as", "at", "by", "for", "from", "in", "into", "is", "it", "its", "of", "on", "or",
	"my", "our", "the", "this", "that", "to", "up", "with", "your"]
## The lead of an outcome: whole sentences, at most this many characters (more only when the first is longer).
const LEAD_CHARS := 240
const DECISIONS_SHOWN := 12

var ui: CanvasLayer
## The job open on its page ("" on the list).
var job_id := ""
## "Show older" pressed on Came back (kept across redraws).
var older := false
## What you typed as a job's answer, by job id, kept while the page redraws.
var drafts := {}
## The subjects the open page shows ("card:<id>", "question:<id>", "job:<id>"), and the notices already reported for
## them (find id -> true).
var showing: Array[String] = []
var reported := {}

func setup(owner_ui: CanvasLayer) -> void:
	ui = owner_ui
	ui.sidecar.jobs_changed.connect(func(_jobs: Dictionary): follow())
	ui.sidecar.board_changed.connect(func(_board: Dictionary): follow())
	ui.sidecar.run_changed.connect(func(_run: Dictionary): follow_runs())
	ui.sidecar.finds_changed.connect(func(_finds: Dictionary): report_opened())

## A record behind the open page changed: redraw it in place (interface.gd keeps the reader's place).
func follow() -> void:
	if ui.modal.visible and ui.current_view in ["work", "job"]:
		ui.refresh_view()

## A run's snapshot: only the list shows runs outside jobs, and only their state matters.
func follow_runs() -> void:
	if ui.modal.visible and ui.current_view == "work":
		ui.refresh_view()

# ---- the list ----------------------------------------------------------------------------------------------------

## `focus`: a card, question or job to bring into view (a toast's Review, a courier's envelope).
func show(animate: bool = true, focus: String = "") -> void:
	job_id = ""
	showing.clear()
	var connected: bool = ui.sidecar.is_ready()
	var jobs := top_jobs()
	var live := jobs.filter(func(job): return str(job.get("state", "")) in LIVE and status_of(job).get("state", "") != "needs_you")
	var finished := group(jobs.filter(func(job): return not str(job.get("state", "")) in LIVE))
	var waiting := waiting_count()
	ui.shell.begin("Work", {"subtitle": subtitle(waiting, live.size() + other_live().size(), connected, jobs.is_empty()),
		"view": "work", "animate": animate})
	var content: VBoxContainer = ui.content
	if not connected and jobs.is_empty() and ui.sidecar.approvals.get("items", []).is_empty():
		ui.not_connected(content, "Your work is kept by %s, which isn't running. Start it to see what waits for you, what's under way and what came back." % Records.HELPER)
		return
	if not connected:
		Kit.status_line(content, "The Hyprtown server is offline: this is what it last said, and nothing can be decided until it's back.",
			Tokens.OFFLINE).name = "Offline"
	needs_you(content)
	showing.assign(needs_you_subjects())
	report_opened()
	under_way(content, live)
	came_back(content, finished)
	on_their_own(content, jobs)
	more(content)
	if focus != "":
		bring_into_view.call_deferred(focus)

## "1 needs you · 2 under way", or what's true when nothing is.
static func subtitle(waiting: int, working: int, connected: bool, empty: bool) -> String:
	if not connected:
		return "Not connected"
	var parts := PackedStringArray()
	if waiting > 0:
		parts.append("%d need%s you" % [waiting, "s" if waiting == 1 else ""])
	if working > 0:
		parts.append("%d under way" % working)
	if parts.is_empty():
		return "Nothing needs you" if not empty else "Nothing yet"
	return " · ".join(parts)

## Scrolls a card into view once the page is laid out; a job's id opens its page instead.
func bring_into_view(focus: String) -> void:
	if focus.begins_with("jb_") and not job_of(focus).is_empty():
		show_job(focus, false)
		return
	await ui.get_tree().process_frame
	for prefix in ["Approval_", "Question_", "Asks_", "Live_", "Done_"]:
		var card := ui.content.find_child(prefix + focus, true, false) as Control
		if card != null and ui.current_view == "work":
			ui.scroll.ensure_control_visible(card)
			return

## What waits on you, as the Work button counts it: pending cards, questions with you, and jobs that wait on you
## without a card of their own (a card's job is counted once, by its card; a job's question once, by its question).
## Unknown (0) while the server is away.
func waiting_count() -> int:
	if not ui.sidecar.is_ready():
		return 0
	var asked := job_questions()
	return int(ui.sidecar.approvals.get("pending", 0)) + int(ui.sidecar.questions.get("waiting", 0)) \
		+ asking_jobs().filter(func(job): return not asked.has(str(job.get("id", "")))).size()

## Jobs whose question waits for you as a question of its own (questions.py, DECISIONS 256): job id -> question id.
func job_questions() -> Dictionary:
	var out := {}
	for q in ui.sidecar.questions.get("items", []):
		if str(q.get("status", "")) == "with_you" and str(q.get("job_id", "")) != "":
			out[str(q["job_id"])] = str(q.get("id", ""))
	return out

## What Needs you shows: each pending card, each question with you and each job that waits on you.
func needs_you_subjects() -> Array[String]:
	var out: Array[String] = []
	for item in ui.sidecar.approvals.get("items", []):
		if item.get("status") == "pending":
			out.append("card:" + str(item.get("id", "")))
	for q in ui.sidecar.questions.get("items", []):
		if str(q.get("status", "")) == "with_you":
			out.append("question:" + str(q.get("id", "")))
	var asking := asking_jobs()
	asking.append_array(asked_jobs(asking))
	for job in asking:
		out.append("job:" + str(job.get("id", "")))
	return out

## Jobs whose question waits for you (questions.py) that `asking` doesn't list: a step's own job, whose parent is under
## way. Each is drawn as its own asks card, so whatever the Work button counts, Needs you shows. Its record, or one made
## from its question when the server no longer lists the job.
func asked_jobs(asking: Array) -> Array:
	var listed := {}
	for job in asking:
		listed[str(job.get("id", ""))] = true
	var out := []
	for q in ui.sidecar.questions.get("items", []):
		var id := str(q.get("job_id", ""))
		if id == "" or str(q.get("status", "")) != "with_you" or listed.has(id):
			continue
		listed[id] = true
		var job := job_of(id)
		if job.is_empty():
			job = {"id": id, "agent_id": str(q.get("asker", "")), "title": str(q.get("run_title", "")).trim_prefix("“").trim_suffix("”"),
				"state": "waiting", "created_at": str(q.get("asked_at", "")), "status": {"state": "needs_you",
				"why": "its check has a question for you: " + str(q.get("text", "")), "card": ""}}
		out.append(job)
	return out

## The open page's subjects, as opened: once for each notice the server still has open about one of them, naming the
## notices this world knew of (a notice filed after the page drew is brought as usual).
func report_opened() -> void:
	if not ui.modal.visible or ui.current_view not in ["work", "job"] or showing.is_empty() or not ui.sidecar.is_ready():
		return
	var known := {}
	for item in ui.sidecar.finds.get("items", []) + ui.sidecar.finds.get("missed", []):
		var subject := str(item.get("subject", ""))
		var id := str(item.get("id", ""))
		if subject == "" or reported.has(id) or not showing.has(subject) \
				or not str(item.get("status", "")) in ["coming", "waiting", "pending", "missed"]:
			continue
		reported[id] = true
		if not known.has(subject):
			known[subject] = []
		if not known[subject].has(id):
			known[subject].append(id)
	for subject in known:
		ui.sidecar.subject_opened(subject, known[subject])  # only these: one filed since is still brought

## Whether anything is under way: a live job (not one that waits on you), a live conversation or a running run.
func working_count() -> int:
	if not ui.sidecar.is_ready():
		return 0
	var live := top_jobs().filter(func(job): return str(job.get("state", "")) in LIVE and status_of(job).get("state", "") != "needs_you")
	return live.size() + other_live().size()

## The section's heading: its name and, quietly, how many.
func heading(parent: Control, words: String, count: int = -1) -> void:
	if parent.get_index() > 0:
		var gap := Control.new()
		gap.custom_minimum_size.y = 10
		gap.mouse_filter = Control.MOUSE_FILTER_IGNORE
		parent.add_child(gap)
	var line := Kit.row(parent, 8)
	line.name = "Heading"
	Kit.label(line, words, "Subhead")
	if count >= 0:
		Kit.label(line, str(count), "Subhead", Tokens.TERTIARY)

func needs_you(content: Control) -> void:
	var box := Kit.column(content, Tokens.CARD_GAP)
	box.name = "NeedsYou"
	var items: Array = ui.sidecar.approvals.get("items", [])
	var pending := items.filter(func(item): return item.get("status") == "pending")
	var asking := asking_jobs()
	asking.append_array(asked_jobs(asking))
	heading(box, "Needs you", ui.approvals_page.questions.waiting().size() + pending.size() + asking.size())
	var shown: int = ui.approvals_page.questions.cards(box)
	for item in pending:
		ui.approvals_page.approval_card(box, item)
		context_line(box, item)
	for job in asking:
		asks_card(box, job)
	if shown + pending.size() + asking.size() == 0:
		Kit.paragraph(box, "Nothing needs you. When an agent needs your OK or an answer, it comes here, and the agent comes to tell you.",
			"Callout").name = "NothingNeedsYou"

## Under a card, the job or conversation it belongs to, one click away; and a card for more room on a conversation that
## has already ended says so (board.py refuses to extend an ended item; rejecting only clears the card).
func context_line(box: Control, item: Dictionary) -> void:
	var card := box.get_child(box.get_child_count() - 1) as Control
	var column := card.get_child(0) as VBoxContainer if card != null and card.get_child_count() > 0 else null
	if column == null:
		return
	var job := job_of_approval(str(item.get("id", "")))
	var payload: Dictionary = item.get("payload") if item.get("payload") is Dictionary else {}
	if not job.is_empty():
		# The card's title is usually the job's own: then the link need not say it again.
		var shown := column.find_child("Title", false, false) as Label
		var same := shown != null and shown.text.strip_edges().to_lower() == str(job.get("title", "")).strip_edges().to_lower()
		var go := Kit.button(column, "Open its job ›" if same else "The job: %s ›" % str(job.get("title", "")).left(60),
			show_job.bind(str(job["id"]), true), "InlineQuiet")
		go.name = "OpenJob"
		go.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
		column.move_child(go, 1)
	elif str(payload.get("item_id", "")) != "":
		var brief: Dictionary = ui.board_page.brief_of(str(payload["item_id"]))
		if brief.is_empty():
			return
		var go := Kit.button(column, "About: %s ›" % str(brief.get("title", "")).left(60),
			ui.board_page.show_item.bind(str(brief["id"]), true, show.bind(true, str(item.get("id", "")))), "InlineQuiet")
		go.name = "OpenItem"
		go.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
		column.move_child(go, 1)
		if not str(brief.get("state", "")) in BoardPage.LIVE:
			var ended := Kit.status_line(column, "This conversation has already ended (%s): the server refuses more room for it now. Reject clears the card." %
				str(BoardPage.STATES.get(str(brief.get("state", "")), brief.get("state", ""))).to_lower(), Tokens.OFFLINE)
			ended.name = "AlreadyEnded"
			column.move_child(ended, 2)

## A job that waits on you without a card (its check has a question, or it ran out of room): what it asks and the two
## ways to answer: in its log, or by telling its agent.
func asks_card(parent: Control, job: Dictionary) -> void:
	var id := str(job.get("id", ""))
	var agent := str(job.get("agent_id", ""))
	var card := Kit.card(parent)
	card.get_parent().name = "Asks_" + id
	var top := Kit.row(card, 8)
	var record: Dictionary = ui.world.contractor_record(agent)
	if not record.is_empty():
		Kit.avatar(top, record, 24)
	var who := Kit.label(top, "%s · %s" % [name_of(agent), Records.format_time(str(job.get("created_at", "")))], "Caption", Tokens.SECONDARY)
	who.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	who.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	Kit.chip(top, "Needs you", Tokens.NEEDS_YOU)
	Kit.paragraph(card, str(job.get("title", "")), "Headline", Tokens.PRIMARY).name = "Title"
	var said := status_of(job)
	Kit.status_line(card, upper_first(str(said.get("why", ""))), Tokens.NEEDS_YOU, "Body", Tokens.PRIMARY).name = "Why"
	answer_box(card, job)
	Kit.button(card.find_child("Actions", false, false), "Open the job", show_job.bind(id, true), "Small").name = "OpenJob"

## Your answer to a job's question, right here: it goes into the job's log as your answer (board.py `say`), which is what
## the job waits for (jobs.py `answer_for`); or tell its agent in chat. The card stays until the server's update says
## the job goes on.
func answer_box(card: Control, job: Dictionary) -> void:
	var id := str(job.get("id", ""))
	var agent := str(job.get("agent_id", ""))
	var item := item_of_job(id)
	if not item.is_empty() and ui.sidecar.is_ready():
		var words := LineEdit.new()
		words.name = "AnswerText"
		words.placeholder_text = "Your answer to %s" % name_of(agent)
		words.accessibility_name = "Your answer"
		words.text = str(drafts.get(id, ""))
		words.text_changed.connect(func(text: String): drafts[id] = text)
		words.text_submitted.connect(func(_text: String): send_answer(id, str(item["id"]), agent))
		card.add_child(words)
	var row := Kit.flow(card, 8)
	row.name = "Actions"
	if not item.is_empty() and ui.sidecar.is_ready():
		Kit.button(row, "Send answer", send_answer.bind(id, str(item["id"]), agent), "Primary").name = "SendAnswer"
	Kit.button(row, "Tell %s" % name_of(agent), ui.show_contractor.bind(agent, "chat"), "Small").name = "TellAgent"
	if not item.is_empty():
		Kit.button(row, "Its log", ui.board_page.show_item.bind(str(item["id"]), true, show_job.bind(id, true)), "Small").name = "AnswerInLog"

func send_answer(id: String, item_id: String, agent: String) -> void:
	var text := str(drafts.get(id, "")).strip_edges()
	if text == "":
		ui.toast("Write your answer first.")
		return
	if not ui.sidecar.board_say(item_id, text, [agent], "answer"):
		ui.toast("Not sent: the Hyprtown server is offline.")
		return
	drafts.erase(id)
	ui.toast("Answer sent to %s: the job goes on with it." % name_of(agent))

func under_way(content: Control, live: Array) -> void:
	var others := other_live()
	var box := Kit.column(content, 6)
	box.name = "UnderWay"
	heading(box, "Under way", live.size() + others.size())
	if live.is_empty() and others.is_empty():
		Kit.paragraph(box, "Nothing is under way." if ui.sidecar.is_ready() else "Unknown while the Hyprtown server is offline.",
			"Callout").name = "NothingUnderWay"
		return
	for job in live:
		live_row(box, job)
	for other in others:
		if other.has("item"):
			item_row(box, other["item"])
		else:
			run_row(box, other["run"])

## A live job: who, what, its status in the server's words, and how long its run has gone on.
func live_row(list: Control, job: Dictionary) -> void:
	var id := str(job.get("id", ""))
	var said := status_of(job)
	var why := str(said.get("why", job.get("line", "")))
	if job.get("private", false) and str(said.get("state", "")) != "needs_you":
		why = ""  # a private lane's line stays on its page
	var button := job_row(list, "Live_" + id, job, why if why != "" else str(job.get("line", "")), state_words(job))
	var runs: Array = job.get("runs", [])
	var current: Dictionary = runs.back() if not runs.is_empty() else {}
	if str(job.get("state", "")) == "running" and str(current.get("status", "")) == "running" and str(current.get("started_at", "")) != "":
		var chips := button.find_child("Chips", true, false)
		if chips != null:
			ui.jobs_page.elapsed_label(chips, str(current["started_at"]))
			(chips.get_child(chips.get_child_count() - 1) as Control).size_flags_horizontal = Control.SIZE_SHRINK_END

## A live conversation on the board that is no job's (agents talking, a task you posted): it opens in the board.
func item_row(list: Control, card: Dictionary) -> void:
	var id := str(card.get("id", ""))
	var button := Kit.row_button(list, "Live_" + id, ui.board_page.show_item.bind(id, true, show), 72)
	var line := Kit.row_content(button)
	var record: Dictionary = ui.world.contractor_record(str(card.get("assignee", "")))
	if not record.is_empty():
		Kit.avatar(line, record, 28)
	var texts := Kit.column(line, 2)
	texts.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	texts.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	one_line(texts, str(card.get("title", "")), "Callout", Tokens.PRIMARY)
	one_line(texts, "A conversation on the board · " + ui.board_page.caption_of(card), "Caption", Tokens.SECONDARY).name = "Why"
	var state: Array = ui.board_page.state_of(card)
	Kit.chip(line, state[0], state[1]).size_flags_vertical = Control.SIZE_SHRINK_CENTER
	Kit.disclosure(line, button)
	Kit.click_through(line)
	button.accessibility_name = "%s. %s. Open" % [card.get("title", ""), state[0]]

## A run that belongs to no job (a sample run, older work): it opens on its agent's Work tab.
func run_row(list: Control, run: Dictionary) -> void:
	var agent := str(run.get("contractor_id", ""))
	var button := Kit.row_button(list, "Live_" + str(run.get("id", "")), ui.show_contractor.bind(agent, "work"), 64)
	var line := Kit.row_content(button)
	var record: Dictionary = ui.world.contractor_record(agent)
	if not record.is_empty():
		Kit.avatar(line, record, 28)
	var texts := Kit.column(line, 2)
	texts.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	texts.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	one_line(texts, str(run.get("title", "A run")), "Callout", Tokens.PRIMARY)
	one_line(texts, "%s · %s" % [name_of(agent), "a sample run (offline test model)" if run.get("sample", false) else "a run"],
		"Caption", Tokens.SECONDARY)
	Kit.chip(line, "Working", Tokens.INFO).size_flags_vertical = Control.SIZE_SHRINK_CENTER
	Kit.disclosure(line, button)
	Kit.click_through(line)

func came_back(content: Control, finished: Array) -> void:
	var box := Kit.column(content, 6)
	box.name = "CameBack"
	heading(box, "Came back", finished.size())
	if finished.is_empty():
		Kit.paragraph(box, "Nothing has come back yet. Ask an agent for something in your own words: it works until it has an answer, then brings it to you.",
			"Callout").name = "NothingCameBack"
		return
	var unread := unread_reports()
	var shown := finished if older else finished.slice(0, SHOWN)
	for group_of in shown:
		var job: Dictionary = group_of["head"]
		var earlier: Array = group_of["earlier"]
		var row := job_row(box, "Done_" + str(job.get("id", "")), job, lead_of(job), state_words(job), earlier.size(),
			reports_of(job).any(func(report): return unread.has(str(report.get("id", "")))))
		row.tooltip_text = lead_of(job, 600)
	if finished.size() > SHOWN:
		var toggle := Kit.button(box, "Show fewer" if older else "Show %d older" % (finished.size() - SHOWN), Callable(), "InlineQuiet")
		toggle.name = "Older"
		toggle.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
		toggle.pressed.connect(func():
			older = not older
			ui.refresh_view())

## One job as a whole-row button that opens its page: its agent, title, a line (its status, or its answer), its state
## and, for a request tried more than once, how many earlier attempts fold into it.
func job_row(list: Control, row_name: String, job: Dictionary, words: String, state: Array, earlier: int = 0, fresh: bool = false) -> Button:
	var id := str(job.get("id", ""))
	var agent := str(job.get("agent_id", ""))
	var button := Kit.row_button(list, row_name, show_job.bind(id, true), 80)
	var line := Kit.row_content(button)
	var record: Dictionary = ui.world.contractor_record(agent)
	if not record.is_empty():
		Kit.avatar(line, record, 28)
	var texts := Kit.column(line, 2)
	texts.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	texts.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	one_line(texts, str(job.get("title", "")), "Callout", Tokens.PRIMARY).name = "Title"
	one_line(texts, words, "Caption", Tokens.SECONDARY).name = "Why"
	var who := PackedStringArray([name_of(agent), Records.format_time(str(job.get("finished_at", job.get("created_at", ""))
		if not str(job.get("state", "")) in LIVE else job.get("created_at", "")))])
	if earlier > 0:
		who.append("%d earlier attempt%s" % [earlier, "" if earlier == 1 else "s"])
	if job.get("sample", false):
		who.append("offline test model")
	one_line(texts, " · ".join(who), "Caption", Tokens.TERTIARY).name = "Who"
	var chips := Kit.column(line, 4)
	chips.name = "Chips"
	chips.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	var chip := Kit.chip(chips, state[0], state[1])
	chip.name = "State"
	chip.size_flags_horizontal = Control.SIZE_SHRINK_END
	if fresh:
		var new_chip := Kit.chip(chips, "New", Tokens.INFO)
		new_chip.name = "New"
		new_chip.size_flags_horizontal = Control.SIZE_SHRINK_END
	Kit.disclosure(line, button)
	Kit.click_through(line)
	button.accessibility_name = "%s. %s. %s. Open" % [job.get("title", ""), state[0], words]
	return button

## A single line that ends in "…" where it doesn't fit.
func one_line(parent: Control, text: String, style: String, tone: Color) -> Label:
	var label := Kit.label(parent, text.replace("\n", " "), style, tone)
	label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	label.clip_text = true
	return label

## Done and told you (charter v2's reports, DECISIONS 140) that belong to no job above: the newest, Mark as seen, and a
## change merged on its own with its pictures and Undo (approvals.gd changed_on_its_own()).
func on_their_own(content: Control, jobs: Array) -> void:
	var linked := {}
	for job in jobs:
		for report in reports_of(job):
			linked[str(report.get("id", ""))] = true
	var items: Array = ui.sidecar.reports.get("items", []).filter(func(item): return not linked.has(str(item.get("id", ""))))
	if items.is_empty():
		return
	var card := Kit.card(content, "Surface")
	card.get_parent().name = "OnTheirOwn"
	var top := Kit.row(card, 8)
	Kit.label(top, "Done and told you", "Subhead").size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var unread := items.filter(func(item): return not item.get("read", false))
	if not unread.is_empty():
		Kit.button(top, "Mark as seen", func(): ui.sidecar.reports_read(unread.map(func(item): return str(item["id"]))), "Small").name = "MarkSeen"
	Kit.paragraph(card, "You set these to Do and tell me, so they went ahead and told you.", "Caption")
	for item in items.slice(0, 5):
		var line := Kit.row(card, 8)
		line.name = "Report_" + str(item.get("id", ""))
		var record: Dictionary = ui.world.contractor_record(str(item.get("contractor_id", "")))
		if not record.is_empty():
			Kit.avatar(line, record, 24)
		var words := Kit.column(line, 1)
		words.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		Kit.paragraph(words, str(item.get("text", "")), "Body", Tokens.PRIMARY)
		Kit.label(words, Records.format_time(str(item.get("at", ""))), "Caption", Tokens.SECONDARY)
		ui.approvals_page.changed_on_its_own(words, item)
		if not item.get("read", false):
			Kit.chip(line, "New", Tokens.INFO).size_flags_vertical = Control.SIZE_SHRINK_CENTER

## The rest, one click away: the whole board, your past decisions, and Since you left.
func more(content: Control) -> void:
	var box := Kit.column(content, 6)
	box.name = "More"
	Kit.separator(box)
	var board: Dictionary = ui.sidecar.board
	var entries := more_row(box, "OpenBoard", "The board", "Every task and conversation, with its whole log; post a task",
		ui.show_board)
	if not board.is_empty():
		entries.text = "%d items" % (board.get("items", []) as Array).size()
	var decided: Array = ui.sidecar.approvals.get("items", []).filter(func(item): return item.get("status") != "pending")
	more_row(box, "OpenDecisions", "Your decisions", "What you approved and rejected, and the questions you answered",
		show_decisions).text = "%d" % decided.size() if not decided.is_empty() else ""
	more_row(box, "OpenSince", "Since you left", "What happened while you were away, as Genesis tells it", ui.show_since).text = ""

## A quiet whole-row link with a title, a line about it and a count; returns the count's label.
func more_row(parent: Control, row_name: String, title: String, about: String, action: Callable) -> Label:
	var button := Kit.row_button(parent, row_name, action, 56)
	var line := Kit.row_content(button)
	var texts := Kit.column(line, 1)
	texts.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	texts.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	Kit.label(texts, title, "Callout", Tokens.PRIMARY)
	one_line(texts, about, "Caption", Tokens.SECONDARY)
	var count := Kit.label(line, "", "Caption", Tokens.TERTIARY)
	count.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	Kit.disclosure(line, button)
	Kit.click_through(line)
	button.accessibility_name = "%s. %s. Open" % [title, about]
	return count

## Your decisions: the questions you answered and the cards you decided, newest first (‹ back to Work).
func show_decisions(animate: bool = true) -> void:
	ui.shell.begin("Your decisions", {"subtitle": "What you approved, rejected and answered", "view": "decisions",
		"animate": animate, "back": show})
	var decided: Array = ui.sidecar.approvals.get("items", []).filter(func(item): return item.get("status") != "pending")
	ui.approvals_page.questions.recent(ui.content)
	if decided.is_empty():
		Kit.empty_state(ui.content, "No decisions yet", "Each card you approve or reject is listed here, with what came of it.").name = "NoDecisions"
		return
	ui.approvals_page.recent_decisions(ui.content, decided.slice(0, DECISIONS_SHOWN))

# ---- one job -----------------------------------------------------------------------------------------------------

func show_job(id: String, animate: bool = true) -> void:
	job_id = id
	showing.clear()
	var job := job_of(id)
	var title := str(job.get("title", "A job"))
	var state := state_words(job) if not job.is_empty() else ["", Tokens.OFFLINE]
	var agent := str(job.get("agent_id", ""))
	ui.shell.begin(title, {"subtitle": "%s · %s" % [name_of(agent), state[0]] if not job.is_empty() else "", "view": "job",
		"animate": animate, "back": show})
	var content: VBoxContainer = ui.content
	if job.is_empty():
		Kit.paragraph(content, "This job isn't among the server's recent jobs any more." if ui.sidecar.is_ready()
			else "The Hyprtown server is offline, so this job can't be read now.", "Callout").name = "Missing"
		return
	if not ui.sidecar.is_ready():
		Kit.status_line(content, "The Hyprtown server is offline: this is what it last said.", Tokens.OFFLINE).name = "Offline"
	status_card(content, job)
	decision(content, job)
	showing.assign(["job:" + id])
	for card in ["card", "approval_id", "step_approval_id"]:
		var ref := str(status_of(job).get("card", "")) if card == "card" else str(job.get(card, ""))
		if ref != "":
			showing.append("card:" + ref)
	if job_questions().has(id):
		showing.append("question:" + str(job_questions()[id]))
	report_opened()
	answer(content, job)
	asked(content, job)
	how_it_went(content, job)
	links(content, job)
	# Opening the job is seeing what its agent told you about it.
	var unread := reports_of(job).filter(func(report): return not report.get("read", false))
	if not unread.is_empty() and ui.sidecar.is_ready():
		ui.sidecar.reports_read(unread.map(func(report): return str(report["id"])))

## Where it stands: the state, why in the server's words, what clears it, and while it runs, how long and Stop.
func status_card(content: Control, job: Dictionary) -> void:
	var said := status_of(job)
	var state := state_words(job)
	var card := Kit.card(content)
	card.get_parent().name = "Status"
	var top := Kit.row(card, 8)
	Kit.chip(top, state[0], state[1]).name = "State"
	if job.get("after_reading", false):
		Kit.chip(top, "Read outside words", Tokens.INK,
			"Proposed after reading other people's words (mail, files or the web): its goal was checked against yours.").name = "AfterReading"
	if job.get("sample", false):
		Kit.chip(top, "Offline test model", Tokens.OFFLINE).name = "Sample"
	Kit.spacer(top)
	var runs: Array = job.get("runs", [])
	var current: Dictionary = runs.back() if not runs.is_empty() else {}
	if str(job.get("state", "")) == "running" and str(current.get("status", "")) == "running" and str(current.get("started_at", "")) != "":
		ui.jobs_page.elapsed_label(top, str(current["started_at"]))
	var why := str(said.get("why", "")).strip_edges()
	match str(said.get("state", "")):
		"done":
			why = "Checked against what you asked." if why == "done and checked" else ""
		"failed", "check_failed", "stopped":
			why = failure_of(job)
	if why.to_lower() == state[0].to_lower():
		why = ""
	if why != "":
		Kit.paragraph(card, upper_first(why), "Body", Tokens.PRIMARY).name = "Why"
	if str(said.get("clears", "")) != "" and str(said.get("state", "")) in ["paused", "queued", "checking"]:
		Kit.paragraph(card, "To go on: " + str(said["clears"]) + ".", "Caption").name = "Clears"
	var limits: Dictionary = job.get("limits", {}) if job.get("limits") is Dictionary else {}
	var facts := PackedStringArray()
	var most := int(limits.get("runs", 0))
	if runs.is_empty() and most > 0:
		facts.append("Up to %d run%s" % [most, "" if most == 1 else "s"])
	elif not runs.is_empty():
		facts.append("Run %d of at most %d" % [maxi(runs.size(), 1) if str(job.get("state", "")) in LIVE else runs.size(), most])
	if float(job.get("usd", 0.0)) >= 0.01:
		facts.append("$%.2f in checks" % float(job["usd"]))
	var model := str(current.get("model", ""))
	if model != "":
		facts.append("Claude Code · " + model.capitalize())
	if job.get("trigger") is Dictionary:
		facts.append("started on its own by a standing trigger")
	if not facts.is_empty():
		Kit.paragraph(card, " · ".join(facts), "Caption", Tokens.TERTIARY).name = "Facts"
	# A proposed job is decided on its card below (Reject is its Stop).
	if str(job.get("state", "")) in LIVE and str(job.get("state", "")) != "proposed":
		ui.jobs_page.live_actions(card, job)
		var open_approval := card.find_child("OpenApproval", true, false)
		if open_approval != null:
			open_approval.queue_free()  # its card is right below, on this page

## The card that waits on you for this job (its OK, a review, its next run's OK), drawn as it is on Work.
func decision(content: Control, job: Dictionary) -> void:
	var ids := PackedStringArray([str(status_of(job).get("card", "")), str(job.get("approval_id", "")), str(job.get("step_approval_id", ""))])
	for item in ui.sidecar.approvals.get("items", []):
		if item.get("status") == "pending" and str(item.get("id", "")) in ids and str(item.get("id", "")) != "":
			ui.approvals_page.approval_card(content, item)
			return
	if str(status_of(job).get("state", "")) == "needs_you" and str(status_of(job).get("card", "")) == "":
		var box := Kit.card(content)
		box.get_parent().name = "Reply"
		answer_box(box, job)

## The answer first (a finished job): its lead in a sentence or two, the counts, what changed (applied, with Undo and the
## pictures), what's next, and the whole outcome folded under it.
func answer(content: Control, job: Dictionary) -> void:
	var outcome: Dictionary = job.get("outcome") if job.get("outcome") is Dictionary else {}
	if outcome.is_empty() or str(job.get("state", "")) in LIVE:
		return
	var card := Kit.card(content, "Surface")
	card.get_parent().name = "Answer"
	var done := str(job.get("state", "")) == "done"
	Kit.label(card, "What came back" if done else "Where it got to", "Eyebrow", Tokens.SECONDARY)
	var lead := lead_of(job) if done else outcome_lead(job)
	if lead != "":
		Kit.paragraph(card, lead, "Headline", Tokens.PRIMARY).name = "Lead"
	var counts: Array = outcome.get("counts", []) if outcome.get("counts") is Array else []
	if not counts.is_empty():
		var chips := Kit.flow(card)
		chips.name = "Counts"
		for count in counts:
			Kit.chip(chips, "%s %s" % [str(snappedf(float(count.get("n", 0)), 0.01)).trim_suffix(".0"), str(count.get("what", ""))], Tokens.INFO)
	var changed := str(outcome.get("changed", "")).strip_edges()
	var applied: Array = (outcome.get("links", []) as Array).filter(func(link): return link is Dictionary and str(link.get("kind", "")) == "applied") \
		if outcome.get("links") is Array else []
	if changed != "" or not applied.is_empty():
		var box := Kit.column(card, 4)
		box.name = "Changed"
		Kit.label(box, "What changed", "Caption", Tokens.SECONDARY)
		if changed != "":
			Kit.paragraph(box, changed, "Body", Tokens.PRIMARY)
		if not applied.is_empty():
			var row := Kit.flow(box, 8)
			row.name = "Applied"
			for link in applied:
				ui.jobs_page.applied_link(row, link, str(link.get("label", "Applied")))
		for report in reports_of(job):
			if str(report.get("run_id", "")) != "" and report.get("pictures") is Dictionary:
				ui.approvals_page.changed_on_its_own(box, report)
				var undo := box.find_child("Undo", true, false)
				if undo != null and not applied.is_empty():
					undo.queue_free()  # Undo is already on the applied line above
				break
	var next := str(outcome.get("next", "")).strip_edges()
	if next != "":
		var box := Kit.column(card, 2)
		box.name = "Next"
		Kit.label(box, "What's next", "Caption", Tokens.SECONDARY)
		Kit.paragraph(box, next, "Body", Tokens.PRIMARY)
	var whole := Kit.column(card, 6)
	whole.name = "Whole"
	whole.visible = false
	for part in [["Did", "What %s did" % name_of(str(job.get("agent_id", ""))), "did"], ["Found", "What it found", "found"]]:
		var words := str(outcome.get(part[2], "")).strip_edges()
		if words == "":
			continue
		var line := Kit.column(whole, 2)
		line.name = part[0]
		Kit.label(line, part[1], "Caption", Tokens.SECONDARY)
		Kit.paragraph(line, words, "Body", Tokens.PRIMARY)
	Kit.paragraph(whole, "In %s's words, from its check of the last run against your goal." % name_of(str(job.get("agent_id", ""))),
		"Caption", Tokens.TERTIARY).name = "Whose"
	var toggle := Kit.button(card, "The whole outcome", Callable(), "InlineQuiet")
	toggle.name = "WholeOutcome"
	toggle.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	card.move_child(toggle, whole.get_index())
	toggle.pressed.connect(func():
		whole.visible = not whole.visible
		toggle.text = "Less" if whole.visible else "The whole outcome")

## Your words, as you said them; and who passed them on, when Genesis did.
func asked(content: Control, job: Dictionary) -> void:
	var goal := str(job.get("goal", "")).strip_edges()
	if goal == "":
		return
	var box := Kit.column(content, 4)
	box.name = "Asked"
	var by := str(job.get("asked_by", "")) if job.get("asked_by") is String else ""
	Kit.label(box, "You asked" + (" (%s passed it on)" % name_of(by) if by != "" and by != str(job.get("agent_id", "")) else ""),
		"Caption", Tokens.SECONDARY)
	Kit.paragraph(Kit.card(box, "Surface"), "“%s”" % goal, "Body", Tokens.PRIMARY).name = "Goal"
	var deliverable := str(job.get("deliverable", "")).strip_edges()
	if deliverable != "" and str(job.get("state", "")) in LIVE:  # once it's back, the answer above is what you got
		Kit.paragraph(box, "What you get at the end: " + deliverable, "Caption").name = "Deliverable"

## How it went: earlier attempts at the same request (each opens on its own page), its runs with why each ended, and
## for a job across agents, a lane per step.
func how_it_went(content: Control, job: Dictionary) -> void:
	var box := Kit.column(content, 6)
	box.name = "HowItWent"
	Kit.label(box, "How it went", "Caption", Tokens.SECONDARY)
	for earlier in attempts_before(job):
		var row := job_row(box, "Attempt_" + str(earlier.get("id", "")), earlier,
			"An earlier attempt · " + (lead_of(earlier) if str(earlier.get("state", "")) == "done" else failure_of(earlier)), state_words(earlier))
		row.custom_minimum_size.y = 72
	var runs: Array = job.get("runs", [])
	for entry in runs:
		var n := int(entry.get("n", 0))
		var status := str(entry.get("status", ""))
		var verdict := str(entry.get("verdict", "")) if entry.get("verdict") is String else ""
		var tone: Color = {"completed": Tokens.SUCCESS, "running": Tokens.INFO, "failed": Tokens.FAILED, "interrupted": Tokens.FAILED}.get(status, Tokens.OFFLINE)
		if VERDICTS.has(verdict):
			tone = VERDICTS[verdict][1]
		var words := "Run %d %s" % [n, Records.RUN_WORDS.get(status, status)]
		if str(entry.get("finished_at", entry.get("started_at", ""))) != "":
			words += " · " + Records.format_time(str(entry.get("finished_at", entry.get("started_at", ""))))
		if verdict != "":
			words += " · " + str(VERDICTS.get(verdict, ["its check: " + verdict])[0])
		var line := Kit.status_line(box, words, tone, "Callout", Tokens.PRIMARY)
		line.name = "Run%d" % n
		if str(entry.get("reason", "")) != "" and status != "completed":
			Kit.paragraph(box, str(entry["reason"]).left(400), "Caption").name = "RunReason%d" % n
	if job.get("steps") is Array and not (job["steps"] as Array).is_empty():
		ui.jobs_page.steps_box(box, job)
	if box.get_child_count() == 1:
		Kit.paragraph(box, "No run yet.", "Callout").name = "NoRuns"

## Where to look further: its log on the board (every word said about it), the run log, its agent, and its place.
func links(content: Control, job: Dictionary) -> void:
	var id := str(job.get("id", ""))
	var agent := str(job.get("agent_id", ""))
	var row := Kit.flow(content, 8)
	row.name = "Links"
	var item := item_of_job(id)
	if not item.is_empty():
		var count := int(item.get("entries", 0))
		Kit.button(row, "Its log · %d entr%s" % [count, "y" if count == 1 else "ies"],
			ui.board_page.show_item.bind(str(item["id"]), true, show_job.bind(id, true)), "Small").name = "OpenLog"
	var runs: Array = job.get("runs", [])
	var last := str((runs.back() if not runs.is_empty() else {}).get("ref", ""))
	if last.begins_with("run_") and not str(job.get("state", "")) in LIVE:  # a live job's is on its status card
		Kit.button(row, "Run details", open_run.bind(agent, last), "Small").name = "OpenRunLog"
	if not ui.world.contractor_record(agent).is_empty():
		Kit.button(row, "Talk to %s" % name_of(agent), ui.show_contractor.bind(agent, "chat"), "Small").name = "TalkTo"
		var stop: int = ui.world.stop_of(agent) if ui.world.has_method("stop_of") else -1
		if stop >= 0:
			Kit.button(row, "Go there", ui.world.travel.bind(stop), "Small").name = "GoThere"

## A run on its agent's Work tab, picked there (the newest is followed as before).
func open_run(agent: String, run_id: String) -> void:
	ui.show_contractor(agent, "work")
	if ui.sidecar.runs.has(run_id) and ui.contractor_page.has_method("pick_run"):
		ui.contractor_page.pick_run(run_id)

# ---- records -----------------------------------------------------------------------------------------------------

func job_of(id: String) -> Dictionary:
	for job in ui.sidecar.jobs.get("items", []):
		if job is Dictionary and str(job.get("id", "")) == id:
			return job
	return {}

## Jobs as the owner follows them: a job across agents' own steps live on its page, not beside it.
func top_jobs() -> Array:
	return ui.sidecar.jobs.get("items", []).filter(func(job): return job is Dictionary and not job.get("parent") is Dictionary)

## The one status (sidecar jobs.py `status_of`, sent with each job); an older server's job is read from its state.
func status_of(job: Dictionary) -> Dictionary:
	if job.get("status") is Dictionary and not (job["status"] as Dictionary).is_empty():
		return job["status"]
	var state := str(job.get("state", ""))
	var mapped: String = {"proposed": "needs_you", "running": "working", "waiting": "working", "paused": "paused",
		"done": "done", "stopped": "stopped", "rejected": "stopped"}.get(state, "failed")
	return {"state": mapped, "why": str(job.get("line", "")), "card": str(job.get("approval_id", "")) if state == "proposed" else ""}

## [words, colour] for where a job stands; "Unknown" for a live one while the server is away.
func state_words(job: Dictionary) -> Array:
	var state := str(job.get("state", ""))
	if state in LIVE and not ui.sidecar.is_ready():
		return ["Unknown", Tokens.OFFLINE]
	if state == "rejected":
		return ["You said no", Tokens.OFFLINE]
	var said := str(status_of(job).get("state", ""))
	return STATUS.get(said, [said.capitalize() if said != "" else state.capitalize(), Tokens.OFFLINE])

## Live jobs that wait on you without a card (a card's job is counted by its card).
func asking_jobs() -> Array:
	var pending := {}
	for item in ui.sidecar.approvals.get("items", []):
		if item.get("status") == "pending":
			pending[str(item.get("id", ""))] = true
	return top_jobs().filter(func(job):
		var said := status_of(job)
		return str(job.get("state", "")) in LIVE and str(said.get("state", "")) == "needs_you" \
			and not pending.has(str(said.get("card", ""))) and not pending.has(str(job.get("approval_id", ""))) \
			and not pending.has(str(job.get("step_approval_id", ""))))

## What else is under way: the board's live items that are no job's, and running runs no job has.
func other_live() -> Array:
	var out := []
	if not ui.sidecar.is_ready():
		return out
	var jobs := {}
	var refs := {}
	for job in ui.sidecar.jobs.get("items", []):
		if job is Dictionary:
			jobs[str(job.get("id", ""))] = true
			for entry in job.get("runs", []):
				refs[str(entry.get("ref", ""))] = true
	for card in ui.sidecar.board.get("items", []):
		if str(card.get("state", "")) in BoardPage.LIVE and not jobs.has(str(card.get("job_id", ""))) \
				and str(card.get("job_id", "")) == "":
			out.append({"item": card})
	for id in ui.sidecar.runs:
		var run: Dictionary = ui.sidecar.runs[id]
		if str(run.get("status", "")) == "running" and not refs.has(str(id)):
			out.append({"run": run})
	return out

## The job a run belongs to ({} for a run of no job).
func job_of_run(run_id: String) -> Dictionary:
	if run_id == "":
		return {}
	for job in ui.sidecar.jobs.get("items", []):
		if job is Dictionary and (job.get("runs", []) as Array).any(func(entry): return str(entry.get("ref", "")) == run_id):
			return job
	return {}

func item_of_job(id: String) -> Dictionary:
	for card in ui.sidecar.board.get("items", []):
		if str(card.get("job_id", "")) == id:
			return card
	return {}

## The job a card belongs to: its own OK, a step's OK, or the review its status waits on.
func job_of_approval(approval_id: String) -> Dictionary:
	if approval_id == "":
		return {}
	for job in ui.sidecar.jobs.get("items", []):
		if job is Dictionary and approval_id in [str(job.get("approval_id", "")), str(job.get("step_approval_id", "")),
				str(status_of(job).get("card", ""))]:
			return job
	return {}

## What its agent told you on its own about this job (reports.json): by the job's card or one of its runs.
func reports_of(job: Dictionary) -> Array:
	var refs := {}
	for entry in job.get("runs", []):
		refs[str(entry.get("ref", ""))] = true
	var approval := str(job.get("approval_id", ""))
	return ui.sidecar.reports.get("items", []).filter(func(report):
		return (approval != "" and str(report.get("approval_id", "")) == approval) or refs.has(str(report.get("run_id", "-"))))

func unread_reports() -> Dictionary:
	var out := {}
	for report in ui.sidecar.reports.get("items", []):
		if not report.get("read", false):
			out[str(report.get("id", ""))] = true
	return out

## Finished jobs folded into requests, newest first: {head, earlier}. Attempts at the same request (same agent, titles
## alike, within ATTEMPT_WINDOW of the newest) fold into the newest that was done, else the newest.
static func group(finished: Array) -> Array:
	var sorted := finished.duplicate()
	sorted.sort_custom(func(a, b): return str(a.get("created_at", "")) > str(b.get("created_at", "")))
	var groups: Array = []
	for job in sorted:
		var home := {}
		for candidate in groups:
			var newest: Dictionary = candidate["members"][0]
			if str(newest.get("agent_id", "")) == str(job.get("agent_id", "")) and alike(str(newest.get("title", "")), str(job.get("title", ""))) \
					and seconds(str(newest.get("created_at", ""))) - seconds(str(job.get("created_at", ""))) <= ATTEMPT_WINDOW:
				home = candidate
				break
		if home.is_empty():
			groups.append({"members": [job]})
		else:
			home["members"].append(job)
	var out: Array = []
	for candidate in groups:
		var members: Array = candidate["members"]
		var head: Dictionary = members[0]
		for member in members:
			if str(member.get("state", "")) == "done":
				head = member
				break
		out.append({"head": head, "earlier": members.filter(func(member): return member != head)})
	return out

## The other attempts folded with this job, newest first (from all the jobs the server sent).
func attempts_before(job: Dictionary) -> Array:
	var finished := top_jobs().filter(func(other): return not str(other.get("state", "")) in LIVE)
	for candidate in group(finished):
		if candidate["head"] == job:
			return candidate["earlier"]
	return []

## Whether two titles name the same request: their words overlap by ALIKE of the shorter one's ("(retry)" and the small
## words aside).
static func alike(a: String, b: String) -> bool:
	var one := title_words(a)
	var two := title_words(b)
	if one.is_empty() or two.is_empty():
		return false
	var shared := 0
	for word in one:
		if two.has(word):
			shared += 1
	return float(shared) / float(mini(one.size(), two.size())) >= ALIKE

static func title_words(title: String) -> Dictionary:
	var words := {}
	var cleaned := title.to_lower().replace("(retry)", " ").replace("retry:", " ")
	var regex := RegEx.create_from_string("[a-z0-9]+")
	for found in regex.search_all(cleaned):
		var word := found.get_string()
		if (word.length() > 1 or word.is_valid_int()) and not STOP_WORDS.has(word):
			words[word] = true
	return words

static func seconds(iso: String) -> float:
	if iso == "":
		return 0.0
	return float(Time.get_unix_time_from_datetime_string(iso.left(19)))

## The answer in a sentence or two: what it found (else what it did); for a job that didn't finish, why.
func lead_of(job: Dictionary, most: int = LEAD_CHARS) -> String:
	var outcome: Dictionary = job.get("outcome") if job.get("outcome") is Dictionary else {}
	var state := str(job.get("state", ""))
	if state in LIVE:
		return str(status_of(job).get("why", job.get("line", "")))
	if state != "done":
		return failure_of(job, most)
	for key in ["found", "did"]:
		var words := str(outcome.get(key, "")).strip_edges()
		if words != "" and words.to_lower() != "nothing yet" and words.to_lower() != "nothing":
			return sentences(words, most)
	return "Done."

## What an unfinished job got to, from its outcome ("" when it says nothing yet, or only why it failed).
func outcome_lead(job: Dictionary) -> String:
	var outcome: Dictionary = job.get("outcome") if job.get("outcome") is Dictionary else {}
	for key in ["found", "did"]:
		var words := str(outcome.get(key, "")).strip_edges()
		if words != "" and not words.to_lower() in ["nothing yet", "nothing"] and not words.begins_with("Status:"):
			return sentences(words)
	return ""

## Why a job didn't finish, in the server's words: its status, else its last run's reason, else its outcome.
func failure_of(job: Dictionary, most: int = LEAD_CHARS) -> String:
	if str(job.get("state", "")) in ["stopped", "rejected"]:
		var why := str(job.get("line", "")).strip_edges()
		return sentences(why, most) if why != "" and why.to_lower() != "stopped" else "Stopped before it finished."
	var said := str(status_of(job).get("why", "")).strip_edges()
	if said != "" and not said.to_lower() in ["stuck", "failed", "out_of_limits"]:
		return sentences(said, most)
	var runs: Array = job.get("runs", [])
	for index in range(runs.size() - 1, -1, -1):
		var reason := str(runs[index].get("reason", "")).strip_edges()
		if reason != "":
			return sentences(reason, most)
	var outcome: Dictionary = job.get("outcome") if job.get("outcome") is Dictionary else {}
	var found := str(outcome.get("found", "")).strip_edges().trim_prefix("Status: failed").strip_edges().trim_prefix("Detail:").strip_edges()
	if found != "" and found.to_lower() != "nothing yet":
		return sentences(found, most)
	return "It stopped without saying why."

## Whole sentences from the start of `text`, up to `most` characters (the first one whole however long, cut with "…"
## past twice that).
static func sentences(text: String, most: int = LEAD_CHARS) -> String:
	var flat := text.replace("\n", " ").strip_edges()
	var regex := RegEx.create_from_string("[.!?](?=\\s+[A-Z0-9“\"(])")
	var out := ""
	var start := 0
	var full := false
	for found in regex.search_all(flat):
		var piece := flat.substr(start, found.get_end() - start)
		if out != "" and (out + piece).length() > most:
			full = true
			break
		out += piece
		start = found.get_end()
		if out.length() >= most * 0.6:
			full = true
			break
	# The last sentence ends the text, with nothing after it to match: it counts too, while it fits.
	var rest := flat.substr(start)
	if out == "" or (not full and (out + rest).length() <= most):
		out += rest
	out = out.strip_edges()
	if out.length() > most * 2:
		out = out.left(most * 2 - 1).strip_edges() + "…"
	return out

func name_of(agent: String) -> String:
	return Records.contractor_name(ui.world, agent)

static func upper_first(text: String) -> String:
	return text.left(1).to_upper() + text.substr(1) if text != "" else text
