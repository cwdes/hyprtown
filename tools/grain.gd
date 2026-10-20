extends SceneTree
## Films the Nordic world with the camera held still, frame after frame, to measure grain: what changes from one frame
## to the next when nothing but the wind and the water moves (DECISIONS 80, 84). tools/grain.py turns the frames into
## numbers. Needs a real window and a fixed frame time, so the wind and the anti-aliasing's history keep the game's pace:
##   godot --path . --fixed-fps 60 --script tools/grain.gd -- --views=Arrival,Hall,Jetty --out=/tmp/grain
##   uv run --with numpy --with pillow python tools/grain.py /tmp/grain
## Options: --views= (tools/nordic_views.gd's names, or the six baked cameras; default Arrival, Hall, Jetty),
## --quality=ultra (fast|high|ultra), --set=key=value,... (laid over that preset, as tools/shot.gd's), --light=overcast|dusk,
## --size=2560x1440, --frames=8 (consecutive frames kept per view), --settle=90 (frames drawn first), --tag=name (the
## files' prefix, default the quality). Writes <out>/<tag>_<view>_<n>.png and prints "GRAIN DONE". The world is the
## game's own (scenes/nordic.tscn) offline, everyone held still, the interface hidden, the settings untouched.
const NordicViews = preload("res://tools/nordic_views.gd")
const Quality = preload("res://scripts/nordic/quality.gd")
const NordicLight = preload("res://scripts/nordic/light.gd")

var options := {}

func _initialize() -> void:
	for arg in OS.get_cmdline_user_args():
		var parts := arg.trim_prefix("--").split("=", true, 1)
		options[parts[0]] = parts[1] if parts.size() > 1 else ""
	if DisplayServer.get_name() == "headless":
		push_error("grain.gd needs a real window: run without --headless.")
		quit(1)
		return
	run.call_deferred()

func run() -> void:
	DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
	OS.set_environment("AGORA_PORT", "1")
	var Settings = load("res://scripts/ui/settings.gd")
	Settings.use_file("")
	Settings.config().set_value("genesis", "follows", false)
	var world: Node3D = (load("res://scenes/nordic.tscn") as PackedScene).instantiate()
	root.add_child(world)
	world.residents.still = true
	world.couriers.still = true
	world.ui.set_photo_mode(true)
	world.ui.finish_transitions()
	var quality: String = options.get("quality", "ultra")
	world.set_graphics(quality)
	if options.has("light"):
		world.set_light(options["light"])
	var preset := {"quality": quality}
	for pair in (options.get("set", "") as String).split(",", false):
		var parts := pair.split("=", true, 1)
		preset[parts[0]] = str_to_var(parts[1])
	var environment: Node3D = world.get_node("Environment")
	if preset.size() > 1:
		NordicLight.set_quality(environment, preset, world.light)
	for frame in 3:
		await physics_frame
	var pixels := (options.get("size", "2560x1440") as String).split("x")
	var film := SubViewport.new()
	film.size = Vector2i(int(pixels[0]), int(pixels[1]))
	film.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	root.add_child(film)
	Quality.tune_rendering(film, NordicLight.quality_options(preset))
	var camera := Camera3D.new()
	camera.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	camera.far = 4000
	camera.near = 0.05
	film.add_child(camera)
	camera.make_current()
	if world.get("sky_display") != null:
		world.sky_display.eye_camera = camera  # The sky's low cloud is drawn from its eye.
	root.disable_3d = true
	var out: String = options.get("out", "/tmp/grain")
	DirAccess.make_dir_recursive_absolute(out)
	var tag: String = options.get("tag", quality)
	var exclude: Array[RID] = [(world.player as CollisionObject3D).get_rid()]
	var baked := {}
	for named in environment.get_node("Viewpoints").get_children():
		baked[String(named.name)] = named
	for name in (options.get("views", "Arrival,Hall,Jetty") as String).split(",", false):
		if baked.has(name):
			var view: Camera3D = baked[name]
			camera.global_transform = view.global_transform
			camera.fov = view.fov
		else:
			var resolved: Dictionary = NordicViews.resolve(name, environment, exclude)
			if resolved.is_empty():
				push_error("No view %s." % name)
				continue
			var named: Camera3D = resolved.get("camera")
			camera.global_transform = named.global_transform if named else resolved["transform"]
			camera.fov = named.fov if named else resolved["fov"]
		for frame in int(options.get("settle", "90")):
			await process_frame
		for index in int(options.get("frames", "8")):
			await RenderingServer.frame_post_draw
			film.get_texture().get_image().save_png("%s/%s_%s_%d.png" % [out, tag, name, index])
		print("GRAIN %s" % name)
	print("GRAIN DONE")
	world.queue_free()
	await process_frame
	quit(0)
