extends SceneTree
## One notice per thing (DECISIONS 256) in the world, fed with the Agora server's own message shapes (headless, offline):
##   - a find whose subject settled elsewhere ("withdrawn") ends wherever it is: the walker on its way goes back, a
##     toast held for a pause never shows, a toast up closes, and nothing is reported as delivered or unseen;
##   - Work reports what it shows as opened (once per notice), and a find delivered that way (how "page") ends too;
##   - a job's question is a question: a toast saying it with Answer to the job's page, the question's chime, counted
##     once on the Work button, and neither Genesis' courier nor a walk over to Genesis brings it; its job's own find,
##     shown, takes the question toast's place.
##   godot --headless --path . --script tests/notices_test.gd
const Wait = preload("res://tests/wait.gd")

var finished := false
var scene: Node3D
var ui: CanvasLayer

func _initialize() -> void:
	OS.set_environment("AGORA_PORT", "1")
	run.call_deferred()
	watchdog.call_deferred()

func watchdog() -> void:
	await create_timer(200.0).timeout
	if not finished:
		push_error("Notices test timed out after an assertion.")
		quit(1)

func keep_active() -> void:
	if scene != null and is_instance_valid(scene):
		scene.sidecar.last_input_msec = Time.get_ticks_msec()

func feed(message: Dictionary) -> void:
	scene.sidecar.handle(JSON.stringify(message))

func frames(count: int = 3) -> void:
	for i in count:
		await process_frame

func sent(kind: String) -> Array:
	return scene.sidecar.outbox.filter(func(m): return str(m.get("type", "")) == kind)

func reported(id: String, action: String) -> bool:
	return sent("find").any(func(m): return m.get("id") == id and m.get("action") == action)

func find(id: String, walker: String, subject: String, message: String, status := "coming") -> Dictionary:
	return {"id": id, "agent_id": "builder", "walker": walker, "message": message, "card": {"kind": "approval",
		"id": subject.get_slice(":", 1)}, "urgency": "needs_you", "status": status, "how": "", "subject": subject,
		"class": "decide", "created_at": "2026-10-17T01:00:00+00:00", "source": "job", "ref": "jb_n0000001"}

func toast_keys() -> Array:
	return scene.ui.hud.toasts.shown.map(func(slot): return str(slot["key"]))

func run() -> void:
	root.content_scale_size = Vector2i.ZERO
	root.size = Vector2i(1440, 900)
	assert(ResourceLoader.exists("res://scenes/nordic_environment.scn"), "Bake the Nordic world first.")
	scene = load("res://scenes/nordic.tscn").instantiate()
	root.add_child(scene)
	await frames()
	scene.sidecar.set_process(false)
	ui = scene.ui
	scene.sidecar.outbox = []
	feed({"type": "ready", "live": true, "model": "test", "contractors": ["genesis", "builder", "correspondent"]})
	scene.residents.pauses = Vector2(0.5, 1.0)
	process_frame.connect(keep_active)
	await withdrawn_wherever_it_is()
	await opened_in_work()
	await a_jobs_question()
	await a_steps_question_and_two_cards()
	finished = true
	scene.queue_free()
	await process_frame
	Wait.done(self, "PASS: a withdrawn find ends walking, held for a pause and as a toast, never reported; Work reports what it shows as opened once and a find delivered that way ends; a job's question toasts its words with Answer to its job, chimes, counts once, and no courier or walk to Genesis brings it; a step's question is in Needs you; one card's agent leaves the other card in a shared toast")

func withdrawn_wherever_it_is() -> void:
	scene.travel(scene.stop_of("correspondent"))
	await frames(10)
	var builder = scene.residents.residents["builder"]
	var walking := find("fnd_n1", "builder", "card:apr_n1", "My change for “Lamps” waits for your review.")
	feed({"type": "finds", "items": [walking]})
	assert(await Wait.until(self, func(): return builder.state == "find", 20.0), "The Mason sets off.")
	feed({"type": "finds", "items": [walking.merged({"status": "withdrawn", "withdrawn_reason": "decided"}, true)]})
	assert(await Wait.until(self, func(): return builder.state != "find", 10.0), "Decided elsewhere: it goes back.")
	assert(scene.finds.handled.get("fnd_n1") == "dropped" and not scene.finds.active.has("fnd_n1"))
	# Nobody to walk while a page is open: held for the pause, and withdrawn before it, it never shows.
	ui.show_directory(false)
	await frames()
	var held := find("fnd_n2", "", "card:apr_n2", "The Mailman's request waits for you.")
	feed({"type": "finds", "items": [held]})
	await frames()
	assert(scene.breakpoints.held.size() == 1, "Held for the pause.")
	feed({"type": "finds", "items": [held.merged({"status": "withdrawn", "withdrawn_reason": "decided"}, true)]})
	await frames()
	assert(scene.breakpoints.held.is_empty(), "Withdrawn, it is no longer waiting for the pause.")
	ui.close_panel(false)
	await frames(30)
	assert(not ui.last_toast.contains("The Mailman's request"), "And never shows.")
	# A toast up closes; and none of them was reported delivered or unseen.
	var shown := find("fnd_n3", "", "question:q_n3", "A question for you about the lamps.")
	feed({"type": "finds", "items": [shown]})
	assert(await Wait.until(self, func(): return toast_keys().has("find:fnd_n3"), 5.0), "Shown as a toast.")
	assert(reported("fnd_n3", "shown"), "The server hears when it was first shown.")
	feed({"type": "finds", "items": [shown.merged({"status": "withdrawn", "withdrawn_reason": "answered"}, true)]})
	await frames()
	assert(not toast_keys().has("find:fnd_n3"), "Answered elsewhere: its toast closes.")
	for id in ["fnd_n1", "fnd_n2", "fnd_n3"]:
		assert(not reported(id, "delivered") and not reported(id, "unseen"), "Never delivered or missed: " + id)

func opened_in_work() -> void:
	scene.travel(scene.stop_of("correspondent"))
	await frames(10)
	var builder = scene.residents.residents["builder"]
	feed({"type": "approvals", "pending": 1, "items": [{"id": "apr_n4", "kind": "task.merge", "status": "pending",
		"requested_by": "builder", "summary": "Merge “Lamps”", "payload": {"title": "Lamps"},
		"requested_at": "2026-10-17T01:00:00+00:00"}]})
	var coming := find("fnd_n4", "builder", "card:apr_n4", "My change for “Lamps” waits for your review.")
	feed({"type": "finds", "items": [coming]})
	assert(await Wait.until(self, func(): return builder.state == "find", 20.0), "The Mason sets off.")
	ui.show_work(false)
	await frames()
	var opened := sent("subject_opened")
	assert(opened.size() == 1 and opened[0]["subject"] == "card:apr_n4", "Work reports the card it shows: " + str(opened))
	assert(opened[0]["ids"] == ["fnd_n4"], "Naming the notices it knew of: " + str(opened))
	ui.refresh_view()
	feed({"type": "finds", "items": [coming]})
	await frames()
	assert(sent("subject_opened").size() == 1, "Once for each notice, however often the page redraws.")
	feed({"type": "finds", "items": [coming.merged({"status": "delivered", "how": "page", "ack": "opened"}, true)]})
	assert(await Wait.until(self, func(): return builder.state != "find", 10.0), "You're looking at it: it goes back.")
	ui.close_panel(false)
	feed({"type": "approvals", "pending": 0, "items": []})

func a_jobs_question() -> void:
	scene.travel(scene.stop_of("correspondent"))
	await frames(10)
	feed({"type": "jobs", "live": 1, "items": [{"id": "jb_n0000001", "agent_id": "builder", "title": "Lamps",
		"goal": "warmer lamps", "state": "waiting", "created_at": "2026-10-17T01:00:00+00:00", "limits": {"runs": 3},
		"runs": [], "status": {"state": "needs_you", "why": "its check has a question for you: warm or cool?",
		"card": "", "clears": "answer it in Work"}}]})
	feed({"type": "board", "live": 1, "items": [{"id": "bi_n1", "title": "Lamps", "state": "blocked", "assignee": "builder",
		"job_id": "jb_n0000001", "entries": 3}]})
	feed({"type": "questions", "waiting": 0, "items": []})  # as the server greets a world: nothing new yet
	var played: int = scene.chimes.played.size()
	var question := {"id": "q_n0000005", "asker": "builder", "run_id": null, "run_title": "“Lamps”", "job_id": "jb_n0000001",
		"item_id": "bi_n1", "text": "Warm or cool white?", "options": [], "status": "with_you",
		"asked_at": Time.get_datetime_string_from_system(true) + "+00:00", "deadline": "", "answer": null,
		"triage": {"decision": "to_user", "note": ""}}
	feed({"type": "questions", "waiting": 1, "items": [question]})
	await frames()
	assert(ui.last_toast == "Mason asks: Warm or cool white?", "It says the question itself: " + ui.last_toast)
	assert(ui.approvals_button.text == "Work · 1", "Its job and its question are one thing: " + ui.approvals_button.text)
	assert(scene.chimes.played.size() > played and scene.chimes.played.back()["motif"] == "approval", "Its chime.")
	assert(not scene.couriers.items.has("question:q_n0000005"), "Genesis' courier doesn't bring a job's question.")
	assert(scene.residents.residents["builder"].question == "", "Nor does the Mason take it over to Genesis.")
	var slot = scene.ui.hud.toasts.shown.filter(func(s): return str(s["key"]) == "question:q_n0000005").front()
	slot["action"].pressed.emit()
	await frames()
	assert(ui.current_view == "job" and ui.work_page.job_id == "jb_n0000001", "Answer opens its job's page.")
	assert(ui.content.find_child("AnswerText", true, false) != null, "Where it is answered.")
	ui.close_panel(false)
	# The job's own find, shown: its toast takes the question's place (one toast for one thing); its name isn't doubled.
	feed({"type": "questions", "waiting": 1, "items": [question.merged({"id": "q_n0000006"}, true)]})
	await frames()
	assert(toast_keys().has("question:q_n0000006"))
	var asked := find("fnd_n6", "", "job:jb_n0000001", "Mason asks about “Lamps”: Warm or cool white?")
	asked["card"] = {"kind": "job", "id": "jb_n0000001"}
	feed({"type": "finds", "items": [asked]})
	assert(await Wait.until(self, func(): return toast_keys().has("find:fnd_n6"), 5.0), "Its toast shows.")
	assert(not toast_keys().has("question:q_n0000006"), "And the question's own toast gives way: " + str(toast_keys()))
	assert(ui.last_toast == "Mason asks about “Lamps”: Warm or cool white?", ui.last_toast)

## A step's own job asking (its parent under way): what the Work button counts, Needs you shows. Two cards in one toast:
## one card's agent saying its line leaves the toast for the other.
func a_steps_question_and_two_cards() -> void:
	feed({"type": "questions", "waiting": 0, "items": []})
	feed({"type": "jobs", "live": 2, "items": [
		{"id": "jb_n0000010", "agent_id": "genesis", "title": "Lamps and the map", "goal": "both", "state": "running",
			"created_at": "2026-10-17T01:00:00+00:00", "limits": {"runs": 3}, "runs": [], "engine": "steps",
			"status": {"state": "working", "why": "step 1 under way", "card": "", "clears": ""}},
		{"id": "jb_n0000011", "agent_id": "builder", "title": "Lamps", "goal": "warmer lamps", "state": "waiting",
			"parent": {"job_id": "jb_n0000010", "step": 1}, "created_at": "2026-10-17T01:00:00+00:00", "limits": {"runs": 3},
			"runs": [], "status": {"state": "needs_you", "why": "its check has a question for you: warm or cool?", "card": "",
			"clears": "answer it in Work"}}]})
	feed({"type": "questions", "waiting": 1, "items": [{"id": "q_n0000011", "asker": "builder", "run_id": null,
		"run_title": "“Lamps”", "job_id": "jb_n0000011", "item_id": "", "text": "Warm or cool?", "options": [],
		"status": "with_you", "asked_at": "2026-10-17T01:00:00+00:00", "deadline": "", "answer": null,
		"triage": {"decision": "to_user", "note": ""}}]})
	assert(ui.approvals_button.text == "Work · 1", ui.approvals_button.text)
	ui.show_work(false)
	await frames()
	assert(ui.content.find_child("Asks_jb_n0000011", true, false) != null, "The step's question is in Needs you.")
	assert(ui.content.find_child("NothingNeedsYou", true, false) == null)
	ui.close_panel(false)
	feed({"type": "questions", "waiting": 0, "items": []})
	feed({"type": "jobs", "live": 0, "items": []})
	await frames()
	var two := [{"id": "apr_c1", "kind": "task.start", "status": "pending", "requested_by": "builder", "summary": "One",
		"payload": {}, "requested_at": "2026-10-17T01:00:00+00:00"}, {"id": "apr_c2", "kind": "task.start",
		"status": "pending", "requested_by": "correspondent", "summary": "Two", "payload": {},
		"requested_at": "2026-10-17T01:00:00+00:00"}]
	feed({"type": "approvals", "pending": 2, "items": two})
	await frames()
	assert(toast_keys().has("approval:apr_c1|apr_c2"), str(toast_keys()))
	feed({"type": "finds", "items": [find("fnd_n7", "", "card:apr_c1", "My request waits for you.")]})
	assert(await Wait.until(self, func(): return toast_keys().has("find:fnd_n7"), 5.0), "Its toast shows.")
	assert(toast_keys().has("approval:apr_c2"), "The other card keeps its toast: " + str(toast_keys()))
