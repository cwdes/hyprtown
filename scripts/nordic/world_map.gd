extends RefCounted
## Bake-time: the Mason's map, the Nordic world at 1:18 for the well in the middle of the Mason's hall
## (scripts/nordic/interiors/builders_hall.gd): a detailed bird's-eye model of the world, raised about waist height in the
## middle of the hall. An architect's presentation
## model crossed with an aerial photograph, made from the world as this bake builds it, never modelled by hand, so
## whatever the bake makes is on the table after it:
##   - the ground is the world's own: its terrain, the fjord's wall, the cliff's rock and every loose rock, the very
##     meshes the world draws, drawn again in miniature with the world's own rock material (shaders/nordic_rock.gdshader
##     `on_map`: every photographed layer at its real size, so the granite, the moss, the heath and the forest floor read
##     as they do outdoors), cut clean at the table's edge and at the model's base;
##   - the cut edges are a site model's sheets of birch ply, from the height field every module stands on;
##   - the sea is a glossy tinted sheet, clear in the shallows over the rock and dark where it is deep;
##   - every building under Environment/Buildings (a new one included), the boardwalks and bridges, the cliff's stair,
##     landing and rails, the outdoor props and the falls are the world's own meshes at full detail in their own
##     materials (their photographs mapped as they are, a shader's world-space projection made the model's own), merged
##     by material; each building's glass is its own mesh (Windows_<Building>) and so is each grant piece (Grant_<Name>);
##     the lanterns' glass glows as it does outdoors;
##   - the trees from the flora's placements at their true size, as a model maker's: a spruce dark tiers, a pine its
##     flat crown in clumps on a bare trunk, a birch paler.
## The map is a few meshes with levels of detail, drawn only near the hall. The roofs' heights are kept (a grid), so the
## studio can set a pin on the roof over an agent who is indoors.
##
## It is laid in the hall's frame under Environment/Buildings/BuildersHall/WorldMap, its origin the table's centre at
## the model's sea level (TABLE_AT), in the table's own units (metres of the room): world (x, y, z) goes to
## ((z - CENTRE.y) * SCALE, y * SCALE, -(x - CENTRE.x) * SCALE), so the fjord's cliff stands along the table's end
## toward the hall's back wall (before the shelving, hiding nothing), as the real one stands behind the hall, its face
## and the falls toward the glass, and north lies away from whoever comes in at the door.
##   WorldMap > [Ground_<k>..., Section, Sea, Built, Lanterns, Trees, Windows_<Building>..., Grant_<Name>...]
const Terrain = preload("res://scripts/nordic/terrain.gd")
const Mesher = preload("res://scripts/nordic/mesher.gd")

## What of the world is on the table (x, z), and at what scale: the cliff house's ledge and the falls in the west to
## the draft islet and the jetty's end in the east, the Lab in the north to the south plot in the south.
## Since DECISIONS 193 the table stops at the cliff's foot (x -95, where the ground is still under 2 m: at -96 the
## rock is already 22 m up): the falls and the fjord's wall are not on it; the face is drawn as a relief standing at
## the table's cliff end instead (`cliff` "relief", below), squashed to half its height (`squash`) so it is a ridge at
## the end of the table, not a wall.
## Its south edge at z 58 (DECISIONS 195, round three): the council hall's islet reaches about z 54 behind the grown
## hall, and at 54 its southern humps were sectioned; at 1:18 the model is then 6.78 m deep in the well's 6.96.
static var AREA := Rect2(-95.0, -64.0, 155.0, 122.0)
static var SCALE := 1.0 / 18.0
## The map's styles (tools/previews/map_study.gd tries them), the defaults the aerial map DECISIONS 193 chose:
##   falls      false leaves the falls off the table
##   cliff      "relief": the fjord's face west of AREA drawn standing at the table's end, as a relief on a wall (its
##              ledge, stair and the cliff house on it), so AREA can stop at the cliff's foot and still show Genesis' home
##   ground     "photo" (the world's own rock) or "white" (an architect's model: contour steps of pale birch, a little
##              colour from the ground's own masks)
##   buildings  "real" (their own materials) or "white" (matte white card, frosted glass)
##   sea        "gloss" (dark water) or "acrylic" (a frosted pale sheet, as a model's)
##   trees      "forms" (a model maker's), "model" (pale sponge trees on sticks), "impostor" (the forest's own baked
##              impostors as cards, the tree itself seen from wherever you lean)
##   contour    the white ground's step (world metres)
##   squash     the relief's height as a share of its true height
static var options := {}
const DEFAULTS := {"falls": false, "cliff": "relief", "trees": "impostor", "sea": "teal", "squash": 0.15, "relief_top": 96.0}

static func opt(key: String, fallback):
	return options.get(key, DEFAULTS.get(key, fallback))
## The sea floor is cut at this depth (world metres): the model's base.
const DEPTH := -8.0
## The cut edge's sheets: how thick (world metres) and their colours, birch ply and the darker glue line between.
const SECTION_LAYER := 1.5
const SECTION := [Color(0.63, 0.54, 0.41), Color(0.58, 0.49, 0.37)]
const GLUE := Color(0.34, 0.27, 0.2)
## The glue line's thickness (world metres).
const GLUE_LINE := 0.1
## Where the map's origin is in the hall's frame (the model's sea level, the table's middle): about waist height, in
## the middle of the hall's width where you walk in from the door.
const TABLE_AT := Vector3(7.85, 0.95, 0.0)
## Drawn only from this near (metres): from inside the hall and through its glass from the boardwalk before it.
const SEEN_WITHIN := 45.0
## The map's own render layer (not layer 1): lit by the studio's lamps and its own spots, but not by the daylight's area
## lights in the glass, which light layer 1 only (scripts/nordic/budget.gd INDOOR_MASK) and would be weighed on every
## pixel of the map.
const MAP_LAYER := 1 << 12
## The ground: what of these is drawn with the world's rock material is drawn again on the map, as it is.
const GROUND := ["Terrain", "Fjord", "Cliff", "Rocks"]
## The world's rock materials, which know how to be drawn on the map (their `on_map`).
const ROCK_SHADERS := ["res://shaders/nordic_rock.gdshader", "res://shaders/nordic_cliff.gdshader", "res://shaders/nordic_cliff_kit.gdshader"]
## The rest of the world taken as it is, by path under Environment.
const TAKEN := ["Boardwalks", "Cliff", "Fjord", "Props", "Falls"]
## Names under those not taken (the sea's foam, the falls' spray and mist, the rooms' light strips).
const SKIPPED := ["Waterline", "Mist", "Spray", "ChurnSpray", "MistVolume", "SprayVolume", "Churn", "Lights"]
## Materials with nothing to see at this scale (the concrete's form ties, the rooms' light strips, the lodge's window).
const SKIPPED_MATERIALS := ["nordic_tie", "nordic_light_warm", "nordic_light_cool", "nordic_screen"]
## The glass on the map: dark, glossy and a little clear, so the shell's floor shows through as a model's glazing.
const GLASS := Color(0.12, 0.17, 0.19, 0.62)
## The lanterns' glow, as outdoors (dimmer than a lit home's windows).
const LANTERN := Color(1.0, 0.76, 0.48)
## The roofs' heights: a grid of this cell (world metres) over AREA, the highest of any building there.
const ROOF_CELL := 1.0
## The trees (sRGB): a spruce's dark needles, a pine's darker olive, a birch's paler leaves; bark, the birch's white.
const SPRUCE := Color(0.085, 0.13, 0.095)
const PINE := Color(0.09, 0.15, 0.07)
const BIRCH := Color(0.3, 0.34, 0.17)
const BARK := Color(0.2, 0.15, 0.12)
const BIRCH_BARK := Color(0.74, 0.72, 0.66)
const SNAG := Color(0.45, 0.43, 0.4)

static var _derived := {}

## The map's frame: a world point to the table's own units (relative to the map's origin).
static func to_table(world_point: Vector3) -> Vector3:
	var centre := AREA.get_center()
	return Vector3((world_point.x - centre.x) * SCALE, world_point.y * SCALE, (world_point.z - centre.y) * SCALE)

## The world to the table's units, as a transform: the scale about the area's centre, the world's own bearings (since
## DECISIONS 193 the map lies the way the world does: its fjord's face at the well's west end, as the real face stands
## west behind the hall; north toward the glass).
static func frame() -> Transform3D:
	var centre := AREA.get_center()
	return Transform3D(Basis.from_scale(Vector3(SCALE, SCALE, SCALE)), Vector3(-centre.x * SCALE, 0.0, -centre.y * SCALE))

## The table's footprint in the hall's frame (x, z), the model's edge.
static func footprint() -> Rect2:
	var size := AREA.size * SCALE
	return Rect2(TABLE_AT.x - size.x * 0.5, TABLE_AT.z - size.y * 0.5, size.x, size.y)

static func build(world: Node3D) -> Node3D:
	var hall := world.get_node_or_null("Buildings/BuildersHall") as Node3D
	if hall == null:
		push_warning("No Builder's hall in the world: no map table.")
		return null
	var started := Time.get_ticks_msec()
	_derived.clear()
	var map := Node3D.new()
	map.name = "WorldMap"
	# In the well the shell marks (Marker_ModelPlinth: the well's middle at its rim's height), the model's sea a little
	# under the rim; the studio's TABLE_AT where a shell has no well. Whatever holds the map is thus baked with it, and
	# the studio places everything it adds from this node (DECISIONS 193).
	var marker := hall.find_child("Marker_ModelPlinth", true, false) as Node3D
	var rim_top: float = TABLE_AT.y + RIM_OVER_SEA
	if marker:
		var at := _frame(marker, hall).origin
		rim_top = at.y
		map.position = Vector3(at.x, at.y - RIM_OVER_SEA, at.z)
		if opt("cliff", "") == "relief":
			# The relief lies west of the area: the area and the relief together sit in the hollow's middle.
			map.position.x += RELIEF_REACH * SCALE * 0.5
	else:
		map.position = TABLE_AT
	var field := Terrain.field()
	var white_ground: bool = opt("ground", "photo") == "white"
	var white_built: bool = opt("buildings", "real") == "white"
	var grounds := 0
	if white_ground:
		_instance(map, "Ground_0", Mesher.with_lods(_white_ground(field)), true)
		grounds = 1
	else:
		grounds = _ground(map, world)
	_instance(map, "Section", _section(field, AREA, [0, 1, 2, 3] if opt("cliff", "") != "relief" else [0, 1, 2]), false).transform = frame()
	_instance(map, "Sea", _sea(field), false)
	# The world's own meshes, merged by material: what stands in the world, less the hall's own map.
	var built := Built.new()
	var lanterns := Built.new()
	var roofs := PackedFloat32Array()
	var roof_size := Vector2i(ceili(AREA.size.x / ROOF_CELL), ceili(AREA.size.y / ROOF_CELL))
	roofs.resize(roof_size.x * roof_size.y)
	roofs.fill(-INF)
	var places := {}
	var buildings := world.get_node_or_null("Buildings")
	if buildings:
		for holder in buildings.get_children():
			if not holder is Node3D or String(holder.name) == "Waterline":
				continue
			var windows := Built.new()
			_take(holder, world, built, windows, lanterns, roofs)
			var glass := windows.mesh()
			if glass:
				_instance(map, "Windows_" + String(holder.name), glass, false)
			places[String(holder.name)] = to_table(Transform3D(_frame(holder, world)).origin)
	for path: String in TAKEN:
		if path == "Falls" and not opt("falls", true):
			continue
		var node := world.get_node_or_null(path)
		if node:
			_take(node, world, built, null, lanterns, PackedFloat32Array())
	if white_ground:
		# The loose rocks are the ground's in the photographed map; a white model has them as lumps of its own card.
		var rocks := world.get_node_or_null("Rocks")
		if rocks:
			_take(rocks, world, built, null, lanterns, PackedFloat32Array(), false, AREA, true)
	var solid := built.mesh()
	if solid:
		_instance(map, "Built", Mesher.with_lods(solid), true)
	var glow := lanterns.mesh()
	if glow:
		_instance(map, "Lanterns", glow, false)
	_add_trees(map, world, "Trees", AREA)
	if opt("cliff", "") == "relief":
		_relief(map, world)
	# The grant pieces, each its own, shown on the table only while the world shows the piece.
	var grants := world.get_node_or_null("Grants")
	if grants:
		for piece in grants.get_children():
			if not piece is Node3D or String(piece.name).begins_with("AskLamp"):
				continue
			var own := Built.new()
			_take(piece, world, own, own, own, PackedFloat32Array(), true)
			var mesh := own.mesh()
			if mesh:
				_instance(map, "Grant_" + String(piece.name), mesh, true)
	# The table under the model (its birch block, each home's name and the scale on the rim), baked with the map.
	# The well's rim, from the shell's corner markers (Marker_WellInner_A/B: the hollow's edge; Marker_WellOuter_A/B: the
	# oak's outer edge), in the hall's frame: the names go on the band between them, and the studio stands at the outer
	# edge. Without them (a shell with no well) the names sit just outside the model.
	var inner := _marker_rect(hall, "Marker_WellInner_A", "Marker_WellInner_B")
	var outer := _marker_rect(hall, "Marker_WellOuter_A", "Marker_WellOuter_B")
	var band := Vector2.ZERO
	if inner != Rect2() and outer != Rect2():
		band = Vector2((inner.position.y + outer.position.y) * 0.5, (inner.end.y + outer.end.y) * 0.5) - Vector2(map.position.z, map.position.z)
		map.set_meta("rim_inner", inner)
		map.set_meta("rim_outer", outer)
	_table(map, places, rim_top - map.position.y, band)
	# Added last: the hall's own meshes were taken without it.
	hall.add_child(map)
	map.set_meta("places", places)
	map.set_meta("area", AREA)
	map.set_meta("scale", SCALE)
	map.set_meta("rim_top", rim_top)
	map.set_meta("roofs", {"cell": ROOF_CELL, "size": roof_size, "heights": roofs})
	var triangles := 0
	for child in map.get_children():
		if not child is MeshInstance3D or child.name.begins_with("Ground_"):
			continue
		for surface in child.mesh.get_surface_count():
			var indexed: int = child.mesh.surface_get_array_index_len(surface)
			triangles += (indexed if indexed > 0 else child.mesh.surface_get_array_len(surface)) / 3
	map.set_meta("triangles", triangles)
	print("Mason's map: %d triangles in %d meshes, and %d of the world's ground drawn again, made in %d ms." % [triangles,
		map.get_child_count() - grounds, grounds, Time.get_ticks_msec() - started])
	return map

## How far the model's sea lies under the rim it is read over.
const RIM_OVER_SEA := 0.15
## The names on the rim (the studio's PLACE_NAMES, DECISIONS 190), and the engraving's size.
const PLACE_NAMES := {"Lodge": "HOME", "BuildersHall": "THE MASON'S HALL", "CorrespondentPost": "THE POST",
	"GenesisCliffHouse": "GENESIS", "Lab": "THE LAB"}
const NAME_SIZE := 0.0009
const RIM := 0.3

## The table baked with the map, under `WorldMap/Table`: the model's block of birch ply from its base down to the
## well's floor, and on the rim round it (`rim` over the map's origin) each home's name engraved beside it on the long
## side nearer to it, the scale and north at the door end, so a stale bake still has its map in its own table.
## Two corner markers of the shell as a rectangle (x, z) in the hall's frame; Rect2() when either is missing.
static func _marker_rect(hall: Node3D, a: String, b: String) -> Rect2:
	var first := hall.find_child(a, true, false) as Node3D
	var second := hall.find_child(b, true, false) as Node3D
	if first == null or second == null:
		return Rect2()
	var p := _frame(first, hall).origin
	var q := _frame(second, hall).origin
	return Rect2(Vector2(minf(p.x, q.x), minf(p.z, q.z)), Vector2(absf(q.x - p.x), absf(q.z - p.z)))

## `band`: the rim's near (north, the glass side) and far (south) middles in the map's frame (z), where the names go;
## zero for a table with no rim round it (the names just outside the model's edge).
static func _table(map: Node3D, places: Dictionary, rim: float, band := Vector2.ZERO) -> void:
	var table := Node3D.new()
	table.name = "Table"
	map.add_child(table)
	var edge := Rect2(-AREA.size * SCALE * 0.5, AREA.size * SCALE)
	var base := DEPTH * SCALE
	var st := Mesher.begin()
	Mesher.block(st, Vector3(edge.position.x - 0.02, base - 0.3, edge.position.y - 0.02), Vector3(edge.end.x + 0.02, base + 0.001, edge.end.y + 0.02), 1.0)
	var ply := StandardMaterial3D.new()
	ply.resource_name = "map_block"
	ply.albedo_color = SECTION[0]
	ply.roughness = 0.8
	var block := Mesher.instance(table, "Block", Mesher.commit(st, ply), false)
	block.layers = MAP_LAYER
	var order := places.keys()
	order.sort_custom(func(a, b): return (places[a] as Vector3).x < (places[b] as Vector3).x)
	# Each name on the long rim its place is nearer, read from that side: the glass side ("near", north) or the
	# Mason's side under the loft ("far", south, where the scale is written too).
	var taken := {"near": [], "far": [edge.end.x - 0.85]}
	for building: String in order:
		var at: Vector3 = places[building]
		if not edge.has_point(Vector2(at.x, at.z)):
			continue
		var side := "near" if at.z < 0.0 else "far"
		var x := clampf(at.x, edge.position.x + 0.3, edge.end.x - 0.3)
		for other: float in taken[side]:
			if absf(x - other) < 0.42:
				x = other + 0.42 * (1.0 if x >= other else -1.0)
		x = clampf(x, edge.position.x + 0.2, edge.end.x - 0.2)
		taken[side].append(x)
		var words: String = PLACE_NAMES.get(building, building.capitalize().to_upper())
		var z := edge.position.y - RIM * 0.5 if side == "near" else edge.end.y + RIM * 0.5
		if band != Vector2.ZERO:
			z = band.x if side == "near" else band.y
		var label := _engraving(table, words, Vector3(x, rim + 0.0005, z), NAME_SIZE)
		label.name = building
		label.rotation = Vector3(-PI / 2, PI if side == "near" else 0.0, 0.0)
	var scale_z := edge.end.y + RIM * 0.5 if band == Vector2.ZERO else band.y
	var scale := _engraving(table, "THE WORLD AT 1:%d · NORTH AWAY FROM YOU" % int(round(1.0 / SCALE)), Vector3(edge.end.x - 0.85, rim + 0.0005, scale_z), 0.00045)
	scale.name = "Scale"
	scale.rotation = Vector3(-PI / 2, 0.0, 0.0)

## An engraved label (as the studio's: scripts/nordic/interiors/interior_kit.gd engraving()), with the world's face.
static func _engraving(parent: Node3D, text: String, at: Vector3, size: float) -> Label3D:
	var label := Label3D.new()
	label.text = text
	label.position = at
	label.pixel_size = size
	label.font_size = 48
	label.outline_size = 0
	label.modulate = Color(0.04, 0.03, 0.02)
	label.shaded = true
	label.double_sided = false
	label.alpha_cut = Label3D.ALPHA_CUT_OPAQUE_PREPASS
	label.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
	label.font = load("res://scripts/typeface.gd").file()
	label.layers = MAP_LAYER
	parent.add_child(label)
	return label

## The trees over `area` on the map, in the chosen style, under `label`.
## `top`: trees standing higher than this in the world are left out (the relief above its cut).
static func _add_trees(map: Node3D, world: Node3D, label: String, area: Rect2, placed := Transform3D.IDENTITY, top := INF) -> void:
	var style: String = opt("trees", "forms")
	if style == "impostor":
		var cards := _tree_cards(world, area, top)
		if cards:
			var shown := _instance(map, label, cards, true)
			shown.transform = placed
			var box := Rect2((area.position - AREA.get_center()) * SCALE, area.size * SCALE)
			shown.custom_aabb = AABB(Vector3(box.position.x - 0.6, -0.1, box.position.y - 0.6), Vector3(box.size.x + 1.2, 2.5, box.size.y + 1.2))
		return
	var trees := _trees(world, area, style == "model")
	if trees:
		_instance(map, label, Mesher.with_lods(trees), true).transform = placed

## The fjord's face west of the table's area, standing at the table's end as a relief on a wall: the same ground
## meshes, the cliff's stair, ledge and rails, the cliff house and the trees on the face, through the same frame, cut to
## a box of their own (from REL IEF_REACH metres west of the area to its edge, up to RELIEF_TOP).
const RELIEF_REACH := 24.0
const RELIEF_TOP := 96.0

static func _relief(map: Node3D, world: Node3D) -> void:
	var area := Rect2(AREA.position.x - RELIEF_REACH, AREA.position.y, RELIEF_REACH, AREA.size.y)
	var heights := Vector2(DEPTH, float(opt("relief_top", RELIEF_TOP)))
	# Squashed to a share of its height about the sea (the map's origin): a ridge at the table's end, not a wall.
	var squash := Transform3D(Basis.from_scale(Vector3(1.0, float(opt("squash", 1.0)), 1.0)), Vector3.ZERO)
	var count := 0
	var reach := AABB(Vector3(area.position.x, DEPTH, area.position.y), Vector3(area.size.x, heights.y - DEPTH, area.size.y))
	for path: String in GROUND:
		var node := world.get_node_or_null(path)
		if node == null:
			continue
		for instance: MeshInstance3D in node.find_children("*", "MeshInstance3D", true, false):
			if not instance.visible or instance.mesh == null or not _rock(instance.get_active_material(0)):
				continue
			if not _frame(instance, world).is_equal_approx(Transform3D.IDENTITY) or not reach.intersects(instance.mesh.get_aabb()):
				continue
			var shown := _instance(map, "Relief_%d" % count, instance.mesh, false)
			shown.transform = squash * frame()
			for surface in instance.mesh.get_surface_count():
				shown.set_surface_override_material(surface, _derive(instance.get_active_material(surface), area, heights))
			count += 1
	var built := Built.new()
	var windows := Built.new()
	var lanterns := Built.new()
	for path: String in ["Cliff", "Buildings", "Props", "Boardwalks"]:
		var node := world.get_node_or_null(path)
		if node:
			_take(node, world, built, windows, lanterns, PackedFloat32Array(), false, area)
	var solid := built.mesh()
	if solid:
		_instance(map, "ReliefBuilt", Mesher.with_lods(solid), true).transform = squash
	var glass := windows.mesh()
	if glass:
		_instance(map, "Windows_GenesisCliffHouse", glass, false).transform = squash
	var glow := lanterns.mesh()
	if glow:
		_instance(map, "ReliefLanterns", glow, false).transform = squash
	_add_trees(map, world, "ReliefTrees", area, squash, heights.y)
	# The relief's own cut: its west, north and south faces (the east joins the table), squashed with it.
	_instance(map, "ReliefSection", _section(Terrain.field(), area, [0, 2, 3], heights.y), false).transform = squash * frame()

## The ground: every mesh of the terrain, the fjord's wall, the cliff and the loose rocks that the world draws with its
## rock material and that lies over the table, drawn again (the same mesh) through the table's frame with that material
## made the map's (on_map: projected where the vertex is in the world, cut at the table's edge and the model's base).
static func _ground(map: Node3D, world: Node3D) -> int:
	var count := 0
	var reach := AABB(Vector3(AREA.position.x, DEPTH, AREA.position.y), Vector3(AREA.size.x, 400.0, AREA.size.y))
	for path: String in GROUND:
		var node := world.get_node_or_null(path)
		if node == null:
			continue
		for instance: MeshInstance3D in node.find_children("*", "MeshInstance3D", true, false):
			if not instance.visible or instance.mesh == null or not _rock(instance.get_active_material(0)):
				continue
			var placed := _frame(instance, world)
			if not placed.is_equal_approx(Transform3D.IDENTITY):
				push_warning("The map draws the world's ground as it stands at the world's origin; %s does not." % instance.name)
				continue
			if not reach.intersects(instance.mesh.get_aabb()):
				continue
			# Its own relief shades it; only the trees and the buildings cast shadows on it (the rock's casting cost a
			# millisecond in the table's light and the room's).
			var shown := _instance(map, "Ground_%d" % count, instance.mesh, false)
			shown.transform = frame()
			for surface in instance.mesh.get_surface_count():
				shown.set_surface_override_material(surface, _derive(instance.get_active_material(surface)))
			count += 1
	return count

## An architect's model's ground: the height field in contour steps (`contour` world metres, as sheets of card cut
## and stacked), pale birch with a little colour from the ground's own masks (moss, soil, the paths), each step's
## riser a face of its own.
const MODEL_BIRCH := Color(0.88, 0.855, 0.79)
const MODEL_MOSS := Color(0.70, 0.75, 0.60)
const MODEL_SOIL := Color(0.84, 0.80, 0.70)
const MODEL_PATH := Color(0.94, 0.92, 0.87)

static func _white_ground(field: Terrain.Field) -> ArrayMesh:
	var step := 0.75
	var contour: float = opt("contour", 1.0)
	var columns := ceili(AREA.size.x / step)
	var rows := ceili(AREA.size.y / step)
	var levels := PackedFloat32Array()
	var tints := PackedColorArray()
	levels.resize(columns * rows)
	tints.resize(columns * rows)
	for j in rows:
		for i in columns:
			var x := AREA.position.x + (i + 0.5) * step
			var z := AREA.position.y + (j + 0.5) * step
			var h := maxf(field.sample(x, z), DEPTH)
			levels[j * columns + i] = floorf(h / contour) * contour
			var fi := int((x - Terrain.AREA.position.x) / Terrain.STEP)
			var fj := int((z - Terrain.AREA.position.y) / Terrain.STEP)
			var mask: Color = field.masks[field.index(fi, fj)] if field.masks.size() > 0 else Color(0, 0, 0, 0)
			var tint := MODEL_BIRCH.lerp(MODEL_MOSS, clampf(mask.r * 0.7, 0.0, 0.55))
			tint = tint.lerp(MODEL_SOIL, clampf(mask.g * 0.5, 0.0, 0.4))
			tint = tint.lerp(MODEL_PATH, clampf(mask.b, 0.0, 0.8))
			if h < 0.0:
				tint = tint.lerp(Color(0.80, 0.80, 0.76), 0.5)
			tints[j * columns + i] = tint
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for j in rows:
		for i in columns:
			var k := j * columns + i
			var level := levels[k]
			var tint := tints[k]
			var x0 := AREA.position.x + i * step
			var z0 := AREA.position.y + j * step
			var x1 := minf(x0 + step, AREA.end.x)
			var z1 := minf(z0 + step, AREA.end.y)
			_quad(st, Vector3(x0, level, z0), Vector3(x1, level, z0), Vector3(x1, level, z1), Vector3(x0, level, z1), Vector3.UP, tint)
			# Risers to the lower neighbours east and south (the higher cell draws each shared edge).
			if i + 1 < columns and levels[k + 1] < level:
				var low := levels[k + 1]
				_quad(st, Vector3(x1, level, z0), Vector3(x1, level, z1), Vector3(x1, low, z1), Vector3(x1, low, z0), Vector3.RIGHT, tint.darkened(0.08))
			elif i + 1 < columns and levels[k + 1] > level:
				var high := levels[k + 1]
				_quad(st, Vector3(x1, high, z1), Vector3(x1, high, z0), Vector3(x1, level, z0), Vector3(x1, level, z1), Vector3.LEFT, tints[k + 1].darkened(0.08))
			if j + 1 < rows and levels[k + columns] < level:
				var low := levels[k + columns]
				_quad(st, Vector3(x1, level, z1), Vector3(x0, level, z1), Vector3(x0, low, z1), Vector3(x1, low, z1), Vector3.BACK, tint.darkened(0.08))
			elif j + 1 < rows and levels[k + columns] > level:
				var high := levels[k + columns]
				_quad(st, Vector3(x0, high, z1), Vector3(x1, high, z1), Vector3(x1, level, z1), Vector3(x0, level, z1), Vector3.FORWARD, tints[k + columns].darkened(0.08))
	var mesh := st.commit()
	var material := StandardMaterial3D.new()
	material.resource_name = "map_model_ground"
	material.vertex_color_use_as_albedo = true
	material.vertex_color_is_srgb = true
	material.roughness = 0.78
	mesh.surface_set_material(0, material)
	return mesh

## A quad of the world (a, b, c, d counter-clockwise seen from the side `normal` points to), in the table's frame.
static func _quad(st: SurfaceTool, a: Vector3, b: Vector3, c: Vector3, d: Vector3, normal: Vector3, tint: Color) -> void:
	var n := (frame().basis * normal).normalized()
	var points := [a, b, c, d]
	var drawn := (b - a).cross(c - a)
	var order := [0, 1, 2, 0, 2, 3] if drawn.dot(normal) < 0.0 else [0, 2, 1, 0, 3, 2]
	for index: int in order:
		st.set_normal(n)
		st.set_color(tint)
		st.set_uv(Vector2(0, 0))
		st.add_vertex(to_table(points[index]))

static func _rock(material: Material) -> bool:
	return material is ShaderMaterial and (material as ShaderMaterial).shader != null \
		and ROCK_SHADERS.has((material as ShaderMaterial).shader.resource_path)

## The table's edge: from the ground's edge down to the base, in sheets of birch ply SECTION_LAYER thick with a dark glue
## line between, as a site model is built up and cut (the sheets a texture of their own, so each step along the edge is
## one face). Sampled finely along the edge so it meets the ground's own cut.
## The cut through the world's ground round `rect`'s edge: a wall from the model's base up to the ground, in world
## units (its instance takes the map's frame), on the sides listed (0 north, 1 east, 2 south, 3 west), the ground no
## higher than `top`. Inset a little so the rock shader's cut at the edge keeps it.
static func _section(field: Terrain.Field, rect: Rect2, sides: Array, top := 1000.0) -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var step := 0.5
	var inset := rect.grow(-0.08)
	var corners := [inset.position, Vector2(inset.end.x, inset.position.y), inset.end, Vector2(inset.position.x, inset.end.y)]
	var along := 0.0
	for side in 4:
		if not sides.has(side):
			continue
		var a: Vector2 = corners[side]
		var b: Vector2 = corners[(side + 1) % 4]
		var steps := ceili(a.distance_to(b) / step)
		for k in steps:
			var p := a.lerp(b, float(k) / steps)
			var q := a.lerp(b, float(k + 1) / steps)
			var hp := minf(maxf(field.sample(p.x, p.y), DEPTH) + 0.04, top)
			var hq := minf(maxf(field.sample(q.x, q.y), DEPTH) + 0.04, top)
			var length := p.distance_to(q)
			# Outward (the sides run round the area counter-clockwise seen from above).
			var normal := Vector3.UP.cross(Vector3(q.x - p.x, 0.0, q.y - p.y)).normalized()
			var pa := Vector3(p.x, DEPTH, p.y)
			var pb := Vector3(p.x, hp, p.y)
			var qa := Vector3(q.x, DEPTH, q.y)
			var qb := Vector3(q.x, hq, q.y)
			var uv := {pa: Vector2(along, 0.0), pb: Vector2(along, (hp - DEPTH) / (2.0 * SECTION_LAYER)),
				qa: Vector2(along + length, 0.0), qb: Vector2(along + length, (hq - DEPTH) / (2.0 * SECTION_LAYER))}
			# Wound so the faces look outward (seen from inside they vanish, and the far faces showed through as a dark box).
			var order := [pa, pb, qb, pa, qb, qa]
			if (pb - pa).cross(qb - pa).dot(normal) < 0.0:
				order = [pa, qb, pb, pa, qa, qb]
			for v: Vector3 in order:
				st.set_normal(normal)
				st.set_uv(Vector2(uv[v].x / 40.0, -uv[v].y))
				st.add_vertex(v)
			along += length
	var mesh := st.commit()
	var material := StandardMaterial3D.new()
	material.resource_name = "map_section"
	if opt("trees", "forms") == "impostor":
		# The aerial style: the cut through the world's ground is a plain dark earth, as a section is hatched solid.
		material.albedo_color = Color(0.5, 0.48, 0.45)
	else:
		material.albedo_texture = sheets()
	material.roughness = 0.85
	mesh.surface_set_material(0, material)
	return mesh

## Two sheets of birch ply and the glue line over each, as a texture that repeats up the cut (v: two sheets).
static func sheets() -> ImageTexture:
	var rows := 64
	var image := Image.create(4, rows, false, Image.FORMAT_RGB8)
	var glue := int(round(rows * GLUE_LINE / (2.0 * SECTION_LAYER)))
	for row in rows:
		var sheet := 0 if row < rows / 2 else 1
		var within := row % (rows / 2)
		var colour: Color = GLUE if within >= rows / 2 - glue else SECTION[sheet]
		for column in 4:
			image.set_pixel(column, rows - 1 - row, colour)
	image.generate_mipmaps()
	return ImageTexture.create_from_image(image)

## The sea: a sheet at sea level over the water, glossy, its colour from the depth under it: clear and green-grey over
## the rock in the shallows, so the shore's ledges show through, darkening to the fjord's blue-black where it is deep.
static func _sea(field: Terrain.Field) -> ArrayMesh:
	var step := 0.75
	var columns := ceili(AREA.size.x / step) + 1
	var rows := ceili(AREA.size.y / step) + 1
	var depths := PackedFloat32Array()
	depths.resize(columns * rows)
	for j in rows:
		for i in columns:
			var x := minf(AREA.position.x + i * step, AREA.end.x)
			var z := minf(AREA.position.y + j * step, AREA.end.y)
			depths[j * columns + i] = -field.sample(x, z)
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for j in rows - 1:
		for i in columns - 1:
			var ids := [j * columns + i, j * columns + i + 1, (j + 1) * columns + i + 1, (j + 1) * columns + i]
			var wet := false
			for id: int in ids:
				wet = wet or depths[id] > -0.6
			if not wet:
				continue
			for three: Array in [[0, 1, 2], [0, 2, 3]]:
				var points := []
				for k: int in three:
					var id: int = ids[k]
					points.append([Vector2(minf(AREA.position.x + (id % columns) * step, AREA.end.x),
						minf(AREA.position.y + (id / columns) * step, AREA.end.y)), id])
				# Up: drawn clockwise seen from above.
				var a: Vector2 = points[0][0]
				var b: Vector2 = points[1][0]
				var c: Vector2 = points[2][0]
				if Vector3(b.x - a.x, 0, b.y - a.y).cross(Vector3(c.x - a.x, 0, c.y - a.y)).y > 0.0:
					points = [points[0], points[2], points[1]]
				for point: Array in points:
					var at: Vector2 = point[0]
					st.set_normal(Vector3.UP)
					st.set_color(_water(depths[point[1]]))
					st.set_uv(at / 9.0)
					st.add_vertex(to_table(Vector3(at.x, 0.0, at.y)))
	var mesh := st.commit()
	var water := StandardMaterial3D.new()
	water.resource_name = "map_sea"
	water.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	water.vertex_color_use_as_albedo = true
	water.vertex_color_is_srgb = true
	water.roughness = 0.38
	water.metallic_specular = 0.35
	if opt("sea", "gloss") == "acrylic":
		# A model's water: a frosted pale sheet, the shallows showing through a little.
		water.roughness = 0.32
		water.metallic_specular = 0.4
		mesh.surface_set_material(0, water)
		return mesh
	# A faint swell in its gloss, so it reads as water rather than glass.
	var ripples := NoiseTexture2D.new()
	ripples.width = 256
	ripples.height = 256
	ripples.seamless = true
	ripples.as_normal_map = true
	ripples.bump_strength = 3.0
	var noise := FastNoiseLite.new()
	noise.frequency = 0.02
	noise.fractal_octaves = 3
	ripples.noise = noise
	water.normal_enabled = true
	water.normal_texture = ripples
	water.normal_scale = 0.18
	mesh.surface_set_material(0, water)
	return mesh

## The water's colour over `depth` metres (sRGB, its alpha how much of the bed it hides).
static func _water(depth: float) -> Color:
	var shallow := Color(0.27, 0.36, 0.33, 0.3)
	var middle := Color(0.07, 0.15, 0.16, 0.78)
	var deep := Color(0.03, 0.06, 0.075, 0.95)
	if opt("sea", "gloss") == "teal":
		# As the sea reads from the air: green over the shallows' pale rock, blue-black where it is deep.
		shallow = Color(0.2, 0.36, 0.35, 0.58)
		middle = Color(0.06, 0.17, 0.19, 0.88)
		deep = Color(0.025, 0.07, 0.09, 0.97)
	if opt("sea", "gloss") == "acrylic":
		shallow = Color(0.72, 0.78, 0.79, 0.55)
		middle = Color(0.56, 0.65, 0.68, 0.88)
		deep = Color(0.47, 0.56, 0.61, 0.96)
	if depth < 2.0:
		return shallow.lerp(middle, smoothstep(-0.2, 2.0, depth))
	return middle.lerp(deep, smoothstep(2.0, 7.0, depth))

static func _instance(map: Node3D, label: String, mesh: Mesh, shadows: bool) -> MeshInstance3D:
	var shown := MeshInstance3D.new()
	shown.name = label
	shown.mesh = mesh
	shown.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON if shadows else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	shown.layers = MAP_LAYER
	shown.visibility_range_end = SEEN_WITHIN
	shown.visibility_range_end_margin = 4.0
	shown.visibility_range_fade_mode = GeometryInstance3D.VISIBILITY_RANGE_FADE_SELF
	map.add_child(shown)
	return shown

## `node`'s frame in the world (the scene is not in a tree while it bakes).
static func _frame(node: Node, root: Node) -> Transform3D:
	var frame := Transform3D.IDENTITY
	var at := node
	while at != null and at != root:
		if at is Node3D:
			frame = (at as Node3D).transform * frame
		at = at.get_parent()
	return frame

static func _shown(node: Node, root: Node) -> bool:
	var at := node
	while at != null and at != root:
		if at is Node3D and not (at as Node3D).visible:
			return false
		at = at.get_parent()
	return true

## Every mesh under `node`, in the table's frame: its glass into `windows` (left out without), its lanterns' glowing
## glass into `lanterns`, the rock the ground already draws left out, the rest into `built` in the map's own copy of its
## material. The buildings' triangles also raise the roofs' grid (when given). `all` takes even what is hidden (a grant
## piece is hidden in the bake until the world shows it).
static func _take(node: Node, world: Node3D, built: Built, windows: Built, lanterns: Built, roofs: PackedFloat32Array, all := false, area := Rect2(), rocks_too := false) -> void:
	var table := frame()
	if area == Rect2():
		area = AREA
	var white: bool = opt("buildings", "real") == "white"
	for instance: MeshInstance3D in node.find_children("*", "MeshInstance3D", true, false):
		if instance.mesh == null or SKIPPED.has(String(instance.name)):
			continue
		if not all and not _shown(instance, node):
			continue
		var placed := _frame(instance, world)
		var box := placed * instance.mesh.get_aabb()
		if not Rect2(box.position.x, box.position.z, box.size.x, box.size.z).intersects(area):
			continue
		for surface in instance.mesh.get_surface_count():
			if instance.mesh.surface_get_primitive_type(surface) != Mesh.PRIMITIVE_TRIANGLES:
				continue
			var material := instance.get_active_material(surface)
			var label := material.resource_name if material else ""
			if SKIPPED_MATERIALS.has(label) or (_rock(material) and not rocks_too):
				continue
			if label.contains("glass") or (material is ShaderMaterial and String(material.shader.resource_path).contains("glass")):
				if windows:
					windows.add(instance.mesh, surface, table * placed, _frost() if white else _glass(), area, placed)
				continue
			if material is BaseMaterial3D and (material as BaseMaterial3D).emission_enabled and not white:
				lanterns.add(instance.mesh, surface, table * placed, _lantern(material as BaseMaterial3D), area, placed)
				continue
			built.add(instance.mesh, surface, table * placed, _white() if white else _derive(material), area, placed)
			if not roofs.is_empty():
				_raise(roofs, instance.mesh, surface, placed)

static var _white_material: StandardMaterial3D
static var _frost_material: StandardMaterial3D

## An architect's model's card: matte white, a touch warm.
static func _white() -> StandardMaterial3D:
	if _white_material == null:
		_white_material = StandardMaterial3D.new()
		_white_material.resource_name = "map_white"
		_white_material.albedo_color = Color(0.93, 0.92, 0.89)
		_white_material.roughness = 0.72
	return _white_material

## Its glazing: frosted acrylic.
static func _frost() -> StandardMaterial3D:
	if _frost_material == null:
		_frost_material = StandardMaterial3D.new()
		_frost_material.resource_name = "map_frost"
		_frost_material.albedo_color = Color(0.78, 0.84, 0.86, 0.6)
		_frost_material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		_frost_material.roughness = 0.3
		_frost_material.cull_mode = BaseMaterial3D.CULL_DISABLED
	return _frost_material

## The roofs' grid: each cell the highest any of the surface's triangles reaches over it.
static func _raise(roofs: PackedFloat32Array, mesh: Mesh, surface: int, placed: Transform3D) -> void:
	var arrays := mesh.surface_get_arrays(surface)
	var vertices: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	var indices = arrays[Mesh.ARRAY_INDEX]
	if indices == null or indices.size() == 0:
		indices = PackedInt32Array(range(vertices.size()))
	var columns := ceili(AREA.size.x / ROOF_CELL)
	var rows := ceili(AREA.size.y / ROOF_CELL)
	for t in range(0, indices.size() - 2, 3):
		var a: Vector3 = placed * vertices[indices[t]]
		var b: Vector3 = placed * vertices[indices[t + 1]]
		var c: Vector3 = placed * vertices[indices[t + 2]]
		var top := maxf(a.y, maxf(b.y, c.y))
		var i0 := maxi(floori((minf(a.x, minf(b.x, c.x)) - AREA.position.x) / ROOF_CELL), 0)
		var i1 := mini(floori((maxf(a.x, maxf(b.x, c.x)) - AREA.position.x) / ROOF_CELL), columns - 1)
		var j0 := maxi(floori((minf(a.z, minf(b.z, c.z)) - AREA.position.y) / ROOF_CELL), 0)
		var j1 := mini(floori((maxf(a.z, maxf(b.z, c.z)) - AREA.position.y) / ROOF_CELL), rows - 1)
		for j in range(j0, j1 + 1):
			for i in range(i0, i1 + 1):
				var k := j * columns + i
				if top > roofs[k]:
					roofs[k] = top

## The map's copy of a material. The world's rock: the same material made the map's (on_map). A material that projects
## its photograph in world space, or a shader of the world's own: a plain material with that photograph mapped on the
## mesh at the same size (the model is small, so a world projection would be forty times too large), its colour and
## roughness. Anything else as it is.
static func _derive(material: Material, area := Rect2(), heights := Vector2(DEPTH, 1000.0)) -> Material:
	if material == null:
		return null
	if area == Rect2():
		area = AREA
	var key := "%d|%s|%s" % [material.get_instance_id(), area, heights]
	if _derived.has(key):
		return _derived[key]
	var made: Material = material
	if _rock(material):
		var rock := material.duplicate() as ShaderMaterial
		rock.set_shader_parameter("on_map", true)
		rock.set_shader_parameter("map_area", Vector4(area.position.x, area.position.y, area.end.x, area.end.y))
		rock.set_shader_parameter("map_heights", heights)
		rock.set_shader_parameter("map_scale", SCALE)
		made = rock
	elif material is ShaderMaterial:
		made = _plain(material as ShaderMaterial)
	elif material is BaseMaterial3D and (material as BaseMaterial3D).uv1_triplanar and (material as BaseMaterial3D).uv1_world_triplanar:
		var own := material.duplicate() as BaseMaterial3D
		own.uv1_world_triplanar = false
		own.uv1_scale = own.uv1_scale / SCALE
		made = own
	_derived[key] = made
	return made

## A shader of the world's (the wet decking, the concrete, the falls) as a plain material on the model: its photograph,
## normal map, tint, roughness and scale; the falls as white water.
static func _plain(source: ShaderMaterial) -> StandardMaterial3D:
	var made := StandardMaterial3D.new()
	made.resource_name = "map_" + source.resource_name
	var path := source.shader.resource_path if source.shader else ""
	if path.contains("falls") or path.contains("churn"):
		# Its streaks hanging down the fall (UV: x across the strand, y metres below the lip).
		made.albedo_color = Color(0.92, 0.95, 0.97, 0.6)
		var streaks = source.get_shader_parameter("streaks")
		if streaks is Texture2D:
			made.albedo_texture = streaks
			made.uv1_scale = Vector3(3.4, 0.03, 1.0)
		made.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		made.roughness = 0.3
		made.cull_mode = BaseMaterial3D.CULL_DISABLED
		return made
	var albedo = source.get_shader_parameter("albedo_texture")
	if albedo is Texture2D:
		made.albedo_texture = albedo
	var tint = source.get_shader_parameter("albedo_tint")
	made.albedo_color = Color(tint.r, tint.g, tint.b) if tint is Color else Color.WHITE
	if path.contains("concrete"):
		var lift = source.get_shader_parameter("lift")
		made.albedo_color = made.albedo_color * (float(lift) if lift != null else 1.0)
	var normal = source.get_shader_parameter("normal_texture")
	if normal is Texture2D:
		made.normal_enabled = true
		made.normal_texture = normal
	var rough = source.get_shader_parameter("roughness")
	made.roughness = float(rough) if rough != null else 0.85
	var arm = source.get_shader_parameter("arm_texture")
	if arm is Texture2D:
		made.roughness_texture = arm
		made.roughness_texture_channel = BaseMaterial3D.TEXTURE_CHANNEL_GREEN
	var metal = source.get_shader_parameter("metallic")
	made.metallic = float(metal) if metal != null else 0.0
	var scale = source.get_shader_parameter("uv_scale")
	var uv := Vector3(scale) if scale is Vector3 else Vector3.ONE
	if source.get_shader_parameter("triplanar") == true:
		made.uv1_triplanar = true
		made.uv1_scale = uv / SCALE
	else:
		made.uv1_scale = uv
	return made

static var _glass_material: StandardMaterial3D
static var _lanterns := {}

## The glazing on the model: dark, glossy, a little clear.
static func _glass() -> StandardMaterial3D:
	if _glass_material == null:
		_glass_material = StandardMaterial3D.new()
		_glass_material.resource_name = "map_glass"
		_glass_material.albedo_color = GLASS
		_glass_material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		_glass_material.roughness = 0.04
		_glass_material.metallic_specular = 1.0
		_glass_material.cull_mode = BaseMaterial3D.CULL_DISABLED
	return _glass_material

## A lantern's glass on the model: its own glow (the world's lanterns are lit by the light, not by any record).
static func _lantern(source: BaseMaterial3D) -> StandardMaterial3D:
	var key := source.get_instance_id()
	if not _lanterns.has(key):
		var made := StandardMaterial3D.new()
		made.resource_name = "map_lantern"
		made.albedo_color = source.albedo_color
		made.emission_enabled = true
		made.emission = source.emission if source.emission.get_luminance() > 0.01 else LANTERN
		made.emission_energy_multiplier = clampf(source.emission_energy_multiplier, 0.5, 3.0)
		_lanterns[key] = made
	return _lanterns[key]

## The trees as a model maker's, at their true size: a spruce a dark spire in tiers on a short trunk, a pine its broad
## flat crown in clumps high on a bare trunk, a young pine a stack of clumps, a birch a paler narrow crown on a white
## trunk, a dead snag a grey stick; each a little darker, lighter, greener or bluer than the next. From the flora's
## placements (Flora's `instances`: each a transform's three rows and the shader's data).
## The forest's own impostors as cards on the map (shaders/nordic_map_impostor.gdshader): one quad per tree whose
## corners carry the tree's middle, yaw, scale and colour variation; a surface per variant with that variant's atlas.
const IMPOSTORS := "res://assets/nordic/flora/impostors/"
const MAP_IMPOSTOR_SHADER := "res://shaders/nordic_map_impostor.gdshader"

static func _tree_cards(world: Node3D, area: Rect2, top := INF) -> ArrayMesh:
	var flora := world.get_node_or_null("Flora")
	var script: GDScript = load("res://scripts/nordic/flora.gd")
	if flora == null or not flora.has_meta("instances") or not FileAccess.file_exists(IMPOSTORS + "impostors.json"):
		return null
	var meta: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(IMPOSTORS + "impostors.json"))
	var instances: Dictionary = flora.get_meta("instances")
	var stride: int = script.INSTANCE_FLOATS
	var mesh := ArrayMesh.new()
	var table := frame()
	var turn := table.basis.get_euler().y
	for variant: String in instances:
		if not script.TREES.has(variant) or not meta.has(variant) or not ResourceLoader.exists(IMPOSTORS + variant + "_albedo.png"):
			continue
		var spec: Dictionary = meta[variant]
		var centre := Vector3(spec["centre"][0], spec["centre"][1], spec["centre"][2])
		var floats: PackedFloat32Array = instances[variant]
		var st := SurfaceTool.new()
		st.begin(Mesh.PRIMITIVE_TRIANGLES)
		st.set_custom_format(0, SurfaceTool.CUSTOM_RGBA_FLOAT)
		st.set_custom_format(1, SurfaceTool.CUSTOM_RGBA_FLOAT)
		var count := 0
		for start in range(0, floats.size(), stride):
			var foot := Vector3(floats[start + 3], floats[start + 7], floats[start + 11])
			if not area.grow(-0.5).has_point(Vector2(foot.x, foot.z)) or foot.y > top:
				continue
			var axis := Vector3(floats[start], floats[start + 4], floats[start + 8])
			var size := axis.length()
			var yaw := atan2(-axis.z, axis.x)
			var middle := to_table(foot + Basis(Vector3.UP, yaw) * (centre * size))
			var variation: float = floats[start + 12] if start + 12 < floats.size() else 0.5
			for corner: Vector2 in [Vector2(0, 0), Vector2(1, 0), Vector2(1, 1), Vector2(0, 0), Vector2(1, 1), Vector2(0, 1)]:
				st.set_normal(Vector3.UP)
				st.set_uv(corner)
				st.set_custom(0, Color(middle.x, middle.y, middle.z, yaw + turn))
				st.set_custom(1, Color(size * SCALE, variation, 0.0, 0.0))
				st.add_vertex(middle)
			count += 1
		if count == 0:
			continue
		st.commit(mesh)
		var material := ShaderMaterial.new()
		material.shader = load(MAP_IMPOSTOR_SHADER)
		material.set_shader_parameter("albedo_atlas", load(IMPOSTORS + variant + "_albedo.png"))
		if ResourceLoader.exists(IMPOSTORS + variant + "_normal.png"):
			material.set_shader_parameter("normal_atlas", load(IMPOSTORS + variant + "_normal.png"))
		material.set_shader_parameter("frames", float(spec.get("frames", 8)))
		material.set_shader_parameter("diameter", float(spec["diameter"]))
		material.resource_name = "map_impostor_" + variant
		mesh.surface_set_material(mesh.get_surface_count() - 1, material)
	return mesh if mesh.get_surface_count() > 0 else null

## A model maker's trees (`model`: a white model's, pale sponge on sticks).
const MODEL_SPONGE := Color(0.70, 0.74, 0.58)
const MODEL_SPONGE_DARK := Color(0.56, 0.62, 0.48)
const MODEL_STICK := Color(0.72, 0.68, 0.6)

static func _trees(world: Node3D, area: Rect2, model := false) -> ArrayMesh:
	var flora := world.get_node_or_null("Flora")
	var script: GDScript = load("res://scripts/nordic/flora.gd")
	if flora == null or not flora.has_meta("instances"):
		return null
	var instances: Dictionary = flora.get_meta("instances")
	var forms := Forms.new(frame())
	var stride: int = script.INSTANCE_FLOATS
	for variant: String in instances:
		if not script.TREES.has(variant):
			continue
		var spec: Dictionary = script.TREES[variant]
		var floats: PackedFloat32Array = instances[variant]
		for start in range(0, floats.size(), stride):
			var foot := Vector3(floats[start + 3], floats[start + 7], floats[start + 11])
			if not area.grow(-0.5).has_point(Vector2(foot.x, foot.z)):
				continue
			# The basis' first column: its length is the tree's scale.
			var size := Vector3(floats[start], floats[start + 4], floats[start + 8]).length()
			var tall: float = spec["height"] * size
			var crown: float = spec["crown"] * size
			var trunk := maxf(float(spec["trunk"]) * size, 0.1)
			var seed := absi(int(foot.x * 13.0 + foot.z * 7.0))
			var rng := RandomNumberGenerator.new()
			rng.seed = seed
			if model:
				# A sponge ball (a pine, a birch) or a cone (a spruce) on a stick, a little larger or smaller, paler or
				# greyer than the next; the snag a bare stick.
				# Sparse and small, as a model maker's sponge is: a crown about half the tree's real spread, on a thin
				# stick, a few bunched at the top of a pine.
				var shade := MODEL_SPONGE.lerp(MODEL_SPONGE_DARK, rng.randf()).lightened(rng.randf_range(-0.04, 0.06))
				var stick := maxf(trunk * 0.5, 0.08)
				if variant == "snag":
					forms.cone(foot, foot + Vector3(0, tall * 0.8, 0), stick, stick * 0.5, 4, MODEL_STICK, seed)
				elif variant.begins_with("spruce"):
					forms.cone(foot, foot + Vector3(0, tall * 0.15, 0), stick, stick * 0.8, 4, MODEL_STICK, seed)
					forms.cone(foot + Vector3(0, tall * 0.12, 0), foot + Vector3(0, tall * 0.92, 0), crown * 0.5, 0.0, 7, shade.darkened(0.06), seed)
				elif variant.begins_with("birch"):
					var r := crown * 0.45
					forms.cone(foot, foot + Vector3(0, tall * 0.7, 0), stick, stick * 0.6, 4, MODEL_STICK, seed)
					forms.blob(foot + Vector3(0, tall * 0.68, 0), Vector3(r, r * 1.2, r), shade.lightened(0.05), seed)
				else:
					var high := tall * 0.62
					forms.cone(foot, foot + Vector3(0, high, 0), stick, stick * 0.6, 4, MODEL_STICK, seed)
					var tufts := 1 if tall < 6.0 else 3
					for k in tufts:
						var r := crown * (0.42 if tufts == 1 else rng.randf_range(0.26, 0.36))
						var turn := rng.randf() * TAU
						var out := 0.0 if tufts == 1 else crown * rng.randf_range(0.15, 0.4)
						forms.blob(foot + Vector3(cos(turn) * out, high + rng.randf_range(0.0, tall * 0.12), sin(turn) * out), Vector3(r, r * 0.6, r), shade.darkened(0.03 * k), seed + k * 31)
				continue
			var colour := _tree_colour(SPRUCE if variant.begins_with("spruce") else (BIRCH if variant.begins_with("birch") else PINE), rng)
			if variant == "snag":
				forms.cone(foot, foot + Vector3(0, tall, 0), trunk * 1.3, trunk * 0.3, 4, SNAG.lightened(rng.randf_range(-0.1, 0.1)), seed)
			elif variant.begins_with("spruce"):
				forms.cone(foot, foot + Vector3(0, tall * 0.2, 0), trunk, trunk * 0.8, 4, BARK, seed)
				var tiers := 3 if tall > 6.0 else 2
				var width := crown * rng.randf_range(0.7, 0.85)
				for k in tiers:
					var low := tall * (0.08 + 0.55 * float(k) / tiers)
					var high := tall * (0.5 + 0.5 * float(k + 1) / tiers) if k < tiers - 1 else tall
					forms.cone(foot + Vector3(0, low, 0), foot + Vector3(0, high, 0), width * (1.0 - 0.32 * float(k) / tiers), 0.0, 8,
						colour.darkened(0.05 * (tiers - 1 - k)), seed + k)
			elif variant.begins_with("birch"):
				forms.cone(foot, foot + Vector3(0, tall * 0.7, 0), trunk, trunk * 0.5, 5, BIRCH_BARK, seed)
				for k in 3:
					var turn := rng.randf() * TAU
					var out := crown * (0.0 if k == 0 else rng.randf_range(0.25, 0.4))
					var r := crown * rng.randf_range(0.5, 0.62)
					var height := tall * (0.72 if k == 0 else rng.randf_range(0.55, 0.8))
					forms.blob(foot + Vector3(cos(turn) * out, height, sin(turn) * out), Vector3(r, r * 1.15, r), colour.darkened(0.04 * k), seed + k * 31)
			else:
				# A pine: a bare trunk, the crown high up, a few broad flat clumps round the top (the old and broad
				# ones an umbrella, a young one stacked, a wind-bent or mound one low and wide).
				var young := variant == "pine_young"
				var low := 0.42
				if variant == "pine_mound" or variant == "pine_bent":
					low = 0.12
				elif young:
					low = 0.25
				forms.cone(foot, foot + Vector3(0, tall * (low + 0.3), 0), trunk * 0.6, trunk * 0.35, 5, BARK, seed)
				# The crown: a dense core and many smaller tufts round and over it, a little ragged.
				var clumps := 5 if young or variant == "pine_mound" else rng.randi_range(8, 11)
				var core := tall * lerpf(low, 1.0, 0.62)
				forms.blob(foot + Vector3(0, core, 0), Vector3(crown * 0.62, tall * (1.0 - low) * 0.32, crown * 0.6), colour.darkened(0.1), seed)
				for k in clumps:
					var turn := rng.randf() * TAU
					var along := rng.randf()
					var out := crown * lerpf(0.25, 0.75, sqrt(rng.randf()))
					var r := crown * rng.randf_range(0.28, 0.4)
					var height := tall * lerpf(low + 0.1, 0.96, along)
					if young:
						out *= 0.5
						r *= 1.0 - 0.35 * along
					var flat := rng.randf_range(0.55, 0.75)
					forms.blob(foot + Vector3(cos(turn) * out, height - r * flat * 0.4, sin(turn) * out), Vector3(r, r * flat, r * rng.randf_range(0.8, 1.15)),
						colour.lightened(0.05 * along), seed + k * 31)
	return forms.mesh(not model)

## A tree's own shade of its kind's colour: a little darker or lighter, a little bluer or yellower.
static func _tree_colour(base: Color, rng: RandomNumberGenerator) -> Color:
	var value := rng.randf_range(-0.14, 0.1)
	var made := base.lightened(value) if value > 0.0 else base.darkened(-value)
	var hue := rng.randf_range(-0.025, 0.025)
	return Color.from_hsv(fposmod(made.h + hue, 1.0), clampf(made.s * rng.randf_range(0.85, 1.15), 0.0, 1.0), made.v)

## Simple solid forms in the world's frame, smooth-shaded, put into the table's: the trees.
class Forms:
	extends RefCounted
	var st := SurfaceTool.new()
	var count := 0
	var table := Transform3D()

	func _init(world_to_table: Transform3D) -> void:
		st.begin(Mesh.PRIMITIVE_TRIANGLES)
		table = world_to_table

	## A vertex: its colour mottled a little where it is (the foliage's light and dark tufts), in the table's frame.
	func vertex(at: Vector3, normal: Vector3, colour: Color) -> void:
		var mottle := 0.8 + 0.35 * fposmod(sin(at.x * 12.9898 + at.y * 78.233 + at.z * 37.719) * 43758.5453, 1.0)
		st.set_normal((table.basis * normal).normalized())
		st.set_color(Color(colour.r * mottle, colour.g * mottle, colour.b * mottle))
		st.add_vertex(table * at)

	## A triangle facing the way its normals do (Godot draws the clockwise side).
	func tri(a: Vector3, b: Vector3, c: Vector3, na: Vector3, nb: Vector3, nc: Vector3, colour: Color) -> void:
		var area := (b - a).cross(c - a)
		if area.length_squared() < 1e-10:
			return  # a pole's collapsed corner
		if area.dot(na + nb + nc) > 0.0:
			vertex(a, na, colour)
			vertex(c, nc, colour)
			vertex(b, nb, colour)
		else:
			vertex(a, na, colour)
			vertex(b, nb, colour)
			vertex(c, nc, colour)

	## A cone (or a frustum) from `base` to `top`, `sides` sided, turned by a seed; smooth sides, an open bottom.
	func cone(base: Vector3, top: Vector3, radius: float, top_radius: float, sides: int, colour: Color, seed: int) -> void:
		var turn := float(seed % 97) * 0.37
		var height := top.y - base.y
		var lean := radius - top_radius
		for k in sides:
			var a0 := turn + TAU * k / sides
			var a1 := turn + TAU * (k + 1) / sides
			var r0 := Vector3(cos(a0), 0, sin(a0))
			var r1 := Vector3(cos(a1), 0, sin(a1))
			var n0 := (r0 * height + Vector3(0, lean, 0)).normalized()
			var n1 := (r1 * height + Vector3(0, lean, 0)).normalized()
			var shade := colour.darkened(0.06 * (0.5 + 0.5 * sin(a0 * 1.7 + seed)))
			if top_radius <= 0.0:
				tri(base + r0 * radius, top, base + r1 * radius, n0, (n0 + n1).normalized(), n1, shade)
			else:
				tri(base + r0 * radius, top + r0 * top_radius, base + r1 * radius, n0, n0, n1, shade)
				tri(base + r1 * radius, top + r0 * top_radius, top + r1 * top_radius, n1, n0, n1, shade)
			count += 1

	## A rounded clump: a low-poly ellipsoid of `radii` about `centre` (three rings of seven and the poles).
	func blob(centre: Vector3, radii: Vector3, colour: Color, seed: int) -> void:
		var turn := float(seed % 89) * 0.41
		var rings := [-PI / 2, -0.3, 0.5, PI / 2]
		var sides := 6
		for r in rings.size() - 1:
			for k in sides:
				var corners := []
				for c: Array in [[r, k], [r + 1, k], [r, k + 1], [r + 1, k + 1]]:
					var lat: float = rings[c[0]]
					var lon: float = turn + TAU * c[1] / sides + c[0] * 0.4
					var unit := Vector3(cos(lat) * cos(lon), sin(lat), cos(lat) * sin(lon))
					corners.append([centre + unit * radii, (unit / radii).normalized()])
				var shade := colour.lightened(0.07 * float(r) - 0.08)
				for three: Array in [[0, 1, 2], [2, 1, 3]]:
					var a: Array = corners[three[0]]
					var b: Array = corners[three[1]]
					var c: Array = corners[three[2]]
					tri(a[0], b[0], c[0], a[1], b[1], c[1], shade)
				count += 2

	func mesh(flocked := true) -> ArrayMesh:
		if count == 0:
			return null
		var made := st.commit()
		var material := StandardMaterial3D.new()
		material.resource_name = "map_trees"
		material.vertex_color_use_as_albedo = true
		material.vertex_color_is_srgb = true
		material.roughness = 0.95
		if not flocked:
			material.roughness = 0.85
			made.surface_set_material(0, material)
			return made
		# Flocked, as a model maker's foliage is: a fine light-and-dark grain over each crown, and its relief.
		var flock := FastNoiseLite.new()
		flock.noise_type = FastNoiseLite.TYPE_CELLULAR
		flock.frequency = 0.09
		var grain := NoiseTexture2D.new()
		grain.width = 256
		grain.height = 256
		grain.seamless = true
		grain.noise = flock
		grain.color_ramp = Gradient.new()
		grain.color_ramp.set_color(0, Color(0.45, 0.45, 0.45))
		grain.color_ramp.set_color(1, Color(1.0, 1.0, 1.0))
		var bumps := NoiseTexture2D.new()
		bumps.width = 256
		bumps.height = 256
		bumps.seamless = true
		bumps.as_normal_map = true
		bumps.bump_strength = 6.0
		bumps.noise = flock
		material.albedo_texture = grain
		material.normal_enabled = true
		material.normal_texture = bumps
		material.normal_scale = 0.8
		material.uv1_triplanar = true
		material.uv1_scale = Vector3.ONE * 18.0
		made.surface_set_material(0, material)
		return made

## Surfaces gathered in the table's frame, merged by material (and by vertex format, so no surface loses its colours or
## second UVs to another's), each kept as it was: one surface per material.
class Built:
	extends RefCounted
	var tools := {}
	var materials := {}

	func size() -> int:
		return tools.size()

	## `clip` (world x, z) with `world_placed` (the mesh's frame in the world): only the triangles whose middle lies in
	## `clip` are taken, so a mesh that straddles the table's edge (the cliff's stair, a long boardwalk) is cut there.
	func add(mesh: Mesh, surface: int, placed: Transform3D, material: Material, clip := Rect2(), world_placed := Transform3D()) -> void:
		var format: int = (mesh as ArrayMesh).surface_get_format(surface) & 0x1FFF if mesh is ArrayMesh else 0
		# The same named material of each building is one surface (they are the same material, made for each model).
		var named := material is BaseMaterial3D and material.resource_name != ""
		var label := material.resource_name if named else str(material.get_instance_id() if material else 0)
		var box := world_placed * mesh.get_aabb()
		var straddles := clip != Rect2() and not clip.encloses(Rect2(box.position.x, box.position.z, box.size.x, box.size.z))
		var key := "%s|%d%s" % [label, format, "|clip" if straddles else ""]
		var st: SurfaceTool = tools.get(key)
		if st == null:
			st = SurfaceTool.new()
			if straddles:
				st.begin(Mesh.PRIMITIVE_TRIANGLES)
			tools[key] = st
			materials[key] = material
		if not straddles:
			st.append_from(mesh, surface, placed)
			return
		var arrays := mesh.surface_get_arrays(surface)
		var vertices: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
		var normals = arrays[Mesh.ARRAY_NORMAL]
		var uvs = arrays[Mesh.ARRAY_TEX_UV]
		var indices = arrays[Mesh.ARRAY_INDEX]
		if indices == null or indices.size() == 0:
			indices = PackedInt32Array(range(vertices.size()))
		var basis := placed.basis.orthonormalized()
		for t in range(0, indices.size() - 2, 3):
			var middle := Vector3.ZERO
			for k in 3:
				middle += world_placed * vertices[indices[t + k]]
			middle /= 3.0
			if not clip.has_point(Vector2(middle.x, middle.z)):
				continue
			for k in 3:
				var index: int = indices[t + k]
				st.set_normal((basis * (normals[index] as Vector3)).normalized() if normals != null and normals.size() > index else Vector3.UP)
				st.set_uv(uvs[index] if uvs != null and uvs.size() > index else Vector2.ZERO)
				st.add_vertex(placed * vertices[index])

	func mesh() -> ArrayMesh:
		if tools.is_empty():
			return null
		var made := ArrayMesh.new()
		for key: String in tools:
			var st: SurfaceTool = tools[key]
			if key.ends_with("|clip") and materials[key] is BaseMaterial3D and (materials[key] as BaseMaterial3D).normal_enabled:
				st.generate_tangents()
			st.commit(made)
			made.surface_set_material(made.get_surface_count() - 1, materials[key])
		return made
