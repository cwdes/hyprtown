extends RefCounted
## "Since you left": what happened while you were away (the game closed, or idle in an open world), from the Agora
## server's records (scripts/away.gd keeps the digest; sidecar/agora_sidecar/away.py builds it; DECISIONS 258). One page,
## opened on request (the coming-back toast's Open, Genesis' page, Work), in the order you need it:
## - Health first, when there is any: what couldn't run and for how long (Claude Code, the Agora server off or paused,
##   work waiting on the plan's limit, the phone), in plain words with what clears it.
## - Came back: one row per request whose job changed, its answer first (a private lane's counts only), its one status
##   (where it stands now, from the jobs the world holds) and how many tries folded into it; it opens the job's page.
##   A run of no job is a row of its own, as before.
## - Needs you: what waits on you now (cards, questions, a job that asks you), each opening Work there.
## - Missed while you were away (presence.py's list), less what a job's row above already covers.
## - Also: the rest, compact (notices, mail, decisions made and questions answered meanwhile), each
##   linking to its record; then what agents keep watching for you, and what was spent.
## What a row says happened comes from the digest; the chip beside it is where that record stands now.
##   Content > [Offline], [Health > Health_<n>...], [CameBack > Job_<id>..., Item_<run>..., MoreJobs],
##   [NeedsYou > [OpenWork], Need_<id>..., MoreNeeds], [Missed > [ClearMissed, Missed_<id> [OpenMissed]...]],
##   [Also > Item_<id>..., MoreNews], [WatchesKept], Spent
const Tokens = preload("res://scripts/ui/tokens.gd")
const Kit = preload("res://scripts/ui/kit.gd")
const Records = preload("res://scripts/ui/records.gd")
const Away = preload("res://scripts/away.gd")
const WorkPage = preload("res://scripts/ui/pages/work.gd")
const SPEAKER := "genesis"
## Needs you rows shown before "And n more in Work", and Also rows before "Show n more".
const NEEDS_SHOWN := 4
const NEWS_SHOWN := 6
## Kinds Also leaves out: runs are Came back's, and Genesis' rounds are on its page and the board.
const NOT_NEWS := ["run", "round"]

var ui: CanvasLayer
## The chip each row shows, by item id, to redraw only when a record's state changes.
var chips := {}
## "Show n more" pressed on Also (kept across redraws).
var all_news := false

func setup(owner_ui: CanvasLayer) -> void:
	ui = owner_ui
	# Approvals and the connection already redraw the open page (interface.gd); runs and jobs are followed here.
	ui.sidecar.run_changed.connect(func(_run: Dictionary): follow())
	ui.sidecar.jobs_changed.connect(func(_jobs: Dictionary): follow(true))

func show(animate: bool = true) -> void:
	var away = ui.world.away
	var news: Dictionary = away.digest
	away.opened()
	ui.shell.begin("Since you left", {"subtitle": subtitle(news), "view": "since", "animate": animate})
	chips.clear()
	if news.is_empty():
		missed({})
		# Nothing happened, but that never reads as "nothing needs you" while requests still wait (usability fix 13).
		var waiting := still_waiting()
		var empty := Kit.empty_state(ui.content, "Nothing new since you left" if waiting == 0
			else "Nothing new, but %d still wait%s for you" % [waiting, "s" if waiting == 1 else ""],
			"When you come back to the world, what happened while you were away is here, from the records.",
			ui.world.contractor_record(SPEAKER))
		empty.size_flags_vertical = Control.SIZE_EXPAND_FILL
		if waiting > 0:
			var go := Kit.button(empty, "Work →", ui.show_work, "Small")
			go.name = "StillWaiting"
			go.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
		watching()
		return
	if not ui.sidecar.is_ready():
		Kit.status_line(ui.content, "The Hyprtown server is offline: this is what it last told the world, and where things stood then.",
			Tokens.OFFLINE).name = "Offline"
	health(Away.health_of(news))
	var covered := came_back(news)
	needs_you()
	missed(covered)
	also(news)
	watching()
	spent(news)

## Requests and questions waiting for you now, as Work counts them (0 while offline: unknown).
func still_waiting() -> int:
	return ui.work_page.waiting_count()

## "From Today 18:02 to Today 21:12 · 3 h 10 min".
func subtitle(news: Dictionary) -> String:
	if news.is_empty():
		return ""
	var start := str(news.get("since", ""))
	var end := str(news.get("until", ""))
	return "From %s to %s · %s" % [Records.format_time(start), Records.format_time(end), Away.duration_words(Away.unix(end) - Away.unix(start))]

## A record behind the page changed while it is open: redraw it if a chip would change (any job's change, `always`).
func follow(always: bool = false) -> void:
	if ui.current_view != "since" or not ui.modal.visible:
		return
	if always and not (ui.world.away.digest.get("jobs", []) as Array).is_empty():
		ui.refresh_view()
		return
	for item in ui.world.away.digest.get("items", []):
		if chips.has(item.get("id", "")) and state_now(item)[0] != chips[item["id"]]:
			ui.refresh_view()
			return

# ---- the page's parts ------------------------------------------------------------------------------------------

## A section: its heading (and, quietly, how many), then its rows.
func section(section_name: String, words: String, count: int = -1) -> VBoxContainer:
	var box := Kit.column(ui.content, 6)
	box.name = section_name
	var line := Kit.row(box, 8)
	line.name = "Heading"
	Kit.label(line, words, "Subhead")
	if count >= 0:
		Kit.label(line, str(count), "Subhead", Tokens.TERTIARY)
	return box

## What couldn't run, first: a dot (amber while it still holds or something clears it, grey once it's over), when, and
## in a caption why and what clears it.
func health(entries: Array) -> void:
	if entries.is_empty():
		return
	var card := Kit.card(ui.content)
	card.get_parent().name = "Health"
	for index in entries.size():
		var entry: Dictionary = entries[index]
		var words := health_words(entry)
		var column := Kit.column(card, 2)
		column.name = "Health_%d" % index
		var line := Kit.status_line(column, words[0], Tokens.NEEDS_YOU if entry.get("now", false) or words[2] else Tokens.OFFLINE,
			"Callout", Tokens.PRIMARY)
		if words[2]:
			Kit.button(line, "About", ui.show_about, "Small").name = "Fix"
		if words[1] != "":
			var why := Kit.paragraph(column, words[1], "Caption")
			why.name = "Why"

## [what and when, why and what clears it, whether About has the fix] for one thing that couldn't run.
func health_words(entry: Dictionary) -> Array:
	var start := str(entry.get("from", ""))
	var end := str(entry.get("to", ""))
	var now: bool = entry.get("now", false)
	var span := ""
	if start != "" and end != "" and start != end and not now:
		span = " from %s to %s" % [Away.clock_words(start), Away.clock_words(end)]
	elif start != "" and not now:
		span = " at %s" % Away.clock_words(start)
	elif start != "":
		span = ", since %s" % Away.clock_words(start)
	var count := int(entry.get("count", 0))
	var detail := str(entry.get("detail", ""))
	var clears := str(entry.get("clears", ""))
	match str(entry.get("kind", "")):
		"claude_code":
			# The runs that ended on it, first to last, and when one next got through: between them nobody tried.
			var runs := "%d run%s ended on it: " % [count, "" if count == 1 else "s"] if count > 0 else ""
			var back := str(entry.get("back", ""))
			var again := "The next run, at %s, got through." % Away.clock_words(back) if back != "" else ""
			return [("Claude Code can't run" if now else "Claude Code couldn't run") + span,
				join_words([runs + detail, again, clears]), clears.contains("About")]
		"server_off", "paused":
			var paused := str(entry.get("kind", "")) == "paused"
			var length := " · " + Away.duration_words(Away.unix(end) - Away.unix(start)) if start != "" and end != "" else ""
			var why := "It was stopped. Nothing ran meanwhile: no jobs, no mail checks, no replies."
			if detail == "lost":
				why = "It ended without stopping (a crash, a forced kill or the computer losing power), so this starts at its last sign of life. Nothing ran meanwhile."
			elif paused:
				why = "The computer was probably asleep. Nothing ran meanwhile."
			return [("The Hyprtown server was paused" if paused else "The Hyprtown server was off") + span + length, why, false]
		"plan_limit":
			var jobs := "%d job%s" % [count, "" if count == 1 else "s"] if count > 0 else "Work"
			if now:
				return ["%s wait%s on your Claude plan's limit" % [jobs, "s" if count == 1 else ""]
					+ (" until %s" % Away.clock_words(end) if end != "" else ""),
					"Your Claude plan's usage limit was reached. Nothing to do: %s on by itself%s." % ["it goes" if count <= 1 else "they go",
						" then" if end != "" else " when it resets"], false]
			return ["Work waited on your Claude plan's limit" + span,
				"%s paused, not counted against %s limits, and went on once the plan reset." % [jobs, "its" if count <= 1 else "their"], false]
		"phone":
			var waiting := " %d message%s wait to go." % [count, "" if count == 1 else "s"] if count > 0 else ""
			return ["Your phone can't be reached", join_words([detail + waiting, clears]), true]
	return [str(entry.get("kind", "Something couldn't run")).capitalize(), detail, false]

static func join_words(parts: Array) -> String:
	return " ".join(PackedStringArray(parts.map(func(part): return str(part).strip_edges()).filter(func(part): return part != "")))

## Came back: one row per request, answer first, newest first; then the runs of no job. Returns the job ids the rows
## cover (their earlier attempts too), so Missed and Also don't say them again.
func came_back(news: Dictionary) -> Dictionary:
	var rows: Array = news.get("jobs", [])
	# Runs of no job; a run of a request past the listed rows is counted in "And n more in Work".
	var runs: Array = (news.get("items", []) as Array).filter(func(item): return item.get("kind") == "run" \
		and str(item.get("job_id", "")) == "" and str(item.get("unlisted_job", "")) == "")
	var covered := {}
	for row in rows:
		covered[str(row.get("id", ""))] = true
		for attempt in row.get("attempts", []):
			covered[str(attempt)] = true
	if rows.is_empty() and runs.is_empty():
		return covered
	var box := section("CameBack", "Came back", rows.size() + runs.size() + int(news.get("jobs_more", 0)))
	for row in rows:
		job_row(box, row)
	runs.reverse()  # newest first, as the jobs
	for item in runs:
		item_row(box, item)
	if int(news.get("jobs_more", 0)) > 0:
		var more := Kit.button(box, "And %d more in Work →" % int(news["jobs_more"]), ui.show_work, "InlineQuiet")
		more.name = "MoreJobs"
		more.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	return covered

## One request: its agent, its answer (two lines at most), then who, what you asked, when and how many tries, and where
## it stands now. Opening it opens the job's page, and what you missed about it is had.
func job_row(list: Control, row: Dictionary) -> void:
	var id := str(row.get("id", ""))
	var agent := str(row.get("agent_id", ""))
	var button := Kit.row_button(list, "Job_" + id, open_job.bind(row), 84)
	var line := Kit.row_content(button)
	var record: Dictionary = ui.world.contractor_record(agent)
	if not record.is_empty():
		Kit.avatar(line, record, 28)
	var texts := Kit.column(line, 2)
	texts.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	texts.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	var said := answer_of(row)
	var answer := Kit.paragraph(texts, said, "Body", Tokens.PRIMARY)
	answer.name = "Answer"
	answer.max_lines_visible = 2
	answer.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	# Who, when and how many tries before what you asked, so a narrow window trims the title, not those.
	var about := PackedStringArray([name_of(agent), Records.format_time(str(row.get("at", "")))])
	if int(row.get("tries", 1)) > 1:
		about.append("%d tries" % int(row["tries"]))
	if row.get("sample", false):
		about.append("offline test model")
	about.append("“%s”" % str(row.get("title", "")))
	var who := Kit.label(texts, " · ".join(about), "Caption", Tokens.SECONDARY)
	who.name = "About"
	who.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	who.clip_text = true
	var state := job_state(row)
	chips[id] = state[0]
	Kit.chip(line, state[0], state[1]).size_flags_vertical = Control.SIZE_SHRINK_CENTER
	Kit.disclosure(line, button)
	Kit.click_through(line)
	button.tooltip_text = "%s\n%s" % [said, " · ".join(about)]
	button.accessibility_name = "%s. %s. %s. Open" % [said, " · ".join(about), state[0]]

## The answer line: the digest's (a private lane's counts only), else where it stands in words.
func answer_of(row: Dictionary) -> String:
	var said := str(row.get("answer", "")).strip_edges()
	if said != "":
		return said
	var why := str((row.get("status", {}) as Dictionary).get("why", "")).strip_edges()
	if row.get("private", false):
		return upper_first(why if why != "" else "done") + ": its words stay at its desk."
	return upper_first(why) if why != "" else str(row.get("title", ""))

## Where a request stands now: from the job as the world holds it, else as the digest said.
func job_state(row: Dictionary) -> Array:
	var job: Dictionary = ui.work_page.job_of(str(row.get("id", "")))
	if not job.is_empty():
		return ui.work_page.state_words(job)
	var said := str((row.get("status", {}) as Dictionary).get("state", ""))
	return WorkPage.STATUS.get(said, [said.capitalize(), Tokens.OFFLINE])

## Opening a request from here: what you missed about it is had (presence.py's Missed list), and its page opens.
func open_job(row: Dictionary) -> void:
	var finds = ui.world.get("finds")
	if finds != null:
		for item in finds.missed():
			if about_job(item, covered_by(row)):
				ui.sidecar.find_report(str(item.get("id", "")), "opened")
	ui.show_job(str(row.get("id", "")))

static func covered_by(row: Dictionary) -> Dictionary:
	var ids := {str(row.get("id", "")): true}
	for attempt in row.get("attempts", []):
		ids[str(attempt)] = true
	return ids

## Whether a find is about one of these jobs: its subject (presence.py, DECISIONS 256), else its card (a job, or a run
## of one).
func about_job(find: Dictionary, jobs: Dictionary) -> bool:
	var subject := str(find.get("subject", ""))
	if subject.begins_with("job:"):
		return jobs.has(subject.trim_prefix("job:"))
	var card: Dictionary = find.get("card", {}) if find.get("card") is Dictionary else {}
	match str(card.get("kind", "")):
		"job":
			return jobs.has(str(card.get("id", "")))
		"run":
			return jobs.has(str(ui.work_page.job_of_run(str(card.get("id", ""))).get("id", "-")))
	return false

## Needs you: what waits on you now, from the server's records as the world holds them (Work's own count), each row
## opening Work there, where it is decided or answered.
func needs_you() -> void:
	if not ui.sidecar.is_ready():
		return
	var rows: Array = []
	for question in ui.sidecar.questions.get("items", []):
		if str(question.get("status", "")) == "with_you":
			rows.append({"id": str(question.get("id", "")), "who": str(question.get("asker", "")),
				"words": "%s asks: “%s”" % [upper_first(name_of(str(question.get("asker", "")))), str(question.get("text", ""))]})
	for approval in ui.sidecar.approvals.get("items", []):
		if str(approval.get("status", "")) == "pending":
			rows.append({"id": str(approval.get("id", "")), "who": str(approval.get("requested_by", "")),
				"words": "%s: %s" % [upper_first(name_of(str(approval.get("requested_by", "")))), str(approval.get("summary", ""))]})
	for job in ui.work_page.asking_jobs():
		rows.append({"id": str(job.get("id", "")), "who": str(job.get("agent_id", "")),
			"words": "%s: %s" % [upper_first(name_of(str(job.get("agent_id", "")))), upper_first(str(ui.work_page.status_of(job).get("why", "")))]})
	if rows.is_empty():
		return
	var box := section("NeedsYou", "Needs you", rows.size())
	var go := Kit.button(box.get_node("Heading"), "Open Work →", ui.show_work, "Small")
	go.name = "OpenWork"
	go.size_flags_horizontal = Control.SIZE_SHRINK_END | Control.SIZE_EXPAND
	for row in rows.slice(0, NEEDS_SHOWN):
		var button := Kit.row_button(box, "Need_" + str(row["id"]), ui.show_work.bind(true, str(row["id"])), 48)
		var line := Kit.row_content(button, 10)
		var record: Dictionary = ui.world.contractor_record(str(row["who"]))
		if not record.is_empty():
			Kit.avatar(line, record, 24).size_flags_vertical = Control.SIZE_SHRINK_CENTER
		var words := Kit.label(line, str(row["words"]).replace("\n", " "), "Callout", Tokens.PRIMARY)
		words.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		words.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		words.clip_text = true
		Kit.chip(line, "Waiting", Tokens.NEEDS_YOU).size_flags_vertical = Control.SIZE_SHRINK_CENTER
		Kit.disclosure(line, button)
		Kit.click_through(line)
		button.tooltip_text = str(row["words"])
		button.accessibility_name = "%s. Waiting. Open in Work" % row["words"]
	if rows.size() > NEEDS_SHOWN:
		Kit.paragraph(box, "And %d more in Work." % (rows.size() - NEEDS_SHOWN), "Caption").name = "MoreNeeds"

## Also: the rest, compact and newest first (what a request's row or Needs you already says is left out), with "Show n
## more" past NEWS_SHOWN.
func also(news: Dictionary) -> void:
	var rest: Array = (news.get("items", []) as Array).filter(func(item): return is_news(item))
	if rest.is_empty():
		return
	rest.reverse()
	var box := section("Also", "Also", rest.size() + int(news.get("more", 0)))
	var rows := Kit.column(box, 4)
	rows.name = "Rows"
	for item in rest if all_news else rest.slice(0, NEWS_SHOWN):
		item_row(rows, item, 48)
	if rest.size() > NEWS_SHOWN:
		var toggle := Kit.button(box, "Show fewer" if all_news else "Show %d more" % (rest.size() - NEWS_SHOWN), Callable(), "InlineQuiet")
		toggle.name = "MoreNews"
		toggle.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
		toggle.pressed.connect(func():
			all_news = not all_news
			ui.refresh_view())
	if int(news.get("more", 0)) > 0:
		Kit.paragraph(box, "And %d earlier, not listed here: see each agent's page." % int(news["more"]), "Caption").name = "More"

## Whether an item is Also's: not part of a request's row, not a run or a round, not a card or question that waits now
## (Needs you has those).
func is_news(item: Dictionary) -> bool:
	if str(item.get("job_id", "")) != "" or str(item.get("kind", "")) in NOT_NEWS:
		return false
	if str(item.get("kind", "")) in ["approval", "question"] and ui.sidecar.is_ready() and state_now(item)[0] == "Waiting":
		return false
	return true

## What agents keep an eye on for you now (the server's `watches` report, watches.py), whoever keeps it, each with
## Cancel. Nothing while there are none.
func watching() -> void:
	var active: Array = ui.sidecar.watches.get("items", []).filter(func(w): return str(w.get("status", "")) == "watching")
	if active.is_empty():
		return
	var card := Kit.card(ui.content)
	card.get_parent().name = "WatchesKept"
	Kit.label(card, "Watching for you", "Subhead")
	for watch in active:
		var row := Kit.row(card, 8)
		row.name = "Watch_" + str(watch.get("id", ""))
		var keeper := str(watch.get("agent_id", ""))
		var record: Dictionary = ui.world.contractor_record(keeper)
		if not record.is_empty():
			Kit.avatar(row, record, 24).size_flags_vertical = Control.SIZE_SHRINK_CENTER
		var words := Kit.paragraph(row, "%s: %s" % [upper_first(name_of(keeper)), ui.contractor_page.watch_words(watch)],
			"Body", Tokens.PRIMARY)
		words.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		var id := str(watch.get("id", ""))
		Kit.button(row, "Cancel", func():
			if ui.sidecar.cancel_watch(id):
				row.queue_free()
			else:
				ui.toast("Not cancelled: the Hyprtown server is offline."), "Small").name = "CancelWatch"

## Missed while you were away (presence.py's list): what an agent came to tell you while you weren't taking it in, newest
## first, less what a request's row above covers: who, when and what, with Open (its record; you have it then); Clear
## says you have seen them all.
func missed(covered: Dictionary) -> void:
	var finds = ui.world.get("finds")
	var items: Array = finds.missed() if finds != null else []
	ui.world.away.mark_offered()  # on this page now (in a request's row, or below): the Missed toast needn't offer them
	items = items.filter(func(item): return not about_job(item, covered))
	if items.is_empty():
		return
	var card := Kit.card(ui.content)
	var holder := card.get_parent()
	holder.name = "Missed"
	var head := Kit.row(card, 8)
	var title := Kit.label(head, "Missed while you were away", "Subhead")
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	Kit.button(head, "Clear", func():
		finds.clear_missed()
		holder.queue_free(), "Small").name = "ClearMissed"
	for item in items:
		var row := Kit.row(card, 8)
		row.name = "Missed_" + str(item.get("id", ""))
		var who := str(item.get("agent_id", ""))
		var record: Dictionary = ui.world.contractor_record(who)
		if not record.is_empty():
			Kit.avatar(row, record, 24).size_flags_vertical = Control.SIZE_SHRINK_CENTER
		var words := Kit.paragraph(row, "%s, %s: %s" % [upper_first(name_of(who)),
			Records.format_time(str(item.get("created_at", ""))), str(item.get("message", ""))], "Body", Tokens.PRIMARY)
		words.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		var open := Kit.button(row, "Open", func():
			finds.open_missed(item), "Small")
		open.name = "OpenMissed"
		open.size_flags_vertical = Control.SIZE_SHRINK_CENTER

## One thing: who, what happened and when, where it stands now, and "›" to open it.
func item_row(list: Control, item: Dictionary, height: int = 64) -> void:
	var words := describe(item)
	var row := Kit.row_button(list, "Item_" + str(item.get("id", "")), words["open"], height)
	var line := Kit.row_content(row)
	var record: Dictionary = ui.world.contractor_record(words["who"])
	if not record.is_empty():
		Kit.avatar(line, record, 28 if height > 52 else 24)
	var texts := Kit.column(line, 1)
	texts.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	texts.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	var title := Kit.label(texts, words["title"], "Callout", Tokens.PRIMARY)
	title.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	var caption := Kit.label(texts, words["caption"], "Caption", Tokens.SECONDARY)
	caption.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	var now := state_now(item)
	chips[str(item.get("id", ""))] = now[0]
	if now[0] != "":
		Kit.chip(line, now[0], now[1]).size_flags_vertical = Control.SIZE_SHRINK_CENTER
	Kit.disclosure(line, row)
	Kit.click_through(line)
	row.tooltip_text = "%s\n%s" % [words["title"], words["caption"]]
	row.accessibility_name = "%s. %s. %s. Open" % [words["title"], words["caption"], now[0]]

## What a digest item says happened: {who, title, caption, open}.
func describe(item: Dictionary) -> Dictionary:
	var when := Records.format_time(str(item.get("at", "")))
	match str(item.get("kind", "")):
		"run":
			return run_words(item, when)
		"approval":
			return approval_words(item, when)
		"question":
			return question_words(item, when)
		"report":
			# Done on its own at "Do and tell me" (charter v2, DECISIONS 140), in the record's own words.
			var doer := str(item.get("contractor_id", ""))
			return {"who": doer, "title": str(item.get("title", "")), "caption": "Done on its own and reported · " + when,
				"open": ui.show_approvals.bind(true, str(item.get("approval_id", "")))}
		"thread":
			# Agents talking (threads.py): who, about what, and the summary; it opens on the Talk page.
			var people: Array = item.get("participants", [])
			var who: String = ui.talk_page.names(people)
			var cost := float(item.get("usd", 0.0))
			return {"who": str(item.get("started_by", "")), "title": "%s talked: “%s”" % [who, item.get("title", "")],
				"caption": " · ".join(PackedStringArray([str(item.get("summary", "")), when]
					+ (["about $%.2f" % cost] if cost >= 0.01 else []))),
				"open": ui.show_thread.bind(str(item.get("id", "")))}
		"round":
			# Genesis' round (rounds.py) that did something: its own report.
			var asked := str(item.get("contractor", ""))
			var did := {"check_in": "checked in with %s", "nudge": "nudged %s", "follow_up": "followed up with %s on a quiet task",
				"delegate": "asked %s for work"}
			return {"who": "genesis", "title": upper_first("On its round, Genesis " + (did.get(str(item.get("action", "")), "did something with %s") % name_of(asked))),
				"caption": "%s · %s" % [item.get("title", ""), when],
				"open": ui.show_thread.bind(str(item["thread_id"])) if str(item.get("thread_id", "")) != ""
					else ui.show_contractor.bind("genesis")}
		"find", "watch":
			# What an agent kept an eye on for you (watches.py) and how it reached you (presence.py), in the record's
			# own line; it opens on that agent's page, where its watches are.
			var teller := str(item.get("contractor_id", ""))
			var how: String = {"delivered": "Told you in the world", "phoned": "Sent to your phone", "batched": "For your brief",
				"pending": "Waiting to tell you", "coming": "On its way to tell you", "waiting": "Waiting near you",
				"missed": "Couldn't reach you", "expired": "Watch ran out"}.get(str(item.get("status", "")), "")
			return {"who": teller, "title": "%s: %s" % [upper_first(name_of(teller)), item.get("title", "")],
				"caption": " · ".join(PackedStringArray(([how] if how != "" else []) + [when])),
				"open": ui.show_contractor.bind(teller, "profile")}
		"item":
			# A board item of no job that ended (board.py): its log is on the board.
			var assignee := str(item.get("assignee", ""))
			return {"who": assignee, "title": str(item.get("title", "")),
				"caption": "On the board · %s · %s" % [str(item.get("state", "")).capitalize(), when],
				"open": ui.show_board_item.bind(str(item.get("id", "")))}
	return {"who": "", "title": str(item.get("title", "")), "caption": when, "open": ui.show_since}

func run_words(item: Dictionary, when: String) -> Dictionary:
	var who_id := str(item.get("contractor_id", ""))
	var who := name_of(who_id)
	var title := "“%s”" % item.get("title", "")
	var said := ""
	var note := ""
	if item.get("merge", "") == "merged":
		said = "%s change %s was merged" % [Away.possessive(who), title]
		var built = item.get("built", null)
		note = "Building the world with it" if built == null else ("The world was built with it" if built else "The world didn't build with it")
	else:
		match str(item.get("ended", "")):
			"completed":
				said = "%s finished %s" % [who, title]
				note = "Its change went to review" if item.get("review", false) else "Finished"
			"failed":
				said = "%s task %s failed" % [Away.possessive(who), title]
				note = str(item.get("detail", ""))
			"interrupted":
				said = "%s task %s was interrupted" % [Away.possessive(who), title]
				note = str(item.get("detail", ""))
			"cancelled":
				said = "%s task %s was cancelled" % [Away.possessive(who), title]
			_:
				said = ("%s started %s" if item.get("started", false) else "%s worked on %s") % [who, title]
				note = "Still working when you came back" if item.get("status", "") == "running" else ""
	var parts := PackedStringArray([note] if note != "" else [])
	parts.append(when)
	if float(item.get("spent_usd", 0.0)) >= 0.01:
		parts.append("spent about $%.2f" % float(item["spent_usd"]))
	var notes := int(item.get("checkins", 0))
	if notes > 0:  # the notes themselves are on the run's Work tab
		parts.append("Genesis left %s" % ("a note" if notes == 1 else "%d notes" % notes))
	# A run of a job opens the job, where its answer and its other runs are; any other run, its agent's Work tab.
	var job: Dictionary = ui.work_page.job_of_run(str(item.get("id", "")))
	return {"who": who_id, "title": upper_first(said), "caption": " · ".join(parts),
		"open": ui.show_job.bind(str(job["id"])) if not job.is_empty() else ui.show_contractor.bind(who_id, "work")}

func approval_words(item: Dictionary, when: String) -> Dictionary:
	var who_id := str(item.get("requested_by", ""))
	var who := name_of(who_id)
	var title := str(item.get("title", ""))
	var said := ""
	match str(item.get("what", "")):
		"task.merge":
			said = "%s change is ready for review: %s" % [Away.possessive(who), title]
		"task.start":
			said = "%s asks to start work: %s" % [who, title]
		"contractor.create":
			said = "%s asks to create a contractor: %s" % [who, title]
		_:
			said = str(item.get("summary", title))
	var caption := "Arrived " + when
	if item.get("decided", false):
		# Decided while you were away (by the charter, as a rule): what was asked, and what became of it.
		said = str(item.get("summary", said))
		var by := " by the charter" if item.get("decided_by", "") == "charter" else ""
		caption = "%s%s · %s" % [str(item.get("status", "decided")).capitalize(), by, when]
		if str(item.get("outcome", "")) != "":
			caption = "%s · %s" % [item["outcome"], when]  # what it then did (a push, a merge), not just "Approved"
	return {"who": who_id, "title": upper_first(said), "caption": caption,
		"open": ui.show_approvals.bind(true, str(item.get("id", "")))}

## A question Genesis brought to you (sidecar/agora_sidecar/away.py's question items): who asked what, and whether you
## answered it then. It opens on the Approvals page, where questions that wait are answered.
func question_words(item: Dictionary, when: String) -> Dictionary:
	var who_id := str(item.get("asker", ""))
	var said := "%s asked you: “%s”" % [name_of(who_id), item.get("title", "")]
	var caption := "Genesis brought it to you " + when
	if item.get("answered", false):
		caption = "You answered it%s · %s" % [" from your phone" if str(item.get("answered_by", "")) != "you" else "", when]
	if str(item.get("run_title", "")) != "":
		caption += " · during “%s”" % item["run_title"]
	return {"who": who_id, "title": upper_first(said), "caption": caption,
		"open": ui.show_approvals.bind(true, str(item.get("id", "")))}

## Where an item's record stands now, as [words, colour]: from the server's records as the world holds them, or as the
## digest said when the world no longer holds the record.
func state_now(item: Dictionary) -> Array:
	var id := str(item.get("id", ""))
	match str(item.get("kind", "")):
		"run":
			var run: Dictionary = ui.sidecar.runs.get(id, {})
			if run.is_empty():
				return [str(Records.RUN_WORDS.get(item.get("status", ""), item.get("status", ""))).capitalize(), Tokens.OFFLINE]
			return ui.contractor_page.run_state(run)
		"approval":
			var status := str(item.get("status", ""))
			for record in ui.sidecar.approvals.get("items", []):
				if record.get("id", "") == id:
					status = str(record.get("status", status))
			match status:
				"pending":
					return ["Waiting", Tokens.NEEDS_YOU]
				"approved":
					return ["Approved", Tokens.SUCCESS]
				"failed":
					return ["Failed", Tokens.FAILED]
			return [status.capitalize(), Tokens.OFFLINE]
		"question":
			var status := str(item.get("status", ""))
			for record in ui.sidecar.questions.get("items", []):
				if record.get("id", "") == id:
					status = str(record.get("status", status))
			match status:
				"with_you":
					return ["Waiting", Tokens.NEEDS_YOU]
				"answered":
					return ["Answered", Tokens.SUCCESS]
			return [status.capitalize(), Tokens.OFFLINE]
		"report":
			for record in ui.sidecar.reports.get("items", []):
				if record.get("id", "") == id:
					return ["Seen", Tokens.OFFLINE] if record.get("read", false) else ["New", Tokens.INFO]
			return ["", Tokens.OFFLINE]
	return ["", Tokens.OFFLINE]

## What was spent in that time, at list prices, in one quiet line: tasks, conversations and Genesis' own
## check-ins and questions (each model call's tokens at list prices, as the Work tab counts a task's).
func spent(news: Dictionary) -> void:
	var money: Dictionary = news.get("spend", {})
	var total := float(money.get("usd", 0.0))
	var turns := int(money.get("chat_turns", 0))
	var said := "Spent: nothing" + ("" if ui.sidecar.live else " (the offline test model costs nothing)")
	if total >= 0.005 or turns > 0:
		var parts := PackedStringArray(["Spent about $%.2f" % total])
		for part in [["tasks", "tasks_usd"], ["conversations", "chat_usd"], ["Genesis' check-ins", "genesis_usd"]]:
			var usd := float(money.get(part[1], 0.0))
			if usd >= 0.005:
				parts.append("%s $%.2f" % [part[0], usd] + (" (%d turn%s)" % [turns, "" if turns == 1 else "s"] if part[0] == "conversations" else ""))
		said = " · ".join(parts)
	var line := Kit.paragraph(ui.content, said, "Caption", Tokens.TERTIARY)
	line.name = "Spent"
	line.tooltip_text = "Estimated from each model call's tokens at list prices, as the Work tab counts a task's."
	line.mouse_filter = Control.MOUSE_FILTER_PASS

# ---- Genesis' page -------------------------------------------------------------------------------------------

## A line on Genesis' page while there is a digest: the first thing it said, and the way here.
func entry(parent: Control) -> void:
	var away = ui.world.away
	if away == null or away.digest.is_empty():
		return
	var line := Kit.row(parent, 8)
	line.name = "SinceYouLeft"
	var said := Kit.label(line, away.headline(), "Callout", Tokens.SECONDARY)
	said.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	said.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	said.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	said.tooltip_text = away.headline()
	said.mouse_filter = Control.MOUSE_FILTER_PASS
	Kit.button(line, "Since you left →", ui.show_since, "Small").name = "SinceLink"

# ---- words ---------------------------------------------------------------------------------------------------

func name_of(contractor_id: String) -> String:
	var name := Records.contractor_name(ui.world, contractor_id)
	return "the " + name if name == "Mailman" else name

static func upper_first(text: String) -> String:
	return text.left(1).to_upper() + text.substr(1)
