extends RefCounted
## Builds one costume as a single skinned ArrayMesh with a surface per material: shapes go in, a body's
## worth of vertices (positions, smooth normals, tangents, UVs in metres, four bone weights) come out.
##
## Two ways to skin a shape:
##  * `rigid("forearm.L")`: weight 1 on one bone. Shapes are given in the mannequin's T-pose coordinates
##    and `frame` (the bone's delta) carries them into the stance. Armour, boots, props on a belt.
##  * `soft(callable)`: shapes are given in the stance; the callable maps a stance position to a weight
##    list (see Rig). Robes, sleeves, cloaks: cloth that has to follow several bones at once.
##
## Orientation convention (why `flip` is rarely needed): a grid's columns run around a ring and its rows
## run along the shape; the outward normal is columns x rows. Rings are wound from +Z toward +X.
const Rig = preload("res://scripts/characters/rig.gd")
## UV modes for `grid`: metres along both axes, 0..1 across the whole patch, or metres along the rows
## and 0..1 across (a band of embroidery).
enum UV { METRES, UNIT, BAND }

class Surface extends RefCounted:
	var material: Material
	var vertices := PackedVector3Array()
	var normals := PackedVector3Array()
	var tangents := PackedFloat32Array()
	var colors := PackedColorArray()
	var uvs := PackedVector2Array()
	var bones := PackedInt32Array()
	var weights := PackedFloat32Array()
	var indices := PackedInt32Array()

var rig
## False for a prop that stands beside the skeleton: its mesh carries no bones or weights.
var skinned := true
var surfaces: Array[Surface] = []
var _by_material := {}
var _current: Surface
## Shapes are authored in these coordinates and carried into the stance by this transform.
var frame := Transform3D.IDENTITY
var _bone := -1
var _weigh := Callable()
## Vertex colour for the shapes that follow (materials opt in with vertex_color_use_as_albedo).
var tint := Color.WHITE
var tint_fn := Callable()

func _init(skeleton_rig = null) -> void:
	rig = skeleton_rig

## A basis that turns `axis` (Y by default) toward `dir`: lays a flat shape against a curved one.
static func aim(dir: Vector3, axis: Vector3 = Vector3.UP) -> Basis:
	var d := dir.normalized()
	if axis.is_equal_approx(d):
		return Basis.IDENTITY
	if axis.is_equal_approx(-d):
		return Basis(axis.cross(Vector3.RIGHT if absf(axis.x) < 0.9 else Vector3.BACK).normalized(), PI)
	return Basis(Quaternion(axis, d))

static func at(origin: Vector3, basis: Basis = Basis.IDENTITY) -> Transform3D:
	return Transform3D(basis, origin)

# ---- state ------------------------------------------------------------------------------

func use(material: Material) -> void:
	var key := material.get_instance_id()
	if not _by_material.has(key):
		var surface := Surface.new()
		surface.material = material
		surfaces.append(surface)
		_by_material[key] = surface
	_current = _by_material[key]

func rigid(bone: String, in_tpose: bool = true) -> void:
	_bone = rig.id(bone)
	_weigh = Callable()
	frame = rig.delta[_bone] if in_tpose else Transform3D.IDENTITY

## `tpose_bone` names a bone whose T-pose coordinates the shapes are given in (a hood authored around
## an upright head); without it shapes are given in the stance.
func soft(weigh: Callable, tpose_bone: String = "") -> void:
	_bone = -1
	_weigh = weigh
	frame = rig.delta[rig.id(tpose_bone)] if tpose_bone != "" else Transform3D.IDENTITY

## Index of a material's surface in the committed mesh (empty surfaces are not committed), or -1.
func surface_index(material: Material) -> int:
	var index := 0
	for surface in surfaces:
		if surface.indices.is_empty():
			continue
		if surface.material == material:
			return index
		index += 1
	return -1

func triangle_count() -> int:
	var total := 0
	for surface in surfaces:
		total += surface.indices.size() / 3
	return total

# ---- core -------------------------------------------------------------------------------

## Points as a smooth surface: `rows` is an Array of equally long PackedVector3Array. Columns wrap when
## `closed`; rows wrap when `closed_rows` (the last row then repeats the first, as on a torus).
func grid(rows: Array, closed: bool = true, xf: Transform3D = Transform3D.IDENTITY, flip: bool = false, closed_rows: bool = false, uv_mode: int = UV.METRES) -> void:
	var nr := rows.size()
	var nc: int = (rows[0] as PackedVector3Array).size()
	var cols := nc + 1 if closed else nc
	var m := frame * xf
	var count := nr * cols
	var pos := PackedVector3Array()
	pos.resize(count)
	for i in nr:
		var row: PackedVector3Array = rows[i]
		for j in cols:
			pos[i * cols + j] = m * row[j % nc]
	# UVs in metres: arc length around each ring and down each column.
	var uvs := PackedVector2Array()
	uvs.resize(count)
	for i in nr:
		var run := 0.0
		for j in cols:
			if j > 0:
				run += pos[i * cols + j].distance_to(pos[i * cols + j - 1])
			uvs[i * cols + j].x = run
	for j in cols:
		var run := 0.0
		for i in nr:
			if i > 0:
				run += pos[i * cols + j].distance_to(pos[(i - 1) * cols + j])
			uvs[i * cols + j].y = run
	if uv_mode != UV.METRES:
		for i in nr:
			for j in cols:
				var k := i * cols + j
				uvs[k].y = float(i) / maxf(nr - 1, 1)
				if uv_mode == UV.UNIT:
					uvs[k].x = float(j) / maxf(cols - 1, 1)
	# Smooth normals: every triangle's area-weighted normal goes to its corners; seams share.
	var rc := nr - 1 if closed_rows else nr
	var sums := PackedVector3Array()
	sums.resize(rc * nc)
	for i in nr - 1:
		for j in cols - 1:
			var a := pos[i * cols + j]
			var b := pos[i * cols + j + 1]
			var c := pos[(i + 1) * cols + j + 1]
			var d := pos[(i + 1) * cols + j]
			var n1 := (b - a).cross(c - a)
			var n2 := (c - a).cross(d - a)
			var j1 := (j + 1) % nc
			var i1 := (i + 1) % rc
			sums[i * nc + j] += n1 + n2
			sums[i * nc + j1] += n1
			sums[i1 * nc + j1] += n1 + n2
			sums[i1 * nc + j] += n2
	var start := _current.vertices.size()
	var orient := -1.0 if flip else 1.0
	for i in nr:
		for j in cols:
			var k := i * cols + j
			var canon := (i % rc) * nc + (j % nc)
			var normal: Vector3 = sums[canon] * orient
			normal = normal.normalized() if normal.length_squared() > 1e-16 else Vector3.UP
			var before := pos[i * cols + ((j - 1 + nc) % nc if closed else maxi(j - 1, 0))]
			var after := pos[i * cols + ((j + 1) % nc if closed else mini(j + 1, cols - 1))]
			var along := after - before
			along = along - normal * normal.dot(along)
			along = along.normalized() if along.length_squared() > 1e-16 else normal.cross(Vector3.UP).normalized()
			_current.vertices.append(pos[k])
			_current.normals.append(normal)
			_current.uvs.append(uvs[k])
			_current.tangents.append(along.x)
			_current.tangents.append(along.y)
			_current.tangents.append(along.z)
			_current.tangents.append(-orient)
			_current.colors.append(tint_fn.call(pos[k]) if tint_fn.is_valid() else tint)
			_weights_for(pos[k])
	for i in nr - 1:
		for j in cols - 1:
			var a := start + i * cols + j
			var b := a + 1
			var d := a + cols
			var c := d + 1
			if flip:
				_current.indices.append_array([a, b, c, a, c, d])
			else:
				_current.indices.append_array([a, c, b, a, d, c])

func _weights_for(p: Vector3) -> void:
	if not skinned:
		return
	if _bone >= 0:
		_current.bones.append_array([_bone, 0, 0, 0])
		_current.weights.append_array([1.0, 0.0, 0.0, 0.0])
		return
	var list: Array = _weigh.call(p)
	# The four heaviest pairs, normalised.
	var pairs: Array = []
	for k in range(0, list.size(), 2):
		pairs.append([list[k + 1], list[k]])
	pairs.sort_custom(func(x, y): return x[0] > y[0])
	var total := 0.0
	for k in mini(4, pairs.size()):
		total += pairs[k][0]
	for k in 4:
		if k < pairs.size() and total > 0.0:
			_current.bones.append(pairs[k][1])
			_current.weights.append(pairs[k][0] / total)
		else:
			_current.bones.append(0)
			_current.weights.append(0.0)

# ---- shapes -----------------------------------------------------------------------------

func _rings(count: int, make: Callable) -> Array:
	var rows := []
	for i in count:
		rows.append(make.call(i))
	return rows

## Superellipse point on a unit ring in the XZ plane (x, z): exponent 2 is a circle, 4 a soft square.
static func ring_point(angle: float, expo: float) -> Vector2:
	return _round(angle, expo)

static func _round(angle: float, expo: float) -> Vector2:
	var s := sin(angle)
	var c := cos(angle)
	if expo == 2.0:
		return Vector2(s, c)
	var p := 2.0 / expo
	return Vector2(signf(s) * pow(absf(s), p), signf(c) * pow(absf(c), p))

## Surface of revolution from a (radius, height) profile, bottom to top. `sx`/`sz` squash the rings into
## ellipses, `expo` squares them, `span` < TAU leaves the ring open (a panel), starting at angle `a0`.
func lathe(profile: PackedVector2Array, at: Vector3 = Vector3.ZERO, seg: int = 24, xf: Transform3D = Transform3D.IDENTITY,
		sx: float = 1.0, sz: float = 1.0, expo: float = 2.0, a0: float = 0.0, span: float = TAU, flip: bool = false) -> void:
	var closed := span >= TAU - 0.0001
	var steps := seg if closed else seg + 1
	var rows := []
	for point in profile:
		var ring := PackedVector3Array()
		for j in steps:
			var angle := a0 + span * float(j) / float(seg)
			var s := _round(angle, expo)
			ring.append(at + Vector3(s.x * point.x * sx, point.y, s.y * point.x * sz))
		rows.append(ring)
	grid(rows, closed, xf, flip)

## A sphere or ellipsoid, or a slice of one between two latitudes (degrees, -90 bottom to 90 top).
func ellipsoid(center: Vector3, radii: Vector3, seg: int = 20, rings: int = 10, xf: Transform3D = Transform3D.IDENTITY,
		from_deg: float = -90.0, to_deg: float = 90.0, flip: bool = false) -> void:
	var rows := []
	for i in rings + 1:
		var latitude := deg_to_rad(lerpf(from_deg, to_deg, float(i) / rings))
		var ring := PackedVector3Array()
		for j in seg:
			var angle := TAU * float(j) / seg
			ring.append(center + Vector3(sin(angle) * cos(latitude) * radii.x, sin(latitude) * radii.y, cos(angle) * cos(latitude) * radii.z))
		rows.append(ring)
	grid(rows, true, xf, flip)

## A torus lying in the XZ plane (an armillary ring, a belt, a bracelet). `sx`/`sz` make it elliptical.
func torus(major: float, minor: float, at: Vector3 = Vector3.ZERO, seg: int = 24, seg2: int = 8, xf: Transform3D = Transform3D.IDENTITY,
		sx: float = 1.0, sz: float = 1.0) -> void:
	var rows := []
	for i in seg2 + 1:
		var b := TAU * float(i) / seg2
		var ring := PackedVector3Array()
		for j in seg:
			var a := TAU * float(j) / seg
			var radius := major + minor * cos(b)
			ring.append(at + Vector3(sin(a) * radius * sx, minor * sin(b), cos(a) * radius * sz))
		rows.append(ring)
	grid(rows, true, xf, false, true)

## A tube along a path. `radii` holds one Vector2 (across X, across Z of the ring's frame) per point, or
## floats. `hint` decides which way the ring's X axis points at the start; frames are parallel-transported
## along the path. cap_*: 0 open, 1 rounded end.
func sweep(points: Array, radii: Array, seg: int = 12, hint: Vector3 = Vector3.RIGHT, cap_start: int = 0, cap_end: int = 0,
		xf: Transform3D = Transform3D.IDENTITY, flip: bool = false, wobble: Callable = Callable(), uv_mode: int = UV.METRES, caps: int = 4) -> void:
	var n := points.size()
	var tangents: Array[Vector3] = []
	for i in n:
		var ahead: Vector3 = points[mini(i + 1, n - 1)]
		var behind: Vector3 = points[maxi(i - 1, 0)]
		tangents.append((ahead - behind).normalized())
	var side := hint - tangents[0] * hint.dot(tangents[0])
	if side.length_squared() < 0.01:
		# The hint runs along the path: any perpendicular will do.
		side = tangents[0].cross(Vector3.BACK if absf(tangents[0].z) < 0.9 else Vector3.RIGHT)
	side = side.normalized()
	var rows := []
	var sizes: Array[Vector2] = []
	var frames: Array[Basis] = []
	for i in n:
		side = (side - tangents[i] * side.dot(tangents[i])).normalized()
		var across := side.cross(tangents[i])
		frames.append(Basis(side, tangents[i], across))
		var size: Variant = radii[i]
		sizes.append(size if size is Vector2 else Vector2(size, size))
	# Rounded ends: a few rings that close down to the tip.
	var order: Array = []   # [center, basis, size]
	if cap_start == 1:
		for k in caps:
			var phi := (PI / 2.0) * float(caps - k) / caps
			order.append([points[0] - tangents[0] * sin(phi) * minf(sizes[0].x, sizes[0].y), frames[0], sizes[0] * cos(phi)])
	for i in n:
		order.append([points[i], frames[i], sizes[i]])
	if cap_end == 1:
		for k in caps:
			var phi := (PI / 2.0) * float(k + 1) / caps
			order.append([points[n - 1] + tangents[n - 1] * sin(phi) * minf(sizes[n - 1].x, sizes[n - 1].y), frames[n - 1], sizes[n - 1] * cos(phi)])
	for index in order.size():
		var entry: Array = order[index]
		var ring := PackedVector3Array()
		for j in seg:
			var angle := TAU * float(j) / seg
			var basis: Basis = entry[1]
			var size: Vector2 = entry[2]
			# A wobble(t along the path, angle) -> factor ripples the section: folds in a sleeve.
			var factor := 1.0 if not wobble.is_valid() else float(wobble.call(float(index) / maxf(order.size() - 1, 1), angle))
			ring.append((entry[0] as Vector3) + (basis.x * sin(angle) * size.x + basis.z * cos(angle) * size.y) * factor)
		rows.append(ring)
	grid(rows, true, xf, flip, false, uv_mode)

## A round tube between two points: a limb segment, a rod, a bone of armour.
func tube(a: Vector3, b: Vector3, ra: float, rb: float, seg: int = 14, rows: int = 1, cap: int = 0, xf: Transform3D = Transform3D.IDENTITY) -> void:
	var points := []
	var radii := []
	for i in rows + 1:
		var t := float(i) / rows
		points.append(a.lerp(b, t))
		radii.append(lerpf(ra, rb, t))
	var hint := Vector3.RIGHT if absf((b - a).normalized().dot(Vector3.RIGHT)) < 0.9 else Vector3.BACK
	sweep(points, radii, seg, hint, cap, cap, xf)

## A surface from a function `fn(u, v) -> Vector3` sampled on a grid: u across (0..1), v along (0..1).
## With `closed` the columns wrap, so u never reaches 1 (it would repeat u = 0).
func sample(fn: Callable, cols: int, rows: int, closed: bool = false, flip: bool = false, uv_mode: int = UV.METRES, xf: Transform3D = Transform3D.IDENTITY) -> void:
	var list := []
	for i in rows:
		var ring := PackedVector3Array()
		for j in cols:
			var u := float(j) / float(cols if closed else cols - 1)
			ring.append(fn.call(u, float(i) / float(rows - 1)))
		list.append(ring)
	grid(list, closed, xf, flip, false, uv_mode)

# ---- mannequin parts --------------------------------------------------------------------

## Copies part of the mannequin's own mesh into the costume (hands, forearms, legs, a whole body):
## the triangles whose corners are mostly weighted to `keep` bones, carried from the T-pose into the
## stance and rebound to this rig. `materials` are used for the mannequin's two surfaces (body, joints).
## `enlarge` scales the copy about `pivot` (a wrist), for hands that must read at a distance.
func mannequin(mesh: ArrayMesh, bind_skin: Skin, keep: Dictionary, materials: Array, enlarge: float = 1.0, pivot: Vector3 = Vector3.ZERO) -> void:
	var to_bone: Array[int] = []
	var names: Array[String] = []
	for k in bind_skin.get_bind_count():
		var short := String(bind_skin.get_bind_name(k)).trim_prefix("DEF-")
		names.append(short)
		to_bone.append(rig.index[short])
	for s in mesh.get_surface_count():
		use(materials[s])
		var arrays := mesh.surface_get_arrays(s)
		var vertices: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
		var normals: PackedVector3Array = arrays[Mesh.ARRAY_NORMAL]
		var tangents: PackedFloat32Array = arrays[Mesh.ARRAY_TANGENT]
		var uvs: PackedVector2Array = arrays[Mesh.ARRAY_TEX_UV]
		var bones: PackedInt32Array = arrays[Mesh.ARRAY_BONES]
		var weights: PackedFloat32Array = arrays[Mesh.ARRAY_WEIGHTS]
		var indices: PackedInt32Array = arrays[Mesh.ARRAY_INDEX]
		var dominant := PackedByteArray()
		dominant.resize(vertices.size())
		for v in vertices.size():
			var best := 0
			for k in 4:
				if weights[v * 4 + k] > weights[v * 4 + best]:
					best = k
			dominant[v] = 1 if keep.has(names[bones[v * 4 + best]]) else 0
		var remap := {}
		var base := _current.vertices.size()
		var kept := 0
		for t in range(0, indices.size(), 3):
			if dominant[indices[t]] + dominant[indices[t + 1]] + dominant[indices[t + 2]] < 3:
				continue
			for corner in 3:
				var v := indices[t + corner]
				if not remap.has(v):
					remap[v] = base + kept
					kept += 1
					var position := Vector3.ZERO
					var normal := Vector3.ZERO
					var tangent := Vector3.ZERO
					var influences := []
					for k in 4:
						var weight := weights[v * 4 + k]
						if weight <= 0.0:
							continue
						var bind: int = bones[v * 4 + k]
						var pose: Transform3D = rig.neutral[to_bone[bind]] * bind_skin.get_bind_pose(bind)
						position += weight * (pose * vertices[v])
						normal += weight * (pose.basis * normals[v])
						tangent += weight * (pose.basis * Vector3(tangents[v * 4], tangents[v * 4 + 1], tangents[v * 4 + 2]))
						influences.append([weight, to_bone[bind]])
					influences.sort_custom(func(x, y): return x[0] > y[0])
					var total := 0.0
					for pair in influences:
						total += pair[0]
					_current.vertices.append(pivot + (position - pivot) * enlarge)
					_current.normals.append(normal.normalized())
					var t3 := tangent.normalized()
					_current.tangents.append_array([t3.x, t3.y, t3.z, tangents[v * 4 + 3]])
					_current.uvs.append(uvs[v])
					_current.colors.append(tint)
					for k in 4:
						if k < influences.size():
							_current.bones.append(influences[k][1])
							_current.weights.append(influences[k][0] / total)
						else:
							_current.bones.append(0)
							_current.weights.append(0.0)
				_current.indices.append(remap[v])

# ---- output -----------------------------------------------------------------------------

func commit(bounds: AABB = AABB(Vector3(-1.5, -0.3, -1.5), Vector3(3.0, 3.2, 3.0))) -> ArrayMesh:
	var mesh := ArrayMesh.new()
	for surface in surfaces:
		if surface.indices.is_empty():
			continue
		var arrays := []
		arrays.resize(Mesh.ARRAY_MAX)
		arrays[Mesh.ARRAY_VERTEX] = surface.vertices
		arrays[Mesh.ARRAY_NORMAL] = surface.normals
		arrays[Mesh.ARRAY_TANGENT] = surface.tangents
		arrays[Mesh.ARRAY_COLOR] = surface.colors
		arrays[Mesh.ARRAY_TEX_UV] = surface.uvs
		if skinned:
			arrays[Mesh.ARRAY_BONES] = surface.bones
			arrays[Mesh.ARRAY_WEIGHTS] = surface.weights
		arrays[Mesh.ARRAY_INDEX] = surface.indices
		mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
		mesh.surface_set_material(mesh.get_surface_count() - 1, surface.material)
	# Skinned bounds follow the bones; a generous box also keeps a swinging arm from being culled.
	mesh.custom_aabb = bounds
	return mesh
