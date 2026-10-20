extends RefCounted
## Props placed and merged (scripts/nordic/props.gd): a surface per material (named after it), their lights' places and
## their colliders' faces.
##
##   var batch := PropBatch.new()
##   batch.add("deck_chair", Transform3D(Basis(Vector3.UP, 0.4), Vector3(3, 0, -9)))
##   batch.commit(parent, "DeckProps")     # one MeshInstance3D, a surface per material
const Props = preload("res://scripts/nordic/props.gd")
const SeatSpots = preload("res://scripts/seating/seat_spots.gd")

var layers := {}        # material name -> SurfaceTool
var plain := {}         # material name -> the file's own material (the fallback)
var counts := {}        # prop -> how many placed
var lights: Array[Transform3D] = []
var light_props: Array[String] = []
var collider_faces := PackedVector3Array()
var triangles := 0
## The seats placed, [prop, transform] (scripts/seating/seat_spots.gd), for the world's seat markers.
var seats := []

## Places `prop` at `xform` (in the batch's frame). Returns false when its file is missing.
func add(prop: String, xform: Transform3D, solid := true) -> bool:
	var made: Dictionary = Props.parts(prop)
	if made["meshes"].is_empty():
		return false
	for entry: Array in made["meshes"]:
		var mesh: Mesh = entry[0]
		var placed: Transform3D = xform * (entry[1] as Transform3D)
		for surface in mesh.get_surface_count():
			var source := mesh.surface_get_material(surface)
			var key: String = source.resource_name if source != null and source.resource_name != "" else "prop_%s_%d" % [prop, surface]
			if not layers.has(key):
				var st := SurfaceTool.new()
				st.begin(Mesh.PRIMITIVE_TRIANGLES)
				layers[key] = st
				plain[key] = source
			(layers[key] as SurfaceTool).append_from(mesh, surface, placed)
			triangles += mesh.surface_get_array_index_len(surface) / 3 if mesh.surface_get_array_index_len(surface) > 0 else mesh.surface_get_array_len(surface) / 3
	for label: String in made["markers"]:
		if label == "Marker_Light":
			lights.append(xform * (made["markers"][label] as Transform3D))
			light_props.append(prop)
	if solid:
		for point in made["faces"]:
			collider_faces.append(xform * point)
	counts[prop] = int(counts.get(prop, 0)) + 1
	if SeatSpots.has(prop):
		seats.append([prop, xform])
	return true

func empty() -> bool:
	return layers.is_empty()

## The merged mesh: a surface per material, the shared materials on it (`overrides` by material name).
func mesh(overrides := {}) -> ArrayMesh:
	var result := ArrayMesh.new()
	var keys := layers.keys()
	keys.sort()
	for key: String in keys:
		var st: SurfaceTool = layers[key]
		var shared: Material = overrides.get(key, Props.material(key, plain[key]))
		st.set_material(shared)
		st.commit(result)
		result.surface_set_name(result.get_surface_count() - 1, key)
	return result

## The merged mesh as a MeshInstance3D called `label` under `parent`.
func commit(parent: Node3D, label: String, shadows := true, overrides := {}) -> MeshInstance3D:
	var instance := MeshInstance3D.new()
	instance.name = label
	instance.mesh = mesh(overrides)
	instance.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON if shadows else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent.add_child(instance)
	return instance

## The placed props' colliders as one static body (a trimesh) under `parent`, or null when none is solid.
func collider(parent: Node3D, label := "PropCollision") -> StaticBody3D:
	if collider_faces.is_empty():
		return null
	var body := StaticBody3D.new()
	body.name = label
	var shape := CollisionShape3D.new()
	var trimesh := ConcavePolygonShape3D.new()
	trimesh.set_faces(collider_faces)
	shape.shape = trimesh
	body.add_child(shape)
	parent.add_child(body)
	return body
