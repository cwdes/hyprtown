extends SceneTree
## The lodge's deck stairs meet their boardwalks flush (scripts/nordic/boardwalks.gd STAIR_MEETS): across each stair's
## whole width, the ground just past its foot is level with the foot (no rock beside the deck's end, no wedge short
## of the riser), and the stair's ramp comes down to it without a lip, so the way from the boardwalk to the deck has no
## gap, snag or hop.
##   godot --headless --path . --script tests/lodge_stairs_test.gd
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
	for entry: Array in Boardwalks.STAIR_MEETS:
		var marker: String = entry[3]
		var width: float = entry[4]
		var run_back: float = entry[5]
		assert(scene.get_node_or_null("Environment/Boardwalks/%s/StairMeet" % String(entry[0]).capitalize()) != null,
			"The %s boardwalk is decked across the foot of the lodge's %s." % [entry[0], marker])
		var frame := Layout.building_transform(entry[2])
		var foot := Layout.model_point(entry[2], Layout.MODEL_MARKERS[entry[2]][marker])
		var out := frame.basis * Basis(Vector3.UP, deg_to_rad(float(Layout.MARKER_YAWS[marker]))) * Vector3.FORWARD
		out = Vector3(out.x, 0.0, out.z).normalized()
		var across := Vector3(-out.z, 0.0, out.x)
		for k in 9:
			var u := lerpf(-width * 0.5 + 0.15, width * 0.5 - 0.15, k / 8.0)
			# Just past the foot, and a stride out: level with the foot.
			for v in [0.1, 0.5]:
				var p: Vector3 = foot + across * u + out * v
				var y := floor_at(space, p.x, p.z, foot.y + 0.6)
				assert(absf(y - foot.y) < 0.03, "Past the foot of the lodge's %s at %s the way is %.2f m, not level with the foot (%.2f)." % [marker, p, y, foot.y])
			# Up the stair from its foot: its ramp rises from the foot's level, no lip and no hollow.
			var last := foot.y
			for step in range(1, 9):
				var q: Vector3 = foot + across * u - out * (run_back * step / 8.0)
				var y := floor_at(space, q.x, q.z, foot.y + 1.5)
				assert(y >= last - 0.02 and y - last < 0.2, "Up the lodge's %s at %s the floor goes from %.2f to %.2f." % [marker, q, last, y])
				last = y
	Wait.done(self, "PASS: both of the lodge's deck stairs land flush on their boardwalks across their whole width, and their ramps rise from there without a lip")
