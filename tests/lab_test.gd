extends SceneTree
## The Project Lab in the Nordic world (DECISIONS 148), fed with the Agora server's own message shapes (headless):
##   - the lab stands on the north plot (not staked out), furnished: the board on its back wall, three screens, the desk
##     and its lamp; the board bare and nobody in it until the charter names the Lab lead;
##   - with the charter the Lab lead comes in at its Stand and its page has a Lab tab;
##   - the board draws exactly the record's cards and strings (a tag on each), SAMPLE chalked for the offline server's;
##     E's card lookup finds a card by where you look; the task card only while a task runs or waits for review;
##   - the Lab tab opens a card with its sources and strings.
##   godot --headless --path . --script tests/lab_test.gd
const Wait = preload("res://tests/wait.gd")
const Levels = preload("res://scripts/charter_levels.gd")

const GRANTS := {"memory.notebook": "allow", "project.read": "allow", "project.change": "ask"}
const CAPABILITIES := [
	{"id": "project.read", "label": "Reads your project", "status": "active", "summary": "Reads the data project."},
	{"id": "project.change", "label": "Works on your project", "status": "active", "summary": "Claude Code tasks."},
]
const SOURCE := {"file": "outputs/dashboard/top_groups.csv", "row": 2}
const BOARD := {"source": "outputs/board.json", "derived": false, "cards": [
	{"id": "event:1", "kind": "event", "label": "Sample visit (2026-02-08)", "detail": "Maintenance visit", "sources": [{"url": "https://example.invalid/x"}]},
	{"id": "record:1", "kind": "record", "label": "Reading 2026-02-03", "detail": "Station 07 (sample)", "sources": [SOURCE]},
	{"id": "record:2", "kind": "record", "label": "Reading 2026-02-04", "detail": "Station 07 (sample)", "sources": [SOURCE]},
	{"id": "org:1", "kind": "organization", "label": "Sample Network One", "detail": "", "sources": [SOURCE]}],
	"strings": [{"from": "record:1", "to": "event:1", "why": "Before the visit: sample", "tag": "before visit", "sources": [SOURCE]},
		{"from": "record:2", "to": "event:1", "why": "Before the visit: sample", "tag": "before visit", "sources": [SOURCE]},
		{"from": "record:1", "to": "org:1", "why": "Sent by this network (sample)", "tag": "network", "sources": [SOURCE]}]}

var finished := false
var scene: Node3D
var room: Node3D

func _initialize() -> void:
	OS.set_environment("AGORA_PORT", "1")
	run.call_deferred()
	watchdog.call_deferred()

func watchdog() -> void:
	await create_timer(150.0).timeout
	if not finished:
		push_error("Lab test timed out after an assertion.")
		quit(1)

func feed(message: Dictionary) -> void:
	scene.sidecar.handle(JSON.stringify(message))

func frames(count: int = 3) -> void:
	for i in count:
		await process_frame

func run() -> void:
	root.content_scale_size = Vector2i.ZERO
	root.size = Vector2i(1440, 900)
	assert(ResourceLoader.exists("res://scenes/nordic_environment.scn"), "Bake the Nordic world first.")
	scene = load("res://scenes/nordic.tscn").instantiate()
	root.add_child(scene)
	await frames()
	scene.residents.still = true
	scene.sidecar.set_process(false)
	var environment: Node3D = scene.get_node("Environment")
	assert(environment.get_node("Buildings/Lab/Model") != null, "The lab is the Blender model.")
	assert(environment.get_node("Plots/Plot0").get_meta("used_by", "") == "lab")
	room = scene.interiors.rooms.get("lab")
	assert(room != null and room.board != null and room.desk_light != null, "The lab is furnished.")
	assert(scene.interiors.lab_screens.size() == 3, "Three dashboard screens.")
	for screen in scene.interiors.lab_screens.values():
		assert(screen.profile == "agents" and screen.fixed_page() and not screen.remember_page, "In the agents' own profile.")
	assert(room.board.cards.is_empty(), "The board is bare before the Lab lead joins.")
	assert(not scene.bodies.has("lab"))
	# The charter names the Lab lead.
	charter()
	await frames()
	assert(scene.bodies.has("lab"), "The Lab lead comes in with the charter.")
	assert(scene.ui.lab_page.has_lab("lab"))
	# The board from the record.
	feed({"type": "lab", "state": "ready", "sample": true, "board": BOARD, "run": {}, "foia": {"found": false},
		"project": {"name": "Data project", "path": "~/Projects/data-project", "registered": false}})
	await frames()
	var board: Node3D = room.board
	assert(board.cards.size() == 4 and board.strings.size() == 3, "Exactly the record's cards and strings.")
	assert(board.get_node("Tags").get_child_count() >= 2, "Strings carry their reasons.")
	assert(board.get_node_or_null("Chalk") != null, "Sample data is chalked SAMPLE.")
	assert(not board.task_card.visible, "No task card without a task.")
	var at: Vector3 = (board.cards["org:1"] as Node3D).position
	assert(board.card_at(Vector2(at.x, at.y)) == "org:1")
	feed({"type": "lab", "state": "ready", "sample": true, "board": BOARD, "foia": {"found": false},
		"run": {"id": "run_1", "title": "Update the anomaly screen", "status": "running", "lead_detail": "Editing scripts/export_dashboard.py"}})
	await frames()
	assert(board.task_card.visible and board.task_text.text.contains("Editing scripts/export_dashboard.py"))
	# The Lab tab at a card: its sources and its strings.
	scene.ui.show_lab("record:1")
	await frames()
	var pane: Node = scene.ui.content.find_child("LabPane", true, false)
	assert(pane != null, "The Lab tab opens.")
	var text := " ".join(pane.find_children("*", "Label", true, false).map(func(label): return label.text))
	assert(text.contains("outputs/dashboard/top_groups.csv, row 2") and text.contains("Sent by this network"), text)
	finished = true
	Wait.done(self, "PASS lab_test")

func charter() -> void:
	var policy: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://data/charter.json"))
	var capabilities: Array = policy["capabilities"].filter(func(c): return not ["project.read", "project.change"].has(c["id"]))
	capabilities.append_array(CAPABILITIES)
	var records: Array = []
	for record in scene.seed["contractors"]:
		var grants: Dictionary = Levels.modes(policy["grants"].get(record["id"], {}), policy["capabilities"])
		if record["id"] == "lab":
			grants = GRANTS
		elif not policy["grants"].has(record["id"]):
			continue
		records.append({"id": record["id"], "name": record["name"], "role": record["role"], "description": record["description"],
			"accent": record["accent"], "home_place_id": record["home_place_id"], "origin": "seed", "style": record["style"],
			"slot": -1, "created_by": null, "approved_at": null, "grants": grants})
	feed({"type": "ready", "live": false, "model": "offline-test", "contractors": records.map(func(r): return r["id"])})
	feed({"type": "charter", "capabilities": capabilities, "delegation": policy["delegation"], "contractors": records})
	feed({"type": "approvals", "pending": 0, "items": []})
