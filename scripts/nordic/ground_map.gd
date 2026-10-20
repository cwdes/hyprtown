extends Node
## Runtime: the islands' ground colour seen from above (LOOK_PLAYBOOK action 12), for the ground cover to take at its
## roots, so where a heather or crowberry card meets the rock or the soil its base is the ground's own colour and the
## line where card meets ground goes (the references' heath reads as one carpet with the ground). Once the world is
## built (scripts/world.gd, after the forest), the terrain alone is drawn once from straight above, unlit (each
## surface's own colour, as shaders/nordic_rock.gdshader paints it: rock, lichen, moss, soil, needles), into a small
## picture over the plants' area (Flora.ISLANDS_AREA), which then goes to the forest's materials as `ground_map`
## (shaders/nordic_needles.gdshader: `ground_blend` of a plant's lower `ground_reach` metres takes it). Nothing is
## saved: the bake has no window to draw it in.
##   var map := NordicGroundMap.new(); environment.add_child(map)   # draws, hands over and frees itself
const Flora = preload("res://scripts/nordic/flora.gd")
const Forest = preload("res://scripts/nordic/forest.gd")

## The render layer only the terrain is put on for this, and the picture's resolution (m per pixel) as drawn and as
## kept (a little blurred: a root takes the ground round it, not one grain of the rock).
const LAYER := 1 << 19
const DRAWN := 0.125
const KEPT := 0.5

var _viewport: SubViewport

func _ready() -> void:
	var environment := get_parent()
	var terrain := environment.get_node_or_null("Terrain")
	if terrain == null:
		queue_free()
		return
	for chunk in terrain.find_children("Chunk_*", "VisualInstance3D", true, false):
		(chunk as VisualInstance3D).layers |= LAYER
	var area := Flora.ISLANDS_AREA
	_viewport = SubViewport.new()
	_viewport.size = Vector2i(roundi(area.size.x / DRAWN), roundi(area.size.y / DRAWN))
	_viewport.render_target_update_mode = SubViewport.UPDATE_ONCE
	_viewport.debug_draw = Viewport.DEBUG_DRAW_UNSHADED
	_viewport.msaa_3d = Viewport.MSAA_DISABLED
	var camera := Camera3D.new()
	camera.projection = Camera3D.PROJECTION_ORTHOGONAL
	camera.keep_aspect = Camera3D.KEEP_HEIGHT
	camera.size = area.size.y
	camera.near = 1.0
	camera.far = 400.0
	camera.cull_mask = LAYER
	# Straight down, -Z up the picture: x across it, z down it.
	camera.transform = Transform3D(Basis.looking_at(Vector3.DOWN, Vector3.FORWARD), Vector3(area.get_center().x, 250.0, area.get_center().y))
	var air := Environment.new()
	air.background_mode = Environment.BG_COLOR
	air.background_color = Color(0.18, 0.18, 0.17)
	air.tonemap_mode = Environment.TONE_MAPPER_LINEAR
	camera.environment = air
	camera.current = true
	_viewport.add_child(camera)
	add_child(_viewport)
	for frame in 3:
		await RenderingServer.frame_post_draw
	var image := _viewport.get_texture().get_image()
	for chunk in terrain.find_children("Chunk_*", "VisualInstance3D", true, false):
		(chunk as VisualInstance3D).layers &= ~LAYER
	if image != null and not image.is_empty():
		image.convert(Image.FORMAT_RGB8)
		image.resize(roundi(area.size.x / KEPT), roundi(area.size.y / KEPT), Image.INTERPOLATE_LANCZOS)
		if OS.get_environment("AGORA_DUMP_GROUND") != "":
			image.save_png(OS.get_environment("AGORA_DUMP_GROUND"))
		Forest.tune({"ground_map": ImageTexture.create_from_image(image),
			"ground_rect": Vector4(area.position.x, area.position.y, area.size.x, area.size.y)})
	queue_free()
