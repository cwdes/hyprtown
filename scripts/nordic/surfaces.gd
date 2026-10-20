extends Node
## What is underfoot in the Nordic world (docs/research/case_studies_life.md, action 8; DECISIONS 114), for the
## footsteps (scripts/nordic/footsteps.gd): "boards" (the boardwalks, the jetty, the decks: timber outdoors), "wood"
## (the pavilions' oak floors), "concrete" (terraces, the cliff's landing and stair, the hall's polished floor), "rock"
## (the granite), "moss" (the heath, moss, soil and fallen needles) and "gravel" (the footpaths).
##
## A ground-type map, from the drawn surfaces themselves rather than from the colliders (a building's collider is one
## shape, deck, terrace and floor alike):
##   - built things: when the world loads, every up-facing triangle of the buildings', boardwalks', jetty's, cliff's and
##     rooms' meshes whose material says what it is (nordic_deck, nordic_oak, nordic_concrete...) is laid into a grid of
##     CELL-metre cells, each holding the heights and kinds of the floors over it (a deck over rock, a floor over a
##     footing); kind_at() takes the top one at the foot's height;
##   - the ground: the terrain's own masks, the colours its chunks are drawn with (scripts/nordic/terrain.gd: crevice
##     moss, soil and clearings; fallen needles; the paths' gravel), read from the chunk under the foot the first time
##     someone walks on it;
##   - and failing both, what the collider is (a boulder is rock, a boardwalk's plank is boards).
## Presentation only.
const Terrain = preload("res://scripts/nordic/terrain.gd")

const KINDS := ["boards", "wood", "concrete", "rock", "moss", "gravel"]
## Materials by name, and the shaders of the unnamed ones (the wet concrete of the cliff's landing and abutments).
const MATERIALS := {
	"nordic_deck": "boards", "nordic_boat_wood": "boards", "nordic_formwork": "boards",
	"nordic_oak": "wood",
	"nordic_concrete": "concrete", "nordic_concrete_floor": "concrete",
}
const SHADERS := {"nordic_wet": "concrete", "nordic_rock": "rock"}
## Where the built things are, under the world's Environment (and the rooms under the world itself).
const BUILT := ["Buildings", "Boardwalks", "Grants/Jetty", "Grants/Formwork", "Cliff"]
const CELL := 0.5
## A floor counts as underfoot from this far below the foot to this far above it (metres).
const BELOW := 0.35
const ABOVE := 0.12

var _grid := {}
var _chunks := {}
## How many floor triangles went into the grid, and how long it took (ms), for tests and the log.
var triangles := 0
var built_ms := 0

func _init() -> void:
	name = "Surfaces"

## Lays the built things' floors into the grid: `environment` (the world's Environment) and `rooms` (the furnished
## interiors' root, or null).
func setup(environment: Node, rooms: Node = null) -> void:
	var started := Time.get_ticks_msec()
	var roots: Array[Node] = []
	for path: String in BUILT:
		var node := environment.get_node_or_null(path)
		if node:
			roots.append(node)
	if rooms:
		roots.append(rooms)
	for root in roots:
		for found in root.find_children("*", "MeshInstance3D", true, false):
			_lay(found as MeshInstance3D)
	built_ms = Time.get_ticks_msec() - started

## A material's kind, or "" for one that says nothing (glass, steel, a lamp).
static func kind_of(material: Material) -> String:
	if material == null:
		return ""
	if MATERIALS.has(material.resource_name):
		return MATERIALS[material.resource_name]
	var shader := material as ShaderMaterial
	if shader and shader.shader:
		for key: String in SHADERS:
			if shader.shader.resource_path.contains(key):
				return SHADERS[key]
	return ""

func _lay(instance: MeshInstance3D) -> void:
	var mesh := instance.mesh
	if mesh == null or not instance.is_inside_tree():
		return
	# The Mason's map is the world in miniature on a table, not a floor (scripts/nordic/world_map.gd).
	if instance.get_parent() != null and (instance.get_parent().name == "WorldMap" or (instance.get_parent().get_parent() != null and instance.get_parent().get_parent().name == "WorldMap")):
		return
	var frame := instance.global_transform
	for surface in mesh.get_surface_count():
		var material := instance.get_surface_override_material(surface)
		if material == null:
			material = mesh.surface_get_material(surface)
		var kind := kind_of(material)
		if kind == "" or mesh.surface_get_primitive_type(surface) != Mesh.PRIMITIVE_TRIANGLES:
			continue
		var arrays := mesh.surface_get_arrays(surface)
		var vertices: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
		var indices: PackedInt32Array = arrays[Mesh.ARRAY_INDEX] if arrays[Mesh.ARRAY_INDEX] != null else PackedInt32Array()
		var count := indices.size() if not indices.is_empty() else vertices.size()
		var code := KINDS.find(kind)
		for k in range(0, count - 2, 3):
			var a := frame * vertices[indices[k] if not indices.is_empty() else k]
			var b := frame * vertices[indices[k + 1] if not indices.is_empty() else k + 1]
			var c := frame * vertices[indices[k + 2] if not indices.is_empty() else k + 2]
			var normal := (b - a).cross(c - a)
			if normal.length_squared() < 1e-10 or absf(normal.normalized().y) < 0.75:
				continue
			_raster(a, b, c, code)
			triangles += 1

## Every cell whose centre the triangle covers (and the one under its middle) gets its height there and its kind.
func _raster(a: Vector3, b: Vector3, c: Vector3, code: int) -> void:
	var low := Vector2(minf(a.x, minf(b.x, c.x)), minf(a.z, minf(b.z, c.z)))
	var high := Vector2(maxf(a.x, maxf(b.x, c.x)), maxf(a.z, maxf(b.z, c.z)))
	var i0 := floori(low.x / CELL)
	var j0 := floori(low.y / CELL)
	var i1 := floori(high.x / CELL)
	var j1 := floori(high.y / CELL)
	var middle := (a + b + c) / 3.0
	_put(Vector2i(floori(middle.x / CELL), floori(middle.z / CELL)), middle.y, code)
	if (i1 - i0 + 1) * (j1 - j0 + 1) > 40000:
		return
	var a2 := Vector2(a.x, a.z)
	var v0 := Vector2(b.x, b.z) - a2
	var v1 := Vector2(c.x, c.z) - a2
	var d := v0.x * v1.y - v1.x * v0.y
	if absf(d) < 1e-9:
		return
	for i in range(i0, i1 + 1):
		for j in range(j0, j1 + 1):
			var p := Vector2((i + 0.5) * CELL, (j + 0.5) * CELL) - a2
			var u := (p.x * v1.y - v1.x * p.y) / d
			var v := (v0.x * p.y - p.x * v0.y) / d
			if u < -0.001 or v < -0.001 or u + v > 1.001:
				continue
			_put(Vector2i(i, j), a.y + (b.y - a.y) * u + (c.y - a.y) * v, code)

func _put(cell: Vector2i, y: float, code: int) -> void:
	if not _grid.has(cell):
		_grid[cell] = PackedFloat32Array()
	var entries: PackedFloat32Array = _grid[cell]
	# One entry per floor level a cell has (within 5 cm is the same floor; the later kind stands).
	for k in range(0, entries.size(), 2):
		if absf(entries[k] - y) < 0.05:
			entries[k + 1] = code
			_grid[cell] = entries
			return
	entries.append(y)
	entries.append(code)
	_grid[cell] = entries

## The built floor's kind at `p` (the top one between BELOW under and ABOVE over the foot), or "".
func built_at(p: Vector3) -> String:
	var entries: PackedFloat32Array = _grid.get(Vector2i(floori(p.x / CELL), floori(p.z / CELL)), PackedFloat32Array())
	var best := -INF
	var kind := ""
	for k in range(0, entries.size(), 2):
		var y := entries[k]
		if y > p.y + ABOVE or y < p.y - BELOW or y <= best:
			continue
		best = y
		kind = KINDS[int(entries[k + 1])]
	return kind

## What is underfoot at a ray's hit on the world (PhysicsDirectSpaceState3D.intersect_ray's result).
func kind_at(hit: Dictionary) -> String:
	if hit.is_empty():
		return ""
	var p: Vector3 = hit["position"]
	var collider := hit.get("collider") as Node
	var path := str(collider.get_path()) if collider and collider.is_inside_tree() else ""
	if path.contains("/Terrain/"):
		var ground := ground_at(collider, p)
		if ground != "":
			return ground
	elif path.contains("/Rocks/") or path.contains("Boulder"):
		return "rock"
	var built := built_at(p)
	if built != "":
		return built
	if path.contains("/Boardwalks/") or path.contains("/Jetty/") or path.contains("/Boat/"):
		return "boards"
	if path.contains("/Props/"):
		return "wood"
	if path.contains("/Cliff/") or path.contains("/Buildings/"):
		return "concrete"
	return "rock"

## The ground's kind at `p` on a terrain chunk's collider, from the masks its chunk is drawn with: gravel on a path,
## moss where the ground holds soil, moss or needles, else rock.
func ground_at(collider: Node, p: Vector3) -> String:
	var chunk := collider.get_parent() as MeshInstance3D
	if chunk == null or chunk.mesh == null:
		return ""
	if not _chunks.has(chunk.name):
		var parts := String(chunk.name).split("_")
		if parts.size() != 3:
			return ""
		var per_chunk := int(Terrain.CHUNK / Terrain.STEP)
		var arrays := chunk.mesh.surface_get_arrays(0) if chunk.mesh.get_surface_count() > 0 else []
		if arrays.is_empty():
			return ""
		var ci := int(parts[1]) * per_chunk
		var cj := int(parts[2]) * per_chunk
		var columns := 0
		var vertices: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
		# The chunk's vertices run along x first: its row length is where x first comes back.
		for k in range(1, vertices.size()):
			if vertices[k].x < vertices[k - 1].x:
				columns = k
				break
		_chunks[chunk.name] = {"origin": Vector2(Terrain.AREA.position.x + ci * Terrain.STEP, Terrain.AREA.position.y + cj * Terrain.STEP),
			"columns": columns if columns > 0 else vertices.size(), "count": vertices.size(),
			"colors": arrays[Mesh.ARRAY_COLOR], "uv2": arrays[Mesh.ARRAY_TEX_UV2]}
	var data: Dictionary = _chunks[chunk.name]
	var columns: int = data["columns"]
	var i := clampi(roundi((p.x - (data["origin"] as Vector2).x) / Terrain.STEP), 0, columns - 1)
	var j := clampi(roundi((p.z - (data["origin"] as Vector2).y) / Terrain.STEP), 0, int(data["count"]) / columns - 1)
	var k := j * columns + i
	var colors: PackedColorArray = data["colors"]
	var uv2: PackedVector2Array = data["uv2"]
	if k >= colors.size() or k >= uv2.size():
		return ""
	var mask := colors[k]
	var extra := uv2[k]
	if extra.y > 0.45:
		return "gravel"
	if extra.x > 0.35 or mask.g > 0.45 or mask.r > 0.55:
		return "moss"
	return "rock"
