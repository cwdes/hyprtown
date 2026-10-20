extends Node
## Runtime: where the rain reaches the decks, and where people wear them (LOOK_PLAYBOOK action 4, DECISIONS 96). Once
## the world is built (scripts/world.gd, after the forest), whatever can shelter a deck (the buildings and their roofs,
## the props, the grant pieces, the cliff's stair) is drawn once from straight above into a height map: each pixel the
## height of the highest surface there (shaders/nordic_rain_depth.gdshader reads the depth buffer). A wet surface
## (shaders/nordic_wet.gdshader) lower than that, with the rain's slant, lies in its shelter and stays drier: under the
## lodge's roof, under a table. A second map is the foot traffic: a worn track down the middle of every boardwalk,
## drier and duller than the boards either side. Both go to every wet material (`rain_map`, `walk_map` over
## `rain_rect`). Nothing is saved: the bake has no window to draw in; without the maps (the bake, the headless tests)
## every wet surface is open to the rain, as before.
##   environment.add_child(NordicRainMap.new())   # draws, hands over and frees itself
const Layout = preload("res://scripts/nordic/layout.gd")
const Materials = preload("res://scripts/nordic/materials.gd")
const Quality = preload("res://scripts/nordic/quality.gd")

## The render layer the shelters are put on for this (the ground map has 1 << 19), and the one for the floor map: the
## same drawn with the ground, the fjord's wall and the rocks, so it holds the top of whatever stops a falling drop
## (the rain near the camera, scripts/nordic/rain.gd, ends its drops there and splashes; the weather's drips fall from
## the shelters' edges onto it).
const LAYER := 1 << 18
const FLOOR_LAYER := 1 << 16
const GROUND := ["Terrain", "Fjord", "Rocks"]
## What the last world's maps were (for the rain, which may start before they are drawn): the shelters' heights and the
## floor's, as images and textures, over `map_rect` (x, z, width, depth); empty until drawn, and in a headless run.
static var shelters: Image
static var floor_image: Image
static var floor_texture: Texture2D
static var shelter_texture: Texture2D
static var map_rect := Vector4.ZERO
## The area mapped (x, z: every building, deck, boardwalk and the cliff's stair) and its cell (m).
const AREA := Rect2(-128.0, -72.0, 192.0, 128.0)
const CELL := 0.2
const CONCRETE_SHADER := "res://shaders/nordic_concrete.gdshader"
const GLASS_SHADER := "res://shaders/nordic_glass.gdshader"
## As shaders/nordic_rain_depth.gdshader writes it.
const SCALE := 100.0
## What can keep the rain off (under Environment), and the boardwalks, so a surface's own open edges show. Not the
## trees: under a crown the boards drip as long as they are rained on (and a boardwalk keeps its lamps' streaks).
const SHELTERS := ["Buildings", "Boardwalks", "Props", "Grants", "Plots", "Cliff"]
## The worn track: its half-width down a boardwalk's middle and how far it fades out beyond that (m).
const TRACK := 0.42
const TRACK_FADE := 0.55

var _viewport: SubViewport

func _ready() -> void:
	shelters = null
	floor_image = null
	floor_texture = null
	shelter_texture = null
	map_rect = Vector4.ZERO
	var environment := get_parent()
	var casters: Array[VisualInstance3D] = []
	for path: String in SHELTERS:
		var holder := environment.get_node_or_null(path)
		if holder == null:
			continue
		for node in holder.find_children("*", "GeometryInstance3D", true, false):
			if node.name == "Waterline":
				continue
			casters.append(node as VisualInstance3D)
	if casters.is_empty() or DisplayServer.get_name() == "headless":
		queue_free()
		return
	var ground: Array[VisualInstance3D] = []
	for path: String in GROUND:
		var holder := environment.get_node_or_null(path)
		if holder != null:
			for node in holder.find_children("*", "GeometryInstance3D", true, false):
				ground.append(node as VisualInstance3D)
	for node in casters:
		node.layers |= LAYER | FLOOR_LAYER
	for node in ground:
		node.layers |= FLOOR_LAYER
	_viewport = _pass(LAYER)
	var floor_viewport := _pass(FLOOR_LAYER)
	for frame in 3:
		await RenderingServer.frame_post_draw
	var image := _viewport.get_texture().get_image()
	var floor_heights := floor_viewport.get_texture().get_image()
	for node in casters:
		if is_instance_valid(node):
			node.layers &= ~(LAYER | FLOOR_LAYER)
	for node in ground:
		if is_instance_valid(node):
			node.layers &= ~FLOOR_LAYER
	if image != null and not image.is_empty():
		_hand_over(environment, image, _traffic())
	if floor_heights != null and not floor_heights.is_empty():
		floor_image = floor_heights
		floor_texture = ImageTexture.create_from_image(floor_heights)
		if OS.get_environment("AGORA_DUMP_FLOOR") != "":
			var view := floor_heights.duplicate() as Image
			view.convert(Image.FORMAT_RGBF)
			for j in view.get_height():
				for i in view.get_width():
					var top := view.get_pixel(i, j).r * SCALE
					view.set_pixel(i, j, Color(clampf(top / 20.0, 0.0, 1.0), clampf(top / 80.0, 0.0, 1.0), 0.0))
			view.convert(Image.FORMAT_RGB8)
			view.save_png(OS.get_environment("AGORA_DUMP_FLOOR"))
	queue_free()

## One picture from straight above of what is on `layer` (each pixel the height of the highest surface there).
func _pass(layer: int) -> SubViewport:
	var viewport := SubViewport.new()
	viewport.size = Vector2i(roundi(AREA.size.x / CELL), roundi(AREA.size.y / CELL))
	viewport.render_target_update_mode = SubViewport.UPDATE_ONCE
	viewport.msaa_3d = Viewport.MSAA_DISABLED
	viewport.use_hdr_2d = true
	viewport.positional_shadow_atlas_size = 0
	var camera := Camera3D.new()
	camera.projection = Camera3D.PROJECTION_ORTHOGONAL
	camera.keep_aspect = Camera3D.KEEP_HEIGHT
	camera.size = AREA.size.y
	camera.near = 1.0
	camera.far = 400.0
	camera.cull_mask = layer
	# Straight down, -Z up the picture: x across it, z down it (as the ground map).
	camera.transform = Transform3D(Basis.looking_at(Vector3.DOWN, Vector3.FORWARD), Vector3(AREA.get_center().x, 200.0, AREA.get_center().y))
	var air := Environment.new()
	air.background_mode = Environment.BG_COLOR
	air.background_color = Color.BLACK
	air.tonemap_mode = Environment.TONE_MAPPER_LINEAR
	camera.environment = air
	camera.current = true
	var pass_quad := MeshInstance3D.new()
	pass_quad.mesh = QuadMesh.new()
	var reader := ShaderMaterial.new()
	reader.shader = load("res://shaders/nordic_rain_depth.gdshader")
	pass_quad.material_override = reader
	pass_quad.layers = layer
	pass_quad.extra_cull_margin = 16384.0
	pass_quad.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	pass_quad.position = Vector3(0.0, 0.0, -2.0)
	camera.add_child(pass_quad)
	viewport.add_child(camera)
	add_child(viewport)
	return viewport

## The foot traffic, one byte a cell: a soft track down the middle of every boardwalk (Layout.BOARDWALKS, over the
## land and the water alike).
static func _traffic() -> Image:
	var width := roundi(AREA.size.x / CELL)
	var depth := roundi(AREA.size.y / CELL)
	var data := PackedByteArray()
	data.resize(width * depth)
	var reach := TRACK + TRACK_FADE
	for route: String in Layout.BOARDWALKS:
		var points: Array = Layout.BOARDWALKS[route]
		for n in points.size() - 1:
			var a := Vector2(points[n].x, points[n].z)
			var b := Vector2(points[n + 1].x, points[n + 1].z)
			var i0 := maxi(int((minf(a.x, b.x) - reach - AREA.position.x) / CELL), 0)
			var i1 := mini(int((maxf(a.x, b.x) + reach - AREA.position.x) / CELL) + 1, width - 1)
			var j0 := maxi(int((minf(a.y, b.y) - reach - AREA.position.y) / CELL), 0)
			var j1 := mini(int((maxf(a.y, b.y) + reach - AREA.position.y) / CELL) + 1, depth - 1)
			for j in range(j0, j1 + 1):
				for i in range(i0, i1 + 1):
					var p := AREA.position + Vector2(i + 0.5, j + 0.5) * CELL
					var d := p.distance_to(Geometry2D.get_closest_point_to_segment(p, a, b))
					if d < reach:
						var k := j * width + i
						data[k] = maxi(data[k], roundi(255.0 * (1.0 - smoothstep(TRACK, reach, d))))
	return Image.create_from_data(width, depth, false, Image.FORMAT_L8, data)

## Hands both maps to every wet material: the pass's picture as it is (half floats, linear, as the HDR viewport keeps
## them: r the highest surface's height / SCALE, black where nothing stands, at the sea's level).
func _hand_over(environment: Node, heights: Image, traffic: Image) -> void:
	if heights.get_format() < Image.FORMAT_RF or heights.get_format() > Image.FORMAT_RGBAH:
		push_warning("Rain map: an 8-bit picture (format %d); the shelters' heights are coarse." % heights.get_format())
	if OS.get_environment("AGORA_DUMP_RAIN") != "":
		var view := heights.duplicate() as Image
		view.convert(Image.FORMAT_RGBF)
		for j in view.get_height():
			for i in view.get_width():
				var top := view.get_pixel(i, j).r * SCALE
				view.set_pixel(i, j, Color(clampf((top + 2.0) / 20.0, 0.0, 1.0), traffic.get_pixel(i, j).r, 0.0))
		view.convert(Image.FORMAT_RGB8)
		view.save_png(OS.get_environment("AGORA_DUMP_RAIN"))
	var rect := Vector4(AREA.position.x, AREA.position.y, AREA.size.x, AREA.size.y)
	var height_texture := ImageTexture.create_from_image(heights)
	var traffic_texture := ImageTexture.create_from_image(traffic)
	shelters = heights
	shelter_texture = height_texture
	map_rect = rect
	var world := environment.get_parent() if environment.get_parent() else environment
	for material in Quality.shader_materials(world):
		if material.shader.resource_path == Materials.WET_SHADER:
			material.set_shader_parameter("rain_map", height_texture)
			material.set_shader_parameter("walk_map", traffic_texture)
			material.set_shader_parameter("rain_rect", rect)
		elif material.shader.resource_path == CONCRETE_SHADER or material.shader.resource_path == GLASS_SHADER:
			# The concrete's rain streaks, down the faces nothing shelters (shaders/nordic_concrete.gdshader); the
			# rain's drops on the panes no roof keeps them off (shaders/nordic_glass.gdshader).
			material.set_shader_parameter("rain_map", height_texture)
			material.set_shader_parameter("rain_rect", rect)
