extends RefCounted
## Bake-time: the way up the fjord's cliff to Genesis' ledge (Layout: LANDING, the STAIR_* constants, LEDGE). A
## concrete landing at the cliff's foot where the west boardwalk ends, and from its south-west corner a switchback stair
## cut into the rock face (after the paths at the Juvet Landscape Hotel): Layout.STAIR_FLIGHTS flights of concrete
## steps along the face, each in a lane the rock has been cut back for (scripts/nordic/fjord.gd's _stair: rock behind
## and under each lane, nothing over it), each further into the cliff than the one below and climbing the other way,
## with a concrete landing at each turn and a slim black steel rail along the open side; the last flight arrives on
## the ledge, a terrace cut into the cliff where the cliff house stands, railed along its open edges. Every flight is
## a ramp collider along its nosings (about 34 degrees: DECISIONS 63 allows 37), with the rails' guards over it.
const Layout = preload("res://scripts/nordic/layout.gd")
const Terrain = preload("res://scripts/nordic/terrain.gd")
const Materials = preload("res://scripts/nordic/materials.gd")
const Mesher = preload("res://scripts/nordic/mesher.gd")
const Footings = preload("res://scripts/nordic/footings.gd")
const BuildingMaterials = preload("res://scripts/nordic/building_materials.gd")
const Kit = preload("res://scripts/geometry.gd")

const RAIL_HEIGHT := 1.05
## A rail's collider stands this high over the floor, far higher than the rail drawn, so no one lands on its top: a
## jump from a bench beside it, or down a flight (the floor falls away under a hop), would reach a lower one (DECISIONS 82).
const GUARD_HEIGHT := 4.0
## How deep a flight's concrete goes under its nosings (the rock's bench is under it) and a landing's under its top.
const DEPTH := 1.1
## A rail stands this far in from the open edge it guards.
const RAIL_IN := 0.06
## Under the cliff's concrete the footings go down to the rock wherever it is at most this far under it.
const CLIFF_SOFFIT := 2.0
## The concrete reads as one with the pavilions (the same board-formed concrete, materials.json's nordic_concrete,
## a shade weathered), its walking surfaces honed and paler; the footings it stands on are cast in the same.
const WEATHERED := 0.92
const FLOOR_TINT := Color(0.9, 0.9, 0.88)
## Every edge seen from below is slim: a flight's or a landing's open side shows EDGE of concrete under its walking
## line, and what carries it is set back LIP under it in its shadow (the ledge's LEDGE_LIP: it reaches out over the
## drop). Under a flight that is its bedding: the rock built up under it to its bench, in the cliff's own granite.
const EDGE := 0.3
const LIP := 0.18
const LEDGE_LIP := 0.7
## A flight's bedding goes down to the rock where the rock is at most this far under its walking line (further, the
## flight spans over it at DEPTH: a soffit high enough to read as one).
const PLINTH_DEEPEST := DEPTH + 2.0
## Its foot is sampled along the flight this often, so it follows the rock rather than stepping down it, and its face
## down from the lip in about this many metres, fine enough for its blocks' edges to read as broken rock.
const BED_STEP := 0.125
const BED_ROW := 0.14
## Its face's courses (the sheeting joints, about this high) and the blocks they break into (about this long), set
## back from the lip's line by up to BED_SET_BACK.
const BED_COURSE := 1.05
const BED_BLOCK := 1.7
const BED_SET_BACK := 0.6
## The footings under the landings and the ledge step down the rock in courses this high (finer than a building's:
## cast against the cliff, they read as a rough plinth rather than blocks).
const CLIFF_COURSE := 0.1

## Board-formed concrete as the pavilions' (its photograph, tint and tile from materials.json), projected in world
## space: the stair's sides and plinths, the ledge's and the landings' edges, the footings.
static func walls() -> Material:
	var key := "nordic|cliff|walls"
	if Kit._materials.has(key):
		return Kit._materials[key]
	var spec: Dictionary = BuildingMaterials.specs().get("nordic_concrete", {})
	var tint: Array = spec.get("tint", [1.0, 1.0, 1.0])
	var tile: float = float(spec.get("tile", 1.8))
	var name := String(spec.get("texture", "wood_textured_concrete"))
	var colour := Color(tint[0], tint[1], tint[2]) * WEATHERED
	var albedo := Materials.texture(name, "diff")
	if albedo == null:
		return Kit.surface(name, colour, 1.0 / tile, 0.85)
	# Wet where it faces up, as the light says (materials.gd's wet_surface(), as the landings' concrete).
	var made := Materials.wet_surface(albedo, Materials.texture(name, "nor_gl"), Materials.texture(name, "arm"), colour, 0.85,
		1.0 / tile, true, 0.72)
	Kit._materials[key] = made
	return made

## Honed concrete, paler: the treads, the landings' and the ledge's tops.
static func floors() -> Material:
	return Materials.concrete(FLOOR_TINT)

static func build(world: Node3D) -> void:
	var Nordic: GDScript = load("res://scripts/nordic/nordic.gd")
	var root := Node3D.new()
	root.name = "Cliff"
	world.add_child(root)
	var concrete := Mesher.begin()
	var tops := Mesher.begin()
	var plinths := Mesher.begin()
	var rails := Mesher.begin()
	# The landing at the cliff's foot: a concrete block standing in the shallows.
	var landing := Layout.LANDING
	_slab(concrete, tops, Rect2(landing.position, landing.size), Layout.LANDING_Y, Layout.LANDING_Y - Terrain.SEA_FLOOR * 0.25)
	Mesher.slab_collider(root, "Landing", _rect_top(landing, Layout.LANDING_Y))
	Nordic.add_floor(landing, Layout.LANDING_Y)
	# The stair: its flights, then its landings (the foot, the turns, the top).
	var stair := Node3D.new()
	stair.name = "Stair"
	root.add_child(stair)
	var risers := 0
	for k in Layout.STAIR_FLIGHTS:
		risers += _flight(stair, concrete, plinths, tops, rails, k)
	var landings := Layout.stair_landings()
	for j in landings.size():
		var rect: Rect2 = landings[j]["rect"]
		var y: float = landings[j]["y"]
		# A slim edge on its open (east) side, the rest of its depth set back under it.
		_slab(concrete, tops, rect, y, DEPTH, LIP if j > 0 else 0.0)
		# Its collider reaches over the last tread of the flight arriving (level with it), to meet that flight's ramp
		# exactly where the ramp reaches its level, so there is no lip to stub a toe on.
		var reach := rect
		if j > 0:
			var tread := _tread(j - 1)
			var ends := Layout.flight_ends(j - 1)
			if (ends[1] as Vector3).z < (ends[0] as Vector3).z:
				reach = rect.grow_individual(0.0, 0.0, 0.0, tread)
			else:
				reach = rect.grow_individual(0.0, tread, 0.0, 0.0)
		Mesher.slab_collider(stair, "Landing%d" % j, _rect_top(reach, y), 0.3, 0.05)
		Nordic.add_floor(rect, y)
	_turn_rails(stair, rails, landings)
	# The ledge.
	var y := Layout.LEDGE_Y
	var ledge := Layout.LEDGE
	# A deck on the rock's spur (fjord.gd), not a slab hung out from the face: from below a slim edge reaching out over
	# the drop, its depth set back under it and propped from the face. Its honed top stops at the cliff house, which
	# stands on its own slab with its oak floor at the same level (the two tops fought, DECISIONS 193); the hole is a
	# little smaller than the house, so its walls cover the top's edge and nothing shows between.
	_slab(concrete, tops, ledge, y, DEPTH, LEDGE_LIP, _plan("genesis_cliff_house", -0.1))
	Mesher.slab_collider(root, "Ledge", _rect_top(ledge, y), 0.3, 0.3)
	Nordic.add_floor(ledge, y)
	_corbels(concrete, ledge.grow_individual(0.0, 0.0, -LEDGE_LIP, 0.0), y - DEPTH)
	# Rails on its open (east) edge, round its north end's outer corner, and along its south edge from the stair's
	# arrival to the east edge (west of the arrival the rock walls it in).
	var arrival := Layout.stair_lane(Layout.STAIR_FLIGHTS - 1) + Layout.STAIR_WIDTH * 0.5
	_rail(root, rails, Vector3(ledge.end.x, y, ledge.position.y), Vector3(ledge.end.x, y, ledge.end.y), "LedgeRailEast")
	_rail(root, rails, Vector3(ledge.end.x - 6.0, y, ledge.position.y), Vector3(ledge.end.x, y, ledge.position.y), "LedgeRailTop")
	_rail(root, rails, Vector3(arrival - RAIL_IN, y, ledge.end.y), Vector3(ledge.end.x, y, ledge.end.y), "LedgeRailEnd")
	# The pavilions' board-formed concrete, a shade weathered, with paler honed tops: the way reads as built, of a piece
	# with the homes, against the dark granite.
	var concrete_mesh := Mesher.commit(concrete, walls())
	Mesher.instance(root, "Concrete", concrete_mesh)
	Mesher.instance(root, "Tops", Mesher.commit(tops, floors()))
	Mesher.instance(root, "Bedding", _bedded(Mesher.commit(plinths, null)))
	# Where the landings' and the ledge's undersides hang over the rock, footings down into it (scripts/nordic/footings.gd)
	# in fine courses, bedded in the cliff's granite like the flights, so the way reads as built onto the cliff rather
	# than hung on it. The flights stand on bedding of their own (_flight).
	var footing := Footings.lay(root, Footings.surface_triangles(concrete_mesh, 0, Transform3D.IDENTITY), Transform3D.IDENTITY,
		CLIFF_SOFFIT, null, CLIFF_COURSE)
	if footing:
		footing.mesh = _bedded(footing.mesh)
	var rail_mesh := Mesher.commit(rails, Materials.black_steel())
	if rail_mesh:
		Mesher.instance(root, "Rails", rail_mesh, false)
	print("Nordic cliff: the landing, a stair of %d flights (%d steps, %.0f degrees) cut into the face to the ledge at %.1f m." % [
		Layout.STAIR_FLIGHTS, risers, rad_to_deg(atan(Layout.stair_pitch())), Layout.LEDGE_Y])

## Where the ledge's open (east) edge reaches out past the rock under it, concrete corbels every CORBEL_SPACING metres
## carry it back to the face: a wedge from the rock up under the slab, so the terrace reads as cast onto the cliff
## and propped from it, never a slab hung in the air.
const CORBEL_SPACING := 2.6
const CORBEL_WIDTH := 0.4

static func _corbels(st: SurfaceTool, ledge: Rect2, underside: float) -> void:
	var edge := ledge.end.x - 0.15
	var count := maxi(1, int(floor(ledge.size.y / CORBEL_SPACING)))
	for k in count:
		var z := ledge.position.y + (k + 0.5) * ledge.size.y / count
		# Where the rock comes up to the slab, working in from the edge.
		var face := edge
		while face > ledge.position.x and Terrain.height_at(face, z) < underside - 0.05:
			face -= 0.1
		var reach := edge - face
		if reach < 0.6:
			continue
		# The wedge: its back against the rock, as deep there as it reaches out (at most 2.4 m), tapering to a hand's
		# depth under the edge; set 0.3 m into the rock.
		var drop := minf(reach, 2.4)
		var back := face - 0.3
		var w := CORBEL_WIDTH * 0.5
		var top_back := Vector3(back, underside + 0.02, z)
		var top_edge := Vector3(edge, underside + 0.02, z)
		var low_edge := Vector3(edge, underside - 0.12, z)
		var low_back := Vector3(back, underside - drop, z)
		var side := Vector3(0, 0, w)
		var profile := [top_back, top_edge, low_edge, low_back]
		for s: float in [-1.0, 1.0]:
			var o := side * s
			Mesher.quad(st, profile[0] + o, profile[1] + o, profile[2] + o, profile[3] + o, Vector3(0, 0, s),
				Vector2(0, 0), Vector2(reach * 0.5, 0), Vector2(reach * 0.5, 0.06), Vector2(0, drop * 0.5))
		# Its end under the edge and its sloping soffit.
		Mesher.quad(st, top_edge - side, top_edge + side, low_edge + side, low_edge - side, Vector3.RIGHT)
		var slope := (low_back - low_edge).normalized()
		var normal := Vector3(slope.y, -slope.x, 0.0) if slope.y > 0.0 else Vector3(-slope.y, slope.x, 0.0)
		if normal.y > 0.0:
			normal = -normal
		Mesher.quad(st, low_edge - side, low_edge + side, low_back + side, low_back - side, normal,
			Vector2(0, 0), Vector2(0.2, 0), Vector2(0.2, reach * 0.5), Vector2(0, reach * 0.5))

## `rect` less `hole` (where a building stands on its own slab), as up to four rectangles: the strips west and east of
## the hole over the rect's full depth, and the pieces north and south of it between them; the rect whole with no hole.
static func _around(rect: Rect2, hole: Rect2) -> Array[Rect2]:
	var cut := rect.intersection(hole)
	if cut.get_area() <= 0.0:
		return [rect]
	var parts: Array[Rect2] = []
	if cut.position.x > rect.position.x:
		parts.append(Rect2(rect.position.x, rect.position.y, cut.position.x - rect.position.x, rect.size.y))
	if cut.end.x < rect.end.x:
		parts.append(Rect2(cut.end.x, rect.position.y, rect.end.x - cut.end.x, rect.size.y))
	if cut.position.y > rect.position.y:
		parts.append(Rect2(cut.position.x, rect.position.y, cut.size.x, cut.position.y - rect.position.y))
	if cut.end.y < rect.end.y:
		parts.append(Rect2(cut.position.x, cut.end.y, cut.size.x, rect.end.y - cut.end.y))
	return parts

## A building's plan (x, z) in the world, grown by `margin`: the layout's size about its place, through its facing.
static func _plan(building: String, margin: float) -> Rect2:
	var size: Vector3 = Layout.BUILDINGS[building]["size"]
	var a := Layout.model_point(building, Vector3(-size.x * 0.5, 0.0, -size.z * 0.5))
	var b := Layout.model_point(building, Vector3(size.x * 0.5, 0.0, size.z * 0.5))
	return Rect2(Vector2(minf(a.x, b.x), minf(a.z, b.z)), Vector2(absf(b.x - a.x), absf(b.z - a.z))).grow(margin)

## A concrete slab over `rect` with its top at `y` (honed, into `tops`) and its sides and underside `depth` deep (board-
## formed, into `walls`); with a `lip`, its open (east) side shows only EDGE of it, the rest of its depth set back
## `lip` under it, so it reads as a slim edge with a shadow under it rather than a block.
static func _slab(walls: SurfaceTool, tops: SurfaceTool, rect: Rect2, y: float, depth: float, lip := 0.0, hole := Rect2()) -> void:
	var x0 := rect.position.x
	var x1 := rect.end.x
	var z0 := rect.position.y
	var z1 := rect.end.y
	var low := y - depth
	var edge := y - EDGE if lip > 0.0 else low
	var back := x1 - lip
	for part: Rect2 in _around(rect, hole):
		Mesher.quad(tops, Vector3(part.position.x, y, part.position.y), Vector3(part.end.x, y, part.position.y),
			Vector3(part.end.x, y, part.end.y), Vector3(part.position.x, y, part.end.y), Vector3.UP)
	# West, against the rock; east, the slim edge, and set back under it the rest.
	Mesher.quad(walls, Vector3(x0, low, z0), Vector3(x0, low, z1), Vector3(x0, y, z1), Vector3(x0, y, z0), Vector3.LEFT)
	Mesher.quad(walls, Vector3(x1, edge, z0), Vector3(x1, edge, z1), Vector3(x1, y, z1), Vector3(x1, y, z0), Vector3.RIGHT)
	if lip > 0.0:
		Mesher.quad(walls, Vector3(back, edge, z0), Vector3(x1, edge, z0), Vector3(x1, edge, z1), Vector3(back, edge, z1), Vector3.DOWN)
		Mesher.quad(walls, Vector3(back, low, z0), Vector3(back, low, z1), Vector3(back, edge, z1), Vector3(back, edge, z0), Vector3.RIGHT)
	# North and south: the edge's full width, and under it the part not set back.
	for z: float in [z0, z1]:
		var out := Vector3(0, 0, -1 if z == z0 else 1)
		Mesher.quad(walls, Vector3(x0, edge, z), Vector3(x1, edge, z), Vector3(x1, y, z), Vector3(x0, y, z), out)
		if lip > 0.0:
			Mesher.quad(walls, Vector3(x0, low, z), Vector3(back, low, z), Vector3(back, edge, z), Vector3(x0, edge, z), out)
	Mesher.quad(walls, Vector3(x0, low, z0), Vector3(back, low, z0), Vector3(back, low, z1), Vector3(x0, low, z1), Vector3.DOWN)

## A mesh drawn in the cliff's own granite (the rock shader: no UVs, the cliff's masks), with levels of detail; its
## faces drawn as jointed blocks (Materials.bedding_rock()), so a footing's or a flight's bedding is never one plane.
static func _bedded(mesh: ArrayMesh) -> ArrayMesh:
	var result := ArrayMesh.new()
	for surface in mesh.get_surface_count():
		var arrays := mesh.surface_get_arrays(surface)
		var count := (arrays[Mesh.ARRAY_VERTEX] as PackedVector3Array).size()
		var colors := PackedColorArray()
		colors.resize(count)
		colors.fill(Color(0.45, 0.0, 0.0, 1.0))
		var zeros := PackedVector2Array()
		zeros.resize(count)
		arrays[Mesh.ARRAY_COLOR] = colors
		arrays[Mesh.ARRAY_TEX_UV] = zeros
		arrays[Mesh.ARRAY_TEX_UV2] = zeros
		arrays[Mesh.ARRAY_TANGENT] = null
		result.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
		result.surface_set_material(surface, Materials.bedding_rock())
	return Mesher.with_lods(result)

static func _rect_top(rect: Rect2, y: float) -> PackedVector3Array:
	return PackedVector3Array([Vector3(rect.position.x, y, rect.position.y), Vector3(rect.end.x, y, rect.position.y),
		Vector3(rect.end.x, y, rect.end.y), Vector3(rect.position.x, y, rect.end.y)])

## Flight k: its steps (treads and risers, honed), its slim open side (EDGE under the nosings), and under it, set back
## LIP in its shadow, a plinth of board-formed concrete cast against the rock down to its bench (following the rock,
## not stepping down it), a ramp collider along its nosings and a rail on its open (east) side. Returns how many
## risers it has.
static func _flight(stair: Node3D, edges: SurfaceTool, plinths: SurfaceTool, tops: SurfaceTool, rails: SurfaceTool, k: int) -> int:
	var ends := Layout.flight_ends(k)
	var foot: Vector3 = ends[0]
	var head: Vector3 = ends[1]
	var rise := head.y - foot.y
	var along := signf(head.z - foot.z)
	var count := _risers(k)
	var riser := rise / count
	var tread := _tread(k)
	var half := Layout.STAIR_WIDTH * 0.5
	var inner := foot.x - half
	var outer := foot.x + half
	var back := outer - LIP
	# The nosings' line: at each riser's top edge (riser i at foot.z + along * i * tread, its tread at foot.y + (i + 1)
	# * riser), meeting the floor one tread before the first riser.
	var nosing := func(z: float) -> float: return foot.y + riser + (z - foot.z) * along / tread * riser
	for i in count:
		var z0 := foot.z + along * i * tread
		var z1 := z0 + along * tread
		var top := foot.y + (i + 1) * riser
		var low := foot.y + i * riser
		# Tread and riser.
		_quad_z(tops, inner, outer, z0, z1, top)
		Mesher.quad(tops, Vector3(inner, low, z0), Vector3(outer, low, z0), Vector3(outer, top, z0), Vector3(inner, top, z0),
			Vector3(0, 0, -along))
		# Its sides: against the rock DEPTH deep, on the open side a slim EDGE.
		Mesher.quad(plinths, Vector3(inner, nosing.call(z0) - DEPTH, z0), Vector3(inner, nosing.call(z1) - DEPTH, z1),
			Vector3(inner, top, z1), Vector3(inner, top, z0), Vector3.LEFT)
		Mesher.quad(edges, Vector3(outer, nosing.call(z0) - EDGE, z0), Vector3(outer, nosing.call(z1) - EDGE, z1),
			Vector3(outer, top, z1), Vector3(outer, top, z0), Vector3.RIGHT)
	var start := foot.z
	var finish := head.z
	var lip_normal := Vector3(0, -1, -along * riser / tread).normalized()
	# The bedding: the cliff's granite built up under the flight, from under its lip down to 0.3 m into the rock where
	# the rock is within PLINTH_DEEPEST of the walking line (else DEPTH under it), sampled along the flight so it follows
	# the rock rather than stepping down it. Its face is not a plane: courses of rock along the sheeting joints, each
	# broken into blocks standing out or set back and leaning a little (_bed_inset), as the blocky face beside it.
	var samples := maxi(2, ceili(absf(finish - start) / BED_STEP) + 1)
	var columns := []
	var deepest := 0.0
	for n in samples:
		var z := lerpf(start, finish, float(n) / (samples - 1))
		var line: float = nosing.call(z)
		var rock := minf(Terrain.height_at(back, z), Terrain.height_at(inner + 0.2, z))
		var bottom := minf(rock - 0.3, line - DEPTH) if rock - 0.3 >= line - PLINTH_DEEPEST else line - DEPTH
		if n % 8 == 0 and rock > line - PLINTH_DEEPEST:
			Footings.mark(Vector3(back, rock, z), 0.35)
		columns.append([z, line, bottom])
		deepest = maxf(deepest, line - EDGE - bottom)
	var rows := maxi(2, ceili(deepest / BED_ROW) + 1)
	var faces := []
	for column: Array in columns:
		var z: float = column[0]
		var top: float = column[1] - EDGE
		var bottom: float = column[2]
		var face := PackedVector3Array()
		for r in rows:
			var y := lerpf(bottom, top, float(r) / (rows - 1))
			face.append(Vector3(back - _bed_inset(z, y, k), y, z))
		faces.append(face)
	for n in range(1, samples):
		var a: PackedVector3Array = faces[n - 1]
		var b: PackedVector3Array = faces[n]
		for r in rows - 1:
			Mesher.quad(plinths, a[r], b[r], b[r + 1], a[r + 1], Vector3.RIGHT)
		# Its foot (the soffit back to the rock wall), the side against the rock, and the lip's underside from the face
		# out to the open side.
		var pz: float = columns[n - 1][0]
		var z: float = columns[n][0]
		Mesher.quad(plinths, Vector3(inner, a[0].y, pz), a[0], b[0], Vector3(inner, b[0].y, z), Vector3.DOWN)
		Mesher.quad(plinths, Vector3(inner, a[0].y, pz), Vector3(inner, b[0].y, z), Vector3(inner, columns[n][1] - DEPTH, z),
			Vector3(inner, columns[n - 1][1] - DEPTH, pz), Vector3.LEFT)
		Mesher.quad(edges, a[rows - 1], Vector3(outer, a[rows - 1].y, pz), Vector3(outer, b[rows - 1].y, z), b[rows - 1], lip_normal)
	# Its ends: under the first riser (the foot) and under the last (closed against the landing), along the face's
	# broken outline, and the lip's end over it.
	for n: int in [0, samples - 1]:
		var z: float = columns[n][0]
		var face: PackedVector3Array = faces[n]
		var out := Vector3(0, 0, -along if n == 0 else along)
		var floor_y := foot.y if n == 0 else head.y
		for r in rows - 1:
			Mesher.quad(plinths, Vector3(inner, face[r].y, z), face[r], face[r + 1], Vector3(inner, face[r + 1].y, z), out)
		var top := face[rows - 1].y
		Mesher.quad(plinths, Vector3(inner, top, z), Vector3(back, top, z), Vector3(back, floor_y, z), Vector3(inner, floor_y, z), out)
		Mesher.quad(edges, Vector3(back, top, z), Vector3(outer, top, z), Vector3(outer, floor_y, z), Vector3(back, floor_y, z), out)
	# The ramp the player walks: along the nosings, from the floor a tread before the first riser to the landing a tread
	# before the last riser's top (the landing's collider runs on from there). It is solid down to the flight's foot,
	# so nothing gets in under it from the landing below.
	var a := Vector3(foot.x, foot.y, foot.z - along * tread)
	var b := Vector3(foot.x, head.y, head.z - along * tread)
	var points := PackedVector3Array()
	for end: Vector3 in [a, b]:
		for x: float in [inner, outer]:
			points.append(Vector3(x, end.y, end.z))
			points.append(Vector3(x, foot.y - 0.5, end.z))
	var body := StaticBody3D.new()
	body.name = "Flight%d" % k
	var shape := CollisionShape3D.new()
	var hull := ConvexPolygonShape3D.new()
	hull.points = points
	shape.shape = hull
	body.add_child(shape)
	stair.add_child(body)
	# The rail on its open side, along the nosings, from its first riser to its last.
	var rail_x := outer - RAIL_IN
	_rail(stair, rails, Vector3(rail_x, nosing.call(start), start), Vector3(rail_x, head.y, head.z), "Flight%dRail" % k)
	return count

## How far flight k's bedding face stands back from under its lip at (z, y): courses along the sheeting joints (their
## joints stepping between blocks), each broken into blocks along the flight that stand out or are set back and lean a
## little in and along, so the face reads as the cliff's jointed granite rather than a plane.
static func _bed_inset(z: float, y: float, k: int) -> float:
	var shift := _bed_hash(floori(z / 2.3), k, 3) * 0.3
	var course := floori((y + shift) / BED_COURSE)
	var stagger := _bed_hash(course, k, 5) * BED_BLOCK
	var block := floori((z + stagger) / BED_BLOCK)
	var h := _bed_hash(course, block, k)
	var centre_y := (course + 0.5) * BED_COURSE - shift
	var centre_z := (block + 0.5) * BED_BLOCK - stagger
	var lean_y := (_bed_hash(block, course, k + 11) - 0.5) * 0.5
	var lean_z := (_bed_hash(course, block, k + 23) - 0.5) * 0.3
	var inset := 0.06 + 0.3 * h + lean_y * (y - centre_y) + lean_z * (z - centre_z)
	return clampf(inset, 0.0, BED_SET_BACK)

static func _bed_hash(a: int, b: int, c: int) -> float:
	return fposmod(sin(a * 12.9898 + b * 78.233 + c * 37.719) * 43758.5453, 1.0)

## How many risers flight k has (each about Layout.STAIR_RISER), and how deep its treads are.
static func _risers(k: int) -> int:
	var ends := Layout.flight_ends(k)
	return maxi(1, roundi(((ends[1] as Vector3).y - (ends[0] as Vector3).y) / Layout.STAIR_RISER))

static func _tread(k: int) -> float:
	var ends := Layout.flight_ends(k)
	return absf((ends[1] as Vector3).z - (ends[0] as Vector3).z) / _risers(k)

## A horizontal quad over x0..x1, z0..z1 at height y, facing up.
static func _quad_z(st: SurfaceTool, x0: float, x1: float, z0: float, z1: float, y: float) -> void:
	Mesher.quad(st, Vector3(x0, y, z0), Vector3(x1, y, z0), Vector3(x1, y, z1), Vector3(x0, y, z1), Vector3.UP)

## The turns' rails: the lower flight's rail carries on along the turn's open side to its far end (which the rock walls
## in), and the top's along its open side to the ledge's south edge.
static func _turn_rails(stair: Node3D, rails: SurfaceTool, landings: Array) -> void:
	for j in range(1, landings.size()):
		var rect: Rect2 = landings[j]["rect"]
		var y: float = landings[j]["y"]
		var x := rect.end.x - RAIL_IN
		_rail(stair, rails, Vector3(x, y, rect.position.y), Vector3(x, y, rect.end.y), "TurnRail%d" % j)

## A steel rail (posts, a top rail and a middle one) from a to b at floor level, with a collider wall that starts
## 0.35 m over the floor and stops at the rail.
static func _rail(root: Node3D, st: SurfaceTool, a: Vector3, b: Vector3, label: String) -> void:
	var length := Vector2(b.x - a.x, b.z - a.z).length()
	if length < 0.2:
		return
	var posts := maxi(1, int(ceil(length / 1.4)))
	for p in posts + 1:
		var at := a.lerp(b, float(p) / posts)
		Mesher.post(st, at + Vector3(0, -0.1, 0), at + Vector3(0, RAIL_HEIGHT, 0), 0.025, 6)
	for h in [RAIL_HEIGHT, RAIL_HEIGHT * 0.5]:
		Mesher.post(st, a + Vector3(0, h, 0), b + Vector3(0, h, 0), 0.022, 6)
	var body := StaticBody3D.new()
	body.name = label
	var shape := CollisionShape3D.new()
	var hull := ConvexPolygonShape3D.new()
	var across := Vector3(-(b.z - a.z), 0, b.x - a.x).normalized() * 0.06
	hull.points = PackedVector3Array([a + Vector3(0, 0.35, 0) + across, a + Vector3(0, 0.35, 0) - across,
		b + Vector3(0, 0.35, 0) + across, b + Vector3(0, 0.35, 0) - across,
		a + Vector3(0, GUARD_HEIGHT, 0) + across, a + Vector3(0, GUARD_HEIGHT, 0) - across,
		b + Vector3(0, GUARD_HEIGHT, 0) + across, b + Vector3(0, GUARD_HEIGHT, 0) - across])
	shape.shape = hull
	body.add_child(shape)
	root.add_child(body)
