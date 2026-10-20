extends RefCounted
## The Nordic buildings' photographed surfaces (assets/nordic/buildings/*.glb, made by tools/blender/).
##
## A material whose entry has `wet_darken` (the decks) is drawn wet as the light says (scripts/nordic/materials.gd
## wet_surface()): how much of its colour a soaked surface keeps.
## Each .glb carries plain glTF materials named after assets/nordic/materials/materials.json (base colour,
## roughness, metallic, alpha, emission: no images, since the photographs are third-party and stay out of git)
## and UVs at real scale, one UV unit to one tile of the material's photograph. apply() gives every surface whose
## material has a photograph the photographed version (albedo x tint, normal map, AO/roughness/metallic from the
## ARM map), one shared material per name for every building. Where a photograph is missing (tools/fetch_assets.py
## not run) the plain material stays, so a building still looks like itself, only flatter. Glass, steel, lights
## and the live window's screen have no photograph and keep their plain materials.
##
##   const BuildingMaterials = preload("res://scripts/nordic/building_materials.gd")
##   var lodge: Node3D = load("res://assets/nordic/buildings/lodge.glb").instantiate()
##   BuildingMaterials.apply(lodge)

const Materials = preload("res://scripts/nordic/materials.gd")

const TABLE := "res://assets/nordic/materials/materials.json"
const MANIFEST := "res://assets/manifest.json"
const FOLDER := "res://assets/external/polyhaven/textures/%s/%s_%s_%s.jpg"

static var _specs := {}
static var _resolutions := {}
static var _made := {}

## The material table (assets/nordic/materials/materials.json), by glTF material name.
static func specs() -> Dictionary:
	if _specs.is_empty():
		_specs = JSON.parse_string(FileAccess.get_file_as_string(TABLE))["materials"]
		_resolutions = resolutions()
	return _specs

## Each Poly Haven texture's resolution (assets/manifest.json): the one it is fetched at as a 3D texture
## (`mipmapped`: VRAM-compressed, with mipmaps) where it is, else its plain one.
static func resolutions() -> Dictionary:
	var section: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(MANIFEST))["polyhaven"]
	var result: Dictionary = (section["textures"] as Dictionary).duplicate()
	result.merge(section.get("mipmapped", {}), true)
	return result

## The photographed material for a glTF material name, or null when it has none (or its photograph is missing). An
## entry with a `shader` is drawn by it (a ShaderMaterial with the photograph's maps where it has one).
static func photographed(material_name: String) -> Material:
	if _made.has(material_name):
		return _made[material_name]
	var spec: Dictionary = specs().get(material_name, {})
	var texture = spec.get("texture")
	var result: ORMMaterial3D = null
	if spec.get("shader") is String and not texture is String:
		# Drawn by a shader of its own from the model's UVs alone (the tie holes).
		var drawn := ShaderMaterial.new()
		drawn.shader = load(spec["shader"])
		drawn.resource_name = material_name
		drawn.set_shader_parameter("blotches", Materials.blotches())
		_made[material_name] = drawn
		return drawn
	if texture is String:
		var resolution: String = _resolutions.get(texture, "2k")
		var diffuse := FOLDER % [texture, texture, "diff", resolution]
		if ResourceLoader.exists(diffuse) and spec.has("wet_darken"):
			# Outdoors and wet as the light says (shaders/nordic_wet.gdshader): the decks.
			var tint: Array = spec.get("tint", [1.0, 1.0, 1.0])
			var normal := FOLDER % [texture, texture, "nor_gl", resolution]
			var arm := FOLDER % [texture, texture, "arm", resolution]
			var wet := Materials.wet_surface(load(diffuse), load(normal), load(arm), Color(tint[0], tint[1], tint[2]),
				spec.get("texture_roughness", 1.0), 1.0, false, spec["wet_darken"], spec.get("metallic", 0.0))
			wet.resource_name = material_name
			_made[material_name] = wet
			return wet
		if ResourceLoader.exists(diffuse) and spec.get("shader") is String:
			# A photograph drawn by a shader of its own (the concrete's pours and lifts: shaders/nordic_concrete.gdshader).
			var tint: Array = spec.get("tint", [1.0, 1.0, 1.0])
			var drawn := ShaderMaterial.new()
			drawn.shader = load(spec["shader"])
			drawn.resource_name = material_name
			drawn.set_shader_parameter("albedo_texture", load(diffuse))
			drawn.set_shader_parameter("albedo_tint", Color(tint[0], tint[1], tint[2]))
			drawn.set_shader_parameter("normal_texture", load(FOLDER % [texture, texture, "nor_gl", resolution]))
			drawn.set_shader_parameter("arm_texture", load(FOLDER % [texture, texture, "arm", resolution]))
			drawn.set_shader_parameter("roughness", spec.get("texture_roughness", 1.0))
			drawn.set_shader_parameter("blotches", Materials.blotches())
			_made[material_name] = drawn
			return drawn
		if ResourceLoader.exists(diffuse):
			result = ORMMaterial3D.new()
			result.resource_name = material_name
			result.albedo_texture = load(diffuse)
			var tint: Array = spec.get("tint", [1.0, 1.0, 1.0])
			result.albedo_color = Color(tint[0], tint[1], tint[2])
			var normal := FOLDER % [texture, texture, "nor_gl", resolution]
			if ResourceLoader.exists(normal):
				result.normal_enabled = true
				result.normal_texture = load(normal)
			var arm := FOLDER % [texture, texture, "arm", resolution]
			if ResourceLoader.exists(arm):
				result.orm_texture = load(arm)
				result.roughness = spec.get("texture_roughness", 1.0)
				result.metallic = spec.get("metallic", 0.0)
			else:
				result.roughness = spec.get("roughness", 0.8)
			result.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
		else:
			push_warning("Missing texture %s: run `python3 tools/fetch_assets.py`." % texture)
	_made[material_name] = result
	return result

## Gives every mesh under root its photographed surfaces. Returns how many surfaces it changed.
static func apply(root: Node) -> int:
	var changed := 0
	for node in root.find_children("*", "MeshInstance3D", true, false):
		var mesh: Mesh = node.mesh
		if mesh == null:
			continue
		for surface in mesh.get_surface_count():
			var plain := mesh.surface_get_material(surface)
			if plain == null:
				continue
			var made := photographed(plain.resource_name)
			if made != null:
				node.set_surface_override_material(surface, made)
				changed += 1
	return changed
