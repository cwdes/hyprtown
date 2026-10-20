extends SceneTree
## Agents coming to find you (DECISIONS 150) in the Nordic world, fed with the Agora server's own message shapes
## (headless, offline):
##   - Genesis, sent home and leaning over its map table on a round, drops both at once for a find "coming" (the
##     2026-10-09 case), walks to you, stops a polite distance away facing you and says its line (over its head and in
##     a toast); the server hears it delivered once you have had it on screen near you; then Genesis goes home again;
##   - a walk too long to make starts again a short way before you, never in your view;
##   - while you are on a page Builder, come to find you, waits near you and the server hears it is waiting; at the
##     pause it says its line;
##   - with nobody to walk, the line is a toast at the next pause, delivered as a toast;
##   - said while you aren't taking it in (the window not focused), it is not delivered but missed: offered once you're
##     back, on the Since you left page with Open, which tells the server you have it;
##   - the presence report says where you are; the agent's page lists its watches with Cancel.
##   godot --headless --path . --script tests/finds_test.gd
const Wait = preload("res://tests/wait.gd")
const Finds = preload("res://scripts/finds.gd")

var finished := false
var scene: Node3D
var ui: CanvasLayer
## The owner touching the world now and then (the server's idea of active, scripts/finds.gd).
var active := true

func _initialize() -> void:
	OS.set_environment("AGORA_PORT", "1")
	run.call_deferred()
	watchdog.call_deferred()

func watchdog() -> void:
	await create_timer(240.0).timeout
	if not finished:
		push_error("Finds test timed out after an assertion.")
		quit(1)

func keep_active() -> void:
	if active and scene != null and is_instance_valid(scene):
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

func find(id: String, walker: String, agent: String, message: String) -> Dictionary:
	return {"id": id, "agent_id": agent, "walker": walker, "message": message, "card": {"kind": "run", "id": "run_1",
		"agent": "builder"}, "urgency": "needs_you", "status": "coming", "how": "", "created_at": "2026-10-08T21:40:00+00:00",
		"delivered_at": "", "source": "watch", "ref": "wat_1", "sample": false}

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
	await genesis_comes()
	await too_far_to_walk()
	await builder_waits_for_a_pause()
	await nobody_walks()
	await missed_while_away()
	await watches_on_the_page()
	finished = true
	scene.queue_free()
	await process_frame
	Wait.done(self, "PASS: Genesis, sent home and on a round, drops both for a find, walks over, stops facing you and says its line, delivered once seen, then goes home; a long way starts again out of view; Builder waits near you while a page is open and says it at the pause; with nobody to walk it is a toast at the pause; unseen it is missed, offered and opened from the list; presence says where you are; the page lists watches with Cancel")

func genesis_comes() -> void:
	var genesis = scene.residents.residents["genesis"]
	# The owner's case (2026-10-09): Genesis sent home, at its map table on a round, while you are at Builder's hall.
	genesis.walker.place(genesis.stand.origin)
	scene.residents.set_companion_mode("home")
	scene.travel(scene.stop_of("builder"))
	feed({"type": "rounds", "running": true, "items": [], "settings": {}})
	var routine = scene.residents.routines["genesis"]
	assert(await Wait.until(self, func(): return routine.working, 30.0), "On its round at the map table.")
	var line := "Builder finished “Entrance stairs”. The change waits for your review."
	feed({"type": "finds", "items": [find("fnd_1", "genesis", "genesis", line)]})
	await frames()
	assert(genesis.state == "find" and not routine.working, "A find outranks going home and the round: it comes now.")
	var player: Node3D = scene.player
	var cuts := watch_cuts(genesis)
	assert(await Wait.until(self, func(): return said("fnd_1"), 100.0), "It arrives and says it.")
	assert(cuts.all(func(cut): return not cut), "It never appears or vanishes in your view.")
	assert(await Wait.until(self, func(): return reported("fnd_1", "delivered"), 8.0), "Delivered once you've had it.")
	assert(sent("find").filter(func(m): return m.get("id") == "fnd_1" and m.get("action") == "delivered")[0]["ack"] == "seen")
	var gap: float = Vector2(player.global_position.x - genesis.body.global_position.x,
		player.global_position.z - genesis.body.global_position.z).length()
	assert(gap > 1.0 and gap < 3.0, "It stops a polite distance away (%.2f m)." % gap)
	var to_you: Vector3 = player.global_position - genesis.body.global_position
	var facing := Vector3(sin(genesis.body.global_rotation.y), 0, cos(genesis.body.global_rotation.y))
	assert(facing.dot(Vector3(to_you.x, 0, to_you.z).normalized()) > 0.5, "It faces you.")
	var said := genesis.body.find_child("ThreadLine", true, false) as Label3D
	assert(said != null and said.text == "Builder finished “Entrance stairs”", "The line shows over its head, short: " + said.text)
	assert(ui.last_toast.contains(line), "And in full in a toast with Open.")
	assert(Finds.over_head("Mason finished “Darker: computer room”: Status: completed Detail: Waiting for your review in Work") \
		== "Mason finished “Darker: computer room”", "An answer-first line's head over it, its title whole.")
	var long_line: String = Finds.over_head("Mason asks whether the office should keep its blinds down after dark when the lights are off")
	assert(long_line.length() <= Finds.OVER_HEAD + 1 and long_line.ends_with("…") and not long_line.contains("  "), long_line)
	assert(sent("find").filter(func(m): return m.get("id") == "fnd_1" and m.get("action") == "delivered")[0]["how"] == "in_person")
	feed({"type": "finds", "items": [find("fnd_1", "genesis", "genesis", line).merged({"status": "delivered"}, true)]})
	feed({"type": "rounds", "running": false, "items": [], "settings": {}})
	assert(await Wait.until(self, func(): return genesis.state == "home", 15.0), "Then it goes home again, as told.")
	# The presence report says where you are (the nearest place) for the server.
	scene.sidecar.send_presence()
	var presence: Dictionary = sent("presence").back()
	assert(presence.has("place") and presence.has("busy"), "Presence says where you are and whether you're busy.")

## Each frame Genesis moves more than a stride is a cut: true when either end of it was in your view.
func watch_cuts(r) -> Array:
	var cuts := []
	var last := [r.body.global_position]
	var each := func():
		if is_instance_valid(r.body) and r.state == "find":
			var now: Vector3 = r.body.global_position
			if now.distance_to(last[0]) > 1.5:
				cuts.append(scene.finds.in_view(last[0]) or scene.finds.in_view(now))
			last[0] = now
	process_frame.connect(each)
	return cuts

func said(id: String) -> bool:
	return scene.finds.handled.has(id)

## A way that would take too long starts again the last stretch before you, out of view, and is walked from there.
func too_far_to_walk() -> void:
	var genesis = scene.residents.residents["genesis"]
	assert(await Wait.until(self, func(): return genesis.state != "find", 15.0))
	scene.travel(scene.stop_of("correspondent"))
	await frames(10)
	scene.finds.reach_seconds = 3.0
	feed({"type": "finds", "items": [find("fnd_4", "genesis", "genesis", "The Mailman's boardwalk is in.")]})
	var cuts := watch_cuts(genesis)
	assert(await Wait.until(self, func(): return said("fnd_4"), 60.0), "It comes the last stretch and says it.")
	assert(scene.finds.handled.get("fnd_4") == "in_person")
	assert(not cuts.is_empty(), "It started again near you.")
	assert(cuts.all(func(cut): return not cut), "Never in your view.")
	scene.finds.reach_seconds = scene.finds.REACH_SECONDS
	assert(await Wait.until(self, func(): return reported("fnd_4", "delivered"), 8.0))

func builder_waits_for_a_pause() -> void:
	scene.travel(scene.stop_of("builder"))
	await frames(10)
	var builder = scene.residents.residents["builder"]
	ui.show_directory(false)
	await frames()
	feed({"type": "finds", "items": [find("fnd_2", "builder", "builder", "The stairs are in.")]})
	assert(await Wait.until(self, func(): return reported("fnd_2", "waiting"), 60.0), "On a page: it waits near you.")
	assert(not reported("fnd_2", "delivered"), "Nothing said while you're busy.")
	assert(builder.state == "find")
	ui.close_panel(false)
	assert(await Wait.until(self, func(): return reported("fnd_2", "delivered"), 10.0), "At the pause it says it.")
	assert(await Wait.until(self, func(): return builder.state != "find", 15.0), "Then it goes back.")

func nobody_walks() -> void:
	ui.show_directory(false)
	await frames()
	feed({"type": "finds", "items": [find("fnd_3", "", "genesis", "It's three o'clock: the ferry times.")]})
	await frames()
	assert(not reported("fnd_3", "delivered"), "With nobody to walk, it waits for a pause.")
	ui.close_panel(false)
	assert(await Wait.until(self, func(): return reported("fnd_3", "delivered"), 8.0), "Then a toast, seen.")
	assert(sent("find").filter(func(m): return m.get("id") == "fnd_3" and m.get("action") == "delivered")[0]["how"] == "toast")

## The window not focused (you are elsewhere, say fixing a headset): the line is shown but you don't get it.
func missed_while_away() -> void:
	scene.finds.focus_override = 0
	var item := find("fnd_5", "", "correspondent", "Alder County sent records (1 file).")
	feed({"type": "finds", "items": [item]})
	assert(await Wait.until(self, func(): return reported("fnd_5", "unseen"), 20.0), "Unseen, it is missed.")
	assert(not reported("fnd_5", "delivered"), "Not delivered.")
	var missed := item.merged({"status": "missed", "how": "toast", "tries": 1}, true)
	feed({"type": "finds", "items": [missed], "missed": [missed]})
	await frames(30)
	assert(not ui.last_toast.begins_with("Missed while you were away"), "Not offered while you're still away.")
	scene.finds.focus_override = 1
	assert(await Wait.until(self, func(): return ui.last_toast.begins_with("Missed while you were away: 1 from Mailman"), 5.0),
		"Offered once you're back.")
	ui.show_since(false)
	await frames()
	var row: Node = ui.content.find_child("Missed_fnd_5", true, false)
	assert(row != null, "The Since you left page lists it.")
	(row.find_child("OpenMissed", true, false) as Button).pressed.emit()
	assert(reported("fnd_5", "opened"), "Opening it tells the server you have it.")
	ui.close_panel(false)
	scene.finds.focus_override = -1

func watches_on_the_page() -> void:
	feed({"type": "watches", "items": [{"id": "wat_9", "agent_id": "genesis", "kind": "run", "ref": "run_1",
		"title": "Entrance stairs", "about": "the stairs", "tell": "find", "status": "watching", "hits": 0}],
		"settings": {}})
	ui.show_contractor("genesis", "profile")
	await frames()
	var row: Node = ui.content.find_child("Watch_wat_9", true, false)
	assert(row != null, "The agent's page lists its watches.")
	(row.find_child("CancelWatch", true, false) as Button).pressed.emit()
	assert(sent("watches").any(func(m): return m.get("action") == "cancel" and m.get("id") == "wat_9"), "Cancel asks the server.")
	ui.close_panel(false)
