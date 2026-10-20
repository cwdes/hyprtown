extends SceneTree
## The Nordic world's life layer (docs/research/case_studies_life.md, the first batch; DECISIONS 107):
##   - one wind for every sense: scripts/nordic/wind.gd's gust() and swell() are the shader include's sums term for
##     term (nordic_wind.gdshaderinc), no Nordic shader reads the gust or the swell on its own TIME, and the world
##     sets the shared clock (`nordic_time`) the shaders read from the same `Wind.time` the CPU reads;
##   - ambient sound (scripts/nordic/ambience.gd): its buses, a room per furnished room, the emitters where they belong,
##     what you hear following where you stand (the falls at its pool, the outside through the glass inside, the
##     jetty's water only with the jetty), the wind's brightness following the gust, the "?" sheet's volumes, every
##     sound CC0 and in the manifest, and nothing in it reading a record;
##   - the moored boat (scripts/nordic/moorings.gd) rides the swell in place, its lines' sag changing, never leaving;
##   - the fires (shaders/nordic_fire.gdshader, scripts/nordic/interiors/fire.gd): their light on the flames' own breath,
##     a glow up the wall over each, the linear fire a curtain along its burner;
##   - the gulls (scripts/nordic/birds.gd): 10 to 30, circling and sitting, a sitting one lifting off as you come near
##     and coming down to a perch away from you, the jetty's piles only while the jetty is there, fewer at dusk;
##   - the lodge's chimney smoke at dusk, bent downwind (scripts/nordic/smoke.gd); fish rings over open water and a seal
##     now and then (scripts/nordic/sea_life.gd); dust in the lodge's and the hall's window light in Ultra
##     (scripts/nordic/motes.gd).
## CPU/state checks only, offline, no audio hardware: they say nothing about how it looks or sounds (tools/
## review_motion.sh films it).
##   godot --headless --path . --script tests/nordic_life_test.gd
const Wait = preload("res://tests/wait.gd")
const Wind = preload("res://scripts/nordic/wind.gd")
const Ambience = preload("res://scripts/nordic/ambience.gd")
const Settings = preload("res://scripts/ui/settings.gd")
const Fire = preload("res://scripts/nordic/interiors/fire.gd")
const Life = preload("res://scripts/nordic/sea_life.gd")
const WIND_INCLUDE := "res://shaders/nordic_wind.gdshaderinc"
const WIND_SCRIPT := "res://scripts/nordic/wind.gd"

var finished := false
var scene: Node3D

func _initialize() -> void:
	OS.set_environment("AGORA_PORT", "1")
	run.call_deferred()
	watchdog.call_deferred()

func watchdog() -> void:
	await create_timer(120.0).timeout
	if not finished:
		push_error("Nordic life test timed out.")
		quit(1)

func run() -> void:
	twin()
	gusts()
	assert(ResourceLoader.exists("res://scenes/nordic_environment.scn"), "Bake the Nordic world first: godot --headless --path . --script tools/bake_environment.gd")
	scene = load("res://scenes/nordic.tscn").instantiate()
	root.add_child(scene)
	await process_frame
	await physics_frame
	await clock()
	buses()
	sources()
	await listening()
	await moorings()
	await fires()
	await gulls()
	await sea_and_smoke()
	await motes()
	# The world out before quitting, so the mixer lets go of the recordings it was playing.
	scene.queue_free()
	await create_timer(0.3).timeout
	finished = true
	Wait.done(self, "PASS: one wind and one swell for every sense (the CPU's twin matches the shaders' sums and shares their clock); ambient sound by place, light and wind, through the glass inside, CC0 and fetched, nature only; the moored boat rides the swell in place, its lines sagging and tightening; the fires breathe with their flames, glow up the wall, the linear one a curtain; gulls circle and sit, lift off as you come near and come down away from you, fewer at dusk; smoke from the lodge's chimney at dusk, pushed downwind; fish rings over open water and a seal now and then; dust in the window light in Ultra")

## The numbers in a function's body, in order (a GDScript or shading-language function, up to the next blank line).
static func literals(source: String, header: String) -> PackedFloat64Array:
	var start := source.find(header)
	assert(start >= 0, "Found %s." % header)
	var body := source.substr(start + header.length())
	var end := body.find("\n\n")
	if end >= 0:
		body = body.substr(0, end)
	var numbers := PackedFloat64Array()
	var pattern := RegEx.create_from_string("(?<![A-Za-z_0-9.])-?[0-9]+\\.[0-9]+")
	for found in pattern.search_all(body):
		numbers.append(float(found.get_string()))
	return numbers

## gust() and swell() are nordic_gust() and nordic_swell(), term for term; the constants agree with the shaders'.
func twin() -> void:
	var shader := FileAccess.get_file_as_string(WIND_INCLUDE)
	var script := FileAccess.get_file_as_string(WIND_SCRIPT)
	assert(shader.contains("global uniform float nordic_time;"), "The include reads the shared clock.")
	var pairs := [["float nordic_gust(", "static func gust("], ["float nordic_swell(", "static func swell("]]
	for pair: Array in pairs:
		var gpu := literals(shader, pair[0])
		var cpu := literals(script, pair[1])
		assert(gpu.size() > 6 and gpu == cpu, "%s and %s use the same numbers in the same order: %s against %s." % [pair[0], pair[1], gpu, cpu])
	assert(shader.contains("const vec2 NORDIC_WIND = vec2(%.4f, %.4f);" % [Wind.WIND.x, Wind.WIND.y]), "The same wind direction.")
	assert(shader.contains("const float NORDIC_GUST_SPEED = %.1f;" % Wind.GUST_SPEED), "The same gust speed.")
	for path in ["res://shaders/nordic_sea.gdshader", "res://shaders/nordic_damp.gdshader"]:
		var text := FileAccess.get_file_as_string(path)
		assert(text.contains("uniform vec2 swell_from = vec2(%.2f, %.2f);" % [Wind.SWELL_FROM.x, Wind.SWELL_FROM.y]), "%s's swell comes from where wind.gd's does." % path)
	# Every Nordic shader that reads the gust or the swell reads it on the shared clock.
	for file in DirAccess.get_files_at("res://shaders"):
		if not file.begins_with("nordic_") or file.ends_with(".uid"):
			continue
		var text := FileAccess.get_file_as_string("res://shaders/" + file)
		for line in text.split("\n"):
			if (line.contains("nordic_gust(") or line.contains("nordic_swell(") or line.contains("flora_wind(")) and not line.strip_edges().begins_with("//"):
				assert(not line.contains("TIME"), "%s reads the wind on the shared clock, not TIME: %s" % [file, line.strip_edges()])

## The gusts come about every 20 to 25 s at a place, and the swell every 5 to 6 s, as the shaders' do.
func gusts() -> void:
	var p := Vector2(-20.0, 10.0)
	var rises := 0
	var was := Wind.gust(p, 0.0) > 0.5
	var lowest := 1.0
	var highest := 0.0
	for step in range(1, 6000):
		var g := Wind.gust(p, step * 0.1)
		lowest = minf(lowest, g)
		highest = maxf(highest, g)
		var now := g > 0.5
		if now and not was:
			rises += 1
		was = now
	var period := 600.0 / maxf(rises, 1)
	assert(period > 12.0 and period < 40.0, "A gust about every 20 to 25 s: %.1f s." % period)
	assert(lowest < 0.1 and highest > 0.9, "Lulls and gusts: %.2f to %.2f." % [lowest, highest])
	var crests := 0
	var before := Wind.swell(p, 0.0)
	var rising := false
	for step in range(1, 1200):
		var s := Wind.swell(p, step * 0.05)
		if rising and s < before:
			crests += 1
		rising = s > before
		before = s
	assert(crests >= 8 and crests <= 14, "A swell every 5 to 6 s: %d crests in a minute." % crests)

## The world sets the shaders' clock from the CPU's, every frame.
func clock() -> void:
	var wind := scene.get_node_or_null("Environment/Wind")
	assert(wind != null, "The world has its wind.")
	var start := Wind.time
	assert(await Wait.until(self, func(): return Wind.time > start + 0.05), "The clock runs.")
	await process_frame
	# The renderer answers what it holds only where it keeps the globals on the CPU side (not with --headless's dummy).
	var shared = RenderingServer.global_shader_parameter_get("nordic_time")
	if shared != null:
		assert(absf(float(shared) - Wind.time) < 0.001, "The shaders read the CPU's clock: %.3f against %.3f." % [float(shared), Wind.time])

## The ambience's buses, chained as ambience.gd says, with the glass's low-pass, the wind's and the room's reverb.
func buses() -> void:
	for pair in [[Ambience.BUS, "Master"], [Ambience.OUTSIDE_BUS, Ambience.BUS], [Ambience.WIND_BUS, Ambience.OUTSIDE_BUS],
			[Ambience.ROOM_BUS, Ambience.BUS]]:
		var index := AudioServer.get_bus_index(pair[0])
		assert(index > 0, "The %s bus." % pair[0])
		assert(AudioServer.get_bus_send(index) == pair[1], "%s sends to %s." % pair)
	assert(AudioServer.get_bus_effect(AudioServer.get_bus_index(Ambience.OUTSIDE_BUS), 0) is AudioEffectLowPassFilter, "The glass.")
	assert(AudioServer.get_bus_effect(AudioServer.get_bus_index(Ambience.WIND_BUS), 0) is AudioEffectLowPassFilter, "The wind's brightness.")
	assert(AudioServer.get_bus_effect(AudioServer.get_bus_index(Ambience.ROOM_BUS), 0) is AudioEffectReverb, "The room.")
	# The "?" sheet's volumes (headless settings live in memory only).
	Settings.set_ambience_volume(0.35)
	Ambience.apply_volumes()
	assert(absf(AudioServer.get_bus_volume_db(AudioServer.get_bus_index(Ambience.BUS)) - linear_to_db(0.35)) < 0.01, "The ambience's volume.")
	Settings.set_ambience_volume(0.0)
	Ambience.apply_volumes()
	assert(AudioServer.is_bus_mute(AudioServer.get_bus_index(Ambience.BUS)), "Off is off.")
	Settings.set_ambience_volume(Settings.DEFAULT_AMBIENCE)
	Settings.set_master_volume(1.0)
	Ambience.apply_volumes()
	assert(Settings.DEFAULT_AMBIENCE < 1.0, "Quiet by default.")

## Every sound is a CC0 recording the manifest lists (fetched, never committed), and nothing in the ambience reads a
## record of what the agents do.
func sources() -> void:
	var manifest: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://assets/manifest.json"))
	var files := {}
	for entry: Dictionary in (manifest["freesound"]["sounds"] as Dictionary).values():
		assert(entry["license"] == "CC0", "Only CC0 sounds: %s." % entry["file"])
		files[entry["file"]] = true
	for key: String in Ambience.SOUNDS:
		var sound: Dictionary = Ambience.SOUNDS[key]
		assert(sound.has("level"), "%s has the level it is played at." % key)
		if sound.has("file"):
			assert(files.has(sound["file"]), "%s's file is in the manifest." % key)
		for cut: Array in sound.get("cuts", []):
			assert(files.has(cut[0]), "%s's cut's file is in the manifest." % key)
	# A worktree links assets/external from the main checkout (CLAUDE.md), and a pattern ending in "/" matches only a
	# folder, not a link, so the line has no slash at its end (a60f1d87).
	var ignored := FileAccess.get_file_as_string("res://.gitignore").split("\n")
	assert(ignored.has("assets/external") or ignored.has("/assets/external"), "Fetched sounds stay out of git, a folder or a link.")
	var text := FileAccess.get_file_as_string("res://scripts/nordic/ambience.gd")
	for word in ["sidecar", "approvals", "charter_record", "run_events"]:
		assert(not text.contains(word), "The ambience follows nature, never a record (%s)." % word)

## Where you stand decides what you hear: the falls at the pool, inside a room the outside through the glass and the
## fire in the room's reverb, the jetty's water only while the jetty is there, the wind's brightness in a gust.
func listening() -> void:
	var ambience: Node3D = scene.ambience
	assert(ambience != null and ambience.get_parent().name == "Environment", "The world has its ambience.")
	assert(ambience.rooms.size() >= 6, "A room for each furnished room: %d." % ambience.rooms.size())
	for room: Dictionary in ambience.rooms:
		var area: Area3D = room["area"]
		assert(area.audio_bus_override and area.audio_bus_name == Ambience.ROOM_BUS and area.collision_layer == Ambience.ROOM_LAYER)
		assert(not area.monitoring, "The rooms' areas watch nothing.")
	assert((ambience.spots.get("falls", []) as Array).size() == 1, "The falls.")
	assert((ambience.spots.get("lapping", []) as Array).size() >= 3, "Water at the piles.")
	assert((ambience.spots.get("surf", []) as Array).size() >= 4, "The swell on the skerries.")
	var hearths := scene.get_node("Environment/Buildings").find_children("FireLight", "OmniLight3D", true, false) \
		.filter(func(light: Node): return light.get_parent().name != "HomeWing").map(func(light: Node): return light.get_parent().get_script().resource_path.get_file())
	hearths.sort()
	assert(hearths == ["council_hall.gd", "lodge.gd"] and (ambience.spots.get("fire", []) as Array).size() == 2,
		"The lodge's hearth and the council hall's (DECISIONS 195): %s." % [hearths])
	assert((ambience.spots.get("gas_fire", []) as Array).size() == 1, "The home wing's gas fire, with its own sound (DECISIONS 114).")
	for label: String in ambience.loops:
		var loop = ambience.loops[label]
		if loop.key in ["fire", "gas_fire"]:
			for player in loop.players:
				assert(player.bus == Ambience.ROOM_BUS and player.area_mask == Ambience.ROOM_LAYER, "A fire sounds in its room.")
		elif loop.has_meta("reach"):
			for player in loop.players:
				assert(player.area_mask == 0, "Outside sources are never re-routed by a room.")
	var camera := Camera3D.new()
	scene.add_child(camera)
	camera.make_current()
	# At the falls' pool.
	camera.global_position = Ambience.FALLS_AT + Vector3(14.0, -3.0, -6.0)
	await Wait.until(self, func(): return ambience.loops["Falls"].target == 1.0 and not ambience.inside)
	assert(ambience.loops["Falls"].target == 1.0, "The falls at its pool.")
	# In a room with a fire: the room whose box holds the lodge's hearth, in its middle.
	var fire: Node3D = scene.get_node("Environment/Buildings").find_children("FireLight", "OmniLight3D", true, false)[0]
	var middle := Vector3.INF
	for room: Dictionary in ambience.rooms:
		var frame: Transform3D = room["frame"]
		if (room["box"] as AABB).grow(0.5).has_point(frame.affine_inverse() * fire.global_position):
			middle = frame.origin
	assert(middle != Vector3.INF, "The fire is in a room.")
	camera.global_position = middle
	assert(await Wait.until(self, func(): return ambience.inside and ambience.indoors > 0.99), "Inside a room.")
	var outside := AudioServer.get_bus_index(Ambience.OUTSIDE_BUS)
	var glass := AudioServer.get_bus_effect(outside, 0) as AudioEffectLowPassFilter
	assert(glass.cutoff_hz < 2000.0 and AudioServer.get_bus_volume_db(outside) < -5.0, "The outside through the glass: %.0f Hz." % glass.cutoff_hz)
	var near_fire := 0
	for label: String in ambience.loops:
		if ambience.loops[label].key == "fire" and ambience.loops[label].target == 1.0:
			near_fire += 1
	assert(near_fire >= 1, "The fire by you sounds.")
	# Out on the jetty: offline there is no charter, so no jetty, and no water at its piles.
	camera.global_position = Ambience.Layout.JETTY["at"] + Vector3(0.0, 1.7, 0.0)
	assert(await Wait.until(self, func(): return not ambience.inside and ambience.indoors == 0.0), "Out again.")
	assert(glass.cutoff_hz > 15000.0 and absf(AudioServer.get_bus_volume_db(outside)) < 0.01, "The world opens up (%.0f Hz, %.3f dB, indoors %.4f)." % [glass.cutoff_hz, AudioServer.get_bus_volume_db(outside), ambience.indoors])
	assert(ambience.loops["LappingJetty"].target == 0.0, "No jetty, no lapping at its piles.")
	var jetty: Node3D = scene.get_node("Environment/Grants/Jetty")
	jetty.visible = true
	assert(await Wait.until(self, func(): return ambience.loops["LappingJetty"].target == 1.0), "The jetty's water while it is there.")
	jetty.visible = false
	# The wind's brightness follows the gust at the listener.
	var spot := Vector2(camera.global_position.x, camera.global_position.z)
	Wind.set_time(lull_or_gust(spot, false))
	await process_frame
	var dull := (AudioServer.get_bus_effect(AudioServer.get_bus_index(Ambience.WIND_BUS), 0) as AudioEffectLowPassFilter).cutoff_hz
	Wind.set_time(lull_or_gust(spot, true))
	await process_frame
	var bright := (AudioServer.get_bus_effect(AudioServer.get_bus_index(Ambience.WIND_BUS), 0) as AudioEffectLowPassFilter).cutoff_hz
	assert(bright > dull * 2.0, "A gust is heard brighter than a lull: %.0f against %.0f Hz." % [bright, dull])
	# Dusk: thinner, the gulls fewer, the oystercatchers out.
	assert(Ambience.LIGHT_MIX["dusk"]["gull"] < Ambience.LIGHT_MIX["overcast"]["gull"] and Ambience.LIGHT_MIX["dusk"]["wader"] > 0.0)
	camera.queue_free()

## A clock at which `p` is in a gust (or a lull).
static func lull_or_gust(p: Vector2, gust: bool) -> float:
	for step in 600:
		var t := step * 0.5
		var g := Wind.gust(p, t)
		if (gust and g > 0.9) or (not gust and g < 0.05):
			return t
	return 0.0

## The boat rides the swell in place: it heaves and rolls a little, never leaves its mooring, and its lines' sag
## changes as it moves; it and its lines come and go with its grant.
func moorings() -> void:
	var moorings: Node3D = scene.get_node("Environment/Moorings")
	var boat: Node3D = scene.get_node("Environment/Grants/Boat")
	assert(not moorings.riders.is_empty(), "The hull rides.")
	assert(moorings.lines.size() == 2, "Two mooring lines.")
	for line: Dictionary in moorings.lines:
		assert((line["mesh"] as ImmediateMesh).get_surface_count() == 1)
	var rest := boat.global_position
	var heaves: Array[float] = []
	var sags: Array[float] = []
	boat.visible = true
	for k in 40:
		Wind.set_time(100.0 + k * 0.37)
		var target: Vector3 = moorings.motion(Wind.time)
		heaves.append(target.x)
		assert(absf(target.x) <= Wind.SWELL_HEIGHT * 0.5 + 0.001 and absf(target.y) < 0.08 and absf(target.z) < 0.12, "A gentle ride: %s." % target)
		await process_frame
		sags.append(float(moorings.state()["sags"][0]))
	assert(heaves.max() - heaves.min() > Wind.SWELL_HEIGHT * 0.3, "It heaves with the swell.")
	assert(sags.max() - sags.min() > 0.002, "Its lines sag and come taut: %.3f to %.3f." % [sags.min(), sags.max()])
	assert(boat.global_position == rest, "It never leaves its mooring.")
	assert(moorings.ride.origin.length() < 0.2, "It bobs in place.")
	boat.visible = false
	for child in boat.get_children():
		if child is MeshInstance3D:
			assert(not child.is_visible_in_tree(), "Its lines go with it.")

## The fires breathe with their flames: the fire's light follows the shader's own breath on the world's clock
## (Fire.flicker() is fire_flicker() term for term), each has a warm glow thrown up the concrete over it, and the
## linear fire is a curtain along its burner, not a row of identical teeth.
func fires() -> void:
	var shader := FileAccess.get_file_as_string("res://shaders/nordic_fire.gdshader")
	var script := FileAccess.get_file_as_string("res://scripts/nordic/interiors/fire.gd")
	var gpu := literals(shader, "float fire_flicker(")
	var cpu := literals(script, "static func flicker(")
	assert(gpu.size() > 8 and gpu == cpu, "The flames' breath and their light's: %s against %s." % [gpu, cpu])
	assert(shader.contains("fire_flicker(clock, 0.0)") and script.contains("flicker(Wind.time, 0.0)"), "Both on the world's clock.")
	var buildings := scene.get_node("Environment/Buildings")
	var lights := buildings.find_children("FireLight", "OmniLight3D", true, false)
	assert(lights.size() == 3, "Three fires: the lodge's hearth, the home wing's linear fire, the council hall's hearth (DECISIONS 195).")
	for light: OmniLight3D in lights:
		var room: Node3D = light.get_parent()
		var glow := room.get_node_or_null("FireGlow") as SpotLight3D
		assert(glow != null and not glow.shadow_enabled, "%s throws a glow up the wall." % room.name)
		assert((glow.global_basis * Vector3.FORWARD).y > 0.5, "The glow is aimed up the wall.")
	# The clock held, so the light is read at the moment it was set.
	var wind := scene.get_node("Environment/Wind")
	wind.process_mode = Node.PROCESS_MODE_DISABLED
	for k in 3:
		Wind.set_time(200.0 + k * 0.23)
		await process_frame
		var breath := Fire.flicker(Wind.time, 0.0)
		for light: OmniLight3D in lights:
			var base: float = light.get_parent().FIRE_ENERGY
			assert(absf(light.light_energy - base * breath) < 0.001, "The fire's light follows its flames.")
	wind.process_mode = Node.PROCESS_MODE_INHERIT
	var wing: Node3D = buildings.get_node("Lodge/Interior/HomeWing")
	var flames := wing.get_node("Flames") as MeshInstance3D
	var curtains := 0
	for surface in flames.mesh.get_surface_count():
		var material := flames.get_surface_override_material(surface) if flames.get_surface_override_material(surface) else flames.mesh.surface_get_material(surface)
		if material is ShaderMaterial and float((material as ShaderMaterial).get_shader_parameter("curtain")) > 0.5:
			curtains += 1
	assert(curtains >= 1 and flames.mesh.get_surface_count() <= 3, "The linear fire is a curtain along its burner.")

## The gulls: one MultiMesh, some circling and some sitting, fewer at dusk; a sitting gull lifts off when you come
## within a few metres and later comes down to a free perch away from you; perches on the jetty only while it is there.
func gulls() -> void:
	var birds: Node3D = scene.get_node("Environment/Birds")
	var census: Dictionary = birds.census()
	assert(census["shown"] >= 10 and census["shown"] <= 30, "10 to 30 gulls: %d." % census["shown"])
	assert(census["perched"] >= 1 and census["flying"] >= 8, "Some sit, most fly: %s." % census)
	assert(birds.get_node("Gulls") is MultiMeshInstance3D and birds.multimesh.use_custom_data, "One MultiMesh, wings moved in its shader.")
	for perch: Dictionary in birds.perches:
		if perch["grant"] != "":
			assert(not birds._perch_there(perch), "Offline there is no jetty to sit on.")
	# Walk up to a sitting gull: it lifts off.
	var sitting := -1
	for k in birds.gulls.size():
		if birds.gulls[k]["state"] == "perched" and k < census["shown"]:
			sitting = k
	assert(sitting >= 0)
	var camera := Camera3D.new()
	scene.add_child(camera)
	camera.make_current()
	var perch_at: Vector3 = birds.gulls[sitting]["at"]
	camera.global_position = perch_at + Vector3(20.0, 1.0, 0.0)
	await process_frame
	await process_frame
	assert(birds.gulls[sitting]["state"] == "perched", "At 20 m it stays.")
	camera.global_position = perch_at + Vector3(5.0, -0.5, 0.0)
	assert(await Wait.until(self, func(): return birds.gulls[sitting]["state"] != "perched"), "At 5 m it lifts off.")
	assert(await Wait.until(self, func(): return birds.gulls[sitting]["state"] == "circle", 6.0), "And joins a circle.")
	assert((birds.gulls[sitting]["at"] as Vector3).distance_to(perch_at) > 8.0, "Away from you.")
	# Circling, it banks into its turn and stays over the water's anchors, high enough.
	for k in birds.gulls.size():
		if k < census["shown"] and birds.gulls[k]["state"] == "circle":
			var at: Vector3 = birds.gulls[k]["at"]
			assert(at.y > 3.0 and at.y < 30.0, "A circling gull flies at a gull's height: %s." % at)
	# Later it comes down to a free perch away from you.
	birds.gulls[sitting]["until"] = birds.clock
	assert(await Wait.until(self, func(): return birds.gulls[sitting]["state"] == "landing"), "It comes down again.")
	var landing: Vector3 = birds.perches[birds.gulls[sitting]["perch"]]["at"]
	assert(landing.distance_to(camera.global_position) >= 15.0, "To a perch away from you.")
	# A call comes from a gull in the air.
	var call: Vector3 = birds.calling_bird(camera.global_position)
	if call != Vector3.INF:
		assert(call.distance_to(camera.global_position) > 15.0)
	# Dusk: fewer.
	scene.set_light("dusk")
	assert(await Wait.until(self, func(): return birds.census()["shown"] < census["shown"]), "Fewer at dusk.")
	scene.set_light("overcast")
	camera.queue_free()

## The lodge's chimney smokes at dusk only, the plume pushed downwind; fish rings come over open water near you, and a
## seal comes up off the skerries now and then and goes down again.
func sea_and_smoke() -> void:
	var smoke: Node3D = scene.get_node("Environment/Smoke")
	assert(smoke.particles != null, "The chimney has its smoke.")
	scene.set_light("overcast")
	assert(await Wait.until(self, func(): return smoke.amount < 0.001 and not smoke.particles.emitting, 6.0), "No smoke by day.")
	scene.set_light("dusk")
	assert(await Wait.until(self, func(): return smoke.amount > 0.5 and smoke.particles.emitting, 6.0), "Smoke at dusk.")
	var push: Vector3 = smoke.process.gravity
	assert(Vector2(push.x, push.z).dot(Wind.WIND) > 0.1 and push.y > 0.0, "Rising, and pushed downwind: %s." % push)
	scene.set_light("overcast")
	var life: Node3D = scene.get_node("Environment/SeaLife")
	for k in 40:
		var at: Vector3 = life.over_water(Vector3(-20.0, 2.0, -10.0), 8.0, 45.0)
		if at != Vector3.INF:
			assert(not Ambience.is_land(at.x, at.z), "A ring is on the water, never on land: %s." % at)
	var rings_before: int = life.counts["rings"]
	life.next_ring = life.clock
	life.listener = Vector3(20.0, 2.0, -20.0)
	# Due every frame until one comes: a single draw can find no open water round the ear (then the next is 25 s or
	# more away), and which draw the test gets depends on how many frames the checks before it took.
	assert(await Wait.until(self, func():
		life.next_ring = minf(life.next_ring, life.clock)
		return life.counts["rings"] > rings_before), "A fish ring now and then.")
	var ring: MeshInstance3D = null
	for candidate: MeshInstance3D in life.rings:
		if candidate.visible:
			ring = candidate
	assert(ring != null and absf(ring.global_position.y) < 0.1, "On the water.")
	assert(await Wait.until(self, func(): return not ring.visible, Life.RING_LIFE + 2.0), "And gone in a couple of seconds.")
	# The seal, called up off a skerry with you near it.
	var camera := Camera3D.new()
	scene.add_child(camera)
	camera.make_current()
	camera.global_position = Life.SEAL_SPOTS[0] + Vector3(-30.0, 3.0, 0.0)
	life.rng.seed = 1
	life.next_seal = life.clock
	var spots_tried := 0
	while life.seal_until < 0.0 and spots_tried < 20:
		life.next_seal = life.clock
		await process_frame
		spots_tried += 1
	if life.seal_until >= 0.0:
		assert(life.seal.visible, "A seal comes up.")
		life.seal_until = life.clock + 0.5
		assert(await Wait.until(self, func(): return not life.seal.visible, 4.0), "And slips under.")
	camera.queue_free()

## Dust drifts in the window light of the lodge and the hall, in Ultra only.
func motes() -> void:
	var motes: Node3D = scene.get_node("Environment/Motes")
	assert(motes.clouds.size() == 2, "Dust in the lodge and the hall.")
	scene.set_graphics("ultra")
	await create_timer(1.2).timeout
	for particles: GPUParticles3D in motes.clouds:
		assert(particles.visible and particles.visibility_range_end > 0.0, "In Ultra, near the room only.")
	scene.set_graphics("high")
	await create_timer(1.2).timeout
	for particles: GPUParticles3D in motes.clouds:
		assert(not particles.visible, "Not below Ultra.")
