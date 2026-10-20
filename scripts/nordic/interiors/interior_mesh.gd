extends RefCounted
## Merged meshes for the Nordic interiors: every part of one material goes into one surface, so a furnished room is a
## handful of draw calls however many boxes it is made of (baked or not, no MultiMesh; AGENTS.md). Parts are authored
## in the interior's own frame (the building's: metres, Y up, the floor at y = 0, the glass front facing -Z).
##
##   var m := InteriorMesh.new()
##   m.box("oak", Vector3(-1, 0.86, -0.4), Vector3(1, 0.9, 0.4))        # a table top
##   m.box("steel", lo, hi, Transform3D(Basis(Vector3.UP, 0.3), at))     # turned and moved
##   m.commit(self, "Furniture")                                          # one MeshInstance3D, a surface per material
##
## UVs are in metres (u to the right and v down a face as seen from outside it, tops with u along +X and v along +Z),
## and each material scales them to its photograph's real size (scripts/nordic/interiors/interior_kit.gd), so a part
## can be any size without stretching its grain. `unit` faces get 0..1 on every face instead (the app model's glass).
##
## Blender props (assets/nordic/props/, scripts/nordic/props.gd) merge in the same way, a surface per material they are
## made of (named after it: "nordic_oak", "nordic_atlas", ...), their own UVs kept:
##
##   m.prop("sofa", Transform3D(Basis(Vector3.UP, PI), Vector3(-9, 0, -4.4)))   # faces -Z turned to face +Z
##   m.lights                                                                  # their Marker_Light places
const Kit = preload("res://scripts/nordic/interiors/interior_kit.gd")
const Props = preload("res://scripts/nordic/props.gd")
const SeatSpots = preload("res://scripts/seating/seat_spots.gd")

var layers := {}   # material key -> SurfaceTool
var counts := {}   # material key -> triangles so far
var plain := {}    # a prop's material key -> the material its file carries (when it has no photograph)
## Each placed prop's Marker_Light, in the mesh's frame (where its lamp's light goes), and which prop it is.
var lights: Array[Transform3D] = []
var light_props: Array[String] = []
## How many of each prop are placed.
var props_used := {}
## The seats among what is placed, [furniture, transform] (scripts/seating/seat_spots.gd): props that are seats add
## themselves, a seat the room draws itself is added with seat(). commit() leaves them on the mesh as its "seats"
## metadata, which the world makes seat markers from (scripts/seating/seating.gd).
var seats := []

func _layer(key: String) -> SurfaceTool:
	if not layers.has(key):
		var st := SurfaceTool.new()
		st.begin(Mesh.PRIMITIVE_TRIANGLES)
		layers[key] = st
		counts[key] = 0
	return layers[key]

func triangles() -> int:
	var total := 0
	for key in counts:
		total += counts[key]
	return total

## One flat face: corner `o`, `du` to its right and `dv` up as seen from in front of it (the side its normal, du x dv,
## points to). Optional vertex colour for the materials that use it (the books).
func face(key: String, o: Vector3, du: Vector3, dv: Vector3, xform := Transform3D.IDENTITY, colour := Color.WHITE, unit := false) -> void:
	var st := _layer(key)
	var normal := du.cross(dv).normalized()
	var un := du.normalized()
	var vn := dv.normalized()
	var points := [o, o + du, o + du + dv, o + dv]
	var uvs: Array[Vector2] = []
	if unit:
		uvs = [Vector2(0, 1), Vector2(1, 1), Vector2(1, 0), Vector2(0, 0)]
	else:
		for p: Vector3 in points:
			uvs.append(Vector2(p.dot(un), -p.dot(vn)))
	var n := (xform.basis * normal).normalized()
	# Godot's front faces wind clockwise: bottom-left, top-right, bottom-right; bottom-left, top-left, top-right.
	for index in [0, 2, 1, 0, 3, 2]:
		st.set_normal(n)
		st.set_color(colour)
		st.set_uv(uvs[index])
		st.add_vertex(xform * (points[index] as Vector3))
	counts[key] += 2

## A flat face as face() does, its UVs a rectangle of a texture (Godot's UV space: `rect.position` the image's top
## left of the cell): the cell's left edge at `o`, its top along `dv` (an atlas cell, the books' spines and covers).
## `turn` quarter-turns the cell on the face (1: the cell's top along `du` instead).
func face_uv(key: String, o: Vector3, du: Vector3, dv: Vector3, rect: Rect2, xform := Transform3D.IDENTITY, colour := Color.WHITE, turn := 0) -> void:
	var st := _layer(key)
	var normal := du.cross(dv).normalized()
	var points := [o, o + du, o + du + dv, o + dv]
	var corners := [Vector2(rect.position.x, rect.end.y), rect.end, Vector2(rect.end.x, rect.position.y), rect.position]
	var uvs := []
	for k in 4:
		uvs.append(corners[(k + turn) % 4])
	var n := (xform.basis * normal).normalized()
	for index in [0, 2, 1, 0, 3, 2]:
		st.set_normal(n)
		st.set_color(colour)
		st.set_uv(uvs[index])
		st.add_vertex(xform * (points[index] as Vector3))
	counts[key] += 2

## A Blender prop (assets/nordic/props/<prop>.glb) placed at `xform`, its surfaces merged into a layer per material.
## Returns false (and adds nothing) when its file is missing.
func prop(prop_name: String, xform: Transform3D) -> bool:
	var made: Dictionary = Props.parts(prop_name)
	if made["meshes"].is_empty():
		return false
	for entry: Array in made["meshes"]:
		var mesh: Mesh = entry[0]
		var placed: Transform3D = xform * (entry[1] as Transform3D)
		for surface in mesh.get_surface_count():
			var source := mesh.surface_get_material(surface)
			var key: String = source.resource_name if source != null and source.resource_name != "" else "prop_" + prop_name
			var st := _layer(key)
			st.append_from(mesh, surface, placed)
			plain[key] = source
			var indices: int = mesh.surface_get_array_index_len(surface)
			counts[key] += (indices if indices > 0 else mesh.surface_get_array_len(surface)) / 3
	for label: String in made["markers"]:
		if label == "Marker_Light":
			lights.append(xform * (made["markers"][label] as Transform3D))
			light_props.append(prop_name)
	props_used[prop_name] = int(props_used.get(prop_name, 0)) + 1
	if SeatSpots.has(prop_name):
		seats.append([prop_name, xform])
	return true

## A seat the room draws itself (the lodge's window seat, Genesis's reading chairs), one of SeatSpots.SPECS, at `xform`
## (facing -Z, as a prop would).
func seat(furniture: String, xform: Transform3D) -> void:
	seats.append([furniture, xform])

## One triangle, facing the side `facing` points to (its winding is chosen to match).
func tri(key: String, a: Vector3, b: Vector3, c: Vector3, facing := Vector3.UP, xform := Transform3D.IDENTITY) -> void:
	var st := _layer(key)
	var normal := (b - a).cross(c - a)
	# Clockwise from the front: a normal (by the right hand) pointing away from the viewer.
	var points := [a, b, c] if normal.dot(facing) < 0.0 else [a, c, b]
	var n := (xform.basis * facing).normalized()
	for p: Vector3 in points:
		st.set_normal(n)
		st.set_color(Color.WHITE)
		st.set_uv(Vector2(p.x, p.z))
		st.add_vertex(xform * p)
	counts[key] += 1

## An axis-aligned box from `lo` to `hi` in its own frame, then moved by `xform`. `skip` names faces to leave out
## ("bottom", "top", "front" (-Z), "back" (+Z), "left" (-X), "right" (+X)) where they would never be seen.
func box(key: String, lo: Vector3, hi: Vector3, xform := Transform3D.IDENTITY, colour := Color.WHITE, skip: Array = [], unit := false) -> void:
	var d := hi - lo
	if not "right" in skip:
		face(key, Vector3(hi.x, lo.y, hi.z), Vector3(0, 0, -d.z), Vector3(0, d.y, 0), xform, colour, unit)
	if not "left" in skip:
		face(key, Vector3(lo.x, lo.y, lo.z), Vector3(0, 0, d.z), Vector3(0, d.y, 0), xform, colour, unit)
	if not "back" in skip:
		face(key, Vector3(lo.x, lo.y, hi.z), Vector3(d.x, 0, 0), Vector3(0, d.y, 0), xform, colour, unit)
	if not "front" in skip:
		face(key, Vector3(hi.x, lo.y, lo.z), Vector3(-d.x, 0, 0), Vector3(0, d.y, 0), xform, colour, unit)
	if not "top" in skip:
		face(key, Vector3(lo.x, hi.y, hi.z), Vector3(d.x, 0, 0), Vector3(0, 0, -d.z), xform, colour, unit)
	if not "bottom" in skip:
		face(key, Vector3(lo.x, lo.y, lo.z), Vector3(d.x, 0, 0), Vector3(0, 0, d.z), xform, colour, unit)

## A box given by its centre and size.
func block(key: String, centre: Vector3, size: Vector3, xform := Transform3D.IDENTITY, colour := Color.WHITE, skip: Array = []) -> void:
	box(key, centre - size * 0.5, centre + size * 0.5, xform, colour, skip)

## A vertical cylinder standing on `base` (open at the bottom unless `bottom`).
func cylinder(key: String, base: Vector3, radius: float, height: float, sides := 12, xform := Transform3D.IDENTITY, top := true, bottom := false, top_radius := -1.0) -> void:
	var st := _layer(key)
	var r1 := radius if top_radius < 0.0 else top_radius
	var slope := (radius - r1) / maxf(height, 0.0001)
	for k in sides:
		var a0 := TAU * k / sides
		var a1 := TAU * (k + 1) / sides
		var d0 := Vector3(sin(a0), 0, cos(a0))
		var d1 := Vector3(sin(a1), 0, cos(a1))
		var n0 := (xform.basis * Vector3(d0.x, slope, d0.z)).normalized()
		var n1 := (xform.basis * Vector3(d1.x, slope, d1.z)).normalized()
		var p00 := base + d0 * radius
		var p10 := base + d1 * radius
		var p01 := base + d0 * r1 + Vector3(0, height, 0)
		var p11 := base + d1 * r1 + Vector3(0, height, 0)
		var u0 := a0 * radius
		var u1 := a1 * radius
		# Seen from outside, d0 -> d1 runs to the right: clockwise is p00, p01, p11 and p00, p11, p10.
		for entry in [[p00, n0, Vector2(u0, 0)], [p01, n0, Vector2(u0, -height)], [p11, n1, Vector2(u1, -height)],
				[p00, n0, Vector2(u0, 0)], [p11, n1, Vector2(u1, -height)], [p10, n1, Vector2(u1, 0)]]:
			st.set_normal(entry[1])
			st.set_color(Color.WHITE)
			st.set_uv(entry[2])
			st.add_vertex(xform * (entry[0] as Vector3))
		counts[key] += 2
		if top and r1 > 0.0:
			_cap(st, xform, base + Vector3(0, height, 0), p11, p01, Vector3.UP)
			counts[key] += 1
		if bottom:
			_cap(st, xform, base, p00, p10, Vector3.DOWN)
			counts[key] += 1

func _cap(st: SurfaceTool, xform: Transform3D, centre: Vector3, a: Vector3, b: Vector3, normal: Vector3) -> void:
	var n := (xform.basis * normal).normalized()
	for p: Vector3 in [centre, a, b]:
		st.set_normal(n)
		st.set_color(Color.WHITE)
		st.set_uv(Vector2(p.x, p.z))
		st.add_vertex(xform * p)

## A flat disc or ring (inner > 0) lying on y, facing up: the light pads' rings, a lamp's lens.
func ring(key: String, centre: Vector3, outer: float, inner := 0.0, sides := 32, xform := Transform3D.IDENTITY, facing := Vector3.UP) -> void:
	var st := _layer(key)
	var basis := Basis.IDENTITY if facing == Vector3.UP else Basis(Quaternion(Vector3.UP, facing.normalized()))
	var n := (xform.basis * (basis * Vector3.UP)).normalized()
	for k in sides:
		var a0 := TAU * k / sides
		var a1 := TAU * (k + 1) / sides
		var o0 := centre + basis * Vector3(sin(a0) * outer, 0, cos(a0) * outer)
		var o1 := centre + basis * Vector3(sin(a1) * outer, 0, cos(a1) * outer)
		var tris: Array = []
		if inner <= 0.0:
			tris = [centre, o1, o0]
		else:
			var i0 := centre + basis * Vector3(sin(a0) * inner, 0, cos(a0) * inner)
			var i1 := centre + basis * Vector3(sin(a1) * inner, 0, cos(a1) * inner)
			tris = [i0, o1, o0, i0, i1, o1]
		for p: Vector3 in tris:
			st.set_normal(n)
			st.set_color(Color.WHITE)
			var local := p - centre
			st.set_uv(Vector2(local.x, local.z) / maxf(outer * 2.0, 0.001) + Vector2(0.5, 0.5))
			st.add_vertex(xform * p)
		counts[key] += tris.size() / 3

## One ArrayMesh with a surface per material, under `parent` as a MeshInstance3D called `label`. `materials` overrides
## the kit's material for a key (a lamp's own glow, the model's glass).
func commit(parent: Node3D, label: String, shadows := true, materials := {}) -> MeshInstance3D:
	var mesh := ArrayMesh.new()
	var keys := layers.keys()
	keys.sort()
	for key: String in keys:
		var st: SurfaceTool = layers[key]
		var material: Material = materials.get(key, Props.material(key, plain[key]) if plain.has(key) else Kit.material(key))
		var with_tangents := material is BaseMaterial3D and (material as BaseMaterial3D).normal_enabled
		if with_tangents:
			st.generate_tangents()
		st.set_material(material)
		st.commit(mesh)
		mesh.surface_set_name(mesh.get_surface_count() - 1, key)
	var instance := MeshInstance3D.new()
	instance.name = label
	instance.mesh = mesh
	instance.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON if shadows else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	if not seats.is_empty():
		instance.set_meta("seats", seats)
	parent.add_child(instance)
	return instance
