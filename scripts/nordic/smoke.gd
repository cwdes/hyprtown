extends Node3D
## Smoke from the lodge's chimney at dusk (docs/research/case_studies_life.md, action 10): a thin plume of a few soft
## puffs, a flag that says "home" from across the water and shows the wind, bent downwind by the same gusts the trees
## bend in (scripts/nordic/wind.gd, on the CPU: each frame the puffs are pushed along the wind, harder in a gust). By
## day under the overcast there is none: the fire is lit for the evening. Ambient, like the water: it stands for nothing.
const Wind = preload("res://scripts/nordic/wind.gd")
const Weather = preload("res://scripts/nordic/weather.gd")

## The chimney's top in the lodge's frame (tools/blender/nordic_lodge.py: the chimney box through the roof, its top
## at ROOF_TOP + 0.9 over -9.6..-8.2, -0.8..-0.1).
const FLUE := Vector3(-8.9, 4.56, -0.45)
## How hard the wind pushes the puffs downwind (m/s² at a full gust) and how they rise (buoyancy).
const PUSH := 0.55
const RISE := 0.16
## Which lights it smokes in, and how much.
const AMOUNT := {"overcast": 0.0, "dusk": 1.0}

var world: Node
var particles: GPUParticles3D
var process: ParticleProcessMaterial
var amount := 0.0

func _init() -> void:
	name = "Smoke"

func setup(owner_world: Node) -> void:
	world = owner_world
	var lodge := world.get_node_or_null("Environment/Buildings/Lodge") as Node3D if world else null
	if lodge == null:
		return
	particles = GPUParticles3D.new()
	particles.name = "Flue"
	particles.amount = 36
	particles.lifetime = 10.0
	particles.preprocess = 10.0
	particles.local_coords = false
	particles.fixed_fps = 30
	particles.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	particles.visibility_aabb = AABB(Vector3(-25.0, -2.0, -25.0), Vector3(50.0, 24.0, 50.0))
	particles.amount_ratio = 0.0
	process = ParticleProcessMaterial.new()
	process.direction = Vector3.UP
	process.spread = 6.0
	process.initial_velocity_min = 0.45
	process.initial_velocity_max = 0.75
	process.gravity = Vector3(0.0, RISE, 0.0)
	process.damping_min = 0.12
	process.damping_max = 0.2
	process.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_SPHERE
	process.emission_sphere_radius = 0.15
	process.angle_min = -180.0
	process.angle_max = 180.0
	process.angular_velocity_min = -8.0
	process.angular_velocity_max = 8.0
	var grow := Curve.new()
	grow.add_point(Vector2(0.0, 0.25))
	grow.add_point(Vector2(0.4, 0.75))
	grow.add_point(Vector2(1.0, 1.0))
	var grow_texture := CurveTexture.new()
	grow_texture.curve = grow
	process.scale_curve = grow_texture
	process.scale_min = 1.6
	process.scale_max = 2.4
	var fade := Gradient.new()
	fade.set_offset(0, 0.0)
	fade.set_color(0, Color(0.62, 0.63, 0.66, 0.0))
	fade.add_point(0.12, Color(0.6, 0.61, 0.64, 0.32))
	fade.add_point(0.55, Color(0.56, 0.58, 0.62, 0.16))
	fade.set_offset(fade.get_point_count() - 1, 1.0)
	fade.set_color(fade.get_point_count() - 1, Color(0.55, 0.57, 0.6, 0.0))
	var fade_texture := GradientTexture1D.new()
	fade_texture.gradient = fade
	process.color_ramp = fade_texture
	particles.process_material = process
	var puff := QuadMesh.new()
	puff.size = Vector2(1.0, 1.0)
	var look := StandardMaterial3D.new()
	look.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	look.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
	look.vertex_color_use_as_albedo = true
	look.shading_mode = BaseMaterial3D.SHADING_MODE_PER_VERTEX
	look.albedo_texture = _soft()
	look.proximity_fade_enabled = true
	look.proximity_fade_distance = 0.8
	look.disable_receive_shadows = true
	puff.material = look
	particles.draw_pass_1 = puff
	add_child(particles)
	particles.global_position = lodge.global_transform * FLUE

## A soft round puff, torn a little at its edge.
static func _soft() -> Texture2D:
	var image := Image.create(64, 64, false, Image.FORMAT_RGBA8)
	var noise := FastNoiseLite.new()
	noise.seed = 9
	noise.frequency = 0.09
	for y in 64:
		for x in 64:
			var d := Vector2(x - 31.5, y - 31.5).length() / 31.5
			var torn := 0.75 + 0.25 * noise.get_noise_2d(x, y)
			var a := clampf(1.0 - smoothstep(0.25, 1.0, d / torn), 0.0, 1.0)
			image.set_pixel(x, y, Color(1.0, 1.0, 1.0, a * a))
	return ImageTexture.create_from_image(image)

func _process(delta: float) -> void:
	if particles == null:
		return
	var name_now = world.get("light") if world else null
	var wanted: float = AMOUNT.get(name_now if name_now is String else "overcast", 0.0)
	# The fire is lit when the weather turns too (scripts/nordic/weather.gd: the cloud that brings the rain).
	var weather := Weather.active
	if weather != null:
		wanted = maxf(wanted, smoothstep(0.4, 0.8, weather.cloud))
	# A fire is lit or let die over a few seconds, not at once.
	amount = move_toward(amount, wanted, delta / 4.0)
	particles.amount_ratio = amount
	particles.emitting = amount > 0.001
	var at := particles.global_position
	var gust := Wind.gust_now(Vector2(at.x, at.z))
	var downwind := Vector3(Wind.WIND.x, 0.0, Wind.WIND.y)
	process.gravity = downwind * PUSH * (0.3 + 0.7 * gust) + Vector3(0.0, RISE, 0.0)
