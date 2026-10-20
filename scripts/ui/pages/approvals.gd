extends RefCounted
## Approvals: what contractors ask of you and the evidence to decide it, straight from the Agora server's
## queue. Each request is one card: who asks and when, what exactly would happen (the brief, the budget,
## the write limits, the reviewed commit), the evidence one click away, and the decision at the bottom.
## The cards are drawn on Work's Needs you (scripts/ui/pages/work.gd, DECISIONS 248) and on a job's page; your past
## decisions on Work's "Your decisions".
## A decision is only a request to the server: the card says it is sending and changes only when the
## server's update arrives; if it could not be sent, the card says so and the buttons work again.
const Tokens = preload("res://scripts/ui/tokens.gd")
const Kit = preload("res://scripts/ui/kit.gd")
const Records = preload("res://scripts/ui/records.gd")
const Markdown = preload("res://scripts/ui/markdown.gd")
const QuestionsSection = preload("res://scripts/ui/pages/questions.gd")
## What a task's helpers may write; sidecar/agora_sidecar/workspace.py enforces it in code.
const WRITE_LIMITS := "May change the game's code (the world, the player, the interface), shaders, docs and the world's own tests. Never the charter, the Hyprtown server, these pages and the others that decide permissions, the seed or project settings."
## The same limits in plain words, shown first (usability fixes 3 and 16): Builder works only on this game.
const PLAIN_LIMITS := "%s changes only this game: how your world looks and works, and its notes. It can't touch your own files or websites, and it can never change what anyone here is allowed to do."

var ui: CanvasLayer
## Questions up the chart that wait for you come first on this page (questions.gd).
var questions := QuestionsSection.new()

func setup(owner_ui: CanvasLayer) -> void:
	ui = owner_ui
	questions.setup(owner_ui)

## A change merged on its own (the sidecar's automerge.py, DECISIONS 160): the spot it touched before and after, small,
## the pictures at full size, and Undo, which takes it back out in a new commit. The card changes only when the
## server's report says the undo is done.
func changed_on_its_own(words: VBoxContainer, item: Dictionary) -> void:
	var run_id := str(item.get("run_id", ""))
	if run_id == "":
		return
	var pictures: Dictionary = item.get("pictures") if item.get("pictures") is Dictionary else {}
	var pairs: Array = pictures.get("pairs") if pictures.get("pairs") is Array else []
	if not pairs.is_empty() and pairs[0] is Dictionary:
		var strip := Kit.row(words, 6)
		strip.name = "BeforeAfter"
		for side in [["Before", str(pairs[0].get("before", ""))], ["After", str(pairs[0].get("after", ""))]]:
			var cell := Kit.column(strip, 2)
			Kit.label(cell, side[0], "Caption", Tokens.SECONDARY)
			var texture: Texture2D = ui.artifact_pages.run_picture(run_id, side[1])
			if texture == null:
				Kit.label(cell, "No picture", "Caption", Tokens.TERTIARY)
				continue
			var thumb := TextureRect.new()
			thumb.name = side[0]
			thumb.texture = texture
			thumb.custom_minimum_size = Vector2(150, 94)
			thumb.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
			thumb.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
			thumb.accessibility_name = "%s the change, %s" % [side[0], ui.artifact_pages.view_title(str(pairs[0].get("view", "")))]
			cell.add_child(thumb)
	var actions := Kit.row(words, 8)
	actions.name = "ChangeActions"
	var artifact := str(pictures.get("artifact_id", ""))
	if artifact != "" and ui.sidecar.runs.has(run_id):
		Kit.button(actions, "Before and after →", ui.show_artifact.bind(run_id, artifact, ui.show_approvals), "Small").name = "ViewPictures"
	var undo: Dictionary = item.get("undo") if item.get("undo") is Dictionary else {}
	match str(undo.get("state", "")):
		"available":
			var press := Kit.button(actions, "Undo", Callable(), "Small")
			press.name = "Undo"
			press.tooltip_text = "Takes this change back out: a new commit puts its files back as they were" + (", then the world is rebuilt without it." if str(item.get("capability", "")).begins_with("world.") else ".")
			press.pressed.connect(undo_change.bind(press, run_id))
		"undone":
			Kit.chip(actions, "Undone", Tokens.OFFLINE)
	if actions.get_child_count() == 0:
		words.remove_child(actions)
		actions.queue_free()

func undo_change(button: Button, run_id: String) -> void:
	if not ui.sidecar.undo_change(run_id):
		ui.toast("Not sent: the Hyprtown server is offline.")
		return
	button.disabled = true
	button.text = "Undoing…"

func approval_card(content: Control, item: Dictionary) -> void:
	var who := Records.contractor_name(ui.world, item["requested_by"])
	var card := Kit.card(content)
	card.get_parent().name = "Approval_" + str(item["id"])
	match item["kind"]:
		"task.start": task_start(card, item, who)
		"task.merge": task_merge(card, item, who)
		"lab.start": lab_start(card, item, who)
		"lab.merge": lab_merge(card, item, who)
		"job.start": job_start(card, item, who)
		"board.extend": board_extend(card, item, who)
		"contractor.create": contractor_create(card, item, who)
		"project.add": project_add(card, item, who)
		"project.new": project_new(card, item, who)
		"project.access": project_access(card, item, who)
		"mail.tidy", "mail.archive", "mail.unsubscribe": ui.mail_pages.tidy_card(card, item, who, self)
		"repo.publish", "repo.sync": ui.server_view.github.repo_card(card, item, who, self)
		_:
			top_line(card, item, "%s asks" % who)
			title(card, item.get("summary", ""))
			decision_row(card, item, "Approve")
	# What to know before deciding goes just above the buttons, where the decision is made: under who asks and what.
	if str(item.get("confirm_outside", "")) != "":
		# High-stakes (sidecar outside.py): the game's own connection may not approve it; Approve here sends the
		# confirmation to your desktop, and the phone decides it where it offers buttons for this kind (relay.py).
		# Reject works here as always.
		# With the confirm key set up (sidecar outside.Shortcut, DECISIONS 272) the line names it; before it was ever
		# pressed it says to click the notification, so it never names a key that isn't bound.
		var outside: Dictionary = item.get("outside", {}) if item.get("outside") is Dictionary else {}
		var key := str(item.get("confirm_key", ""))
		var then := ("approve, then press %s to confirm (the desktop notification names what it confirms), or decide on your phone." % key) if key != "" else \
			"approve, then click the desktop notification and confirm on the page it opens, or decide on your phone."
		var words := ("Waiting for you outside the game: " + str(outside["how"])) if outside.has("how") else \
			("Confirmed outside the game, because %s: %s" % [str(item["confirm_outside"]).trim_suffix("."), then])
		var line := Kit.status_line(card, words, Tokens.NEEDS_YOU)
		line.name = "ConfirmOutside"
		above_decision(card, line)
	var asked: Dictionary = item.get("payload", {}) if item.get("payload") is Dictionary else {}
	if asked.get("after_reading", false) and item["kind"] != "job.start":
		# Filed in a turn that read other people's words (DECISIONS 168): it waits for you instead of acting on its own.
		var read := Kit.status_line(card, "Asked after reading other people's words (mail, files or the web), so it waits for you instead of going ahead on its own: check it's what you want.",
			Tokens.NEEDS_YOU)
		read.name = "AfterReading"
		above_decision(card, read)
	if item.get("suggestion", false):
		# Charter v2's Suggest level: approving carries nothing out until its level is raised (charter.resolve()).
		var note := Kit.column(card, 4)
		note.name = "Suggestion"
		Kit.status_line(note, "A suggestion: %s may only suggest this, so approving it carries nothing out." % who, Tokens.NEEDS_YOU)
		var change := Kit.button(note, "Change what %s may do…" % who, ui.show_permissions, "Small")
		change.name = "OpenPermissions"
		change.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
		above_decision(card, note)

## Puts `node` just above the card's Reject and Approve (or first, on a card without them).
func above_decision(card: VBoxContainer, node: Control) -> void:
	var decision := card.find_child("Decision", false, false)
	card.move_child(node, decision.get_index() if decision != null else 0)

## Builder proposes a task: the brief it would work from, what it may spend and write.
func task_start(card: VBoxContainer, item: Dictionary, who: String) -> void:
	var payload: Dictionary = item["payload"]
	top_line(card, item, "%s asks to start work" % who)
	if str(payload.get("asked_by", "")) != "":
		# Genesis asked for it on the user's behalf (charter.request_task_for): still Builder's request, still yours to decide.
		var asker := Records.contractor_name(ui.world, str(payload["asked_by"]))
		Kit.paragraph(card, "%s asked %s to start this for you. %s leads it if you approve; %s can't approve it." % [asker, who, who, asker],
			"Caption", Tokens.SECONDARY).name = "AskedBy"
	title(card, payload["title"])
	waiting_reason(card, item)
	# The work order (thesis move 2): what it understood, what it will and won't do, where it stops to ask you, and the
	# budget. Every part from this request and the charter's grants as the server sent them; nothing is estimated.
	work_order_heading(card, "WhatItUnderstood", "What %s understood" % who)
	surface(card, payload["brief"])
	work_order_heading(card, "WhatItWillDo", "What it will do")
	Kit.paragraph(card, "Lead helpers who change a private copy of this game to do that, then check that the world still builds and its automatic tests pass.",
		"Callout", Tokens.PRIMARY).name = "WillDo"
	work_order_heading(card, "WhatItWont", "What it won't do")
	var facts := Kit.flow(card)
	var engine: Dictionary = ui.sidecar.builder
	if Records.on_claude_code(engine):
		# The engine set now (claude_code.py) is the one the task runs on when you approve. Not billed per token: it uses
		# the owner's plan, so there is no dollar cap to show, only the real limits.
		var account := Records.claude_code_account(engine)
		var limits := Records.claude_code_limits(engine)
		Kit.chip(facts, "Runs on " + account, Tokens.NEEDS_YOU,
			"%s does this with your own Claude Code. It uses your plan's usage, shared with your own use, and is not billed per token: no API credit is spent. Change the engine in About → Mason." % who).name = "EngineClaudeCode"
		Kit.chip(facts, "Uses your plan's usage, not billed per token", Tokens.INFO).name = "NotBilled"
		Kit.chip(facts, limits, Tokens.INFO, "The task stops at its turn or time cap and says so. The day's count is the Claude Code tasks the Mason has started today.").name = "EngineLimits"
	else:
		Kit.chip(facts, cost_words(float(payload["budget_usd"])), Tokens.NEEDS_YOU,
			"Spends up to $%.2f of API credit, estimated from the tokens it uses; the work stops at the cap.%s" % [
				float(payload["budget_usd"]), "" if ui.sidecar.live else " With the offline test model nothing is billed."])
	Kit.chip(facts, "Works on a private copy", Tokens.SUCCESS,
		"Helpers edit a private copy of the game's code; your own copy is untouched until you apply the change.")
	# Plain words first (usability fix 3, and the interim wording of fix 16): Builder changes only this game.
	Kit.paragraph(card, PLAIN_LIMITS % who, "Callout", Tokens.PRIMARY).name = "PlainLimits"
	work_order_heading(card, "WhereItAsks", "Where it stops and asks you")
	var asks := Kit.column(card, 4)
	asks.name = "AsksYou"
	for line in ask_points(str(item["requested_by"]), who):
		Kit.paragraph(asks, "· " + line, "Callout", Tokens.PRIMARY)
	var continues: Dictionary = payload.get("continues", {})
	if not continues.is_empty():
		Kit.paragraph(card, "Continues “%s”, which stopped before finishing. Its saved work (%s, +%d −%d) goes into the private copy first, and you review all of it together at the end." % [
			continues["title"], Records.files_text(continues["files"].size()), continues["added"], continues["removed"]], "Callout", Tokens.PRIMARY).name = "Continues"
	explanation(card, "Approving starts the work now. Nothing in your world changes until you look at the finished change and apply it; you can stop it from %s's Work tab." % who)
	# The exact technical facts, one click away and never hidden from a reader who wants them.
	var exact := details(card)
	Kit.chip(Kit.flow(exact), "Private copy on its own branch", Tokens.SUCCESS,
		"Helpers edit a copy of the repository on its own branch; your working copy is untouched until you merge.")
	Kit.paragraph(exact, WRITE_LIMITS, "Callout").name = "Limits"
	Kit.paragraph(exact, "Approving starts the work now: helpers edit the private copy, and the world is baked and tested in a sandbox with no network. Nothing in your world changes until you approve the finished change; you can cancel from %s's Work tab." % who, "Caption").name = "ExactExplanation"
	decision_row(card, item, "Approve and start")

## The Lab lead proposes a task on the data project (DECISIONS 148): the brief, where it runs, what it may change.
func lab_start(card: VBoxContainer, item: Dictionary, who: String) -> void:
	var payload: Dictionary = item["payload"]
	# Another project desk names its project from the registry (projects.py, DECISIONS 176); the Lab's says "data project".
	var project_words := str(payload.get("project_name", "the data project")).replace("the ", "your ")
	top_line(card, item, "%s asks to work on %s" % [who, project_words])
	title(card, str(payload.get("title", "")))
	waiting_reason(card, item)
	work_order_heading(card, "WhatItUnderstood", "What %s understood" % who)
	surface(card, str(payload.get("brief", "")))
	var facts := Kit.flow(card)
	var engine: Dictionary = ui.sidecar.builder
	Kit.chip(facts, "Runs on " + Records.claude_code_account(engine), Tokens.NEEDS_YOU,
		"%s does this with your own Claude Code, confined to a private copy of the project. It uses your plan's usage, shared with your own use; not billed per token." % who).name = "EngineClaudeCode"
	Kit.chip(facts, Records.claude_code_limits(engine), Tokens.INFO, "The day's count is shared with the Mason's Claude Code tasks.").name = "EngineLimits"
	if payload.has("project_name"):
		Kit.chip(facts, "Private copy, branch agora/%s-…" % str(item["requested_by"]), Tokens.SUCCESS,
			"Your checkout of the project, and your own Claude Code session in it, are untouched until the change is applied.")
	else:
		Kit.chip(facts, "Private copy, branch agora/lab-…", Tokens.SUCCESS,
			"Your checkout of the project, and your own Claude Code session in it, are untouched until you apply the change.")
	var delivery: Dictionary = payload.get("delivery", {}) if payload.get("delivery") is Dictionary else {}
	if not delivery.is_empty():
		var files: Array = delivery.get("files", [])
		var source := str(delivery.get("agency", ""))
		if str(delivery.get("reference", "")) != "":
			source += " (%s)" % str(delivery["reference"])
		Kit.paragraph(card, "First it moves a records delivery from its drop box%s, %d file%s, into your checkout's %s. That folder is gitignored, so the files are never committed; a different file already there is never replaced. When the task finishes the delivery is marked done." % [
			(" from " + source) if source != "" else "", files.size(), "" if files.size() == 1 else "s", str(delivery.get("into", "data/raw/requests/"))],
			"Callout", Tokens.NEEDS_YOU).name = "Delivery"
	if payload.has("project_name"):
		Kit.paragraph(card, "It may change only what you approved for this desk when you added the project; the checks you set run on every change. Nothing is ever pushed.", "Callout", Tokens.PRIMARY).name = "PlainLimits"
	else:
		Kit.paragraph(card, "It may change only the project's scripts, write-ups, docs and tests: never data/, outputs/, CLAUDE.md or anything that names a private person in a committed file. Nothing is ever pushed.", "Callout", Tokens.PRIMARY).name = "PlainLimits"
	explanation(card, "Approving starts it now. Its progress shows on the lab's board; when it's finished you look at the exact change and decide whether to apply it.")
	decision_row(card, item, "Approve and start")

## A job (DECISIONS 159): one approval for the whole of it. The goal in your words, the plan, what it may do on its own
## and what still asks (both made by the server from the agent's grants, never its words), the limits and what you get.
func job_start(card: VBoxContainer, item: Dictionary, who: String) -> void:
	var payload: Dictionary = item["payload"]
	top_line(card, item, "%s asks to take on a job for you" % who)
	title(card, str(payload.get("title", "")))
	waiting_reason(card, item)
	if payload.get("after_reading", false):
		Kit.status_line(card, "Proposed after reading other people's words (mail, files or the web): check the goal is yours.",
			Tokens.NEEDS_YOU).name = "AfterReading"
	work_order_heading(card, "Goal", "Your goal")
	surface(card, "“%s”" % str(payload.get("goal", "")))
	work_order_heading(card, "PlanHeading", "The plan")
	var plan := PackedStringArray()
	var steps: Array = payload.get("plan", [])
	for index in steps.size():
		plan.append("%d. %s" % [index + 1, steps[index]])
	Kit.paragraph(card, "\n".join(plan), "Body", Tokens.PRIMARY).name = "Plan"
	work_order_heading(card, "MayHeading", "What it may do on its own")
	Kit.paragraph(card, "\n".join(PackedStringArray(payload.get("may", []).map(func(line): return "• " + str(line)))),
		"Body", Tokens.PRIMARY).name = "May"
	Kit.paragraph(card, "\n".join(PackedStringArray(payload.get("still_asks", []).map(func(line): return "Still asks: " + str(line)))),
		"Callout", Tokens.SECONDARY).name = "StillAsks"
	var limits: Dictionary = payload.get("limits", {})
	var facts := Kit.flow(card)
	facts.name = "Limits"
	var runs := int(limits.get("runs", 0))
	Kit.chip(facts, "At most %d run%s" % [runs, "" if runs == 1 else "s"], Tokens.INFO)
	Kit.chip(facts, "At most %d minutes" % int(limits.get("minutes", 0)), Tokens.INFO)
	if str(payload.get("engine", "")) in ["lab", "task"]:
		Kit.chip(facts, "Runs on " + Records.claude_code_account(ui.sidecar.builder), Tokens.NEEDS_YOU,
			"Each run uses your Claude Code plan's usage, within its daily limit; not billed per token.")
	work_order_heading(card, "YouGetHeading", "What you get at the end")
	Kit.paragraph(card, str(payload.get("deliverable", "")), "Body", Tokens.PRIMARY).name = "Deliverable"
	if payload.get("steps") is Array:
		# A job across agents (DECISIONS 169): the plan above is its steps, each its agent's own job.
		Kit.paragraph(card, ("Approving once covers each step exactly as listed, where that agent's own level lets it go ahead; a step moved to another agent asks again." if payload.get("covers_steps", false)
			else "For now each step also shows here for your OK when its agent's level asks: one approval covering other agents' steps waits on a charter change you review."),
			"Callout", Tokens.NEEDS_YOU).name = "StepsAsk"
		explanation(card, "Approving starts the job: each step is carried on foot to its agent, who does it as its own job with its own permissions, and you get one outcome with a line per step. Stop it any time from its page in Work.")
	elif str(payload.get("engine", "")) in ["lab", "task"] and not payload.get("covers_steps", false):
		Kit.paragraph(card, "For now each of its runs also shows here for your OK: one approval covering them all waits on a charter change you review.",
			"Callout", Tokens.NEEDS_YOU).name = "StepsAsk"
		explanation(card, "Approving starts the job: it works until it has an answer, retrying with the reason when a run fails, then comes to tell you the outcome. You can also say “yes” to %s. Stop it any time from its page in Work." % who)
	else:
		explanation(card, "Approving once covers every run inside this goal and these limits: it works until it has an answer, retrying with the reason when a run fails, then comes to tell you the outcome. You can also say “yes” to %s. Stop it any time from its page in Work." % who)
	decision_row(card, item, "Approve the job")

## More room for a job (sidecar board.py, DECISIONS 214): what ran out, what approving gives and what rejecting does,
## in the server's words from the item's envelope. A card filed before those words existed shows its summary alone.
func board_extend(card: VBoxContainer, item: Dictionary, who: String) -> void:
	var payload: Dictionary = item["payload"]
	var plain: Dictionary = payload.get("plain", {}) if payload.get("plain") is Dictionary else {}
	top_line(card, item, "%s asks for more room" % who)
	title(card, str(item.get("summary", "")))
	waiting_reason(card, item)
	for key in ["ran_out", "approve", "reject"]:
		if str(plain.get(key, "")) != "":
			Kit.paragraph(card, str(plain[key]), "Callout", Tokens.PRIMARY).name = "Room_" + key
	decision_row(card, item, "Give it more room")

## A finished Lab task asks to merge into the project: the summary, the checks, the exact commit.
func lab_merge(card: VBoxContainer, item: Dictionary, who: String) -> void:
	var payload: Dictionary = item["payload"]
	top_line(card, item, "%s's change is ready for review · a change to %s" % [who, str(payload.get("project_name", "the data project")).replace("the ", "your ")])
	title(card, str(payload.get("title", "")))
	waiting_reason(card, item)
	if str(payload.get("asks_because", "")) != "":
		# Code that reaches the network, runs programs or evaluates code asks once (lab_merge.refusal, DECISIONS 168).
		Kit.status_line(card, "Asks you because " + str(payload["asks_because"]), Tokens.NEEDS_YOU).name = "AsksBecause"
	if str(payload.get("summary", "")) != "":
		Kit.paragraph(card, Markdown.plain_text(payload["summary"]), "Body", Tokens.PRIMARY).name = "Summary"
	var plain := Kit.flow(card)
	plain.name = "PlainFacts"
	var files: Array = payload.get("stat", {}).get("files", [])
	Kit.chip(plain, "%s changed" % Records.files_text(files.size()), Tokens.INK, "\n".join(PackedStringArray(files)))
	var tests := tests_words(payload.get("checks", {}))
	Kit.chip(plain, tests[0], tests[1])
	var run: Dictionary = ui.sidecar.runs.get(payload.get("run_id", ""), {"id": payload.get("run_id", "")})
	Kit.evidence_row(card, ui, run, ui.show_approvals)
	explanation(card, "Applying merges exactly commit %s into the branch your project's checkout has out, after Hyprtown checks again that it touches only what %s may change. It waits if you have uncommitted work there. Nothing is pushed. Rejecting deletes the change." % [str(payload.get("sha", "")).left(8), who])
	decision_row(card, item, "Apply this change")
	var sites: Array = payload.get("allow_sites", []) if payload.get("allow_sites") is Array else []
	if not sites.is_empty():
		# It asks only because of sites not on this desk's list (DECISIONS 222): one press applies it and allows them,
		# so the same sites never ask again. Raising a permission: confirmed outside the game like the merge itself.
		var allow_words := ", ".join(PackedStringArray(sites))
		explanation(card, "It asks only because its code names %s, not on this desk's allowed sites. Approve and allow adds them (and their subdomains) to the sites its code may download from, then applies this change." % allow_words)
		var row: Node = card.find_child("Decision", true, false)
		var allow := Kit.button(row, "Approve and allow these sites for this desk", Callable(), "Ghost")
		allow.name = "ApproveAllow"
		allow.tooltip_text = allow_words
		var approve: Button = row.find_child("Approve", false, false)
		var reject: Button = row.find_child("Reject", false, false)
		var sending: Label = row.find_child("Sending", false, false)
		allow.pressed.connect(decide.bind(str(item["id"]), true, approve, reject, sending, "allow_sites", allow))

## A desk's agent asks for sites its code may download from or API keys its scripts may use (DECISIONS 222): the
## server's plain lines (what approving adds, how to store each key) and its reason, in its words.
func project_access(card: VBoxContainer, item: Dictionary, who: String) -> void:
	var payload: Dictionary = item["payload"]
	top_line(card, item, "%s asks for more at its desk · %s" % [who, str(payload.get("project_name", ""))])
	title(card, str(item.get("summary", "")))
	if str(payload.get("why", "")) != "":
		Kit.paragraph(card, "Why: " + str(payload["why"]), "Body", Tokens.PRIMARY).name = "Why"
	var plain: Array = payload.get("plain", []) if payload.get("plain") is Array else []
	for index in plain.size():
		Kit.paragraph(card, str(plain[index]), "Callout", Tokens.PRIMARY).name = "Plain_%d" % index
	decision_row(card, item, "Approve")

## A part of the work order: a small heading.
func work_order_heading(card: VBoxContainer, node_name: String, words: String) -> void:
	Kit.label(card, words, "Caption", Tokens.SECONDARY).name = node_name

## Where a task stops for you, from what the charter gives `contractor_id` (the server's record): asking Genesis when
## only you can settle something (genesis.ask), always the finished change, and GitHub again when it may publish.
func ask_points(contractor_id: String, who: String) -> PackedStringArray:
	var grants: Dictionary = ui.sidecar.charter_record(contractor_id).get("grants", {})
	var points := PackedStringArray()
	if grants.has("genesis.ask"):
		points.append("If something only you can settle comes up, %s asks Genesis, who brings it to you; the work waits, spending nothing, until it's answered." % who)
	points.append("When it's finished, you look at the change and decide whether to apply it. Nothing in your world changes before that.")
	if str(grants.get("github.publish", "")) == "ask":
		points.append("Sending the change to GitHub asks you again.")
	return points

## A finished task asks to merge: what changed, how the checks went, the exact commit, and the evidence.
func task_merge(card: VBoxContainer, item: Dictionary, who: String) -> void:
	var payload: Dictionary = item["payload"]
	var sha := str(payload.get("sha", "")).left(8)
	top_line(card, item, "%s's change is ready for review · a change to this game" % who)
	title(card, payload["title"])
	waiting_reason(card, item)
	# What it does to tests that were already there, from the diff (sidecar automerge.test_changes): such a change
	# asks whatever the contractor's level (DECISIONS 163), so it is said first, before the rest of the change.
	var tests_changed: Array = payload.get("tests_changed", []) if payload.get("tests_changed") is Array else []
	if not tests_changed.is_empty():
		var lines := PackedStringArray(tests_changed.map(func(line): return str(line)))
		Kit.status_line(card, "\n".join(lines), Tokens.NEEDS_YOU, "Callout", Tokens.PRIMARY).name = "TestsChanged"
	if str(payload.get("summary", "")) != "":
		Kit.paragraph(card, Markdown.plain_text(payload["summary"]), "Body", Tokens.PRIMARY).name = "Summary"
	# Genesis' note at the review (sidecar checkins.py): its words, from the run, never part of what merging applies.
	var notes: Array = ui.sidecar.runs.get(payload.get("run_id", ""), {}).get("checkins", []).filter(func(entry):
		return entry.get("milestone", "") == "review" and str(entry.get("note", "")) != "")
	if not notes.is_empty():
		# Drawn as the Work tab draws Genesis' notes: its circle beside its labelled words.
		var note := Kit.row(card, 8)
		note.name = "GenesisNote"
		var genesis: Dictionary = ui.world.contractor_record("genesis")
		if not genesis.is_empty():
			Kit.avatar(note, genesis, 22).size_flags_vertical = Control.SIZE_SHRINK_BEGIN
		var words := Kit.column(note, 2)
		words.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		Kit.label(words, "Genesis' note", "Caption", Tokens.SECONDARY)
		Kit.paragraph(words, str(notes[-1]["note"]), "Callout", Tokens.PRIMARY)
	# Plain words first (usability fix 3): how much changed and whether the automatic tests passed, never fewer facts
	# than the record (a failed or skipped test says so here too); the commit and file counts under Details.
	var plain := Kit.flow(card)
	plain.name = "PlainFacts"
	var files: int = payload.get("stat", {}).get("files", []).size()
	Kit.chip(plain, "%s changed" % Records.files_text(files), Tokens.INK, "\n".join(PackedStringArray(payload.get("stat", {}).get("files", []))))
	var tests := tests_words(payload.get("checks", {}))
	Kit.chip(plain, tests[0], tests[1])
	var run: Dictionary = ui.sidecar.runs.get(payload.get("run_id", ""), {"id": payload.get("run_id", "")})
	Kit.evidence_row(card, ui, run, ui.show_approvals)
	explanation(card, "Applying puts exactly this version of %s's change into your copy of the game, after Hyprtown checks again that it only touches what %s may change. You can try it in a separate window first. Rejecting throws the change away." % [who, who])
	var exact := details(card)
	var facts := Kit.flow(exact)
	Kit.review_chips(facts, payload.get("stat", {}), payload.get("checks", {}))
	Kit.chip(facts, "commit %s" % sha, Tokens.INK, "Branch %s. Merging applies exactly this commit." % payload.get("branch", ""))
	Kit.paragraph(exact, "Merging applies exactly commit %s to the branch your repository has checked out, once the Hyprtown server has checked again that it touches only permitted files. Rejecting deletes the change." % sha, "Caption").name = "ExactExplanation"
	decision_row(card, item, "Apply this change")

## Genesis drafts a contractor: exactly what would exist, with which capabilities and instructions.
## Add a project (projects.py, DECISIONS 176): the exact entry, what it grants in plain words (the server's, from the
## entry), the persona its agent gets, and the dry run of its checks in the sandbox. Always waits for you: approving it
## gives a new agent write access to another of your repositories.
func project_add(card: VBoxContainer, item: Dictionary, who: String) -> void:
	var payload: Dictionary = item["payload"]
	var entry: Dictionary = payload.get("entry", {}) if payload.get("entry") is Dictionary else {}
	var agent: Dictionary = entry.get("agent", {}) if entry.get("agent") is Dictionary else {}
	top_line(card, item, ("You asked %s to add a project" if str(payload.get("asked_by", "")) == "you" else "%s asks to add a project") % who)
	title(card, "%s — %s at a desk" % [str(entry.get("name", "")), str(agent.get("name", ""))])
	Kit.paragraph(card, "%s · %s" % [str(entry.get("path", "")), str(entry.get("purpose", ""))], "Callout", Tokens.SECONDARY).name = "Where"
	work_order_heading(card, "GrantsHeading", "What approving lets it do")
	var grants := Kit.column(card, 4)
	grants.name = "Grants"
	for line in payload.get("grants", []):
		Kit.paragraph(grants, "· " + str(line), "Callout", Tokens.PRIMARY)
	work_order_heading(card, "DryRunHeading", "Its checks, run once now on the project as it is")
	dry_run_chips(card, payload)
	Kit.label(card, "Persona · becomes its instructions", "Caption", Tokens.SECONDARY)
	surface(card, str(payload.get("persona", "")))
	var exact := details(card)
	Kit.paragraph(exact, JSON.stringify(entry, "  "), "Caption").name = "Entry"
	explanation(card, "Approving writes exactly this entry to your own ~/.agent-agora/projects.json and creates %s with these permissions only, at a desk in the office. Change or remove it there; rejecting adds nothing." % str(agent.get("name", "its agent")))
	decision_row(card, item, "Approve and add")

## A project's checks as the server's dry run left them, a chip each (project.add and project.new).
func dry_run_chips(card: VBoxContainer, payload: Dictionary) -> void:
	var dry: Dictionary = payload.get("dry_run", {}) if payload.get("dry_run") is Dictionary else {}
	var outcome := Kit.flow(card)
	outcome.name = "DryRun"
	if not dry.get("ran", false):
		Kit.chip(outcome, "Didn't run: " + str(dry.get("detail", "unknown")), Tokens.FAILED)
	else:
		for step in dry.get("steps", []):
			Kit.chip(outcome, "%s · %s" % [str(step.get("name", "")), str(step.get("summary", ""))],
				Tokens.SUCCESS if step.get("passed", false) else Tokens.FAILED, str(step.get("excerpt", "")))
		if dry.get("steps", []).is_empty():
			Kit.chip(outcome, "No checks set: nothing stops a change", Tokens.NEEDS_YOU)

## Start a new project from a conversation (projects.py ProjectStarts, DECISIONS 188): the folder it makes, what
## approving does step by step, what its agent may do, the checks tried on the exact scaffold, the first job, and the
## entry and every file under Details, all in the server's words. Confirmed outside the game (the line above says how).
func project_new(card: VBoxContainer, item: Dictionary, who: String) -> void:
	var payload: Dictionary = item["payload"]
	var entry: Dictionary = payload.get("entry", {}) if payload.get("entry") is Dictionary else {}
	var agent: Dictionary = entry.get("agent", {}) if entry.get("agent") is Dictionary else {}
	top_line(card, item, "You asked %s to start a new project" % who)
	title(card, "Start a new project: %s" % str(entry.get("name", "")))
	Kit.paragraph(card, "%s · %s" % [str(payload.get("folder", "")), str(entry.get("purpose", ""))], "Callout", Tokens.SECONDARY).name = "Where"
	work_order_heading(card, "DoesHeading", "What approving does")
	var does := Kit.column(card, 4)
	does.name = "Does"
	for line in payload.get("does", []):
		Kit.paragraph(does, "· " + str(line), "Callout", Tokens.PRIMARY)
	work_order_heading(card, "GrantsHeading", "What %s may do" % str(agent.get("name", "its agent")))
	var grants := Kit.column(card, 4)
	grants.name = "Grants"
	for line in payload.get("grants", []):
		Kit.paragraph(grants, "· " + str(line), "Callout", Tokens.PRIMARY)
	work_order_heading(card, "DryRunHeading", "Its checks, tried now on exactly these files")
	dry_run_chips(card, payload)
	var job: Dictionary = payload.get("first_job", {}) if payload.get("first_job") is Dictionary else {}
	work_order_heading(card, "FirstJobHeading", "Its first job: " + str(job.get("title", "")))
	var plan := Kit.column(card, 4)
	plan.name = "FirstJob"
	Kit.paragraph(plan, str(job.get("goal", "")), "Callout", Tokens.PRIMARY)
	for step in job.get("plan", []):
		Kit.paragraph(plan, "· " + str(step), "Callout", Tokens.SECONDARY)
	var exact := details(card)
	Kit.paragraph(exact, JSON.stringify(entry, "  "), "Caption").name = "Entry"
	var files: Dictionary = payload.get("files", {}) if payload.get("files") is Dictionary else {}
	for path in files:
		Kit.label(exact, str(path), "Caption", Tokens.SECONDARY)
		surface(exact, str(files[path]))
	Kit.label(exact, "Persona · becomes its instructions", "Caption", Tokens.SECONDARY)
	surface(exact, str(payload.get("persona", "")))
	explanation(card, "Approving makes exactly this folder, these files and this entry, and creates %s with these permissions only. Nothing is pushed. Rejecting makes nothing." % str(agent.get("name", "its agent")))
	decision_row(card, item, "Start it")

func contractor_create(card: VBoxContainer, item: Dictionary, who: String) -> void:
	var payload: Dictionary = item["payload"]
	top_line(card, item, "%s asks to create a contractor" % who)
	title(card, "%s — %s" % [payload["name"], payload["role"]])
	Kit.paragraph(card, payload["description"], "Body", Tokens.PRIMARY)
	Kit.paragraph(card, "Why: " + payload["reason"], "Callout")
	var granted := Kit.flow(card)
	granted.name = "Capabilities"
	for capability_id in payload["capabilities"]:
		Kit.chip(granted, "%s · %s" % [ui.sidecar.capability(capability_id).get("label", capability_id), Records.mode_text("allow")], Tokens.SUCCESS)
	if payload["capabilities"].is_empty():
		Kit.chip(granted, "No capabilities beyond conversation", Tokens.OFFLINE)
	Kit.label(card, "Persona · becomes its instructions", "Caption", Tokens.SECONDARY)
	surface(card, payload["persona"])
	explanation(card, "Approving creates exactly this draft. Neither %s nor %s can change its capabilities afterwards. Rejecting discards the draft." % [who, payload["name"]])
	decision_row(card, item, "Approve and create")

# ---- plain words (usability fix 3) ---------------------------------------------------------------

## What a task may cost, as people pay for it: "Costs at most $1.00, billed to your Anthropic account" (fix 9).
func cost_words(budget: float) -> String:
	return "Costs at most $%.2f, billed to your Anthropic account" % budget

## The automatic tests in one chip, from the same record Kit.review_chips() reads, failures included: [words, tone].
static func tests_words(checks: Dictionary) -> Array:
	if checks.get("fake", false):
		return ["Automatic tests not run (offline test model)", Tokens.OFFLINE]
	if not checks.get("ran", true):
		return ["Automatic tests didn't run", Tokens.FAILED]
	var steps: Array = checks.get("steps", [])
	if steps.is_empty() and not checks.has("passed"):
		return ["Automatic tests unknown", Tokens.OFFLINE]
	var passed: bool = checks.get("passed", false) if steps.is_empty() else steps.all(func(step): return step.get("passed", false))
	return ["Automatic tests passed", Tokens.SUCCESS] if passed else ["Automatic tests failed", Tokens.FAILED]

## A card's exact technical facts, one click away (usability fix 3): a quiet "Details" button and the column it shows.
## The facts are there in full, only folded; a reader who wants them never has to go elsewhere.
func details(card: VBoxContainer) -> VBoxContainer:
	var toggle := Kit.button(card, "Details", Callable(), "InlineQuiet")
	toggle.name = "Details"
	toggle.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	toggle.tooltip_text = "The exact technical facts: the commit, the branch, the files and the rules it was checked against"
	var column := Kit.column(card, 6)
	column.name = "Exact"
	column.visible = false
	toggle.pressed.connect(func():
		column.visible = not column.visible
		toggle.text = "Hide details" if column.visible else "Details")
	return column

# ---- card parts ---------------------------------------------------------------------------

## Who asks, in a sentence, and when.
func top_line(card: VBoxContainer, item: Dictionary, sentence: String) -> void:
	var line := Kit.row(card, 8)
	line.name = "Asker"
	var record: Dictionary = ui.world.contractor_record(item["requested_by"])
	if not record.is_empty():
		Kit.avatar(line, record, 24)
	var said := Kit.label(line, sentence, "Caption", Tokens.SECONDARY)
	said.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	said.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	said.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	var when := Kit.label(line, Records.format_time(str(item.get("requested_at", ""))), "Caption", Tokens.TERTIARY)
	when.size_flags_vertical = Control.SIZE_SHRINK_CENTER

func title(card: VBoxContainer, text: String) -> void:
	Kit.paragraph(card, text, "Headline", Tokens.PRIMARY).name = "Title"

## An approval that was tried but can't take effect yet (uncommitted changes, a busy contractor) says why.
func waiting_reason(card: VBoxContainer, item: Dictionary) -> void:
	if str(item.get("error", "")) != "":
		Kit.status_line(card, "Not yet: " + item["error"], Tokens.FAILED, "Callout", Tokens.chip_text(Tokens.FAILED)).name = "NotYet"

## Dense text someone must read before deciding (a brief, a persona), on the opaque reading surface.
func surface(card: VBoxContainer, text: String) -> void:
	Kit.paragraph(Kit.card(card, "Surface"), text, "Body", Tokens.PRIMARY)

## What deciding does. Secondary, not tertiary: it states consequences (a deleted change, the exact commit
## merged), which must stay readable over bright scenes.
func explanation(card: VBoxContainer, text: String) -> void:
	Kit.paragraph(card, text, "Caption").name = "Explanation"

## Reject and approve, right-aligned at the bottom, with the state of a decision in flight beside them. Once a
## confirmation outside the game waits for this request, Approve becomes "Open it again": pressing it opens that same
## confirmation once more and never cancels the one already open (sidecar outside.py, DECISIONS 220).
func decision_row(card: VBoxContainer, item: Dictionary, approve_text: String) -> void:
	# A flow, ending at the right: a third button (Approve and allow) or a narrow window wraps it rather than widening it.
	var row := Kit.flow(card, 8)
	row.name = "Decision"
	row.alignment = FlowContainer.ALIGNMENT_END
	var sending := Kit.label(row, "", "Callout", Tokens.SECONDARY)
	sending.name = "Sending"
	sending.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	sending.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	sending.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	sending.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	sending.clip_text = true
	var reject := Kit.button(row, "Reject", Callable(), "Destructive")
	reject.name = "Reject"
	var waiting_outside: bool = str(item.get("confirm_outside", "")) != "" and item.get("outside") is Dictionary
	var approve := Kit.button(row, "Open it again" if waiting_outside else approve_text, Callable(), "Primary")
	approve.name = "Approve"
	if waiting_outside:
		sending.text = "Waiting for your confirmation outside the game"
		approve.tooltip_text = "Opens the waiting confirmation in your browser again. The notification or page already open still works."
	reject.pressed.connect(decide.bind(str(item["id"]), false, approve, reject, sending))
	approve.pressed.connect(decide.bind(str(item["id"]), true, approve, reject, sending))

## Both buttons wait while the decision goes out; nothing on the card claims it took effect.
## `option`: the card's second way to approve (its payload's options, e.g. "allow_sites"), with its own button.
func decide(approval_id: String, approve: bool, approve_button: Button, reject_button: Button, sending: Label, option: String = "", option_button: Button = null) -> void:
	approve_button.disabled = true
	reject_button.disabled = true
	if option_button != null:
		option_button.disabled = true
	sending.text = "Opening it again…" if approve and approve_button.text == "Open it again" else "Sending your decision…"
	send_decision.call_deferred(approval_id, approve, approve_button, reject_button, sending, option, option_button)

func send_decision(approval_id: String, approve: bool, approve_button: Button, reject_button: Button, sending: Label, option: String = "", option_button: Button = null) -> void:
	if ui.sidecar.resolve(approval_id, approve, option):
		# The card stays as it is until the server's update redraws the page.
		ui.toast("Decision sent.")
		return
	if is_instance_valid(sending):
		sending.text = "Not sent: the Hyprtown server is offline"
	for button in [approve_button, reject_button, option_button]:
		if button != null and is_instance_valid(button):
			button.disabled = false

# ---- recent decisions ---------------------------------------------------------------------------

func recent_decisions(content: Control, decided: Array) -> void:
	var card := Kit.card(content)
	card.get_parent().name = "RecentDecisions"
	Kit.label(card, "Recent decisions", "Subhead")
	for item in decided:
		var row := Kit.row(card, 8)
		row.name = "Decided_" + str(item["id"])
		var holder := Control.new()
		holder.custom_minimum_size = Vector2(8, 8)
		holder.mouse_filter = Control.MOUSE_FILTER_IGNORE
		row.add_child(holder)
		Kit.status_dot(holder, decision_color(item), 8).position = Vector2(0, 5)
		var words := Kit.column(row, 2)
		words.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		Kit.paragraph(words, "%s · %s" % [decision_word(item), item.get("summary", "")], "Callout")
		if str(item.get("error", "")) != "":
			Kit.paragraph(words, str(item["error"]), "Caption", Tokens.chip_text(Tokens.FAILED))
		if str(item.get("outcome", {}).get("summary", "")) != "":
			Kit.paragraph(words, str(item["outcome"]["summary"]), "Caption").name = "Outcome"
		var when := Kit.label(row, Records.format_time(str(item.get("decided_at", item.get("requested_at", "")))), "Caption", Tokens.TERTIARY)
		when.size_flags_vertical = Control.SIZE_SHRINK_BEGIN

## Who decided says where: the charter on its own, or you from your phone (relay.py), besides you here.
func decision_word(item: Dictionary) -> String:
	if item.get("withdrawn", false):
		return "Withdrawn"  # the Agora server retired a request that no longer applied; nobody decided it
	var phone: bool = item.get("decided_by", "") == "you (phone)"
	match item["status"]:
		"approved":
			if item.get("decided_by", "") == "charter":
				return "Approved by the charter"
			if str(item.get("decided_by", "")).begins_with("job "):
				return "Covered by its job"  # a job's run, under the job you approved once (Charter.cover)
			return "Approved from your phone" if phone else "Approved"
		"rejected":
			return "Rejected from your phone" if phone else "Rejected"
		"failed":
			return "Failed"
	return str(item["status"]).capitalize()

func decision_color(item: Dictionary) -> Color:
	match item["status"]:
		"approved":
			return Tokens.SUCCESS
		"failed":
			return Tokens.FAILED
	return Tokens.OFFLINE
