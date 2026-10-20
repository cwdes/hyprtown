extends RefCounted
## Shared materials and a few mesh helpers. Meshes and materials are cached by their parameters, so identical parts
## share one resource in the baked scene. Never mutate a returned material: ask for the variant.

static var _materials := {}
static var _meshes := {}

## Static caches outlive scenes; release them when the world goes away so shutdown is clean.
static func clear_caches() -> void:
	_materials.clear()
	_meshes.clear()

# ---- materials -------------------------------------------------------------------

static func material(color: Color, metallic: float = 0.0, roughness: float = 0.68) -> StandardMaterial3D:
	var key := "std|%s|%.3f|%.3f" % [color.to_html(), metallic, roughness]
	if not _materials.has(key):
		var result := StandardMaterial3D.new()
		result.albedo_color = color
		result.metallic = metallic
		result.roughness = roughness
		_materials[key] = result
	return _materials[key]

static func vertex_color(roughness: float = 0.9, double_sided: bool = false) -> StandardMaterial3D:
	var key := "vc|%.2f|%s" % [roughness, double_sided]
	if not _materials.has(key):
		var result := StandardMaterial3D.new()
		result.vertex_color_use_as_albedo = true
		# Colours are authored as sRGB hex values like every other material here.
		result.vertex_color_is_srgb = true
		result.roughness = roughness
		if double_sided:
			result.cull_mode = BaseMaterial3D.CULL_DISABLED
		_materials[key] = result
	return _materials[key]

static var _texture_resolutions := {}

## The resolution the manifest fetches for a texture ("2k" for anything unlisted).
static func texture_resolution(texture_name: String) -> String:
	if _texture_resolutions.is_empty():
		var manifest = JSON.parse_string(FileAccess.get_file_as_string("res://assets/manifest.json"))
		_texture_resolutions = manifest["polyhaven"]["textures"]
	return _texture_resolutions.get(texture_name, "2k")

## A photographed surface (assets/manifest.json, fetched by tools/fetch_assets.py) projected
## triplanar, since kit meshes have no UVs. `tint` multiplies the photo; `scale` is tiles per metre;
## `world` projects in world space (floors, walls) or object space (boards keep their grain).
## Falls back to a plain colour when the textures are missing.
static func surface(texture_name: String, tint: Color = Color.WHITE, scale: float = 0.5, roughness: float = 1.0, world: bool = true) -> BaseMaterial3D:
	# str(), not to_html(): tints above 1.0 brighten a photo and must not collide with white.
	var key := "surface|%s|%s|%.3f|%.3f|%s" % [texture_name, str(tint), scale, roughness, world]
	if _materials.has(key):
		return _materials[key]
	var folder := "res://assets/external/polyhaven/textures/%s/%s_%%s_%s.jpg" % [texture_name, texture_name, texture_resolution(texture_name)]
	if not ResourceLoader.exists(folder % "diff"):
		push_warning("Missing texture %s: run `python3 tools/fetch_assets.py`." % texture_name)
		return material(tint)
	var result := ORMMaterial3D.new()
	result.albedo_texture = load(folder % "diff")
	result.albedo_color = tint
	result.normal_enabled = true
	result.normal_texture = load(folder % "nor_gl")
	result.orm_texture = load(folder % "arm")
	result.roughness = roughness
	result.uv1_triplanar = true
	result.uv1_world_triplanar = world
	result.uv1_scale = Vector3.ONE * scale
	result.uv1_triplanar_sharpness = 4.0
	_materials[key] = result
	return result

# ---- mesh helpers ----------------------------------------------------------------

static func cached(key: String, make: Callable) -> Mesh:
	if not _meshes.has(key):
		_meshes[key] = make.call()
	return _meshes[key]

static func mesh(parent: Node3D, shape: Mesh, at: Vector3, surface: Material) -> MeshInstance3D:
	var result := MeshInstance3D.new()
	result.mesh = shape
	result.material_override = surface
	result.position = at
	parent.add_child(result)
	return result

static func box(parent: Node3D, size: Vector3, at: Vector3, surface: Material, solid: bool = false) -> MeshInstance3D:
	var shape := cached("box|%s" % size, func():
		var made := BoxMesh.new()
		made.size = size
		return made)
	var result := mesh(parent, shape, at, surface)
	if solid:
		add_box_collider(result, size)
	return result

static func add_box_collider(target: Node3D, size: Vector3) -> void:
	var body := StaticBody3D.new()
	var collision := CollisionShape3D.new()
	var shape := BoxShape3D.new()
	shape.size = size
	collision.shape = shape
	body.add_child(collision)
	target.add_child(body)

static func label(parent: Node3D, value: String, at: Vector3, size: int = 42) -> Label3D:
	var result := Label3D.new()
	result.text = value
	result.position = at
	result.font_size = size
	result.pixel_size = 0.008
	result.modulate = Color("2e383b")
	result.outline_size = 0
	parent.add_child(result)
	return result
