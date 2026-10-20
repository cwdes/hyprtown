extends SceneTree
## The Board, the directory's third tab (scripts/ui/pages/board.gd, DECISIONS 201), fed with the Agora server's own
## message shapes (sidecar/agora_sidecar/board.py) with the socket paused (headless, offline):
##   - offline, it says it isn't connected (the council's row stays);
##   - the list shows each item with its state, its envelope's use, "your request" and the tainted mark, live ones first;
##   - opening one asks the server for it whole and, fed it, shows every entry with its kind, author, the “Read outside words” mark
##     and its claim, its counts and refs; a new entry joins the log;
##   - Steer, Ask, Extend and Stop send the owner's actions; a refusal shows the server's words;
##   - Post sends a post, and the item the server answers with opens.
##   godot --headless --path . --script tests/board_page_test.gd
const Wait = preload("res://tests/wait.gd")

var finished := false
var scene: Node3D
var ui

func _initialize() -> void:
	OS.set_environment("AGORA_PORT", "1")
	run.call_deferred()
	watchdog.call_deferred()

func watchdog() -> void:
	await create_timer(60.0).timeout
	if not finished:
		push_error("Board page test timed out after an assertion.")
		quit(1)

func frames(count: int = 2) -> void:
	for i in count:
		await process_frame

func feed(message: Dictionary) -> void:
	scene.sidecar.handle(JSON.stringify(message))

func text_of(control: Node) -> String:
	var texts := control.find_children("*", "Label", true, false).map(func(label): return label.text)
	return " ".join(texts)

func sent() -> Array:
	return scene.sidecar.outbox.filter(func(m): return str(m.get("type", "")) == "board")

func press(name: String) -> void:
	var button := ui.content.find_child(name, true, false) as Button
	assert(button != null and not button.disabled, "%s is there to press." % name)
	button.pressed.emit()

func type_into(name: String, text: String) -> void:
	var field := ui.content.find_child(name, true, false) as LineEdit
	assert(field != null and field.editable, "%s takes words." % name)
	field.text = text
	field.text_changed.emit(text)

func run() -> void:
	assert(ResourceLoader.exists("res://scenes/nordic_environment.scn"), "Bake the Nordic world first.")
	scene = load("res://scenes/nordic.tscn").instantiate()
	root.add_child(scene)
	await process_frame
	ui = scene.ui
	root.content_scale_size = Vector2i.ZERO
	root.size = Vector2i(1440, 900)
	scene.sidecar.set_process(false)
	await frames()
	# Offline: nothing is known, and it says so.
	ui.show_board(false)
	await frames()
	assert(ui.current_view == "board", "The Board opens.")
	assert(ui.content.find_child("NotConnected", true, false) != null, "Offline, the board says it isn't connected.")
	assert(ui.content.find_child("Council", true, false) is Button, "The council's row stays at the top.")
	assert(ui.shell.header_slot().find_child("TabBoard", true, false) == null, "The board lives under Work now (DECISIONS 248).")
	assert(ui.shell.back_button.visible, "‹ goes back to Work.")
	assert(ui.shell.header_slot().find_child("TabTalk", true, false) == null, "Talk is no longer a tab.")
	ui.close_panel(false)
	feed({"type": "ready", "live": true, "model": "test", "contractors": ["genesis", "builder", "correspondent"]})
	feed_charter()
	scene.sidecar.outbox = []
	await the_list()
	await one_item()
	await posting()
	await offline()
	finished = true
	scene.queue_free()
	await process_frame
	Wait.done(self, "PASS: the Board (under Work) lists items live first with their state, envelope, your request and the tainted mark; opening one asks for it whole and shows every entry with its kind, author, the “Read outside words” and claim marks, quiet run lines, verdicts in words, counts and refs, and new entries; Steer, Ask, Extend and Stop send the owner's actions and a refusal shows the server's words; Post sends a post and opens the answer; offline it says not connected")

func feed_charter() -> void:
	var policy: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://data/charter.json"))
	var records: Array = []
	for record in scene.seed["contractors"]:
		records.append({"id": record["id"], "name": record["name"], "role": record["role"], "description": record["description"],
			"accent": record["accent"], "home_place_id": record["home_place_id"], "origin": "seed", "style": record.get("style", ""),
			"slot": -1, "created_by": null, "approved_at": null, "grants": policy["grants"].get(record["id"], {}),
			"reports_to": policy["org"].get(record["id"], "genesis")})
	feed({"type": "charter", "capabilities": policy["capabilities"], "delegation": policy["delegation"],
		"org": {"root": "you", "right_hand": "genesis", "lines": policy["org"]}, "contractors": records})

func card(id: String, state: String, extra: Dictionary = {}) -> Dictionary:
	var item := {"id": id, "title": "Warmer lamps on the jetty", "goal": "Make the jetty lamps warmer at dusk.",
		"done_when": "The lamps read warm in the evening render.", "state": state, "poster": "owner", "assignee": "builder",
		"supervisor": "genesis", "parent": "", "job_id": "", "authority": "owner", "tainted": false, "private": false,
		"created_at": "2026-10-12T20:00:00+00:00", "updated_at": "2026-10-12T20:10:00+00:00",
		"scope": {"verbs": ["change_world"], "targets": ["jetty"], "recipients": [], "domains": []}, "children": [],
		"flags": [], "sample": false, "entries": 4, "last": {"from": "builder", "kind": "progress", "at": "2026-10-12T20:10:00+00:00",
			"text": "Lamps warmer."},
		"envelope": {"minutes": 120, "runs": 3, "dollars": 0.5, "used": {"minutes": 14.2, "runs": 1, "dollars": 0.12, "turns": 2},
			"paused": false, "fraction": 0.33, "extended_by_genesis": false}}
	item.merge(extra, true)
	return item

func board(items: Array) -> Dictionary:
	return {"type": "board", "items": items, "live": items.filter(func(i): return i["state"] in ["open", "claimed", "working", "blocked", "claimed_done"]).size(), "sample": false}

func the_list() -> void:
	feed(board([card("bi_done", "verified", {"title": "Tidy the inbox", "assignee": "correspondent", "authority": "agent", "poster": "genesis"}),
		card("bi_1", "working"),
		card("bi_mail", "blocked", {"title": "Answer the county", "assignee": "correspondent", "tainted": true,
			"envelope": {"minutes": 60, "runs": 2, "dollars": 0.25, "used": {"minutes": 60, "runs": 2, "dollars": 0.25, "turns": 4},
				"paused": true, "fraction": 1.0, "extended_by_genesis": false}})]))
	ui.show_board(false)
	await frames()
	assert(ui.current_view == "board" and ui.content.find_child("NotConnected", true, false) == null)
	var row := ui.content.find_child("Item_bi_1", true, false) as Button
	assert(row != null, "Each item is a row.")
	var words := text_of(row)
	assert(words.contains("Warmer lamps on the jetty") and words.contains("Working"), "The row says its title and state.")
	assert(words.contains("$0.12 of $0.50 · 14 of 120 min · runs 1 of 3"), "The row says how much of its envelope it used.")
	assert(words.contains("your request"), "An item carrying the owner's authority says so.")
	var mail := ui.content.find_child("Item_bi_mail", true, false) as Button
	assert(mail.find_child("Tainted", true, false) != null, "A tainted item is marked.")
	assert(text_of(mail).contains("paused") and text_of(mail).contains("Paused"), "A paused envelope says so.")
	var live: Node = ui.content.find_child("Live", true, false)
	var ended: Node = ui.content.find_child("Ended", true, false)
	assert(live.is_ancestor_of(row) and ended.is_ancestor_of(ui.content.find_child("Item_bi_done", true, false)), "Live items first, ended ones after.")
	assert(live.get_index() < ended.get_index())
	assert(text_of(ui.content.find_child("Item_bi_done", true, false)).contains("Verified"))

func one_item() -> void:
	(ui.content.find_child("Item_bi_1", true, false) as Button).pressed.emit()
	await frames()
	assert(ui.current_view == "board_item", "A row opens its item.")
	assert(sent().back() == {"type": "board", "action": "open", "id": "bi_1"}, "Opening one asks the server for it whole.")
	assert(ui.content.find_child("Loading", true, false) != null, "Until it comes, it says so.")
	var whole := card("bi_1", "working")
	whole.merge({"type": "board_item", "names": {"owner": "You", "builder": "The Mason", "genesis": "Genesis", "grader": "The grader"},
		"entries": [
			{"id": "e1", "at": "2026-10-12T20:01:00+00:00", "item": "bi_1", "from": "builder", "to": ["all"], "kind": "plan",
				"text": "Warm the lamp shader, render at dusk.", "refs": [], "tainted": false, "contributors": []},
			{"id": "e2", "at": "2026-10-12T20:04:00+00:00", "item": "bi_1", "from": "builder", "to": ["genesis"], "kind": "finding",
				"text": "A forum post says 2700 K reads warmest.", "refs": ["web:lamps-forum", "run:run_7"], "tainted": true,
				"contributors": ["web"], "counts": [{"what": "lamps", "n": 12}], "claim": true},
			{"id": "e3", "at": "2026-10-12T20:06:00+00:00", "item": "bi_1", "from": "owner", "to": ["builder"], "kind": "question",
				"text": "Do the boardwalk lamps change too?", "refs": [], "tainted": false, "contributors": []},
			{"id": "e4", "at": "2026-10-12T20:09:00+00:00", "item": "bi_1", "from": "grader", "to": ["all"], "kind": "verdict",
				"text": "Not yet: no evening render.", "refs": [], "tainted": false, "contributors": []},
			{"id": "e5", "at": "2026-10-12T20:10:00+00:00", "item": "bi_1", "from": "builder", "to": ["all"], "kind": "progress",
				"text": "Run 1 completed.", "refs": ["run_7"], "tainted": true, "contributors": ["web"]},
			{"id": "e6", "at": "2026-10-12T20:11:00+00:00", "item": "bi_1", "from": "grader", "to": ["all"], "kind": "verdict",
				"text": "pass: (the reason stays in its lane)", "refs": [], "tainted": true, "contributors": ["web"]}]}, true)
	feed(whole)
	await frames()
	for id in ["e1", "e2", "e3", "e4"]:
		assert(ui.content.find_child("Entry_" + id, true, false) != null, "Every entry is shown: " + id)
	var e2: Node = ui.content.find_child("Entry_e2", true, false)
	assert(text_of(e2.find_child("Kind", true, false)) == "Finding", "Each entry has its kind.")
	assert(e2.find_child("Tainted", true, false) != null and text_of(e2).contains("Read outside words"), "A tainted entry is marked plainly.")
	assert(e2.find_child("Claim", true, false) != null, "A tainted finding is a claim, not evidence.")
	assert(text_of(e2.find_child("Refs", true, false)).contains("web:lamps-forum"), "Refs show as chips.")
	assert(text_of(e2.find_child("Counts", true, false)).contains("12 lamps"), "Counts show.")
	assert(text_of(e2).contains("The Mason") and text_of(e2).contains("to Genesis"), "Who wrote it and to whom.")
	assert(text_of(ui.content.find_child("Entry_e3", true, false)).contains("You"), "The owner's own entries read as yours.")
	assert(text_of(ui.content.find_child("Entry_e4", true, false).find_child("Kind", true, false)) == "Verdict")
	assert(ui.content.find_child("Entry_e1", true, false).find_child("Tainted", true, false) == null, "Only tainted entries are marked.")
	# A run's end is the log's punctuation; the judge's verdict says passed, and a private lane's reason says where it is.
	var e5 := ui.content.find_child("Entry_e5", true, false) as Label
	assert(e5 != null and e5.text.contains("Run 1 completed"), "A run's end is one quiet line.")
	var e6: Node = ui.content.find_child("Entry_e6", true, false)
	assert(text_of(e6.find_child("Kind", true, false)) == "Passed its check" and e6.find_child("Tainted", true, false) == null)
	assert(text_of(e6).contains("Its reason stays in the project's private lane.") and not text_of(e6).contains("(the reason stays"))
	var about := text_of(ui.content.find_child("About", true, false))
	assert(about.contains("Make the jetty lamps warmer") and about.contains("Done when") and about.contains("change the world")
		and about.contains("supervised by Genesis") and about.contains("runs 1 of 3"), "The goal, done-when, scope, people and envelope head it.")
	# A new entry joins the log.
	feed({"type": "board_entry", "item": "bi_1", "title": "Warmer lamps on the jetty", "entry": {"id": "e5",
		"at": "2026-10-12T20:11:00+00:00", "item": "bi_1", "from": "builder", "to": ["all"], "kind": "progress",
		"text": "Rendering at dusk now.", "refs": [], "tainted": false, "contributors": []}})
	await frames()
	assert(ui.content.find_child("Entry_e5", true, false) != null, "A new entry joins the open log.")
	# The owner's controls.
	scene.sidecar.outbox = []
	type_into("Words", "Keep the boardwalk as it is.")
	press("Steer")
	assert(sent().back() == {"type": "board", "action": "steer", "id": "bi_1", "text": "Keep the boardwalk as it is."}, "Steer sends a steer.")
	await frames()
	type_into("Words", "How warm is warm?")
	press("Say")
	assert(sent().back() == {"type": "board", "action": "say", "id": "bi_1", "text": "How warm is warm?", "to": ["builder"], "kind": "question"},
		"Ask sends a question to whoever has it.")
	press("Extend")
	assert(sent().back() == {"type": "board", "action": "extend", "id": "bi_1"}, "Extend asks for 1.5x.")
	press("Stop")
	assert(sent().back() == {"type": "board", "action": "stop", "id": "bi_1"}, "Stop stops it.")
	feed({"type": "board_refused", "id": "bi_1", "message": "This item has ended."})
	await frames()
	var refusal: Node = ui.content.find_child("Refused", true, false)
	assert(refusal != null and text_of(refusal).contains("This item has ended."), "A refused action shows the server's words.")

func posting() -> void:
	ui.show_board(false)
	await frames()
	press("Post")
	await frames()
	type_into("PostTitle", "Check the ferry times")
	type_into("PostGoal", "Find this week's ferry times to the island.")
	type_into("PostDoneWhen", "A table of times with its source.")
	var picker := ui.content.find_child("PostAssignee", true, false) as OptionButton
	var index := -1
	for i in picker.item_count:
		if str(picker.get_item_metadata(i)) == "genesis":
			index = i
	if index < 0:
		index = 1
	var who := str(picker.get_item_metadata(index))
	picker.select(index)
	picker.item_selected.emit(index)
	(ui.content.find_child("Verb_report", true, false) as Button).button_pressed = true
	scene.sidecar.outbox = []
	press("PostSend")
	assert(sent().size() == 1 and sent()[0] == {"type": "board", "action": "post", "title": "Check the ferry times",
		"goal": "Find this week's ferry times to the island.", "done_when": "A table of times with its source.", "assignee": who,
		"scope": {"verbs": ["report"]}}, "Post sends the owner's post: %s" % str(sent()))
	var answer := card("bi_new", "claimed", {"title": "Check the ferry times", "assignee": who, "entries": [], "names": {}})
	answer["type"] = "board_item"
	feed(answer)
	await frames()
	assert(ui.current_view == "board_item" and ui.board_page.open_id == "bi_new", "The posted item opens.")

func offline() -> void:
	scene.sidecar.board = {}
	scene.sidecar.set_state("offline", "test")
	scene.sidecar.board_changed.emit({})
	await frames()
	assert(ui.content.find_child("Controls", true, false) == null, "Offline, there are no controls to press.")
	ui.show_board(false)
	await frames()
	assert(ui.content.find_child("NotConnected", true, false) != null, "Offline, the board says it isn't connected.")
	assert(not text_of(ui.content).contains("Warmer lamps"), "Nothing stale is shown as current.")
	ui.close_panel(false)
