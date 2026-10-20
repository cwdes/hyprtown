extends SceneTree
## The Nordic world's named judging views (tools/nordic_views.gd, which tools/shot.gd renders and tools/review_nordic.sh
## sheets): every name resolves to a valid camera in the baked world (a finite, upright frame, a sensible field of
## view, inside the world's bounds, above the rock, the eye-level ones on a floor, nothing right against the lens),
## every group has views, every ref view names its reference image (the concept images are not in this copy, so
## only the names are checked), the cast views see their figure, and
## the stand-ins a view needs come and go with it. Headless: CPU and physics checks only, nothing about how it looks.
##   godot --headless --path . --script tests/nordic_views_test.gd
const Wait = preload("res://tests/wait.gd")
const NordicViews = preload("res://tools/nordic_views.gd")
const Places = preload("res://scripts/nordic/places.gd")
const Layout = preload("res://scripts/nordic/layout.gd")
const Terrain = preload("res://scripts/nordic/terrain.gd")
const Contractor = preload("res://scripts/contractor.gd")
var finished := false

func _initialize() -> void:
	OS.set_environment("AGORA_PORT", "1")
	run.call_deferred()
	watchdog.call_deferred()

func watchdog() -> void:
	await create_timer(90.0).timeout
	if not finished:
		push_error("Nordic views test timed out after an assertion.")
		quit(1)

func run() -> void:
	assert(ResourceLoader.exists("res://scenes/nordic_environment.scn"), "Bake the Nordic world first (tools/run_tests.sh bakes it).")
	var environment: Node3D = (load("res://scenes/nordic_environment.scn") as PackedScene).instantiate()
	root.add_child(environment)
	for frame in 3:
		await physics_frame
	# The generic building and plot views are place cameras, which need the navigation mesh synced.
	for frame in 120:
		if Places.ready(environment):
			break
		await physics_frame
	var all := NordicViews.names("all")
	assert(all.size() == NordicViews.VIEWS.size(), "Every view once in all.")
	for group in NordicViews.GROUPS:
		assert(not NordicViews.names(group).is_empty(), "The group %s has views." % group)
	for name in NordicViews.REFERENCES:
		assert(NordicViews.names("ref").has(name))
		assert(str(NordicViews.REFERENCES[name]).ends_with(".jpg"), "%s names a reference image." % name)
	for name in NordicViews.names("ref"):
		assert(NordicViews.REFERENCES.has(name), "%s names its reference." % name)
	assert(NordicViews.resolve("no_such_view", environment).is_empty())
	var reach := Layout.REACH.grow(160.0)
	# The generic views of every plot and building too (DECISIONS 187).
	for name in all + NordicViews.building_views():
		var before := environment.get_child_count()
		var staged := NordicViews.stage(name, environment)
		var view := NordicViews.resolve(name, environment)
		assert(not view.is_empty(), "%s resolves." % name)
		var xform: Transform3D = view["transform"]
		var eye := xform.origin
		assert(eye.is_finite() and xform.basis.is_finite(), "%s is finite." % name)
		assert(xform.basis.is_conformal() and is_equal_approx(xform.basis.determinant(), 1.0), "%s is a camera's frame." % name)
		assert(xform.basis.y.y > 0.0 or view["ortho"] > 0.0, "%s is upright." % name)
		assert(view["fov"] >= 10.0 and view["fov"] <= 100.0, "%s's field of view (%s)." % [name, view["fov"]])
		assert(reach.has_point(Vector2(eye.x, eye.z)), "%s stands inside the world (%s)." % [name, eye])
		assert(eye.y > Terrain.height_at(eye.x, eye.z) + 0.3, "%s is above the rock (%s)." % [name, eye])
		assert(view["floor"], "%s found the floor under its eye." % name)
		# Nothing right against the lens: a wall, a trunk, a rail.
		var ahead := -xform.basis.z
		var query := PhysicsRayQueryParameters3D.create(eye, eye + ahead * 0.3)
		assert(environment.get_world_3d().direct_space_state.intersect_ray(query).is_empty(), "%s isn't against something." % name)
		if name.begins_with("cast_"):
			# Its figure in the middle of the frame, CAST_DISTANCE away.
			var who := name.trim_prefix("cast_").trim_suffix("_front").trim_suffix("_three_quarter")
			var figure: Node3D = environment.get_node("Places/%s/%s" % NordicViews.CAST[who])
			assert(figure.get_script() == Contractor and figure.kind != "", "%s shows a Nordic body." % name)
			var to := figure.global_position - eye
			assert(absf(Vector2(to.x, to.z).length() - NordicViews.CAST_DISTANCE) < 0.05, "%s stands 3 m off." % name)
			assert(Vector2(ahead.x, ahead.z).normalized().dot(Vector2(to.x, to.z).normalized()) > 0.99, "%s faces its figure." % name)
		if name == "ref_10_cast":
			assert(staged.size() == NordicViews.LINEUP.size())
			for body: Node3D in staged:
				assert(body.kind != "" and (body.global_position - eye).normalized().dot(ahead) > 0.85, "The lineup is in view.")
		for node in staged:
			node.free()
		assert(environment.get_child_count() == before, "%s's stand-ins go with it." % name)
	# A view placed from the layout follows it: the lodge's deck view sits on the lodge's deck.
	var deck := NordicViews.resolve("ref_03_lodge_deck", environment)
	var lodge: Transform3D = Layout.anchors()["homes"]["lodge"]["frame"]
	var local: Vector3 = lodge.affine_inverse() * (deck["transform"] as Transform3D).origin
	var rect: Rect2 = Layout.MODEL_FLOORS["lodge"][0][0]
	assert(rect.has_point(Vector2(local.x, local.z)) and absf(local.y - NordicViews.EYE) < 0.2, "The deck view stands on the lodge's deck at eye level.")
	var plan := NordicViews.resolve("ref_01_plan", environment)
	assert(plan["ortho"] > 60.0 and not plan["haze"], "The plan is drawn straight down, without the haze.")
	assert(NordicViews.resolve("detail_lamp", environment)["light"] == "dusk")
	environment.queue_free()
	await process_frame
	Contractor.release()
	finished = true
	Wait.done(self, "PASS")
