extends SceneTree
## The world browser (scripts/browser/, DECISIONS 100):
##   - without the extension built (any fresh checkout), a screen says so on its glass and in its prompt, E only says
##     how to build it, and nothing starts; in a headless run (these tests) a built browser stays off and says why;
##   - the Nordic world puts two screens in the home base (the lodge's private wing, DECISIONS 103): the office's on the
##     courtyard wall and the TV on the media wall, each at its marker, facing into its room, offered to seats facing it;
##     not E's (E sits and talks) but the screen key's (C, DECISIONS 128): the screen in view standing (looked at, within
##     reach, nothing between) or the one the seat faces (the desk chair, the sofa's cushions, the hall's stool), and the
##     view onto each fills 70 to 80% of the window, centred; the screen key is rebound in the "?" sheet, never to V, E,
##     WASD, Esc, F5 or F11 (nor the talk key to it); it takes no input until used;
##   - the pointer maps onto the page: a ray through the glass lands on the page's pixel under it, a miss is a miss;
##   - when the extension IS built here, the engine itself: it starts in a throwaway home (never the owner's profile),
##     draws a page at the screen's size and scale with a full chain of mipmaps, refuses non-web addresses, and stops;
##     using the office's screen through real input events (C, the mouse through the glass, keys, a tap and a hold of
##     Esc) reaches the page and not the player; standing and seated (DECISIONS 128) the eye stays where it is while the
##     head turns to the glass's middle and the view narrows until the glass fills 70 to 80% of the window, and leaving
##     (C again, or Esc held) eases back to the view before, still seated; with a text field focused C is typed into the
##     page, not leaving; the right button dragged off the page turns the head; F11 fills the window with the page, drawn
##     at the window's size, the pointer mapping onto it, and F11 again gives the room back; a world reload keeps the
##     screen's page and a killed browser recovers. Skipped (and said so) when the browser isn't built.
##   - in a window (`-- --gpu`, tools/run_tests.sh runs it where there is a display): the 4K office page reaches the
##     GPU (mapped staging images, or a buffer) with 12 mip levels, and an animating page costs the main thread less
##     than UPLOAD_BUDGET_MS per changed frame, a little of it changing or all of it.
##   godot --headless --path . --script tests/world_browser_test.gd
##   godot --path . --script tests/world_browser_test.gd -- --gpu
const BrowserEngine = preload("res://scripts/browser/browser_engine.gd")
const WorldScreen = preload("res://scripts/browser/world_screen.gd")
const Wait = preload("res://tests/wait.gd")
const ScreenUse = preload("res://scripts/browser/screen_use.gd")
const Settings = preload("res://scripts/ui/settings.gd")
const Motion = preload("res://scripts/ui/motion.gd")

## The main thread's time per changed frame of an animating 4K page (DECISIONS 106).
const UPLOAD_BUDGET_MS := 1.5

var finished := false
var engine_note := ""

## Just enough of a world for a screen standing alone.
class FakeWorld extends Node3D:
	var interactables: Array[Dictionary] = []
	var player: Node3D
	var toasts: Array[String] = []

func _initialize() -> void:
	OS.set_environment("AGORA_PORT", "1")
	run.call_deferred()
	watchdog.call_deferred()

func watchdog() -> void:
	await create_timer(150.0).timeout
	if not finished:
		push_error("World browser test timed out.")
		quit(1)

func run() -> void:
	if OS.get_cmdline_user_args().has("--gpu"):
		await gpu()
		finished = true
		Wait.done(self, "PASS: %s" % engine_note)
		return
	await unbuilt()
	await geometry()
	keys()
	await in_the_world()
	await engine()
	await use_the_screen()
	await reload_and_recover()
	finished = true
	Wait.done(self, "PASS: a screen without the browser built says so and starts nothing; headless it stays off and says why; the home base has its office screen and its TV on their walls, used by the screen key (C, rebindable, never V, E, WASD, Esc, F5 or F11) standing or seated at the desk, the sofa and the hall's stool, the view onto each filling 70-80%% of the window; the pointer lands on the page's pixel under it; %s" % engine_note)

func unbuilt() -> void:
	BrowserEngine.pretend_unbuilt = true
	assert(not BrowserEngine.built() and not BrowserEngine.ensure_loaded(), "Pretending unbuilt: nothing loads.")
	assert(BrowserEngine.status() == "unbuilt")
	assert(BrowserEngine.open("owner", "https://example.com", Vector2i(640, 360), 1.0, 30) == null, "No page without the engine.")
	assert(BrowserEngine.status_words("unbuilt").contains("tools/build_browser.sh"), "The glass says how to build it.")
	var world := FakeWorld.new()
	root.add_child(world)
	var screen := WorldScreen.new()
	world.add_child(screen)
	screen.setup(world)
	assert(screen.state == "unbuilt", "A checkout without the build: %s" % screen.state)
	assert(screen.caption.visible and screen.caption.text.contains("isn't built"), "The glass says the browser isn't built: %s" % screen.caption.text)
	assert(world.interactables.is_empty() and screen.prompt().contains("isn't built"), "So does the screen key's prompt, and E has nothing here.")
	assert(not screen.wake(), "It cannot be woken.")
	screen.use()
	assert(screen.state == "unbuilt" and screen.tabs.is_empty(), "E starts nothing.")
	assert(not screen.showing_picture(), "No picture is ever shown that the browser didn't draw.")
	assert(not screen.is_processing(), "Nothing runs per frame for a screen that can't show anything.")
	world.queue_free()
	await process_frame
	BrowserEngine.pretend_unbuilt = false

func geometry() -> void:
	var world := FakeWorld.new()
	root.add_child(world)
	var screen := WorldScreen.new()
	screen.position = Vector3(2.0, 1.5, -3.0)
	screen.rotation.y = 0.6
	world.add_child(screen)
	await process_frame
	var glass := screen.global_transform * Vector3(0.0, 0.0, WorldScreen.DEPTH + 0.0006)
	var normal := screen.global_transform.basis.z.normalized()
	var eye := glass + normal * 2.0
	var centre := screen.page_point(eye, (glass - eye).normalized())
	assert(centre.distance_to(Vector2(screen.resolution) * 0.5) < 1.0, "Straight at the middle: the page's middle (%s)." % centre)
	var corner_world := screen.global_transform * Vector3(-screen.panel_size.x * 0.5 + 0.001, screen.panel_size.y * 0.5 - 0.001, WorldScreen.DEPTH + 0.0006)
	var corner := screen.page_point(eye, (corner_world - eye).normalized())
	assert(corner.x < 3.0 and corner.y < 3.0, "The top left of the glass is the page's top left (%s)." % corner)
	var off := screen.page_point(eye, (glass + Vector3(0, 3.0, 0) - eye).normalized())
	assert(off == Vector2(-1, -1), "Above the glass is off the page.")
	assert(screen.page_point(eye, -(glass - eye).normalized()) == Vector2(-1, -1), "Looking away is off the page.")
	# From the side, three metres off (as from a sofa at its end): still the page's middle.
	var aside := glass + (normal * 3.0 + screen.global_transform.basis.x.normalized() * 1.5)
	var slanted := screen.page_point(aside, (glass - aside).normalized())
	assert(slanted.distance_to(Vector2(screen.resolution) * 0.5) < 1.0, "From the side, the middle is the middle (%s)." % slanted)
	# The view that frames a glass (screen_use.gd fit_fov): a 2 by 1 m glass 2 m ahead in a 16:9 window fills 76% of
	# the window's width (the narrower fit), its height then 76% of 0.89.
	var ahead := WorldScreen.new()
	ahead.panel_size = Vector2(2.0, 1.0)
	ahead.position = Vector3(0, 0, -2.0 - WorldScreen.DEPTH - 0.0006)
	world.add_child(ahead)
	await process_frame
	var fov := ScreenUse.fit_fov(ahead.glass_corners(), Vector3.ZERO, Basis.IDENTITY, 16.0 / 9.0)
	var half := tan(deg_to_rad(fov) * 0.5)
	assert(absf(0.5 / (half * 16.0 / 9.0) - ScreenUse.FILL) < 0.001, "The width fits: %.3f of the window across at %.1f degrees." % [0.5 / (half * 16.0 / 9.0), fov])
	assert(0.25 / half < ScreenUse.FILL, "And the height is inside it.")
	assert(ScreenUse.FILL >= 0.7 and ScreenUse.FILL <= 0.8 and ScreenUse.EASE > 0.2 and ScreenUse.EASE < 0.5, "70-80%, eased in about a third of a second.")
	world.queue_free()
	await process_frame

## The screen key (C) and its rebinding: never V (the talk key), E, WASD, Esc, F5 or F11; the talk key never C.
func keys() -> void:
	assert(Settings.screen_key() == KEY_C and Settings.screen_key_name() == "C", "C by default.")
	for taken in [KEY_V, KEY_E, KEY_W, KEY_A, KEY_S, KEY_D, KEY_ESCAPE, KEY_F5, KEY_F11, KEY_SPACE, KEY_1]:
		assert(not Settings.set_screen_key(taken) and Settings.screen_key() == KEY_C, "%s is refused as the screen key." % OS.get_keycode_string(taken))
	assert(not Settings.set_talk_key(KEY_C) and Settings.talk_key() == KEY_V, "The talk key can't take the screen key's C.")
	assert(Settings.set_screen_key(KEY_K) and Settings.screen_key() == KEY_K and Settings.screen_key_name() == "K", "K can be the screen key.")
	assert(not Settings.set_talk_key(KEY_K) and Settings.set_talk_key(KEY_C) and Settings.talk_key() == KEY_C, "Then the talk key can't be K, but may be C.")
	assert(not Settings.set_screen_key(KEY_C), "Nor the screen key C while it talks.")
	assert(Settings.set_talk_key(KEY_V) and Settings.set_screen_key(KEY_C) and Settings.screen_key() == KEY_C and Settings.talk_key() == KEY_V, "Back to C and V.")

func in_the_world() -> void:
	assert(ResourceLoader.exists("res://scenes/nordic_environment.scn"), "Bake the Nordic world first: godot --headless --path . --script tools/bake_environment.gd")
	var scene: Node3D = load("res://scenes/nordic.tscn").instantiate()
	root.add_child(scene)
	await process_frame
	await physics_frame
	var screens: Node = scene.browser_screens
	# The lab's three (DECISIONS 148) are the agents' screens too.
	var ids := (screens.screens as Array).map(func(s): return s.screen_id) if screens != null else []
	assert(ids.size() == 7 and ids.slice(0, 2) == ["office", "living"] and ids.has("builders_hall") and ids.has("charts_lab"),
		"Seven screens in the Nordic world: the home base's office and TV, Builder's hall's agent screen, the lab's three and its charts (DECISIONS 204): %s" % [ids])
	var lodge := scene.get_node("Environment/Buildings/Lodge") as Node3D
	var homes := (screens.screens as Array).filter(func(s): return s.profile == BrowserEngine.OWNER_PROFILE)
	assert(homes.size() == 2 and screens.find("builders_hall").profile == BrowserEngine.AGENTS_PROFILE,
		"The home's two are the owner's; the hall's is the agents' (tests/agent_screens_test.gd).")
	# The office's screen on the courtyard wall (x 1.5, facing +X into the office), the TV on the media wall (z 5.0,
	# facing -Z into the living room) of the lodge's private wing (DECISIONS 103): at their markers in the shell.
	var expected := {"office": [Vector3(1.5, 1.45, 7.45), Vector3(1, 0, 0), 2.2], "living": [Vector3(4.7, 1.3, 5.0), Vector3(0, 0, -1), 1.87]}
	for screen: Node3D in homes:
		assert(screen.get_parent() == lodge, "It hangs in the lodge.")
		assert(screen.owner == null, "Runtime only, never baked.")
		assert(expected.has(screen.screen_id), "A screen we expect: %s." % screen.screen_id)
		var want: Array = expected[screen.screen_id]
		var local: Vector3 = lodge.global_transform.affine_inverse() * screen.global_position
		assert(local.distance_to(want[0]) < 0.05, "%s on its wall: %s." % [screen.screen_id, local])
		var faces := lodge.global_transform.basis.inverse() * screen.global_transform.basis.z
		assert(faces.dot(want[1]) > 0.99, "%s facing into its room." % screen.screen_id)
		assert(screen.panel_size.x > want[2] - 0.02 and screen.panel_size.x < want[2] + 0.05, "%s is %.2f m wide." % [screen.screen_id, screen.panel_size.x])
		assert(screen.is_in_group("screens") and screen.has_method("seated_prompt") and screen.has_method("seated_use"),
			"Seats that face %s can offer it." % screen.screen_id)
		for candidate: Dictionary in scene.interactables:
			assert(candidate.get("node") != screen.use_spot, "Not E's: E sits and talks, the screen key uses the screen.")
		var spot: Vector3 = lodge.global_transform.affine_inverse() * (screen.use_spot as Node3D).global_position
		assert(absf(spot.y) < 0.05, "Its use spot is on the floor in front of it: %s." % spot)
		if BrowserEngine.built():
			assert(screen.state == "headless", "Headless, a built browser stays off: %s" % screen.state)
			assert(screen.caption.text.contains("only in a window"), "And says why.")
			assert(screen.seated_prompt(null) == "", "Headless, a seat facing it offers nothing but getting up.")
		else:
			assert(screen.state == "unbuilt")
	var screen: Node3D = screens.find("office")
	assert(screen == screens.screens[0], "The office's screen is the first (tools/bench.gd's --screen and the probes use it).")
	# The seats that face them (scripts/seating/): the desk chair the office's screen, the sofa's three cushions the TV.
	var seating: Node = scene.get("seating")
	assert(seating != null, "The Nordic world has its seats.")
	var desk: Node3D = seating.find("desk_chair")
	assert(desk != null and desk.screen == screen, "The desk chair faces the office's screen.")
	var tv: Node3D = screens.find("living")
	var cushions := (seating.seats as Array).filter(func(s): return is_instance_valid(s) and s.furniture == "sofa" and s.screen == tv)
	assert(cushions.size() == 3, "All three of the living room's sofa cushions face the TV (%d)." % cushions.size())
	assert(scene.screen_use != null and not scene.screen_use.in_use(), "Nobody is using it.")
	assert(not scene.screen_use.is_processing_input(), "It takes no input until used.")
	screen.interact()
	assert(not scene.screen_use.in_use() and screen.tabs.is_empty(), "Headless (or unbuilt), using it starts nothing.")
	# Which screen the screen key uses: standing, the one you look at, within reach, nothing between.
	var use = scene.screen_use
	var player: Node3D = scene.player
	player.teleport_to(screen.use_spot.global_position + Vector3(0, 0.05, 0), screen.glass_centre())
	await settle()
	assert(use.screen_in_view() == screen, "Standing before the office's screen, looking at it: it is in view.")
	var back: Vector3 = screen.use_spot.global_position + screen.global_basis.z * 1.2
	player.teleport_to(back + Vector3(0, 0.05, 0), screen.glass_centre())
	await settle()
	assert(use.screen_in_view() == screen, "From across the room too.")
	player.teleport_to(screen.use_spot.global_position + Vector3(0, 0.05, 0), screen.use_spot.global_position + screen.global_basis.z * 3.0 + Vector3(0, 1.6, 0))
	await settle()
	assert(use.screen_in_view() == null, "With your back to it, it isn't.")
	assert(scene.screen_offer().is_empty(), "And the screen key offers nothing.")
	player.teleport_to(tv.use_spot.global_position + tv.global_basis.z * 0.6 + Vector3(0, 0.05, 0), tv.glass_centre())
	await settle()
	assert(use.screen_in_view() == tv, "Before the TV, the TV.")
	# Seated: E only gets up; the screen key uses the screen the seat faces: the desk, the sofa's cushions, the hall's
	# stool. The view onto each, from the seat's own eye, fills 70 to 80% of the window.
	var hall: Node3D = screens.find("builders_hall")
	var hall_seat: Node3D = seating.seats_facing(hall)[0]
	for pair in [[desk, screen], [cushions[0], tv], [cushions[1], tv], [cushions[2], tv], [hall_seat, hall]]:
		seating.sit_now(pair[0])
		await process_frame
		assert(scene.nearest_interaction().get("prompt", "") == "Get up", "Seated, E gets up: %s." % scene.nearest_interaction().get("prompt", ""))
		assert(use.screen_in_view() == pair[1], "Seated on %s, the screen key uses %s." % [pair[0].furniture, pair[1].screen_id])
		if BrowserEngine.built():
			assert(scene.screen_offer().is_empty(), "Headless, it offers nothing to use (the browser runs only in a window).")
		else:
			assert(str(scene.screen_offer().get("prompt", "")).contains("isn't built"), "Unbuilt, the prompt says so.")
		var onto: Dictionary = use.view_onto(pair[1], player.camera.fov)
		assert(framed(player.camera.global_position, Basis.from_euler(Vector3(onto["pitch"], onto["yaw"], 0.0)), float(onto["fov"]), pair[1]),
			"From %s the glass fills 70-80%% of the window at %.1f degrees." % [pair[0].furniture, float(onto["fov"])])
		seating.stand(true)
		await process_frame
	# The "?" sheet rebinds the screen key: V (the talk key), E and Esc are refused, K is taken, and the sheet, the
	# prompt and the world follow it; back to C.
	var ui: CanvasLayer = scene.ui
	ui.show_controls()
	ui.finish_transitions()
	await process_frame
	var rebind: Button = ui.content.find_child("ScreenKey", true, false)
	assert(rebind != null and rebind.text == "C", "The sheet has the screen key, C.")
	for refused in [KEY_V, KEY_E, KEY_W, KEY_F11]:
		rebind.pressed.emit()
		assert(rebind.text == "Press a key…")
		root.push_input(typed(refused))
		await process_frame
		assert(Settings.screen_key() == KEY_C and rebind.text == "C", "%s is refused." % OS.get_keycode_string(refused))
	rebind.pressed.emit()
	root.push_input(typed(KEY_ESCAPE))
	await process_frame
	assert(Settings.screen_key() == KEY_C and rebind.text == "C" and ui.current_view == "controls", "Esc keeps the old key (and the sheet open).")
	rebind.pressed.emit()
	root.push_input(typed(KEY_K))
	await process_frame
	assert(Settings.screen_key() == KEY_K and rebind.text == "K", "K is the screen key now.")
	ui.close_panel(false)
	await process_frame
	player.teleport_to(screen.use_spot.global_position + Vector3(0, 0.05, 0), screen.glass_centre())
	await settle()
	press(KEY_K)
	await process_frame
	assert(ui.hud.screen_prompt_key.text == "K" or not ui.hud.screen_prompt.visible, "The prompt's keycap follows it.")
	Settings.set_screen_key(KEY_C)
	# C in the world, headless, says why it can't.
	player.teleport_to(screen.use_spot.global_position + Vector3(0, 0.05, 0), screen.glass_centre())
	await settle()
	press(KEY_C)
	await process_frame
	assert(not use.in_use(), "Headless, the screen key uses nothing.")
	scene.queue_free()
	await process_frame

## The engine itself, only where it was built: in a throwaway home, never the owner's profile.
func engine() -> void:
	if not BrowserEngine.built():
		engine_note = "the engine itself SKIPPED (not built here: tools/build_browser.sh)"
		return
	var home := OS.get_user_data_dir().path_join("world-browser-test")
	_remove(home)
	OS.set_environment("AGORA_HOME", home)
	assert(BrowserEngine.profile_root() == home.path_join("browser"), "Profiles live under AGORA_HOME/browser.")
	assert(BrowserEngine.ensure_loaded(), "The built extension loads.")
	assert(BrowserEngine.start(), "The host starts: %s" % BrowserEngine.status())
	var view = BrowserEngine.open(BrowserEngine.OWNER_PROFILE, "about:blank", Vector2i(1920, 1080), 1.5, 30)
	assert(view != null, "A page opens.")
	assert(await Wait.until(self, func(): return view.has_frame(), 30.0), "It draws a picture: %s" % BrowserEngine.status())
	assert(view.get_frame_size() == Vector2i(1920, 1080), "At the screen's size in device pixels: %s" % view.get_frame_size())
	assert(BrowserEngine.status() == "ready")
	assert(view.navigate("file:///etc/passwd") != "", "Not a web address: refused.")
	assert(view.navigate("javascript:alert(1)") != "", "Nor a script.")
	assert(DirAccess.dir_exists_absolute(home.path_join("browser/owner")), "The profile is in the throwaway home.")
	var stats: Dictionary = view.get_stats()
	assert(int(stats["frames"]) >= 1)
	# A full chain of mipmaps (1920 wide: 11 levels), so a page seen smaller than it is drawn is averaged, not
	# sampled (DECISIONS 106); headless they are made on the CPU, in a window on the GPU (gpu() below).
	assert(int(stats["mipmaps"]) == 11, "The page's picture has its mipmaps: %s" % stats)
	assert(str(stats["path"]) == ("cpu" if DisplayServer.get_name() == "headless" else "mapped"), "Its path: %s" % stats["path"])
	var version := BrowserEngine.chromium_version()
	BrowserEngine.stop()
	assert(BrowserEngine.status() == "off", "Stopped.")
	view = null
	_remove(home)
	OS.set_environment("AGORA_HOME", "")
	engine_note = "the engine (Chromium %s) drew a page at 1920x1080 in a throwaway home, refused non-web addresses and stopped (upload %.2f ms)" % [version, float(stats["upload_ms"])]

## With the browser built: C at the office's screen, then the page gets what the hands do (through Godot's own input,
## as a player's would arrive): the walk and the world's keys stop, the eye stays where it was while the head turns to
## the glass and the view narrows onto it, the mouse points into the page through the glass, keys arrive with their
## physical codes, a tap of Esc is the page's, C in a text field is typed there, C again leaves and eases the view back.
## F11 fills the window with the page and gives the room back. Seated at the desk, the same from the chair (the eye the
## seat's), the right button off the page turning the head, and a held Esc leaving with the seat kept.
func use_the_screen() -> void:
	if not BrowserEngine.built():
		return
	var home := OS.get_user_data_dir().path_join("world-browser-test")
	_remove(home)
	OS.set_environment("AGORA_HOME", home)
	var port := 22000 + randi() % 2000
	var server := OS.create_process("python3", [ProjectSettings.globalize_path("res://tools/fixture_server.py"), str(port),
		ProjectSettings.globalize_path("res://tests/fixtures/browser")])
	WorldScreen.run_headless = true
	var scene: Node3D = load("res://scenes/nordic.tscn").instantiate()
	root.add_child(scene)
	await process_frame
	var screen = scene.browser_screens.screens[0]
	screen.home_url = "http://127.0.0.1:%d/check.html" % port
	var player: Node3D = scene.player
	var use = scene.screen_use
	# Standing aside of the desk, 2.4 m from the glass, looking past it, so the head has to turn to it. (A headless run's
	# window is square: from 2 m or nearer, the 100-inch glass fills more than 76% of it at the normal view, which is
	# then kept, never widened.)
	var spot: Vector3 = screen.global_transform * Vector3(-1.6, -screen.floor_below, 2.4)
	player.teleport_to(spot + Vector3(0, 0.05, 0), screen.glass_centre() + screen.global_basis.x * 0.5)
	await settle()
	await create_timer(1.0).timeout  # the server answers
	assert(scene.screen_offer().get("prompt", "") == "Use screen", "Looking at it, the screen key offers it: %s" % scene.screen_offer())
	assert(not str(scene.nearest_interaction().get("prompt", "")).contains("screen"), "E doesn't: %s" % scene.nearest_interaction())
	var camera: Camera3D = player.camera
	var standing_eye := camera.global_transform
	var standing_turn := Vector2(camera.rotation.x, player.rotation.y)
	var fov := camera.fov
	assert(not framed_now(camera, screen), "Not framed before it is used.")
	# C, as the player presses it.
	press(KEY_C)
	assert(await Wait.until(self, func(): return use.in_use(), 5.0), "C uses the screen.")
	assert(use.easing(), "The view eases onto it (motion not reduced).")
	var view = screen.current()
	assert(await Wait.until(self, func(): return view.has_frame() and check(view).has("codecs"), 30.0), "The page is up: %s" % view.get_title())
	assert(not player.is_physics_processing() and not player.is_processing_unhandled_input(), "The walk and the world's keys stop.")
	assert(await Wait.until(self, func(): return not use.easing(), 2.0), "The ease ends.")
	await process_frame
	# The hybrid (DECISIONS 128): the body where it stood, the head turned to the glass, the view narrowed onto it.
	assert(camera.global_transform.origin.distance_to(standing_eye.origin) < 0.005, "Standing, the eye stays put: %s from %s." % [camera.global_transform.origin, standing_eye.origin])
	assert(framed_now(camera, screen), "The glass is centred and fills 70-80%% of the window (%.1f degrees)." % camera.fov)
	assert(camera.fov < fov and camera.fov >= ScreenUse.MIN_FOV, "The view narrowed: %.1f from %.1f degrees." % [camera.fov, fov])
	var in_use_fov := camera.fov
	assert(scene.screen_offer().is_empty() and not scene.ui.hud.screen_prompt.visible, "No prompt to use what is in use.")
	var feet := player.global_position
	# The mouse through the glass: the middle of the glass is the middle of the page.
	var at := camera.unproject_position(screen.glass_centre())
	var motion := InputEventMouseMotion.new()
	motion.position = at
	# In the viewport's own coordinates (a headless window is tiny; the canvas is the project's size).
	root.push_input(motion, true)
	await create_timer(0.5).timeout
	var page := check(view)
	var middle: Vector2 = Vector2(screen.resolution) / float(screen.page_scale) * 0.5
	assert(absf(float(page.get("x", -1)) - middle.x) < 40.0 and absf(float(page.get("y", -1)) - middle.y) < 40.0, "The pointer lands mid-page: %s, %s" % [page.get("x"), page.get("y")])
	# Keys: WASD and Space reach the page by their physical codes, and the player stays put.
	for key in [KEY_W, KEY_A, KEY_S, KEY_D, KEY_SPACE]:
		press(key)
	await create_timer(0.6).timeout
	var keys: Array = check(view).get("keys", [])
	for code in ["KeyW", "KeyA", "KeyS", "KeyD", "Space"]:
		assert(keys.any(func(k: String): return k.begins_with(code + "|")), "%s reached the page: %s" % [code, keys])
	assert(player.global_position.distance_to(feet) < 0.01, "The player didn't walk or jump.")
	# A tap of Esc is the page's.
	press(KEY_ESCAPE)
	await create_timer(0.4).timeout
	assert(int(check(view).get("escape", 0)) >= 1 and use.in_use(), "A tap of Esc goes to the page and stays.")
	# A text field focused (the page's #field): C is typed there and the screen stays in use; the hint says how to leave.
	assert(not view.is_editing(), "Nothing has the keyboard yet.")
	await click(camera, screen, Vector2(820, 95))
	assert(await Wait.until(self, func(): return view.is_editing(), 5.0), "The browser says the text field has the keyboard.")
	assert(use.hint.text.begins_with("Typing"), "The hint says so: %s" % use.hint.text)
	press(KEY_C)
	assert(await Wait.until(self, func(): return str(check(view).get("text", "")) == "c", 5.0), "C typed into the field: %s" % check(view).get("text"))
	assert(use.in_use(), "And didn't leave.")
	# Clicked off the field (the page's plain ground): the keyboard is the page's again, and C leaves once more.
	await click(camera, screen, Vector2(1300, 700))
	assert(await Wait.until(self, func(): return not view.is_editing(), 5.0), "Off the field, nothing has the keyboard.")
	assert(use.hint.text.begins_with("C or hold Esc"), "The hint says C leaves: %s" % use.hint.text)
	# F11: the page fills the window, drawn at the window's own size; the pointer maps onto it; Esc's tap is still the
	# page's; F11 again gives the room back at the screen's own size, the view still onto the screen.
	var window := Vector2i(root.size)
	var escapes := int(check(view).get("escape", 0))
	press(KEY_F11)
	await create_timer(0.2).timeout
	assert(use.fullscreen and use.page_rect.is_visible_in_tree() and root.disable_3d, "F11 fills the window with the page (the world not drawn behind it).")
	assert(await Wait.until(self, func(): return view.get_frame_size() == window, 15.0), "Drawn at the window's size: %s for %s." % [view.get_frame_size(), window])
	var corner: Vector2 = use.page_rect.get_global_rect().position + use.page_rect.get_global_rect().size * 0.25
	var mapped: Vector2 = use._page_point(corner)
	assert(mapped.distance_to(Vector2(window) * 0.25) < 2.0, "A quarter of the way across the window is a quarter of the way across the page: %s." % mapped)
	motion = InputEventMouseMotion.new()
	motion.position = corner
	root.push_input(motion, true)
	await create_timer(0.5).timeout
	page = check(view)
	var css := Vector2(window) / clampf(DisplayServer.screen_get_scale(), 1.0, 3.0) * 0.25
	assert(absf(float(page.get("x", -1)) - css.x) < 6.0 and absf(float(page.get("y", -1)) - css.y) < 6.0, "The pointer reaches the page there: %s, %s for %s." % [page.get("x"), page.get("y"), css])
	press(KEY_ESCAPE)
	await create_timer(0.4).timeout
	assert(use.fullscreen and int(check(view).get("escape", 0)) > escapes, "Full screen, a tap of Esc is still the page's.")
	press(KEY_F11)
	await create_timer(0.2).timeout
	assert(not use.fullscreen and not use.page_rect.is_visible_in_tree() and not root.disable_3d, "F11 again: back in the room.")
	assert(await Wait.until(self, func(): return view.get_frame_size() == screen.resolution, 15.0), "At the screen's own size again: %s." % view.get_frame_size())
	assert(is_equal_approx(camera.fov, in_use_fov) and camera.global_transform.origin.distance_to(standing_eye.origin) < 0.005, "The view onto the screen as it was.")
	# C again leaves: the player has the keys, the view eases back to where it was, and C offers the screen again.
	press(KEY_C)
	assert(await Wait.until(self, func(): return not use.in_use(), 3.0), "C again leaves.")
	assert(player.is_physics_processing() and player.is_processing_unhandled_input(), "The player has the keys again.")
	assert(await Wait.until(self, func(): return not use.easing(), 2.0), "The view eases back.")
	assert(absf(camera.fov - fov) < 0.01 and Vector2(camera.rotation.x, player.rotation.y).distance_to(standing_turn) < 0.001, "To where it was: %.2f degrees, %s from %s." % [camera.fov, Vector2(camera.rotation.x, player.rotation.y), standing_turn])
	assert(camera.global_transform.origin.distance_to(standing_eye.origin) < 0.005, "From where it was.")
	await create_timer(0.3).timeout
	assert(scene.screen_offer().get("prompt", "") == "Use screen", "And C offers it again.")
	# Reduce Motion: at once, there and back.
	Motion.forced = 1
	scene.use_screen()
	assert(use.in_use() and not use.easing(), "Reduced, the view is onto the screen at once.")
	await process_frame
	await process_frame
	assert(framed_now(camera, screen), "Framed in the next frame drawn: %.1f degrees, the middle at %s of %s." % [camera.fov, camera.unproject_position(screen.glass_centre()), root.get_visible_rect().size])
	scene.use_screen()
	assert(not use.in_use() and not use.easing() and absf(camera.fov - fov) < 0.01, "And back at once.")
	Motion.forced = -1
	# Seated at the desk (the home base, DECISIONS 103): E gets up, C uses the screen from the chair, the eye the seat's
	# own; a held Esc leaves, the seat kept and the seated view given back.
	var seating: Node = scene.seating
	var chair: Node3D = seating.find("desk_chair")
	seating.sit_now(chair)
	await process_frame
	await process_frame
	assert(seating.phase == "seated" and player.get("held") == true, "Sat at the desk: %s." % seating.phase)
	assert(scene.nearest_interaction().get("prompt", "") == "Get up", "Seated, E gets up: %s" % scene.nearest_interaction())
	assert(scene.screen_offer().get("prompt", "") == "Use screen", "And C uses the screen: %s" % scene.screen_offer())
	# The seated eye is the body's head, which breathes: settled first, then it may move only by a breath (and the head's
	# small turn to the glass).
	player.rotation.y += 0.3  # looking a little aside
	await create_timer(0.8).timeout
	var seated_eye := camera.global_transform
	var seated_turn := Vector2(camera.rotation.x, player.rotation.y)
	var seated_body: Vector3 = player.global_position
	press(KEY_C)
	assert(await Wait.until(self, func(): return use.in_use(), 5.0), "Used from the seat.")
	assert(await Wait.until(self, func(): return not use.easing(), 2.0), "The ease ends.")
	await process_frame
	assert(player.global_position.distance_to(seated_body) < 0.001, "The body stays in the seat.")
	# The eye is the seated body's, whose head turned 0.3 rad on its neck to face the glass: a few centimetres.
	assert(camera.global_position.distance_to(seated_eye.origin) < 0.06, "The eye stays in the seat: %.3f m off." % camera.global_position.distance_to(seated_eye.origin))
	assert(framed_now(camera, screen), "Centred and filling 70-80%% of the window from the chair (%.1f degrees)." % camera.fov)
	assert(camera.fov < fov, "Narrowed from the seat's view: %.1f from %.1f degrees." % [camera.fov, fov])
	assert(use._page_point(camera.unproject_position(screen.glass_centre())).x > 0.0, "The pointer lands on the page.")
	# Looking round: the right button pressed off the page turns the head (within the seat's reach), and lets go.
	var off_page := Vector2(4.0, 4.0)
	assert(use._page_point(off_page).x < 0.0, "The window's corner is off the page.")
	var yaw: float = player.rotation.y
	var right := InputEventMouseButton.new()
	right.button_index = MOUSE_BUTTON_RIGHT
	right.pressed = true
	right.position = off_page
	root.push_input(right, true)
	assert(use.looking, "The right button off the page turns the head.")
	var turn := InputEventMouseMotion.new()
	turn.relative = Vector2(-200.0, 0.0)
	turn.position = off_page
	root.push_input(turn, true)
	await process_frame
	assert(player.rotation.y > yaw + 0.3, "The head turned: %.2f from %.2f." % [player.rotation.y, yaw])
	var released := right.duplicate()
	released.pressed = false
	root.push_input(released, true)
	assert(not use.looking and use.in_use(), "Letting go, the screen is still in use.")
	var turned: float = player.rotation.y
	turn.relative = Vector2(200.0, 0.0)
	root.push_input(turn, true)
	await process_frame
	assert(player.rotation.y == turned, "Without the button the pointer moves, not the head.")
	# Held, Esc leaves; still seated, the seat's view back.
	key_event(KEY_ESCAPE, true)
	await create_timer(0.8).timeout
	key_event(KEY_ESCAPE, false)
	assert(await Wait.until(self, func(): return not use.in_use(), 3.0), "Holding Esc leaves.")
	assert(await Wait.until(self, func(): return not use.easing(), 2.0), "The view eases back.")
	assert(seating.phase == "seated" and player.get("held") == true and not player.is_physics_processing(), "Still sitting after leaving the screen.")
	assert(absf(camera.fov - fov) < 0.01 and Vector2(camera.rotation.x, player.rotation.y).distance_to(seated_turn) < 0.001, "The seated view as it was: %.2f degrees." % camera.fov)
	seating.stand(true)
	await process_frame
	scene.queue_free()
	await process_frame
	WorldScreen.parked.clear()
	WorldScreen.run_headless = false
	BrowserEngine.stop()
	OS.kill(server)
	_remove(home)
	OS.set_environment("AGORA_HOME", "")
	engine_note += "; C used the office's screen standing, the eye where it stood while the head turned to the glass and the view narrowed to fill 70-80% of the window, real input events reached its page (the pointer mid-page, WASD and Space by their codes, a tap of Esc) but not the player, C in a focused text field was typed there; F11 filled the window with the page drawn at the window's size and mapped the pointer onto it, and gave the room back; C again left and eased the view back (at once with Reduce Motion); seated at the desk E got up and C used it from the seat (the eye the seat's, framed the same), the right button off the page turned the head, and a held Esc left with the seat and its view kept"

## The player's eye placed where it was teleported (the body is drawn interpolated between physics ticks).
func settle() -> void:
	await physics_frame
	await process_frame
	await process_frame

## A click (left button, down and up) on the page's CSS pixel `css`, through the glass, as the pointer would.
func click(camera: Camera3D, screen: Node3D, css: Vector2) -> void:
	var uv: Vector2 = css * float(screen.page_scale) / Vector2(screen.resolution)
	var point: Vector3 = screen.global_transform * Vector3((uv.x - 0.5) * screen.panel_size.x, (0.5 - uv.y) * screen.panel_size.y, WorldScreen.DEPTH + 0.0006)
	var at := camera.unproject_position(point)
	var motion := InputEventMouseMotion.new()
	motion.position = at
	root.push_input(motion, true)
	for down in [true, false]:
		var button := InputEventMouseButton.new()
		button.button_index = MOUSE_BUTTON_LEFT
		button.pressed = down
		button.position = at
		root.push_input(button, true)
		await process_frame

## Whether the glass, seen from `eye` looking along `basis` at `fov` degrees in this window, fills 70 to 80% of the
## window (its width or its height, whichever fits first) round the window's middle, none of it outside.
func framed(eye: Vector3, basis: Basis, fov: float, screen: Node3D) -> bool:
	var size := root.get_visible_rect().size
	var aspect := size.x / size.y
	var half := tan(deg_to_rad(fov) * 0.5)
	var most := 0.0
	for corner: Vector3 in screen.glass_corners():
		var v := basis.inverse() * (corner - eye)
		if v.z >= 0.0:
			return false
		most = maxf(most, maxf(absf(v.x / -v.z) / (half * aspect), absf(v.y / -v.z) / half))
	return most > 0.70 and most < 0.80

## The camera as it is now frames `screen` (framed()), and looks at its middle (within 2% of the window).
func framed_now(camera: Camera3D, screen: Node3D) -> bool:
	var size := root.get_visible_rect().size
	var middle := camera.unproject_position(screen.glass_centre())
	return framed(camera.global_position, camera.global_basis, camera.fov, screen) and middle.distance_to(size * 0.5) < size.y * 0.02

func check(view: Object) -> Dictionary:
	var parsed = JSON.parse_string(view.get_title())
	return parsed if parsed is Dictionary else {}

func key_event(key: Key, down: bool) -> void:
	var e := InputEventKey.new()
	e.keycode = key
	e.physical_keycode = key
	e.key_label = key
	e.pressed = down
	if key >= KEY_A and key <= KEY_Z:
		e.unicode = String.chr(key).to_lower().unicode_at(0)
	elif key == KEY_SPACE:
		e.unicode = 32
	Input.parse_input_event(e)

## A key press as an event to push (for the "?" sheet's rebinding, which takes the next press).
func typed(key: Key) -> InputEventKey:
	var e := InputEventKey.new()
	e.keycode = key
	e.physical_keycode = key
	e.pressed = true
	return e

func press(key: Key) -> void:
	key_event(key, true)
	key_event(key, false)

## With the browser built: a world reloading in place hands its screen's pages to the next one (the same page, still
## drawn), and a browser that dies is said so on the glass and starts again.
func reload_and_recover() -> void:
	if not BrowserEngine.built():
		return
	var home := OS.get_user_data_dir().path_join("world-browser-test")
	_remove(home)
	OS.set_environment("AGORA_HOME", home)
	WorldScreen.run_headless = true
	var scene: Node3D = load("res://scenes/nordic.tscn").instantiate()
	root.add_child(scene)
	await process_frame
	var screen = scene.browser_screens.screens[0]
	assert(screen.state == "off", "Allowed to run here: off until woken (%s)." % screen.state)
	assert(screen.wake(), "Woken: %s" % BrowserEngine.status())
	var view = screen.current()
	assert(await Wait.until(self, func(): return view.has_frame(), 30.0), "Its page draws.")
	assert(screen.state == "live")
	# The world reloads in place (a merged change): this one goes, a new one comes.
	scene.queue_free()
	await process_frame
	await process_frame
	assert(WorldScreen.parked.has("office"), "The page waits for the next world.")
	scene = load("res://scenes/nordic.tscn").instantiate()
	root.add_child(scene)
	await process_frame
	screen = scene.browser_screens.screens[0]
	assert(screen.state == "live" and screen.current() == view, "The new world's screen shows the same page.")
	assert(screen.showing_picture(), "Still drawn: no reload, no new browser.")
	# The browser dies: the glass says so; E (here wake()) starts it again.
	OS.kill(BrowserEngine.host_pid())
	assert(await Wait.until(self, func(): return screen.state == "failed", 15.0), "Said on the glass: %s" % screen.state)
	assert(screen.caption.text.contains("stopped"), "In words: %s" % screen.caption.text)
	assert(not screen.showing_picture(), "No stale picture of a page that isn't there.")
	assert(screen.wake(), "It starts again.")
	assert(await Wait.until(self, func(): return screen.current() != null and screen.current().has_frame(), 30.0), "And draws.")
	scene.queue_free()
	await process_frame
	WorldScreen.parked.clear()
	WorldScreen.run_headless = false
	BrowserEngine.stop()
	_remove(home)
	OS.set_environment("AGORA_HOME", "")
	engine_note += "; a world reloading in place kept the screen's page, and a browser killed outright was said so and started again"

## In a window (`-- --gpu`): the office's 4K page reaches the GPU with its mipmaps, and an animating page costs the
## main thread less than UPLOAD_BUDGET_MS per changed frame, a little of it changing (a spinner) and all of it (a
## full-page animation, a video's worth). Seated at the desk, using it, as the owner would.
func gpu() -> void:
	if not BrowserEngine.built():
		engine_note = "the GPU checks SKIPPED (the browser isn't built here: tools/build_browser.sh)"
		return
	if DisplayServer.get_name() == "headless":
		engine_note = "the GPU checks SKIPPED (they need a window)"
		return
	DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
	var home := OS.get_user_data_dir().path_join("world-browser-test")
	_remove(home)
	OS.set_environment("AGORA_HOME", home)
	var port := 22000 + randi() % 2000
	var server := OS.create_process("python3", [ProjectSettings.globalize_path("res://tools/fixture_server.py"), str(port),
		ProjectSettings.globalize_path("res://tests/fixtures/browser")])
	var scene: Node3D = load("res://scenes/nordic.tscn").instantiate()
	root.add_child(scene)
	await process_frame
	var screen = scene.browser_screens.find("office")
	assert(screen.resolution == Vector2i(3840, 2160), "The office's screen is a 4K panel: %s." % screen.resolution)
	scene.seating.sit_now(scene.seating.find("desk_chair"))
	await create_timer(1.0).timeout  # the server answers
	screen.home_url = "http://127.0.0.1:%d/reading.html?anim=small" % port
	assert(screen.wake(), "The browser starts: %s" % BrowserEngine.status())
	var view = screen.current()
	view.navigate(screen.home_url)
	scene.screen_use.enter(screen, true)
	assert(await Wait.until(self, func(): return view.has_frame() and view.get_title().contains("small"), 30.0), "The page is up: %s" % view.get_title())
	await create_timer(4.0).timeout
	var small: Dictionary = view.get_stats()
	var report: Dictionary = ClassDB.class_call_static("BrowserEngine", "gpu_report")
	assert(str(small["path"]) in ["mapped", "buffer"], "The page reaches the GPU: %s (%s)." % [small["path"], report])
	assert(int(small["mipmaps"]) == 12, "With 12 mip levels: %s." % small["mipmaps"])
	assert(int(small["frames"]) > 60, "The spinner keeps changing the page: %d frames." % int(small["frames"]))
	assert(float(small["upload_ms"]) < UPLOAD_BUDGET_MS, "A little changing costs the main thread %.2f ms a frame." % float(small["upload_ms"]))
	view.navigate("http://127.0.0.1:%d/reading.html?anim=full" % port)
	assert(await Wait.until(self, func(): return view.get_title().contains("full"), 15.0), "The full-page animation is up.")
	var before := int(view.get_stats()["frames"])
	await create_timer(4.0).timeout
	var full: Dictionary = view.get_stats()
	assert(int(full["frames"]) - before > 40, "All of it changing: %d frames in 4 s." % (int(full["frames"]) - before))
	if str(full["path"]) == "mapped":
		assert(float(full["upload_ms"]) < UPLOAD_BUDGET_MS, "All of it changing costs the main thread %.2f ms a frame." % float(full["upload_ms"]))
	scene.screen_use.leave()
	scene.queue_free()
	await process_frame
	WorldScreen.parked.clear()
	BrowserEngine.stop()
	OS.kill(server)
	_remove(home)
	OS.set_environment("AGORA_HOME", "")
	engine_note = "the office's 4K page reaches the GPU (%s, %s) with %d mip levels; animating, it costs the main thread %.2f ms a changed frame for a spinner (95th percentile %.2f) and %.2f ms for the whole page changing (%.2f), %d page frames in 4 s, the copy threads %.1f ms" % [
		full["path"], report.get("device", "?"), int(full["mipmaps"]), float(small["upload_ms"]), float(small["upload_p95_ms"]),
		float(full["upload_ms"]), float(full["upload_p95_ms"]), int(full["frames"]) - before, float(full["copy_ms"])]

func _remove(path: String) -> void:
	if not DirAccess.dir_exists_absolute(path):
		return
	var dir := DirAccess.open(path)
	if dir == null:
		return
	dir.include_hidden = true
	for file in dir.get_files():
		dir.remove(file)
	for sub in dir.get_directories():
		_remove(path.path_join(sub))
	DirAccess.remove_absolute(path)
