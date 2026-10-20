extends SceneTree
const Levels = preload("res://scripts/charter_levels.gd")  # the file's levels as the modes the server sends
## The world (scenes/nordic.tscn, baked by tools/bake_environment.gd): what is saved in it, that the world binds to it
## (its own places, the contractors at their homes, teleports), that the grant architecture follows the charter and the
## approvals it receives and nothing else, that the player can go into the sea off a boardwalk, a rock or a beach and is
## put back on solid ground, and that both of its lights and every quality preset switch in place. CPU/state checks
## only: they say nothing about how it looks.
const Wait = preload("res://tests/wait.gd")
const Layout = preload("res://scripts/nordic/layout.gd")
const Quality = preload("res://scripts/nordic/quality.gd")
const NordicLight = preload("res://scripts/nordic/light.gd")
var finished := false

func _initialize() -> void:
	OS.set_environment("AGORA_PORT", "1")
	run.call_deferred()
	watchdog.call_deferred()

func watchdog() -> void:
	await create_timer(60.0).timeout
	if not finished:
		push_error("Nordic test timed out after an assertion.")
		quit(1)

func run() -> void:
	assert(ResourceLoader.exists("res://scenes/nordic_environment.scn"), "Bake the Nordic world first: godot --headless --path . --script tools/bake_environment.gd")
	var scene: Node3D = load("res://scenes/nordic.tscn").instantiate()
	var environment: Node3D = scene.get_node("Environment")
	# What the bake saved, before the world binds to it.
	assert(environment.get_meta("world", "") == "nordic")
	assert((environment.get_meta("places") as Array).size() == Layout.PLACES.size())
	assert(environment.get_node("Atmosphere") is WorldEnvironment)
	assert(environment.get_node("Sun") is DirectionalLight3D)
	assert(environment.get_node("Sea") is MeshInstance3D)
	assert(environment.get_node("Navigation") is NavigationRegion3D)
	assert(environment.get_node("Terrain").get_child_count() > 20)
	assert(environment.find_children("Ground", "StaticBody3D", true, false).size() > 20, "The land collides.")
	assert(environment.find_children("*", "MultiMeshInstance3D", true, false).is_empty(), "No MultiMesh in a baked scene.")
	for label: String in Layout.BUILDINGS:
		var building: Node3D = environment.get_node("Buildings/" + label.to_pascal_case())
		var modelled := building.get_node_or_null("Model") != null
		assert(modelled or building.get_node_or_null("Placeholder") != null, "%s is either W2's model or its placeholder." % label)
		if modelled:
			assert(not building.find_children("*", "StaticBody3D", true, false).is_empty(), "%s collides." % label)
	# The slots are numbered among the free plots (the buildings on the others hold them).
	var free := 0
	for index in Layout.PLOTS.size():
		assert(environment.get_node("Plots/Plot%d" % index) is Node3D)
		if Layout.PLOTS[index].has("used_by"):
			# A building stands on it: not staked out, and no newcomer is put there.
			assert(environment.get_node("Plots/Plot%d" % index).get_child_count() == 0)
			continue
		var slot := environment.get_node("Court/Commons/Slot%d" % free) as Node3D
		assert(slot.get_node("Stand") is Marker3D)
		assert(slot.position.is_equal_approx(environment.get_node("Plots/Plot%d" % index).position))
		free += 1
	assert(environment.get_node("Court/Commons").get_child_count() == Layout.free_plots().size())
	for view in ["Arrival", "Overview", "Hall", "Jetty", "Falls", "Plan"]:
		assert(environment.get_node("Viewpoints/" + view) is Camera3D, "The judging view %s." % view)
	for label: String in Layout.BUILDINGS:
		assert(environment.get_node_or_null("Buildings/%s/Interior" % label.to_pascal_case()) == null, "Interiors are never baked.")
	check_props(environment)
	var saved_nodes := environment.find_children("*", "", true, true).size()
	root.add_child(scene)
	await process_frame
	await physics_frame
	await physics_frame
	# The world binds to it.
	# The homes are furnished at runtime (scripts/nordic/interiors/), beside each model, never baked.
	assert(scene.interiors != null)
	for label: String in Layout.BUILDINGS:
		assert(environment.get_node("Buildings/%s/Interior" % label.to_pascal_case()) is Node3D, "%s is furnished." % label)
	assert(environment.find_children("*", "", true, true).size() == saved_nodes, "Runtime binds to the saved world.")
	check_forest(scene, environment)
	await check_budget(environment)
	assert(scene.find_children("*", "WorldEnvironment", true, false).size() == 1)
	var suns := scene.find_children("*", "DirectionalLight3D", true, false).filter(func(light): return light.shadow_enabled)
	assert(suns.size() == 1 and suns[0].name == "Sun", "Exactly one shadow-casting sun.")
	assert(scene.destinations.size() == Layout.PLACES.size())
	assert(scene.seed["places"][0]["id"] == "lodge")
	for record in scene.seed["contractors"]:
		if record.has("appears"):
			# The Analyst comes with the charter (none has arrived yet): never baked, and nobody stands at its home.
			assert(not scene.bodies.has(record["id"]))
			assert(environment.get_node_or_null("Places/%s/%s" % [record["home_place_id"], record["id"]]) == null)
			continue
		var body: Node3D = scene.bodies[record["id"]]
		assert(body.get_parent() == environment.get_node("Places/" + record["home_place_id"]), "%s stands at its home." % record["id"])
		assert(body.contractor_id == record["id"])
	check_cast(scene)
	# Residents can walk the whole world: from the lodge, the walkers' own query (map_get_path, whose search stops at
	# Godot's polygon limit) reaches every place's arrival, the cliff house up the stair included.
	var navigation: NavigationRegion3D = environment.get_node("Navigation")
	var map := navigation.get_navigation_map()
	var lodge: Vector3 = environment.get_node("Places/lodge/Arrival").global_position
	# The map has synced with the region's polygons (until then every query answers the origin; scripts/walker.gd).
	await Wait.until(self, func(): return NavigationServer3D.map_get_closest_point_owner(map, lodge) == navigation.get_rid())
	for place: Node3D in environment.get_node("Places").get_children():
		var target: Vector3 = place.get_node("Arrival").global_position
		var path := NavigationServer3D.map_get_path(map, lodge, target, true)
		assert(path.size() > 0 and path[path.size() - 1].distance_to(target) < 0.6, "A walker reaches %s from the lodge." % place.name)
	var arrival: Node3D = environment.get_node("Viewpoints/Arrival")
	assert(scene.player.global_position.distance_to(arrival.global_position - Vector3(0, 1.7, 0)) < 0.2, "You arrive on the lodge's deck.")
	for index in scene.destinations.size():
		# At its Arrival, or within E's reach of whoever lives there (world.landing(); usability_2_test checks each).
		scene.teleport(index)
		assert(scene.player.global_position.is_equal_approx(scene.landing(scene.destinations[index])))
	scene.teleport(-1)
	scene.teleport(99)
	# No wall along a boardwalk's edge: a step off its side over deep water is taken, and whoever falls in is put back on
	# solid ground nearby (scripts/behaviors/sea_respawn.gd). The place: the middle of the boardwalk leg with the deepest
	# water beside it.
	var deep := over_deep_water()
	var a: Vector3 = deep[0]
	var b: Vector3 = deep[1]
	var middle := a.lerp(b, 0.5)
	var side := Vector3(-(b.z - a.z), 0, b.x - a.x).normalized()
	# Near the deck's edge (it is DECK_WIDTH wide), still on it.
	scene.player.teleport_to(middle + side * (Layout.DECK_WIDTH * 0.5 - 0.35) + Vector3(0, 0.1, 0), b)
	for frame in 3:
		await physics_frame
	var along: Vector3 = scene.player.wade_limit((b - a).normalized() * 5.0, 1.0 / 60.0)
	assert(Vector2(along.x, along.z).length() > 4.0, "Walking along a boardwalk is never held back.")
	# Walking straight off its side, as the player's own physics would (scripts/player.gd), until put back (4 s at most).
	var respawn: Node = scene.behaviors.get_node("SeaRespawn")
	var returns: Array[Vector3] = []
	respawn.returned.connect(func(at: Vector3): returns.append(at))
	scene.player.set_physics_process(false)
	var farthest := -INF
	for frame in 240:
		scene.player.velocity = scene.player.wade_limit(Vector3(side.x * 5.0, scene.player.velocity.y - 0.3, side.z * 5.0), 1.0 / 60.0)
		scene.player.move_and_slide()
		await physics_frame
		farthest = maxf(farthest, Vector2(scene.player.global_position.x - middle.x, scene.player.global_position.z - middle.z).dot(Vector2(side.x, side.z)))
		if not returns.is_empty():
			break
	assert(farthest > Layout.DECK_WIDTH * 0.5, "No wall at the boardwalk's edge: the player walks off it (%.2f m out)." % farthest)
	assert(returns.size() == 1, "Fallen in the sea, the player is put back on solid ground.")
	var back: Vector3 = scene.player.global_position
	assert(back.is_equal_approx(returns[0]) and back.y > Layout.SEA_LEVEL, "Put back above the sea, at %s." % back)
	scene.player.velocity = Vector3.ZERO
	for frame in 30:
		scene.player.velocity.y -= 0.3
		scene.player.move_and_slide()
		await physics_frame
	assert(scene.player.is_on_floor() and scene.player.global_position.y > Layout.SEA_LEVEL and absf(scene.player.global_position.y - back.y) < 0.3,
		"The player stands on solid ground where they were put back (%s)." % scene.player.global_position)
	print("Walked %.2f m off the boardwalk's side, put back at %s, %.1f m from where they set off." % [farthest, back, Vector2(back.x - middle.x, back.z - middle.z).length()])
	# The same from natural shores, not only decks: a jump off a high rock and a walk down a beach into the sea.
	await check_shore(scene, environment, "rock", returns)
	await check_shore(scene, environment, "beach", returns)
	scene.player.set_physics_process(true)
	# Grant architecture: nothing until the charter says so.
	var grants: Node = scene.grants
	assert(grants != null)
	assert(grants.shown().is_empty(), "Offline, with no charter yet, no grant architecture shows.")
	for piece: Node3D in environment.get_node("Grants").get_children():
		for shape: CollisionShape3D in piece.find_children("*", "CollisionShape3D", true, false):
			assert(shape.disabled, "A hidden piece doesn't collide: %s." % piece.name)
	scene.sidecar.set_process(false)
	var policy: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://data/charter.json"))
	var records: Array = []
	for record in scene.seed["contractors"]:
		if not policy["grants"].has(record["id"]):
			continue  # not in the charter: the server leaves it out too
		records.append({"id": record["id"], "name": record["name"], "role": record["role"], "description": record["description"],
			"accent": record["accent"], "home_place_id": record["home_place_id"], "origin": "seed", "style": record["style"],
			"slot": -1, "created_by": null, "approved_at": null, "grants": Levels.modes(policy["grants"][record["id"]], policy["capabilities"])})
	records.append({"id": "coach", "name": "Coach", "role": "Fitness planning", "description": "Plans workouts.",
		"accent": "b98f73", "home_place_id": "commons", "origin": "created", "style": "", "slot": 0,
		"created_by": "genesis", "approved_at": "2026-09-28T20:00:00+00:00", "grants": {"memory.notebook": "allow"}})
	scene.sidecar.handle(JSON.stringify({"type": "ready", "live": false, "model": "offline-test", "contractors": []}))
	scene.sidecar.handle(JSON.stringify({"type": "charter", "capabilities": policy["capabilities"],
		"delegation": policy["delegation"], "contractors": records}))
	var shown: PackedStringArray = grants.shown()
	for piece in ["Jetty", "Boat", "RadioMast", "AskLamp_genesis", "AskLamp_builder", "AskLamp_correspondent"]:
		assert(shown.has(piece), "With the charter's grants, %s shows." % piece)
	assert(not shown.has("Formwork"), "No draft waits, so no formwork.")
	await physics_frame
	for shape: CollisionShape3D in environment.get_node("Grants/Jetty").find_children("*", "CollisionShape3D", true, false):
		assert(not shape.disabled, "The jetty shown can be walked.")
	# A contractor created later stands on the first plot.
	assert(scene.bodies.has("coach"))
	assert(scene.bodies["coach"].get_parent() == environment.get_node("Court/Commons/Slot0/Stand"))
	# The bar names who you'll meet, Home first, and Coach gets a stop and a key; the islet and the landing, where nobody
	# lives, leave it for the ? sheet (usability fix 2).
	var labels: Array = scene.travel_stops().map(func(stop): return stop["label"])
	assert(labels == ["Home", "Genesis", "Mason", "Mailman", "Analyst", "Coach"], str(labels))
	assert(scene.ui.hud.places.get_children().map(func(button): return button.text) == labels, "The bar shows the stops.")
	assert(scene.other_places().map(func(other): return other["label"]) == ["The Workshop", "Council hall", "Draft islet", "Landing"], "The Workshop and the council hall are on the ? sheet.")
	assert(scene.ui.last_toast.find("moved in") < 0, "Contractors already there at the first charter are not news.")
	scene.travel(5)
	assert(scene.player.global_position.distance_to(scene.bodies["coach"].global_position) < 4.5, "6 takes you to Coach's plot.")
	scene.travel(1)
	assert(scene.player.global_position.is_equal_approx(scene.landing(scene.destinations[1])), "2 to Genesis' house.")
	# One approved while the world is open says where it moved in and which key goes there.
	var scout := (records[-1] as Dictionary).duplicate(true)
	scout.merge({"id": "scout", "name": "Scout", "slot": 1}, true)
	records.append(scout)
	scene.sidecar.handle(JSON.stringify({"type": "charter", "capabilities": policy["capabilities"],
		"delegation": policy["delegation"], "contractors": records}))
	assert(scene.ui.last_toast.begins_with("Scout has moved in ") and scene.ui.last_toast.ends_with("of Home · 7 travels there"), scene.ui.last_toast)
	assert(scene.ui.hud.places.get_child_count() == 7)
	# A draft waiting for approval puts formwork on the draft islet; decided, it goes.
	var pending := {"id": "apr_1", "kind": "contractor.create", "requested_by": "genesis", "requested_at": "2026-09-28T21:00:00+00:00",
		"status": "pending", "summary": "Create Scout", "payload": {"id": "scout", "name": "Scout", "role": "Trail planning",
		"description": "Plans hikes.", "persona": "", "reason": "", "capabilities": ["memory.notebook"]}}
	scene.sidecar.handle(JSON.stringify({"type": "approvals", "pending": 1, "items": [pending]}))
	assert(grants.shown().has("Formwork"))
	pending["status"] = "approved"
	scene.sidecar.handle(JSON.stringify({"type": "approvals", "pending": 0, "items": [pending]}))
	assert(not grants.shown().has("Formwork"))
	# A grant taken away takes its architecture with it.
	records[1]["grants"] = {"memory.notebook": "allow"}
	scene.sidecar.handle(JSON.stringify({"type": "charter", "capabilities": policy["capabilities"],
		"delegation": policy["delegation"], "contractors": records}))
	assert(not grants.shown().has("AskLamp_builder"), "Builder without an ask grant has no amber lamp.")
	# Both lights and every quality switch in place.
	assert(scene.light == NordicLight.DEFAULT_LIGHT)
	var overcast: float = scene.get_sun().light_energy
	scene.set_light("dusk")
	assert(scene.light == "dusk" and not is_equal_approx(scene.get_sun().light_energy, overcast))
	scene.set_light("golden")
	assert(scene.light == NordicLight.DEFAULT_LIGHT, "A light the world doesn't have means its default.")
	assert(is_equal_approx(scene.get_sun().light_energy, overcast))
	for level in Quality.QUALITIES:
		scene.set_graphics(level)
		assert(scene.quality == level)
	# Ultra is High's light (no SDFGI, DECISIONS 84), resolved by FSR 2 at native size with its sharpener off, so the soft
	# shadows' per-pixel dither settles instead of standing still (DECISIONS 113).
	scene.set_graphics("ultra")
	var atmosphere: Environment = (scene.get_node("Environment/Atmosphere") as WorldEnvironment).environment
	assert(not atmosphere.sdfgi_enabled and atmosphere.ssao_enabled, "The Nordic Ultra's shade is the light's own ambient.")
	var window := scene.get_viewport()
	assert(window.scaling_3d_mode == Viewport.SCALING_3D_MODE_FSR2 and is_equal_approx(window.scaling_3d_scale, 1.0),
		"FSR 2 as native anti-aliasing, nothing upscaled.")
	assert(is_equal_approx(window.fsr_sharpness, 2.0), "Its sharpener off.")
	assert(window.msaa_3d == Viewport.MSAA_DISABLED and not window.use_taa)
	assert(window.screen_space_aa == Viewport.SCREEN_SPACE_AA_DISABLED)
	scene.set_graphics("high")
	assert(window.msaa_3d == Viewport.MSAA_2X and window.scaling_3d_mode == Viewport.SCALING_3D_MODE_BILINEAR,
		"High stays the fast setting: MSAA 2x, nothing temporal.")
	# The larger bushes' shadows only under the soft sun of High and Ultra (forest.gd BUSH_SHADOWS).
	var bush_shadows := scene.get_node_or_null("Environment/Flora/Forest/BushShadows") as Node3D
	assert(bush_shadows != null and bush_shadows.visible, "High's bushes cast shadows.")
	scene.set_graphics("fast")
	assert(not bush_shadows.visible, "Fast's don't.")
	scene.set_graphics("high")
	scene.ui.show_controls()
	scene.ui.finish_transitions()
	var controls: Control = scene.ui.content
	assert(controls.find_child("LightOvercast", true, false) != null and controls.find_child("LightDusk", true, false) != null,
		"The ? sheet offers the Nordic lights.")
	var travel: Control = controls.find_child("ControlsTable", true, false)
	var keys := travel.find_children("*", "Label", true, false).map(func(label: Label): return label.text)
	assert(keys.has("–") and keys.has(str(scene.travel_stops().size())), "The ? sheet's travel keys are the bar's stops (1 – 5).")
	assert(controls.find_child("OtherPlaces", true, false) != null, "The places nobody lives in are a click away on the sheet.")
	check_place_words(scene)
	finished = true
	scene.queue_free()
	await process_frame
	Wait.done(self, "PASS: the Nordic world's saved scene, places, homes and teleports, the sea at a boardwalk's edge, grant architecture from the charter and the approvals, a created contractor on a plot, its lights and every quality")

## The interface names the world's own places: Genesis is at home in its cliff house (scripts/ui/records.gd).
func check_place_words(scene: Node) -> void:
	var Records: GDScript = load("res://scripts/ui/records.gd")
	assert(Records.home_phrase(scene, "genesis") == "the cliff house", Records.home_phrase(scene, "genesis"))
	assert(Records.home_phrase(scene, "correspondent") == "the post")
	scene.residents.set_companion_mode("home")
	var status: String = scene.residents.companion_status()
	assert(status in ["At home in the cliff house", "On its way home"], status)
	assert(not status.contains("Atrium"))

## The props outdoors (scripts/nordic/outdoor_props.gd): each site merged (a few surfaces, levels of detail), its
## lanterns lit as lamps (never shadowed, so the light's share sets them, dimmer than the windows) with their glass as
## the lamp glow, the jetty's under the jetty's grant piece; and every prop where it may stand: off the ways
## (DECK_WIDTH / 2 + 0.3 m from a boardwalk's or a path's line), off the plots, clear of the doors and of where the
## homes' contractors stand and stroll.
func check_props(environment: Node3D) -> void:
	var sites := ["Lodge", "BuildersHall", "CorrespondentPost", "GenesisCliffHouse", "Landing", "Paths"]
	var placed := []
	for label: String in sites:
		var site := environment.get_node_or_null("Props/" + label) as Node3D
		assert(site != null, "The props outdoors: %s." % label)
		var mesh := site.get_node("Props") as MeshInstance3D
		assert(mesh.mesh.get_surface_count() < 30, "%s's props are merged a surface per material." % label)
		placed.append_array(site.get_meta("placed"))
	var jetty := environment.get_node_or_null("Grants/Jetty/Props") as Node3D
	assert(jetty != null and not (jetty.get_meta("placed") as Array).is_empty(), "The jetty's props come and go with the jetty.")
	assert(placed.size() >= 50, "The homes, the landing and the paths are furnished: %d props." % placed.size())
	var lanterns := environment.get_node("Props").find_children("LanternLight*", "OmniLight3D", true, false)
	lanterns.append_array(jetty.find_children("LanternLight*", "OmniLight3D", true, false))
	assert(lanterns.size() >= 12, "Lanterns on the decks and the jetty (%d)." % lanterns.size())
	for light: OmniLight3D in lanterns:
		assert(Quality.is_lamp(light) and light.light_energy <= 0.5, "A lantern is a lamp the light dims, never shadowed: %s." % light.name)
	for glow: Node in environment.get_node("Props").find_children("Glow", "MeshInstance3D", true, false):
		assert(glow.has_meta("glow") and glow.get_meta("kind") == "lamp", "A lantern's glass is the lamps' glow.")
	var anchors := Layout.anchors()
	var spots := []
	for building: String in anchors["homes"]:
		for marker: String in anchors["homes"][building]["doors"]:
			spots.append([(anchors["homes"][building]["doors"][marker] as Transform3D).origin, 0.8, building + " " + marker])
	for place: String in Layout.STANDS:
		var building := Layout.home_building(place)
		var spot: Array = Layout.STANDS[place]
		spots.append([Layout.home_spot(building, spot)[0], 0.9, place + "'s stand"])
		for beat: Array in Layout.BEATS[place]:
			spots.append([Layout.home_spot(building, beat)[0], 0.9, place + "'s beat"])
	var clear := Layout.DECK_WIDTH * 0.5 + 0.3
	for entry: Array in placed:
		var prop: String = entry[0]
		var at: Vector3 = entry[1]
		var reach: float = entry[2]
		var corners: PackedVector2Array = entry[3]
		var p := Vector2(at.x, at.z)
		for route: Array in Layout.BOARDWALKS.values():
			var line := PackedVector2Array()
			for point: Vector3 in route:
				line.append(Vector2(point.x, point.z))
			assert(nearest(line, corners) >= clear, "The %s at %s keeps off the boardwalks (%.2f m)." % [prop, at, nearest(line, corners)])
		for route: Array in Layout.PATHS.values():
			assert(nearest(PackedVector2Array(route), corners) >= clear - 0.05, "The %s at %s keeps off the paths." % [prop, at])
		for plot: Dictionary in anchors["plots"]:
			for corner in corners:
				var local: Vector3 = (plot["transform"] as Transform3D).affine_inverse() * Vector3(corner.x, 0.0, corner.y)
				var size: Vector2 = plot["size"]
				assert(absf(local.x) > size.x * 0.5 or absf(local.z) > size.y * 0.5, "The %s at %s keeps off the plots." % [prop, at])
		for spot: Array in spots:
			var where: Vector3 = spot[0]
			assert(Vector2(where.x, where.z).distance_to(p) - reach >= spot[1], "The %s at %s keeps clear of %s." % [prop, at, spot[2]])

## The least distance from any of `corners` to a polyline.
func nearest(line: PackedVector2Array, corners: PackedVector2Array) -> float:
	var best := INF
	for corner in corners:
		for index in line.size() - 1:
			var a := line[index]
			var b := line[index + 1]
			var t := clampf((corner - a).dot(b - a) / (b - a).length_squared(), 0.0, 1.0)
			best = minf(best, corner.distance_to(a.lerp(b, t)))
	return best

## The boardwalk leg (its two ends) whose middle has the deepest water a few metres off its side.
func over_deep_water() -> Array:
	var Terrain: GDScript = load("res://scripts/nordic/terrain.gd")
	var best := []
	var deepest := INF
	for route: Array in Layout.BOARDWALKS.values():
		for index in route.size() - 1:
			var a: Vector3 = route[index]
			var b: Vector3 = route[index + 1]
			var middle := a.lerp(b, 0.5)
			var side := Vector3(-(b.z - a.z), 0, b.x - a.x).normalized() * (Layout.DECK_WIDTH * 0.5 + 3.0)
			var depth := maxf(Terrain.height_at(middle.x + side.x, middle.z + side.z), Terrain.height_at(middle.x - side.x, middle.z - side.z))
			if depth < deepest:
				deepest = depth
				best = [a, b]
	assert(deepest < -1.5, "Some boardwalk crosses open water.")
	return best

## The height of the natural ground (the islands, the fjord's walls, the rocks) under (x, z), -30 where there is none,
## or NAN where something else (a building, a deck, a tree) is on top.
func natural_height(environment: Node3D, x: float, z: float) -> float:
	var space := environment.get_world_3d().direct_space_state
	var hit := space.intersect_ray(PhysicsRayQueryParameters3D.create(Vector3(x, 40.0, z), Vector3(x, -30.0, z)))
	if hit.is_empty():
		return -30.0
	var node: Node = hit["collider"]
	while node != null and node.get_parent() != environment:
		node = node.get_parent()
	if node == null or not (String(node.name) in ["Terrain", "Fjord", "Rocks"]):
		return NAN
	return (hit["position"] as Vector3).y

## Shore spots of a kind, best first, each [where to stand (the feet), the way into the sea, the water's depth there]:
## a "rock" stands `low`..`high` m over the sea with water deeper than 1.5 m within 3 m and nothing higher in between;
## a "beach" is 0.05..0.6 m over the sea and its ground only goes down, gently, into water 0.8 m deep within 8 m.
func shore_spots(environment: Node3D, kind: String, low: float, high: float) -> Array:
	var grid := {}
	for gx in range(-130, 92, 2):
		for gz in range(-100, 102, 2):
			grid[Vector2i(gx, gz)] = natural_height(environment, gx, gz)
	var spots := []
	for cell: Vector2i in grid:
		var h: float = grid[cell]
		if is_nan(h) or (kind == "rock" and (h < low or h > high)) or (kind == "beach" and (h < 0.05 or h > 0.6)):
			continue
		var reach := 2 if kind == "rock" else 4
		var near_water := false
		for dx in range(-reach, reach + 1):
			for dz in range(-reach, reach + 1):
				var other: float = grid.get(cell + Vector2i(dx * 2, dz * 2), NAN)
				near_water = near_water or (not is_nan(other) and other < -0.8)
		if not near_water:
			continue
		for turn in 16:
			var way := Vector3(cos(TAU * turn / 16.0), 0.0, sin(TAU * turn / 16.0))
			var fine := true
			var previous := h
			var depth := NAN
			for step in range(1, 17 if kind == "beach" else 7):
				var at := Vector3(cell.x, 0.0, cell.y) + way * (step * 0.5)
				var y := natural_height(environment, at.x, at.z)
				if is_nan(y) or y > previous + (0.15 if kind == "beach" else 0.2) or (kind == "beach" and previous - y > 0.6):
					fine = false
					break
				previous = minf(previous, y)
				if y < (-1.5 if kind == "rock" else -0.8):
					depth = -y
					break
			if fine and not is_nan(depth):
				spots.append([Vector3(cell.x, h, cell.y), way, depth])
				break
	# The deepest water first under a rock; on a beach the shallowest first step past 0.8 m (the gentlest slope).
	spots.sort_custom(func(p, q): return p[2] > q[2] if kind == "rock" else p[2] < q[2])
	return spots

## From a natural shore into the sea, as the player's own physics would (scripts/player.gd): off a rock with a jump,
## down a beach at a walk. Whoever ends up in the sea is put back once on dry ground above it and stands there.
## Prints what it measured.
func check_shore(scene: Node, environment: Node3D, kind: String, returns: Array[Vector3]) -> void:
	var player: CharacterBody3D = scene.player
	var spots := shore_spots(environment, kind, 1.5, 6.0)
	if spots.is_empty() and kind == "rock":
		print("No rock 1.5-6 m over deep water; searching 1.0-9 m.")
		spots = shore_spots(environment, kind, 1.0, 9.0)
	print("%d %s spots into the sea found." % [spots.size(), kind])
	assert(not spots.is_empty(), "Some %s goes down into the sea." % kind)
	var delta := 1.0 / 60.0
	for spot: Array in spots.slice(0, 3):
		var stand: Vector3 = spot[0]
		var way: Vector3 = spot[1]
		player.teleport_to(stand + Vector3(0, 0.1, 0), stand + way * 10.0)
		player.velocity = Vector3.ZERO
		for frame in 3:
			await physics_frame
		returns.clear()
		var lowest := INF
		var highest := -INF
		var frames := 0
		player.velocity = Vector3(way.x * 5.0, player.jump_speed() if kind == "rock" else 0.0, way.z * 5.0)
		for frame in 180:
			player.move_and_slide()
			await physics_frame
			frames += 1
			if not returns.is_empty():
				break
			lowest = minf(lowest, player.global_position.y)
			highest = maxf(highest, player.global_position.y)
			player.velocity = Vector3(way.x * 5.0, player.velocity.y - player.GRAVITY * delta, way.z * 5.0)
		if returns.is_empty():
			print("  %s at %s (%.2f m up, water %.2f m deep): not in the sea after 3 s (lowest feet %.2f m); next." % [kind, stand, stand.y, spot[2], lowest])
			continue
		var back: Vector3 = player.global_position
		assert(returns.size() == 1 and back.is_equal_approx(returns[0]) and back.y > Layout.SEA_LEVEL, "Put back above the sea from the %s, at %s." % [kind, back])
		player.velocity = Vector3.ZERO
		for frame in 30:
			player.velocity.y -= 0.3
			player.move_and_slide()
			await physics_frame
		assert(player.is_on_floor() and player.global_position.y > Layout.SEA_LEVEL and absf(player.global_position.y - back.y) < 0.3,
			"From the %s, the player stands on solid ground where they were put back (%s)." % [kind, player.global_position])
		print("%s: stood at %s, %.2f m over the sea, water %.2f m deep below; %s, feet up to %.2f m and down to %.2f m, put back after %.2f s at %s, %.2f m over the sea and %.1f m from the start." % [
			kind.capitalize(), stand, stand.y, spot[2], "jumped off" if kind == "rock" else "walked in", highest, lowest, frames * delta,
			back, back.y, Vector2(back.x - stand.x, back.z - stand.z).length()])
		return
	assert(false, "From none of the first %s spots did the player reach the sea." % kind)

## Every figure in the world wears a Nordic body (assets/nordic/characters): the contractors at their homes.
func check_cast(scene: Node) -> void:
	var ContractorBody: GDScript = load("res://scripts/contractor.gd")
	var figures := scene.find_children("*", "Node3D", true, false).filter(func(node: Node): return node.get_script() == ContractorBody)
	assert(figures.size() >= scene.bodies.size(), "The contractors are all figures.")
	for figure in figures:
		assert(figure.kind != "", "%s wears a Nordic body." % figure.get_path())
		assert(figure.get_node_or_null("Body/Rig") != null, "%s is a Nordic model on its skeleton." % figure.get_path())

## The forest grows at runtime from the bake's placements (scripts/nordic/forest.gd: MultiMeshes, which a headless
## bake can't save): every placed tree and plant is drawn at every level of detail, from Blender's models (no
## stand-ins), and none stands on a way, a plot or a building's deck.
func check_forest(scene: Node, environment: Node3D) -> void:
	var Flora: GDScript = load("res://scripts/nordic/flora.gd")
	var flora: Node3D = environment.get_node("Flora")
	var placed: Dictionary = flora.get_meta("instances")
	var forest: Node3D = scene.forest
	assert(forest != null and forest.get_parent() == flora, "The forest grows under Flora.")
	assert(forest.owner == null, "The forest is grown, not saved.")
	var drawn := {}
	# The larger bushes' shadow casters (forest.gd BUSH_SHADOWS) under their own node: never drawn, only near the eye.
	var bushes := forest.get_node_or_null("BushShadows") as Node3D
	assert(bushes != null and bushes.get_child_count() > 0, "The larger bushes cast shadows.")
	for caster: MultiMeshInstance3D in bushes.get_children():
		assert(caster.cast_shadow == GeometryInstance3D.SHADOW_CASTING_SETTING_SHADOWS_ONLY, "A bush's shadow caster is never drawn.")
		assert(caster.visibility_range_end < 80.0, "A bush casts its shadow only near the eye.")
	for child in forest.get_children():
		var instance := child as MultiMeshInstance3D
		if instance == null:
			continue
		if "_Shadow_" in String(instance.name):
			assert(instance.cast_shadow == GeometryInstance3D.SHADOW_CASTING_SETTING_SHADOWS_ONLY, "A tree's shadow caster is never drawn.")
			continue
		assert(instance.cast_shadow == GeometryInstance3D.SHADOW_CASTING_SETTING_OFF, "Drawn levels cast no shadow of their own.")
		var parts := String(instance.name).rsplit("_LOD", true, 1)
		var key := "%s|%s" % [parts[0], parts[1].get_slice("_", 0)]
		drawn[key] = int(drawn.get(key, 0)) + instance.multimesh.instance_count
	var trees := 0
	var plants := 0
	for variant: String in placed:
		var count: int = (placed[variant] as PackedFloat32Array).size() / Flora.INSTANCE_FLOATS
		var tree: bool = Flora.TREES.has(variant)
		assert(tree or Flora.PLANTS.has(variant), "A known variant: %s." % variant)
		assert(ResourceLoader.exists("res://assets/nordic/flora/%s.glb" % variant), "Blender's model for %s." % variant)
		for level in (3 if tree else 2):
			assert(int(drawn.get("%s|%d" % [variant, level], 0)) == count, "%s is drawn whole at level %d." % [variant, level])
		if tree:
			trees += count
		else:
			plants += count
		var buffer: PackedFloat32Array = placed[variant]
		for index in count:
			var at := Vector2(buffer[index * Flora.INSTANCE_FLOATS + 3], buffer[index * Flora.INSTANCE_FLOATS + 11])
			if tree:
				assert(not Flora.in_plot(at, 0.0), "No tree on a plot: %s at %s." % [variant, at])
				assert(not Flora.blocked(at.x, at.y, -3.1, Flora.HALF_WAY + 0.8, false, false), "No tree on a way or a deck: %s at %s." % [variant, at])
			else:
				assert(not Flora.blocked(at.x, at.y, -4.6, Flora.HALF_WAY + 0.5, false, false), "No plant on a way or a deck: %s at %s." % [variant, at])
	assert(trees > 1000 and plants > 5000, "A forest, not a few trees: %d trees, %d plants." % [trees, plants])
	check_ground_by_island(Flora, placed)
	check_forest_distances(forest)

## The ground follows each island's trees (art direction action 9, flora.gd GROUNDS): a pine heath on the lodge's
## island (heather well ahead of the ferns), the moss floor under the hall's birch and the spruce (more bilberry than
## heather, relatively), wind-cropped crowberry on the bare skerries (no ferns or bilberry, crowberry lower than on the
## pine heath); and no more plants in all than the 8,264 before it (DECISIONS 121).
func check_ground_by_island(Flora: GDScript, placed: Dictionary) -> void:
	var by := {"heath": {}, "moss": {}, "crowberry": {}}
	var crowberry_height := {"heath": 0.0, "crowberry": 0.0}
	var total := 0
	for variant: String in placed:
		if not Flora.PLANTS.has(variant):
			continue
		var buffer: PackedFloat32Array = placed[variant]
		for start in range(0, buffer.size(), Flora.INSTANCE_FLOATS):
			var ground: String = Flora.ground_at(buffer[start + 3], buffer[start + 11])
			by[ground][variant] = int(by[ground].get(variant, 0)) + 1
			total += 1
			if variant == "crowberry" and crowberry_height.has(ground):
				crowberry_height[ground] += Vector3(buffer[start + 1], buffer[start + 5], buffer[start + 9]).length()
	var share := func(ground: String, variant: String) -> float:
		var all := 0
		for count in by[ground].values():
			all += int(count)
		return float(by[ground].get(variant, 0)) / maxf(all, 1)
	assert(share.call("heath", "heather") > 4.0 * share.call("heath", "fern"), "a pine heath: heather, few ferns")
	assert(share.call("moss", "bilberry") > 2.0 * share.call("heath", "bilberry") and share.call("moss", "heather") < share.call("heath", "heather"),
		"under birch and spruce: bilberry in the moss, less heather")
	assert(int(by["crowberry"].get("fern", 0)) == 0 and int(by["crowberry"].get("bilberry", 0)) == 0, "no ferns or bilberry on the bare skerries")
	assert(share.call("crowberry", "crowberry") > share.call("heath", "crowberry"), "crowberry mats on the skerries")
	var low: float = crowberry_height["crowberry"] / maxf(by["crowberry"].get("crowberry", 1), 1)
	var full: float = crowberry_height["heath"] / maxf(by["heath"].get("crowberry", 1), 1)
	assert(low < full * 0.8, "wind-cropped: lower on the skerries (%.2f against %.2f)" % [low, full])
	assert(total <= 8264, "no more plants than before the ground followed the trees: %d" % total)

## The frame budget (scripts/nordic/budget.gd): the near haze faded with the eye's height; the falls' volumetric fog
## only while a fog volume is within its reach of the eye (or there is near haze), and never on where the quality preset
## turned it off.
func check_budget(environment: Node3D) -> void:
	var Budget: GDScript = load("res://scripts/nordic/budget.gd")
	assert(environment.get_node_or_null("Budget") is Node, "The world keeps a frame budget.")
	var air: Environment = (environment.get_node("Atmosphere") as WorldEnvironment).environment
	var volumes := environment.find_children("*", "FogVolume", true, false)
	assert(volumes.size() > 0, "The falls have fog volumes.")
	var eye := Camera3D.new()
	environment.add_child(eye)
	Budget.eye = eye
	var spray: Vector3 = (volumes[0] as Node3D).global_position
	# The near haze (scripts/nordic/light.gd `near_haze`): whole low over the water, none from the air; while there is
	# any, the fog is on everywhere.
	var haze := float(air.get_meta("near_haze", 0.0))
	assert(haze > 0.0, "The overcast has near haze.")
	eye.global_position = Vector3(spray.x, 2.0, spray.z + air.volumetric_fog_length + 400.0)
	await process_frame
	await process_frame
	assert(air.volumetric_fog_enabled and is_equal_approx(air.volumetric_fog_density, haze),
		"Low over the water, far from the falls, the near haze is whole and the fog on.")
	eye.global_position.y = 120.0
	await process_frame
	await process_frame
	assert(air.volumetric_fog_density == 0.0 and not air.volumetric_fog_enabled,
		"From the air there is no near haze, and far from the falls the fog is off.")
	# The falls' own gate, as in a light without near haze.
	air.set_meta("near_haze", 0.0)
	eye.global_position = spray + Vector3(0.0, 0.0, 20.0)
	eye.look_at(spray + Vector3(0.0, 0.0, 100.0), Vector3.UP)
	await process_frame
	await process_frame
	assert(air.volumetric_fog_enabled, "By the falls the fog is on (every preset wants it), even looking away.")
	# Further off, only while the spray could be in view.
	eye.global_position = spray + Vector3(0.0, 0.0, 70.0)
	eye.look_at(spray, Vector3.UP)
	await process_frame
	await process_frame
	assert(air.volumetric_fog_enabled, "70 m off, looking at the falls, the fog is on.")
	eye.look_at(spray + Vector3(0.0, 0.0, 200.0), Vector3.UP)
	await process_frame
	await process_frame
	assert(not air.volumetric_fog_enabled, "70 m off, looking away, it is off.")
	eye.global_position = (volumes[0] as Node3D).global_position + Vector3(0.0, 0.0, air.volumetric_fog_length + 400.0)
	await process_frame
	await process_frame
	assert(not air.volumetric_fog_enabled, "Far from every fog volume the volumetric fog is off.")
	eye.global_position = (volumes[0] as Node3D).global_position
	await process_frame
	await process_frame
	assert(air.volumetric_fog_enabled, "Back by the falls it is on again.")
	air.volumetric_fog_enabled = false   # a preset that turns it off (Quality.set_quality)
	await process_frame
	await process_frame
	assert(not air.volumetric_fog_enabled, "Where the preset turned it off it stays off, even by the falls.")
	air.volumetric_fog_enabled = true
	air.set_meta("near_haze", haze)
	# The rooms' daylight lights only what is still on layer 1 (DECISIONS 174): the ground and the forest are off it, the
	# buildings and the boardwalks on it.
	var ground := environment.get_node("Terrain").find_children("*", "VisualInstance3D", true, false)
	assert(not ground.is_empty() and ground.all(func(v): return not (v.layers & 1) and v.layers & Budget.OUTDOOR_LAYER),
		"The ground is drawn on the outdoor layer, off layer 1.")
	var forest := environment.get_node("Flora").find_children("*", "MultiMeshInstance3D", true, false)
	assert(not forest.is_empty() and forest.all(func(v): return not (v.layers & 1)), "So is the forest.")
	var boards := environment.get_node("Boardwalks").find_children("*", "VisualInstance3D", true, false)
	assert(boards.all(func(v): return v.layers & 1), "The boardwalks stay on layer 1.")
	for light: Light3D in environment.find_children("WindowLight_*", "Light3D", true, false):
		assert(light.light_cull_mask == Budget.INDOOR_MASK, "%s lights layer 1 only." % light.name)
	Budget.eye = null
	eye.queue_free()
	await process_frame

## Nothing in the forest swaps at once (DECISIONS 81): each boundary between two levels is a cross-fade metres wide,
## drawn by both levels' cells all through it; the ground cover stays out to 100 m and more, then shrinks away.
func check_forest_distances(forest: Node3D) -> void:
	var Forest: GDScript = load("res://scripts/nordic/forest.gd")
	assert(float(Forest.PLANT_THIN.x) >= 60.0 and float(Forest.PLANT_THIN.y) >= 140.0, "Ground cover to 100 m and more.")
	for tree in [true, false]:
		var ends: Array = Forest.TREE_LODS if tree else Forest.PLANT_LODS
		var fades: Array = Forest.TREE_FADES if tree else Forest.PLANT_FADES
		var dither: float = Forest.TREE_DITHER if tree else Forest.PLANT_DITHER
		var variant := "pine_old_a" if tree else "heather"
		for level in ends.size():
			assert(float(fades[level]) >= 5.0, "A cross-fade, not a swap, at %s's level %d." % [variant, level])
			for side in [level, level + 1]:
				var material: ShaderMaterial = Forest.material(variant, "needles" if tree else "foliage", side)
				var width: float = material.get_shader_parameter("lod_fade_out" if side == level else "lod_fade_in")
				assert(is_equal_approx(width, float(fades[level])), "Both levels of %s fade over the same metres." % variant)
			# Every cell of both levels is drawn across the whole fade, wherever its dither puts it.
			var boundary := float(ends[level])
			for instance: MultiMeshInstance3D in forest.find_children("*", "MultiMeshInstance3D", false, false):
				var name := String(instance.name)
				if not name.begins_with(variant + "_LOD"):
					continue
				var drawn := int(name.get_slice("_LOD", 1).get_slice("_", 0))
				if drawn == level:
					assert(instance.visibility_range_end >= boundary + float(fades[level]) + dither, "%s fades out before its cell goes." % name)
				elif drawn == level + 1:
					assert(instance.visibility_range_begin <= boundary - float(fades[level]), "%s is drawn before it fades in." % name)
	for instance: MultiMeshInstance3D in forest.find_children("*", "MultiMeshInstance3D", false, false):
		if String(instance.name).begins_with("heather_LOD1"):
			assert(instance.visibility_range_end >= float(Forest.PLANT_THIN.y), "The far heath is drawn as far as it thins.")
