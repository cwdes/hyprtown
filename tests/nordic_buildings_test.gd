extends SceneTree
## The Nordic buildings import as the contract in assets/nordic/buildings/README.md says: each .glb (made by
## tools/blender/build.sh) loads; its visible meshes span the bounds the contract gives (so its origin is where
## the contract puts it: the centre of the footprint at floor level, the front facing -Z), within 10 cm, and the
## pieces that tile (boardwalk, landing, corner) to the millimetre; it stays under its triangle budget; its
## colliders came through as a StaticBody3D with a trimesh shape; its named nodes and markers are there; every
## material it uses is in the material table; the lodge's live window is a 3 x 1.8 m quad facing -Z with v = 0
## at its top and u = 0 at its left as seen from the room; a player-sized capsule walks from each building's stair
## foot up, through its door and into its rooms on the colliders alone; and, where the photographs have been fetched,
## the materials swap for them. (The stair up the fjord's cliff is cut into the rock by the world itself,
## scripts/nordic/cliff.gd; the walk probe climbs it.)
##   godot --headless --path . --script tests/nordic_buildings_test.gd
## W2's .glb files must have been imported (tools/import_assets.sh, or opening the editor) after a rebuild; the Mason's
## (assets/nordic/mason/, DECISIONS 187) are read as the bake reads them (scripts/nordic/buildings.gd).
const Wait = preload("res://tests/wait.gd")
const BuildingMaterials = preload("res://scripts/nordic/building_materials.gd")
const Buildings = preload("res://scripts/nordic/buildings.gd")

# name: [bounds min, bounds max, tolerance, triangle budget, nodes that must be there]
const CONTRACT := {
	"council_hall": [Vector3(-13.45, -1.2, -10.61), Vector3(13.45, 7.73, 13.85), 0.1, 40000,
		["Shell", "Glass", "Frames", "Deck", "Inscription", "Marker_StairFoot", "Marker_Entrance", "Marker_Fire", "Lamp_1",
		"Lamp_4", "Lamp_12"]],
	"lodge": [Vector3(-12.0, -1.6, -14.28), Vector3(16.78, 4.52, 12.0), 0.1, 60000,
		["Shell", "Glass", "Frames", "Deck", "Lights", "WindowFrame", "WindowScreen", "Marker_Arrival",
		"Marker_StairFront", "Marker_StairEast", "Marker_Courtyard", "Marker_Door_front", "Marker_Fire", "Lamp_1",
		"Marker_Screen_office", "Marker_Screen_living", "Marker_LinearFire", "Lamp_6", "Lamp_7"]],
	"builders_hall": [Vector3(-16.04, -1.4, -7.9), Vector3(15.0, 8.55, 7.9), 0.1, 60000,
		["Shell", "Glass", "Frames", "Lights", "Marker_ModelPlinth", "Marker_StairFoot", "Marker_Entrance", "Lamp_1"]],
	"correspondent_post": [Vector3(-6.03, -2.2, -7.23), Vector3(3.9, 6.75, 4.3), 0.1, 30000,
		["Shell", "Glass", "Frames", "Deck", "Lights", "Marker_Jetty", "Marker_Entrance", "Lamp_1"]],
	"genesis_cliff_house": [Vector3(-4.8, -1.2, -3.5), Vector3(4.5, 6.65, 3.85), 0.1, 30000,
		["Shell", "Glass", "Frames", "Lights", "Marker_Entrance", "Marker_Terrace", "Lamp_1"]],
	# The Workshop : its deck to the path, its teeth past the west wall.
	"claude_code": [Vector3(-3.7, -4.6, -5.54), Vector3(3.7, 4.08, 5.85), 0.1, 20000,
		["Shell", "Glass", "Frames", "Deck", "Marker_Entrance", "Marker_Desk", "Lamp_1", "Lamp_3"]],
	"jetty": [Vector3(-1.67, -3.4, -10.08), Vector3(1.67, 0.9, 10.0), 0.1, 15000,
		["Jetty", "Marker_ShoreEnd", "Marker_SeaEnd", "Marker_Boat"]],
	"boat": [Vector3(-0.85, -0.35, -2.64), Vector3(0.85, 1.1, 2.64), 0.1, 10000, ["Boat", "Canvas", "Marker_Bow"]],
	"radio_mast": [Vector3(-0.7, -0.6, -0.7), Vector3(0.7, 13.6, 0.7), 0.1, 10000, ["Mast", "MastLight", "Marker_Light"]],
	"formwork": [Vector3(-5.04, -0.2, -4.76), Vector3(5.79, 3.0, 4.99), 0.1, 20000,
		["Formwork", "Rebar", "SiteStand", "SiteLamp", "Marker_Lamp"]],
	"boardwalk_segment": [Vector3(-1.3, -3.0, -2.0), Vector3(1.3, 0.0, 2.0), 0.005, 2000, ["Boardwalk", "End_A", "End_B"]],
	"boardwalk_corner": [Vector3(-1.3, -3.0, -1.3), Vector3(1.3, 0.0, 1.3), 0.005, 2000, ["Boardwalk", "End_A", "End_B"]],
	"boardwalk_landing": [Vector3(-2.2, -3.0, -2.2), Vector3(2.2, 0.0, 2.2), 0.005, 3000,
		["Boardwalk", "End_N", "End_S", "End_E", "End_W"]],
}

# Walks: the ground level outside (the world's terrain, stood in for by a plane), then the points a player walks
# through in turn: up its stairs, through its doorway, into the room. Each must be reached on foot.
const WALKS := {
	# The council hall: from the boardwalk up its steps onto the stoa, in at the door, round the table, into each wing,
	# and round the gallery behind the drum (DECISIONS 195) from the west wing to the east.
	"council_hall": [-0.68, [Vector3(0.0, -0.68, -11.3), Vector3(0.0, -0.03, -9.0), Vector3(0.0, 0.0, -4.6),
		Vector3(0.0, 0.0, -3.4), Vector3(3.2, 0.0, -1.3), Vector3(4.9, 0.0, 0.0), Vector3(6.7, 0.0, 0.0),
		Vector3(4.9, 0.0, 0.0), Vector3(3.4, 0.0, 0.2), Vector3(2.4, 0.0, 2.6), Vector3(0.0, 0.0, 3.6), Vector3(-2.4, 0.0, 2.6),
		Vector3(-3.6, 0.0, 0.3), Vector3(-6.6, 0.0, 0.2), Vector3(-9.0, 0.0, 4.5), Vector3(-9.0, 0.0, 9.0),
		Vector3(0.0, 0.0, 9.0), Vector3(9.0, 0.0, 9.0), Vector3(9.0, 0.0, 2.0), Vector3(6.6, 0.0, 0.0)]],
	"lodge": [-0.94, [Vector3(6.0, -0.94, -15.0), Vector3(6.0, -0.04, -12.6), Vector3(3.8, -0.04, -9.0),
		Vector3(3.8, 0.0, -6.5), Vector3(4.5, 0.0, -1.0),
		# Into the private wing (the home base) and back: the doorway in the inner wall, the media wall's door.
		Vector3(9.1, 0.0, -1.0), Vector3(9.1, 0.0, 1.2), Vector3(9.25, 0.0, 4.6), Vector3(9.25, 0.0, 6.3),
		Vector3(5.0, 0.0, 7.5), Vector3(9.25, 0.0, 6.3), Vector3(9.25, 0.0, 4.6), Vector3(9.1, 0.0, 1.0), Vector3(9.1, 0.0, -1.0),
		Vector3(-4.6, 0.0, -0.6), Vector3(-4.6, 0.0, 3.0),
		Vector3(-2.4, 0.0, 2.7), Vector3(-0.8, -0.51, 2.7)]],
	"builders_hall": [-0.67, [Vector3(12.25, -0.67, -8.6), Vector3(12.25, -0.03, -6.6), Vector3(12.25, 0.0, -4.2),
		Vector3(0.0, 0.0, -3.8), Vector3(-11.5, 0.0, -3.8)]],
	"correspondent_post": [-0.6, [Vector3(-5.6, -0.04, -6.0), Vector3(1.66, -0.04, -5.4), Vector3(1.66, 0.0, -3.0),
		Vector3(0.0, 0.0, 2.6)]],
	"genesis_cliff_house": [0.0, [Vector3(-6.0, 0.0, 0.65), Vector3(-3.6, 0.0, 0.65), Vector3(-1.5, 0.0, 0.1),
		Vector3(2.9, 0.0, 0.1), Vector3(-1.5, 0.0, -1.5), Vector3(-1.5, -0.02, -3.2)]],
	"boardwalk_landing": [-2.0, [Vector3(0.0, 0.0, 1.9), Vector3(0.0, 0.0, -1.9), Vector3(1.9, 0.0, -1.9)]],
	# The Workshop: from the path onto its deck, in at the door, down the hall between the benches, up the
	# dais's steps to beside the desk.
	"claude_code": [-0.06, [Vector3(0.0, -0.06, -6.1), Vector3(0.0, -0.04, -5.0), Vector3(0.0, 0.0, -3.2),
		Vector3(0.0, 0.0, 2.0), Vector3(1.8, 0.45, 3.5), Vector3(1.8, 0.45, 4.8)]],
}

var finished := false

func _initialize() -> void:
	run.call_deferred()
	watchdog.call_deferred()

func watchdog() -> void:
	await create_timer(240.0).timeout
	if not finished:
		push_error("Nordic buildings test timed out after an assertion failed or a walk never ended.")
		quit(1)

func run() -> void:
	var table: Dictionary = BuildingMaterials.specs()
	var photographs := ResourceLoader.exists("res://assets/external/polyhaven/textures/wood_textured_concrete/wood_textured_concrete_diff_2k.jpg")
	for name in CONTRACT:
		var scene: Node3D = Buildings.load_model(name)
		assert(scene != null, "%s's model loads (W2's imported: run tools/import_assets.sh after building; the Mason's read from assets/nordic/mason/)." % name)
		root.add_child(scene)
		var entry: Array = CONTRACT[name]
		var box := AABB()
		var first := true
		var triangles := 0
		var materials := {}
		for mesh_instance in scene.find_children("*", "MeshInstance3D", true, false):
			var aabb: AABB = mesh_instance.global_transform * mesh_instance.get_aabb()
			box = aabb if first else box.merge(aabb)
			first = false
			var mesh: Mesh = mesh_instance.mesh
			for surface in mesh.get_surface_count():
				var arrays := mesh.surface_get_arrays(surface)
				var indices: PackedInt32Array = arrays[Mesh.ARRAY_INDEX]
				triangles += (indices.size() if indices.size() > 0 else (arrays[Mesh.ARRAY_VERTEX] as PackedVector3Array).size()) / 3
				var material := mesh.surface_get_material(surface)
				assert(material != null, "%s: %s has a material on surface %d." % [name, mesh_instance.name, surface])
				materials[material.resource_name] = true
		var low: Vector3 = entry[0]
		var high: Vector3 = entry[1]
		var tolerance: float = entry[2]
		assert(not first, "%s has meshes." % name)
		assert(worst((box.position - low).abs()) <= tolerance and worst((box.end - high).abs()) <= tolerance,
			"%s spans %s .. %s, the contract says %s .. %s (within %s m)." % [name, box.position, box.end, low, high, tolerance])
		assert(triangles <= entry[3], "%s has %d triangles, over its budget of %d." % [name, triangles, entry[3]])
		for wanted in entry[4]:
			assert(scene.find_child(wanted, true, false) != null, "%s has a node named %s." % [name, wanted])
		var body := scene.find_child("Collision", true, false)
		assert(body is StaticBody3D, "%s's colliders imported as a StaticBody3D." % name)
		var shapes := body.find_children("*", "CollisionShape3D", true, false)
		assert(shapes.size() > 0 and shapes[0].shape is ConcavePolygonShape3D, "%s's collider is a trimesh shape." % name)
		for material_name in materials:
			assert(table.has(material_name), "%s uses %s, which is in the material table." % [name, material_name])
		if photographs:
			assert(BuildingMaterials.apply(scene) > 0, "%s takes the photographed materials." % name)
		if WALKS.has(name):
			var walk: Array = WALKS[name]
			var stuck: String = await walk_through(scene, walk[0], walk[1])
			assert(stuck == "", "%s: a player walks from its stair foot through the door and in; stuck %s." % [name, stuck])
		match name:
			"lodge":
				check_window(scene)
		scene.queue_free()
		await process_frame
	finished = true
	Wait.done(self, "PASS: the Nordic buildings and their parts import within their contract's bounds and triangle budgets, with colliders, named nodes and markers, materials from the table, the lodge's live window the right way up, walks up the stairs and through the doors, and the photographed materials applied")

## Walks a player-sized capsule (0.3 m radius, 1.8 m tall, 4 m/s, snapping to the floor) through the points, on a
## ground plane at ground_y. Returns "" when it got through, or where it got stuck.
func walk_through(scene: Node3D, ground_y: float, points: Array) -> String:
	var ground := StaticBody3D.new()
	var plane := CollisionShape3D.new()
	plane.shape = WorldBoundaryShape3D.new()
	ground.add_child(plane)
	ground.position.y = ground_y
	scene.add_child(ground)
	var body := CharacterBody3D.new()
	var capsule := CollisionShape3D.new()
	capsule.shape = CapsuleShape3D.new()
	capsule.shape.radius = 0.3
	capsule.shape.height = 1.8
	capsule.position.y = 0.9
	body.add_child(capsule)
	body.floor_snap_length = 0.3
	body.floor_max_angle = deg_to_rad(46.0)
	scene.add_child(body)
	body.global_position = points[0] + Vector3(0, 0.05, 0)
	await physics_frame
	for target in points.slice(1):
		# Eight seconds of steps at 4 m/s, counted in steps, not on the clock: a window that stalls while it draws the
		# room the first time steps the physics only a few frames to catch up, and the walk is no further along.
		var steps := 8 * Engine.physics_ticks_per_second
		while true:
			var flat := Vector3(target.x - body.global_position.x, 0, target.z - body.global_position.z)
			if flat.length() < 0.25 and absf(body.global_position.y - target.y) < 0.12:
				break
			steps -= 1
			if steps < 0:
				return "at %s on the way to %s" % [body.global_position, target]
			var dt := 1.0 / Engine.physics_ticks_per_second
			var horizontal := flat.normalized() * minf(4.0, flat.length() / dt)
			body.velocity = Vector3(horizontal.x, body.velocity.y - 9.8 * dt, horizontal.z)
			if body.is_on_floor():
				body.velocity.y = minf(body.velocity.y, 0.0)
			body.move_and_slide()
			await physics_frame
	body.queue_free()
	ground.queue_free()
	return ""

func worst(offset: Vector3) -> float:
	return maxf(offset.x, maxf(offset.y, offset.z))

func check_window(scene: Node3D) -> void:
	var screen: MeshInstance3D = scene.find_child("WindowScreen", true, false)
	var arrays := screen.mesh.surface_get_arrays(0)
	var vertices: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	var uvs: PackedVector2Array = arrays[Mesh.ARRAY_TEX_UV]
	var normals: PackedVector3Array = arrays[Mesh.ARRAY_NORMAL]
	var box := screen.get_aabb()
	assert(absf(box.size.x - 3.0) < 0.01 and absf(box.size.y - 1.8) < 0.01 and box.size.z < 0.001,
		"The live window's screen is a flat 3 x 1.8 m quad: %s." % box.size)
	for i in vertices.size():
		var v := vertices[i]
		var top := v.y > box.get_center().y
		var room_left := v.x > box.get_center().x  # seen from the room (looking +Z), +X is on the left
		assert(is_equal_approx(uvs[i].y, 0.0) == top and is_equal_approx(uvs[i].x, 0.0) == room_left,
			"The screen's UV has (0, 0) at its top left as seen from the room: %s at %s." % [uvs[i], v])
		assert(normals[i].z < -0.99, "The screen faces -Z, out to the glass.")
