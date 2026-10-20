extends RefCounted
## The Nordic props (assets/nordic/props/*.glb, made in Blender by tools/blender/props/; their contract is that folder's
## README): furniture, lanterns, firewood, crates, books, instruments. Metres, Y up, the front facing -Z, the origin at
## the centre of the footprint on the floor; `Marker_Light` where a lamp's light goes; a `Collision` body where a prop
## is solid.
##
## Props are drawn merged, never as a node each: a batch (scripts/nordic/prop_batch.gd) appends every surface of every
## prop placed into one surface per material, so a furnished room or a deck is a handful of draw calls (no MultiMesh in
## a baked scene: AGENTS.md).
##
##   var batch := PropBatch.new()
##   batch.add("deck_chair", Transform3D(Basis(Vector3.UP, 0.4), Vector3(3, 0, -9)))
##   batch.commit(parent, "DeckProps")             # one MeshInstance3D, a surface per material
##   for light in batch.lights: ...                # each Marker_Light placed, to hang a real light at
##   var faces := batch.collider_faces              # the placed props' collision faces, for one trimesh body
##
## Materials: the photographed CC0 surfaces where the props' material has one (scripts/nordic/building_materials.gd,
## assets/nordic/materials/materials.json: oak, wool, linen, leather, walnut, granite, bark, ...), the paper atlas
## (`nordic_atlas`: book spines, covers, the globe; assets/nordic/props/textures/atlas.jpg, our own), else the plain
## glTF material the file carries.
const BuildingMaterials = preload("res://scripts/nordic/building_materials.gd")

const FOLDER := "res://assets/nordic/props/"
const ATLAS := "res://assets/nordic/props/textures/atlas.jpg"
const ATLAS_CELLS := "res://assets/nordic/props/textures/atlas.json"

## prop -> {"meshes": [[Mesh, Transform3D], ...], "markers": {name: Transform3D}, "faces": PackedVector3Array}
static var _cache := {}
static var _materials := {}
static var _cells := {}

static func path(prop: String) -> String:
	return FOLDER + prop + ".glb"

static func exists(prop: String) -> bool:
	return ResourceLoader.exists(path(prop))

## What a prop is made of, read once from its file: its meshes (with their transforms in the prop's frame), its
## markers and its collision faces. Empty when the file is missing.
static func parts(prop: String) -> Dictionary:
	if _cache.has(prop):
		return _cache[prop]
	var result := {"meshes": [], "markers": {}, "faces": PackedVector3Array()}
	if exists(prop):
		var root: Node3D = (load(path(prop)) as PackedScene).instantiate()
		for node in root.find_children("*", "Node3D", true, false):
			var xform := _relative(node, root)
			if node is MeshInstance3D and (node as MeshInstance3D).mesh != null:
				result["meshes"].append([(node as MeshInstance3D).mesh, xform])
			elif node is CollisionShape3D and (node as CollisionShape3D).shape is ConcavePolygonShape3D:
				for point in ((node as CollisionShape3D).shape as ConcavePolygonShape3D).get_faces():
					result["faces"].append(xform * point)
			elif String(node.name).begins_with("Marker_"):
				result["markers"][String(node.name)] = xform
		root.free()
	else:
		push_warning("Missing prop %s: run tools/blender/props/build.sh and tools/import_assets.sh." % path(prop))
	_cache[prop] = result
	return result

static func _relative(node: Node, root: Node) -> Transform3D:
	var result := Transform3D.IDENTITY
	var walk: Node = node
	while walk != null and walk != root:
		if walk is Node3D:
			result = (walk as Node3D).transform * result
		walk = walk.get_parent()
	return result

## A marker's transform in the prop's frame (Marker_Light: where its light goes), or null.
static func marker(prop: String, label := "Marker_Light") -> Variant:
	return parts(prop)["markers"].get(label)

## The shared material for a glTF material name: photographed, the atlas, or `plain` (the file's own).
static func material(material_name: String, plain: Material = null) -> Material:
	if _materials.has(material_name):
		return _materials[material_name]
	var made: Material = null
	if material_name == "nordic_atlas":
		made = atlas_material()
	else:
		made = BuildingMaterials.photographed(material_name)
	if made == null:
		made = plain
	if made != null:
		_materials[material_name] = made
	return made

## The paper atlas: book spines and covers, page edges, parchment, the pegboard, the globe (mipmapped, VRAM
## compressed: imported as a 3D texture). `vertex_color_use_as_albedo` lets a face be tinted a little (each book its
## own shade of the cell); faces without colours stay white.
static func atlas_material() -> StandardMaterial3D:
	var made := StandardMaterial3D.new()
	made.resource_name = "nordic_atlas"
	if ResourceLoader.exists(ATLAS):
		made.albedo_texture = load(ATLAS)
	else:
		made.albedo_color = Color("6b5d50")
	made.vertex_color_use_as_albedo = true
	made.vertex_color_is_srgb = true
	made.roughness = 0.78
	made.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
	return made

## The atlas's cells (assets/nordic/props/textures/atlas.json) as UV rectangles (Godot's: (0, 0) the image's top
## left): "spines" and "covers" (arrays), and the strip's cells by name ("page_cream", "parchment", "globe", ...).
static func cells() -> Dictionary:
	if not _cells.is_empty():
		return _cells
	if not FileAccess.file_exists(ATLAS_CELLS):
		return {}
	var data: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(ATLAS_CELLS))
	var size := float(data["size"])
	for key: String in data:
		if key == "size" or key.begins_with("_"):
			continue
		var value = data[key]
		if value is Array and not value.is_empty() and value[0] is Array:
			var list: Array[Rect2] = []
			for cell: Array in value:
				list.append(_uv_rect(cell, size, 1.0))
			_cells[key] = list
		elif value is Array:
			_cells[key] = _uv_rect(value, size, 1.5)
	return _cells

static func _uv_rect(cell: Array, size: float, inset: float) -> Rect2:
	return Rect2((float(cell[0]) + inset) / size, (float(cell[1]) + inset) / size, (float(cell[2]) - 2.0 * inset) / size,
		(float(cell[3]) - 2.0 * inset) / size)

static func clear_caches() -> void:
	_cache.clear()
	_materials.clear()
	_cells.clear()
