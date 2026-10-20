extends SceneTree
## Agents seen at their work only while their records say it is under way (2026-10-08; scripts/nordic/interiors/
## work_routine.gd, scripts/characters/work_pose.gd), fed with the Agora server's own message shapes (headless,
## offline). For each, no work pose without the record, the pose while the record says work is happening, and back to
## ordinary life once it says the work is over (or the server goes away):
##   - the Mailman writes at the stamp desk while a check is recording public-records mail;
##   - Builder types at its console while its run is running and working;
##   - Genesis leans over its map table while a round runs, or while it supervises live board items (its nameplate
##     says so);
##   - the Analyst types at the lab's desk while its task runs, and pins a card for each new finding;
##   - the Analyst's phases from its run's `phase` (DECISIONS 167): reading the papers, at the wall screen showing the
##     file it reads (outlined), watching the monitor while a script runs, ticking the checklist, stamping the commit;
##     a run seen under way that ends pins its job card (done) or slumps a moment (failed);
##   - the signs of work outside each home and its job card inside follow the records: lit while at work, WAITING FOR
##     YOU while something waits for the owner, dark when idle or offline;
##   - and while an agent's conversation turn is using its tools (sidecar activity.py), even with the owner's conversation
##     with it open: the Mailman reading a letter behind the sorting table, Builder at its console showing what the
##     record says.
##   godot --headless --path . --script tests/work_poses_test.gd
const Levels = preload("res://scripts/charter_levels.gd")
const Wait = preload("res://tests/wait.gd")
const WorkSigns = preload("res://scripts/nordic/work_signs.gd")

var finished := false
var scene: Node3D

func _initialize() -> void:
	OS.set_environment("AGORA_PORT", "1")
	run.call_deferred()
	watchdog.call_deferred()

func watchdog() -> void:
	await create_timer(280.0, true, false, true).timeout  # real seconds, whatever the time scale
	if not finished:
		push_error("Work poses test timed out after an assertion.")
		quit(1)

func feed(message: Dictionary) -> void:
	scene.sidecar.handle(JSON.stringify(message))

func frames(count: int = 3) -> void:
	for i in count:
		await process_frame

func run() -> void:
	root.content_scale_size = Vector2i.ZERO
	root.size = Vector2i(1280, 720)
	# Twice the game's time a second (the walks, the clips, the routines' waits), so the whole round of work fits the
	# runner's 300 s with room to spare (2026-10-10: 237 s at 1x, near its own 280 s watchdog).
	Engine.time_scale = 2.0
	assert(ResourceLoader.exists("res://scenes/nordic_environment.scn"), "Bake the Nordic world first.")
	scene = load("res://scenes/nordic.tscn").instantiate()
	root.add_child(scene)
	await frames()
	scene.residents.still = true
	scene.sidecar.set_process(false)
	connect_server()
	await frames()
	var interiors = scene.interiors
	for routine in [interiors.hall_routine, interiors.cliff_routine, interiors.post_routine, interiors.lab_routine]:
		assert(routine != null, "Each home with work to show has its routine.")
		routine.force = true
	await mailman(interiors.post_routine)
	await builder(interiors.hall_routine)
	await genesis(interiors.cliff_routine)
	await analyst(interiors.lab_routine)
	await analyst_phases(interiors.lab_routine)
	await signs(interiors)
	finished = true
	Wait.done(self, "PASS work_poses_test")

## The charter as the server sends it (every agent in data/charter.json).
func connect_server() -> void:
	var policy: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://data/charter.json"))
	var records: Array = []
	for record in scene.seed["contractors"]:
		if not policy["grants"].has(record["id"]):
			continue
		records.append({"id": record["id"], "name": record["name"], "role": record["role"], "description": record["description"],
			"accent": record["accent"], "home_place_id": record["home_place_id"], "origin": "seed", "style": record["style"],
			"slot": -1, "created_by": null, "approved_at": null,
			"grants": Levels.modes(policy["grants"][record["id"]], policy["capabilities"])})
	feed({"type": "ready", "live": true, "model": "test", "contractors": records.map(func(r): return r["id"])})
	feed({"type": "charter", "capabilities": policy["capabilities"], "delegation": policy["delegation"], "contractors": records})
	feed({"type": "approvals", "pending": 0, "items": []})

## A resident brought next to its work (the test doesn't wait for a walk across the island).
func near(id: String, point: Vector3) -> void:
	var r = scene.residents.residents[id]
	r.walker.place(point)

func pose_of(routine) -> SkeletonModifier3D:
	return routine.pose if routine.pose != null and is_instance_valid(routine.pose) else null

func idle(routine) -> bool:
	var pose := pose_of(routine)
	return not routine.working and (pose == null or (pose.mode == "" and not pose.showing()))

## The owner's conversation with `id` open, standing near it.
func talk_with(id: String) -> void:
	var body: Node3D = scene.bodies[id]
	scene.player.global_position = body.global_position + Vector3(1.5, 0.1, 0.0)
	scene.ui.show_contractor(id)

## An activity report (sidecar activity.py) with one record: `id`'s turn at `tool` ("" between calls).
func activity(id: String, tool: String, action: String, state: String) -> Dictionary:
	var now := Time.get_datetime_string_from_system(true) + "+00:00"
	return {"type": "activity", "items": [{"agent_id": id, "turn": "turn-test-1", "channel": "world", "since": now,
		"state": state, "tool": tool, "action": action, "label": "Test", "detail": "", "started": now, "steps": []}]}

func mailman(routine) -> void:
	var post = routine.room
	near("correspondent", post.global_transform * Vector3(0.0, 0.0, 1.6))
	feed(mail("ready", ""))
	await frames(20)
	assert(routine.written == 0.0 and (routine.pose == null or routine.pose.mode == ""), "No check: no writing.")
	feed(mail("checking", "sorting"))
	await frames(30)
	assert(routine.written == 0.0, "Sorting isn't written up at the stamp desk.")
	feed(mail("checking", "foia"))
	assert(await Wait.until(self, func(): return routine.written > 0.0 and routine.pose != null and routine.pose.mode == "write", 30.0),
		"Recording public-records mail: he writes at the stamp desk.")
	assert(routine.sheet != null and routine.sheet.visible, "The sheet he writes on is on the desk.")
	feed(mail("ready", ""))
	assert(await Wait.until(self, func(): return routine.pose.mode == "" and not routine.sheet.visible, 10.0), "The check over: the pen down.")
	# Asked about the mail: he reads a letter behind the sorting table while his turn reads the mail's records.
	talk_with("correspondent")
	feed(activity("correspondent", "read_mail", "mail", "tool"))
	assert(await Wait.until(self, func(): return routine.chat_seconds > 1.0 and routine.holding == "letter", 30.0),
		"His turn reading the mail: a letter in his hand behind the table, even while you talk.")
	feed({"type": "activity", "items": []})
	assert(await Wait.until(self, func(): return not routine.working and routine.holding == "", 10.0), "The turn over: the letter down.")
	scene.ui.close_panel(false)
	# A letter for a hole higher than he reaches from the floor (2026-10-10, round two): he kicks the step along the
	# wall's foot, steps up on to it, his feet on its tread, and his fingertips reach the hole.
	var cells: Array = post.cells["important"]
	var high := -1
	for index in cells.size():
		var lip: float = (float(cells[index][1]) + float(cells[index][3])) * 0.5 + routine.HOLE_LIP
		if lip > routine.floor_reach() + 0.05:
			high = index
			break
	assert(high >= 0 and float(cells[high][3]) < post.HOLES_Y.x + post.STEP_ROWS * (post.HOLES_Y.y - post.HOLES_Y.x) / post.ROWS + 0.01,
		"The first hole out of his reach from the floor is one he reaches from the step.")
	var now := Time.get_datetime_string_from_system(true) + "+00:00"
	var record := mail("ready", "")
	record["status"]["checked_at"] = now
	record["counts"]["important"] = high + 1
	record["sorted"] = {"id": "sort_high", "at": now, "items": [{"uid": 7, "category": "important"}]}
	feed(record)
	assert(await Wait.until(self, func(): return routine.on_step and routine.pose.posed.get("step", 0.0) >= 1.0, 40.0), "Up on the kick step.")
	var tread: float = post.step.global_position.y + post.STEP_HEIGHT
	for side in ["L", "R"]:
		var ankle: Vector3 = routine.pose.posed["ankle." + side]
		assert(ankle.y > tread and ankle.y < tread + 0.2 and Vector2(ankle.x - post.step.global_position.x, ankle.z - post.step.global_position.z).length() < post.STEP_RADII.y + 0.02,
			"His %s foot on the step's tread (%s, the tread at %.2f)." % [side, ankle, tread])
	assert(routine.pose.posed["feet_off"] < 0.02, "Each foot where the step puts it.")
	assert(await Wait.until(self, func(): return routine.stepped == 1, 10.0), "The letter filed from the step, and down again.")
	assert(routine.last_reach["stepped"] and routine.last_reach["miss"] < 0.05, "His fingertips at the hole (%s)." % routine.last_reach)
	assert(await Wait.until(self, func(): return not routine.working, 10.0), "Done with it.")
	# (DECISIONS 185: the step is taken only for the sort the record reported; done with it, he is off it.)
	assert(not routine.on_step and float(routine.pose.posed.get("step", 0.0)) == 0.0, "Down off the step once the sort is filed.")
	feed(mail("ready", ""))
	# The end of a job of his seen live (DECISIONS 172): done, a slip stamped and pinned to his job card; stuck, a
	# moment slumped; his errand to the Lab accepted, the same finish. Nothing for a job he never saw running.
	var job := {"id": "jb_mail0001", "agent_id": "correspondent", "title": "Look over this week's mail", "state": "done",
		"line": "Three important emails", "created_at": "2026-10-09T12:00:00+00:00", "runs": [], "private": false}
	feed({"type": "jobs", "items": [job], "live": 0})
	await frames(10)
	assert(routine.moments == 0 and routine.moment == "", "A job that ended before he was seen at it: no moment.")
	feed({"type": "jobs", "items": [job.merged({"id": "jb_mail0002", "state": "running"}, true)], "live": 1})
	await frames(3)
	feed({"type": "jobs", "items": [job.merged({"id": "jb_mail0002"}, true)], "live": 0})
	assert(await Wait.until(self, func(): return routine.doing == "pin", 40.0), "Done: he pins a stamped slip to his job card (%s)." % routine.doing)
	assert(routine.moments == 1 and scene.interiors.job_cards["correspondent_post"].text.begins_with("DONE"), "The card says done.")
	assert(await Wait.until(self, func(): return routine.doing == "" and not routine.errand, 20.0), "Then back to his own life.")
	feed({"type": "jobs", "items": [job.merged({"id": "jb_mail0003", "state": "running", "created_at": "2026-10-09T13:00:00+00:00"}, true)], "live": 1})
	await frames(3)
	feed({"type": "jobs", "items": [job.merged({"id": "jb_mail0003", "state": "stuck", "created_at": "2026-10-09T13:00:00+00:00"}, true)], "live": 0})
	assert(await Wait.until(self, func(): return routine.doing == "slump", 20.0), "Stuck: a moment slumped.")
	assert(await Wait.until(self, func(): return routine.doing == "" and not routine.errand, 20.0), "And up again.")
	var errand := {"id": "er_mail01", "from": "correspondent", "to": "lab", "purpose": "handoff", "state": "talking",
		"anchor": {"kind": "foia_delivery", "id": "handoff_t1"}, "subject": "Records", "headline": "", "lines": [],
		"travel": {"seconds": 1.0, "waiting": false}, "carries": {}, "child_job_id": "", "outcome": null}
	feed({"type": "errands", "items": [errand]})
	await frames(3)
	feed({"type": "errands", "items": [errand.merged({"state": "accepted"}, true)]})
	assert(await Wait.until(self, func(): return routine.moments == 3 and routine.doing in ["stamp", "pin", "file"], 40.0),
		"His errand accepted: the same finish once he is free (%s)." % routine.doing)
	feed({"type": "errands", "items": []})
	feed({"type": "jobs", "items": [], "live": 0})
	assert(await Wait.until(self, func(): return routine.doing == "" and not routine.errand, 30.0), "Done with it.")

func mail(state: String, step: String) -> Dictionary:
	var status := {"state": state, "detail": "", "checked_at": "", "sample": false, "address": "you@example.com", "every_minutes": 15}
	if step != "":
		status["step"] = step
	return {"type": "mail", "status": status, "window_days": 7, "counts": {"important": 0, "later": 0, "promotions": 0, "unsorted": 0},
		"important": [], "lists": [], "promotions_in_inbox": 0, "tidy": {"pending": "", "last": {}},
		"spend_today": {"usd": 0.0, "calls": 0, "model": ""}, "sorted": {}}

func builder(routine) -> void:
	var hall: Node3D = routine.room
	near("builder", hall.global_transform * (routine.CONSOLE_STAND + Vector3(1.5, 0.0, -0.6)))
	await frames(20)
	assert(idle(routine) and routine.console_text.text == "", "No run: Builder isn't at work and its console is dark.")
	var started := Time.get_datetime_string_from_system(true) + "+00:00"
	feed({"type": "run", "id": "run_worktest", "contractor_id": "builder", "title": "Sample: tidy the jetty", "source": "sample",
		"status": "running", "started_at": started, "lead_state": "working", "lead_detail": "Editing the jetty's boards",
		"helpers": [], "artifacts": []})
	assert(await Wait.until(self, func(): return routine.doing == "type" and pose_of(routine) != null and pose_of(routine).showing(), 30.0),
		"Its run working: Builder types at the console (%s)." % routine.doing)
	assert(routine.console_text.text.contains("Editing the jetty's boards"), "The console shows the run's own line.")
	# Standing at the bench, it bends from the hips too (2026-10-10, round two), its feet where they stood.
	assert(await Wait.until(self, func(): return pose_of(routine).posed.get("hips_bend", 0.0) > 0.05, 5.0), "Bent from the hips at the bench.")
	assert(pose_of(routine).posed["feet_off"] < 0.02, "Its feet stay planted.")
	feed({"type": "run", "id": "run_worktest", "contractor_id": "builder", "title": "Sample: tidy the jetty", "source": "sample",
		"status": "completed", "started_at": started, "finished_at": started, "lead_state": "idle", "lead_detail": "",
		"helpers": [], "artifacts": []})
	assert(await Wait.until(self, func(): return routine.moments == 1, 10.0), "The run seen working is done: a moment for it.")
	assert(await Wait.until(self, func(): return idle(routine), 25.0), "The run over: Builder pins its job card and stops.")
	assert(routine.console_text.text == "", "And the console goes dark.")
	feed(activity("builder", "propose_task", "propose", "tool"))
	assert(await Wait.until(self, func(): return routine.doing == "type" and routine.console_text.text.contains("Answering you"), 30.0),
		"Its turn writing up a task: Builder at the console, which says what the record says (%s)." % routine.doing)
	feed({"type": "activity", "items": []})
	assert(await Wait.until(self, func(): return idle(routine) and routine.console_text.text == "", 10.0), "The turn over: it stops.")

func genesis(routine) -> void:
	var cliff: Node3D = routine.room
	# At home (not walking with you: the companion stays the companion, and is left out of it).
	scene.residents.companion_mode = "home"
	scene.residents.residents["genesis"].walker.stop()
	scene.residents.pause(scene.residents.residents["genesis"], 30.0)
	near("genesis", cliff.global_transform * (routine.TABLE_STAND + Vector3(-1.0, 0.0, -0.4)))
	feed({"type": "rounds", "settings": {}, "items": [], "next_at": "", "running": false})
	await frames(20)
	assert(idle(routine), "No round: Genesis isn't at its map table.")
	feed({"type": "rounds", "settings": {}, "items": [], "next_at": "", "running": true})
	assert(await Wait.until(self, func(): return routine.doing == "lean" and pose_of(routine) != null and pose_of(routine).showing(), 30.0),
		"A round running: Genesis leans over its map table (%s)." % routine.doing)
	assert(await touching(routine, "L", 0.07), "Its hand on the map table's edge (a tall body at a chart table).")
	feed({"type": "rounds", "settings": {}, "items": [], "next_at": "", "running": false})
	assert(await Wait.until(self, func(): return idle(routine), 10.0), "The round over: Genesis straightens up.")
	# Supervising the board items it handed out (board.py `work`, 13 October: "free" while its item was working).
	var work := {"genesis": {"state": "supervising", "item": "bi_0000000a", "title": "FOIA data status", "sample": false},
		"lab": {"state": "working", "item": "bi_0000000b", "title": "Work in a private lane", "sample": false}}
	feed({"type": "board", "items": [], "live": 3, "work": work})
	assert(scene.agent_asks.state_word("genesis") == "supervising" and scene.agent_asks.state_word("lab") == "at work",
		"Its nameplate says supervising, the Analyst's at work.")
	var reading := WorkSigns.status(scene.sidecar, "genesis")
	assert(reading["busy"] and reading["title"] == "FOIA data status" and reading["line"] == "Supervising", "Its signs: supervising the item.")
	assert(await Wait.until(self, func(): return routine.doing == "lean" and pose_of(routine) != null and pose_of(routine).showing(), 30.0),
		"Supervising: Genesis leans over its map table (%s)." % routine.doing)
	feed({"type": "board", "items": [], "live": 0, "work": {}})
	assert(scene.agent_asks.state_word("genesis") == "free", "The items ended: free again.")
	assert(await Wait.until(self, func(): return idle(routine), 10.0), "And Genesis straightens up.")

func analyst(routine) -> void:
	assert(scene.bodies.has("lab"), "The Analyst is in the lab.")
	var lab: Node3D = routine.room
	near("lab", lab.global_transform * (routine.DESK_STAND + Vector3(-1.2, 0.0, 0.3)))
	feed(lab_record([]))
	await frames(20)
	assert(idle(routine) and routine.pinned == 0, "No task and no new finding: the Analyst isn't at work.")
	var started := Time.get_datetime_string_from_system(true) + "+00:00"
	feed({"type": "run", "id": "run_labtest", "contractor_id": "lab", "title": "Sample: tidy the flags screen", "source": "lab",
		"status": "running", "started_at": started, "lead_state": "working", "lead_detail": "", "helpers": [], "artifacts": []})
	assert(await Wait.until(self, func(): return routine.doing == "type" and pose_of(routine) != null and pose_of(routine).showing(), 30.0),
		"Its task running: the Analyst types at the desk (%s)." % routine.doing)
	feed(lab_record([{"id": "finding_1", "title": "Sample: an organization's rows cluster in one week"}]))
	assert(await Wait.until(self, func(): return routine.pinned == 1, 30.0), "A new finding: it pins a card on the board.")
	feed({"type": "run", "id": "run_labtest", "contractor_id": "lab", "title": "Sample: tidy the flags screen", "source": "lab",
		"status": "completed", "started_at": started, "finished_at": started, "lead_state": "idle", "lead_detail": "",
		"helpers": [], "artifacts": []})
	assert(await Wait.until(self, func(): return idle(routine), 25.0), "The task over: the Analyst stops.")
	feed(lab_record([{"id": "finding_1", "title": "Sample: an organization's rows cluster in one week"}]))
	await frames(20)
	assert(routine.pinned == 1 and idle(routine), "A finding already pinned is never pinned again.")

## A Lab run at a step (runs.py's snapshot: `phase` from the step's words).
func lab_run(status: String, state: String, detail: String, phase: String) -> Dictionary:
	var at := "2030-01-01T12:00:00+00:00"
	return {"type": "run", "id": "run_labphase", "contractor_id": "lab", "title": "Sample: run the risk screens again",
		"source": "sample", "status": status, "started_at": at, "finished_at": at if status != "running" else null,
		"lead_state": state, "lead_detail": detail, "phase": phase, "helpers": [], "artifacts": []}

func analyst_phases(routine) -> void:
	var lab: Node3D = routine.room
	near("lab", lab.global_transform * routine.DESK_STAND)
	var before: int = routine.moments
	feed(lab_run("running", "reviewing", "Reading the work order", "read"))
	assert(await Wait.until(self, func(): return routine.doing == "read", 30.0), "Reading: over the papers (%s)." % routine.doing)
	feed(lab_run("running", "reviewing", "Reading outputs/dashboard/checks.csv", "read"))
	assert(await Wait.until(self, func(): return routine.doing == "screen" and routine.at_screen == "flags", 30.0),
		"Reading a dashboard's file: at the flags screen, pointing (%s)." % routine.doing)
	assert(routine.outlines["flags"].visible and not routine.outlines["anomalies"].visible, "That screen, and only it, is outlined.")
	assert(routine.reading_of(scene.sidecar) == "outputs/dashboard/checks.csv" and routine.screen_of(routine.reading_of(scene.sidecar)) == "flags",
		"The file read is the one that screen shows (its page marks that part, lab_screens.py).")
	feed(lab_run("running", "working", "Running flag_screens.py on the project's data", "run"))
	assert(await Wait.until(self, func(): return routine.doing == "watch", 30.0), "A script on the data: watching the monitor (%s)." % routine.doing)
	assert(not routine.outlines["flags"].visible, "The read over, the outline goes.")
	assert(routine.monitor_text.text.contains("Running flag_screens.py"), "The monitor shows the run's steps.")
	feed(lab_run("running", "overseeing", "Running the project's checks", "check"))
	assert(await Wait.until(self, func(): return routine.doing == "check" and routine.sheet.visible, 30.0), "The checks: ticking the checklist.")
	assert(routine.seat != null, "Seated at its desk for the checklist.")
	assert(await Wait.until(self, func(): return pose_of(routine).posed.get("hips_bend", 1.0) < 0.001, 5.0), "Seated, the bend stays at the chest.")
	assert(await touching(routine, "R", 0.03) and await touching(routine, "L", 0.03), "The pen's hand on the sheet, the other holding it.")
	assert(pose_of(routine)._props.has("pen") and pose_of(routine)._props["pen"].visible, "A pen in its hand.")
	feed(lab_run("running", "reviewing", "Committing the change", "commit"))
	assert(await Wait.until(self, func(): return routine.doing == "stamp" and pose_of(routine).taps > 0, 30.0), "Committing: the stamp comes down.")
	assert(pose_of(routine)._props.has("stamp") and pose_of(routine)._props["stamp"].visible, "The stamp in its fist.")
	var card: Node3D = scene.interiors.job_cards["lab"]
	feed(lab_run("completed", "idle", "", "done"))
	assert(await Wait.until(self, func(): return routine.doing == "pin" and routine.moments == before + 1, 30.0), "Done: it pins its job card.")
	assert(card.visible and card.text.begins_with("DONE"), "The card says done (%s)." % card.text)
	assert(await Wait.until(self, func(): return idle(routine), 15.0), "And it goes back to its life.")
	assert(not routine.sheet.visible and routine.monitor_text.text == "", "Nothing left on the desk, the monitor dark.")
	# A run that fails: a moment slumped, and STUCK on the card.
	var failing := lab_run("running", "working", "Editing scripts/flag_screens.py", "write")
	failing["id"] = "run_labfail"
	failing["started_at"] = "2030-01-01T12:05:00+00:00"
	feed(failing)
	assert(await Wait.until(self, func(): return routine.doing == "type", 30.0), "Writing: at the keys.")
	failing = failing.duplicate()
	failing.merge({"status": "failed", "lead_state": "idle", "phase": "failed", "finished_at": "2030-01-01T12:06:00+00:00",
		"detail": "Sample: the checks failed."}, true)
	feed(failing)
	assert(await Wait.until(self, func(): return routine.doing == "slump", 15.0), "Failed: a pause, slumped (%s)." % routine.doing)
	assert(card.text.begins_with("STUCK") and card.stamp.visible, "The card says STUCK in red.")
	assert(await Wait.until(self, func(): return idle(routine), 15.0), "Then it goes on with its life.")

## The signs outside each home and the job cards inside, from the records only.
func signs(interiors) -> void:
	var outside: Node3D = interiors.door_signs
	assert(outside != null and outside.homes.size() == 5, "Every agent's home has its sign by the door, and the Workshop its own.")
	assert(not outside.shown("claude_code")["lantern"] and outside.homes["claude_code"]["name"].text == "WORKSHOP",
		"The Workshop's slate says its name, and it has no lantern.")
	feed({"type": "jobs", "items": [], "live": 0})
	feed({"type": "rounds", "settings": {}, "items": [], "next_at": "", "running": false})
	await frames(5)
	assert(not outside.shown("genesis_cliff_house")["lantern"] and outside.shown("genesis_cliff_house")["glass"] == 0.0, "Idle: the cliff house's signs are dark.")
	assert(outside.shown("genesis_cliff_house")["words"] == "", "And its slate says nothing of work.")
	var job := {"id": "jb_00000001", "agent_id": "genesis", "title": "The ferry times", "state": "running",
		"line": "Looking up the ferry times", "created_at": "2026-10-09T12:00:00+00:00", "runs": [], "private": false}
	feed({"type": "jobs", "items": [job], "live": 1})
	await frames(5)
	assert(outside.shown("genesis_cliff_house")["lantern"] and outside.shown("genesis_cliff_house")["glass"] > 0.0, "Its job running: the lantern lit, the glass warm.")
	assert(outside.shown("genesis_cliff_house")["words"].contains("Looking up the ferry times"), "The slate carries the job's line.")
	assert(not outside.shown("builders_hall")["lantern"], "A home whose agent isn't working stays dark.")
	assert(interiors.job_cards["genesis_cliff_house"].text.begins_with("AT WORK"), "Inside, the job card says it is at work.")
	feed({"type": "jobs", "items": [job.merged({"state": "proposed", "line": "Waiting for your OK"}, true)], "live": 1})
	await frames(5)
	assert(outside.shown("genesis_cliff_house")["waiting"] and outside.shown("genesis_cliff_house")["words"].begins_with("WAITING FOR YOU"), "Waiting for the owner, said outside.")
	assert(interiors.job_cards["genesis_cliff_house"].tab.visible, "And on the card, its amber tab.")
	# The server's one reading of the job (sidecar jobs.py status_of, DECISIONS 231): its own wait is "queued", never
	# "waiting for you"; a wait on the owner says why.
	var queued := {"state": "queued", "why": "Waiting: busy with 2 runs at once", "until": "", "clears": "nothing", "card": ""}
	feed({"type": "jobs", "items": [job.merged({"state": "waiting", "line": "Waiting: busy with 2 runs at once", "status": queued}, true)], "live": 1})
	await frames(5)
	assert(not outside.shown("genesis_cliff_house")["waiting"] and not outside.shown("genesis_cliff_house")["lantern"], "Its own wait: no amber, nothing asked of the owner.")
	assert(interiors.job_cards["genesis_cliff_house"].text.begins_with("QUEUED"), "The card says queued.")
	var review := {"state": "needs_you", "why": "its change waits for your review", "until": "", "clears": "approve or reject it", "card": "apr_00000001"}
	feed({"type": "jobs", "items": [job.merged({"state": "waiting", "line": "Needs you: review its change", "status": review}, true)], "live": 1})
	await frames(5)
	assert(outside.shown("genesis_cliff_house")["waiting"] and outside.shown("genesis_cliff_house")["words"].contains("its change waits for your review"), "Waiting on the owner, and why.")
	# The Lab's line stays inside: outside, only that it is at work.
	var later := lab_run("running", "working", "Editing scripts/flag_screens.py", "write")
	later.merge({"id": "run_labsigns", "started_at": "2030-01-01T13:00:00+00:00"}, true)
	feed(later)
	await frames(5)
	assert(outside.shown("lab")["lantern"] and not outside.shown("lab")["words"].contains("flag_screens"), "The Lab's work is private outside.")
	scene.sidecar.set_state("offline", "test")
	await frames(5)
	assert(not outside.shown("genesis_cliff_house")["lantern"] and not outside.shown("lab")["lantern"], "Offline, every sign goes dark.")
	assert(not interiors.job_cards["genesis_cliff_house"].visible, "And the cards come down.")
	connect_server()
	later.merge({"status": "completed", "lead_state": "idle", "phase": "done", "finished_at": "2030-01-01T13:01:00+00:00"}, true)
	feed(later)
	feed({"type": "jobs", "items": [], "live": 0})
	await frames(5)

## Whether the work pose's `side` fingertip reaches where the work puts it (work_pose.gd posed goal and tip), within
## `metres`, in a few seconds.
func touching(routine, side: String, metres: float) -> bool:
	return await Wait.until(self, func():
		var pose := pose_of(routine)
		if pose == null:
			return false
		var tip: Vector3 = pose.posed.get("tip." + side, Vector3.INF)
		var goal: Vector3 = pose.posed.get("goal." + side, Vector3.INF)
		return tip.is_finite() and goal.is_finite() and tip.distance_to(goal) < metres, 5.0)

func lab_record(findings: Array) -> Dictionary:
	return {"type": "lab", "state": "ready", "sample": true, "detail": "", "project": {}, "screens": [], "dashboards": {},
		"board": {}, "foia": {}, "findings": findings, "intake": [], "changed": [], "refused_drops": [], "run": {}}
