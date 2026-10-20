extends SceneTree
## Renders the Nordic interiors (scripts/nordic/interiors/) at 1920 x 1080 from their reference-like views, as JPEGs
## of at most 400 KB, for docs/images/nordic/interiors/. Each is a standalone stage (scripts/nordic/interiors/
## preview.gd): the shell, the interior, a stand-in outside, in the world's own light (scripts/nordic/light.gd,
## "overcast" as the game opens, or --light=dusk) at the quality's presets. Shots that show made-up data
## say so in a caption burned into the picture: the lodge's window on Builder's hall with a test feed (a run fed through
## the Agora server connection's own path), the mail room with the offline test model's sample counts.
## Needs a real window (not --headless); it renders off screen into a 1920 x 1080 SubViewport, so the window's own
## size does not matter.
##   godot --path . --script tools/previews/nordic_interiors_shot.gd -- --out=docs/images/nordic/interiors \
##       [--quality=ultra|fast] [--light=overcast|dusk] [--suffix=-fast] [--only=builders_hall_idle,lodge_window]
const Preview = preload("res://scripts/nordic/interiors/preview.gd")

const SIZE := Vector2i(1920, 1080)
const LIMIT := 400 * 1000
## name: [building, feed, caption]
const SHOTS := {
	"builders_hall_idle": ["builders_hall", "", ""],
	"correspondent_post_sample": ["correspondent_post", "mail", "SAMPLE: the offline test model's made-up mailbox (3 important, 12 later, 41 promotions), fed as the Agora server's mail desk report. Counts only, never mail text."],
	"lodge_window": ["lodge", "run", "TEST FEED: the live window shows Builder's hall running a made-up run, fed through the same path as the Agora server's run events."],
	"lodge_fireside": ["lodge", "", ""],
	"lodge_kitchen": ["lodge", "", ""],
	"lodge_sofa": ["lodge", "", ""],
	"builders_hall_shelves": ["builders_hall", "", ""],
	"correspondent_post_desk": ["correspondent_post", "", ""],
	"genesis_cliff_house": ["genesis_cliff_house", "", ""],
	"genesis_reading_room": ["genesis_cliff_house", "", ""],
	"genesis_map": ["genesis_cliff_house", "", ""],
}
## Extra views: [eye, target, fov] in the building's frame.
const VIEWS := {"genesis_reading_room": [Vector3(2.0, 1.55, -2.75), Vector3(3.15, 1.25, 1.6), 72.0],
	"builders_hall_shelves": [Vector3(-9.0, 1.55, 3.2), Vector3(-9.2, 1.45, 6.7), 64.0],
	"lodge_fireside": [Vector3(-2.6, 1.55, -7.3), Vector3(-9.6, 0.85, -2.2), 64.0],
	"lodge_kitchen": [Vector3(2.9, 1.6, -6.6), Vector3(-1.6, 0.95, -1.2), 62.0],
	"lodge_sofa": [Vector3(-6.7, 1.3, -1.3), Vector3(-9.1, 0.4, -3.9), 52.0],
	"correspondent_post_desk": [Vector3(0.7, 1.6, -0.55), Vector3(-3.1, 0.82, -2.2), 58.0],
	"genesis_map": [Vector3(2.9, 1.75, 0.0), Vector3(2.9, 0.76, 1.15), 55.0]}

var options := {}

func _initialize() -> void:
	for arg in OS.get_cmdline_user_args():
		var parts := arg.trim_prefix("--").split("=", true, 1)
		options[parts[0]] = parts[1] if parts.size() > 1 else ""
	if DisplayServer.get_name() == "headless":
		push_error("nordic_interiors_shot.gd needs a real window: run without --headless.")
		quit(1)
		return
	run.call_deferred()

func run() -> void:
	# A window the compositor never shows (the agents' hidden workspace) stalls under vsync (tools/shot.gd).
	DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
	DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_WINDOWED)
	DisplayServer.window_set_size(Vector2i(480, 270))
	var out: String = options.get("out", "docs/images/nordic/interiors")
	DirAccess.make_dir_recursive_absolute(out)
	var only: PackedStringArray = (options.get("only", "") as String).split(",", false)
	var quality: String = options.get("quality", "ultra")
	var light: String = options.get("light", "overcast")
	for shot: String in SHOTS:
		if not only.is_empty() and not only.has(shot):
			continue
		await render(shot, quality, light, "%s/%s%s.jpg" % [out, shot, options.get("suffix", "")])
	print("SHOTS DONE")
	quit()

func render(shot: String, quality: String, light: String, path: String) -> void:
	var spec: Array = SHOTS[shot]
	var building: String = spec[0]
	var view := SubViewport.new()
	view.size = SIZE
	view.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	view.msaa_3d = Viewport.MSAA_4X
	view.positional_shadow_atlas_size = 4096
	view.anisotropic_filtering_level = Viewport.ANISOTROPY_16X
	view.use_debanding = true
	root.add_child(view)
	RenderingServer.viewport_set_measure_render_time(view.get_viewport_rid(), true)
	var stage_root := Node3D.new()
	view.add_child(stage_root)
	var settings := {"quality": quality, "light": light}
	var stage := Preview.lodge_and_hall(stage_root, settings) if building == "lodge" else Preview.stage(stage_root, building, settings)
	var camera: Camera3D = stage["camera"]
	if VIEWS.has(shot):
		var v: Array = VIEWS[shot]
		var holder: Node3D = stage["holder"]
		camera.position = holder.transform * (v[0] as Vector3)
		camera.basis = Basis.looking_at(holder.transform * (v[1] as Vector3) - camera.position, Vector3.UP)
		camera.fov = v[2]
	camera.current = true
	var sidecar: Node = stage["sidecar"]
	match spec[1]:
		"run":
			Preview.feed(sidecar, {"type": "ready", "live": false, "model": "offline test model", "contractors": []})
			Preview.feed(sidecar, Preview.test_run(3, "running", ["working", "working", "arriving"]))
		"mail":
			Preview.feed(sidecar, {"type": "ready", "live": false, "model": "offline test model", "contractors": []})
			Preview.feed(sidecar, Preview.test_mail({"important": 3, "later": 12, "promotions": 41}))
	if spec[2] != "":
		caption(view, spec[2])
	# Settle: the lodge window's camera, and (ultra) the global illumination's cascades.
	for frame in 150:
		await process_frame
	await create_timer(1.0).timeout
	for frame in 30:
		await process_frame
	# What the view costs: draw calls, triangles and the GPU's time for this 1920 x 1080 frame.
	var rid := view.get_viewport_rid()
	var gpu := 0.0
	for frame in 20:
		await process_frame
		gpu += RenderingServer.viewport_get_measured_render_time_gpu(rid)
	print("STATS %s: %d draw calls, %d triangles, %.2f ms GPU (%s)" % [shot,
		RenderingServer.viewport_get_render_info(rid, RenderingServer.VIEWPORT_RENDER_INFO_TYPE_VISIBLE, RenderingServer.VIEWPORT_RENDER_INFO_DRAW_CALLS_IN_FRAME),
		RenderingServer.viewport_get_render_info(rid, RenderingServer.VIEWPORT_RENDER_INFO_TYPE_VISIBLE, RenderingServer.VIEWPORT_RENDER_INFO_PRIMITIVES_IN_FRAME),
		gpu / 20.0, "%s, %s" % [quality, light]])
	var image := view.get_texture().get_image()
	image.convert(Image.FORMAT_RGB8)
	var saved := 0
	for q in [0.9, 0.86, 0.82, 0.78, 0.74, 0.7, 0.65, 0.6, 0.55, 0.5]:
		image.save_jpg(path, q)
		saved = FileAccess.get_file_as_bytes(path).size()
		if saved <= LIMIT:
			break
	print("SHOT %s (%d KB)" % [path, saved / 1024])
	view.queue_free()
	for frame in 3:
		await process_frame

## A caption burned into the bottom of the picture, saying what is made up.
func caption(view: SubViewport, text: String) -> void:
	var layer := CanvasLayer.new()
	view.add_child(layer)
	var panel := PanelContainer.new()
	var style := StyleBoxFlat.new()
	style.bg_color = Color(0.05, 0.05, 0.06, 0.72)
	style.set_content_margin_all(14)
	style.set_corner_radius_all(6)
	panel.add_theme_stylebox_override("panel", style)
	panel.position = Vector2(28, SIZE.y - 86)
	layer.add_child(panel)
	var label := Label.new()
	label.text = text
	label.add_theme_font_size_override("font_size", 22)
	label.add_theme_color_override("font_color", Color(0.97, 0.95, 0.9))
	panel.add_child(label)
