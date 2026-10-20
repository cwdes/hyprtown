extends RefCounted
## Bake-time: the props outdoors (assets/nordic/props/, made by tools/blender/props/), so the homes look lived in (03,
## 04, 06): furniture and lanterns on the decks, firewood under the eaves, planters, a canoe on its rack, a rain barrel,
## a handcart and stepping stones in the lodge's courtyard; by the post crates, a creel, rope and oars; on the jetty
## (grant architecture: it comes and goes with the jetty) lanterns on its tall posts, crates, a creel, rope and oars;
## a bench on the hall's terrace, on the cliff house's ledge and on the landing; cairns and benches along the
## island's paths.
##
## Everything is placed from Layout.anchors(): a home's props in its own frame (its decks at their floor's height,
## markers, stands and beats), so they move with the layout; the paths' from their points. Props keep at least
## DECK_WIDTH / 2 + 0.3 m off every way's line, off the plots (clearings until used) and off where the homes'
## contractors stand and stroll; the doors, stairs and boardwalks stay clear and walkable.
##
##   Props/<Site>            a node at the site's frame (Lodge, BuildersHall, CorrespondentPost, GenesisCliffHouse,
##                           Landing, Paths): `Props` (one mesh, a surface per material, with levels of detail),
##                           `Glow` (the lanterns' glass, the light's lamp glow: scripts/nordic/light.gd), `Collision`
##                           (one trimesh body of the solid props) and `LanternLight<n>` (a small warm lamp in each
##                           lantern, dimmer than the windows, fading out with distance like the bollards')
##   Grants/Jetty/Props      the jetty's, the same way, under the grant piece (scripts/nordic/grants.gd shows and hides
##                           it, colliders and lights included)
## Each site's `placed` metadata lists what stands where ([prop, world position, reach, footprint corners, and what it
## stands on: "floor", "stacked" on another prop or "wall"]) for the tests, and its `seats` metadata the benches and
## chairs among them ([prop, transform in the site's frame]), where the world puts its seat markers
## (scripts/seating/seat_spots.gd).
const Layout = preload("res://scripts/nordic/layout.gd")
const Terrain = preload("res://scripts/nordic/terrain.gd")
const Materials = preload("res://scripts/nordic/materials.gd")
const Mesher = preload("res://scripts/nordic/mesher.gd")
const Props = preload("res://scripts/nordic/props.gd")
const PropBatch = preload("res://scripts/nordic/prop_batch.gd")
const Rocks = preload("res://scripts/nordic/rocks.gd")

## A lantern's light: warm, low and short, dimmer than the windows and the amber `ask` lamps; light.gd sets its share.
const LANTERN_ENERGY := 0.35
const LANTERN_RANGE := 3.2
## The lanterns' glass, as the bollards' (Materials.glow("lamp")), a little softer.
const GLOW := 1.8

## On each home, in its own frame (metres; -Z out of its glass): [prop, x, z, yaw (radians; a prop faces -Z), where]
## where "deck" stands it on the home's deck or terrace (at the deck's floor height), "ground" on the ground under it,
## a number at that height over the floor, and "wall" (a door lantern) on a wall at that point, 2 m up.
const HOMES := {
	"lodge": [
		# 03: a low sofa and two chairs with their backs to the glass, a low table and a lantern; by the door a chair,
		# a round table and a lantern; lanterns either side of the front and east doors; planters on the deck's edge.
		["lounge_sofa", -6.2, -9.0, 0.0, "deck"], ["deck_chair", -3.65, -9.45, 0.35, "deck"],
		["deck_chair", -8.75, -9.45, -0.35, "deck"], ["low_table", -6.2, -10.3, 0.0, "deck"],
		["deck_lantern", -6.0, -10.25, 0.0, 0.38], ["deck_chair", 8.0, -9.35, 0.3, "deck"],
		["side_table", 8.95, -8.85, 0.0, "deck"], ["deck_lantern", 8.95, -8.85, 0.3, 0.49],
		["deck_lantern", 2.75, -8.45, 0.0, "deck"], ["deck_lantern", 4.85, -8.45, 0.0, "deck"],
		["grass_pot", 1.6, -8.6, 0.0, "deck"], ["planter", 0.2, -12.5, 0.0, "deck"], ["planter", -10.4, -12.5, 0.0, "deck"],
		# Out on the deck, looking over the skerries from the arrival (03's chair, round table and lantern).
		["deck_chair", 2.35, -11.0, 0.35, "deck"], ["side_table", 1.45, -11.4, 0.0, "deck"],
		["deck_lantern", 1.45, -11.4, 0.2, 0.49],
		# Firewood stacked against the west fin under the roof; a canoe on its rack under the roof over the east deck,
		# a rain barrel at the house's corner; lanterns either side of the east door.
		["firewood_stack", -11.45, -9.6, -PI / 2, "deck"], ["canoe_rack", 13.25, -0.5, PI / 2, "deck"],
		["rain_barrel", 12.6, 1.45, 0.6, "deck"], ["deck_lantern", 12.55, -5.75, 0.0, "deck"],
		["deck_lantern", 12.55, -3.6, 0.0, "deck"],
		# The courtyard behind, between the back wing and the private wing: stepping stones from the back wing's steps
		# out between the wings, a handcart, a lantern on the pier by its door, a pot of grass; firewood stacked
		# against the private wing's fin under its roof's cantilever.
		["firewood_stack", 1.78, 10.8, -PI / 2, "ground"], ["handcart", -1.55, 7.4, 2.6, "ground"],
		["stepping_stone", -0.55, 3.55, 0.3, "ground"], ["stepping_stone", -0.25, 4.45, 1.4, "ground"],
		["stepping_stone", -0.6, 5.35, 2.2, "ground"], ["stepping_stone", -0.3, 6.25, 0.9, "ground"],
		["door_lantern", -3.0, 0.65, -PI / 2, "wall"], ["grass_pot", -2.35, 1.35, 0.0, "ground"],
	],
	"builders_hall": [
		# A bench on the terrace looking out over the water, lanterns and pots of grass at the entrance, a planter
		# against the glass, crates at the far end.
		["bench", 0.5, -6.75, 0.0, "deck"], ["deck_lantern", 11.25, -5.4, 0.0, "deck"],
		["deck_lantern", 13.25, -5.4, 0.0, "deck"], ["grass_pot", 10.55, -5.45, 0.0, "deck"],
		["grass_pot", 13.95, -5.45, 0.0, "deck"], ["planter", -8.5, -5.42, 0.0, "deck"],
		["fish_crate", -14.25, -5.5, PI / 2, "deck"], ["fish_crate", -14.25, -5.5, PI / 2 + 0.08, 0.3],
	],
	"correspondent_post": [
		# 06: lanterns either side of the door, a chair and a round table with a lantern by the glass; along the side
		# rock by the west wall (the deck is only at the front), crates, a creel, a coil of rope and oars.
		["deck_lantern", 0.75, -4.38, 0.0, "deck"], ["deck_lantern", 2.6, -4.38, 0.0, "deck"],
		["deck_chair", -2.1, -4.55, 0.0, "deck"], ["side_table", -1.2, -4.45, 0.0, "deck"],
		["deck_lantern", -1.2, -4.45, 0.4, 0.49], ["fish_crate", -4.2, -2.5, PI / 2, "ground"],
		["fish_crate", -4.25, -1.75, PI / 2 - 0.1, "ground"], ["creel", -4.25, 1.7, PI / 2, "ground"],
		["rope_coil", -5.35, 2.95, 0.0, "ground"], ["oars", -4.3, 3.55, PI / 2, "ground"],
	],
	"genesis_cliff_house": [
		# On the ledge: a bench looking out over the fjord, lanterns at the door, a pot of grass, a cairn.
		["bench", 3.6, -6.2, 0.0, 0.0], ["deck_lantern", -5.2, -0.35, 0.0, 0.0], ["deck_lantern", -5.2, 1.65, 0.0, 0.0],
		["grass_pot", 4.9, -3.9, 0.0, 0.0], ["cairn", -4.6, -6.3, 0.7, 0.0],
	],
}
## On the jetty, in its frame (deck top y = 0, along Z, the shore end +Z): lanterns on its four tall posts, crates, a
## creel, rope and oars along its edges, the middle kept clear.
const JETTY := [
	["deck_lantern", -1.55, -9.75, 0.0, 0.9], ["deck_lantern", 1.55, -9.75, 0.0, 0.9],
	["deck_lantern", -1.55, -5.0, 0.0, 0.9], ["deck_lantern", 1.55, -5.0, 0.0, 0.9],
	["fish_crate", 0.95, 4.2, PI / 2, 0.0], ["fish_crate", 0.95, 4.2, PI / 2 + 0.1, 0.3], ["creel", -0.95, 6.4, PI / 2, 0.0],
	["rope_coil", 0.95, -3.1, 0.0, 0.0], ["oars", -0.95, -1.2, PI / 2, 0.0],
]
## The paths: a cairn about every CAIRN_EVERY metres, one of CAIRN_OFFS off the line (the first clear, mostly on
## alternating sides); a bench by each of these paths near its middle, BENCH_OFF off the line on the side that falls
## to the water, facing it.
const CAIRN_EVERY := 7.0
const CAIRN_OFFS := [2.2, 2.7, 3.3]
const BENCH_OFF := 3.0
const BENCH_PATHS := ["north", "south"]

static func build(world: Node3D) -> void:
	var root := Node3D.new()
	root.name = "Props"
	world.add_child(root)
	var anchors := Layout.anchors()
	var count := 0
	for building: String in HOMES:
		var home: Dictionary = anchors["homes"][building]
		var frame: Transform3D = home["frame"]
		var deck_y := 0.0
		if not (home["decks"] as Array).is_empty():
			deck_y = (home["decks"][0]["transform"] as Transform3D).origin.y - frame.origin.y
		count += site(root, building.to_pascal_case(), frame, HOMES[building], deck_y)
	count += landing(root, anchors["landing"])
	count += paths(root, anchors)
	var grants := world.get_node_or_null("Grants/Jetty") as Node3D
	if grants:
		count += site(grants, "Props", Transform3D.IDENTITY, JETTY, 0.0, grants)
	print("Nordic props outdoors: %d placed." % count)

## One site: its props merged at `frame` (relative to `parent`, or placed in `space`'s frame when given), their
## colliders and their lanterns' lights.
static func site(parent: Node3D, label: String, frame: Transform3D, list: Array, deck_y: float, space: Node3D = null) -> int:
	var holder := Node3D.new()
	holder.name = label
	holder.transform = frame
	parent.add_child(holder)
	var to_world := frame if space == null else space.transform * frame
	var batch := PropBatch.new()
	var placed := []
	for entry: Array in list:
		var prop: String = entry[0]
		var local := Vector3(float(entry[1]), 0.0, float(entry[2]))
		var where = entry[4]
		if where is String and where == "deck":
			local.y = deck_y
		elif where is String and where == "ground":
			local.y = ground(to_world, local, prop, float(entry[3])) - to_world.origin.y
		elif where is String and where == "wall":
			local.y = deck_y + 2.0
		else:
			local.y = deck_y + float(where)
		var xform := Transform3D(Basis(Vector3.UP, float(entry[3])), local)
		# What it stands on: its floor (a deck, a slab, the ground), another prop (a lantern on a table or a post, a crate
		# on a crate) or a wall (a door lantern), for tools/grounding.gd.
		var on := "wall" if where is String and where == "wall" else "floor" if where is String or float(where) <= 0.05 else "stacked"
		if batch.add(prop, xform):
			placed.append([prop, to_world * local, radius(prop), footprint(prop, to_world * xform), on])
	finish(holder, batch, label)
	holder.set_meta("placed", placed)
	# The benches and chairs among them, where the world puts its seat markers (scripts/seating/seating.gd).
	if not batch.seats.is_empty():
		holder.set_meta("seats", batch.seats)
	return placed.size()

## The ground's height under a prop's footprint: the lowest of its middle and its corners, on whatever floor is there
## (a deck, a slab, the rock).
static func ground(to_world: Transform3D, local: Vector3, prop: String, yaw := 0.0) -> float:
	var Nordic: GDScript = load("res://scripts/nordic/nordic.gd")
	var middle := to_world * local
	var centre: float = Nordic.floor_height(middle.x, middle.z)
	var lowest := centre
	for corner in footprint(prop, to_world * Transform3D(Basis(Vector3.UP, yaw), local)):
		var p := corner.lerp(Vector2(middle.x, middle.z), 0.15)
		lowest = minf(lowest, Nordic.floor_height(p.x, p.y))
	# On its lowest foot, so none hangs over the slope (the uphill ones are set into it), but never sunk out of sight.
	return maxf(lowest, centre - 0.12) - (0.06 if prop == "stepping_stone" else 0.02)

## A prop's footprint on the ground, placed: its bounds' four corners (x, z) in the world.
static func footprint(prop: String, xform: Transform3D) -> PackedVector2Array:
	var box := bounds(prop)
	var corners := PackedVector2Array()
	for corner in [Vector3(box.position.x, 0, box.position.z), Vector3(box.end.x, 0, box.position.z),
			Vector3(box.end.x, 0, box.end.z), Vector3(box.position.x, 0, box.end.z)]:
		var p: Vector3 = xform * corner
		corners.append(Vector2(p.x, p.z))
	return corners

static func bounds(prop: String) -> AABB:
	var made: Dictionary = Props.parts(prop)
	var box := AABB()
	var first := true
	for entry: Array in made["meshes"]:
		var b: AABB = (entry[1] as Transform3D) * (entry[0] as Mesh).get_aabb()
		box = b if first else box.merge(b)
		first = false
	return box

## About how far a prop reaches from its origin (its bounds' half diagonal on the ground), for clearances.
static func radius(prop: String) -> float:
	var box := bounds(prop)
	return Vector2(maxf(absf(box.position.x), absf(box.end.x)), maxf(absf(box.position.z), absf(box.end.z))).length()

## The batch as nodes: the merged mesh (with levels of detail), the lanterns' glass as the lamp glow, the colliders,
## a light in each lantern.
static func finish(holder: Node3D, batch: RefCounted, label: String) -> void:
	if batch.empty():
		return
	var glass := {}
	var solid := {}
	for key: String in batch.layers:
		(glass if key == "nordic_lantern" else solid)[key] = true
	var mesh: ArrayMesh = batch.mesh()
	var body := ArrayMesh.new()
	var glow := ArrayMesh.new()
	for surface in mesh.get_surface_count():
		var target := glow if glass.has(mesh.surface_get_name(surface)) else body
		target.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, mesh.surface_get_arrays(surface))
		target.surface_set_material(target.get_surface_count() - 1, mesh.surface_get_material(surface))
		target.surface_set_name(target.get_surface_count() - 1, mesh.surface_get_name(surface))
	var props := MeshInstance3D.new()
	props.name = "Props"
	props.mesh = Mesher.with_lods(body)
	holder.add_child(props)
	if glow.get_surface_count() > 0:
		var lit := MeshInstance3D.new()
		lit.name = "Glow"
		lit.mesh = glow
		holder.add_child(lit)
		Materials.mark_glow(lit, "lamp", GLOW)
	var collider: StaticBody3D = batch.collider(holder, "Collision")
	for index in batch.lights.size():
		var light := OmniLight3D.new()
		light.name = "LanternLight%d" % index
		light.position = (batch.lights[index] as Transform3D).origin
		light.light_color = Color("ffc27a")
		light.light_energy = LANTERN_ENERGY
		light.omni_range = LANTERN_RANGE
		light.omni_attenuation = 1.6
		light.shadow_enabled = false
		light.light_specular = 0.4
		light.distance_fade_enabled = true
		light.distance_fade_begin = Materials.LAMP_FADE
		light.distance_fade_length = Materials.LAMP_FADE_LENGTH
		holder.add_child(light)

## The landing at the cliff's foot: a bench facing the falls at its far side, two small cairns at its corners.
static func landing(root: Node3D, area: Dictionary) -> int:
	var xform: Transform3D = area["transform"]
	var size: Vector2 = area["size"]
	var falls := Layout.FALLS_FOOT
	var bench := Vector3(-size.x * 0.5 + 3.0, 0.0, size.y * 0.5 - 3.5)
	var at := xform * bench
	var yaw := atan2(-(falls.x - at.x), -(falls.z - at.z))
	return site(root, "Landing", xform, [["bench", bench.x, bench.z, yaw, 0.0],
		["cairn_small", -size.x * 0.5 + 1.2, size.y * 0.5 - 1.2, 0.4, 0.0], ["cairn", size.x * 0.5 - 1.6, size.y * 0.5 - 1.4, 1.9, 0.0]], 0.0)

## Cairns along the island's paths and a bench by two of them, each where nothing else is: off the ways, the plots and
## the homes, on ground that is dry and not steep.
static func paths(root: Node3D, anchors: Dictionary) -> int:
	var list := []
	for label: String in anchors["paths"]:
		var route: Array = anchors["paths"][label]
		var length := 0.0
		for index in route.size() - 1:
			length += (route[index] as Vector2).distance_to(route[index + 1])
		# Cairns: at each station the first clear spot, off either side, as near the path as the ground allows.
		var side := 1.0
		var at := CAIRN_EVERY * 0.4
		while at < length - 2.0:
			var spot := along_route(route, at)
			var placed := false
			for off in CAIRN_OFFS:
				for sign in [side, -side]:
					var p: Vector2 = spot[0] + (spot[1] as Vector2).orthogonal() * off * sign
					if clear_at(p, 0.4, anchors, 0.8):
						list.append(["cairn" if list.size() % 2 == 0 else "cairn_small", p.x, p.y, randf_at(p) * TAU, "ground"])
						side = -sign
						placed = true
						break
				if placed:
					break
			at += CAIRN_EVERY
		if label in BENCH_PATHS:
			# A bench near the path's middle, on the side that falls away (to the water), looking out.
			for t in [0.5, 0.4, 0.6, 0.3, 0.7, 0.2, 0.8]:
				var spot := along_route(route, length * t)
				var across: Vector2 = (spot[1] as Vector2).orthogonal()
				var centre: Vector2 = spot[0]
				if Terrain.height_at(centre.x + across.x * 6.0, centre.y + across.y * 6.0) > Terrain.height_at(centre.x - across.x * 6.0, centre.y - across.y * 6.0):
					across = -across
				var p := centre + across * BENCH_OFF
				if clear_at(p, 1.0, anchors, 0.9):
					# The bench faces -Z: turn it to look along `across`.
					list.append(["bench", p.x, p.y, atan2(-across.x, -across.y), "ground"])
					break
	return site(root, "Paths", Transform3D.IDENTITY, list, 0.0)

## The point `distance` metres along a polyline, and its direction there: [Vector2, Vector2].
static func along_route(route: Array, distance: float) -> Array:
	var travelled := 0.0
	for index in route.size() - 1:
		var a: Vector2 = route[index]
		var b: Vector2 = route[index + 1]
		var length := a.distance_to(b)
		if travelled + length >= distance or index == route.size() - 2:
			return [a.lerp(b, clampf((distance - travelled) / length, 0.0, 1.0)), (b - a).normalized()]
		travelled += length
	return [route[0], Vector2.RIGHT]

static func randf_at(p: Vector2) -> float:
	return fposmod(sin(p.x * 12.9898 + p.y * 78.233) * 43758.5453, 1.0)

## Whether a prop of `room` metres round could stand at p: dry, no steeper than `flat` (the ground's normal's
## height), off the ways, the plots and the homes (their footprints and decks, Rocks.KEEP_CLEAR).
static func clear_at(p: Vector2, room: float, anchors: Dictionary, flat := 0.88) -> bool:
	if Terrain.height_at(p.x, p.y) < 0.6 or Terrain.normal_at(p.x, p.y).y < flat:
		return false
	# Not into a rock.
	for item: Array in Rocks.placed:
		var at: Vector3 = (item[1] as Transform3D).origin
		if Vector2(at.x, at.z).distance_to(p) < float(item[2]) * 0.9 + room:
			return false
	var clear := Layout.DECK_WIDTH * 0.5 + 0.3 + room
	for route: Array in Layout.BOARDWALKS.values():
		for index in route.size() - 1:
			var a := Vector2(route[index].x, route[index].z)
			var b := Vector2(route[index + 1].x, route[index + 1].z)
			var t := clampf((p - a).dot(b - a) / (b - a).length_squared(), 0.0, 1.0)
			if p.distance_to(a.lerp(b, t)) < clear:
				return false
	for route: Array in Layout.PATHS.values():
		if Terrain.path_distance(route, p.x, p.y) < clear:
			return false
	for plot: Dictionary in anchors["plots"]:
		var local: Vector3 = (plot["transform"] as Transform3D).affine_inverse() * Vector3(p.x, 0.0, p.y)
		var size: Vector2 = plot["size"]
		if absf(local.x) < size.x * 0.5 + 1.5 + room and absf(local.z) < size.y * 0.5 + 1.5 + room:
			return false
	for building: String in anchors["homes"]:
		var local: Vector3 = (anchors["homes"][building]["frame"] as Transform3D).affine_inverse() * Vector3(p.x, 0.0, p.y)
		if (Rocks.KEEP_CLEAR[building] as Rect2).grow(room).has_point(Vector2(local.x, local.z)):
			return false
	return true
