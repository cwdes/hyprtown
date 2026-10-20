extends RefCounted
## Bake-time: where things stand in the sea (LOOK_PLAYBOOK action 10). Every pile, post, the landing's concrete, the
## jetty and the boat's hull, and every rock that cuts the water's surface gets two things, so each reads as standing in
## real water rather than pasted on a mirror:
##   - a foam ring and a darker band of water round it (shaders/nordic_sea.gdshader): from a top-down map of how far
##     the water is from the nearest thing cutting it (r: what is always there, g: the grant pieces, which come and go
##     with their grant: the sea's `grant_contact` follows them, scripts/nordic/grants.gd), so the ring hugs each
##     post at a constant width wherever the eye is, breaks up and breathes with the swell;
##   - a wet band on what stands in the water (built pieces only: the rock shader wets the rock itself), a sleeve a few
##     millimetres proud of the surface from just under the water to WET_TOP over it, dark and glossy at the waterline
##     and drying ragged upward (shaders/nordic_damp.gdshader), merged per group and hidden with a grant piece.
## The map covers only the box round what cuts the water (a few hundred metres square at most), at CELL.
const Terrain = preload("res://scripts/nordic/terrain.gd")
const Rocks = preload("res://scripts/nordic/rocks.gd")
const Kits = preload("res://scripts/nordic/kits.gd")
const Kit = preload("res://scripts/geometry.gd")

## The map's cell (m) and how far from a thing it measures (m): the ring and the dark band lie well inside that.
const CELL := 0.125
const RANGE := 0.8
## The wet sleeve: from this far under the water to this far over it.
const WET_BOTTOM := -0.12
const WET_TOP := 0.55
## How far the sleeve stands proud of the surface it wets.
const PROUD := 0.004

## Builds the map and the sleeves for everything already in `world`, and hands the map to the sea.
static func build(world: Node3D) -> void:
	var started := Time.get_ticks_msec()
	var segments: Array = [[], []]  # per channel: [Vector2 a, Vector2 b] each
	var sleeves := 0
	# Built pieces: the boardwalks' posts, the landing's and the cliff's concrete, the buildings' feet; the grant pieces
	# (the jetty, the boat) on the map's second channel, each sleeved under its own holder so it hides with it.
	for label in ["Boardwalks", "Cliff", "Buildings"]:
		var root := world.get_node_or_null(label) as Node3D
		if root:
			sleeves += _scan(world, root, root, segments[0])
	var grants := world.get_node_or_null("Grants") as Node3D
	if grants:
		for holder in grants.get_children():
			if holder is Node3D and String(holder.name) in ["Jetty", "Boat"]:
				sleeves += _scan(world, holder, holder, segments[1])
	# The rocks: their waterlines only (the rock shader wets the rock).
	var rock_lines := 0
	for item: Array in Rocks.placed:
		var xform: Transform3D = item[1]
		var size: float = item[2]
		if xform.origin.y - size * 1.4 > 0.0 or xform.origin.y + size * 1.4 < 0.0:
			continue
		var variant: int = item[0]
		var mesh := Kit.cached("nordic|rock|%d" % variant, func(): return Rocks.rock_mesh(variant)) as ArrayMesh
		var before: int = segments[0].size()
		_waterline(_triangles(mesh, xform), segments[0])
		rock_lines += 1 if segments[0].size() > before else 0
	# The rock kits' waterlines (scripts/nordic/kits.gd; and their aprons at the scree's foot, scripts/nordic/cliff_rock.gd).
	for item: Array in Kits.placed + (load("res://scripts/nordic/cliff_rock.gd").aprons as Array):
		var xform: Transform3D = item[1]
		var variant: int = item[0]
		var form := Kits.shape(variant)
		var scale := xform.basis.get_scale().x
		if xform.origin.y + float(form["low"]) * scale > 0.0 or xform.origin.y + float(form["top"]) * scale < 0.0:
			continue
		var kit_mesh := Kit.cached("nordic|kit|%d" % variant, func(): return Kits.mesh(variant)) as ArrayMesh
		var before: int = segments[0].size()
		_waterline(_triangles(kit_mesh, xform), segments[0])
		rock_lines += 1 if segments[0].size() > before else 0
	var sea := world.get_node_or_null("Sea") as MeshInstance3D
	if sea == null or (segments[0].is_empty() and segments[1].is_empty()):
		return
	var area := Rect2()
	var first := true
	for channel: Array in segments:
		for segment: Array in channel:
			for p: Vector2 in segment:
				area = Rect2(p, Vector2.ZERO) if first else area.expand(p)
				first = false
	area = area.grow(RANGE + CELL)
	var width := int(ceil(area.size.x / CELL))
	var depth := int(ceil(area.size.y / CELL))
	var data := PackedByteArray()
	data.resize(width * depth * 2)
	data.fill(255)
	for channel in 2:
		for segment: Array in segments[channel]:
			_splat(data, channel, width, depth, area.position, segment[0], segment[1])
	var image := Image.create_from_data(width, depth, false, Image.FORMAT_RG8, data)
	var material := sea.material_override as ShaderMaterial
	material.set_shader_parameter("contact_map", ImageTexture.create_from_image(image))
	material.set_shader_parameter("contact_area", Vector4(area.position.x, area.position.y, width * CELL, depth * CELL))
	material.set_shader_parameter("contact_range", RANGE)
	print("Nordic waterline: %d waterline segments (%d rocks), %d sleeves, a %d x %d map, %d ms." % [
		segments[0].size() + segments[1].size(), rock_lines, sleeves, width, depth, Time.get_ticks_msec() - started])

## The meshes under `root` that reach the water (not the sleeves, rails or glows): their waterline segments into
## `out` (where there is water under them), and their wet sleeve as one mesh under `parent`. Returns 1 if it made one.
static func _scan(world: Node3D, root: Node3D, parent: Node3D, out: Array) -> int:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var any := false
	for node in root.find_children("*", "MeshInstance3D", true, false):
		var instance := node as MeshInstance3D
		if instance.mesh == null or instance.has_meta("glow") or not instance.visible:
			continue
		var xform := _relative(instance, world)
		var box := xform * instance.mesh.get_aabb()
		if box.position.y > WET_TOP or box.end.y < WET_BOTTOM:
			continue
		for surface in instance.mesh.get_surface_count():
			var triangles := _surface_triangles(instance.mesh, surface, xform)
			_waterline(triangles, out)
			any = _sleeve(st, triangles) or any
	if not any:
		return 0
	st.index()
	var mesh := st.commit()
	if mesh.get_surface_count() == 0:
		return 0
	mesh.surface_set_material(0, material())
	var sleeve := MeshInstance3D.new()
	sleeve.name = "Waterline"
	sleeve.mesh = mesh
	sleeve.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	sleeve.transform = _relative(parent, world).affine_inverse()
	parent.add_child(sleeve)
	return 1

static func material() -> ShaderMaterial:
	var key := "nordic|damp"
	if Kit._materials.has(key):
		return Kit._materials[key]
	var result := ShaderMaterial.new()
	result.shader = load("res://shaders/nordic_damp.gdshader")
	result.set_shader_parameter("wet_top", WET_TOP)
	Kit._materials[key] = result
	return result

static func _relative(node: Node, root: Node) -> Transform3D:
	var result := Transform3D.IDENTITY
	var walk: Node = node
	while walk != null and walk != root:
		if walk is Node3D:
			result = (walk as Node3D).transform * result
		walk = walk.get_parent()
	return result

## A mesh's first surface's triangles, transformed.
static func _triangles(mesh: Mesh, xform: Transform3D) -> PackedVector3Array:
	return _surface_triangles(mesh, 0, xform)

## Surface `surface`'s triangles in `xform`, three points each.
static func _surface_triangles(mesh: Mesh, surface: int, xform: Transform3D) -> PackedVector3Array:
	var result := PackedVector3Array()
	if mesh.surface_get_primitive_type(surface) != Mesh.PRIMITIVE_TRIANGLES:
		return result
	var arrays := mesh.surface_get_arrays(surface)
	var vertices: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	var indices = arrays[Mesh.ARRAY_INDEX]
	if indices is PackedInt32Array and not (indices as PackedInt32Array).is_empty():
		var index_array: PackedInt32Array = indices
		result.resize(index_array.size())
		for k in index_array.size():
			result[k] = xform * vertices[index_array[k]]
	else:
		result.resize(vertices.size())
		for k in vertices.size():
			result[k] = xform * vertices[k]
	return result

## Where each triangle crosses the water's surface (y = 0), over water (the ground under it lower than the surface):
## the segment in (x, z).
static func _waterline(triangles: PackedVector3Array, out: Array) -> void:
	for t in range(0, triangles.size() - 2, 3):
		var a := triangles[t]
		var b := triangles[t + 1]
		var c := triangles[t + 2]
		var low := minf(a.y, minf(b.y, c.y))
		var high := maxf(a.y, maxf(b.y, c.y))
		if low > 0.0 or high < 0.0:
			continue
		var points: Array[Vector2] = []
		for edge: Array in [[a, b], [b, c], [c, a]]:
			var p: Vector3 = edge[0]
			var q: Vector3 = edge[1]
			if (p.y <= 0.0) != (q.y <= 0.0):
				var f := p.y / (p.y - q.y)
				var hit := p.lerp(q, f)
				points.append(Vector2(hit.x, hit.z))
		if points.size() < 2:
			continue
		var middle := (points[0] + points[1]) * 0.5
		if Terrain.height_at(middle.x, middle.y) > 0.05:
			continue
		out.append([points[0], points[1]])

## The parts of `triangles` between WET_BOTTOM and WET_TOP, a hair proud of their face, into `st`. Returns whether any.
static func _sleeve(st: SurfaceTool, triangles: PackedVector3Array) -> bool:
	var any := false
	for t in range(0, triangles.size() - 2, 3):
		var a := triangles[t]
		var b := triangles[t + 1]
		var c := triangles[t + 2]
		var low := minf(a.y, minf(b.y, c.y))
		var high := maxf(a.y, maxf(b.y, c.y))
		if low > WET_TOP or high < WET_BOTTOM:
			continue
		var normal := (b - a).cross(c - a)
		if normal.length_squared() < 1e-10:
			continue
		# Godot's front face is clockwise seen from the front, so (b - a) x (c - a) points into the piece.
		var out := -normal.normalized()
		# Upward faces (a deck's top, a step) are not wetted by the swell; nor what stands on land.
		if out.y > 0.7:
			continue
		var centre := (a + b + c) / 3.0
		if Terrain.height_at(centre.x, centre.z) > maxf(centre.y, 0.05):
			continue
		var polygon: Array[Vector3] = _clip(_clip([a, b, c], WET_BOTTOM, 1.0), WET_TOP, -1.0)
		if polygon.size() < 3:
			continue
		for k in range(1, polygon.size() - 1):
			for p: Vector3 in [polygon[0], polygon[k], polygon[k + 1]]:
				st.set_normal(out)
				st.add_vertex(p + out * PROUD)
		any = true
	return any

## A convex polygon clipped to the half space y >= `level` (side 1) or y <= `level` (side -1).
static func _clip(polygon: Array[Vector3], level: float, side: float) -> Array[Vector3]:
	var result: Array[Vector3] = []
	for k in polygon.size():
		var p := polygon[k]
		var q := polygon[(k + 1) % polygon.size()]
		var p_in := (p.y - level) * side >= 0.0
		var q_in := (q.y - level) * side >= 0.0
		if p_in:
			result.append(p)
		if p_in != q_in:
			result.append(p.lerp(q, (level - p.y) / (q.y - p.y)))
	return result

## Writes into `data`'s `channel` (RG8, 255 = RANGE or more) the distance from every cell within RANGE of segment a-b.
static func _splat(data: PackedByteArray, channel: int, width: int, depth: int, origin: Vector2, a: Vector2, b: Vector2) -> void:
	var i0 := maxi(0, int(floor((minf(a.x, b.x) - RANGE - origin.x) / CELL)))
	var i1 := mini(width - 1, int(ceil((maxf(a.x, b.x) + RANGE - origin.x) / CELL)))
	var j0 := maxi(0, int(floor((minf(a.y, b.y) - RANGE - origin.y) / CELL)))
	var j1 := mini(depth - 1, int(ceil((maxf(a.y, b.y) + RANGE - origin.y) / CELL)))
	var ab := b - a
	var length_squared := maxf(ab.length_squared(), 1e-8)
	var scale := 255.0 / RANGE
	for j in range(j0, j1 + 1):
		var z := origin.y + (j + 0.5) * CELL
		for i in range(i0, i1 + 1):
			var x := origin.x + (i + 0.5) * CELL
			var t := clampf(((x - a.x) * ab.x + (z - a.y) * ab.y) / length_squared, 0.0, 1.0)
			var dx := x - (a.x + ab.x * t)
			var dz := z - (a.y + ab.y * t)
			var value := mini(255, int(sqrt(dx * dx + dz * dz) * scale))
			var k := (j * width + i) * 2 + channel
			if value < data[k]:
				data[k] = value
