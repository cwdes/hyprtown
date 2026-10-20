extends RefCounted
## Small mesh-building helpers for the Nordic world's bake: boxes, posts and quads appended to a SurfaceTool, so the
## repeated parts of a boardwalk, a stair or a rail become one mesh (no MultiMesh in a baked scene: AGENTS.md), and
## chamfered slab colliders the player can step onto from the ground beside them.

## Starts a surface for triangles with UVs and normals.
static func begin() -> SurfaceTool:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	return st

## A quad a-b-c-d (counter-clockwise seen from where `normal` points), with its UVs.
static func quad(st: SurfaceTool, a: Vector3, b: Vector3, c: Vector3, d: Vector3, normal: Vector3,
		ua: Vector2 = Vector2(0, 0), ub: Vector2 = Vector2(1, 0), uc: Vector2 = Vector2(1, 1), ud: Vector2 = Vector2(0, 1)) -> void:
	# Godot's front faces are clockwise seen from the front: emit a, c, b and a, d, c for a counter-clockwise quad.
	var face := (b - a).cross(c - a)
	var flip := face.dot(normal) > 0.0
	var order := [[a, ua], [c, uc], [b, ub], [a, ua], [d, ud], [c, uc]] if flip else [[a, ua], [b, ub], [c, uc], [a, ua], [c, uc], [d, ud]]
	for v in order:
		st.set_normal(normal)
		st.set_uv(v[1])
		st.add_vertex(v[0])

## A box of `size` centred at `xform`'s origin, along its axes; UVs in metres times `uv_scale`.
static func box(st: SurfaceTool, xform: Transform3D, size: Vector3, uv_scale: float = 1.0) -> void:
	var h := size * 0.5
	var b := xform.basis
	var o := xform.origin
	var axes := [b.x.normalized(), b.y.normalized(), b.z.normalized()]
	var extent := [h.x, h.y, h.z]
	for axis in 3:
		for sign_value in [-1.0, 1.0]:
			var n: Vector3 = axes[axis] * sign_value
			var u_axis: Vector3 = axes[(axis + 1) % 3]
			var v_axis: Vector3 = axes[(axis + 2) % 3]
			var u_len: float = extent[(axis + 1) % 3]
			var v_len: float = extent[(axis + 2) % 3]
			var centre: Vector3 = o + n * extent[axis]
			var a := centre - u_axis * u_len - v_axis * v_len
			var bb := centre + u_axis * u_len - v_axis * v_len
			var c := centre + u_axis * u_len + v_axis * v_len
			var d := centre - u_axis * u_len + v_axis * v_len
			var su := u_len * 2.0 * uv_scale
			var sv := v_len * 2.0 * uv_scale
			quad(st, a, bb, c, d, n, Vector2(0, 0), Vector2(su, 0), Vector2(su, sv), Vector2(0, sv))

## An axis-aligned box from `low` to `high` corner.
static func block(st: SurfaceTool, low: Vector3, high: Vector3, uv_scale: float = 1.0) -> void:
	box(st, Transform3D(Basis.IDENTITY, (low + high) * 0.5), high - low, uv_scale)

## A round post from `bottom` to `top`.
static func post(st: SurfaceTool, bottom: Vector3, top: Vector3, radius: float, sides: int = 8) -> void:
	var axis := (top - bottom).normalized()
	var side := axis.cross(Vector3.RIGHT if absf(axis.x) < 0.9 else Vector3.FORWARD).normalized()
	var other := axis.cross(side)
	var length := bottom.distance_to(top)
	for index in sides:
		var a0 := TAU * index / sides
		var a1 := TAU * (index + 1) / sides
		var n0 := side * cos(a0) + other * sin(a0)
		var n1 := side * cos(a1) + other * sin(a1)
		var u0 := float(index) / sides * radius * TAU
		var u1 := float(index + 1) / sides * radius * TAU
		var p := [bottom + n0 * radius, bottom + n1 * radius, top + n1 * radius, top + n0 * radius]
		# Smooth shading round the post.
		var verts := [[p[0], n0, Vector2(u0, 0)], [p[2], n1, Vector2(u1, length)], [p[1], n1, Vector2(u1, 0)],
			[p[0], n0, Vector2(u0, 0)], [p[3], n0, Vector2(u0, length)], [p[2], n1, Vector2(u1, length)]]
		if (p[1] - p[0]).cross(p[2] - p[0]).dot(n0 + n1) < 0.0:
			verts = [verts[0], verts[2], verts[1], verts[3], verts[5], verts[4]]
		for v in verts:
			st.set_normal(v[1])
			st.set_uv(v[2])
			st.add_vertex(v[0])
	# The top, a flat cap.
	for index in sides:
		var a0 := TAU * index / sides
		var a1 := TAU * (index + 1) / sides
		var tri := [top, top + (side * cos(a0) + other * sin(a0)) * radius, top + (side * cos(a1) + other * sin(a1)) * radius]
		var face: Vector3 = (tri[1] - tri[0]).cross(tri[2] - tri[0])
		if face.dot(axis) > 0.0:
			tri = [tri[0], tri[2], tri[1]]
		for v in tri:
			st.set_normal(axis)
			st.set_uv(Vector2((v - top).dot(side), (v - top).dot(other)))
			st.add_vertex(v)

## The finished mesh (with tangents, for normal maps) or null when nothing was added.
static func commit(st: SurfaceTool, material: Material) -> ArrayMesh:
	st.generate_tangents()
	var mesh := st.commit()
	if mesh.get_surface_count() == 0:
		return null
	mesh.surface_set_material(0, material)
	return mesh

static func instance(parent: Node3D, label: String, mesh: Mesh, shadows: bool = true) -> MeshInstance3D:
	var result := MeshInstance3D.new()
	result.name = label
	result.mesh = mesh
	if not shadows:
		result.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent.add_child(result)
	return result

## A walkable slab's collider: its top is the quad `top` (four corners, in order round it) and its sides slope down
## `depth` over `chamfer` metres, so the player steps onto it from ground up to `depth` below its top, and a walker's
## capsule never meets a vertical edge. A small convex hull, which the navigation bake reads as it is.
static func slab_collider(parent: Node3D, label: String, top: PackedVector3Array, depth: float = 0.45, chamfer: float = 0.8) -> StaticBody3D:
	var centre := Vector3.ZERO
	for point in top:
		centre += point
	centre /= top.size()
	# Each edge's outward direction on the ground.
	var normals: Array[Vector3] = []
	for index in top.size():
		var edge := top[(index + 1) % top.size()] - top[index]
		var out := Vector3(edge.z, 0.0, -edge.x).normalized()
		var middle := (top[index] + top[(index + 1) % top.size()]) * 0.5
		if out.dot(middle - centre) < 0.0:
			out = -out
		normals.append(out)
	var points := PackedVector3Array()
	for index in top.size():
		points.append(top[index])
		# Each corner pushed out along both of its edges' outward directions, by the chamfer.
		var spread := (normals[index] + normals[index - 1]) * chamfer
		points.append(top[index] + spread + Vector3(0.0, -depth, 0.0))
	var body := StaticBody3D.new()
	body.name = label
	var shape := CollisionShape3D.new()
	var hull := ConvexPolygonShape3D.new()
	hull.points = points
	shape.shape = hull
	body.add_child(shape)
	parent.add_child(body)
	return body

## The four corners of a rectangle of `width` along the line a-b (at their heights), each end pushed out by `extend`.
static func strip(a: Vector3, b: Vector3, width: float, extend: float = 0.0) -> PackedVector3Array:
	var along := Vector3(b.x - a.x, 0.0, b.z - a.z).normalized()
	var slope := (b.y - a.y) / maxf(Vector2(b.x - a.x, b.z - a.z).length(), 0.001)
	var side := Vector3(-along.z, 0.0, along.x) * width * 0.5
	var a2 := a - along * extend - Vector3(0.0, slope * extend, 0.0)
	var b2 := b + along * extend + Vector3(0.0, slope * extend, 0.0)
	return PackedVector3Array([a2 - side, b2 - side, b2 + side, a2 + side])

## The same mesh with levels of detail (as an imported model gets): Godot draws a simpler one the further away it is
## (and in the shadow maps), so a large rock surface costs little beyond the near view. Borders are kept, so tiles
## of a surface that meet still meet.
## A surface carrying custom vertex data in floats (the importer takes custom data only as bytes) is kept as it is,
## without levels of detail, rather than dropped.
static func with_lods(mesh: ArrayMesh) -> ArrayMesh:
	var importer := ImporterMesh.new()
	var kept: Array = []
	for surface in mesh.get_surface_count():
		var arrays := mesh.surface_get_arrays(surface)
		var floats := false
		for k in [Mesh.ARRAY_CUSTOM0, Mesh.ARRAY_CUSTOM1, Mesh.ARRAY_CUSTOM2, Mesh.ARRAY_CUSTOM3]:
			if arrays[k] != null and not (arrays[k] is PackedByteArray):
				floats = true
		if floats:
			kept.append([mesh.surface_get_primitive_type(surface), arrays, mesh.surface_get_format(surface), mesh.surface_get_material(surface)])
		else:
			importer.add_surface(mesh.surface_get_primitive_type(surface), arrays, [], {}, mesh.surface_get_material(surface))
	importer.generate_lods(25.0, 60.0, [])
	var out := importer.get_mesh()
	for surface: Array in kept:
		out.add_surface_from_arrays(surface[0], surface[1], [], {}, surface[2])
		out.surface_set_material(out.get_surface_count() - 1, surface[3])
	return out
