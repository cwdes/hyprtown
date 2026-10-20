extends RefCounted
## Bake-time: sculpted gneiss on the fjord's wall and at its foot (DECISIONS 131). The wall (fjord.gd) is a half-metre
## grid; beside the cliff stair and Genesis' ledge, where it is seen from a step away, masses of its own layered rock
## (tools/blender/rocks/cliff.py: cliff.glb, baked as the rock kits are) are set into the face so the near faces are real
## geometry: ledges and overhangs along the layers, cracked and chipped arrises. At the foot of the scree cones beyond
## the landing the rock kits' aprons of fallen blocks (kits.py) lie against the wall. Both are drawn in the cliff's
## material with their own baked atlas (Materials.cliff_kit(): nordic_cliff_kit.gdshader), so they are the wall's
## banded gneiss with its streaks, lichen and moss.
##
## Nothing is set where anyone walks or stands: every point of a piece is kept out of the stair's lanes and turns (and
## the headroom over them), the landing, the ledge, the cliff house and the falls; each piece's back is buried in the
## wall, so it is never seen to end. They have no colliders: none is within reach of a walking line.
const Layout = preload("res://scripts/nordic/layout.gd")
const Fjord = preload("res://scripts/nordic/fjord.gd")
const Terrain = preload("res://scripts/nordic/terrain.gd")
const Materials = preload("res://scripts/nordic/materials.gd")
const Mesher = preload("res://scripts/nordic/mesher.gd")
const Kit = preload("res://scripts/geometry.gd")

const SOURCE := "res://assets/nordic/rocks/cliff.glb"
const COUNT := 6
## Where the pieces are set (z along the wall, y up it): round the stair and the ledge.
const ALONG := Vector2(-62.0, 6.0)
const UP := Vector2(1.2, 52.0)
const TRIES := 900
## How far apart two of the same mass stand, and how far along and up the face a mass keeps from one right over or
## under it (m).
const SAME_REACH := 10.0
## The mass whose thin layers step back one over the next like the rungs of a ladder (cliff.py's fourth): from the
## landing it read as one wherever it stood, so it is left off the wall; the others are drawn in its place.
const LADDERS := [3]
const KEPT := [0, 1, 2, 4, 5]
const STACK_REACH := Vector2(2.8, 14.0)
const CELL := 24.0

## Every piece set into the wall by the last build(), and every apron at the scree's foot (the rock kits' variants,
## waterline.gd draws their foam): [variant, transform, ...].
static var placed: Array = []
static var aprons: Array = []

static var _arrays := {}
static var _points := {}

## A piece's surface arrays as built (UV its atlas cell, with tangents).
static func source_arrays(variant: int) -> Array:
	if _arrays.has(variant):
		return _arrays[variant]
	var scene := load(SOURCE) as PackedScene
	assert(scene != null, "The wall's gneiss is built by tools/blender/rocks/build.sh --cliff: " + SOURCE)
	var root := scene.instantiate()
	var node := root.find_child("cliff_%02d" % variant, true, false) as MeshInstance3D
	var arrays := node.mesh.surface_get_arrays(0)
	root.free()
	_arrays[variant] = arrays
	return arrays

## A few dozen of the piece's points spread over it (the extremes in many directions), for the clearance checks.
static func points(variant: int) -> PackedVector3Array:
	if _points.has(variant):
		return _points[variant]
	var vertices: PackedVector3Array = source_arrays(variant)[Mesh.ARRAY_VERTEX]
	var kept := PackedVector3Array()
	var count := 96
	for k in count:
		var phi := acos(1.0 - 2.0 * (k + 0.5) / count)
		var theta := PI * (1.0 + sqrt(5.0)) * k
		var direction := Vector3(cos(theta) * sin(phi), cos(phi), sin(theta) * sin(phi))
		var best := vertices[0]
		for p in vertices:
			if p.dot(direction) > best.dot(direction):
				best = p
		if not kept.has(best):
			kept.append(best)
	# And a grid of its front's points (what is most likely to reach into a lane).
	var step := maxi(1, vertices.size() / 160)
	for i in range(0, vertices.size(), step):
		kept.append(vertices[i])
	_points[variant] = kept
	return kept

static func clear_caches() -> void:
	_arrays.clear()
	_points.clear()
	placed = []
	aprons = []

static func build(world: Node3D) -> void:
	var started := Time.get_ticks_msec()
	var fjord := world.get_node_or_null("Fjord") as Node3D
	if fjord == null:
		return
	var root := Node3D.new()
	root.name = "CliffRock"
	fjord.add_child(root)
	var items := []
	var counts := {"wall": 0, "aprons": 0, "rejected": 0}
	if ResourceLoader.exists(SOURCE):
		items = plan_wall(counts)
		_merge(root, items, "Wall", Materials.cliff_kit("cliff"), func(variant: int): return source_arrays(variant))
	else:
		push_warning("No sculpted gneiss for the wall (%s): tools/blender/rocks/build.sh --cliff." % SOURCE)
	placed = items
	aprons = _aprons()
	counts["aprons"] = aprons.size()
	var kits: GDScript = load("res://scripts/nordic/kits.gd")
	_merge(root, aprons, "Aprons", Materials.cliff_kit("kits"), func(variant: int): return kits.arrays(variant))
	print("Nordic cliff rock: %d masses of gneiss set into the wall by the stair and the ledge (%d tries left out), %d aprons at the scree's foot, %d ms." % [
		counts["wall"], counts["rejected"], counts["aprons"], Time.get_ticks_msec() - started])

## Where the masses go on the wall: [variant, transform, radius] each. `counts` gets "wall" and "rejected".
static func plan_wall(counts: Dictionary = {}) -> Array:
	var items := []
	var random := RandomNumberGenerator.new()
	random.seed = 2510
	var taken: Array = []   # [Vector2 (z, y) middle, radius]
	for attempt in TRIES:
		var z := random.randf_range(ALONG.x, ALONG.y)
		var y := random.randf_range(UP.x, UP.y)
		var variant := random.randi() % COUNT
		if LADDERS.has(variant):
			variant = KEPT[attempt % KEPT.size()]
		var item := _wall_piece(variant, z, y, random)
		if item.is_empty():
			counts["rejected"] = int(counts.get("rejected", 0)) + 1
			continue
		var middle := Vector2(z, y + 2.0)
		var radius: float = item[2]
		var free := true
		for other: Array in taken:
			var d := (other[0] as Vector2).distance_to(middle)
			if d < (radius + float(other[1])) * 0.62:
				free = false
				break
			# No ladder: the same mass not again within SAME_REACH, and none stacked right over another (seen from the
			# landing, a column of the same few ledges read as a ladder: DECISIONS 133).
			if int(other[2]) == variant and d < SAME_REACH:
				free = false
				break
			if absf((other[0] as Vector2).x - middle.x) < STACK_REACH.x and absf((other[0] as Vector2).y - middle.y) < STACK_REACH.y:
				free = false
				break
		if not free:
			continue
		taken.append([middle, radius, variant])
		items.append(item)
		counts["wall"] = int(counts.get("wall", 0)) + 1
	return items

## A piece set into the wall with its foot at (z, y), turned to the face there, or [] where it would reach where anyone
## walks or stands, or where its back would not be buried. [variant, transform, radius].
static func _wall_piece(variant: int, z: float, y: float, random: RandomNumberGenerator) -> Array:
	var column := Fjord.column(z)
	if y > column.top - 4.0:
		return []
	# The face's way out there, over a couple of metres (so a piece follows the wall, not one of its blocks).
	var x := column.face_x(y + 2.0)
	var dz := (Fjord.column(Fjord._snap(z + 2.0)).face_x(y + 2.0) - Fjord.column(Fjord._snap(z - 2.0)).face_x(y + 2.0)) / 4.0
	var out := Vector3(1.0, 0.0, -dz).normalized()
	if out.x < 0.55:
		return []
	var up := Vector3.UP
	var basis := Basis(out, up, out.cross(up))
	basis = basis * Basis(Vector3.RIGHT, random.randf_range(-0.24, 0.24)) * Basis(Vector3.UP, random.randf_range(-0.16, 0.16))
	var scale := random.randf_range(0.75, 1.2)
	basis = basis.scaled(Vector3.ONE * scale)
	var origin := Vector3(x - random.randf_range(0.45, 0.85) * scale, y, z)
	var xform := Transform3D(basis, origin)
	var radius := 0.0
	var buried := 0
	var backs := 0
	for p: Vector3 in points(variant):
		var w := xform * p
		radius = maxf(radius, Vector2(w.z - z, w.y - y - 2.0).length())
		if _kept_clear(w):
			return []
		if w.y < 0.6:
			return []
		var face := Fjord.column(Fjord._snap(w.z)).face_x(w.y)
		# Never standing more than a metre and three quarters out from the face behind it.
		if w.x > face + 1.75:
			return []
		if p.x < -0.6:
			backs += 1
			if w.x < face - 0.05:
				buried += 1
	if backs == 0 or buried < backs * 0.9:
		return []
	# Only on a sheer stretch of the face: where it steps back over a bench (soil, moss, a tree) a mass set into it would
	# lie on the bench's ground like a dropped slab. And never up into the rim's crown.
	var high := -INF
	for p: Vector3 in points(variant):
		high = maxf(high, (xform * p).y)
	if column.face_x(y) - column.face_x(high) > 2.0 or high > column.top - 3.0:
		return []
	return [variant, xform, radius]

## Whether a point is where someone walks or stands, or too near it: the stair's lanes and turns with their headroom,
## the landing, the ledge and the cliff house over it, the corbels under the ledge's lip, the falls and their alcove.
static func _kept_clear(w: Vector3) -> bool:
	var half := Layout.STAIR_WIDTH * 0.5
	if w.z > Layout.STAIR_NORTH - 2.0 and w.z < Layout.STAIR_SOUTH + 2.0:
		for k in Layout.STAIR_FLIGHTS:
			var lane := Layout.stair_lane(k)
			var h := Layout.stair_height(k, clampf(w.z, Layout.STAIR_NORTH, Layout.STAIR_SOUTH))
			if w.y > h - 1.2 and w.y < h + 3.4 and w.x > lane - half - 0.35:
				return true
		for landing: Dictionary in Layout.stair_landings():
			var rect: Rect2 = landing["rect"]
			var level: float = landing["y"]
			if rect.grow(0.6).has_point(Vector2(w.x, w.z)) and w.y > level - 1.5 and w.y < level + 3.4:
				return true
	var low := Layout.LANDING
	if w.x > low.position.x - 0.8 and w.z > low.position.y - 1.0 and w.z < low.end.y + 1.0 and w.y < Layout.LANDING_Y + 4.0:
		return true
	var ledge := Layout.LEDGE
	if w.z > ledge.position.y - 1.5 and w.z < ledge.end.y + 1.5 and w.x > ledge.position.x - 1.0 and w.y > Layout.LEDGE_Y - 4.5:
		return true
	if absf(w.z - Layout.FALLS_FOOT.z) < Layout.FALLS_WIDTH * 0.5 + 8.0:
		return true
	return false

## The kits' aprons of fallen blocks at the foot of the scree cones the height field draws (Fjord.features()), their
## backs to the wall and their toes out on the scree, bedded in it. [variant, transform].
static func _aprons() -> Array:
	var kits: GDScript = load("res://scripts/nordic/kits.gd")
	if not ResourceLoader.exists(kits.SOURCE):
		return []
	var random := RandomNumberGenerator.new()
	random.seed = 4417
	var items := []
	for cone: Array in Fjord.features()["cones"]:
		var z: float = cone[0]
		var height: float = cone[2]
		if z < Terrain.AREA.position.y + 6.0 or z > Terrain.AREA.end.y - 6.0 or height < 1.5:
			continue
		for k in 1 + int(height / 2.5):
			var cz := z + random.randf_range(-0.6, 0.6) * float(cone[1])
			var column := Fjord.column(Fjord._snap(cz))
			var foot := column.face_x(Fjord.scree(cz))
			var centre := Vector2(foot + random.randf_range(1.5, 3.5) + Fjord.scree(cz) * 0.4, cz)
			var variant: int = kits.APRONS[random.randi() % kits.APRONS.size()]
			var item: Array = kits._laid(variant, centre, random.randf_range(0.8, 1.25), random.randf_range(-0.35, 0.35), random.randf_range(0.0, 0.3), random)
			if item.is_empty() or not kits._bed(item):
				continue
			items.append(item)
	return items

## Merges the pieces per CELL under `root` in `material`, each piece's masks for the cliff's shader: COLOR r a little
## moss low down and on what faces up, b the water running down the wall there, a the falls' spray.
static func _merge(root: Node3D, items: Array, label: String, material: Material, arrays_of: Callable) -> void:
	var cells := {}
	for item: Array in items:
		var origin: Vector3 = (item[1] as Transform3D).origin
		var key := Vector2i(floori(origin.z / CELL), floori(origin.y / CELL))
		if not cells.has(key):
			cells[key] = []
		cells[key].append(item)
	var noise := FastNoiseLite.new()
	noise.seed = 77
	noise.frequency = 0.6
	for key: Vector2i in cells:
		var st := SurfaceTool.new()
		st.begin(Mesh.PRIMITIVE_TRIANGLES)
		for item: Array in cells[key]:
			var variant: int = item[0]
			var xform: Transform3D = item[1]
			var source: Array = arrays_of.call(variant)
			var vertices: PackedVector3Array = source[Mesh.ARRAY_VERTEX]
			var normals: PackedVector3Array = source[Mesh.ARRAY_NORMAL]
			var colors := PackedColorArray()
			colors.resize(vertices.size())
			for i in vertices.size():
				var w := xform * vertices[i]
				var n := (xform.basis * normals[i]).normalized()
				var column := Fjord.column(Fjord._snap(w.z))
				var row := clampi(roundi((w.y - Fjord.BOTTOM) / (column.top - Fjord.BOTTOM) * Fjord.ROWS), 0, Fjord.ROWS)
				var moss := clampf(0.1 + 0.45 * smoothstep(0.4, 0.9, n.y) + 0.2 * noise.get_noise_3dv(w), 0.0, 1.0)
				colors[i] = Color(moss, 0.0, column.runoff[row] * 0.7, Fjord.spray(w))
			var arrays := source.duplicate()
			arrays[Mesh.ARRAY_COLOR] = colors
			var mesh := ArrayMesh.new()
			mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
			st.append_from(mesh, 0, xform)
		var merged := st.commit()
		merged.surface_set_material(0, material)
		var instance := MeshInstance3D.new()
		instance.name = "%s_%d_%d" % [label, key.x, key.y]
		instance.mesh = Mesher.with_lods(merged)
		root.add_child(instance)
