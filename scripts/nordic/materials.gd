extends RefCounted
## The Nordic world's shared materials (09_materials.jpg): wet granite, weathered grey decking, concrete, black-stained
## timber, dark glass in black steel, and the warm glow of lamps and windows. Cached with the shared materials (Kit),
## so Kit.clear_caches() releases them; never mutate one that is returned, except the two glows, whose energy
## the light sets (scripts/nordic/light.gd).
const Kit = preload("res://scripts/geometry.gd")
## The lamps along the ways and on the decks (boardwalks.gd, outdoor_props.gd) fade out from this far from the camera
## over LAMP_FADE_LENGTH metres: their pools on the boards stay lit as far down a boardwalk as you can see them, rather
## than switching on 30 m ahead of you (DECISIONS 82); past it the lantern's own glow carries.
const LAMP_FADE := 70.0
const LAMP_FADE_LENGTH := 20.0

static var _blotches: Texture2D
static var _mipmapped := {}

## A Poly Haven map of `name` (diff, nor_gl, arm): at the resolution assets/manifest.json lists it under "mipmapped"
## (imported as a 3D texture, with mipmaps: tools/fetch_assets.py), else the plain one (Kit.texture_resolution()).
static func texture(name: String, map: String) -> Texture2D:
	if _mipmapped.is_empty():
		var manifest = JSON.parse_string(FileAccess.get_file_as_string("res://assets/manifest.json"))
		_mipmapped = manifest["polyhaven"].get("mipmapped", {"": ""})
	var resolution: String = _mipmapped.get(name, Kit.texture_resolution(name))
	var path := "res://assets/external/polyhaven/textures/%s/%s_%s_%s.jpg" % [name, name, map, resolution]
	if ResourceLoader.exists(path):
		return load(path)
	push_warning("Missing texture %s: run `python3 tools/fetch_assets.py`." % name)
	return null

## An ambientCG material's map (diff, nor_gl, rough, ao, disp) at the resolution assets/manifest.json lists it
## (tools/fetch_assets.py keeps those maps of its zip, imported as 3D textures).
static func ambientcg(name: String, map: String) -> Texture2D:
	var manifest = JSON.parse_string(FileAccess.get_file_as_string("res://assets/manifest.json"))
	var resolution: String = (manifest.get("ambientcg", {}).get("textures", {}) as Dictionary).get(name, "2K")
	var path := "res://assets/external/ambientcg/%s/%s_%s_%s.jpg" % [name, name, map, resolution.to_lower()]
	if ResourceLoader.exists(path):
		return load(path)
	push_warning("Missing texture %s: run `python3 tools/fetch_assets.py`." % name)
	return null

## The way the ice moved over the islands (Layout.ICE) on the ground (x, z): the rock is polished on the faces toward
## where it came from and scored along it.
static func ice_way() -> Vector2:
	var bearing := deg_to_rad(load("res://scripts/nordic/layout.gd").ICE)
	return Vector2(sin(bearing), -cos(bearing))

## Two seamless noises in one texture (r large soft blotches, g finer ones), for the rock's colour and masks.
static func blotches() -> Texture2D:
	if _blotches != null:
		return _blotches
	var size := 512
	var images: Array[Image] = []
	for spec in [[3, 4.0, 3], [8, 13.0, 4]]:
		var noise := FastNoiseLite.new()
		noise.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
		noise.seed = spec[0]
		noise.frequency = float(spec[1]) / size
		noise.fractal_type = FastNoiseLite.FRACTAL_FBM
		noise.fractal_octaves = spec[2]
		images.append(noise.get_seamless_image(size, size, false, false, 0.1, true))
	var combined := Image.create(size, size, false, Image.FORMAT_RGB8)
	for y in size:
		for x in size:
			combined.set_pixel(x, y, Color(images[0].get_pixel(x, y).r, images[1].get_pixel(x, y).r, 0.0))
	combined.generate_mipmaps()
	_blotches = ImageTexture.create_from_image(combined)
	return _blotches

static func clear_caches() -> void:
	_blotches = null

## Wet granite with moss and lichen: the ground and every loose rock (shaders/nordic_rock.gdshader).
static func rock() -> ShaderMaterial:
	var key := "nordic|rock"
	if Kit._materials.has(key):
		return Kit._materials[key]
	var material := ShaderMaterial.new()
	material.shader = load("res://shaders/nordic_rock.gdshader")
	# The granite's crystals (Poly Haven tiger_rock, a coarse granite) and a fractured rock's larger cracks.
	material.set_shader_parameter("grain_albedo", texture("tiger_rock", "diff"))
	material.set_shader_parameter("grain_normal", texture("tiger_rock", "nor_gl"))
	material.set_shader_parameter("grain_arm", texture("tiger_rock", "arm"))
	material.set_shader_parameter("grain_height", texture("tiger_rock", "disp"))
	material.set_shader_parameter("rock_albedo", texture("dark_rock_02", "diff"))
	material.set_shader_parameter("rock_normal", texture("dark_rock_02", "nor_gl"))
	material.set_shader_parameter("rock_arm", texture("dark_rock_02", "arm"))
	material.set_shader_parameter("macro_albedo", texture("aerial_rocks_02", "diff"))
	material.set_shader_parameter("lichen_albedo", texture("mossy_rock", "diff"))
	# The pine-forest floor (research section 2): soil, fallen needles, moss, gravel (and the scree's grit), each with its relief.
	material.set_shader_parameter("soil_albedo", texture("forest_ground_04", "diff"))
	material.set_shader_parameter("soil_normal", texture("forest_ground_04", "nor_gl"))
	material.set_shader_parameter("soil_height", texture("forest_ground_04", "disp"))
	material.set_shader_parameter("litter_albedo", texture("forest_leaves_04", "diff"))
	material.set_shader_parameter("litter_normal", texture("forest_leaves_04", "nor_gl"))
	material.set_shader_parameter("litter_height", texture("forest_leaves_04", "disp"))
	material.set_shader_parameter("floor_albedo", ambientcg("Moss001", "diff"))
	material.set_shader_parameter("floor_normal", ambientcg("Moss001", "nor_gl"))
	material.set_shader_parameter("floor_height", ambientcg("Moss001", "disp"))
	material.set_shader_parameter("gravel_albedo", ambientcg("Gravel040", "diff"))
	material.set_shader_parameter("gravel_normal", ambientcg("Gravel040", "nor_gl"))
	material.set_shader_parameter("gravel_height", ambientcg("Gravel040", "disp"))
	material.set_shader_parameter("blotches", blotches())
	material.set_shader_parameter("ice", ice_way())
	Kit._materials[key] = material
	return material

## The same rock for the loose rocks (scripts/nordic/rocks.gd), whose UV x is their baked occlusion (deep in a crack
## or a parting) rather than the ground's scree, with a finer grain near the eye.
static func loose_rock() -> ShaderMaterial:
	var key := "nordic|rock|loose"
	if Kit._materials.has(key):
		return Kit._materials[key]
	var material := rock().duplicate() as ShaderMaterial
	material.set_shader_parameter("loose_rock", true)
	material.set_shader_parameter("atlas_normal", load("res://assets/nordic/rocks/rocks_normal.jpg"))
	material.set_shader_parameter("atlas_ao", load("res://assets/nordic/rocks/rocks_ao.jpg"))
	Kit._materials[key] = material
	return material

## The same rock for the rock kits (scripts/nordic/kits.gd): the loose rocks' drawing with the kits' own baked atlas
## (tools/blender/rocks/kits.py).
static func kit_rock() -> ShaderMaterial:
	var key := "nordic|rock|kit"
	if Kit._materials.has(key):
		return Kit._materials[key]
	var material := loose_rock().duplicate() as ShaderMaterial
	material.set_shader_parameter("atlas_normal", load("res://assets/nordic/rocks/kits_normal.jpg"))
	material.set_shader_parameter("atlas_ao", load("res://assets/nordic/rocks/kits_ao.jpg"))
	Kit._materials[key] = material
	return material

## The same rock for what is built up of the cliff's granite under the stair and the landings (scripts/nordic/cliff.gd):
## its faces drawn in jointed blocks, each turned a little, with dark joints between, as the face beside them.
static func bedding_rock() -> ShaderMaterial:
	var key := "nordic|rock|bedding"
	if Kit._materials.has(key):
		return Kit._materials[key]
	var material := rock().duplicate() as ShaderMaterial
	material.set_shader_parameter("bedding", true)
	Kit._materials[key] = material
	return material

## The fjord's wall: banded grey gneiss with its joints, streaks, lichen, moss and scars, its detail fading out with
## distance (shaders/nordic_cliff.gdshader; DECISIONS 131).
static func cliff() -> ShaderMaterial:
	var key := "nordic|cliff"
	if Kit._materials.has(key):
		return Kit._materials[key]
	var material := ShaderMaterial.new()
	material.shader = load("res://shaders/nordic_cliff.gdshader")
	_cliff_maps(material)
	Kit._materials[key] = material
	return material

## The sculpted gneiss on the wall and at its foot (scripts/nordic/cliff_rock.gd): the wall's drawing with a baked
## atlas (`atlas`: "cliff" for tools/blender/rocks/cliff.py's plates, "kits" for the rock kits' aprons).
static func cliff_kit(atlas: String) -> ShaderMaterial:
	var key := "nordic|cliff|kit|" + atlas
	if Kit._materials.has(key):
		return Kit._materials[key]
	var material := ShaderMaterial.new()
	material.shader = load("res://shaders/nordic_cliff_kit.gdshader")
	_cliff_maps(material)
	material.set_shader_parameter("atlas_normal", load("res://assets/nordic/rocks/%s_normal.jpg" % atlas))
	material.set_shader_parameter("atlas_ao", load("res://assets/nordic/rocks/%s_ao.jpg" % atlas))
	Kit._materials[key] = material
	return material

## The wall's gneiss for the scree's small broken stones (scripts/nordic/clutter.gd), which have no atlas: the kit drawing
## on their own flat faces.
static func cliff_stone() -> ShaderMaterial:
	var key := "nordic|cliff|stone"
	if Kit._materials.has(key):
		return Kit._materials[key]
	var material := ShaderMaterial.new()
	material.shader = load("res://shaders/nordic_cliff_kit.gdshader")
	_cliff_maps(material)
	material.set_shader_parameter("use_atlas", false)
	Kit._materials[key] = material
	return material

static func _cliff_maps(material: ShaderMaterial) -> void:
	material.set_shader_parameter("rock_albedo", texture("marble_cliff_03", "diff"))
	material.set_shader_parameter("rock_normal", texture("marble_cliff_03", "nor_gl"))
	material.set_shader_parameter("rock_arm", texture("marble_cliff_03", "arm"))
	material.set_shader_parameter("macro_albedo", texture("aerial_rocks_02", "diff"))
	material.set_shader_parameter("moss_albedo", ambientcg("Moss001", "diff"))
	material.set_shader_parameter("moss_height", ambientcg("Moss001", "disp"))
	material.set_shader_parameter("litter_albedo", texture("forest_leaves_04", "diff"))
	material.set_shader_parameter("blotches", blotches())

## Weathered grey decking, UV-mapped by its mesh (u along the boards' run, v across): boardwalks and decks. Wet as
## the light says (wet_surface()).
static func decking() -> Material:
	var key := "nordic|decking"
	if Kit._materials.has(key):
		return Kit._materials[key]
	var albedo := texture("wood_planks_grey", "diff")
	if albedo == null:
		return _photo(key, "wood_planks_grey", Color(0.92, 0.9, 0.86), 0.62)
	var made := wet_surface(albedo, texture("wood_planks_grey", "nor_gl"), texture("wood_planks_grey", "arm"),
		Color(0.92, 0.9, 0.86), 0.62)
	Kit._materials[key] = made
	return made

## The shader every surface the light can wet is drawn with (LOOK_PLAYBOOK action 4).
const WET_SHADER := "res://shaders/nordic_wet.gdshader"

## A photographed surface the light can wet (shaders/nordic_wet.gdshader: darker and glossier where water stands, in
## patches; scripts/nordic/light.gd sets how wet in each light): albedo x `tint`, its normal map, its ARM map's occlusion,
## roughness (x `roughness`) and metallic (x `metallic`). `scale` repeats the UVs, or with `triplanar` projects the
## photograph in world space at that scale (the concrete). `darken` is how much of its colour a soaked surface keeps
## (porous timber less than concrete). A new material each call: the callers cache theirs.
static func wet_surface(albedo: Texture2D, normal: Texture2D, arm: Texture2D, tint: Color, roughness: float,
		scale := 1.0, triplanar := false, darken := 0.72, metallic := 0.0) -> ShaderMaterial:
	var made := ShaderMaterial.new()
	made.shader = load(WET_SHADER)
	made.set_shader_parameter("albedo_texture", albedo)
	made.set_shader_parameter("normal_texture", normal)
	made.set_shader_parameter("arm_texture", arm)
	made.set_shader_parameter("albedo_tint", tint)
	made.set_shader_parameter("roughness", roughness)
	made.set_shader_parameter("metallic", metallic)
	made.set_shader_parameter("uv_scale", Vector3.ONE * scale)
	made.set_shader_parameter("triplanar", triplanar)
	made.set_shader_parameter("wet_darken", darken)
	made.set_shader_parameter("blotches", blotches())
	return made

## Dead pine wood on the forest floor (scripts/nordic/clutter.gd): fallen twigs and branches, pine cones. The pine bark
## photograph, grey and weathered, both sides drawn (the sticks are thin), no shadows of its own.
static func twig() -> BaseMaterial3D:
	var key := "nordic|twig"
	if Kit._materials.has(key):
		return Kit._materials[key]
	var material := StandardMaterial3D.new()
	var albedo := texture("pine_bark", "diff")
	if albedo:
		material.albedo_texture = albedo
		material.normal_enabled = true
		material.normal_texture = texture("pine_bark", "nor_gl")
	material.albedo_color = Color(0.42, 0.36, 0.31)
	material.roughness = 0.92
	material.cull_mode = BaseMaterial3D.CULL_DISABLED
	material.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	Kit._materials[key] = material
	return material

## The same timber, darker and rougher: posts, bearers, fascias, bollards.
static func timber() -> BaseMaterial3D:
	return _photo("nordic|timber", "wood_planks_grey", Color(0.66, 0.62, 0.58), 0.8)

static func _photo(key: String, name: String, tint: Color, roughness: float) -> BaseMaterial3D:
	if Kit._materials.has(key):
		return Kit._materials[key]
	var albedo := texture(name, "diff")
	var result: BaseMaterial3D
	if albedo:
		var orm := ORMMaterial3D.new()
		orm.albedo_texture = albedo
		orm.albedo_color = tint
		orm.normal_enabled = true
		orm.normal_texture = texture(name, "nor_gl")
		orm.orm_texture = texture(name, "arm")
		orm.roughness = roughness
		result = orm
	else:
		result = Kit.material(tint * Color("6b6660"), 0.0, roughness)
	result.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
	Kit._materials[key] = result
	return result

## Board-formed concrete's grey (a worn concrete floor, projected in world space): the landing, the ledge, the
## stair, the hall's apron, and every placeholder building. Wet where it faces up, as the light says (wet_surface()).
static func concrete(tint: Color = Color(1.0, 1.0, 0.98)) -> Material:
	var key := "nordic|concrete|%s" % str(tint)
	if Kit._materials.has(key):
		return Kit._materials[key]
	var name := "concrete_floor_worn_001"
	var folder := "res://assets/external/polyhaven/textures/%s/%s_%%s_%s.jpg" % [name, name, Kit.texture_resolution(name)]
	if not ResourceLoader.exists(folder % "diff"):
		return Kit.surface(name, tint, 0.3, 0.9)
	var made := wet_surface(load(folder % "diff"), load(folder % "nor_gl"), load(folder % "arm"), tint, 0.9, 0.3, true, 0.8)
	Kit._materials[key] = made
	return made

## Black-stained timber cladding and dark painted steel: rails, the mast, window frames.
static func black_steel() -> StandardMaterial3D:
	var key := "nordic|steel"
	if Kit._materials.has(key):
		return Kit._materials[key]
	var material := StandardMaterial3D.new()
	material.albedo_color = Color("25272a")
	material.metallic = 0.55
	material.roughness = 0.42
	Kit._materials[key] = material
	return material

## Dark glass, reflecting the sky: the placeholders' glass fronts.
static func glass() -> StandardMaterial3D:
	var key := "nordic|glass"
	if Kit._materials.has(key):
		return Kit._materials[key]
	var material := StandardMaterial3D.new()
	material.albedo_color = Color("2a3036")
	material.metallic = 0.2
	material.roughness = 0.04
	material.specular = 0.7
	Kit._materials[key] = material
	return material

## Warm light: a lamp's lens (`kind` "lamp") or a lit window (`kind` "window"). The light sets their energy for each
## mood (scripts/nordic/light.gd); one shared material per kind, so they all change together.
static func glow(kind: String) -> StandardMaterial3D:
	var key := "nordic|glow|" + kind
	if Kit._materials.has(key):
		return Kit._materials[key]
	var material := StandardMaterial3D.new()
	material.albedo_color = Color("2b2620") if kind == "window" else Color("ffe4bc")
	material.emission_enabled = true
	material.emission = Color("ffd2a0") if kind == "window" else Color("ffb466")
	material.emission_energy_multiplier = 1.0
	material.roughness = 0.3
	Kit._materials[key] = material
	return material

## Marks a mesh as one of the light's glows (light.gd finds them by this metadata).
static func mark_glow(instance: GeometryInstance3D, kind: String, energy: float) -> void:
	instance.material_override = glow(kind)
	instance.set_meta("glow", energy)
	instance.set_meta("kind", kind)
	instance.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
