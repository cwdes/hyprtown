extends Node
## What reaches you while you use a screen (DECISIONS 257, docs/plans/handback.md rule 5). Using a screen steps the
## world's chrome aside for the page (screen_use.gd) and nobody walks over meanwhile (scripts/finds.gd), so the world's
## notices come here instead, on a layer of their own above the screen's bar and its full-screen page (2D still draws
## while full screen turns the world off):
## - What needs you, as the server keeps it (pending cards, questions waiting, jobs waiting on you: the sets Work counts,
##   never live finds): something new while you are at the screen shows as a small glass card with its one line and a
##   soft chime (chimes.gd's "approval"); after CARD_SECONDS it folds to a pill, "1 needs you · Alt+J", which stays while
##   anything needs you. Several at once are one card ("3 need you") and one chime; at most one chime a minute; a card
##   that replaces another neither cards nor chimes again; nothing chimes while the talk key listens. Quiet (the bell on
##   the screen's bar) goes straight to the pill, without a chime, for the rest of the session.
## - A find of class "tell" (a job ended, a watch fired, a reply arrived): one quiet line for LINE_SECONDS, no chime, at a
##   lull (the page gave the pointer back, or LULL seconds without input to it). A find of class "decide" is the card
##   (its subject is usually waiting already; a job stuck on you may not be, and is carded all the same). News: nothing.
## A card nothing waits on (a publish or sync request, a draft for a new helper, a mail tidy) counts in the pill but
## neither cards nor chimes: only what work waits on interrupts (interrupts()).
## Where: in the room view, in the margin beside the glass when there is room (the view fills 76% of the window), from
## CLEAR_TOP down, clear of the desktop's notification cards; in a small window, at the right under the glass, up from
## the bottom edge; full screen, at the right from CLEAR_TOP down. Never near the middle of the window (a crosshair).
## The overlay takes no key; a click on its card or pill opens the answer sheet while the page doesn't hold the pointer
## (screen_use.gd), and left Alt+J does always. The sheet (answer_sheet.gd) has the input while it is open. What the overlay shows of a find is reported "previewed" (presence.py: neither delivered
## nor unseen). Leaving the screen after SUMMARY_AFTER seconds or more with two or more things waiting gives one toast,
## "While you played: 3 came back · 1 needs you" with Open (Work), and nobody walks over (or, when the coming-back toast
## is owed, away.gd's "While you were away: …" is that one toast); otherwise the one waiting walks over as usual
## (finds.gd release_held()).
##   ScreenNotices > NoticesLayer (CanvasLayer) > NoticesRoot [BackdropCopy, NoticeCard [NoticeHead [NoticeDot,
##     NoticeTitle, Keycap], NoticeText], NoticePill [PillRow [PillDot, PillText, Keycap]], NoticeLine [LineRow [LineDot,
##     LineText]], AnswerSheet (each with its glass before it)]
const Kit = preload("res://scripts/ui/kit.gd")
const Tokens = preload("res://scripts/ui/tokens.gd")
const Records = preload("res://scripts/ui/records.gd")
const Settings = preload("res://scripts/ui/settings.gd")
const Motion = preload("res://scripts/ui/motion.gd")
const AnswerSheet = preload("res://scripts/browser/answer_sheet.gd")

## A new card shows this long, then folds to the pill; a quiet line shows this long.
const CARD_SECONDS := 8.0
const LINE_SECONDS := 6.0
## At most one chime in this many seconds.
const CHIME_EVERY := 60.0
## What needs you arriving within this long of the first is one card and one chime (a burst).
const BURST := 0.6
## A lull for a quiet line: this long without input to the page (or the page not holding the pointer).
const LULL := 3.0
## Leaving after this long at the screen with two or more things waiting: one toast, and nobody walks.
const SUMMARY_AFTER := 600.0
const SUMMARY_KEY := "while_you_played"
## The coming-back toast's key (away.gd): when it is owed as you leave, it is the one toast.
const AWAY_KEY := "since"
## Everything starts this far down the window: under the bar (CHROME_TOP and its 48) and clear of the desktop's
## notification cards in the top right corner.
const CLEAR_TOP := 150.0
const CARD_WIDTH := 320.0
## In the room view the overlay keeps to the margin beside the glass when that margin is at least this wide.
const MIN_MARGIN := 200.0
## Room on each side of the overlay inside that margin, and between its pieces.
const MARGIN_PAD := 8.0
const GAP := 8.0
const PILL_HEIGHT := 36.0
const LINE_WIDTH := 420.0
## A quiet line's capsule padding, dot and gap, beside its words.
const LINE_CHROME := 44.0
## Three quiet lines waiting are one ("3 came back").
const LINES_AS_ONE := 3

## Quiet: no chime and no card, straight to the pill (the bar's bell), until the game closes.
static var quiet := false

var world: Node3D
var ui
var screen_use: Node
var layer: CanvasLayer
var root: Control
var card: PanelContainer
var card_title: Label
var card_text: Label
var pill: PanelContainer
var pill_text: Label
var pill_dot: Panel
var line: PanelContainer
var line_text: Label
var line_dot: Panel
var sheet: AnswerSheet
## Each piece's glass, and its fade under way.
var glass := {}
var _tweens := {}
## Frames left to shrink the pieces to their content again (a label's wrapped height settles a frame late).
var _refit := 0

## Subjects waiting on you when last looked ("card:<id>", "question:<id>", "job:<id>"): only new ones make a card.
var _known := {}
## Pending cards when last looked, by id: a new one in the same report as an old one of its kind and asker going is
## a replacement, which doesn't card or chime again.
var _known_cards := {}
var _known_ready := false
## Subjects carded this session (never twice), the card's subjects now, and until when it shows.
var _carded := {}
var _card_subjects: Array[String] = []
var _card_until := -1.0
var _last_chime := -INF
## What needs you, gathering into one card: [{subject, words, find}].
var _burst: Array[Dictionary] = []
var _burst_at := -1.0
## Quiet lines waiting for a lull: [{subject, text, find, tone}]; the one on show and until when.
var _lines: Array[Dictionary] = []
var _line_subject := ""
var _line_until := -1.0
## Finds previewed here (id -> true): each once; subjects carded from a find alone (not among the pending sets); subjects
## whose card was really on screen this session (not only counted in the pill).
var _previewed := {}
var _find_only := {}
var _displayed := {}
var _began := 0.0
var _clock := 0.0
## What the card last named: the sheet opens on it.
var last_subject := ""

func setup(owner_world: Node3D, controller: Node) -> void:
	world = owner_world
	ui = world.get("ui")
	screen_use = controller
	var sidecar = world.get("sidecar")
	if sidecar != null:
		sidecar.approvals_changed.connect(func(_approvals: Dictionary): on_records())
		sidecar.questions_changed.connect(func(_questions: Dictionary): on_records())
		sidecar.jobs_changed.connect(func(_jobs: Dictionary): on_records())
		sidecar.board_changed.connect(func(_board: Dictionary): on_records())
		sidecar.finds_changed.connect(on_finds)
		sidecar.state_changed.connect(func(_state: String, _detail: String): on_records())
	set_process(false)

func in_use() -> bool:
	return screen_use != null and screen_use.in_use()

# ---- what waits on you ----------------------------------------------------------------------------------------------

## What waits on you, oldest first, as the server keeps it (the sets Work counts: work.gd waiting_count()): each {subject,
## kind "question" | "card" | "job", id, record, at, words, private}. A job's question (a question with a job_id) is the
## job's: "job:<id>", answered on its board item. Nothing while the server is away.
func pending() -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	var sidecar = world.get("sidecar")
	if sidecar == null or not sidecar.is_ready() or ui == null or ui.get("work_page") == null:
		return out
	var work = ui.work_page
	var asking := {}
	for job in work.asking_jobs():
		asking[str(job.get("id", ""))] = job
	var listed := {}
	for q in sidecar.questions.get("items", []):
		if not q is Dictionary or str(q.get("status", "")) != "with_you":
			continue
		var id := str(q.get("id", ""))
		var job_id := str(q.get("job_id", ""))
		var asker := str(q.get("asker", ""))
		var subject := ("job:" + job_id) if job_id != "" else ("question:" + id)
		if id == "" or listed.has(subject):
			continue
		listed[subject] = true
		var job: Dictionary = asking.get(job_id, work.job_of(job_id) if job_id != "" else {})
		var private := private_lane(asker, q, job)
		# A private lane's question is counts only outside its desk: who asks, never what.
		out.append({"subject": subject, "kind": "question", "id": id, "record": q, "job": job,
			"at": str(q.get("asked_at", "")), "private": private,
			"words": ("%s has a question for you" % name_of(asker)) if private else "%s asks: %s" % [name_of(asker), one_line(str(q.get("text", "")))]})
	for item in sidecar.approvals.get("items", []):
		if str(item.get("status", "")) != "pending":
			continue
		var id := str(item.get("id", ""))
		out.append({"subject": "card:" + id, "kind": "card", "id": id, "record": item, "at": str(item.get("requested_at", "")),
			"private": false, "words": one_line(ui.hud.approval_words(item))})
	for id: String in asking:
		if listed.has("job:" + id):
			continue
		var job: Dictionary = asking[id]
		var why := str(work.status_of(job).get("why", "")).strip_edges()
		var agent := str(job.get("agent_id", ""))
		var private := bool(job.get("private", false))
		out.append({"subject": "job:" + id, "kind": "job", "id": id, "record": job, "job": job,
			"at": str(job.get("updated_at", job.get("created_at", ""))), "private": private,
			"words": ("%s needs you on a job" % name_of(agent)) if private else "%s needs you: %s" % [name_of(agent), one_line(work.upper_first(why) if why != "" else str(job.get("title", "")))]})
	out.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return str(a["at"]) < str(b["at"]))
	return out

## A private lane's question shows only Open in Work: the Lab's, a job marked private, or one the server marks so.
func private_lane(agent: String, question: Dictionary = {}, job: Dictionary = {}) -> bool:
	if agent == "lab" or bool(question.get("private", false)) or bool(job.get("private", false)):
		return true
	var jobs: Array = world.sidecar.jobs.get("items", []) if world.get("sidecar") != null else []
	return jobs.any(func(other): return other is Dictionary and str(other.get("agent_id", "")) == agent and bool(other.get("private", false)))

## The pending sets changed (or the connection did): something new while you're at the screen gathers into a card; a
## card about something settled goes; the pill follows the count; the sheet follows the records.
func on_records() -> void:
	var now := pending()
	var subjects := {}
	var cards := {}
	for entry in now:
		subjects[entry["subject"]] = entry
		if entry["kind"] == "card":
			cards[entry["id"]] = entry["record"]
	if in_use() and _known_ready:
		for subject: String in subjects:
			if _known.has(subject) or _carded.has(subject):
				continue
			var entry: Dictionary = subjects[subject]
			if entry["kind"] == "card" and replaces(entry["record"], cards):
				_carded[subject] = true  # a replacement: it waits in the pill without carding or chiming again
				continue
			if not interrupts(entry):
				_carded[subject] = true  # nothing waits on it: it counts in the pill, without a card or a chime
				continue
			gather(subject, str(entry["words"]))
	_known = subjects
	_known_cards = cards
	_known_ready = world.sidecar.is_ready()
	# What settled leaves the card (a card about only settled things goes) and what was gathering; a find's own subject
	# that the pending sets don't hold (a job stuck on you) stays until the find goes.
	_card_subjects.assign(_card_subjects.filter(func(subject: String) -> bool: return subjects.has(subject) or _find_only.has(subject)))
	_burst.assign(_burst.filter(func(entry: Dictionary) -> bool: return subjects.has(entry["subject"]) or _find_only.has(entry["subject"])))
	if card != null and shown(card) and _card_subjects.is_empty():
		_hide(card)
		_card_until = -1.0
	_refresh_card_words()
	update_pill()
	if sheet != null and sheet.is_open():
		sheet.records_changed()

## Cards that never interrupt at a screen: a request to publish or sync, which no work waits on.
const QUIET_CARDS := ["repo.publish", "repo.sync"]
## Cards some work waits on: a run's start, a merge review, more room for a conversation, a desk's access.
const WORK_CARDS := ["task.start", "lab.start", "job.start", "task.merge", "lab.merge", "board.extend", "project.access"]

## Whether something waiting may interrupt a screen (a card and a chime) or only counts in the pill: a question, a job
## waiting on you, and a card a job or a run waits for (its start, its merge review, more room) interrupt; a publish or
## sync request, and a card nothing waits on (a draft for a new helper, a mail tidy, a new project), only count.
func interrupts(entry: Dictionary) -> bool:
	if str(entry.get("kind", "")) != "card":
		return true
	var record: Dictionary = entry.get("record", {})
	var kind := str(record.get("kind", ""))
	if kind in QUIET_CARDS:
		return false
	if kind in WORK_CARDS or not ui.work_page.job_of_approval(str(record.get("id", ""))).is_empty():
		return true
	var payload: Dictionary = record.get("payload") if record.get("payload") is Dictionary else {}
	return str(payload.get("run_id", payload.get("item_id", payload.get("job_id", "")))) != ""

## Whether a new card replaces one that went in the same report: the same kind from the same asker, or one it names.
func replaces(record: Dictionary, now: Dictionary) -> bool:
	var payload: Dictionary = record.get("payload") if record.get("payload") is Dictionary else {}
	var named := str(record.get("replaces", payload.get("replaces", "")))
	if named != "" and _known_cards.has(named):
		return true
	for id: String in _known_cards:
		if now.has(id):
			continue
		var old: Dictionary = _known_cards[id]
		if str(old.get("kind", "")) == str(record.get("kind", "")) and str(old.get("requested_by", "")) == str(record.get("requested_by", "")):
			return true
	return false

# ---- finds ------------------------------------------------------------------------------------------------------------

## The server's finds (presence.py): at a screen, "decide" is the card, "tell" a quiet line at a lull, news nothing; a
## withdrawn one leaves whatever shows it.
func on_finds(report: Dictionary) -> void:
	for item in report.get("items", []):
		if not item is Dictionary:
			continue
		var id := str(item.get("id", ""))
		var status := str(item.get("status", ""))
		var subject := subject_of(item)
		if status == "withdrawn" or status == "delivered":
			_drop_find(id, subject)
			continue
		if not in_use() or status not in ["coming", "waiting"] or _previewed.has(id) or id == "":
			continue
		match class_of(item):
			"decide":
				if _known.has(subject):
					# Waiting already: the pill (or the card gathering it) shows it.
					if not _carded.has(subject) and interrupts(_known[subject]) \
							and not _burst.any(func(entry): return entry["subject"] == subject):
						gather(subject, str(_known[subject]["words"]), id)
					elif _displayed.has(subject):
						preview(id)  # its card showed: this find was in front of you
				elif not _carded.has(subject):
					_find_only[subject] = true
					gather(subject, find_words(item), id)
			"tell":
				_queue_line(item, subject)
			_:
				pass

## A find's subject: the server's, else from its card (a run's is its job's when it has one).
func subject_of(item: Dictionary) -> String:
	var given := str(item.get("subject", ""))
	if given != "":
		return given
	var card_ref = item.get("card")
	var kind := str(card_ref.get("kind", "")) if card_ref is Dictionary else ""
	var ref := str(card_ref.get("id", "")) if card_ref is Dictionary else ""
	match kind:
		"approval":
			return "card:" + ref
		"question":
			return "question:" + ref
		"job":
			return "job:" + ref
		"run":
			var job: Dictionary = ui.work_page.job_of_run(ref) if ui != null and ui.get("work_page") != null else {}
			if not job.is_empty():
				return "job:" + str(job.get("id", ""))
	return "find:" + str(item.get("id", ""))

## How a find is routed: the server's `class`, else as it would say (a card or question waiting, or a job's question
## or stuck job brought at needs-you urgency, decide; news, news; anything else tells).
func class_of(item: Dictionary) -> String:
	var given := str(item.get("class", ""))
	if given in ["decide", "tell", "news"]:
		return given
	if str(item.get("urgency", "")) == "news":
		return "news"
	var card_ref = item.get("card")
	var kind := str(card_ref.get("kind", "")) if card_ref is Dictionary else ""
	if str(item.get("source", "")) != "watch" and (kind in ["approval", "question"] or (kind == "job" and str(item.get("urgency", "")) == "needs_you")):
		return "decide"
	return "tell"

## A find's line as the overlay shows it: the agent's name first, unless the line already begins with it.
func find_words(item: Dictionary) -> String:
	var message := one_line(str(item.get("message", "")))
	var who := name_of(str(item.get("agent_id", "")))
	return message if who == "" or message.begins_with(who) else "%s: %s" % [who, message]

func _queue_line(item: Dictionary, subject: String) -> void:
	var id := str(item.get("id", ""))
	if _line_subject == subject and line != null and shown(line):
		return
	_lines.assign(_lines.filter(func(entry: Dictionary) -> bool: return entry["subject"] != subject))
	var tone := Tokens.OFFLINE
	if subject.begins_with("job:") and ui != null and ui.get("work_page") != null:
		var job: Dictionary = ui.work_page.job_of(subject.trim_prefix("job:"))
		tone = Tokens.SUCCESS if str(job.get("state", "")) == "done" else (Tokens.FAILED if str(job.get("state", "")) in ["failed", "stuck", "out_of_limits"] else Tokens.OFFLINE)
	_lines.append({"subject": subject, "text": find_words(item), "find": id, "tone": tone})

## A find withdrawn, or delivered another way: it leaves the line queue, the line on show, and a card about it alone.
func _drop_find(id: String, subject: String) -> void:
	_lines.assign(_lines.filter(func(entry: Dictionary) -> bool: return entry["find"] != id and entry["subject"] != subject))
	if line != null and shown(line) and _line_subject == subject:
		_hide(line)
		_line_subject = ""
	_burst.assign(_burst.filter(func(entry: Dictionary) -> bool: return str(entry.get("find", "")) != id))
	_find_only.erase(subject)
	if not _known.has(subject) and _card_subjects.has(subject):
		_card_subjects.erase(subject)
		if _card_subjects.is_empty() and card != null and shown(card):
			_hide(card)
			_card_until = -1.0
			update_pill()

## Reports a find shown here (once): a preview, neither delivered nor missed (presence.py).
func preview(find_id: String) -> void:
	if find_id == "" or _previewed.has(find_id):
		return
	_previewed[find_id] = true
	world.sidecar.find_report(find_id, "previewed")

# ---- the card, the pill, the line ----------------------------------------------------------------------------------

## Something that needs you, gathering into the next card (what arrives within BURST of it is the same card).
func gather(subject: String, words: String, find_id: String = "") -> void:
	if _burst.is_empty():
		_burst_at = _clock
	_burst.append({"subject": subject, "words": words, "find": find_id})

func _show_card() -> void:
	var gathered := _burst.duplicate()
	_burst.clear()
	_burst_at = -1.0
	if gathered.is_empty():
		return
	for entry in gathered:
		_carded[entry["subject"]] = true
	last_subject = str(gathered.back()["subject"])
	if quiet or (sheet != null and sheet.is_open()):
		# Only counted (Quiet, or the sheet already open): not shown as a card, so no find is reported previewed.
		update_pill()
		return
	for entry in gathered:
		_displayed[entry["subject"]] = true
		preview(str(entry.get("find", "")))
		if not _card_subjects.has(entry["subject"]):
			_card_subjects.append(entry["subject"])
	card_text.text = str(gathered.back()["words"])
	_refresh_card_words()
	_card_until = _clock + CARD_SECONDS
	_refit = 3
	_show(card)
	update_pill()
	chime()

## The card's title: "Needs you", or how many it holds ("3 need you").
func _refresh_card_words() -> void:
	if card_title == null:
		return
	var count := _card_subjects.size()
	card_title.text = "Needs you" if count <= 1 else "%d need you" % count
	card.accessibility_name = "%s: %s. %s answers" % [card_title.text, card_text.text, Settings.answer_chord_name()]

## The soft needs-you chime, unless Quiet is on, the talk key is listening, or one rang within CHIME_EVERY.
func chime() -> void:
	if quiet or _clock - _last_chime < CHIME_EVERY:
		return
	var voice = world.get("voice")
	if voice != null and str(voice.get("phase")) == "listening":
		return
	var chimes = world.get("chimes")
	if chimes == null:
		return
	_last_chime = _clock
	chimes.ring("approval", "")

## The pill: how many things wait on you, while the card isn't up and the sheet isn't open.
## Offline, what waits on you is unknown: the pill says so (grey) rather than nothing.
func update_pill() -> void:
	if pill == null:
		return
	var count := pending().size()
	var offline: bool = not world.sidecar.is_ready()
	var shows: bool = in_use() and (count > 0 or offline) and not shown(card) and not (sheet != null and sheet.is_open())
	var words := "Can't reach the Hyprtown server" if offline else "%d need%s you" % [count, "s" if count == 1 else ""]
	if (count > 0 or offline) and pill_text.text != words:
		pill_text.text = words
		pill.accessibility_name = "%s. %s answers" % [pill_text.text, Settings.answer_chord_name()]
		var style := (pill_dot.get_theme_stylebox("panel") as StyleBoxFlat).duplicate() as StyleBoxFlat
		style.bg_color = Tokens.resolve(Tokens.OFFLINE if offline else Tokens.NEEDS_YOU)
		pill_dot.add_theme_stylebox_override("panel", style)
		_refit = 3
	if shows:
		_show(pill)
	else:
		_hide(pill)

## Whether now is a lull for a quiet line: the page doesn't hold the pointer, or nothing went to it for LULL seconds.
func lull() -> bool:
	if not bool(screen_use.get("pointer_locked")):
		return true
	return (Time.get_ticks_msec() - int(world.sidecar.get("last_input_msec"))) / 1000.0 >= LULL

func _show_line() -> void:
	var entry: Dictionary = _lines.pop_front()
	var text := str(entry["text"])
	if _lines.size() + 1 >= LINES_AS_ONE:
		# Only counted, none of them said: none is reported previewed, so each still comes in its own words later.
		text = "%d came back · %s shows them" % [_lines.size() + 1, Settings.answer_chord_name()]
		_lines.clear()
		entry["tone"] = Tokens.OFFLINE
		entry["find"] = ""
	line_text.text = text
	line.accessibility_name = text
	var style := line_dot.get_theme_stylebox("panel") as StyleBoxFlat
	if style != null:
		style = style.duplicate()
		style.bg_color = Tokens.resolve(entry["tone"])
		line_dot.add_theme_stylebox_override("panel", style)
	_line_subject = str(entry["subject"])
	_line_until = _clock + LINE_SECONDS
	_refit = 3
	_show(line)
	preview(str(entry["find"]))

func _process(delta: float) -> void:
	_clock += delta
	if not in_use() or card == null:
		return
	if not _burst.is_empty() and _clock - _burst_at >= BURST:
		_show_card()
	if shown(card) and _clock >= _card_until:
		_hide(card)
		_card_subjects.clear()
		update_pill()
	if shown(line) and _clock >= _line_until:
		_hide(line)
		_line_subject = ""
	elif not shown(line) and not _lines.is_empty() and lull() and not (sheet != null and sheet.is_open()):
		_show_line()
	# The layer (and its copy of the screen for the glass) only while something shows.
	layer.visible = not ui.photo_mode and (card.visible or pill.visible or line.visible or (sheet != null and sheet.is_open()))
	layout()
	if sheet != null and sheet.is_open():
		sheet.process(delta)

# ---- entering and leaving -------------------------------------------------------------------------------------------

## You began using a screen: what already waits is the pill (no card, no chime); a find already on its way is held
## (finds.gd) and previewed here.
func on_enter() -> void:
	_build()
	_began = _clock
	_card_subjects.clear()
	_burst.clear()
	_lines.clear()
	layer.visible = true
	set_process(true)
	on_records()
	if world.sidecar.is_ready():
		on_finds(world.sidecar.finds)
	update_pill()

## You left the screen: the overlay goes, and what waited while you were there comes as usual, or as one toast after a
## long while with two or more things waiting (nobody walks then).
func on_leave() -> void:
	if sheet != null:
		sheet.close()
	for piece in [card, pill, line]:
		if piece != null:
			_hide(piece, false)
	_card_subjects.clear()
	_burst.clear()
	_lines.clear()
	_line_subject = ""
	if layer != null:
		layer.visible = false
	set_process(false)
	var finds = world.get("finds")
	var held: Array = finds.held_at_screen() if finds != null and finds.has_method("held_at_screen") else []
	var came := held.filter(func(entry: Dictionary) -> bool: return class_of(entry["item"]) != "decide" or not _known.has(subject_of(entry["item"])))
	var needs := pending().size()
	var away = world.get("away")
	if came.size() + needs >= 2 and _clock - _began >= SUMMARY_AFTER and away != null and away.get("owed") == true:
		# The coming-back toast ("While you were away: …", away.gd) is owed: it carries the moment, one toast, and
		# what waited here is acknowledged with it.
		if finds != null:
			finds.release_held(true, AWAY_KEY, "since")
		var couriers = world.get("couriers")
		if couriers != null and couriers.has_method("delivered_at_screen"):
			couriers.delivered_at_screen()
	elif came.size() + needs >= 2 and _clock - _began >= SUMMARY_AFTER:
		var parts := PackedStringArray()
		if not came.is_empty():
			parts.append("%d came back" % came.size())
		if needs > 0:
			parts.append("%d need%s you" % [needs, "s" if needs == 1 else ""])
		if finds != null:
			finds.release_held(true, SUMMARY_KEY, "work")
		var couriers = world.get("couriers")
		if couriers != null and couriers.has_method("delivered_at_screen"):
			couriers.delivered_at_screen()
		ui.toast("While you played: " + " · ".join(parts), "Open", _open_summary, 10.0, SUMMARY_KEY)
	else:
		if finds != null and finds.has_method("release_held"):
			finds.release_held(false)
		# Genesis' envelopes follow the same rule: what the overlay showed and still waits isn't walked over.
		var couriers = world.get("couriers")
		if couriers != null and couriers.has_method("shown_at_screen"):
			couriers.shown_at_screen(_displayed)

## Whether `subject`'s card was on screen at this screen (finds.gd and couriers.gd don't bring it again at the pause).
func displayed(subject: String) -> bool:
	return _displayed.has(subject)

func _open_summary() -> void:
	var finds = world.get("finds")
	if finds != null and finds.has_method("summary_opened"):
		finds.summary_opened(SUMMARY_KEY)
	ui.show_work()

# ---- the sheet ---------------------------------------------------------------------------------------------------------

func sheet_open() -> bool:
	return sheet != null and sheet.is_open()

## Opens the answer sheet on what the card last named (else the oldest); the card and the pill step aside.
func open_sheet() -> void:
	_build()
	if shown(card):
		_hide(card, false)
		_card_until = -1.0
		_card_subjects.clear()
	sheet.open(last_subject)
	update_pill()

func close_sheet() -> void:
	if sheet != null:
		sheet.close()
	update_pill()

## The sheet shows a subject: its notices go quiet (presence.py "subject_opened": delivered, ack "opened"; nothing is
## settled), naming the finds about it the world had when it showed it (`ids`), so a newer one isn't quieted unseen.
## Sent only when a live find names the subject, which only a server that keeps subjects sends.
func opened(subject: String) -> void:
	if subject == "" or not world.sidecar.is_ready():
		return
	var ids := []
	for item in world.sidecar.finds.get("items", []) + world.sidecar.finds.get("missed", []):
		if item is Dictionary and str(item.get("subject", "")) == subject \
				and str(item.get("status", "")) in ["coming", "waiting", "pending", "missed"]:
			ids.append(str(item.get("id", "")))
	if not ids.is_empty():
		world.sidecar.subject_opened(subject, ids)

## Leaves the screen, then does `then` (a page opens once the screen is put down: none opens over a screen in use).
func leave_then(then: Callable) -> void:
	screen_use.leave()
	if then.is_valid():
		then.call_deferred()

# ---- building and placing -------------------------------------------------------------------------------------------

func _build() -> void:
	if layer != null:
		return
	layer = CanvasLayer.new()
	layer.name = "NoticesLayer"
	# Above the interface (its screen bar and the full-screen page among it).
	layer.layer = (int(ui.layer) if ui is CanvasLayer else 1) + 1
	add_child(layer)
	root = Control.new()
	root.name = "NoticesRoot"
	root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.theme = ui.root.theme
	layer.add_child(root)
	# Its glass frosts what is under it: the page, the bar, the room (the interface's own copy is taken before them).
	var copy := BackBufferCopy.new()
	copy.name = "BackdropCopy"
	copy.copy_mode = BackBufferCopy.COPY_MODE_VIEWPORT
	root.add_child(copy)
	card = _panel("NoticeCard", "GlassButtonHolder")
	var margin := _margin(card, 14, 10)
	var column := Kit.column(margin, 4)
	column.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var head := Kit.row(column, 8)
	head.name = "NoticeHead"
	Kit.status_dot(head, Tokens.NEEDS_YOU, 8).name = "NoticeDot"
	card_title = Kit.label(head, "Needs you", "CaptionStrong", Tokens.chip_text(Tokens.NEEDS_YOU))
	card_title.name = "NoticeTitle"
	card_title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	card_title.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	Kit.keycap(head, Settings.answer_chord_name())
	card_text = Kit.paragraph(column, "", "Callout", Tokens.PRIMARY)
	card_text.name = "NoticeText"
	card_text.max_lines_visible = 3
	card_text.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	card_text.accessibility_live = AccessibilityServer.LIVE_POLITE
	glass[card] = ui.add_glass(card, Tokens.RADIUS_CARD, "panel")
	pill = _panel("NoticePill", "GlassCapsule")
	pill.custom_minimum_size.y = PILL_HEIGHT
	var pill_row := Kit.row(pill, 8)
	pill_row.name = "PillRow"
	pill_dot = Kit.status_dot(pill_row, Tokens.NEEDS_YOU, 8)
	pill_dot.name = "PillDot"
	pill_text = Kit.label(pill_row, "", "Label")
	pill_text.name = "PillText"
	pill_text.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	Kit.keycap(pill_row, Settings.answer_chord_name())
	glass[pill] = ui.add_glass(pill, PILL_HEIGHT * 0.5, "capsule")
	line = _panel("NoticeLine", "GlassCapsule")
	line.custom_minimum_size.y = PILL_HEIGHT
	var line_row := Kit.row(_margin(line, 0, 7), 8)
	line_row.name = "LineRow"
	line_dot = Kit.status_dot(line_row, Tokens.SUCCESS, 8)
	line_dot.name = "LineDot"
	line_text = Kit.label(line_row, "", "Callout", Tokens.PRIMARY)
	line_text.name = "LineText"
	line_text.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	# One line where there is room; in the margin beside the glass, two.
	line_text.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	line_text.max_lines_visible = 2
	line_text.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	line_text.accessibility_live = AccessibilityServer.LIVE_POLITE
	glass[line] = ui.add_glass(line, PILL_HEIGHT * 0.5, "capsule")
	sheet = AnswerSheet.new()
	sheet.setup(self, root)
	for piece in [card, pill, line]:
		_hide(piece, false)

func _panel(panel_name: String, variation: String) -> PanelContainer:
	var panel := PanelContainer.new()
	panel.name = panel_name
	panel.theme_type_variation = variation
	panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(panel)
	return panel

func _margin(parent: Control, h: int, v: int) -> MarginContainer:
	var margin := MarginContainer.new()
	margin.mouse_filter = Control.MOUSE_FILTER_IGNORE
	for side in ["left", "right"]:
		margin.add_theme_constant_override("margin_" + side, h)
	for side in ["top", "bottom"]:
		margin.add_theme_constant_override("margin_" + side, v)
	parent.add_child(margin)
	return margin

## Where the overlay goes now (see the header): {mode, right, top or bottom, width}. "beside": in the margin beside the
## glass, from its top down; "below": no room beside it (a small window), so at the right in the margin under the glass,
## stacked up from the window's bottom edge, clear of the glass's top right corner (where pages keep their own menus)
## and of the screen's hint in the middle; "full": full screen, at the right from CLEAR_TOP down.
func anchor() -> Dictionary:
	var size: Vector2 = root.size
	var right := size.x - Tokens.CHROME_SIDE
	if bool(screen_use.get("fullscreen")) or not screen_use.has_method("glass_rect"):
		return {"mode": "full", "right": right, "top": CLEAR_TOP, "width": CARD_WIDTH}
	var rect: Rect2 = screen_use.glass_rect()
	if rect.size.x <= 0.0:
		return {"mode": "full", "right": right, "top": CLEAR_TOP, "width": CARD_WIDTH}
	var margin := size.x - rect.end.x
	if margin >= MIN_MARGIN:
		var width := minf(CARD_WIDTH, margin - MARGIN_PAD * 2.0)
		return {"mode": "beside", "right": size.x - (margin - width) * 0.5, "top": maxf(CLEAR_TOP, rect.position.y), "width": width}
	return {"mode": "below", "right": right, "bottom": size.y - GAP * 1.5, "width": CARD_WIDTH}

func layout() -> void:
	var at := anchor()
	var mode := str(at["mode"])
	var right: float = at["right"]
	var width: float = at["width"]
	if not is_equal_approx(card.custom_minimum_size.x, width) or str(card.get_meta("mode", "")) != mode:
		card.custom_minimum_size.x = width
		card_text.custom_minimum_size.x = width - 28.0
		# Under the glass there is room for two lines of it; elsewhere three.
		card_text.max_lines_visible = 2 if mode == "below" else 3
		line_text.max_lines_visible = 3 if mode == "beside" else 2
		card.set_meta("mode", mode)
		_refit = 3
	# A quiet line keeps to the margin beside the glass too; elsewhere it may be as wide as LINE_WIDTH, never reaching
	# towards the middle of the window.
	var line_room := width if mode == "beside" else maxf(width, minf(LINE_WIDTH, right - root.size.x * 0.62))
	if not is_equal_approx(float(line.get_meta("room", 0.0)), line_room):
		line.set_meta("room", line_room)
		_refit = 3
	if _refit > 0:
		_refit -= 1
		for piece in [card, pill, line]:
			_fit(piece)
	var y: float = at.get("top", 0.0)
	var bottom: float = at.get("bottom", 0.0)
	for piece: PanelContainer in [card, pill, line]:
		if not shown(piece):
			continue  # gone, or fading out where it was: what stays closes up under it
		if mode == "below":
			bottom -= piece.size.y
			piece.position = Vector2(roundf(right - piece.size.x), roundf(bottom)) + piece.get_meta("offset", Vector2.ZERO)
			bottom -= GAP
		else:
			piece.position = Vector2(roundf(right - piece.size.x), roundf(y)) + piece.get_meta("offset", Vector2.ZERO)
			y += piece.size.y + GAP
	if sheet != null and sheet.is_open():
		sheet.layout(root.size, sheet_top())

## Whether a click at `at` lands on the card or the pill (screen_use.gd opens the sheet for it while the page doesn't
## hold the pointer).
func hit(at: Vector2) -> bool:
	for piece in [card, pill]:
		if piece != null and shown(piece) and piece.get_global_rect().has_point(at):
			return true
	return false

## The sheet's top: under the screen's bar (and its tabs, when there are more than one).
func sheet_top() -> float:
	var top := float(Tokens.CHROME_TOP) + 48.0 + 12.0
	var strip = screen_use.get("tabs_strip")
	if strip != null and is_instance_valid(strip) and (strip as Control).is_visible_in_tree():
		top += 44.0
	return top

## Shrinks a piece to its content (a quiet line to one line within its room, wrapping when it doesn't fit).
func _fit(piece: PanelContainer) -> void:
	if piece == line:
		var room: float = float(line.get_meta("room", LINE_WIDTH))
		var font := line_text.get_theme_font("font")
		var font_size := line_text.get_theme_font_size("font_size")
		var natural := ceilf(font.get_string_size(line_text.text, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size).x) + 1.0
		# The capsule's padding, its dot and the gap after it.
		line_text.custom_minimum_size.x = minf(natural, maxf(room - LINE_CHROME, 80.0))
	piece.size = Vector2.ZERO

## Whether a piece is up (or coming up): it may still be fading out after it went.
func shown(piece: PanelContainer) -> bool:
	return piece != null and bool(piece.get_meta("on", false))

## In: a fade, and from 8 px to the right unless Reduce Motion is on; out: a fade.
func _show(piece: PanelContainer) -> void:
	if shown(piece):
		return
	piece.set_meta("on", true)
	var surface: Control = glass.get(piece)
	piece.visible = true
	_tween(piece, surface, 1.0)

func _hide(piece: PanelContainer, animate := true) -> void:
	if not shown(piece) and animate:
		return
	piece.set_meta("on", false)
	var surface: Control = glass.get(piece)
	if not animate or not piece.visible:
		_stop(piece)
		piece.visible = false
		piece.modulate.a = 1.0
		piece.set_meta("offset", Vector2.ZERO)
		if surface != null:
			surface.modulate.a = 1.0
		return
	_tween(piece, surface, 0.0)

func _stop(piece: PanelContainer) -> void:
	var old: Tween = _tweens.get(piece)
	if old != null and old.is_valid():
		old.kill()
	_tweens.erase(piece)

func _tween(piece: PanelContainer, surface: Control, to: float) -> void:
	_stop(piece)
	var fade := Tokens.MOTION_REDUCED_FADE if Motion.reduced() else Tokens.MOTION_FADE
	if to > 0.0:
		piece.modulate.a = 0.0
		if surface != null:
			surface.modulate.a = 0.0
		piece.set_meta("offset", Vector2.ZERO if Motion.reduced() else Vector2(8, 0))
	var tween := create_tween().set_parallel(true)
	tween.tween_property(piece, "modulate:a", to, fade)
	if surface != null:
		tween.tween_property(surface, "modulate:a", to, fade)
	if to > 0.0 and not Motion.reduced():
		tween.tween_method(func(x: float): piece.set_meta("offset", Vector2(x, 0)), 8.0, 0.0, fade).set_trans(Tween.TRANS_QUART).set_ease(Tween.EASE_OUT)
	if to <= 0.0:
		tween.chain().tween_callback(func():
			if shown(piece):
				return  # shown again meanwhile
			piece.visible = false
			piece.modulate.a = 1.0
			if surface != null:
				surface.modulate.a = 1.0)
	_tweens[piece] = tween

# ---- words -------------------------------------------------------------------------------------------------------------

func name_of(agent: String) -> String:
	return Records.contractor_name(world, agent) if agent != "" else ""

static func one_line(text: String) -> String:
	return text.replace("\n", " ").strip_edges()
