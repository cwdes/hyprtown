extends SceneTree
## Bakes the far forest's impostors (DECISIONS 120; shaders/nordic_impostor.gdshader): every tree of the Nordic flora
## (scripts/nordic/flora.gd TREES) drawn from FRAMES x FRAMES directions over the sky's half (a hemi-octahedral grid),
## each frame orthographic, with the forest's own materials (scripts/nordic/forest.gd) in their capture modes: the
## surfaces' own colour, their normals in the model's space, and white (the frame's coverage). The colour and normals
## come out of the anti-aliasing multiplied by the coverage and are divided by it again, then spread into the empty
## pixels so their mipmaps don't darken the edges. Writes assets/nordic/flora/impostors/<variant>_albedo.png
## (FRAMES x FRAMES frames of SIZE pixels, SMALL for the small trees), _normal.png (at half that) and impostors.json
## (each sphere's middle and diameter). Rerun it after rebuilding the flora (tools/blender/flora/build.sh), then
## tools/import_assets.sh.
## Needs a real window (it renders):
##
##   godot --path . --script tools/bake_impostors.gd [-- --only=pine_old_a,birch_a]
const Flora = preload("res://scripts/nordic/flora.gd")
const Forest = preload("res://scripts/nordic/forest.gd")

const FRAMES := 8
## A frame's pixels in the atlas; rendered at twice that and shrunk.
const SIZE := 256
const SMALL := 128
## The small trees' atlases are half the size (their frames 128 pixels): they are never large far off.
const SMALL_TREES := ["pine_young", "pine_bent", "pine_mound", "spruce_small", "snag"]
const OUT := "res://assets/nordic/flora/impostors/"

func _init() -> void:
	run.call_deferred()

func run() -> void:
	DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
	var only := PackedStringArray()
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--only="):
			only = arg.trim_prefix("--only=").split(",", false)
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(OUT))
	var meta_path := OUT + "impostors.json"
	var meta := {}
	if FileAccess.file_exists(meta_path):
		meta = JSON.parse_string(FileAccess.get_file_as_string(meta_path))
	var viewport := SubViewport.new()
	viewport.size = Vector2i(SIZE * 2, SIZE * 2)
	viewport.msaa_3d = Viewport.MSAA_4X
	viewport.own_world_3d = true
	viewport.render_target_update_mode = SubViewport.UPDATE_DISABLED
	root.add_child(viewport)
	var air := Environment.new()
	air.background_mode = Environment.BG_COLOR
	air.background_color = Color.BLACK
	air.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	air.ambient_light_color = Color.BLACK
	air.ambient_light_energy = 0.0
	air.reflected_light_source = Environment.REFLECTION_SOURCE_DISABLED
	air.tonemap_mode = Environment.TONE_MAPPER_LINEAR
	air.tonemap_exposure = 1.0
	var sky := WorldEnvironment.new()
	sky.environment = air
	viewport.add_child(sky)
	var camera := Camera3D.new()
	# The project interpolates moving nodes between physics ticks: the camera jumps from frame to frame.
	camera.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	camera.projection = Camera3D.PROJECTION_ORTHOGONAL
	viewport.add_child(camera)
	camera.current = true
	var holder := MeshInstance3D.new()
	holder.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	viewport.add_child(holder)
	for variant: String in Flora.TREES:
		if not only.is_empty() and not only.has(variant):
			continue
		var started := Time.get_ticks_msec()
		var mesh: Mesh = Forest.levels_of(variant, false)[0]
		var sphere := _sphere(mesh)
		var centre: Vector3 = sphere[0]
		var radius: float = sphere[1]
		holder.mesh = mesh
		var materials: Array[ShaderMaterial] = []
		for surface in mesh.get_surface_count():
			var material := mesh.surface_get_material(surface) as ShaderMaterial
			if material and not materials.has(material):
				materials.append(material)
				for key in ["limb_sway", "sway", "trunk_sway"]:
					material.set_shader_parameter(key, 0.0)
				material.set_shader_parameter("lod_begin", 0.0)
				material.set_shader_parameter("lod_end", 1.0e6)
		camera.size = radius * 2.0
		camera.near = 0.05
		camera.far = radius * 4.0 + 10.0
		var frame := SMALL if SMALL_TREES.has(variant) else SIZE
		var pictures := {}
		for mode in [1, 2, 3]:
			pictures[mode] = Image.create_empty(frame * FRAMES, frame * FRAMES, false, Image.FORMAT_RGBA8)
		for j in FRAMES:
			for i in FRAMES:
				var d := hemi_decode(Vector2(i, j) / float(FRAMES - 1))
				camera.position = centre + d * (radius * 2.0 + 2.0)
				camera.look_at(centre, Vector3(0, 0, -1) if absf(d.y) > 0.999 else Vector3.UP)
				camera.force_update_transform()
				for mode in [1, 2, 3]:
					for material in materials:
						material.set_shader_parameter("capture", mode)
					# One drawing of the viewport with the camera and the mode as they now are.
					viewport.render_target_update_mode = SubViewport.UPDATE_ONCE
					for wait in 3:
						await RenderingServer.frame_post_draw
					var picture := viewport.get_texture().get_image()
					picture.convert(Image.FORMAT_RGBA8)
					picture.resize(frame, frame, Image.INTERPOLATE_CUBIC)
					(pictures[mode] as Image).blit_rect(picture, Rect2i(0, 0, frame, frame), Vector2i(i * frame, j * frame))
		for material in materials:
			material.set_shader_parameter("capture", 0)
		var albedo: Image = pictures[1]
		var normal: Image = pictures[2]
		_unmultiply(albedo, normal, pictures[3])
		albedo.save_png(ProjectSettings.globalize_path(OUT + variant + "_albedo.png"))
		# The normals at half the size, without alpha: a far crown's light needs no finer (and the files stay small).
		normal.resize(normal.get_width() / 2, normal.get_height() / 2, Image.INTERPOLATE_BILINEAR)
		normal.convert(Image.FORMAT_RGB8)
		normal.save_png(ProjectSettings.globalize_path(OUT + variant + "_normal.png"))
		meta[variant] = {"centre": [snappedf(centre.x, 0.001), snappedf(centre.y, 0.001), snappedf(centre.z, 0.001)],
			"diameter": snappedf(radius * 2.0, 0.001), "frames": FRAMES, "size": frame * FRAMES}
		print("IMPOSTOR %s: %d frames of %d px, sphere %.2f m at %s (%d ms)" % [variant, FRAMES * FRAMES, frame, radius * 2.0,
			centre, Time.get_ticks_msec() - started])
	var file := FileAccess.open(meta_path, FileAccess.WRITE)
	file.store_string(JSON.stringify(meta, " ", true) + "\n")
	file.close()
	print("IMPOSTORS DONE")
	quit(0)

## The model's sphere: its bounding box's middle and the farthest vertex from it, with room for a card's turn.
static func _sphere(mesh: Mesh) -> Array:
	var box := mesh.get_aabb()
	var centre := box.get_center()
	var reach := 0.0
	for surface in mesh.get_surface_count():
		var arrays := mesh.surface_get_arrays(surface)
		for v: Vector3 in arrays[Mesh.ARRAY_VERTEX]:
			reach = maxf(reach, v.distance_to(centre))
	return [centre, reach + 0.3]

## The hemi-octahedral grid's direction at `g` (0..1 across it): its middle straight up, its edge the horizon.
static func hemi_decode(g: Vector2) -> Vector3:
	var p := g * 2.0 - Vector2.ONE
	var q := Vector2(p.x + p.y, p.x - p.y) * 0.5
	return Vector3(q.x, 1.0 - absf(q.x) - absf(q.y), q.y).normalized()

## The anti-aliasing left colour and normal multiplied by the coverage (white on black): divides it out (in linear
## light), keeps the coverage as the colour's alpha, and spreads the edge colours into the empty pixels.
static func _unmultiply(albedo: Image, normal: Image, mask: Image) -> void:
	var w := albedo.get_width()
	var h := albedo.get_height()
	for y in h:
		for x in w:
			var c := mask.get_pixel(x, y).srgb_to_linear().r
			if c < 0.004:
				albedo.set_pixel(x, y, Color(0, 0, 0, 0))
				normal.set_pixel(x, y, Color(0.5, 0.5, 0.5, 0))
				continue
			var a := albedo.get_pixel(x, y).srgb_to_linear()
			var n := normal.get_pixel(x, y).srgb_to_linear()
			var k := 1.0 / c
			var col := Color(minf(a.r * k, 1.0), minf(a.g * k, 1.0), minf(a.b * k, 1.0)).linear_to_srgb()
			col.a = minf(c, 1.0)
			albedo.set_pixel(x, y, col)
			# The normal picture holds the 0..1 normal itself (the shader made it linear for the sRGB encoding).
			var nn := Color(minf(n.r * k, 1.0), minf(n.g * k, 1.0), minf(n.b * k, 1.0)).linear_to_srgb()
			nn.a = col.a
			normal.set_pixel(x, y, nn)
	albedo.fix_alpha_edges()
	normal.fix_alpha_edges()
