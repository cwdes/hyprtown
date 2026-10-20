extends SceneTree
## Photographs your body seated on each kind of seat in the Nordic world (the seated poses, DECISIONS 104): the lounge
## chair by the lodge's fire, the dark sofa, the window seat, an armchair, a dining chair, a deck chair, a bench, a stool
## in the hall. Each is the game's own seated view (F5, scripts/seating/seating.gd) turned round you, or with --free a
## camera of this tool's own looking the same way with a longer lens from further off (--fov, 35 degrees), which does not
## pull in from walls (to judge a pose, not the view). Needs a
## real window (not --headless); offline (AGORA_PORT=1). On a shared machine, wrap it in a GPU slot helper (gpu-slot) if one is installed.
##
##   AGORA_PORT=1 godot --path . --script tools/pose_shots.gd -- --out=docs/screenshots/poses \
##       [--only=sofa,bench] [--window=1600x900] [--free [--fov=35]] [--wait=40] [--format=jpg] [--variant=<n>]
##       [--turn=<degrees>] [--pitch=<degrees>] [--distance=<m>] [--suffix=<text>]
##
## Writes <out>/<name>.<format> for each shot and prints "SHOT <path>", then "SHOTS DONE".
const Motion = preload("res://scripts/ui/motion.gd")

## [name, furniture, which of them, turn (degrees round from in front of you, + to your left), pitch (degrees up),
## distance (m from your chest)].
const SHOTS := [
	["lounge-chair-by-the-fire", "lounge_chair", 0, 35.0, 12.0, 2.0],
	["sofa", "sofa_dark", 1, 30.0, 14.0, 2.3],
	["window-seat", "window_bench", 1, 30.0, 12.0, 2.2],
	["armchair", "armchair", 0, 35.0, 12.0, 2.1],
	["dining-chair", "dining_chair", 3, 70.0, 12.0, 2.1],
	["deck-chair", "deck_chair", 0, 30.0, 12.0, 2.2],
	["bench", "bench", 1, 30.0, 12.0, 2.3],
	["stool", "bar_stool", 1, 40.0, 10.0, 2.3],
	["home-sofa", "sofa", 4, 30.0, 14.0, 2.3],
	["desk-chair", "desk_chair", 0, -45.0, 12.0, 2.1],
]

var options := {}

func _initialize() -> void:
	for arg in OS.get_cmdline_user_args():
		var parts := arg.trim_prefix("--").split("=", true, 1)
		options[parts[0]] = parts[1] if parts.size() > 1 else ""
	if DisplayServer.get_name() == "headless":
		push_error("pose_shots.gd needs a real window: run without --headless.")
		quit(1)
		return
	OS.set_environment("AGORA_PORT", "1")
	run.call_deferred()

func run() -> void:
	if options.has("window"):
		var pixels := str(options["window"]).split("x")
		DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_WINDOWED)
		DisplayServer.window_set_size(Vector2i(int(pixels[0]), int(pixels[1])))
		var window := root
		window.content_scale_mode = Window.CONTENT_SCALE_MODE_VIEWPORT
		window.content_scale_aspect = Window.CONTENT_SCALE_ASPECT_IGNORE
		window.content_scale_size = Vector2i(int(pixels[0]), int(pixels[1]))
	var out := str(options.get("out", "user://poses"))
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(out) if out.begins_with("res://") or out.begins_with("user://") else out)
	var scene: Node3D = load("res://scenes/nordic.tscn").instantiate()
	root.add_child(scene)
	for frame in 4:
		await process_frame
	# Everyone holds still; nobody wanders into the picture.
	scene.couriers.still = true
	scene.ui.set_photo_mode(true)
	Motion.forced = 1
	var seating: Node = scene.seating
	var only := str(options.get("only", "")).split(",", false)
	var format := str(options.get("format", "png"))
	var own := Camera3D.new()
	own.name = "PoseShot"
	scene.add_child(own)
	for shot: Array in SHOTS:
		if not only.is_empty() and not (shot[0] in only or shot[1] in only):
			continue
		var seat: Node3D = seating.find(shot[1], shot[2])
		if seat == null:
			push_error("No seat %s:%d." % [shot[1], shot[2]])
			continue
		if options.has("variant"):
			seat.set_meta("pose_variant", int(options["variant"]))
		shot = shot.duplicate()
		for given: Array in [[3, "turn"], [4, "pitch"], [5, "distance"]]:
			if options.has(given[1]):
				shot[given[0]] = float(options[given[1]])
		seating.sit_now(seat)
		seating.toggle_view()
		seating.turn_view(shot[3], shot[4])
		await process_frame
		if options.has("free"):
			var chest: Vector3 = seating.sitter.eye_point() - Vector3(0.0, 0.3, 0.0)
			var facing: Vector3 = seat.forward() if not seat.any_facing else -scene.player.global_basis.z
			var yaw := atan2(facing.x, facing.z) + deg_to_rad(shot[3])
			var pitch := deg_to_rad(shot[4])
			# A longer lens from further off (--fov, 35 degrees), framed as the game's view would be: less wide-angle
			# stretch on the near limbs.
			own.fov = float(options.get("fov", "35"))
			var reach := float(shot[5]) * tan(deg_to_rad(seating.third_camera.fov) / 2.0) / tan(deg_to_rad(own.fov) / 2.0)
			var away := Vector3(sin(yaw) * cos(pitch), sin(pitch), cos(yaw) * cos(pitch))
			# A wall or a pane in the way: nearer, with a wider lens, framed the same.
			var query := PhysicsRayQueryParameters3D.create(chest, chest + away * reach)
			query.exclude = [scene.player.get_rid()]
			var hit: Dictionary = scene.player.get_world_3d().direct_space_state.intersect_ray(query)
			if not hit.is_empty():
				var near := maxf(chest.distance_to(hit["position"]) - 0.15, 0.8)
				own.fov = minf(rad_to_deg(2.0 * atan(tan(deg_to_rad(own.fov) / 2.0) * reach / near)), seating.third_camera.fov)
				reach = near
			var at: Vector3 = chest + away * reach
			own.attributes = seating.third_camera.attributes
			own.environment = seating.third_camera.environment
			own.global_transform = Transform3D(Basis.looking_at(chest - at, Vector3.UP), at)
			own.make_current()
		for frame in int(options.get("wait", "40")):
			await process_frame
		await RenderingServer.frame_post_draw
		var image := root.get_texture().get_image()
		var path := "%s/%s%s.%s" % [out, shot[0], str(options.get("suffix", "")), format]
		var saved := image.save_jpg(path, 0.9) if format == "jpg" else image.save_png(path)
		print("SHOT %s %s" % [path, "" if saved == OK else error_string(saved)])
		if seat.has_meta("pose_variant"):
			seat.remove_meta("pose_variant")
		seating.stand(true)
		await process_frame
	print("SHOTS DONE")
	quit()
