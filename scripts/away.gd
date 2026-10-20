extends Node
## While you were away: what the Agora server's records say happened while no world was connected, or while you were away
## from one that stayed open, and how the world tells you (DECISIONS 258). The server sends it once per connection when
## anything happened, and again when you come back to an open world after being away (sidecar/agora_sidecar/away.py:
## {reason, since, until, health, jobs, items, needs, waiting, spend, gaps}); this keeps the newest one with anything in
## it for the session, folding a newer one into one you haven't opened yet. The "Since you left" page draws it
## (scripts/ui/pages/since.gd), and Genesis' page and Work lead there.
## - Something came back, needs you, or couldn't run: one toast says so in a few words ("While you were away: Claude
##   Code couldn't run · 3 came back · 1 needs you", Open), and the page opens on request, never by itself. It waits for
##   a pause (scripts/breakpoints.gd: not over a page, a screen in use, a seat or talking), and for a key, a click or a
##   gamepad press: the mouse moving alone isn't you being back, and a restart while you were away has nobody to tell.
## - Otherwise, after a closed game, Genesis greets you with one or two short lines: fixed templates filled from the
##   digest (and, for what waits, from the approvals as they are when it speaks). No AI runs and nothing costs anything.
##   Walking with you, it says them from beside you once the world has settled; staying somewhere or at home, when you
##   first come up to it. Each line carries a "Since you left" button. The first never cuts off another line, and once
##   said (or once you have opened the page) it is not said again (scripts/notices.gd keeps what was said, across loads
##   too). News alone from an open world waits on the page: newcomers have their own toasts.
## - With nothing notable it stays quiet, and so it does in captures and after a change loads into the world
##   (scripts/updates.gd): the digest is carried across for the page, but you didn't go anywhere.
const Records = preload("res://scripts/ui/records.gd")
## Seconds after a digest arrives before Genesis says it: the world settles first, and the greeting comes before the
## couriers' lines (scripts/notices.gd gathers those for GATHER seconds).
const SETTLE := 1.0
## Seconds between Genesis' first line and its second.
const NEXT_LINE := 6.0
## How long the coming-back toast stays (it waits while the pointer is on it).
const TOAST_SECONDS := 10.0
## A spoken line holds at most this many characters (one line of the capsule, at the window's narrowest).
const LINE_CHARS := 110
## Tasks named one by one take at most this much of the first line; beyond it they are counted.
const WORK_CHARS := 72
## Titles in a spoken line are cut to this many characters.
const TITLE_CHARS := 30
const NUMBERS := ["no", "one", "two", "three", "four", "five", "six", "seven", "eight", "nine", "ten"]

var world: Node3D
## The digest the page shows: empty until one with anything notable arrives.
var digest := {}
## The page has been opened since that digest arrived.
var seen := false
## Genesis still has to greet you with it; its lines are composed when the first is said, then said in turn.
var pending := false
var lines := PackedStringArray()
var next_line := 0
var wait := 0.0
## After a restart to load a change, the first connection's digest is about the restart itself: not news.
var quiet := false
## Connections made by this world's client so far (each "ready").
var connections := 0
## The coming-back toast is owed for the digest, and (back at an open world) still waits for a key, click or press.
var owed := false
var armed := false

func setup(owner_world: Node3D) -> void:
	world = owner_world
	world.sidecar.since_received.connect(on_digest)
	world.sidecar.state_changed.connect(func(state: String, _detail: String):
		if state == "ready":
			connections += 1)

## The server's digest, on connecting or on coming back to an open world. One with nothing notable changes nothing.
func on_digest(message: Dictionary) -> void:
	var idle := str(message.get("reason", "")) == "idle"
	# After a restart that loads a change, the first connection's digest is about the restart itself; coming back to
	# the open world later in that session is news as ever.
	if not notable(message) or (quiet and connections <= 1 and not idle):
		return
	var unseen_before := unseen()
	# A toast still owed for the unseen digest stays owed, still waiting for you if it was.
	var was_owed := owed and unseen_before
	digest = merged(digest, message) if unseen_before else message
	seen = false
	lines = PackedStringArray()
	next_line = 0
	wait = SETTLE
	var capture: bool = world.launch_options().has("capture")
	# Reading the page when news comes in: it shows the news, and nothing need say it.
	var reading: bool = world.ui.modal.visible and world.ui.current_view == "since"
	if reading:
		world.ui.refresh_view()
	# Worth a toast for what this digest brings (an unseen one it folds into had its own). Every toast waits for a key,
	# a click or a press: after a closed game you just pressed one; a server or a game that restarted while you were
	# away has nobody to tell yet.
	owed = (worth(message) or was_owed) and not capture and not reading
	armed = owed and (armed if was_owed else true)
	pending = not owed and not idle and not capture
	if owed:
		mark_offered()

static func notable(message: Dictionary) -> bool:
	for key in ["items", "gaps", "jobs", "health"]:
		if not (message.get(key, []) as Array).is_empty():
			return true
	return false

## Worth a toast: something came back, something came for you and still waits, or something couldn't run (coming back
## to an open world, only what began, ended or cleared meanwhile: what merely still holds was said already).
static func worth(news: Dictionary) -> bool:
	return not news_health(news).is_empty() or came_back(news) > 0 or int(news.get("needs", 0)) > 0

## The health lines that are news: all of them after a closed game, only the fresh ones back at an open world.
static func news_health(news: Dictionary) -> Array:
	var idle := str(news.get("reason", "")) == "idle"
	return health_of(news).filter(func(entry): return not idle or entry.get("fresh", true))

## What couldn't run, as the server says it (the gaps first); from an older server, the gaps alone.
static func health_of(news: Dictionary) -> Array:
	if news.has("health"):
		return news.get("health", [])
	return (news.get("gaps", []) as Array).map(func(gap): return {"kind": "paused" if gap.get("kind", "") == "paused" else "server_off",
		"from": str(gap.get("from", "")), "to": str(gap.get("to", "")), "now": false, "detail": str(gap.get("kind", ""))})

## Requests that ended in the window (a job's row) and runs of no job that ended.
static func came_back(news: Dictionary) -> int:
	var count: int = (news.get("jobs", []) as Array).filter(func(row): return row.get("ended", false)).size()
	count += (news.get("items", []) as Array).filter(func(item): return item.get("kind") == "run" \
		and str(item.get("job_id", "")) == "" and str(item.get("unlisted_job", "")) == "" and str(item.get("ended", "")) != "").size()
	return count + int(news.get("jobs_more", 0))

## A newer digest folded into one not yet opened: from the older one's start, the newer row for a request in place of
## the older, every item once (the newer copy), the health and gaps of both, and what both spent.
static func merged(old: Dictionary, new: Dictionary) -> Dictionary:
	var out := new.duplicate(true)
	out["since"] = old.get("since", new.get("since", ""))
	var rows: Array = (new.get("jobs", []) as Array).duplicate(true)
	var covered := {}
	for row in rows:
		covered[str(row.get("id", ""))] = true
		for attempt in row.get("attempts", []):
			covered[str(attempt)] = true
	for row in old.get("jobs", []):
		if not covered.has(str(row.get("id", ""))) and not (row.get("attempts", []) as Array).any(func(a): return covered.has(str(a))):
			rows.append(row)
	rows.sort_custom(func(a, b): return str(a.get("at", "")) > str(b.get("at", "")))
	out["jobs"] = rows
	var items := {}
	for item in (old.get("items", []) as Array) + (new.get("items", []) as Array):
		items["%s:%s" % [item.get("kind", ""), item.get("id", "")]] = item
	var listed: Array = items.values()
	listed.sort_custom(func(a, b): return str(a.get("at", "")) < str(b.get("at", "")))
	out["items"] = listed
	# One line per thing that couldn't run: the newer one says how it stands now (the server's gaps are each their own).
	# Still news if it was news in the older one (that page wasn't opened; after a closed game, all of it was).
	var health := health_of(new).duplicate(true)
	var older := {}
	var closed := str(old.get("reason", "")) != "idle"
	for entry in health_of(old):
		var kind := str(entry.get("kind", ""))
		var kept: Dictionary = entry.duplicate()
		kept["fresh"] = closed or entry.get("fresh", true)
		if kind in ["server_off", "paused"] or not health.any(func(newer): return str(newer.get("kind", "")) == kind):
			health.append(kept)
		else:
			older[kind] = kept
	for entry in health:
		if older.has(str(entry.get("kind", ""))) and older[str(entry.get("kind", ""))]["fresh"]:
			entry["fresh"] = true
	out["health"] = health
	out["gaps"] = (old.get("gaps", []) as Array) + (new.get("gaps", []) as Array)
	var money: Dictionary = (old.get("spend", {}) as Dictionary).duplicate()
	var newer: Dictionary = new.get("spend", {})
	for key in newer:
		money[key] = float(money.get(key, 0.0)) + float(newer[key]) if key != "chat_turns" else int(money.get(key, 0)) + int(newer[key])
	out["spend"] = money
	# What still waits is the newer digest's; rows and earlier items not listed add up.
	for key in ["more", "jobs_more"]:
		out[key] = int(old.get(key, 0)) + int(new.get(key, 0))
	return out

## The coming-back toast's words, in the same short form as a screen's "While you played": what couldn't run, how many
## requests came back, how many things need you now (Work's own count).
func toast_words(news: Dictionary) -> String:
	var parts := PackedStringArray()
	# What still holds first, then what you might act on, then the server's own gaps; one line, the rest counted.
	var health := news_health(news).duplicate()
	var rank := func(entry: Dictionary) -> int:
		return (0 if entry.get("now", false) else 10) + ["claude_code", "plan_limit", "phone", "server_off", "paused"].find(str(entry.get("kind", "")))
	health.sort_custom(func(a, b): return rank.call(a) < rank.call(b))
	if not health.is_empty():
		parts.append(health_label(health[0]) + (" (and %d more)" % (health.size() - 1) if health.size() > 1 else ""))
	var back := came_back(news)
	if back > 0:
		parts.append("%d came back" % back)
	var waiting: int = world.ui.work_page.waiting_count() if world.ui.get("work_page") != null else 0
	if waiting > 0:
		parts.append("%d need%s you" % [waiting, "s" if waiting == 1 else ""])
	return "While you were away: " + " · ".join(parts) if not parts.is_empty() else ""

## What couldn't run, in a few words.
static func health_label(entry: Dictionary) -> String:
	var now: bool = entry.get("now", false)
	match str(entry.get("kind", "")):
		"claude_code":
			return "Claude Code can't run" if now else "Claude Code couldn't run"
		"server_off":
			return "the server was off"
		"paused":
			return "the server was paused"
		"plan_limit":
			return "work waits on your plan's limit" if now else "work waited on your plan's limit"
		"phone":
			return "your phone can't be reached"
	return "something couldn't run"

## Missed finds are on the page this toast leads to: the Missed toast (scripts/finds.gd) needn't offer them again.
func mark_offered() -> void:
	var finds = world.get("finds")
	if finds == null or finds.get("offered") == null:
		return
	for item in finds.missed():
		finds.offered[str(item.get("id", ""))] = true

## Back at an open world: a key, a click or a gamepad press says you are (the mouse moving alone doesn't).
func _input(event: InputEvent) -> void:
	if armed and back_input(event):
		armed = false

static func back_input(event: InputEvent) -> bool:
	if event is InputEventJoypadMotion:
		return absf((event as InputEventJoypadMotion).axis_value) > 0.5
	return (event is InputEventKey or event is InputEventMouseButton or event is InputEventJoypadButton) and event.is_pressed()

## The toast, once owed and you're back: at a pause (breakpoints.gd holds it while you're in the middle of something).
func show_toast() -> void:
	owed = false
	mark_offered()
	var notices = world.get("notices")
	if notices != null and not (digest.get("gaps", []) as Array).is_empty():
		notices.retract_connection()  # "The Agora server is back." says less than this does
	var text := toast_words(digest)
	if text == "":  # what needed you was answered meanwhile, and nothing else is news
		return
	var breakpoints = world.get("breakpoints")
	if breakpoints != null:
		breakpoints.toast(text, "Open", world.ui.show_since, TOAST_SECONDS, Callable(), "since")
	else:
		world.ui.toast(text, "Open", world.ui.show_since, TOAST_SECONDS, "since")

## What a load carries to the next world (scripts/updates.gd), with when you last touched this one (wall clock).
func carry() -> Dictionary:
	var sidecar = world.sidecar
	var last := Time.get_unix_time_from_system() - (Time.get_ticks_msec() - int(sidecar.last_input_msec)) / 1000.0
	return {"digest": digest, "seen": seen, "last_input": last}

## Carried across a change loading: the page keeps it, and nothing is said. After a restart the first connection's
## digest covers only the moments the restart took, so it is let go. Your last input carries over too, so a load while
## you were away (the Mason's merge) doesn't count as you coming back: the server hears how long you've really been
## idle, and when you do come back you're told what happened since you went, the change that loaded included.
func restore(carried: Dictionary, restarted: bool) -> void:
	var kept: Dictionary = carried.get("digest", {})
	if not kept.is_empty():
		digest = kept
		seen = bool(carried.get("seen", false))
	pending = false
	quiet = restarted
	var last := float(carried.get("last_input", 0.0))
	var idle := Time.get_unix_time_from_system() - last
	if last > 0.0 and idle > 0.0:
		world.sidecar.last_input_msec = Time.get_ticks_msec() - int(idle * 1000.0)
		if world.sidecar.is_ready():
			world.sidecar.send_presence()

## The page was opened: seen, and nothing is left to tell.
func opened() -> void:
	pending = false
	owed = false
	armed = false
	if not seen and not digest.is_empty():
		seen = true

## There is a digest the page has not shown yet.
func unseen() -> bool:
	return not digest.is_empty() and not seen

# ---- saying it -----------------------------------------------------------------------------------------------

func _process(delta: float) -> void:
	if owed:
		wait -= delta
		if wait <= 0.0 and not armed:
			show_toast()
		return
	if not pending:
		return
	wait -= delta
	if wait > 0.0:
		return
	var ui = world.ui
	var notices = world.notices
	if ui.modal.visible or ui.photo_mode:
		return
	# Genesis begins when it is with you, never over another line; once begun, it goes on with its own.
	if next_line == 0 and (notices.is_showing() or not (notices.listening() or met())):
		return
	if next_line > 0 and notices.is_showing() and notices.last_line != lines[next_line - 1]:
		return
	if next_line == 0:
		lines = greeting(digest)
		# Back after the server was down: the greeting says more than "The Agora server is back." would.
		notices.retract_connection()
	if next_line >= lines.size():
		pending = false
		return
	notices.say_now("since:%s:%d" % [digest.get("since", ""), next_line], lines[next_line], "Since you left", ui.show_since)
	world.residents.speak()
	next_line += 1
	wait = NEXT_LINE
	pending = next_line < lines.size()

## Genesis is not walking with you, and you have come up to it: it has turned to you, or it is within greeting range
## and sees you (on its way home, say).
func met() -> bool:
	var residents = world.residents
	var genesis = residents.companion() if residents else null
	if genesis == null or not is_instance_valid(genesis.body) or genesis.state in ["follow", "bring", "return"]:
		return false
	var apart: Vector3 = world.player.global_position - genesis.body.global_position
	return genesis.state == "attend" or (genesis.seen and Vector2(apart.x, apart.z).length() < residents.GREET_RANGE)

# ---- words ---------------------------------------------------------------------------------------------------

## Genesis' lines for a digest, at most two: what became of the work and what waits for you now, then requests and
## questions that came in, then when the Agora server was off. What doesn't fit is left to the page; the server being
## off is always said.
func greeting(news: Dictionary) -> PackedStringArray:
	var packed: Array[String] = []
	for sentence in sentences(news):
		add_to(packed, sentence)
	var off := gap_words(news.get("gaps", []))
	if off != "" and not add_to(packed, off):
		packed[1] = off
	return PackedStringArray(packed)

## Adds a sentence to the last line when it fits there, else as a second line; false when two lines are full.
static func add_to(lines: Array[String], sentence: String) -> bool:
	if not lines.is_empty() and lines[-1].length() + 1 + sentence.length() <= LINE_CHARS:
		lines[-1] += " " + sentence
		return true
	if lines.size() < 2:
		lines.append(sentence)
		return true
	return false

## The first thing said, for Genesis' page: the toast's words when it had one, else what happened, or that the server
## was off.
func headline() -> String:
	var short := toast_words(digest) if worth(digest) else ""
	if short != "":
		return short
	var said := sentences(digest)
	return said[0] if not said.is_empty() else gap_words(digest.get("gaps", []))

## What happened, as sentences in the order Genesis says them: the work, what waits for you now, then the requests and
## questions that came in. The first begins "While you were away".
func sentences(news: Dictionary) -> Array[String]:
	var items: Array = news.get("items", [])
	var runs := items.filter(func(item): return item.get("kind") == "run")
	var others := PackedStringArray()
	var requests := items.filter(is_request.bind(runs.map(func(run): return run.get("id", ""))))
	if requests.size() == 1:
		others.append("%s asked for your approval" % name_of(requests[0].get("requested_by", "")))
	elif requests.size() > 1:
		others.append("%s requests came in" % number(requests.size()))
	# Questions Genesis brought to you that still waited when you came back (answered ones are on the page).
	var asked := items.filter(func(item): return item.get("kind") == "question" and item.get("arrived", false) and item.get("status") == "with_you")
	if asked.size() == 1:
		others.append("%s asked you a question" % name_of(asked[0].get("asker", "")))
	elif asked.size() > 1:
		others.append("%s questions came to you" % number(asked.size()))
	var said: Array[String] = []
	var opener := "While you were away, "
	if not runs.is_empty():
		said.append(opener + work_words(runs) + ".")
		opener = ""
	var waiting := waiting_words(news)
	if waiting != "" and not runs.is_empty():
		said.append(waiting)
	if not others.is_empty():
		said.append((opener + and_join(others) if opener != "" else upper_first(and_join(others))) + ".")
		if waiting != "" and runs.is_empty():
			said.append(waiting)
	return said

## The tasks in one clause: each by what became of it and what it cost, then without the costs, then counted.
func work_words(runs: Array) -> String:
	for with_cost in [true, false]:
		var clauses := PackedStringArray()
		for run in runs:
			clauses.append(run_words(run, with_cost))
		var text := and_join(clauses)
		if text.length() <= WORK_CHARS:
			return text
	return counted(runs)

## A request that arrived while you were away and still waited when you came back. A finished task's review is told
## with the task, and one the charter decided at once on the page.
static func is_request(item: Dictionary, tasks: Array) -> bool:
	return item.get("kind") == "approval" and item.get("arrived", false) and item.get("status") == "pending" \
		and not tasks.has(item.get("run_id", ""))

## One task: merged (and whether its world was built), ended (how), or still under way.
func run_words(run: Dictionary, with_cost: bool = true) -> String:
	var who := name_of(run.get("contractor_id", ""))
	var title := "“%s”" % cut(str(run.get("title", "")))
	if run.get("merge", "") == "merged":
		var built = run.get("built", null)
		if built == null:
			return "%s change %s was merged" % [possessive(who), title]
		return ("your world was built with %s change %s" if built else "%s change %s was merged, but the world didn't build with it") % [possessive(who), title]
	var spent := float(run.get("spent_usd", 0.0))
	var cost: String = " (about $%.2f)" % spent if with_cost and spent >= 0.01 else ""
	match str(run.get("ended", "")):
		"completed":
			return "%s finished %s%s" % [who, title, cost]
		"failed":
			return "%s task %s failed%s" % [possessive(who), title, cost]
		"interrupted":
			return "%s task %s was interrupted%s" % [possessive(who), title, cost]
		"cancelled":
			return "%s task %s was cancelled" % [possessive(who), title]
	if run.get("started", false):
		return "%s started %s%s" % [who, title, cost]
	return "%s kept working on %s%s" % [who, title, cost]

## Tasks counted: "two tasks finished and one was interrupted" (the noun once, then left out).
func counted(runs: Array) -> String:
	var counts := {}
	for run in runs:
		var what := "merged" if run.get("merge", "") == "merged" else str(run.get("ended", ""))
		counts[what] = counts.get(what, 0) + 1
	# [noun, verb for one, verb for several]
	var words := {"merged": ["change", "was merged", "were merged"], "completed": ["task", "finished", "finished"],
		"failed": ["task", "failed", "failed"], "interrupted": ["task", "was interrupted", "were interrupted"],
		"cancelled": ["task", "was cancelled", "were cancelled"], "": ["task", "went on", "went on"]}
	var clauses := PackedStringArray()
	var said_task := false
	for what in ["completed", "merged", "failed", "interrupted", "cancelled", ""]:
		if not counts.has(what):
			continue
		var count: int = counts[what]
		var noun: String = words[what][0]
		var named := noun != "task" or not said_task
		said_task = said_task or noun == "task"
		clauses.append("%s%s %s" % [number(count), (" " + noun + ("" if count == 1 else "s")) if named else "",
			words[what][1 if count == 1 else 2]])
	return and_join(clauses)

## "One approval is waiting.", from the approvals as they are now, when something waiting arrived while you were away
## (the Approvals button counts the rest).
func waiting_words(news: Dictionary) -> String:
	var arrived: bool = news.get("items", []).any(func(item): return item.get("kind") == "approval" and item.get("arrived", false))
	var count: int = int(world.sidecar.approvals.get("pending", 0)) if world.sidecar.is_ready() else 0
	if not arrived or count == 0:
		return ""
	return "%s approval%s %s waiting." % [upper_first(number(count)), "" if count == 1 else "s", "is" if count == 1 else "are"]

## When the Agora server was off: one gap by its times, several by how long in all.
func gap_words(gaps: Array) -> String:
	if gaps.is_empty():
		return ""
	if gaps.size() == 1:
		var gap: Dictionary = gaps[0]
		var span := "from %s to %s" % [clock_words(str(gap.get("from", ""))), clock_words(str(gap.get("to", "")))]
		if gap.get("kind", "") == "paused":
			return "The Hyprtown server was paused %s; the computer was probably asleep." % span
		return "The Hyprtown server was off %s." % span
	var seconds := 0
	for gap in gaps:
		seconds += unix(str(gap.get("to", ""))) - unix(str(gap.get("from", "")))
	var times := "twice" if gaps.size() == 2 else "%s times" % number(gaps.size())
	return "The Hyprtown server was off or paused %s, %s in all." % [times, duration_words(seconds)]

# ---- small words ---------------------------------------------------------------------------------------------

## A time in a sentence: "18:30" today, "yesterday 23:10", "Sep 28, 12:48".
static func clock_words(iso: String) -> String:
	var said := Records.format_time(iso)
	if said.begins_with("Today "):
		return said.trim_prefix("Today ")
	if said.begins_with("Yesterday "):
		return "yesterday " + said.trim_prefix("Yesterday ")
	return said

## "45 min", "2 h 25 min", "3 days".
static func duration_words(seconds: int) -> String:
	var minutes := maxi(roundi(seconds / 60.0), 1)
	if minutes < 60:
		return "%d min" % minutes
	if minutes < 48 * 60:
		return "%d h" % floori(minutes / 60.0) + (" %d min" % (minutes % 60) if minutes % 60 else "")
	return "%d days" % roundi(minutes / 1440.0)

static func unix(iso: String) -> int:
	return int(Time.get_unix_time_from_datetime_string(iso.left(19))) if iso.length() >= 19 else 0

## "Builder", "the Mailman", or a created contractor's name.
func name_of(contractor_id: String) -> String:
	var name := Records.contractor_name(world, contractor_id)
	return "the " + name if name == "Mailman" else name

static func possessive(name: String) -> String:
	return name + ("'" if name.ends_with("s") else "'s")

static func number(count: int) -> String:
	return NUMBERS[count] if count >= 0 and count < NUMBERS.size() else str(count)

static func cut(title: String) -> String:
	return title if title.length() <= TITLE_CHARS else title.left(TITLE_CHARS - 1).strip_edges() + "…"

static func and_join(clauses: PackedStringArray) -> String:
	if clauses.size() <= 1:
		return "".join(clauses)
	return ", ".join(clauses.slice(0, clauses.size() - 1)) + " and " + clauses[clauses.size() - 1]

static func upper_first(text: String) -> String:
	return text.left(1).to_upper() + text.substr(1)
