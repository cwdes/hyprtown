extends RefCounted
## Bake-time: the waterfall off the fjord's wall behind Builder's hall (Layout.FALLS_TOP to FALLS_FOOT): the river in
## its notch on the land on top, the fall itself, its spray and its mist. The wall's alcove for it, the rock wetted by
## its spray (fjord.gd, terrain.gd) and the white churn of its plunge pool (shaders/nordic_sea.gdshader, from
## `landing()`) are drawn with the rock and the sea.
##
##   - The fall: a main sheet and two thinner strands beside it, each leaving the lip and falling free until the rock
##     catches it, then pouring down the face (fjord.gd's column at its line) a little clear of it, fanning out as it
##     falls. shaders/nordic_falls.gdshader streaks it, white where it is torn and where it hits rock, faster lower down.
##   - A veil of spray in front of the lower fall, thin and soft (the same shader, as a veil).
##   - White water where it lands: a heaving mound of churned foam over the pool, boiling at the heart and carried
##     out in torn sheets (shaders/nordic_churn.gdshader), a low curtain of water thrown back up where each ribbon
##     strikes (the falls' shader as `veil` 2), with puffs of spray thrown up off it; the sea carries its foam on along
##     the pool's own flow (scripts/nordic/pool_flow.gd, shaders/nordic_sea.gdshader).
##   - Mist: soft clouds of spray drifting up and out from the pool and off the lower fall (particles with a cloud's
##     texture, baked as CPU particles), and a FogVolume round them where the quality preset turns volumetric fog on.
## All motion is the shaders' and the particles' own; nothing runs a script.
const Layout = preload("res://scripts/nordic/layout.gd")
const Fjord = preload("res://scripts/nordic/fjord.gd")

const ROWS := 80
const COLUMNS := 12
## How fast the water leaves the lip (m/s) and falls (m/s2).
const LAUNCH := 1.8
const GRAVITY := 9.8
## How far clear of the rock the water runs where the rock has caught it.
const CLEAR := 0.45

## The strands: [z offset of the lip from the fall's line (m), width at the lip, width at the foot, where it starts
## (m below the lip: the side strands spill from ledges), opacity, how far it wanders across the face as it falls (m),
## the wander's phase]. One dominant fall (art_direction.md action 15: a hierarchy of shapes, not three equal stripes):
## the river leaves the lip as one wide sheet that fans out as it falls; a narrower ribbon spills from a ledge a few
## metres down on one side, close to it, and a thin one much lower on the other, farther off, so the spacing is
## uneven; two threads more from ledges further out, fainter still. The first is the main fall: its foot is the plunge
## pool's centre (landing()).
const STRANDS := [
	[0.2, Layout.FALLS_WIDTH * 0.62, Layout.FALLS_WIDTH * 0.95, 0.0, 1.0, 0.7, 0.0],
	[-Layout.FALLS_WIDTH * 0.42, Layout.FALLS_WIDTH * 0.17, Layout.FALLS_WIDTH * 0.34, 5.0, 0.8, 1.1, 2.1],
	[Layout.FALLS_WIDTH * 0.62, Layout.FALLS_WIDTH * 0.09, Layout.FALLS_WIDTH * 0.2, 16.0, 0.65, 0.9, 4.0],
	[-Layout.FALLS_WIDTH * 0.5 - 2.4, 0.9, 2.4, 9.0, 0.55, 0.6, 1.0],
	[Layout.FALLS_WIDTH * 0.5 + 3.0, 0.7, 2.0, 22.0, 0.5, 0.5, 3.0],
]
## The falls' own light (the shader's `glow`) and its white water's colour: dim enough that by day the falls stays
## under the warm windows in value (ART_DIRECTION, the light and value hierarchy: windows, lanterns, then the falls),
## where at full white it was the brightest thing behind Builder's hall.
const GLOW := 0.06
const FOAM := Color(0.74, 0.77, 0.79)

static var _streaks: NoiseTexture2D
static var _cloud: ImageTexture

static func clear_caches() -> void:
	_streaks = null
	_cloud = null

## Long streaks down a tall tile, for the water.
static func streaks() -> NoiseTexture2D:
	if _streaks:
		return _streaks
	var noise := FastNoiseLite.new()
	noise.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	noise.seed = 88
	noise.frequency = 0.03
	noise.fractal_type = FastNoiseLite.FRACTAL_FBM
	noise.fractal_octaves = 5
	var texture := NoiseTexture2D.new()
	texture.width = 128
	texture.height = 512
	texture.seamless = true
	texture.generate_mipmaps = true
	texture.noise = noise
	_streaks = texture
	return texture

## A soft cloud of spray: noise inside a round falloff, white with the cloud in its alpha.
static func cloud() -> ImageTexture:
	if _cloud:
		return _cloud
	var size := 128
	var noise := FastNoiseLite.new()
	noise.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	noise.seed = 91
	noise.frequency = 0.035
	noise.fractal_type = FastNoiseLite.FRACTAL_FBM
	noise.fractal_octaves = 4
	var image := Image.create(size, size, false, Image.FORMAT_RGBA8)
	for y in size:
		for x in size:
			var d := Vector2(x + 0.5 - size * 0.5, y + 0.5 - size * 0.5).length() / (size * 0.5)
			var falloff := pow(clampf(1.0 - d, 0.0, 1.0), 1.6)
			var n := noise.get_noise_2d(x, y) * 0.5 + 0.5
			var a := clampf(falloff * (0.35 + 1.1 * n * n), 0.0, 1.0)
			image.set_pixel(x, y, Color(1.0, 1.0, 1.0, a))
	image.generate_mipmaps()
	_cloud = ImageTexture.create_from_image(image)
	return _cloud

static func material(opacity: float, deep: Color, veil: float) -> ShaderMaterial:
	var result := ShaderMaterial.new()
	result.shader = load("res://shaders/nordic_falls.gdshader")
	result.set_shader_parameter("streaks", streaks())
	result.set_shader_parameter("opacity", opacity)
	result.set_shader_parameter("deep_color", deep)
	result.set_shader_parameter("veil", veil)
	result.set_shader_parameter("lip_height", Layout.FALLS_TOP.y)
	result.set_shader_parameter("glow", GLOW)
	result.set_shader_parameter("foam", FOAM)
	return result

## The rim's edge where the river comes over (in the wall's notch).
static func lip() -> Vector3:
	var top := Layout.FALLS_TOP
	var wall := Fjord.column(top.z)
	return Vector3(wall.top_x + 0.2, wall.top - 0.1, top.z)

## How far out from the lip the water has got when it has fallen `drop` metres, falling free.
static func free_x(drop: float) -> float:
	return LAUNCH * sqrt(2.0 * maxf(drop, 0.0) / GRAVITY)

## Where the main sheet's middle meets the sea: the plunge pool's centre (the sea shader's churn is round it).
static func landing() -> Vector3:
	var at := _strand_point(STRANDS[0], 1.0, 0.5)
	return Vector3(at.x, 0.0, at.z)

## A point of a strand: `s` 0 at its start to 1 at the sea, `u` 0..1 across it.
static func _strand_point(strand: Array, s: float, u: float) -> Vector3:
	var top := lip()
	var foot := Layout.FALLS_FOOT
	var start: float = strand[3]
	var drop := lerpf(start, top.y - foot.y + 0.4, s)
	var y := top.y - drop
	var along := clampf(drop / (top.y - foot.y), 0.0, 1.0)
	var width := lerpf(float(strand[1]), float(strand[2]), pow(along, 0.8))
	# The ribbons part as they fall (each moves out from the line a little more), and wander across the face.
	var wander := float(strand[5]) * sin(along * 6.5 + float(strand[6])) * smoothstep(0.0, 0.35, along)
	var z := lerpf(top.z, foot.z, along) + float(strand[0]) * (1.0 + 0.6 * along) + wander + (u - 0.5) * width
	var face := Fjord.column(snappedf(z, 0.25)).face_x(y)
	# Thicker in its middle than at its torn edges.
	var bulge := 0.3 * (1.0 - absf(u - 0.5) * 2.0)
	var x := maxf(face + CLEAR + bulge, top.x + free_x(drop) + bulge)
	return Vector3(x, y, z)

static func build(world: Node3D) -> void:
	var root := Node3D.new()
	root.name = "Falls"
	world.add_child(root)
	var top := lip()
	var index := 0
	for strand: Array in STRANDS:
		var mesh := _sheet(strand, 0.0)
		var sheet := MeshInstance3D.new()
		sheet.name = "Sheet%d" % index
		sheet.mesh = mesh
		sheet.material_override = material(float(strand[4]), Color(0.17, 0.21, 0.22), 0.0)
		sheet.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		root.add_child(sheet)
		index += 1
	# The veil of spray over the lower fall, a little in front of it and wider: thin, so the water and the rock read
	# through it up close.
	var veil := MeshInstance3D.new()
	veil.name = "Veil"
	veil.mesh = _sheet([0.0, Layout.FALLS_WIDTH * 1.4, Layout.FALLS_WIDTH * 2.6, 26.0, 1.0, 0.0, 0.0], 1.6)
	veil.material_override = material(0.28, Color(0.6, 0.64, 0.66), 1.0)
	veil.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	root.add_child(veil)
	# The river in its notch, sliding to the lip.
	root.add_child(_river(top))
	# Mist: clouds of spray rising from the pool and off the lower fall, drifting up the face and out over the pool
	# and the channel, not on over Builder's island (whose shore is a dozen metres east of the pool).
	var pool := landing()
	# Thin enough that the falling water, the churn and the rock round the pool read through it from a few metres off.
	root.add_child(_mist("Mist", pool + Vector3(1.0, 1.5, 0.0), 12, Vector3(3.5, 1.0, 5.5), Vector2(3.5, 7.5), 9.0, 0.12))
	root.add_child(_mist("Spray", pool + Vector3(0.6, 12.0, 0.0), 7, Vector3(1.5, 10.0, 4.0), Vector2(3.0, 6.0), 7.0, 0.12))
	# White water where it lands: a heaving mound of churned foam over the pool (shaders/nordic_churn.gdshader), and
	# puffs of spray boiling up off it and sinking back, low over the water.
	root.add_child(_churn(pool + Vector3(1.2, 0.04, 0.0)))
	# Where the three ribbons strike the pool, a low curtain of water thrown back up off the impact, white and torn.
	for k in 3:
		root.add_child(_curtain(STRANDS[k], k))
	root.add_child(_puffs("ChurnSpray", pool + Vector3(1.4, 0.6, 0.0), 22, Vector3(2.4, 0.3, 3.4), Vector2(2.5, 5.0), 3.2, 0.42))
	root.add_child(_fog("MistVolume", pool + Vector3(2.5, 4.0, 0.0), Vector3(15.0, 12.0, 22.0), 0.035))
	root.add_child(_fog("SprayVolume", pool + Vector3(2.0, 18.0, 0.0), Vector3(10.0, 34.0, 13.0), 0.02))
	print("Nordic falls: %.0f m from the lip to the pool, %d strands." % [top.y, STRANDS.size()])

## How far the churn's white water reaches from where the water lands (m).
const CHURN_RADIUS := 7.5

## The churn: a disc of rings round where the falls land, out to CHURN_RADIUS. UV x how far out (0..1), y round it.
static func _churn(at: Vector3) -> MeshInstance3D:
	var rings := 14
	var sides := 56
	var vertices := PackedVector3Array()
	var uvs := PackedVector2Array()
	var normals := PackedVector3Array()
	var indices := PackedInt32Array()
	for r in rings + 1:
		var t := float(r) / rings
		# Rings closer together at the heart, where the mound heaves most.
		var radius := CHURN_RADIUS * pow(t, 1.3)
		for k in sides + 1:
			var a := TAU * k / sides
			vertices.append(Vector3(cos(a) * radius, 0.0, sin(a) * radius))
			uvs.append(Vector2(t, float(k) / sides))
			normals.append(Vector3.UP)
	for r in rings:
		for k in sides:
			var a := r * (sides + 1) + k
			var b := a + sides + 1
			indices.append_array(PackedInt32Array([a, a + 1, b, a + 1, b + 1, b]))
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = vertices
	arrays[Mesh.ARRAY_NORMAL] = normals
	arrays[Mesh.ARRAY_TEX_UV] = uvs
	arrays[Mesh.ARRAY_INDEX] = indices
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	mesh.custom_aabb = AABB(Vector3(-CHURN_RADIUS, -0.5, -CHURN_RADIUS), Vector3(CHURN_RADIUS * 2.0, 1.5, CHURN_RADIUS * 2.0))
	var material := ShaderMaterial.new()
	material.shader = load("res://shaders/nordic_churn.gdshader")
	# (The sea's own foam noise; sea.gd preloads this script, so it is loaded here, not preloaded.)
	material.set_shader_parameter("foam_noise", load("res://scripts/nordic/sea.gd").foam_noise())
	# Its white water under the windows in value too, as the fall's (GLOW, FOAM).
	material.set_shader_parameter("foam", Color(0.82, 0.85, 0.86))
	material.set_shader_parameter("glow", 0.14)
	var churn := MeshInstance3D.new()
	churn.name = "Churn"
	churn.mesh = mesh
	churn.material_override = material
	churn.position = at
	churn.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	return churn

## The curtain thrown up where `strand` strikes the pool: a low band round its foot (an arc out from the wall, a little
## wider than the water), leaning outward as it rises, drawn by nordic_falls.gdshader as thrown water (`veil` 2).
## UV x along the band (0..1), y height over the water (m).
static func _curtain(strand: Array, index: int) -> MeshInstance3D:
	var foot := _strand_point(strand, 1.0, 0.5)
	var half := float(strand[2]) * 0.5 + 0.9
	var out := 1.5
	var height := 2.8 if index == 0 else 2.2
	var columns := 24
	var rows := 6
	var vertices := PackedVector3Array()
	var uvs := PackedVector2Array()
	var colors := PackedColorArray()
	var normals := PackedVector3Array()
	var indices := PackedInt32Array()
	for r in rows + 1:
		var t := float(r) / rows
		var y := t * height
		var spread := 1.0 + 0.45 * t
		for c in columns + 1:
			var a := lerpf(-PI * 0.62, PI * 0.62, float(c) / columns)
			var radial := Vector3(cos(a), 0.0, sin(a))
			var at := Vector3(foot.x + 0.3 + radial.x * out * spread, y - 0.1, foot.z + radial.z * half * spread)
			vertices.append(at)
			uvs.append(Vector2(float(c) / columns, y))
			colors.append(Color(1.0, 0.0, 0.0, 1.0))
			normals.append((radial + Vector3(0.0, 0.3, 0.0)).normalized())
	for r in rows:
		for c in columns:
			var a := r * (columns + 1) + c
			var b := a + 1
			var d := a + columns + 1
			var e := d + 1
			# Both faces (the shader draws fronts only): seen from the pool and, through the gaps, from behind.
			indices.append_array(PackedInt32Array([a, d, b, b, d, e, a, b, d, b, e, d]))
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = vertices
	arrays[Mesh.ARRAY_NORMAL] = normals
	arrays[Mesh.ARRAY_TEX_UV] = uvs
	arrays[Mesh.ARRAY_COLOR] = colors
	arrays[Mesh.ARRAY_INDEX] = indices
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	var curtain := MeshInstance3D.new()
	curtain.name = "Curtain%d" % index
	curtain.mesh = mesh
	curtain.material_override = material(0.75 if index == 0 else 0.5, Color(0.5, 0.56, 0.58), 2.0)
	curtain.material_override.set_shader_parameter("curtain_height", 2.0 if index == 0 else 1.4)
	curtain.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	return curtain

## Puffs of spray off the churn: thick little clouds thrown up off the white water that slow at once, swell and sink
## back as they thin (a short life, so they read as bursts, not drifting mist).
static func _puffs(label: String, at: Vector3, amount: int, box: Vector3, size: Vector2, lifetime: float, opacity: float) -> GPUParticles3D:
	var particles := _mist(label, at, amount, box, size, lifetime, opacity)
	var process := particles.process_material as ParticleProcessMaterial
	process.direction = Vector3(0.35, 1.0, 0.0)
	process.spread = 55.0
	process.initial_velocity_min = 1.2
	process.initial_velocity_max = 2.6
	process.gravity = Vector3(0.05, -0.35, 0.0)
	process.damping_min = 1.1
	process.damping_max = 1.6
	process.angular_velocity_min = -10.0
	process.angular_velocity_max = 10.0
	var grow := Curve.new()
	grow.add_point(Vector2(0, 0.35))
	grow.add_point(Vector2(0.4, 0.9))
	grow.add_point(Vector2(1, 1.3))
	var grow_texture := CurveTexture.new()
	grow_texture.curve = grow
	process.scale_curve = grow_texture
	var fade := Gradient.new()
	fade.set_color(0, Color(1, 1, 1, 0.0))
	fade.set_color(1, Color(1, 1, 1, 0.0))
	fade.add_point(0.1, Color(1, 1, 1, opacity))
	fade.add_point(0.45, Color(1, 1, 1, opacity * 0.55))
	var fade_texture := GradientTexture1D.new()
	fade_texture.gradient = fade
	process.color_ramp = fade_texture
	return particles

## A strand as a sheet of quads: rows from its start to the sea, columns across it. UV: x across (0..1), y how far
## below the lip (m); COLOR.r how far it has fallen (0..1), COLOR.g where the rock has caught it (white water).
static func _sheet(strand: Array, forward: float) -> ArrayMesh:
	var top := lip()
	var vertices := PackedVector3Array()
	var uvs := PackedVector2Array()
	var colors := PackedColorArray()
	var normals := PackedVector3Array()
	var indices := PackedInt32Array()
	for r in ROWS + 1:
		var s := float(r) / ROWS
		for c in COLUMNS + 1:
			var u := float(c) / COLUMNS
			var p := _strand_point(strand, s, u)
			var free := top.x + free_x(top.y - p.y)
			var caught := smoothstep(0.2, -0.4, free - (p.x - CLEAR))
			p.x += forward * (0.4 + s)
			vertices.append(p)
			uvs.append(Vector2(u, top.y - p.y))
			colors.append(Color(clampf((top.y - p.y) / top.y, 0.0, 1.0), caught, 0.0, 1.0))
			normals.append(Vector3.RIGHT)
	for r in ROWS:
		for c in COLUMNS:
			var a := r * (COLUMNS + 1) + c
			var b := a + 1
			var d := a + COLUMNS + 1
			var cc := d + 1
			# Clockwise seen from the east, its front (+z is to the left, down is the next row).
			indices.append_array(PackedInt32Array([a, d, b, b, d, cc]))
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = vertices
	arrays[Mesh.ARRAY_NORMAL] = normals
	arrays[Mesh.ARRAY_TEX_UV] = uvs
	arrays[Mesh.ARRAY_COLOR] = colors
	arrays[Mesh.ARRAY_INDEX] = indices
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	return mesh

## The river on the land on top: a ribbon of water in the notch's channel, sliding east to the lip.
static func _river(top: Vector3) -> MeshInstance3D:
	var vertices := PackedVector3Array()
	var uvs := PackedVector2Array()
	var colors := PackedColorArray()
	var normals := PackedVector3Array()
	var indices := PackedInt32Array()
	var steps := 24
	var length := 34.0
	for r in steps + 1:
		var back := length * (1.0 - float(r) / steps)
		for c in 2:
			var z := top.z + (c - 0.5) * Layout.FALLS_WIDTH * 0.85
			var x := top.x - 0.2 - back
			vertices.append(Vector3(x, top.y + 0.12 + back * 0.02, z))
			uvs.append(Vector2(c, -back))
			colors.append(Color(0.0, 0.0, 0.0, 1.0))
			normals.append(Vector3.UP)
	for r in steps:
		var a := r * 2
		# Both faces (the shader draws fronts only).
		indices.append_array(PackedInt32Array([a, a + 1, a + 2, a + 1, a + 3, a + 2, a, a + 2, a + 1, a + 1, a + 2, a + 3]))
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = vertices
	arrays[Mesh.ARRAY_NORMAL] = normals
	arrays[Mesh.ARRAY_TEX_UV] = uvs
	arrays[Mesh.ARRAY_COLOR] = colors
	arrays[Mesh.ARRAY_INDEX] = indices
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	var river := MeshInstance3D.new()
	river.name = "River"
	river.mesh = mesh
	river.material_override = material(0.9, Color(0.1, 0.13, 0.13), 0.0)
	river.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	return river

## Mist: soft clouds (a cloud's texture, lit by the sky and the sun like everything else) rising slowly from a box
## and drifting up and a little east, over the pool, growing and thinning as they go.
static func _mist(label: String, at: Vector3, amount: int, box: Vector3, size: Vector2, lifetime: float, opacity: float) -> GPUParticles3D:
	var particles := GPUParticles3D.new()
	particles.name = label
	particles.position = at
	particles.amount = amount
	particles.lifetime = lifetime
	particles.preprocess = lifetime
	particles.visibility_aabb = AABB(Vector3(-30, -10, -30), Vector3(60, 60, 60))
	particles.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var process := ParticleProcessMaterial.new()
	process.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_BOX
	process.emission_box_extents = box
	process.direction = Vector3(0.5, 1.0, 0.0)
	process.spread = 40.0
	process.initial_velocity_min = 0.5
	process.initial_velocity_max = 1.4
	process.gravity = Vector3(0.04, 0.22, 0.0)
	process.damping_min = 0.15
	process.damping_max = 0.35
	process.angle_min = 0.0
	process.angle_max = 360.0
	process.angular_velocity_min = -6.0
	process.angular_velocity_max = 6.0
	process.scale_min = size.x / size.y
	process.scale_max = 1.0
	var grow := Curve.new()
	grow.add_point(Vector2(0, 0.55))
	grow.add_point(Vector2(1, 1.25))
	var grow_texture := CurveTexture.new()
	grow_texture.curve = grow
	process.scale_curve = grow_texture
	var fade := Gradient.new()
	fade.set_color(0, Color(1, 1, 1, 0.0))
	fade.set_color(1, Color(1, 1, 1, 0.0))
	fade.add_point(0.18, Color(1, 1, 1, opacity))
	fade.add_point(0.55, Color(1, 1, 1, opacity * 0.6))
	var fade_texture := GradientTexture1D.new()
	fade_texture.gradient = fade
	process.color_ramp = fade_texture
	particles.process_material = process
	var quad := QuadMesh.new()
	quad.size = Vector2(size.y, size.y)
	var puff := StandardMaterial3D.new()
	puff.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	puff.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
	puff.vertex_color_use_as_albedo = true
	puff.albedo_color = Color(0.9, 0.93, 0.95)
	puff.albedo_texture = cloud()
	# Cheap light: no shadows to look up, no specular, no soft edges against the rock (a cloud this soft needs none).
	puff.specular_mode = BaseMaterial3D.SPECULAR_DISABLED
	puff.disable_receive_shadows = true
	puff.roughness = 1.0
	puff.distance_fade_mode = BaseMaterial3D.DISTANCE_FADE_PIXEL_ALPHA
	puff.distance_fade_min_distance = 1.0
	puff.distance_fade_max_distance = 8.0
	quad.material = puff
	particles.draw_pass_1 = quad
	return particles

## Volumetric mist (drawn where the quality preset turns volumetric fog on).
static func _fog(label: String, at: Vector3, size: Vector3, density: float) -> FogVolume:
	var mist := FogVolume.new()
	mist.name = label
	mist.position = at
	mist.size = size
	mist.shape = RenderingServer.FOG_VOLUME_SHAPE_ELLIPSOID
	var fog := FogMaterial.new()
	fog.density = density
	fog.albedo = Color("eef2f4")
	fog.height_falloff = 0.1
	fog.edge_fade = 0.7
	mist.material = fog
	return mist
