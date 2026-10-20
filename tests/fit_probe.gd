extends RefCounted
## How far a Nordic body's clothes pass into the body in the pose it has now: the mesh skinned on the CPU from the
## skeleton's posed bones, and every cloth vertex (wool, canvas, oilskin, leather and the like) tested against the
## body's shell (ceramic, the dark fabric joints, the mechanics): a cloth point is inside the body when the nearest
## point of the shell has it behind its face. A knee through a coat, a hand through a poncho, a coat's skirt sunk into
## the thighs of a seated body all leave cloth vertices inside the body. tests/character_fit_test.gd holds the cast to
## it in every pose the game uses; tools/previews/cast_fit.gd stages those poses.
##
##   var probe := FitProbe.new(body)            # a Nordic contractor body (scripts/contractor.gd), in the tree
##   var result := probe.measure()              # {"inside": n, "cloth": total, "deepest": metres, "where": Vector3}
const BODY := ["Ceramic", "Joint", "Mechanism"]
const CLOTH := ["Wool", "Canvas", "Oilskin", "Leather", "Felt", "Knit", "Brass", "Wax",
	# The trim in the agent's colour (DECISIONS 262), cut from the garment's cloth.
	"Accent",
	# The council's figures' cloths (DECISIONS 195, tools/blender/characters/era_attire.py).
	"Linen", "LinenDark", "Cream", "Ochre", "Broadcloth", "Serge", "Worsted", "Dove", "FeltBlack", "Silk", "Horn", "Hair",
	"Navy", "Fleece", "Jersey", "Shirt", "Suit"]
## Deeper than this (metres) counts: the cloth's own thickness and the shell's facets are within it.
const DEPTH := 0.006
## The grid the shell's triangles are filed in (metres).
const CELL := 0.04

var body: Node3D
var mesh_instance: MeshInstance3D
var skeleton: Skeleton3D
var _surfaces := {}
## Every `step`-th cloth vertex is tested (1: all).
var step := 1
## The bones' global poses as the skin last drew them (Skeleton3D.skeleton_updated: the pose modifiers applied).
var posed: Array = []

func _init(target: Node3D, every: int = 1) -> void:
	body = target
	step = maxi(every, 1)
	mesh_instance = target.get("costume")
	skeleton = target.get("skeleton")
	var mesh := mesh_instance.mesh
	for surface in mesh.get_surface_count():
		var material := mesh.surface_get_material(surface)
		var name := material.resource_name if material != null else ""
		var kind := "body" if name in BODY else ("cloth" if name in CLOTH else "")
		if kind == "":
			continue
		var arrays := mesh.surface_get_arrays(surface)
		var shapes: Array = (mesh as ArrayMesh).surface_get_blend_shape_arrays(surface) if mesh is ArrayMesh else []
		_surfaces[surface] = {"shapes": shapes, "kind": kind, "name": name, "arrays": arrays, "skip": _on_feet(arrays) if kind == "cloth" else {}}
	skeleton.skeleton_updated.connect(_snapshot)

## Leather on the feet is the boots' (part of the body), not clothes: the vertices that follow a foot most.
func _on_feet(arrays: Array) -> Dictionary:
	var skip := {}
	var bones: PackedInt32Array = arrays[Mesh.ARRAY_BONES]
	var weights: PackedFloat32Array = arrays[Mesh.ARRAY_WEIGHTS]
	var count: int = (arrays[Mesh.ARRAY_VERTEX] as PackedVector3Array).size()
	var per := bones.size() / maxi(count, 1)
	var skin := mesh_instance.skin
	for v in count:
		var best := 0
		for k in per:
			if weights[v * per + k] > weights[v * per + best]:
				best = k
		var name := String(skin.get_bind_name(bones[v * per + best]))
		if name == "":
			name = skeleton.get_bone_name(skin.get_bind_bone(bones[v * per + best]))
		if "foot" in name or "toe" in name:
			skip[v] = true
	return skip

func _snapshot() -> void:
	posed.resize(skeleton.get_bone_count())
	for bone in skeleton.get_bone_count():
		posed[bone] = skeleton.get_bone_global_pose(bone)

## Where each vertex of `arrays` is with the skeleton's present pose (the skeleton's space), after the mesh's blend
## shapes at the weights the body has set (scripts/characters/cloth_fit.gd).
func _skinned(arrays: Array, binds: Array, shapes: Array = []) -> PackedVector3Array:
	var vertices: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	for k in shapes.size():
		var amount := mesh_instance.get_blend_shape_value(k)
		if absf(amount) < 0.001:
			continue
		var moved: PackedVector3Array = shapes[k][Mesh.ARRAY_VERTEX]
		var base := vertices
		vertices = vertices.duplicate()
		for v in vertices.size():
			vertices[v] += (moved[v] - base[v]) * amount
	var bones: PackedInt32Array = arrays[Mesh.ARRAY_BONES]
	var weights: PackedFloat32Array = arrays[Mesh.ARRAY_WEIGHTS]
	var per := bones.size() / maxi(vertices.size(), 1)
	var out := PackedVector3Array()
	out.resize(vertices.size())
	for v in vertices.size():
		var p := Vector3.ZERO
		for k in per:
			var w := weights[v * per + k]
			if w <= 0.0:
				continue
			p += (binds[bones[v * per + k]] as Transform3D) * vertices[v] * w
		out[v] = p
	return out

func _binds() -> Array:
	var skin := mesh_instance.skin
	var out := []
	for b in skin.get_bind_count():
		var bone := skin.get_bind_bone(b)
		if bone < 0:
			bone = skeleton.find_bone(skin.get_bind_name(b))
		var pose: Transform3D = posed[bone] if posed.size() > bone else skeleton.get_bone_global_pose(bone)
		out.append(pose * skin.get_bind_pose(b))
	return out

func measure() -> Dictionary:
	var binds := _binds()
	# The shell's triangles, filed by cell.
	var tris := PackedVector3Array()
	var grid := {}
	var cloth := PackedVector3Array()
	var cloth_names := PackedStringArray()
	var tri_bones := PackedStringArray()
	for surface in _surfaces:
		var entry: Dictionary = _surfaces[surface]
		var points := _skinned(entry["arrays"], binds, entry["shapes"])
		if entry["kind"] == "cloth":
			for v in range(0, points.size(), step):
				if not entry["skip"].has(v):
					cloth.append(points[v])
					cloth_names.append(entry["name"])
			continue
		var index: PackedInt32Array = entry["arrays"][Mesh.ARRAY_INDEX]
		for t in range(0, index.size(), 3):
			var a := points[index[t]]
			var b := points[index[t + 1]]
			var c := points[index[t + 2]]
			var id := tris.size() / 3
			tri_bones.append(_bone_of(entry["arrays"], index[t]))
			tris.append(a)
			tris.append(b)
			tris.append(c)
			var low := (a.min(b).min(c) / CELL).floor()
			var high := (a.max(b).max(c) / CELL).floor()
			for x in range(int(low.x), int(high.x) + 1):
				for y in range(int(low.y), int(high.y) + 1):
					for z in range(int(low.z), int(high.z) + 1):
						var key := Vector3i(x, y, z)
						if not grid.has(key):
							grid[key] = PackedInt32Array()
						grid[key].append(id)
	var inside := 0
	var deepest := 0.0
	var where := Vector3.ZERO
	var parts := {}
	for k in cloth.size():
		var p := cloth[k]
		var hit := -1
		var cell := Vector3i((p / CELL).floor())
		var best := INF
		var depth := 0.0
		for dx in [-1, 0, 1]:
			for dy in [-1, 0, 1]:
				for dz in [-1, 0, 1]:
					var key := cell + Vector3i(dx, dy, dz)
					if not grid.has(key):
						continue
					for id in grid[key]:
						var a := tris[id * 3]
						var b := tris[id * 3 + 1]
						var c := tris[id * 3 + 2]
						var q := _closest(p, a, b, c)
						var d := p.distance_squared_to(q)
						if d < best:
							best = d
							hit = id
							# Godot winds front faces clockwise: this is the outward normal.
							var n := (b - a).cross(c - a)
							depth = (p - q).dot(n.normalized()) if n.length_squared() > 1e-14 else 0.0
		if best < INF and depth > DEPTH:
			inside += 1
			var part := "%s>%s" % [cloth_names[k], tri_bones[hit]]
			parts[part] = parts.get(part, 0) + 1
			if depth > deepest:
				deepest = depth
				where = p
	return {"inside": inside, "cloth": cloth.size(), "deepest": deepest, "where": skeleton.global_transform * where,
		"parts": parts}

## The bone a vertex follows most (its name less "DEF-").
func _bone_of(arrays: Array, v: int) -> String:
	var bones: PackedInt32Array = arrays[Mesh.ARRAY_BONES]
	var weights: PackedFloat32Array = arrays[Mesh.ARRAY_WEIGHTS]
	var per := bones.size() / maxi((arrays[Mesh.ARRAY_VERTEX] as PackedVector3Array).size(), 1)
	var best := 0
	for k in per:
		if weights[v * per + k] > weights[v * per + best]:
			best = k
	var skin := mesh_instance.skin
	var name := String(skin.get_bind_name(bones[v * per + best]))
	if name == "":
		name = skeleton.get_bone_name(skin.get_bind_bone(bones[v * per + best]))
	return name.trim_prefix("DEF-")

## The point of triangle abc nearest p (Ericson, Real-Time Collision Detection 5.1.5).
static func _closest(p: Vector3, a: Vector3, b: Vector3, c: Vector3) -> Vector3:
	var ab := b - a
	var ac := c - a
	var ap := p - a
	var d1 := ab.dot(ap)
	var d2 := ac.dot(ap)
	if d1 <= 0.0 and d2 <= 0.0:
		return a
	var bp := p - b
	var d3 := ab.dot(bp)
	var d4 := ac.dot(bp)
	if d3 >= 0.0 and d4 <= d3:
		return b
	var vc := d1 * d4 - d3 * d2
	if vc <= 0.0 and d1 >= 0.0 and d3 <= 0.0:
		return a + ab * (d1 / (d1 - d3))
	var cp := p - c
	var d5 := ab.dot(cp)
	var d6 := ac.dot(cp)
	if d6 >= 0.0 and d5 <= d6:
		return c
	var vb := d5 * d2 - d1 * d6
	if vb <= 0.0 and d2 >= 0.0 and d6 <= 0.0:
		return a + ac * (d2 / (d2 - d6))
	var va := d3 * d6 - d5 * d4
	if va <= 0.0 and (d4 - d3) >= 0.0 and (d5 - d6) >= 0.0:
		return b + (c - b) * ((d4 - d3) / ((d4 - d3) + (d5 - d6)))
	var denom := 1.0 / (va + vb + vc)
	return a + ab * (vb * denom) + ac * (vc * denom)
