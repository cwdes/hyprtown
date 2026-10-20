extends Node3D
## Spray and drift (docs/research/case_studies_life.md, action 20, §5.5): the wind and the swell made visible at the
## water's edge.
##   - On the skerries' seaward rocks (the outer islets' shores toward the open sea, where the ambience's surf sounds:
##     scripts/nordic/ambience.gd), a burst of spray is thrown up as a swell crest comes in: when the swell there
##     (scripts/nordic/wind.gd swell(), the sum the sea's foam breathes with) rises through CREST, larger in a gust,
##     falling back as it thins.
##   - At the falls' pool, a gust peaking over it (wind.gd gust()) tears a drift of spray off the churn and carries it
##     downwind; and the falls' own mist and spray (scripts/nordic/falls.gd) lean downwind with the gusts all the time.
## Nature only: it follows the wind and the swell, never a record. Bursts only near you (within NEAR), each a few dozen
## soft particles, so the cost is a handful of draw calls at most.
##
##   var spray := NordicSpray.new()
##   environment.add_child(spray)
##   spray.setup(world)
const Layout = preload("res://scripts/nordic/layout.gd")
const Wind = preload("res://scripts/nordic/wind.gd")
const Ambience = preload("res://scripts/nordic/ambience.gd")
const Falls = preload("res://scripts/nordic/falls.gd")

## The outer islets whose seaward shores take the swell (as the ambience's surf).
const SKERRIES := ["readonly", "draft", "far_east", "far_northeast", "southeast", "post", "south", "north"]
## A crest: the swell rising through this (0..1) throws spray; a gust makes it bigger.
const CREST := 0.84
## Bursts happen only within this of you (metres), and the falls' drift too.
const NEAR := 150.0
## A gust over the pool rising through this tears a drift off the churn.
const GUST_PEAK := 0.78
## How hard a full gust leans the falls' mist and spray downwind (m/s² added to their drift).
const LEAN := 0.4

var world: Node
## The rocks' spray: [{at (Vector3), particles, last swell}], and the falls' drift.
var rocks: Array[Dictionary] = []
var drift: GPUParticles3D
var pool := Vector3.INF
var _pool_gust := 0.0
## The falls' own particles and their drift when still (gravity): [particles, base gravity].
var _leaning: Array = []
## How many bursts so far, at the rocks and at the falls (tests, the motion review).
var bursts := 0
var drifts := 0

func _init() -> void:
	name = "Spray"

func setup(owner_world: Node) -> void:
	world = owner_world
	for at in shore_points():
		var particles := _burst("Rock%d" % rocks.size(), 18, 1.9)
		add_child(particles)
		particles.global_position = at
		# Thrown up off the rock and back toward the land, falling back.
		var landward := -Vector3(Wind.SWELL_FROM.x, 0.0, Wind.SWELL_FROM.y).normalized()
		var process := particles.process_material as ParticleProcessMaterial
		process.direction = (Vector3.UP * 1.0 + landward * 0.45).normalized()
		process.emission_box_extents = Vector3(2.2, 0.3, 2.2)
		rocks.append({"at": at, "particles": particles, "last": Wind.swell(Vector2(at.x, at.z), Wind.time)})
	var falls := world.get_node_or_null("Environment/Falls") if world else null
	if falls != null:
		pool = Falls.landing()
		drift = _burst("GustDrift", 26, 4.2)
		var process := drift.process_material as ParticleProcessMaterial
		process.direction = Vector3(Wind.WIND.x, 0.35, Wind.WIND.y).normalized()
		process.spread = 25.0
		process.initial_velocity_min = 2.0
		process.initial_velocity_max = 4.0
		process.gravity = Vector3(Wind.WIND.x * 0.6, -0.2, Wind.WIND.y * 0.6)
		process.emission_box_extents = Vector3(2.5, 0.6, 3.5)
		add_child(drift)
		drift.global_position = pool + Vector3(1.4, 0.8, 0.0)
		# The falls' own mist and spray (baked as CPU particles; GPU ones where a build keeps them).
		for label in ["Mist", "Spray", "ChurnSpray"]:
			var own := falls.get_node_or_null(label)
			if own is CPUParticles3D:
				_leaning.append([own, (own as CPUParticles3D).gravity])
			elif own is GPUParticles3D and (own as GPUParticles3D).process_material is ParticleProcessMaterial:
				_leaning.append([own, ((own as GPUParticles3D).process_material as ParticleProcessMaterial).gravity])

## The seaward shore of each outer islet (the ambience's surf points): from its first hump's middle toward the open
## sea until the water.
static func shore_points() -> Array[Vector3]:
	var points: Array[Vector3] = []
	for island: Dictionary in Layout.ISLANDS:
		if not island["id"] in SKERRIES:
			continue
		var hump: Array = island["humps"][0]
		var p := Vector2(float(hump[0]), float(hump[1]))
		var toward := Wind.SWELL_FROM.normalized()
		for step in 40:
			if not Ambience.is_land(p.x, p.y):
				break
			p += toward
		# Back onto the rock's edge, a little above the water.
		p -= toward * 1.2
		points.append(Vector3(p.x, Layout.SEA_LEVEL + 0.35, p.y))
	return points

func _process(_delta: float) -> void:
	var ear := _listener()
	var t := Wind.time
	for rock in rocks:
		var at: Vector3 = rock["at"]
		var swell := Wind.swell(Vector2(at.x, at.z), t)
		var rising := float(rock["last"]) < CREST and swell >= CREST
		rock["last"] = swell
		if rising and ear.distance_to(at) < NEAR:
			var gust := Wind.gust(Vector2(at.x, at.z), t)
			burst(rock["particles"], 0.45 + 0.55 * gust, 2.6 + 2.2 * gust)
			bursts += 1
	if drift != null:
		var gust := Wind.gust(Vector2(pool.x, pool.z), t)
		if _pool_gust < GUST_PEAK and gust >= GUST_PEAK and ear.distance_to(pool) < NEAR * 1.6:
			burst(drift, 0.6 + 0.4 * gust, -1.0)
			drifts += 1
		_pool_gust = gust
		var push := Vector3(Wind.WIND.x, 0.0, Wind.WIND.y) * LEAN * gust
		for entry: Array in _leaning:
			if is_instance_valid(entry[0]):
				set_gravity(entry[0], (entry[1] as Vector3) + push)

## A particle system's drift (its gravity), CPU or GPU.
static func gravity_of(particles: Node) -> Vector3:
	if particles is CPUParticles3D:
		return (particles as CPUParticles3D).gravity
	return ((particles as GPUParticles3D).process_material as ParticleProcessMaterial).gravity

static func set_gravity(particles: Node, gravity: Vector3) -> void:
	if particles is CPUParticles3D:
		(particles as CPUParticles3D).gravity = gravity
	else:
		((particles as GPUParticles3D).process_material as ParticleProcessMaterial).gravity = gravity

## Throws one burst: `share` of the particles, at `speed` m/s up (or the material's own speed when negative).
func burst(particles: GPUParticles3D, share: float, speed: float) -> void:
	particles.amount_ratio = clampf(share, 0.05, 1.0)
	if speed > 0.0:
		var process := particles.process_material as ParticleProcessMaterial
		process.initial_velocity_min = speed * 0.7
		process.initial_velocity_max = speed
	particles.restart()

## Where you hear from (the camera, else the player): bursts far from it are not thrown.
func _listener() -> Vector3:
	var camera := get_viewport().get_camera_3d() if is_inside_tree() else null
	if camera != null:
		return camera.global_position
	var player = world.get("player") if world else null
	return (player as Node3D).global_position if player is Node3D else Vector3.ZERO

## A one-shot burst of soft spray: `amount` puffs living `lifetime` s, thrown up and falling back, swelling and thinning.
static func _burst(label: String, amount: int, lifetime: float) -> GPUParticles3D:
	var particles := GPUParticles3D.new()
	particles.name = label
	particles.amount = amount
	particles.lifetime = lifetime
	particles.one_shot = true
	particles.explosiveness = 0.85
	particles.randomness = 0.4
	particles.emitting = false
	particles.local_coords = false
	particles.fixed_fps = 30
	particles.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	particles.visibility_aabb = AABB(Vector3(-12, -3, -12), Vector3(24, 14, 24))
	var process := ParticleProcessMaterial.new()
	process.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_BOX
	process.emission_box_extents = Vector3(1.5, 0.3, 1.5)
	process.direction = Vector3.UP
	process.spread = 28.0
	process.initial_velocity_min = 2.0
	process.initial_velocity_max = 3.5
	process.gravity = Vector3(0.0, -4.5, 0.0)
	process.damping_min = 0.8
	process.damping_max = 1.4
	process.angle_min = 0.0
	process.angle_max = 360.0
	process.angular_velocity_min = -12.0
	process.angular_velocity_max = 12.0
	process.scale_min = 0.5
	process.scale_max = 1.0
	var grow := Curve.new()
	grow.add_point(Vector2(0, 0.3))
	grow.add_point(Vector2(0.35, 0.85))
	grow.add_point(Vector2(1, 1.4))
	var grow_texture := CurveTexture.new()
	grow_texture.curve = grow
	process.scale_curve = grow_texture
	var fade := Gradient.new()
	fade.set_color(0, Color(1, 1, 1, 0.0))
	fade.set_color(1, Color(1, 1, 1, 0.0))
	fade.add_point(0.08, Color(1, 1, 1, 0.5))
	fade.add_point(0.45, Color(1, 1, 1, 0.26))
	var fade_texture := GradientTexture1D.new()
	fade_texture.gradient = fade
	process.color_ramp = fade_texture
	particles.process_material = process
	var quad := QuadMesh.new()
	quad.size = Vector2(1.6, 1.6)
	var puff := StandardMaterial3D.new()
	puff.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	puff.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
	puff.vertex_color_use_as_albedo = true
	puff.albedo_color = Color(0.92, 0.94, 0.95)
	puff.albedo_texture = Falls.cloud()
	puff.specular_mode = BaseMaterial3D.SPECULAR_DISABLED
	puff.disable_receive_shadows = true
	puff.roughness = 1.0
	puff.distance_fade_mode = BaseMaterial3D.DISTANCE_FADE_PIXEL_ALPHA
	puff.distance_fade_min_distance = 0.8
	puff.distance_fade_max_distance = 5.0
	quad.material = puff
	particles.draw_pass_1 = quad
	return particles
