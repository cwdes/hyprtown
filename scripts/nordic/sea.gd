extends RefCounted
## Bake-time: the sea round the Nordic world, one plane at y = 0 out to the horizon, drawn by
## shaders/nordic_sea.gdshader (calm, dark green-grey, mirroring what stands round it, foam at the rocks). It has no
## collider: the player can wade or jump into it from any shore, and deeper than knee-deep is put back on the nearest
## solid ground (scripts/behaviors/sea_respawn.gd); the boardwalks are the way across.
const Layout = preload("res://scripts/nordic/layout.gd")
const Falls = preload("res://scripts/nordic/falls.gd")

const SIZE := 7000.0

static func ripples(seed_value: int, frequency: float, strength: float) -> NoiseTexture2D:
	var noise := FastNoiseLite.new()
	noise.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	noise.seed = seed_value
	noise.frequency = frequency
	noise.fractal_type = FastNoiseLite.FRACTAL_FBM
	noise.fractal_octaves = 3
	var texture := NoiseTexture2D.new()
	texture.width = 512
	texture.height = 512
	texture.seamless = true
	texture.as_normal_map = true
	texture.bump_strength = strength
	texture.generate_mipmaps = true
	texture.noise = noise
	return texture

## Foam: a seamless noise of cells and wisps (r) for the lace at the shore and the churn under the falls.
static func foam_noise() -> NoiseTexture2D:
	var noise := FastNoiseLite.new()
	noise.noise_type = FastNoiseLite.TYPE_CELLULAR
	noise.seed = 311
	noise.frequency = 0.035
	noise.cellular_return_type = FastNoiseLite.RETURN_DISTANCE2_SUB
	noise.fractal_type = FastNoiseLite.FRACTAL_FBM
	noise.fractal_octaves = 3
	noise.domain_warp_enabled = true
	noise.domain_warp_amplitude = 18.0
	var texture := NoiseTexture2D.new()
	texture.width = 256
	texture.height = 256
	texture.seamless = true
	texture.normalize = true
	texture.generate_mipmaps = true
	texture.noise = noise
	return texture

static func material() -> ShaderMaterial:
	var result := ShaderMaterial.new()
	result.shader = load("res://shaders/nordic_sea.gdshader")
	result.set_shader_parameter("ripples_a", ripples(301, 0.012, 9.0))
	result.set_shader_parameter("ripples_b", ripples(307, 0.03, 6.0))
	result.set_shader_parameter("foam_noise", foam_noise())
	result.set_shader_parameter("falls_foot", Falls.landing())
	result.set_shader_parameter("sea_level", Layout.SEA_LEVEL)
	# The cliff in the reflection where the trace through the screen misses it (the shader's `cliff_*`): a wall half
	# way up its slope, as high as its rim.
	result.set_shader_parameter("cliff_x", Layout.CLIFF_FOOT - 12.0)
	result.set_shader_parameter("cliff_height", Layout.CLIFF_HEIGHT)
	return result

static func build(world: Node3D) -> MeshInstance3D:
	var plane := PlaneMesh.new()
	plane.size = Vector2(SIZE, SIZE)
	plane.subdivide_width = 31
	plane.subdivide_depth = 31
	var sea := MeshInstance3D.new()
	sea.name = "Sea"
	sea.mesh = plane
	sea.material_override = material()
	sea.position = Vector3(0.0, Layout.SEA_LEVEL, 0.0)
	sea.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	world.add_child(sea)
	return sea
