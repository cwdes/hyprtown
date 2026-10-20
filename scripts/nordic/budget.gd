extends Node
## Runtime: the Nordic world's frame budget (LOOK_PLAYBOOK, "A budget for the Nordic world"; DECISIONS 101): work the
## GPU skips only where it cannot change the picture.
##   - Volumetric fog only while a FogVolume (the falls' spray, scripts/nordic/falls.gd) can be in it: the Environment's
##     own fog density is 0, so the froxels hold nothing but the volumes, and the pass (about 0.12 ms at 2560 by 1440)
##     draws nothing where no volume is within `volumetric_fog_length` and in view. Within ALWAYS metres of a volume the
##     fog stays on whichever way the eye turns, so its temporal blend never has to settle where the spray is thick;
##     further off, where the spray is faint (a mean of 0.1 of 255 or less in the judging views), only while the volume
##     is in view (its box widened by VIEW_MARGIN) and within the fog's reach (with REACH_MARGIN).
##   - The near haze (scripts/nordic/light.gd `near_haze`, kept on the Environment as the meta `near_haze`): the
##     volumetric fog's own density, at its full value while the eye is within HAZE_LOW metres of the sea and none
##     above HAZE_HIGH (haze lies low over the water: seen from the air it would veil every island alike, where the
##     references keep the foreground crisp). While there is any, the fog stays on everywhere.
##   - in_view() for parts that render a picture of their own (the lodge's live window,
##     scripts/nordic/interiors/lodge.gd): drawn only while what shows it could be on screen.
##   - The rooms' daylight lights only the rooms' side of the world (DECISIONS 174): the outdoors (OUTDOORS: the ground,
##     the forest, the rocks, the sea and the rest) is moved off render layer 1 onto OUTDOOR_LAYER once
##     the world is built (outdoors()), and each glass plane's area light (interiors/interior_kit.gd window_lights())
##     lights layer 1 only (INDOOR_MASK). The light sits just inside its glass and shines into the room, so it gave the
##     ground outside next to nothing, but Godot still evaluated its rectangle, twice, on every outdoor pixel in its 9 m
##     reach: the ground, heath, trees and rock before the lodge's glass (0.1 to 0.4 ms in the lodge's views).
## The eye is the camera the world is seen from: `Budget.eye` when a tool renders the world in a viewport of its own
## (tools/bench.gd, tools/shot.gd set it, as they set Nameplate.eye), else the viewport's camera.
##   environment.add_child(Budget.new())   # scripts/world.gd, once the world is built

## The camera the world is seen from, when it is not the viewport's own (a tool's viewport).
static var eye: Camera3D

## The render layer the outdoors is drawn on (outdoors()), and the cull mask of a light that lights only what is not
## outdoors (the rooms, the buildings, the bodies: everything still on layer 1).
const OUTDOOR_LAYER := 1 << 14
const INDOOR_MASK := 1
## The Environment's outdoor parts (by name) that outdoors() moves; whatever is added later, or not named here, stays on
## layer 1 and is lit as before.
## The boardwalks and the props on the decks stay: by a glass corner, light from one plane of glass reaches the boards
## and lanterns just outside the next one, as daylight through the room would (up to 62 levels of 255 on the post's
## deck in the Jetty view without them).
const OUTDOORS := ["Terrain", "Flora", "Rocks", "Clutter", "Fjord", "Cliff", "Backdrop", "Sea", "Falls", "Mist", "Grants"]
## False leaves the outdoors on layer 1 (the A/B: tools/budget_probe.gd --before=res://scripts/nordic/budget.gd:split=false).
static var split := true

## How far before a fog volume can reach the picture the fog is turned back on (m).
const REACH_MARGIN := 10.0
## Within this many metres of a volume the fog stays on, in view or not; beyond it, the volume's box is widened by
## VIEW_MARGIN metres for the test whether it is in view.
const ALWAYS := 40.0
const VIEW_MARGIN := 20.0
## The eye's height (m) below which the near haze is whole, and above which there is none.
const HAZE_LOW := 25.0
const HAZE_HIGH := 60.0

var _environment: Environment
var _volumes: Array[FogVolume] = []
## Whether the quality preset wants volumetric fog (Quality.set_quality sets it), as last seen.
var _wanted := true
## What this node last set, to tell a preset's change from its own.
var _set := true

func _ready() -> void:
	if split:
		outdoors(get_parent())
	var atmosphere := get_parent().get_node_or_null("Atmosphere") as WorldEnvironment
	if atmosphere == null or atmosphere.environment == null:
		queue_free()
		return
	_environment = atmosphere.environment
	_wanted = _environment.volumetric_fog_enabled
	_set = _wanted
	for volume in get_parent().find_children("*", "FogVolume", true, false):
		_volumes.append(volume)

func _process(_delta: float) -> void:
	if _environment.volumetric_fog_enabled != _set:
		_wanted = _environment.volumetric_fog_enabled
	var eye_at := camera(self)
	var haze := near_haze(_environment, eye_at)
	if not is_equal_approx(_environment.volumetric_fog_density, haze):
		_environment.volumetric_fog_density = haze
	var on := _wanted and (haze > 0.0 or _fog_reaches(eye_at))
	if _environment.volumetric_fog_enabled != on:
		_environment.volumetric_fog_enabled = on
	_set = on

## Moves the outdoors of the Nordic Environment `environment` (OUTDOORS, every visual under them) off render layer 1 onto
## OUTDOOR_LAYER, keeping their other layers (the decals', the rain's and the ground map's). Cameras and probes see every
## layer, so only a light whose cull mask is INDOOR_MASK tells the two apart. Returns how many visuals it moved.
static func outdoors(environment: Node) -> int:
	# Godot checks a light's cull mask against a visual's layers when it pairs the two and again when it unpairs them,
	# and a visual whose layers change keeps its pairs: a visual that leaves layer 1 while paired with a light that
	# lights layer 1 only is never unpaired, and the light, freed with the world (a reload, quitting), logs "BUG,
	# indexing did not unpair geometries from light" for each (two for every window light, in a window). Anything freed
	# while the world is built pairs everything at once, so the window lights may already be paired with the outdoors
	# here: hidden, they unpair while the masks still agree, and shown again after, they pair anew with what they light.
	var hidden: Array[Light3D] = []
	for node in environment.find_children("*", "Light3D", true, false):
		var light := node as Light3D
		if light.visible and light.light_cull_mask & 1 and not light.light_cull_mask & OUTDOOR_LAYER:
			light.visible = false
			hidden.append(light)
	var moved := 0
	for part_name: String in OUTDOORS:
		var part := environment.get_node_or_null(part_name)
		if part == null:
			continue
		for node in [part] + part.find_children("*", "VisualInstance3D", true, false):
			var visual := node as VisualInstance3D
			if visual != null and visual.layers & 1:
				visual.layers = (visual.layers & ~1) | OUTDOOR_LAYER
				moved += 1
	for light in hidden:
		light.visible = true
	return moved

## The near haze's density for an eye at `from` (see the top): the light's, faded out with the eye's height.
static func near_haze(environment: Environment, from: Camera3D) -> float:
	var haze := float(environment.get_meta("near_haze", 0.0))
	if haze <= 0.0 or from == null or not from.is_inside_tree():
		return haze
	return haze * (1.0 - smoothstep(HAZE_LOW, HAZE_HIGH, from.global_position.y))

## Whether any fog volume can be in the fog `from` sees (see the top); true without a camera.
func _fog_reaches(from: Camera3D) -> bool:
	if from == null:
		return true
	var reach := _environment.volumetric_fog_length + REACH_MARGIN
	var at := from.global_position
	for volume in _volumes:
		if not is_instance_valid(volume) or not volume.is_visible_in_tree():
			continue
		var box: AABB = volume.global_transform * AABB(-volume.size * 0.5, volume.size)
		var nearest := Vector3(clampf(at.x, box.position.x, box.end.x), clampf(at.y, box.position.y, box.end.y),
			clampf(at.z, box.position.z, box.end.z))
		var distance := at.distance_to(nearest)
		if distance < ALWAYS or (distance < reach and in_view(from, box, VIEW_MARGIN)):
			return true
	return false

## The camera the world is seen from: `eye` when a tool set one, else `node`'s viewport's.
static func camera(node: Node) -> Camera3D:
	if is_instance_valid(eye) and eye.is_inside_tree():
		return eye
	return node.get_viewport().get_camera_3d() if node.is_inside_tree() else null

## Whether the box `box` (world space) could be on `from`'s screen: inside its frustum widened by `margin` metres on
## every side, so a quick turn doesn't show a frame of an out-of-date picture. True without a camera.
static func in_view(from: Camera3D, box: AABB, margin := 1.0) -> bool:
	if from == null or not from.is_inside_tree() or from.projection != Camera3D.PROJECTION_PERSPECTIVE:
		return true
	var size := from.get_viewport().get_visible_rect().size
	if from.get_viewport() is SubViewport:
		size = Vector2((from.get_viewport() as SubViewport).size)
	if size.y <= 0.0:
		return true
	# The box's corners in the camera's own frame (looking down -Z), against the sides of its view: the box is out of
	# view when all its corners are beyond one side.
	var tan_v := tan(deg_to_rad(from.fov) * 0.5)
	var tan_h := tan_v * size.x / size.y
	if from.keep_aspect == Camera3D.KEEP_WIDTH:
		tan_h = tan_v
		tan_v = tan_h * size.y / size.x
	var to_eye := from.global_transform.affine_inverse()
	var grown := box.grow(margin)
	var outside := [true, true, true, true, true]
	for index in 8:
		var p: Vector3 = to_eye * grown.get_endpoint(index)
		var depth := -p.z
		var sides := [depth < from.near, p.x > depth * tan_h, p.x < -depth * tan_h, p.y > depth * tan_v, p.y < -depth * tan_v]
		for side in 5:
			outside[side] = outside[side] and sides[side]
	return not outside.has(true)
