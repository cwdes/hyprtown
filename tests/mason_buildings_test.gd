extends SceneTree
## The Mason's buildings in the world (DECISIONS 187): a model read at run time (as assets/nordic/mason/ is read, with
## GLTFDocument) comes in as the importer brings W2's (the same meshes' bounds, the colliders as a StaticBody3D with a
## trimesh shape, the markers, tangents); every plot has its way in and one stays free; the
## generic views name every plot and building; and agents homed in a building stand at its council seats in order,
## else in its room.
##   godot --headless --path . --script tests/mason_buildings_test.gd
const Wait = preload("res://tests/wait.gd")
const Buildings = preload("res://scripts/nordic/buildings.gd")
const Layout = preload("res://scripts/nordic/layout.gd")
const NordicViews = preload("res://tools/nordic_views.gd")
const World = preload("res://scripts/world.gd")
const Interiors = preload("res://scripts/nordic/interiors/interiors.gd")

func _initialize() -> void:
	run.call_deferred()

func bounds(node: Node3D) -> AABB:
	var box := AABB()
	var first := true
	for mesh: MeshInstance3D in node.find_children("*", "MeshInstance3D", true, false):
		var aabb := mesh.transform * mesh.get_aabb()
		box = aabb if first else box.merge(aabb)
		first = false
	return box

func run() -> void:
	# The Lab read as the Mason's models are, against the imported one.
	var imported := Buildings.load_model("lab")
	var read := Buildings.read_model("res://assets/nordic/buildings/lab.glb", "lab")
	assert(imported != null and read != null, "The Lab loads both ways.")
	root.add_child(imported)
	root.add_child(read)
	var a := bounds(imported)
	var b := bounds(read)
	assert(a.position.distance_to(b.position) < 0.01 and a.end.distance_to(b.end) < 0.01, "%s vs %s" % [a, b])
	var body := read.find_child("Collision", true, false)
	assert(body is StaticBody3D, "Collision-colonly became a StaticBody3D named Collision.")
	var shapes := body.find_children("*", "CollisionShape3D", true, false)
	assert(shapes.size() == 1 and shapes[0].shape is ConcavePolygonShape3D, "with one trimesh shape")
	assert(read.find_child("*-colonly", true, false) == null, "and no collision mesh left to draw")
	for marker in ["Marker_Entrance", "Marker_Board", "Lamp_1", "Lamp_2", "Shell", "Glass", "Deck"]:
		assert(read.find_child(marker, true, false) != null, "%s is there." % marker)
	var shell := read.find_child("Shell", true, false) as MeshInstance3D
	assert(shell.mesh.surface_get_arrays(0)[Mesh.ARRAY_TANGENT] != null, "The shell has tangents for its normal maps.")
	assert(Buildings.mason_model("no_such_building") == null)

	# Plots: each has its way in; one stays free for the next agent Genesis drafts (a building can take the others).
	assert(Layout.PLOT_WAYS.size() == Layout.PLOTS.size(), "Every plot has a way the walk probe walks.")
	assert(Layout.free_plots().size() >= 1, "A plot stays free for the next agent Genesis drafts.")
	for plot: Dictionary in Layout.PLOTS:
		if plot.has("used_by"):
			assert(Layout.DOORWAYS.has(plot["used_by"]), "%s has its way in at the door." % plot["used_by"])

	# The generic views.
	var named := NordicViews.names("buildings")
	assert(named[0] == "Arrival" and named.has("plot_4") and named.has("building_lab") and named.has("inside_lab"))
	assert(NordicViews.has("plot_1") and NordicViews.has("plot_2") and not NordicViews.has("building_nowhere"))
	assert(not NordicViews.has("plot_99") and not NordicViews.has("inside_"))

	# Homed in a building: the council's seats in order, then the room's spot.
	var buildings := Node3D.new()
	root.add_child(buildings)
	var holder := Node3D.new()
	holder.name = "Lab"
	holder.position = Vector3(10, 2, 5)
	buildings.add_child(holder)
	var model := Node3D.new()
	model.name = "Model"
	holder.add_child(model)
	for k in 2:
		var seat := Node3D.new()
		seat.name = "Marker_CouncilSeat_%d" % (k + 1)
		seat.position = Vector3(k * 2.0, 0, 1)
		model.add_child(seat)
	var first := World.home_in(buildings, "lab", "seneca")
	var second := World.home_in(buildings, "lab", "hypatia")
	var third := World.home_in(buildings, "lab", "plato")
	assert(World.home_in(buildings, "lab", "seneca") == first, "One residence each.")
	var stand := func(home: Node3D) -> Transform3D: return (home.get_node("Stand") as Node3D).transform
	assert(stand.call(first).origin.is_equal_approx(Vector3(0, 0, 1)) and stand.call(second).origin.is_equal_approx(Vector3(2, 0, 1)))
	assert((stand.call(first) as Transform3D).basis.z.is_equal_approx(Vector3(0, 0, -1)), "facing as its seat faces")
	var room: Vector3 = Layout.DOORWAYS["lab"][1]
	assert(stand.call(third).origin.is_equal_approx(room + Vector3(1.8, 0, 0)), "past the seats, in the room")
	assert(World.home_in(buildings, "commons", "coach") == null and World.home_in(buildings, "nowhere", "coach") == null)

	# A council chamber's staging, for the council (scripts/council.gd): a seat on each stool, the speaker's spot, a
	# seat for the owner.
	for extra in ["Marker_CouncilSpeaker", "Marker_CouncilSeat_Owner"]:
		var marker := Node3D.new()
		marker.name = extra
		marker.position = Vector3(1, 0, 3) if extra.ends_with("Speaker") else Vector3(1, 0, -1)
		model.add_child(marker)
	var chamber := Node3D.new()
	holder.add_child(chamber)
	assert(Interiors.council_staging(chamber) == 2, "A council seat per numbered marker.")
	var council_seats := get_nodes_in_group("council_seats")
	assert(council_seats.size() == 2 and council_seats.all(func(s): return s.has_method("is_free") and s.is_free()))
	var first_seat := council_seats.filter(func(s): return s.name == "CouncilSeat_1")[0] as Node3D
	assert(first_seat.position.is_equal_approx(Vector3(0, 0.45, 1.4)), "On its stool, just behind the marker.")
	assert(get_nodes_in_group("council_speaker").size() == 1)
	assert((chamber.get_meta("seats") as Array).size() == 1 and chamber.get_meta("seats")[0][0] == "window_bench", "The owner's seat.")
	Wait.done(self, "PASS: the Mason's models read as the importer brings W2's, every plot has its way in with one free, the generic views name each plot and building, homed agents take the council's seats in order, and a chamber stages the council's seats, speaker and the owner's seat")
