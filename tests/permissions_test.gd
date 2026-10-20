extends SceneTree
## The Permissions tab (DECISIONS 140): read-only against a charter without levels (v1), a level control per permission
## against one with them (v2), the risky ones locked, a change that is only a preview until it is confirmed, budgets
## with today's use, reports in the inbox and the agent's chat, suggestions on approval cards, and the world's words
## for a suggest-only grant. The Agora server's messages are fed in directly with the socket paused; what the page
## would send is read from the client's outbox. Structure and state only.
##   godot --headless --path . --script tests/permissions_test.gd
const Wait = preload("res://tests/wait.gd")
const Levels = preload("res://scripts/charter_levels.gd")
const Asks = preload("res://scripts/asks.gd")
const ChatFormat = preload("res://scripts/ui/chat_format.gd")
## The risks a v1 charter file doesn't carry (charter.V1_RISKS), to build a v2 server's message from it.
const V1_RISKS := {"memory.notebook": "draft", "contractors.create": "change", "world.change": "change",
	"agora.status": "read", "user.notify": "draft", "mail.read": "read", "mail.tidy": "outward", "genesis.ask": "draft",
	"contractors.ask": "draft", "github.publish": "outward", "mail.brief": "read", "contractors.talk": "read",
	"world.explain": "draft"}
var finished := false
var scene: Node3D
var ui
var sidecar
var policy: Dictionary

func _initialize() -> void:
	OS.set_environment("AGORA_PORT", "1")  # hermetic: never a running Agora server
	run.call_deferred()
	watchdog.call_deferred()

func watchdog() -> void:
	await create_timer(120.0).timeout
	if not finished:
		push_error("Permissions test timed out.")
		quit(1)

func frames(count: int = 2) -> void:
	for frame in count:
		await process_frame

func text_of(control: Node) -> String:
	var texts := control.find_children("*", "Label", true, false).map(func(label): return label.text)
	texts.append_array(control.find_children("*", "RichTextLabel", true, false).map(func(label): return label.get_parsed_text()))
	return " ".join(texts)

func button(name: String) -> Button:
	return ui.content.find_child(name, true, false) as Button

func run() -> void:
	scene = load("res://scenes/nordic.tscn").instantiate()
	root.add_child(scene)
	await process_frame
	ui = scene.ui
	sidecar = scene.sidecar
	root.content_scale_size = Vector2i.ZERO
	root.size = Vector2i(1440, 900)
	sidecar.set_process(false)
	sidecar.outbox = []
	policy = JSON.parse_string(FileAccess.get_file_as_string("res://data/charter.json"))
	check_levels_table()
	await check_v1_read_only()
	await check_v2_change_and_confirm()
	await check_presets()
	await check_budgets()
	await check_reports_and_suggestions()
	finished = true
	scene.queue_free()
	await process_frame
	Wait.done(self, "PASS: the level table mirrors the server's; a v1 charter is shown read-only as the levels it works as; a v2 one gets a control per permission with the risky ones locked, a staged change that is only a preview until confirmed, and the saved charter; budgets with today's use and a budget change; reports in the inbox, the digest and the chat; suggestion cards; suggest-only words")

## The table the page explains with is the server's (charter.resolve_level()).
func check_levels_table() -> void:
	var change := {"id": "c", "risk": "change", "always_ask": false}
	var outward := {"id": "o", "risk": "outward", "always_ask": true}
	var read := {"id": "r", "risk": "read", "always_ask": false}
	assert(Levels.STEPS.map(func(step): return Levels.mode(step, change)) == ["", "", "suggest", "ask", "allow"])
	assert(Levels.STEPS.map(func(step): return Levels.mode(step, outward)) == ["", "", "suggest", "ask", "ask"], "always asks")
	assert(Levels.STEPS.map(func(step): return Levels.mode(step, read)) == ["", "allow", "allow", "ask", "allow"])
	assert(Levels.outcome("tell", change) == "report" and Levels.outcome("tell", read) == "act")
	assert(not Levels.settable("tell", outward) and Levels.settable("ask", outward) and not Levels.settable("ask", read))
	assert(Levels.meaning("tell", outward).begins_with("Locked"))
	assert(Levels.is_v2({"schema_version": 2}) and not Levels.is_v2({}))

func records(v2: bool) -> Array:
	var out := []
	for record in scene.seed["contractors"]:
		if not policy["org"].has(record["id"]):
			continue  # not in the charter: the server leaves it out too
		var held: Dictionary = policy["grants"].get(record["id"], {})
		var levels := {}
		for id in held:
			levels[id] = Levels.MODE_LEVELS.get(held[id], held[id])  # a v1 file's modes, or a v2 file's levels
		if record["id"] == "builder":
			levels["world.change"] = "ask"  # these checks stage it up from Do with my OK (its default is Do and tell me)
		var entry := {"id": record["id"], "name": record["name"], "role": record["role"], "description": record["description"],
			"accent": record["accent"], "home_place_id": record["home_place_id"], "origin": "seed", "style": record["style"],
			"slot": -1, "created_by": null, "approved_at": null, "reports_to": policy["org"][record["id"]],
			"grants": Levels.modes(levels, capabilities())}
		if v2:
			entry.merge({"levels": levels, "held": levels.keys(), "budget": policy.get("budgets", {}).get(record["id"],
				{"usd_per_day": 40.0 if record["id"] == "builder" else 10.0, "tasks_per_day": 6 if record["id"] == "builder" else null}),
				"presets": presets(levels.keys())})
		out.append(entry)
	return out

## The server's presets for what an agent holds (charter.preset_level, DECISIONS 168), as its charter message carries them.
func presets(held: Array) -> Dictionary:
	var out := {"watch": {}, "assist": {}, "trusted": {}}
	for capability in capabilities():
		if not held.has(capability["id"]) or capability["id"] == "user.notify" or capability.get("status", "active") != "active":
			continue
		var always: bool = capability["always_ask"]
		var quiet: bool = capability["risk"] in ["read", "draft"]
		out["watch"][capability["id"]] = "watch"
		out["assist"][capability["id"]] = "ask" if always or not quiet else "tell"
		out["trusted"][capability["id"]] = "ask" if always else "tell"
	return out

## The charter file's capabilities, with the v2 fields a v1 file lacks.
func capabilities() -> Array:
	var out := []
	for capability in policy["capabilities"]:
		var risk: String = capability.get("risk", V1_RISKS.get(capability["id"], "change"))
		out.append(capability.merged({"risk": risk, "always_ask": Levels.ALWAYS_ASK_RISKS.has(risk), "plain": capability.get("plain", capability["label"])}))
	return out

func feed_charter(v2: bool, people: Array) -> void:
	var message := {"type": "charter", "capabilities": capabilities(), "delegation": policy["delegation"],
		"org": {"root": "you", "right_hand": "genesis", "lines": policy["org"]}, "contractors": people}
	if v2:
		message.merge({"schema_version": 2, "levels": Levels.LEVELS})
	sidecar.handle(JSON.stringify(message))

## A v1 server: the grid, its grants as levels, nothing that could send a change.
func check_v1_read_only() -> void:
	sidecar.handle(JSON.stringify({"type": "ready", "live": false, "model": "offline-test", "contractors": []}))
	var people := records(false)
	sidecar.handle(JSON.stringify({"type": "charter", "capabilities": policy["capabilities"].map(func(c): return {"id": c["id"], "label": c["label"], "summary": c["summary"], "status": c["status"]}),
		"delegation": policy["delegation"], "contractors": people}))
	ui.show_directory()
	ui.finish_transitions()
	await frames()
	(ui.shell.header_slot().find_child("TabPermissions", true, false) as Button).pressed.emit()
	ui.finish_transitions()
	await frames()
	assert(ui.current_view == "permissions", "The directory's fourth tab opens it.")
	var content: Control = ui.content
	assert(content.find_child("V1Notice", true, false) != null, "An older charter says it can't be changed here yet.")
	assert(content.find_child("Changes", true, false) == null, "No Review button against v1.")
	var change := button("Level_builder_world_change_ask")
	assert(change.button_pressed and change.disabled, "Builder's world changes show as Do with my OK, read-only.")
	assert(button("Level_genesis_agora_status_tell").button_pressed, "allow reads as Do and tell me")
	assert(text_of(content.find_child("Budget_builder", true, false)).contains("arrive with charter v2"))
	assert(text_of(content.find_child("Legend", true, false)).contains("It acts on its own, then tells you what it did."))
	assert(sidecar.outbox.filter(func(m): return m.get("type") == "permissions").is_empty(), "Nothing asked of a v1 server.")

## A v2 server: stage, preview, confirm; the server's charter is what the page shows afterwards.
func check_v2_change_and_confirm() -> void:
	feed_charter(true, records(true))
	await frames()
	assert(ui.current_view == "permissions")
	var content: Control = ui.content
	assert(content.find_child("V1Notice", true, false) == null)
	assert(sidecar.outbox.any(func(m): return m.get("type") == "permissions" and m.get("action") == "history"), "It asks for the log once.")
	var publish := content.find_child("Perm_builder_github_publish", true, false)
	assert(publish.find_child("Locked", true, false) != null, "Sending changes to GitHub always asks: locked, and says so.")
	assert(button("Level_builder_github_publish_tell").disabled and not button("Level_builder_github_publish_ask").disabled)
	assert(button("Level_correspondent_mail_read_ask").disabled, "Asking before each read isn't built: not offered.")
	assert(not button("Level_builder_world_change_tell").disabled)
	assert(button("ReviewChanges").disabled, "Nothing staged, nothing to review.")
	button("Level_builder_world_change_tell").pressed.emit()
	await frames()
	var row: Node = ui.content.find_child("Perm_builder_world_change", true, false)
	assert(row.find_child("Staged", true, false) != null and text_of(row).contains("was Do with my OK"))
	assert(text_of(row).contains("It acts on its own, then tells you what it did."))
	button("ReviewChanges").pressed.emit()
	var sent: Dictionary = sidecar.outbox[-1]
	assert(sent == {"type": "permissions", "action": "preview", "changes": [{"contractor_id": "builder", "capability": "world.change", "level": "tell"}]}, str(sent))
	assert(Levels.level(sidecar.charter, sidecar.charter_record("builder"), "world.change") == "ask", "nothing changed by pressing")
	sidecar.handle(JSON.stringify({"type": "permissions", "state": "preview", "token": "tok1", "changes": [
		{"contractor_id": "builder", "capability": "world.change", "label": "Changes your world", "old": "ask", "new": "tell"}]}))
	await frames()
	var confirm: Node = ui.content.find_child("ConfirmChanges", true, false)
	assert(confirm != null and text_of(confirm).contains("Mason · Changes your world: Do with my OK → Do and tell me"), text_of(confirm) if confirm else "")
	assert(button("ReviewChanges").disabled, "One preview at a time.")
	button("ConfirmButton").pressed.emit()
	assert(sidecar.outbox[-1] == {"type": "permissions", "action": "confirm", "token": "tok1"})
	# The server saves, then sends the charter it now enforces to every world.
	var people := records(true)
	for record in people:
		if record["id"] == "builder":
			record["levels"]["world.change"] = "tell"
			record["grants"]["world.change"] = "allow"
	feed_charter(true, people)
	sidecar.handle(JSON.stringify({"type": "permissions", "state": "saved", "changes": [], "history": [
		{"at": "2026-10-08T12:00:00+00:00", "by": "you", "contractor_id": "builder", "capability": "world.change", "label": "Changes your world", "old": "ask", "new": "tell"}]}))
	await frames()
	assert(ui.content.find_child("ConfirmChanges", true, false) == null and ui.content.find_child("Staged", true, false) == null)
	assert(button("Level_builder_world_change_tell").button_pressed, "The page shows what the server says now.")
	assert(text_of(ui.content.find_child("Notice", true, false)).contains("Saved"))
	assert(text_of(ui.content.find_child("History", true, false)).contains("Mason · Changes your world: Do with my OK → Do and tell me"))
	# The can-do words follow the charter: "on its own" now.
	assert(Asks.can_do(sidecar, "builder").has("Change how your world looks and works"))
	# A refusal is said plainly and changes nothing.
	button("Level_builder_world_change_suggest").pressed.emit()
	await frames()
	button("ReviewChanges").pressed.emit()
	sidecar.handle(JSON.stringify({"type": "permissions", "state": "refused", "detail": "Not changed: something."}))
	await frames()
	assert(text_of(ui.content.find_child("Notice", true, false)).contains("Not changed: something."))
	button("DiscardChanges").pressed.emit()
	await frames()
	assert(ui.content.find_child("Staged", true, false) == null)

## Watch / Assist / Trusted: one press stages every level from the server's table; still only a preview to confirm.
func check_presets() -> void:
	var row: Node = ui.content.find_child("Autonomy_builder", true, false)
	assert(row != null and button("Preset_builder_assist") != null, "Each agent offers the three presets.")
	button("Preset_builder_assist").pressed.emit()
	await frames()
	assert(text_of(ui.content.find_child("Autonomy_builder", true, false)).contains("every change asks you first"))
	assert(button("Preset_builder_assist").button_pressed, "The levels staged now match Assist.")
	button("ReviewChanges").pressed.emit()
	var sent: Dictionary = sidecar.outbox[-1]
	assert(sent["action"] == "preview" and sent["changes"].has({"contractor_id": "builder", "capability": "world.merge", "level": "ask"})
		and not sent["changes"].any(func(c): return c["capability"] == "github.publish"), str(sent))
	button("DiscardChanges").pressed.emit()
	await frames()

func check_budgets() -> void:
	sidecar.handle(JSON.stringify({"type": "budgets", "date": "2026-10-08", "agents": {
		"builder": {"budget": {"usd_per_day": 40.0, "tasks_per_day": 6}, "usd": 1.2, "tasks": 1, "reached": ""},
		"correspondent": {"budget": {"usd_per_day": 0.0, "tasks_per_day": null}, "usd": 0.0, "tasks": 0, "reached": "Mailman has reached today's budget: $0.00 of $0.00 spent."}}}))
	await frames()
	var usage: Node = ui.content.find_child("Agent_builder", true, false).find_child("Usage", true, false)
	assert(text_of(usage) == "$1.20 of $40.00 today · 1 of 6 tasks", text_of(usage))
	var reached: Control = ui.content.find_child("Agent_correspondent", true, false).find_child("Usage", true, false)
	assert(text_of(reached) == "Budget reached" and reached.tooltip_text.contains("reached today's budget"))
	var spend: Node = ui.content.find_child("Budget_builder_usd_per_day", true, false)
	var twenty: Button = spend.find_children("*", "Button", true, false).filter(func(b): return b.text == "$20")[0]
	twenty.pressed.emit()
	await frames()
	button("ReviewChanges").pressed.emit()
	assert(sidecar.outbox[-1]["changes"] == [{"contractor_id": "builder", "budget": {"usd_per_day": 20.0}}], str(sidecar.outbox[-1]))
	var tasks: Node = ui.content.find_child("Budget_builder_tasks_per_day", true, false)
	assert(tasks != null, "Builder starts tasks, so it has a task budget.")
	assert(ui.content.find_child("Budget_genesis_tasks_per_day", true, false) == null, "Genesis starts none.")
	button("DiscardChanges").pressed.emit()
	await frames()

func check_reports_and_suggestions() -> void:
	var report := {"id": "rep_1", "at": "2026-10-08T12:05:00+00:00", "contractor_id": "builder", "capability": "world.change",
		"approval_id": "apr_t", "text": "Builder started “Warmer lamps” on its own (you set “Changes your world” to Do and tell me), with a budget of $1.00.", "read": false}
	# A change merged on its own (the sidecar's automerge.py): before and after on the card, and Undo.
	var merged := {"id": "rep_2", "at": "2026-10-08T12:20:00+00:00", "contractor_id": "builder", "capability": "world.change",
		"approval_id": "apr_m", "text": "Builder changed “Jetty lamps” on its own — before/after: every check passed. Undo puts it back.", "read": false,
		"run_id": "run_abc123", "undo": {"state": "available", "detail": ""},
		"pictures": {"world": "nordic", "artifact_id": "run_abc123-a4", "pairs": [{"view": "view:Jetty", "before": "outcome/before_0.jpg", "after": "outcome/after_0.jpg"}]}}
	sidecar.handle(JSON.stringify({"type": "reports", "unread": 2, "items": [merged, report]}))
	sidecar.handle(JSON.stringify({"type": "approvals", "pending": 1, "items": [
		{"id": "apr_g", "kind": "task.start", "requested_by": "builder", "requested_at": "2026-10-08T12:10:00+00:00", "status": "pending",
			"suggestion": true, "summary": "Start work: Brighter sign", "payload": {"title": "Brighter sign", "brief": "Make the sign brighter at night.", "budget_usd": 1.0}}]}))
	ui.show_approvals()
	ui.finish_transitions()
	await frames()
	var reports: Node = ui.content.find_child("OnTheirOwn", true, false)  # Work's "Done and told you" (DECISIONS 248)
	assert(reports != null and text_of(reports).contains("Builder started “Warmer lamps” on its own"))
	var change: Node = reports.find_child("Report_rep_2", true, false)
	assert(change.find_child("BeforeAfter", true, false) != null and text_of(change).contains("Before") and text_of(change).contains("After"))
	(change.find_child("Undo", true, false) as Button).pressed.emit()
	assert(sidecar.outbox[-1] == {"type": "undo_change", "run_id": "run_abc123"})
	assert((change.find_child("Undo", true, false) as Button).disabled, "Undoing… until the server's report says it is done")
	button("MarkSeen").pressed.emit()
	assert(sidecar.outbox[-1] == {"type": "reports_read", "ids": ["rep_2", "rep_1"]})
	var card: Node = ui.content.find_child("Approval_apr_g", true, false)
	assert(card.find_child("Suggestion", true, false) != null and text_of(card).contains("may only suggest this"))
	button("OpenPermissions").pressed.emit()
	ui.finish_transitions()
	await frames()
	assert(ui.current_view == "permissions")
	# The digest names it; the chat shows it as a chip; a suggestion's tool result reads as one.
	var item := {"kind": "report", "id": "rep_1", "contractor_id": "builder", "title": report["text"], "approval_id": "apr_t", "at": report["at"]}
	var words: Dictionary = ui.since_page.describe(item)
	assert(words["title"] == report["text"] and words["caption"].begins_with("Done on its own and reported"))
	assert(ChatFormat.event("report", report["text"])["title"] == "Did this on its own · told you")
	assert(ChatFormat.event("propose_task", "Filed as a suggestion: the user's charter lets you only suggest this.")["title"] == "Suggested · nothing carried out")
	# A suggest-only grant, in the world's words ("what can you do?", the nameplate).
	var builder: Dictionary = sidecar.charter_record("builder")
	builder["grants"]["world.change"] = "suggest"
	assert(Asks.can_do(sidecar, "builder").has("Change how your world looks and works (suggests only)"))
	assert(Asks.answer(sidecar, "builder", "Builder").contains("as a suggestion for you"))
