extends SceneTree
const Levels = preload("res://scripts/charter_levels.gd")  # the file's levels as the modes the server sends
## Look-development harness: build ONE world module (or a whole scene) in the shared light,
## photograph it from several cameras, and write a contact sheet you can read in one go.
## Needs a real window (not --headless). Example:
##
##   godot --path . --resolution 1600x1000 --script tools/shot.gd -- \
##       --build=res://tools/previews/nordic_rocks.gd --out=/tmp/rocks \
##       --cam="0,2.2,7 > 0,0.4,0 @50" --cam="-4.5,1.4,2.6 > -4.5,0.5,0 @45"
##
## `--build` is a script with `static func build(stage: Node3D) -> void` that adds the module
## under test (at the origin, or wherever it belongs). Every `--cam="x,y,z > tx,ty,tz @fov"`
## adds a photo. Writes <out>_0.png, <out>_1.png ... and <out>_sheet.jpg (all photos tiled).
## Other options: --wait=60 (frames before each photo), --seconds=0.5 (real seconds to settle,
## because macOS throttles background windows), --look=none|res://path.gd (no light, or another look script; by default
## scripts/nordic/light.gd's), --light=overcast|dusk (one of its lights instead of the default the scene was made in),
## --quality=fast|high|ultra (one of the look's quality presets, with the window's anti-aliasing and render scale; without
## it the window keeps the project's own), --set=ssil=false,sdfgi_energy=0.8 (keys laid over that preset),
## --stats (print triangles, draw calls, nodes), --tile=800x500 (contact-sheet tile size),
## --fov=70 (default fov for cameras without @), --time=0 (seconds of animation to run first).
## For the Agora server's sandboxed renders: --window=1280x800 (a small window instead of the project's maximized
## one), --scene=res://scenes/nordic_environment.scn (photograph a saved
## scene instead of building: far faster in a window), --cam="view:Overview" (a named camera under a Viewpoints
## node), --format=jpg, --max-width=1568 (shrink wider photos), --sheet=none (no contact sheet: it needs another
## program, which the sandbox refuses). It prints "VIEWS a,b,c", "SHOT <path>" and finally "SHOTS DONE".
## --size=1920x1080 renders every photo at exactly that size, whatever size the window is (the compositor may tile it),
## through a viewport of its own, tuned for --quality as the window is. A camera with an environment of its own (the
## Nordic plan view) keeps it. The baked scene (scenes/nordic_environment.scn) grows its forest (scripts/nordic/forest.gd),
## as the game does.
##
## The Nordic world's judging (tools/review_nordic.sh runs this; docs/NORDIC_LAYOUT.md, Checking it):
##   --world              photograph the game's own world (scenes/nordic.tscn, offline: AGORA_PORT=1), with
##                        what it adds at runtime (the homes' interiors, the forest, the cast), everyone
##                        held at their Stand and homes, the interface hidden, the player's settings untouched
##   --clouds=SECONDS     in --world: the sky's low cloud held at this clock, to photograph the sky display clear or veiled
##   --grants=charter|all|none   in --world: the grant architecture of data/charter.json's grants (the jetty, the boat,
##                        the mast, the ask lamps; the default), that and the draft islet's formwork for a made-up
##                        pending draft (all), or none (offline, nothing shows)
##   --mail=sample        in --world: the offline test model's made-up mailbox (3 important, 8 can wait, 41
##                        promotions), fed through the connection as the grants are, so the mail room and the sky
##                        display show sample counts (labelled as a sample there); without it the mail desk is unknown
##   --lab=FILE           in --world: the Lab lead in the charter as its charter change would put it, and the lab as the
##                        Agora server's `lab` message in FILE says (tools/lab_sample_snapshot.py: the sample project)
##   --server=PORT        in --world: connect to a throwaway --fake Agora server on PORT (its AGORA_HOME set, never
##                        8765), so the agent screens show its pages (SAMPLE); with --stand each view waits until
##                        the screens it can see have drawn their page
##   --runs=sample        in --world: Builder's sample run under way (labelled a sample), for the sky display's agents and
##                        Builder lines
##   --group=ref,route,interior,detail,cast,sky,views|all   the named views of those groups (tools/nordic_views.gd: one
##                        per reference image, eye-level walks, interiors, close-ups, the cast, the sky display; views:
##                        the six baked cameras), in a Nordic scene or world; --cam=view:<name> takes any one of them
##   --light=both         every light in turn (the Nordic world's overcast and dusk); also a list: --light=overcast,dusk
##   --albedo             the albedo check (LOOK_PLAYBOOK action 3): every photo drawn unlit (each surface's own colour,
##                        no light, fog, glow or grade; the sky a flat magenta that is left out), and for each an
##                        "ALBEDO <photo> dark=..% bright=..% median=.." line: the share of the surfaces darker than sRGB
##                        ALBEDO_FLOOR or brighter than ALBEDO_CEILING (Lagarde 2011; the PBR guide: diffuse colour in about
##                        30 to 240), and a copy, <photo>_flags.png, with those pixels painted blue (dark) and red (bright).
##                        It also prints "ALBEDO material <name> <sRGB mean>" for the Nordic world's shared surfaces
##                        (photograph x tint), so they can be set against each other (the decking under the concrete).
##   --skymask            beside each photo a 160 by 90 mask of where it shows the backdrop (<photo>.sky.png: the sky,
##                        the far ranges, the cloud; sky_mask()), for the squint check (tools/value_check.sh)
##   --files=name         name the photos after their views: <out>_<view>_<light>.<ext> (the default with --group;
##                        cameras given as numbers keep <out>_<index>)
##   --cam="place:<words>|<side>|<metres>"   a camera on a named place (scripts/nordic/places.gd: "lodge front stair",
##                        "my house", "the post jetty"), from a side (north, south, east, west, front, back, left, right,
##                        above, inside; empty: its front) at a distance (empty: enough to frame it), at eye level on the
##                        floor someone would stand on; also "place:lodge front stair from west 6m". It prints "PLACES
##                        a,b,c" once, then "PLACE <index> <name>" for each it found, or "NOPLACE <index> <words>"
##   --cam="<camera>|<state>"   any camera with the world in another state (scripts/nordic/switches.gd: the office's
##                        lights and blinds; a time of day, day or dusk), items split by commas: "view:interior_home_office|
##                        lights off, dusk", or after a place's own three fields, "place:lodge office|||lights off, blinds
##                        down" (by hand also "place:lodge office|lights off"). In --world, set at once before that photo;
##                        a camera without a state sees the world as it started. It prints "SWITCHES office lights
##                        on|off,…" once, then "STATE <index> <what the photo shows switched>" for each camera with a
##                        state, and "NOSTATE <index> <item>" for each item that nothing switches that way
const NordicViews = preload("res://tools/nordic_views.gd")
const Places = preload("res://scripts/nordic/places.gd")
const Switches = preload("res://scripts/nordic/switches.gd")
const Nameplate = preload("res://scripts/nameplate.gd")
const NordicBudget = preload("res://scripts/nordic/budget.gd")

var options := {}
var cameras: Array[Dictionary] = []
## The game's world (scripts/world.gd) in --world, else null; the Nordic Environment photographed, else null.
var world: Node3D
var nordic: Node3D
var preset := {}
var lit_with := ""

func _initialize() -> void:
	for arg in OS.get_cmdline_user_args():
		var parts := arg.trim_prefix("--").split("=", true, 1)
		var value: String = parts[1] if parts.size() > 1 else ""
		if parts[0] == "cam":
			cameras.append(parse_camera(value))
		else:
			options[parts[0]] = value
	if DisplayServer.get_name() == "headless":
		push_error("shot.gd needs a real window: run without --headless.")
		quit(1)
		return
	if options.has("still"):
		# --still: time stands still from the start (the shaders' TIME, the wind, the water, the clouds, every _process),
		# so two runs draw the same frame and a before/after pixel difference shows only what changed.
		Engine.time_scale = 0.0
	run.call_deferred()

func parse_camera(text: String) -> Dictionary:
	# A state after the camera's last "|": a place's fourth field (or its second, by hand), any other camera's second.
	var fields := text.split("|")
	var state := ""
	if fields.size() == (4 if text.begins_with("place:") else 2) or (text.begins_with("place:") and fields.size() == 2):
		state = fields[fields.size() - 1]
		text = "|".join(fields.slice(0, fields.size() - 1))
	var camera := _camera(text)
	if state.strip_edges() != "":
		camera["state"] = Switches.parse(state)
	return camera

func _camera(text: String) -> Dictionary:
	if text.begins_with("view:"):
		return {"view": text.trim_prefix("view:").strip_edges()}
	if text.begins_with("place:"):
		return {"place": Places.parse(text)}
	var fov := float(options.get("fov", "70"))
	if "@" in text:
		var split := text.split("@")
		text = split[0]
		fov = float(split[1])
	var ends := text.split(">")
	return {"at": vec(ends[0]), "target": vec(ends[1]), "fov": fov}

func vec(text: String) -> Vector3:
	var numbers := text.strip_edges().split(",")
	return Vector3(float(numbers[0]), float(numbers[1]), float(numbers[2]))

func run() -> void:
	# With vsync a window the compositor never shows (a hidden workspace, as for agents' renders on the Linux PC) waits
	# for a vertical blank that never comes, and the photos after the first are never taken.
	DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
	if options.has("window"):
		# The project opens maximized; a render that covers the user's screen would be rude.
		var size := (options["window"] as String).split("x")
		DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_WINDOWED)
		DisplayServer.window_set_size(Vector2i(int(size[0]), int(size[1])))
		DisplayServer.window_set_position(Vector2i(80, 80))
		for frame in 3:
			await process_frame
	var stage := Node3D.new()
	stage.name = "Stage"
	root.add_child(stage)
	var look: String = options.get("look", "on")
	if look == "on" and not options.has("world"):
		load("res://scripts/nordic/light.gd").apply(stage)
	elif look != "none" and look != "on":
		load(look).apply(stage)  # another look script, e.g. a work-in-progress copy
	if options.has("build"):
		load(options["build"]).build(stage)
	if options.has("scene"):
		var scene := (load(options["scene"]) as PackedScene).instantiate()
		var is_nordic: bool = scene.get_meta("world", "") == "nordic"
		stage.add_child(scene)
		# The baked world grows its forest when it loads, as the game does (scripts/nordic/forest.gd).
		if is_nordic:
			load("res://scripts/nordic/forest.gd").grow(scene)
	if options.has("world"):
		if not await open_world(stage):
			quit(1)
			return
		if options.has("server"):
			# The server's `ready` (where its screen pages are) and its records, before the first photo.
			var connected := Time.get_ticks_msec() + 20000
			while Time.get_ticks_msec() < connected and (not world.sidecar.is_ready() or str(world.sidecar.screen_pages) == ""):
				await process_frame
			await create_timer(2.0).timeout
	nordic = find_nordic(stage)
	# The light(s) to photograph in: --light=both is every light of the scene's own table.
	var lights := light_passes(stage)
	# The look's light over everything built or loaded: --light=dusk for dusk. A module built in the shared light gets
	# the default one again once it exists, so its lamps are dimmed by day as in the bake.
	if lights[0] != "" or (look == "on" and options.has("build")):
		apply_light(stage, lights[0])
	# --quality=ultra: the look's preset over every light it finds, and the window tuned as the game tunes its own.
	if options.has("quality"):
		var Quality = load("res://scripts/nordic/quality.gd")
		preset = {"quality": options["quality"]}
		for pair in (options.get("set", "") as String).split(",", false):
			var parts := pair.split("=", true, 1)
			preset[parts[0]] = str_to_var(parts[1])
		if nordic:
			# The Nordic world anti-aliases its own way (scripts/nordic/light.gd's QUALITY_KEYS).
			preset = load("res://scripts/nordic/light.gd").quality_options(preset)
		apply_quality(stage)
		Quality.tune_rendering(root, preset)
	var views := {}
	for holder in stage.find_children("Viewpoints", "", true, false):
		for named in holder.get_children():
			if named is Camera3D:
				views[String(named.name)] = named
	var listed := PackedStringArray(views.keys())
	if nordic:
		for name in NordicViews.names("all") + NordicViews.building_views():
			if not views.has(name):
				listed.append(name)
	print("VIEWS ", ",".join(listed))
	if nordic:
		print("PLACES ", ",".join(Places.names()))
	# The world's switchable things as it started, so a camera without a state sees it so after one with.
	var started := Switches.start(self)
	if nordic:
		print("SWITCHES ", ",".join(Switches.listed(self)))
	var switched := false
	for group in (options.get("group", "") as String).split(",", false):
		if group != "all" and not NordicViews.GROUPS.has(group):
			push_error("No group %s: %s or all." % [group, ", ".join(NordicViews.GROUPS)])
			quit(1)
			return
		for name in NordicViews.names(group):
			if not cameras.any(func(c): return c.get("view", "") == name):
				cameras.append({"view": name})
	if cameras.is_empty():
		cameras.append({"at": Vector3(0, 1.7, 12), "target": Vector3(0, 1.5, 0), "fov": 70.0})
	var camera := Camera3D.new()
	camera.name = "ShotCamera"
	var target: Viewport = root.get_viewport()
	if options.has("size"):
		var pixels := (options["size"] as String).split("x")
		var frame := SubViewport.new()
		frame.name = "ShotFrame"
		frame.size = Vector2i(int(pixels[0]), int(pixels[1]))
		frame.render_target_update_mode = SubViewport.UPDATE_ALWAYS
		root.add_child(frame)
		frame.add_child(camera)
		target = frame
		if world:
			# The game's own window would draw the world a second time from the player's eye, for nothing.
			root.disable_3d = true
	else:
		stage.add_child(camera)
	if not preset.is_empty() and target != root.get_viewport():
		load("res://scripts/nordic/quality.gd").tune_rendering(target, preset)
	if options.has("albedo"):
		target.debug_draw = Viewport.DEBUG_DRAW_UNSHADED
		print_material_albedo()
	if options.has("time"):
		await create_timer(float(options["time"]), true, false, options.has("still")).timeout
	var files: PackedStringArray = []
	var out: String = options.get("out", "user://shot")
	var jpg: bool = options.get("format", "png") == "jpg"
	var by_name: bool = options.get("files", "name" if options.has("group") else "index") == "name"
	var exclude: Array[RID] = []
	if world and world.get("player") is CollisionObject3D:
		exclude.append((world.get("player") as CollisionObject3D).get_rid())
	for pass_light in lights:
		for index in cameras.size():
			var view: Dictionary = cameras[index]
			var name: String = view.get("view", "")
			var light: String = pass_light
			var staged: Array[Node] = []
			var resolved := {}
			var where := ""  # the place a state's lights and blinds are in by default
			if view.has("place"):
				var asked: Dictionary = view["place"]
				var found := Places.find(asked["words"]) if nordic != null else ""
				if found == "":
					if pass_light == lights[0]:
						print("NOPLACE %d %s" % [index, asked["words"]])
					continue
				# The navigation mesh tells floor from roofs and rails once it has synced, a few frames in.
				for frame in 120:
					if Places.ready(nordic):
						break
					await physics_frame
				resolved = Places.camera(found, asked["side"], asked["metres"], nordic, exclude)
				where = found
				if pass_light == lights[0]:
					print("PLACE %d %s" % [index, found])
			if view.has("view"):
				var named: Camera3D = views.get(name)
				if named == null and nordic != null and NordicViews.has(name):
					# A view judged in a light of its own (a lamp at dusk) is taken once, in that light.
					var own: String = NordicViews.LIGHTS.get(name, "")
					if own != "" and own != pass_light and (lights.has(own) or pass_light != lights[0]):
						continue
					if own != "":
						light = own
					staged = NordicViews.stage(name, nordic)
					# The generic building and plot views are place cameras, which tell floor from roofs and rails
					# once the navigation mesh has synced, a few frames in.
					for frame in 120:
						await physics_frame
						if frame >= 1 and Places.ready(nordic):
							break
					resolved = NordicViews.resolve(name, nordic, exclude)
					named = resolved.get("camera")
				if named == null and resolved.is_empty():
					for node in staged:
						node.queue_free()
					if pass_light == lights[0]:
						print("NOVIEW %d %s" % [index, name])
					continue
				for room: String in Places.ROOMS:
					if name in [Places.ROOMS[room][1], Places.ROOMS[room][2]]:
						where = room
			# A state's time of day: that light for this photo, taken once.
			var state: Dictionary = view.get("state", {})
			if state.get("time", "") != "":
				if pass_light != lights[0]:
					for node in staged:
						node.queue_free()
					continue
				light = Switches.TIMES[state["time"]]
			if light != lit_with and light != "":
				apply_light(stage, light)
				apply_quality(stage)
				# The sky's radiance and the global illumination settle into the new light.
				await create_timer(1.0, true, false, options.has("still")).timeout
			# The world's switches as this camera's state has them (else as it started), then a second to settle.
			if nordic and (not state.is_empty() or switched):
				var applied := Switches.apply(self, state, where, started)
				switched = not state.is_empty()
				if pass_light == lights[0] and not state.is_empty():
					var shows: PackedStringArray = applied["set"]
					if state.get("time", "") != "":
						shows.append(state["time"])
					print("STATE %d %s" % [index, ",".join(shows)])
					for said: String in Array(applied["missing"]) + Array(state.get("bad", [])):
						print("NOSTATE %d %s" % [index, said])
				if applied["changed"]:
					await create_timer(1.0, true, false, options.has("still")).timeout
			if view.has("view"):
				var named: Camera3D = views.get(name)
				if named == null:
					named = resolved.get("camera")
				if named != null:
					camera.global_transform = named.global_transform
					camera.fov = named.fov
					camera.projection = named.projection
					camera.size = named.size
					camera.environment = named.environment
				else:
					camera.global_transform = resolved["transform"]
					camera.fov = resolved["fov"]
					var ortho: float = resolved.get("ortho", 0.0)
					camera.projection = Camera3D.PROJECTION_ORTHOGONAL if ortho > 0.0 else Camera3D.PROJECTION_PERSPECTIVE
					camera.size = maxf(ortho, 1.0)
					camera.environment = clear_air() if not resolved.get("haze", true) else null
					var shift: float = resolved.get("shift", 0.0)
					if ortho <= 0.0 and shift != 0.0:
						# A level camera with a shifted lens (an architectural photographer's shift lens): the frustum
						# moved up by `shift` of the frame's height, so verticals stay parallel (art_direction.md 16).
						camera.projection = Camera3D.PROJECTION_FRUSTUM
						camera.near = 0.05
						camera.size = 2.0 * camera.near * tan(deg_to_rad(camera.fov) * 0.5)
						camera.frustum_offset = Vector2(0.0, shift * camera.size)
				if not resolved.is_empty() and not resolved.get("floor", true):
					print("NOFLOOR %s (no floor found under the eye; the layout's height stands in)" % name)
			elif view.has("place"):
				camera.global_transform = resolved["transform"]
				camera.fov = resolved["fov"]
				camera.projection = Camera3D.PROJECTION_PERSPECTIVE
				camera.environment = null
			else:
				camera.global_position = view["at"]
				camera.look_at(view["target"], Vector3.UP)
				camera.fov = view["fov"]
				camera.projection = Camera3D.PROJECTION_PERSPECTIVE
				camera.environment = null
			if options.has("albedo"):
				camera.environment = albedo_air()
			camera.far = 4000
			camera.near = 0.05
			camera.make_current()
			if options.has("stand") and world and world.get("player") != null:
				# --stand (with --world): the player stands under each camera, looking where it looks, so what shows by
				# distance and by facing (nameplates' state words and ask cards) shows as it would to someone there.
				var ahead := -camera.global_basis.z
				world.player.teleport_to(camera.global_position - Vector3(0, 1.6, 0), camera.global_position + ahead * 10.0)
			Nameplate.eye = camera  # The plates face this camera: it renders in a viewport of its own.
			if world and world.get("sky_display") != null:
				world.sky_display.eye_camera = camera  # The sky's low cloud is drawn from its eye.
			NordicBudget.eye = camera  # What the Nordic world culls by its eye (scripts/nordic/budget.gd) follows it too.
			await create_timer(float(options.get("seconds", "0.5")), true, false, options.has("still")).timeout
			if options.has("server") and world:
				await screens_drawn(camera)
			for frame in int(options.get("wait", "60")):
				await process_frame
			await RenderingServer.frame_post_draw
			var image := target.get_texture().get_image()
			var flags: Image = null
			if options.has("albedo"):
				flags = albedo_flags(image, name if name != "" else str(index))
			for node in staged:
				node.queue_free()
			var widest := int(options.get("max-width", "0"))
			if widest > 0 and image.get_width() > widest:
				image.resize(widest, roundi(image.get_height() * float(widest) / image.get_width()), Image.INTERPOLATE_LANCZOS)
			var path := "%s_%d" % [out, index]
			if by_name and name != "":
				path = "%s_%s" % [out, name]
			if (by_name and lit_with != "") or lights.size() > 1:
				path += "_" + lit_with
			path += ".jpg" if jpg else ".png"
			if jpg:
				image.save_jpg(path, float(options.get("jpg-quality", "0.85")))
			else:
				image.save_png(path)
			print("SHOT ", path)
			files.append(path)
			if flags != null:
				flags.save_png(path.get_basename() + "_flags.png")
			if options.has("skymask"):
				sky_mask(camera, float(image.get_width()) / image.get_height()).save_png(path.get_basename() + ".sky.png")
	print("SHOTS DONE")
	if options.has("stats"):
		print("STATS triangles=%d draw_calls=%d objects=%d nodes=%d meshes=%d fps=%d" % [
			RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_PRIMITIVES_IN_FRAME),
			RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_DRAW_CALLS_IN_FRAME),
			RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_OBJECTS_IN_FRAME),
			stage.find_children("*", "", true, false).size(),
			stage.find_children("*", "MeshInstance3D", true, false).size(),
			Engine.get_frames_per_second()])
	if files.size() > 0 and options.get("sheet", "") != "none":
		var tile := (options.get("tile", "800x500") as String).split("x")
		var columns := 1 if files.size() == 1 else 2
		var args: PackedStringArray = ["-tile", "%dx" % columns, "-geometry", "%sx%s+2+2" % [tile[0], tile[1]], "-background", "#111"]
		var sheet := "%s_sheet.jpg" % out
		var command: PackedStringArray = files.duplicate()
		command.append_array(args)
		command.append(sheet)
		var montage := "/opt/homebrew/bin/montage" if FileAccess.file_exists("/opt/homebrew/bin/montage") else "montage"
		OS.execute(montage, command)
		print("SHEET ", sheet)
	stage.free()
	quit(0)

## The game's world (`--world`: scenes/nordic.tscn, run by scripts/world.gd) on the stage, offline, as a visitor
## would see it but held still: everyone at their Stand (residents), the interface hidden.
## The user's saved settings are neither read nor written (an in-memory set: Genesis doesn't follow the player off).
func open_world(stage: Node3D) -> bool:
	if not ResourceLoader.exists("res://scenes/nordic_environment.scn"):
		push_error("The world isn't baked: godot --headless --path . --script tools/bake_environment.gd")
		return false
	# --server=PORT: a throwaway --fake Agora server's port (never the owner's live 8765, and only with an AGORA_HOME
	# of its own), so the world's agent screens show that server's pages; else never talk to a running Agora server.
	var port := int(options.get("server", "0"))
	var home := OS.get_environment("AGORA_HOME")
	if port > 0 and (port == 8765 or home == "" or home.simplify_path() == OS.get_environment("HOME").path_join(".agent-agora")):
		push_error("--server needs a throwaway --fake server's port (not 8765) and its own AGORA_HOME.")
		return false
	OS.set_environment("AGORA_PORT", str(port) if port > 0 else "1")
	var Settings = load("res://scripts/ui/settings.gd")
	Settings.use_file("")
	Settings.config().set_value("genesis", "follows", false)
	world = (load("res://scenes/nordic.tscn") as PackedScene).instantiate()
	stage.add_child(world)
	# Before anyone takes a first step.
	world.residents.still = true
	world.couriers.still = true
	if world.get("council_residents") != null:
		world.council_residents.hold(true)  # the council's members at their corners (DECISIONS 195)
	world.ui.set_photo_mode(true)
	world.ui.finish_transitions()
	var grants: String = options.get("grants", "charter")
	if grants != "none" and world.get("grants") != null:
		show_grants(grants == "all")
	if options.get("mail", "") == "sample":
		var sidecar: Node = world.sidecar
		sidecar.set_process(false)
		if not sidecar.is_ready():
			sidecar.handle(JSON.stringify({"type": "ready", "live": false, "model": "offline-test", "contractors": []}))
		var Preview = load("res://scripts/nordic/interiors/preview.gd")
		Preview.feed(sidecar, Preview.test_mail({"important": 3, "later": 8, "promotions": 41}))
	if options.get("runs", "") == "sample":
		# Builder's sample run under way (runs.py's own sample: labelled a sample wherever it shows), so the sky display's
		# agents and Builder lines have something to say in a picture.
		var sidecar: Node = world.sidecar
		sidecar.set_process(false)
		if not sidecar.is_ready():
			sidecar.handle(JSON.stringify({"type": "ready", "live": false, "model": "offline-test", "contractors": []}))
		var Preview = load("res://scripts/nordic/interiors/preview.gd")
		var run: Dictionary = Preview.test_run(2, "running", ["working", "thinking"], "shot-sample-run")
		run.merge({"source": "sample", "title": "Sample: add a fountain to the court"}, true)
		Preview.feed(sidecar, run)
	if options.has("lab"):
		show_lab(world, str(options["lab"]))
	if options.has("feed"):
		feed_file(world, str(options["feed"]))
	if options.has("clouds") and world.get("sky_display") != null:
		# Hold the sky's low cloud at this clock (seconds; scripts/nordic/clouds.gd), which veils the sky display now and then.
		world.sky_display.hold_clouds(float(options["clouds"]))
	for frame in 3:
		await physics_frame
	return true

## The grant architecture as data/charter.json's grants would show it, fed through the connection as the Agora server's
## own messages (scripts/sidecar_client.gd handle(), as tests/nordic_test.gd does); `draft`: with a made-up pending
## draft, so the draft islet's formwork shows too. The connection is held off, so nothing replaces them.
func show_grants(draft: bool) -> void:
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
	if draft:
		var pending := {"id": "shot-draft", "kind": "contractor.create", "requested_by": "genesis",
			"requested_at": "2026-10-06T19:00:00+00:00", "status": "pending", "summary": "Picture: a made-up draft",
			"payload": {"id": "draft", "name": "Draft", "role": "", "description": "", "persona": "", "reason": "", "capabilities": []}}
		sidecar.handle(JSON.stringify({"type": "approvals", "pending": 1, "items": [pending]}))

## The Lab lead as its charter change would bring it in (DECISIONS 148), and the lab as the Agora server reports it: a
## `lab` message read from a JSON file (made from the offline test server's sample project:
## `uv run --project sidecar python tools/lab_sample_snapshot.py > .local/lab.json`), fed through the connection.
## --feed=FILE: the Agora server's messages in FILE (one JSON object a line, e.g. a council session's report and its
## lines: tools/council_feed.py), fed through the connection as the server would send them.
static func feed_file(world: Node, path: String) -> void:
	var sidecar: Node = world.sidecar
	sidecar.set_process(false)
	if not sidecar.is_ready():
		sidecar.handle(JSON.stringify({"type": "ready", "live": false, "model": "offline-test", "contractors": []}))
	for line in FileAccess.get_file_as_string(path).split("\n", false):
		sidecar.handle(line)

static func show_lab(world: Node, path: String) -> void:
	var sidecar: Node = world.sidecar
	sidecar.set_process(false)
	if not sidecar.is_ready():
		sidecar.handle(JSON.stringify({"type": "ready", "live": false, "model": "offline-test", "contractors": []}))
	var charter: Dictionary = sidecar.charter.duplicate(true)
	if charter.is_empty():
		var policy: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://data/charter.json"))
		charter = {"capabilities": policy["capabilities"], "delegation": policy["delegation"], "contractors": []}
	for record in world.seed["contractors"]:
		if record["id"] == "lab" and not charter["contractors"].any(func(c): return c["id"] == "lab"):
			charter["contractors"].append({"id": "lab", "name": record["name"], "role": record["role"],
				"description": record["description"], "accent": record["accent"], "home_place_id": record["home_place_id"],
				"origin": "seed", "style": record["style"], "slot": -1, "created_by": null, "approved_at": null,
				"grants": {"memory.notebook": "allow", "project.read": "allow", "project.change": "ask"}})
	charter["type"] = "charter"
	sidecar.handle(JSON.stringify(charter))
	var text := FileAccess.get_file_as_string(path)
	if text == "":
		push_error("No lab snapshot at %s." % path)
		return
	sidecar.handle(text)

## The Nordic Environment on the stage (a saved scene or the world's), or null.
func find_nordic(stage: Node3D) -> Node3D:
	for atmosphere in stage.find_children("Atmosphere", "WorldEnvironment", true, false):
		var holder := atmosphere.get_parent() as Node3D
		if holder and holder.get_meta("world", "") == "nordic":
			return holder
	return null

## Every node lit by a look (it holds an `Atmosphere`).
func lit_nodes(stage: Node3D) -> Array[Node3D]:
	var found: Array[Node3D] = []
	for atmosphere in stage.find_children("Atmosphere", "WorldEnvironment", true, false):
		var holder := atmosphere.get_parent() as Node3D
		if holder and not found.has(holder):
			found.append(holder)
	if stage.get_node_or_null("Atmosphere") != null and not found.has(stage):
		found.append(stage)
	return found

## The lights to photograph in, in order: --light=both is every light of the scene's own table (the Nordic world's:
## overcast, dusk), a list names them; [""] keeps the light the scene was made in.
func light_passes(stage: Node3D) -> PackedStringArray:
	var light: String = options.get("light", "")
	if light == "both" or light == "all":
		return PackedStringArray(load("res://scripts/nordic/light.gd").LIGHT_NAMES.keys())
	var passes := light.split(",", false)
	if passes.is_empty():
		# A Nordic world's photos are named after the light they show, its default when none was asked for.
		return PackedStringArray([load("res://scripts/nordic/light.gd").DEFAULT_LIGHT if nordic else ""])
	return passes

func apply_light(stage: Node3D, light: String) -> void:
	var lights = load("res://scripts/nordic/light.gd")
	for lit in lit_nodes(stage):
		if world and lit == world.get_node_or_null("Environment"):
			world.set_light(light if light != "" else lights.DEFAULT_LIGHT)
			continue
		lights.set_light(lit, light if light != "" else lights.DEFAULT_LIGHT)
	lit_with = light

func apply_quality(stage: Node3D) -> void:
	if preset.is_empty():
		return
	for lit in lit_nodes(stage):
		# The presets, then the sun's own softness and reach (scripts/nordic/light.gd).
		load("res://scripts/nordic/light.gd").set_quality(lit, preset, lit_with if lit_with != "" else "overcast")

## The albedo check's range (sRGB 0..255) and the sky's stand-in colour, left out of it.
const ALBEDO_FLOOR := 30
const ALBEDO_CEILING := 240
const ALBEDO_SKY := Color(1.0, 0.0, 1.0)

## What the albedo check draws through: the scene's environment with nothing between a surface's own colour and the
## picture (linear tone mapping at exposure 1, no fog, glow, occlusion, reflections or grade), and a magenta sky.
func albedo_air() -> Environment:
	var air := Environment.new()
	var atmosphere: WorldEnvironment = null
	for found in root.find_children("Atmosphere", "WorldEnvironment", true, false):
		atmosphere = found
		break
	if atmosphere != null and atmosphere.environment != null:
		air = atmosphere.environment.duplicate() as Environment
	air.background_mode = Environment.BG_COLOR
	air.background_color = ALBEDO_SKY
	air.tonemap_mode = Environment.TONE_MAPPER_LINEAR
	air.tonemap_exposure = 1.0
	air.glow_enabled = false
	air.fog_enabled = false
	air.volumetric_fog_enabled = false
	air.ssao_enabled = false
	air.ssr_enabled = false
	air.ssil_enabled = false
	air.sdfgi_enabled = false
	air.adjustment_enabled = false
	return air

## The share of a photo's surfaces outside the albedo range, printed, and a copy with them painted.
## --skymask: a small mask beside each photo (<photo>.sky.png, 160 by 90, white where the frame shows the backdrop):
## a ray from the camera through each cell that meets no collider and looks level or up, or down onto the sea more than
## FAR_SEA metres off, is the backdrop (the sky, the far ranges, the cloud, the sky display and the far water at the
## horizon, which mirrors the sky); the near water and everything standing in the world are black. The squint
## check (tools/value_check.sh) ranks what stands in the world against the backdrop it stands in.
const FAR_SEA := 250.0

func sky_mask(camera: Camera3D, aspect: float) -> Image:
	var mask := Image.create(160, 90, false, Image.FORMAT_L8)
	var space := camera.get_world_3d().direct_space_state
	# The rays from the camera's own lens (its viewport may be the window, of another shape than the photo).
	var reach := tan(deg_to_rad(camera.fov) * 0.5)
	var lift := camera.frustum_offset.y / camera.size if camera.projection == Camera3D.PROJECTION_FRUSTUM else 0.0
	# The guards along the rails stand taller than the rails (to stop a walker, not to be seen): rays pass them.
	var unseen: Array[RID] = []
	for pattern in ["*Rail*", "*Guard*", "Player"]:
		for body in camera.get_tree().root.find_children(pattern, "CollisionObject3D", true, false):
			unseen.append((body as CollisionObject3D).get_rid())
	for y in 90:
		for x in 160:
			var across := ((x + 0.5) / 160.0 * 2.0 - 1.0) * reach * aspect
			var up := (1.0 - (y + 0.5) / 90.0 * 2.0 + 2.0 * lift) * reach
			var from := camera.global_position
			var normal := (camera.global_basis * Vector3(across, up, -1.0)).normalized()
			# Looking level or up, or down onto the far sea (it meets the sea more than FAR_SEA metres off).
			var sky := normal.y > -0.002 or (from.y > 0.0 and from.y / -normal.y > FAR_SEA)
			if sky:
				var query := PhysicsRayQueryParameters3D.create(from, from + normal * 3000.0)
				# A camera standing inside a coarse collider (under a roof, in the stair's cut) sees out through it.
				query.hit_back_faces = false
				query.exclude = unseen
				var hit := space.intersect_ray(query)
				sky = hit.is_empty()
			mask.set_pixel(x, y, Color.WHITE if sky else Color.BLACK)
	return mask

func albedo_flags(image: Image, label: String) -> Image:
	var small := image.duplicate() as Image
	if small.is_compressed():
		small.decompress()
	small.convert(Image.FORMAT_RGB8)
	small.resize(small.get_width() / 2, small.get_height() / 2, Image.INTERPOLATE_NEAREST)
	var flags := small.duplicate() as Image
	var counted := 0
	var dark := 0
	var bright := 0
	var histogram := PackedInt32Array()
	histogram.resize(256)
	for y in small.get_height():
		for x in small.get_width():
			var c := small.get_pixel(x, y)
			if c.r > 0.9 and c.g < 0.1 and c.b > 0.9:
				continue  # the sky's stand-in
			var luma := roundi(255.0 * (0.2126 * c.r + 0.7152 * c.g + 0.0722 * c.b))
			counted += 1
			histogram[clampi(luma, 0, 255)] += 1
			if luma < ALBEDO_FLOOR:
				dark += 1
				flags.set_pixel(x, y, Color(0.1, 0.3, 1.0))
			elif maxf(c.r, maxf(c.g, c.b)) * 255.0 > ALBEDO_CEILING:
				bright += 1
				flags.set_pixel(x, y, Color(1.0, 0.1, 0.1))
	var median := 0
	var seen := 0
	for level in 256:
		seen += histogram[level]
		if seen * 2 >= counted:
			median = level
			break
	var total := float(maxi(counted, 1))
	print("ALBEDO %s dark=%.1f%% bright=%.1f%% median=%d" % [label, 100.0 * dark / total, 100.0 * bright / total, median])
	return flags

## The Nordic world's shared surfaces' mean albedo (their photograph's mean colour, in linear light, times the tint),
## as sRGB 0..255.
func print_material_albedo() -> void:
	var Materials = load("res://scripts/nordic/materials.gd")
	var BuildingMaterials = load("res://scripts/nordic/building_materials.gd")
	var made := {"decking (boardwalks)": Materials.decking(), "timber (posts)": Materials.timber(),
		"concrete (landing, ledge)": Materials.concrete(), "black steel": Materials.black_steel()}
	for key in BuildingMaterials.specs():
		var photographed = BuildingMaterials.photographed(key)
		if photographed != null:
			made[key] = photographed
	for key in made:
		var tint := Color.WHITE
		var albedo: Texture2D = null
		if made[key] is BaseMaterial3D:
			tint = (made[key] as BaseMaterial3D).albedo_color
			albedo = (made[key] as BaseMaterial3D).albedo_texture
		elif made[key] is ShaderMaterial and (made[key] as ShaderMaterial).get_shader_parameter("albedo_texture") is Texture2D:
			# A surface the light can wet (shaders/nordic_wet.gdshader), dry.
			tint = (made[key] as ShaderMaterial).get_shader_parameter("albedo_tint")
			albedo = (made[key] as ShaderMaterial).get_shader_parameter("albedo_texture")
		else:
			continue
		var mean := tint
		if albedo != null:
			var picture := albedo.get_image()
			if picture != null:
				if picture.is_compressed():
					picture.decompress()
				picture.convert(Image.FORMAT_RGB8)
				picture.resize(64, 64, Image.INTERPOLATE_BILINEAR)
				var sum := Color(0, 0, 0)
				for y in 64:
					for x in 64:
						var c := picture.get_pixel(x, y).srgb_to_linear()
						sum += Color(c.r, c.g, c.b)
				var linear := Color(sum.r / 4096.0, sum.g / 4096.0, sum.b / 4096.0)
				var factor := tint.srgb_to_linear()
				mean = Color(linear.r * factor.r, linear.g * factor.g, linear.b * factor.b).linear_to_srgb()
		var luma := 0.2126 * mean.r + 0.7152 * mean.g + 0.0722 * mean.b
		print("ALBEDO material %-26s sRGB %3d %3d %3d  luma %3d" % [key, roundi(mean.r * 255), roundi(mean.g * 255), roundi(mean.b * 255), roundi(luma * 255)])

## The Nordic sky and light with no distance haze, for a plan drawn without the air between (as the baked Plan view).
func clear_air() -> Environment:
	if nordic == null:
		return null
	var atmosphere := nordic.get_node_or_null("Atmosphere") as WorldEnvironment
	if atmosphere == null:
		return null
	var clear := atmosphere.environment.duplicate() as Environment
	clear.fog_enabled = false
	clear.volumetric_fog_enabled = false
	return clear

## --server: until every world screen within reach of `camera` that has something to show has drawn it (or 20 s).
func screens_drawn(camera: Camera3D) -> void:
	var deadline := Time.get_ticks_msec() + 20000
	while Time.get_ticks_msec() < deadline:
		var waiting := false
		for screen in root.get_tree().get_nodes_in_group("screens"):
			if not screen.has_method("showing_picture") or screen.global_position.distance_to(camera.global_position) > 14.0:
				continue
			if screen.get("notice") == "" and str(screen.get("state")) in ["off", "starting", "live"] and not screen.showing_picture():
				waiting = true
		if not waiting:
			break
		await process_frame
	await create_timer(1.0).timeout
