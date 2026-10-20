extends SceneTree
## The chart screen (DECISIONS 204), headless, fed with the Agora server's own message shapes:
##   - the Lab's (pinned on the board's left end, clear of the cards), in the agents' own profile, showing its own
##     agent's newest chart page and no one else's;
##   - with no chart the page is the engine's own "No charts yet"; only a new chart by its agent reloads it;
##   - the Lab's from outside the room shows no page, only words (no title, label or value), and its page inside.
##   godot --headless --path . --script tests/chart_screens_test.gd
const Wait = preload("res://tests/wait.gd")
const PinBoard = preload("res://scripts/nordic/interiors/pin_board.gd")

const BOARD := {"cards": [
	{"id": "event:1", "kind": "event", "label": "Sample Visit", "detail": ""},
	{"id": "record:1", "kind": "record", "label": "Record 1", "detail": ""},
	{"id": "person:1", "kind": "person", "label": "Sample Observer", "detail": ""},
	{"id": "org:1", "kind": "organization", "label": "Sample Network", "detail": ""}], "strings": []}

var finished := false
var scene: Node3D

func _initialize() -> void:
	OS.set_environment("AGORA_PORT", "1")
	run.call_deferred()
	watchdog.call_deferred()

func watchdog() -> void:
	await create_timer(150.0).timeout
	if not finished:
		push_error("Chart screens test timed out after an assertion.")
		quit(1)

func feed(message: Dictionary) -> void:
	scene.sidecar.handle(JSON.stringify(message))

func frames(count: int = 3) -> void:
	for i in count:
		await process_frame

func run() -> void:
	root.size = Vector2i(1280, 720)
	assert(ResourceLoader.exists("res://scenes/nordic_environment.scn"), "Bake the Nordic world first.")
	scene = load("res://scenes/nordic.tscn").instantiate()
	root.add_child(scene)
	await frames()
	scene.sidecar.set_process(false)
	var screens: Dictionary = scene.interiors.chart_screens
	var lab: Node3D = screens.get("lab")
	assert(screens.keys() == ["lab"] and lab.get_parent() == scene.interiors.rooms["lab"], "One chart screen, in the Lab.")
	assert(lab.profile == "agents" and lab.fixed_page() and not lab.remember_page, "In the agents' own profile.")
	assert(lab.private_room != null, "It keeps to its room.")
	# Offline: words, no page.
	lab.inside_now = 1
	lab._process(0.0)
	assert(lab.wanted()["url"] == "" and lab.notice.contains("isn't connected"), lab.notice)
	# The server's pages.
	var base := "http://127.0.0.1:1/screen/%s/" % "k".repeat(24)
	feed({"type": "ready", "live": false, "model": "offline-test", "contractors": [], "screens": base})
	lab._process(0.0)
	assert(lab.target == base + "charts/latest?by=lab&view=wall", lab.target)
	assert(lab.notice == "")
	# No charts yet: the engine's own page says so; another agent's new chart doesn't reload it.
	feed({"type": "charts", "latest": {}})
	assert(lab.wanted()["url"].ends_with("latest?by=lab&view=wall") and lab.drawn_from == "")
	feed({"type": "charts", "latest": {"genesis": "ch_0000aaaa"}})
	assert(lab.drawn_from == "", "Only its own agent's chart moves it.")
	# The Lab's from outside: words only, never the page.
	lab.inside_now = 0
	lab._process(0.0)
	assert(lab.wanted()["url"] == "" and lab.notice == "No charts yet.", lab.notice)
	feed({"type": "charts", "latest": {"genesis": "ch_0000aaaa", "lab": "ch_0000bbbb"}})
	assert(lab.notice == "The Lab's charts are shown inside the Lab." and not lab.showing_picture())
	lab.inside_now = 1
	lab._process(0.0)
	assert(lab.notice == "" and lab.target.ends_with("by=lab&view=wall") and lab.drawn_from == "ch_0000bbbb")
	# Measured from where the player stands: by the board inside, on the path outside.
	lab.inside_now = -1
	var room: Node3D = scene.interiors.rooms["lab"]
	scene.player.global_position = room.global_transform * Vector3(0.5, 0.05, 1.5)
	assert(lab._measure_inside())
	scene.player.global_position = room.global_transform * Vector3(0.5, 0.05, -7.0)
	assert(not lab._measure_inside())
	# The board's cards keep clear of the chart pinned at its left end.
	room.board.show_board({"state": "ready", "board": BOARD})
	var edge := PinBoard.CHART_CENTRE.x + PinBoard.CHART_SIZE.x * 0.5 + 0.05
	for id in room.board.cards:
		var card: Node3D = room.board.cards[id]
		assert(card.position.x - PinBoard.CARD.x * 0.5 > edge, "Card %s clear of the chart." % id)
	finished = true
	Wait.done(self, "PASS chart_screens_test")
