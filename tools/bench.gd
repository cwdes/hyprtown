extends SceneTree
## Frame-time probe: visits every Environment/Viewpoints camera in the real game scene and prints
## CPU and GPU milliseconds per frame, with vsync off so headroom is visible. Needs a real window:
##   tools/run_godot.sh 120 /tmp/bench.log --path . --resolution 1600x1000 --script tools/bench.gd
## By default the interface is hidden (photo mode). `-- --panel=<name>` keeps it and opens that panel
## instead (directory, charter, approvals, about, controls, contractor:<id>[:<tab>]), so the difference
## between the two runs is what the interface's glass costs; `--panel=none` keeps the chrome with no panel.
## `-- --light=dusk` times dusk instead of the overcast (scripts/nordic/light.gd's LIGHTS).
## `-- --quality=fast|high|ultra` times that quality instead of this machine's default (Quality.default_quality()), and
## `-- --set=ssil=false,sdfgi_rays=1` lays keys over its preset, to time one feature at a time (values as GDScript:
## true, 0.5, 4096). `-- --views=Arrival,Hall` times only those viewpoints, and `--group=route` (or ref, detail,
## interior, all: tools/nordic_views.gd's groups, the cast's aside) the named views instead of the six baked ones
## (with `--views=`, only those of them).
## `-- --size=2560x1440` times the world drawn at exactly that size (a viewport of its own, tuned like the window), for
## when the compositor gives the window another size (a hidden workspace tiles it beside other windows).
## `-- --screen=<page>` wakes the home base's office screen (or `--screen-id=living`'s TV) on that page (scripts/browser/; needs
## tools/build_browser.sh) and adds a view of it from the room ("Screen"), or with `--screen-use` a view of it in use
## ("ScreenUse": standing at it, the page as often as the monitor refreshes), and prints the browser's own numbers after;
## `--screen=fixture:<page>` serves one of tests/fixtures/browser's pages (reading.html?anim=small animates a little,
## ?anim=full the whole page), the default when only `--screen-use` or `--screen-id` is given.
## `-- --lab=FILE` furnishes the lab as tools/shot.gd's options do (the lab's board, screens and the Analyst at work from
## tools/lab_sample_snapshot.py's sample).
## `-- --passes` also prints where each view's GPU time goes, pass by pass (the depth pre-pass, shadows, opaque,
## transparent, SSAO, SSR, fog, sky, post...), from the renderer's own GPU timestamps, with the objects, draws and
## triangles drawn in the view and in its shadow maps, and the GPU time of the frame outside the timed picture (other
## viewports: the lodge's live window, probes, one-shot maps). The timestamps need the engine's debugger, so run
## Godot with `-d` (the local debugger) for it: `... -d --script tools/bench.gd -- --passes`.
## `--repeat=2` times every view twice over (the first view of a run also pays the world's first seconds; a card shared with
## other work, the owner's own game included, shows as a frame time well over the GPU time).
## `--qualities=ultra,high` times each quality in turn in one run (the world switched as F9 does), each with its own list,
## breakdown and floor, and ends with "BENCH slowest per quality: ...".
## Every run ends with the slowest view and a check against the frame-rate floor: `--floor=<fps>` (by default the
## quality's own, FLOORS: Ultra 66, the owner's 60 fps with a tenth to spare, and High 120, at 2560x1440; LOOK_PLAYBOOK
## "A budget for the Nordic world", DECISIONS 113; 0 skips the check).
## Run it with nothing else using the GPU; numbers on a shared machine are only indicative.
## Each quality's frame-rate floor at 2560x1440 (DECISIONS 113): Ultra spends up to 60 fps on the picture (66 keeps a
## tenth in hand), High stays the fast setting.
const FLOORS := {"ultra": 66.0, "high": 120.0}
const SETTLE := 1.5
const SAMPLE := 2.5
## The renderer's timestamp labels (servers/rendering/renderer_rd) gathered into the passes --passes prints.
const PASSES := {
	"Render Depth Pre-Pass": "prepass", "Resolve Depth Pre-Pass (MSAA)": "prepass",
	"Setup Shadows": "shadows", "Render OmniLight Shadows": "shadows", "Render Directional/SpotLight Shadows": "shadows",
	"Prepare Depth for SSAO/SSIL": "ssao", "Process SSAO": "ssao", "Process SSIL": "ssao",
	"Process SSR": "ssr", "Copy Final Framebuffer (SSIL/SSR)": "ssr",
	"Pre Opaque Render": "cluster", "> Bake 3D Cluster": "cluster", "Render 3D Cluster Elements": "cluster",
	"Pack 3D Cluster Elements": "cluster", "< Bake 3D Cluster": "cluster",
	"Update Volumetric Fog": "fog", "> Volumetric Fog": "fog", "Render Fog": "fog", "Filter Fog": "fog",
	"Integrate Fog": "fog", "< Volumetric Fog": "fog",
	"Render Opaque Pass": "opaque", "Setup Sky": "sky", "Render Sky": "sky", "Resolve MSAA": "msaa",
	"Copy Screen Texture": "transparent", "Copy Depth Texture": "transparent", "Render 3D Transparent Pass": "transparent",
	# "msaa" is the anti-aliasing's resolve: MSAA's, or Ultra's FSR 2 (DECISIONS 113), or TAA's.
	"Resolve": "msaa", "FSR2": "msaa", "TAA": "msaa",
	"Tonemap": "post", "Glow": "post", "SMAA": "post", "FXAA": "post", "Debanding": "post",
}
const PASS_ORDER := ["prepass", "shadows", "ssao", "ssr", "cluster", "fog", "opaque", "sky", "msaa", "transparent",
	"post", "misc"]
const Quality = preload("res://scripts/nordic/quality.gd")
const NordicLight = preload("res://scripts/nordic/light.gd")
const Budget = preload("res://scripts/nordic/budget.gd")

func _initialize() -> void:
	OS.set_environment("AGORA_PORT", "1")  # never talk to a running Agora server
	run.call_deferred()

func run() -> void:
	if DisplayServer.get_name() == "headless":
		push_error("bench.gd needs a real window.")
		quit(1)
		return
	DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
	var panel := ""
	var overrides := {}
	var only := PackedStringArray()
	var group := ""
	var floor_fps := -1.0
	var passes := OS.get_cmdline_user_args().has("--passes")
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--panel="):
			panel = arg.trim_prefix("--panel=")
		elif arg.begins_with("--set="):
			for pair in arg.trim_prefix("--set=").split(",", false):
				var parts := pair.split("=", true, 1)
				overrides[parts[0]] = str_to_var(parts[1])
		elif arg.begins_with("--views="):
			only = arg.trim_prefix("--views=").split(",", false)
		elif arg.begins_with("--group="):
			group = arg.trim_prefix("--group=")
		elif arg.begins_with("--floor="):
			floor_fps = float(arg.trim_prefix("--floor="))
	if passes:
		if EngineDebugger.is_active() and EngineDebugger.has_profiler("visual"):
			# The visual profiler turns on the renderer's own GPU timestamps, pass by pass.
			EngineDebugger.profiler_enable("visual", true)
		else:
			push_warning("--passes needs Godot's debugger (run Godot with -d); timing without the breakdown.")
			passes = false
	var scene: Node3D = load("res://scenes/nordic.tscn").instantiate()
	root.add_child(scene)
	await process_frame
	var explicit_floor := floor_fps >= 0.0
	if floor_fps < 0.0:
		floor_fps = float(FLOORS.get(str(scene.quality), 0.0))
	if not overrides.is_empty():
		var options := overrides.duplicate()
		options["quality"] = scene.quality
		NordicLight.set_quality(scene.get_node("Environment"), options, scene.light)
	if panel == "":
		scene.ui.set_photo_mode(true)
	elif panel == "none":
		pass
	elif panel.begins_with("contractor:"):
		var parts := panel.trim_prefix("contractor:").split(":")
		scene.ui.show_contractor(parts[0], parts[1] if parts.size() > 1 else "chat")
	else:
		scene.ui.call("show_" + panel)
	scene.ui.finish_transitions()
	# --lab=FILE: the lab as tools/shot.gd stages it, to time it furnished.
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--lab="):
			load("res://tools/shot.gd").show_lab(scene, arg.trim_prefix("--lab="))
	# --size=2560x1440: the world drawn at exactly that size through a viewport of its own, tuned as the window is,
	# whatever size the compositor gives the window (a hidden workspace tiles it beside other windows); the window's
	# own 3D is switched off, so what is timed is that picture alone.
	var measured: Viewport = root
	var eye: Camera3D = null
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--size="):
			var pixels := arg.trim_prefix("--size=").split("x")
			var frame := SubViewport.new()
			frame.size = Vector2i(int(pixels[0]), int(pixels[1]))
			frame.render_target_update_mode = SubViewport.UPDATE_ALWAYS
			root.add_child(frame)
			var options := overrides.duplicate()
			options["quality"] = scene.quality
			Quality.tune_rendering(frame, NordicLight.quality_options(options))
			eye = Camera3D.new()
			frame.add_child(eye)
			eye.make_current()
			if scene.get("sky_display") != null:
				scene.sky_display.eye_camera = eye  # The sky's low cloud is drawn from its eye.
			# What the world culls by its eye (the lodge's live window, the falls' fog) follows this camera.
			Budget.eye = eye
			root.disable_3d = true
			measured = frame
	RenderingServer.viewport_set_measure_render_time(measured.get_viewport_rid(), true)
	var views := scene.get_node("Environment/Viewpoints").get_children().filter(
		func(view: Node): return only.is_empty() or String(view.name) in only)
	var screen_page := ""
	var screen_id := ""
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--screen="):
			screen_page = arg.trim_prefix("--screen=")
		elif arg.begins_with("--screen-id="):
			screen_id = arg.trim_prefix("--screen-id=")
	var use := OS.get_cmdline_user_args().has("--screen-use")
	if screen_page == "" and (use or screen_id != ""):
		screen_page = "fixture:reading.html"
	var server := -1
	if screen_page.begins_with("fixture:"):
		# One of tests/fixtures/browser's pages, served here on the loopback (offline, as the bench is).
		var port := 24000 + randi() % 2000
		server = OS.create_process("python3", [ProjectSettings.globalize_path("res://tools/fixture_server.py"), str(port),
			ProjectSettings.globalize_path("res://tests/fixtures/browser")])
		screen_page = "http://127.0.0.1:%d/%s" % [port, screen_page.trim_prefix("fixture:")]
		await create_timer(1.0).timeout
	var screen_view: Camera3D = null
	if screen_page != "" and scene.get("browser_screens") != null:
		var staging := {"screen": "use" if use else "look", "screen-url": screen_page}
		if screen_id != "":
			staging["screen-id"] = screen_id
		await scene.browser_screens.stage(scene, staging)
		DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
		screen_view = Camera3D.new()
		screen_view.name = "ScreenUse" if use else "Screen"
		scene.get_node("Environment").add_child(screen_view)
		# In use the eye is where it was (DECISIONS 106: no zoom, no camera move).
		screen_view.global_transform = scene.player.camera.global_transform
		screen_view.fov = scene.player.camera.fov
		views = [screen_view] + (views if not use else [])
	if group != "":
		# The world's named views (tools/nordic_views.gd: route, ref, detail...), each a camera of its own.
		var NordicViews = load("res://tools/nordic_views.gd")
		var environment: Node3D = scene.get_node("Environment")
		views = []
		var exclude: Array[RID] = [(scene.player as CollisionObject3D).get_rid()]
		# The generic building and plot views are place cameras (scripts/nordic/places.gd), which tell floor from roofs
		# and rails once the navigation mesh has synced.
		var Places = load("res://scripts/nordic/places.gd")
		for frame in 120:
			if Places.ready(environment):
				break
			await physics_frame
		for name in NordicViews.names(group):
			var view: Dictionary = NordicViews.resolve(name, environment, exclude)
			if view.is_empty() or name.begins_with("cast_") or name == "ref_10_cast" or (not only.is_empty() and not name in only):
				continue
			var camera: Camera3D = view.get("camera")
			if camera == null:
				camera = Camera3D.new()
				camera.name = name
				environment.add_child(camera)
				camera.global_transform = view["transform"]
				camera.fov = view["fov"]
				if float(view.get("ortho", 0.0)) > 0.0:
					camera.projection = Camera3D.PROJECTION_ORTHOGONAL
					camera.size = view["ortho"]
			views.append(camera)
	# --qualities=ultra,high times each quality in turn in one run (the world switched as F9 switches it, the picture
	# retuned), each against its own floor, and ends with the slowest view of each.
	# --repeat=N times the views N times over (the first view of a run also pays the world's first seconds).
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--repeat="):
			var once := views.duplicate()
			for k in int(arg.trim_prefix("--repeat=")) - 1:
				views.append_array(once)
	var qualities: PackedStringArray = [scene.quality]
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--qualities="):
			qualities = arg.trim_prefix("--qualities=").split(",", false)
	var summary: PackedStringArray = []
	for quality_name in qualities:
		if quality_name != scene.quality:
			scene.set_graphics(quality_name)
			var retuned := overrides.duplicate()
			retuned["quality"] = scene.quality
			if not overrides.is_empty():
				NordicLight.set_quality(scene.get_node("Environment"), retuned, scene.light)
			if eye:
				Quality.tune_rendering(measured, NordicLight.quality_options(retuned))
			for k in 10:
				await process_frame
		var quality_floor: float = floor_fps if explicit_floor else float(FLOORS.get(str(scene.quality), 0.0))
		var results: PackedStringArray = []
		var breakdown: PackedStringArray = []
		var slowest := {}
		var total_gpu := 0.0
		# Metal may report no GPU timings (0.0); whole-frame time with vsync off still shows what the GPU costs.
		var total_frame := 0.0
		for camera: Camera3D in views:
			if eye:
				eye.global_transform = camera.global_transform
				eye.fov = camera.fov
				eye.projection = camera.projection
				eye.size = camera.size
				eye.far = camera.far
				eye.environment = camera.environment
			else:
				camera.make_current()
			await create_timer(SETTLE).timeout
			var frames := 0
			var gpu := 0.0
			var cpu := 0.0
			var started := Time.get_ticks_msec()
			var spent := {}
			var profiled := 0
			var last_profile := -1
			while (Time.get_ticks_msec() - started) < SAMPLE * 1000.0:
				await process_frame
				frames += 1
				gpu += RenderingServer.viewport_get_measured_render_time_gpu(measured.get_viewport_rid())
				cpu += RenderingServer.viewport_get_measured_render_time_cpu(measured.get_viewport_rid())
				if passes:
					var profile_frame := RenderingServer.get_rendering_device().get_captured_timestamps_frame()
					if profile_frame != last_profile and _add_passes(spent, measured.get_viewport_rid()):
						profiled += 1
					last_profile = profile_frame
			total_gpu += gpu / frames
			total_frame += SAMPLE * 1000.0 / frames
			if slowest.is_empty() or frames / SAMPLE < float(slowest["fps"]):
				slowest = {"name": String(camera.name), "fps": frames / SAMPLE, "frame": SAMPLE * 1000.0 / frames, "gpu": gpu / frames}
			if passes and profiled > 0:
				breakdown.append(_pass_line(String(camera.name), spent, profiled, measured.get_viewport_rid()))
			results.append("%-10s %5.1f fps   frame %5.2f ms   gpu %5.2f ms   cpu %5.1f ms   %d tris   %d draws" % [camera.name, frames / SAMPLE,
				SAMPLE * 1000.0 / frames, gpu / frames, cpu / frames,
				RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_PRIMITIVES_IN_FRAME),
				RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_DRAW_CALLS_IN_FRAME)])
		print("BENCH %s, %s quality%s, %s %s, %s" % ["panel " + panel if panel != "" else "photo mode (no interface)", scene.quality,
			" with %s" % JSON.stringify(overrides) if not overrides.is_empty() else "", "picture" if eye else "window",
			(measured as SubViewport).size if eye else DisplayServer.window_get_size(),
			RenderingServer.get_video_adapter_name()])
		for line in results:
			print(line)
		print("BENCH mean gpu %.2f ms, mean frame %.2f ms over %d views" % [total_gpu / views.size(), total_frame / views.size(), views.size()])
		# What the renderer holds on the card after visiting every view (textures, meshes and buffers).
		print("BENCH video memory %.0f MB (textures %.0f MB, buffers %.0f MB)" % [
			Performance.get_monitor(Performance.RENDER_VIDEO_MEM_USED) / 1048576.0,
			Performance.get_monitor(Performance.RENDER_TEXTURE_MEM_USED) / 1048576.0,
			Performance.get_monitor(Performance.RENDER_BUFFER_MEM_USED) / 1048576.0])
		if not breakdown.is_empty():
			print("BENCH GPU ms per pass (mean over the sampled frames):")
			for line in breakdown:
				print(line)
		if not slowest.is_empty():
			var verdict := ""
			if quality_floor > 0.0:
				verdict = "   floor %.0f fps (%.2f ms): %s" % [quality_floor, 1000.0 / quality_floor,
					"OK" if float(slowest["fps"]) >= quality_floor else "BELOW by %.1f fps" % (quality_floor - float(slowest["fps"]))]
			print("BENCH slowest %s: %.1f fps, frame %.2f ms, gpu %.2f ms%s" % [slowest["name"], slowest["fps"],
				slowest["frame"], slowest["gpu"], verdict])
		if not slowest.is_empty():
			summary.append("%s %s %.1f fps (gpu %.2f ms)%s" % [scene.quality, slowest["name"], slowest["fps"], slowest["gpu"],
				"" if quality_floor <= 0.0 else (", floor %.0f OK" % quality_floor if float(slowest["fps"]) >= quality_floor
				else ", floor %.0f BELOW by %.1f fps" % [quality_floor, quality_floor - float(slowest["fps"])])])
	if not summary.is_empty():
		print("BENCH slowest per quality: " + " | ".join(summary))
	if screen_view != null:
		var staged = scene.browser_screens.find(screen_id) if screen_id != "" else null
		var page = (staged if staged != null else scene.browser_screens.screens[0]).current()
		if page != null:
			print("BENCH screen %s: %s" % [page.get_url(), JSON.stringify(page.get_stats())])
	if server > 0:
		OS.kill(server)
	scene.queue_free()
	await process_frame
	quit(0)

## Adds the GPU time of the last profiled frame to `spent` by pass (PASSES) for the viewport `rid`, and the rest of
## the frame's GPU time to `_other`. False when that frame holds no timestamps for it.
static func _add_passes(spent: Dictionary, rid: RID) -> bool:
	var rd := RenderingServer.get_rendering_device()
	var count := rd.get_captured_timestamps_count()
	var begin := "vp_begin_%d" % rid.get_id()
	var end := "vp_end_%d" % rid.get_id()
	var first := -1
	var last := -1
	for index in count:
		var label := rd.get_captured_timestamp_name(index)
		if label == begin:
			first = index
		elif label == end:
			last = index
	if first < 0 or last <= first:
		return false
	for index in range(first, last):
		var ms := (rd.get_captured_timestamp_gpu_time(index + 1) - rd.get_captured_timestamp_gpu_time(index)) / 1e6
		var pass_name: String = PASSES.get(rd.get_captured_timestamp_name(index), "misc")
		spent[pass_name] = float(spent.get(pass_name, 0.0)) + ms
	var whole := (rd.get_captured_timestamp_gpu_time(count - 1) - rd.get_captured_timestamp_gpu_time(0)) / 1e6
	var inside := (rd.get_captured_timestamp_gpu_time(last) - rd.get_captured_timestamp_gpu_time(first)) / 1e6
	spent["_other"] = float(spent.get("_other", 0.0)) + whole - inside
	return true

## One view's passes (mean ms over `frames` profiled frames) and what it drew, in the view and in its shadow maps.
static func _pass_line(name: String, spent: Dictionary, frames: int, rid: RID) -> String:
	var parts: PackedStringArray = []
	for pass_name in PASS_ORDER:
		if spent.has(pass_name):
			parts.append("%s %.2f" % [pass_name, float(spent[pass_name]) / frames])
	var drawn: PackedStringArray = []
	for type in [RenderingServer.VIEWPORT_RENDER_INFO_TYPE_VISIBLE, RenderingServer.VIEWPORT_RENDER_INFO_TYPE_SHADOW]:
		drawn.append("%s %d objects %d draws %dk tris" % ["view" if type == RenderingServer.VIEWPORT_RENDER_INFO_TYPE_VISIBLE else "shadows",
			RenderingServer.viewport_get_render_info(rid, type, RenderingServer.VIEWPORT_RENDER_INFO_OBJECTS_IN_FRAME),
			RenderingServer.viewport_get_render_info(rid, type, RenderingServer.VIEWPORT_RENDER_INFO_DRAW_CALLS_IN_FRAME),
			RenderingServer.viewport_get_render_info(rid, type, RenderingServer.VIEWPORT_RENDER_INFO_PRIMITIVES_IN_FRAME) / 1000])
	return "%-24s %s | other viewports %.2f\n%-24s %s" % [name, "  ".join(parts), float(spent.get("_other", 0.0)) / frames,
		"", "; ".join(drawn)]
