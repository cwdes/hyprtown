extends RefCounted
## Permissions, the directory window's fourth tab (DECISIONS 140): how much each agent may do on its own, per
## permission, in plain words: Off, Watch, Suggest, Do with my OK or Do and tell me, with what each means; sending,
## spending, publishing and deleting locked at asking first; each agent's daily budget and what it has used today.
##
## Nothing here decides anything. A change is staged on the page, then sent to the Agora server as a preview; the
## server answers with exactly what would change, and only the user's Confirm on that preview applies it
## (sidecar/agora_sidecar/server.py permissions(), charter.set_permissions()). What the page shows afterwards is the
## charter the server sends back, never the press. A server whose charter has no levels yet (schema v1) gets the same
## grid, read-only: its grants shown as the levels they work as today, and no control that would send anything.
##   Permissions > Intro, Legend, [V1Notice], [Notice], [ConfirmChanges], Agent_<id> > Perm_<id>_<cap>, Budget_<id>,
##   Changes > ReviewChanges, DiscardChanges, History
const Tokens = preload("res://scripts/ui/tokens.gd")
const Kit = preload("res://scripts/ui/kit.gd")
const Records = preload("res://scripts/ui/records.gd")
const Levels = preload("res://scripts/charter_levels.gd")
## Budget presets: dollars a day, and tasks a day. -1 is "no limit" (null to the server).
const USD_CHOICES := [1.0, 5.0, 10.0, 20.0, 40.0, -1.0]
## Autonomy presets (DECISIONS 168): one press stages every level the agent may hold, from the server's own table
## (charter.preset_levels, sent as each record's "presets"); what always asks stays asking. Still a preview to confirm.
const PRESET_NAMES := {"watch": "Watch", "assist": "Assist", "trusted": "Trusted"}
const PRESET_MEANS := {"watch": "Only looks: it reads, and nothing it does changes anything.",
	"assist": "Reads and drafts on its own; every change asks you first.",
	"trusted": "Reads, drafts and changes on its own and tells you. Sending, spending, publishing, deleting and new helpers still ask you."}
const TASK_CHOICES := [0, 3, 6, 12, 20, 30, -1]

var ui: CanvasLayer
## What the user changed on the page and hasn't confirmed: "<contractor>|<capability>" -> level, and
## "<contractor>|$<budget field>" -> value (-1 for no limit).
var staged := {}
## The server's preview waiting for the user's Confirm: {token, changes}; {} when none.
var preview := {}
## The server's last word on a request of this world's: [text, colour]; [] when none.
var notice := []
## The latest changes to levels and budgets (the server's log), newest first.
var history: Array = []
var asked_history := false

func setup(owner_ui: CanvasLayer) -> void:
	ui = owner_ui
	ui.sidecar.permissions_changed.connect(on_answer)
	ui.sidecar.budgets_changed.connect(func(_budgets: Dictionary): follow())
	ui.sidecar.received.connect(func(message: Dictionary):
		if str(message.get("type", "")) == "council":
			follow.call_deferred())  # after the council page has kept the report
	ui.sidecar.state_changed.connect(func(_state: String, _detail: String):
		preview = {}  # a token is only good on the connection it came from
		asked_history = false)

func show(animate: bool = true) -> void:
	var charter: Dictionary = ui.sidecar.charter
	ui.shell.begin("Permissions", {"subtitle": "How much each agent may do on its own", "view": "permissions", "animate": animate})
	ui.directory_page.tabs(3)
	var content: VBoxContainer = ui.content
	var intro := Kit.column(content, 2)
	intro.name = "Intro"
	Kit.paragraph(intro, "Choose how much each agent may do on its own. Sending, spending, publishing and deleting always ask you first, whatever you choose.", "Callout")
	Kit.paragraph(intro, "Only you can change this, here: no agent can raise its own level or anyone else's.", "Caption")
	if charter.is_empty():
		ui.not_connected(content, "Permissions are kept by %s, which isn't running. Start it to see and change them." % Records.HELPER)
		return
	var editable: bool = Levels.is_v2(charter) and ui.sidecar.is_ready()
	if not ui.sidecar.is_ready():
		Kit.status_line(content, "%s isn't running: showing permissions as last seen. Nothing can be changed." % Records.HELPER, Tokens.OFFLINE).name = "Stale"
	elif not Levels.is_v2(charter):
		Kit.status_line(content, "Your charter is the older kind, so levels are shown as they work today and can't be changed here yet. Changing them, and daily budgets, arrive with charter v2, which waits for your review.",
			Tokens.NEEDS_YOU).name = "V1Notice"
	elif not asked_history:
		asked_history = ui.sidecar.permissions_history()
	legend(content)
	if not notice.is_empty():
		Kit.status_line(content, notice[0], notice[1]).name = "Notice"
	if not preview.is_empty():
		confirm_card(content)
	for record in charter.get("contractors", []):
		agent_card(content, record, editable)
	council_card(content)
	if editable:
		changes_bar(content)
	history_card(content)

## The council's own budget (DECISIONS 189): what one session and all of them in a day may spend, and how many speeches
## a session may hold. Its members hold no permissions at all; this is all they can use. A press is a request; the next
## report shows what took (council.py keeps each within its limits).
const COUNCIL_SESSION := [1.0, 2.0, 5.0, 10.0]
const COUNCIL_DAILY := [0.0, 3.0, 6.0, 15.0]
const COUNCIL_SPEECHES := [40, 80, 120]
const COUNCIL_MINUTES := [10, 20, 30, 45]
## Talking to one member alone in the council hall (DECISIONS 195): a day's spend over every member and a day's replies.
const COUNCIL_CHAT := [0.0, 0.5, 1.0, 2.0]
const COUNCIL_REPLIES := [20, 40, 100]

func council_card(content: Control) -> void:
	var report: Dictionary = ui.council_page.report
	var caps: Dictionary = report.get("caps", {})
	if caps.is_empty() or not report.get("on", false):
		return
	var card := Kit.card(content)
	card.get_parent().name = "Council"
	Kit.label(card, "Your council", "Subhead")
	Kit.paragraph(card, "Its members hold no permissions: they talk, read the web read-only when Genesis lets them (Lets your council read the web), and advise you. This is what they may spend, and how long a session runs. Today: $%.2f of $%.2f." % [
		float(report.get("spent_today", 0.0)), float(caps.get("daily_usd", 0.0))], "Caption")
	var editable: bool = ui.sidecar.is_ready()
	council_choice(card, "CouncilSession", "Per session", COUNCIL_SESSION, float(caps.get("session_usd", 2.0)), "session_usd", editable)
	council_choice(card, "CouncilDaily", "Per day", COUNCIL_DAILY, float(caps.get("daily_usd", 6.0)), "daily_usd", editable)
	council_choice(card, "CouncilSpeeches", "Speeches a session", COUNCIL_SPEECHES, float(caps.get("max_speeches", 80)), "max_speeches", editable)
	council_choice(card, "CouncilMinutes", "Session length", COUNCIL_MINUTES, float(caps.get("minutes", 20)), "minutes", editable)
	var chat: Dictionary = report.get("chat", {})
	Kit.paragraph(card, "Talking to one member alone in the hall (E near it): one call at low effort a reply, about a cent, no tools. Today: $%.2f, %d replies." % [
		float(chat.get("spent_today", 0.0)), int(chat.get("replies_today", 0))], "Caption").name = "ChatWords"
	council_choice(card, "CouncilChat", "Talk, per day", COUNCIL_CHAT, float(caps.get("chat_usd", 0.5)), "chat_usd", editable)
	council_choice(card, "CouncilReplies", "Replies a day", COUNCIL_REPLIES, float(caps.get("chat_replies", 40)), "chat_replies", editable)

func council_choice(card: Control, id: String, title: String, presets: Array, now: float, field: String, editable: bool) -> void:
	var choices: Array = presets.duplicate()
	if not choices.has(now):
		choices.append(now)
		choices.sort()
	var line := Kit.flow(card, 8)
	Kit.label(line, title, "Body").size_flags_vertical = Control.SIZE_SHRINK_CENTER
	var counted := field in ["max_speeches", "minutes", "chat_replies"]
	var words := PackedStringArray(choices.map(func(v): return ("%d min" % int(v)) if field == "minutes" else (str(int(v)) if counted else ("Off" if v == 0.0 else "$%.2f" % v))))
	var control := Kit.segmented(line, words, choices.find(now), func(index: int):
		var value: Variant = int(choices[index]) if counted else float(choices[index])
		if not ui.sidecar.send({"type": "council", "action": "caps", "caps": {field: value}}):
			ui.toast("Not saved: the Hyprtown server is offline."),
		PackedStringArray(choices.map(func(v): return "%s%d" % [id, roundi(float(v) * 100.0)])))
	control.name = id
	for button in control.get_children():
		if button is BaseButton:
			button.disabled = not editable

## "What does this mean?": the five steps, one line each.
func legend(content: Control) -> void:
	var card := Kit.card(content, "Surface")
	card.get_parent().name = "Legend"
	Kit.label(card, "What do the levels mean?", "Subhead")
	for step in Levels.STEPS:
		var line := Kit.row(card, 8)
		var name := Kit.label(line, Levels.NAMES[step], "Callout", Tokens.PRIMARY)
		name.custom_minimum_size.x = 128
		Kit.paragraph(line, Levels.MEANS[step], "Body").size_flags_horizontal = Control.SIZE_EXPAND_FILL

## One agent: each permission the charter lets it hold, its level control and what that level means, and its budget.
func agent_card(content: Control, record: Dictionary, editable: bool) -> void:
	var charter: Dictionary = ui.sidecar.charter
	var id: String = record["id"]
	var card := Kit.card(content)
	card.get_parent().name = "Agent_" + id
	var top := Kit.row(card, 10)
	Kit.avatar(top, record, 32)
	var names := Kit.column(top, 1)
	names.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	Kit.label(names, record["name"], "Subhead")
	Kit.paragraph(names, str(record.get("role", "")), "Caption", Tokens.SECONDARY)
	# Today's use under its name (not beside it, where a narrow window has no room).
	usage_line(names, id)
	if record.has("presets") and not (record["presets"] as Dictionary).is_empty():
		preset_row(card, record, editable)
	var held := Levels.held(charter, record)
	if held.is_empty():
		Kit.paragraph(card, "Nothing beyond conversation: the charter gives %s no permissions." % record["name"], "Body").name = "Nothing_" + id
	for capability_id in held:
		permission_row(card, record, ui.sidecar.capability(capability_id), editable)
	budget_rows(card, record, editable)

## Watch / Assist / Trusted: which preset its levels (with what's staged) match now, and a press to stage another.
func preset_row(card: Control, record: Dictionary, editable: bool) -> void:
	var id: String = record["id"]
	var names: Array = ui.sidecar.charter.get("preset_names", ["watch", "assist", "trusted"])
	var now := staged_preset(record)
	var row := Kit.column(card, 4)
	row.name = "Autonomy_" + id
	var heading := Kit.row(row, 8)
	Kit.label(heading, "How much on its own", "Callout", Tokens.PRIMARY).size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var line := Kit.segmented(row, PackedStringArray(names.map(func(name): return PRESET_NAMES.get(name, str(name)))),
		names.find(now), stage_preset.bind(record), PackedStringArray(names.map(func(name): return "Preset_%s_%s" % [id, name])))
	line.get_parent().name = "Presets"
	for index in names.size():
		var button := line.get_child(index) as Button
		button.tooltip_text = PRESET_MEANS.get(names[index], "")
		button.disabled = not editable
	Kit.paragraph(row, PRESET_MEANS.get(now, "A mix you chose permission by permission, below."), "Caption", Tokens.SECONDARY).name = "PresetMeans"

## The preset the agent's levels match with the staged changes applied, or "" for a mix.
func staged_preset(record: Dictionary) -> String:
	var presets: Dictionary = record.get("presets", {})
	for name in ["trusted", "assist", "watch"]:
		var levels: Dictionary = presets.get(name, {})
		var matches := not levels.is_empty()
		for capability_id in levels:
			var key := "%s|%s" % [record["id"], capability_id]
			if str(staged.get(key, Levels.level(ui.sidecar.charter, record, capability_id))) != str(levels[capability_id]):
				matches = false
				break
		if matches:
			return name
	return ""

func stage_preset(index: int, record: Dictionary) -> void:
	var names: Array = ui.sidecar.charter.get("preset_names", ["watch", "assist", "trusted"])
	var levels: Dictionary = record.get("presets", {}).get(names[index], {})
	for capability_id in levels:
		var key := "%s|%s" % [record["id"], capability_id]
		if str(levels[capability_id]) == Levels.level(ui.sidecar.charter, record, capability_id):
			staged.erase(key)
		else:
			staged[key] = str(levels[capability_id])
	notice = []
	ui.refresh_view()

## One permission: its plain name and line, the level control, and what the chosen level means for it.
func permission_row(card: Control, record: Dictionary, capability: Dictionary, editable: bool) -> void:
	var id: String = record["id"]
	var capability_id: String = capability["id"]
	var key := "%s|%s" % [id, capability_id]
	var now := Levels.level(ui.sidecar.charter, record, capability_id)
	var chosen: String = staged.get(key, now)
	var row := Kit.column(card, 4)
	row.name = "Perm_%s_%s" % [id, capability_id.replace(".", "_")]
	Kit.separator(row)
	var heading := Kit.row(row, 8)
	var title := Kit.paragraph(heading, str(capability.get("label", capability_id)), "Callout", Tokens.PRIMARY)
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	if Levels.always_asks(capability):
		Kit.chip(heading, "Always asks first", Tokens.NEEDS_YOU, "Sending, spending, publishing and deleting always ask you first: no level can let it act alone.").name = "Locked"
	if capability.get("status", "active") != "active":
		Kit.chip(heading, "Not built yet", Tokens.OFFLINE, "The charter grants it, but the Hyprtown server has no tool for it yet, so it does nothing.")
	if chosen != now:
		Kit.chip(heading, "Changed · was %s" % Levels.NAMES.get(now, now), Tokens.INFO).name = "Staged"
	var plain := str(capability.get("plain", capability.get("summary", "")))
	if plain != "":
		Kit.paragraph(row, plain, "Caption")
	var steps := PackedStringArray(Levels.STEPS.map(func(step): return Levels.NAMES[step]))
	var line := Kit.shrinkable(Kit.segmented(row, steps, Levels.STEPS.find(chosen), stage.bind(id, capability_id, now),
		PackedStringArray(Levels.STEPS.map(func(step): return "Level_%s_%s_%s" % [id, capability_id.replace(".", "_"), step]))))
	line.get_parent().name = "Levels"
	for index in Levels.STEPS.size():
		var button := line.get_child(index) as Button
		var step: String = Levels.STEPS[index]
		button.tooltip_text = Levels.meaning(step, capability)
		button.accessibility_name = "%s: %s. %s" % [capability.get("label", capability_id), Levels.NAMES[step], Levels.meaning(step, capability)]
		if not editable or not Levels.settable(step, capability):
			button.disabled = true
	Kit.paragraph(row, Levels.meaning(chosen, capability), "Caption", Tokens.SECONDARY).name = "Means"

## Its daily budget: model spend and, where it starts tasks, how many; v1 has none.
func budget_rows(card: Control, record: Dictionary, editable: bool) -> void:
	var id: String = record["id"]
	var box := Kit.column(card, 6)
	box.name = "Budget_" + id
	Kit.separator(box)
	Kit.label(box, "Daily budget", "Callout", Tokens.PRIMARY)
	if not Levels.is_v2(ui.sidecar.charter) or not record.has("budget"):
		Kit.paragraph(box, "Daily budgets arrive with charter v2.", "Caption")
		return
	var budget: Dictionary = record["budget"]
	var set_in := str(record.get("budget_set_in", ""))
	if set_in != "":  # a project desk's agent: its entry's limits are the one number (DECISIONS 216)
		editable = false
	budget_choice(box, id, "usd_per_day", "Model spend", USD_CHOICES, budget, editable,
		func(value): return "No limit" if value < 0 else Records.money(value).trim_suffix(".00"))
	if record.get("held", []).has("world.change") or budget.get("tasks_per_day") != null:
		budget_choice(box, id, "tasks_per_day", "Tasks started", TASK_CHOICES, budget, editable,
			func(value): return "No limit" if value < 0 else ("None" if value == 0 else str(value)))
	Kit.paragraph(box, "When it's reached, %s says so and stops spending until you raise it or the day ends." % record["name"], "Caption")
	if set_in != "":
		Kit.paragraph(box, "Set in one place: %s (limits.usd_per_day beside it); a change there applies at once." % set_in, "Caption").name = "BudgetSetIn"

func budget_choice(parent: Control, id: String, field: String, title: String, presets: Array, budget: Dictionary,
		editable: bool, words: Callable) -> void:
	var key := "%s|$%s" % [id, field]
	var raw = budget.get(field)
	var now: float = -1.0 if raw == null else float(raw)
	var chosen: float = float(staged.get(key, now))
	var choices: Array = presets.map(func(value): return float(value))
	for value in [now, chosen]:
		if not choices.has(value):
			choices.insert(choices.size() - 1, value)  # a value set elsewhere is a choice of its own, before "No limit"
	var row := Kit.setting(parent, title)
	row.name = "Budget_%s_%s" % [id, field]
	var line := Kit.shrinkable(Kit.segmented(row, PackedStringArray(choices.map(func(value): return words.call(value))), choices.find(chosen),
		func(index: int): stage_budget(id, field, now, choices[index])))
	for button in line.get_children():
		(button as Button).disabled = not editable
	if chosen != now:
		var staged_chip := Kit.chip(row, "Changed · was %s" % words.call(now), Tokens.INFO)
		staged_chip.name = "Staged"
		staged_chip.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN

## Today's use against the budget, from the server's `budgets` report: "$1.20 of $40.00 today · 1 of 6 tasks".
func usage_line(parent: Control, id: String) -> void:
	var report: Dictionary = ui.sidecar.budgets.get("agents", {}).get(id, {})
	if report.is_empty():
		return
	var budget: Dictionary = report.get("budget", {})
	var parts := PackedStringArray()
	var usd = budget.get("usd_per_day")
	parts.append("%s%s today" % [Records.money(report.get("usd", 0.0)), "" if usd == null else " of %s" % Records.money(usd)])
	var tasks = budget.get("tasks_per_day")
	if tasks != null or int(report.get("tasks", 0)) > 0:
		parts.append("%d%s task%s" % [int(report.get("tasks", 0)), "" if tasks == null else " of %d" % int(tasks), "" if tasks != null and int(tasks) == 1 else "s"])
	var reached := str(report.get("reached", ""))
	var chip := Kit.chip(parent, "Budget reached" if reached != "" else " · ".join(parts), Tokens.NEEDS_YOU if reached != "" else Tokens.INFO,
		reached if reached != "" else "What it has used today, against its daily budget.")
	chip.name = "Usage"
	chip.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	chip.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN

## Review / Discard, under the agents, while anything is staged.
func changes_bar(content: Control) -> void:
	var bar := Kit.flow(content, 8)
	bar.name = "Changes"
	bar.alignment = FlowContainer.ALIGNMENT_END
	var count := staged.size()
	Kit.paragraph(bar, "No changes" if count == 0 else "%d change%s not saved yet" % [count, "" if count == 1 else "s"], "Callout",
		Tokens.SECONDARY).size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var discard := Kit.button(bar, "Discard", discard_changes, "Ghost")
	discard.name = "DiscardChanges"
	discard.disabled = count == 0
	var review := Kit.button(bar, "Review changes…", review_changes, "Primary")
	review.name = "ReviewChanges"
	review.disabled = count == 0 or not preview.is_empty()

## The server's preview: exactly what would change, and Confirm.
func confirm_card(content: Control) -> void:
	var card := Kit.card(content)
	card.get_parent().name = "ConfirmChanges"
	Kit.label(card, "Confirm these changes", "Subhead")
	for change in preview.get("changes", []):
		Kit.paragraph(card, describe(change), "Body", Tokens.PRIMARY)
	Kit.paragraph(card, "They take effect as soon as you confirm, and are kept in a log of who changed what and when.", "Caption")
	var buttons := Kit.row(card, 8)
	Kit.spacer(buttons)
	Kit.button(buttons, "Back", cancel_preview, "Ghost").name = "BackButton"
	Kit.button(buttons, "Confirm", confirm, "Primary").name = "ConfirmButton"

## The latest changes, from the server's log.
func history_card(content: Control) -> void:
	if history.is_empty():
		return
	var card := Kit.card(content, "Surface")
	card.get_parent().name = "History"
	Kit.label(card, "Recent changes", "Subhead")
	for entry in history.slice(0, 8):
		Kit.paragraph(card, "%s · %s" % [Records.format_time(str(entry.get("at", ""))), describe(entry)], "Caption")

## "Builder · Changes your world: Do with my OK → Do and tell me", or a budget field likewise.
func describe(change: Dictionary) -> String:
	var who := Records.contractor_name(ui.world, str(change.get("contractor_id", "")))
	if change.has("capability"):
		var label := str(change.get("label", ui.sidecar.capability(str(change["capability"])).get("label", change["capability"])))
		return "%s · %s: %s → %s" % [who, label, Levels.NAMES.get(str(change["old"]), change["old"]), Levels.NAMES.get(str(change["new"]), change["new"])]
	var field := str(change.get("budget", ""))
	var shown := func(value): return "no limit" if value == null else (Records.money(value) if field == "usd_per_day" else str(int(value)))
	return "%s · %s a day: %s → %s" % [who, "model spend" if field == "usd_per_day" else "tasks", shown.call(change.get("old")), shown.call(change.get("new"))]

# ---- the user's presses --------------------------------------------------------------------------

func stage(index: int, contractor_id: String, capability_id: String, now: String) -> void:
	var key := "%s|%s" % [contractor_id, capability_id]
	if Levels.STEPS[index] == now:
		staged.erase(key)
	else:
		staged[key] = Levels.STEPS[index]
	notice = []
	ui.refresh_view()

func stage_budget(contractor_id: String, field: String, now: float, value: float) -> void:
	var key := "%s|$%s" % [contractor_id, field]
	if value == now:
		staged.erase(key)
	else:
		staged[key] = value
	notice = []
	ui.refresh_view()

func discard_changes() -> void:
	staged.clear()
	preview = {}
	notice = []
	ui.refresh_view()

## The staged changes as the server takes them.
func requested() -> Array:
	var out := []
	for key in staged:
		var parts: PackedStringArray = str(key).split("|")
		if parts[1].begins_with("$"):
			var value: float = staged[key]
			var field := parts[1].trim_prefix("$")
			out.append({"contractor_id": parts[0], "budget": {field: null if value < 0 else (int(value) if field == "tasks_per_day" else value)}})
		else:
			out.append({"contractor_id": parts[0], "capability": parts[1], "level": staged[key]})
	return out

func review_changes() -> void:
	if staged.is_empty():
		return
	if not ui.sidecar.permissions_preview(requested()):
		notice = ["Not sent: the Hyprtown server is offline.", Tokens.OFFLINE]
		ui.refresh_view()

func confirm() -> void:
	if preview.is_empty():
		return
	if not ui.sidecar.permissions_confirm(str(preview.get("token", ""))):
		notice = ["Not saved: the Hyprtown server is offline.", Tokens.OFFLINE]
		ui.refresh_view()

func cancel_preview() -> void:
	ui.sidecar.permissions_cancel(str(preview.get("token", "")))
	preview = {}
	ui.refresh_view()

## The server answered: a preview to confirm, a refusal, or the changes saved (to every world).
func on_answer(answer: Dictionary) -> void:
	match str(answer.get("state", "")):
		"preview":
			preview = {"token": str(answer.get("token", "")), "changes": answer.get("changes", [])}
			notice = []
		"outside":
			# Giving more is confirmed outside the game (sidecar outside.py): the preview stays until it's saved.
			notice = [str(answer.get("detail", "Confirm this on your desktop.")), Tokens.NEEDS_YOU]
		"refused":
			preview = {}
			notice = [str(answer.get("detail", "Not changed.")), Tokens.FAILED]
		"unchanged":
			preview = {}
			staged.clear()
			notice = [str(answer.get("detail", "Nothing would change.")), Tokens.OFFLINE]
		"saved":
			var mine := not preview.is_empty()
			preview = {}
			if mine:
				staged.clear()
				notice = ["Saved. The agents' cards, “what can you do?” and the Org page show it now.", Tokens.SUCCESS]
				ui.toast("Permissions saved")
			history = answer.get("history", history)
		"history":
			history = answer.get("history", [])
	follow()

## Redraw while the page is open.
func follow() -> void:
	if ui.current_view == "permissions":
		ui.refresh_view()
