extends RefCounted
## Bake-time: the buildings and the grant architecture. The models are W2's (assets/nordic/buildings/*.glb, made by
## tools/blender/; their contract is that folder's README: metres, Y up, origin at the centre of the footprint at floor
## level, glass front and main entrance facing -Z, colliders in the file, `Marker_*` where things meet, `Lamp_*` where
## warm lights go inside). Each is taken into the baked scene as plain nodes (not a reference to its file) with the
## photographed CC0 surfaces put on by scripts/nordic/building_materials.gd, and a warm `InteriorLight` at each of its
## `Lamp_*` markers (scripts/nordic/light.gd sets their strength for each light, with the windows). A model whose
## file is missing gets a clean grey placeholder of the brief's footprint under the same name instead, so the world
## still bakes; the next bake picks the file up.
##   Buildings/<Name>/Model        W2's model (its own `Collision` body inside), or Placeholder (+ Collider)
##   Buildings/<Name>/Footing      concrete poured under its concrete wherever that hangs over the rock
##                                 (scripts/nordic/footings.gd), its deck posts carried down to the rock
## The interiors are furnished at runtime, beside `Model` (scripts/nordic/interiors/interiors.gd, from scripts/world.gd):
## they carry scripts, so they are never baked.
## The grant architecture (ART_DIRECTION.md: the jetty and boat for the Mailman's mail and GitHub, the radio mast
## for Genesis' `user.notify`, a small amber lamp where a contractor with an `ask` grant has its boardwalk land, the
## formwork on the draft islet while a contractor Genesis drafted waits for approval) is baked under `Grants`, each
## node saying in its `grant` metadata what makes it appear; scripts/nordic/grants.gd shows it only while the
## charter (or the approvals) the world receives say so.
const Layout = preload("res://scripts/nordic/layout.gd")
const Terrain = preload("res://scripts/nordic/terrain.gd")
const Materials = preload("res://scripts/nordic/materials.gd")
const Mesher = preload("res://scripts/nordic/mesher.gd")
const BuildingMaterials = preload("res://scripts/nordic/building_materials.gd")
const Footings = preload("res://scripts/nordic/footings.gd")
const HallPlinth = preload("res://scripts/nordic/hall_plinth.gd")

const FOLDER := "res://assets/nordic/buildings/"
## Every model W2 delivers, by file name (without .glb).
const MODELS := ["lodge", "builders_hall", "correspondent_post", "genesis_cliff_house", "lab", "claude_code", "council_hall", "jetty", "boat", "radio_mast",
	"formwork", "boardwalk_segment", "boardwalk_corner", "boardwalk_landing"]
## A warm light inside, at each `Lamp_*` marker (scripts/nordic/light.gd scales it by the light's `windows` share; a
## furnished room sets its own: interior_kit.gd building_lights()).
const INTERIOR_ENERGY := 1.0
const INTERIOR_RANGE := 7.0

## The Mason's buildings (DECISIONS 187): made in the sandbox from its scripts in tools/blender/mason/, under the same
## contract as W2's. The folder holds a .gdignore, so the editor never imports them: they are read here with
## GLTFDocument at bake time, and the bake saves them into the world as plain meshes like the rest.
const MASON_FOLDER := "res://assets/nordic/mason/"

static func model_path(label: String) -> String:
	if not ResourceLoader.exists(FOLDER + label + ".glb") and FileAccess.file_exists(MASON_FOLDER + label + ".glb"):
		return MASON_FOLDER + label + ".glb"
	return FOLDER + label + ".glb"

## W2's model if its file is there and imported, else null.
static func model(label: String) -> PackedScene:
	var path := FOLDER + label + ".glb"
	if not ResourceLoader.exists(path):
		return null
	return load(path) as PackedScene

## A model as plain nodes as its file has it (W2's imported, or the Mason's read here), or null when there is none.
static func load_model(label: String) -> Node3D:
	var scene := model(label)
	if scene != null:
		return scene.instantiate() as Node3D
	return mason_model(label)

## The Mason's model `label` (assets/nordic/mason/<label>.glb) read as the importer would bring W2's in: each
## `<Name>-colonly` mesh made a StaticBody3D `<Name>` with one trimesh shape (and no visible mesh), the markers empty
## Node3Ds, tangents on every surface (the photographed materials have normal maps). Null when there is no file or it
## doesn't read.
static func mason_model(label: String) -> Node3D:
	return read_model(MASON_FOLDER + label + ".glb", label)

## A building's .glb at `path` read at run time, as the importer would bring it in (see mason_model()).
static func read_model(path: String, label: String) -> Node3D:
	if not FileAccess.file_exists(path):
		return null
	var document := GLTFDocument.new()
	var state := GLTFState.new()
	var error := document.append_from_file(path, state)
	if error != OK:
		push_warning("The Mason's model %s did not load (%s)." % [path, error_string(error)])
		return null
	var root := document.generate_scene(state) as Node3D
	if root == null:
		return null
	root.name = label
	for mesh_instance: MeshInstance3D in root.find_children("*", "MeshInstance3D", true, false):
		if mesh_instance.mesh == null:
			continue
		if String(mesh_instance.name).ends_with("-colonly"):
			var body := StaticBody3D.new()
			body.name = String(mesh_instance.name).trim_suffix("-colonly")
			body.transform = mesh_instance.transform
			var shape := CollisionShape3D.new()
			shape.shape = mesh_instance.mesh.create_trimesh_shape()
			body.add_child(shape)
			var parent := mesh_instance.get_parent()
			parent.add_child(body)
			parent.remove_child(mesh_instance)
			mesh_instance.free()
		else:
			mesh_instance.mesh = _with_tangents(mesh_instance.mesh)
	return root

## The mesh again with tangents generated on each surface that has UVs and none.
static func _with_tangents(mesh: Mesh) -> Mesh:
	var result := ArrayMesh.new()
	for surface in mesh.get_surface_count():
		var arrays := mesh.surface_get_arrays(surface)
		var tool := SurfaceTool.new()
		tool.create_from(mesh, surface)
		if arrays[Mesh.ARRAY_TANGENT] == null and arrays[Mesh.ARRAY_TEX_UV] != null:
			tool.generate_tangents()
		result.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, tool.commit_to_arrays())
		result.surface_set_material(surface, mesh.surface_get_material(surface))
		result.surface_set_name(surface, mesh.surface_get_name(surface))
	result.resource_name = mesh.resource_name
	return result

## A model as plain nodes with its photographed surfaces, or null when its file is missing.
static func instance_model(label: String) -> Node3D:
	var node := load_model(label)
	if node == null:
		return null
	# Saved with the world as its own nodes, so the materials set on them are kept (a reference to the file would
	# bring the file's plain materials back).
	node.scene_file_path = ""
	BuildingMaterials.apply(node)
	return node

## The bounds of every mesh under `node`, in `node`'s own frame (it need not be in a tree).
static func extent(node: Node3D) -> AABB:
	var result := AABB()
	var first := true
	for child in node.find_children("*", "MeshInstance3D", true, false):
		var instance := child as MeshInstance3D
		if instance.mesh == null:
			continue
		var box := _relative(instance, node) * instance.mesh.get_aabb()
		result = box if first else result.merge(box)
		first = false
	return result

static func _relative(node: Node, root: Node) -> Transform3D:
	var result := Transform3D.IDENTITY
	var walk: Node = node
	while walk != null and walk != root:
		if walk is Node3D:
			result = (walk as Node3D).transform * result
		walk = walk.get_parent()
	return result

static func build(world: Node3D) -> void:
	var Nordic: GDScript = load("res://scripts/nordic/nordic.gd")
	var root := Node3D.new()
	root.name = "Buildings"
	world.add_child(root)
	var loaded := PackedStringArray()
	for label: String in Layout.BUILDINGS:
		var spec: Dictionary = Layout.BUILDINGS[label]
		var holder := place(root, label, Layout.building_transform(label), spec["size"], Layout.LODGE_WINGS if label == "lodge" else [])
		if holder.has_meta("model"):
			loaded.append(label)
		# Its decks and terraces are floors (arrival points and stands are put on them).
		var xform := Layout.building_transform(label)
		var bx := xform.basis * Vector3.RIGHT
		var bz := xform.basis * Vector3.BACK
		var frame := Transform2D(Vector2(bx.x, bx.z), Vector2(bz.x, bz.z), Vector2(xform.origin.x, xform.origin.z))
		for entry: Array in Layout.MODEL_FLOORS.get(label, []):
			Nordic.add_floor(entry[0], xform.origin.y + float(entry[1]), frame)
		for entry: Array in Layout.ROOM_FLOORS.get(label, []):
			Nordic.add_floor(entry[0], xform.origin.y + float(entry[1]), frame)
	grants(world)
	print("Nordic buildings: %d placed, W2's models for: %s." % [Layout.BUILDINGS.size(), ", ".join(loaded) if not loaded.is_empty() else "none (placeholders)"])

## One building at `xform`: W2's model with its interior lights, or the placeholder.
static func place(parent: Node3D, label: String, xform: Transform3D, size: Vector3, wings: Array = []) -> Node3D:
	var holder := Node3D.new()
	holder.name = label.to_pascal_case()
	holder.transform = xform
	parent.add_child(holder)
	var instance := instance_model(label)
	if instance:
		instance.name = "Model"
		holder.add_child(instance)
		holder.set_meta("model", model_path(label))
		_check_markers(label, instance)
		_interior_lights(holder, instance)
		if instance.find_children("*", "CollisionObject3D", true, false).is_empty():
			_trimesh_collider(holder, instance)
		# Where it meets the rock: its decks' posts go on down to the rock, and its concrete gets a footing wherever it
		# hangs over it.
		ground_feet(holder, instance)
		Footings.under(holder, _solid_meshes(instance), CONCRETE)
		# Builder's hall: a stepped plinth all round, so it is walked into from any side (scripts/nordic/hall_plinth.gd).
		if label == "builders_hall":
			HallPlinth.build(holder, instance)
		# The Lab's roof is lower than the hill behind it, and its collision is walls with no lid: a run and a jump off the
		# hill lands on a wall's top, over the open room.
		if label == "lab":
			_roof_lid(holder, instance)
	else:
		placeholder(holder, size, wings)
	return holder

## The concrete surfaces of W2's models (assets/nordic/materials/materials.json), which get footings.
const CONCRETE := ["nordic_concrete", "nordic_concrete_floor"]

## The meshes of a model that are solid (not its glass, light strips or the lodge's live window).
static func _solid_meshes(instance: Node3D) -> Array:
	var result := []
	for mesh: MeshInstance3D in instance.find_children("*", "MeshInstance3D", true, false):
		if not (mesh.name in ["Glass", "Lights", "WindowScreen", "WindowFrame", "MastLight", "SiteLamp"]):
			result.append(mesh)
	return result

## W2's decks, jetties and footings stand on posts that reach a fixed depth under their floor (1.6 to 3.4 m: the
## README); where the rock or the sea floor is deeper, each post's foot (a vertex at the model's lowest level) goes on
## down to 0.3 m into it, so nothing stops short in the water or over a dip in the rock.
static func ground_feet(holder: Node3D, instance: Node3D) -> int:
	var frame := holder.transform
	var meshes := instance.find_children("*", "MeshInstance3D", true, false)
	var lowest := INF
	for mesh: MeshInstance3D in meshes:
		if mesh.mesh:
			lowest = minf(lowest, (_relative(mesh, holder) * mesh.mesh.get_aabb()).position.y)
	var moved := 0
	for mesh: MeshInstance3D in meshes:
		if mesh.mesh == null:
			continue
		var local := _relative(mesh, holder)
		if (local * mesh.mesh.get_aabb()).position.y > lowest + 0.05:
			continue
		var to_world := frame * local
		var back := to_world.affine_inverse()
		var result := ArrayMesh.new()
		var changed := false
		for surface in mesh.mesh.get_surface_count():
			var arrays := mesh.mesh.surface_get_arrays(surface)
			var vertices: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
			var material := mesh.get_surface_override_material(surface)
			if material == null:
				material = mesh.mesh.surface_get_material(surface)
			# Concrete gets a footing instead (Footings), never a stretched wall.
			var concrete := material != null and material.resource_name in CONCRETE
			for k in vertices.size():
				if concrete:
					break
				var world := to_world * vertices[k]
				if (local * vertices[k]).y > lowest + 0.05:
					continue
				var foot := Terrain.height_at(world.x, world.z) - 0.3
				if foot < world.y:
					vertices[k] = back * Vector3(world.x, foot, world.z)
					changed = true
					moved += 1
			arrays[Mesh.ARRAY_VERTEX] = vertices
			result.add_surface_from_arrays(mesh.mesh.surface_get_primitive_type(surface), arrays)
			result.surface_set_material(surface, mesh.mesh.surface_get_material(surface))
			result.surface_set_name(surface, (mesh.mesh as ArrayMesh).surface_get_name(surface) if mesh.mesh is ArrayMesh else "")
		if changed:
			mesh.mesh = result
	return moved

## The ways are laid to W2's markers (Layout.MODEL_MARKERS); say so if a model's marker has moved.
static func _check_markers(label: String, instance: Node3D) -> void:
	var expected: Dictionary = Layout.MODEL_MARKERS.get(label, {})
	for marker_name: String in expected:
		var marker := instance.find_child(marker_name, true, false) as Node3D
		if marker == null:
			push_warning("%s has no %s: the way to it is laid to where it was." % [label, marker_name])
			continue
		var found := _relative(marker, instance).origin
		if found.distance_to(expected[marker_name]) > 0.3:
			push_warning("%s's %s is at %s, not %s: move the way to it in scripts/nordic/layout.gd." % [label, marker_name, found, expected[marker_name]])

## A warm light at each of the model's `Lamp_*` markers (the files carry the light strips' glow, not lights).
static func _interior_lights(holder: Node3D, instance: Node3D) -> void:
	for marker in instance.find_children("Lamp_*", "Node3D", true, false):
		var light := OmniLight3D.new()
		light.name = "InteriorLight_" + String(marker.name).trim_prefix("Lamp_")
		light.position = _relative(marker, holder).origin
		light.light_color = Color("ffd4a8")
		light.light_energy = INTERIOR_ENERGY
		light.omni_range = INTERIOR_RANGE
		light.omni_attenuation = 1.2
		light.shadow_enabled = false
		light.set_meta("authored_energy", INTERIOR_ENERGY)
		holder.add_child(light)

## An invisible lid over a model's collision, from its top 3.5 m up and 0.2 m past its walls: nothing lands on the roof
## (no one walks there) and the walls' tops can't be stood on. Only above the roof, never along a walked edge.
static func _roof_lid(holder: Node3D, instance: Node3D) -> void:
	var box := AABB()
	var first := true
	for shape_node in instance.find_children("*", "CollisionShape3D", true, false):
		var concave := (shape_node as CollisionShape3D).shape as ConcavePolygonShape3D
		if concave == null:
			continue
		var xform := instance.transform * _relative(shape_node as Node3D, instance)
		for point in concave.get_faces():
			var local := xform * point
			box = AABB(local, Vector3.ZERO) if first else box.expand(local)
			first = false
	if first:
		return
	var body := StaticBody3D.new()
	body.name = "RoofLid"
	var shape := CollisionShape3D.new()
	var lid := BoxShape3D.new()
	lid.size = Vector3(box.size.x + 0.4, 3.5, box.size.z + 0.4)
	shape.shape = lid
	shape.position = Vector3(box.get_center().x, box.end.y + 1.75, box.get_center().z)
	body.add_child(shape)
	holder.add_child(body)

static func _trimesh_collider(holder: Node3D, instance: Node3D) -> void:
	var faces := PackedVector3Array()
	for child in instance.find_children("*", "MeshInstance3D", true, false):
		var mesh_instance := child as MeshInstance3D
		if mesh_instance.mesh == null:
			continue
		var xform := instance.transform * _relative(mesh_instance, instance)
		for point in mesh_instance.mesh.get_faces():
			faces.append(xform * point)
	if faces.is_empty():
		return
	var body := StaticBody3D.new()
	body.name = "Collider"
	var shape := CollisionShape3D.new()
	var trimesh := ConcavePolygonShape3D.new()
	trimesh.set_faces(faces)
	shape.shape = trimesh
	body.add_child(shape)
	holder.add_child(body)

## A clean grey box of the footprint (concrete-coloured), with a roof slab a little over it and its glass front lit
## from inside, so which way it faces reads from afar. `wings` (an L-shaped lodge): [size, offset] boxes instead of one.
static func placeholder(holder: Node3D, size: Vector3, wings: Array = []) -> void:
	var node := Node3D.new()
	node.name = "Placeholder"
	holder.add_child(node)
	var boxes := []
	if wings.is_empty():
		boxes.append([Vector3(size.x, 0, size.z), Vector3.ZERO])
	else:
		# The lodge: its main wing along the front half, a wing back from one end (W2's back wing is at -X).
		var main: Vector3 = wings[0]
		var back: Vector3 = wings[1]
		boxes.append([Vector3(main.x, 0, main.z), Vector3(0, 0, -size.z * 0.5 + main.z * 0.5)])
		boxes.append([Vector3(back.x, 0, back.z), Vector3(-size.x * 0.5 + back.x * 0.5, 0, size.z * 0.5 - back.z * 0.5)])
	var body := Mesher.begin()
	var roof := Mesher.begin()
	var frames := Mesher.begin()
	var glass := Mesher.begin()
	var collider := StaticBody3D.new()
	collider.name = "Collider"
	holder.add_child(collider)
	var height := size.y
	for box: Array in boxes:
		var footprint: Vector3 = box[0]
		var offset: Vector3 = box[1]
		# Walls from below the ground (it is never level under a box) to under the roof.
		Mesher.block(body, offset + Vector3(-footprint.x * 0.5, -1.2, -footprint.z * 0.5), offset + Vector3(footprint.x * 0.5, height - 0.35, footprint.z * 0.5), 0.5)
		Mesher.block(roof, offset + Vector3(-footprint.x * 0.5 - 0.6, height - 0.35, -footprint.z * 0.5 - 0.9), offset + Vector3(footprint.x * 0.5 + 0.6, height, footprint.z * 0.5 + 0.6), 0.5)
		var shape := CollisionShape3D.new()
		var cube := BoxShape3D.new()
		cube.size = Vector3(footprint.x, height + 1.2, footprint.z)
		shape.shape = cube
		shape.position = offset + Vector3(0, height * 0.5 - 0.6, 0)
		collider.add_child(shape)
	# The glass front on the first box's -Z face: a lit pane behind black steel mullions every 1.5 m.
	var front: Vector3 = boxes[0][0]
	var front_offset: Vector3 = boxes[0][1]
	var z := front_offset.z - front.z * 0.5 - 0.01
	var width := front.x - 1.2
	var low := 0.05
	var high := height - 0.5
	Mesher.block(glass, Vector3(front_offset.x - width * 0.5, low, z - 0.02), Vector3(front_offset.x + width * 0.5, high, z), 0.5)
	var bays := int(round(width / 1.5))
	for k in bays + 1:
		var x := front_offset.x - width * 0.5 + width * k / bays
		Mesher.block(frames, Vector3(x - 0.04, low, z - 0.08), Vector3(x + 0.04, high, z - 0.01))
	Mesher.block(frames, Vector3(front_offset.x - width * 0.5, high, z - 0.08), Vector3(front_offset.x + width * 0.5, high + 0.08, z - 0.01))
	Mesher.instance(node, "Walls", Mesher.commit(body, Materials.concrete()))
	Mesher.instance(node, "Roof", Mesher.commit(roof, Materials.concrete(Color(0.82, 0.82, 0.8))))
	Mesher.instance(node, "Mullions", Mesher.commit(frames, Materials.black_steel()), false)
	var pane := Mesher.instance(node, "Window", Mesher.commit(glass, Materials.glow("window")), false)
	Materials.mark_glow(pane, "window", 1.6)

# ---- grant architecture ---------------------------------------------------------------------------------------------

static func grants(world: Node3D) -> void:
	var root := Node3D.new()
	root.name = "Grants"
	world.add_child(root)
	var mail := {"contractor": "correspondent", "prefixes": ["mail.", "github."]}
	var jetty := _grant_place(root, "jetty", Layout.JETTY, mail)
	if not jetty.has_meta("model"):
		_jetty_placeholder(jetty)
	var boat := _grant_place(root, "boat", Layout.BOAT, mail)
	if not boat.has_meta("model"):
		_boat_placeholder(boat)
	var mast := _grant_place(root, "radio_mast", Layout.MAST, {"contractor": "genesis", "prefixes": ["user.notify"]})
	if not mast.has_meta("model"):
		_mast_placeholder(mast)
	# The formwork on the draft islet, while a contractor Genesis drafted waits for the owner (approvals of kind
	# contractor.create). Placed on the islet's levelled rock.
	var formwork := _grant_place(root, "formwork", Layout.DRAFT["formwork"], {"approval": "contractor.create"})
	if not formwork.has_meta("model"):
		_formwork_placeholder(formwork)
	# The amber lamps where each contractor's boardwalk lands (shown while it holds an `ask` grant).
	var landings := {"genesis": "west", "builder": "hall", "correspondent": "post"}
	for contractor_id: String in landings:
		_ask_lamp(root, contractor_id, Layout.BOARDWALKS[landings[contractor_id]])

static func _grant_place(root: Node3D, label: String, spec: Dictionary, grant: Dictionary) -> Node3D:
	var holder := Node3D.new()
	holder.name = label.to_pascal_case()
	holder.transform = Transform3D(Layout.facing_basis(spec["facing"]), spec["at"])
	holder.set_meta("grant", grant)
	root.add_child(holder)
	var instance := instance_model(label)
	if instance:
		instance.name = "Model"
		holder.add_child(instance)
		holder.set_meta("model", model_path(label))
		if label != "boat":
			ground_feet(holder, instance)
			Footings.under(holder, _solid_meshes(instance), CONCRETE)
	return holder

## A timber jetty 3 m wide and 20 m long (local Z), deck at the origin's level, on posts to the sea floor.
static func _jetty_placeholder(holder: Node3D) -> void:
	var deck := Mesher.begin()
	var frame := Mesher.begin()
	var half := Vector2(1.5, 10.0)
	Mesher.quad(deck, Vector3(-half.x, 0, -half.y), Vector3(half.x, 0, -half.y), Vector3(half.x, 0, half.y), Vector3(-half.x, 0, half.y),
		Vector3.UP, Vector2(0, 0), Vector2(0, 3.0 / 2.2), Vector2(20.0 / 0.75, 3.0 / 2.2), Vector2(20.0 / 0.75, 0))
	Mesher.block(frame, Vector3(-half.x, -0.25, -half.y), Vector3(half.x, -0.002, half.y), 0.5)
	var origin := holder.transform.origin
	for k in 9:
		var z := -half.y + 0.4 + k * (half.y * 2.0 - 0.8) / 8.0
		for x in [-half.x + 0.15, half.x - 0.15]:
			var world_foot := holder.transform * Vector3(x, 0, z)
			var ground := maxf(Terrain.height_at(world_foot.x, world_foot.z), Terrain.SEA_FLOOR)
			Mesher.post(frame, Vector3(x, ground - origin.y - 0.5, z), Vector3(x, 0.6 if k % 2 == 0 else -0.25, z), 0.12)
	Mesher.instance(holder, "Deck", Mesher.commit(deck, Materials.decking()))
	Mesher.instance(holder, "Frame", Mesher.commit(frame, Materials.timber()))
	var top := PackedVector3Array([Vector3(-half.x, 0, -half.y), Vector3(half.x, 0, -half.y), Vector3(half.x, 0, half.y), Vector3(-half.x, 0, half.y)])
	var body := Mesher.slab_collider(holder, "Collider", top)
	body.set_meta("grant_collider", true)

## A small open timber boat, about 6 m, moored afloat (its origin at the waterline).
static func _boat_placeholder(holder: Node3D) -> void:
	var st := Mesher.begin()
	var length := 6.0
	var beam := 1.7
	var stations := 9
	var rings: Array = []
	for s in stations:
		var t := float(s) / (stations - 1)
		var z := (t - 0.5) * length
		var w := beam * 0.5 * sin(PI * clampf(t * 0.96 + 0.02, 0.0, 1.0)) ** 0.7
		var sheer := 0.55 + 0.25 * pow(absf(t - 0.5) * 2.0, 2.0)
		rings.append([Vector3(-w, sheer, z), Vector3(-w * 0.7, -0.15, z), Vector3(0, -0.35, z), Vector3(w * 0.7, -0.15, z), Vector3(w, sheer, z)])
	for s in stations - 1:
		var a: Array = rings[s]
		var b: Array = rings[s + 1]
		for k in 4:
			var mid: Vector3 = (a[k] + a[k + 1]) * 0.5
			var n := Vector3(mid.x, mid.y + 0.1, 0.0).normalized()
			n = Vector3(n.x, n.y, 0).normalized()
			Mesher.quad(st, a[k], a[k + 1], b[k + 1], b[k], n)
			Mesher.quad(st, b[k], b[k + 1], a[k + 1], a[k], -n)
	Mesher.instance(holder, "Hull", Mesher.commit(st, Materials.timber()))

## A slender steel mast, 12 m: three legs tapering to the top, rings every 2 m, an antenna and a small red light.
static func _mast_placeholder(holder: Node3D) -> void:
	var st := Mesher.begin()
	var legs := 3
	for k in legs:
		var angle := TAU * k / legs
		Mesher.post(st, Vector3(cos(angle) * 0.45, -0.3, sin(angle) * 0.45), Vector3(cos(angle) * 0.12, 11.0, sin(angle) * 0.12), 0.035, 6)
	for level in range(1, 6):
		var y := level * 2.0
		var r := lerpf(0.45, 0.12, y / 11.0)
		for k in legs:
			var a := TAU * k / legs
			var b := TAU * (k + 1) / legs
			Mesher.post(st, Vector3(cos(a) * r, y, sin(a) * r), Vector3(cos(b) * r, y, sin(b) * r), 0.018, 4)
	Mesher.post(st, Vector3(0, 10.8, 0), Vector3(0, 12.4, 0), 0.025, 6)
	Mesher.instance(holder, "Mast", Mesher.commit(st, Materials.black_steel()))
	var beacon := MeshInstance3D.new()
	beacon.name = "Beacon"
	var sphere := SphereMesh.new()
	sphere.radius = 0.07
	sphere.height = 0.14
	beacon.mesh = sphere
	beacon.position = Vector3(0, 12.45, 0)
	var red := StandardMaterial3D.new()
	red.albedo_color = Color("3a0a08")
	red.emission_enabled = true
	red.emission = Color("ff3a2a")
	red.emission_energy_multiplier = 4.0
	beacon.material_override = red
	beacon.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	holder.add_child(beacon)

## Timber formwork: the outline of a pavilion in boards and props, on the levelled rock.
static func _formwork_placeholder(holder: Node3D) -> void:
	var st := Mesher.begin()
	var half := Vector2(5.0, 4.0)
	for x in [-half.x, half.x]:
		for z in [-half.y, half.y]:
			Mesher.block(st, Vector3(x - 0.07, -0.3, z - 0.07), Vector3(x + 0.07, 3.0, z + 0.07), 0.6)
	for k in range(-4, 5):
		var x := half.x * k / 4.0
		for z in [-half.y, half.y]:
			Mesher.block(st, Vector3(x - 0.04, -0.3, z - 0.04), Vector3(x + 0.04, 2.6, z + 0.04), 0.6)
	for y in [0.6, 1.4, 2.2, 3.0]:
		Mesher.block(st, Vector3(-half.x, y - 0.05, -half.y - 0.04), Vector3(half.x, y + 0.05, -half.y + 0.04), 0.6)
		Mesher.block(st, Vector3(-half.x, y - 0.05, half.y - 0.04), Vector3(half.x, y + 0.05, half.y + 0.04), 0.6)
		Mesher.block(st, Vector3(-half.x - 0.04, y - 0.05, -half.y), Vector3(-half.x + 0.04, y + 0.05, half.y), 0.6)
		Mesher.block(st, Vector3(half.x - 0.04, y - 0.05, -half.y), Vector3(half.x + 0.04, y + 0.05, half.y), 0.6)
	Mesher.instance(holder, "Formwork", Mesher.commit(st, Materials.concrete(Color(0.85, 0.72, 0.52))))

## A small fixed amber lamp beside where a boardwalk lands (the owner's rule: nothing moves): just off the deck's edge
## at its end, on whichever side has rock or a floor under it (the landing's concrete, the post's deck), never over
## the water.
static func _ask_lamp(root: Node3D, contractor_id: String, route: Array) -> void:
	var Nordic: GDScript = load("res://scripts/nordic/nordic.gd")
	var at: Vector3 = route[-1]
	var before: Vector3 = route[-2]
	var along := Vector3(at.x - before.x, 0.0, at.z - before.z).normalized()
	var left := Vector3(along.z, 0.0, -along.x)
	var holder := Node3D.new()
	holder.name = "AskLamp_" + contractor_id
	var offside := Layout.DECK_WIDTH * 0.5 + 0.35
	holder.position = at + left * offside + along * 0.6
	# Beside the deck's end, else just past it (onto the landing's concrete, say): the first spot with rock or a floor
	# under all of the lamp's foot.
	for spot: Vector3 in [at + left * offside - along * 0.3, at - left * offside - along * 0.3,
			at + left * offside + along * 0.6, at - left * offside + along * 0.6]:
		var dry := true
		for corner: Vector2 in [Vector2(-0.25, -0.25), Vector2(0.25, -0.25), Vector2(0.25, 0.25), Vector2(-0.25, 0.25)]:
			dry = dry and Nordic.floor_height(spot.x + corner.x, spot.z + corner.y) > Layout.SEA_LEVEL + 0.4
		if dry:
			holder.position = spot
			break
	holder.set_meta("grant", {"contractor": contractor_id, "mode": "ask"})
	root.add_child(holder)
	var ground: float = Nordic.floor_height(holder.position.x, holder.position.z)
	# On the rock or the floor it stands on (a spot over the water only if none was dry, at the deck's height less a little).
	holder.position.y = ground if ground > Layout.SEA_LEVEL + 0.4 else at.y - 0.3
	var st := Mesher.begin()
	Mesher.block(st, Vector3(-0.08, -0.3, -0.08), Vector3(0.08, 0.95, 0.08), 1.0)
	Mesher.instance(holder, "Post", Mesher.commit(st, Materials.black_steel()))
	var lens := MeshInstance3D.new()
	lens.name = "Lens"
	var cube := BoxMesh.new()
	cube.size = Vector3(0.14, 0.16, 0.14)
	lens.mesh = cube
	lens.position = Vector3(0, 1.03, 0)
	var amber := StandardMaterial3D.new()
	amber.albedo_color = Color("3b2406")
	amber.emission_enabled = true
	amber.emission = Color("ffa31a")
	amber.emission_energy_multiplier = 6.0
	lens.material_override = amber
	lens.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	holder.add_child(lens)
	var light := OmniLight3D.new()
	light.name = "AskLight"
	light.position = Vector3(0, 1.1, 0)
	light.light_color = Color("ffa31a")
	light.light_energy = 1.4
	light.omni_range = 4.0
	holder.add_child(light)
