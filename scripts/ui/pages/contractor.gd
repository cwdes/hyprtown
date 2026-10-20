extends RefCounted
## A contractor's page, opened beside it in the world: its name and role in the window's header, then three
## tabs. Chat is the conversation (scripts/ui/chat_view.gd). Work is its latest run, drawn only from run
## snapshots, and only where its home place has workbenches for helpers. Profile is who it is, what the
## charter lets it do and its memory notebook. Grants come only from the Agora server's charter, the same
## records the server enforces; demo affordances are labelled as samples and kept apart from real work.
const Tokens = preload("res://scripts/ui/tokens.gd")
const Kit = preload("res://scripts/ui/kit.gd")
const Records = preload("res://scripts/ui/records.gd")
const Motion = preload("res://scripts/ui/motion.gd")
const ModelsSection = preload("res://scripts/ui/pages/models.gd")
## Tab ids and their labels, in order; each tab's button is named "Tab" + its label (TabChat, TabWork, TabMail,
## TabProfile). The Mail tab (scripts/ui/pages/mail.gd) shows "Mail · N" while N important messages that just arrived
## are unseen.
const TAB_LABELS := {"chat": "Chat", "work": "Work", "mail": "Mail", "lab": "Lab", "profile": "Profile"}
## The page reads in one centred column at most this wide, like Claude's thread, so an expanded window
## doesn't stretch messages into 190-character lines. (The shell's prose cap in Expand is the same width.)
const READING_WIDTH := 760.0

var ui: CanvasLayer
var contractor_id := ""
## The tab on screen: "chat", "work" or "profile".
var tab := "chat"
var tabs: HBoxContainer
## Tab id -> its pane (only one is visible).
var panes := {}
var capability_row: HFlowContainer
var capability_notes: VBoxContainer
## The Profile's Model card: this agent's models from the server's `models` report (scripts/ui/pages/models.gd).
var model_box: VBoxContainer
## The Profile's Watches card: what it keeps an eye on for you (fill_watches()).
var watch_box: VBoxContainer
## The Profile's Triggers card: events that start its own job without a card (fill_triggers()).
var trigger_box: VBoxContainer
var work_box: VBoxContainer
var sample_box: VBoxContainer
## Genesis' page only: whether it walks with you, and the buttons to change that.
var companion_row: HBoxContainer
## The run each contractor's Work tab shows when you picked one other than its newest (contractor id -> run id);
## absent, the newest. Presentation state only, this session. The hall's agent screen follows it (run_picked).
var picked_runs := {}
## How many of a contractor's runs the Work tab offers to pick from, newest first.
const PICKABLE_RUNS := 6

## A run was picked on the Work tab (or the pick went back to the newest): the hall's agent screen shows it
## (scripts/browser/agent_screen.gd). `newest` says whether it is the contractor's newest run.
signal run_picked(contractor_id: String, run_id: String, newest: bool)

func setup(owner_ui: CanvasLayer) -> void:
	ui = owner_ui
	# The coordinator routes runs and the charter here; approvals and the connection also change what the
	# Work tab offers (Review, Play sample), so the page listens for them itself.
	ui.sidecar.approvals_changed.connect(func(_approvals: Dictionary): on_live_change())
	ui.sidecar.state_changed.connect(func(_state: String, _detail: String): on_live_change())
	ui.sidecar.models_changed.connect(func(_models: Dictionary): fill_models())
	ui.sidecar.watches_changed.connect(func(_watches: Dictionary): fill_watches())
	ui.sidecar.finds_changed.connect(func(_finds: Dictionary): fill_watches())
	ui.sidecar.triggers_changed.connect(func(_triggers: Dictionary): fill_triggers())

## Opens the page on `which` tab ("chat", "work", "mail" or "profile"; Chat where the page has no such tab).
func show(id: String, which: String = "chat") -> void:
	var record: Dictionary = ui.world.contractor_record(id)
	if record.is_empty():
		return
	contractor_id = id
	capability_row = null
	capability_notes = null
	watch_box = null
	trigger_box = null
	work_box = null
	sample_box = null
	companion_row = null
	panes = {}
	ui.shell.begin(record["name"], {"subtitle": subtitle(record), "view": "contractor",
		"avatar": record, "layout": "fill"})
	var column := page_column(ui.content)
	var ids := PackedStringArray(["chat"])
	if has_work(record):
		ids.append("work")
	if ui.mail_pages.has_mail(id):
		ids.append("mail")
	if ui.lab_page.has_lab(id):
		ids.append("lab")
	ids.append("profile")
	if not ids.has(which):
		which = "chat"
	var labels := PackedStringArray()
	var names := PackedStringArray()
	for key in ids:
		labels.append(ui.mail_pages.tab_label(id) if key == "mail" else TAB_LABELS[key])
		names.append("Tab" + TAB_LABELS[key])
	tabs = Kit.shrinkable(Kit.segmented(column, labels, ids.find(which), func(index: int): choose(ids[index]), names))
	tabs.get_parent().name = "Tabs"
	# "Go there" (usability fix 10) in the window's header, by the agent's name, on every page whose contractor has a stop
	# and isn't with you: an action on the agent, not one of its tabs, and the tabs keep the whole width.
	var go: Button = ui.directory_page.go_there_button(ui.shell.header_actions(), id)
	if go:
		# Tab goes from the tabs to the composer, as ever; the number keys travel from the keyboard.
		go.focus_mode = Control.FOCUS_NONE
	if id == ui.world.Residents.COMPANION:
		companion_row = Kit.row(column, 8)
		companion_row.name = "Companion"
		fill_companion()
		# What happened while you were away, and the way to it (scripts/ui/pages/since.gd).
		ui.since_page.entry(column)
	ui.chat.build(column, id)
	panes["chat"] = ui.chat.pane
	if ids.has("work"):
		panes["work"] = build_work(column)
	if ids.has("mail"):
		panes["mail"] = ui.mail_pages.build_tab(column, id)
	if ids.has("lab"):
		panes["lab"] = ui.lab_page.build_tab(column, id)
	panes["profile"] = build_profile(column, record)
	select(which)

## The page's centred column: a plain holder fills the window's body (so nothing inside can widen the
## window) and places the column in its middle, as wide as the body up to READING_WIDTH.
func page_column(parent: Control) -> VBoxContainer:
	var holder := Control.new()
	holder.name = "Page"
	holder.size_flags_vertical = Control.SIZE_EXPAND_FILL
	holder.mouse_filter = Control.MOUSE_FILTER_IGNORE
	parent.add_child(holder)
	var column := Kit.column(holder, Tokens.CARD_GAP)
	column.name = "PageColumn"
	# Anchored to the holder's vertical centre line, full height.
	column.set_anchors_preset(Control.PRESET_VCENTER_WIDE)
	var fit := func():
		# Before the first layout the holder has no width yet; the window's own is known.
		var room: float = holder.size.x if holder.size.x > 0.0 else ui.modal.size.x - 2.0 * Tokens.PANEL_PAD_H
		var width := minf(room, READING_WIDTH)
		column.offset_left = -width * 0.5
		column.offset_right = width * 0.5
		column.offset_top = 0.0
		column.offset_bottom = 0.0
	fit.call()
	holder.resized.connect(fit)
	return column

## A tab the user picked: switch, and in Chat put the caret in the composer.
func choose(which: String) -> void:
	if which == tab and panes.get(which) is Control and panes[which].visible:
		return
	select(which)
	if not Motion.reduced():
		var pane: Control = panes[which]
		pane.modulate.a = 0.0
		Motion.fade(pane, 1.0, Tokens.MOTION_HOVER)
	if which == "chat":
		ui.chat.focus_composer(true)

func select(which: String) -> void:
	tab = which
	for key in panes:
		(panes[key] as Control).visible = key == which
	var button := tabs.get_node_or_null("Tab" + TAB_LABELS[which]) as Button
	if button and not button.button_pressed:
		button.button_pressed = true
	if which == "mail":
		ui.mail_pages.shown()

## "World organizer · remembers you between sessions": the memory claim only when the charter grants
## the notebook; while the server is down the page says so instead.
func subtitle(record: Dictionary) -> String:
	var role := str(record.get("role", ""))
	if not ui.sidecar.is_ready():
		return role + " · Offline"
	var grants: Dictionary = ui.sidecar.charter_record(record["id"]).get("grants", {})
	if grants.has("memory.notebook") and ui.sidecar.capability("memory.notebook").get("status", "") == "active":
		return role + " · remembers you between sessions"
	return role

## Only places with workbenches can host helpers, so only their contractors have a Work tab.
func has_work(record: Dictionary) -> bool:
	return ui.world.place_record(record.get("home_place_id", "")).get("workbenches", 0) > 0

## A tab's scrolling pane: a plain holder (so the pane's content never sizes the window) around a scroll
## whose bar sits in the window's padding, and a column that hands its width to wrapping text. Returns the column.
func pane_column(parent: Control, pane_name: String) -> VBoxContainer:
	var holder := Control.new()
	holder.name = pane_name
	holder.size_flags_vertical = Control.SIZE_EXPAND_FILL
	holder.mouse_filter = Control.MOUSE_FILTER_IGNORE
	parent.add_child(holder)
	var scroll := ScrollContainer.new()
	scroll.name = "Scroll"
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_RESERVE
	scroll.follow_focus = true
	scroll.scroll_hint_mode = ScrollContainer.SCROLL_HINT_MODE_ALL
	holder.add_child(scroll)
	var gutter := scroll.get_v_scroll_bar().get_combined_minimum_size().x + scroll.get_theme_constant("scrollbar_h_separation")
	scroll.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	scroll.offset_right = gutter
	var column := Kit.column(scroll, Tokens.CARD_GAP)
	column.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	column.propagate_maximum_size = true
	# The holder's width is the column's (the scroll only adds the bar's gutter), and unlike the scroll's
	# it never waits on the content to shrink first.
	holder.resized.connect(func():
		if is_instance_valid(column) and holder.size.x > 1.0:
			column.custom_maximum_size.x = floorf(holder.size.x))
	return column

## Walks with you, stays where it is, or goes home: a line of status and the other two choices (also F).
func fill_companion() -> void:
	if not is_instance_valid(companion_row):
		return
	clear(companion_row)
	var residents = ui.world.residents
	var status := Kit.label(companion_row, residents.companion_status(), "Callout", Tokens.SECONDARY)
	status.name = "CompanionStatus"
	status.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	status.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	var choices := [["follow", "Walk with me", "WalkWithMe"], ["stay", "Stay here", "StayHere"], ["home", "Go home", "GoHome"]]
	for choice in choices:
		if choice[0] == residents.companion_mode:
			continue
		var button := Kit.button(companion_row, choice[1], residents.set_companion_mode.bind(choice[0]), "Small")
		button.name = choice[2]
		if choice[0] != "home":
			button.tooltip_text = "F"

## The companion's mode changed (a button here, F, or it came home): redraw the line if it is on screen.
func on_companion() -> void:
	if ui.current_view == "contractor" and contractor_id == ui.world.Residents.COMPANION:
		fill_companion()

# ---- Work ---------------------------------------------------------------------------------------------

func build_work(parent: Control) -> Control:
	var column := pane_column(parent, "WorkPane")
	work_box = Kit.card(column)
	work_box.get_parent().name = "Work"
	sample_box = Kit.column(column, Tokens.CARD_INNER)
	sample_box.name = "Sample"
	fill_work()
	return column.get_parent().get_parent()

## A run snapshot arrived: redraw the Work tab if it is this contractor's and on screen.
func on_run(run: Dictionary) -> void:
	if ui.current_view == "contractor" and contractor_id == run["contractor_id"]:
		fill_work()

## Approvals or the connection changed what the open page may offer.
func on_live_change() -> void:
	if ui.current_view != "contractor" or contractor_id == "":
		return
	var record: Dictionary = ui.world.contractor_record(contractor_id)
	if not record.is_empty():
		ui.shell.set_title(record["name"], subtitle(record))
	fill_work()

## The charter changed: redraw what the open contractor may do.
func on_charter() -> void:
	if ui.current_view == "contractor" and contractor_id != "":
		fill_capabilities()
		on_live_change()
		ui.chat.refresh_controls()

## The contractor's latest run as the server reports it: what it is, where it stands, what it cost, who is
## working on it, the evidence, and the one action that fits.
func fill_work() -> void:
	if not is_instance_valid(work_box):
		return
	clear(work_box)
	var run := shown_run(contractor_id)
	var name := Records.contractor_name(ui.world, contractor_id)
	fill_run_picker(run)
	if run.is_empty():
		Kit.label(work_box, "No work yet", "Subhead")
		Kit.paragraph(work_box, "Ask %s in Chat to build something. It proposes a task for your approval, then it and its helpers do the work in a private copy." % name, "Callout")
	else:
		# The title has the card's whole width to wrap in; the state leads the chips under it.
		Kit.paragraph(work_box, "%s · %s" % [run["title"], Records.run_status(run)], "Subhead", Tokens.PRIMARY)
		# A run of a job: the job's page (its answer, its other runs, its log) is one click away (DECISIONS 248).
		var job: Dictionary = ui.work_page.job_of_run(str(run.get("id", "")))
		if not job.is_empty():
			var go := Kit.button(work_box, "A run of the job “%s” ›" % str(job.get("title", "")).left(60), ui.show_job.bind(str(job["id"]), true), "InlineQuiet")
			go.name = "OpenJob"
			go.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
		fill_facts(run)
		var review: Dictionary = run.get("review", {})
		if review.get("summary", "") != "":
			Kit.rich(work_box, review["summary"], "BodyText", true).name = "Summary"
		fill_checkins(run)
		if run.get("detail", "") != "":
			var failed: bool = run["status"] in ["interrupted", "failed"]
			Kit.paragraph(work_box, run["detail"], "Callout", Tokens.FAILED.lerp(Color.WHITE, 0.35) if failed else Tokens.SECONDARY)
		if run["status"] == "running" and run.get("lead_detail", "") != "":
			var detail: String = run["lead_detail"]
			# While the lead waits on its question, the question's own row just below says the words: the lead's
			# line keeps only what it is doing ("Waiting for your answer"), not the question a second time.
			if run.get("lead_state", "") in ["waiting", "needs_you"] and run.get("questions") is Array \
					and not (run["questions"] as Array).is_empty() and detail.contains(": "):
				detail = detail.get_slice(": ", 0)
			Kit.paragraph(work_box, "%s · %s" % [name, detail], "Callout", Tokens.PRIMARY).name = "LeadDetail"
		fill_questions(run)
		var merge: Dictionary = run.get("merge", {})
		if merge.get("detail", "") != "":
			Kit.paragraph(work_box, merge["detail"], "Callout", Tokens.SUCCESS.lerp(Color.WHITE, 0.45) if merge.get("status", "") == "merged" else Tokens.SECONDARY)
		fill_helpers(run)
		fill_evidence(run)
		fill_actions(run)
	fill_sample(run)

## The run the Work tab shows for `id`: the one picked (while the server still lists it), else the newest.
func shown_run(id: String) -> Dictionary:
	var picked: Dictionary = ui.sidecar.runs.get(str(picked_runs.get(id, "")), {})
	if not picked.is_empty() and str(picked.get("contractor_id", "")) == id:
		return picked
	return ui.sidecar.latest_run(id)

## A contractor's runs the server lists, newest first, at most PICKABLE_RUNS.
func runs_of(id: String) -> Array:
	var found: Array = ui.sidecar.runs.values().filter(func(run): return str(run.get("contractor_id", "")) == id)
	found.sort_custom(func(a, b): return str(a.get("started_at", "")) > str(b.get("started_at", "")))
	return found.slice(0, PICKABLE_RUNS)

## With more than one run: a row to pick which the tab shows.
func fill_run_picker(shown: Dictionary) -> void:
	var listed := runs_of(contractor_id)
	if listed.size() < 2:
		return
	var line := Kit.flow(work_box)
	line.name = "RunPicker"
	Kit.label(line, "Runs", "Caption", Tokens.SECONDARY).size_flags_vertical = Control.SIZE_SHRINK_CENTER
	for index in listed.size():
		var run: Dictionary = listed[index]
		var title := str(run.get("title", "Run"))
		var words := "%s · %s" % [title.left(28) + ("…" if title.length() > 28 else ""), Records.format_time(str(run.get("started_at", "")))]
		var pick := Kit.button(line, ("Newest: " if index == 0 else "") + words, pick_run.bind(str(run.get("id", ""))), "Small")
		pick.name = "PickRun_" + str(run.get("id", ""))
		pick.toggle_mode = true
		pick.button_pressed = run.get("id", "") == shown.get("id", "")
		pick.tooltip_text = "%s · %s" % [title, Records.run_status(run)]

## Shows run `run_id` on the Work tab, and tells the hall's agent screen. Picking the newest goes back to following it.
func pick_run(run_id: String) -> void:
	var newest: Dictionary = ui.sidecar.latest_run(contractor_id)
	var is_newest := run_id == str(newest.get("id", ""))
	if is_newest:
		picked_runs.erase(contractor_id)
	else:
		picked_runs[contractor_id] = run_id
	fill_work()
	run_picked.emit(contractor_id, run_id, is_newest)

## Title chip: the state as a colour, for a glance.
func run_state(run: Dictionary) -> Array:
	var merge: Dictionary = run.get("merge", {})
	match run["status"]:
		"running":
			# Blocked on a question passed up to the user: not working.
			return ["Needs you", Tokens.NEEDS_YOU] if run.get("lead_state", "") == "needs_you" else ["Working", Tokens.INFO]
		"failed", "interrupted":
			return [str(Records.RUN_WORDS.get(run["status"], run["status"])).capitalize(), Tokens.FAILED]
		"cancelled":
			return ["Cancelled", Tokens.OFFLINE]
	if run.get("source") == "sample":
		return ["Sample", Tokens.OFFLINE]
	match merge.get("status", ""):
		"merged":
			return ["Merged on its own" if merge.get("auto", false) else "Merged", Tokens.SUCCESS]
		"undone":
			return ["Undone", Tokens.OFFLINE]
		"rejected":
			return ["Rejected", Tokens.OFFLINE]
		"failed":
			return ["Not merged", Tokens.FAILED]
	if not merge_approval(run).is_empty():
		return ["Needs you", Tokens.NEEDS_YOU]
	return ["Finished", Tokens.SUCCESS]

## Cost, branch and checks of a real task; a sample says plainly that nobody is working on it.
func fill_facts(run: Dictionary) -> void:
	var facts := Kit.flow(work_box)
	facts.name = "Facts"
	var state := run_state(run)
	Kit.chip(facts, state[0], state[1])
	if run.get("source") == "sample":
		Kit.chip(facts, "Scripted sample: no agent is doing this work", Tokens.OFFLINE, run.get("note", ""))
		return
	var usage: Dictionary = run.get("usage", {})
	var limit: float = run.get("budget_usd", usage.get("limit_usd", 0.0))
	if run.get("model", "") == "offline-test":
		Kit.chip(facts, "Offline test model", Tokens.OFFLINE, "No AI ran; the Hyprtown server scripted this task to exercise the pipeline.")
	elif run.get("engine", "") == "claude_code":
		# The owner's own Claude Code (claude_code.py): on their plan, not billed per token. The dollars are only what the
		# tokens would cost at API list prices, labelled an estimate and shown once the stream has reported some.
		Kit.chip(facts, "Claude Code · %d of %d turns" % [int(usage.get("turns", 0)), int(usage.get("turn_cap", 0))], Tokens.INFO,
			"Runs on your Claude Code subscription, shared with your own use, and is not billed per token: no API credit is spent. It stops at %d turns or %d minutes." % [
				int(usage.get("turn_cap", 0)), int(usage.get("minutes_cap", 0))])
		if float(usage.get("estimate_usd", 0.0)) > 0.0:
			Kit.chip(facts, "≈ $%.2f at API prices" % float(usage["estimate_usd"]), Tokens.OFFLINE,
				"An estimate from the tokens Claude Code reported, priced at the API's list prices. It is not a charge: this task uses your plan's usage.").name = "ApiPriceEstimate"
	else:
		Kit.chip(facts, "≈ $%.2f of $%.2f" % [usage.get("spent_usd", 0.0), limit], Tokens.NEEDS_YOU,
			"Estimated from the tokens used (%d model calls). The run stops making calls at the cap." % usage.get("calls", 0))
	if run.has("branch"):
		Kit.chip(facts, run["branch"], Tokens.INK, "A private copy of the repository on its own branch.")
	var review: Dictionary = run.get("review", {})
	if not review.is_empty():
		Kit.review_chips(facts, review.get("stat", {}), review.get("checks", {}))

## Genesis' notes at the run's milestones (sidecar checkins.py), in the order they came: Genesis' own words,
## labelled as such. A milestone with no note says why, in grey.
const CHECKIN_WORDS := {"checks": "checks finished", "review": "ready for review", "failed": "failed",
	"stalled": "no update for a while"}
const SKIPPED_WORDS := {"cap": "Genesis' check-in budget for today is used.",
	"off": "Genesis' check-ins are off (About → Genesis).", "error": "Genesis couldn't write a note this time.",
	"no_key": "Genesis couldn't write a note: there is no API key."}
func fill_checkins(run: Dictionary) -> void:
	var entries: Array = run.get("checkins", [])
	if entries.is_empty():
		return
	var list := Kit.column(work_box, 6)
	list.name = "GenesisNotes"
	var genesis: Dictionary = ui.world.contractor_record("genesis")
	for entry in entries:
		var milestone := str(entry.get("milestone", ""))
		var line := Kit.row(list, 8)
		line.name = "GenesisNote_" + milestone
		if not genesis.is_empty():
			Kit.avatar(line, genesis, 22).size_flags_vertical = Control.SIZE_SHRINK_BEGIN
		var words := Kit.column(line, 2)
		words.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		Kit.label(words, "Genesis' note · %s" % CHECKIN_WORDS.get(milestone, milestone), "Caption", Tokens.SECONDARY)
		var skipped := str(entry.get("skipped", ""))
		if skipped == "":
			Kit.paragraph(words, str(entry.get("note", "")), "Callout", Tokens.PRIMARY).name = "Note"
		else:
			Kit.paragraph(words, SKIPPED_WORDS.get(skipped, "Genesis wrote no note."), "Callout", Tokens.TERTIARY).name = "Skipped"
		var usd := float(entry.get("usd", 0.0))
		if skipped == "" or usd > 0.0:
			Kit.label(words, "$%.2f" % usd, "Caption", Tokens.TERTIARY)

## One line per helper, with its state as the runtime reports it.
func fill_helpers(run: Dictionary) -> void:
	var helpers: Array = run.get("helpers", [])
	if helpers.is_empty():
		return
	var list := Kit.column(work_box, 4)
	list.name = "Helpers"
	for helper in helpers:
		var state: String = helper.get("state", "")
		var line := Kit.row(list, 8)
		Kit.status_dot(line, helper_color(state))
		var words: String = "%s · %s" % [helper["label"], Records.HELPER_WORDS.get(state, state)]
		if helper.get("detail", "") != "" and state != "gone":
			words += ": " + helper["detail"]
		var text := Kit.paragraph(line, words, "Callout", Tokens.PRIMARY if state not in ["gone", "done"] else Tokens.SECONDARY)
		text.size_flags_horizontal = Control.SIZE_EXPAND_FILL

## The questions the lead asked Genesis on this run, and what became of each (questions.py, via run events).
## A question still open on a run that is no longer running was withdrawn, whatever the last event says.
func fill_questions(run: Dictionary) -> void:
	var asked: Array = run.get("questions", []) if run.get("questions") is Array else []
	if asked.is_empty():
		return
	var list := Kit.column(work_box, 6)
	list.name = "RunQuestions"
	var running: bool = run.get("status", "") == "running"
	for q in asked:
		var row := Kit.column(list, 2)
		row.name = "RunQuestion_" + str(q.get("question_id", ""))
		Kit.paragraph(row, "Asked Genesis: " + str(q.get("text", "")), "Callout", Tokens.PRIMARY)
		var status: String = str(q.get("status", ""))
		var answered = q.get("answer")
		var words: String = str(answered.get("text", "")) if answered is Dictionary else ""
		var by: String = str(answered.get("by", "")) if answered is Dictionary else ""
		if status in ["open", "with_genesis", "with_you"] and not running:
			status = "withdrawn"
		match status:
			"answered":
				Kit.paragraph(row, ("You answered: " if by in ["you", "you (phone)"] else "Genesis answered: ") + words, "Caption")
			"with_you":
				var line := Kit.row(row, 8)
				var waiting := Kit.label(line, "Waiting for your answer", "Caption", Tokens.chip_text(Tokens.NEEDS_YOU))
				waiting.size_flags_vertical = Control.SIZE_SHRINK_CENTER
				Kit.button(line, "Answer", ui.show_approvals.bind(true, str(q.get("question_id", ""))), "Small").name = "AnswerQuestion"
			"open", "with_genesis":
				Kit.paragraph(row, "With Genesis", "Caption")
			"expired":
				Kit.paragraph(row, "No answer in time", "Caption")
			_:
				Kit.paragraph(row, "Withdrawn (the Hyprtown server restarted)" if q.get("closed_reason", "") == "restart"
					else "Withdrawn (the task stopped)", "Caption")

func helper_color(state: String) -> Color:
	match state:
		"arriving", "thinking", "working", "returning":
			return Tokens.INFO
		"needs_you":
			return Tokens.NEEDS_YOU
		"failed":
			return Tokens.FAILED
		"done", "gone":
			return Tokens.SUCCESS
	return Tokens.OFFLINE

## The change and its pictures for a reviewed task (the same row Approvals shows); other results by title.
## Every page they open comes back here with ‹.
func fill_evidence(run: Dictionary) -> void:
	var back: Callable = ui.show_contractor.bind(contractor_id, "work")
	var reviewed: bool = run.get("source") in ["task", "lab"] and run.has("review")
	if reviewed:
		Kit.evidence_row(work_box, ui, run, back)
	var others: Array = run.get("artifacts", []).filter(func(artifact): return not reviewed or artifact["kind"] not in ["diff", "pictures"])
	if others.is_empty():
		return
	var results := Kit.flow(work_box)
	results.name = "Results"
	for artifact in others:
		Kit.button(results, artifact["title"] + " →", ui.show_artifact.bind(run["id"], artifact["id"], back), "Small")

func fill_actions(run: Dictionary) -> void:
	var actions := Kit.row(work_box, 8)
	actions.name = "Actions"
	var merge: Dictionary = run.get("merge", {})
	# The run's own merge state outranks an approval item that may not have caught up yet.
	if run["status"] == "running":
		var cancel := Kit.button(actions, "Cancel run", Callable(), "Destructive")
		cancel.pressed.connect(cancel_run.bind(cancel, run["id"]))
	elif merge.get("status", "") == "merged":
		fill_merged(actions, run)
		if merge.get("auto", false) and not merge.get("baking", false):
			# Merged on its own (the sidecar's automerge.py): one press takes it back out.
			var undo := Kit.button(actions, "Undo", Callable(), "Small")
			undo.name = "Undo"
			undo.tooltip_text = "Takes this change back out: a new commit puts its files back as they were, then the world is rebuilt without it."
			undo.pressed.connect(func():
				if ui.sidecar.undo_change(str(run["id"])):
					undo.disabled = true
					undo.text = "Undoing…"
				else:
					ui.toast("Not sent: the Hyprtown server is offline."))
	elif merge.is_empty() and not merge_approval(run).is_empty():
		Kit.button(actions, "Review in Work", ui.show_work, "Primary").name = "ReviewInApprovals"
	if actions.get_child_count() == 0:
		work_box.remove_child(actions)
		actions.queue_free()

## A merged change comes into the running world by itself once its world is baked (scripts/updates.gd); the button
## loads it now, or again. Nothing that is not baked loads: a merge whose bake failed or stopped offers to rebuild
## the world here instead.
func fill_merged(actions: HBoxContainer, run: Dictionary) -> void:
	var updates = ui.world.updates
	var load: Callable = updates.load_now.bind(run)
	var state: String = updates.card_state(run)
	match state:
		"building":
			Kit.chip(actions, "Building the world with it…", Tokens.INFO, "The baked world isn't in git; the Hyprtown server bakes the merged code in its sandbox.")
		"waiting":
			Kit.button(actions, "Load it now", load, "Primary").name = "SeeItNow"
			var note := Kit.label(actions, "It loads by itself when you're done typing.", "Caption", Tokens.SECONDARY)
			note.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		"in":
			Kit.chip(actions, "In your world", Tokens.SUCCESS, "Loaded into the running world after the merge.")
			Kit.button(actions, "Load it again", load, "Small").name = "SeeItNow"
		"merged":
			Kit.button(actions, "Load it into the world", load, "Small").name = "SeeItNow"
		"broken":
			var broken := Kit.paragraph(work_box, str(updates.broken.get(run["id"], "")) + ". Your world keeps running without it.",
				"Callout", Tokens.FAILED.lerp(Color.WHITE, 0.35))
			broken.name = "NotLoaded"
			work_box.move_child(broken, actions.get_index())
			Kit.button(actions, "Try again", load, "Small").name = "SeeItNow"
		"stopped", "unbaked":
			var why := "The Hyprtown server stopped while it built the world with this change." if state == "stopped" \
				else "The world wasn't built with this change, so it isn't loaded."
			var note := Kit.paragraph(work_box, why + " Rebuilding here bakes your checked-out code, as the bake tool would by hand.",
				"Callout", Tokens.SECONDARY)
			note.name = "NotBuilt"
			work_box.move_child(note, actions.get_index())
			Kit.button(actions, "Rebuild the world", updates.rebuild, "Small").name = "Rebuild"

## Asks the server to stop the run; the card changes when the server's next snapshot says it stopped.
func cancel_run(button: Button, run_id: String) -> void:
	# Never say "Cancelling…" for a request that never left.
	if not ui.sidecar.cancel_run(run_id):
		ui.toast("Not sent: the Hyprtown server is offline.")
		return
	button.disabled = true
	button.text = "Cancelling…"

## The pending merge approval for this run, if the server has one.
func merge_approval(run: Dictionary) -> Dictionary:
	for item in ui.sidecar.approvals.get("items", []):
		if item.get("kind") == "task.merge" and item.get("status") == "pending" and item.get("payload", {}).get("run_id", "") == run.get("id", ""):
			return item
	return {}

## The scripted sample, apart from real work and labelled as what it is.
func fill_sample(run: Dictionary) -> void:
	if not is_instance_valid(sample_box):
		return
	clear(sample_box)
	# Samples only in a demo (the offline test server, or AGORA_DEMO=1): never beside your real work (DECISIONS 159).
	if not ui.sidecar.demo:
		return
	if run.get("status", "") != "running":
		var line := Kit.row(sample_box, 10)
		var play := Kit.button(line, "Play sample run", ui.start_sample.bind(contractor_id), "Small")
		play.name = "PlaySample"
		play.disabled = not ui.sidecar.is_ready()
		play.tooltip_text = "Scripted helpers report scripted results. No agent runs and nothing changes."
		var note := Kit.label(line, "Scripted; changes nothing", "Caption", Tokens.SECONDARY)
		note.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	Kit.paragraph(sample_box, "Real tasks start in Chat and need your approval twice: to begin, with a spending cap, and to merge the finished change.", "Caption")

## The scripted sample: its helpers report scripted results, but no agent runs and nothing changes.
func start_sample(id: String) -> void:
	if not ui.sidecar.start_sample_run(id):
		ui.toast("Not sent: the Hyprtown server is offline.")
		return
	ui.close_panel()
	ui.toast("Sample run requested (scripted, no AI). It shows on %s's Work tab." % Records.contractor_name(ui.world, id))

# ---- Profile ------------------------------------------------------------------------------------------

func build_profile(parent: Control, record: Dictionary) -> Control:
	var column := pane_column(parent, "ProfilePane")
	Kit.paragraph(column, record["description"], "Body", Tokens.PRIMARY).name = "Description"
	if record.get("origin") == "created":
		Kit.paragraph(column, "Drafted by %s · approved %s" % [Records.contractor_name(ui.world, record["created_by"]),
			Records.format_time(record["approved_at"])], "Caption")
	var abilities := Kit.card(column)
	abilities.get_parent().name = "CanDo"
	var head := Kit.row(abilities, 8)
	var heading := Kit.label(head, "Can do", "Subhead")
	heading.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var link := Kit.button(head, "Charter →", ui.show_charter, "Small")
	link.name = "CharterLink"
	link.tooltip_text = "Who may do what, as the Hyprtown server enforces it"
	capability_row = Kit.flow(abilities)
	capability_row.name = "Capabilities"
	capability_notes = Kit.column(abilities, 4)
	capability_notes.name = "Planned"
	fill_capabilities()
	var watch_card := Kit.card(column)
	watch_card.get_parent().name = "Watches"
	Kit.label(watch_card, "Watches", "Subhead")
	watch_box = Kit.column(watch_card, 6)
	watch_box.name = "WatchList"
	fill_watches()
	var trigger_card := Kit.card(column)
	trigger_card.get_parent().name = "Triggers"
	Kit.label(trigger_card, "Starts on its own", "Subhead")
	trigger_box = Kit.column(trigger_card, 6)
	trigger_box.name = "TriggerList"
	fill_triggers()
	var model_card := Kit.card(column)
	model_card.get_parent().name = "Model"
	Kit.label(model_card, "Model", "Subhead")
	model_box = Kit.column(model_card, 4)
	fill_models()
	var notebook := Kit.card(column)
	notebook.get_parent().name = "Notebook"
	ui.chat.build_notebook(notebook)
	if record.get("style") == "tools":
		var sample := Kit.row(column, 8)
		sample.name = "SampleStudy"
		Kit.chip(sample, "Sample", Tokens.OFFLINE, "A scripted example, not a real change.")
		Kit.button(sample, "Open sample lighting study →", ui.show_review, "Small")
	Kit.paragraph(column, "Its conversation and notebook are private to it. It is given only the tools listed under Can do.", "Caption")
	return column.get_parent().get_parent()

## What this agent keeps an eye on for you (the server's `watches` report, sidecar/agora_sidecar/watches.py), each
## with Cancel, and the last few times it came to tell you something (the `finds` report, presence.py).
func fill_watches() -> void:
	if not is_instance_valid(watch_box):
		return
	clear(watch_box)
	var report: Dictionary = ui.sidecar.watches
	if report.is_empty():
		Kit.paragraph(watch_box, "Unknown while the Hyprtown server is offline" if not ui.sidecar.is_ready() else "None", "Callout").name = "WatchesNone"
		return
	var mine: Array = report.get("items", []).filter(func(w): return str(w.get("agent_id", "")) == contractor_id)
	var watching: Array = mine.filter(func(w): return str(w.get("status", "")) == "watching")
	if watching.is_empty():
		Kit.paragraph(watch_box, "Nothing now. Ask \"let me know when…\" and it keeps an eye on it for you.", "Callout").name = "WatchesNone"
	for watch in watching:
		var row := Kit.row(watch_box, 8)
		row.name = "Watch_" + str(watch.get("id", ""))
		var words := Kit.paragraph(row, watch_words(watch), "Body", Tokens.PRIMARY)
		words.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		var id := str(watch.get("id", ""))
		var cancel := Kit.button(row, "Cancel", func():
			if not ui.sidecar.cancel_watch(id):
				ui.toast("Not cancelled: the Hyprtown server is offline."), "Small")
		cancel.name = "CancelWatch"
		cancel.tooltip_text = "Stop watching this"
	var told: Array = ui.sidecar.finds.get("items", []).filter(func(f): return str(f.get("agent_id", "")) == contractor_id)
	for find in told.slice(0, 3):
		Kit.paragraph(watch_box, "%s · %s" % [find_state(find), str(find.get("message", ""))], "Caption")
	Kit.paragraph(watch_box, "The Hyprtown server notices the change itself and %s comes to tell you, or Genesis texts your phone while you're away." % Records.contractor_name(ui.world, contractor_id), "Caption")

## Its standing triggers (the server's `triggers` report, sidecar/agora_sidecar/triggers.py): each event that starts its
## own job without a card, whether it can now (or why not), the last few times, and Pause / Resume.
func fill_triggers() -> void:
	if not is_instance_valid(trigger_box):
		return
	clear(trigger_box)
	var report: Dictionary = ui.sidecar.triggers
	var mine: Array = report.get("items", []).filter(func(t): return str(t.get("agent_id", "")) == contractor_id)
	trigger_box.get_parent().get_parent().visible = not mine.is_empty()
	for trigger in mine:
		var id := str(trigger.get("id", ""))
		var row := Kit.row(trigger_box, 8)
		row.name = "Trigger_" + id.replace("/", "_")
		var words := Kit.column(row, 2)
		words.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		Kit.paragraph(words, str(trigger.get("label", "")), "Body", Tokens.PRIMARY).name = "When"
		Kit.paragraph(words, str(trigger.get("does", "")), "Caption", Tokens.SECONDARY).name = "Does"
		var paused := bool(trigger.get("paused", false))
		var state: String
		var tone: Color
		if paused:
			state = "Paused"
			tone = Tokens.OFFLINE
		elif bool(trigger.get("ready", false)):
			state = "On · %d of %d today" % [int(trigger.get("today", 0)), int(trigger.get("per_day", 0))]
			tone = Tokens.SUCCESS
		else:
			state = "Not now"
			tone = Tokens.NEEDS_YOU
		Kit.chip(row, state, tone, str(trigger.get("why", ""))).name = "State"
		var toggle := Kit.button(row, "Resume" if paused else "Pause", func():
			if not ui.sidecar.trigger_action(id, "resume" if paused else "pause"):
				ui.toast("Not changed: the Hyprtown server is offline."), "Small")
		toggle.name = "Toggle"
		toggle.disabled = not ui.sidecar.is_ready()
		if not paused and str(trigger.get("why", "")) != "":
			Kit.paragraph(trigger_box, str(trigger["why"]), "Caption", Tokens.SECONDARY).name = "Why"
		for entry in trigger.get("last", []):
			var said: String = {"started": "Started a job", "queued": "Queued behind the job it was on",
				"skipped": "Didn't start"}.get(str(entry.get("outcome", "")), str(entry.get("outcome", "")))
			if str(entry.get("why", "")) != "" and str(entry.get("outcome", "")) == "skipped":
				said += ": " + str(entry["why"])
			Kit.paragraph(trigger_box, "%s · %s" % [Records.format_time(str(entry.get("at", ""))), said], "Caption")

## "Task “Entrance stairs” · comes to tell you · since 21:40".
static func watch_words(watch: Dictionary) -> String:
	var kind: String = {"run": "Task", "approval": "Request", "thread": "Thread", "mail": "Mail",
		"time": "Reminder"}.get(str(watch.get("kind", "")), str(watch.get("kind", "")).capitalize())
	var what := str(watch.get("title", ""))
	if str(watch.get("kind", "")) == "time":
		what = "%s at %s" % [str(watch.get("about", "")), Records.format_time(str(watch.get("ref", "")))]
	elif what != "":
		what = "“%s”" % what
	var how := "comes to tell you" if str(watch.get("tell", "find")) == "find" else "in your brief"
	var hits := int(watch.get("hits", 0))
	return "%s %s · %s%s" % [kind, what, how, (" · %d so far" % hits) if hits > 0 else ""]

static func find_state(find: Dictionary) -> String:
	return {"coming": "On its way to you", "waiting": "Waiting near you", "pending": "For your next visit",
		"delivered": "Told you", "phoned": "Sent to your phone", "batched": "In your brief",
		"missed": "Couldn't reach you"}.get(str(find.get("status", "")), str(find.get("status", "")))

## Which models this agent uses (Chats, Background), the same choice as About's Models; from the server's report only.
func fill_models() -> void:
	if not is_instance_valid(model_box):
		return
	clear(model_box)
	var report: Dictionary = ui.sidecar.models
	var agent: Dictionary = {}
	for entry in report.get("agents", []):
		if entry.get("id", "") == contractor_id:
			agent = entry
	if agent.is_empty():
		Kit.paragraph(model_box, "Not connected" if report.is_empty() else "Not set for this agent", "Callout").name = "ModelOffline"
		return
	ModelsSection.agent_rows(model_box, ui, report, agent, false)
	Kit.paragraph(model_box, "Chats: talking with you. Background: what it does on its own. About lists every agent's.", "Caption")

## What the charter grants, as chips; a capability that is not built yet says so in words, not only in a tooltip.
func fill_capabilities() -> void:
	if not is_instance_valid(capability_row):
		return
	clear(capability_row)
	clear(capability_notes)
	var record: Dictionary = ui.sidecar.charter_record(contractor_id)
	if record.is_empty():
		Kit.chip(capability_row, "Unknown while the Hyprtown server is offline", Tokens.OFFLINE)
		return
	var grants: Dictionary = record["grants"]
	if grants.is_empty():
		Kit.chip(capability_row, "Nothing beyond conversation", Tokens.OFFLINE)
	for capability_id in grants:
		var capability: Dictionary = ui.sidecar.capability(capability_id)
		if capability.get("status", "") != "active":
			Kit.chip(capability_row, capability.get("label", capability_id) + " · not built yet", Tokens.OFFLINE, capability.get("summary", ""))
			Kit.paragraph(capability_notes, "%s is granted but not built yet: %s" % [capability.get("label", capability_id), capability.get("summary", "")], "Caption")
		else:
			var mode: String = grants[capability_id]
			Kit.chip(capability_row, "%s · %s" % [capability["label"], Records.mode_text(mode)],
				Tokens.SUCCESS if mode == "allow" else Tokens.NEEDS_YOU, capability["summary"])
	capability_notes.visible = capability_notes.get_child_count() > 0

## Takes a container's children out now (so the tree and tests see only the new ones) and frees them.
static func clear(container: Node) -> void:
	if container == null:
		return
	for child in container.get_children():
		container.remove_child(child)
		child.queue_free()
