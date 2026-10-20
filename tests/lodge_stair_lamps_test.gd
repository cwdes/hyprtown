extends SceneTree
## The lanterns at the lodge's deck stairs (scripts/nordic/boardwalks.gd _stair_pair()): a pair at each stair's foot,
## one either side of the stair, each standing on the decking across its foot (its post on the boards, not floating or
## sunk), and none in the stair's treads.
##   godot --headless --path . --script tests/lodge_stair_lamps_test.gd
const Wait = preload("res://tests/wait.gd")
const Layout = preload("res://scripts/nordic/layout.gd")
const Boardwalks = preload("res://scripts/nordic/boardwalks.gd")

func _initialize() -> void:
	OS.set_environment("AGORA_PORT", "1")
	run.call_deferred()

## The first solid surface under (x, z) from `from_y` down, past bodies that walk.
func floor_at(space: PhysicsDirectSpaceState3D, x: float, z: float, from_y: float) -> float:
	var exclude: Array[RID] = []
	for attempt in 8:
		var query := PhysicsRayQueryParameters3D.create(Vector3(x, from_y, z), Vector3(x, from_y - 3.0, z))
		query.exclude = exclude
		var hit := space.intersect_ray(query)
		if hit.is_empty():
			return -INF
		if hit["collider"] is CharacterBody3D:
			exclude.append(hit["rid"])
			continue
		return (hit["position"] as Vector3).y
	return -INF

func run() -> void:
	assert(ResourceLoader.exists("res://scenes/nordic_environment.scn"), "Bake the Nordic world first.")
	var scene: Node3D = load("res://scenes/nordic.tscn").instantiate()
	root.add_child(scene)
	for frame in 10:
		await physics_frame
	var space := scene.get_world_3d().direct_space_state
	# The light sits in the lantern's glass, this far over the boards its post stands on (_Lamps).
	var light_over := Boardwalks._Lamps.POST + 0.018 + Boardwalks._Lamps.GLASS * 0.5
	for entry: Array in Boardwalks.STAIR_MEETS:
		var marker: String = entry[3]
		var width: float = entry[4]
		var run_back: float = entry[5]
		var group := scene.get_node("Environment/Boardwalks/%s" % String(entry[0]).capitalize())
		var frame := Layout.building_transform(entry[2])
		var foot := Layout.model_point(entry[2], Layout.MODEL_MARKERS[entry[2]][marker])
		var out := frame.basis * Basis(Vector3.UP, deg_to_rad(float(Layout.MARKER_YAWS[marker]))) * Vector3.FORWARD
		out = Vector3(out.x, 0.0, out.z).normalized()
		var across := Vector3(-out.z, 0.0, out.x)
		var sides := []
		for light: OmniLight3D in group.find_children("LampLight*", "OmniLight3D", false, false):
			var d := light.global_position - foot
			var u := d.dot(across)
			var v := d.dot(out)
			assert(not (v < -0.05 and v > -run_back - 0.3 and absf(u) < width * 0.5 + 0.2),
				"A lantern at %s stands in the treads of the lodge's %s." % [light.global_position, marker])
			if Vector2(u, v).length() > width * 0.5 + 1.0:
				continue
			var boards := floor_at(space, light.global_position.x, light.global_position.z, foot.y + 0.4)
			assert(absf(boards - foot.y) < 0.05, "The lantern at %s by the lodge's %s stands on the decking at its foot (%.2f, the foot %.2f)." % [light.global_position, marker, boards, foot.y])
			assert(absf(light.global_position.y - boards - light_over) < 0.05, "The lantern at %s by the lodge's %s stands on the boards: its light %.2f m over them, not %.2f." % [light.global_position, marker, light.global_position.y - boards, light_over])
			sides.append(signf(u))
		assert(sides.size() == 2 and sides.has(1.0) and sides.has(-1.0), "A pair of lanterns frames the foot of the lodge's %s, one either side (%s)." % [marker, sides])
	Wait.done(self, "PASS: a pair of lanterns stands on the decking either side of each of the lodge's deck stairs, none in their treads")
