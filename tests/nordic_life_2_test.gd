extends SceneTree
## The Nordic world's second life batch (docs/research/case_studies_life.md, actions 8, 9, 13, 14, 16; DECISIONS 114):
##   - agents notice you: travel to Builder and its head turns to you (scripts/characters/notice.gd; the body-level
##     checks are in tests/nordic_characters_test.gd);
##   - weight underfoot: what is underfoot (scripts/nordic/surfaces.gd: boards on the boardwalks, oak in the lodge,
##     concrete in the hall, gravel on the paths, the island's rock and moss), your steps on it as you walk (a stride
##     apart, a heavier one landing, none standing or carried) and a walking body's from its feet; the body easing into
##     and out of its pace; the camera motion off by default and held off by Reduce Motion; a travel's fade;
##   - cloth in the wind (scripts/characters/cloth_wind.gd, shaders/nordic_cloth.gdshader): Genesis's coat, the
##     Mailman's poncho and Builder's apron wear the cloth shader with the glTF's own colours and maps, and hang still
##     under a roof;
##   - birds (scripts/nordic/birds.gd): common gulls among the herring gulls, calling in their own voice; the eagle by
##     day, high, gone at dusk;
##   - the water (scripts/nordic/sea_life.gd): a fish's jump and splash, the eiders riding in the lee and diving, the far
##     boat crossing out past the islands with its wake; the gas fire's own sound;
##   - at dusk (scripts/nordic/small_life.gd): moths round the lamps near you, midges over the heath; none by day.
## CPU/state checks only, offline, no audio hardware: they say nothing about how it looks or sounds (tools/
## review_motion.sh films it).
##   godot --headless --path . --script tests/nordic_life_2_test.gd
const Wait = preload("res://tests/wait.gd")
const Layout = preload("res://scripts/nordic/layout.gd")
const Settings = preload("res://scripts/ui/settings.gd")
const Contractor = preload("res://scripts/contractor.gd")
const Footsteps = preload("res://scripts/nordic/footsteps.gd")
const Ambience = preload("res://scripts/nordic/ambience.gd")
const Birds = preload("res://scripts/nordic/birds.gd")
const Life = preload("res://scripts/nordic/sea_life.gd")
const Small = preload("res://scripts/nordic/small_life.gd")

var finished := false
var scene: Node3D

func _initialize() -> void:
	OS.set_environment("AGORA_PORT", "1")
	run.call_deferred()
	watchdog.call_deferred()

func watchdog() -> void:
	await create_timer(240.0).timeout
	if not finished:
		push_error("Nordic life 2 test timed out.")
		quit(1)

func run() -> void:
	assert(ResourceLoader.exists("res://scenes/nordic_environment.scn"), "Bake the Nordic world first: godot --headless --path . --script tools/bake_environment.gd")
	scene = load("res://scenes/nordic.tscn").instantiate()
	root.add_child(scene)
	await process_frame
	await physics_frame
	sounds()
	surfaces()
	await easing()
	await steps()
	await others()
	await camera_motion()
	await fade()
	await notice()
	await cloth()
	await birds()
	await sea()
	await small_life()
	scene.queue_free()
	await create_timer(0.3).timeout
	finished = true
	Wait.done(self, "PASS: cloth in the wind, still under a roof; common gulls and their voice, the eagle by day; a fish jumps, eiders ride and dive, a far boat crosses with its wake; the gas fire's own sound; moths and midges at dusk only; bodies notice you; what is underfoot (boards, oak, concrete, gravel, rock, moss) and your steps on it a stride apart, heavier landing, none standing; a walking body's steps from its feet; the body eases into and out of its pace; camera motion off by default and with Reduce Motion; a travel fades in")

## Every new sound is CC0 and in the manifest, as the first batch's.
func sounds() -> void:
	var manifest: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://assets/manifest.json"))
	var files := {}
	for key: String in manifest["freesound"]["sounds"]:
		var entry: Dictionary = manifest["freesound"]["sounds"][key]
		assert(entry["license"] == "CC0", "%s is CC0." % key)
		files[entry["file"]] = true
	for kind: String in Footsteps.STEPS:
		assert(Footsteps.LEVELS.has(kind), "%s steps have a level." % kind)
		for cut: Array in Footsteps.STEPS[kind]:
			assert(files.has(cut[0]), "%s is in the manifest." % cut[0])
			assert(float(cut[2]) > 0.2 and float(cut[2]) <= 0.5, "A step is a short cut (%s at %.2f)." % [cut[0], cut[1]])
	# Nothing here follows a record.
	var source := FileAccess.get_file_as_string("res://scripts/nordic/footsteps.gd")
	for word in ["sidecar", "run_", "lead_state", "approval", "helpers"]:
		assert(not source.contains(word), "The footsteps read no record (%s)." % word)

func ray_down(at: Vector3) -> Dictionary:
	var query := PhysicsRayQueryParameters3D.create(at + Vector3(0, 2.0, 0), at - Vector3(0, 60.0, 0))
	query.exclude = [scene.player.get_rid()]
	return scene.get_world_3d().direct_space_state.intersect_ray(query)

func surfaces() -> void:
	var map = scene.surfaces
	assert(map != null and map.triangles > 1000, "The built floors are mapped (%d triangles)." % (map.triangles if map else 0))
	for route: String in Layout.BOARDWALKS:
		var points: Array = Layout.BOARDWALKS[route]
		var at: Vector3 = (points[0] as Vector3).lerp(points[1], 0.5)
		assert(map.kind_at(ray_down(at)) == "boards", "The %s boardwalk is boards." % route)
	for route: String in Layout.PATHS:
		var points: Array = Layout.PATHS[route]
		var at: Vector2 = (points[0] as Vector2).lerp(points[1], 0.5)
		assert(map.kind_at(ray_down(Vector3(at.x, 40.0, at.y))) == "gravel", "The %s path is gravel." % route)
	var lodge: Vector3 = Layout.BUILDINGS["lodge"]["at"]
	assert(map.kind_at(ray_down(lodge + Vector3(0, 1.0, 0))) == "wood", "The lodge's floor is oak.")
	var hall: Vector3 = Layout.BUILDINGS["builders_hall"]["at"]
	assert(map.kind_at(ray_down(hall + Vector3(0, 1.0, 0))) == "concrete", "The hall's floor is concrete.")
	# The island's open ground: both bare granite and soft heath and moss, plenty of each.
	var counts := {}
	for i in range(-50, 0, 4):
		for j in range(-40, 30, 4):
			var hit := ray_down(Vector3(i, 40.0, j))
			if not hit.is_empty() and str(hit["collider"].get_path()).contains("/Terrain/"):
				var kind: String = map.kind_at(hit)
				counts[kind] = int(counts.get(kind, 0)) + 1
	assert(int(counts.get("rock", 0)) > 10 and int(counts.get("moss", 0)) > 10, "The island has rock and moss underfoot (%s)." % counts)

## The body eases into its pace and out of it; the view is not smoothed.
func easing() -> void:
	var player = scene.player
	player.set_physics_process(false)
	player.walk = Vector3.ZERO
	var dt := 1.0 / 60.0
	var forward := Vector3(0, 0, -1)
	for k in 6:
		player.ease_walk(dt, forward * player.SPEED)
	var early: float = player.walk.length()
	assert(early > 1.5 and early < 3.5, "A tenth of a second in, the body is about half way to its pace (%.2f m/s)." % early)
	for k in 8:
		player.ease_walk(dt, forward * player.SPEED)
	assert(is_equal_approx(player.walk.length(), player.SPEED), "By a fifth of a second it walks at its pace.")
	for k in 9:
		player.ease_walk(dt, Vector3.ZERO)
	assert(player.walk.length() < 0.01, "It stops in about 0.15 s.")

## Walking a boardwalk: a step about every stride, on boards; standing: none; a landing: a heavier one.
func steps() -> void:
	var player = scene.player
	var feet: Node = scene.footsteps
	var points: Array = Layout.BOARDWALKS["west"]
	var a: Vector3 = points[0]
	var b: Vector3 = points[1]
	var way := Vector3(b.x - a.x, 0.0, b.z - a.z).normalized()
	player.teleport_to(a.lerp(b, 0.15) + Vector3(0, 0.3, 0), a.lerp(b, 0.15) + way * 10.0)
	for k in 10:
		await physics_frame
	feet.heard.clear()
	var start: Vector3 = player.global_position
	var dt := 1.0 / 60.0
	for k in 120:
		player.ease_walk(dt, way * player.SPEED)
		player.move(dt, player.walk.normalized(), player.walk.length())
		await physics_frame
	var walked := Vector2(player.global_position.x - start.x, player.global_position.z - start.z).length()
	var mine: Array = feet.heard.filter(func(step): return step["who"] == "you")
	var expected := walked / Footsteps.stride(player.SPEED)
	assert(walked > 6.0, "The player walked the boardwalk (%.1f m)." % walked)
	assert(mine.size() >= floori(expected) and mine.size() <= ceili(expected) + 1, "A step a stride apart: %d steps over %.1f m (about %.1f)." % [mine.size(), walked, expected])
	assert(mine.all(func(step): return step["kind"] == "boards"), "Every step on the boardwalk is on boards.")
	for k in 30:
		player.ease_walk(dt, Vector3.ZERO)
		player.move(dt, player.walk.normalized(), player.walk.length())
		await physics_frame
	var stopped: int = mine_count(feet)
	for k in 60:
		player.move(dt, Vector3.ZERO, 0.0)
		await physics_frame
	assert(mine_count(feet) == stopped, "Standing still, no steps.")
	# A jump: up, and a heavier step on landing.
	player.request_jump()
	var louder := false
	for k in 90:
		player.move(dt, Vector3.ZERO, 0.0)
		await physics_frame
		if mine_count(feet) > stopped:
			var last: Array = feet.heard.filter(func(step): return step["who"] == "you")
			louder = float(last[-1]["gain"]) > 0.0
			break
	assert(mine_count(feet) == stopped + 1, "Landing from a jump makes one step.")
	assert(louder, "The landing is a heavier step.")
	# Carried (a travel): no steps for the distance.
	var before: int = mine_count(feet)
	scene.teleport(0)
	for k in 10:
		await physics_frame
	assert(mine_count(feet) <= before + 1, "A travel is not walked: no steps for it.")

## How many steps of yours have been heard.
func mine_count(feet: Node) -> int:
	return int(feet.counts_by.get("you", 0))

## A body walking near you sounds its steps from its feet; standing, none.
func others() -> void:
	var feet: Node = scene.footsteps
	var player = scene.player
	var body := Contractor.new()
	body.show_nameplate = false
	body.build({"id": "walker", "name": "Walker", "style": ""}, Color.WHITE)
	scene.add_child(body)
	var points: Array = Layout.BOARDWALKS["west"]
	var a: Vector3 = points[0]
	var b: Vector3 = points[1]
	var way := (b - a).normalized()
	player.teleport_to(a.lerp(b, 0.5) + Vector3(0, 0.3, 0), b)
	body.global_position = a.lerp(b, 0.3)
	await physics_frame
	feet._census()
	body.set_activity("walk")
	feet.heard.clear()
	for k in 180:
		body.global_position += way * 1.2 / 60.0
		await physics_frame
	var theirs: Array = feet.heard.filter(func(step): return step["who"] == "walker")
	assert(theirs.size() >= 3, "A walking body's steps are heard (%d over 3.6 m)." % theirs.size())
	assert(theirs.all(func(step): return step["kind"] == "boards"), "On boards.")
	body.set_activity("idle")
	feet.heard.clear()
	for k in 60:
		await physics_frame
	assert(feet.heard.filter(func(step): return step["who"] == "walker").is_empty(), "A standing body makes no steps.")
	body.queue_free()

## The test drives the eye's clock itself (the player's _process, 0.12 s after a step), so a slow frame on a busy
## machine can't carry the dip past before it is read.
func camera_motion() -> void:
	var player = scene.player
	player.set_process(false)
	Settings.set_reduced_motion(false)
	assert(Settings.camera_motion() == 0.0, "Camera motion is off by default.")
	player.footstep(1.0)
	player._process(0.12)
	assert(player.bob() == 0.0, "With it off, a step does not move the view.")
	Settings.set_camera_motion(1.0)
	player.footstep(1.0)
	player._process(0.12)
	var dip: float = player.bob()
	assert(dip > 0.005 and dip <= player.BOB + 0.0001, "At 100%% a step dips the eye about a centimetre (%.4f m)." % dip)
	Settings.set_reduced_motion(true)
	assert(Settings.camera_motion() == 0.0, "Reduce Motion holds camera motion off.")
	player._process(player.BOB_TIME)
	assert(player.bob() == 0.0, "The last step's dip is over.")
	player.footstep(1.0)
	player._process(0.12)
	assert(player.bob() == 0.0, "With Reduce Motion a step does not move the view.")
	Settings.set_reduced_motion(false)
	Settings.set_camera_motion(0.0)
	player.set_process(true)
	await process_frame

func fade() -> void:
	var player = scene.player
	scene.teleport(1)
	assert(player._fade != null and player._fade.visible and player._fade.modulate.a > 0.9, "A travel starts from dark.")
	await Wait.until(self, func(): return not player._fade.visible, 10.0)
	assert(not player._fade.visible, "It fades in, quickly.")

## Travel to Builder: its head turns to you.
func notice() -> void:
	var player = scene.player
	player.set_physics_process(true)
	var stop: int = scene.stop_of("builder")
	assert(stop >= 0, "There is a stop for Builder.")
	scene.travel(stop)
	var builder = scene.bodies["builder"]
	assert(builder.notice != null, "Builder notices.")
	# Travel lands within reach of it (world.landing()); its beat and ease-in are a second or so of its own clock,
	# which a busy machine stretches: wait for the turn itself.
	await Wait.until(self, func(): return builder.notice.noticing and builder.notice.weight > 0.5, 20.0)
	var n = builder.notice
	assert(n.noticing, "Builder's head turns to you when you come up to it (eye %s, body %s, weight %.2f, gaze %s, active %s)." % [n.eye, builder.global_position, n.weight, n.gaze, n.active])

## The cloth shader on the three cloths, carrying the glTF's material; under a roof it hangs still.
func cloth() -> void:
	for id: String in ["genesis", "builder", "correspondent"]:
		var body = scene.bodies[id]
		var costume: MeshInstance3D = body.costume
		var moving := 0
		for surface in costume.mesh.get_surface_count():
			var override := costume.get_surface_override_material(surface)
			if override is ShaderMaterial and (override as ShaderMaterial).shader.resource_path.ends_with("nordic_cloth.gdshader"):
				var base := costume.mesh.surface_get_material(surface) as BaseMaterial3D
				assert((override as ShaderMaterial).get_shader_parameter("albedo") == base.albedo_color, "%s's cloth keeps its colour." % id)
				assert(float((override as ShaderMaterial).get_shader_parameter("reach")) <= 0.06, "%s's cloth moves a few centimetres at most." % id)
				moving += 1
		assert(moving == 1, "%s has one cloth in the wind (%d)." % [id, moving])
	var keeper = scene.bodies["builder"].costume.get_node("ClothWind")
	# Builder's hall has a roof: indoors, its apron hangs still.
	var hall: Vector3 = Layout.BUILDINGS["builders_hall"]["at"]
	var body: Node3D = scene.bodies["builder"]
	var was := body.global_position
	body.global_position = hall + Vector3(0, 0.1, 0)
	assert(keeper.indoors(), "In the hall is indoors.")
	body.global_position = Vector3(30.0, 3.0, -20.0)
	assert(not keeper.indoors(), "Out over the water is not.")
	body.global_position = was
	keeper.sheltered = true
	keeper._since = -100.0
	await Wait.until(self, func(): return keeper.wind < 0.05, 3.0)
	assert(keeper.wind < 0.05, "Sheltered, the cloth's wind dies away.")
	var plain := Contractor.new()
	plain.build({"id": "coach", "name": "Coach", "style": ""}, Color.WHITE)
	scene.add_child(plain)
	assert(plain.costume.get_node_or_null("ClothWind") == null, "The plain figure wears no cloth to move.")
	plain.queue_free()

func birds() -> void:
	var flock = scene.get_node("Environment/Birds")
	var census: Dictionary = flock.census()
	assert(int(census["common"]) >= 4 and int(census["common"]) < int(census["shown"]), "Common gulls among the herring gulls (%s)." % census)
	var voices := {}
	for k in 40:
		var call: Dictionary = flock.calling(Vector3(30.0, 2.0, -20.0))
		if not call.is_empty():
			voices[call["voice"]] = true
	assert(voices.has("gull") and voices.has("small_gull"), "Each calls in its own voice (%s)." % voices)
	assert(not flock.eagle_up, "No eagle at first.")
	flock.eagle_next = flock.clock
	await process_frame
	await process_frame
	assert(flock.eagle_up and flock.eagle.visible, "The eagle comes by day.")
	var at: Vector3 = flock.eagle_at(flock.clock)
	assert(at.y >= Birds.EAGLE_HEIGHT.x - 0.1, "It soars high (%.0f m)." % at.y)
	flock.eagle_until = flock.clock
	await process_frame
	await process_frame
	assert(not flock.eagle_up, "And goes.")
	scene.set_light("dusk")
	flock.update_light()
	flock.eagle_next = flock.clock
	await process_frame
	await process_frame
	scene.set_light("overcast")
	flock.update_light()
	assert(not flock.eagle_up, "Not at dusk.")

func sea() -> void:
	var life = scene.get_node("Environment/SeaLife")
	# A fish jumps where there is open water near you, and lands with a splash and a ring.
	var at: Vector3 = life.over_water(Vector3(30.0, 0.0, -20.0), 10.0, 30.0)
	assert(at != Vector3.INF, "There is open water to jump in.")
	var rings: int = life.counts["rings"]
	life.jump(at)
	assert(life.fish.visible, "The fish is in the air.")
	await Wait.until(self, func(): return not life.fish.visible, 3.0)
	assert(not life.fish.visible and life.counts["rings"] >= rings + 2, "It drops back in, leaving rings.")
	# The eiders: riding over open water, diving and coming up.
	assert(life.eiders.size() == Life.EIDERS, "A raft of eiders.")
	assert(not Ambience.is_land(life.raft.x, life.raft.z), "On open water.")
	var bird: Dictionary = life.eiders[0]
	bird["next_dive"] = life.clock
	await process_frame
	await process_frame
	assert(not (bird["node"] as Node3D).visible and life.counts["dives"] >= 1, "An eider dives.")
	bird["until"] = life.clock
	await process_frame
	await process_frame
	assert((bird["node"] as Node3D).visible, "And comes up again.")
	var y: float = (bird["node"] as Node3D).global_position.y
	assert(absf(y) < 0.2, "It rides on the water (%.2f)." % y)
	# The far boat: out past the islands, moving, its wake behind it, and gone at the end.
	life.cross()
	var start: Vector3 = life.boat.global_position
	assert(start.x > 300.0, "The far boat is far out (%.0f m east)." % start.x)
	for k in 30:
		await process_frame
	assert(life.boat.global_position.distance_to(start) > 0.5, "It moves.")
	life.boat_since = life.boat_length
	await process_frame
	await process_frame
	assert(not life.boat_out and not life.boat.visible, "And is gone when it has crossed.")
	var ambience = scene.get_node("Environment/Ambience")
	assert(ambience.loops.values().any(func(loop): return loop.key == "gas_fire"), "The gas fire has its own sound.")

func small_life() -> void:
	var small = scene.get_node("Environment/SmallLife")
	assert(small.lamps.size() > 4, "The lamps are known (%d)." % small.lamps.size())
	var lamp: Node3D = small.lamps[0]
	var player = scene.player
	player.teleport_to(lamp.global_position - Vector3(0, lamp.global_position.y, 0) + Vector3(2.0, 40.0, 0.0), lamp.global_position)
	# Stand the listener next to the lamp (the camera is the ear).
	var ear := Camera3D.new()
	scene.add_child(ear)
	ear.global_position = lamp.global_position + Vector3(3.0, 0.0, 0.0)
	ear.make_current()
	await process_frame
	await process_frame
	assert(small.moths.multimesh.visible_instance_count == 0, "No moths by day.")
	scene.set_light("dusk")
	await process_frame
	await process_frame
	assert(small.moth_lamps >= 1 and small.moths.multimesh.visible_instance_count >= Small.MOTHS_EACH, "Moths round the lamp at dusk.")
	assert(small.first_moth.distance_to(small.nearest_lamp) < 1.0, "Round the light.")
	# Midges: on the island's heath at dusk.
	var heath := Vector3.INF
	for i in range(-50, 0, 3):
		for j in range(-40, 30, 3):
			var hit := ray_down(Vector3(i, 40.0, j))
			if heath == Vector3.INF and not hit.is_empty() and scene.surfaces.kind_at(hit) == "moss":
				heath = hit["position"]
	assert(heath != Vector3.INF, "There is heath on the island.")
	ear.global_position = heath + Vector3(0, 1.6, 0)
	small.swarm = Vector3.INF
	await Wait.until(self, func(): return small.midges_out, 2.0)
	assert(small.midges_out and small.midges.multimesh.visible_instance_count == Small.MIDGES, "Midges over the heath at dusk.")
	scene.set_light("overcast")
	await process_frame
	await process_frame
	assert(not small.midges_out and small.moths.multimesh.visible_instance_count == 0, "Gone by day.")
	ear.queue_free()
