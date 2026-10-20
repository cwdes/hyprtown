extends RefCounted
## Bake-time: where the residents may walk: one `NavigationRegion3D` (`Environment/Navigation`) baked from
## the static colliders, over Layout.REACH from just above the sea to over the ledge. The world is not in a SceneTree
## while it bakes, so the colliders are read by hand (each shape as triangles, placed by its transform relative to the
## world root) instead of by the server's parser. Only what joins the lodge's arrival is kept
## (the bare skerries and the tops of rails drop out), so a closest point is always floor someone can reach. Walkers
## stand on its height (scripts/walker.gd: a world whose floors are not all at y = 0 says so in its `level` metadata).
const Layout = preload("res://scripts/nordic/layout.gd")

## A body's radius and height: the player's capsule (0.3 by 1.7), so agents fit wherever the player does.
const AGENT_RADIUS := 0.3
const AGENT_HEIGHT := 1.7
## 5 cm cells: the radius is a whole number of cells and the narrow ways stay open. The navigation map's cells must be
## the same size: project.godot sets navigation/3d/default_cell_size and default_cell_height.
const CELL_SIZE := 0.05
const CELL_HEIGHT := 0.05

## How many polygons a path query searches at most (Godot's default, which the walkers' map_get_path uses).
const SEARCH_LIMIT := 4096

static func build(world: Node3D) -> NavigationRegion3D:
	var mesh := NavigationMesh.new()
	mesh.agent_radius = AGENT_RADIUS
	mesh.agent_height = AGENT_HEIGHT
	mesh.agent_max_climb = 0.1
	# W2's stairs are ramps of up to 37 degrees (DECISIONS 63); the cliff's stair's about 34 (Layout.stair_pitch()).
	mesh.agent_max_slope = 38.0
	mesh.cell_size = CELL_SIZE
	mesh.cell_height = CELL_HEIGHT
	# Few polygons: Godot makes a polygon of every triangle of the bake's detail mesh, and a path query searches at
	# most 4096 polygons (NavigationPathQueryParameters3D.path_search_max_polygons, which map_get_path uses), so over
	# rough rock the default detail (a sample every 30 cm, 5 cm error) made some 12,000 and a walk from the lodge to
	# the cliff house gave up half way, at the west boardwalk. Detail every 2 m within 20 cm, contours (round trunks,
	# rocks and rails) within 25 cm and small regions merged keep the whole world, forest included, to about 3,100, so
	# every query finishes. (In cells of CELL_SIZE: 5 cm.)
	mesh.detail_sample_distance = 40.0
	mesh.detail_sample_max_error = 4.0
	mesh.edge_max_error = 5.0
	mesh.region_merge_size = 400.0
	mesh.region_min_size = 8.0
	var reach := Layout.REACH
	mesh.filter_baking_aabb = AABB(Vector3(reach.position.x, Layout.SEA_LEVEL + 0.1, reach.position.y),
		Vector3(reach.size.x, Layout.LEDGE_Y + 4.0 - Layout.SEA_LEVEL, reach.size.y))
	mesh.filter_low_hanging_obstacles = true
	mesh.filter_ledge_spans = true
	mesh.filter_walkable_low_height_spans = true
	var source := NavigationMeshSourceGeometryData3D.new()
	var shapes := 0
	for body: StaticBody3D in world.find_children("*", "StaticBody3D", true, false):
		# Grant architecture comes and goes with the charter: never a way anyone relies on.
		if _under_grants(body, world):
			continue
		for child in body.get_children():
			var collision := child as CollisionShape3D
			if collision == null or collision.disabled or collision.shape == null:
				continue
			if add_collider(source, body, collision, relative(collision, world)):
				shapes += 1
	NavigationServer3D.bake_from_source_geometry_data(mesh, source)
	var baked := mesh.get_polygon_count()
	# Kept from a boardwalk junction over open water (keep_floor matches its start in plan, and nothing stands over it
	# there, as the lodge's roof stands over its deck): everything joined to it, the lodge's deck included.
	var junction: Vector3 = Layout.BOARDWALKS["hall"][0]
	var kept := keep_floor(mesh, junction)
	var region := NavigationRegion3D.new()
	region.name = "Navigation"
	region.navigation_mesh = mesh
	world.add_child(region)
	print("Nordic navigation: %d collider shapes, %d polygons baked, %d kept (%.0f m2 of floor)." % [shapes, baked, kept, area(mesh)])
	if kept > SEARCH_LIMIT:
		push_warning("Nordic navigation: %d polygons, more than a path query searches (%d): long walks may stop short." % [kept, SEARCH_LIMIT])
	check_beats(world)
	return region

## One collider into the bake's source. A boardwalk's deck slab (Mesher.slab_collider: "Walk", "Landing" and "Joint"
## pieces) goes in as the boards are drawn, its top straight down, not as its chamfered hull: the hull slopes out 0.8 m
## onto the rock beside the boards so the player can step on from anywhere, which made the mesh a ramp of air that
## walkers floated up and down beside the deck (DECISIONS 132). Walkers get on and off the boards where the boards
## meet the ground: a route's ends on the rock (its last slab, `way_on`, keeps its slope), the abutments, the landings
## and stair feet, and the steps laid for it (Layout.DECK_STEPS, the footpaths' steps).
static func add_collider(source: NavigationMeshSourceGeometryData3D, body: StaticBody3D, collision: CollisionShape3D, at: Transform3D) -> bool:
	var hull := collision.shape as ConvexPolygonShape3D
	var label := String(body.name)
	if hull != null and (label.begins_with("Walk") or label.begins_with("Landing") or label.begins_with("Joint")) \
			and _in_boardwalks(body) and not body.get_meta("way_on", false) and hull.points.size() >= 6 and hull.points.size() % 2 == 0:
		var top := PackedVector3Array()
		for k in range(0, hull.points.size(), 2):
			top.append(hull.points[k])
		var low := INF
		for point in hull.points:
			low = minf(low, point.y)
		source.add_faces(deck_prism(top, low), at)
		return true
	return add_shape(source, collision.shape, at)

## The upright prism under a deck's top corners (in order round it) down to `low`: its top, sides and bottom.
static func deck_prism(top: PackedVector3Array, low: float) -> PackedVector3Array:
	var faces := PackedVector3Array()
	var count := top.size()
	var centre := Vector3.ZERO
	for p in top:
		centre += p
	centre /= count
	# Wound so the top faces up whichever way round the corners go.
	var normal := (top[1] - top[0]).cross(top[2] - top[0])
	var upward := normal.y < 0.0
	for k in range(1, count - 1):
		if upward:
			faces.append_array([top[0], top[k], top[k + 1]])
		else:
			faces.append_array([top[0], top[k + 1], top[k]])
	for k in count:
		var a := top[k]
		var b := top[(k + 1) % count]
		var a0 := Vector3(a.x, low, a.z)
		var b0 := Vector3(b.x, low, b.z)
		faces.append_array([a, b, b0, a, b0, a0] if upward else [a, b0, b, a, a0, b0])
	return faces

static func _in_boardwalks(node: Node) -> bool:
	var walk := node.get_parent()
	while walk != null:
		if walk.name == "Boardwalks":
			return true
		walk = walk.get_parent()
	return false

static func _under_grants(node: Node, world: Node) -> bool:
	var walk := node.get_parent()
	while walk != null and walk != world:
		if walk.name == "Grants":
			return true
		walk = walk.get_parent()
	return false

# ---- the bake's helpers -------------------------------------------------------------------------------------------

## `node`'s transform relative to `root`, multiplied up the parent chain (the world is not in a tree yet).
static func relative(node: Node, root: Node) -> Transform3D:
	var result := Transform3D.IDENTITY
	var walk: Node = node
	while walk != null and walk != root:
		if walk is Node3D:
			result = (walk as Node3D).transform * result
		walk = walk.get_parent()
	return result

## One collision shape as triangles. Returns false for a shape it cannot read.
static func add_shape(source: NavigationMeshSourceGeometryData3D, shape: Shape3D, at: Transform3D) -> bool:
	if shape is BoxShape3D:
		var box := BoxMesh.new()
		box.size = (shape as BoxShape3D).size
		source.add_mesh_array(box.get_mesh_arrays(), at)
	elif shape is CylinderShape3D:
		add_cylinder(source, at, (shape as CylinderShape3D).radius, (shape as CylinderShape3D).height)
	elif shape is CapsuleShape3D:
		var capsule := CapsuleMesh.new()
		capsule.radius = (shape as CapsuleShape3D).radius
		capsule.height = (shape as CapsuleShape3D).height
		capsule.radial_segments = 12
		capsule.rings = 2
		source.add_mesh_array(capsule.get_mesh_arrays(), at)
	elif shape is SphereShape3D:
		var sphere := SphereMesh.new()
		sphere.radius = (shape as SphereShape3D).radius
		sphere.height = sphere.radius * 2.0
		sphere.radial_segments = 12
		sphere.rings = 6
		source.add_mesh_array(sphere.get_mesh_arrays(), at)
	elif shape is ConcavePolygonShape3D:
		source.add_faces((shape as ConcavePolygonShape3D).get_faces(), at)
	elif shape is ConvexPolygonShape3D:
		var points := (shape as ConvexPolygonShape3D).points
		# A small hull as it is (a stair's ramp slopes, so residents walk up it); a large one, the level's own pieces
		# that follow its outline, as the upright prism of its footprint.
		source.add_faces(hull_faces(points) if points.size() <= HULL_POINTS else prism(points), at)
	else:
		return false
	return true

static func add_cylinder(source: NavigationMeshSourceGeometryData3D, at: Transform3D, radius: float, height: float) -> void:
	var cylinder := CylinderMesh.new()
	cylinder.top_radius = radius
	cylinder.bottom_radius = radius
	cylinder.height = height
	cylinder.radial_segments = 16
	cylinder.rings = 0
	source.add_mesh_array(cylinder.get_mesh_arrays(), at)

## Hulls with at most this many points are baked as their own faces; larger ones as prisms.
const HULL_POINTS := 24

## The faces of the convex hull of `points` (a few dozen at most), each turned outward: every triple of points whose
## plane has all the others on one side. Coplanar points give a face more than once, which the bake doesn't mind.
static func hull_faces(points: PackedVector3Array) -> PackedVector3Array:
	var faces := PackedVector3Array()
	var count := points.size()
	var centre := Vector3.ZERO
	for p in points:
		centre += p
	centre /= maxf(count, 1)
	for i in count:
		for j in range(i + 1, count):
			for k in range(j + 1, count):
				var normal := (points[j] - points[i]).cross(points[k] - points[i])
				if normal.length_squared() < 1e-10:
					continue
				normal = normal.normalized()
				var outside := 0
				var inside := 0
				for m in count:
					var d := normal.dot(points[m] - points[i])
					if d > 1e-4:
						outside += 1
					elif d < -1e-4:
						inside += 1
					if outside > 0 and inside > 0:
						break
				if outside > 0 and inside > 0:
					continue
				# Wound as the bake reads a face's front (as prism() winds its tops): (v2 - v0) x (v1 - v0) points
				# outward, away from the hull's middle.
				if normal.dot(centre - points[i]) > 0.0:
					faces.append_array([points[i], points[j], points[k]])
				else:
					faces.append_array([points[i], points[k], points[j]])
	return faces

## A convex hull as the upright prism of its footprint: the level's large pieces stand on nothing.
static func prism(points: PackedVector3Array) -> PackedVector3Array:
	var flat := PackedVector2Array()
	var low := INF
	var high := -INF
	for point in points:
		flat.append(Vector2(point.x, point.z))
		low = minf(low, point.y)
		high = maxf(high, point.y)
	var hull := Geometry2D.convex_hull(flat)
	var faces := PackedVector3Array()
	# convex_hull closes the loop (last point == first).
	var count := hull.size() - 1
	if count < 3:
		return faces
	for index in count:
		var a := hull[index]
		var b := hull[index + 1]
		var a0 := Vector3(a.x, low, a.y)
		var b0 := Vector3(b.x, low, b.y)
		var a1 := Vector3(a.x, high, a.y)
		var b1 := Vector3(b.x, high, b.y)
		faces.append_array([a0, b0, b1, a0, b1, a1])
	for index in range(1, count - 1):
		faces.append_array([Vector3(hull[0].x, high, hull[0].y), Vector3(hull[index].x, high, hull[index].y), Vector3(hull[index + 1].x, high, hull[index + 1].y)])
		faces.append_array([Vector3(hull[0].x, low, hull[0].y), Vector3(hull[index + 1].x, low, hull[index + 1].y), Vector3(hull[index].x, low, hull[index].y)])
	return faces

## Keeps the polygons joined to `start` (edges shared by position: the baked polygons do not share vertex
## indices) and drops everything else. Returns how many are kept.
static func keep_floor(mesh: NavigationMesh, start: Vector3) -> int:
	var vertices := mesh.get_vertices()
	var polygons: Array[PackedInt32Array] = []
	for index in mesh.get_polygon_count():
		polygons.append(mesh.get_polygon(index))
	# Edges by position: polygon -> neighbours through a shared edge.
	var owners := {}
	for index in polygons.size():
		var polygon := polygons[index]
		for corner in polygon.size():
			var key := edge_key(vertices[polygon[corner]], vertices[polygon[(corner + 1) % polygon.size()]])
			if not owners.has(key):
				owners[key] = []
			owners[key].append(index)
	var first := -1
	var best := INF
	for index in polygons.size():
		var centre := Vector3.ZERO
		for vertex in polygons[index]:
			centre += vertices[vertex]
		centre /= polygons[index].size()
		var distance := Vector2(centre.x - start.x, centre.z - start.z).length()
		if distance < best:
			best = distance
			first = index
	var reached := {first: true}
	var queue := [first]
	while not queue.is_empty():
		var index: int = queue.pop_back()
		var polygon := polygons[index]
		for corner in polygon.size():
			var key := edge_key(vertices[polygon[corner]], vertices[polygon[(corner + 1) % polygon.size()]])
			for other: int in owners[key]:
				if not reached.has(other):
					reached[other] = true
					queue.append(other)
	# Rebuild with only the vertices the kept polygons use.
	var remap := {}
	var kept_vertices := PackedVector3Array()
	var kept: Array[PackedInt32Array] = []
	for index in polygons.size():
		if not reached.has(index):
			continue
		var polygon := PackedInt32Array()
		for vertex in polygons[index]:
			if not remap.has(vertex):
				remap[vertex] = kept_vertices.size()
				kept_vertices.append(vertices[vertex])
			polygon.append(remap[vertex])
		kept.append(polygon)
	mesh.clear_polygons()
	mesh.set_vertices(kept_vertices)
	for polygon in kept:
		mesh.add_polygon(polygon)
	return kept.size()

## The same edge from either side, as a string of its rounded end points in a fixed order.
static func edge_key(a: Vector3, b: Vector3) -> String:
	# Height counts: floors stacked over each other (a loft over a hall) share edges in plan, not in space.
	var ka := "%d,%d,%d" % [roundi(a.x * 100.0), roundi(a.y * 100.0), roundi(a.z * 100.0)]
	var kb := "%d,%d,%d" % [roundi(b.x * 100.0), roundi(b.y * 100.0), roundi(b.z * 100.0)]
	return ka + "|" + kb if ka < kb else kb + "|" + ka

## Floor area covered, in square metres (for the bake's report).
static func area(mesh: NavigationMesh) -> float:
	var vertices := mesh.get_vertices()
	var total := 0.0
	for index in mesh.get_polygon_count():
		var polygon := mesh.get_polygon(index)
		for corner in range(1, polygon.size() - 1):
			var a := vertices[polygon[0]]
			var b := vertices[polygon[corner]]
			var c := vertices[polygon[corner + 1]]
			total += absf((b.x - a.x) * (c.z - a.z) - (c.x - a.x) * (b.z - a.z)) * 0.5
	return total

## Warns about any of the beats (the spots residents stroll between at home: `<place>/Beats`, scripts/nordic/nordic.gd)
## that is off the walkable floor (the navigation mesh, when it was built first).
static func check_beats(world: Node3D) -> void:
	var region := world.get_node_or_null("Navigation") as NavigationRegion3D
	if region == null:
		return
	var mesh := region.navigation_mesh
	var vertices := mesh.get_vertices()
	var off := 0
	var total := 0
	for beats: Node3D in world.find_children("Beats", "Node3D", true, false):
		for spot: Node3D in beats.get_children():
			total += 1
			var at := relative(spot, world).origin
			if not on_mesh(mesh, vertices, Vector2(at.x, at.z)):
				off += 1
				push_warning("Beats: %s is off the walkable floor at (%.2f, %.2f)." % [world.get_path_to(spot), at.x, at.z])
	print("Beats: %d spots, %d off the walkable floor" % [total, off])

static func on_mesh(mesh: NavigationMesh, vertices: PackedVector3Array, point: Vector2) -> bool:
	for index in mesh.get_polygon_count():
		var polygon := mesh.get_polygon(index)
		var outline := PackedVector2Array()
		for vertex in polygon:
			outline.append(Vector2(vertices[vertex].x, vertices[vertex].z))
		if Geometry2D.is_point_in_polygon(point, outline):
			return true
	return false

# ---- at runtime --------------------------------------------------------------------------------------------------

## Runtime (DECISIONS 132): the rooms' furniture is added when the world loads (scripts/nordic/interiors/), after the
## bake, so the baked mesh runs through the sofas, the hall's benches and the post's desk, and a walk across a room went
## through them. Once the rooms are furnished this bakes the mesh again from every collider then in the world (the
## furniture's included, the grant pieces still left out) on a thread of its own (about a second; the colliders are
## read here, about a tenth of one), keeps what joins the hall junction as the bake does, and swaps it into
## `Environment/Navigation` (its "refined" metadata says so); walkers ask for their paths again when the map changes
## (scripts/walker.gd). Until then they walk the baked mesh.
static func refine(world: Node3D) -> void:
	var environment := world.get_node_or_null("Environment") as Node3D
	var region := environment.get_node_or_null("Navigation") as NavigationRegion3D if environment else null
	if region == null or region.navigation_mesh == null:
		return
	var started := Time.get_ticks_msec()
	var source := NavigationMeshSourceGeometryData3D.new()
	var to_local := environment.global_transform.affine_inverse()
	var shapes := 0
	for body: StaticBody3D in environment.find_children("*", "StaticBody3D", true, false):
		if _under_grants(body, environment):
			continue
		for child in body.get_children():
			var collision := child as CollisionShape3D
			if collision == null or collision.disabled or collision.shape == null:
				continue
			if add_collider(source, body, collision, to_local * collision.global_transform):
				shapes += 1
	var refiner := Refiner.new()
	refiner.name = "Refiner"
	refiner.region = region
	refiner.source = source
	refiner.mesh = region.navigation_mesh.duplicate() as NavigationMesh
	refiner.mesh.clear()
	refiner.started = started
	refiner.shapes = shapes
	refiner.read = Time.get_ticks_msec() - started
	refiner.keep = keep_floor
	region.add_child(refiner)
	refiner.begin()

## The rebake's own thread (a Node under the region, so it ends with the world: leaving, it waits for the bake to finish,
## a second at most, and nothing is called on a world that is gone). The navigation server's own asynchronous bake was
## not used for this: its callback can come after the world has been freed, which corrupted the heap at exit.
class Refiner extends Node:
	var region: NavigationRegion3D
	var source: NavigationMeshSourceGeometryData3D
	var mesh: NavigationMesh
	var started := 0
	var shapes := 0
	var read := 0
	var kept := 0
	## The outer script's keep_floor() (an inner class can't call it by name).
	var keep: Callable
	var _thread := Thread.new()

	func begin() -> void:
		# Low priority: it shares the machine with the first frames of the world.
		_thread.start(_bake, Thread.PRIORITY_LOW)

	func _bake() -> void:
		NavigationServer3D.bake_from_source_geometry_data(mesh, source)
		kept = keep.call(mesh, Layout.BOARDWALKS["hall"][0])
		_apply.call_deferred()

	func _apply() -> void:
		if _thread.is_started():
			_thread.wait_to_finish()
		if not is_inside_tree():
			return
		region.navigation_mesh = mesh
		region.set_meta("refined", true)
		print("Nordic navigation at load: %d collider shapes (the rooms' furniture with them) read in %d ms, %d polygons kept, in %d ms." % [shapes, read, kept, Time.get_ticks_msec() - started])
		queue_free()

	func _exit_tree() -> void:
		if _thread.is_started():
			_thread.wait_to_finish()

## The pavilions' doorways as walkers cross them (scripts/walker.gd `thresholds`): each door or entrance marker of
## Layout.anchors(), its middle on the floor, the way through it and half its width.
static func thresholds() -> Array:
	var result := []
	for building: String in Layout.anchors()["homes"]:
		var doors: Dictionary = Layout.anchors()["homes"][building]["doors"]
		for marker: String in doors:
			var at: Transform3D = doors[marker]
			var across := Vector3(at.basis.z.x, 0.0, at.basis.z.z).normalized()
			result.append({"at": at.origin, "across": across, "half": DOOR_HALF_WIDTH, "name": building + "/" + marker})
	return result

## How far either side of a door's marker a path crossing its line counts as going through it (metres): the doors are
## 1.2 to 1.6 m wide, and a marker is not always in the opening's middle.
const DOOR_HALF_WIDTH := 1.4
