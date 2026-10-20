extends SceneTree
## Agents talking (DECISIONS 142) and Genesis' rounds (143) in the Nordic world, fed with the Agora server's own
## message shapes (headless, offline):
##   - a thread "talking" in the `threads` report brings its participants together, facing each other; a logged line
##     shows over its speaker's head; walking up says what they talk about with Transcript; when it ends they go back,
##     and its summary is news that waits for a pause, marked delivered once shown;
##   - the Talk page (no longer a tab: the board took its place, DECISIONS 201) still lists threads for old links and
##     opens one whole: the summary and who wrote it, every message, each read refused or allowed by the speaker's own grants;
##   - a round that asked for work walks Genesis over, and About's Genesis section sets the rounds and asks for one now;
##   - an errand (DECISIONS 166) walks its visitor to its host from the record only: the Mailman carries the envelope to
##     the Analyst, they say the record's lines, the envelope passes over and he goes back; a record that isn't on foot
##     walks nobody;
##   - offline, every meeting ends.
##   godot --headless --path . --script tests/talk_test.gd
const Wait = preload("res://tests/wait.gd")

var finished := false
var scene: Node3D
var ui: CanvasLayer

func _initialize() -> void:
	OS.set_environment("AGORA_PORT", "1")
	run.call_deferred()
	watchdog.call_deferred()

func watchdog() -> void:
	await create_timer(120.0).timeout
	if not finished:
		push_error("Talk test timed out after an assertion.")
		quit(1)

func feed(message: Dictionary) -> void:
	scene.sidecar.handle(JSON.stringify(message))

func frames(count: int = 3) -> void:
	for i in count:
		await process_frame

func text_of(control: Node) -> String:
	var texts := control.find_children("*", "Label", true, false).map(func(label): return label.text)
	texts.append_array(control.find_children("*", "RichTextLabel", true, false).map(func(label): return label.get_parsed_text()))
	return " ".join(texts)

func sent(kind: String) -> Array:
	return scene.sidecar.outbox.filter(func(m): return str(m.get("type", "")) == kind)

func run() -> void:
	root.content_scale_size = Vector2i.ZERO
	root.size = Vector2i(1440, 900)
	assert(ResourceLoader.exists("res://scenes/nordic_environment.scn"), "Bake the Nordic world first.")
	scene = load("res://scenes/nordic.tscn").instantiate()
	root.add_child(scene)
	await frames()
	scene.sidecar.set_process(false)
	ui = scene.ui
	feed({"type": "ready", "live": true, "model": "test", "contractors": ["genesis", "builder", "correspondent"]})
	scene.sidecar.outbox = []
	feed_charter()
	await meeting()
	await talk_page()
	await rounds()
	await errands()
	await offline()
	finished = true
	scene.queue_free()
	await process_frame
	Wait.done(self, "PASS: a running thread brings its agents together facing each other, each logged line over its speaker and walking up says what they talk about; the end sends them back and its summary waits for a pause, then is marked delivered; the Talk page lists threads and opens one whole with its refusals; a round that asked for work walks Genesis over; About sets the rounds; an errand walks the Mailman to the Analyst with the envelope and its record's lines; offline every meeting ends")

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

func thread(status: String, extra: Dictionary = {}) -> Dictionary:
	var item := {"id": "thr_t1", "purpose": "How the lamps task is going", "participants": ["genesis", "builder"],
		"started_by": "genesis", "origin": "round", "about": {}, "status": status, "stop_reason": "", "turns": 2,
		"usd": 0.003, "created_at": "2026-10-08T20:00:00+00:00", "ended_at": "", "summary": "", "decisions": [],
		"summary_by": "", "delivered": false, "last": {}, "model": "claude-haiku-5-5", "sample": false}
	item.merge(extra, true)
	return item

func threads(items: Array) -> Dictionary:
	return {"type": "threads", "items": items, "spent_today": 0.003, "caps": {"max_turns": 6, "per_hour": 4,
		"daily_usd": 1.0, "agent_daily_usd": 0.5}, "model": "claude-haiku-5-5", "models": ["claude-haiku-5-5"]}

func meeting() -> void:
	var residents = scene.residents
	# Go to Builder: Genesis, walking with you, arrives with you.
	scene.travel(scene.stop_of("builder"))
	await frames(10)
	var genesis = residents.residents["genesis"]
	var builder = residents.residents["builder"]
	feed(threads([thread("talking")]))
	await frames()
	assert(genesis.state == "meeting" and builder.state == "meeting", "Both agents of a running thread meet.")
	var arrived := func() -> bool:
		return genesis.body.global_position.distance_to(builder.body.global_position) < 2.6 and not genesis.walker.is_moving()
	assert(await Wait.until(self, arrived, 30.0), "Genesis walks over to Builder.")
	await frames(20)
	var to_builder: Vector3 = builder.body.global_position - genesis.body.global_position
	var facing := Vector3(sin(genesis.body.global_rotation.y), 0, cos(genesis.body.global_rotation.y))
	assert(facing.dot(Vector3(to_builder.x, 0, to_builder.z).normalized()) > 0.5, "They face each other.")
	# A logged line over its speaker's head, its hands moving a moment.
	feed({"type": "thread_line", "id": "thr_t1", "from": "builder", "line": "Checks passed; review soon.", "n": 2,
		"participants": ["genesis", "builder"]})
	var line := builder.body.find_child("ThreadLine", true, false) as Label3D
	assert(line != null and line.text == "Checks passed; review soon.", "The line shows over the speaker.")
	assert(builder.talk_timer > 0.0, "The speaker talks with its hands.")
	# You are within earshot (you arrived at Builder's): what they talk about, with Transcript.
	assert(await Wait.until(self, func(): return ui.last_toast.contains("How the lamps task is going"), 3.0), "Walking up says what they talk about.")
	# It ends: back to what they did, and the summary is news that waits for a pause.
	ui.show_directory(false)
	await frames()
	feed(threads([thread("closed", {"stop_reason": "done", "turns": 3, "summary": "Builder's checks passed; it goes to review today.",
		"summary_by": "claude-haiku-5-5", "ended_at": "2026-10-08T20:02:00+00:00"})]))
	await frames()
	assert(genesis.state != "meeting" and builder.state != "meeting", "The meeting ends with the thread.")
	assert(sent("thread_seen").is_empty(), "A page is open: the summary waits.")
	ui.close_panel(false)
	assert(await Wait.until(self, func(): return ui.last_toast.contains("checks passed"), 5.0), "The summary arrives at the pause.")
	assert(sent("thread_seen").size() == 1 and sent("thread_seen")[0]["id"] == "thr_t1", "Shown, it is marked delivered.")

func talk_page() -> void:
	ui.show_talk(false)
	await frames()
	assert(ui.current_view == "talk", "The Talk tab opens.")
	var row := ui.content.find_child("Thread_thr_t1", true, false) as Button
	assert(row != null and text_of(row).contains("How the lamps task is going"), "Each thread is a row.")
	assert(ui.shell.header_slot().find_child("TabTalk", true, false) == null and ui.shell.back.is_valid(), "Talk is no tab now: ‹ goes to the board.")
	row.pressed.emit()
	await frames()
	assert(ui.current_view == "talk_thread" and sent("thread").back()["id"] == "thr_t1", "Opening one asks the server for it whole.")
	assert(ui.content.find_child("Loading", true, false) != null, "Until it comes, it says so.")
	var whole := thread("closed", {"stop_reason": "done", "summary": "Builder's checks passed.", "summary_by": "claude-haiku-5-5",
		"names": {"genesis": "Genesis", "builder": "Builder"}, "messages": [
			{"n": 1, "at": "2026-10-08T20:00:00+00:00", "from": "genesis", "text": "How is it going?", "line": "How is it going?", "usd": 0.0, "tools": []},
			{"n": 2, "at": "2026-10-08T20:01:00+00:00", "from": "builder", "text": "Checks passed. I tried the mail.\nDONE",
				"line": "Checks passed.", "usd": 0.002, "tools": [{"name": "read_mail", "ok": false, "text": "Not permitted"}]}]})
	whole["type"] = "thread"
	feed(whole)
	await frames()
	assert(ui.content.find_child("Message_2", true, false) != null, "Every message is shown.")
	var words := text_of(ui.content)
	assert(words.contains("Refused: read_mail"), "A read the speaker's own grants refused says so.")
	assert(words.contains("Written by Claude Haiku 5.5"), "The summary names the model that wrote it.")
	ui.close_panel(false)

func rounds() -> void:
	var genesis = scene.residents.residents["genesis"]
	feed({"type": "round", "id": "rnd_1", "action": "delegate", "to": "correspondent", "report": "I asked the Mailman.",
		"thread_id": "", "approval_id": "apr_1", "at": "2026-10-08T20:05:00+00:00"})
	await frames()
	assert(genesis.state == "ask" and genesis.asking == "correspondent", "A round that asked for work walks Genesis over.")
	assert(await Wait.until(self, func(): return ui.last_toast.contains("on its rounds"), 3.0), "And says so.")
	feed({"type": "genesis", "date": Time.get_date_string_from_system(), "caps": {"oversight": 1.0, "phone_chat": 3.0, "rounds": 0.5},
		"spent": {"oversight": 0.0, "phone_chat": 0.0, "rounds": 0.01}, "left": {}, "by_purpose": {"rounds": {"usd": 0.01, "calls": 1}}})
	feed({"type": "rounds", "settings": {"on": true, "every_minutes": 30}, "items": [{"id": "rnd_1", "at": "2026-10-08T20:05:00+00:00",
		"report": "I asked the Mailman.", "skipped": ""}], "next_at": "", "running": false})
	ui.show_about()
	await frames()
	assert(ui.content.find_child("RoundsEvery", true, false) != null and ui.content.find_child("RoundsCap", true, false) != null,
		"About sets how often and how much.")
	assert(text_of(ui.content).contains("I asked the Mailman."), "The last round's report is shown.")
	(ui.content.find_child("RoundNow", true, false) as Button).pressed.emit()
	assert(sent("genesis").any(func(m): return m.get("action") == "round_now"), "Make a round now asks the server.")
	(ui.content.find_child("RoundsEvery", true, false).find_child("Every0", true, false) as Button).pressed.emit()
	assert(sent("genesis").any(func(m): return m.get("action") == "rounds" and m.get("on") == false), "Paused from About.")
	ui.close_panel(false)

func errand(state: String, lines: Array = []) -> Dictionary:
	return {"type": "errands", "items": [{"id": "er_t1", "from": "correspondent", "to": "lab", "purpose": "handoff",
		"anchor": {"kind": "foia_delivery", "id": "handoff_t1"}, "subject": "Alder County records delivery",
		"headline": "The Mailman is taking Alder County's records to the Analyst.", "state": state,
		"travel": {"from_place": "correspondence", "to_place": "plot-n1", "seconds": 76.6, "waiting": false},
		"lines": lines, "carries": {}, "child_job_id": "", "outcome": null}]}

func errands() -> void:
	var residents = scene.residents
	var mailman = residents.residents["correspondent"]
	var analyst = residents.residents["lab"]
	# No record on foot, no walk.
	feed(errand("done"))
	await frames()
	assert(mailman.state != "ask" and scene.errands.visits.is_empty(), "An errand that isn't on foot walks nobody.")
	feed({"type": "errands", "items": []})
	feed(errand("walking"))
	await frames()
	assert(mailman.state == "ask" and mailman.asking == "lab" and mailman.errand == "er_t1", "The Mailman sets off for the Lab.")
	assert(mailman.body.find_child("ErrandEnvelope", true, false) != null, "Carrying the envelope.")
	assert(await Wait.until(self, func(): return ui.last_toast.contains("Alder County's records"), 3.0), "The walk is said.")
	# The server's modelled walk is answered before his body gets there: he walks on, and nothing is said on the way.
	feed(errand("accepted", [{"who": "correspondent", "text": "Alder County's list came in, 2,418 rows, PRR-2026-0042."},
		{"who": "lab", "text": "On it."}]))
	await frames(10)
	assert(mailman.state == "ask" and scene.errands.spoken.is_empty(), "Still on his way, saying nothing yet.")
	# Most of the way there (the walk itself is the walkers' own): he arrives, then they say the record's lines.
	mailman.body.global_position = analyst.body.global_position + Vector3(2.5, 0.0, 0.0)
	assert(await Wait.until(self, func(): return residents.arrived_at("correspondent"), 20.0), "He reaches the Analyst.")
	assert(await Wait.until(self, func(): return scene.errands.spoken.size() == 2, 10.0), "The record's two lines are said.")
	assert(scene.errands.spoken[0][1].contains("2,418 rows") and scene.errands.spoken[1] == ["lab", "On it."])
	assert(await Wait.until(self, func(): return analyst.body.find_child("ErrandEnvelope", true, false) != null, 6.0),
		"The envelope passes to the Analyst.")
	assert(await Wait.until(self, func(): return mailman.state != "ask" and scene.errands.visits.is_empty(), 10.0),
		"Then he goes back.")
	assert(await Wait.until(self, func(): return analyst.body.find_child("ErrandEnvelope", true, false) == null, 3.0),
		"And it is put away.")

func offline() -> void:
	feed(threads([thread("talking", {"id": "thr_t2"})]))
	await frames()
	assert(scene.meetings.meetings.has("thr_t2"))
	scene.sidecar.set_state("offline", "test")
	await frames()
	assert(scene.meetings.meetings.is_empty(), "Offline, every meeting ends.")
	assert(scene.residents.residents["builder"].state != "meeting")
