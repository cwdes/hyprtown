extends RefCounted
## What the Nordic interiors share (scripts/nordic/interiors/README.md): their materials, warm lamps at the shell's
## `Lamp_*` markers, the shell's markers themselves, colliders for furniture and engraved labels.
##
## Materials: the buildings' own photographed surfaces where the interior is made of the same thing (concrete, oak,
## black timber: scripts/nordic/building_materials.gd and assets/nordic/materials/materials.json), a few more CC0
## Poly Haven photographs already in assets/manifest.json (linen, leather, walnut), and plain colours. Each scales the
## interior meshes' metre UVs (interior_mesh.gd) to its photograph's real size. Without the photographs
## (tools/fetch_assets.py not run) every material falls back to its plain colour.
const BuildingMaterials = preload("res://scripts/nordic/building_materials.gd")
const Props = preload("res://scripts/nordic/props.gd")
const Books = preload("res://scripts/nordic/interiors/books.gd")
const Materials = preload("res://scripts/nordic/materials.gd")
const Budget = preload("res://scripts/nordic/budget.gd")

const MANIFEST := "res://assets/manifest.json"
const PHOTO := "res://assets/external/polyhaven/textures/%s/%s_%s_%s.jpg"
## Interior light (ART_DIRECTION, Light and materials: warm lamplight behind cool glass, as an accent, not a filter):
## lamps and pendants in warm pools, about 3000 K as it reads on screen; the rooms' ceiling lights a warm white, about
## 3400 K, so concrete still reads grey and oak pale (sRGB here: in the renderer's linear light a warmer colour turns
## far more orange than it looks, which is why these stop short of a black body's 2700 to 3000 K); the overcast sky's
## cool light in through the glass (window_fill()); candles and fire warmer still, as they are. scripts/nordic/light.gd
## sets how strong each kind is in each light (`rooms`: room_light()), so a lit room is the brightest, warmest thing in
## the frame, about a stop over the concrete beside it in the overcast and two to three at dusk (LOOK_PLAYBOOK
## action 1, DECISIONS 90).
const WARM := Color(1.0, 0.75, 0.5)
const NEUTRAL := Color(1.0, 0.83, 0.66)
## What lights for a reason the server reported (Builder's light pads and task lamps, the mail room's trays): amber,
## the warmest thing in a room, as the reference's work lights.
const AMBER := Color(1.0, 0.7, 0.42)
const SKY := Color(0.7, 0.79, 0.92)
## The ambient light inside a room (its reflection probe's, reflections()): the overcast's cool light, a fraction of
## what the open sky gives outside, so a room is not lit as brightly as the deck before its lamps.
const INDOOR_AMBIENT := Color(0.62, 0.66, 0.72)
## How much of a lamp's light global illumination (Ultra) carries on in its bounce. Between an oak floor and an oak
## ceiling a warm lamp's light, bounced twice off the oak, turns the whole room orange: the lamps light their pools
## directly and bounce less, while the sky's cool light through the glass bounces in full.
const LAMP_BOUNCE := 0.55
const INDOOR_AMBIENT_ENERGY := 0.22
## The lamps' light bounced about a room, which nothing else renders (there is no global illumination): a warm part of
## the room's ambient (reflections()), scaled with its lamps by the light's `rooms` share, so the shade under a table
## or across from a lamp is a dim warm grey rather than the sky's blue.
const LAMP_FILL := Color(1.0, 0.84, 0.66)
const LAMP_FILL_ENERGY := 0.03
const INDOOR_AMBIENT_SCRIPT := "res://scripts/nordic/interiors/indoor_ambient.gd"
## Lights fade out from this far from the camera over LIGHT_FADE_LENGTH metres, so a world of furnished homes pays only
## for the ones in sight; their shadows end sooner (SHADOW_FADE), shadows being what costs. The homes stand 50 to 70 m
## apart: from one, the next one's rooms are still lit through its glass (DECISIONS 82; at 45 m they went dark).
const LIGHT_FADE := 90.0
const LIGHT_FADE_LENGTH := 20.0
const SHADOW_FADE := 45.0

## key -> [building material name or "", Poly Haven texture or "", tile (m), tint, plain colour, roughness, metallic]
const TABLE := {
	"concrete": ["nordic_concrete", "", 1.8, Color(1, 1, 1), Color("7d7d7b"), 0.9, 0.0],
	"floor": ["nordic_concrete_floor", "", 3.0, Color(1, 1, 1), Color("6d6e6d"), 0.55, 0.0],
	"oak": ["nordic_oak", "", 0.45, Color(1, 1, 1), Color("a07650"), 0.6, 0.0],
	"oak_pale": ["", "oak_wood_planks", 0.6, Color(1.2, 1.3, 1.46), Color("c9b69c"), 0.65, 0.0],
	"timber": ["nordic_timber_black", "", 1.6, Color(1, 1, 1), Color("1c1c1c"), 0.8, 0.0],
	"walnut": ["", "walnut_veneer", 1.0, Color(0.9, 0.86, 0.82), Color("4a3326"), 0.5, 0.0],
	"linen": ["", "rough_linen", 0.5, Color(0.86, 0.83, 0.78), Color("a9a49a"), 0.95, 0.0],
	"linen_dark": ["", "rough_linen", 0.5, Color(0.4, 0.38, 0.37), Color("4a4846"), 0.95, 0.0],
	"wool": ["", "rough_linen", 0.9, Color(0.86, 0.81, 0.74), Color("948d83"), 1.0, 0.0],
	"jute": ["", "hessian_380", 0.3, Color(0.86, 0.85, 0.81), Color("7d766a"), 1.0, 0.0],
	"leather": ["", "brown_leather", 0.8, Color(0.9, 0.82, 0.74), Color("5a3a26"), 0.55, 0.0],
	"navy": ["", "rough_linen", 0.8, Color(0.2, 0.24, 0.36), Color("1e2638"), 1.0, 0.0],
	# The council hall's club (DECISIONS 195, round three): its rugs' wools and its panelling's mahogany.
	"rug_red": ["", "rough_linen", 0.35, Color(0.46, 0.13, 0.1), Color("4e1510"), 1.0, 0.0],
	"rug_gold": ["", "rough_linen", 0.35, Color(0.62, 0.44, 0.24), Color("7e5e30"), 1.0, 0.0],
	"rug_ivory": ["", "rough_linen", 0.35, Color(0.8, 0.72, 0.58), Color("a89874"), 1.0, 0.0],
	"mahogany": ["", "walnut_veneer", 1.0, Color(0.5, 0.33, 0.26), Color("2e1810"), 0.42, 0.0],
	"steel": ["", "", 1.0, Color(1, 1, 1), Color("141516"), 0.42, 0.6],
	"graphite": ["", "", 1.0, Color(1, 1, 1), Color("2a2c2e"), 0.55, 0.3],
	"bronze": ["", "", 1.0, Color(1, 1, 1), Color("5c4a34"), 0.38, 0.85],
	"brass": ["", "", 1.0, Color(1, 1, 1), Color("a8844a"), 0.32, 0.9],
	"paper": ["", "", 1.0, Color(1, 1, 1), Color("e6e0d2"), 0.9, 0.0],
	"card": ["", "", 1.0, Color(1, 1, 1), Color("d9d2c2"), 0.85, 0.0],
	"kraft": ["", "", 1.0, Color(1, 1, 1), Color("94795a"), 0.9, 0.0],
	"ceramic": ["", "", 1.0, Color(1, 1, 1), Color("d8d4cc"), 0.4, 0.0],
	"soot": ["", "", 1.0, Color(1, 1, 1), Color("151412"), 0.95, 0.0],
	"ember": ["", "", 1.0, Color(1, 1, 1), Color("2b1408"), 0.9, 0.0],
	"granite": ["", "", 1.0, Color(1, 1, 1), Color("3b3c3b"), 0.75, 0.0],
}

static var _made := {}
static var _resolutions := {}

## The shared material for a key: one of TABLE, "books" (the props' paper atlas), "light" / "light_soft" / "light_dim"
## (warm emissive, strong to faint), "downlight" (a ceiling light's neutral white disc), "bulb" and "reveal" (a batten's
## bulbs and the dark slot they sit in, battens()), "shelf_light" (a strip under a shelf), "glass" (clear, for
## vitrines) or "frost" (a frosted pane).
static func material(key: String) -> Material:
	if _made.has(key):
		return _made[key]
	var result: Material
	match key:
		"books":
			# The book atlas (book spines, covers, page edges), each face tinted by its vertex colour.
			result = Books.material()
		"light":
			result = emissive(WARM, 5.0)
		"light_soft":
			result = emissive(WARM, 1.6)
		"light_dim":
			result = emissive(WARM, 0.5)
		"downlight":
			result = emissive(NEUTRAL, 5.0)
		"bulb":
			# A small warm bulb in a batten (battens()): a bright point, the warmest white in the room.
			result = emissive(WARM, BULB_ENERGY, Color(1.0, 0.85, 0.7))
		"reveal":
			# The dark reveal a batten of bulbs sits in.
			var reveal := StandardMaterial3D.new()
			reveal.albedo_color = Color(0.05, 0.045, 0.04)
			reveal.roughness = 0.8
			result = reveal
		"shelf_light":
			result = emissive(Color(1.0, 0.86, 0.7), 1.0)
		"glass":
			var glass := StandardMaterial3D.new()
			glass.albedo_color = Color(0.17, 0.22, 0.24, 0.22)
			glass.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
			glass.roughness = 0.04
			glass.metallic_specular = 0.8
			glass.cull_mode = BaseMaterial3D.CULL_DISABLED
			result = glass
		"frost":
			var frost := StandardMaterial3D.new()
			frost.albedo_color = Color(0.86, 0.88, 0.9, 0.55)
			frost.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
			frost.roughness = 0.35
			result = frost
		_:
			result = _from_table(key)
	result.resource_name = "interior_" + key
	_made[key] = result
	return result

static func _from_table(key: String) -> Material:
	var spec: Array = TABLE.get(key, ["", "", 1.0, Color.WHITE, Color.MAGENTA, 0.8, 0.0])
	var tile: float = spec[2]
	var made: BaseMaterial3D = null
	if spec[0] != "":
		var photographed := BuildingMaterials.photographed(spec[0])
		if photographed is ShaderMaterial:
			# Drawn by a shader of its own (the concrete's pours and lifts): its UVs scaled as the plain one's.
			var drawn := photographed.duplicate() as ShaderMaterial
			drawn.set_shader_parameter("uv_scale", Vector3(1.0 / tile, 1.0 / tile, 1.0))
			return drawn
		if photographed != null:
			made = photographed.duplicate() as BaseMaterial3D
	elif spec[1] != "":
		made = _photo(spec[1], spec[3])
	if made != null:
		made.uv1_scale = Vector3(1.0 / tile, 1.0 / tile, 1.0)
		if spec[0] == "" and spec[3] != Color(1, 1, 1):
			made.albedo_color = spec[3]
		return made
	var plain := StandardMaterial3D.new()
	plain.albedo_color = spec[4]
	plain.roughness = spec[5]
	plain.metallic = spec[6]
	return plain

## A Poly Haven photograph (albedo x tint, normal, AO/roughness/metallic) as scripts/nordic/building_materials.gd makes
## them, or null when it was not fetched.
static func _photo(texture: String, tint: Color) -> BaseMaterial3D:
	if _resolutions.is_empty() and FileAccess.file_exists(MANIFEST):
		_resolutions = BuildingMaterials.resolutions()
	var resolution: String = _resolutions.get(texture, "1k")
	var diffuse := PHOTO % [texture, texture, "diff", resolution]
	if not ResourceLoader.exists(diffuse):
		return null
	var made := ORMMaterial3D.new()
	made.albedo_texture = load(diffuse)
	made.albedo_color = tint
	var normal := PHOTO % [texture, texture, "nor_gl", resolution]
	if ResourceLoader.exists(normal):
		made.normal_enabled = true
		made.normal_texture = load(normal)
	var arm := PHOTO % [texture, texture, "arm", resolution]
	if ResourceLoader.exists(arm):
		made.orm_texture = load(arm)
	made.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
	return made

## A warm (or any) emissive material; its own copy, so a caller may change its energy (a window lighting up).
static func emissive(colour: Color, energy: float, albedo := Color(0.08, 0.07, 0.06)) -> StandardMaterial3D:
	var made := StandardMaterial3D.new()
	made.albedo_color = albedo
	made.emission_enabled = true
	made.emission = colour
	made.emission_energy_multiplier = energy
	made.roughness = 0.5
	return made

# ---- the shell ------------------------------------------------------------------------------------------------------

## The building's shell this interior furnishes: its sibling `Model` (the world's Buildings/<Name>/Model), else its
## parent (a shell instanced directly), or null when the interior stands alone.
static func shell(interior: Node3D) -> Node3D:
	var parent := interior.get_parent() as Node3D
	if parent == null:
		return null
	var model := parent.get_node_or_null("Model") as Node3D
	if model != null:
		return model
	if parent.find_child("Lamp_1", true, false) != null:
		return parent
	return null

static var _glass := {}
## How much darker a furnished shell's oak is than the photographed oak (dress_shell()).
const SMOKED_OAK := Color(0.6, 0.58, 0.56)
## How opaque a furnished room's glazing is (the shell's `nordic_glass` is 0.22): low enough that a lit room glows
## through it from outside, high enough that the panes still carry the sky's and the cliff's reflections.
const GLASS_ALPHA := 0.12

## Dresses the shell for its furnished room: its glass (`nordic_glass`) keeps its reflections of the sky and the room
## but takes no direct highlight from a light (the overcast sun is soft, scripts/nordic/light.gd: 4 to 10 degrees
## across, so on a pane that smooth its highlight is a broad white disc, seen through or on the glass from inside
## every glass-walled room), and lets more of the room through (GLASS_ALPHA: the glazing's own grey veil, lit by the
## sky outside, flattened a lit room to the concrete's value seen from the deck); its light slots (`nordic_light_warm`)
## become battens of small bulbs (battens()); its oak floors, ceilings and soffits are smoked (SMOKED_OAK). Returns how
## many surfaces it changed.
static func dress_shell(shell_root: Node3D) -> int:
	if shell_root == null:
		return 0
	var changed := 0
	for node in shell_root.find_children("*", "MeshInstance3D", true, false):
		var instance := node as MeshInstance3D
		if instance.mesh == null:
			continue
		for surface in instance.mesh.get_surface_count():
			var current := instance.get_surface_override_material(surface)
			if current == null:
				current = instance.mesh.surface_get_material(surface)
			if current == null or not current is BaseMaterial3D or not current.resource_name in ["nordic_glass", "nordic_light_warm", "nordic_oak"]:
				continue
			if current.resource_name == "nordic_light_warm":
				battens(instance, surface, current as BaseMaterial3D)
				changed += 1
				continue
			if not _glass.has(current):
				if current.resource_name == "nordic_oak":
					# The furnished shells' oak floors, ceilings and soffits smoked darker (Juvet's dark rooms: the lamps'
					# pools and the view lead, not a pale floor and ceiling lit to every corner). The furniture's own
					# oak (TABLE "oak") stays as it was, pale against them.
					var smoked := (current as BaseMaterial3D).duplicate() as BaseMaterial3D
					smoked.albedo_color = (current as BaseMaterial3D).albedo_color * SMOKED_OAK
					_glass[current] = smoked
				else:
					_glass[current] = glazing((current as BaseMaterial3D).albedo_color)
			instance.set_surface_override_material(surface, _glass[current])
			changed += 1
	return changed

## Rooms lit as pools, not lightboxes (art_direction.md action 1, after Rob Hardy's tungsten on Ex Machina: many small
## bulbs rather than tubes, so the light seems to come from the frame): the shells' continuous warm slots in the
## ceilings were the brightest lines in every interior's squint. Each slot high in a room becomes a dark reveal with
## a row of small warm bulbs in it, one every BULB_PITCH metres (emissive only: the room's lamps and pendants are its
## real lights); a slot low down (the reveal under Builder's model plinth) keeps its glow. The bulbs are one merged
## mesh under the slot's MeshInstance3D, `Battens`.
const BULB_PITCH := 0.55
const BULB_RADIUS := 0.022
const BULB_ENERGY := 3.2
## A slot is a ceiling slot when it is this high over the shell's floor and at least this long.
const SLOT_HIGH := 1.5
const SLOT_LONG := 0.9

static func battens(instance: MeshInstance3D, surface: int, slot: BaseMaterial3D) -> void:
	var arrays := instance.mesh.surface_get_arrays(surface)
	var points: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	var index: PackedInt32Array = arrays[Mesh.ARRAY_INDEX]
	if index.is_empty():
		index = PackedInt32Array(range(points.size()))
	# The slots: the surface's triangles gathered into boxes that touch.
	var boxes: Array[AABB] = []
	for t in range(0, index.size() - 2, 3):
		var box := AABB(points[index[t]], Vector3.ZERO).expand(points[index[t + 1]]).expand(points[index[t + 2]])
		var merged := false
		for k in boxes.size():
			if boxes[k].grow(0.01).intersects(box.grow(0.01)):
				boxes[k] = boxes[k].merge(box)
				merged = true
				break
		if not merged:
			boxes.append(box)
	var again := true
	while again:
		again = false
		for a in boxes.size():
			for b in range(a + 1, boxes.size()):
				if boxes[a].grow(0.01).intersects(boxes[b].grow(0.01)):
					boxes[a] = boxes[a].merge(boxes[b])
					boxes.remove_at(b)
					again = true
					break
			if again:
				break
	var bulbs := SurfaceTool.new()
	bulbs.begin(Mesh.PRIMITIVE_TRIANGLES)
	var glow := SurfaceTool.new()
	glow.begin(Mesh.PRIMITIVE_TRIANGLES)
	var sphere := SphereMesh.new()
	sphere.radius = BULB_RADIUS
	sphere.height = BULB_RADIUS * 2.0
	sphere.radial_segments = 8
	sphere.rings = 4
	var count := 0
	var kept := 0
	for box in boxes:
		var long_x := box.size.x >= box.size.z
		var length := box.size.x if long_x else box.size.z
		if box.position.y < SLOT_HIGH or length < SLOT_LONG:
			# A low reveal keeps its glow: the same box, drawn in the slot's own warm light.
			var cube := BoxMesh.new()
			cube.size = box.size
			glow.append_from(cube, 0, Transform3D(Basis.IDENTITY, box.get_center()))
			kept += 1
			continue
		var n := maxi(2, int(floor(length / BULB_PITCH)))
		var step := length / n
		for k in n:
			var along := -length * 0.5 + step * (k + 0.5)
			var at := box.get_center() + (Vector3(along, 0, 0) if long_x else Vector3(0, 0, along))
			at.y = box.position.y - BULB_RADIUS * 0.6
			bulbs.append_from(sphere, 0, Transform3D(Basis.IDENTITY, at))
			count += 1
	instance.set_surface_override_material(surface, material("reveal"))
	var holder := MeshInstance3D.new()
	holder.name = "Battens"
	holder.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	holder.gi_mode = GeometryInstance3D.GI_MODE_DISABLED
	var mesh := ArrayMesh.new()
	if count > 0:
		bulbs.commit(mesh)
		mesh.surface_set_material(mesh.get_surface_count() - 1, material("bulb"))
	if kept > 0:
		glow.commit(mesh)
		var warm := slot.duplicate() as BaseMaterial3D
		warm.emission = NEUTRAL
		mesh.surface_set_material(mesh.get_surface_count() - 1, warm)
	if mesh.get_surface_count() == 0:
		holder.free()
		return
	holder.mesh = mesh
	instance.add_child(holder)

## The furnished rooms' glazing (shaders/nordic_glass.gdshader): the shell's glass colour at GLASS_ALPHA, reflecting
## by Fresnel, no direct highlight, and seen from outside glowing with the lit room (its `glow` the light's `rooms`
## "glass" share, scripts/nordic/light.gd).
const GLASS_SHADER := "res://shaders/nordic_glass.gdshader"

static func glazing(colour: Color) -> ShaderMaterial:
	var made := ShaderMaterial.new()
	made.resource_name = "nordic_glass"
	made.shader = load(GLASS_SHADER)
	made.set_shader_parameter("glass_color", Color(colour.r, colour.g, colour.b, GLASS_ALPHA))
	return made

## A shell's furnished glazing glows `gain` times the light's share seen from outside (the glass shader's `glow_gain`).
static func glass_gain(shell_root: Node3D, gain: float) -> void:
	if shell_root == null:
		return
	for node in shell_root.find_children("*", "MeshInstance3D", true, false):
		var instance := node as MeshInstance3D
		for surface in instance.get_surface_override_material_count():
			var made := instance.get_surface_override_material(surface) as ShaderMaterial
			if made != null and made.resource_name == "nordic_glass":
				made.set_shader_parameter("glow_gain", gain)

## A marker's transform in the interior's frame, or `fallback` when the shell is missing or lacks it.
static func marker(interior: Node3D, shell_root: Node3D, label: String, fallback := Transform3D.IDENTITY) -> Transform3D:
	if shell_root == null:
		return fallback
	var found := shell_root.find_child(label, true, false) as Node3D
	if found == null:
		return fallback
	return relative(found, interior)

## `node`'s transform in `frame`'s space, whether or not they are in the tree yet (walking up to a shared ancestor).
static func relative(node: Node3D, frame: Node3D) -> Transform3D:
	if node.is_inside_tree() and frame.is_inside_tree():
		return frame.global_transform.affine_inverse() * node.global_transform
	return _to_root(frame).affine_inverse() * _to_root(node)

static func _to_root(node: Node) -> Transform3D:
	var result := Transform3D.IDENTITY
	var walk: Node = node
	while walk != null:
		if walk is Node3D:
			result = (walk as Node3D).transform * result
		walk = walk.get_parent()
	return result

## The shell's `Lamp_*` markers, in order, as positions in the interior's frame; `fallback` without a shell.
static func lamp_points(interior: Node3D, shell_root: Node3D, fallback: Array) -> Array[Vector3]:
	var points: Array[Vector3] = []
	if shell_root != null:
		var index := 1
		while true:
			var found := shell_root.find_child("Lamp_%d" % index, true, false) as Node3D
			if found == null:
				break
			points.append(relative(found, interior).origin)
			index += 1
	if points.is_empty():
		for point: Vector3 in fallback:
			points.append(point)
	return points

## A downlight in a ceiling at `at` (neutral white unless `colour`): a cone of light (shadowed or not) that fades out
## with distance.
static func downlight(parent: Node3D, label: String, at: Vector3, energy: float, reach: float, angle := 65.0, shadows := false, colour := NEUTRAL) -> SpotLight3D:
	var light := SpotLight3D.new()
	light.name = label
	light.position = at
	light.rotation = Vector3(-PI / 2, 0, 0)
	light.light_color = colour
	light.light_energy = energy
	light.light_indirect_energy = LAMP_BOUNCE
	light.spot_range = reach
	light.spot_angle = angle
	light.spot_angle_attenuation = 1.3
	light.shadow_enabled = shadows
	light.shadow_bias = 0.04
	fade(light)
	room_light(light, "lamps" if colour != AMBER else "")
	parent.add_child(light)
	return light

## Marks a room's light with what kind of light it is (`kind`: "lamps", the rooms' own lamps and ceiling lights; "sky",
## the sky's light in through the glass), so scripts/nordic/light.gd scales it by the light's `rooms` share of that
## kind (warm rooms that glow brighter against dusk, a weaker sky through the glass then), from its `authored_energy`.
## What lights for a reason the server reported (AMBER) and the fire keep their own energy: "" marks nothing.
static func room_light(light: Light3D, kind: String) -> void:
	if kind == "":
		return
	light.set_meta("room", kind)
	light.set_meta("authored_energy", light.light_energy)

## Fades `light` out with distance (LIGHT_FADE), its shadow sooner (SHADOW_FADE).
static func fade(light: Light3D) -> void:
	light.distance_fade_enabled = true
	light.distance_fade_begin = LIGHT_FADE
	light.distance_fade_length = LIGHT_FADE_LENGTH
	light.distance_fade_shadow = SHADOW_FADE

## A pendant's light: its shade is opaque, so the light goes down in a wide cone (the ceiling above it stays dark,
## lit only by what the room bounces), warm unless `colour`, shadowed or not, fading out with distance.
static func pendant(parent: Node3D, label: String, at: Vector3, energy: float, reach: float, shadows := false, colour := WARM, angle := 62.0) -> SpotLight3D:
	var light := downlight(parent, label, at, energy, reach, angle, shadows, colour)
	light.spot_angle_attenuation = 2.0
	return light

## A warm light (shadowed or not) that fades out with distance.
static func lamp(parent: Node3D, label: String, at: Vector3, energy: float, reach: float, shadows := false, colour := WARM) -> OmniLight3D:
	var light := OmniLight3D.new()
	light.name = label
	light.position = at
	light.light_color = colour
	light.light_energy = energy
	light.light_indirect_energy = LAMP_BOUNCE
	light.omni_range = reach
	light.omni_attenuation = 1.0
	light.shadow_enabled = shadows
	light.shadow_bias = 0.04
	fade(light)
	room_light(light, "lamps" if colour != AMBER else "")
	parent.add_child(light)
	return light

## The overcast sky's light in through a glass wall: a wide, soft, cool cone from outside the glass at `at`, aimed at
## `toward`, never shadowed (the glass and its frames let it through), fading out with distance. Under global
## illumination (Ultra) the environment's ambient fill is not used, so the cool side of a room's light has to be a real
## light; in Fast it adds to the sky's ambient.
static func window_fill(parent: Node3D, label: String, at: Vector3, toward: Vector3, energy: float, reach: float, angle := 70.0) -> SpotLight3D:
	var light := SpotLight3D.new()
	light.name = label
	light.position = at
	light.basis = Basis.looking_at(toward - at, Vector3.UP)
	light.light_color = SKY
	light.light_energy = energy
	light.light_specular = 0.25
	light.spot_range = reach
	light.spot_angle = angle
	light.spot_angle_attenuation = 1.6
	light.spot_attenuation = 0.6
	light.shadow_enabled = false
	fade(light)
	room_light(light, "sky")
	parent.add_child(light)
	return light

## The building's own lights at its Lamp_ markers (scripts/nordic/buildings.gd's `InteriorLight_*`, hung by the bake
## beside the shell; they are what makes the windows glow from afar, where the room's own lights have faded out), set
## to `colour` and `energy` for this room: its soft fill. scripts/nordic/light.gd scales them by the light's `windows`
## share of their `authored_energy`, which this sets, keeping the share they have now.
## Window spill (LOOK_PLAYBOOK action 2): the room's light falling out through its glass onto the deck, the boardwalk
## and the rock before it, as in every reference. One warm spot per glazing bay (about SPILL_BAY metres of a glass
## wall), just inside the glass, aimed out and SPILL_DOWN degrees down; never shadowed (the glass and its frames would
## stop it), fading out with distance like the lamps outside (Materials.LAMP_FADE), with some specular so a wet deck
## shows the glint. scripts/nordic/light.gd sets its strength in each light (`rooms` "spill": faint by day, full at
## dusk). The glass walls are found from the shell's `nordic_glass` surfaces: their faces grouped by plane, each plane's
## run split into bays; which side is out is away from the footprint's centre (the shell's origin).
const SPILL_BAY := 3.0
const SPILL_DOWN := 52.0
const SPILL_ENERGY := 1.4
const SPILL_RANGE := 6.0
const SPILL_ANGLE := 44.0

static func window_spill(interior: Node3D, shell_root: Node3D) -> Array[SpotLight3D]:
	var made: Array[SpotLight3D] = []
	for plane: Dictionary in glass_planes(interior, shell_root):
		var width: float = plane["to"] - plane["from"]
		if width < 0.6:
			continue
		var bays := maxi(1, roundi(width / SPILL_BAY))
		var height := minf(plane["top"] - 0.15, plane["bottom"] + 2.6)
		var out: Vector3 = plane["normal"]
		var aim := (out * cos(deg_to_rad(SPILL_DOWN)) - Vector3.UP * sin(deg_to_rad(SPILL_DOWN))).normalized()
		for k in bays:
			var u: float = plane["from"] + width * (k + 0.5) / bays
			var at: Vector3 = plane["at"] + plane["along"] * u - out * 0.35
			at.y = height
			var light := SpotLight3D.new()
			light.name = "WindowSpill_%d" % (made.size() + 1)
			light.position = at
			light.basis = Basis.looking_at(aim, Vector3.UP if absf(aim.y) < 0.99 else Vector3.FORWARD)
			light.light_color = WARM
			light.light_energy = SPILL_ENERGY
			light.light_specular = 0.5
			light.light_indirect_energy = 0.0
			light.spot_range = SPILL_RANGE
			light.spot_angle = SPILL_ANGLE
			light.spot_angle_attenuation = 1.4
			light.spot_attenuation = 1.6
			light.shadow_enabled = false
			light.distance_fade_enabled = true
			light.distance_fade_begin = Materials.LAMP_FADE
			light.distance_fade_length = Materials.LAMP_FADE_LENGTH
			room_light(light, "spill")
			interior.add_child(light)
			made.append(light)
	return made

## The shell's glass walls in the interior's frame, from its `nordic_glass` faces grouped by plane: each
## {"normal": the unit outward normal (horizontal), "along": along the wall, "at": a point on it, "from", "to": its run
## along "along" from "at", "bottom", "top"}. Out is away from the footprint's centre (the shell's origin).
static func glass_planes(interior: Node3D, shell_root: Node3D) -> Array:
	var planes: Array = []
	if shell_root == null:
		return planes
	for node in shell_root.find_children("*", "MeshInstance3D", true, false):
		var instance := node as MeshInstance3D
		if instance.mesh == null:
			continue
		var frame := relative(instance, interior)
		for surface in instance.mesh.get_surface_count():
			var material := instance.mesh.surface_get_material(surface)
			if material == null or material.resource_name != "nordic_glass":
				continue
			var arrays := instance.mesh.surface_get_arrays(surface)
			var points: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
			var index: PackedInt32Array = arrays[Mesh.ARRAY_INDEX]
			if index.is_empty():
				index = PackedInt32Array(range(points.size()))
			for t in range(0, index.size() - 2, 3):
				var a := frame * points[index[t]]
				var b := frame * points[index[t + 1]]
				var c := frame * points[index[t + 2]]
				var normal := (b - a).cross(c - a)
				normal.y = 0.0
				if normal.length() < 1e-4:
					continue
				normal = normal.normalized()
				var centre := (a + b + c) / 3.0
				# Out is away from the footprint's centre (the shell's origin, in the interior's frame).
				var origin := relative(shell_root, interior).origin
				if normal.dot(Vector3(centre.x - origin.x, 0.0, centre.z - origin.z)) < 0.0:
					normal = -normal
				var along := Vector3(-normal.z, 0.0, normal.x)
				var found := false
				for plane: Dictionary in planes:
					if plane["normal"].dot(normal) > 0.98 and absf((centre - plane["at"]).dot(plane["normal"])) < 0.3:
						for p in [a, b, c]:
							plane["from"] = minf(plane["from"], (p - plane["at"]).dot(plane["along"]))
							plane["to"] = maxf(plane["to"], (p - plane["at"]).dot(plane["along"]))
							plane["bottom"] = minf(plane["bottom"], p.y)
							plane["top"] = maxf(plane["top"], p.y)
						found = true
						break
				if not found:
					var plane := {"normal": normal, "along": along, "at": centre, "from": INF, "to": -INF,
						"bottom": INF, "top": -INF}
					for p in [a, b, c]:
						plane["from"] = minf(plane["from"], (p - centre).dot(along))
						plane["to"] = maxf(plane["to"], (p - centre).dot(along))
						plane["bottom"] = minf(plane["bottom"], p.y)
						plane["top"] = maxf(plane["top"], p.y)
					planes.append(plane)
	return planes

## Daylight through the glass (docs/research/light_atmosphere.md action 10): the overcast sky's light in through each
## glass plane as an area light the size of the plane, just inside the glass and facing into the room, cool (the sky's
## colour), never shadowed (the glass and its frames let it through) and with no penumbra search (`light_size` 0: PCSS
## made the rooms grain). A real key light by the glass with falloff across the room, where the window_fill() spots
## printed a cone. Scaled by the light's `rooms` "window" share (full by day, none at dusk) and drawn only while its
## room can be on screen (interiors/exposure_zone.gd gates them: an area light costs every object in view).
const WINDOW_BAY := 3.2
const WINDOW_ENERGY := 2.0
## The daylight's colour inside: the overcast's cool white, less blue than the sky itself (SKY), which turned the rooms blue.
const DAYLIGHT := Color(0.9, 0.93, 0.98)
const WINDOW_RANGE := 9.0
## One area light per glass plane rather than per WINDOW_BAY (see window_lights()); false for the A/B against one per bay.
static var merge_bays := true

static func window_lights(interior: Node3D, shell_root: Node3D, energy := WINDOW_ENERGY, reach := WINDOW_RANGE) -> Array[Light3D]:
	var made: Array[Light3D] = []
	if not ClassDB.class_exists("AreaLight3D"):
		return made
	for plane: Dictionary in glass_planes(interior, shell_root):
		var width: float = plane["to"] - plane["from"]
		var height: float = plane["top"] - plane["bottom"]
		if width < 0.6 or height < 1.0:
			continue
		var bays := maxi(1, roundi(width / WINDOW_BAY))
		var out: Vector3 = plane["normal"]
		# One light the width of the whole plane (DECISIONS 124), where there was one per bay: Godot spreads an area
		# light's energy over its area, so `bays` times the energy gives the same light from the same glass, and every
		# pixel in the room evaluates one light where it evaluated up to eight (1 to 2 ms at 2560 by 1440 in the views of
		# the lodge). Only the range's fade differs: it is taken from the nearest point of the light, so the far ends of a
		# long plane now fade as its nearest part does, a little brighter (a mean of under one level of 255 over the
		# lodge's views, the ceiling by the glass the most). merge_bays false lays one per bay as before (the A/B).
		var lights := 1 if merge_bays else bays
		for k in lights:
			var u: float = plane["from"] + width * (k + 0.5) / lights
			var at: Vector3 = plane["at"] + plane["along"] * u - out * 0.12
			at.y = (plane["top"] + plane["bottom"]) * 0.5
			var light: Light3D = ClassDB.instantiate("AreaLight3D")
			light.name = "WindowLight_%d" % (made.size() + 1)
			light.position = at
			# It shines along its -Z: into the room.
			light.basis = Basis.looking_at(-out, Vector3.UP)
			light.light_color = DAYLIGHT
			light.light_energy = energy * bays / lights
			light.light_specular = 0.3
			light.light_indirect_energy = 0.0
			light.set("light_size", 0.0)
			light.set("area_size", Vector2(width / lights, height))
			light.set("area_range", reach)
			light.shadow_enabled = false
			# Into the room only: the outdoors (moved onto its own layer by scripts/nordic/budget.gd) is behind it, where
			# it gives no light but would still be evaluated on every pixel in its reach (DECISIONS 174).
			light.light_cull_mask = Budget.INDOOR_MASK
			fade(light)
			room_light(light, "window")
			interior.add_child(light)
			made.append(light)
	return made

const BUILDING_LIGHT_DROP := 1.6

static func building_lights(interior: Node3D, energy: float, colour := NEUTRAL, reach := -1.0) -> Array[OmniLight3D]:
	var found: Array[OmniLight3D] = []
	var parent := interior.get_parent()
	if parent == null:
		return found
	for child in parent.get_children():
		if not (child is OmniLight3D and String(child.name).begins_with("InteriorLight")):
			continue
		var light := child as OmniLight3D
		var authored := float(light.get_meta("authored_energy", light.light_energy))
		var share := light.light_energy / authored if authored > 0.0 else 1.0
		light.set_meta("authored_energy", energy)
		light.light_energy = energy * share
		light.light_color = colour
		if reach > 0.0:
			light.omni_range = reach
		if not light.has_meta("lowered"):
			# Hung at the shell's Lamp_ markers just under the ceiling, it printed a hot spot on the ceiling over every
			# lamp: lower, its light falls on the room and its furniture (a pool seen through the glass) and the
			# ceiling takes only what reaches it.
			light.position.y -= BUILDING_LIGHT_DROP
			light.set_meta("lowered", true)
		found.append(light)
	return found

## Reflections for a room (`box`, in the interior's frame): a box-projected probe captured once, so its floor, glass
## and brass reflect the room and its lights rather than the open sky (Fast has no screen-space reflections; in Ultra
## they lie over it). The sky through the glass stays in it. Without global illumination it also gives the room its
## indoor ambient (INDOOR_AMBIENT; scripts/nordic/interiors/indoor_ambient.gd switches that with the quality).
static func reflections(parent: Node3D, box: AABB, capture := Vector3.INF) -> ReflectionProbe:
	var probe := ReflectionProbe.new()
	probe.name = "Reflections"
	var centre := box.get_center()
	# The box is centred on the probe; it captures from `capture` (the box's centre unless given).
	probe.position = centre
	probe.size = box.size
	if capture != Vector3.INF:
		probe.origin_offset = capture - centre
	probe.box_projection = true
	probe.interior = false
	probe.enable_shadows = true
	probe.update_mode = ReflectionProbe.UPDATE_ONCE
	probe.ambient_mode = ReflectionProbe.AMBIENT_COLOR
	probe.ambient_color = INDOOR_AMBIENT
	probe.ambient_color_energy = INDOOR_AMBIENT_ENERGY
	# Its ambient is the sky's light inside plus the lamps' light bounced off the room (LAMP_FILL), each scaled by the
	# light's `rooms` share of its kind (scripts/nordic/light.gd), so a lit room's shade is warm, not the sky's blue.
	probe.set_meta("room", "ambient")
	probe.set_meta("sky", INDOOR_AMBIENT * INDOOR_AMBIENT_ENERGY)
	probe.set_meta("lamps", LAMP_FILL * LAMP_FILL_ENERGY)
	probe.blend_distance = 0.4
	probe.max_distance = maxf(box.size.x, box.size.z) + 20.0
	parent.add_child(probe)
	bounce(parent, box)
	# Its ambient only where there is no global illumination (scripts/nordic/interiors/indoor_ambient.gd).
	var keeper := parent.get_node_or_null("IndoorAmbient")
	if keeper == null:
		keeper = load(INDOOR_AMBIENT_SCRIPT).new()
		keeper.name = "IndoorAmbient"
		parent.add_child(keeper)
	keeper.probes.append(probe)
	return probe

## Interior bounce (LOOK_PLAYBOOK action 24): the lamps' light thrown back up off the lit floor and furniture, which
## nothing else renders without global illumination, as a few warm, wide spots lying on the floor down the room's
## length (one every BOUNCE_STEP metres) and aimed straight up: they lift the ceiling and the upper walls and leave the
## walls' feet in their shade, so a room has the vertical gradient of a room lit from below by its own floor. Never
## shadowed, no highlight, scaled with the lamps by the light's `rooms` share, faded with distance like them. Cheaper
## than a VoxelGI per room (no bake at load, nothing per frame but a few unshadowed lights), and no leaks through walls.
const BOUNCE_STEP := 8.0
const BOUNCE_ENERGY := 0.04
const BOUNCE_ANGLE := 78.0
const BOUNCE := Color(1.0, 0.8, 0.6)

static func bounce(parent: Node3D, box: AABB) -> Array[SpotLight3D]:
	var made: Array[SpotLight3D] = []
	var long_x := box.size.x >= box.size.z
	var length := box.size.x if long_x else box.size.z
	var count := maxi(1, roundi(length / BOUNCE_STEP))
	var centre := box.get_center()
	for k in count:
		var along := (k + 0.5) / count * length - length * 0.5
		var light := SpotLight3D.new()
		light.name = "Bounce_%d" % (k + 1)
		light.position = Vector3(centre.x + (along if long_x else 0.0), box.position.y + 0.05, centre.z + (0.0 if long_x else along))
		light.rotation = Vector3(PI / 2, 0, 0)
		light.light_color = BOUNCE
		light.light_energy = BOUNCE_ENERGY
		light.light_specular = 0.0
		light.light_indirect_energy = 0.0
		light.spot_range = maxf(box.size.y + 0.5 * minf(box.size.x, box.size.z), 4.0) * 1.3
		light.spot_angle = BOUNCE_ANGLE
		light.spot_angle_attenuation = 0.6
		light.spot_attenuation = 0.4
		light.shadow_enabled = false
		fade(light)
		room_light(light, "lamps")
		parent.add_child(light)
		made.append(light)
	return made

## Places a Blender prop (assets/nordic/props/) in an InteriorMesh at `at`, turned `yaw` about Y (a prop faces -Z;
## yaw_towards() turns it to face a point), and, when `solid` and the prop has a collider, adds its box to `boxes`
## (for colliders()). Returns false when the prop's file is missing.
static func place_prop(m: RefCounted, boxes: Array, prop: String, at: Vector3, yaw := 0.0, solid := true) -> bool:
	var xform := Transform3D(Basis(Vector3.UP, yaw), at)
	if not m.prop(prop, xform):
		return false
	if solid:
		var faces: PackedVector3Array = Props.parts(prop)["faces"]
		if not faces.is_empty():
			var box := AABB(faces[0], Vector3.ZERO)
			for point in faces:
				box = box.expand(point)
			boxes.append([xform * box.get_center(), box.size, yaw])
	return true

## The yaw that turns a prop (facing -Z) at `from` to face `to`.
static func yaw_towards(from: Vector3, to: Vector3) -> float:
	var d := to - from
	return atan2(-d.x, -d.z)

## A warm light at each lamp, candle or lantern placed among an InteriorMesh's props (their Marker_Light), named
## PropLight_<n>; `energy` and `reach` by prop (a floor lamp brighter than a candle). Never shadowed; they fade out with
## distance like every interior light.
const PROP_LIGHTS := {"floor_lamp": [1.1, 4.5, WARM], "table_lamp": [0.75, 3.2, WARM], "brass_lamp": [0.8, 3.0, WARM],
	"desk_lamp": [0.8, 2.6, WARM],
	"candles": [0.3, 2.4, Color(1.0, 0.62, 0.32)], "candelabra": [0.4, 2.8, Color(1.0, 0.62, 0.32)],
	"deck_lantern": [0.25, 2.5, Color(1.0, 0.7, 0.42)],
	# The council hall's studies (DECISIONS 195): a clay oil lamp, a kerosene lamp, a tin candle lantern.
	"oil_lamp": [0.22, 2.0, Color(1.0, 0.62, 0.32)], "kerosene_lamp": [0.7, 3.0, WARM], "tin_lantern": [0.35, 2.6, Color(1.0, 0.7, 0.42)],
	# The club round the studies (round three): a banker's lamp, a pool on its shelf under the green shade.
	"bankers_lamp": [0.5, 2.4, WARM]}

static func prop_lights(parent: Node3D, m: RefCounted) -> Array[OmniLight3D]:
	var made: Array[OmniLight3D] = []
	for index in m.lights.size():
		var spec: Array = PROP_LIGHTS.get(m.light_props[index], [0.4, 3.0, WARM])
		made.append(lamp(parent, "PropLight_%d" % (index + 1), (m.lights[index] as Transform3D).origin, spec[0], spec[1], false, spec[2]))
	return made

## Static colliders for furniture, as boxes [centre, size, yaw] in the interior's frame, under one body.
static func colliders(parent: Node3D, boxes: Array) -> StaticBody3D:
	var body := StaticBody3D.new()
	body.name = "FurnitureCollision"
	parent.add_child(body)
	for entry: Array in boxes:
		var shape := CollisionShape3D.new()
		var cube := BoxShape3D.new()
		cube.size = entry[1]
		shape.shape = cube
		shape.position = entry[0]
		shape.rotation.y = entry[2] if entry.size() > 2 else 0.0
		body.add_child(shape)
	return body

## An engraved label: dark ink on a surface, lit by the room (never a glowing sign).
static func engraving(parent: Node3D, text: String, at: Vector3, yaw: float, size := 0.0025, colour := Color(0.12, 0.1, 0.08)) -> Label3D:
	var label := Label3D.new()
	label.text = text
	label.position = at
	label.rotation.y = yaw
	label.pixel_size = size
	label.font_size = 48
	label.outline_size = 0
	label.modulate = colour
	label.shaded = true
	label.double_sided = false
	label.alpha_cut = Label3D.ALPHA_CUT_OPAQUE_PREPASS
	label.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
	parent.add_child(label)
	return label
