extends RefCounted
## Is everything in the Nordic world standing on something? (no concrete may float). Reads the baked scene as it is drawn, in the physics space it
## collides in, and finds every piece that does not meet the ground, the sea floor or what it rests on:
##
##   floating     a whole piece (a lantern, a stake, a rock, a tree) whose foot is over the ground, the floor or the
##                sea floor by more than TOUCH
##   post_short   a post, pile or leg (a member much taller than it is wide) whose foot stops short of the rock or the
##                sea floor
##   slit         concrete (a wall's foot, a slab, a step) whose underside hangs a little over the ground (TOUCH to
##                SLIT): the gap under it shows, so the concrete reads as hovering rather than poured onto the rock
##   overhang     a stretch of a deck, slab or building whose underside is over the ground and further than its
##                material may span (SPAN) from anything of it that meets the ground: a cantilever with nothing under it
##   perched      a rock, prop or tree that touches the ground only on one side, the rest of its foot over the slope
##   sunk         a prop or rock buried deeper than it can show (its base under the floor by SUNK)
##   stair_step   a stair's foot or a boardwalk's end that does not land flush on what it meets (STEP)
##
## `check(environment)` returns the issues, each {kind, piece, at (Vector3), size (m or m2), gap (m), note}, worst
## first; `report(issues)` prints them. tools/ground_check.gd runs it on the baked scene; tests/nordic_grounded_test.gd
## fails on any. "Ground" under a point is the first thing a ray finds going down from just above it (the terrain's
## colliders, a deck, a slab, a rock, anything solid but the piece itself) or the height field (Terrain.height_at)
## where nothing collides (the deep sea floor), whichever is higher.
const Terrain = preload("res://scripts/nordic/terrain.gd")
const Layout = preload("res://scripts/nordic/layout.gd")

## A foot this close over what is under it touches it.
const TOUCH := 0.03
## Concrete hanging this little over the ground reads as a slit of daylight under it (more is a soffit, judged by SPAN).
const SLIT := 1.0
## How far each material may reach out over nothing from where it meets the ground (horizontally, metres).
const SPAN := {"concrete": 3.2, "timber": 2.6, "steel": 2.0, "other": 2.0}
## The grid the pieces' undersides are read on.
const CELL := 0.25
## Buried deeper than this, a prop's base is lost (stepping stones are set 6 cm in).
const SUNK := 0.15
## A stair's foot or a boardwalk's end lands within this of what it meets.
const STEP := 0.05
## A member is a post when it is at least this tall and this many times taller than wide.
const POST_HEIGHT := 0.4
const POST_RATIO := 2.5

## Materials (by name) that are concrete or stone, timber or steel.
static func category(material_name: String, fallback: String) -> String:
	var n := material_name.to_lower()
	if "concrete" in n or "stone" in n or "granite" in n:
		return "concrete"
	if "deck" in n or "timber" in n or "oak" in n or "wood" in n or "formwork" in n:
		return "timber"
	if "steel" in n or "rebar" in n:
		return "steel"
	return fallback

# ---- what is checked ------------------------------------------------------------------------------------------------

## The pieces of the baked world, each {name, meshes: [MeshInstance3D], skip: [surface names], fallback (category),
## exclude: [CollisionObject3D] (its own colliders, which are not ground for it), posts (bool: look for posts in it),
## grid (bool: read its underside)}.
static func pieces(environment: Node3D) -> Array:
	var result := []
	var buildings := environment.get_node_or_null("Buildings")
	if buildings:
		for holder: Node3D in buildings.get_children():
			var meshes := []
			for mesh: MeshInstance3D in holder.find_children("*", "MeshInstance3D", true, false):
				if mesh.name in ["Glass", "Lights", "WindowScreen", "WindowFrame", "Window", "Mullions"]:
					continue
				meshes.append(mesh)
			# Only its posts that go down under its floor (its decks' and its foundations'): the members in its walls and
			# roof stand on what the model builds them on.
			result.append({"name": "Buildings/" + holder.name, "meshes": meshes, "fallback": "concrete",
				"exclude": _bodies(holder), "posts": true, "grid": true, "posts_below": holder.global_position.y - 0.05})
	var boardwalks := environment.get_node_or_null("Boardwalks")
	if boardwalks:
		for route: Node3D in boardwalks.get_children():
			var decks := []
			for label in ["Pieces", "Deck", "Frame", "Joints", "Abutments"]:
				var mesh := route.get_node_or_null(label) as MeshInstance3D
				if mesh:
					decks.append(mesh)
			if not decks.is_empty():
				result.append({"name": "Boardwalks/" + route.name, "meshes": decks, "fallback": "timber",
					"exclude": _bodies(route), "posts": true, "grid": true})
			var lanterns := route.get_node_or_null("LanternPosts") as MeshInstance3D
			if lanterns:
				result.append({"name": "Boardwalks/%s/LanternPosts" % route.name, "meshes": [lanterns], "fallback": "timber",
					"exclude": [], "posts": true, "grid": false, "each": "lantern"})
	var cliff := environment.get_node_or_null("Cliff")
	if cliff:
		var meshes := []
		for label in ["Concrete", "Footing"]:
			var mesh := cliff.get_node_or_null(label) as MeshInstance3D
			if mesh:
				meshes.append(mesh)
		if not meshes.is_empty():
			result.append({"name": "Cliff/Concrete", "meshes": meshes, "fallback": "concrete", "exclude": _bodies(cliff),
				"posts": false, "grid": true})
	var plots := environment.get_node_or_null("Plots")
	if plots:
		for label in ["Stakes", "SiteLamps"]:
			var mesh := plots.get_node_or_null(label) as MeshInstance3D
			if mesh:
				result.append({"name": "Plots/" + label, "meshes": [mesh], "fallback": "timber", "exclude": [], "posts": true,
					"grid": false, "each": "stake"})
	var grants := environment.get_node_or_null("Grants")
	if grants:
		for holder: Node3D in grants.get_children():
			var meshes := []
			for mesh: MeshInstance3D in holder.find_children("*", "MeshInstance3D", true, false):
				if mesh.get_parent() is Node3D and mesh.get_parent().name == "Props":
					continue
				if mesh.name in ["Lens", "MastLight", "SiteLamp", "Beacon", "Glow", "Canvas"]:
					continue
				meshes.append(mesh)
			if meshes.is_empty() or String(holder.name) == "Boat":
				continue
			result.append({"name": "Grants/" + holder.name, "meshes": meshes, "fallback": "timber",
				"exclude": _bodies(holder), "posts": true, "grid": true})
	return result

static func _bodies(node: Node) -> Array:
	var result := []
	for body in node.find_children("*", "CollisionObject3D", true, false):
		result.append(body)
	if node is CollisionObject3D:
		result.append(node)
	return result

# ---- the check ------------------------------------------------------------------------------------------------------

## Every issue in the baked `environment` (in the tree, its physics settled), worst first.
static func check(environment: Node3D) -> Array:
	var space := environment.get_world_3d().direct_space_state
	var issues := []
	for piece: Dictionary in pieces(environment):
		var triangles := _triangles(piece)
		if triangles.is_empty():
			continue
		var exclude := _rids(piece["exclude"])
		var low := {}     # Vector2i -> [y, category]: the lowest the piece reaches over each cell
		for tri: Array in triangles:
			_rasterize(low, tri[0], tri[1], tri[2], tri[3])
		if piece.get("posts", false) or piece.has("each"):
			# A post stands on whatever is under it, its own piece's floors and decks included.
			issues.append_array(_check_components(space, piece, triangles, [] as Array[RID], low))
		if piece.get("grid", false):
			issues.append_array(_check_underside(space, piece, triangles, exclude, low))
	issues.append_array(_check_props(space, environment))
	issues.append_array(_check_rocks(space, environment))
	issues.append_array(_check_trees(space, environment))
	issues.append_array(_check_stairs(space, environment))
	issues.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return _weight(a) > _weight(b))
	return issues

static func _weight(issue: Dictionary) -> float:
	var order := {"floating": 6.0, "post_short": 5.0, "slit": 4.0, "overhang": 3.0, "stair_step": 2.5, "perched": 2.0, "sunk": 1.0}
	return float(order.get(issue["kind"], 0.0)) * 100.0 + absf(float(issue.get("gap", 0.0)))

static func _rids(bodies: Array) -> Array[RID]:
	var result: Array[RID] = []
	for body: CollisionObject3D in bodies:
		result.append(body.get_rid())
	return result

## The ground under (x, z) seen from `top` going down: the first collider hit (not one of `exclude`, not a rail's
## guard) or the height field, whichever is higher.
static func ground(space: PhysicsDirectSpaceState3D, x: float, z: float, top: float, exclude: Array[RID]) -> float:
	var field := Terrain.height_at(x, z)
	var skip := exclude.duplicate()
	for attempt in 6:
		var query := PhysicsRayQueryParameters3D.create(Vector3(x, top, z), Vector3(x, minf(field, top) - 0.5, z))
		query.exclude = skip
		query.hit_back_faces = false
		var hit := space.intersect_ray(query)
		if hit.is_empty():
			return field
		var collider: Object = hit["collider"]
		if collider is Node and _ignored(collider as Node):
			skip.append(hit["rid"])
			continue
		return maxf(field, (hit["position"] as Vector3).y)
	return field

## Colliders that are not ground: the rails' guards (4 m walls over the floor), the trees' trunks, the grant pieces
## that are hidden until their grant arrives (they show and hide together, judged with their own piece).
static func _ignored(node: Node) -> bool:
	var label := String(node.name)
	return "Rail" in label or label == "Trunks" or label.begins_with("Trunk") or (node.get_parent() != null and String(node.get_parent().name) == "Trunks")

## Every triangle a piece draws, in world space: [a, b, c, category].
static func _triangles(piece: Dictionary) -> Array:
	var result := []
	for mesh_instance: MeshInstance3D in piece["meshes"]:
		var mesh := mesh_instance.mesh
		if mesh == null:
			continue
		var xform := mesh_instance.global_transform
		for surface in mesh.get_surface_count():
			var material := mesh_instance.get_surface_override_material(surface)
			if material == null:
				material = mesh.surface_get_material(surface)
			var label := ""
			if material:
				label = material.resource_name
			if label == "" and mesh is ArrayMesh:
				label = (mesh as ArrayMesh).surface_get_name(surface)
			# Glass and lights hang in their frames; soot is a painted mark on a wall's face (the tie holes).
			if "glass" in label.to_lower() or "light" in label.to_lower() or "lantern" in label.to_lower() or "soot" in label.to_lower():
				continue
			var kind := category(label, piece["fallback"])
			var arrays := mesh.surface_get_arrays(surface)
			var vertices: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
			var indices = arrays[Mesh.ARRAY_INDEX]
			var count: int = (indices as PackedInt32Array).size() if indices != null else vertices.size()
			for t in range(0, count - 2, 3):
				var ia: int = indices[t] if indices != null else t
				var ib: int = indices[t + 1] if indices != null else t + 1
				var ic: int = indices[t + 2] if indices != null else t + 2
				result.append([xform * vertices[ia], xform * vertices[ib], xform * vertices[ic], kind])
	return result

## Splits triangles into connected parts (shared corners, to the millimetre).
static func components(triangles: Array) -> Array:
	var parent := {}
	var keys := []
	for tri: Array in triangles:
		var k := [_key(tri[0]), _key(tri[1]), _key(tri[2])]
		keys.append(k)
		for key: Vector3i in k:
			if not parent.has(key):
				parent[key] = key
		_union(parent, k[0], k[1])
		_union(parent, k[1], k[2])
	var groups := {}
	for index in triangles.size():
		var root := _find(parent, keys[index][0])
		if not groups.has(root):
			groups[root] = []
		groups[root].append(triangles[index])
	return groups.values()

static func _key(p: Vector3) -> Vector3i:
	return Vector3i(roundi(p.x * 1000.0), roundi(p.y * 1000.0), roundi(p.z * 1000.0))

static func _find(parent: Dictionary, key: Vector3i) -> Vector3i:
	var root := key
	while parent[root] != root:
		root = parent[root]
	var walk := key
	while parent[walk] != root:
		var next: Vector3i = parent[walk]
		parent[walk] = root
		walk = next
	return root

static func _union(parent: Dictionary, a: Vector3i, b: Vector3i) -> void:
	var ra := _find(parent, a)
	var rb := _find(parent, b)
	if ra != rb:
		parent[ra] = rb

static func _bounds(triangles: Array) -> AABB:
	var box := AABB(triangles[0][0], Vector3.ZERO)
	for tri: Array in triangles:
		for k in 3:
			box = box.expand(tri[k])
	return box

## Posts, piles, legs and lantern posts: each member much taller than wide must reach what is under it.
static func _check_components(space: PhysicsDirectSpaceState3D, piece: Dictionary, triangles: Array, exclude: Array[RID], low: Dictionary) -> Array:
	var issues := []
	for part: Array in components(triangles):
		var box := _bounds(part)
		var wide := maxf(box.size.x, box.size.z)
		var is_post := box.size.y >= POST_HEIGHT and box.size.y >= POST_RATIO * wide
		if not is_post or box.position.y > float(piece.get("posts_below", INF)):
			continue
		# Its foot: the lowest corners' middle.
		var foot := Vector3.ZERO
		var feet := 0
		for tri: Array in part:
			for k in 3:
				var p: Vector3 = tri[k]
				if p.y <= box.position.y + 0.02:
					foot += p
					feet += 1
		foot /= maxi(feet, 1)
		# A member set on something of its own piece that goes lower (a batten on a wall, a lattice on its legs) hangs
		# on that, not on its own foot.
		if _lower_beside(low, foot, wide * 0.5 + 0.3):
			continue
		var under := ground(space, foot.x, foot.z, foot.y + 0.3, exclude)
		var gap := foot.y - under
		if gap > TOUCH:
			var wet := under < Layout.SEA_LEVEL - 0.05
			var each: String = piece.get("each", "post")
			issues.append({"kind": "post_short" if each == "post" else "floating", "piece": piece["name"], "at": foot,
				"size": box.size.y, "gap": gap,
				"note": "a %s %.2f m tall stops %.2f m over the %s" % [each, box.size.y, gap, "sea floor" if wet else "ground"]})
	return issues

## The underside of a piece read on a grid: where it hangs over the ground, and how far from where it meets it.
static func _check_underside(space: PhysicsDirectSpaceState3D, piece: Dictionary, triangles: Array, exclude: Array[RID], low: Dictionary) -> Array:
	var gaps := {}    # Vector2i -> gap
	var grounded: Array[Vector2] = []
	for cell: Vector2i in low:
		# Under the lowest point itself (at a steep rock's edge the cell's middle may be well off it).
		var x: float = low[cell][2]
		var z: float = low[cell][3]
		var y: float = low[cell][0]
		var gap := y - ground(space, x, z, y + 0.3, exclude)
		gaps[cell] = gap
		if gap <= TOUCH:
			grounded.append(Vector2(x, z))
	var buckets := {}
	for p in grounded:
		var key := Vector2i(floori(p.x / 2.0), floori(p.y / 2.0))
		if not buckets.has(key):
			buckets[key] = []
		buckets[key].append(p)
	var issues := []
	if grounded.is_empty():
		var box := _bounds(triangles)
		var worst := INF
		for cell: Vector2i in gaps:
			worst = minf(worst, gaps[cell])
		issues.append({"kind": "floating", "piece": piece["name"], "at": box.get_center(), "size": box.size.length(), "gap": worst,
			"note": "nothing of it meets the ground (its lowest point %.2f m over it)" % worst})
		return issues
	# Flagged cells, then clustered.
	var flagged := {}   # cell -> [kind, gap, reach]
	for cell: Vector2i in gaps:
		var gap: float = gaps[cell]
		if gap <= TOUCH:
			continue
		var kind: String = low[cell][1]
		var p := Vector2((cell.x + 0.5) * CELL, (cell.y + 0.5) * CELL)
		var reach := _nearest(buckets, p, float(SPAN.get(kind, 2.0)) + 1.0)
		if kind == "concrete" and gap <= SLIT:
			# A foot within a hand's breadth of its own footing (or anything of it reaching lower) stands on that.
			if not _lower_beside(low, Vector3(float(low[cell][2]), float(low[cell][0]), float(low[cell][3])), 0.2):
				flagged[cell] = ["slit", gap, reach]
		elif reach > float(SPAN.get(kind, 2.0)):
			flagged[cell] = ["overhang", gap, reach]
	for cluster: Array in _clusters(flagged):
		var kind: String = flagged[cluster[0]][0]
		var worst := 0.0
		var far := 0.0
		var centre := Vector2.ZERO
		for cell: Vector2i in cluster:
			worst = maxf(worst, flagged[cell][1])
			far = maxf(far, flagged[cell][2])
			centre += Vector2((cell.x + 0.5) * CELL, (cell.y + 0.5) * CELL)
		centre /= cluster.size()
		var area := cluster.size() * CELL * CELL
		# A crack a cell wide and a few centimetres high is the grid's own noise on a sloped foot, not a gap anyone sees.
		if area < 0.13 and worst < 0.08:
			continue
		var y: float = low[cluster[0]][0]
		var note := "%s's underside hangs up to %.2f m over the ground across %.1f m2" % [low[cluster[0]][1], worst, area] if kind == "slit" \
			else "%.1f m2 of %s up to %.1f m from where it meets the ground (it may span %.1f), %.2f m over it" % [area, low[cluster[0]][1], far, SPAN.get(low[cluster[0]][1], 2.0), worst]
		issues.append({"kind": kind, "piece": piece["name"], "at": Vector3(centre.x, y, centre.y), "size": area, "gap": worst, "note": note})
	return issues

## Whether the piece reaches lower than `foot` by 10 cm anywhere within `reach` of it.
static func _lower_beside(low: Dictionary, foot: Vector3, reach: float) -> bool:
	var r := ceili(reach / CELL)
	var home := Vector2i(floori(foot.x / CELL), floori(foot.z / CELL))
	for dz in range(-r, r + 1):
		for dx in range(-r, r + 1):
			var cell := home + Vector2i(dx, dz)
			if low.has(cell) and float(low[cell][0]) < foot.y - 0.1:
				var p := Vector2((cell.x + 0.5) * CELL, (cell.y + 0.5) * CELL)
				if p.distance_to(Vector2(foot.x, foot.z)) <= reach:
					return true
	return false

static func _nearest(buckets: Dictionary, p: Vector2, limit: float) -> float:
	var best := INF
	var reach := ceili(limit / 2.0)
	var home := Vector2i(floori(p.x / 2.0), floori(p.y / 2.0))
	for dz in range(-reach, reach + 1):
		for dx in range(-reach, reach + 1):
			var key := home + Vector2i(dx, dz)
			if buckets.has(key):
				for q: Vector2 in buckets[key]:
					best = minf(best, p.distance_to(q))
	return best

static func _clusters(flagged: Dictionary) -> Array:
	var seen := {}
	var result := []
	for start: Vector2i in flagged:
		if seen.has(start):
			continue
		var kind: String = flagged[start][0]
		var cluster := []
		var stack := [start]
		seen[start] = true
		while not stack.is_empty():
			var cell: Vector2i = stack.pop_back()
			cluster.append(cell)
			for d in [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1), Vector2i(1, 1), Vector2i(-1, -1), Vector2i(1, -1), Vector2i(-1, 1)]:
				var next: Vector2i = cell + d
				if flagged.has(next) and not seen.has(next) and flagged[next][0] == kind:
					seen[next] = true
					stack.append(next)
		result.append(cluster)
	return result

## Keeps in `low` the lowest height of the triangle over each grid cell it covers (its inside, and along its edges, so
## a wall seen edge-on still leaves its foot).
static func _rasterize(low: Dictionary, a: Vector3, b: Vector3, c: Vector3, kind: String) -> void:
	for edge: Array in [[a, b], [b, c], [c, a]]:
		var p: Vector3 = edge[0]
		var q: Vector3 = edge[1]
		var steps := maxi(1, ceili(Vector2(q.x - p.x, q.z - p.z).length() / (CELL * 0.5)))
		for s in steps + 1:
			_keep(low, p.lerp(q, float(s) / steps), kind)
	var x0 := floori(minf(a.x, minf(b.x, c.x)) / CELL)
	var x1 := floori(maxf(a.x, maxf(b.x, c.x)) / CELL)
	var z0 := floori(minf(a.z, minf(b.z, c.z)) / CELL)
	var z1 := floori(maxf(a.z, maxf(b.z, c.z)) / CELL)
	var area := (b.x - a.x) * (c.z - a.z) - (c.x - a.x) * (b.z - a.z)
	if absf(area) < 1e-6:
		return
	for i in range(x0, x1 + 1):
		for j in range(z0, z1 + 1):
			var px := (i + 0.5) * CELL
			var pz := (j + 0.5) * CELL
			var w1 := ((b.x - px) * (c.z - pz) - (c.x - px) * (b.z - pz)) / area
			var w2 := ((c.x - px) * (a.z - pz) - (a.x - px) * (c.z - pz)) / area
			var w3 := 1.0 - w1 - w2
			if w1 < -0.001 or w2 < -0.001 or w3 < -0.001:
				continue
			_keep(low, Vector3(px, a.y * w1 + b.y * w2 + c.y * w3, pz), kind)

static func _keep(low: Dictionary, p: Vector3, kind: String) -> void:
	var cell := Vector2i(floori(p.x / CELL), floori(p.z / CELL))
	if not low.has(cell) or p.y < float(low[cell][0]):
		low[cell] = [p.y, kind, p.x, p.z]

# ---- props, rocks, trees, stairs --------------------------------------------------------------------------------------

## Each prop placed outdoors (Props/<Site>, Grants/Jetty/Props: their `placed` metadata) on its floor: its base (the
## origin, on the floor) against what is under its footprint's corners and middle. Props set on another prop or hung
## on a wall are skipped (they rest on what the site's own colliders are).
static func _check_props(space: PhysicsDirectSpaceState3D, environment: Node3D) -> Array:
	var issues := []
	var sites := []
	var props := environment.get_node_or_null("Props")
	if props:
		sites.append_array(props.get_children())
	var jetty := environment.get_node_or_null("Grants/Jetty/Props")
	if jetty:
		sites.append(jetty)
	for site: Node in sites:
		if not site.has_meta("placed"):
			continue
		var exclude := _rids(_bodies(site))
		for entry: Array in site.get_meta("placed"):
			if entry.size() > 4 and entry[4] != "floor":
				continue
			var prop: String = entry[0]
			var at: Vector3 = entry[1]
			var corners: PackedVector2Array = entry[3]
			var samples := [Vector2(at.x, at.z)]
			for corner in corners:
				# A little in from the bounds' corner, where a leg or the base stands.
				samples.append(corner.lerp(Vector2(at.x, at.z), 0.15))
			var gaps := []
			for p: Vector2 in samples:
				gaps.append(at.y - ground(space, p.x, p.y, at.y + 0.35, exclude))
			var high := -INF
			var lowest := INF
			for gap: float in gaps:
				high = maxf(high, gap)
				lowest = minf(lowest, gap)
			var name := "%s/%s" % [site.get_parent().name, site.name]
			if lowest > TOUCH:
				issues.append({"kind": "floating", "piece": name, "at": at, "size": 0.0, "gap": lowest,
					"note": "the %s stands %.2f m over its floor" % [prop, lowest]})
			elif high > 0.08:
				issues.append({"kind": "perched", "piece": name, "at": at, "size": 0.0, "gap": high,
					"note": "a corner of the %s is %.2f m over the ground" % [prop, high]})
			elif float(gaps[0]) < -SUNK - (0.06 if prop == "stepping_stone" else 0.0):
				issues.append({"kind": "sunk", "piece": name, "at": at, "size": 0.0, "gap": gaps[0],
					"note": "the %s is %.2f m under its floor" % [prop, -float(gaps[0])]})
	return issues

## Each loose rock (Rocks/Cell_*: one part per rock): its lowest point must meet the ground (or another rock), and
## no more than half of its underside may show over the slope.
static func _check_rocks(space: PhysicsDirectSpaceState3D, environment: Node3D) -> Array:
	var issues := []
	var rocks := environment.get_node_or_null("Rocks")
	if rocks == null:
		return issues
	var boxes := []
	var parts := []
	for cell: Node in rocks.get_children():
		if not cell is MeshInstance3D:
			continue
		var tris := _triangles({"meshes": [cell], "fallback": "concrete"})
		for part: Array in components(tris):
			parts.append(part)
			boxes.append(_bounds(part))
	var no_exclude: Array[RID] = []
	for index in parts.size():
		var part: Array = parts[index]
		var box: AABB = boxes[index]
		var size := maxf(box.size.x, box.size.z)
		if box.end.y < Layout.SEA_LEVEL - 1.5:
			continue  # under the sea where nobody sees it
		# Where it comes nearest the ground (on a slope that need not be its lowest point).
		var lowest := Vector3(0, INF, 0)
		var points := {}
		var gap := INF
		for tri: Array in part:
			for k in 3:
				var p: Vector3 = tri[k]
				points[_key(p)] = p
				var g := p.y - Terrain.height_at(p.x, p.z)
				if g < gap:
					gap = g
					lowest = p
		var field := Terrain.height_at(lowest.x, lowest.z)
		if gap > TOUCH:
			# Resting on another rock?
			var resting := false
			for other in boxes.size():
				if other != index and (boxes[other] as AABB).grow(0.02).has_point(lowest):
					resting = true
					break
			if not resting:
				issues.append({"kind": "floating", "piece": "Rocks", "at": lowest, "size": size, "gap": gap,
					"note": "a rock %.1f m across comes no nearer the ground than %.2f m" % [size, gap]})
				continue
		# Its underside: the points below its middle. How many of them hang over the ground, and by how much.
		var middle := box.get_center().y
		var under := 0
		var shown := 0
		var worst := 0.0
		var worst_at := lowest
		for p: Vector3 in points.values():
			if p.y > middle:
				continue
			under += 1
			var g := p.y - Terrain.height_at(p.x, p.z)
			if g > 0.06:
				shown += 1
				if g > worst:
					worst = g
					worst_at = p
		if under > 0 and float(shown) / under > 0.5 and worst > 0.2 and worst > size * 0.12:
			issues.append({"kind": "perched", "piece": "Rocks", "at": worst_at, "size": size, "gap": worst,
				"note": "a rock %.1f m across shows %d%% of its underside over the slope, up to %.2f m" % [size, roundi(100.0 * shown / under), worst]})
		elif _buried(points.values()) and box.end.y > Layout.SEA_LEVEL - 0.5:
			issues.append({"kind": "sunk", "piece": "Rocks", "at": box.get_center(), "size": size, "gap": box.end.y - field,
				"note": "a rock %.1f m across is wholly buried" % size})
	return issues

## Whether no corner of a rock shows over the ground.
static func _buried(points: Array) -> bool:
	for p: Vector3 in points:
		if p.y > Terrain.height_at(p.x, p.z) + 0.02:
			return false
	return true

## Each tree the forest grows (Flora's `instances`): its trunk's foot on the ground, all round.
static func _check_trees(space: PhysicsDirectSpaceState3D, environment: Node3D) -> Array:
	var issues := []
	var flora := environment.get_node_or_null("Flora")
	if flora == null or not flora.has_meta("instances"):
		return issues
	var Flora: GDScript = load("res://scripts/nordic/flora.gd")
	var instances: Dictionary = flora.get_meta("instances")
	for variant: String in instances:
		if not Flora.TREES.has(variant):
			continue
		var floats: PackedFloat32Array = instances[variant]
		for start in range(0, floats.size(), Flora.INSTANCE_FLOATS):
			var base := Vector3(floats[start + 3], floats[start + 7], floats[start + 11])
			# Those anyone could come near enough to see their foot: the walkable world and a little round it.
			if not Layout.REACH.grow(25.0).has_point(Vector2(base.x, base.z)):
				continue
			var scale := Vector3(floats[start], floats[start + 4], floats[start + 8]).length()
			var radius := float(Flora.TREES[variant].get("trunk", 0.2)) * scale
			var worst := -INF
			var least := INF
			for k in 5:
				var offset := Vector2.ZERO if k == 0 else Vector2.from_angle(TAU * k / 4.0) * radius
				var g := base.y - Terrain.height_at(base.x + offset.x, base.z + offset.y)
				worst = maxf(worst, g)
				least = minf(least, g)
			if least > TOUCH:
				issues.append({"kind": "floating", "piece": "Flora/" + variant, "at": base, "size": radius * 2.0, "gap": least,
					"note": "a %s's trunk stands %.2f m over the ground" % [variant, least]})
			elif worst > 0.12:
				issues.append({"kind": "perched", "piece": "Flora/" + variant, "at": base, "size": radius * 2.0, "gap": worst,
					"note": "a %s's trunk shows %.2f m of air on its downhill side" % [variant, worst]})
	return issues

## Where steps and ways meet what they land on: the homes' stair feet (their markers) on the boardwalk or the ground,
## each boardwalk's ends on what is beyond them, the cliff stair's flights on their landings.
static func _check_stairs(space: PhysicsDirectSpaceState3D, environment: Node3D) -> Array:
	var issues := []
	var anchors := Layout.anchors()
	for building: String in anchors["homes"]:
		var holder := environment.get_node_or_null("Buildings/" + building.to_pascal_case())
		var exclude := _rids(_bodies(holder)) if holder else ([] as Array[RID])
		for marker: String in anchors["homes"][building]["stairs"]:
			if "Courtyard" in marker:
				continue
			var at: Vector3 = (anchors["homes"][building]["stairs"][marker] as Transform3D).origin
			# Just out from the foot of the steps (a marker faces away from its building: its -Z).
			var out: Vector3 = -(anchors["homes"][building]["stairs"][marker] as Transform3D).basis.z
			var p := at + out * 0.3
			var gap := at.y - ground(space, p.x, p.z, at.y + 0.3, exclude)
			if absf(gap) > STEP:
				issues.append({"kind": "stair_step", "piece": "Buildings/%s %s" % [building.to_pascal_case(), marker], "at": at, "size": 0.0,
					"gap": gap, "note": "the steps land %.2f m %s what is at their foot" % [absf(gap), "over" if gap > 0 else "under"]})
	# A boardwalk's end on rock: the deck's end against the rock just beyond it (the step on and off).
	for route_name: String in Layout.BOARDWALKS:
		var route: Array = Layout.BOARDWALKS[route_name]
		for end in 2:
			# An end laid to a building's stair foot is judged with the stair (above).
			if Layout.BOARDWALK_ENDS[route_name][end] != null:
				continue
			var tip: Vector3 = route[0] if end == 0 else route[-1]
			var next: Vector3 = route[1] if end == 0 else route[-2]
			var out := Vector3(tip.x - next.x, 0.0, tip.z - next.z).normalized()
			var p := tip + out * 0.6
			var no_exclude: Array[RID] = []
			var beyond := ground(space, p.x, p.z, tip.y + 0.3, no_exclude)
			if beyond < Layout.SEA_LEVEL + 0.2:
				continue
			var gap := tip.y - beyond
			if absf(gap) > 0.22:
				issues.append({"kind": "stair_step", "piece": "Boardwalks/%s %s" % [route_name.capitalize(), "start" if end == 0 else "end"],
					"at": tip, "size": 0.0, "gap": gap,
					"note": "the deck's end stands %.2f m %s what is beyond it" % [absf(gap), "over" if gap > 0 else "under"]})
	return issues

# ---- the report ---------------------------------------------------------------------------------------------------------

static func summary(issues: Array) -> Dictionary:
	var counts := {}
	for issue: Dictionary in issues:
		counts[issue["kind"]] = int(counts.get(issue["kind"], 0)) + 1
	return counts

static func line(issue: Dictionary) -> String:
	var at: Vector3 = issue["at"]
	return "%-10s %-34s at (%7.2f, %6.2f, %7.2f)  %s" % [issue["kind"], issue["piece"], at.x, at.y, at.z, issue["note"]]

static func report(issues: Array) -> String:
	var lines := PackedStringArray()
	var counts := summary(issues)
	var parts := PackedStringArray()
	for kind: String in counts:
		parts.append("%d %s" % [counts[kind], kind])
	lines.append("GROUNDING %d issues%s" % [issues.size(), (": " + ", ".join(parts)) if not parts.is_empty() else ""])
	for issue: Dictionary in issues:
		lines.append("  " + line(issue))
	return "\n".join(lines)
