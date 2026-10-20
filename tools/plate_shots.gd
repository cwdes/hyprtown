extends "res://tools/shot.gd"
## An agent's nameplate as the owner meets it in the game's own world (tools/shot.gd's --world: scenes/nordic.tscn,
## offline, data/charter.json's grants fed in, everyone held at their Stand), photographed from eye level in front of it
## at a list of distances, with what the plate says set for each photo rather than measured: its state word, the ask
## card (DECISIONS 118, 126) shown or not, and a spoken line over it (scripts/meetings.gd say_over()).
##
##   godot --path . --script tools/plate_shots.gd -- --who=builder --out=/tmp/plates/before --size=2560x1440 \
##       --fov=80 --quality=ultra --shots="2:free:ask, 4:free, 8:needs you, 15:free, 4:free::Mason finished “Darker computer room”"
##
## --who: the agent (its id); --shots: comma-separated "metres:state word[:ask][:spoken line]"; --fov: the vertical field
## of view (the game's setting: 60, 72 or 80); --turn: degrees round from the agent's front to stand at (else the
## clearest side within 60 degrees of it). Writes <out>_<index>.jpg (or .png with --format=png) and prints "SHOT <path>
## <metres> <words>" for each. --ui-scale: the interface's size the game would draw at (scripts/interface.gd; by default
## its Auto for --size, 1.25 at 2560x1440), which the plates' floor is measured in. Takes shot.gd's --window, --quality,
## --set, --light and --wait.

func run() -> void:
	DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
	var small := (options.get("window", "640x360") as String).split("x")
	DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_WINDOWED)
	DisplayServer.window_set_size(Vector2i(int(small[0]), int(small[1])))
	var stage := Node3D.new()
	stage.name = "Stage"
	root.add_child(stage)
	options["world"] = ""
	if not await open_world(stage):
		quit(1)
		return
	nordic = find_nordic(stage)
	apply_light(stage, light_passes(stage)[0])
	if options.has("quality"):
		preset = {"quality": options["quality"]}
		for pair in (options.get("set", "") as String).split(",", false):
			var parts := pair.split("=", true, 1)
			preset[parts[0]] = str_to_var(parts[1])
		preset = load("res://scripts/nordic/light.gd").quality_options(preset)
		apply_quality(stage)
	var who: String = options.get("who", "builder")
	var body: Node3D = world.bodies.get(who)
	if body == null:
		push_error("No body for %s: %s" % [who, ", ".join(PackedStringArray(world.bodies.keys()))])
		quit(1)
		return
	# What the plate says is set per photo below, not measured from where the player stands.
	world.agent_asks.set_process(false)
	var pixels := (options.get("size", "2560x1440") as String).split("x")
	var frame := SubViewport.new()
	frame.size = Vector2i(int(pixels[0]), int(pixels[1]))
	frame.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	# The game's window measures in the interface's points (scripts/interface.gd: Auto draws a 1440-pixel window at 125 %)
	# while 3D renders at full resolution; the plates size themselves in those points, so the frame does too.
	var ui_scale: float = float(options["ui-scale"]) if options.has("ui-scale") else load("res://scripts/interface.gd").auto_ui_size(Vector2(frame.size))
	frame.size_2d_override = Vector2i((Vector2(frame.size) / ui_scale).round())
	print("UI SCALE %s: the plates measure a %s window" % [ui_scale, frame.size_2d_override])
	root.add_child(frame)
	var camera := Camera3D.new()
	frame.add_child(camera)
	root.disable_3d = true
	if not preset.is_empty():
		load("res://scripts/nordic/quality.gd").tune_rendering(frame, preset)
	var feet := body.global_position
	var side := _side(body, float(options["turn"]) if options.has("turn") else NAN)
	print("STAND %s at %s, looking from %s" % [who, feet, side])
	var out: String = options.get("out", "user://plates")
	var jpg: bool = options.get("format", "jpg") == "jpg"
	var index := 0
	for spec in (options.get("shots", "2:free:ask,4:free,8:free,15:free") as String).split(",", false):
		var parts := spec.strip_edges().split(":")
		var metres := float(parts[0])
		var word: String = parts[1] if parts.size() > 1 else ""
		var ask: bool = parts.size() > 2 and parts[2] == "ask"
		var said: String = parts[3] if parts.size() > 3 else ""
		var eye := feet + side * metres + Vector3(0, 1.7, 0)
		camera.global_position = eye
		camera.look_at(feet + Vector3(0, 1.6, 0), Vector3.UP)
		camera.fov = float(options.get("fov", "80"))
		camera.near = 0.05
		camera.far = 4000
		camera.make_current()
		world.player.teleport_to(eye - Vector3(0, 1.7, 0), feet)
		Nameplate.eye = camera
		NordicBudget.eye = camera
		if world.get("sky_display") != null:
			world.sky_display.eye_camera = camera
		body.set_state_word(word)
		var card: String = world.agent_asks.can_do_text(who)
		body.nameplate.set_ask(card if ask else "", ask)
		if said != "":
			world.meetings.say_over(who, said)
		else:
			world.meetings.clear_line(who)
		await create_timer(float(options.get("seconds", "0.8"))).timeout
		for wait in int(options.get("wait", "30")):
			await process_frame
		await RenderingServer.frame_post_draw
		var image := frame.get_texture().get_image()
		var path := "%s_%d.%s" % [out, index, "jpg" if jpg else "png"]
		if jpg:
			image.save_jpg(path, 0.9)
		else:
			image.save_png(path)
		print("SHOT %s %s %s" % [path, metres, body.nameplate.text.replace("\n", " / ")])
		index += 1
	print("SHOTS DONE")
	stage.free()
	quit(0)

## The level direction to photograph `body` from: `turn` degrees round from its front, or the side within 60 degrees
## of its front with the longest clear view of its head (up to 16 m), nearest the front on a tie.
func _side(body: Node3D, turn: float) -> Vector3:
	var front := Vector3(body.global_basis.z.x, 0, body.global_basis.z.z).normalized()
	if not is_nan(turn):
		return front.rotated(Vector3.UP, deg_to_rad(turn))
	var space := body.get_world_3d().direct_space_state
	var head := body.global_position + Vector3(0, 1.7, 0)
	var best := front
	var reach := -1.0
	for degrees in [0, 15, -15, 30, -30, 45, -45, 60, -60]:
		var way := front.rotated(Vector3.UP, deg_to_rad(degrees))
		var query := PhysicsRayQueryParameters3D.create(head + way * 0.6, head + way * 16.0)
		query.exclude = [world.player.get_rid()]
		var hit := space.intersect_ray(query)
		var clear := 16.0 if hit.is_empty() else head.distance_to(hit["position"])
		if clear > reach + 0.5:
			reach = clear
			best = way
	print("CLEAR %.1f m" % reach)
	return best
