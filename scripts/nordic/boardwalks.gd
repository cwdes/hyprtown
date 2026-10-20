extends RefCounted
## Bake-time: the boardwalks (Layout.BOARDWALKS). The owner's rule: plain, continuous and all alike, no drawbridges or
## lifting sections. Each route is laid with W2's segments (assets/nordic/buildings/`boardwalk_segment.glb`, 4 m by
## 2.6 m on posts, stretched a little to fill each leg, their posts carried on down to the rock or the sea floor) and,
## at every turn and junction, a joint laid to the turn (scripts/nordic/joints.gd: the deck curving round at its full
## width, or a hub with filleted corners where three ways meet, instead of W2's square landing whose corners stood
## proud of the ways), merged into one mesh per route; where a route ends on bare rock, a concrete abutment the deck
## lands on, the rock graded up to it (terrain.gd), with low warm lanterns on timber posts, a pair at each threshold and single ones between (_lanterns(); dimmer
## than the windows and the amber ask lamps, as W2 asks). The colliders are this module's chamfered slabs
## (Mesher.slab_collider) rather than the pieces' own, so on land anyone can step on and off, and over water the player
## can walk off the edge into the sea and is put back on solid ground (scripts/behaviors/sea_respawn.gd). Without W2's
## files the decking is drawn here, to the same width.
const Layout = preload("res://scripts/nordic/layout.gd")
const Terrain = preload("res://scripts/nordic/terrain.gd")
const Materials = preload("res://scripts/nordic/materials.gd")
const Mesher = preload("res://scripts/nordic/mesher.gd")
const Buildings = preload("res://scripts/nordic/buildings.gd")
const Joints = preload("res://scripts/nordic/joints.gd")
const Footings = preload("res://scripts/nordic/footings.gd")

const THICKNESS := 0.22
const POST_SPACING := 2.6
const POST_RADIUS := 0.085
const LANTERN_SPACING := 9.0
## Board pitch along the way, and how much of a board's length one texture tile covers (wood_planks_grey).
const BOARDS_TILE := 0.75
const ACROSS_TILE := 2.2

static func build(world: Node3D) -> void:
	var Nordic: GDScript = load("res://scripts/nordic/nordic.gd")
	var root := Node3D.new()
	root.name = "Boardwalks"
	world.add_child(root)
	var segment_model: PackedScene = Buildings.model("boardwalk_segment")
	var lanterns := 0
	var length := 0.0
	var index := 0
	joints_laid = 0
	_reaches.clear()
	_check_ends()
	for route_name: String in Layout.BOARDWALKS:
		var route: Array = Layout.BOARDWALKS[route_name]
		var group := Node3D.new()
		group.name = route_name.capitalize()
		root.add_child(group)
		# A hair higher per route, so two decks meeting at a junction never fight for the same pixels.
		var lift := 0.003 * index
		index += 1
		if segment_model:
			_lay_pieces(group, route_name, lift)
		else:
			_draw_route(group, route, lift)
			for node in _landings(route_name):
				var centre: Vector3 = route[node]
				Mesher.slab_collider(group, "Landing%d" % node, _landing_corners(route, node, lift), 0.45, _chamfer(centre, centre))
		for leg in route.size() - 1:
			length += Vector2(route[leg + 1].x - route[leg].x, route[leg + 1].z - route[leg].z).length()
			var interior_a := leg > 0 or has_landing(route[0])
			var interior_b := leg < route.size() - 2 or has_landing(route[-1])
			# Between the landings: each landing is level at its node's height, and the leg climbs or falls between
			# their edges, so the deck meets each landing flush.
			var span := _leg_span(route, leg)
			var a: Vector3 = span[0]
			var b: Vector3 = span[1]
			# In pieces of at most SLAB metres, each with its own edge: over water the deck's own edge (nothing
			# hangs over the water to slide off; a step past it is a fall into the sea), on land a slope down to the rock. Tops
			# overlap past an inner joint, so a turn's outer corner is covered; the route's own ends are not extended,
			# so their slope is the way on and off.
			var run := Vector2(b.x - a.x, b.z - a.z).length()
			# Where a route ends on rock, its last metre and a half is a piece of its own that slopes on every side, so
			# the way off the deck onto the rock and back is a slope (whatever is beside it).
			var stops: Array[float] = [0.0]
			var head := 1.5 / run if not interior_a else 0.0
			var tail := 1.0 - 1.5 / run if not interior_b else 1.0
			if head > 0.0:
				stops.append(head)
			var middle := maxi(1, int(ceil((tail - head) * run / SLAB)))
			for k in range(1, middle + 1):
				stops.append(lerpf(head, tail, float(k) / middle))
			if tail < 1.0:
				stops.append(1.0)
			for k in stops.size() - 1:
				var p0 := a.lerp(b, stops[k])
				var p1 := a.lerp(b, stops[k + 1])
				var first := k == 0
				var last := k == stops.size() - 2
				var before := 0.05 if (interior_a or not first) else 0.0
				var after := 0.05 if (interior_b or not last) else 0.0
				var top := _extended(p0, p1, lift, before, after)
				var end_on_rock := (first and not interior_a and _on_rock(a)) or (last and not interior_b and _on_rock(b))
				var slab := Mesher.slab_collider(group, "Walk%d_%d" % [leg, k], top, 0.45, 0.8 if end_on_rock else _chamfer(p0, p1))
				if end_on_rock:
					# The way on and off at a route's end: walkers use its slope too (scripts/nordic/navigation.gd).
					slab.set_meta("way_on", true)
		lanterns += _lanterns(group, route, route_name != "west" and route_name != "east")
	for entry: Array in Layout.ABUTMENTS:
		_abutment(root.get_node(String(entry[0]).capitalize()), entry)
	for entry: Array in DECK_MEETS:
		_deck_meet(root.get_node(String(entry[0]).capitalize()), entry)
	for entry: Array in STAIR_MEETS:
		_stair_meet(root.get_node(String(entry[0]).capitalize()), entry)
	lanterns += _path_lanterns(root)
	lanterns += _stair_lanterns(root)
	var steps := _deck_steps(root)
	print("Nordic boardwalks: %d routes, %.0f m, %d joints, %d lanterns%s, %d deck steps." % [Layout.BOARDWALKS.size(), length, joints_laid, lanterns,
		" (W2's segments)" if segment_model else " (drawn: no W2 pieces)", steps])

## Timber steps down off a deck's edge onto the rock beside it (Layout.DECK_STEPS, DECISIONS 132), where the deck stands
## a knee's height over walkable rock and someone walks between them (the post's deck and the rock by its east wall,
## where the Mailman keeps his crates): risers of about 20 cm and treads of 28, as wide as the entry says, each a block of
## the deck's timber down into the rock, and a collider that is a ramp along their nosings no steeper than the stair
## rule (DECISIONS 63), so the player and the navigation mesh both step down them instead of off an edge. Returns how
## many were laid.
static func _deck_steps(root: Node3D) -> int:
	var group := Node3D.new()
	group.name = "DeckSteps"
	root.add_child(group)
	var st := Mesher.begin()
	var laid := 0
	for entry: Array in Layout.DECK_STEPS:
		var frame := Layout.deck_step_frame(entry)
		var width := float(entry[4])
		var top := frame.origin.y
		var foot := frame * Vector3(0.0, 0.0, -0.75)
		var rock := Terrain.height_at(foot.x, foot.z)
		var drop := top - rock
		if drop < 0.15 or drop > 0.8:
			push_warning("Deck steps at %s: the rock is %.2f m under the deck, not a step's height." % [frame.origin, drop])
			continue
		var risers := maxi(2, roundi(drop / STEP_RISE))
		var rise := drop / risers
		for k in range(1, risers):
			var tread_top := top - rise * k
			var bottom := minf(Terrain.height_at(foot.x, foot.z), rock) - 0.12
			var near := -STEP_TREAD * (k - 1)
			var far := -STEP_TREAD * k
			var centre := Vector3(0.0, (tread_top + bottom) * 0.5 - top, (near + far) * 0.5)
			Mesher.box(st, Transform3D(frame.basis, frame * centre), Vector3(width, tread_top - bottom, STEP_TREAD), 0.5)
			Footings.mark(frame * Vector3(0.0, bottom - top, (near + far) * 0.5), width * 0.5)
		# The ramp along the nosings: from the deck's edge down to the rock a tread past the last riser.
		var run := STEP_TREAD * risers
		var points := PackedVector3Array()
		for across in [-width * 0.5, width * 0.5]:
			points.append(frame * Vector3(across, 0.0, 0.05))
			points.append(frame * Vector3(across, -drop, -run))
			points.append(frame * Vector3(across, -drop - 0.3, 0.05))
			points.append(frame * Vector3(across, -drop - 0.3, -run))
		var body := StaticBody3D.new()
		body.name = "Steps%d" % laid
		var shape := CollisionShape3D.new()
		var hull := ConvexPolygonShape3D.new()
		hull.points = points
		shape.shape = hull
		body.add_child(shape)
		group.add_child(body)
		laid += 1
	if laid > 0:
		Mesher.instance(group, "Treads", Mesher.commit(st, Materials.decking()))
	return laid

## A deck step's riser and tread (metres).
const STEP_RISE := 0.2
const STEP_TREAD := 0.28

## Where leg `leg` of a route runs: from the end of the joint at its start (if it starts at one) to the end of the
## joint at its end, each end at its node's height.
const LANDING_HALF := Layout.LANDING_PIECE * 0.5

static func _leg_span(route: Array, leg: int) -> Array:
	var a: Vector3 = route[leg]
	var b: Vector3 = route[leg + 1]
	var flat := Vector3(b.x - a.x, 0.0, b.z - a.z).normalized()
	var start := a + flat * joint_reach(a) if leg > 0 or has_landing(a) else a
	var finish := b - flat * joint_reach(b) if leg < route.size() - 2 or has_landing(b) else b
	return [start, finish]

static var joints_laid := 0
static var _reaches := {}

## Every leg leaving `point` (of any route), as a direction on the ground (x, z).
static func node_legs(point: Vector3) -> Array:
	var legs := []
	for route: Array in Layout.BOARDWALKS.values():
		for index in route.size():
			if not (route[index] as Vector3).is_equal_approx(point):
				continue
			for other: int in [index - 1, index + 1]:
				if other < 0 or other >= route.size():
					continue
				var q: Vector3 = route[other]
				var d := Vector2(q.x - point.x, q.z - point.z).normalized()
				var known := false
				for leg: Vector2 in legs:
					known = known or leg.is_equal_approx(d)
				if not known:
					legs.append(d)
	return legs

## How far along its legs the joint at `point` reaches (scripts/nordic/joints.gd), or W2's landing's half where the
## point has none.
static func joint_reach(point: Vector3) -> float:
	var key := Vector3i(roundi(point.x * 100.0), roundi(point.y * 100.0), roundi(point.z * 100.0))
	if not _reaches.has(key):
		_reaches[key] = Joints.reach(node_legs(point)) if has_landing(point) else LANDING_HALF
	return _reaches[key]

## Whether a landing stands at this point of the plan: at every route's inner nodes (the turns), and at a junction
## where routes start or end together (the junction islet), which the first route ending there lays.
static func has_landing(point: Vector3) -> bool:
	var ends := 0
	for route: Array in Layout.BOARDWALKS.values():
		for index in route.size():
			if (route[index] as Vector3).is_equal_approx(point):
				if index > 0 and index < route.size() - 1:
					return true
				ends += 1
	return ends > 1

## The nodes of route `route_name` where it lays a landing: its turns, and a junction at its start or end that no
## route turns at and no route listed before it ends at.
static func _landings(route_name: String) -> Array[int]:
	var route: Array = Layout.BOARDWALKS[route_name]
	var nodes: Array[int] = []
	for index in range(1, route.size() - 1):
		nodes.append(index)
	for index: int in [0, route.size() - 1]:
		var point: Vector3 = route[index]
		if not has_landing(point):
			continue
		var owned := true
		var earlier := true
		for other_name: String in Layout.BOARDWALKS:
			var other: Array = Layout.BOARDWALKS[other_name]
			if other_name == route_name:
				earlier = false
			for k in range(1, other.size() - 1):
				if (other[k] as Vector3).is_equal_approx(point):
					owned = false
			if earlier and ((other[0] as Vector3).is_equal_approx(point) or (other[-1] as Vector3).is_equal_approx(point)):
				owned = false
		if owned:
			nodes.append(index)
	return nodes

## A landing's turn at a route's node: square to the leg that comes into it (or, at its start, the leg leaving it).
static func _landing_basis(route: Array, index: int) -> Basis:
	var a: Vector3 = route[index - 1] if index > 0 else route[0]
	var b: Vector3 = route[index] if index > 0 else route[1]
	return Basis.looking_at(Vector3(b.x - a.x, 0.0, b.z - a.z), Vector3.UP)

static func _landing_corners(route: Array, index: int, lift: float) -> PackedVector3Array:
	var basis := _landing_basis(route, index)
	var centre: Vector3 = route[index] + Vector3(0, lift, 0)
	var corners := PackedVector3Array()
	for c: Vector2 in [Vector2(-1, -1), Vector2(1, -1), Vector2(1, 1), Vector2(-1, 1)]:
		corners.append(centre + basis * Vector3(c.x * LANDING_HALF, 0.0, c.y * LANDING_HALF))
	return corners

## The routes are laid to W2's markers where they start or end at a building (Layout.BOARDWALK_ENDS): say so if one
## no longer meets its marker (a building moved, or its model's marker did).
static func _check_ends() -> void:
	for route_name: String in Layout.BOARDWALK_ENDS:
		var route: Array = Layout.BOARDWALKS[route_name]
		var ends: Array = Layout.BOARDWALK_ENDS[route_name]
		for k in 2:
			if ends[k] == null:
				continue
			var marker := Layout.model_point(ends[k][0], Layout.MODEL_MARKERS[ends[k][0]][ends[k][1]])
			var point: Vector3 = route[0] if k == 0 else route[-1]
			if point.distance_to(marker) > 0.3:
				push_warning("The %s boardwalk's %s is at %s, not at %s's %s (%s): move it in scripts/nordic/layout.gd." % [
					route_name, "start" if k == 0 else "end", point, ends[k][0], ends[k][1], marker])

## W2's segments along a route (as many 4 m pieces as fit, stretched to fill each leg, pitched with it) and a joint at
## each inner node (and at a junction it owns), all merged into one mesh per material. The segments' posts are
## carried on down to the rock or the sea floor under them.
static func _lay_pieces(group: Node3D, route_name: String, lift: float) -> void:
	var route: Array = Layout.BOARDWALKS[route_name]
	var pieces: Array = []  # [label, transform]
	var piles: Array = []   # [deck point, along]
	for leg in route.size() - 1:
		# Short of the landings at either end, level with each at its edge.
		var span := _leg_span(route, leg)
		var a: Vector3 = span[0] + Vector3(0, lift, 0)
		var b: Vector3 = span[1] + Vector3(0, lift, 0)
		var run := a.distance_to(b)
		if run < 0.3:
			continue
		var count := maxi(1, int(round(run / 4.0)))
		var stretch := run / (count * 4.0)
		var basis := Basis.looking_at(b - a, Vector3.UP).scaled_local(Vector3(1.0, 1.0, stretch))
		for k in count:
			pieces.append(["boardwalk_segment", Transform3D(basis, a.lerp(b, (k + 0.5) / count))])
		# W2's segment stands on one pair of posts at its middle; a pair more where two segments meet, so the deck
		# never reaches more than about 2 m past a post (the joints carry their own).
		for k in range(1, count):
			piles.append([a.lerp(b, float(k) / count), (b - a).normalized()])
	var tools := {}
	var templates := {}
	for piece: Array in pieces:
		var label: String = piece[0]
		if not templates.has(label):
			templates[label] = Buildings.instance_model(label)
		var template: Node3D = templates[label]
		for child in template.find_children("*", "MeshInstance3D", true, false):
			var instance := child as MeshInstance3D
			var local: Transform3D = piece[1] * Buildings._relative(instance, template)
			for surface in instance.mesh.get_surface_count():
				var material := instance.get_surface_override_material(surface)
				if material == null:
					material = instance.mesh.surface_get_material(surface)
				if not tools.has(material):
					var st := SurfaceTool.new()
					st.begin(Mesh.PRIMITIVE_TRIANGLES)
					tools[material] = st
				(tools[material] as SurfaceTool).append_from(instance.mesh, surface, local)
	for template: Node3D in templates.values():
		template.free()
	# The joints, in the segments' own materials: the decking, and the black timber of their posts.
	var deck_material: Material = null
	var post_material: Material = null
	for material: Material in tools:
		if material.resource_name == "nordic_deck":
			deck_material = material
		elif material.resource_name == "nordic_timber_black":
			post_material = material
	if deck_material == null:
		deck_material = Materials.decking()
	if post_material == null:
		post_material = Materials.timber()
	for material: Material in [deck_material, post_material]:
		if not tools.has(material):
			var st := SurfaceTool.new()
			st.begin(Mesh.PRIMITIVE_TRIANGLES)
			tools[material] = st
		# The segments came in indexed; what is added from here on is plain triangles.
		(tools[material] as SurfaceTool).deindex()
	for pile: Array in piles:
		var at: Vector3 = pile[0]
		var along: Vector3 = pile[1]
		var side := Vector3(-along.z, 0.0, along.x).normalized() * (Joints.HALF - Joints.SET_BACK)
		for s in [-1.0, 1.0]:
			var p: Vector3 = at + side * s
			var top := p.y - Joints.BOARD_DEPTH - Joints.FRAME_DEPTH + 0.02
			var ground := Terrain.height_at(p.x, p.z)
			if top < ground:
				continue
			var half := Joints.POST * 0.5
			Mesher.block(tools[post_material], Vector3(p.x - half, minf(ground, top) - 0.3, p.z - half), Vector3(p.x + half, top, p.z + half), 1.0 / 1.6)
			Footings.mark(Vector3(p.x, ground, p.z), 0.3)
	for index in _landings(route_name):
		var centre: Vector3 = route[index] + Vector3(0, lift, 0)
		Joints.build(group, "Joint%d" % index, centre, node_legs(route[index]), tools[deck_material], tools[post_material],
			_chamfer(route[index], route[index]))
		joints_laid += 1
	var merged := ArrayMesh.new()
	for material: Material in tools:
		var st: SurfaceTool = tools[material]
		st.generate_tangents()
		st.commit(merged)
		merged.surface_set_material(merged.get_surface_count() - 1, material)
	Mesher.instance(group, "Pieces", _grounded_posts(merged, route))

## Where a route ends on bare rock: a concrete abutment the deck lands on, flush with its boards, reaching
## Layout.ABUTMENT_OUT past its end and down into the rock (terrain.gd grades the rock up to a step under its far
## edge), with a collider that slopes off onto the rock.
static func _abutment(group: Node3D, entry: Array) -> void:
	var frame := Layout.abutment(entry)
	var half := Layout.DECK_WIDTH * 0.5 + 0.15
	var ground := INF
	for corner: Vector3 in [Vector3(-half, 0, Layout.ABUTMENT_UNDER), Vector3(half, 0, Layout.ABUTMENT_UNDER),
			Vector3(-half, 0, -Layout.ABUTMENT_OUT), Vector3(half, 0, -Layout.ABUTMENT_OUT), Vector3.ZERO]:
		var p := frame * corner
		ground = minf(ground, Terrain.height_at(p.x, p.z))
	var bottom := ground - frame.origin.y - 0.35
	var st := Mesher.begin()
	var size := Vector3(half * 2.0, -bottom, Layout.ABUTMENT_OUT + Layout.ABUTMENT_UNDER)
	var centre := Vector3(0.0, bottom * 0.5, (Layout.ABUTMENT_UNDER - Layout.ABUTMENT_OUT) * 0.5)
	Mesher.box(st, Transform3D(frame.basis, frame * centre), size, 0.5)
	for along in [Layout.ABUTMENT_UNDER, -Layout.ABUTMENT_OUT * 0.5, -Layout.ABUTMENT_OUT]:
		for across in [-half, 0.0, half]:
			Footings.mark(frame * Vector3(across, 0.0, along), 0.45)
	Mesher.instance(group, "Abutments", Mesher.commit(st, Footings.material()))
	var top := PackedVector3Array()
	for corner: Vector3 in [Vector3(-half, 0, 0), Vector3(half, 0, 0), Vector3(half, 0, -Layout.ABUTMENT_OUT), Vector3(-half, 0, -Layout.ABUTMENT_OUT)]:
		top.append(frame * corner)
	Mesher.slab_collider(group, "Abutment", top, 0.45, 0.6)

## Where a route ends on a building's deck: [route, 0 for its start or 1 for its end, building]. The post's boardwalk
## comes in about 22 degrees aslant of its deck's edge, so its square-cut end left a wedge short of the deck at one
## corner (the rock under it and the end slab's slope, where walkers snagged); _deck_meet() boards it over.
const DECK_MEETS := [["post", 1, "correspondent_post"]]

## Decking flush with the deck from a route's end to the building deck's edge, over the wedge between them, with a
## flat collider on top, so the way on and off is level all across the boardwalk's width.
static func _deck_meet(group: Node3D, entry: Array) -> void:
	var route: Array = Layout.BOARDWALKS[entry[0]]
	var building: String = entry[2]
	var tip: Vector3 = route[0] if int(entry[1]) == 0 else route[-1]
	var next: Vector3 = route[1] if int(entry[1]) == 0 else route[-2]
	var along := Vector3(tip.x - next.x, 0.0, tip.z - next.z).normalized()
	var side := Vector3(-along.z, 0.0, along.x) * Layout.DECK_WIDTH * 0.5
	# In the building's frame: which edge of its deck the route runs into, and how far short of it each corner stops.
	var frame := Layout.building_transform(building)
	var inverse := frame.affine_inverse()
	var floor_entry: Array = (Layout.MODEL_FLOORS[building] as Array)[0]
	var rect: Rect2 = floor_entry[0]
	var d := inverse.basis * along
	var axis := 2 if absf(d.z) >= absf(d.x) else 0
	var heading := signf(d.z if axis == 2 else d.x)
	var edge := (rect.position.y if heading > 0.0 else rect.end.y) if axis == 2 else (rect.position.x if heading > 0.0 else rect.end.x)
	var corners: Array[Vector3] = [inverse * (tip + side), inverse * (tip - side)]
	var short: Array[float] = []
	for q: Vector3 in corners:
		short.append((edge - q[axis]) * heading)
	if maxf(short[0], short[1]) < 0.02:
		return
	var y := tip.y + 0.004
	var on_edge := func(q: Vector3) -> Vector3:
		var p := q
		p[axis] = edge
		var world := frame * p
		return Vector3(world.x, y, world.z)
	var to_world := func(q: Vector3) -> Vector3:
		var world := frame * q
		return Vector3(world.x, y, world.z)
	var top := PackedVector3Array()
	if short[0] > 0.0 and short[1] > 0.0:
		top = PackedVector3Array([to_world.call(corners[0]), to_world.call(corners[1]), on_edge.call(corners[1]), on_edge.call(corners[0])])
	else:
		# One corner already over the deck: the wedge runs from the other to where the route's end crosses the edge.
		var out := 0 if short[0] > 0.0 else 1
		var crossing: Vector3 = corners[0].lerp(corners[1], short[0] / (short[0] - short[1]))
		top = PackedVector3Array([to_world.call(corners[out]), on_edge.call(corners[out]), to_world.call(crossing)])
	var st := Mesher.begin()
	var a: Vector3 = top[0]
	var b: Vector3 = top[1]
	var c: Vector3 = top[2]
	var last: Vector3 = top[3] if top.size() > 3 else c
	Mesher.quad(st, a, b, c, last, Vector3.UP, Vector2(a.x, a.z) / BOARDS_TILE, Vector2(b.x, b.z) / BOARDS_TILE,
		Vector2(c.x, c.z) / BOARDS_TILE, Vector2(last.x, last.z) / BOARDS_TILE)
	# Its open sides (from the route's corner to the deck's edge) get a fascia, as the decks' edges have.
	var down := Vector3(0.0, -THICKNESS, 0.0)
	var centre := (a + b + c) / 3.0
	var open_sides := [[top[0], top[1]]] if top.size() == 3 else [[top[1], top[2]], [top[3], top[0]]]
	for open: Array in open_sides:
		var open_a: Vector3 = open[0]
		var open_b: Vector3 = open[1]
		var outward := Vector3(open_b.z - open_a.z, 0.0, open_a.x - open_b.x).normalized()
		if outward.dot((open_a + open_b) * 0.5 - centre) < 0.0:
			outward = -outward
		var run := open_a.distance_to(open_b)
		Mesher.quad(st, open_a + down, open_b + down, open_b, open_a, outward, Vector2(0, 0), Vector2(run, 0), Vector2(run, 0.2), Vector2(0, 0.2))
	Mesher.instance(group, "DeckMeet", Mesher.commit(st, Materials.decking()))
	Mesher.slab_collider(group, "DeckMeetWalk", top, 0.45, _chamfer(tip, tip))

## Where a route starts at the foot of one of the lodge's deck stairs: [route, 0 for its start or 1 for its end,
## building, marker, the stair's width, its run back from its foot] (tools/blender/nordic_lodge.py: the front stair
## 4 m wide, the side one 3 m, each four 0.32 m treads). Both stairs are wider than the deck, and the routes leave them
## aslant (the west one along the side stair's foot), so half the side stair came down onto the rock beside the
## deck's end and the front one onto a wedge of rock; the boardwalk's bed also cut the rock away under the treads.
const STAIR_MEETS := [["west", 0, "lodge", "Marker_StairEast", 3.0, 1.28], ["east", 0, "lodge", "Marker_StairFront", 4.0, 1.28]]
## How far at least the decking reaches out from a stair's foot.
const STAIR_MEET_OUT := 0.6

## Where a stair meet's decking lies: the stair's foot in the world (`out` away from the stair, `across` along its
## foot), the decking's reach along the foot (u0..u1) and out from it (0..far) round the route's end corners and the
## stair's width, its top's height `y`, and the route's end `tip`.
static func _stair_meet_area(entry: Array) -> Dictionary:
	var route_name: String = entry[0]
	var route: Array = Layout.BOARDWALKS[route_name]
	var building: String = entry[2]
	var marker: String = entry[3]
	var width: float = entry[4]
	var tip: Vector3 = route[0] if int(entry[1]) == 0 else route[-1]
	var next: Vector3 = route[1] if int(entry[1]) == 0 else route[-2]
	var frame := Layout.building_transform(building)
	var foot := Layout.model_point(building, Layout.MODEL_MARKERS[building][marker])
	var turned := frame.basis * Basis(Vector3.UP, deg_to_rad(float(Layout.MARKER_YAWS[marker])))
	var out := turned * Vector3.FORWARD
	out = Vector3(out.x, 0.0, out.z).normalized()
	var across := Vector3(-out.z, 0.0, out.x)
	var along := Vector3(tip.x - next.x, 0.0, tip.z - next.z).normalized()
	var side := Vector3(-along.z, 0.0, along.x) * Layout.DECK_WIDTH * 0.5
	var u0 := -width * 0.5
	var u1 := width * 0.5
	var far := STAIR_MEET_OUT
	for corner: Vector3 in [tip + side, tip - side]:
		var d := corner - foot
		u0 = minf(u0, d.dot(across))
		u1 = maxf(u1, d.dot(across))
		far = maxf(far, d.dot(out))
	var y := tip.y + 0.003 * Layout.BOARDWALKS.keys().find(route_name) + 0.004
	return {"foot": foot, "out": out, "across": across, "u0": u0, "u1": u1, "far": far, "y": y, "tip": tip}

## Decking flush with the route's end across the stair's whole foot, out to the deck's far corner, with a flat
## collider on top (the stair's own ramp collider comes down to it at its foot's level), so the way between the stair
## and the boardwalk is level wherever you step off; its open sides and a skirt under the stair go down to the rock.
static func _stair_meet(group: Node3D, entry: Array) -> void:
	var width: float = entry[4]
	var run: float = entry[5]
	var meet := _stair_meet_area(entry)
	var foot: Vector3 = meet["foot"]
	var out: Vector3 = meet["out"]
	var across: Vector3 = meet["across"]
	var u0: float = meet["u0"]
	var u1: float = meet["u1"]
	var far: float = meet["far"]
	var y: float = meet["y"]
	var tip: Vector3 = meet["tip"]
	var at := func(u: float, v: float, h: float) -> Vector3:
		var p := foot + across * u + out * v
		return Vector3(p.x, h, p.z)
	var top := PackedVector3Array([at.call(u0, 0.0, y), at.call(u1, 0.0, y), at.call(u1, far, y), at.call(u0, far, y)])
	var ground := INF
	for q: Vector3 in [at.call(u0, -run, 0.0), at.call(u1, -run, 0.0), at.call(u0, far, 0.0), at.call(u1, far, 0.0),
			at.call(0.0, 0.0, 0.0), at.call(u0, 0.0, 0.0), at.call(u1, 0.0, 0.0)]:
		ground = minf(ground, Terrain.height_at(q.x, q.z))
	var bottom := minf(y - THICKNESS, ground - 0.1)
	var st := Mesher.begin()
	var a: Vector3 = top[0]
	var b: Vector3 = top[1]
	var c: Vector3 = top[2]
	var d4: Vector3 = top[3]
	Mesher.quad(st, a, b, c, d4, Vector3.UP, Vector2(a.x, a.z) / BOARDS_TILE, Vector2(b.x, b.z) / BOARDS_TILE,
		Vector2(c.x, c.z) / BOARDS_TILE, Vector2(d4.x, d4.z) / BOARDS_TILE)
	# A fascia on its open sides (not the one against the stair's riser), down into the rock.
	var down := Vector3(0.0, bottom - y, 0.0)
	var centre := (a + b + c + d4) * 0.25
	for open: Array in [[b, c], [c, d4], [d4, a]]:
		var open_a: Vector3 = open[0]
		var open_b: Vector3 = open[1]
		var outward := Vector3(open_b.z - open_a.z, 0.0, open_a.x - open_b.x).normalized()
		if outward.dot((open_a + open_b) * 0.5 - centre) < 0.0:
			outward = -outward
		var length := open_a.distance_to(open_b)
		Mesher.quad(st, open_a + down, open_b + down, open_b, open_a, outward, Vector2(0, 0), Vector2(length, 0),
			Vector2(length, -down.y), Vector2(0, -down.y))
	# The skirt: the stair's treads stand on timber down to 0.16 m under its foot; under them, down into the rock.
	var skirt_top := foot.y - 0.14
	if bottom < skirt_top:
		var middle: Vector3 = at.call(0.0, -run * 0.5, (skirt_top + bottom) * 0.5)
		Mesher.box(st, Transform3D(Basis.looking_at(out, Vector3.UP), middle), Vector3(width, skirt_top - bottom, run), 0.5)
	Mesher.instance(group, "StairMeet", Mesher.commit(st, Materials.decking()))
	Mesher.slab_collider(group, "StairMeetWalk", top, 0.45, _chamfer(tip, tip))

## The segments' posts reach 3 m under their deck (W2's pieces); over deeper water they would stop in it. Each foot
## (a vertex that low) goes on down to 0.3 m into the rock or the sea floor under it.
static func _grounded_posts(mesh: ArrayMesh, route: Array) -> ArrayMesh:
	var result := ArrayMesh.new()
	for surface in mesh.get_surface_count():
		var arrays := mesh.surface_get_arrays(surface)
		var vertices: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
		var changed := false
		for k in vertices.size():
			var v := vertices[k]
			# A post's foot is near 3 m under the deck over it (a deck's own frame is 0.25 m deep).
			var deck := Terrain.deck_height(Vector2(v.x, v.z))
			if deck > -INF and v.y < deck - 2.5:
				var foot := Terrain.height_at(v.x, v.z) - 0.3
				if foot < v.y:
					vertices[k] = Vector3(v.x, foot, v.z)
					changed = true
				elif foot > v.y + 0.3 and k % 4 == 0:
					# A post on land: bedded in the rock (Footings.feet).
					Footings.mark(Vector3(v.x, foot, v.z), 0.3)
		if changed:
			arrays[Mesh.ARRAY_VERTEX] = vertices
		result.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
		result.surface_set_material(surface, mesh.surface_get_material(surface))
	return result

static func _on_rock(at: Vector3) -> bool:
	return Terrain.height_at(at.x, at.z) > Layout.SEA_LEVEL + 0.3

## A boardwalk's colliders are pieces at most this long.
const SLAB := 2.5

## How far a piece of deck's collider slopes out past its edge: 0.8 m where the rock is under all of it and on both
## sides (so the ground beside it meets the slope), a few centimetres anywhere near water (so nobody stands on air
## beside it, or slides off a slope into the sea).
static func _chamfer(a: Vector3, b: Vector3) -> float:
	var along := Vector3(b.x - a.x, 0.0, b.z - a.z).normalized()
	var side := Vector3(-along.z, 0.0, along.x) * (Layout.DECK_WIDTH * 0.5 + 0.8)
	for t in [0.0, 0.5, 1.0]:
		var p := a.lerp(b, t)
		for offset in [Vector3.ZERO, side, -side]:
			var q: Vector3 = p + offset
			if Terrain.height_at(q.x, q.z) < Layout.SEA_LEVEL + 0.3:
				return 0.04
	return 0.8

static func _extended(a: Vector3, b: Vector3, lift: float, before: float, after: float) -> PackedVector3Array:
	var along := Vector3(b.x - a.x, 0.0, b.z - a.z).normalized()
	var run := maxf(Vector2(b.x - a.x, b.z - a.z).length(), 0.001)
	var slope := (b.y - a.y) / run
	var a2 := a - along * before - Vector3(0, slope * before, 0) + Vector3(0, lift, 0)
	var b2 := b + along * after + Vector3(0, slope * after, 0) + Vector3(0, lift, 0)
	var side := Vector3(-along.z, 0.0, along.x) * Layout.DECK_WIDTH * 0.5
	return PackedVector3Array([a2 - side, b2 - side, b2 + side, a2 + side])

## The left and right edge points at each node of a route, mitred at the joints.
static func _edges(route: Array, half: float) -> Array:
	var left: Array[Vector3] = []
	var right: Array[Vector3] = []
	for i in route.size():
		var p: Vector3 = route[i]
		var d_in := Vector3.ZERO
		var d_out := Vector3.ZERO
		if i > 0:
			var q: Vector3 = route[i - 1]
			d_in = Vector3(p.x - q.x, 0, p.z - q.z).normalized()
		if i < route.size() - 1:
			var q: Vector3 = route[i + 1]
			d_out = Vector3(q.x - p.x, 0, q.z - p.z).normalized()
		var perp_in := Vector3(-d_in.z, 0, d_in.x)
		var perp_out := Vector3(-d_out.z, 0, d_out.x)
		var miter := (perp_in + perp_out).normalized() if i > 0 and i < route.size() - 1 else (perp_out if i == 0 else perp_in)
		var reference := perp_out if i == 0 else perp_in
		var length := half / maxf(miter.dot(reference), 0.4)
		left.append(p + miter * length)
		right.append(p - miter * length)
	return [left, right]

static func _draw_route(group: Node3D, route: Array, lift: float) -> void:
	var deck := Mesher.begin()
	var timber := Mesher.begin()
	var edges := _edges(route, Layout.DECK_WIDTH * 0.5)
	var left: Array = edges[0]
	var right: Array = edges[1]
	var along := 0.0
	var up := Vector3(0, lift, 0)
	for i in route.size() - 1:
		var a: Vector3 = route[i]
		var b: Vector3 = route[i + 1]
		var run := Vector2(b.x - a.x, b.z - a.z).length()
		var u0 := along / BOARDS_TILE
		var u1 := (along + run) / BOARDS_TILE
		var la: Vector3 = left[i] + up
		var lb: Vector3 = left[i + 1] + up
		var ra: Vector3 = right[i] + up
		var rb: Vector3 = right[i + 1] + up
		var v := Layout.DECK_WIDTH / ACROSS_TILE
		Mesher.quad(deck, ra, rb, lb, la, Vector3.UP, Vector2(u0, 0), Vector2(u1, 0), Vector2(u1, v), Vector2(u0, v))
		var down := Vector3(0, -THICKNESS, 0)
		# The underside and the fascias.
		Mesher.quad(timber, ra + down, la + down, lb + down, rb + down, Vector3.DOWN, Vector2(0, 0), Vector2(2, 0), Vector2(2, run), Vector2(0, run))
		var side := Vector3(-(b.z - a.z), 0, b.x - a.x).normalized()
		Mesher.quad(timber, la + down, lb + down, lb, la, side, Vector2(0, 0), Vector2(run, 0), Vector2(run, 0.2), Vector2(0, 0.2))
		Mesher.quad(timber, rb + down, ra + down, ra, rb, -side, Vector2(0, 0), Vector2(run, 0), Vector2(run, 0.2), Vector2(0, 0.2))
		# Posts in pairs with a bearer across under the deck, down to the rock or into the sea floor.
		var count := maxi(1, int(round(run / POST_SPACING)))
		for k in range(0 if i == 0 else 1, count + 1):
			var t := float(k) / count
			var centre := a.lerp(b, t) + up
			var across := side * (Layout.DECK_WIDTH * 0.5 - 0.12)
			var under := centre - Vector3(0, THICKNESS, 0)
			for s: float in [-1.0, 1.0]:
				var foot := centre + across * s
				var ground := Terrain.height_at(foot.x, foot.z)
				if under.y - ground < 0.12:
					continue
				Mesher.post(timber, Vector3(foot.x, maxf(ground - 0.5, Terrain.SEA_FLOOR), foot.z), Vector3(foot.x, under.y, foot.z), POST_RADIUS)
			var bearer := Transform3D(Basis.looking_at(side, Vector3.UP), under - Vector3(0, 0.08, 0))
			Mesher.box(timber, bearer, Vector3(0.12, 0.16, Layout.DECK_WIDTH + 0.1))
		along += run
	var deck_mesh := Mesher.commit(deck, Materials.decking())
	var timber_mesh := Mesher.commit(timber, Materials.timber())
	if deck_mesh:
		Mesher.instance(group, "Deck", deck_mesh)
	if timber_mesh:
		Mesher.instance(group, "Frame", timber_mesh)

## Low lanterns along a route (03, 04, 06: a glass lantern glowing warm on a short timber post, its light pooling on
## the boards and caught in the water), set to a rhythm rather than a runway (art_direction.md action 10): a pair
## framing each threshold where a route arrives somewhere (a stair's foot, a deck, the landing, the islet's rock: a
## route's end that no other route shares), and between them one every LANTERN_SPACING metres on alternating sides
## over land, every WATER_SPACING over open water, none within THRESHOLD_CLEAR of a pair. A junction gets none of its
## own. Each has a small warm light that shines only near the player (distance fade), so the lamps cost what the few
## round you do.
const WATER_SPACING := 17.0
## A threshold's pair stands this far in from the route's end (past its joint), and the single lanterns keep this far
## from a pair.
const THRESHOLD_IN := 1.4
const THRESHOLD_CLEAR := 5.0

static func _lanterns(group: Node3D, route: Array, branch: bool) -> int:
	var lamps := _Lamps.new()
	var total := 0.0
	for i in route.size() - 1:
		total += Vector2(route[i + 1].x - route[i].x, route[i + 1].z - route[i].z).length()
	# The thresholds: the route's ends that no other route shares (a junction is not somewhere you arrive).
	var stops: Array[float] = []
	for end in [0, route.size() - 1]:
		if not _shared(route, route[end]):
			var reach := joint_reach(route[end]) if has_landing(route[end]) else 0.0
			var at := THRESHOLD_IN + reach if end == 0 else total - THRESHOLD_IN - reach
			if not _stair_pair(lamps, group, route, end):
				_place(lamps, group, route, at, 1.0)
				_place(lamps, group, route, at, -1.0)
			stops.append(at)
	var side_sign := 1.0
	var next := LANTERN_SPACING * (0.5 if branch else 0.25)
	while next < total:
		var clear := true
		for at in stops:
			if absf(next - at) < THRESHOLD_CLEAR:
				clear = false
		var spot := _along(route, next)
		var over_water := Terrain.height_at(spot.x, spot.z) < 0.0
		if clear and _place(lamps, group, route, next, side_sign):
			side_sign = -side_sign
		next += WATER_SPACING if over_water else LANTERN_SPACING
	lamps.finish(group)
	return lamps.count

## Where the route's end `end` is the foot of one of the lodge's stairs (STAIR_MEETS), its threshold pair stands either
## side of the stair, on the front corners of the decking across its foot: the pair a route's own edges would get falls
## in the side stair's treads, since the west route leaves it along its foot. Whether it was placed.
const STAIR_LAMP_IN := 0.15

static func _stair_pair(lamps: _Lamps, group: Node3D, route: Array, end: int) -> bool:
	for entry: Array in STAIR_MEETS:
		if Layout.BOARDWALKS[entry[0]] != route or (int(entry[1]) == 0) != (end == 0):
			continue
		var meet := _stair_meet_area(entry)
		var foot: Vector3 = meet["foot"]
		var half := float(entry[4]) * 0.5 - STAIR_LAMP_IN
		var v: float = meet["far"] - STAIR_LAMP_IN
		for u in [-half, half]:
			var p: Vector3 = foot + (meet["across"] as Vector3) * u + (meet["out"] as Vector3) * v
			lamps.add(group, Vector3(p.x, float(meet["y"]) + 0.003, p.z))
		return true
	return false

## Whether another route passes through `point` (a junction).
static func _shared(route: Array, point: Vector3) -> bool:
	for other: Array in Layout.BOARDWALKS.values():
		if other == route:
			continue
		for p: Vector3 in other:
			if Vector2(p.x - point.x, p.z - point.z).length() < 0.5:
				return true
	return false

## The route's centre line `distance` metres along it (flat; its height from the points).
static func _along(route: Array, distance: float) -> Vector3:
	var left := distance
	for i in route.size() - 1:
		var a: Vector3 = route[i]
		var b: Vector3 = route[i + 1]
		var run := Vector2(b.x - a.x, b.z - a.z).length()
		if left <= run or i == route.size() - 2:
			return a.lerp(b, clampf(left / maxf(run, 0.001), 0.0, 1.0))
		left -= run
	return route[route.size() - 1]

## A lantern `distance` metres along the route at its edge on `side` (1 its left, -1 its right), on the deck's own
## height there; none on a joint (its curve may leave the way's straight line). Whether it was placed.
static func _place(lamps: _Lamps, group: Node3D, route: Array, distance: float, side: float) -> bool:
	var along := 0.0
	for i in route.size() - 1:
		var a: Vector3 = route[i]
		var b: Vector3 = route[i + 1]
		var run := Vector2(b.x - a.x, b.z - a.z).length()
		if distance > along + run and i < route.size() - 2:
			along += run
			continue
		var reach_a := joint_reach(a) if i > 0 or has_landing(a) else 0.0
		var reach_b := joint_reach(b) if i < route.size() - 2 or has_landing(b) else 0.0
		var t := distance - along
		if t < reach_a + 0.25 or run - t < reach_b + 0.25:
			return false
		var at := a.lerp(b, t / run)
		var span := _leg_span(route, i)
		var s0: Vector3 = span[0]
		var s1: Vector3 = span[1]
		var flat := Vector2(s1.x - s0.x, s1.z - s0.z)
		var k := clampf(Vector2(at.x - s0.x, at.z - s0.z).dot(flat) / maxf(flat.length_squared(), 0.001), 0.0, 1.0)
		at.y = lerpf(s0.y, s1.y, k) + 0.003
		var dir := Vector3(b.x - a.x, 0, b.z - a.z).normalized()
		lamps.add(group, at + Vector3(-dir.z, 0, dir.x) * side * (Layout.DECK_WIDTH * 0.5 - 0.1))
		return true
	return false

## The same lanterns beside the footpaths on the main island (Layout.PATHS), every PATH_LANTERN_SPACING metres on
## alternating sides, standing on the rock.
const PATH_LANTERN_SPACING := 11.0

static func _path_lanterns(root: Node3D) -> int:
	var group := Node3D.new()
	group.name = "PathLanterns"
	root.add_child(group)
	var lamps := _Lamps.new()
	var side_sign := 1.0
	for route_name: String in Layout.PATHS:
		var route: Array = Layout.PATHS[route_name]
		var next := PATH_LANTERN_SPACING * 0.5
		var along := 0.0
		for i in route.size() - 1:
			var a: Vector2 = route[i]
			var b: Vector2 = route[i + 1]
			var run := a.distance_to(b)
			var dir := (b - a).normalized()
			var side := Vector2(-dir.y, dir.x)
			while next <= along + run:
				var p := a.lerp(b, (next - along) / run) + side * side_sign * (Layout.PATH_WIDTH * 0.5 + 0.35)
				lamps.add(group, Vector3(p.x, Terrain.height_at(p.x, p.y) - 0.04, p.y))
				side_sign = -side_sign
				next += PATH_LANTERN_SPACING
			along += run
	lamps.finish(group)
	return lamps.count

## The same lanterns on the cliff's stair (art_direction.md batch 2, action 7: the stair's views had nothing warm in
## them, and at dusk the climb had no light): one at its foot and one in the far corner of each turn's landing against
## the rock, where the way turns, so each flight climbs toward a lantern (Layout.stair_landings()).
static func _stair_lanterns(root: Node3D) -> int:
	var group := Node3D.new()
	group.name = "StairLanterns"
	root.add_child(group)
	var lamps := _Lamps.new()
	var landings := Layout.stair_landings()
	for j in landings.size() - 1:
		var rect: Rect2 = landings[j]["rect"]
		var y: float = landings[j]["y"]
		if j == 0:
			lamps.add(group, Vector3(rect.end.x - 0.2, y, rect.end.y - 0.35))
		else:
			var far_z := rect.position.y + 0.2 if j % 2 == 1 else rect.end.y - 0.2
			lamps.add(group, Vector3(rect.position.x + 0.2, y, far_z))
	lamps.finish(group)
	return lamps.count

## Builds the lanterns: square posts of weathered timber like the decking, merged; each lantern a box of frosted glass
## in the lamps' warm glow (merged) inside a black steel frame (corner bars, a base plate and an overhanging cap,
## merged); and a light in each (`LampLight*`, Quality.is_lamp: the light's `lamps` share sets its energy), low and short,
## so it pools on the boards round it and is caught in the water, dimmer than the windows and the amber ask lamps.
class _Lamps:
	extends RefCounted
	const POST := 0.46
	const POST_HALF := 0.05
	const GLASS := 0.2
	const GLASS_HALF := 0.075
	var wood := Mesher.begin()
	var frame := Mesher.begin()
	var lens := Mesher.begin()
	var count := 0

	func add(group: Node3D, base: Vector3) -> void:
		Mesher.block(wood, base + Vector3(-POST_HALF, -0.08, -POST_HALF), base + Vector3(POST_HALF, POST, POST_HALF), 0.5)
		var low := base + Vector3(0, POST, 0)
		var g := GLASS_HALF
		Mesher.block(frame, low + Vector3(-g - 0.012, 0.0, -g - 0.012), low + Vector3(g + 0.012, 0.018, g + 0.012))
		Mesher.block(lens, low + Vector3(-g, 0.018, -g), low + Vector3(g, 0.018 + GLASS, g))
		for corner in [Vector2(-1, -1), Vector2(1, -1), Vector2(1, 1), Vector2(-1, 1)]:
			var c := Vector3(corner.x * g, 0.0, corner.y * g)
			Mesher.block(frame, low + c + Vector3(-0.009, 0.018, -0.009), low + c + Vector3(0.009, 0.018 + GLASS, 0.009))
		var top := low + Vector3(0, 0.018 + GLASS, 0)
		Mesher.block(frame, top + Vector3(-g - 0.03, 0.0, -g - 0.03), top + Vector3(g + 0.03, 0.022, g + 0.03))
		Mesher.block(frame, top + Vector3(-g * 0.6, 0.022, -g * 0.6), top + Vector3(g * 0.6, 0.05, g * 0.6))
		var light := OmniLight3D.new()
		light.name = "LampLight%d" % group.get_child_count()
		light.position = low + Vector3(0, 0.018 + GLASS * 0.5, 0)
		light.light_color = Color("ffb868")
		light.light_energy = 1.4
		light.omni_range = 5.5
		light.omni_attenuation = 1.4
		light.shadow_enabled = false
		light.light_specular = 0.5
		# Only the lamps in sight light anything: further off the lantern's glow alone carries.
		light.distance_fade_enabled = true
		light.distance_fade_begin = Materials.LAMP_FADE
		light.distance_fade_length = Materials.LAMP_FADE_LENGTH
		group.add_child(light)
		count += 1

	func finish(group: Node3D) -> void:
		var wood_mesh := Mesher.commit(wood, Materials.decking())
		var frame_mesh := Mesher.commit(frame, Materials.black_steel())
		var lens_mesh := Mesher.commit(lens, Materials.glow("lamp"))
		if wood_mesh:
			Mesher.instance(group, "LanternPosts", wood_mesh, false)
		if frame_mesh:
			Mesher.instance(group, "Lanterns", frame_mesh, false)
		if lens_mesh:
			var glow := Mesher.instance(group, "LanternGlow", lens_mesh, false)
			Materials.mark_glow(glow, "lamp", 2.2)
