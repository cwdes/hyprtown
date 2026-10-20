extends RefCounted
## Bake-time: the land's middle band (DECISIONS 110; research section 2, "the missing middle band"): what lies on the
## ground between the photographs' millimetres and the rocks' metres. Angular granite chips and pebbles on the forest
## floor, round the outcrops and along the shores; fallen twigs, short dead branches and pine cones under the crowns,
## where the needles lie (the field's litter); and a skirt of broken stones on the scree at the fjord wall's foot, in the
## wall's own gneiss (shaders/nordic_cliff.gdshader).
##
## Each piece is small geometry (a chip 16 to 24 triangles, a twig 24 to 40, a cone 30) laid on the height field, sunk
## a little into it and tilted with it, merged per CELL (no MultiMesh in a baked scene) and drawn only near the eye
## (visibility ranges; the pebbles and twigs without shadows, as Book of the Dead's clutter). The chips and the scree's
## stones are drawn in the rock material (shaders/nordic_rock.gdshader: the granite's crystals, lichen, the shore's
## zones and wetness, as the rock beside them); the twigs and cones in a bark material. Nothing lies on a way, a deck,
## a plot or a footprint (Flora.blocked), nothing collides, and the navigation never sees them.
const Layout = preload("res://scripts/nordic/layout.gd")
const Terrain = preload("res://scripts/nordic/terrain.gd")
const Fjord = preload("res://scripts/nordic/fjord.gd")
const Materials = preload("res://scripts/nordic/materials.gd")
const Mesher = preload("res://scripts/nordic/mesher.gd")
const Kit = preload("res://scripts/geometry.gd")

const CELL := 16.0
## How far each kind is drawn (m), and over how many metres it fades out (a dither).
const PEBBLE_REACH := 38.0
const TWIG_REACH := 30.0
const SCREE_REACH := 120.0
const FADE := 6.0
## Scattered over the islands' ground (Flora's area) on this grid (m).
const STEP := 0.5
## The scree's stones as laid by the last build (x, z, radius on the ground, m), for the ground under them to answer
## (scripts/nordic/ground_contact.gd: the fines dark in the gaps round each stone).
static var scree_laid: Array[Vector3] = []

static func build(world: Node3D) -> void:
	var started := Time.get_ticks_msec()
	var root := Node3D.new()
	root.name = "Clutter"
	world.add_child(root)
	var flora: GDScript = load("res://scripts/nordic/flora.gd")
	var f := Terrain.field()
	var random := RandomNumberGenerator.new()
	random.seed = 1041
	var patches := FastNoiseLite.new()
	patches.seed = 313
	patches.frequency = 0.11
	var chips := {}   # cell -> SurfaceTool
	var wood := {}
	var counts := {"chips": 0, "twigs": 0, "cones": 0, "scree": 0}
	var area: Rect2 = flora.ISLANDS_AREA
	var z := area.position.y
	while z < area.end.y:
		var x := area.position.x
		while x < area.end.x:
			var px := x + random.randf_range(-0.5, 0.5) * STEP
			var pz := z + random.randf_range(-0.5, 0.5) * STEP
			x += STEP
			var h := Terrain.height_at(px, pz)
			if h < Layout.SEA_LEVEL + 0.08 or h > 40.0:
				continue
			var n := Terrain.normal_at(px, pz)
			if n.y < 0.6:
				continue
			var k := _index(f, px, pz)
			var masks: Color = f.masks[k]
			var litter: float = f.litter[k] if f.litter.size() > k else 0.0
			var soil := clampf(masks.g + litter * 0.5, 0.0, 1.0)
			var patch := patches.get_noise_2d(px, pz) * 0.5 + 0.5
			var shore := 1.0 - smoothstep(0.5, 2.0, h)
			var roll := random.randf()
			# Chips and pebbles: in patches on the soil and the rock, more along the shore and at a rock's foot.
			var chip_chance := 0.05 + 0.25 * shore * patch + 0.18 * masks.r * patch + 0.06 * soil * patch
			if roll < chip_chance and not flora.blocked(px, pz, -0.5, flora.HALF_WAY + 0.6, true, false):
				var count := 1 + int(random.randf() * 3.0 * (0.4 + patch))
				for c in count:
					var cx := px + random.randf_range(-0.3, 0.3)
					var cz := pz + random.randf_range(-0.3, 0.3)
					var size := lerpf(0.025, 0.14, pow(random.randf(), 2.4)) * (1.0 + 0.6 * shore)
					_lay(chips, _chip(random.randi() % CHIPS), cx, cz, size, size * 0.35, random)
					counts["chips"] += 1
			# Twigs, branches and cones where the needles lie under the crowns.
			if litter > 0.15 and random.randf() < 0.22 * litter and not flora.blocked(px, pz, -0.3, flora.HALF_WAY + 0.4, true, false):
				if random.randf() < 0.6:
					var length := lerpf(0.18, 0.9, pow(random.randf(), 1.8))
					_lay(wood, _twig(random.randi() % TWIGS), px, pz, length, 0.012, random)
					counts["twigs"] += 1
				else:
					for c in 1 + random.randi() % 3:
						_lay(wood, _cone(), px + random.randf_range(-0.25, 0.25), pz + random.randf_range(-0.25, 0.25), 0.055, 0.008, random, true)
						counts["cones"] += 1
		z += STEP
	# The scree at the wall's foot: broken stones of every size down its apron, the big ones nearer the wall (they roll
	# no further than the cone's middle), more and smaller toward its toe; the wall's own gneiss (DECISIONS 131).
	var scree := {}
	var scree_stones := {}
	scree_laid.clear()
	var rocks: GDScript = load("res://scripts/nordic/rocks.gd")
	var cz := Terrain.AREA.position.y + 2.0
	while cz < Terrain.AREA.end.y - 2.0:
		var wall := Fjord.column(cz)
		if wall.scree > 0.3:
			var foot := wall.face_x(wall.scree)
			for k in int(wall.scree * 30.0):
				var reach := random.randf()
				var px := foot + lerpf(-0.5, wall.scree / 0.78 + 2.5, reach)
				var pz := cz + random.randf_range(-0.75, 0.75)
				var h := Terrain.height_at(px, pz)
				if h < Layout.SEA_LEVEL - 0.3 or flora.blocked(px, pz, -1.0, flora.HALF_WAY + 0.6, true, false):
					continue
				if not f.extra[_index(f, px, pz)].x > 0.15:
					continue
				var size := lerpf(0.06, lerpf(1.1, 0.4, reach), pow(random.randf(), 2.0))
				if size > 0.2:
					# The bigger ones are the loose rocks' own small stones, with their baked maps.
					var variant: int = rocks.BOULDERS + rocks.SLABS + random.randi() % rocks.STONES
					var stone := Kit.cached("nordic|rock_loose|%d" % variant, func(): return rocks.loose_mesh(variant)) as ArrayMesh
					_lay(scree_stones, stone, px, pz, size * 0.55, size * 0.12, random)
					scree_laid.append(Vector3(px, pz, size * 0.55))
				else:
					_lay(scree, _chip(random.randi() % CHIPS), px, pz, size, size * 0.15, random)
					scree_laid.append(Vector3(px, pz, size * 0.45))
				counts["scree"] += 1
		cz += 1.5
	_commit(root, "Chips", chips, Materials.rock(), PEBBLE_REACH, false)
	_commit(root, "Wood", wood, Materials.twig(), TWIG_REACH, false)
	_commit(root, "Scree", scree, Materials.cliff_stone(), SCREE_REACH * 0.5, true)
	_commit(root, "ScreeStones", scree_stones, Materials.cliff_kit("rocks"), SCREE_REACH, true)
	print("Nordic clutter: %d chips and pebbles, %d twigs, %d cones, %d stones on the scree, %d ms." % [
		counts["chips"], counts["twigs"], counts["cones"], counts["scree"], Time.get_ticks_msec() - started])

static func _index(f, x: float, z: float) -> int:
	return f.index(roundi((x - Terrain.AREA.position.x) / Terrain.STEP), roundi((z - Terrain.AREA.position.y) / Terrain.STEP))

## Lays `mesh` (about 1 m, or `size` already for wood) at (x, z) on the ground, `size` big, sunk `sink` into it, turned
## at random about the ground's normal (and lying on it).
static func _lay(cells: Dictionary, mesh: ArrayMesh, x: float, z: float, size: float, sink: float, random: RandomNumberGenerator, upright := false) -> void:
	var h := Terrain.height_at(x, z)
	var normal := Terrain.normal_at(x, z)
	var basis := Basis(Vector3.UP, random.randf() * TAU)
	if upright:
		basis = Basis(Vector3.RIGHT, PI * 0.5 * (0.6 + 0.4 * random.randf())) * basis
	var tilt := Vector3.UP.cross(normal)
	if tilt.length() > 0.001:
		basis = Basis(tilt.normalized(), Vector3.UP.angle_to(normal)) * basis
	basis = basis.scaled(Vector3.ONE * size)
	var key := Vector2i(floori(x / CELL), floori(z / CELL))
	if not cells.has(key):
		var st := SurfaceTool.new()
		st.begin(Mesh.PRIMITIVE_TRIANGLES)
		cells[key] = st
	(cells[key] as SurfaceTool).append_from(mesh, 0, Transform3D(basis, Vector3(x, h - sink, z)))

static func _commit(root: Node3D, name: String, cells: Dictionary, material: Material, reach: float, shadows: bool) -> void:
	var group := Node3D.new()
	group.name = name
	root.add_child(group)
	for key: Vector2i in cells:
		var st: SurfaceTool = cells[key]
		var mesh := st.commit()
		mesh.surface_set_material(0, material)
		var instance := MeshInstance3D.new()
		instance.name = "Cell_%d_%d" % [key.x, key.y]
		instance.mesh = mesh
		instance.visibility_range_end = reach
		instance.visibility_range_end_margin = FADE
		instance.visibility_range_fade_mode = GeometryInstance3D.VISIBILITY_RANGE_FADE_SELF
		instance.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON if shadows else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		group.add_child(instance)

# ---- the pieces ------------------------------------------------------------------------------------------------------

const CHIPS := 8
const TWIGS := 6

## A granite chip about 1 m across (scaled down where it is laid): a squat block broken along a few planes, every face
## flat (its normals per face), its masks in the rock material's channels (a little moss low down; UV zero).
static func _chip(variant: int) -> ArrayMesh:
	return Kit.cached("nordic|chip|%d" % variant, func() -> ArrayMesh:
		var random := RandomNumberGenerator.new()
		random.seed = 70 + variant
		# Points on a squashed, lumpy ellipsoid; the chip is their convex hull.
		var points := PackedVector3Array()
		var squash := Vector3(random.randf_range(0.8, 1.2), random.randf_range(0.35, 0.6), random.randf_range(0.6, 0.95))
		for k in 14:
			var phi := acos(1.0 - 2.0 * (k + 0.5) / 14.0)
			var theta := PI * (1.0 + sqrt(5.0)) * k + random.randf() * 0.6
			var d := Vector3(cos(theta) * sin(phi), cos(phi), sin(theta) * sin(phi))
			points.append(d * squash * random.randf_range(0.75, 1.0) * 0.5)
		var st := SurfaceTool.new()
		st.begin(Mesh.PRIMITIVE_TRIANGLES)
		var tris := _hull_triangles(points)
		for tri in tris:
			var a: Vector3 = tri[0]
			var b: Vector3 = tri[1]
			var c: Vector3 = tri[2]
			var normal := (c - a).cross(b - a).normalized()
			for v: Vector3 in [a, b, c]:
				st.set_normal(normal)
				st.set_color(Color(clampf(0.25 - v.y, 0.0, 1.0), 0.0, 0.0, 0.0))
				st.set_uv(Vector2.ZERO)
				st.add_vertex(v)
		return st.commit())

## The convex hull of a few points, as triangles wound clockwise seen from outside (Godot's front faces): every
## triple whose plane has all the points on one side (fine for the 14 points of a chip).
static func _hull_triangles(points: PackedVector3Array) -> Array:
	var tris := []
	var centre := Vector3.ZERO
	for p in points:
		centre += p
	centre /= points.size()
	var count := points.size()
	for i in count:
		for j in range(i + 1, count):
			for k in range(j + 1, count):
				var a := points[i]
				var b := points[j]
				var c := points[k]
				var normal := (b - a).cross(c - a)
				if normal.length() < 1e-6:
					continue
				normal = normal.normalized()
				var front := 0
				var back := 0
				for m in count:
					if m == i or m == j or m == k:
						continue
					var d := normal.dot(points[m] - a)
					if d > 1e-5:
						front += 1
					elif d < -1e-5:
						back += 1
				if front > 0 and back > 0:
					continue
				# Outward: away from the centre. Godot's front face is clockwise seen from outside.
				if normal.dot(a - centre) < 0.0:
					normal = -normal
					var swap := b
					b = c
					c = swap
				tris.append([a, c, b])
	return tris

## A fallen twig or short dead branch, 1 m long along x (scaled by its length where it is laid): a bent, tapering
## round stick of a few segments with a side shoot, lying on the ground.
static func _twig(variant: int) -> ArrayMesh:
	return Kit.cached("nordic|twig|%d" % variant, func() -> ArrayMesh:
		var random := RandomNumberGenerator.new()
		random.seed = 900 + variant
		var st := SurfaceTool.new()
		st.begin(Mesh.PRIMITIVE_TRIANGLES)
		var radius := random.randf_range(0.012, 0.022)
		var points := PackedVector3Array()
		var segments := 5
		var bend := random.randf_range(-0.12, 0.12)
		for k in segments + 1:
			var t := float(k) / segments
			points.append(Vector3(t - 0.5, radius * 0.9 + 0.01 * sin(t * PI), bend * sin(t * PI) + random.randf_range(-0.015, 0.015)))
		_stick(st, points, radius, 0.45)
		# A side shoot from a third of the way along.
		var from := points[2]
		var shoot := PackedVector3Array([from, from + Vector3(0.1, 0.004, 0.08 * signf(random.randf() - 0.5)),
			from + Vector3(0.22, 0.006, 0.15 * signf(random.randf() - 0.5))])
		_stick(st, shoot, radius * 0.55, 0.4)
		st.generate_normals()
		return st.commit())

## A round stick along `points`, `radius` at its start tapering to `tip` of it, five-sided, its bark UV in metres.
static func _stick(st: SurfaceTool, points: PackedVector3Array, radius: float, tip: float) -> void:
	var sides := 5
	var rings := []
	var length := 0.0
	for k in points.size():
		var ahead := (points[mini(k + 1, points.size() - 1)] - points[maxi(k - 1, 0)]).normalized()
		var side := ahead.cross(Vector3.UP).normalized()
		var up := side.cross(ahead).normalized()
		if k > 0:
			length += points[k].distance_to(points[k - 1])
		var r := radius * lerpf(1.0, tip, float(k) / (points.size() - 1))
		var ring := []
		for s in sides:
			var a := TAU * s / sides
			ring.append([points[k] + (side * cos(a) + up * sin(a)) * r, Vector2(float(s) / sides * 0.1, length)])
		rings.append(ring)
	for k in rings.size() - 1:
		for s in sides:
			var a: Array = rings[k][s]
			var b: Array = rings[k][(s + 1) % sides]
			var c: Array = rings[k + 1][(s + 1) % sides]
			var d: Array = rings[k + 1][s]
			for v: Array in [a, b, c, a, c, d]:
				st.set_uv(v[1])
				st.add_vertex(v[0])

## A pine cone about 1 m long (scaled to 5 cm), lying on its side: a tapering egg of scale rings, every ring of scales
## a little offset.
static func _cone() -> ArrayMesh:
	return Kit.cached("nordic|cone", func() -> ArrayMesh:
		var st := SurfaceTool.new()
		st.begin(Mesh.PRIMITIVE_TRIANGLES)
		var rings := 6
		var sides := 6
		var grid := []
		for k in rings + 1:
			var t := float(k) / rings
			var r := 0.36 * sin(PI * clampf(t * 0.95 + 0.05, 0.0, 1.0)) * (1.0 - 0.35 * t)
			var row := []
			for s in sides:
				var a := TAU * (s + 0.5 * (k % 2)) / sides
				var bump := 1.0 + 0.18 * ((k + s) % 2)
				row.append(Vector3(t - 0.5, 0.3 + sin(a) * r * bump, cos(a) * r * bump))
			grid.append(row)
		for k in rings:
			for s in sides:
				var a: Vector3 = grid[k][s]
				var b: Vector3 = grid[k][(s + 1) % sides]
				var c: Vector3 = grid[k + 1][(s + 1) % sides]
				var d: Vector3 = grid[k + 1][s]
				for v: Vector3 in [a, c, b, a, d, c]:
					st.set_uv(Vector2(float(s) / sides, float(k) / rings) * 0.2)
					st.add_vertex(v)
		st.generate_normals()
		return st.commit())
