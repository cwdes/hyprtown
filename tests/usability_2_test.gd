extends SceneTree
const Levels = preload("res://scripts/charter_levels.gd")  # the file's levels as the modes the server sends
## Usability round 2 (docs/research/usability.md, DECISIONS 118), in the Nordic world, fed with the Agora server's own
## message shapes (headless, offline):
##   - "What can I ask you?" (thesis move 5, scripts/asks.gd): plain lines from the charter's grants only, "asks you
##     first" where the grant waits; the door plaques by zone (a word at notice, the list at read, unknown offline); the
##     chips beside the E prompt and what they do; the spoken answer to "<name>, what can you do?" without a model;
##   - getting around (finding 6): "take me to …" by voice, Go there on the directory and the page, the walk eased
##     free when stuck with a toast that says the ways out, the "?" sheet's Getting started and map;
##   - the work in 3D (finding 7): the hall's work board from run events only, its title as tall as a nameplate's name;
##   - breakpoint delivery (move 7): news that can wait and Genesis' lines held while a page is open, let out at the pause;
##     approvals never wait; sitting with no screen in use holds nothing (DECISIONS 257);
##   - the work order (move 2): what Builder understood, will and won't do, and where it asks you, from the charter;
##   - the conversation readable offline (fix 14), "Open the chat" after a spoken reply and Genesis behind you not
##     "in front" (fix 20), and Genesis saying where a newcomer moved in (fix 7).
##   godot --headless --path . --script tests/usability_2_test.gd
const Asks = preload("res://scripts/asks.gd")
const Proximity = preload("res://scripts/proximity.gd")
const Nameplate = preload("res://scripts/nameplate.gd")
const WorkBoard = preload("res://scripts/nordic/interiors/work_board.gd")
const Wait = preload("res://tests/wait.gd")

var finished := false
var scene: Node3D
var ui: CanvasLayer
var policy: Dictionary

func _initialize() -> void:
	OS.set_environment("AGORA_PORT", "1")
	run.call_deferred()
	watchdog.call_deferred()

func watchdog() -> void:
	await create_timer(90.0).timeout
	if not finished:
		push_error("Usability 2 test timed out after an assertion.")
		quit(1)

func feed(message: Dictionary) -> void:
	scene.sidecar.handle(JSON.stringify(message))

func frames(count: int = 3) -> void:
	for i in count:
		await process_frame

func labels_in(control: Node) -> Array:
	var texts := control.find_children("*", "Label", true, false).map(func(label): return label.text)
	texts.append_array(control.find_children("*", "RichTextLabel", true, false).map(func(label): return label.get_parsed_text()))
	return texts

func text_of(control: Node) -> String:
	return " ".join(labels_in(control))

func run() -> void:
	root.content_scale_size = Vector2i.ZERO
	root.size = Vector2i(1440, 900)
	assert(ResourceLoader.exists("res://scenes/nordic_environment.scn"), "Bake the Nordic world first.")
	scene = load("res://scenes/nordic.tscn").instantiate()
	root.add_child(scene)
	await frames()
	scene.residents.still = true
	scene.sidecar.set_process(false)
	ui = scene.ui
	await asks_offline()
	connect_charter()
	await frames()
	asks()
	await plaques()
	await chips()
	await voice()
	await go_there()
	await travel_in_reach()
	await stuck()
	await sheet()
	await work_board()
	await work_order()
	await breakpoints()
	await offline_chat()
	finished = true
	scene.queue_free()
	await process_frame
	Wait.done(self, "PASS: what each can do from its grants (plaques by zone, prompt chips, the spoken answer, unknown offline); take me to, Go there, eased free when stuck, Getting started and the map; the hall's work board from run events; the work order; news held for a pause; the conversation readable offline; Open the chat after a spoken reply; Genesis behind you isn't in front")

func connect_charter() -> void:
	policy = JSON.parse_string(FileAccess.get_file_as_string("res://data/charter.json"))
	var records: Array = []
	for record in scene.seed["contractors"]:
		if not policy["grants"].has(record["id"]):
			continue  # not in the charter: the server leaves it out too
		records.append({"id": record["id"], "name": record["name"], "role": record["role"], "description": record["description"],
			"accent": record["accent"], "home_place_id": record["home_place_id"], "origin": "seed", "style": record["style"],
			"slot": -1, "created_by": null, "approved_at": null, "grants": Levels.modes(policy["grants"][record["id"]], policy["capabilities"])})
	feed({"type": "ready", "live": false, "model": "offline-test", "contractors": records.map(func(r): return r["id"])})
	feed({"type": "charter", "capabilities": policy["capabilities"], "delegation": policy["delegation"], "contractors": records})
	feed({"type": "approvals", "pending": 0, "items": []})

# ---- move 5: what can I ask you? ---------------------------------------------------------------------------------------

## Before the charter arrives nothing is listed: unknown, not "nothing".
func asks_offline() -> void:
	var sidecar: Node = scene.sidecar
	assert(not Asks.known(sidecar, "builder") and Asks.can_do(sidecar, "builder").is_empty())
	assert(Asks.answer(sidecar, "builder", "Builder").contains("isn't running"), "Offline, it says it can't say.")
	var asked: Node = scene.agent_asks
	assert(asked != null and scene.find_child("DoorPlaques", true, false) == null, "No object by the door any more.")
	for id in ["builder", "correspondent", "genesis"]:
		assert(scene.bodies[id].nameplate != null, "Each agent's own nameplate carries it.")
	assert(asked.state_word("builder") == "unknown", "Offline the state is unknown, never free.")
	assert(asked.can_do_text("builder").contains("helper program is running"))

func asks() -> void:
	var sidecar: Node = scene.sidecar
	var builder := Asks.can_do(sidecar, "builder")
	assert(builder[0] == "Change how your world looks and works", "world.change is 'tell' in the charter (DECISIONS 168).")
	assert(builder.has("Remember things you tell it"))
	assert(builder.size() == (policy["grants"]["builder"] as Dictionary).size(), "One line per grant, nothing more.")
	var mailman := Asks.can_do(sidecar, "correspondent")
	assert(mailman.has("Archive mail out of your inbox (it stays in All Mail)"))
	assert(mailman.has("Leave mailing lists for you (asks you first)"), str(mailman))
	assert(not " ".join(mailman).contains("mail.read"), "Never a capability id.")
	# owner.watch (DECISIONS 150, granted to Builder in the charter) comes before memory.notebook in Asks.ORDER.
	assert(Asks.suggestions(sidecar, "builder") == [["What can you do?", true], ["Build …", false], ["Let me know when…", false]], str(Asks.suggestions(sidecar, "builder")))
	assert(Asks.suggestions(sidecar, "genesis")[1] == ["Anything important in my mail?", true])
	for said in ["Builder, what can you do?", "what can I ask you", "So what else can you do", "How can you help?"]:
		assert(Asks.asks_what(said), "A question about what it can do: " + said)
	for said in ["Builder, make the lamps warmer", "what's new in my mail?"]:
		assert(not Asks.asks_what(said), "Not a question about what it can do: " + said)
	var answer := Asks.answer(sidecar, "builder", "Mason")
	assert(answer.begins_with("I'm the Mason. I can change how your world looks and works") and answer.contains("charter"), answer)

func plaques() -> void:
	var asked: Node = scene.agent_asks
	var body: Node3D = scene.bodies["builder"]
	var plate = body.nameplate
	var toward: Vector3 = body.global_basis.z
	scene.player.teleport_to(body.global_position + toward * 40.0, body.global_position)
	asked.clock = 0.0
	await frames()
	assert(asked.words("builder") == "Mason", "From across the water only the name: %s" % asked.words("builder"))
	scene.player.teleport_to(body.global_position + toward * 9.0, body.global_position)
	asked.clock = 0.0
	await frames()
	assert(asked.words("builder") == "Mason · free", "Walking up: its name and one word: %s" % asked.words("builder"))
	# Near but looking away: no card.
	scene.player.teleport_to(body.global_position + toward * 1.8, body.global_position + toward * 4.0)
	asked.clock = 0.0
	await frames()
	assert(asked.words("builder") == "Mason · free" and not plate.ask_shown, "Near, back turned: no card.")
	scene.player.teleport_to(body.global_position + toward * 1.8, body.global_position)
	asked.clock = 0.0
	await frames()
	var words: String = asked.words("builder")
	assert(plate.ask_shown and words.contains("Can do") and words.contains("· Change how your world looks and works")
		and words.contains("say “Mason, what can you do?”"), "Near and facing: what it can do and how to ask.")
	feed({"type": "run", "id": "run_p", "contractor_id": "builder", "title": "Lamps", "source": "task", "status": "running",
		"lead_state": "needs_you", "started_at": "2026-10-08T10:00:00+00:00", "helpers": [], "artifacts": []})
	assert(asked.state_word("builder") == "needs you", "The state word comes from the run.")
	feed({"type": "run", "id": "run_p", "contractor_id": "builder", "title": "Lamps", "source": "task", "status": "completed",
		"lead_state": "idle", "started_at": "2026-10-08T10:00:00+00:00", "finished_at": "2026-10-08T10:05:00+00:00", "helpers": [], "artifacts": []})
	assert(asked.state_word("builder") == "free")
	# A running job is work too (13 October: the nameplate said "free" while the job card said AT WORK).
	feed({"type": "jobs", "live": 1, "items": [{"id": "jb_1", "agent_id": "builder", "title": "Lamps", "state": "running",
		"created_at": "2026-10-13T10:00:00+00:00"}]})
	assert(asked.state_word("builder") == "at work", "A running job: at work, as its job card says.")
	feed({"type": "jobs", "live": 0, "items": []})
	scene.player.teleport_to(body.global_position + toward * 40.0, body.global_position)
	asked.clock = 0.0
	await frames()
	assert(not plate.ask_shown and asked.words("builder") == "Mason")

func chips() -> void:
	# Two metres in front of Builder, facing it.
	var builder: Node3D = scene.bodies["builder"]
	scene.player.teleport_to(builder.global_position + builder.global_basis.z * 2.0, builder.global_position)
	await frames(4)
	ui.hud.update_prompt()
	assert(ui.hud.prompt_label.text == "Talk to Mason", "prompt: %s, Builder %.1f m away" % [ui.hud.prompt_label.text, scene.player.global_position.distance_to(scene.bodies["builder"].global_position)])
	var chips = ui.hud.asks_chips
	assert(chips.words() == PackedStringArray(["What can you do?", "Build …", "Let me know when…"]), "Builder's chips from its grants: %s" % [chips.words()])
	# A chip that would write puts it in the chat to finish; nothing is sent.
	(ui.hud.prompt.find_child("Ask1", true, false) as Button).pressed.emit()
	await frames()
	assert(ui.current_view == "contractor" and ui.chat.contractor == "builder" and ui.chat_input.text == "Build ", "Build … waits in the composer.")
	ui.chat.drafts.erase("builder")
	ui.chat_input.text = ""
	ui.close_panel(false)
	await frames()
	# Facing something that isn't a contractor: no chips.
	chips.update("")
	assert(chips.words().is_empty())

func voice() -> void:
	var voice: Node = scene.voice
	# "Take me to …": the world travels there, whoever was addressed; nothing goes to a model.
	for case in [["take me to the Mailman", "Mailman"], ["Genesis, take me home", "Home"], ["Could you take me to the Mason's hall please", "Mason"], ["take me to Builder", "Mason"],
			["go to the post", "Mailman"], ["Builder, make the lamps warmer", ""], ["tell me how to go to Builder", ""]]:
		var stop: int = scene.stop_named(case[0])
		assert((scene.travel_stops()[stop]["label"] if stop >= 0 else "") == case[1], "%s → %s (got %d)" % [case[0], case[1], stop])
	voice.utterance = "u1"
	voice.phase = "hearing"
	voice.on_heard({"id": "u1", "text": "take me to the Mailman", "to": null})
	await frames()
	assert(scene.player.global_position.distance_to(scene.landing(scene.destinations[3])) < 1.5, "Taken to the Post.")
	assert(voice.phase == "note" and voice.note == "Going to Mailman.")
	# "What can you do?" is answered from the grants, without a model.
	voice.heard = {"text": "Mailman, what can you do?", "to": "correspondent", "how": "named"}
	voice.phase = "confirming"
	voice.in_composer = false
	voice.send_heard()
	assert(voice.phase == "note" and voice.note.begins_with("Mailman: I'm Mailman. I can sort your new mail"), voice.note)
	assert(voice.reply.is_empty() or str(voice.reply.get("request_id", "")).begins_with("narrate-"), "Nothing was said to a model.")
	voice.phase = "idle"
	voice.note = ""
	# After a spoken reply ends by itself: the whole reply is in the chat, one click away.
	voice.reply = {"request_id": "r1", "contractor_id": "correspondent", "answering": false, "speak": true,
		"waiting_speech": false, "words": "One important email.", "volume": 1.0, "said": "Anything important?"}
	voice.refresh()
	voice.reply = {}
	voice.refresh()
	assert(voice.phase == "after" and voice.view()["text"] == "Mailman's whole reply is in the chat" and voice.bar.open_chat.visible)
	voice.open_reply_chat()
	await frames()
	assert(ui.current_view == "contractor" and ui.chat.contractor == "correspondent" and voice.phase == "idle")
	ui.close_panel(false)
	await frames()
	# Genesis walking with you, behind you: turning round to face it doesn't make it "the one in front of you".
	var genesis: Node3D = scene.bodies["genesis"]
	scene.residents.still = false
	scene.residents.set_companion_mode("follow")
	await frames(2)
	var away: Vector3 = genesis.global_position + (scene.player.global_position - genesis.global_position).normalized() * 2.5
	away.y = scene.player.global_position.y
	scene.player.teleport_to(away, genesis.global_position)
	await frames()
	if scene.residents.is_following("genesis"):
		assert(voice.facing_contractor() != "genesis", "Genesis behind you hears 'facing' only up close.")
	scene.residents.still = true

func go_there() -> void:
	ui.show_directory()
	ui.finish_transitions()
	await frames()
	var go := ui.content.find_child("GoThere_builder", true, false) as Button
	assert(go != null and go.get_parent().find_child("Open_builder", false, false) != null, "Go there beside Builder's row, not inside it.")
	assert(ui.content.find_child("GoThere_genesis", true, false) == null or not scene.residents.is_following("genesis"))
	go.pressed.emit()
	ui.finish_transitions()
	await frames()
	assert(not ui.modal.visible)
	var builder: Node3D = scene.bodies["builder"]
	assert(scene.player.global_position.distance_to(builder.global_position) < scene.INTERACT_RANGE, "Go there travels to Builder.")
	ui.show_contractor("correspondent")
	ui.finish_transitions()
	await frames()
	assert(ui.shell.header_actions().find_child("GoThere_correspondent", true, false) != null, "Go there on its page, by its name.")
	ui.close_panel(false)
	await frames()

## Travelling to someone lands within E's reach of them, facing them, wherever they are at home: at their Stand or at
## any of their beats (DECISIONS 118's note: the Nordic arrivals stand 5.8 to 6.8 m from the Stands, so "Talk to
## Builder" didn't show on arrival). Genesis walking with you arrives with you, within reach too.
func travel_in_reach() -> void:
	var residents: Node = scene.residents
	var player: CharacterBody3D = scene.player
	# Landings come from the walkable floor the world refines a second or so after it opens (scripts/nordic/navigation.gd):
	# wait for it, as anyone travelling in the game finds it. Before, this ran on the first, coarse floor or on the
	# refined one by timing, and on the refined one arriving at the Analyst offered her chair (the flaky "Talk to Analyst").
	var region: Node = scene.get_node("Environment/Navigation")
	assert(await Wait.until(self, func(): return region.has_meta("refined"), 30.0), "The walkable floor is refined at load.")
	await frames(3)
	var stops: Array = scene.travel_stops()
	var checked := 0
	for index in stops.size():
		var who := str(stops[index]["contractor"])
		if who == "":
			continue
		var r = residents.residents[who]
		var was: Transform3D = r.body.global_transform
		var state: String = r.state
		for spot: Transform3D in r.spots:
			# Put it at this spot of its home, standing there.
			r.ticket += 1
			r.walker.place(spot.origin, spot.basis.get_euler().y)
			residents.pause(r, 999.0)
			await frames(2)
			var at: Vector3 = r.body.global_position
			scene.travel(index)
			await frames(2)
			var gap := Vector2(player.global_position.x - at.x, player.global_position.z - at.z).length()
			assert(gap < scene.INTERACT_RANGE - 0.3, "Travel to %s at %s lands %.2f m from it, beyond E's reach." % [who, spot.origin, gap])
			var ahead := -player.global_basis.z
			var toward := Vector3(at.x - player.global_position.x, 0, at.z - player.global_position.z).normalized()
			assert(Vector2(ahead.x, ahead.z).normalized().dot(Vector2(toward.x, toward.z)) > 0.97, "Arriving at %s, you face it." % who)
			assert(absf(player.global_position.y - at.y) < 1.2, "Landed on its floor, not above or below it (%s)." % who)
			if spot == r.spots[0]:
				assert(str(scene.nearest_interaction().get("prompt", "")) == "Talk to " + str(stops[index]["label"]),
					"Talk to %s shows on arrival, not %s." % [stops[index]["label"], scene.nearest_interaction().get("prompt", "")])
				# Turned a few degrees either way, as anyone arriving does, still them: the Analyst's chair stands at the
				# edge of what you face as you land, a step nearer than she is, and once offered itself instead.
				for degrees: float in [-4.0, 4.0]:
					player.rotate_y(deg_to_rad(degrees))
					assert(str(scene.nearest_interaction().get("prompt", "")) == "Talk to " + str(stops[index]["label"]),
						"Turned %d°, Talk to %s, not %s." % [degrees, stops[index]["label"], scene.nearest_interaction().get("prompt", "")])
					player.rotate_y(deg_to_rad(-degrees))
			checked += 1
		r.ticket += 1
		r.walker.place(was.origin, was.basis.get_euler().y)
		r.state = state
		if state == "follow":
			residents.start_following(r, false)
	assert(checked >= 3 + 3 + 4, "Every resident at its Stand and each of its beats.")
	# Walking with you, Genesis comes too: within reach as you land.
	var genesis = residents.companion()
	residents.start_following(genesis, false)
	scene.travel(scene.stop_of("genesis"))
	await frames(2)
	assert(player.global_position.distance_to(genesis.body.global_position) < scene.INTERACT_RANGE, "Genesis arrives with you.")
	scene.teleport(0)
	await frames()

func stuck() -> void:
	var player: CharacterBody3D = scene.player
	var toasts := []
	var said := func(text: String, _a = "", _b = Callable(), _c = 0.0, _d = ""): toasts.append(text)
	var nudged := []
	player.stuck.connect(func(freed: bool): nudged.append(freed))
	# Asking to walk and getting nowhere for a second and a half counts as stuck; less does not.
	var here: Vector3 = player.global_position
	for i in 60:
		player.watch_stuck(1.0 / 60.0, Vector3(0, 0, -1), player.global_position)
	assert(nudged.is_empty(), "A second isn't stuck.")
	for i in 40:
		player.watch_stuck(1.0 / 60.0, Vector3(0, 0, -1), player.global_position)
	assert(nudged.size() == 1, "Stuck after a second and a half.")
	assert(ui.last_toast.contains("travel to anyone on the bar") and ui.last_toast.contains("? has a map"), ui.last_toast)
	# Moving at pace isn't stuck.
	player.stuck_for = 0.0
	for i in 120:
		player.watch_stuck(1.0 / 60.0, Vector3(0, 0, -1), player.global_position - Vector3(0, 0, -0.08))
	assert(nudged.size() == 1)
	# Out in the open the body finds a way aside, never into the deep sea.
	assert(player.unstick(Vector3(0, 0, -1)) and player._nudge_left > 0.0)
	var way: Vector3 = player._nudge
	# The player's own sea level is NAN (no wading limit, scripts/behaviors/sea_respawn.gd): the sea is known there.
	var sea: Node = scene.behaviors.get_node("SeaRespawn")
	assert(player._floor_below(way * player.NUDGE) >= sea.sea_level - sea.wade)
	player.teleport_to(here, here + Vector3(0, 0, -5))
	assert(player._nudge_left == 0.0)
	# A second stuck so soon says nothing more (the body is still eased free).
	var before: String = ui.last_toast
	ui.last_toast = ""
	scene.on_stuck(true)
	assert(ui.last_toast == "", "One toast per while.")
	ui.last_toast = before

func sheet() -> void:
	ui.show_controls()
	ui.finish_transitions()
	await frames()
	var start: Node = ui.content.find_child("GettingStarted", true, false)
	assert(start != null and start.get_index() == 0, "Getting started comes first.")
	for name in ["TryWhatsNew", "TryMail", "TryBuilder", "TryWhoCan"]:
		assert(start.find_child(name, true, false) is Button, "Getting started offers " + name)
	assert(text_of(ui.content).contains("Display"), "The settings are under Display.")
	var map: Control = start.find_child("Map", true, false)
	assert(map != null and map.stops.size() == scene.travel_stops().size(), "A dot for each stop on the bar.")
	for entry in map.stops:
		var at: Vector2 = map.to_map(entry["at"])
		assert(Rect2(Vector2.ZERO, map.size).has_point(at), "Every dot on the map.")
	(map.find_child("Stop3", false, false) as Button).pressed.emit()
	ui.finish_transitions()
	await frames()
	assert(not ui.modal.visible and scene.player.global_position.distance_to(scene.landing(scene.destinations[3])) < 1.5, "A dot travels there.")

func work_board() -> void:
	var board: Node3D = scene.interiors.work_board
	assert(board != null)
	assert(WorkBoard.TITLE_EM == Nameplate.NAME_EM, "The title is as tall as Builder's name.")
	feed({"type": "run", "id": "run_w", "contractor_id": "builder", "title": "Warmer lamps.", "source": "task", "status": "running",
		"lead_state": "overseeing", "started_at": "2026-10-08T11:00:00+00:00", "artifacts": [],
		"helpers": [{"id": "h1", "role": "surveyor", "label": "Surveyor", "state": "working", "bench": 0, "detail": ""},
			{"id": "h2", "role": "scribe", "label": "Scribe", "state": "thinking", "bench": 1, "detail": ""},
			{"id": "h3", "role": "glazier", "label": "Glazier", "state": "gone", "bench": 2, "detail": ""}]})
	assert(board.text.begins_with("MASON · AT WORK\nWarmer lamps\nSurveyor · working\nScribe · thinking"), board.text)
	assert(not board.text.contains("Glazier"), "A gone helper isn't on the board.")
	assert(board.lit)
	# From the arrival the title reads at least as large as the floor nameplates are drawn.
	var arrival: Vector3 = scene.destinations[2].get_node("Arrival").global_position + Vector3(0, 1.7, 0)
	var distance: float = arrival.distance_to(board.global_position)
	assert(distance < 20.0, "The board hangs within sight of where you arrive (%.1f m)." % distance)
	feed({"type": "run", "id": "run_w", "contractor_id": "builder", "title": "Warmer lamps.", "source": "task", "status": "completed",
		"lead_state": "idle", "started_at": "2026-10-08T11:00:00+00:00", "finished_at": "2026-10-08T11:09:00+00:00", "artifacts": [], "helpers": []})
	assert(board.text.begins_with("MASON · NO WORK UNDER WAY\nWarmer lamps\nlast run completed") and not board.lit, board.text)
	feed({"type": "approvals", "pending": 1, "items": [{"id": "apr_o", "kind": "task.start", "requested_by": "builder", "status": "pending",
		"requested_at": "2026-10-08T12:00:00+00:00", "summary": "Start work: Sunday hours",
		"payload": {"title": "Sunday hours", "brief": "Say we close at 6 on Sundays.", "budget_usd": 1.0}}]})
	assert(board.text.begins_with("WORK ORDER WAITING FOR YOU\nSunday hours\nat most $1.00") and board.lit, board.text)
	feed({"type": "builder", "engine": "claude_code", "cli": {"state": "ready", "plan": "max"}, "caps": {"max_turns": 80, "max_minutes": 45, "daily_runs": 6}, "runs_today": 2})
	assert(board.text.contains("your Claude plan · task 3 of 6 today") and not board.text.contains("$"), board.text)
	feed({"type": "builder", "engine": "api"})
	feed({"type": "run", "id": "run_s", "contractor_id": "builder", "title": "Sample", "source": "sample", "status": "running",
		"lead_state": "overseeing", "started_at": "2026-10-08T12:01:00+00:00", "artifacts": [], "helpers": []})
	assert(board.text.contains("SAMPLE RUN, SCRIPTED: NOTHING CHANGES"), "The sample says it is one.")
	scene.sidecar.set_state("offline", "")
	assert(board.text.begins_with("OFFLINE · AS LAST KNOWN") and not board.lit, "Offline: as last known, never lit.")
	scene.sidecar.set_state("ready", "")
	feed({"type": "run", "id": "run_s", "contractor_id": "builder", "title": "Sample", "source": "sample", "status": "completed",
		"lead_state": "idle", "started_at": "2026-10-08T12:01:00+00:00", "finished_at": "2026-10-08T12:02:00+00:00", "artifacts": [], "helpers": []})

func work_order() -> void:
	ui.show_approvals()
	ui.finish_transitions()
	await frames()
	var card: Node = ui.content.find_child("Approval_apr_o", true, false)
	assert(card != null)
	for part in ["WhatItUnderstood", "WillDo", "WhatItWont", "PlainLimits", "WhereItAsks", "AsksYou"]:
		assert(card.find_child(part, true, false) != null, "The work order has " + part)
	var asks := text_of(card.find_child("AsksYou", true, false))
	assert(asks.contains("asks Genesis") and asks.contains("decide whether to apply it") and asks.contains("GitHub asks you again"),
		"Where it asks, from Builder's grants (genesis.ask, github.publish): " + asks)
	assert(text_of(card).contains("Say we close at 6 on Sundays.") and text_of(card).contains("Costs at most $1.00"))
	ui.close_panel(false)
	feed({"type": "approvals", "pending": 0, "items": []})
	await frames()

func breakpoints() -> void:
	var points: Node = scene.breakpoints
	await Wait.until(self, func(): return points.held.is_empty(), 5.0)
	# A page is open: news that can wait waits.
	ui.show_contractor("genesis")
	ui.finish_transitions()
	await frames()
	assert(points.busy_reason() == "page")
	ui.last_toast = ""
	points.toast("A newcomer moved in")
	await frames()
	assert(ui.last_toast == "" and points.held.size() == 1, "News that can wait waits while a page is open.")
	# Genesis' lines wait as well, and don't go stale meanwhile.
	assert(scene.notices.held(), "Genesis' lines wait while a page is open.")
	# An approval never waits.
	feed({"type": "approvals", "pending": 1, "items": [{"id": "apr_n", "kind": "contractor.create", "requested_by": "genesis", "status": "pending",
		"requested_at": "2026-10-08T12:00:00+00:00", "summary": "Create Coach", "payload": {}}]})
	await frames()
	assert(ui.last_toast.contains("asking for your approval"), "Approvals come at once: " + ui.last_toast)
	ui.last_toast = ""
	ui.close_panel(false)
	assert(await Wait.until(self, func(): return ui.last_toast.contains("A newcomer moved in"), 4.0), "Closing the page lets it out.")
	assert(points.last_reached == "closed a page" and points.held.is_empty())
	assert(not scene.notices.held(), "At the pause Genesis' lines go on.")
	# Sitting with no screen in use isn't the middle of something on its own (DECISIONS 257): news comes at once.
	var seat: Node3D = null
	for each in scene.seating.seats:
		if is_instance_valid(each):
			seat = each
			break
	scene.seating.sit_now(seat)
	await frames()
	assert(points.busy_reason() == "", "Seated is not busy: " + points.busy_reason())
	ui.last_toast = ""
	points.toast("Something that can wait")
	await frames()
	assert(ui.last_toast == "Something that can wait", "Seated, it shows now.")
	scene.seating.stand(true)
	await frames()
	feed({"type": "approvals", "pending": 0, "items": []})

func offline_chat() -> void:
	ui.show_contractor("builder")
	await frames()
	feed({"type": "history", "contractor_id": "builder", "messages": [{"role": "user", "text": "Make the lamps warmer."},
		{"role": "assistant", "text": "I can do that once you approve a task."}], "notes": [], "busy": false})
	await frames()
	ui.close_panel(false)
	scene.sidecar.set_state("offline", "")
	await frames()
	ui.show_contractor("builder")
	ui.finish_transitions()
	await frames()
	var chat = ui.chat
	assert(chat.showing_last_known and text_of(chat.log).contains("I can do that once you approve a task."), "Offline, the last conversation reads.")
	assert(chat.log.modulate.a < 1.0, "Greyed.")
	assert(not chat.input.editable, "Nothing can be sent.")
	assert(chat.caption.text.begins_with("Offline: you can read this, not send."), chat.caption.text)
	ui.close_panel(false)
	scene.sidecar.set_state("ready", "")
	await frames()
