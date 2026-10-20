extends SceneTree
## Question walks in the world (scripts/residents.gd, scripts/couriers.gd), from the Agora server's records only:
## Builder's lead asks Genesis a question, so Builder walks over to Genesis and they talk; once the question is with
## the user, Genesis brings it to them and E opens its card on Approvals. A question that ends (answered, withdrawn)
## or a server that goes offline ends the walk; an old question starts none. The server's messages are fed in
## directly with the socket paused, as the pages test does.
##   godot --headless --path . --script tests/walks_test.gd
const Wait = preload("res://tests/wait.gd")
## The longest any one wait here may take (real seconds): walks run on the game's clock, which a busy machine stretches;
## Wait.until returns as soon as what it waits for is true, so a quick run is no slower.
const WALK := 30.0
var finished := false
var scene: Node3D

func _initialize() -> void:
	# Hermetic: never talk to an Agora server the developer happens to be running.
	OS.set_environment("AGORA_PORT", "1")
	run.call_deferred()
	watchdog.call_deferred()

func watchdog() -> void:
	await create_timer(240.0).timeout
	if not finished:
		push_error("Walks test timed out after an assertion or a walk that never ended.")
		quit(1)

## A time `seconds` from now, as the Agora server writes them.
func moment(seconds: float) -> String:
	return Time.get_datetime_string_from_unix_time(int(Time.get_unix_time_from_system() + seconds)) + "+00:00"

func feed(message: Dictionary) -> void:
	scene.sidecar.handle(JSON.stringify(message))

## At its work: the lead's work routine holds it at its bench (scripts/nordic/interiors/work_routine.gd: "busy"), or it
## stands at its work spot ("work").
func at_work(resident) -> bool:
	return resident.state in ["work", "busy"]

func question(id: String, status: String, asked_seconds_ago: float) -> Dictionary:
	return {"id": id, "asker": "builder", "run_id": "run_q1", "run_title": "Warmer lamps",
		"text": "Should the plaza lamps be warm or cool white?", "options": ["Warm", "Cool"], "status": status,
		"asked_at": moment(-asked_seconds_ago), "deadline": moment(1800.0 - asked_seconds_ago), "closed_reason": "",
		"answer": null, "triage": {"decision": "to_user", "note": "A matter of taste.", "usd": 0.0, "skipped": ""}}

func questions(items: Array) -> void:
	feed({"type": "questions", "waiting": items.filter(func(q): return q["status"] == "with_you").size(), "items": items})

func lead(state: String) -> void:
	feed({"type": "run", "id": "run_q1", "contractor_id": "builder", "title": "Warmer lamps", "source": "task",
		"status": "running", "lead_state": state, "lead_detail": "", "started_at": moment(-300.0), "seq": 5, "note": "",
		"artifacts": [], "helpers": []})

func run() -> void:
	scene = load("res://scenes/nordic.tscn").instantiate()
	root.add_child(scene)
	await process_frame
	scene.sidecar.set_process(false)
	var residents = scene.residents
	var couriers = scene.couriers
	var builder = residents.residents["builder"]
	var genesis = residents.companion()
	# Strolls and pauses short, so a walk is not held up by a long pause.
	residents.pauses = Vector2(0.5, 1.0)

	# Offline, a question report says nothing (the client empties it on disconnect).
	questions([question("q_offline", "open", 5.0)])
	assert(builder.question == "" and couriers.items.is_empty(), "Offline, no question starts a walk.")

	feed({"type": "ready", "live": false, "model": "offline-test", "contractors": []})
	lead("overseeing")
	await process_frame
	assert(builder.work != "" and at_work(builder), "A lead at work is at its bench.")

	# Asked ten minutes ago and still with Genesis: old news, no walk.
	questions([question("q_old", "with_genesis", 600.0)])
	await process_frame
	assert(builder.question == "" and at_work(builder), "An old question starts no walk.")

	# A fresh question, reported before the lead's waiting state: Builder sets off once its lead is reported waiting.
	questions([question("q_old", "with_genesis", 600.0), question("q_new", "open", 2.0)])
	await process_frame
	assert(builder.question == "q_new" and at_work(builder), "The asker waits for its lead to be reported waiting.")
	lead("waiting")
	assert(builder.work == "", "A lead waiting on Genesis has left its bench.")
	assert(await Wait.until(self, func(): return builder.state == "visit", WALK), "The asker walks over to Genesis: " + builder.state)
	# Near Genesis already (a test needn't wait for the walk from the Workshop).
	builder.walker.place(genesis.body.global_position + Vector3(3.0, 0.0, 0.0), 0.0)
	assert(await Wait.until(self, func(): return builder.visit_left >= 0.0, WALK), "It reaches Genesis and they talk.")
	assert(builder.walker.rest_activity == "talk" and genesis.talk_timer > 0.0, "Both talk with their hands.")

	# Genesis passes it to the user: it waits for the asker's talk to end before it brings it.
	lead("needs_you")
	questions([question("q_old", "with_genesis", 600.0), question("q_new", "with_you", 4.0)])
	await process_frame
	assert(couriers.items.has("question:q_new") and couriers.companion == null, "Genesis lets the asker finish first.")
	assert(await Wait.until(self, func(): return couriers.companion != null, WALK), "Then Genesis brings the question.")
	assert(builder.state != "visit" and builder.question == "", "The asker has strolled off.")
	assert(residents.is_bringing(), "Genesis is on the errand.")
	var carrier = couriers.companion
	assert(carrier.entry.get("prompt", "") == "Hear Mason's question", "The prompt: " + str(carrier.entry.get("prompt", "")))
	assert(couriers.companion_line(carrier) == "Mason has a question I can't answer for you.")
	assert(carrier.envelope != null, "Genesis holds it in hand.")

	# Answered on the phone: the errand ends, and it is not brought again.
	var closed := question("q_new", "answered", 30.0)
	closed["answer"] = {"text": "Warm", "option": 0, "by": "you (phone)", "at": moment(0.0)}
	lead("reviewing")
	questions([question("q_old", "with_genesis", 600.0), closed])
	await process_frame
	assert(couriers.companion == null and not residents.is_bringing(), "An answered question ends Genesis' errand.")
	assert(couriers.done.get("question:q_new", "") == "resolved")
	questions([question("q_old", "with_genesis", 600.0), question("q_new", "with_you", 30.0)])
	assert(couriers.companion == null, "A question already over is not brought again.")

	# A walk under way ends when the question is withdrawn (the task stopped).
	lead("waiting")
	questions([closed, question("q_gone", "open", 1.0)])
	assert(await Wait.until(self, func(): return builder.state == "visit", WALK), "Another question, another walk.")
	var gone := question("q_gone", "withdrawn", 3.0)
	gone["closed_reason"] = "run_ended"
	questions([closed, gone])
	assert(builder.state != "visit" and builder.question == "" and builder.walker.rest_activity == "idle",
		"A withdrawn question ends the walk where it is.")

	# And when the server goes offline mid-walk.
	questions([closed, gone, question("q_cut", "open", 1.0)])
	assert(await Wait.until(self, func(): return builder.state == "visit", WALK), "A third walk.")
	scene.sidecar.set_state("offline", "test")
	assert(builder.state != "visit" and builder.question == "", "Offline, the walk ends.")
	feed({"type": "ready", "live": false, "model": "offline-test", "contractors": []})
	questions([closed, gone, question("q_cut", "open", 2.0)])
	await process_frame
	assert(builder.question == "", "A question already seen is not walked again after a reconnect.")

	# A lead the world still sees at work never sets off: the walk is given up after a while, and Genesis does not
	# hold the question back for it.
	lead("overseeing")
	questions([closed, gone, question("q_busy", "with_you", 1.0)])
	await process_frame
	await process_frame
	assert(builder.question == "q_busy" and at_work(builder) and couriers.companion == null,
		"The asker is still at its bench, and Genesis waits for it.")
	builder.question_wait = residents.QUESTION_START - 0.3
	assert(await Wait.until(self, func(): return couriers.companion != null, WALK), "Genesis brings it once the walk is given up.")
	assert(builder.question == "" and at_work(builder), "The asker stayed at its bench.")
	var answered := question("q_busy", "answered", 20.0)
	answered["answer"] = {"text": "Cool", "option": 1, "by": "you", "at": moment(0.0)}
	questions([closed, gone, answered])
	assert(couriers.companion == null, "Answered on the card: the errand ends.")

	# A question waiting for the user from before (no walk): Genesis brings it, and E opens its card on Approvals.
	lead("needs_you")
	questions([closed, gone, question("q_wait", "with_you", 900.0)])
	assert(builder.question == "", "No walk for a question filed long ago.")
	assert(await Wait.until(self, func(): return couriers.companion != null, WALK), "Genesis brings a question waiting for the user.")
	couriers.open_companion()
	scene.ui.finish_transitions()
	await process_frame
	assert(scene.ui.current_view == "work", "E opens Work, at the card.")
	assert(scene.ui.content.find_child("Question_q_wait", true, false) != null, "With the question's card.")
	assert(couriers.done.get("question:q_wait", "") == "opened" and couriers.companion == null, "The errand is done.")
	scene.ui.close_panel(false)

	# Genesis asks the Mailman (the server's consult records): a toast says so and Genesis walks over to the one
	# asked; a consult that failed says so and ends the walk.
	var correspondent = residents.residents.get("correspondent")
	assert(correspondent != null and genesis != null, "The Mailman and Genesis live here.")
	var apart := func() -> float: return genesis.body.global_position.distance_to(correspondent.body.global_position)
	var before: float = apart.call()
	feed({"type": "consult", "from": "genesis", "to": "correspondent", "state": "asking"})
	assert(scene.ui.last_toast == "Genesis is asking Mailman…", "The toast: " + scene.ui.last_toast)
	assert(genesis.state == "ask" and genesis.asking == "correspondent", "Genesis sets off: " + genesis.state)
	assert(await Wait.until(self, func(): return genesis.visit_left >= 0.0 or apart.call() < before - 1.0, WALK),
		"Genesis walks over to the one asked.")
	feed({"type": "consult", "from": "genesis", "to": "correspondent", "state": "failed"})
	assert(scene.ui.last_toast == "Genesis couldn't ask Mailman just now.", "The toast: " + scene.ui.last_toast)
	assert(genesis.state != "ask" and genesis.asking == "", "A failed consult ends the walk: " + genesis.state)

	finished = true
	scene.queue_free()
	await process_frame
	Wait.done(self, "PASS: question walks from records only: the asker walks to Genesis for a fresh question once its lead is waiting, never for an old one; Genesis brings a question that is with you after their talk, and E opens its card, and Genesis still brings it when the asker never leaves its bench; answered, withdrawn or offline ends the walk, and nothing is walked or brought twice; a consult record shows Genesis asking (a toast, and Genesis walks over to the one asked) and a failed one says so and ends the walk")
