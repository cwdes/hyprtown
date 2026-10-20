extends SceneTree
## The Nordic world's places (scripts/nordic/places.gd): every place resolves to a camera, every alias finds its place,
## the owner's own words find the place they mean, and sample cameras stand on a floor at eye level, over land, looking
## at their place with nothing in the way, from the side asked; a building is seen whole, and a room by its judged view;
## a plot from its way in, the same spot with its building gone. Headless: the baked world's colliders and navigation.
##   godot --headless --path . --script tests/places_test.gd
const Wait = preload("res://tests/wait.gd")
const Places = preload("res://scripts/nordic/places.gd")
const NordicViews = preload("res://tools/nordic_views.gd")
const Layout = preload("res://scripts/nordic/layout.gd")
const Contractor = preload("res://scripts/contractor.gd")
var finished := false

## The owner's words to the agents (15 and 16 Oct, and the like) and the place they mean.
const SAID := {
	"my house": "lodge", "the owner's house": "lodge", "the house": "lodge",
	"the building in the center of the main island between analyst and the map building": "lodge",
	"the stairs at my house": "lodge front stair", "the side stairs at my house": "lodge east stair",
	"the boardwalk by the mailman's post": "post boardwalk", "genesis' house": "cliff house", "the falls": "falls",
	"the jetty": "jetty", "the mailman’s jetty": "jetty", "the back corner stairs at the masons house": "hall stair",
	"the Mailman area": "post", "the well": "hall",
	"the front door of the lab": "lab door", "the terrace at Genesis's house": "cliff house terrace",
	"the south plot": "plot 3", "the pin board": "lab board", "north-west path": "northwest path",
	# The owner's rooms, as people name them.
	"the owner's house in the center of the main island, computer room in the back corner": "lodge office",
	"my computer room": "lodge office", "the desk in my office": "lodge office", "my living room": "lodge lounge",
	"the kitchen at my house": "lodge kitchen",
	# The Mason's own words for it.
	"the office in the private wing of the owner's house": "lodge office", "office at the owner's house": "lodge office",
	# The Workshop, the owner's coding room with their terminal; "the workshop" is its own, the Mason's hall is the Well.
	"the workshop": "workshop", "plot 2": "workshop", "the coding building": "workshop",
	"my terminal": "workshop", "the workshop desk": "workshop desk", "the foreman's desk": "workshop desk",
	"the mason's hall": "hall",
}
## Sample cameras: [place, side].
const SAMPLES := [["lodge front stair", ""], ["lodge front stair", "west"], ["lodge east stair", "west"], ["hall stair", ""],
	["cliff house terrace", ""], ["post", ""], ["falls", ""], ["landing", ""], ["post boardwalk", ""], ["lodge deck", ""],
	["council hall", ""], ["plot 4", ""]]

func _initialize() -> void:
	OS.set_environment("AGORA_PORT", "1")
	run.call_deferred()
	watchdog.call_deferred()

func watchdog() -> void:
	await create_timer(90.0).timeout
	if not finished:
		push_error("Places test timed out after an assertion.")
		quit(1)

func run() -> void:
	assert(ResourceLoader.exists("res://scenes/nordic_environment.scn"), "Bake the Nordic world first (tools/run_tests.sh bakes it).")
	assert(Places.EYE == NordicViews.EYE, "Eye level as the judging views'.")
	var names := Places.names()
	assert(names.size() > 40, "The world's places (%d)." % names.size())
	for name in ["lodge", "lodge front stair", "lodge east stair", "lodge front door", "lodge courtyard", "home wing", "hall",
			"hall stair", "post", "jetty", "boat", "cliff house", "cliff house terrace", "cliff stair", "mast", "lab",
			"workshop", "workshop desk", "council hall", "landing", "falls", "plot 3", "plot 4", "west boardwalk",
			"post boardwalk", "north path"]:
		assert(Places.has(name), "%s is a place." % name)
	# Every alias finds its own place, no other's.
	for name in names:
		var place: Dictionary = Places.all()[name]
		assert(Places.find(name) == name, "%s finds itself." % name)
		assert(String(place["about"]) != "", "%s says what it is." % name)
		for alias in place["aliases"]:
			assert(Places.find(alias) == name, "%s finds %s, not %s." % [alias, name, Places.find(alias)])
	for words: String in SAID:
		assert(Places.find(words) == SAID[words], "\"%s\" is the %s, not %s." % [words, SAID[words], Places.find(words)])
	assert(Places.find("the moon") == "" and Places.find("") == "", "Words that name no place find none.")
	assert(Places.parse("lodge front stair|west|6") == {"words": "lodge front stair", "side": "west", "metres": 6.0})
	assert(Places.parse("place:the hall from above 12m") == {"words": "the hall", "side": "above", "metres": 12.0})

	var environment: Node3D = (load("res://scenes/nordic_environment.scn") as PackedScene).instantiate()
	root.add_child(environment)
	assert(await Wait.until(self, func() -> bool: return Places.ready(environment), 10.0), "The navigation mesh syncs.")
	var nodes := root.find_children("*", "", true, false).size()
	var space := environment.get_world_3d().direct_space_state
	# Every place resolves to a camera, inside the world's reach.
	var reach := Layout.REACH.grow(60.0)
	for name in names:
		var view := Places.camera(name, "", 0.0, environment)
		assert(not view.is_empty() and view["place"] == name, "%s resolves." % name)
		var xform: Transform3D = view["transform"]
		assert(xform.origin.is_finite() and xform.basis.is_finite() and xform.basis.y.y > 0.0, "%s is an upright camera." % name)
		assert(view["fov"] >= 30.0 and view["fov"] <= 90.0, "%s's field of view." % name)
		assert(reach.has_point(Vector2(xform.origin.x, xform.origin.z)), "%s stands in the world (%s)." % [name, xform.origin])
	assert(Places.camera("no such place", "", 0.0, environment).is_empty())
	# The samples: on a floor at eye level, over land, the sight line clear, the place ahead.
	for sample: Array in SAMPLES:
		var label := "%s from %s" % [sample[0], sample[1] if sample[1] != "" else "its front"]
		var view := Places.camera(sample[0], sample[1], 0.0, environment)
		var eye: Vector3 = (view["transform"] as Transform3D).origin
		assert(view["floor"] and view["clear"], "%s stands on a floor, its sight clear." % label)
		var down := space.intersect_ray(PhysicsRayQueryParameters3D.create(eye, eye + Vector3.DOWN * 4.0))
		assert(not down.is_empty(), "%s has a floor under it." % label)
		var floor_y: float = (down["position"] as Vector3).y
		assert(absf(eye.y - floor_y - Places.EYE) < 0.1, "%s is at eye level (%.2f over the floor)." % [label, eye.y - floor_y])
		assert(floor_y > Layout.SEA_LEVEL + 0.3, "%s isn't over the water." % label)
		var place: Dictionary = Places.all()[sample[0]]
		# A stair seen from its top looks down to its foot.
		var from_top: bool = place.has("foot") and sample[1] != "" and Layout.front(Places.BEARINGS.get(sample[1], 0.0)).dot(
			Layout.front(place["facing"])) < -0.3
		var target: Vector3 = place["foot"] if from_top else place["target"]
		if not is_nan(target.y):
			var ahead := -(view["transform"] as Transform3D).basis.z
			assert(ahead.dot((target - eye).normalized()) > 0.99, "%s looks at its place." % label)
			var ray := PhysicsRayQueryParameters3D.create(eye, eye.lerp(target, 0.6))
			assert(space.intersect_ray(ray).is_empty(), "Nothing stands between %s and its place." % label)
	# The side and the distance asked.
	var west := Places.camera("lodge east stair", "west", 0.0, environment)
	var stair: Vector3 = Places.all()["lodge east stair"]["target"]
	assert((west["transform"] as Transform3D).origin.x < stair.x - 2.0, "From the west is west of it.")
	var near := Places.camera("hall stair", "", 6.0, environment)
	assert(near["metres"] <= 6.1 and near["metres"] >= 3.0, "About the metres asked (%s)." % near["metres"])
	var above := Places.camera("lodge", "above", 0.0, environment)
	assert((above["transform"] as Transform3D).origin.y > (Places.all()["lodge"]["target"] as Vector3).y + 6.0, "Above is above.")
	# A building is seen whole from open ground round it, not from its own deck; one in the wood from its judged front.
	var post := Places.camera("post", "", 0.0, environment)
	assert(post["metres"] >= 15.0 and not Places._on_a_deck((post["transform"] as Transform3D).origin), "The post, whole (%s m)." % post["metres"])
	assert(Places.camera("lab", "", 0.0, environment).get("view", "") == "lab_front")
	assert(Places.camera("lab", "west", 0.0, environment).get("view", "") == "", "A side asked is the camera's own.")
	# A room is seen by its judged view, from its other side when asked; a building from inside by its main room's.
	assert(Places.camera("lodge office", "", 0.0, environment).get("view", "") == "interior_home_office")
	assert(Places.camera("lodge office", "back", 0.0, environment).get("view", "") == "home_shelves")
	assert(Places.camera("hall", "inside", 0.0, environment).get("view", "") == "interior_hall_threshold")
	var inside := Places.camera("lab", "inside", 0.0, environment)
	var local: Vector3 = Layout.building_transform("lab").affine_inverse() * (inside["transform"] as Transform3D).origin
	var size: Vector3 = Layout.BUILDINGS["lab"]["size"]
	assert(absf(local.x) < size.x * 0.5 and absf(local.z) < size.z * 0.5, "Inside is inside (%s)." % local)
	# A plot is seen from its way in, from the same spot before and after a building goes up on it (the Lab's plot,
	# with the Lab taken away).
	var plot := Places.plot_camera(0, environment)
	assert(plot["floor"] and plot["clear"], "Plot 0 is seen from a floor, its sight clear.")
	var lab := environment.get_node("Buildings/Lab")
	lab.get_parent().remove_child(lab)
	await physics_frame
	var bare := Places.plot_camera(0, environment)
	assert((bare["transform"] as Transform3D).is_equal_approx(plot["transform"]), "Plot 0 is seen from the same spot without its building.")
	environment.get_node("Buildings").add_child(lab)
	assert(root.find_children("*", "", true, false).size() == nodes, "No nodes left behind.")
	environment.queue_free()
	await process_frame
	Contractor.release()  # the cast's cached models, which the world loads (as nordic_views_test)
	finished = true
	Wait.done(self, "PASS: %d places, every alias and %d of the owner's phrases found, %d sample cameras on a floor in clear sight" % [
		names.size(), SAID.size(), SAMPLES.size()])
