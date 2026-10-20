extends SceneTree
## The Workshop (scripts/nordic/interiors/claude_code.gd): with nothing
## reported, every bench lamp and the door lamp are dark and the board's rows blank; the desk chair faces its screen,
## and from the chair the screen key frames the glass (the view turned to its middle, narrowed so it fills screen_use's
## FILL of the window) and again lets it go; getting up lets it go too. CPU and state checks only: how it looks is
## judged from renders (tools/nordic_views.gd's ccb views).
##   godot --headless --path . --script tests/claude_code_test.gd
const Wait = preload("res://tests/wait.gd")
const Motion = preload("res://scripts/ui/motion.gd")
const ScreenUse = preload("res://scripts/browser/screen_use.gd")

var finished := false

func _initialize() -> void:
	OS.set_environment("AGORA_PORT", "1")
	run.call_deferred()
	watchdog.call_deferred()

func watchdog() -> void:
	await create_timer(120.0).timeout
	if not finished:
		push_error("Claude Code test timed out after an assertion.")
		quit(1)

func run() -> void:
	assert(ResourceLoader.exists("res://scenes/nordic_environment.scn"), "Bake the Nordic world first.")
	var scene: Node3D = load("res://scenes/nordic.tscn").instantiate()
	root.add_child(scene)
	await process_frame
	await physics_frame
	var room: Node3D = scene.interiors.rooms.get("claude_code")
	assert(room != null, "The Workshop is furnished.")
	# Nothing reported: nothing lit, nothing listed.
	assert(room.shown() == {"benches": [], "waiting": false, "rows": 0}, "Dark and blank with nothing reported: %s." % room.shown())
	assert(room.bench_lamps.size() == 6, "Six benches, each with its lamp.")
	room.show_sessions({"benches": [1, 4], "waiting": true, "sessions": [{"name": "hyprtown", "folder": "~/hyprtown", "state": "waiting"}]})
	assert(room.shown() == {"benches": [1, 4], "waiting": true, "rows": 1}, "Each field lights only what it says.")
	room.show_sessions({})
	assert(room.shown() == {"benches": [], "waiting": false, "rows": 0}, "And an empty record puts it all out again.")
	# The screen spot: the chair that faces it, and C from there.
	var seating = scene.seating
	var screen: Node3D = room.screen
	assert(screen.is_in_group("screens") and screen.has_method("seated_prompt"), "Seats can face the screen.")
	var chair: Node3D = null
	for seat: Node3D in seating.seats:
		if seat.screen == screen:
			chair = seat
	assert(chair != null and chair.furniture == "desk_chair", "The desk chair faces the screen.")
	# Sat down as the owner sits (with the motion), from in front of the chair.
	Motion.forced = 0
	var player = scene.player
	player.teleport_to(chair.floor_point() + chair.forward() * 0.6, chair.global_position + chair.forward() * 3.0)
	await physics_frame
	seating.sit(chair)
	assert(await Wait.until(self, func(): return seating.phase == "seated", 8.0), "Seated in the desk chair.")
	for frame in 4:
		await process_frame
	var fov_before: float = player.camera.fov
	assert(scene.screen_offer().get("node") == screen and scene.screen_offer()["prompt"] == "Use screen", "Seated, C offers the screen.")
	scene.use_screen()
	assert(screen.framed, "C frames the glass.")
	await Wait.until(self, func(): return not screen.easing(), 2.0)
	var ahead: Vector3 = -player.camera.global_basis.z
	var to: Vector3 = (screen.glass_centre() - player.camera.global_position).normalized()
	assert(ahead.angle_to(to) < 0.01, "The view is turned to the glass's middle (%.3f rad off)." % ahead.angle_to(to))
	var size: Vector2 = player.get_viewport().get_visible_rect().size
	var rect: Rect2 = screen.glass_rect()
	var fill := maxf(rect.size.x / size.x, rect.size.y / size.y)
	assert(absf(fill - ScreenUse.FILL) < 0.03, "The glass fills %.2f of the window (FILL %.2f)." % [fill, ScreenUse.FILL])
	# Square to the eye: its edges' lengths on the window agree top and bottom, left and right.
	var corners: Array = screen.glass_corners().map(func(c): return player.camera.unproject_position(c))
	var top: float = (corners[1] - corners[0]).length()
	var bottom: float = (corners[2] - corners[3]).length()
	assert(absf(top - bottom) < 0.01 * top, "The glass is square to the eye (its top %.1f px, its foot %.1f)." % [top, bottom])
	assert(scene.screen_offer()["prompt"] == "Leave the screen", "Framed, C offers to leave.")
	scene.use_screen()
	await Wait.until(self, func(): return not screen.easing(), 2.0)
	assert(not screen.framed and absf(player.camera.fov - fov_before) < 0.01, "C again gives the view back.")
	scene.use_screen()
	assert(screen.framed)
	seating.stand(true)
	await process_frame
	assert(not screen.framed and absf(player.camera.fov - fov_before) < 0.01, "Getting up lets the screen go.")
	Motion.forced = -1
	finished = true
	scene.queue_free()
	await process_frame
	Wait.done(self, "PASS: the Workshop is dark and blank with nothing reported, lights only what a record says, and frames its screen from the desk chair")
