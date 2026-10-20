extends SceneTree
## Films a walk through the Nordic world at the player's pace, one picture a frame, to see what appears, disappears or
## flickers as you move (pop-in: a level of detail swapping, ground cover thinning, a light fading). Needs a real window;
## run it with a fixed frame time so the wind, the anti-aliasing's history and the walk all keep the same pace:
##   godot --path . --fixed-fps 60 --script tools/walk_film.gd -- --route=lodge_post --out=/tmp/film
## Options: --route=lodge_post|lodge_hall|plot_north|plot_south|hall_landing (a list, or all), --size=960x540,
## --quality=ultra (fast|high|ultra), --set=key=value,... (laid over that preset), --light=overcast|dusk, --speed=5 (m/s), --every=1 (keep every nth frame),
## --start=0 and --metres=0 (a stretch of the route; 0 is all of it), --format=jpg|png, --taa=off (to count
## pops: the anti-aliasing's history smears a pop over a few frames).
## It writes <out>/<route>_<frame>.<ext> and prints "FILM <route> <frames>"; tools/film_pops.py counts what popped
## between frames. With --pairs each step is drawn a second time, as <route>_<frame>_last.<ext>, with the forest's
## levels of detail and thinning chosen from the step before (Forest.set_lod_eye) and time stopped, so the two differ
## by exactly what that step's changes of level did (tools/film_pops.py --pairs measures it). The world is the game's own (scenes/nordic.tscn) offline, everyone held still, the interface hidden.
const NordicViews = preload("res://tools/nordic_views.gd")
const Quality = preload("res://scripts/nordic/quality.gd")
const NordicLight = preload("res://scripts/nordic/light.gd")
const Forest = preload("res://scripts/nordic/forest.gd")
const EYE := 1.65

var options := {}

func _initialize() -> void:
	for arg in OS.get_cmdline_user_args():
		var parts := arg.trim_prefix("--").split("=", true, 1)
		options[parts[0]] = parts[1] if parts.size() > 1 else ""
	if DisplayServer.get_name() == "headless":
		push_error("walk_film.gd needs a real window: run without --headless.")
		quit(1)
		return
	run.call_deferred()

## A route's points (a NAN height is found under it).
static func route(name: String) -> PackedVector3Array:
	match name:
		"lodge_post":
			return NordicViews.join(NordicViews.way("east"), NordicViews.way("post"))
		"lodge_hall":
			return NordicViews.join(NordicViews.way("west").slice(0, 4), NordicViews.way("hall"))
		"hall_landing":
			var back := NordicViews.reverse(NordicViews.way("hall"))
			var west := NordicViews.way("west")
			back.append(west[west.size() - 1])
			return back
		"plot_north":
			return NordicViews.join(NordicViews.path("north"), NordicViews.path("northwest"), 1)
		"plot_south":
			return NordicViews.path("south")
	return PackedVector3Array()

const ROUTES := ["lodge_post", "lodge_hall", "plot_north", "plot_south", "hall_landing"]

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
	# --set=key=value,...: keys laid over the quality's preset, as tools/shot.gd's and tools/bench.gd's.
	var preset := {"quality": quality}
	for pair in (options.get("set", "") as String).split(",", false):
		var parts := pair.split("=", true, 1)
		preset[parts[0]] = str_to_var(parts[1])
	if preset.size() > 1:
		NordicLight.set_quality(world.get_node("Environment"), preset, world.light)
	for frame in 3:
		await physics_frame
	var environment: Node3D = world.get_node("Environment")
	var pixels := (options.get("size", "960x540") as String).split("x")
	var film := SubViewport.new()
	film.size = Vector2i(int(pixels[0]), int(pixels[1]))
	film.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	root.add_child(film)
	Quality.tune_rendering(film, NordicLight.quality_options(preset))
	# --pairs: each step drawn twice, the second time with the forest's levels chosen from the step before (the
	# difference is what changing level did), with time stopped so nothing else moves between the two.
	var pairs := options.has("pairs")
	if pairs:
		options["taa"] = "off"
		Engine.time_scale = 0.0
	if options.get("taa", "") == "off":
		# For counting pops (tools/film_pops.py): the anti-aliasing's history turns a pop into a fade over a few frames.
		film.use_taa = false
		if film.scaling_3d_mode == Viewport.SCALING_3D_MODE_FSR2:
			film.scaling_3d_mode = Viewport.SCALING_3D_MODE_BILINEAR
			film.scaling_3d_scale = 1.0
	var camera := Camera3D.new()
	camera.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	camera.fov = (world.player.camera as Camera3D).fov
	camera.far = (world.player.camera as Camera3D).far
	camera.near = (world.player.camera as Camera3D).near
	film.add_child(camera)
	camera.make_current()
	root.disable_3d = true
	NordicViews._space = environment.get_world_3d().direct_space_state
	NordicViews._exclude = [(world.player as CollisionObject3D).get_rid()]
	var out: String = options.get("out", "/tmp/film")
	DirAccess.make_dir_recursive_absolute(out)
	var speed := float(options.get("speed", "5"))
	var every := maxi(1, int(options.get("every", "1")))
	var step := speed / float(Engine.physics_ticks_per_second)
	var ext: String = options.get("format", "jpg")
	var names: Array = ROUTES if options.get("route", "all") == "all" else Array((options.get("route", "") as String).split(",", false))
	for name: String in names:
		var points := route(name)
		if points.is_empty():
			push_error("No route %s: %s." % [name, ", ".join(ROUTES)])
			continue
		var total := NordicViews.length(points)
		var start := float(options.get("start", "0"))
		var metres := float(options.get("metres", "0"))
		var finish := total if metres <= 0.0 else minf(total, start + metres)
		var eye := NordicViews.stand(NordicViews.along(points, start), EYE)
		var target := NordicViews.stand(NordicViews.along(points, start + 10.0), EYE)
		# Settle: the anti-aliasing's history, the global illumination and the sky in place before the first frame.
		camera.global_transform = Transform3D(Basis.looking_at(target - eye + Vector3(0, -0.6, 0)), eye)
		for frame in 90:
			await process_frame
		var at := start
		var index := 0
		var kept := 0
		var last_eye := eye
		while at <= finish:
			var ground := NordicViews.stand(NordicViews.along(points, at), EYE)
			# The eye follows the floor smoothly (as the player's capsule does), and looks 10 m ahead along the way.
			eye = Vector3(ground.x, lerpf(eye.y, ground.y, 0.25), ground.z)
			var ahead := NordicViews.stand(NordicViews.along(points, at + 10.0), EYE)
			target = target.lerp(ahead, 0.08)
			var look := target - eye
			look.y = minf(look.y, 0.0) - 0.6
			camera.global_transform = Transform3D(Basis.looking_at(look), eye)
			if pairs and index % every == 0:
				# The same picture with the forest's levels chosen from the last step's eye: the difference is exactly
				# what this step's changes of level (and thinning) did to the picture. Drawn once more as it is first:
				# what differs between two draws of the very same picture (shadows and global illumination settling
				# after a move) is left out of the count.
				await RenderingServer.frame_post_draw
				save(film.get_texture().get_image(), "%s/%s_%04d_again.%s" % [out, name, kept, ext], ext)
				Forest.set_lod_eye(last_eye)
				await RenderingServer.frame_post_draw
				save(film.get_texture().get_image(), "%s/%s_%04d_last.%s" % [out, name, kept, ext], ext)
				Forest.set_lod_eye(Vector3.ZERO, false)
			# One frame drawn per step, as in play: the next step is set as soon as this one is drawn.
			await RenderingServer.frame_post_draw
			if index % every == 0:
				save(film.get_texture().get_image(), "%s/%s_%04d.%s" % [out, name, kept, ext], ext)
				kept += 1
			last_eye = eye
			at += step
			index += 1
		print("FILM %s %d frames, %.1f m" % [name, kept, finish - start])
	world.queue_free()
	await process_frame
	quit(0)

static func save(image: Image, path: String, ext: String) -> void:
	if ext == "png":
		image.save_png(path)
	else:
		image.save_jpg(path, 0.92)
