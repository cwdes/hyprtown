extends SceneTree
## A merged change loads into the running game by itself, in place (scripts/updates.gd): once the run's merged world
## is baked and nobody is typing, the world goes and comes back in one frame around the player, in the same process,
## with the same connection, the same page open and every changed script it runs recompiled.
##   godot --headless --path . --script tests/reload_test.gd
## It writes throwaway scripts under scripts/nordic/ (a merged world module the game has loaded, one that preloads it,
## and one that does not compile) and removes them again. A failed check prints "FAIL:" and exits 1. Then a second
## merged change, merged before the world saw it, loads with its rebaked scene (newer on disk than the one running).
const Wait = preload("res://tests/wait.gd")
const Updates = preload("res://scripts/updates.gd")
const PROBE := "res://scripts/nordic/reload_test_probe.gd"
const USER := "res://scripts/nordic/reload_test_user.gd"
const BROKEN := "res://scripts/nordic/reload_test_broken.gd"
const NOTE := "## Written by tests/reload_test.gd, which removes it again; safe to delete.\n"

var failures := 0

func _initialize() -> void:
	OS.set_environment("AGORA_PORT", "1")  # never talk to a real Agora server from a test
	create_timer(240.0).timeout.connect(func():
		check(false, "the reload test timed out")
		finish())
	run.call_deferred()

func check(condition: bool, message: String) -> void:
	if not condition:
		failures += 1
		printerr("FAIL: " + message)

func finish() -> void:
	for path in [PROBE, USER, BROKEN]:
		DirAccess.remove_absolute(ProjectSettings.globalize_path(path))
	if failures == 0:
		print("PASS: a merged, baked change loads by itself once typing stops, in place: same process and connection, the changed script and the one preloading it recompiled, the player, Genesis, the open page and drafts kept; one that doesn't compile never loads")
	quit(1 if failures > 0 else 0)

func write(path: String, text: String) -> void:
	var file := FileAccess.open(path, FileAccess.WRITE)
	file.store_string(text)
	file.close()

func probe_source(version: int) -> String:
	return "extends RefCounted\n%sconst WORD := \"v%d\"\n\nstatic func version() -> String:\n\treturn \"version %d\"\n" % [NOTE, version, version]

func seconds(time: float) -> void:
	await create_timer(time).timeout

## Waits for `condition`, at most `limit` seconds.
func until(condition: Callable, limit: float) -> bool:
	var end := Time.get_ticks_msec() + int(limit * 1000.0)
	while not condition.call():
		if Time.get_ticks_msec() > end:
			return false
		await process_frame
	return true

func run() -> void:
	for path in [PROBE, USER, BROKEN]:
		DirAccess.remove_absolute(ProjectSettings.globalize_path(path))
	# A world module the running game has loaded, and a script that preloads it and uses its constant.
	write(PROBE, probe_source(1))
	write(USER, "extends RefCounted\n%sconst Probe = preload(\"%s\")\n\nstatic func word() -> String:\n\treturn Probe.WORD\n" % [NOTE, PROBE])
	var probe_script: GDScript = load(PROBE)
	var user_script: GDScript = load(USER)
	check(probe_script.version() == "version 1" and user_script.word() == "v1", "the throwaway scripts load")

	change_scene_to_file("res://scenes/nordic.tscn")
	var opened := await until(func(): return current_scene != null and current_scene.get("updates") != null, 60.0)
	check(opened, "the world opens")
	if not opened:
		finish()
		return
	var first: Node3D = current_scene
	var first_id := first.get_instance_id()
	var process_id := OS.get_process_id()
	var connection: Node = first.sidecar
	check(first.updates.active(), "the world loads merged changes (it used to wait for the next start)")
	check(first.updates.environment_path == "res://scenes/nordic_environment.scn", "it watches the world's baked scene")
	first.couriers.done["approval:apr_seen"] = "opened"
	first.teleport(2)
	for frame in 10:
		await process_frame
	var stood: Vector3 = first.player.global_position
	first.player.rotation.y = 1.2
	first.player.camera.rotation.x = -0.3
	first.residents.set_companion_mode("stay")
	var genesis: Vector3 = first.bodies["genesis"].global_position
	first.ui.chat.drafts["genesis"] = "a draft kept across the load"
	first.notices.started["run_old"] = true
	# What happened while the world was away: kept for its page across the load, and not said again.
	first.away.on_digest({"type": "since", "since": "2026-09-30T08:00:00+00:00", "until": "2026-09-30T09:00:00+00:00",
		"items": [], "waiting": 0, "spend": {}, "gaps": [{"from": "2026-09-30T08:10:00+00:00", "to": "2026-09-30T08:50:00+00:00", "kind": "stopped"}]})
	first.ui.show_contractor("builder", "work")
	first.ui.finish_transitions()
	# You haven't touched it for 25 minutes (away while the Mason's change loads): that carries over too.
	first.sidecar.last_input_msec = Time.get_ticks_msec() - 1500000

	# Builder's task: reviewed, merged (its world being baked), then baked. Only then may it load.
	var task := {"type": "run", "id": "run_r1", "contractor_id": "builder", "title": "Warmer lamps", "source": "task",
		"status": "completed", "lead_state": "idle", "lead_detail": "", "started_at": "2026-09-30T10:00:00+00:00", "seq": 20,
		"note": "", "helpers": [], "artifacts": [], "review": {"stat": {"files": [PROBE.trim_prefix("res://")]}}}
	first.sidecar.handle(JSON.stringify(task))
	write(PROBE, probe_source(2))
	task["merge"] = {"status": "merged", "into": "main", "sha": "abc", "baking": true, "detail": "Merged into main. Building the world with it…"}
	first.sidecar.handle(JSON.stringify(task))
	check(first.updates.card_state(task) == "building", "merged but not baked: nothing to load yet")
	# Typing holds the load back, and offers to load now.
	var field := LineEdit.new()
	first.ui.root.add_child(field)
	field.grab_focus()
	task["merge"] = {"status": "merged", "into": "main", "sha": "abc", "baking": false, "baked": true, "detail": "Merged into main. Your world can load it now."}
	first.sidecar.handle(JSON.stringify(task))
	check(first.updates.card_state(task) == "waiting", "merged and baked: it waits to load")
	await seconds(Updates.SETTLE + Updates.CUE + 0.6)
	check(is_instance_valid(first) and current_scene == first, "the world waits while someone types")
	check(first.ui.last_toast.contains("when you're done typing"), "and offers to load now: " + first.ui.last_toast)
	field.release_focus()
	field.queue_free()

	# Nobody typing: the change loads by itself.
	var loaded := await until(func(): return current_scene != null and current_scene.get_instance_id() != first_id, 10.0)
	check(loaded, "the change loaded by itself")
	if not loaded:
		finish()
		return
	var second: Node3D = current_scene
	for frame in Updates.WATCH_FRAMES + 5:
		await process_frame
	check(OS.get_process_id() == process_id, "the same process: nothing restarted")
	check(root.get_node_or_null(Updates.DRIVER) == null, "the driver stepped aside")
	check(second.get_node("Environment/Places").get_child_count() > 0, "the world came back with its places")
	check(ResourceLoader.get_cached_ref(PROBE) == probe_script and probe_script.version() == "version 2",
		"the loaded script itself runs the new code (every preload of it too)")
	check(user_script.word() == "v2", "a script preloading it was recompiled with its new constant")
	check(second.scene_file_path == "res://scenes/nordic.tscn", "it is the same world")
	var at: Vector3 = second.player.global_position
	check(Vector2(at.x, at.z).distance_to(Vector2(stood.x, stood.z)) < 0.1, "the player stays where they stood: %s, %s" % [stood, at])
	check(absf(second.player.rotation.y - 1.2) < 0.01 and absf(second.player.camera.rotation.x + 0.3) < 0.01, "and looks the same way")
	check(second.sidecar == connection and is_instance_valid(connection), "the connection to the Hyprtown server lives on")
	check(second.residents.companion_mode == "stay", "Genesis keeps its mode")
	var genesis_now: Vector3 = second.bodies["genesis"].global_position
	check(Vector2(genesis_now.x, genesis_now.z).distance_to(Vector2(genesis.x, genesis.z)) < 0.5, "and where it stood: %s, %s" % [genesis, genesis_now])
	check(second.ui.modal.visible and second.ui.current_view == "contractor" and second.ui.contractor_page.contractor_id == "builder"
		and second.ui.contractor_page.tab == "work", "the open page opens again")
	check(second.ui.chat.drafts.get("genesis", "") == "a draft kept across the load", "drafts are kept")
	check(second.notices.started.has("run_old"), "what Genesis already said stays said")
	check(second.away.digest.get("since", "") == "2026-09-30T08:00:00+00:00" and not second.away.pending,
		"what happened while you were away stays for its page, and a load doesn't make Genesis say it")
	check(second.couriers.done.has("approval:apr_seen"), "and what the couriers brought is not brought again")
	var idle := (Time.get_ticks_msec() - int(second.sidecar.last_input_msec)) / 1000.0
	check(idle > 1490.0 and idle < 1600.0, "a load while you're away isn't you coming back (idle %.0f s)" % idle)
	check(second.updates.card_state(task) == "in", "the Work card says it is in the world")
	check(second.ui.last_toast.contains("is in your world now"), "and so does the world: " + second.ui.last_toast)

	# A world built from code that has since changed offers (once) to rebuild itself; only a click rebuilds.
	check(second.updates.stale_inputs().is_empty(), "the world matches the code it was built from")
	second.get_node("Environment").set_meta("bake", {"inputs": {"res://data/world_seed.json": "an older seed"}})
	check(second.updates.stale_inputs() == PackedStringArray(["res://data/world_seed.json"]), "a changed input makes it stale")
	second.updates.offer_rebuild()
	check(second.ui.last_toast.contains("rebuild it?") and second.updates.rebuilding.is_empty(), "it offers, and waits for the click")
	second.ui.toast("")
	second.updates.offer_rebuild()
	check(second.ui.last_toast == "", "offered once for the same files")
	# The click bakes the world as by hand, and only a bake of the world's own scene counts.
	var arguments: PackedStringArray = second.updates.bake_arguments()
	check(arguments[arguments.size() - 1] == Updates.BAKE, "a rebuild bakes the world as by hand: " + str(arguments))
	check(second.updates.baked_this_world("Baked res://scenes/nordic_environment.scn: 2 nodes")
		and not second.updates.baked_this_world("Baked res://scenes/elsewhere.scn: 2 nodes"), "only a bake of its own scene counts")

	# A change whose code doesn't compile never loads (not even through a restart); a change to the loader itself or a
	# class_name only loads through a fresh start.
	write(BROKEN, "extends RefCounted\n%sfunc broken(:\n\tpass\n" % NOTE)
	# Its parse error is expected: kept out of the log, so a SCRIPT ERROR there always means something.
	Engine.print_error_messages = false
	var failed := Updates.probe(PackedStringArray([BROKEN]))
	Engine.print_error_messages = true
	check(not failed.is_empty() and failed[0] == BROKEN, "a script that doesn't compile fails on its scratch copy")
	check(Updates.fresh_errors(BROKEN) != "", "and in a fresh Godot too, so the world keeps running without it")
	check(Updates.fresh_errors(PROBE) == "", "a script that compiles passes the fresh check")
	check(Updates.refusal(PackedStringArray([Updates.SELF])) != "", "the loader itself changing needs a fresh start")
	DirAccess.remove_absolute(ProjectSettings.globalize_path(BROKEN))
	await merged_before_seen(probe_script)
	finish()

## A change merged before the world saw it loads too, with its rebaked scene: the scene on disk is newer than the one
## running, and a script it runs changed. Around the player, in the same process, with the same page open.
func merged_before_seen(probe_script: GDScript) -> void:
	var first: Node3D = current_scene
	var first_id := first.get_instance_id()
	var process_id := OS.get_process_id()
	var connection: Node = first.sidecar
	first.ui.toast("")
	for frame in 10:
		await process_frame
	var stood: Vector3 = first.player.global_position
	first.player.rotation.y = 0.7
	first.ui.show_contractor("builder", "work")
	first.ui.finish_transitions()
	var task := {"type": "run", "id": "run_n1", "contractor_id": "builder", "title": "Smooth the boardwalk", "source": "task",
		"status": "completed", "lead_state": "idle", "lead_detail": "", "started_at": "2026-10-09T16:20:00+00:00", "seq": 30,
		"note": "", "helpers": [], "artifacts": [], "review": {"stat": {"files": ["scripts/nordic/boardwalks.gd"]}}}
	task["merge"] = {"status": "merged", "into": "main", "sha": "def", "baking": true, "detail": "Merged into main. Building the world with it…"}
	first.sidecar.handle(JSON.stringify(task))
	# The server rebakes the world (its scene on disk is newer than the one running) and a script it runs changed.
	write(PROBE, probe_source(3))
	first.updates.scene_time -= 1  # as if the bake had just rewritten it (the file itself is left alone)
	check(first.updates.newer_on_disk(), "the rebaked scene is newer than the one running")
	task["merge"] = {"status": "merged", "into": "main", "sha": "def", "baking": false, "baked": true, "detail": "Merged into main. Your world can load it now."}
	first.sidecar.handle(JSON.stringify(task))
	check(first.updates.card_state(task) == "waiting", "merged and baked: it waits to load")
	var loaded := await until(func(): return current_scene != null and current_scene.get_instance_id() != first_id, 15.0)
	check(loaded, "the change merged before it was seen loaded by itself too")
	if not loaded:
		return
	var second: Node3D = current_scene
	for frame in Updates.WATCH_FRAMES + 5:
		await process_frame
	check(OS.get_process_id() == process_id and root.get_node_or_null(Updates.DRIVER) == null, "in place: nothing restarted")
	check(second.scene_file_path == "res://scenes/nordic.tscn", "it is still the world")
	check(probe_script.version() == "version 3", "the changed script runs its new code")
	var at: Vector3 = second.player.global_position
	check(Vector2(at.x, at.z).distance_to(Vector2(stood.x, stood.z)) < 0.1, "the player stays where they stood: %s, %s" % [stood, at])
	check(absf(second.player.rotation.y - 0.7) < 0.01, "and looks the same way")
	check(second.sidecar == connection, "the connection to the Hyprtown server lives on")
	check(second.ui.modal.visible and second.ui.contractor_page.contractor_id == "builder", "the open page opens again")
	check(second.updates.card_state(task) == "in" and second.ui.last_toast.contains("is in your world now"),
		"and the change is said to be in: " + second.ui.last_toast)
