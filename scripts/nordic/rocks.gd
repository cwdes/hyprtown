extends RefCounted
## Bake-time: the loose rock of the Nordic world, in the rock material (shaders/nordic_rock.gdshader): angular granite
## boulders and flat glacial slabs heaped along every island's shore (half in the water, in clusters, many small and a
## few big), a few erratics left on the islands' backs, and blocks fallen onto the scree at the fjord wall's foot.
##
## Each rock is built in Blender as granite breaks (tools/blender/rocks/rocks.py): the block its joints cut, a few big
## clean planes with broken and chipped arrises, a deep crack or two from its top, open sheeting joints part of the way
## round it, its up-ice end worn and its down-ice end plucked into steps; its baked occlusion darkens and greens its
## cracks (Materials.loose_rock()). Rocks are merged per cell (no MultiMesh in a baked scene); the bigger ones near anywhere a body could go get
## a convex collider. Nothing lies on a way, a deck, a plot, a footprint, the landing or where the falls land (boulders
## ring the pool round it).
const Layout = preload("res://scripts/nordic/layout.gd")
const Terrain = preload("res://scripts/nordic/terrain.gd")
const Fjord = preload("res://scripts/nordic/fjord.gd")
const Materials = preload("res://scripts/nordic/materials.gd")
const Kit = preload("res://scripts/geometry.gd")
const Mesher = preload("res://scripts/nordic/mesher.gd")
const Falls = preload("res://scripts/nordic/falls.gd")

## Boulder shapes 0..BOULDERS-1, slab shapes BOULDERS..BOULDERS+SLABS-1, then stones (a boulder's shape in far fewer
## triangles, for the small stones and gravel scattered where rock meets soil and sea).
const BOULDERS := 10
const SLABS := 5
const STONES := 4
const CELL := 32.0
## Rocks this big (m across, about) or more get a collider.
const COLLIDE := 0.9

# ---- one rock ------------------------------------------------------------------------------------------------------

## The built rocks (tools/blender/rocks/rocks.py): rock_00..rock_18, each about 1 m in radius about its origin, its
## long axis x (the ice's way: the stoss end -x worn, the lee end +x plucked), its UV its cell of the baked atlas
## (rocks_normal.jpg, rocks_ao.jpg: its weathered self's relief, occlusion, curvature and cavity), with tangents.
const SOURCE := "res://assets/nordic/rocks/rocks.glb"

static var _arrays := {}

## A rock's surface arrays as built, with the rock shader's masks in its vertex colours: COLOR r moss low down, a the
## falls' spray (set per cell). UV its atlas cell.
static func _built(variant: int) -> Array:
	if _arrays.has(variant):
		return _arrays[variant]
	var scene := load(SOURCE) as PackedScene
	assert(scene != null, "The rocks are built by tools/blender/rocks/build.sh: " + SOURCE)
	var root := scene.instantiate()
	var node := root.find_child("rock_%02d" % variant, true, false) as MeshInstance3D
	var arrays := node.mesh.surface_get_arrays(0)
	root.free()
	var vertices: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	var uvs: PackedVector2Array = arrays[Mesh.ARRAY_TEX_UV]
	var noise := FastNoiseLite.new()
	noise.seed = 700 + variant
	noise.frequency = 1.6
	var low_y := INF
	var high_y := -INF
	for p in vertices:
		low_y = minf(low_y, p.y)
		high_y = maxf(high_y, p.y)
	var colors := PackedColorArray()
	colors.resize(vertices.size())
	for k in vertices.size():
		var p := vertices[k]
		var low := 1.0 - smoothstep(-0.25, 0.25, (p.y - (low_y + high_y) * 0.5) / maxf((high_y - low_y) * 0.5, 0.01))
		# (Its cracks' moss comes from the baked cavity, in the shader.) Alpha: the falls' spray, set per cell.
		colors[k] = Color(clampf(0.12 + 0.45 * low + 0.2 * noise.get_noise_3dv(p * 3.0), 0.0, 1.0), 0.0, 0.0, 0.0)
	var result := []
	result.resize(Mesh.ARRAY_MAX)
	result[Mesh.ARRAY_VERTEX] = vertices
	result[Mesh.ARRAY_NORMAL] = arrays[Mesh.ARRAY_NORMAL]
	result[Mesh.ARRAY_TANGENT] = arrays[Mesh.ARRAY_TANGENT]
	result[Mesh.ARRAY_COLOR] = colors
	result[Mesh.ARRAY_TEX_UV] = uvs
	result[Mesh.ARRAY_INDEX] = arrays[Mesh.ARRAY_INDEX]
	_arrays[variant] = result
	return result

## A rock as the loose rocks draw it (Materials.loose_rock(): UV its atlas cell).
static func loose_mesh(variant: int) -> ArrayMesh:
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, _built(variant))
	return mesh

## A rock for anything else drawn in the plain rock material (the flora's boulders, the waterline's scan): the same
## shape with UV zero (the ground's scree channel).
static func rock_mesh(variant: int) -> ArrayMesh:
	var arrays := _built(variant).duplicate()
	var zeros := PackedVector2Array()
	zeros.resize((arrays[Mesh.ARRAY_VERTEX] as PackedVector3Array).size())
	arrays[Mesh.ARRAY_TEX_UV] = zeros
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	return mesh

## Its convex hull's points, simplified (for a collider, and few enough for the navigation's bake to read as a hull).
static var _hulls := {}

static func hull(variant: int) -> PackedVector3Array:
	if _hulls.has(variant):
		return _hulls[variant]
	var shape := (Kit.cached("nordic|rock|%d" % variant, func(): return rock_mesh(variant)) as ArrayMesh).create_convex_shape(true, true)
	var points := shape.points
	if points.size() <= 24:
		_hulls[variant] = points
		return points
	# Keep the extremes in 24 directions.
	var kept := PackedVector3Array()
	for k in 24:
		var phi := acos(1.0 - 2.0 * (k + 0.5) / 24.0)
		var theta := PI * (1.0 + sqrt(5.0)) * k
		var direction := Vector3(cos(theta) * sin(phi), cos(phi), sin(theta) * sin(phi))
		var best := points[0]
		for p in points:
			if p.dot(direction) > best.dot(direction):
				best = p
		if not kept.has(best):
			kept.append(best)
	_hulls[variant] = kept
	return kept

static func clear_caches() -> void:
	_hulls.clear()
	_points.clear()
	_arrays.clear()

# ---- where they lie --------------------------------------------------------------------------------------------------

## Round each building (its own frame, x and z): its footprint and decks, and a little more.
const KEEP_CLEAR := {
	"lodge": Rect2(-15.0, -17.5, 35.0, 31.0),
	# Its front only to the terrace's edge: boulders lie at the water's edge before it (04).
	"builders_hall": Rect2(-18.5, -9.0, 37.0, 19.5),
	"correspondent_post": Rect2(-9.0, -10.0, 16.0, 17.0),
	"genesis_cliff_house": Rect2(-7.0, -6.0, 14.0, 12.0),
	# The Project Lab on the north plot, its deck and a little room round both.
	"lab": Rect2(-6.5, -6.8, 13.0, 11.6),
	# The Workshop on the south-west plot, its deck and a little room round both.
	"claude_code": Rect2(-5.0, -6.8, 10.0, 13.6),
	# The council hall on its islet (DECISIONS 191), its stoa and the rock before its steps.
	"council_hall": Rect2(-14.5, -11.5, 29.0, 27.0),
}

## True where no rock may lie: footprints and decks, the ways (boardwalks and paths), the plots, the landing, the
## ledge, the draft islet's level rock, the jetty's line, and the water where the falls land. `buildings` false leaves
## the buildings out (the rock kits keep clear of them their own way: scripts/nordic/kits.gd).
static func blocked(x: float, z: float, room: float, buildings := true) -> bool:
	var p := Vector2(x, z)
	for label: String in (KEEP_CLEAR if buildings else {}):
		var spec: Dictionary = Layout.BUILDINGS[label]
		var at: Vector3 = spec["at"]
		var local := Vector2(p - Vector2(at.x, at.z)).rotated(-deg_to_rad(float(spec["facing"])))
		if (KEEP_CLEAR[label] as Rect2).grow(room).has_point(local):
			return true
	for rect: Rect2 in [Layout.LANDING, Layout.LEDGE, Layout.stair_area(), (Layout.DRAFT["pad"] as Rect2).grow(1.0)]:
		if rect.grow(1.5 + room).has_point(p):
			return true
	for plot: Dictionary in Layout.PLOTS:
		var local := (p - (plot["centre"] as Vector2)).rotated(-deg_to_rad(plot["turn"]))
		var size: Vector2 = plot["size"]
		if absf(local.x) < size.x * 0.5 + 1.5 + room and absf(local.y) < size.y * 0.5 + 1.5 + room:
			return true
	for route: Array in Layout.BOARDWALKS.values():
		for index in route.size() - 1:
			var a := Vector2(route[index].x, route[index].z)
			var b := Vector2(route[index + 1].x, route[index + 1].z)
			var t := clampf((p - a).dot(b - a) / (b - a).length_squared(), 0.0, 1.0)
			if p.distance_to(a.lerp(b, t)) < Layout.DECK_WIDTH * 0.5 + 1.4 + room:
				return true
	for route: Array in Layout.PATHS.values():
		if Terrain.path_distance(route, x, z) < Layout.PATH_WIDTH * 0.5 + 1.0 + room:
			return true
	# The jetty and the boat (grant architecture: they come and go, the rocks stay clear of them).
	var jetty := Vector2(Layout.JETTY["at"].x, Layout.JETTY["at"].z)
	if p.x > jetty.x - 2.0 - room and p.x < Layout.BOAT["at"].x + 6.0 + room and absf(p.y - jetty.y) < 4.5 + room:
		return true
	var pool := Falls.landing()
	if Vector2(pool.x, pool.z).distance_to(p) < POOL_CLEAR + room:
		return true
	return false

## Every rock laid by the last build(): [variant, transform, size] (the ground darkens round their bases: nordic.gd).
static var placed: Array = []

## Nothing lies within this of where the falls land.
const POOL_CLEAR := 4.5

static func build(world: Node3D) -> void:
	var root := Node3D.new()
	root.name = "Rocks"
	world.add_child(root)
	var random := RandomNumberGenerator.new()
	random.seed = 2024
	var clusters := FastNoiseLite.new()
	clusters.seed = 77
	clusters.frequency = 0.07
	var items: Array = []   # [variant, transform, size]
	var shore := 0
	var tops := 0
	var outcrops := 0
	var scree := 0
	var embedded := 0
	var stones := 0
	var clusters_at: Array[Vector2] = []
	var cluster_count := 0
	var stone_patches := FastNoiseLite.new()
	stone_patches.seed = 91
	stone_patches.frequency = 0.16
	# The islands' shores: heaps of boulders and slabs where the rock meets the sea, half in the water.
	var area := Rect2(-96.0, -72.0, 160.0, 136.0)
	var z := area.position.y
	while z < area.end.y:
		var x := area.position.x
		while x < area.end.x:
			var px := x + random.randf_range(-0.5, 0.5)
			var pz := z + random.randf_range(-0.5, 0.5)
			x += 1.0
			if px < Terrain.cliff_foot(pz) + 4.0:
				continue
			var h := Terrain.height_at(px, pz)
			var heap := clusters.get_noise_2d(px, pz) * 0.5 + 0.5
			var roll := random.randf()
			if h > -1.2 and h < 2.2:
				# Clusters as the ice and the sea leave them: one big block, a few medium ones in its lee and downhill,
				# a skirt of small ones, the long axes along the ice's way; between them, a few lone stones.
				var shore_band := 1.0 - smoothstep(0.9, 2.2, h)
				if roll < 0.07 * (0.3 + smoothstep(0.35, 0.8, heap)) * shore_band and _far_from(clusters_at, Vector2(px, pz), CLUSTER_SPACING):
					var laid := _cluster(px, pz, heap, random, items)
					if laid > 0:
						clusters_at.append(Vector2(px, pz))
						shore += laid
						cluster_count += 1
				elif roll > 0.97 and random.randf() < 0.5 * shore_band:
					var size := random.randf_range(0.3, 0.75)
					if not blocked(px, pz, size):
						items.append(_lay(px, pz, h, size, random.randf() < 0.35, random))
						shore += 1
			elif h >= 2.2 and roll < 0.003 and Terrain.normal_at(px, pz).y > 0.85:
				# An erratic the ice left on an island's back.
				var size := random.randf_range(0.7, 1.6)
				if blocked(px, pz, size + 1.0):
					continue
				items.append(_lay(px, pz, h, size, false, random))
				tops += 1
			elif h >= 2.2 and roll < 0.14 * smoothstep(0.5, 0.75, heap):
				# Bedrock breaking through the thin soil: slabs and blocks mostly buried, in patches.
				var size := random.randf_range(0.8, 2.2)
				if blocked(px, pz, size * 0.5):
					continue
				var item := _lay(px, pz, h, size, random.randf() < 0.6, random)
				var buried: Transform3D = item[1]
				buried.origin.y -= size * 0.25
				item[1] = buried
				items.append(item)
				outcrops += 1
			# Never a bare slope: blocks of the island's own rock half buried in its flanks (where a smooth whaleback
			# side would show), tilted with the ground, so the slope and its skyline are broken by rock.
			if h >= 1.6 and roll > 0.955 - 0.06 * smoothstep(0.35, 0.8, heap):
				var n := Terrain.normal_at(px, pz)
				if n.y > 0.4 and n.y < 0.9:
					var size := random.randf_range(0.9, 2.0)
					if not blocked(px, pz, size * 0.6):
						var item := _lay(px, pz, h, size, random.randf() < 0.3, random)
						var buried: Transform3D = item[1]
						buried.origin.y -= size * 0.2
						item[1] = buried
						items.append(item)
						embedded += 1
			# Small stones and gravel where rock meets soil or sea: along the shore, round the outcrops and in
			# patches on the islands (none on a way, a deck or a plot).
			if h > 0.15 and h < 30.0:
				var near_shore := 1.0 - smoothstep(0.6, 2.6, h)
				var patch := smoothstep(0.25, 0.75, stone_patches.get_noise_2d(px, pz) * 0.5 + 0.5)
				var chance := 0.35 * near_shore * (0.4 + 0.6 * heap) + 0.22 * patch * heap
				var count := int(chance * 3.0 + random.randf())
				for k in count:
					var sx := px + random.randf_range(-0.5, 0.5)
					var sz := pz + random.randf_range(-0.5, 0.5)
					var size := lerpf(0.08, 0.32, pow(random.randf(), 2.2))
					if blocked(sx, sz, -0.6) or Terrain.normal_at(sx, sz).y < 0.55:
						continue
					var item := _lay(sx, sz, Terrain.height_at(sx, sz), size, false, random)
					item[0] = BOULDERS + SLABS + random.randi() % STONES
					items.append(item)
					stones += 1
		z += 1.0
	# Blocks fallen from the wall onto its scree.
	var cz := Terrain.AREA.position.y + 2.0
	while cz < Terrain.AREA.end.y - 2.0:
		var wall := Fjord.column(cz)
		if wall.scree > 1.2:
			var foot := wall.face_x(wall.scree)
			for k in int(wall.scree * 1.2):
				var px := foot + random.randf_range(0.5, wall.scree / 0.78 + 3.0)
				var pz := cz + random.randf_range(-1.5, 1.5)
				var h := Terrain.height_at(px, pz)
				if h < -0.5 or blocked(px, pz, 0.0):
					continue
				var size := lerpf(0.4, 2.4, pow(random.randf(), 1.8))
				items.append(_lay(px, pz, h, size, random.randf() < 0.2, random))
				scree += 1
		cz += 3.0
	# Boulders round the falls' pool, fallen from the wall and rolled by the water: at the wall's foot either side of
	# the fall and out along the pool's shallow rim, where they can stand on its floor and still break the surface,
	# breaking the churn (none where the water lands); smaller ones heaped against the big.
	var pool := Falls.landing()
	var pooled := 0
	var pool_rocks: Array[Vector2] = []
	for k in 1500:
		if pooled >= 26:
			break
		# Blocks fallen from the wall: first a few big ones out in the pool (standing on its floor, their backs out of
		# the water), then smaller ones on its shallow rim.
		var big := k < 400
		var angle := random.randf_range(-PI, PI)
		var reach := random.randf_range(POOL_CLEAR + 0.5, POOL_CLEAR + (5.5 if big else 12.0))
		var px := pool.x + cos(angle) * reach
		var pz := pool.z + sin(angle) * reach
		var size := random.randf_range(2.4, 3.6) if big else lerpf(0.7, 2.2, pow(random.randf(), 1.1))
		if px < Terrain.cliff_foot(pz) - 1.5 or blocked(px, pz, size * 0.5):
			continue
		# On the pool's floor, where the water is shallow enough for it to break the surface; and not on dry land.
		var floor_h := Terrain.height_at(px, pz)
		if floor_h < -0.85 * size or floor_h > 1.2 or (not big and Terrain.normal_at(px, pz).y < 0.6):
			continue
		if not _far_from(pool_rocks, Vector2(px, pz), size * 0.75):
			continue
		var item := _lay(px, pz, floor_h, size, random.randf() < 0.2, random, 0.7)
		# Bedded on the floor here and now (from standing on it, not sunk first: the water hides its foot), kept only if
		# it still stands a hand or more out of the water.
		var standing: Transform3D = item[1]
		standing.origin.y = floor_h + size * 0.25
		item[1] = standing
		if not _settle(item) or _top(item) < Layout.SEA_LEVEL + 0.25:
			continue
		items.append(item)
		pool_rocks.append(Vector2(px, pz))
		pooled += 1
	# Each rock bedded in the ground (tools/grounding.gd): none hangs over a slope or the sea floor, none is lost under it.
	var bedded := []
	var dropped := 0
	for item: Array in items:
		if _settle(item):
			bedded.append(item)
		else:
			dropped += 1
	items = bedded
	placed = items
	_merge(root, items)
	var colliders := _colliders(root, items)
	print("Nordic rocks: %d on the shores (%d clusters), %d erratics, %d outcrops, %d set in the slopes, %d stones, %d on the scree, %d round the falls' pool; %d colliders." % [
		shore, cluster_count, tops, outcrops, embedded, stones, scree, pooled, colliders])

## A rock laid at (x, z) on ground h: sunk into it by a third, its long axis along the ice's way (Layout.ICE: the
## glacier dragged and dropped them so), give or take `spread` radians, a slab tilted with the ground.
static func _lay(x: float, z: float, h: float, size: float, slab: bool, random: RandomNumberGenerator, spread := 0.45) -> Array:
	var variant := random.randi() % BOULDERS if not slab else BOULDERS + random.randi() % SLABS
	var normal := Terrain.normal_at(x, z)
	var ice := ice_way()
	# A rock's mesh is longest along its own x, its worn stoss end at -x: turned so x lies along the ice's way, the worn
	# end up-ice (the draw that once chose either way along it is kept, so every rock lies where it did).
	var yaw := atan2(-ice.y, ice.x) + random.randf_range(-spread, spread)
	random.randf()
	var basis := Basis(Vector3.UP, yaw)
	var tilt := Vector3.UP.cross(normal)
	if tilt.length() > 0.001:
		var angle := Vector3.UP.angle_to(normal) * (0.9 if slab else 0.4)
		basis = Basis(tilt.normalized(), angle) * basis
	basis = basis.scaled(Vector3.ONE * size)
	var sink := size * (0.32 if not slab else 0.12)
	return [variant, Transform3D(basis, Vector3(x, h - sink, z)), size]

static var _points := {}

## The highest point of a laid rock.
static func _top(item: Array) -> float:
	var xform: Transform3D = item[1]
	var top := -INF
	for p in _shape_points(item[0]):
		top = maxf(top, (xform * p).y)
	return top

## The way the ice moved over the islands (Layout.ICE), on the ground (x, z).
static func ice_way() -> Vector2:
	var bearing := deg_to_rad(Layout.ICE)
	return Vector2(sin(bearing), -cos(bearing))

## Clusters' big blocks stand at least this far apart.
const CLUSTER_SPACING := 6.0

static func _far_from(points: Array[Vector2], p: Vector2, spacing: float) -> bool:
	for q in points:
		if q.distance_squared_to(p) < spacing * spacing:
			return false
	return true

## A cluster at (x, z) on the shore: one big block (bigger where the heaps are), two to four medium ones in its lee
## (along the ice's way) and downhill of it, and five to ten small ones round them, more on the lee and downhill side;
## no two of a size side by side. Each is bedded as the others are (_settle) and kept off the ways. Returns how many.
static func _cluster(x: float, z: float, heap: float, random: RandomNumberGenerator, items: Array) -> int:
	var big := random.randf_range(1.5, 2.2) * lerpf(0.85, 1.35, smoothstep(0.4, 0.9, heap))
	if blocked(x, z, big * 0.8):
		return 0
	var h := Terrain.height_at(x, z)
	var placed_here := 0
	var anchor := _lay(x, z, h, big, random.randf() < 0.25, random, 0.3)
	anchor.append(0.36)
	items.append(anchor)
	placed_here += 1
	var ice := ice_way()
	var normal := Terrain.normal_at(x, z)
	var downhill := Vector2(normal.x, normal.z)
	downhill = downhill.normalized() if downhill.length() > 0.05 else ice
	var lee := (ice * 0.6 + downhill * 0.4).normalized()
	var taken: Array = [[Vector2(x, z), big]]
	# Medium and small, each at a distance that keeps it from merging into a neighbour of its size.
	for spec: Array in [[random.randi_range(2, 4), 0.55, 1.05, 0.33], [random.randi_range(5, 10), 0.22, 0.5, 0.25]]:
		for k in int(spec[0]):
			var size := random.randf_range(spec[1], spec[2]) * lerpf(0.9, 1.2, heap)
			for attempt in 6:
				var angle := random.randf_range(-1.6, 1.6) if random.randf() < 0.75 else random.randf_range(-PI, PI)
				var direction := lee.rotated(angle)
				var reach := big * random.randf_range(0.7, 1.5) + size * random.randf_range(0.6, 2.4)
				var p := Vector2(x, z) + direction * reach
				var clear := true
				for other: Array in taken:
					var room: float = (other[1] + size) * 0.55
					if (other[0] as Vector2).distance_to(p) < room:
						clear = false
						break
				if not clear or blocked(p.x, p.y, size * 0.5):
					continue
				var ph := Terrain.height_at(p.x, p.y)
				if ph < -1.4 or ph > 3.2:
					continue
				var item := _lay(p.x, p.y, ph, size, random.randf() < 0.3, random, 0.55 if size > 0.5 else 0.9)
				if size < 0.45:
					item[0] = BOULDERS + SLABS + random.randi() % STONES
				item.append(0.33 if size > 0.5 else 0.25)
				items.append(item)
				taken.append([p, size])
				placed_here += 1
				break
	return placed_here
## The rock's corners (a variant's shape, about 1 m), once each.
static func _shape_points(variant: int) -> PackedVector3Array:
	if not _points.has(variant):
		var mesh := Kit.cached("nordic|rock|%d" % variant, func(): return rock_mesh(variant)) as ArrayMesh
		var points := PackedVector3Array()
		var seen := {}
		for p: Vector3 in mesh.surface_get_arrays(0)[Mesh.ARRAY_VERTEX]:
			var key := Vector3i(roundi(p.x * 200.0), roundi(p.y * 200.0), roundi(p.z * 200.0))
			if not seen.has(key):
				seen[key] = true
				points.append(p)
		_points[variant] = points
	return _points[variant]

## Beds a laid rock in the ground: lowered until it touches the ground and at least two thirds of its underside (its
## corners below its middle) are in it, so none sits on a slope with daylight under its downhill side or hangs over
## the sea floor; false when that would bury it whole (it is left out).
static func _settle(item: Array) -> bool:
	var xform: Transform3D = item[1]
	var size: float = item[2]
	var gaps := PackedFloat32Array()
	var least := INF
	var top := -INF
	var low := INF
	var high := -INF
	for p in _shape_points(item[0]):
		var world := xform * p
		low = minf(low, world.y)
		high = maxf(high, world.y)
	var middle := (low + high) * 0.5
	for p in _shape_points(item[0]):
		var world := xform * p
		var gap := world.y - Terrain.height_at(world.x, world.z)
		least = minf(least, gap)
		top = maxf(top, gap)
		if world.y <= middle:
			gaps.append(gap)
	var drop := maxf(least + 0.03, 0.0)
	if not gaps.is_empty():
		gaps.sort()
		drop = maxf(drop, gaps[int(gaps.size() * 0.6)] - 0.05)
	if drop > size * 0.6 or top - drop < 0.05:
		return false
	# A rock laid to be buried by a share of its height (item[3]: a third for the clusters' blocks) goes on down until
	# that much of it is under the ground at its middle, as long as most of it still shows.
	if item.size() > 3:
		var ground := Terrain.height_at(xform.origin.x, xform.origin.z)
		var want := low + (high - low) * float(item[3])
		var more := want - (ground + drop)
		if more > 0.0:
			drop += minf(more, maxf(0.0, (top - drop) - (high - low) * 0.45))
	xform.origin.y -= drop
	item[1] = xform
	return true

static func _merge(root: Node3D, items: Array) -> void:
	var cells := {}
	for item: Array in items:
		var origin: Vector3 = (item[1] as Transform3D).origin
		var key := Vector2i(floori(origin.x / CELL), floori(origin.z / CELL))
		if not cells.has(key):
			cells[key] = []
		cells[key].append(item)
	for key: Vector2i in cells:
		var st := SurfaceTool.new()
		st.begin(Mesh.PRIMITIVE_TRIANGLES)
		for item: Array in cells[key]:
			var variant: int = item[0]
			var mesh := Kit.cached("nordic|rock_loose|%d" % variant, func(): return loose_mesh(variant)) as ArrayMesh
			st.append_from(mesh, 0, item[1])
		st.index()
		var merged := st.commit()
		# The falls' spray on the rocks near it (COLOR a; the UV is each rock's atlas cell).
		var arrays := merged.surface_get_arrays(0)
		var vertices: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
		var colors: PackedColorArray = arrays[Mesh.ARRAY_COLOR]
		for index in vertices.size():
			colors[index].a = Fjord.spray(vertices[index])
		arrays[Mesh.ARRAY_COLOR] = colors
		var mesh := ArrayMesh.new()
		mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
		mesh.surface_set_material(0, Materials.loose_rock())
		var instance := MeshInstance3D.new()
		instance.name = "Cell_%d_%d" % [key.x, key.y]
		instance.mesh = Mesher.with_lods(mesh)
		root.add_child(instance)

## After the ground is painted (nordic.gd, once Terrain.build has run): every rock takes the ground's own layers at
## its foot (the forest floor, the clearings' grass, the paths' grit, the dark mossy seam: the same masks the ground
## is drawn with, so the rock's base and the ground beside it are one surface, as runtime virtual texturing gives a
## rock in a shipped game), and on its top moss, or fallen needles where it lies under the trees' crowns, so it looks
## as if it grew there rather than was dropped (LOOK_PLAYBOOK action 13).
static func take_ground(world: Node3D) -> void:
	var root := world.get_node_or_null("Rocks")
	if root == null:
		return
	var started := Time.get_ticks_msec()
	var f := Terrain.field()
	var patches := FastNoiseLite.new()
	patches.seed = 4242
	patches.frequency = 0.35
	var based := 0
	var topped := 0
	for cell in root.get_children():
		var instance := cell as MeshInstance3D
		if instance == null or instance.mesh == null:
			continue
		var arrays := instance.mesh.surface_get_arrays(0)
		var vertices: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
		var normals: PackedVector3Array = arrays[Mesh.ARRAY_NORMAL]
		var colors: PackedColorArray = arrays[Mesh.ARRAY_COLOR]
		var uv2s := PackedVector2Array()
		uv2s.resize(vertices.size())
		for k in vertices.size():
			var v := vertices[k]
			var ground := Terrain.height_at(v.x, v.z)
			if ground < Layout.SEA_LEVEL + 0.25:
				continue
			var sample := _ground_sample(f, v.x, v.z)
			var mask: Color = sample[0]
			var litter: float = sample[1]
			var path: float = sample[2]
			var color := colors[k]
			# The foot: the ground's own layers, fading out over the first 30 to 50 cm up the rock.
			var foot := 1.0 - smoothstep(0.03, 0.32 + 0.18 * patches.get_noise_3dv(v) * 0.5 + 0.09, v.y - ground)
			var top := smoothstep(0.55, 0.9, normals[k].y) * smoothstep(0.15, 0.45, v.y - ground)
			var under_trees := smoothstep(0.15, 0.6, litter)
			var tuft := patches.get_noise_3dv(v * 1.7) * 0.5 + 0.5
			if foot > 0.0:
				# (Alpha stays the falls' spray.)
				color = Color(lerpf(color.r, maxf(mask.r, 0.45), foot), lerpf(color.g, mask.g, foot), lerpf(color.b, mask.b, foot),
					color.a)
				uv2s[k] = Vector2(litter * foot, path * foot)
				based += 1
			if top > 0.0 and ground > 1.0:
				if under_trees > 0.0:
					# Needles fallen on it from the crowns over it, gathering on its level top.
					color.g = maxf(color.g, top * under_trees * (0.6 + 0.4 * tuft))
					uv2s[k].x = maxf(uv2s[k].x, top * under_trees)
				# Moss cushions on its top in patches (more in the forest's shade than out on the bare rock).
				color.r = maxf(color.r, top * smoothstep(0.35, 0.75, tuft + 0.25 * under_trees + 0.2 * mask.g) * 0.8)
				topped += 1
			colors[k] = color
		arrays[Mesh.ARRAY_COLOR] = colors
		arrays[Mesh.ARRAY_TEX_UV2] = uv2s
		var mesh := ArrayMesh.new()
		mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
		mesh.surface_set_material(0, instance.mesh.surface_get_material(0))
		instance.mesh = Mesher.with_lods(mesh)
	print("Nordic rocks take the ground: %d corners at a foot, %d on a top, %d ms." % [based, topped, Time.get_ticks_msec() - started])

## The ground's masks at (x, z), as it is drawn (terrain.gd): [Color (crevice with the contact seam, soil, clearing or
## path, cliff), fallen needles, path gravel], bilinear between its samples.
static func _ground_sample(f, x: float, z: float) -> Array:
	var fx := (x - Terrain.AREA.position.x) / Terrain.STEP
	var fz := (z - Terrain.AREA.position.y) / Terrain.STEP
	var i := floori(fx)
	var j := floori(fz)
	var tx := fx - i
	var tz := fz - j
	var mask := Color(0, 0, 0, 0)
	var litter := 0.0
	var path := 0.0
	for corner: Vector2i in [Vector2i(0, 0), Vector2i(1, 0), Vector2i(0, 1), Vector2i(1, 1)]:
		var w := (tx if corner.x == 1 else 1.0 - tx) * (tz if corner.y == 1 else 1.0 - tz)
		var k: int = f.index(i + corner.x, j + corner.y)
		var m: Color = f.masks[k]
		if f.contact.size() > k:
			m.r = maxf(m.r, f.contact[k])
			litter += f.litter[k] * w
		mask += m * w
		path += f.path[k] * w
	return [mask, litter, path]

## Convex colliders for the rocks big enough to be in anyone's way and not far out in the water.
static func _colliders(root: Node3D, items: Array) -> int:
	var group := Node3D.new()
	group.name = "Colliders"
	root.add_child(group)
	var count := 0
	for item: Array in items:
		var xform: Transform3D = item[1]
		if float(item[2]) < COLLIDE or xform.origin.y < -0.6:
			continue
		var points := PackedVector3Array()
		for p in hull(item[0]):
			points.append(xform * p)
		var body := StaticBody3D.new()
		body.name = "Rock"
		var shape := CollisionShape3D.new()
		var convex := ConvexPolygonShape3D.new()
		convex.points = points
		shape.shape = convex
		body.add_child(shape)
		group.add_child(body)
		count += 1
	return count
