extends RefCounted
## Assembles the world (DECISIONS 65; docs/NORDIC_LAYOUT.md) into one saved scene (tools/bake_environment.gd): its
## light, the land and the sea, the waterfall, the boardwalks, the buildings (W2's models when they are there, grey
## placeholders until then), the future plots, the trees, the contractors standing at their homes, the viewpoints, and
## last the navigation and the beats checked against it. Everything is placed from scripts/nordic/layout.gd.
##
## The saved scene says what world it is and how the player is held in it (metadata on `Environment`, read by
## scripts/world.gd): `world` "nordic", `places` (the ornament's places), `player` (reach, fall net, sea level, home).
const Layout = preload("res://scripts/nordic/layout.gd")
const NordicLight = preload("res://scripts/nordic/light.gd")
const Terrain = preload("res://scripts/nordic/terrain.gd")
const Fjord = preload("res://scripts/nordic/fjord.gd")
const Sea = preload("res://scripts/nordic/sea.gd")
const Materials = preload("res://scripts/nordic/materials.gd")
const Contractor = preload("res://scripts/contractor.gd")
const Footings = preload("res://scripts/nordic/footings.gd")
const Waterline = preload("res://scripts/nordic/waterline.gd")
const PoolFlow = preload("res://scripts/nordic/pool_flow.gd")
const Clutter = preload("res://scripts/nordic/clutter.gd")
const GroundContact = preload("res://scripts/nordic/ground_contact.gd")
const WorldMap = preload("res://scripts/nordic/world_map.gd")

const MODULES := {
	"backdrop": "res://scripts/nordic/backdrop.gd",
	"falls": "res://scripts/nordic/falls.gd",
	"boardwalks": "res://scripts/nordic/boardwalks.gd",
	"cliff": "res://scripts/nordic/cliff.gd",
	"buildings": "res://scripts/nordic/buildings.gd",
	"plots": "res://scripts/nordic/plots.gd",
	"rocks": "res://scripts/nordic/rocks.gd",
	"kits": "res://scripts/nordic/kits.gd",
	"cliff_rock": "res://scripts/nordic/cliff_rock.gd",
	"flora": "res://scripts/nordic/flora.gd",
	"props": "res://scripts/nordic/outdoor_props.gd",
	"mist": "res://scripts/nordic/mist.gd",
	"navigation": "res://scripts/nordic/navigation.gd",
}

static func module(name: String) -> GDScript:
	var path: String = MODULES[name]
	if not FileAccess.file_exists(path):
		push_warning("No Nordic module %s yet (%s)." % [name, path])
		return null
	return load(path)

static func build(seed: Dictionary) -> Node3D:
	var world := Node3D.new()
	world.name = "Environment"
	Footings.feet.clear()
	NordicLight.apply(world)
	# The ground is drawn after everything that stands on it is placed (from the height field, which every module
	# reads), so it can answer them: mossy seams round the rocks and footings, needles under the trees.
	var terrain_index := world.get_child_count()
	Fjord.build(world, Materials.rock(), Materials.cliff())
	Sea.build(world)
	# The rock kits after the flora (none swallows a tree), before the ground is drawn (it is painted under them).
	for name in ["backdrop", "falls", "boardwalks", "cliff", "buildings", "plots", "rocks", "flora", "kits", "cliff_rock", "props", "mist"]:
		var script := module(name)
		if script:
			script.build(world)
	var terrain := Terrain.build(world, Materials.rock(), ground(world))
	world.move_child(terrain, terrain_index)
	# The rocks take the ground's colour at their feet, now that it is painted.
	var rocks := module("rocks")
	if rocks:
		rocks.take_ground(world)
	# What lies on the ground between its photographs and the rocks: chips, twigs, cones, the scree's stones.
	Clutter.build(world)
	# Where the plants and the scree's stones sit in the ground: the shade at their roots, the heath's carpet.
	GroundContact.build(world)
	# Where things stand in the sea: foam rings and wet bands (after everything that stands there is built).
	Waterline.build(world)
	# How the water runs in the falls' pool, round its shore and boulders (the sea draws its foam along it).
	PoolFlow.build(world)
	places(world, seed)
	# The Mason's map of all of it, for the map table in its studio (made last, from what was built).
	WorldMap.build(world)
	viewpoints(world)
	_cpu_particles(world)
	var navigation := module("navigation")
	if navigation:
		navigation.build(world)
	NordicLight.set_light(world)
	world.set_meta("world", "nordic")
	world.set_meta("places", place_records())
	world.set_meta("player", {"reach": Layout.REACH, "fall_net": Layout.FALL_NET, "sea_level": Layout.SEA_LEVEL,
		"wade": Layout.WADE, "home": arrival_point(Layout.PLACES[0])})
	return world

## What stands on the ground, for the ground to answer (Terrain.build): the loose rocks' bases and sizes, each
## tree's trunk, crown and how thick its needles lie (from Flora's placements), and where posts, footings and
## abutments go into the rock.
static func ground(world: Node3D) -> Dictionary:
	var rocks := []
	var rock_script := module("rocks")
	if rock_script:
		for item: Array in rock_script.placed:
			var xform: Transform3D = item[1]
			rocks.append([xform.origin, float(item[2]) * 0.9])
	var trees := []
	var flora := world.get_node_or_null("Flora")
	var flora_script := module("flora")
	if flora and flora_script and flora.has_meta("instances"):
		var instances: Dictionary = flora.get_meta("instances")
		for variant: String in instances:
			if not flora_script.TREES.has(variant):
				continue
			var crown: float = flora_script.TREES[variant]["crown"]
			var litter: float = flora_script.litter_of(variant)
			var floats: PackedFloat32Array = instances[variant]
			for start in range(0, floats.size(), flora_script.INSTANCE_FLOATS):
				var scale := Vector3(floats[start], floats[start + 4], floats[start + 8]).length()
				trees.append([Vector2(floats[start + 3], floats[start + 11]), crown * scale, litter])
	return {"rocks": rocks, "trees": trees, "feet": Footings.feet}

## The places as the world's records (the seed's three homes keep their ids, so contractors' records still find them).
static func place_records() -> Array:
	var records := []
	for place: Dictionary in Layout.PLACES:
		var record := {"id": place["id"], "name": place["name"]}
		if place.has("workbenches"):
			record["workbenches"] = place["workbenches"]
		records.append(record)
	return records

## Where the player's feet are arriving at `place` (on the floor under its arrival point).
static func arrival_point(place: Dictionary) -> Vector3:
	var spot: Vector2 = place["arrival"]
	return Vector3(spot.x, floor_height(spot.x, spot.y) + 0.08, spot.y)

## The walkable floor's height at (x, z): a deck, slab or the ground, whichever is highest there (decks and slabs are
## registered by the modules that build them, before places() runs).
static var floors: Array = []

static func floor_height(x: float, z: float) -> float:
	var h := Terrain.height_at(x, z)
	for entry: Dictionary in floors:
		var local: Vector2 = (entry["frame"] as Transform2D).affine_inverse() * Vector2(x, z)
		if (entry["rect"] as Rect2).has_point(local):
			h = maxf(h, float(entry["y"]))
	return h

static func add_floor(rect: Rect2, y: float, frame: Transform2D = Transform2D.IDENTITY) -> void:
	floors.append({"rect": rect, "y": y, "frame": frame})

static func clear_caches() -> void:
	floors.clear()
	Terrain.clear_caches()
	Materials.clear_caches()
	var kits := module("kits")
	if kits:
		kits.clear_caches()

static func group(parent: Node3D, label: String, at: Vector3 = Vector3.ZERO) -> Node3D:
	var result := Node3D.new()
	result.name = label
	result.position = at
	parent.add_child(result)
	return result

## Each place: a node at its building (or its own spot) whose +Z is the way out of its glass front, with `Arrival`,
## and for the contractors' homes `Stand` and `Beats`, and the contractor itself standing at its Stand.
static func places(world: Node3D, seed: Dictionary) -> void:
	var root := group(world, "Places")
	for place: Dictionary in Layout.PLACES:
		var node := Node3D.new()
		node.name = place["id"]
		root.add_child(node)
		var arrival_at := arrival_point(place)
		var stand_spec: Array = Layout.STANDS.get(place["id"], [])
		var home: String = place.get("building", "")
		if place.has("building"):
			var spec: Dictionary = Layout.BUILDINGS[place["building"]]
			# +Z is the way out of the glass front (the building's local -Z).
			node.transform = Transform3D(Layout.facing_basis(float(spec["facing"]) + 180.0), spec["at"])
		else:
			node.position = arrival_at
		var arrival := Marker3D.new()
		arrival.name = "Arrival"
		arrival.position = node.transform.affine_inverse() * arrival_at
		node.add_child(arrival)
		if not stand_spec.is_empty():
			var stand := Marker3D.new()
			stand.name = "Stand"
			node.add_child(stand)
			_place_home_marker(stand, node, home, stand_spec)
			var beats := Node3D.new()
			beats.name = "Beats"
			node.add_child(beats)
			var spots: Array = Layout.BEATS.get(place["id"], [])
			for index in spots.size():
				var spot := Marker3D.new()
				spot.name = "Spot%d" % index
				beats.add_child(spot)
				_place_home_marker(spot, node, home, spots[index])
		elif place.has("look"):
			# What the player faces arriving where nobody lives (world.teleport looks at a place's Stand).
			var focus := Marker3D.new()
			focus.name = "Stand"
			node.add_child(focus)
			focus.position = node.transform.affine_inverse() * (place["look"] as Vector3)
		for record in seed.get("contractors", []):
			# One that joins with the charter (the Analyst: "appears": "with_charter") is never baked: the world
			# brings it in at its place's Stand once the charter it receives names it (world.gd).
			if record.get("home_place_id", "") != place["id"] or record.has("appears"):
				continue
			var body := Contractor.new()
			node.add_child(body)
			var stand: Marker3D = node.get_node_or_null("Stand")
			body.transform = stand.transform if stand else Transform3D.IDENTITY
			body.build(record, Color(record["accent"]))

## Puts a marker at a spot given in its home's frame (Layout.STANDS, BEATS: [x, z, facing from the building's]), on
## the floor there.
static func _place_home_marker(marker: Node3D, node: Node3D, home: String, spot: Array) -> void:
	var placed := Layout.home_spot(home, spot)
	var at: Vector3 = placed[0]
	_place_marker(marker, node, Vector3(at.x, floor_height(at.x, at.z), at.z), placed[1])

## Puts a marker at world point `at`, facing `facing` degrees (0 north, 90 east), under `node`.
static func _place_marker(marker: Node3D, node: Node3D, at: Vector3, facing: float) -> void:
	var local := node.transform.affine_inverse()
	marker.position = local * at
	# A body faces its +Z: turn it so +Z points along the facing direction.
	var direction := Layout.front(facing)
	var world_yaw := atan2(direction.x, direction.z)
	marker.rotation.y = world_yaw - node.rotation.y

# ---- cameras ---------------------------------------------------------------------------------------------------------

## The judging views, each after one of the references in docs/reference/nordic/round2/ (tools/shot.gd renders them):
## Arrival (03, from the lodge's deck; also where the player's eye starts), Overview (02, aerial), Hall (04, Builder's
## hall from the boardwalk), Jetty (06, the Mailman's post and jetty), Falls (the cliff and the waterfall from the
## landing) and Plan (01, straight down).
static func viewpoints(world: Node3D) -> void:
	var cameras := group(world, "Viewpoints")
	var arrival := arrival_point(Layout.PLACES[0])
	# Looking a little up from the place's `look`, so the empty deck is a low foreground rather than 40% of the frame
	# (art_direction.md action 6).
	add_view(cameras, "Arrival", arrival + Vector3(0, 1.62, 0), Layout.PLACES[0]["look"] + Vector3(0, 4.5, 0), 72)
	add_view(cameras, "Overview", Vector3(80.0, 72.0, 82.0), Vector3(-40.0, 0.0, -8.0), 50)
	# From the hall's boardwalk as it comes to the steps: a three-quarter view down the glass front (04; art_direction.md
	# action 3: the frontal view from the main island's shore stood the falls' foot right on the roofline).
	var hall_eye := Vector3(-55.05, Layout.DECK + 1.65, 16.5)
	add_view(cameras, "Hall", hall_eye, Vector3(-75.5, hall_eye.y + 2.2, 12.0), 60)
	var post: Vector3 = Layout.BUILDINGS["correspondent_post"]["at"]
	add_view(cameras, "Jetty", post + Vector3(-9.0, 1.7, 13.0), post + Vector3(17.0, 0.4, 3.5), 64)
	add_view(cameras, "Falls", Vector3(-90.0, 3.5, -5.5), Vector3(-102.0, 26.0, 14.0), 66)
	var plan := add_view(cameras, "Plan", Vector3(-30.0, 160.0, -2.0), Vector3(-30.0, 0.0, -2.01), 40)
	plan.projection = Camera3D.PROJECTION_ORTHOGONAL
	plan.size = 125.0
	# A site plan is drawn without the air between: the same light, no distance haze.
	var atmosphere := world.get_node_or_null("Atmosphere") as WorldEnvironment
	if atmosphere:
		var clear := atmosphere.environment.duplicate() as Environment
		clear.fog_enabled = false
		plan.environment = clear

static func add_view(parent: Node3D, label: String, at: Vector3, target: Vector3, fov: float) -> Camera3D:
	var camera := Camera3D.new()
	camera.name = label
	camera.position = at
	camera.basis = Basis.looking_at(target - at)
	camera.fov = fov
	camera.far = 6000
	camera.current = false
	parent.add_child(camera)
	return camera

## Ambient particles authored as GPU particles are baked as CPU particles.
static func _cpu_particles(world: Node3D) -> void:
	for gpu: GPUParticles3D in world.find_children("*", "GPUParticles3D", true, false):
		var cpu := CPUParticles3D.new()
		cpu.convert_from_particles(gpu)
		cpu.name = gpu.name
		cpu.transform = gpu.transform
		cpu.amount = gpu.amount
		cpu.lifetime = gpu.lifetime
		cpu.preprocess = gpu.preprocess
		cpu.cast_shadow = gpu.cast_shadow
		cpu.visibility_aabb = gpu.visibility_aabb
		cpu.material_override = gpu.material_override
		var parent := gpu.get_parent()
		var index := gpu.get_index()
		# Out first, so the CPU particles keep the name (Falls/Mist, not an @-name).
		parent.remove_child(gpu)
		parent.add_child(cpu)
		parent.move_child(cpu, index)
		cpu.name = gpu.name
		gpu.free()
