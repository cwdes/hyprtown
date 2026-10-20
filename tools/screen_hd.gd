extends SceneTree
## Pictures and numbers for the home base's browser screens (scripts/browser/, DECISIONS 106): what a screen looks like
## from the seat that faces it, used from that seat, and full screen, with the page served from tests/fixtures/browser
## (reading.html: text, a fine grid, swatches; ?anim=small|full animates it), and how much each changed frame of a page
## costs the main thread. Needs a real window and the browser built:
##   godot --path . --script tools/screen_hd.gd -- --seat=desk --out=<folder>
## Options: --seat=desk|sofa (the desk chair facing the office's screen, the middle cushion of the sofa facing the TV),
## --size=2560x1440 (the world is drawn at exactly that size through a viewport of its own, its camera the player's eye,
## whatever size the compositor gives the window), --quality=ultra, --page=reading.html (a fixture, or an http(s)
## address), --use (use the screen from the seat as C does: the view turned and narrowed onto it, DECISIONS 128),
## --fullscreen (then fill the window with the page, F11; the
## picture is then the window itself, at the size it has), --time=small|full (in use, animate the page and print its
## upload numbers over --seconds=6), --settle=90 (frames drawn before the picture), --chrome (keep the screen's bar in
## the picture), --tag=name. Writes <out>/<tag>.png and <out>/<tag>.json (where the screen's glass falls in the
## picture, the camera's field of view and eye, the page's numbers) and prints "SCREEN HD DONE". Offline
## (AGORA_PORT=1), the owner's settings untouched, the browser's profile in a throwaway home.
const Quality = preload("res://scripts/nordic/quality.gd")
const BrowserEngine = preload("res://scripts/browser/browser_engine.gd")
const WorldScreen = preload("res://scripts/browser/world_screen.gd")
const NordicLight = preload("res://scripts/nordic/light.gd")
const Budget = preload("res://scripts/nordic/budget.gd")

var options := {}

func _initialize() -> void:
	for arg in OS.get_cmdline_user_args():
		var parts := arg.trim_prefix("--").split("=", true, 1)
		options[parts[0]] = parts[1] if parts.size() > 1 else ""
	if DisplayServer.get_name() == "headless":
		push_error("screen_hd.gd needs a real window: run without --headless.")
		quit(1)
		return
	run.call_deferred()

func run() -> void:
	OS.set_environment("AGORA_PORT", "1")
	var home := ProjectSettings.globalize_path("user://screen-hd-home")
	OS.set_environment("AGORA_HOME", home)
	DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
	var pixels := (options.get("size", "2560x1440") as String).split("x")
	var size := Vector2i(int(pixels[0]), int(pixels[1]))
	var Settings = load("res://scripts/ui/settings.gd")
	Settings.use_file("")
	Settings.config().set_value("genesis", "follows", false)
	var port := 23000 + randi() % 2000
	var server := OS.create_process("python3", [ProjectSettings.globalize_path("res://tools/fixture_server.py"), str(port),
		ProjectSettings.globalize_path("res://tests/fixtures/browser")])
	var world: Node3D = (load("res://scenes/nordic.tscn") as PackedScene).instantiate()
	root.add_child(world)
	world.residents.still = true
	world.couriers.still = true
	world.ui.finish_transitions()
	var quality := str(options.get("quality", "ultra"))
	world.set_graphics(quality)
	for frame in 3:
		await physics_frame
	# The world drawn at exactly `size` through a viewport of its own, tuned as the window is, its camera the player's
	# eye each frame; the window's own 3D is off (full screen, the picture is the window itself).
	var film := SubViewport.new()
	film.size = size
	film.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	root.add_child(film)
	Quality.tune_rendering(film, NordicLight.quality_options({"quality": quality}))
	var eye := Camera3D.new()
	eye.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	film.add_child(eye)
	eye.make_current()
	if world.get("sky_display") != null:
		world.sky_display.eye_camera = eye
	Budget.eye = eye
	root.disable_3d = true
	var follow := func() -> void:
		var camera: Camera3D = world.player.camera
		eye.global_transform = camera.global_transform
		eye.fov = camera.fov
		eye.near = camera.near
		eye.far = camera.far
	process_frame.connect(follow)
	var seat_name := str(options.get("seat", "desk"))
	var screen: Node3D = world.browser_screens.find("office" if seat_name == "desk" else "living")
	var seat: Node3D
	if seat_name == "desk":
		seat = world.seating.find("desk_chair")
	else:
		var cushions: Array = world.seating.seats_facing(screen)
		cushions.sort_custom(func(a, b): return a.global_position.x < b.global_position.x)
		seat = cushions[cushions.size() / 2]
	world.seating.sit_now(seat)
	world.ui.set_photo_mode(true)
	var page := str(options.get("page", "reading.html"))
	var url := page if page.begins_with("http") else "http://127.0.0.1:%d/%s" % [port, page]
	if options.has("time"):
		url += ("&" if url.contains("?") else "?") + "anim=" + str(options["time"])
	await create_timer(1.0).timeout  # the server answers
	if not screen.wake():
		push_error("The browser didn't start: %s" % BrowserEngine.status())
		quit(1)
		return
	var view = screen.current()
	await create_timer(0.5).timeout
	view.navigate(url)
	var deadline := Time.get_ticks_msec() + 20000
	while Time.get_ticks_msec() < deadline and (not view.has_frame() or view.is_loading() or not view.get_url().begins_with(url.get_slice("?", 0))):
		await process_frame
	# Trying the glass's look: --sharpen=-0.35, --brightness=1.0 (world_screen.gdshader's uniforms).
	for uniform in ["sharpen", "brightness", "highlight"]:
		if options.has(uniform):
			screen.material.set_shader_parameter(uniform, float(options[uniform]))
	var fullscreen: bool = options.has("fullscreen")
	if options.has("use") or fullscreen or options.has("time"):
		world.screen_use.enter(screen, true)
		while world.screen_use.easing():
			await process_frame
		if fullscreen:
			root.disable_3d = false
			world.screen_use.set_fullscreen(true)
		# The bar and its hint stay out of the picture (--chrome keeps them).
		if not options.has("chrome") and world.screen_use.get("bar_holder") != null:
			world.screen_use.bar_holder.visible = false
			world.screen_use.hint_box.visible = false
		if fullscreen:
			# The hint over a full-screen page goes by itself after a moment.
			await create_timer(world.screen_use.FULLSCREEN_HINT_SECONDS + 0.5).timeout
	for frame in int(options.get("settle", "90")):
		await process_frame
	await create_timer(1.0).timeout
	var stats := {}
	if options.has("time"):
		# The page animates; the upload's mean is the browser's own measure (main-thread milliseconds per changed frame).
		var seconds := float(options.get("seconds", "6"))
		var frames := 0
		var start := Time.get_ticks_usec()
		var before: Dictionary = view.get_stats()
		while Time.get_ticks_usec() - start < seconds * 1000000.0:
			await process_frame
			frames += 1
		var after: Dictionary = view.get_stats()
		stats = after.duplicate()
		stats["game_fps"] = frames / seconds
		stats["page_frames"] = int(after["frames"]) - int(before["frames"])
		print("SCREEN HD TIME %s: %s" % [options["time"], JSON.stringify(stats)])
	follow.call()
	await RenderingServer.frame_post_draw
	await RenderingServer.frame_post_draw
	var corners := []
	for corner in [Vector2(-0.5, 0.5), Vector2(0.5, 0.5), Vector2(0.5, -0.5), Vector2(-0.5, -0.5)]:
		var at: Vector3 = screen.global_transform * Vector3(corner.x * screen.panel_size.x, corner.y * screen.panel_size.y, WorldScreen.DEPTH)
		var p := eye.unproject_position(at)
		corners.append([p.x, p.y])
	var out := str(options.get("out", "user://screen-hd"))
	DirAccess.make_dir_recursive_absolute(out)
	var tag := str(options.get("tag", seat_name))
	# --frames=N: N frames in a row besides the picture (<tag>_<n>.png): how much the glass changes from one frame to the
	# next while the seated body breathes is its shimmer.
	for n in int(options.get("frames", "0")):
		# The head turning a hair (0.03 degrees, under a pixel) between frames, as a seated head does.
		if not options.has("still"):
			world.player.rotation.y += 0.0005
		follow.call()
		await RenderingServer.frame_post_draw
		film.get_texture().get_image().save_png("%s/%s_%d.png" % [out, tag, n])
	(root if fullscreen else film).get_texture().get_image().save_png("%s/%s.png" % [out, tag])
	var camera: Camera3D = world.player.camera
	var record := {"seat": seat_name, "screen": screen.screen_id, "corners": corners, "fov": camera.fov,
		"eye": [camera.global_position.x, camera.global_position.y, camera.global_position.z],
		"resolution": [view.get_frame_size().x, view.get_frame_size().y], "scale": screen.page_scale, "title": view.get_title(),
		"size": [size.x, size.y], "window": [root.size.x, root.size.y],
		"stats": stats if not stats.is_empty() else view.get_stats(),
		"gpu": ClassDB.class_call_static("BrowserEngine", "gpu_report") if ClassDB.class_has_method("BrowserEngine", "gpu_report") else {}}
	var file := FileAccess.open("%s/%s.json" % [out, tag], FileAccess.WRITE)
	file.store_string(JSON.stringify(record, "  "))
	file.close()
	print("SCREEN HD %s" % JSON.stringify(record))
	if world.screen_use.in_use():
		world.screen_use.leave()
		await create_timer(1.0).timeout
	process_frame.disconnect(follow)
	world.queue_free()
	await process_frame
	WorldScreen.parked.clear()
	BrowserEngine.stop()
	OS.kill(server)
	print("SCREEN HD DONE")
	quit(0)
