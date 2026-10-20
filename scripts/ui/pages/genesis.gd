extends RefCounted
## The Genesis section of About: what Genesis' own model calls cost today (check-ins on tasks, deciding whether a
## contractor's question needs you, answering your texts) against the daily limits you set
## (sidecar/agora_sidecar/oversight.py). It shows only the server's `genesis` report; a press is a request, and the
## buttons show what the server's next report says, never the press itself (a value the server refuses changes nothing).
##   Genesis > OversightToday, PhoneChatToday, GenesisSettings [OversightCap, PhoneChatCap],
##             Rounds [RoundsToday, LastRound, RoundsEvery, RoundsCap, RoundNow]
## Genesis' rounds (sidecar/agora_sidecar/rounds.py, DECISIONS 143, 271): at most how often, their own daily limit, the
## last one's report, and a round now. Paused, Genesis makes none and stays wherever it is.
const Kit = preload("res://scripts/ui/kit.gd")
const Records = preload("res://scripts/ui/records.gd")
## The choices in dollars, as the server's cap names (oversight.DEFAULT_CAPS). The server takes any value up to $50.
const OVERSIGHT_CHOICES := [0.0, 0.5, 1.0, 2.0, 5.0]
const PHONE_CHAT_CHOICES := [0.0, 1.0, 3.0, 5.0, 10.0]
const ROUNDS_CHOICES := [0.0, 0.25, 0.5, 1.0, 2.0]
## At most how often a round comes after a change, in minutes (rounds.py EVERY); 0 is paused.
const EVERY_CHOICES := [0, 3, 5, 10, 15, 30, 60, 120]

var ui: CanvasLayer
var holder: VBoxContainer

func setup(owner_ui: CanvasLayer) -> void:
	ui = owner_ui
	ui.sidecar.genesis_changed.connect(func(_genesis: Dictionary): refresh())
	ui.sidecar.rounds_changed.connect(func(_rounds: Dictionary): refresh())

## Adds the section to About's column.
func build(parent: Node) -> void:
	holder = Kit.column(parent, 8)
	holder.name = "Genesis"
	fill()

## The server's report changed while About is open: the section follows, in place.
func refresh() -> void:
	if ui.current_view != "about" or not is_instance_valid(holder):
		return
	for child in holder.get_children():
		holder.remove_child(child)
		child.queue_free()
	fill()

func fill() -> void:
	var heading := Kit.column(holder, 4)
	Kit.label(heading, "Genesis", "Subhead")
	Kit.paragraph(heading, "Genesis makes a few small model calls of its own: a note when a task's checks finish, when it is ready for review, fails or stalls (not when it starts: that is shown already); deciding whether a contractor's question needs you; and answering your texts. These are today's costs at list prices, against limits you set.")
	var genesis: Dictionary = ui.sidecar.genesis
	if not ui.sidecar.is_ready() or genesis.is_empty():
		Kit.paragraph(holder, "Not connected", "Callout").name = "GenesisOffline"
		return
	var caps: Dictionary = genesis.get("caps", {})
	var spent: Dictionary = genesis.get("spent", {})
	var by_purpose: Dictionary = genesis.get("by_purpose", {})
	var oversight_calls := calls(by_purpose, "checkins") + calls(by_purpose, "triage")
	# The report is of the server's local day; a world open past midnight says which day it was until the next one.
	var day := str(genesis.get("date", ""))
	var when := "today" if day == "" or day == Time.get_date_string_from_system() else "on %s" % day
	Kit.paragraph(holder, "Check-ins and questions %s: %s of %s (%d call%s)" % [when, money(spent.get("oversight", 0.0)),
		limit(caps.get("oversight", 0.0)), oversight_calls, "" if oversight_calls == 1 else "s"], "Callout").name = "OversightToday"
	var texts := calls(by_purpose, "phone_chat")
	Kit.paragraph(holder, "Texts with Genesis %s: %s of %s (%d repl%s)" % [when, money(spent.get("phone_chat", 0.0)),
		limit(caps.get("phone_chat", 0.0)), texts, "y" if texts == 1 else "ies"], "Callout").name = "PhoneChatToday"
	var box := Kit.column(holder, 8)
	box.name = "GenesisSettings"
	cap_row(box, "Check-ins and questions, per day", "oversight", OVERSIGHT_CHOICES, "Oversight", "OversightCap", caps)
	cap_row(box, "Texts with Genesis, per day", "phone_chat", PHONE_CHAT_CHOICES, "PhoneChat", "PhoneChatCap", caps)
	Kit.paragraph(box, "When a limit is reached Genesis stops for the day and says so: no note on the task, or a short reply to your text. Off stops them altogether.", "Caption")
	rounds(caps, spent, by_purpose, when)

## Genesis' rounds: when something changed it looks over the agora (on a small model) and checks in with an agent, asks
## one for work (which waits for you), nudges something stuck, or does nothing; its report is in its chat and Since you
## left.
func rounds(caps: Dictionary, spent: Dictionary, by_purpose: Dictionary, when: String) -> void:
	var box := Kit.column(holder, 8)
	box.name = "Rounds"
	Kit.label(box, "Rounds", "Subhead")
	Kit.paragraph(box, "When something changes (a job is filed or ends, a card is filed or decided, a question is asked or answered, a watch fires or goes quiet, you write on a board item Genesis supervises), Genesis looks over Hyprtown (work under way, what waits for you, the watches agents keep for you, agents talking, mail counts, budgets) and may check in with an agent, follow up a watched task that went quiet, ask one to propose work (which waits for you), nudge something stuck, or do nothing. While work runs and nothing changes it looks once an hour; when nothing runs and nothing changes it makes no round at all. It walks over only for a round that did something; its report is in its chat and Since you left.", "Caption")
	var report: Dictionary = ui.sidecar.rounds
	var count := calls(by_purpose, "rounds")
	Kit.paragraph(box, "Rounds %s: %s of %s (%d call%s)" % [when, money(spent.get("rounds", 0.0)), limit(caps.get("rounds", 0.0)),
		count, "" if count == 1 else "s"], "Callout").name = "RoundsToday"
	var items: Array = report.get("items", [])
	if not items.is_empty():
		var last: Dictionary = items[0]
		var said := str(last.get("report", ""))
		if str(last.get("skipped", "")) != "":
			said = "skipped (%s)" % last["skipped"]
		Kit.paragraph(box, "Last round, %s: %s" % [Records.format_time(str(last.get("at", ""))), said if said != "" else "done"],
			"Caption").name = "LastRound"
	var settings: Dictionary = report.get("settings", {})
	if not settings.is_empty():
		var every := int(settings.get("every_minutes", 10)) if settings.get("on", true) else 0
		var row := Kit.setting(box, "At most every")
		Kit.shrinkable(Kit.segmented(row, PackedStringArray(EVERY_CHOICES.map(func(m): return "Paused" if m == 0 else ("%d min" % m if m < 60 else "%d h" % (m / 60)))),
			EVERY_CHOICES.find(every), func(index: int): send_rounds(EVERY_CHOICES[index]),
			PackedStringArray(EVERY_CHOICES.map(func(m): return "Every%d" % m)))).name = "RoundsEvery"
	cap_row(box, "Rounds, per day", "rounds", ROUNDS_CHOICES, "Rounds", "RoundsCap", caps)
	var now := Kit.button(box, "Make a round now", func():
		if not ui.sidecar.round_now():
			ui.toast("The Hyprtown server is offline."), "Small")
	now.name = "RoundNow"
	now.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	now.disabled = bool(report.get("running", false))

func send_rounds(minutes: int) -> void:
	if not ui.sidecar.rounds_settings({"on": false} if minutes == 0 else {"on": true, "every_minutes": minutes}):
		ui.toast("Not saved: the Hyprtown server is offline.")
	refresh.call_deferred()

## One cap as a segmented control. A value set elsewhere (up to $50) is added as its own choice.
func cap_row(parent: Node, title: String, cap: String, presets: Array, prefix: String, node_name: String, caps: Dictionary) -> void:
	var current := float(caps.get(cap, -1.0))
	var choices: Array = presets.duplicate()
	if current >= 0.0 and not choices.has(current):
		choices.append(current)
		choices.sort()
	var row := Kit.setting(parent, title)
	Kit.shrinkable(Kit.segmented(row, PackedStringArray(choices.map(func(usd): return "Off" if usd == 0.0 else money(usd).trim_suffix(".00"))),
		choices.find(current), func(index: int): send({cap: choices[index]}),
		PackedStringArray(choices.map(func(usd): return "%s%d" % [prefix, roundi(usd * 100.0)])))).name = node_name

func send(caps: Dictionary) -> void:
	if not ui.sidecar.genesis_settings(caps):
		ui.toast("Not saved: the Hyprtown server is offline.")
	# Until the server answers, the buttons go back to what it last said.
	refresh.call_deferred()

static func calls(by_purpose: Dictionary, purpose: String) -> int:
	var entry: Variant = by_purpose.get(purpose, {})
	return int(entry.get("calls", 0)) if entry is Dictionary else 0

static func money(value: Variant) -> String:
	return "$%.2f" % float(value)

static func limit(value: Variant) -> String:
	return "$0 (off)" if float(value) == 0.0 else money(value)
