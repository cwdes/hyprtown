extends RefCounted
## Bake-time: concrete footings where concrete meets uneven rock, so no concrete floats. A building's walls, its steps and slabs, the cliff's landings and flights stand on rock that is never
## level, and wherever their underside hangs over it (a slit of daylight under a wall's foot, a slab over a dip) a
## footing is poured under it down into the rock: read off the piece's own underside on a fine grid in its own frame,
## stepped down the rock in courses (as footings on granite are, after the Juvet Landscape Hotel's and Nordic
## architecture's), a few centimetres proud of the face above so it reads as a plinth, in a plain poured concrete a
## shade darker than the board-formed walls. A slab whose underside is high over the ground (a soffit) gets none: its
## span is judged by tools/grounding.gd. Merged into one mesh per piece (`Footing`), drawn with levels of detail.
const Terrain = preload("res://scripts/nordic/terrain.gd")
const Mesher = preload("res://scripts/nordic/mesher.gd")
const Materials = preload("res://scripts/nordic/materials.gd")

## The grid the underside is read on (in the piece's own frame).
const CELL := 0.125
## A footing goes this far into the rock under its lowest point.
const INTO := 0.3
## Its bottom steps down the rock in courses this high.
const COURSE := 0.25
## A slab's underside higher than this over the ground is a soffit, not a foot (unless what stands on it is a wall).
const SOFFIT := 1.3
## A column of concrete at least this tall over its underside is a wall: its foot always reaches the rock.
const WALL := 1.5
## No footing is deeper than this under what it carries.
const DEEPEST := 3.5
## How far a footing stands proud of the face above it.
const PROUD := 0.04
## Its colour: the cliff's weathered concrete, a shade darker (cast against the rock, never board-formed).
const TINT := Color(0.74, 0.74, 0.71)

## Where built things meet the rock this bake, for the ground to answer (terrain.gd paints moss, grime and grit round
## them): each [Vector2 on the ground, radius]. nordic.gd clears it before the bake and hands it to Terrain.build.
static var feet: Array = []

## Marks a foot at `at` (a post's, a footing's edge) if it stands on land.
static func mark(at: Vector3, radius: float) -> void:
	if Terrain.height_at(at.x, at.z) > 0.15:
		feet.append([Vector2(at.x, at.z), radius])

static func material() -> Material:
	return Materials.concrete(TINT)

## The footing boxes under `triangles` ([a, b, c] in `frame`'s own space, concrete only), in that space: each
## [Vector3 low corner, Vector3 high corner].
static func boxes(triangles: Array, frame: Transform3D, soffit := SOFFIT, course := COURSE) -> Array:
	var low := {}   # Vector2i -> the lowest underside
	var high := {}  # Vector2i -> the highest concrete over the cell
	for tri: Array in triangles:
		var a: Vector3 = tri[0]
		var b: Vector3 = tri[1]
		var c: Vector3 = tri[2]
		var normal := (b - a).cross(c - a)
		if normal.length_squared() < 1e-12:
			continue
		normal = normal.normalized()
		_cover(high, a, b, c, false)
		# The faces that lie flat enough are the underside (either winding: a mesh's own may be either), and every
		# face's edges, so a strip narrower than a cell (a sill, a wall seen edge on) still leaves its foot.
		if absf(normal.y) > 0.3:
			_cover(low, a, b, c, true)
		_edges(low, a, b, c)
	var columns := {}  # Vector2i -> [top, bottom]
	for cell: Vector2i in low:
		var top: float = low[cell]
		# The ground under the whole cell: its lowest corner, so the footing meets the rock all round.
		var ground := INF
		var out := (PROUD + 0.04) / CELL
		for corner: Vector2 in [Vector2(cell.x - out, cell.y - out), Vector2(cell.x + 1 + out, cell.y - out), Vector2(cell.x - out, cell.y + 1 + out),
				Vector2(cell.x + 1 + out, cell.y + 1 + out), Vector2(cell.x + 0.5, cell.y + 0.5)]:
			var p := frame * Vector3(corner.x * CELL, 0.0, corner.y * CELL)
			ground = minf(ground, Terrain.height_at(p.x, p.z))
		var origin_y := frame.origin.y
		var gap := top + origin_y - ground
		if gap <= 0.015:
			continue
		var tall := float(high.get(cell, top)) - top
		# Nor where the rock falls away further than a footing would ever be poured (a wall at a cliff's edge stands on
		# the rock behind it; tools/grounding.gd judges what it spans).
		if (gap > soffit and tall < WALL) or gap > DEEPEST:
			continue
		var bottom := floorf((ground - INTO - origin_y) / course) * course
		columns[cell] = [snappedf(top + 0.02, 0.01), bottom]
	return _merge(columns)

## Keeps in `low` the lowest height along the triangle's edges over each cell they cross.
static func _edges(low: Dictionary, a: Vector3, b: Vector3, c: Vector3) -> void:
	for edge: Array in [[a, b], [b, c], [c, a]]:
		var p: Vector3 = edge[0]
		var q: Vector3 = edge[1]
		var steps := maxi(1, ceili(Vector2(q.x - p.x, q.z - p.z).length() / (CELL * 0.5)))
		for s in steps + 1:
			var at := p.lerp(q, float(s) / steps)
			var cell := Vector2i(floori(at.x / CELL), floori(at.z / CELL))
			low[cell] = minf(float(low.get(cell, INF)), at.y)

## Keeps in `grid` the lowest (`lowest`) or highest height of the triangle over each cell centre it covers.
static func _cover(grid: Dictionary, a: Vector3, b: Vector3, c: Vector3, lowest: bool) -> void:
	var area := (b.x - a.x) * (c.z - a.z) - (c.x - a.x) * (b.z - a.z)
	if absf(area) < 1e-7:
		if not lowest:
			# Seen edge on (a wall's face): its top along its edges.
			for edge: Array in [[a, b], [b, c], [c, a]]:
				var p: Vector3 = edge[0]
				var q: Vector3 = edge[1]
				var steps := maxi(1, ceili(Vector2(q.x - p.x, q.z - p.z).length() / (CELL * 0.5)))
				for s in steps + 1:
					var at := p.lerp(q, float(s) / steps)
					var cell := Vector2i(floori(at.x / CELL), floori(at.z / CELL))
					grid[cell] = maxf(float(grid.get(cell, -INF)), at.y)
		return
	var x0 := floori(minf(a.x, minf(b.x, c.x)) / CELL)
	var x1 := floori(maxf(a.x, maxf(b.x, c.x)) / CELL)
	var z0 := floori(minf(a.z, minf(b.z, c.z)) / CELL)
	var z1 := floori(maxf(a.z, maxf(b.z, c.z)) / CELL)
	for i in range(x0, x1 + 1):
		for j in range(z0, z1 + 1):
			var px := (i + 0.5) * CELL
			var pz := (j + 0.5) * CELL
			var w1 := ((b.x - px) * (c.z - pz) - (c.x - px) * (b.z - pz)) / area
			var w2 := ((c.x - px) * (a.z - pz) - (a.x - px) * (c.z - pz)) / area
			var w3 := 1.0 - w1 - w2
			if w1 < -0.0001 or w2 < -0.0001 or w3 < -0.0001:
				continue
			var y := a.y * w1 + b.y * w2 + c.y * w3
			var cell := Vector2i(i, j)
			if lowest:
				grid[cell] = minf(float(grid.get(cell, INF)), y)
			else:
				grid[cell] = maxf(float(grid.get(cell, -INF)), y)

## Cells with the same top and bottom merged into as few rectangles as a greedy sweep finds.
static func _merge(columns: Dictionary) -> Array:
	var result := []
	var done := {}
	var cells := columns.keys()
	cells.sort_custom(func(p: Vector2i, q: Vector2i) -> bool: return p.y < q.y or (p.y == q.y and p.x < q.x))
	for start: Vector2i in cells:
		if done.has(start):
			continue
		var key: Array = columns[start]
		var width := 1
		while columns.has(start + Vector2i(width, 0)) and not done.has(start + Vector2i(width, 0)) and columns[start + Vector2i(width, 0)] == key:
			width += 1
		var depth := 1
		var growing := true
		while growing:
			for i in width:
				var cell := start + Vector2i(i, depth)
				if not columns.has(cell) or done.has(cell) or columns[cell] != key:
					growing = false
					break
			if growing:
				depth += 1
		for j in depth:
			for i in width:
				done[start + Vector2i(i, j)] = true
		result.append([Vector3(start.x * CELL - PROUD, float(key[1]), start.y * CELL - PROUD),
			Vector3((start.x + width) * CELL + PROUD, float(key[0]), (start.y + depth) * CELL + PROUD)])
	return result

## The footing under the concrete of `meshes` (MeshInstance3D, under `holder`, whose frame the footing is laid in),
## added to `holder` as `Footing`; null when nothing hangs over the ground. `concrete` says which surfaces are concrete
## (by material name; every surface when empty).
static func under(holder: Node3D, meshes: Array, concrete: PackedStringArray = PackedStringArray()) -> MeshInstance3D:
	var frame := holder.global_transform if holder.is_inside_tree() else holder.transform
	var triangles := []
	for mesh_instance: MeshInstance3D in meshes:
		if mesh_instance.mesh == null:
			continue
		var local := _relative(mesh_instance, holder)
		for surface in mesh_instance.mesh.get_surface_count():
			var material := mesh_instance.get_surface_override_material(surface)
			if material == null:
				material = mesh_instance.mesh.surface_get_material(surface)
			var label := material.resource_name if material else ""
			if not concrete.is_empty() and not concrete.has(label):
				continue
			triangles.append_array(surface_triangles(mesh_instance.mesh, surface, local))
	return lay(holder, triangles, frame)

## Lays the footing for `triangles` (in `holder`'s own space; `frame` is that space in the world) under `holder`, in
## `cast` (the plain footing concrete when null), its bottom stepped in `course` high steps.
static func lay(holder: Node3D, triangles: Array, frame: Transform3D, soffit := SOFFIT, cast: Material = null, course := COURSE) -> MeshInstance3D:
	var found := boxes(triangles, frame, soffit, course)
	if found.is_empty():
		return null
	var st := Mesher.begin()
	for box: Array in found:
		Mesher.block(st, box[0], box[1], 0.5)
		# Its edges where they go into the rock, every metre or so.
		var low: Vector3 = box[0]
		var high: Vector3 = box[1]
		var corners := [Vector3(low.x, 0, low.z), Vector3(high.x, 0, low.z), Vector3(high.x, 0, high.z), Vector3(low.x, 0, high.z)]
		for k in 4:
			var a: Vector3 = corners[k]
			var b: Vector3 = corners[(k + 1) % 4]
			var steps := maxi(1, ceili(a.distance_to(b)))
			for t in steps:
				mark(frame * a.lerp(b, (t + 0.5) / steps), 0.35)
	var mesh := Mesher.commit(st, cast if cast else material())
	var instance := MeshInstance3D.new()
	instance.name = "Footing"
	instance.mesh = Mesher.with_lods(mesh)
	holder.add_child(instance)
	return instance

static func surface_triangles(mesh: Mesh, surface: int, xform: Transform3D) -> Array:
	var result := []
	var arrays := mesh.surface_get_arrays(surface)
	var vertices: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	var indices = arrays[Mesh.ARRAY_INDEX]
	var count: int = (indices as PackedInt32Array).size() if indices != null else vertices.size()
	for t in range(0, count - 2, 3):
		var ia: int = indices[t] if indices != null else t
		var ib: int = indices[t + 1] if indices != null else t + 1
		var ic: int = indices[t + 2] if indices != null else t + 2
		result.append([xform * vertices[ia], xform * vertices[ib], xform * vertices[ic]])
	return result

static func _relative(node: Node, root: Node) -> Transform3D:
	var result := Transform3D.IDENTITY
	var walk: Node = node
	while walk != null and walk != root:
		if walk is Node3D:
			result = (walk as Node3D).transform * result
		walk = walk.get_parent()
	return result
