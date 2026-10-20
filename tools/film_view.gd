extends SceneTree
const Levels = preload("res://scripts/charter_levels.gd")  # the file's levels as the modes the server sends
## Films one named view of the Nordic world (tools/nordic_views.gd) for a few seconds with the camera held still, the
## world going on as in the game: the wind in the trees, the water, the gulls, the boat at its mooring, the fires, the
## ambience (docs/research/case_studies_life.md action 22: a still can't judge motion). Run it under
## Godot's Movie Maker, which steps the game by exactly 1/fps a frame however long each takes and mixes the sound in
## step with it; the pictures are drawn into a viewport of their own at exactly --size (a tiling window manager may
## resize the window mid-film) and saved one JPEG a frame; the movie keeps the sound (tools/review_motion.sh joins
## them):
##   godot --path . --write-movie <scratch>/Jetty.avi --fixed-fps 30 --script tools/film_view.gd -- --view=Jetty \
##       --frames=<scratch>/Jetty [--seconds=8] [--warm=2] [--size=1280x720] [--light=overcast|dusk] [--quality=ultra]
##       [--grants=charter|none] [--walk=<metres>] [--pace=1.6] [--force=fish,eagle,boat,traces,chimes]
##       [--track=<contractor id>[:<distance>]] [--camera=legacy] [--brisk] [--seed=N]
##       [--demo=turn:<contractor id>|climb:<contractor id>|route:<name>]
## With --track the camera follows that walking body from a few metres behind and to one side (eased, so it reads the
## body's own motion, not the camera's), the view named by --view only where it starts; --brisk shortens the residents'
## pauses to a few seconds so a short clip holds their walks (the movement review, DECISIONS 132).
## With --panel=<contractor id> the window is filmed with its interface (at --size if the window manager allows): a second into the clip that contractor's
## window opens (as E or its name would open it, growing out of its body) and three and a half seconds later it closes
## (the interface's continuity, case_studies_life.md action 17).
## With --walk the camera walks that far toward where it looks (eased in and out, at --pace m/s, from the start of the
## warm-up's end), carrying the player's body and eye with it, so the world answers as it does to someone walking: the
## bodies that notice you turn their heads (and nod when it stops), the footsteps sound on what is underfoot.
## The game's own world, offline (AGORA_PORT=1), the grant architecture of data/charter.json's grants as the shots show
## it, the interface hidden, the player's settings neither read nor written.
## With --server it is connected instead to the Agora server on AGORA_PORT, which must be a throwaway --fake one (it
## refuses the live server's 8765, or no port), and shows that server's records as they come (its charter's grants
## too); --mail-setup=<address> then saves that address in the Mailman's setup form a second into the film, as you
## would, so the desk reads and sorts the sample mailbox on camera (the Mailman filing it: DECISIONS 129); --seconds
## counts from when the server answered. The first --warm seconds (the beds fade
## in, the gulls spread out) are run but not saved; tools/review_motion.sh trims them from the sound. It prints
## "FILM <view> <frames>" and "FILM DONE", then quits (which finishes the movie).
const NordicViews = preload("res://tools/nordic_views.gd")
const Layout = preload("res://scripts/nordic/layout.gd")
const Quality = preload("res://scripts/nordic/quality.gd")
const NordicLight = preload("res://scripts/nordic/light.gd")
const RouteScenes = preload("res://tools/route_scenes.gd")
const FollowCamera = preload("res://tools/follow_camera.gd")

var options := {}

func _initialize() -> void:
	for arg in OS.get_cmdline_user_args():
		var parts := arg.trim_prefix("--").split("=", true, 1)
		options[parts[0]] = parts[1] if parts.size() > 1 else ""
	if options.has("server"):
		var port := OS.get_environment("AGORA_PORT")
		if port in ["", "8765"]:
			push_error("--server films only a throwaway --fake server: set AGORA_PORT to its port (never the live 8765).")
			quit(1)
			return
	else:
		OS.set_environment("AGORA_PORT", "1")
	run.call_deferred()

func run() -> void:
	if options.has("seed"):
		seed(int(options["seed"]))
	# A hidden window's frames are throttled while it waits for the display: never wait for it.
	DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
	var Settings = load("res://scripts/ui/settings.gd")
	Settings.use_file("")
	Settings.config().set_value("genesis", "follows", false)
	var world: Node3D = (load("res://scenes/nordic.tscn") as PackedScene).instantiate()
	root.add_child(world)
	world.ui.set_photo_mode(true)
	world.ui.finish_transitions()
	if options.has("server"):
		# The server's own records, its charter's grants among them; it has a moment to answer.
		var deadline := Time.get_ticks_msec() + 20000
		while not world.sidecar.is_ready() and Time.get_ticks_msec() < deadline:
			await process_frame
		if not world.sidecar.is_ready():
			push_error("The Agora server on AGORA_PORT didn't answer.")
			quit(1)
			return
	elif options.get("grants", "charter") != "none":
		show_grants(world)
	var quality := str(options.get("quality", "ultra"))
	world.set_graphics(quality)
	world.set_light(str(options.get("light", "overcast")))
	if world.player:
		world.player.process_mode = Node.PROCESS_MODE_DISABLED
	for frame in 3:
		await physics_frame
	var pixels := str(options.get("size", "1280x720")).split("x")
	# With --panel the window itself is filmed, the interface in it (a SubViewport can't hold the interface: its window
	# relayout recursed until the stack ran out); the window is asked for --size.
	var panel := str(options.get("panel", ""))
	var film: Viewport = root
	if panel != "":
		DisplayServer.window_set_size(Vector2i(int(pixels[0]), int(pixels[1])))
	else:
		var sub := SubViewport.new()
		sub.size = Vector2i(int(pixels[0]), int(pixels[1]))
		sub.render_target_update_mode = SubViewport.UPDATE_ALWAYS
		root.add_child(sub)
		Quality.tune_rendering(sub, NordicLight.quality_options({"quality": quality}))
		film = sub
	var camera := Camera3D.new()
	camera.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	camera.far = 6000.0
	camera.near = 0.05
	(world if panel != "" else film).add_child(camera)
	var view := str(options.get("view", "Jetty"))
	var found := NordicViews.resolve(view, world.get_node("Environment"), [(world.player as CollisionObject3D).get_rid()])
	if found.is_empty():
		push_error("No view %s." % view)
		quit(1)
		return
	camera.global_transform = found["transform"]
	camera.fov = float(found.get("fov", 70.0))
	camera.make_current()
	# The world's own window draws no 3D; the sound is heard from the film's camera (the window's listener, which
	# would otherwise be the player's camera at the arrival).
	root.disable_3d = panel == ""
	var ears := AudioListener3D.new()
	world.add_child(ears)
	ears.global_transform = camera.global_transform
	ears.make_current()
	if world.get("sky_display") != null:
		world.sky_display.eye_camera = camera
	load("res://scripts/nameplate.gd").eye = camera
	load("res://scripts/nordic/budget.gd").eye = camera
	# Frames a second: the movie's --fixed-fps.
	var rate := float(options.get("fps", "30"))
	var warm := int(round(float(options.get("warm", "2")) * rate))
	var count := int(round(float(options.get("seconds", "8")) * rate))
	var out := str(options.get("frames", ""))
	if out != "":
		DirAccess.make_dir_recursive_absolute(out)
	var walk := float(options.get("walk", "0"))
	var pace := float(options.get("pace", "1.6"))
	var start := camera.global_transform
	var heading := Vector3(-start.basis.z.x, 0.0, -start.basis.z.z).normalized()
	var Notice = load("res://scripts/characters/notice.gd")
	_carry(world, camera, Notice)
	_force(world, camera, str(options.get("force", "")))
	if str(options.get("panel", "")) != "":
		_panel(world, str(options["panel"]))
	if str(options.get("mail-setup", "")) != "":
		var address := str(options["mail-setup"])
		create_timer(float(options.get("warm", "2")) + 1.0).timeout.connect(func(): world.sidecar.save_mail_address(address))
	var route := {}
	if str(options.get("demo", "")).begins_with("route:"):
		# A staged walk (tools/route_scenes.gd), the camera on the body that walks it. The walkers' mesh is rebaked with
		# the rooms' furniture first, as in the game a second after load.
		var region: NavigationRegion3D = world.get_node("Environment/Navigation")
		var deadline := Time.get_ticks_msec() + 60000
		while not region.has_meta("refined") and Time.get_ticks_msec() < deadline:
			await process_frame
		for frame in 4:
			await process_frame
		route = RouteScenes.stage(world, str(options["demo"]).trim_prefix("route:"))
		if route.is_empty():
			push_error("Couldn't stage %s." % options["demo"])
			quit(1)
			return
		if not options.has("track"):
			options["track"] = route["track"]
	var tracked := _tracked(world, str(options.get("track", "")))
	if options.has("brisk"):
		world.residents.pauses = Vector2(2.0, 5.0)
	if str(options.get("demo", "")).begins_with("turn:"):
		_demo_turn(world, str(options["demo"]).trim_prefix("turn:"), float(options.get("warm", "2")) + 0.8)
	if str(options.get("demo", "")).begins_with("climb:"):
		_demo_climb(world, str(options["demo"]).trim_prefix("climb:"), float(options.get("warm", "2")) + 0.8)
	print("FILM %s %d" % [view, count])
	for frame in warm:
		await process_frame
		if route.has("tick"):
			route["tick"].call()
		if tracked:
			_follow(camera, ears, tracked, 1.0 / rate, frame == 0)
	var walked_for := walk / maxf(pace, 0.1) * 1.3 if walk > 0.0 else 0.0
	for index in count:
		if walk > 0.0:
			# Eased in and out (a smoothstep along the way: about --pace at its fastest... 1.5 times it).
			var u := clampf(index / rate / walked_for, 0.0, 1.0)
			var along := walk * u * u * (3.0 - 2.0 * u)
			var before := camera.global_position
			camera.global_position = start.origin + heading * along
			ears.global_transform = camera.global_transform
			Notice.eye_still = Notice.eye_still + 1.0 / rate if camera.global_position.distance_to(before) < 0.2 / rate else 0.0
			_carry(world, camera, Notice)
		if route.has("tick"):
			route["tick"].call()
		if tracked:
			_follow(camera, ears, tracked, 1.0 / rate, false)
		await RenderingServer.frame_post_draw
		if out != "":
			film.get_texture().get_image().save_jpg("%s/%04d.jpg" % [out, index], 0.92)
	if world.get("footsteps") != null:
		print("FILM STEPS %s" % world.footsteps.counts_by)
	print("FILM DONE")
	world.queue_free()
	await process_frame
	quit()

## --demo=turn:<contractor id>: the movement review's turning demo. That resident is held from its routine, stood at its
## Stand facing away from a spot 3.5 m along its floor, and after `at` seconds sent there (to arrive facing a little
## off where it first faced): it turns on the spot stepping round, its head leading, then walks and stops on the spot.
## Nothing here claims work: it is a body walking a few metres.
func _demo_turn(world: Node3D, who: String, at: float) -> void:
	var r = world.residents.residents.get(who)
	if r == null:
		return
	r.state = "held"
	var walker = r.walker
	var stand: Transform3D = r.stand
	var facing := stand.basis.get_euler().y
	var target := Vector3.INF
	for distance in [3.5, 3.0, 2.5]:
		for side in [PI / 2.0, -PI / 2.0]:
			var want: Vector3 = stand.origin + Vector3(sin(facing + side), 0.0, cos(facing + side)) * distance
			var floor: Vector3 = walker.nearest_floor(want)
			if not target.is_finite() and Vector2(floor.x - want.x, floor.z - want.z).length() < 0.1 and walker.clear_line(stand.origin, floor):
				target = floor
	if not target.is_finite():
		return
	var away := stand.origin - target
	walker.place(stand.origin, atan2(away.x, away.z))
	create_timer(at).timeout.connect(func(): walker.go_to(target, Callable(), false, false, facing))
	create_timer(at + 6.0).timeout.connect(func(): walker.go_to(stand.origin, Callable(), false, false, atan2(away.x, away.z)))

## --demo=climb:<contractor id>: the stair gait's demo (DECISIONS 140). That resident is held, stood on the post's deck
## at the head of the timber steps (Layout.DECK_STEPS), and after `at` seconds walks down them to the rock and, five
## seconds on, back up, so the clip shows the body on the stairs both ways. Nothing here claims work.
func _demo_climb(world: Node3D, who: String, at: float) -> void:
	var r = world.residents.residents.get(who)
	if r == null:
		return
	r.state = "held"
	var walker = r.walker
	var frame: Transform3D = Layout.deck_step_frame(Layout.DECK_STEPS[0])
	var top: Vector3 = walker.nearest_floor(frame * Vector3(0.0, 0.0, 1.2))
	var foot: Vector3 = walker.nearest_floor(frame * Vector3(0.0, -0.45, -2.4))
	var down := frame.basis * Vector3.FORWARD
	walker.place(top, atan2(down.x, down.z))
	create_timer(at).timeout.connect(func(): walker.go_to(foot, Callable(), false, false, atan2(down.x, down.z)))
	create_timer(at + 5.0).timeout.connect(func(): walker.go_to(top, Callable(), false, false, atan2(down.x, down.z)))

## The body --track names (a contractor id), and how far behind it the camera keeps.
var _track_distance := 5.5
var _world: Node3D

func _tracked(world: Node3D, what: String) -> Node3D:
	_world = world
	if what == "":
		return null
	var parts := what.split(":")
	if parts.size() > 1:
		_track_distance = float(parts[1])
	return world.bodies.get(parts[0]) as Node3D

## The camera on the tracked body: tools/follow_camera.gd (behind it and to one side, keeping it in sight past walls,
## rails, rock and the trees' crowns; --camera=legacy: as it was before DECISIONS 181, for a before and after).
var _camera_rig = null

func _follow(camera: Camera3D, ears: AudioListener3D, body: Node3D, delta: float, snap: bool) -> void:
	if _camera_rig == null:
		_camera_rig = FollowCamera.new(_world, _track_distance)
		_camera_rig.legacy = str(options.get("camera", "")) == "legacy"
	camera.global_transform = _camera_rig.step(body, delta, snap)
	ears.global_transform = camera.global_transform

## Rare things made to happen for the review (they otherwise come every few minutes): a fish jumping in front of the
## camera, the eagle up, the far boat setting out. `traces`: the honest traces from sample records (the offline test
## server's: a sample run of Builder's that finished a minute and a half ago, the sample mailbox read just now, and a
## figure walking away along the view on a sample errand), so they show in the sample look, chalk and clay, as the
## world would show those records. `chimes`: the glass tone's motifs rung from Builder one after another, so the review
## hears the palette (in the world only records ring them).
func _force(world: Node3D, camera: Camera3D, what: String) -> void:
	if what == "":
		return
	var sea := world.get_node_or_null("Environment/SeaLife")
	var birds := world.get_node_or_null("Environment/Birds")
	for event in what.split(","):
		match event:
			"fish":
				if sea:
					# Over open water ahead of the camera, a second or two into the film.
					var flat := Vector3(-camera.global_basis.z.x, 0.0, -camera.global_basis.z.z).normalized()
					var spot: Vector3 = sea.over_water(camera.global_position + flat * 16.0, 0.0, 4.0)
					if spot != Vector3.INF:
						create_timer(float(options.get("warm", "2")) + 1.5).timeout.connect(func(): sea.jump(spot))
			"eagle":
				if birds:
					birds.eagle_next = birds.clock
			"boat":
				if sea:
					sea.next_boat = sea.clock
			"traces":
				_sample_traces(world, camera)
			"chimes":
				var chimes = world.get("chimes")
				if chimes:
					var at := float(options.get("warm", "2")) + 0.6
					for motif in ["approval", "reply", "done", "mail"]:
						create_timer(at).timeout.connect(func(): chimes.ring(motif, "post" if motif == "mail" else "builder"))
						at += 1.8

## The interface drawn over the film, and a contractor's window opened and closed on it (see --panel).
func _panel(world: Node3D, who: String) -> void:
	var ui: CanvasLayer = world.ui
	ui.set_photo_mode(false)
	var warm := float(options.get("warm", "2"))
	create_timer(warm + 1.0).timeout.connect(func(): ui.show_contractor(who))
	create_timer(warm + 4.5).timeout.connect(func(): ui.close_panel())

## Sample records for the traces (see _force), and a figure walking away from the camera along its view, laying
## a sample's chalk prints.
func _sample_traces(world: Node3D, camera: Camera3D) -> void:
	var traces = world.get("traces")
	if traces == null:
		return
	var sidecar: Node = world.sidecar
	var now := Time.get_unix_time_from_system()
	var iso := func(seconds: float) -> String: return Time.get_datetime_string_from_unix_time(int(seconds)) + "+00:00"
	sidecar.runs["sample-film"] = {"id": "sample-film", "contractor_id": "builder", "status": "completed", "source": "sample",
		"title": "Sample run", "started_at": iso.call(now - 600.0), "finished_at": iso.call(now - 90.0)}
	sidecar.mail = {"status": {"state": "ready", "checked_at": iso.call(now - 45.0), "sample": true}, "counts": {}}
	traces.refresh()
	var flat := Vector3(-camera.global_basis.z.x, 0.0, -camera.global_basis.z.z).normalized()
	var start := camera.global_position - Vector3(0, 1.65, 0) + flat * 1.2
	var query := PhysicsRayQueryParameters3D.create(start + Vector3(0, 1.0, 0), start - Vector3(0, 3.0, 0))
	var hit := world.get_world_3d().direct_space_state.intersect_ray(query)
	if hit.is_empty():
		return
	start = hit["position"]
	var body: Node3D = NordicViews.stand_in(world.get_node("Environment"), "townsfolk", Transform3D(Basis.looking_at(-flat), start))
	if body == null:
		return
	traces.demo[body] = true
	if body.has_method("set_activity"):
		body.set_activity("walk")
	var tween := create_tween()
	tween.tween_property(body, "global_position", start + flat * 11.0, 9.5)

## The player's body under the film's camera and its eye at it (the residents greet the player's body; the bodies that
## notice you look at its eye).
func _carry(world: Node3D, camera: Camera3D, Notice) -> void:
	var player := world.get("player") as Node3D
	if options.has("track") or str(options.get("demo", "")).begins_with("route:"):
		# Following a body to watch how it moves: you are elsewhere (on the draft islet), so nobody stops to greet you.
		var islet := world.get_node_or_null("Environment/Places/draft-islet/Arrival") as Node3D
		if player and islet:
			player.global_position = islet.global_position
		return
	if player:
		player.global_position = camera.global_position - Vector3(0, 1.7, 0)
		var eye := player.get("camera") as Camera3D
		if eye:
			eye.global_transform = camera.global_transform
	Notice.eye = camera.global_position
	Notice.eye_look = -camera.global_basis.z

## The grant architecture as data/charter.json's grants would show it (tools/shot.gd show_grants()).
func show_grants(world: Node3D) -> void:
	var sidecar: Node = world.sidecar
	sidecar.set_process(false)
	var policy: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://data/charter.json"))
	var records: Array = []
	for record in world.seed["contractors"]:
		if not policy["grants"].has(record["id"]):
			continue
		records.append({"id": record["id"], "name": record["name"], "role": record.get("role", ""),
			"description": record.get("description", ""), "accent": record["accent"], "home_place_id": record["home_place_id"],
			"origin": "seed", "style": record["style"], "slot": -1, "created_by": null, "approved_at": null,
			"grants": Levels.modes(policy["grants"][record["id"]], policy["capabilities"])})
	sidecar.handle(JSON.stringify({"type": "ready", "live": false, "model": "offline-test", "contractors": []}))
	sidecar.handle(JSON.stringify({"type": "charter", "capabilities": policy["capabilities"],
		"delegation": policy["delegation"], "contractors": records}))
