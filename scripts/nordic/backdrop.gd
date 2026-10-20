extends RefCounted
## Bake-time: the land beyond the walkable world, out to the horizon. A coarse height field (STEP metres): the fjord's
## cliff running on north and south past the detailed ground and the land on top of it, the first range of mountains
## round the fjord, and the open sea to the east with a few low islands far out. Where the detailed ground is
## (Terrain.AREA) the coarse field takes its heights at the seam and is not drawn inside, so the two meet. Beyond it the
## farther ranges stand in value planes (LOOK_PLAYBOOK action 9; 02, 03, 06): RANGES, each a ring of jagged peaks at its
## own distance (a polar strip, so its skyline is as fine far off as near), each further one higher in the view than
## the one in front, so it shows over it, and each paler and bluer (shaders/nordic_far.gdshader draws its own aerial
## perspective by plane, COLOR.r its plane), with a band of mist at its foot. Across the open sea to the east the
## ranges stand farther and lower. No colliders: nobody can get there.
const Layout = preload("res://scripts/nordic/layout.gd")
const Terrain = preload("res://scripts/nordic/terrain.gd")
const Fjord = preload("res://scripts/nordic/fjord.gd")
const Materials = preload("res://scripts/nordic/materials.gd")

const HALF := 2600.0
const STEP := 12.0
const CHUNKS := 8

## The farther ranges, in planes behind the first (the height field's): [distance of the crest from the middle (m),
## half its depth (m), peak height (m), how much lower across the open sea (a share), noise frequency (1/m), seed].
## Each one's peaks stand a little higher in the view than the plane before (about 6 to 11 degrees from the decks).
const RANGES := [
	[1950.0, 380.0, 400.0, 0.75, 1.0 / 420.0, 7101],
	[3050.0, 420.0, 720.0, 0.9, 1.0 / 560.0, 7202],
]
## A polar strip's bearings and its steps from front to back.
const RANGE_BEARINGS := 1440
const RANGE_STEPS := 36

static func build(world: Node3D) -> void:
	var ridges := FastNoiseLite.new()
	ridges.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	ridges.seed = 3101
	ridges.frequency = 1.0 / 700.0
	ridges.fractal_type = FastNoiseLite.FRACTAL_RIDGED
	ridges.fractal_octaves = 5
	ridges.fractal_gain = 0.5
	var islets := FastNoiseLite.new()
	islets.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	islets.seed = 3203
	islets.frequency = 1.0 / 160.0
	islets.fractal_type = FastNoiseLite.FRACTAL_FBM
	islets.fractal_octaves = 3
	var count := int(HALF * 2.0 / STEP) + 1
	var heights := PackedFloat32Array()
	heights.resize(count * count)
	# Where the fjord's wall (fjord.gd) is drawn over this land: it is not drawn there itself.
	var covered := PackedByteArray()
	covered.resize(count * count)
	var area := Terrain.AREA
	for j in count:
		var z := -HALF + j * STEP
		var foot := Terrain.cliff_foot(z)
		var band := Terrain.cliff_band(z)
		var wall: Fjord.Column = Fjord.column(z) if z >= Fjord.FAR.x and z <= Fjord.FAR.y else null
		for i in count:
			var x := -HALF + i * STEP
			if area.has_point(Vector2(x, z)):
				heights[j * count + i] = Terrain.height_at(x, z)
				continue
			heights[j * count + i] = height(x, z, foot, band, ridges, islets, wall)
			if wall:
				var top := wall.rock_top(x)
				if top == INF:
					covered[j * count + i] = 1 if wall.top_x - x < Fjord.crown_depth(z) - 1.0 else 0
				elif top > -INF:
					covered[j * count + i] = 1
	var material := ShaderMaterial.new()
	material.shader = load("res://shaders/nordic_far.gdshader")
	material.set_shader_parameter("blotches", Materials.blotches())
	var root := Node3D.new()
	root.name = "Backdrop"
	world.add_child(root)
	var per := (count - 1) / CHUNKS
	var drawn := 0
	for cj in CHUNKS:
		for ci in CHUNKS:
			var i0 := ci * per
			var j0 := cj * per
			var i1 := count - 1 if ci == CHUNKS - 1 else i0 + per
			var j1 := count - 1 if cj == CHUNKS - 1 else j0 + per
			var mesh := _chunk(heights, covered, count, i0, j0, i1, j1, area)
			if mesh == null:
				continue
			mesh.surface_set_material(0, material)
			var instance := MeshInstance3D.new()
			instance.name = "Far_%d_%d" % [ci, cj]
			instance.mesh = mesh
			instance.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			root.add_child(instance)
			drawn += 1
	for index in RANGES.size():
		var strip := MeshInstance3D.new()
		strip.name = "Range_%d" % (index + 2)
		strip.mesh = _range(index)
		strip.mesh.surface_set_material(0, material)
		strip.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		root.add_child(strip)
	print("Nordic backdrop: %d chunks out to %.0f m, %d ranges beyond." % [drawn, HALF, RANGES.size()])

## How open to the sea a bearing is (degrees from north toward east): 1 between about 60 and 120 degrees.
static func open_sea(bearing: float) -> float:
	return smoothstep(35.0, 60.0, bearing) * (1.0 - smoothstep(120.0, 145.0, bearing))

## One of RANGES as a polar strip round the middle: broad glaciated massifs (02, 03, 06: wide steep-sided blocks of
## rock with a few peaks along a craggy crest, not a row of horns), its front rising from under the sea and its back
## falling away. Each massif is a soft lump of low-frequency noise, flat-shouldered at the top, its crest broken by
## ridged noise of small amplitude (a few peaks stand where the ridges run high over a massif's top) and finer crags.
## COLOR.r is its plane (2, 3...) / 4.
static func _range(index: int) -> ArrayMesh:
	var spec: Array = RANGES[index]
	var crest: float = spec[0]
	var depth: float = spec[1]
	var peak: float = spec[2]
	var ridges := FastNoiseLite.new()
	ridges.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	ridges.seed = spec[5]
	ridges.frequency = spec[4]
	ridges.fractal_type = FastNoiseLite.FRACTAL_RIDGED
	ridges.fractal_octaves = 3
	ridges.fractal_gain = 0.45
	var mass := FastNoiseLite.new()
	mass.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	mass.seed = spec[5] + 1
	mass.frequency = spec[4] * 0.45
	mass.fractal_octaves = 2
	var crags := FastNoiseLite.new()
	crags.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	crags.seed = spec[5] + 2
	crags.frequency = spec[4] * 3.2
	crags.fractal_type = FastNoiseLite.FRACTAL_RIDGED
	crags.fractal_octaves = 2
	var columns := RANGE_STEPS + 1
	var vertices := PackedVector3Array()
	var colors := PackedColorArray()
	var plane := Color(float(index + 2) / 4.0, 0.0, 0.0, 1.0)
	for i in RANGE_BEARINGS + 1:
		var bearing := 360.0 * i / RANGE_BEARINGS
		var toward := Vector2(sin(deg_to_rad(bearing)), -cos(deg_to_rad(bearing)))
		var lower := lerpf(1.0, float(spec[3]), open_sea(bearing))
		for j in columns:
			var t := lerpf(-1.0, 1.0, float(j) / RANGE_STEPS)
			var r := crest + t * depth
			var p := toward * r
			var big := mass.get_noise_2dv(p) * 0.5 + 0.5
			var ridge := ridges.get_noise_2dv(p) * 0.5 + 0.5
			# The crest wanders toward and away a little, so the range isn't a ring.
			var shift := (big - 0.5) * 0.5
			var u := t - shift
			var profile := smoothstep(-1.0, -0.1, u) * (1.0 - smoothstep(0.15, 1.0, u))
			# A massif: rising steeply from the valleys between, broad and shouldered at the top.
			var massif := pow(smoothstep(0.28, 0.75, big), 0.75)
			var crag := crags.get_noise_2dv(p) * 0.5 + 0.5
			var h := peak * lower * (0.08 + 0.92 * massif) * (0.55 + 0.36 * ridge + 0.09 * crag) * profile
			vertices.append(Vector3(p.x, maxf(h, 0.0) - 25.0 * (1.0 - profile), p.y))
			colors.append(plane)
	var normals := PackedVector3Array()
	normals.resize(vertices.size())
	var indices := PackedInt32Array()
	for i in RANGE_BEARINGS:
		for j in RANGE_STEPS:
			var a := i * columns + j
			var b := a + 1
			var d := a + columns
			var c := d + 1
			if vertices[a].y < -2.0 and vertices[b].y < -2.0 and vertices[c].y < -2.0 and vertices[d].y < -2.0:
				continue
			indices.append_array(PackedInt32Array([a, d, b, b, d, c]))
	for k in range(0, indices.size(), 3):
		var face := (vertices[indices[k + 1]] - vertices[indices[k]]).cross(vertices[indices[k + 2]] - vertices[indices[k]])
		for m in 3:
			normals[indices[k + m]] += face
	for k in normals.size():
		normals[k] = normals[k].normalized() if normals[k].length() > 0.0 else Vector3.UP
		if normals[k].y < 0.0:
			normals[k] = -normals[k]
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = vertices
	arrays[Mesh.ARRAY_NORMAL] = normals
	arrays[Mesh.ARRAY_COLOR] = colors
	arrays[Mesh.ARRAY_INDEX] = indices
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	return mesh

## The far land at (x, z): the cliff carried on and rising inland (where the fjord's wall is drawn: the land on top of
## it), the mountains round the fjord, islets far east.
static func height(x: float, z: float, foot: float, band: float, ridges: FastNoiseLite, islets: FastNoiseLite, wall: Fjord.Column = null) -> float:
	var h := -16.0
	var u := x - foot
	if wall:
		# East of the rim's edge the wall's face is the land; this coarse field stays under the sea there (a 12 m quad
		# raised under the face would cut out through its hollows).
		if wall.rock_top(x) == INF:
			h = Fjord.plateau(z, wall.top_x - x, wall.top)
	elif u < 6.0:
		var rim := Layout.CLIFF_HEIGHT
		var s := clampf(-u / band, 0.0, 1.0)
		h = maxf(h, 3.0 + (rim - 3.0) * s + maxf(-u - band, 0.0) * 0.32 - maxf(u, 0.0) * 3.0)
	var r := Vector2(x, z).length()
	var bearing := fposmod(rad_to_deg(atan2(x, -z)), 360.0)
	# The sea opens to the east: no mountains between about 50 and 130 degrees, rising either side of that.
	var open := open_sea(bearing)
	var start := lerpf(620.0, 380.0, smoothstep(200.0, 260.0, bearing) * (1.0 - smoothstep(300.0, 340.0, bearing)))
	var ridge := ridges.get_noise_2d(x, z) * 0.5 + 0.5
	var mass := islets.get_noise_2d(x * 0.25 + 900.0, z * 0.25) * 0.5 + 0.5
	# The first range (the nearest value plane, the darkest): a band of jagged massifs rising from the fjord's shore and
	# falling away behind into a valley, where the next range (RANGES) stands clear of it.
	var rise := smoothstep(start, start + 420.0, r) * (1.0 - smoothstep(start + 650.0, start + 1050.0, r)) * (1.0 - open)
	h = maxf(h, -20.0 + rise * (70.0 + 170.0 * pow(mass, 1.3) + 150.0 * ridge * ridge))
	# Low islands far out in the open sea.
	if open > 0.2 and r > 500.0:
		var n := islets.get_noise_2d(x, z)
		if n > 0.45:
			h = maxf(h, (n - 0.45) * 40.0 * open)
	return h

static func _chunk(heights: PackedFloat32Array, covered: PackedByteArray, count: int, i0: int, j0: int, i1: int, j1: int, area: Rect2) -> ArrayMesh:
	var inner := area.grow(-STEP)
	var vertices := PackedVector3Array()
	var normals := PackedVector3Array()
	var indices := PackedInt32Array()
	var columns := i1 - i0 + 1
	var above := false
	for j in range(j0, j1 + 1):
		for i in range(i0, i1 + 1):
			var h := heights[j * count + i]
			above = above or h > -1.0
			vertices.append(Vector3(-HALF + i * STEP, h, -HALF + j * STEP))
			var hx0 := heights[j * count + maxi(i - 1, 0)]
			var hx1 := heights[j * count + mini(i + 1, count - 1)]
			var hz0 := heights[maxi(j - 1, 0) * count + i]
			var hz1 := heights[mini(j + 1, count - 1) * count + i]
			normals.append(Vector3(hx0 - hx1, 2.0 * STEP, hz0 - hz1).normalized())
	if not above:
		return null
	for j in j1 - j0:
		for i in i1 - i0:
			var a := j * columns + i
			var b := a + 1
			var d := a + columns
			var c := d + 1
			var centre := (vertices[a] + vertices[c]) * 0.5
			if inner.has_point(Vector2(centre.x, centre.z)):
				continue
			if vertices[a].y < -2.0 and vertices[b].y < -2.0 and vertices[c].y < -2.0 and vertices[d].y < -2.0:
				continue
			var ka := (j0 + j) * count + i0 + i
			if covered[ka] and covered[ka + 1] and covered[ka + count] and covered[ka + count + 1]:
				continue
			indices.append_array(PackedInt32Array([a, b, d, b, c, d]))
	if indices.is_empty():
		return null
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = vertices
	arrays[Mesh.ARRAY_NORMAL] = normals
	arrays[Mesh.ARRAY_INDEX] = indices
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	return mesh
