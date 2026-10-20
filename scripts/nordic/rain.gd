extends Node3D
## Runtime: the rain near the camera (docs/research/case_studies_life.md action 6; DECISIONS 122). One GPU particle
## system round the eye (shaders/nordic_rain_drops.gdshader): drops in a box that follows the camera, falling and
## drifting with the one wind, ending on the top of whatever stops rain (scripts/nordic/rain_map.gd's floor map: roofs,
## decks, the ground, the rocks; the sea outside it), so no rain falls inside a room or under the deck's roof, and
## splashing there near the eye (a sub-emitter, shaders/nordic_rain_splash.gdshader); and drips falling from the roofs'
## edges near you, found once from the rain map (drip_points()), which keep coming for a while after the rain stops.
## How hard it rains is the weather's (scripts/nordic/weather.gd: nordic_weather.x, each drop shows while the rain is
## above its rank); the streaks are drawn by shaders/nordic_rain.gdshader. With no rain and the roofs drained the
## system stops emitting and is hidden, so calm weather costs nothing.
##   environment.add_child(Rain.new()); rain.setup(world)   # scripts/world.gd
const Weather = preload("res://scripts/nordic/weather.gd")
const RainMap = preload("res://scripts/nordic/rain_map.gd")
const Budget = preload("res://scripts/nordic/budget.gd")

## Drops by quality (the rest of the frame's budget decides: Ultra's box is the densest), and the most drips.
const DROPS := {"fast": 3000, "high": 6000, "ultra": 9000}
const MAX_DRIPS := 1536
## A particle's life (s): long, since a drop wraps round the box (falling out of its foot or striking the floor, it
## comes back at the top) rather than dying; all are born at once when the rain starts, between the floor and the top.
const LIFETIME := 30.0
const SPLASHES := 1200
const SPLASH_LIFE := 0.32
## Drips: one a DRIP_SPACING metres along a roof's edge at most, where the roof stands DRIP_DROP metres over the floor.
const DRIP_SPACING := 0.8
const DRIP_DROP := 1.2

var world: Node
var particles: GPUParticles3D
var splashes: GPUParticles3D
var drops_material: ShaderMaterial
var quality := ""
## The drips' points once found ([Vector4: x, y, z where it hangs, w the floor under it]), and the worker finding them.
var drips: Array[Vector4] = []
var _drip_task := -1
var _drips_found: Array[Vector4] = []
var _floor_set := false

func _init() -> void:
	name = "Rain"

func setup(owner_world: Node) -> void:
	world = owner_world
	drops_material = ShaderMaterial.new()
	drops_material.shader = load("res://shaders/nordic_rain_drops.gdshader")
	particles = GPUParticles3D.new()
	particles.name = "Drops"
	particles.local_coords = false
	particles.lifetime = LIFETIME
	particles.explosiveness = 1.0
	particles.randomness = 0.0
	particles.fixed_fps = 0
	particles.interpolate = false
	particles.draw_order = GPUParticles3D.DRAW_ORDER_INDEX
	particles.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	particles.visibility_aabb = AABB(Vector3(-32, -32, -32), Vector3(64, 64, 64))
	particles.process_material = drops_material
	particles.emitting = false
	particles.visible = false
	var streak := QuadMesh.new()
	var streak_look := ShaderMaterial.new()
	streak_look.shader = load("res://shaders/nordic_rain.gdshader")
	streak.material = streak_look
	particles.draw_pass_1 = streak
	add_child(particles)
	splashes = GPUParticles3D.new()
	splashes.name = "Splashes"
	splashes.local_coords = false
	splashes.amount = SPLASHES
	splashes.lifetime = SPLASH_LIFE
	splashes.fixed_fps = 0
	splashes.interpolate = false
	splashes.draw_order = GPUParticles3D.DRAW_ORDER_INDEX
	splashes.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	splashes.visibility_aabb = AABB(Vector3(-32, -32, -32), Vector3(64, 64, 64))
	var splash_process := ShaderMaterial.new()
	splash_process.shader = load("res://shaders/nordic_rain_splash.gdshader")
	splashes.process_material = splash_process
	var crown := QuadMesh.new()
	var crown_look := ShaderMaterial.new()
	crown_look.shader = load("res://shaders/nordic_rain.gdshader")
	crown_look.set_shader_parameter("splash", true)
	crown.material = crown_look
	splashes.draw_pass_1 = crown
	splashes.emitting = true
	splashes.visible = false
	add_child(splashes)
	particles.sub_emitter = particles.get_path_to(splashes)
	_set_quality()

func _exit_tree() -> void:
	if _drip_task >= 0:
		WorkerThreadPool.wait_for_task_completion(_drip_task)
		_drip_task = -1

func _set_quality() -> void:
	quality = str(world.get("quality")) if world and world.get("quality") != null else "high"
	var count: int = DROPS.get(quality, DROPS["high"])
	drops_material.set_shader_parameter("drops", count)
	particles.amount = count + MAX_DRIPS

func _process(_delta: float) -> void:
	var weather := Weather.active
	var raining := 0.0
	var draining := 0.0
	if weather != null:
		raining = weather.rain
		draining = maxf(raining, weather.wet * 0.55)
	var on := draining > 0.02 or raining > 0.001
	if on != particles.emitting:
		particles.emitting = on
		particles.visible = on
		splashes.visible = on
	if not on:
		return
	if world and str(world.get("quality")) != quality:
		_set_quality()
	var eye := Budget.camera(self)
	if eye != null:
		global_position = eye.global_position
	_floor()
	_drips()

## The floor map, once the rain map has drawn it.
func _floor() -> void:
	if _floor_set or RainMap.floor_texture == null or OS.get_environment("AGORA_RAIN_NOFLOOR") != "":
		return
	_floor_set = true
	drops_material.set_shader_parameter("floor_map", RainMap.floor_texture)
	drops_material.set_shader_parameter("floor_rect", RainMap.map_rect)

## The drips' points: found once on a worker from the rain map's pictures, then handed to the particles.
func _drips() -> void:
	if not drips.is_empty() or RainMap.shelters == null or RainMap.floor_image == null:
		return
	if _drip_task < 0:
		var shelters: Image = RainMap.shelters
		var floor_heights: Image = RainMap.floor_image
		var area: Vector4 = RainMap.map_rect
		_drip_task = WorkerThreadPool.add_task(func(): _drips_found = drip_points(shelters, floor_heights, area))
		return
	if not WorkerThreadPool.is_task_completed(_drip_task):
		return
	WorkerThreadPool.wait_for_task_completion(_drip_task)
	_drip_task = -2
	drips = _drips_found
	if drips.is_empty():
		drips.append(Vector4(0.0, -1000.0, 0.0, -1000.0))
	var width := 256
	var rows := maxi(1, ceili(float(drips.size()) / width))
	var data := PackedFloat32Array()
	data.resize(width * rows * 4)
	for k in drips.size():
		var p: Vector4 = drips[k]
		data[k * 4] = p.x
		data[k * 4 + 1] = p.y
		data[k * 4 + 2] = p.z
		data[k * 4 + 3] = p.w
	var image := Image.create_from_data(width, rows, false, Image.FORMAT_RGBAF, data.to_byte_array())
	drops_material.set_shader_parameter("drip_points", ImageTexture.create_from_image(image))
	drops_material.set_shader_parameter("drip_count", mini(drips.size(), MAX_DRIPS))

## Where water drips off the roofs: a cell of the shelters' map whose top stands at least DRIP_DROP over the floor,
## next to one (half a metre out) at least a metre lower: the edge of a roof, a deck's roof, an awning. The drip hangs
## just under the edge and falls to the floor beyond it; one every DRIP_SPACING metres at most, nearest first to the
## world's middle when there are too many. Pure (a worker runs it).
static func drip_points(shelters: Image, floor_heights: Image, area: Vector4) -> Array[Vector4]:
	var found: Array[Vector4] = []
	if shelters == null or floor_heights == null:
		return found
	var width := shelters.get_width()
	var depth := shelters.get_height()
	var cell := area.z / width
	var reach := maxi(2, roundi(0.5 / cell))
	var taken := {}
	var step := maxi(1, roundi(0.2 / cell))
	for j in range(reach, depth - reach, step):
		for i in range(reach, width - reach, step):
			var top := shelters.get_pixel(i, j).r * RainMap.SCALE
			if top < 1.5:
				continue
			for side: Vector2i in [Vector2i(reach, 0), Vector2i(-reach, 0), Vector2i(0, reach), Vector2i(0, -reach)]:
				var beyond_top := shelters.get_pixel(i + side.x, j + side.y).r * RainMap.SCALE
				if beyond_top > top - 1.0:
					continue
				# The floor just beyond the edge, where the drip lands (a deck, the ground, the sea at 0).
				var below := maxf(floor_heights.get_pixel(i + side.x, j + side.y).r, 0.0) * RainMap.SCALE
				if top - below < DRIP_DROP:
					continue
				var lip := Vector2(area.x + (i + 0.5 + side.x * 0.3) * cell, area.y + (j + 0.5 + side.y * 0.3) * cell)
				var key := Vector2i(floori(lip.x / DRIP_SPACING), floori(lip.y / DRIP_SPACING))
				if taken.has(key):
					continue
				taken[key] = true
				found.append(Vector4(lip.x, top - 0.12, lip.y, below))
				break
	if found.size() > MAX_DRIPS:
		found.sort_custom(func(a: Vector4, b: Vector4) -> bool: return Vector2(a.x, a.z).length() < Vector2(b.x, b.z).length())
		found.resize(MAX_DRIPS)
	return found
