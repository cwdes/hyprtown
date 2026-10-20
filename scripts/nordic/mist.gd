extends RefCounted
## Bake-time: the Nordic world's mist and low cloud (02, 03, 04, 06): banks lying low on the fjord north and south of
## the islands and over the open sea round the far islands, long bands of mist along the mountains' feet across the
## water and cloud on their flanks, cloud lying on the cliff's top and drifting on its face. Each bank is a level sheet
## and an upright one or two that turn to face the camera (shaders/nordic_mist.gdshader: soft where they meet land or
## water, thinning as you look along them), merged into one mesh per zone. They keep away from the walkable world and
## the plan's frame, so nothing near is veiled. Their colours follow the light (scripts/nordic/light.gd's `shaders`).
##   Mist > Fjord, Sea, MountainFeet, MountainFlanks, CliffTop, CliffFace, HallVeil (MeshInstance3D, shaders/nordic_mist.gdshader)
const Materials = preload("res://scripts/nordic/materials.gd")
const Terrain = preload("res://scripts/nordic/terrain.gd")

const SHADER := "res://shaders/nordic_mist.gdshader"
## Zones laid out in rectangles: label, centre (x, z), spread (x, z), height (least, most), sheet size (least, most),
## banks, opacity, how far from the islands' middle a bank must be (m).
const AREAS := [
	["Fjord", Vector2(-40.0, -250.0), Vector2(110.0, 80.0), Vector2(2.0, 8.0), Vector2(110.0, 200.0), 6, 0.85, 170.0],
	["Fjord", Vector2(-30.0, 250.0), Vector2(110.0, 80.0), Vector2(2.0, 8.0), Vector2(110.0, 200.0), 6, 0.85, 170.0],
	["CliffTop", Vector2(-165.0, -10.0), Vector2(30.0, 260.0), Vector2(66.0, 96.0), Vector2(80.0, 150.0), 11, 0.75, 0.0],
]
## Zones laid out round the islands' middle: label, bearings (degrees from north toward east: from, to), distance
## (least, most), height (least, most), width (least, most), banks, opacity, and the share of upright bands (the rest
## are level sheets with an upright one or two). The mountains stand round the fjord from about 380 to 620 m out
## (backdrop.gd), the sea opens between about 50 and 130 degrees.
const RINGS := [
	["Sea", Vector2(45.0, 140.0), Vector2(380.0, 1500.0), Vector2(3.0, 22.0), Vector2(180.0, 380.0), 14, 0.8, 0.5],
	["MountainFeet", Vector2(-50.0, 45.0), Vector2(620.0, 1050.0), Vector2(12.0, 70.0), Vector2(320.0, 620.0), 12, 0.95, 0.85],
	["MountainFeet", Vector2(135.0, 320.0), Vector2(450.0, 1050.0), Vector2(12.0, 70.0), Vector2(320.0, 620.0), 16, 0.95, 0.85],
	["MountainFlanks", Vector2(-50.0, 45.0), Vector2(800.0, 1700.0), Vector2(110.0, 380.0), Vector2(280.0, 560.0), 12, 0.85, 0.5],
	["MountainFlanks", Vector2(135.0, 320.0), Vector2(650.0, 1700.0), Vector2(110.0, 380.0), Vector2(280.0, 560.0), 16, 0.85, 0.5],
]
## Banks drifting before the cliff's face (04): along it, well out from the rock (CLIFF_FACE_OUT), at mid-height, clear
## of the hall, the stair, the ledge and the falls' own spray: air between the cliff and the islands, not paint on the
## rock. [least z, most z, least height, most height, banks, opacity]
const CLIFF_FACE := [-150.0, 150.0, 18.0, 58.0, 6, 0.5]
const CLIFF_FACE_OUT := Vector2(14.0, 30.0)
## Kept clear on the face (z ranges): the stair and the ledge, and the hall below the falls.
const FACE_CLEAR := [Vector2(-45.0, 4.0), Vector2(-2.0, 36.0)]
## Wisps between the cliff and the islands (art_direction.md action 11, mist between planes, not on them: the eighteen
## even strips lying on the rock read as stickers from the air): a few soft bodies of unequal size, at unequal heights
## and spacing, well out from the face, so the wall reads in layers behind them. Placed by hand along the cliff
## (z), clear of the ledge and the falls' column. [z, height, length, depth (m), out from the rock (m), opacity]
const CLIFF_WISPS := [[-82.0, 27.0, 85.0, 15.0, 16.0, 0.36], [-61.0, 52.0, 42.0, 9.0, 11.0, 0.26],
	[44.0, 40.0, 90.0, 17.0, 20.0, 0.26], [66.0, 21.0, 58.0, 12.0, 14.0, 0.3], [92.0, 47.0, 36.0, 8.0, 10.0, 0.22]]
## A veil between Builder's hall and the cliff (04; art_direction.md action 3): upright banks lying behind the hall at
## and over its roof, so the roof reads dark against a paler veil and the falls fades into mist before it reaches the
## roofline (from the hall's views the falls stood right on the roof, a tangent). [centre, size (width, height), opacity]
const HALL_VEIL := [[Vector3(-86.0, 17.0, 13.0), Vector2(56.0, 26.0), 0.6], [Vector3(-89.0, 24.0, 20.0), Vector2(40.0, 18.0), 0.45]]
## How much of the mist's depth softness the veil keeps (it lies a few metres before the rock and the trees).
const VEIL_SOFT := 0.5
## Nearer than this (m) the veil fades out (the shader's `near_fade`; the far banks fade from 40 m).
const VEIL_NEAR := 14.0
## How much of the mist's depth softness a wisp keeps (it lies far enough out from the rock to fade softly into it).
const STRIP_SOFT := 0.6
## The islands' middle, and the plan view's frame (nordic.gd's Plan camera) grown a little: no bank lies over them.
const MIDDLE := Vector2(-30.0, -2.0)
const PLAN := Rect2(-150.0, -80.0, 240.0, 160.0)

static func material() -> ShaderMaterial:
	var result := ShaderMaterial.new()
	result.shader = load(SHADER)
	result.set_shader_parameter("noise_texture", Materials.blotches())
	return result

static func build(world: Node3D) -> void:
	var root := Node3D.new()
	root.name = "Mist"
	world.add_child(root)
	var random := RandomNumberGenerator.new()
	random.seed = 9090
	var surfaces := {}
	var banks := 0
	for zone: Array in AREAS:
		var st := _surface(surfaces, zone[0])
		var centre: Vector2 = zone[1]
		var spread: Vector2 = zone[2]
		var placed := 0
		var tries := 0
		while placed < int(zone[5]) and tries < 200:
			tries += 1
			var at := centre + Vector2(random.randf_range(-1.0, 1.0) * spread.x, random.randf_range(-1.0, 1.0) * spread.y)
			if at.distance_to(MIDDLE) < float(zone[7]) or PLAN.has_point(at):
				continue
			_bank(st, random, at, zone[3], zone[4], zone[6], 0.0)
			placed += 1
		banks += placed
	for zone: Array in RINGS:
		var st := _surface(surfaces, zone[0])
		var bearings: Vector2 = zone[1]
		var distances: Vector2 = zone[2]
		for k in int(zone[5]):
			var bearing := deg_to_rad(lerpf(bearings.x, bearings.y, (k + random.randf()) / float(zone[5])))
			var r := random.randf_range(distances.x, distances.y)
			var at := MIDDLE + Vector2(sin(bearing), -cos(bearing)) * r
			_bank(st, random, at, zone[3], zone[4], zone[6], zone[7])
		banks += int(zone[5])
	banks += _cliff_face(_surface(surfaces, "CliffFace"), random)
	# From a random sequence of their own, so every other bank keeps its place.
	banks += _cliff_strips(_surface(surfaces, "CliffFace"))
	for veil: Array in HALL_VEIL:
		_upright(_surface(surfaces, "HallVeil"), veil[0], veil[1], float(banks % 7) / 7.0, veil[2], VEIL_SOFT)
		banks += 1
	var shared := material()
	# The veil is seen from the hall's boardwalk, 25 to 40 m off: it fades out nearer than the far banks do.
	var veil := material()
	veil.set_shader_parameter("near_fade", VEIL_NEAR)
	for label: String in surfaces:
		var mesh := (surfaces[label] as SurfaceTool).commit()
		mesh.surface_set_material(0, veil if label == "HallVeil" else shared)
		var instance := MeshInstance3D.new()
		instance.name = label
		instance.mesh = mesh
		instance.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		instance.gi_mode = GeometryInstance3D.GI_MODE_DISABLED
		# An upright bank turns in the shader, beyond its mesh's bounds: never cull it by them.
		instance.extra_cull_margin = 600.0
		root.add_child(instance)
	print("Nordic mist: %d banks." % banks)

static func _surface(surfaces: Dictionary, label: String) -> SurfaceTool:
	if not surfaces.has(label):
		surfaces[label] = SurfaceTool.new()
		(surfaces[label] as SurfaceTool).begin(Mesh.PRIMITIVE_TRIANGLES)
	return surfaces[label]

## One bank at `at`: a level sheet with an upright one or two over it, or (a share `upright` of the time) a long
## upright band alone.
static func _bank(st: SurfaceTool, random: RandomNumberGenerator, at: Vector2, heights: Vector2, sizes: Vector2, opacity: float, upright: float) -> void:
	var y := random.randf_range(heights.x, heights.y)
	var size := random.randf_range(sizes.x, sizes.y)
	var alpha := opacity * random.randf_range(0.7, 1.0)
	if random.randf() < upright:
		_upright(st, Vector3(at.x, y, at.y), Vector2(size, size * random.randf_range(0.1, 0.18)), random.randf(), alpha)
		return
	_level(st, Vector3(at.x, y, at.y), Vector2(size, size * random.randf_range(0.45, 0.8)), random.randf() * TAU, random.randf(), alpha)
	for k in random.randi_range(1, 2):
		var offset := Vector2(random.randf_range(-0.3, 0.3), random.randf_range(-0.3, 0.3)) * size
		_upright(st, Vector3(at.x + offset.x, y + size * random.randf_range(0.02, 0.08), at.y + offset.y),
			Vector2(size * random.randf_range(0.6, 1.0), size * random.randf_range(0.12, 0.22)), random.randf(), alpha * 0.85)

## Upright banks a few metres out from the cliff's face (where the rock first reaches their height, Terrain).
static func _cliff_face(st: SurfaceTool, random: RandomNumberGenerator) -> int:
	var placed := 0
	var tries := 0
	while placed < int(CLIFF_FACE[4]) and tries < 200:
		tries += 1
		var z := random.randf_range(CLIFF_FACE[0], CLIFF_FACE[1])
		var clear := true
		for span: Vector2 in FACE_CLEAR:
			if z > span.x and z < span.y:
				clear = false
		if not clear:
			continue
		var y := random.randf_range(CLIFF_FACE[2], CLIFF_FACE[3])
		var x := Terrain.cliff_foot(z) + 14.0
		while x > Terrain.cliff_foot(z) - 60.0 and Terrain.height_at(x, z) < y:
			x -= 1.0
		var size := random.randf_range(70.0, 130.0)
		var opacity: float = CLIFF_FACE[5] * random.randf_range(0.7, 1.0)
		_upright(st, Vector3(x + random.randf_range(CLIFF_FACE_OUT.x, CLIFF_FACE_OUT.y), y, z), Vector2(size, size * random.randf_range(0.16, 0.26)), random.randf(), opacity)
		placed += 1
	return placed

## The wisps before the cliff's face (CLIFF_WISPS), each out from where the rock first reaches its height.
static func _cliff_strips(st: SurfaceTool) -> int:
	var placed := 0
	for wisp: Array in CLIFF_WISPS:
		var z: float = wisp[0]
		var y: float = wisp[1]
		var x := Terrain.cliff_foot(z) + 14.0
		while x > Terrain.cliff_foot(z) - 60.0 and Terrain.height_at(x, z) < y:
			x -= 1.0
		_upright(st, Vector3(x + float(wisp[4]), y, z), Vector2(wisp[2], wisp[3]), float(placed) / CLIFF_WISPS.size(), wisp[5], STRIP_SOFT)
		placed += 1
	return placed

## A level sheet of `size` (m) turned by `turn` about Y.
static func _level(st: SurfaceTool, centre: Vector3, size: Vector2, turn: float, seed_value: float, opacity: float) -> void:
	var basis := Basis(Vector3.UP, turn)
	var corners := [Vector2(-1, -1), Vector2(1, -1), Vector2(1, 1), Vector2(-1, 1)]
	var points: Array[Vector3] = []
	for c: Vector2 in corners:
		points.append(centre + basis * Vector3(c.x * size.x * 0.5, 0.0, c.y * size.y * 0.5))
	var uvs := [Vector2(0, 0), Vector2(1, 0), Vector2(1, 1), Vector2(0, 1)]
	for index: int in [0, 1, 2, 0, 2, 3]:
		st.set_color(Color(0.0, seed_value, 0.0, opacity))
		st.set_uv(uvs[index])
		st.set_uv2(Vector2.ZERO)
		st.set_normal(Vector3.UP)
		st.add_vertex(points[index])

## An upright bank of `size` (width, height; m) round `centre`, its corners as offsets the shader turns to the camera.
## `soft` scales the shader's depth softness for it (1 for a bank in the open).
static func _upright(st: SurfaceTool, centre: Vector3, size: Vector2, seed_value: float, opacity: float, soft := 1.0) -> void:
	var offsets := [Vector2(-0.5, -0.5), Vector2(0.5, -0.5), Vector2(0.5, 0.5), Vector2(-0.5, 0.5)]
	var uvs := [Vector2(0, 1), Vector2(1, 1), Vector2(1, 0), Vector2(0, 0)]
	for index: int in [0, 1, 2, 0, 2, 3]:
		st.set_color(Color(1.0, seed_value, 1.0 - soft, opacity))
		st.set_uv(uvs[index])
		st.set_uv2(Vector2(offsets[index].x * size.x, offsets[index].y * size.y))
		st.set_normal(Vector3.UP)
		st.add_vertex(centre)
