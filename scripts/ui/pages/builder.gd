extends RefCounted
## The Builder section of About: which engine Builder's tasks run on (your own Claude Code on your Claude
## subscription, or the API key) and why, its caps per run and per day, today's Claude Code runs and a subscription
## limit it hit (sidecar/agora_sidecar/claude_code.py). It shows only the server's `builder` report; a press is a
## request, and the controls show what the server's next report says, never the press itself.
##   Builder > BuilderNote, BuilderLimit [UseApi], BuilderEngine, BuilderToday, BuilderSettings [MaxTurns, MaxMinutes,
##   RunsSetIn] (each agent's runs a day are set in one place, not here: DECISIONS 216)
const Kit = preload("res://scripts/ui/kit.gd")
const Tokens = preload("res://scripts/ui/tokens.gd")
const ENGINES := ["auto", "claude_code", "api"]
const ENGINE_WORDS := ["Automatic", "Claude Code (your subscription)", "API"]
## The choices, as the server's cap names (claude_code.DEFAULT_CAPS). The server takes any value in its ranges.
const TURN_CHOICES := [40, 80, 150, 300]
const MINUTE_CHOICES := [20, 45, 90, 180]

var ui: CanvasLayer
var holder: VBoxContainer

func setup(owner_ui: CanvasLayer) -> void:
	ui = owner_ui
	ui.sidecar.builder_changed.connect(func(_builder: Dictionary): refresh())

## Adds the section to About's column, and asks the server to look for Claude Code again.
func build(parent: Node) -> void:
	holder = Kit.column(parent, 8)
	holder.name = "Builder"
	ui.sidecar.builder_refresh()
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
	Kit.label(heading, "Mason", "Subhead")
	Kit.paragraph(heading, "The Mason can do its tasks with your own Claude Code, signed in with your Claude subscription (no API credit, and it can do more), or with your Anthropic API key, billed per task within the budget you approve. Either way it works on a private copy with file tools only, no shell and no web; the Hyprtown server checks every changed file, runs the checks in the sandbox and merges only the exact commit you approve.")
	var builder: Dictionary = ui.sidecar.builder
	if not ui.sidecar.is_ready() or builder.is_empty():
		Kit.paragraph(holder, "Not connected", "Callout").name = "BuilderOffline"
		return
	Kit.paragraph(holder, str(builder.get("note", "")), "Callout", Tokens.PRIMARY).name = "BuilderNote"
	var limit: Dictionary = builder.get("limit", {})
	if not limit.is_empty():
		var box := Kit.column(holder, 6)
		box.name = "BuilderLimit"
		Kit.paragraph(box, str(limit.get("detail", "")), "Callout", Tokens.NEEDS_YOU)
		if str(builder.get("engine", "")) == "claude_code":
			Kit.button(box, "Use the API instead", func(): send({"engine": "api"}), "Small").name = "UseApi"
	var chosen := str(builder.get("chosen", ""))
	var row := Kit.setting(holder, "Engine")
	Kit.shrinkable(Kit.segmented(row, PackedStringArray(ENGINE_WORDS), ENGINES.find(chosen if chosen != "" else "auto"),
		func(index: int): send({"engine": ENGINES[index]}),
		PackedStringArray(["EngineAuto", "EngineClaudeCode", "EngineApi"]))).name = "BuilderEngine"
	var caps: Dictionary = builder.get("caps", {})
	var runs := int(builder.get("runs_today", 0))
	var day := str(builder.get("date", ""))
	var when := "today" if day == "" or day == Time.get_date_string_from_system() else "on %s" % day
	var today := "Claude Code runs %s: %d of %s" % [when, runs, cap_words(caps.get("daily_runs", -1))]
	if caps.has("builder_runs"):  # each agent's own day, then all of them together (claude_code.py)
		var own: Dictionary = builder.get("runs_by_agent", {}) if builder.get("runs_by_agent") is Dictionary else {}
		today = "Claude Code runs %s: the Mason %d of %s · the Analyst %d of %s · all %d of %s" % [when,
			int(own.get("builder", 0)), cap_words(caps["builder_runs"]), int(own.get("lab", 0)), cap_words(caps.get("lab_runs", -1)),
			runs, cap_words(caps.get("daily_runs", -1))]
	Kit.paragraph(holder, today, "Callout").name = "BuilderToday"
	var box := Kit.column(holder, 8)
	box.name = "BuilderSettings"
	cap_row(box, "Turns per task", "max_turns", TURN_CHOICES, "Turns", "MaxTurns", caps)
	cap_row(box, "Minutes per task", "max_minutes", MINUTE_CHOICES, "Minutes", "MaxMinutes", caps)
	Kit.paragraph(box, "Runs a day: each agent's number is set in one place, the Mason's and the Analyst's on the Permissions page (tasks a day), a project desk's in its entry in ~/.agent-agora/projects.json (limits.runs_per_day). All agents together may start the sum of those numbers, so no agent can use up another's.", "Caption").name = "RunsSetIn"
	Kit.paragraph(box, "Your Claude subscription's usage is shared with your own Claude Code, so these caps keep the Mason's share small: a task stops at its turn or time cap and says so, and once the day's tasks are used an approval waits. When your subscription's limit is reached, the task stops and says so here.", "Caption")

## A day's cap as the server reports it: -1 is no limit.
static func cap_words(value: Variant) -> String:
	return "no limit" if value == null or int(value) < 0 else str(int(value))

## One cap as a segmented control. A value set elsewhere is added as its own choice.
func cap_row(parent: Node, title: String, cap: String, presets: Array, prefix: String, node_name: String, caps: Dictionary) -> void:
	var current := int(caps.get(cap, -1))
	var choices: Array = presets.duplicate()
	if current >= 0 and not choices.has(current):
		choices.append(current)
		choices.sort()
	var row := Kit.setting(parent, title)
	Kit.shrinkable(Kit.segmented(row, PackedStringArray(choices.map(func(value): return "None" if value == 0 else str(value))),
		choices.find(current), func(index: int): send({"caps": {cap: choices[index]}}),
		PackedStringArray(choices.map(func(value): return "%s%d" % [prefix, value])))).name = node_name

func send(changes: Dictionary) -> void:
	if not ui.sidecar.builder_settings(changes):
		ui.toast("Not saved: the Hyprtown server is offline.")
	# Until the server answers, the controls go back to what it last said.
	refresh.call_deferred()
