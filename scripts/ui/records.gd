extends RefCounted
## Words for the Agora server's records: names, colours, run and grant states, times and the connection.
## Every page draws from these so the same record reads the same everywhere. Pure functions: they read
## the records they are given and never change them.

## What a helper is doing, as the runtime reports it.
const HELPER_WORDS := {"arriving": "on the way", "thinking": "thinking", "working": "working", "waiting": "waiting",
	"needs_you": "needs you", "done": "done", "failed": "failed", "returning": "delivering", "gone": "finished"}
const RUN_WORDS := {"running": "in progress", "completed": "finished", "cancelled": "cancelled",
	"interrupted": "interrupted", "failed": "failed"}
const MERGE_WORDS := {"merged": "merged", "rejected": "rejected", "failed": "could not be merged"}
const MONTHS := ["Jan", "Feb", "Mar", "Apr", "May", "Jun", "Jul", "Aug", "Sep", "Oct", "Nov", "Dec"]

static func contractor_name(world: Node, contractor_id: String) -> String:
	var record: Dictionary = world.contractor_record(contractor_id)
	return record.get("name", contractor_id.capitalize())

## Where a place is, in a sentence: "the cliff house", "Builder's hall", "the post", from the world's own place names.
## "" for a place the world doesn't have.
static func place_phrase(world: Node, place_id: String) -> String:
	if world == null:
		return ""
	var name := str(world.place_record(place_id).get("name", ""))
	if name == "":
		return ""
	# A name with an owner ("Builder's hall") is already a proper name; the others read as "the cliff house".
	return name if name.contains("'") else "the " + name.to_lower()

## Where a contractor lives, in a sentence (place_phrase() of its home), or "" if the world has no place for it.
static func home_phrase(world: Node, contractor_id: String) -> String:
	return place_phrase(world, str(world.contractor_record(contractor_id).get("home_place_id", "")))

## An agent's colour in the interface (its avatar): the colour it wears in the world, its record's accent, which dyes its
## clothes and lights its seam (DECISIONS 264), raised to at least LIFT in value for the dark initial drawn on it, with
## its hue and most of its saturation kept (mixing in white turned the deep red rose and the amber tan).
const LIFT := 0.85
static func contractor_color(record: Dictionary) -> Color:
	var colour := Color(record.get("accent", "bdc9ac"))
	if colour.v >= LIFT:
		return colour
	return Color.from_hsv(colour.h, colour.s * 0.9, LIFT)

## A grant's mode in words: "on its own", "asks you first", or (charter v2's Suggest) "suggests only".
static func mode_text(mode: String) -> String:
	return {"allow": "on its own", "suggest": "suggests only"}.get(mode, "asks you first")

## Dollars as people read them: "$1.20".
static func money(value: Variant) -> String:
	return "$%.2f" % float(value)

## A server time as people say it, in local time: "Today 10:09", "Yesterday 18:31", "Sep 28, 12:48"
## (with the year when it is not this year).
static func format_time(iso: String) -> String:
	if iso.length() < 16:
		return iso
	# Sidecar times are UTC ISO-8601; days are counted in local time.
	var bias: int = Time.get_time_zone_from_system().get("bias", 0)
	var local := Time.get_unix_time_from_datetime_string(iso.left(19)) + bias * 60
	var now := int(Time.get_unix_time_from_system()) + bias * 60
	var at := Time.get_datetime_dict_from_unix_time(local)
	var clock := "%02d:%02d" % [at["hour"], at["minute"]]
	var days := floori(now / 86400.0) - floori(local / 86400.0)
	if days == 0:
		return "Today " + clock
	if days == 1:
		return "Yesterday " + clock
	var date := "%s %d" % [MONTHS[at["month"] - 1], at["day"]]
	if at["year"] != Time.get_datetime_dict_from_unix_time(now)["year"]:
		date += " %d" % at["year"]
	return "%s, %s" % [date, clock]

static func files_text(count: int) -> String:
	return "%d file%s" % [count, "" if count == 1 else "s"]

static func artifact_of(run: Dictionary, kind: String) -> Dictionary:
	for artifact in run.get("artifacts", []):
		if artifact["kind"] == kind:
			return artifact
	return {}

## Builder's engine in plain words, from the server's `builder` report (claude_code.py's snapshot). A task that will
## run on the owner's Claude Code is not billed per token: it uses their plan's usage, so no dollar cap is shown for it.
static func on_claude_code(builder: Dictionary) -> bool:
	return str(builder.get("engine", "")) == "claude_code"

## "your Claude Code subscription (Claude Max)", or "your Claude Code subscription" when the plan isn't known. Signed
## in with an API key, Claude Code bills that key, and this says so instead of claiming a subscription.
static func claude_code_account(builder: Dictionary) -> String:
	var cli: Dictionary = builder.get("cli", {})
	if str(cli.get("method", "")).begins_with("api_key"):
		return "your Claude Code (signed in with an API key)"
	var plan := str(cli.get("plan", "")).strip_edges()
	return "your Claude Code subscription (Claude %s)" % plan.capitalize() if plan != "" else "your Claude Code subscription"

## "Up to 80 turns · 45 min · task 2 of 6 today": the real limits of a task about to start. Once the day's tasks are
## used it says so, because an approval then waits (claude_code.Engine.may_start).
static func claude_code_limits(builder: Dictionary) -> String:
	var caps: Dictionary = builder.get("caps", {})
	var day := builder_day(builder)
	var number: int = day[0] + 1
	var daily: int = day[1]
	var today := "task %d today" % number if daily < 0 else ("task %d of %d today" % [number, daily] if number <= daily else "today's %d tasks are used, so this waits" % daily)
	return "Up to %d turns · %d min · %s" % [int(caps.get("max_turns", 0)), int(caps.get("max_minutes", 0)), today]

## [Builder's Claude Code runs today, its cap for the day]: its own cap (builder_runs, with runs_by_agent) when the
## server reports one, else the day's cap for all agents. A cap of -1 is no limit.
static func builder_day(builder: Dictionary) -> Array:
	var caps: Dictionary = builder.get("caps", {})
	if caps.has("builder_runs"):
		var own: Dictionary = builder.get("runs_by_agent", {}) if builder.get("runs_by_agent") is Dictionary else {}
		return [int(own.get("builder", 0)), int(caps["builder_runs"])]
	return [int(builder.get("runs_today", 0)), int(caps.get("daily_runs", 0))]

## What a run is doing in one phrase, including where a finished task's change stands.
static func run_status(run: Dictionary) -> String:
	var words: String = RUN_WORDS.get(run["status"], run["status"])
	if run.get("source") == "task" and run["status"] == "completed":
		var merge: Dictionary = run.get("merge", {})
		if not merge.is_empty():
			words = MERGE_WORDS.get(merge["status"], merge["status"])
		elif run.has("review"):
			words = "ready for your review"
	return words

## What the interface calls the Agora server in its offline states (usability fix 22): a newcomer has no idea what a
## server is; the About page and the log keep the technical name.
const HELPER := "Hyprtown's helper program"
## One line on why it might have stopped, under every "Not connected".
const OFFLINE_WHY := "It runs in the background on this computer and keeps your contractors' records. It may not have started since the computer restarted, or it ran into a problem (its log says which)."

static func connection_summary(sidecar: Node) -> String:
	if sidecar.state != "ready":
		return "Offline: %s isn't running, so contractors can't talk until it starts." % HELPER
	if not sidecar.live:
		return "Hyprtown server connected with the offline test model. Replies are canned; no AI is running."
	return "Hyprtown server connected · %s. Conversations and memory are stored locally in ~/.agent-agora." % sidecar.model
