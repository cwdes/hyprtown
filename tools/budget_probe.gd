extends SceneTree
## The frame budget's in-process A/B (LOOK_PLAYBOOK, "A budget for the Nordic world"; DECISIONS 101, 124): the Nordic
## world's views drawn with one system or setting changed at a time, one after the other in one run with time held
## still, so what each costs and what it changes in the picture are measured against the same frame. Two separate runs
## differ by more than most of these (the GPU shared with other work, the probes' captures).
##   tools/run_godot.sh 600 /tmp/p.log --path . -d --resolution 1280x720 --script tools/budget_probe.gd -- \
##       --views=route_lodge_hall,route_lodge_plot_north --variants="base;off:haze;hide:class=AreaLight3D" [--rounds=3]
##       [--size=2560x1440] [--quality=ultra] [--light=dusk] [--shots=<folder>] [--frames=90] [--group=route]
## Each variant is a list of changes joined by +, laid over the world as it is (`base`: none):
##   hide:<pattern>         hide every node under the world whose name matches (Node.find_children's pattern)
##   hide:class=<Class>     hide every node of that class (AreaLight3D, OmniLight3D, SpotLight3D, Decal, GPUParticles3D...)
##   noshadow:class=<Class> those lights' shadows off; noshadow:<pattern> the matching geometry's shadows off
##   layer:<pattern or class=Class>=<bits>   those nodes and every visual under them moved off the first render layer
##                          onto <bits> (their other layers kept), e.g. with prop:class=AreaLight3D:light_cull_mask=1 to
##                          try a light that leaves them out
##   priority:<pattern>=<n>    the render priority of the materials those nodes draw with (the opaque pass and its depth
##                          pre-pass draw higher priorities first)
##   twin:<pattern>=<lod_bias> each matching mesh's shadow cast by a shadow-only twin whose level of detail takes that bias
## A pattern with a slash matches the node's path under the world (Environment/Rocks/Cell_*), else its name.
##   prop:<pattern or class=Class>:<property>=<value>   a property of those nodes, e.g.
##                          prop:class=AreaLight3D:area_range=6.0, prop:class=Light3D:light_volumetric_fog_energy=0.0
##   off:haze            the near haze off (the light's `near_haze` 0: scripts/nordic/budget.gd)
##   off:fog                the volumetric fog off altogether
##   off:window             the lodge's live window not drawn (scripts/nordic/interiors/lodge.gd)
##   set:<key>=<value>      a quality key laid over the preset (as tools/bench.gd --set: Quality and NordicLight), e.g.
##                          set:shadow_filter=3, set:volumetric_fog_size=48 (values as GDScript)
##   flag:<script>:<var>=<value>   a static variable of a script, e.g. flag:res://scripts/nordic/budget.gd:cull=false
##                          (how a change in code is switched off to compare it with what it replaced)
## --passes-of=<viewport name> times and breaks down another viewport (WindowView, the lodge's live window) instead.
##   project:<setting>=<value>     a project setting through RenderingServer where it has one (volumetric fog's size,
##                          depth and filter)
## --before=<script>:<var>=<value>[;...] sets static variables before the world is built (build-time changes' A/B).
## Hidden nodes are hidden again every frame after every script has run (a gate that shows a light again is overruled).
## For each view and variant it prints the median GPU time of the measured picture ("view"), the whole frame's GPU time
## from the renderer's timestamps when Godot runs with -d ("frame": other viewports such as the live window included),
## each against `base`, and with --passes the passes as tools/bench.gd prints them. Rounds are interleaved (every variant
## once, then again), and the median over rounds is reported. With --shots=<folder> the first round's frames are saved
## as <folder>/<view>__<variant index>.png for tools/pixel_diff.py, and with --shot-frames=N that many frames in a row
## (<view>__<index>_<k>.png after the first), which it averages: Ultra's FSR 2 jitters each frame.
const NordicViews = preload("res://tools/nordic_views.gd")
const Places = preload("res://scripts/nordic/places.gd")
const Quality = preload("res://scripts/nordic/quality.gd")
const Budget = preload("res://scripts/nordic/budget.gd")
const Bench = preload("res://tools/bench.gd")

## Keeps nodes hidden after every other script's _process (a gate may show them again each frame).
class Enforcer extends Node:
	var hidden: Array[Node] = []
	func _process(_delta: float) -> void:
		for node in hidden:
			if is_instance_valid(node) and node.get("visible") == true:
				node.set("visible", false)

var args := {}
var world: Node3D
var environment: Node3D
var frame: SubViewport
var enforcer: Enforcer
var passes := false

func _initialize() -> void:
	OS.set_environment("AGORA_PORT", "1")  # never talk to a running Agora server
	Engine.time_scale = 0.0  # the same frame for every variant
	for arg in OS.get_cmdline_user_args():
		var parts := arg.trim_prefix("--").split("=", true, 1)
		args[parts[0]] = parts[1] if parts.size() > 1 else ""
	run.call_deferred()

func run() -> void:
	if DisplayServer.get_name() == "headless":
		push_error("budget_probe.gd needs a real window.")
		quit(1)
		return
	DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
	passes = EngineDebugger.is_active() and EngineDebugger.has_profiler("visual")
	if passes:
		EngineDebugger.profiler_enable("visual", true)
	# --before=<script>:<var>=<value>[;...]: static variables set before the world is built (how a change made at build
	# time, such as interior_kit.gd's merge_bays, is switched off for the A/B).
	for pair in str(args.get("before", "")).split(";", false):
		var at := pair.rfind(":")
		var assignment := pair.substr(at + 1).split("=", true, 1)
		(load(pair.substr(0, at)) as Script).set(assignment[0], str_to_var(assignment[1]))
	world = load("res://scenes/nordic.tscn").instantiate()
	root.add_child(world)
	await process_frame
	world.ui.set_photo_mode(true)
	world.ui.finish_transitions()
	environment = world.get_node("Environment")
	enforcer = Enforcer.new()
	enforcer.process_priority = 100000
	root.add_child(enforcer)
	var pixels := str(args.get("size", "2560x1440")).split("x")
	frame = SubViewport.new()
	frame.size = Vector2i(int(pixels[0]), int(pixels[1]))
	frame.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	root.add_child(frame)
	Quality.tune_rendering(frame, load("res://scripts/nordic/light.gd").quality_options({"quality": world.quality}))
	var eye := Camera3D.new()
	frame.add_child(eye)
	eye.make_current()
	if world.get("sky_display") != null:
		world.sky_display.eye_camera = eye
	Budget.eye = eye
	root.disable_3d = true
	RenderingServer.viewport_set_measure_render_time(frame.get_viewport_rid(), true)
	if args.has("dump"):
		# The world's tree to --dump=<depth> levels: each node's class and how many nodes are under it.
		_dump(world, 0, int(args["dump"]) if args["dump"] != "" else 3)
		quit(0)
		return
	var names: PackedStringArray = str(args.get("views", "")).split(",", false)
	if args.has("group"):
		# --group=views,ref,route,detail: those groups' views in turn (the cast's left out, as tools/bench.gd does).
		names = PackedStringArray()
		for group in str(args["group"]).split(",", false):
			for name in NordicViews.names(group):
				if not name.begins_with("cast_") and name != "ref_10_cast" and not name in names:
					names.append(name)
	var variants: PackedStringArray = str(args.get("variants", "base")).split(";", false)
	var rounds := int(args.get("rounds", "3"))
	var frames := int(args.get("frames", "90"))
	var shots := str(args.get("shots", ""))
	if shots != "":
		DirAccess.make_dir_recursive_absolute(shots)
	print("PROBE %s quality, %s, %s, variants: %s" % [world.quality, world.light, frame.size, " | ".join(variants)])
	var exclude: Array[RID] = [(world.player as CollisionObject3D).get_rid()]
	# The generic building and plot views are place cameras (scripts/nordic/places.gd), which tell floor from roofs and
	# rails once the navigation mesh has synced.
	for frame in 120:
		if Places.ready(environment):
			break
		await physics_frame
	for name in names:
		var view: Dictionary = NordicViews.resolve(name, environment, exclude)
		if view.is_empty():
			push_warning("no view " + name)
			continue
		eye.global_transform = view["transform"]
		eye.fov = view["fov"]
		eye.projection = Camera3D.PROJECTION_PERSPECTIVE
		if float(view.get("ortho", 0.0)) > 0.0:
			eye.projection = Camera3D.PROJECTION_ORTHOGONAL
			eye.size = view["ortho"]
		await _frames(60)
		if args.has("lights"):
			# --lights: every light drawn in this view (on, in the tree, within its fade), nearest first.
			var lit := []
			for light: Light3D in world.find_children("*", "Light3D", true, false):
				if light is DirectionalLight3D or not light.is_visible_in_tree() or light.light_energy <= 0.0:
					continue
				var distance := light.global_position.distance_to(eye.global_position)
				if light.distance_fade_enabled and distance > light.distance_fade_begin + light.distance_fade_length:
					continue
				lit.append([distance, light])
			lit.sort_custom(func(a, b): return a[0] < b[0])
			print("PROBE lights in %s: %d" % [name, lit.size()])
			for pair in lit:
				var light: Light3D = pair[1]
				print("  %6.1f m  %-14s %-60s energy %.2f shadow %s range %.1f" % [pair[0], light.get_class(),
					str(world.get_path_to(light)), light.light_energy, light.shadow_enabled,
					float(light.get("omni_range") if light is OmniLight3D else (light.get("spot_range") if light is SpotLight3D else light.get("area_range")))])
		var results := {}  # variant -> {"view": [], "frame": [], "passes": [dict]}
		for round in rounds:
			for index in variants.size():
				var undo := _apply(variants[index])
				await _frames(int(args.get("settle", "45")))
				var measured := await _measure(frames)
				if round == 0 and shots != "":
					# Several frames in a row (--shot-frames): FSR 2 jitters the picture from frame to frame even with
					# time still, so tools/pixel_diff.py compares their averages.
					for k in int(args.get("shot-frames", "1")):
						if k > 0:
							await process_frame
						frame.get_texture().get_image().save_png("%s/%s__%d%s.png" % [shots, name, index, "" if k == 0 else "_%d" % k])
				undo.reverse()
				for undo_one in undo:
					undo_one.call()
				enforcer.hidden.clear()
				var r: Dictionary = results.get(index, {"view": [], "frame": [], "passes": []})
				r["view"].append(measured["view"])
				r["frame"].append(measured["frame"])
				r["passes"].append(measured["passes"])
				r["drawn"] = measured["drawn"]
				results[index] = r
		var base_view := _median(results[0]["view"])
		var base_frame := _median(results[0]["frame"])
		print("PROBE view %s" % name)
		for index in variants.size():
			var r: Dictionary = results[index]
			var v := _median(r["view"])
			var f := _median(r["frame"])
			print("  %-48s view %6.2f ms (%+.2f)   frame %6.2f ms (%+.2f)   [%s]" % [variants[index], v, v - base_view, f,
				f - base_frame, ", ".join(Array(r["view"]).map(func(x): return "%.2f" % x))])
			if passes:
				print("      " + _pass_text(r["passes"]))
			if r.has("drawn"):
				print("      " + str(r["drawn"]))
	print("PROBE DONE")
	world.queue_free()
	await process_frame
	quit(0)

func _frames(count: int) -> void:
	for k in count:
		await process_frame

## The median GPU time of the picture and of the whole frame over `count` frames, and the mean passes.
func _measure(count: int) -> Dictionary:
	var views: Array[float] = []
	var whole: Array[float] = []
	var spent := {}
	var profiled := 0
	var last := -1
	var rid := frame.get_viewport_rid()
	if args.has("passes-of"):
		# --passes-of=<name>: the passes of another viewport (the lodge's WindowView) instead of the picture's.
		var other := world.find_child(str(args["passes-of"]), true, false) as Viewport
		if other:
			rid = other.get_viewport_rid()
			RenderingServer.viewport_set_measure_render_time(rid, true)
	for k in count:
		await process_frame
		views.append(RenderingServer.viewport_get_measured_render_time_gpu(rid))
		if passes:
			var rd := RenderingServer.get_rendering_device()
			var captured := rd.get_captured_timestamps_frame()
			if captured != last and rd.get_captured_timestamps_count() > 1:
				var n := rd.get_captured_timestamps_count()
				whole.append((rd.get_captured_timestamp_gpu_time(n - 1) - rd.get_captured_timestamp_gpu_time(0)) / 1e6)
				if Bench._add_passes(spent, rid):
					profiled += 1
			last = captured
	var mean := {}
	for key in spent:
		mean[key] = float(spent[key]) / maxi(profiled, 1)
	# What the picture drew in its last frame, in the view and in its shadow maps (objects, draws, triangles).
	var drawn: PackedStringArray = []
	for type in [RenderingServer.VIEWPORT_RENDER_INFO_TYPE_VISIBLE, RenderingServer.VIEWPORT_RENDER_INFO_TYPE_SHADOW]:
		drawn.append("%s %d objects %d draws %dk tris" % ["view" if type == RenderingServer.VIEWPORT_RENDER_INFO_TYPE_VISIBLE else "shadows",
			RenderingServer.viewport_get_render_info(rid, type, RenderingServer.VIEWPORT_RENDER_INFO_OBJECTS_IN_FRAME),
			RenderingServer.viewport_get_render_info(rid, type, RenderingServer.VIEWPORT_RENDER_INFO_DRAW_CALLS_IN_FRAME),
			RenderingServer.viewport_get_render_info(rid, type, RenderingServer.VIEWPORT_RENDER_INFO_PRIMITIVES_IN_FRAME) / 1000])
	return {"view": _median(views), "frame": _median(whole) if not whole.is_empty() else 0.0, "passes": mean,
		"drawn": "; ".join(drawn)}

static func _median(values: Array) -> float:
	if values.is_empty():
		return 0.0
	var sorted := values.duplicate()
	sorted.sort()
	return float(sorted[sorted.size() / 2])

static func _pass_text(rounds: Array) -> String:
	var parts: PackedStringArray = []
	for pass_name in Bench.PASS_ORDER + ["_other"]:
		var values := []
		for spent: Dictionary in rounds:
			if spent.has(pass_name):
				values.append(spent[pass_name])
		if not values.is_empty():
			parts.append("%s %.2f" % ["other" if pass_name == "_other" else pass_name, _median(values)])
	return "  ".join(parts)

## Lays one variant's changes over the world; returns what undoes them.
func _apply(variant: String) -> Array[Callable]:
	var undo: Array[Callable] = []
	if variant == "base":
		return undo
	for change in variant.split("+", false):
		var kind := change.get_slice(":", 0)
		var what := change.substr(kind.length() + 1)
		match kind:
			"hide":
				for node in _find(what):
					if node.get("visible") == true:
						enforcer.hidden.append(node)
						node.set("visible", false)
						undo.append(node.set.bind("visible", true))
			"layer":
				# layer:<pattern or class=Class>=<bits>: those nodes and every visual under them moved off the first render
				# layer onto <bits>, their other layers kept (how a light's cull mask that leaves them out is tried).
				var pair := what.rsplit("=", true, 1)
				for node in _find(pair[0]):
					for visual in [node] + node.find_children("*", "VisualInstance3D", true, false):
						if visual is VisualInstance3D:
							var was: int = visual.layers
							visual.layers = (was & ~1) | int(pair[1])
							undo.append(visual.set.bind("layers", was))
			"priority":
				# priority:<pattern or class=Class>=<n>: the render priority of every material those nodes and the
				# meshes under them draw with (Godot draws the opaque pass, its depth pre-pass included, in priority order,
				# higher first), e.g. the floors that cover the ground drawn before it.
				var pair := what.rsplit("=", true, 1)
				var seen := {}
				for node in _find(pair[0]):
					for mesh_instance in [node] + node.find_children("*", "MeshInstance3D", true, false):
						if not mesh_instance is MeshInstance3D or (mesh_instance as MeshInstance3D).mesh == null:
							continue
						for surface in (mesh_instance as MeshInstance3D).mesh.get_surface_count():
							var material := (mesh_instance as MeshInstance3D).get_active_material(surface)
							if material != null and not seen.has(material):
								seen[material] = true
								undo.append(material.set.bind("render_priority", material.render_priority))
								material.render_priority = int(pair[1])
			"twin":
				# twin:<pattern>=<lod_bias>: each matching mesh casts no shadow itself; a shadow-only twin of it (the same
				# mesh) does, its level of detail chosen with that bias (under 1: coarser) in the shadow maps only.
				var pair := what.rsplit("=", true, 1)
				for node in _find(pair[0]):
					var mesh_instance := node as MeshInstance3D
					if mesh_instance == null or mesh_instance.cast_shadow == GeometryInstance3D.SHADOW_CASTING_SETTING_OFF:
						continue
					var twin := mesh_instance.duplicate(0) as MeshInstance3D
					twin.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_SHADOWS_ONLY
					twin.lod_bias = float(pair[1])
					mesh_instance.add_sibling(twin)
					var was: int = mesh_instance.cast_shadow
					mesh_instance.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
					undo.append(mesh_instance.set.bind("cast_shadow", was))
					undo.append(twin.free)
			"noshadow":
				for node in _find(what):
					if node is Light3D and (node as Light3D).shadow_enabled:
						(node as Light3D).shadow_enabled = false
						undo.append(node.set.bind("shadow_enabled", true))
					elif node is GeometryInstance3D and node.cast_shadow != GeometryInstance3D.SHADOW_CASTING_SETTING_OFF:
						var was: int = node.cast_shadow
						node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
						undo.append(node.set.bind("cast_shadow", was))
			"prop":
				# prop:<pattern or class=Class>:<property>=<value>
				var at := what.rfind(":")
				var pair := what.substr(at + 1).split("=", true, 1)
				var value = str_to_var(pair[1])
				for node in _find(what.substr(0, at)):
					if pair[0] in node:
						var was = node.get(pair[0])
						node.set(pair[0], value)
						undo.append(node.set.bind(pair[0], was))
			"shader":
				# shader:<shader path part>=<res path>: every material with that shader drawn with another (its uniforms
				# kept), e.g. a copy of the glass with shadows_disabled.
				var pair := what.split("=", true, 1)
				var other := load(pair[1]) as Shader
				var seen := {}
				for geometry: MeshInstance3D in world.find_children("*", "MeshInstance3D", true, false):
					if geometry.mesh == null:
						continue
					for surface in geometry.mesh.get_surface_count():
						var material := geometry.get_active_material(surface) as ShaderMaterial
						if material != null and material.shader != null and pair[0] in material.shader.resource_path \
								and not seen.has(material):
							seen[material] = true
							undo.append(material.set.bind("shader", material.shader))
							material.shader = other
			"unshade":
				# unshade:<shader path part>: every surface drawn with that shader drawn instead with a plain unshaded
				# material of its kind (transparent or not): what that shader's lighting costs.
				var plain := StandardMaterial3D.new()
				plain.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
				plain.albedo_color = Color(0.2, 0.25, 0.27, 0.12)
				plain.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
				for geometry: MeshInstance3D in world.find_children("*", "MeshInstance3D", true, false):
					if geometry.mesh == null:
						continue
					for surface in geometry.mesh.get_surface_count():
						var material := geometry.get_active_material(surface)
						if material is ShaderMaterial and (material as ShaderMaterial).shader != null \
								and what in (material as ShaderMaterial).shader.resource_path:
							var was := geometry.get_surface_override_material(surface)
							geometry.set_surface_override_material(surface, plain)
							undo.append(geometry.set_surface_override_material.bind(surface, was))
			"merge":
				# merge:area (a prototype): the rooms' daylight bays (Kit.window_lights(): one area light per bay) as one
				# area light per glass plane, the bays hidden.
				var groups := {}
				for light: Light3D in world.find_children("WindowLight_*", "Light3D", true, false):
					if not light.visible:
						continue
					var normal := light.global_basis.z.normalized()
					var key := "%s|%.2f,%.2f,%.2f|%.1f|%.1f|%.1f" % [light.get_parent().get_instance_id(), normal.x, normal.y,
						normal.z, normal.dot(light.global_position), light.global_position.y, (light.get("area_size") as Vector2).y]
					if not groups.has(key):
						groups[key] = []
					groups[key].append(light)
				# merge:area@<gain>@<range>@<most>: runs of at most <most> neighbouring bays each as one light.
				var tune := what.split("@")
				var most := int(tune[3]) if tune.size() > 3 else 1000
				var runs := []
				for key in groups:
					var row: Array = groups[key]
					var axis: Vector3 = (row[0] as Light3D).global_basis.x.normalized()
					row.sort_custom(func(a, b): return axis.dot(a.global_position) < axis.dot(b.global_position))
					var count := ceili(float(row.size()) / most)
					for c in count:
						runs.append(row.slice(c * row.size() / count, (c + 1) * row.size() / count))
				for bays: Array in runs:
					if bays.size() < 2:
						continue
					var first: Light3D = bays[0]
					var along := first.global_basis.x.normalized()
					var low := INF
					var high := -INF
					for bay: Light3D in bays:
						var half_width := (bay.get("area_size") as Vector2).x * 0.5
						low = minf(low, along.dot(bay.global_position) - half_width)
						high = maxf(high, along.dot(bay.global_position) + half_width)
					var merged: Light3D = first.duplicate()
					merged.name = "Merged_%d" % merged.get_instance_id()
					first.get_parent().add_child(merged)
					merged.global_basis = first.global_basis
					merged.global_position = first.global_position + along * ((low + high) * 0.5 - along.dot(first.global_position))
					merged.set("area_size", Vector2(high - low, (first.get("area_size") as Vector2).y))
					merged.visible = true
					# Godot spreads an area light's energy over its area: n bays as one rect need n times the energy.
					# The merged light's energy times <gain>, and another <range>.
					merged.light_energy = first.light_energy * bays.size() * (float(tune[1]) if tune.size() > 1 else 1.0)
					if tune.size() > 2:
						merged.set("area_range", float(tune[2]))
					undo.append(merged.free)
					for bay: Light3D in bays:
						enforcer.hidden.append(bay)
						bay.visible = false
						undo.append(bay.set.bind("visible", true))
			"off":
				var atmosphere := (environment.get_node("Atmosphere") as WorldEnvironment).environment
				match what:
					"haze":
						var was = atmosphere.get_meta("near_haze", 0.0)
						atmosphere.set_meta("near_haze", 0.0)
						undo.append(atmosphere.set_meta.bind("near_haze", was))
					"fog":
						var budget := environment.get_node_or_null("Budget")
						if budget:
							budget.process_mode = Node.PROCESS_MODE_DISABLED
						atmosphere.volumetric_fog_enabled = false
						undo.append(func():
							atmosphere.volumetric_fog_enabled = true
							if budget:
								budget.process_mode = Node.PROCESS_MODE_INHERIT)
					"window":
						for lodge in environment.find_children("*", "", true, false):
							if lodge.has_method("screen_in_view") and lodge.get("view") is SubViewport:
								lodge.process_mode = Node.PROCESS_MODE_DISABLED
								var view: SubViewport = lodge.get("view")
								var mode := view.render_target_update_mode
								view.render_target_update_mode = SubViewport.UPDATE_DISABLED
								undo.append(func():
									lodge.process_mode = Node.PROCESS_MODE_INHERIT
									view.render_target_update_mode = mode)
			"set":
				var pair := what.split("=", true, 1)
				var options := {"quality": world.quality, pair[0]: str_to_var(pair[1])}
				var NordicLight = load("res://scripts/nordic/light.gd")
				NordicLight.set_quality(environment, options, world.light)
				Quality.tune_rendering(frame, NordicLight.quality_options(options))
				undo.append(func():
					NordicLight.set_quality(environment, {"quality": world.quality}, world.light)
					Quality.tune_rendering(frame, NordicLight.quality_options({"quality": world.quality})))
			"flag":
				var at := what.rfind(":")
				var script := load(what.substr(0, at)) as Script
				var pair := what.substr(at + 1).split("=", true, 1)
				var was = script.get(pair[0])
				script.set(pair[0], str_to_var(pair[1]))
				undo.append(script.set.bind(pair[0], was))
			"project":
				var pair := what.split("=", true, 1)
				var value = str_to_var(pair[1])
				var was = ProjectSettings.get_setting(pair[0])
				_project(pair[0], value)
				undo.append(_project.bind(pair[0], was))
			_:
				push_error("unknown change " + change)
	return undo

## Project settings the renderer reads at start, set through RenderingServer.
static func _project(setting: String, value) -> void:
	ProjectSettings.set_setting(setting, value)
	var fog := "rendering/environment/volumetric_fog/"
	if setting.begins_with(fog):
		RenderingServer.environment_set_volumetric_fog_volume_size(
			int(ProjectSettings.get_setting(fog + "volume_size", 64)), int(ProjectSettings.get_setting(fog + "volume_depth", 64)))
		RenderingServer.environment_set_volumetric_fog_filter_active(bool(ProjectSettings.get_setting(fog + "use_filter", true)))

static func _dump(node: Node, depth: int, deepest: int) -> void:
	print("%s%s (%s) %d" % ["  ".repeat(depth), node.name, node.get_class(), node.find_children("*", "", true, false).size()])
	if depth < deepest:
		for child in node.get_children():
			_dump(child, depth + 1, deepest)

## The nodes a `hide:` or `noshadow:` names: `class=<Class>` every node of that class, a pattern with a slash the nodes
## whose path under the world matches it, else a name pattern.
func _find(what: String) -> Array[Node]:
	var found: Array[Node] = []
	if what.begins_with("class="):
		found.assign(world.find_children("*", what.trim_prefix("class="), true, false))
	elif "/" in what:
		# A pattern with a slash matches the node's path under the world (Environment/Rocks/Cell_*).
		found.assign(world.find_children("*", "", true, false).filter(
			func(node: Node): return str(world.get_path_to(node)).match(what)))
	else:
		found.assign(world.find_children(what, "", true, false))
	return found
