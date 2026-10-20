extends RefCounted
## Bake-time: the rock kits (DECISIONS 117; docs/research/materials_vegetation.md, action 15). The height field draws
## the islands at 0.5 m, so where a shore meets the water it stair-steps and its steep faces read soft; over it, at the
## shores and on the islands' backs, lie big sculpted pieces of the islands' own granite (tools/blender/rocks/kits.py:
## whalebacks, shelf slabs, cliff plates and scree aprons, baked as the loose rocks are), so the silhouette and the
## waterline are rock. Each is sunk into the field along the way the ice moved (Layout.ICE: its stoss end up-ice), a
## whaleback's or a slab's top a hand or two over the ground round it, a plate's face and an apron's toe toward the sea;
## its skirt goes down well into the field, so it is never seen to end.
##
## Built after the flora (nordic.gd), so no kit swallows a tree; nothing lies on a way, a deck, a plot, a footprint,
## the landing or where the falls land (Rocks.blocked). Merged per CELL into the Rocks node beside the loose rocks (the
## grounding check and Rocks.take_ground treat them as rocks), in the rock material with the kits' own baked atlas
## (Materials.kit_rock()); those within the player's reach get a convex collider.
const Layout = preload("res://scripts/nordic/layout.gd")
const Terrain = preload("res://scripts/nordic/terrain.gd")
const Rocks = preload("res://scripts/nordic/rocks.gd")
const Materials = preload("res://scripts/nordic/materials.gd")
const Mesher = preload("res://scripts/nordic/mesher.gd")
const Kit = preload("res://scripts/geometry.gd")

const SOURCE := "res://assets/nordic/rocks/kits.glb"
## kit_00..04 whalebacks, 05..07 shelf slabs, 08..10 cliff plates, 11..12 scree aprons (kits.py's KINDS).
const WHALEBACKS := [0, 1, 2, 3, 4]
const SLABS := [5, 6, 7]
const PLATES := [8, 9, 10]
const APRONS := [11, 12]
const COUNT := 13
const CELL := 32.0
## Where they are laid (x, z): the islands round the places, as the loose rocks are.
const AREA := Rect2(-96.0, -72.0, 160.0, 136.0)

## Every kit laid by the last build(): [variant, transform, size (its radius in plan, m)].
static var placed: Array = []

static var _arrays := {}
static var _shapes := {}

## A kit's surface arrays as built (UV its atlas cell, with tangents), with the rock shader's masks: COLOR r a little
## moss low down, a the falls' spray (none).
static func arrays(variant: int) -> Array:
	if _arrays.has(variant):
		return _arrays[variant]
	var scene := load(SOURCE) as PackedScene
	assert(scene != null, "The rock kits are built by tools/blender/rocks/build.sh --kits: " + SOURCE)
	var root := scene.instantiate()
	var node := root.find_child("kit_%02d" % variant, true, false) as MeshInstance3D
	var source := node.mesh.surface_get_arrays(0)
	root.free()
	var vertices: PackedVector3Array = source[Mesh.ARRAY_VERTEX]
	var noise := FastNoiseLite.new()
	noise.seed = 900 + variant
	noise.frequency = 0.7
	var colors := PackedColorArray()
	colors.resize(vertices.size())
	for k in vertices.size():
		var p := vertices[k]
		colors[k] = Color(clampf(0.08 + 0.3 * (1.0 - smoothstep(-0.2, 0.6, p.y)) + 0.15 * noise.get_noise_3dv(p), 0.0, 1.0), 0.0, 0.0, 0.0)
	var result := []
	result.resize(Mesh.ARRAY_MAX)
	result[Mesh.ARRAY_VERTEX] = vertices
	result[Mesh.ARRAY_NORMAL] = source[Mesh.ARRAY_NORMAL]
	result[Mesh.ARRAY_TANGENT] = source[Mesh.ARRAY_TANGENT]
	result[Mesh.ARRAY_COLOR] = colors
	result[Mesh.ARRAY_TEX_UV] = source[Mesh.ARRAY_TEX_UV]
	result[Mesh.ARRAY_INDEX] = source[Mesh.ARRAY_INDEX]
	_arrays[variant] = result
	return result

static func mesh(variant: int) -> ArrayMesh:
	var made := ArrayMesh.new()
	made.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays(variant))
	return made

## What placing needs of a kit's shape: its top (m over its ground line), its radius in plan at the ground line, the
## ring of points where it meets the ground line and the ring at its skirt's foot (each a few dozen), and the points of
## what shows (over the ground line: their hull, to tell it is not buried).
static func shape(variant: int) -> Dictionary:
	if _shapes.has(variant):
		return _shapes[variant]
	var vertices: PackedVector3Array = arrays(variant)[Mesh.ARRAY_VERTEX]
	var top := -INF
	var low := INF
	for p in vertices:
		top = maxf(top, p.y)
		low = minf(low, p.y)
	var ring := _ring(vertices, 0.0, 0.25)
	var foot := _ring(vertices, low + 0.3, 0.3)
	var radius := 0.0
	for p: Vector3 in ring:
		radius = maxf(radius, Vector2(p.x, p.z).length())
	var shown := PackedVector3Array()
	for p in vertices:
		if p.y > -0.4:
			shown.append(p)
	var result := {"top": top, "low": low, "radius": radius, "ring": ring, "foot": foot, "hull": _hull(shown, 64)}
	_shapes[variant] = result
	return result

## The outermost points at height y (within `band`) in 32 directions round the kit's middle.
static func _ring(vertices: PackedVector3Array, y: float, band: float) -> PackedVector3Array:
	var best := []
	best.resize(32)
	var reach := PackedFloat32Array()
	reach.resize(32)
	reach.fill(-1.0)
	for p in vertices:
		if absf(p.y - y) > band:
			continue
		var d := Vector2(p.x, p.z)
		var k := posmod(roundi(atan2(d.y, d.x) / TAU * 32.0), 32)
		if d.length() > reach[k]:
			reach[k] = d.length()
			best[k] = p
	var ring := PackedVector3Array()
	for k in 32:
		if reach[k] >= 0.0:
			ring.append(Vector3(best[k].x, y, best[k].z))
	return ring

## A convex hull's points: the extremes in `count` directions.
static func _hull(points: PackedVector3Array, count: int) -> PackedVector3Array:
	var kept := PackedVector3Array()
	for k in count:
		var phi := acos(1.0 - 2.0 * (k + 0.5) / count)
		var theta := PI * (1.0 + sqrt(5.0)) * k
		var direction := Vector3(cos(theta) * sin(phi), cos(phi), sin(theta) * sin(phi))
		var best := points[0]
		for p in points:
			if p.dot(direction) > best.dot(direction):
				best = p
		if not kept.has(best):
			kept.append(best)
	return kept

static func clear_caches() -> void:
	_arrays.clear()
	_shapes.clear()
	placed = []

# ---- where they lie --------------------------------------------------------------------------------------------------

static func build(world: Node3D) -> void:
	if not ResourceLoader.exists(SOURCE):
		push_warning("No rock kits (%s): tools/blender/rocks/build.sh --kits." % SOURCE)
		return
	var started := Time.get_ticks_msec()
	var random := RandomNumberGenerator.new()
	random.seed = 3111
	var trees := _trees(world)
	var taken: Array = []   # [Vector2 centre, radius]
	var items: Array = []
	var counts := {"whaleback": 0, "slab": 0, "plate": 0, "apron": 0, "top": 0, "rejected": 0}
	# The shores: every point of the field where the land meets the sea, in a shuffled order, each taken if there is
	# room for a kit there (they may overlap a little, so the shore is rock from one to the next).
	var shore := _shore_points(random)
	for at: Vector2 in shore:
		var item := _shore_kit(at, random)
		if item.is_empty():
			continue
		if not _room(item, taken, trees, 0.55):
			continue
		if not _bed(item):
			counts["rejected"] += 1
			continue
		items.append(item)
		taken.append([Vector2(item[1].origin.x, item[1].origin.z), item[2]])
		counts[_kind(item[0])] += 1
	# The islands' backs: whalebacks and slabs breaking through the thin soil in patches.
	var patches := FastNoiseLite.new()
	patches.seed = 2112
	patches.frequency = 0.045
	for k in 6000:
		var at := Vector2(random.randf_range(AREA.position.x, AREA.end.x), random.randf_range(AREA.position.y, AREA.end.y))
		var h := Terrain.height_at(at.x, at.y)
		if h < 1.4 or at.x < Terrain.cliff_foot(at.y) + 6.0:
			continue
		if patches.get_noise_2dv(at) < 0.0 or Terrain.normal_at(at.x, at.y).y < 0.75:
			continue
		var variant: int = WHALEBACKS[random.randi() % WHALEBACKS.size()] if random.randf() < 0.65 else SLABS[random.randi() % SLABS.size()]
		var item := _laid(variant, at, random.randf_range(0.5, 0.85), _along_ice(random, 0.4), random.randf_range(0.15, 0.45), random, 1.7)
		if item.is_empty():
			continue
		if not _room(item, taken, trees, 0.9):
			continue
		if not _bed(item):
			counts["rejected"] += 1
			continue
		items.append(item)
		taken.append([at, item[2]])
		counts["top"] += 1
	placed = items
	var root := world.get_node_or_null("Rocks") as Node3D
	if root == null:
		root = Node3D.new()
		root.name = "Rocks"
		world.add_child(root)
	_merge(root, items)
	var colliders := _colliders(root, items)
	print("Nordic rock kits: %d on the shores (%d whalebacks, %d slabs, %d plates, %d aprons), %d on the islands' backs, %d left out where they would not bed; %d colliders, %d ms." % [
		items.size() - counts["top"], counts["whaleback"], counts["slab"], counts["plate"], counts["apron"], counts["top"],
		counts["rejected"], colliders, Time.get_ticks_msec() - started])

static func _kind(variant: int) -> String:
	if variant in WHALEBACKS:
		return "whaleback"
	if variant in SLABS:
		return "slab"
	return "plate" if variant in PLATES else "apron"

## The points on a 1 m lattice (jittered) on land with the sea beside them, shuffled.
static func _shore_points(random: RandomNumberGenerator) -> Array:
	var points: Array = []
	var z := AREA.position.y
	while z < AREA.end.y:
		var x := AREA.position.x
		while x < AREA.end.x:
			var px := x + random.randf_range(-0.4, 0.4)
			var pz := z + random.randf_range(-0.4, 0.4)
			x += 1.0
			if px < Terrain.cliff_foot(pz) + 5.0:
				continue
			# On land, with the sea within a metre and a half of it.
			var h := Terrain.height_at(px, pz)
			if h < 0.0 or h > 3.0:
				continue
			for d: Vector2 in [Vector2(1.5, 0.0), Vector2(-1.5, 0.0), Vector2(0.0, 1.5), Vector2(0.0, -1.5)]:
				if Terrain.height_at(px + d.x, pz + d.y) < Layout.SEA_LEVEL:
					points.append(Vector2(px, pz))
					break
		z += 1.0
	# Fisher-Yates with the build's own random, so the same seed lays the same shore.
	for k in range(points.size() - 1, 0, -1):
		var j := random.randi() % (k + 1)
		var swap = points[k]
		points[k] = points[j]
		points[j] = swap
	return points

## The way the sea lies from (x, z): downhill on the ground (x, z), or nothing where the ground is level.
static func _seaward(at: Vector2) -> Vector2:
	var n := Terrain.normal_at(at.x, at.y)
	var down := Vector2(n.x, n.z)
	if down.length() < 0.05:
		# Level here: toward the lower of the ground a few metres round.
		var best := Vector2.ZERO
		var lowest := INF
		for k in 8:
			var d := Vector2.RIGHT.rotated(TAU * k / 8.0)
			var h := Terrain.height_at(at.x + d.x * 3.0, at.y + d.y * 3.0)
			if h < lowest:
				lowest = h
				best = d
		return best
	return down.normalized()

## A shore kit at `at`: a plate where the shore is steep (an apron instead below a lee face), a whaleback or a slab
## where it is gentler.
static func _shore_kit(at: Vector2, random: RandomNumberGenerator) -> Array:
	var sea := _seaward(at)
	if sea == Vector2.ZERO:
		return []
	# Not on a reef that barely breaks the water (a kit there would stand as a black plank in the tar band).
	var crest := -INF
	for k in 8:
		var d := Vector2.RIGHT.rotated(TAU * k / 8.0) * 5.0
		crest = maxf(crest, Terrain.height_at(at.x + d.x, at.y + d.y))
	if crest < 0.7:
		return []
	# How steep the land is just inland of the waterline.
	var inland := at - sea * 1.5
	var steepness := 1.0 - Terrain.normal_at(inland.x, inland.y).y
	var ice := Rocks.ice_way()
	var lee := sea.dot(ice) > 0.35
	var roll := random.randf()
	var variant: int
	var yaw: float
	var scale := random.randf_range(0.72, 1.12)
	var rise := random.randf_range(0.2, 0.65)
	if steepness > 0.35:
		if lee and roll < 0.45:
			variant = APRONS[random.randi() % APRONS.size()]
			rise = random.randf_range(0.0, 0.3)
		else:
			variant = PLATES[random.randi() % PLATES.size()]
			rise = random.randf_range(0.05, 0.4)
		# Its face (+x) toward the sea.
		yaw = atan2(-sea.y, sea.x) + random.randf_range(-0.25, 0.25)
	elif roll < 0.62:
		variant = WHALEBACKS[random.randi() % WHALEBACKS.size()]
		yaw = _along_ice(random, 0.5)
	else:
		variant = SLABS[random.randi() % SLABS.size()]
		yaw = _along_ice(random, 0.7)
	# Its middle a little out from the waterline for a plate (its face in the water), on it for the rest.
	var centre: Vector2 = at + sea * (float(shape(variant)["radius"]) * scale * (0.25 if variant in PLATES else 0.0))
	var item := _laid(variant, centre, scale, yaw, rise, random)
	if item.is_empty() and not variant in PLATES:
		# The land rises too steeply behind it for a dome: a plate, its face to the sea.
		variant = PLATES[random.randi() % PLATES.size()]
		centre = at + sea * (float(shape(variant)["radius"]) * scale * 0.25)
		item = _laid(variant, centre, scale, atan2(-sea.y, sea.x) + random.randf_range(-0.25, 0.25), random.randf_range(0.05, 0.4), random)
	return item

static func _along_ice(random: RandomNumberGenerator, spread: float) -> float:
	var ice := Rocks.ice_way()
	return atan2(-ice.y, ice.x) + random.randf_range(-spread, spread)

## Kit `variant` at `centre`, scaled and turned, its top `rise` over the highest ground under it (so it stands out of
## the ground round it, and on a shore out of the sea), a slab tilted a little with the ground. [variant, transform,
## radius] or [] where the ground under it falls away too far for it.
static func _laid(variant: int, centre: Vector2, scale: float, yaw: float, rise: float, random: RandomNumberGenerator, fall := 1.1) -> Array:
	var form := shape(variant)
	var basis := Basis(Vector3.UP, yaw)
	if variant in SLABS:
		var n := Terrain.normal_at(centre.x, centre.y)
		var tilt := Vector3.UP.cross(n)
		if tilt.length() > 0.001:
			basis = Basis(tilt.normalized(), minf(Vector3.UP.angle_to(n) * 0.5, 0.12)) * basis
	basis = basis.scaled(Vector3.ONE * scale)
	var highest := -INF
	var lowest := INF
	var ceiling := INF
	var probe := Transform3D(basis, Vector3(centre.x, 0.0, centre.y))
	for p: Vector3 in form["ring"]:
		var w := probe * (p * Vector3(0.7, 1.0, 0.7))
		var pad := pad_level(Vector2(w.x, w.z), 0.5)
		if not is_nan(pad):
			# Under a building's level ground: it stays a little under that, its back buried in the pad's edge.
			ceiling = minf(ceiling, pad - 0.25)
			continue
		var h := maxf(Terrain.height_at(w.x, w.z), Layout.SEA_LEVEL - 0.3)
		highest = maxf(highest, h)
		lowest = minf(lowest, h)
	if highest == -INF:
		return []
	highest = maxf(highest, Terrain.height_at(centre.x, centre.y))
	var top: float = form["top"] * scale
	if variant in APRONS:
		# An apron lies at the foot of the face behind it: its back against the face, its toe in the water.
		var y_apron := maxf(Terrain.height_at(centre.x, centre.y), Layout.SEA_LEVEL - 0.3) + rise - top * 0.5
		return [variant, Transform3D(basis, Vector3(centre.x, y_apron, centre.y)), float(form["radius"]) * scale]
	# Too much fall under it: it would stand as a wall on its downhill side.
	if highest - lowest > top * fall + 0.6:
		return []
	var y := minf(highest + rise, ceiling) - top
	return [variant, Transform3D(basis, Vector3(centre.x, y, centre.y)), float(form["radius"]) * scale]

## Whether a kit has room: off the ways and the built places, clear of the trees, and apart from the other kits by
## `apart` of their two radii.
static func _room(item: Array, taken: Array, trees: Array, apart: float) -> bool:
	var xform: Transform3D = item[1]
	var at := Vector2(xform.origin.x, xform.origin.z)
	var radius: float = item[2]
	var top_y: float = xform.origin.y + float(shape(item[0])["top"]) * xform.basis.get_scale().x
	var pad := pad_level(at, 0.3)
	if Rocks.blocked(at.x, at.y, 0.0, false) or (not is_nan(pad) and top_y > pad - 0.1):
		return false
	for other: Array in taken:
		var room: float = (radius + float(other[1])) * apart
		if (other[0] as Vector2).distance_squared_to(at) < room * room:
			return false
	for tree: Vector2 in trees:
		if tree.distance_squared_to(at) < pow(radius * 0.6 + 0.5, 2.0):
			return false
	# Within the player's reach, not standing out into deep water: someone who climbed it could be carried off it into
	# the deep (tools/jump_probe.gd) where the sea floor drops away steeply all along its seaward side.
	if Layout.REACH.grow(4.0).has_point(at) and top_y > Layout.SEA_LEVEL + 0.3:
		var outer: PackedVector3Array = shape(item[0])["ring"]
		var deep := 0
		for k in outer.size():
			var w := xform * (outer[k] * Vector3(1.15, 1.0, 1.15))
			if Terrain.height_at(w.x, w.z) < Layout.SEA_LEVEL - 0.8:
				deep += 1
		if deep > outer.size() * 0.4:
			return false
	# Nothing of it on a way: its ground ring clear of them too.
	var form := shape(item[0])
	var ring: PackedVector3Array = form["ring"]
	for k in range(0, ring.size(), 4):
		var w := xform * ring[k]
		var under := pad_level(Vector2(w.x, w.z), 0.5)
		if Rocks.blocked(w.x, w.z, 0.4, false) or (not is_nan(under) and top_y > under - 0.1):
			return false
	return true

## The level ground a building stands on (Terrain.PADS: its footprint, terrace and decks) at `at`, within `room` of
## it, or NAN. A kit may come to a terrace's edge (the hall's front meets the water as rock), but only lower than it.
static func pad_level(at: Vector2, room: float) -> float:
	for label: String in Terrain.PADS:
		var spec: Dictionary = Layout.BUILDINGS[label]
		var frame := Terrain._frame(spec["at"], spec["facing"])
		var local := frame.affine_inverse() * at
		var pad: Array = (Terrain.PADS[label] as Array)[0]
		if (pad[0] as Rect2).grow(room).has_point(local):
			return (spec["at"] as Vector3).y + float(pad[1])
	return NAN

## Bedded in the ground: its skirt's foot under the ground (or deep enough in the sea not to be seen) all round, so it
## is never seen to end; true if so, after lowering it as much as its top allows.
static func _bed(item: Array) -> bool:
	var xform: Transform3D = item[1]
	var form := shape(item[0])
	var scale := xform.basis.get_scale().x
	var foot: PackedVector3Array = form["foot"]
	var hull: PackedVector3Array = form["hull"]
	for attempt in 4:
		# (Even deep in the sea: under clear water a skirt hanging over the sea floor would show.)
		var showing := 0
		for p: Vector3 in foot:
			var w := xform * p
			if w.y > Terrain.height_at(w.x, w.z) + 0.05:
				showing += 1
		if showing <= foot.size() / 8:
			# And enough of it shows over the ground (never wholly buried).
			var shown := 0
			for p: Vector3 in hull:
				var w := xform * p
				if w.y > Terrain.height_at(w.x, w.z) + 0.15:
					shown += 1
			if shown < hull.size() / 5:
				return false
			item[1] = xform
			return true
		xform.origin.y -= 0.25 * scale
		# Never so deep that its top no longer shows.
		var top: float = xform.origin.y + float(form["top"]) * scale
		if top < Terrain.height_at(xform.origin.x, xform.origin.z) + 0.05:
			return false
	return false

## The trees the flora planted (trunks on the ground, x and z).
static func _trees(world: Node3D) -> Array:
	var trunks: Array = []
	var flora := world.get_node_or_null("Flora")
	if flora == null or not flora.has_meta("instances"):
		return trunks
	var flora_script: GDScript = load("res://scripts/nordic/flora.gd")
	var instances: Dictionary = flora.get_meta("instances")
	for variant: String in instances:
		if not flora_script.TREES.has(variant):
			continue
		var floats: PackedFloat32Array = instances[variant]
		for start in range(0, floats.size(), flora_script.INSTANCE_FLOATS):
			trunks.append(Vector2(floats[start + 3], floats[start + 11]))
	return trunks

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
			st.append_from(Kit.cached("nordic|kit|%d" % variant, func(): return mesh(variant)), 0, item[1])
		var merged := st.commit()
		merged.surface_set_material(0, Materials.kit_rock())
		var instance := MeshInstance3D.new()
		instance.name = "Kits_%d_%d" % [key.x, key.y]
		instance.mesh = Mesher.with_lods(merged)
		root.add_child(instance)

## The triangles of kit `variant` laid at `xform` that reach above `above` (y), for a collider.
static func _faces(variant: int, xform: Transform3D, above: float) -> PackedVector3Array:
	var vertices: PackedVector3Array = arrays(variant)[Mesh.ARRAY_VERTEX]
	var indices: PackedInt32Array = arrays(variant)[Mesh.ARRAY_INDEX]
	var faces := PackedVector3Array()
	for k in range(0, indices.size(), 3):
		var a := xform * vertices[indices[k]]
		var b := xform * vertices[indices[k + 1]]
		var c := xform * vertices[indices[k + 2]]
		if maxf(a.y, maxf(b.y, c.y)) > above:
			# (Godot's front face is clockwise: the collider takes the drawn winding.)
			faces.append_array(PackedVector3Array([a, b, c]))
	return faces

## Colliders for the kits standing out of the water within the player's reach.
static func _colliders(root: Node3D, items: Array) -> int:
	var group := Node3D.new()
	group.name = "KitColliders"
	root.add_child(group)
	var count := 0
	var reach := Layout.REACH.grow(4.0)
	for item: Array in items:
		var xform: Transform3D = item[1]
		var form := shape(item[0])
		if not reach.has_point(Vector2(xform.origin.x, xform.origin.z)):
			continue
		if xform.origin.y + float(form["top"]) * xform.basis.get_scale().x < Layout.SEA_LEVEL + 0.15:
			continue
		# Its own surface (not a hull, which would bulge out over the water past the rock you see), down to a little under
		# the water: there the player's wading limit holds as it does on the land's own steep shores.
		var faces := _faces(item[0], xform, Layout.SEA_LEVEL - 0.25)
		if faces.size() < 36:
			continue
		var body := StaticBody3D.new()
		body.name = "Kit"
		var collision := CollisionShape3D.new()
		var surface := ConcavePolygonShape3D.new()
		surface.set_faces(faces)
		collision.shape = surface
		body.add_child(collision)
		group.add_child(body)
		count += 1
	return count
