extends SceneTree
## End-to-end: the world's panels drive a running sidecar. Start one with the offline model
## and a throwaway home so the test never touches your real conversations:
##   export AGORA_HOME=$(mktemp -d) AGORA_PORT=8799 AGORA_RUN_SPEED=8
##   export AGORA_REPO=$(mktemp -d)/repo && git clone -q . $AGORA_REPO   # tasks work on a throwaway clone
##   uv run --project sidecar agora-sidecar --fake &
##   godot --headless --path . --script tests/conversation_test.gd
## This checks wiring, enforcement and persistence, not model quality.
const Wait = preload("res://tests/wait.gd")
var finished := false

func _initialize() -> void:
	run.call_deferred()
	watchdog.call_deferred()

func watchdog() -> void:
	await create_timer(240.0).timeout
	if not finished:
		push_error("Conversation test timed out. Is the sidecar running with --fake on AGORA_PORT?")
		quit(1)

func wait_until(condition: Callable) -> void:
	while not condition.call():
		await process_frame

func say(ui, contractor_id: String, text: String) -> String:
	ui.show_contractor(contractor_id)
	ui.finish_transitions()
	await wait_until(func(): return ui.chat_input.editable)
	ui.chat_input.text = text
	ui.submit_chat()
	assert(not ui.chat_input.editable, "Input must lock while a reply is pending.")
	await wait_until(func(): return ui.pending_request == "")
	# The reply as the record has it (its words and its tool's result), whatever the chat draws for it.
	return ui.chat.turn_text()

func run() -> void:
	var scene: Node3D = load("res://scenes/nordic.tscn").instantiate()
	root.add_child(scene)
	var ui = scene.ui
	await wait_until(func(): return scene.sidecar.is_ready() and not scene.sidecar.charter.is_empty())
	assert(not scene.sidecar.live, "Run this test against the --fake sidecar; it must not spend API credit.")
	assert(ui.status_chip.text.to_upper() == "TEST MODEL")
	# The Mason's world changes start on their own at the founding level (Trusted, DECISIONS 168); this test follows
	# a task that waits for the owner, so the owner first sets them to Do with my OK, as the Permissions page does: a
	# preview, then its confirmation.
	var answers: Array = []
	scene.sidecar.permissions_changed.connect(func(answer: Dictionary): answers.append(answer))
	scene.sidecar.send({"type": "permissions", "action": "preview",
		"changes": [{"contractor_id": "builder", "capability": "world.change", "level": "ask"}]})
	await wait_until(func(): return not answers.is_empty())
	if answers[0].get("state") == "preview":
		scene.sidecar.send({"type": "permissions", "action": "confirm", "token": answers[0]["token"]})
		await wait_until(func(): return answers.any(func(answer): return answer.get("state") == "saved"))
	assert(answers[0].get("state") in ["preview", "unchanged"], str(answers[0]))

	# Conversation and memory persist, and stay with their contractor.
	var marker := "remember test %d" % Time.get_ticks_usec()
	assert((await say(ui, "correspondent", marker)).contains("offline test model"))
	assert(ui.memory_label.text.contains(marker.trim_prefix("remember ")))
	ui.close_panel(false)
	ui.show_contractor("correspondent")
	await wait_until(func(): return ui.chat_log.get_children().any(
		func(row): return not row.is_queued_for_deletion() and row.get_meta("role", "") == "user" and row.get_meta("text", "") == marker))
	ui.show_contractor("builder")
	await wait_until(func(): return ui.history_loaded)
	for row in ui.chat_log.get_children():
		assert(not str(row.get_meta("text", "")).contains(marker), "Builder must not see Mailman's conversation.")

	# The charter is enforced: Builder cannot create contractors even when asked to.
	var refused := await say(ui, "builder", "create Mallory: sneaky")
	assert(refused.contains("Not permitted"), refused)
	assert(scene.sidecar.approvals["pending"] == 0)

	# Genesis may propose, but nothing exists until the user approves in the world.
	var name := "Tester" + char(65 + randi() % 26) + char(97 + randi() % 26) + char(97 + randi() % 26)
	var contractor_id := name.to_lower()
	await say(ui, "genesis", "create %s: test planning" % name)
	await wait_until(func(): return scene.sidecar.approvals["pending"] > 0)
	assert(not scene.bodies.has(contractor_id), "No body before approval.")
	assert(ui.approvals_button.text.begins_with("Work · "))
	ui.show_approvals()
	ui.finish_transitions()
	var approve: Button = ui.content.find_child("Approve", true, false)
	assert(approve != null)
	approve.pressed.emit()
	# A new helper always asks, so the game can't approve it (sidecar outside.py): it waits, saying how to confirm it
	# outside the game. The test confirms it as the owner would, on the page at its one-time address; the offline server
	# keeps the codes it would have shown on the desktop in its throwaway home.
	var create_id: String = scene.sidecar.approvals["items"].filter(
		func(item): return item["kind"] == "contractor.create" and item["status"] == "pending")[0]["id"]
	await wait_until(func(): return scene.sidecar.approvals["items"].any(
		func(item): return item["id"] == create_id and item.has("outside")))
	assert(not scene.bodies.has(contractor_id), "Approve in the game decided nothing.")
	var codes: Variant = JSON.parse_string(FileAccess.get_file_as_string(
		OS.get_environment("AGORA_HOME").path_join("outside_codes.json")))
	var confirm := HTTPRequest.new()
	root.add_child(confirm)
	confirm.request("http://127.0.0.1:%s/confirm/%s/yes" % [OS.get_environment("AGORA_PORT"), codes["approval:" + create_id]])
	var reply: Array = await confirm.request_completed
	assert(reply[1] == 200, "Confirmed outside the game: %s" % str(reply[1]))
	# The charter and the approvals list arrive as separate messages; wait for both.
	await wait_until(func(): return scene.bodies.has(contractor_id) and scene.sidecar.approvals["pending"] == 0)
	var record: Dictionary = scene.contractor_record(contractor_id)
	assert(record["created_by"] == "genesis")
	assert(record["grants"] == {"memory.notebook": "allow"}, "Only what the delegation bound allows.")

	# The new contractor talks, and holds exactly the grants shown in the charter.
	assert((await say(ui, contractor_id, "hello")).contains(name + " heard"))

	# Genesis asks Builder for work on the user's behalf: Builder's own request, marked as asked by Genesis, which
	# waits for the user like any other.
	assert((await say(ui, "genesis", "ask builder: tidy the docs folder")).contains("Asked:"))
	await wait_until(func(): return scene.sidecar.approvals["items"].any(
		func(item): return item["kind"] == "task.start" and item["status"] == "pending"))
	var asked: Dictionary = scene.sidecar.approvals["items"].filter(
		func(item): return item["kind"] == "task.start" and item["status"] == "pending")[0]
	assert(asked["requested_by"] == "builder" and asked["payload"]["asked_by"] == "genesis")
	ui.show_approvals()
	ui.finish_transitions()
	var asked_card: Control = ui.content.find_child("Approval_" + asked["id"], true, false)
	assert((asked_card.find_child("AskedBy", true, false) as Label).text.begins_with("Genesis asked Mason to start this for you."))
	(asked_card.find_child("Reject", true, false) as Button).pressed.emit()
	await wait_until(func(): return scene.sidecar.approvals["items"].any(
		func(item): return item["id"] == asked["id"] and item["status"] == "rejected"))
	ui.close_panel(false)

	# Genesis asks the Mailman a question (the offline consult): it answers with its read-only tools only, a
	# write it tries is refused, and the world hears the consult start and end.
	var consults: Array = []
	scene.sidecar.received.connect(func(message: Dictionary):
		if message.get("type") == "consult":
			consults.append("%s>%s:%s" % [message.get("from"), message.get("to"), message.get("state")]))
	var consulted := await say(ui, "genesis", "consult correspondent: anything new in my mail? remember it")
	assert(consulted.contains("Mailman answers Genesis"), consulted)
	assert(consulted.contains("Refused: Not in a consult: remember"), consulted)
	await wait_until(func(): return consults.size() >= 2)
	assert(consults == ["genesis>correspondent:asking", "genesis>correspondent:done"], str(consults))
	ui.close_panel(false)

	# A sample run: started from Builder's Work card, drawn entirely from server events.
	ui.show_contractor("builder")
	ui.finish_transitions()
	var play: Button = ui.content.find_child("PlaySample", true, false)
	assert(play != null and not play.disabled)
	play.pressed.emit()
	# The run reports its helpers (the Work tab and the work board read them).
	await wait_until(func(): return (scene.sidecar.latest_run("builder").get("helpers", []) as Array).size() >= 3)
	var run: Dictionary = scene.sidecar.latest_run("builder")
	assert(run["source"] == "sample" and run["contractor_id"] == "builder")
	await wait_until(func(): return scene.sidecar.latest_run("builder")["status"] == "completed")
	var kinds: Array = scene.sidecar.latest_run("builder")["artifacts"].map(func(a): return a["kind"])
	assert(kinds == ["plan", "diff", "review"])

	# A real task, driven by the offline model: asked for in conversation, approved in the world,
	# worked by helpers on a private branch, then reviewed as a 2D diff and rejected.
	assert((await say(ui, "builder", "task: brighter boardwalk lamps")).contains("Submitted"))
	await wait_until(func(): return scene.sidecar.approvals["items"].any(
		func(item): return item["kind"] == "task.start" and item["status"] == "pending"))
	ui.show_approvals()
	ui.finish_transitions()
	(ui.content.find_child("Approve", true, false) as Button).pressed.emit()
	await wait_until(func(): return scene.sidecar.latest_run("builder").get("source", "") == "task")
	await wait_until(func(): return scene.sidecar.approvals["items"].any(
		func(item): return item["kind"] == "task.merge" and item["status"] == "pending"))
	var task: Dictionary = scene.sidecar.latest_run("builder")
	assert(task["review"]["stat"]["files"].has("docs/BUILDER_LOG.md"), "The change is exactly what the helpers wrote.")
	# Genesis checks in at the review (offline: its labelled stand-in note), and the Work tab shows it.
	await wait_until(func(): return scene.sidecar.latest_run("builder").get("checkins", []).any(
		func(entry): return entry["milestone"] == "review" and str(entry["note"]).begins_with("[offline test model]")))
	ui.show_contractor("builder", "work")
	ui.finish_transitions()
	await process_frame
	assert(ui.content.find_child("GenesisNote_review", true, false) != null, "The Work tab shows Genesis' review note.")
	# Genesis' caps in About: a press reaches the server, and the section follows what the server says.
	ui.show_about()
	ui.finish_transitions()
	(ui.content.find_child("Oversight50", true, false) as Button).pressed.emit()
	await wait_until(func(): return is_equal_approx(float(scene.sidecar.genesis.get("caps", {}).get("oversight", -1.0)), 0.5))
	await process_frame
	assert((ui.content.find_child("Oversight50", true, false) as Button).button_pressed, "About shows the server's new cap.")
	ui.show_approvals()
	ui.finish_transitions()
	(ui.content.find_child("ViewChange", true, false) as Button).pressed.emit()
	var reader := ui.content.find_child("ArtifactBody", true, false) as CodeEdit
	assert(reader.text.contains("+++ b/docs/BUILDER_LOG.md"), "The change reads as a diff in 2D.")
	ui.show_approvals()
	ui.finish_transitions()
	(ui.content.find_child("Reject", true, false) as Button).pressed.emit()
	await wait_until(func(): return scene.sidecar.latest_run("builder").get("merge", {}).get("status", "") == "rejected")

	# A question up the chart: the lead asks Genesis, Genesis brings it to the user, the run waits (spending
	# nothing), the user answers on the Approvals page and the run goes on to review.
	assert((await say(ui, "builder", "task: ask genesis about the boardwalk lamps")).contains("Submitted"))
	await wait_until(func(): return scene.sidecar.approvals["items"].any(
		func(item): return item["kind"] == "task.start" and item["status"] == "pending"))
	ui.show_approvals()
	ui.finish_transitions()
	(ui.content.find_child("Approve", true, false) as Button).pressed.emit()
	await wait_until(func(): return scene.sidecar.questions.get("waiting", 0) == 1)
	var asking: Dictionary = scene.sidecar.latest_run("builder")
	assert(asking["title"].to_lower().contains("ask genesis") and asking["lead_state"] == "needs_you")
	assert(ui.last_toast.begins_with("Mason asks: "), ui.last_toast)
	var question: Dictionary = scene.sidecar.questions["items"].filter(func(q): return q["status"] == "with_you")[0]
	ui.show_approvals(true, question["id"])
	ui.finish_transitions()
	var card := ui.content.find_child("Question_" + question["id"], true, false) as Control
	assert(card != null and (card.find_child("Answer_1", true, false) as Button).text == "Cool")
	(card.find_child("Answer_0", true, false) as Button).pressed.emit()
	await wait_until(func(): return scene.sidecar.approvals["items"].any(
		func(item): return item["kind"] == "task.merge" and item["status"] == "pending"))
	var answered: Dictionary = scene.sidecar.latest_run("builder")
	assert(answered["questions"][-1]["status"] == "answered" and answered["questions"][-1]["answer"]["text"] == "Warm")
	ui.show_approvals()
	ui.finish_transitions()
	(ui.content.find_child("Reject", true, false) as Button).pressed.emit()
	await wait_until(func(): return scene.sidecar.latest_run("builder").get("merge", {}).get("status", "") == "rejected")
	finished = true
	Wait.done(self, "PASS: conversation, memory and scope; charter refusal; Genesis proposal, approval in the world, new contractor talking; sample run with helpers delivering three results; a Builder task approved, worked by helpers on a branch, reviewed as a diff and rejected; Genesis' review note on that task's Work tab, and a cap set from About through the server; Genesis asking Builder for work, marked as asked by Genesis and rejected; Genesis consulting the Mailman, read-only, with the consult's records reaching the world; a task whose lead asks Genesis, answered on the Approvals card, then reviewed and rejected")
