extends RefCounted
## The Nordic world's cast (assets/nordic/characters, built in Blender by tools/blender/characters): ceramic androids
## with one glowing seam, which scripts/contractor.gd wears.
##
## Each body is a glTF skinned to the mannequin's own skeleton (same 53 bones, names and local axes), bound in the
## game's stance, so the mannequin's clips play on it unchanged. Its limbs are its own length: a body whose legs are
## k times the mannequin's plays the clips with Skeleton3D.motion_scale = k, and its feet stay on the floor.
## The files are read with GLTFDocument (the folder has a .gdignore), so they need no editor import step.

const DIR := "res://assets/nordic/characters/"
## Which body each style wears. Created contractors (style "") wear the plain figure (townsfolk.glb) in their own colour.
const STYLES := {"mantle": "genesis", "tools": "builder", "satchel": "correspondent", "": "townsfolk"}
## Bodies of their own for the seed's later agents and for the owner, by contractor id (the seed's ids never change;
## the owner may rename them): the Analyst (`lab`) in its waistcoat and spectacles, and your own body (`you`,
## scripts/seating/seating.gd) in a knit. Each falls back to the plain figure while its model is missing.
const BY_ID := {"lab": "analyst", "you": "owner"}
## The council's figures (DECISIONS 195; tools/blender/characters/era_attire.py): a body of its own per member, by the
## member's id (scripts/council_residents.gd builds them as "council.<id>"); the lenses in modern dress, never a
## likeness. A member without one wears the plain figure with scripts/characters/council_figures.gd's pieces.
const COUNCIL := ["plato", "aristotle", "nietzsche", "grant", "rockefeller", "contrarian", "deployer", "toolmaker"]
## The heights the owner chose (metres to the top of the figure), the test's reference.
const HEIGHTS := {"genesis": 2.2, "builder": 1.8, "correspondent": 1.75, "townsfolk": 1.7,
	"analyst": 1.76, "owner": 1.7,
	# Grant's and Rockefeller's to the tops of their hats (the figure's top, as the Mailman's is his hood's).
	"plato": 1.8, "aristotle": 1.72, "nietzsche": 1.73, "grant": 1.83, "rockefeller": 1.91, "contrarian": 1.8,
	"deployer": 1.78, "toolmaker": 1.82}
## The material whose colour is the agent's: the head's seam.
const SEAM := "Seam"
## The glazed shell, which gets a clear coat at load.
const CERAMIC := "Ceramic"
## The agent's colour on its clothes, in the top third of the figure, the cloth below dark (DECISIONS 264, after 262's
## trims): Genesis' yoke across the shoulders with its facings and collar, the Mason's apron bib, straps and the shield
## where they cross on the back, the Mailman's hood and shoulder cape, the Analyst's waistcoat, your own knitted yoke
## and collar. Cut in Blender from the garment's own cloth, so undyed it is that cloth.
const ACCENT := "Accent"
## How the agent's colour shows (DECISIONS 262; the three side by side in docs/screenshots/look/accents/):
##   "seam"  the head's seam alone: a centimetre wide, in a saturated colour at a low glow, so AgX keeps its hue
##   "trim"  that, and the trim dyed the agent's colour (matte cloth, lit by the world)
##   "lit"   that, and the trim dyed and glowing faintly with the colour, so it holds at dusk
const ACCENT_LOOKS := ["seam", "trim", "lit"]
const ACCENT_LOOK := "lit"
## The look the bodies wear: ACCENT_LOOK, unless a review render picks another (tools/previews/accents.gd).
static var accent_look := ACCENT_LOOK
## The seam's glow at full strength (the glTF says 5, which AgX burned to a white hairline; at 1.6 the pale colours,
## gold, amber, glacier blue, still did).
const SEAM_ENERGY := 1.0
## How far the seam's colour is pushed toward its pure hue (0 none, 1 fully saturated), at full value: a light's colour.
const SEAM_VIVID := 0.6
## The seam's soft glow on the glaze round it (the `SeamGlow` film, drawn additive): its strength beside the groove,
## fading out over a centimetre or so; 0 for none. A bloom of the seam's own, not the scene's.
const SEAM_GLOW := "SeamGlow"
const SEAM_HALO := 0.6
const GLOW_SHADER := preload("res://shaders/nordic_seam_glow.gdshader")
## How strongly "lit" cloth glows at full strength, in its own dyed colour: enough to hold the colour at dusk, little
## enough that a shoulder's worth of it still reads as dyed cloth, not a lamp. (262's narrow trims glowed in the seam's
## saturated light at 0.2; over a yoke that light outshone the dye, every agent a toy's bright hue whatever its dye.)
const TRIM_GLOW := 0.35

static var _templates := {}

static func kind_for(style: String, contractor_id: String = "") -> String:
	if BY_ID.has(contractor_id) and exists(BY_ID[contractor_id]):
		return BY_ID[contractor_id]
	if contractor_id.begins_with("council."):
		var member := contractor_id.trim_prefix("council.")
		if member in COUNCIL and exists(member):
			return member
	return STYLES.get(style, "townsfolk")

static func exists(kind: String) -> bool:
	return FileAccess.file_exists(DIR + kind + ".glb")

## A fresh copy of a body: Node3D "<kind>" > Rig > Skeleton3D > Body (MeshInstance3D).
## Meshes, skins and materials are shared by every copy.
static func instance(kind: String) -> Node3D:
	if not _templates.has(kind):
		var document := GLTFDocument.new()
		var state := GLTFState.new()
		# Textures stay in memory: the default (extract) wrote each body's images as PNGs beside its .glb, into the checkout.
		state.handle_binary_image_mode = GLTFState.HANDLE_BINARY_IMAGE_MODE_EMBED_AS_UNCOMPRESSED
		var error := document.append_from_file(DIR + kind + ".glb", state)
		if error != OK:
			push_warning("Nordic body %s did not load (%s): run tools/blender/characters/build.sh." % [kind, error_string(error)])
			return null
		var root := document.generate_scene(state) as Node3D
		root.name = kind
		for mesh_instance in root.find_children("*", "MeshInstance3D", true, false):
			_finish_materials((mesh_instance as MeshInstance3D).mesh)
		_templates[kind] = root
	return (_templates[kind] as Node3D).duplicate()

## What the importer leaves to do: the vertex colours carry baked occlusion, which shades every surface except the
## lights (a seam stays as bright in its groove as on the crown); textures loaded at runtime get their mipmaps.
static func _finish_materials(mesh: Mesh) -> void:
	for surface in mesh.get_surface_count():
		var material := mesh.surface_get_material(surface) as BaseMaterial3D
		if material == null:
			continue
		material.vertex_color_use_as_albedo = material.resource_name not in [SEAM, SEAM_GLOW]
		if material.resource_name == CERAMIC:
			# A satin glaze, not a gloss: a thin, soft clear coat over the shell (glTF carries no clearcoat here).
			material.clearcoat_enabled = true
			material.clearcoat = 0.1
			material.clearcoat_roughness = 0.6
		for slot in [BaseMaterial3D.TEXTURE_ALBEDO, BaseMaterial3D.TEXTURE_NORMAL, BaseMaterial3D.TEXTURE_ROUGHNESS]:
			var texture := material.get_texture(slot) as ImageTexture
			if texture != null and not texture.get_image().has_mipmaps():
				var image := texture.get_image()
				image.generate_mipmaps()
				texture.set_image(image)

## The clips' motion scale for a body: how much longer its legs are than the mannequin's, read from where its
## skeleton puts the hips against where the stance clip does.
static func motion_scale(skeleton: Skeleton3D, stance_clip: Animation) -> float:
	var hips := skeleton.find_bone("DEF-hips")
	var track := stance_clip.find_track(NodePath("Rig/Skeleton3D:DEF-hips"), Animation.TYPE_POSITION_3D)
	if hips < 0 or track < 0:
		return 1.0
	var clip_hips := stance_clip.position_track_interpolate(track, 0.0)
	return skeleton.get_bone_rest(hips).origin.length() / maxf(clip_hips.length(), 0.001)

## The surfaces of a body's mesh whose material is called `material_name`.
static func surfaces(mesh_instance: MeshInstance3D, material_name: String) -> Array[int]:
	var found: Array[int] = []
	if mesh_instance == null or mesh_instance.mesh == null:
		return found
	for surface in mesh_instance.mesh.get_surface_count():
		var material := mesh_instance.mesh.surface_get_material(surface)
		if material != null and material.resource_name == material_name:
			found.append(surface)
	return found

## The lights' materials (a seam, the trim) by what they were asked for, shared between bodies.
static var _seams := {}

## The head's seam in a colour at a brightness (1 = full): a saturated light at a low glow, so the tonemapper keeps its
## hue (DECISIONS 262). Shared between bodies that ask alike.
static func seam_light(base: BaseMaterial3D, colour: Color, level: float) -> Material:
	var step := snappedf(clampf(level, 0.0, 1.0), 0.05)
	var key := "seam|%d|%s|%.2f" % [base.get_instance_id(), colour.to_html(), step]
	if not _seams.has(key):
		var lit := base.duplicate() as BaseMaterial3D
		var light := vivid(colour)
		# Unlit, the seam is a dark line with an ember of its colour left in it.
		lit.albedo_color = Color(0.06, 0.06, 0.065).lerp(light, maxf(step, 0.15))
		lit.emission_enabled = true
		lit.emission = light
		lit.emission_energy_multiplier = SEAM_ENERGY * maxf(step, 0.03)
		_seams[key] = lit
	return _seams[key]

## The seam's glow film (SEAM_GLOW) for a colour at a brightness: light added over the glaze, fading from the groove out
## across the film (shaders/nordic_seam_glow.gdshader), so it never darkens or hides the glaze under it. Null (the film
## stays clear, as the glTF has it) with SEAM_HALO 0.
static func seam_film(colour: Color, level: float) -> Material:
	if SEAM_HALO <= 0.0:
		return null
	var step := snappedf(clampf(level, 0.0, 1.0), 0.05)
	var key := "film|%s|%.2f" % [colour.to_html(), step]
	if not _seams.has(key):
		var film := ShaderMaterial.new()
		film.resource_name = SEAM_GLOW
		film.shader = GLOW_SHADER
		film.set_shader_parameter("light", vivid(colour))
		film.set_shader_parameter("energy", SEAM_HALO * SEAM_ENERGY * step)
		_seams[key] = film
	return _seams[key]

## A colour as a light: its hue pushed toward full saturation (SEAM_VIVID), at full value.
static func vivid(colour: Color) -> Color:
	return Color.from_hsv(colour.h, lerpf(colour.s, 1.0, SEAM_VIVID), 1.0)

## The agent's cloth (ACCENT) for the look in use: null (the garment's own cloth) for "seam"; else the cloth dyed the
## agent's colour itself (its record's accent, which the interface shows too; DECISIONS 264), glowing faintly with it
## for "lit" (dimmed with the seam by `level`). Shared between bodies that ask alike.
static func accent_cloth(base: BaseMaterial3D, colour: Color, level: float) -> Material:
	if accent_look == "seam":
		return null
	var glows := accent_look == "lit"
	var step := snappedf(clampf(level, 0.0, 1.0), 0.05) if glows else 1.0
	var key := "trim|%d|%s|%.2f|%s" % [base.get_instance_id(), colour.to_html(), step, glows]
	if not _seams.has(key):
		var dyed := base.duplicate() as BaseMaterial3D
		# The weave's colour map carries the garment's own colour; the normal map keeps the weave.
		dyed.albedo_texture = null
		dyed.albedo_color = Color(colour, 1.0)
		if glows:
			dyed.emission_enabled = true
			dyed.emission = Color(colour, 1.0)
			dyed.emission_energy_multiplier = TRIM_GLOW * step
		_seams[key] = dyed
	return _seams[key]

static func release() -> void:
	for kind in _templates:
		(_templates[kind] as Node).free()
	_templates.clear()
	_seams.clear()
