extends RefCounted
## Runtime: the Nordic world's trees and ground cover, drawn as MultiMeshes from the placements the bake saved on
## `Environment/Flora` (scripts/nordic/flora.gd: metadata `instances`, in a MultiMesh's own layout). A headless bake
## cannot save a MultiMesh's buffer (DECISIONS 28), so the forest is grown when the world loads: scripts/world.gd and
## tools/shot.gd call grow(), which adds `Flora/Forest` (not saved, not owned) in a few milliseconds.
##
## The models are Blender's (assets/nordic/flora/<variant>.glb, tools/blender/flora/): three levels of detail for a
## tree (LOD0 near, LOD1 to TREE_LODS[1], LOD2 beyond), two for a plant. Each level of each variant is one MultiMesh
## per cell (larger cells for the far levels), so the renderer culls by cell; within a cell every instance chooses its
## own level by its distance to the camera (shaders/nordic_flora.gdshaderinc). Two levels never swap at once: over
## TREE_FADES (PLANT_FADES) metres the next level dissolves in and the last one out, each instance at its own distance
## (the dither), so a stand changes level tree by tree, a little at a time. The ground cover is drawn as far as
## anyone on the islands can see it, thinning only beyond PLANT_THIN.x, each plant shrinking away into the ground in
## its turn, the densest patches last (DECISIONS 82: the forest's pop-in was hard to look at). Trees cast
## shadows; of the ground cover only the larger bushes (BUSH_SHADOWS) do, near the eye and only at the qualities with
## the soft sun (High and Ultra: Quality.set_quality shows or hides `Forest/BushShadows`); the rest is grounded by the
## ground's own contact shade (scripts/nordic/ground_contact.gd). A missing model shows as a plain dark cone or mound (as a missing building is a
## grey box).
##   Flora/Forest > <variant>_LOD<n>_<cx>_<cz> (MultiMeshInstance3D)
const Flora = preload("res://scripts/nordic/flora.gd")
const Materials = preload("res://scripts/nordic/materials.gd")

const FOLDER := "res://assets/nordic/flora/"
const NEEDLES_SHADER := "res://shaders/nordic_needles.gdshader"
const IMPOSTOR_SHADER := "res://shaders/nordic_impostor.gdshader"
## Where each level of detail ends (m from the camera; the last goes on forever), how many metres each cross-fade
## between two levels takes (the next one dissolving in over the metres before the boundary and the last one out over
## those after it), and over how many metres a stand's trees (plants) spread their boundary, each at its own.
## A tree's LOD0 has its limbs and every tuft on cards facing the camera (800 to 31,000 triangles), LOD1 a share of
## them grown (1,000 to 4,300), the last level its impostor (one card showing the tree as baked from the nearest
## directions, tools/bake_impostors.gd), which from 120 m is the tree itself, a tree under 190 pixels tall at 2560 by
## 1440 (the model's LOD2, crossed cards, only casts the shadows).
const TREE_LODS := [42.0, 120.0]
const TREE_FADES := [10.0, 24.0]
const TREE_DITHER := 8.0
const PLANT_LODS := [20.0]
const PLANT_FADES := [6.0]
const PLANT_DITHER := 4.0
## Ground cover thins from the first distance to the second (each plant at its own threshold, shrinking away): the
## islands are about 140 m across, so from anywhere on them the far shore's heath is still there, only sparser.
const PLANT_THIN := Vector2(70.0, 150.0)
## The cell (m) each level is gathered by: near levels in small cells, so what is out of range is culled whole.
const TREE_CELLS := [16.0, 32.0, 64.0]
const PLANT_CELLS := [16.0, 32.0]
## The trees' shadow casters (_shadows): gathered by this cell, out to this far (the Nordic sun's shadow reach in Ultra).
const SHADOW_CELL := 48.0
const SHADOW_REACH := 200.0
## The bushes that cast a shadow (their lightest level, as the trees'), and how far from the eye (DECISIONS 133).
const BUSH_SHADOWS := ["juniper", "dwarfbirch"]
const BUSH_SHADOW_REACH := 45.0

## Which atlas (assets/nordic/flora/textures/<atlas>_albedo.png) a variant's needle or leaf cards use, and how they
## are tinted.
const ATLAS := {
	"pine_old_a": "pine", "pine_old_b": "pine", "pine_young": "pine", "pine_bent": "pine", "pine_broad": "pine", "pine_mound": "pine",
	"spruce_tall_a": "spruce", "spruce_tall_b": "spruce", "spruce_mid": "spruce", "spruce_small": "spruce",
	"birch_a": "birch", "birch_b": "birch",
	"juniper": "plants", "heather": "plants", "crowberry": "plants", "fern": "plants", "grass": "plants", "moss": "plants",
	"bilberry": "plants", "lingonberry": "plants", "dwarfbirch": "plants", "hairgrass": "plants", "sedge": "plants",
	"fireweed": "plants", "yarrow": "plants",
	"litter": "ground", "lichen": "ground", "reindeer": "ground",
}
## The trees' crowns: the atlas's needle normals over the crown's soft ones, a darker inside (occlusion_power), each
## card a little lighter or darker than the next, light through the needles at the crown's edge, and from tree to tree
## a range from the atlas's blue-green to a warmer, yellower green.
const FOLIAGE := {
	"pine": {"tint": Color(0.86, 0.92, 0.62), "variation": Color(1.1, 1.04, 0.74), "translucency": 0.45, "normal_strength": 0.7,
		"occlusion_power": 1.5, "card_contrast": 0.3, "sky_through": 0.45, "roughness_value": 0.6, "specular_value": 0.3,
		"mip_alpha": 0.12, "edge_light": 0.22, "soft_alpha": 1.0},
	"spruce": {"tint": Color(0.8, 0.88, 0.8), "variation": Color(0.92, 1.0, 0.82), "translucency": 0.3, "normal_strength": 0.7,
		"occlusion_power": 1.5, "card_contrast": 0.35, "sky_through": 0.35, "mip_alpha": 0.12, "soft_alpha": 1.0},
	# Birch: lighter and finer, more light through its leaves than through needles, yellower from tree to tree.
	"birch": {"tint": Color(1.15, 1.15, 0.95), "variation": Color(1.1, 1.04, 0.75), "translucency": 0.7, "normal_strength": 0.5,
		"occlusion_power": 0.8, "card_contrast": 0.4, "sky_through": 0.8, "mip_alpha": 0.1, "soft_alpha": 1.0},
	# The ground plants (the grass-depth round): the atlas is rendered from modelled blades and leaves (herbs.py), so its
	# normals carry each blade's fold and each leaf's tilt (normal_strength), and its colour each blade's run from sheath
	# to straw tip, fading to the clump's own normal as the atlas shrinks toward a pixel (normal_mips); light through the
	# thin blades and leaves, a little sheen, and the contact shadow at the root.
	"plants": {"tint": Color(1.0, 1.0, 1.0), "variation": Color(0.9, 0.92, 0.8), "translucency": 0.45, "normal_strength": 0.9,
		"card_contrast": 0.22, "roughness_value": 0.78, "specular_value": 0.3, "contact": 0.5, "contact_reach": 0.1,
		"ground_reach": 0.08, "normal_mips": Vector2(1.5, 3.5)},
	"ground": {"tint": Color(1.0, 1.0, 1.0), "variation": Color(0.9, 0.88, 0.82), "translucency": 0.0},
}

## Each plant's own colour over the atlas. The references' heather (03, 06) is a muted purple-brown over dark olive
## foliage, not pink: its rendered bells are already a dull mauve, half gone over to rust (herbs.py), and keep three
## quarters of their colour; a third of the plants have gone over altogether.
const PLANT_LOOK := {
	"heather": {"tint": Color(0.98, 0.94, 0.92), "variation": Color(0.84, 0.82, 0.8), "dry_tint": Color(1.02, 0.94, 0.84),
		"flower_saturation": 0.75,
		"flower_tint": Color(0.86, 0.66, 0.76), "faded_flower": Color(0.42, 0.33, 0.27), "faded_share": 0.3},
	"crowberry": {"tint": Color(1.2, 1.15, 1.08)},
	"fern": {"tint": Color(0.92, 0.94, 0.82), "variation": Color(1.12, 0.96, 0.7)},
	"bilberry": {"tint": Color(0.9, 0.92, 0.85), "variation": Color(1.1, 1.0, 0.75)},
	"lingonberry": {"tint": Color(1.1, 1.1, 1.02)},
	"reindeer": {"tint": Color(1.08, 1.08, 1.04), "variation": Color(0.94, 0.96, 0.9)},
	# The grasses bow downwind as a gust runs over them (wind_lean, metres at a blade's tip). Their far blades are cut, not
	# drawn as a share of the pixel as the trees' needles are (soft_alpha): that checkerboard is a frozen grain on the
	# ground, where the heath fills the frame (tools/grain.py --spatial), and the cut's own aliasing was less.
	"grass": {"tint": Color(0.95, 0.93, 0.85), "wind_lean": 0.08, "translucency": 0.55, "contact_reach": 0.14},
	"hairgrass": {"tint": Color(0.95, 0.95, 0.88), "wind_lean": 0.06, "translucency": 0.5},
	"sedge": {"tint": Color(0.95, 0.96, 0.9), "wind_lean": 0.07, "translucency": 0.45, "contact_reach": 0.14},
	"fireweed": {"tint": Color(0.92, 0.9, 0.9), "variation": Color(1.05, 1.15, 0.7), "wind_lean": 0.12, "translucency": 0.5,
		"contact_reach": 0.2, "ground_reach": 0.2},
	"yarrow": {"tint": Color(0.95, 0.95, 0.92), "wind_lean": 0.05},
	"dwarfbirch": {"tint": Color(0.92, 0.9, 0.88), "variation": Color(1.1, 0.92, 0.8), "translucency": 0.6,
		"contact_reach": 0.16},
	# Juniper's needles are thick: little light through them, and a darker grey-green than the atlas's sprays; evergreen,
	# so no straw cast where it is dry, and bluer (its glaucous bloom): its lit top read tan in the dusk sun.
	"juniper": {"tint": Color(0.75, 0.87, 0.86), "contact_reach": 0.3, "translucency": 0.04, "ground_reach": 0.3,
		"dry_tint": Color(0.97, 0.99, 0.97)},
	"moss": {"tint": Color(0.85, 0.88, 0.8), "contact": 0.2},
}

## How much of a plant's base takes the ground's colour (shaders/nordic_needles.gdshader `ground_blend`), over its
## lowest `ground_reach` metres (FOLIAGE, PLANT_LOOK). The grass-depth round brought both down (0.6 over 0.3 m was most
## of a heather cushion, and its sprigs sprawling over the ground drew the soil's dark colour as flat dark fans): the
## ground's colour now only at the root, where the contact shadow is.
const GROUND_BLEND := {"plants": 0.25, "heather": 0.2, "crowberry": 0.2, "juniper": 0.25, "fern": 0.3, "lichen": 0.3,
	"reindeer": 0.25, "bilberry": 0.25, "lingonberry": 0.25}

static var _materials := {}
static var _meshes := {}
## Uniforms the light lays over every needle material (scripts/nordic/light.gd), kept for materials made later.
static var _tuned := {}

## Lays `values` (uniform -> value) over the needles' and leaves' materials, now and as they are made: the light calls
## it, since the forest's MultiMeshes are not among the materials a world lists (Quality.shader_materials).
static func tune(values: Dictionary) -> void:
	_tuned.merge(values, true)
	for material: ShaderMaterial in _materials.values():
		if material.shader.resource_path in [NEEDLES_SHADER, IMPOSTOR_SHADER]:
			for key in values:
				material.set_shader_parameter(key, values[key])

## Development (tools/walk_film.gd): chooses every level from `eye` instead of the camera, or from the camera again
## when `on` is false, so a frame can be drawn with the previous step's levels to see what a step changed.
static func set_lod_eye(eye: Vector3, on: bool = true) -> void:
	for material: ShaderMaterial in _materials.values():
		material.set_shader_parameter("lod_eye", Vector4(eye.x, eye.y, eye.z, 1.0 if on else 0.0))

## Grows the forest of a baked Nordic Environment (once: a second call returns the first one's).
static func grow(environment: Node3D) -> Node3D:
	var flora := environment.get_node_or_null("Flora") as Node3D
	if flora == null or not flora.has_meta("instances"):
		return null
	var existing := flora.get_node_or_null("Forest") as Node3D
	if existing:
		return existing
	var root := Node3D.new()
	root.name = "Forest"
	flora.add_child(root)
	var placed: Dictionary = flora.get_meta("instances")
	var made := 0
	for variant: String in placed:
		var tree := Flora.TREES.has(variant)
		var levels := levels_of(variant)
		var ends: Array = TREE_LODS if tree else PLANT_LODS
		var fades: Array = TREE_FADES if tree else PLANT_FADES
		var dither: float = TREE_DITHER if tree else PLANT_DITHER
		var sizes: Array = TREE_CELLS if tree else PLANT_CELLS
		var buffer: PackedFloat32Array = placed[variant]
		for level in levels.size():
			# From the start of its fade in to the end of its fade out (as far on as its dither can take them).
			var begin: float = 0.0 if level == 0 else float(ends[level - 1]) - float(fades[level - 1])
			var end: float = float(ends[level]) + float(fades[level]) + dither if level < ends.size() else 0.0
			var size: float = sizes[mini(level, sizes.size() - 1)]
			# How far an instance may be from its cell's middle (the cell's half-diagonal and a tall tree's half).
			var reach := size * 0.71 + (12.0 if tree else 2.0)
			var cells_here := _by_cell(buffer, size)
			for key: Vector2i in cells_here:
				var part: PackedFloat32Array = cells_here[key]
				var multimesh := MultiMesh.new()
				multimesh.transform_format = MultiMesh.TRANSFORM_3D
				multimesh.use_custom_data = true
				multimesh.mesh = levels[level]
				multimesh.instance_count = part.size() / Flora.INSTANCE_FLOATS
				multimesh.buffer = part
				var instance := MultiMeshInstance3D.new()
				instance.name = "%s_LOD%d_%d_%d" % [variant, level, key.x, key.y]
				instance.multimesh = multimesh
				instance.gi_mode = GeometryInstance3D.GI_MODE_DISABLED
				instance.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
				instance.visibility_range_begin = maxf(begin - reach, 0.0)
				if end > 0.0:
					instance.visibility_range_end = end + reach
				elif not tree:
					instance.visibility_range_end = PLANT_THIN.y + reach
				root.add_child(instance)
				made += 1
		if tree:
			made += _shadows(root, variant, buffer)
		elif BUSH_SHADOWS.has(variant):
			var bushes := root.get_node_or_null("BushShadows") as Node3D
			if bushes == null:
				bushes = Node3D.new()
				bushes.name = "BushShadows"
				# Quality.set_quality says whether this quality's sun is soft (High, Ultra); before it has, they cast.
				bushes.visible = bool(environment.get_meta("soft_shadows", true))
				root.add_child(bushes)
			made += _shadows(bushes, variant, buffer, BUSH_SHADOW_REACH, PLANT_CELLS[0])
	root.set_meta("multimeshes", made)
	return root

## A tree's shadow is cast by its lightest level, for every tree within the sun's shadow reach, and never drawn: in
## soft overcast light a crown's shade needs no more, and the shadow passes (four cascades) then cost a fraction of
## what the drawn levels would. The drawn levels cast none.
static func _shadows(root: Node3D, variant: String, buffer: PackedFloat32Array, reach: float = SHADOW_REACH,
		cell: float = SHADOW_CELL) -> int:
	var mesh := shadow_caster(variant)
	var made := 0
	var cells := _by_cell(buffer, cell)
	for key: Vector2i in cells:
		var part: PackedFloat32Array = cells[key]
		var multimesh := MultiMesh.new()
		multimesh.transform_format = MultiMesh.TRANSFORM_3D
		multimesh.use_custom_data = true
		multimesh.mesh = mesh
		multimesh.instance_count = part.size() / Flora.INSTANCE_FLOATS
		multimesh.buffer = part
		var instance := MultiMeshInstance3D.new()
		instance.name = "%s_Shadow_%d_%d" % [variant, key.x, key.y]
		instance.multimesh = multimesh
		instance.gi_mode = GeometryInstance3D.GI_MODE_DISABLED
		instance.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_SHADOWS_ONLY
		instance.visibility_range_end = reach + cell * 0.71 + (12.0 if reach == SHADOW_REACH else 2.0)
		root.add_child(instance)
		made += 1
	return made

## A variant's lightest level with materials that draw it at every distance (for its shadow).
static func shadow_caster(variant: String) -> Mesh:
	var key := "shadow|" + variant
	if _meshes.has(key):
		return _meshes[key]
	var levels := levels_of(variant, false)
	var mesh := levels[levels.size() - 1].duplicate() as Mesh
	for surface in mesh.get_surface_count():
		var label := ""
		var original := levels[levels.size() - 1].surface_get_material(surface) as ShaderMaterial
		if original and original.has_meta("label"):
			label = original.get_meta("label")
		mesh.surface_set_material(surface, material(variant, label, -1))
	_meshes[key] = mesh
	return mesh

## The cells of `buffer` (instances in the saved layout) at `size` metres: cell -> its instances.
static func _by_cell(buffer: PackedFloat32Array, size: float) -> Dictionary:
	var indices := {}
	var count := buffer.size() / Flora.INSTANCE_FLOATS
	for index in count:
		var at := index * Flora.INSTANCE_FLOATS
		var cell := Vector2i(floori(buffer[at + 3] / size), floori(buffer[at + 11] / size))
		if not indices.has(cell):
			indices[cell] = []
		(indices[cell] as Array).append(at)
	var cells := {}
	for cell: Vector2i in indices:
		var part := PackedFloat32Array()
		part.resize((indices[cell] as Array).size() * Flora.INSTANCE_FLOATS)
		var write := 0
		for at: int in indices[cell]:
			for k in Flora.INSTANCE_FLOATS:
				part[write + k] = buffer[at + k]
			write += Flora.INSTANCE_FLOATS
		cells[cell] = part
	return cells

## A variant's levels of detail as meshes with the forest's materials (each level's materials know its distances):
## the model's LOD0, LOD1 (and for a tree its impostor, or the model's LOD2 when it has none or `impostor` is false),
## or a plain stand-in when the model is missing.
static func levels_of(variant: String, impostor: bool = true) -> Array[Mesh]:
	var key := "levels|%s|%s" % [variant, impostor]
	if _meshes.has(key):
		return _meshes[key]
	var tree := Flora.TREES.has(variant)
	var count := 3 if tree else 2
	var levels: Array[Mesh] = []
	var path := FOLDER + variant + ".glb"
	var scene: Node = (load(path) as PackedScene).instantiate() if ResourceLoader.exists(path) else null
	for level in count:
		var source: Mesh = null
		if scene:
			var node := scene.find_child("LOD%d" % level, true, false) as MeshInstance3D
			if node == null and level > 0:
				node = scene.find_child("LOD%d" % (level - 1), true, false) as MeshInstance3D
			if node:
				source = node.mesh
		if source == null:
			source = _stand_in(variant)
		var mesh := source.duplicate() as Mesh
		for surface in mesh.get_surface_count():
			var label := ""
			var original := source.surface_get_material(surface)
			if original:
				label = original.resource_name
			mesh.surface_set_material(surface, material(variant, label, level))
		levels.append(mesh)
	if scene:
		scene.free()
	if impostor and Flora.TREES.has(variant):
		var far := impostor_mesh(variant)
		if far:
			levels[levels.size() - 1] = far
	_meshes[key] = levels
	return levels

## The baked impostors (tools/bake_impostors.gd): each tree's sphere and frames.
const IMPOSTORS := "res://assets/nordic/flora/impostors/"
static var _impostor_meta := {}

## A tree's far level (shaders/nordic_impostor.gdshader): one card facing the camera, showing the tree as baked from
## the nearest directions, lit as the near levels are; null when it hasn't been baked.
static func impostor_mesh(variant: String) -> Mesh:
	if _impostor_meta.is_empty() and FileAccess.file_exists(IMPOSTORS + "impostors.json"):
		_impostor_meta = JSON.parse_string(FileAccess.get_file_as_string(IMPOSTORS + "impostors.json"))
	var albedo_path := IMPOSTORS + variant + "_albedo.png"
	if not _impostor_meta.has(variant) or not ResourceLoader.exists(albedo_path):
		return null
	var spec: Dictionary = _impostor_meta[variant]
	var centre := Vector3(spec["centre"][0], spec["centre"][1], spec["centre"][2])
	var diameter := float(spec["diameter"])
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	var half := diameter * 0.5
	arrays[Mesh.ARRAY_VERTEX] = PackedVector3Array([centre + Vector3(-half, half, 0), centre + Vector3(half, half, 0),
		centre + Vector3(half, -half, 0), centre + Vector3(-half, -half, 0)])
	arrays[Mesh.ARRAY_TEX_UV] = PackedVector2Array([Vector2(0, 0), Vector2(1, 0), Vector2(1, 1), Vector2(0, 1)])
	arrays[Mesh.ARRAY_NORMAL] = PackedVector3Array([Vector3.BACK, Vector3.BACK, Vector3.BACK, Vector3.BACK])
	arrays[Mesh.ARRAY_INDEX] = PackedInt32Array([0, 1, 2, 0, 2, 3])
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	# The card turns to face the camera anywhere within the sphere.
	mesh.custom_aabb = AABB(centre - Vector3.ONE * half, Vector3.ONE * diameter)
	var material := ShaderMaterial.new()
	material.shader = load(IMPOSTOR_SHADER)
	material.set_shader_parameter("albedo_atlas", load(albedo_path))
	material.set_shader_parameter("normal_atlas", load(IMPOSTORS + variant + "_normal.png"))
	material.set_shader_parameter("frames", float(spec["frames"]))
	material.set_shader_parameter("centre", centre)
	material.set_shader_parameter("diameter", diameter)
	var look: Dictionary = FOLIAGE.get(ATLAS.get(variant, ""), {})
	for parameter in ["variation", "translucency", "sky_through", "soft_alpha"]:
		if look.has(parameter):
			material.set_shader_parameter(parameter, look[parameter])
	for uniform_name in _tuned:
		material.set_shader_parameter(uniform_name, _tuned[uniform_name])
	_level_distances(material, true, false, TREE_LODS.size())
	_materials["impostor|" + variant] = material
	mesh.surface_set_material(0, material)
	return mesh

## The material for one surface (`label`: bark, deadwood, needles, foliage, moss or stone, as the models name them) of
## one level of detail of a variant.
static func material(variant: String, label: String, level: int) -> ShaderMaterial:
	var tree := Flora.TREES.has(variant)
	var kind := label.to_lower()
	if kind == "" or not kind in ["bark", "deadwood", "stone", "needles", "foliage", "moss"]:
		kind = "stone" if variant == "stones" else "deadwood" if variant == "snag" else "needles" if tree else "foliage"
	var atlas: String = ATLAS.get(variant, "")
	var wood := kind in ["bark", "deadwood", "stone"]
	# Trees share a material per atlas and level; each plant has its own (its own tint).
	var family := atlas if tree else variant
	if wood:
		family = variant.get_slice("_", 0) if kind == "bark" else ""
	var key := "%s|%s|%s|%d" % [kind, family, "tree" if tree else "plant", level]
	if _materials.has(key):
		return _materials[key]
	var result := ShaderMaterial.new()
	if wood:
		result.shader = load("res://shaders/nordic_bark.gdshader")
		if kind == "stone":
			result.set_shader_parameter("albedo_texture", Materials.texture("seaside_rock", "diff"))
			result.set_shader_parameter("project", 1.0)
			result.set_shader_parameter("tint_low", Color(1.15, 1.16, 1.17))
			result.set_shader_parameter("tint_high", Color(1.15, 1.16, 1.17))
			result.set_shader_parameter("lichen", 0.6)
			result.set_shader_parameter("roughness_value", 0.8)
		else:
			result.set_shader_parameter("albedo_texture", Materials.texture("pine_bark", "diff"))
			result.set_shader_parameter("normal_texture", Materials.texture("pine_bark", "nor_gl"))
			result.set_shader_parameter("arm_texture", Materials.texture("pine_bark", "arm"))
			# The photograph is 2 m across; the models' UVs are in metres.
			result.set_shader_parameter("uv_scale", Vector2(0.55, 0.55))
			if kind == "bark" and (variant.begins_with("pine") or variant.begins_with("spruce")):
				# The trunk's foot and roots: old furrowed bark with moss, and the ground's contact.
				result.set_shader_parameter("foot_albedo", Materials.texture("bark_brown_02", "diff"))
				result.set_shader_parameter("foot_normal", Materials.texture("bark_brown_02", "nor_gl"))
				result.set_shader_parameter("foot_arm", Materials.texture("bark_brown_02", "arm"))
				result.set_shader_parameter("foot_strength", 1.0)
				result.set_shader_parameter("moss", 0.7)
				result.set_shader_parameter("contact", 0.45)
				result.set_shader_parameter("normal_strength", 1.3)
			if kind == "deadwood":
				# Silver-grey, weathered: the bark's pattern without its colour.
				result.set_shader_parameter("desaturate", 0.85)
				result.set_shader_parameter("tint_low", Color(0.78, 0.76, 0.74))
				result.set_shader_parameter("tint_high", Color(0.86, 0.84, 0.8))
			elif variant.begins_with("birch"):
				result.set_shader_parameter("birch", 1.0)
				result.set_shader_parameter("roughness_value", 0.75)
				# The white bark carries its light into the stand's shade: less of the crown's occlusion on it.
				result.set_shader_parameter("occlusion_strength", 0.35)
				result.set_shader_parameter("ao_strength", 0.3)
			elif variant.begins_with("spruce") or variant == "juniper":
				# Norway spruce: thin grey-brown bark in small scales (Poly Haven's bark_willow_02, 2.15 m across).
				result.set_shader_parameter("albedo_texture", Materials.texture("bark_willow_02", "diff"))
				result.set_shader_parameter("normal_texture", Materials.texture("bark_willow_02", "nor_gl"))
				result.set_shader_parameter("arm_texture", Materials.texture("bark_willow_02", "arm"))
				result.set_shader_parameter("uv_scale", Vector2(0.6, 0.6))
				result.set_shader_parameter("tint_low", Color(0.62, 0.55, 0.5))
				result.set_shader_parameter("tint_high", Color(0.66, 0.56, 0.48))
			else:
				# Scots pine: grey-brown plates low on the bole (the foot's photograph below them), thin flaking orange
				# bark from about 45% of its height (the models' vertex alpha).
				result.set_shader_parameter("tint_low", Color(0.7, 0.64, 0.6))
				result.set_shader_parameter("low_desaturate", 0.45)
				result.set_shader_parameter("tint_high", Color(0.95, 0.72, 0.56))
	else:
		result.shader = load(NEEDLES_SHADER)
		var texture_path := FOLDER + "textures/%s_albedo.png" % atlas
		if atlas != "" and ResourceLoader.exists(texture_path):
			result.set_shader_parameter("albedo_texture", load(texture_path))
			var normal_path := FOLDER + "textures/%s_normal.png" % atlas
			if ResourceLoader.exists(normal_path):
				result.set_shader_parameter("normal_texture", load(normal_path))
		else:
			# No atlas: a solid card in a forest colour (the stand-ins are solid cones).
			result.set_shader_parameter("alpha_cut", 0.0)
			result.set_shader_parameter("tint", Color(0.1, 0.16, 0.11) if tree else Color(0.22, 0.24, 0.14))
		var look: Dictionary = FOLIAGE.get(atlas, {}).duplicate()
		look.merge(PLANT_LOOK.get(variant, {}), true)
		for parameter in look:
			result.set_shader_parameter(parameter, look[parameter])
		if tree:
			result.set_shader_parameter("crown_side", 1.0)
			if atlas == "spruce" and level >= 1:
				# A spruce's far cards are whole branches whose mipmaps are a broad haze: drawn as a share of the pixel
				# they would let the sky through in a screen of dots. Cut, and raised with the mip level, as before.
				result.set_shader_parameter("soft_alpha", 0.0)
				result.set_shader_parameter("mip_alpha", 0.25)
			elif level >= 1:
				# LOD1's tufts are grown: the soft fringe gives way to the cut sooner, the cores denser, so a far stand
				# is not a screen of dots over the sky.
				result.set_shader_parameter("soft_far", Vector2(4.0, 5.5))
				result.set_shader_parameter("mip_alpha", 0.2)
		else:
			result.set_shader_parameter("sway", 0.02)
			result.set_shader_parameter("trunk_sway", 0.0)
			# Its base the ground's colour (scripts/nordic/ground_map.gd).
			result.set_shader_parameter("ground_blend", GROUND_BLEND.get(variant, GROUND_BLEND["plants"]))
		for uniform_name in _tuned:
			result.set_shader_parameter(uniform_name, _tuned[uniform_name])
	_level_distances(result, tree, wood, level)
	result.set_meta("label", label)
	if not tree:
		result.set_shader_parameter("thin_begin", PLANT_THIN.x)
		result.set_shader_parameter("thin_end", PLANT_THIN.y)
	_materials[key] = result
	return result

## The distances at which `level` of a tree's (or a plant's) shows, cross-fading with its neighbours, on `material`.
static func _level_distances(material: ShaderMaterial, tree: bool, wood: bool, level: int) -> void:
	var ends: Array = TREE_LODS if tree else PLANT_LODS
	var fades: Array = TREE_FADES if tree else PLANT_FADES
	material.set_shader_parameter("lod_begin", 0.0 if level <= 0 else float(ends[level - 1]))
	material.set_shader_parameter("lod_end", float(ends[level]) if level >= 0 and level < ends.size() else 1.0e6)
	material.set_shader_parameter("lod_fade_in", 0.0 if level <= 0 else float(fades[level - 1]))
	material.set_shader_parameter("lod_fade_out", float(fades[level]) if level >= 0 and level < fades.size() else 0.0)
	material.set_shader_parameter("lod_dither", TREE_DITHER if tree else PLANT_DITHER)
	# Wood's levels lie in the same place: they share their pixels out as they cross. Cards dissolve in first.
	material.set_shader_parameter("lod_overlap", 0.0 if wood else 1.0)

## A missing model's stand-in: a dark cone the variant's size for a tree, a low mound for a plant.
static func _stand_in(variant: String) -> Mesh:
	var tree := Flora.TREES.has(variant)
	var spec: Dictionary = Flora.TREES[variant] if tree else Flora.PLANTS[variant]
	var cone := CylinderMesh.new()
	cone.top_radius = 0.0
	cone.bottom_radius = float(spec.get("crown", float(spec.get("spread", 0.6)) * 0.5))
	cone.height = float(spec["height"]) * (0.8 if tree else 1.0)
	cone.radial_segments = 8
	cone.rings = 1
	var arrays := cone.get_mesh_arrays()
	var vertices: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	var colors := PackedColorArray()
	for index in vertices.size():
		vertices[index].y += cone.height * 0.5 + (float(spec["height"]) * 0.2 if tree else 0.0)
		colors.append(Color(1.0, 0.0, 0.5, 0.0))
	arrays[Mesh.ARRAY_VERTEX] = vertices
	arrays[Mesh.ARRAY_COLOR] = colors
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	return mesh

static func clear_caches() -> void:
	_materials.clear()
	_meshes.clear()
