extends SceneTree
## How the Nordic world's bodies move (DECISIONS 132), headless and in simulated time (tools/run_tests.sh runs it with
## --fixed-fps 60):
##   - the walkers' mesh: rebaked at load with the rooms' furniture in it (nobody walks through the lodge's sofas); the
##     boardwalks' sides out of it (the slope their colliders run onto the rock is air: a body beside the boards stands
##     on the rock); steps off the post's deck to the rock by its east wall, so the Mailman's spots there are a straight
##     walk apart, not a walk round the deck's far end; a doorway crossed square on;
##   - turning and stopping: sent to a spot behind it, a body turns on the spot first with its feet stepping round and
##     its head leading, then walks; walking, its heading never pivots faster than an arc allows; it slows into a stop
##     on the spot without overshooting it, and ends facing the way it was asked to;
##   - routines: every resident goes about its day for several minutes (and Genesis walks with you for the last of
##     them) with nobody stuck for more than 2 s, no walk given up, no pop, no fall, nothing walked through, no
##     circling, no pivot, no sliding foot, and standing on the drawn floor.
##   godot --headless --fixed-fps 60 --path . --script tests/movement_test.gd
const Wait = preload("res://tests/wait.gd")
const Watch = preload("res://tools/movement_watch.gd")
const Walker = preload("res://scripts/walker.gd")
const Terrain = preload("res://scripts/nordic/terrain.gd")
const DELTA := 1.0 / 60.0
## Minutes of routines watched, and of them how many with the player walking and Genesis following.
const ROUTINE_MINUTES := 4.0
const FOLLOW_MINUTES := 1.0
var finished := false
var scene: Node3D
var map: RID

func _initialize() -> void:
	OS.set_environment("AGORA_PORT", "1")
	run.call_deferred()
	watchdog.call_deferred()

func watchdog() -> void:
	await create_timer(270.0).timeout
	if not finished:
		push_error("Movement test timed out.")
		quit(1)

func frames(count: int) -> void:
	for frame in count:
		await process_frame

func run() -> void:
	seed(11)
	assert(ResourceLoader.exists("res://scenes/nordic_environment.scn"), "Bake the Nordic world first.")
	scene = load("res://scenes/nordic.tscn").instantiate()
	root.add_child(scene)
	await frames(10)
	scene.sidecar.set_process(false)
	map = scene.get_world_3d().navigation_map
	var region: NavigationRegion3D = scene.get_node("Environment/Navigation")
	# The rebake runs on a thread of its own, about a second (longer on a busy machine): wait for it, not for frames.
	assert(await Wait.until(self, func(): return region.has_meta("refined"), 60.0), "The walkers' mesh is rebaked with the rooms' furniture.")
	await frames(4)
	var residents = scene.residents
	residents.set_companion_mode("home")
	scene.player.global_position = scene.get_node("Environment/Places/draft-islet/Arrival").global_position
	await check_mesh()
	await check_turn_and_stop()
	await check_routines()
	finished = true
	Wait.done(self, "PASS: the walkers' mesh keeps furniture and the boards' sides out and steps off the post's deck; a body turns on the spot stepping, walks in arcs, stops on its spot facing its way; %.0f minutes of routines with nobody stuck, falling, popping, sliding or walking through anything" % ROUTINE_MINUTES)

# ---- the walkers' mesh ----------------------------------------------------------------------------------------------

func on_mesh(at: Vector3) -> bool:
	var under := Walker.mesh_under(map, at, 0.4, 0.4, 0.4)
	return Vector2(under.x - at.x, under.z - at.z).length() < 0.05

func path_length(from: Vector3, to: Vector3) -> float:
	var path := NavigationServer3D.map_get_path(map, from, to, true)
	var total := 0.0
	for k in range(1, path.size()):
		total += Vector2(path[k].x - path[k - 1].x, path[k].z - path[k - 1].z).length()
	return total

func check_mesh() -> void:
	# Furniture: nobody's path runs under a sofa or a dining table any more.
	var seating = scene.seating
	var under_furniture := 0
	for seat: Node3D in seating.seats:
		if seat.get("kind") == "sofa":
			under_furniture += 1
			# (The navigation map takes the rebaked mesh a few frames after it is swapped in, built on a thread of its own,
			# more on a busy machine: waited for, not counted in frames.)
			var floor_at: Vector3 = seat.floor_point()
			assert(await Wait.until(self, func(): return not on_mesh(floor_at), 5.0), "Nobody walks through the %s at %s." % [seat.get("furniture"), floor_at])
	assert(under_furniture >= 3, "The rooms' sofas were checked: %d cushions." % under_furniture)
	# The boards' sides: a body beside the west boardwalk on the rock stands on the rock, not on the collider's slope.
	var residents = scene.residents
	var walker = residents.residents["builder"].walker
	var beside := Vector3(-32.5, 3.0, 11.75)
	var rock := Terrain.height_at(beside.x, beside.z)
	var floor_y: float = walker.ground.call(Vector3(beside.x, rock, beside.z))
	assert(absf(floor_y - rock) < 0.12, "Beside the boards a body stands on the rock (%.2f), not on their collider's slope (%.2f)." % [rock, floor_y])
	# The post's deck and the rock by its east wall (the crates and the creel) are a few steps apart, by the deck steps,
	# not a walk round the deck's far end.
	var deck_spot := Vector3(22.0, 1.56, -30.0)
	var rock_spot := Vector3(23.2, 1.15, -36.0)
	var straight := Vector2(rock_spot.x - deck_spot.x, rock_spot.z - deck_spot.z).length()
	assert(path_length(deck_spot, rock_spot) < straight * 1.4, "From the post's deck to the rock by its crates is a few steps: %.1f m for %.1f m." % [path_length(deck_spot, rock_spot), straight])
	assert(scene.get_node_or_null("Environment/Boardwalks/DeckSteps/Steps0") != null, "The post's deck has its steps.")
	# A doorway is crossed square on: the Mailman's way from his deck into the post goes straight through its door, a
	# stride and a half from before it to after it.
	var mailman = residents.residents["correspondent"]
	mailman.state = "held"
	var mail_walker = mailman.walker
	mail_walker.place(Vector3(16.3, 1.56, -29.6))
	mail_walker.go_to(Vector3(17.0, 1.6, -34.5))
	await frames(2)
	var door: Dictionary = Walker.thresholds.filter(func(d): return str(d["name"]).begins_with("correspondent_post"))[0]
	var through := false
	var across := Vector2(door["across"].x, door["across"].z)
	var way_in: PackedVector3Array = mail_walker.path
	# The leg through the door's line runs square across it (within about 15 degrees).
	var door_at := Vector2(door["at"].x, door["at"].z)
	var along := Vector2(-across.y, across.x)
	for k in range(1, way_in.size()):
		var p0 := Vector2(way_in[k - 1].x, way_in[k - 1].z)
		var p1 := Vector2(way_in[k].x, way_in[k].z)
		var crossing = Geometry2D.segment_intersects_segment(p0, p1, door_at - along * float(door["half"]), door_at + along * float(door["half"]))
		if crossing != null and absf((p1 - p0).normalized().dot(across)) > 0.96:
			through = true
	mail_walker.stop()
	mail_walker.place(mailman.stand.origin, mailman.stand.basis.get_euler().y)
	mailman.state = "pause"
	assert(through, "The way into the post goes square through its door: %s." % way_in)
	await check_post_spots()

## The Mailman's spots in the post (scripts/nordic/interiors/post_routine.gd: behind the sorting table, at the pile, the
## mug, the stamp desk, the front glass, the door, before each bay of pigeonholes) are each reached from the others by a
## way that is floor all along and goes round the furniture: every leg of the path clear, its end within a step of the
## spot, and the last step to it clear too.
func check_post_spots() -> void:
	var routine = scene.interiors.post_routine
	assert(routine != null, "The post has the Mailman's routine.")
	var room: Node3D = routine.room
	var spots := {}
	for name: String in routine.SPOTS:
		spots[name] = routine.SPOTS[name][0]
	for category: String in routine.CATEGORIES:
		var x: float = clampf(room.bay_x(category), routine.RING[1].x + 0.1, routine.RING[0].x - 0.1)
		spots["bay_" + category] = Vector2(x + (0.25 if category == "later" else 0.0), routine.HOLE_Z)
	var mail_walker = scene.residents.residents["correspondent"].walker
	var at := func(p: Vector2) -> Vector3: return room.global_transform * Vector3(p.x, 0.0, p.y)
	for from_name: String in spots:
		for to_name: String in spots:
			if from_name == to_name:
				continue
			var from: Vector3 = at.call(spots[from_name])
			var to: Vector3 = at.call(spots[to_name])
			var path := NavigationServer3D.map_get_path(map, from, to, true)
			assert(path.size() >= 2, "A way from %s to %s." % [from_name, to_name])
			for k in range(1, path.size()):
				assert(mail_walker.clear_line(path[k - 1], path[k]), "The way from %s to %s is floor all along (%s to %s)." % [from_name, to_name, path[k - 1], path[k]])
			var end: Vector3 = path[path.size() - 1]
			var short := Vector2(end.x - to.x, end.z - to.z).length()
			assert(short < 0.45, "The way from %s to %s ends within a step of it: %.2f m short." % [from_name, to_name, short])
			assert(not crosses(end, to), "The last step to %s from the way's end goes through nothing." % to_name)

## Whether the straight step from `a` to `b` (at the knee and the chest) meets a collider.
func crosses(a: Vector3, b: Vector3) -> bool:
	var space := scene.get_world_3d().direct_space_state
	for height in [0.5, 1.1]:
		var query := PhysicsRayQueryParameters3D.create(a + Vector3(0, height, 0), b + Vector3(0, height, 0))
		query.exclude = [scene.player.get_rid()]
		if not space.intersect_ray(query).is_empty():
			return true
	return false

# ---- turning and stopping ---------------------------------------------------------------------------------------------

func check_turn_and_stop() -> void:
	var r = scene.residents.residents["builder"]
	# Held from its own routine while the test walks it.
	r.state = "held"
	var walker = r.walker
	var body: Node3D = r.body
	var stand: Transform3D = r.stand
	var facing := stand.basis.get_euler().y
	# A spot about 3.5 m along the terrace from its Stand, on the floor in a clear line; Builder faces away from it.
	var target := Vector3.INF
	for distance in [3.5, 3.0, 2.5, 4.0]:
		for side in [PI / 2.0, -PI / 2.0]:
			var way := Vector3(sin(facing + side), 0.0, cos(facing + side))
			var want: Vector3 = stand.origin + way * distance
			var at: Vector3 = walker.nearest_floor(want)
			if not target.is_finite() and Vector2(at.x - want.x, at.z - want.z).length() < 0.1 and walker.clear_line(stand.origin, at):
				target = at
	assert(target.is_finite(), "There is floor along the terrace from Builder's Stand to walk to.")
	var away := stand.origin - target
	facing = atan2(away.x, away.z)
	walker.place(stand.origin, facing)
	# You stand a little way off, looking on (the feet step only where someone could see them: TurnSteps.SEEN_WITHIN).
	var front := Vector3(sin(r.stand.basis.get_euler().y), 0.0, cos(r.stand.basis.get_euler().y))
	scene.player.global_position = walker.nearest_floor(stand.origin + front * 7.0)
	await frames(30)
	var steps_before: int = body.steps.steps
	var arrive_facing := facing + 0.6
	walker.go_to(target, Callable(), false, false, arrive_facing)
	var turned_first := false
	var lead_seen := false
	var set_off_off := INF
	var fastest_turn := 0.0
	var nearest := INF
	var overshoot := 0.0
	var last_yaw: float = walker.yaw
	var arrived_at := -1
	for frame in 60 * 12:
		await process_frame
		var here := body.global_position
		var rate := absf(wrapf(walker.yaw - last_yaw, -PI, PI)) / DELTA
		last_yaw = walker.yaw
		if walker.turning_first:
			turned_first = true
			if absf(body.notice.lead) > 0.2:
				lead_seen = true
		if walker.speed > 0.2 and not is_finite(set_off_off):
			var way := target - here
			set_off_off = absf(wrapf(atan2(way.x, way.z) - walker.yaw, -PI, PI))
		if walker.speed > 0.3:
			fastest_turn = maxf(fastest_turn, rate)
		var left := Vector2(target.x - here.x, target.z - here.z).length()
		nearest = minf(nearest, left)
		overshoot = maxf(overshoot, left - nearest)
		if walker.mode == Walker.Mode.STILL and arrived_at < 0:
			arrived_at = frame
		if arrived_at >= 0 and frame > arrived_at + 120:
			break
	assert(turned_first, "Sent behind it, Builder turns on the spot before it walks.")
	assert(body.steps.steps - steps_before >= 2, "Its feet step round as it turns: %d steps." % (body.steps.steps - steps_before))
	assert(lead_seen, "Its head leads the turn.")
	assert(set_off_off < Walker.TURN_GO + 0.25, "It sets off facing about the way it goes: %.2f rad off." % set_off_off)
	assert(fastest_turn <= Walker.TURN_TOP + 0.3, "Walking, it turns in arcs, never pivots: %.2f rad/s at most." % fastest_turn)
	assert(arrived_at >= 0, "It gets there.")
	var end := body.global_position
	assert(Vector2(target.x - end.x, target.z - end.z).length() < 0.3, "It stops on its spot: %.2f m off." % Vector2(target.x - end.x, target.z - end.z).length())
	assert(overshoot < 0.08, "It slows into the stop without overshooting: %.2f m past." % overshoot)
	assert(walker.speed < 0.01, "And stands still.")
	assert(absf(wrapf(walker.yaw - arrive_facing, -PI, PI)) < 0.15, "It ends facing the way it was asked: %.2f rad off." % wrapf(walker.yaw - arrive_facing, -PI, PI))
	# Standing again, a planted foot stays put while the other steps: turned back to its first facing, no foot skates.
	walker.face_yaw(facing)
	var skated := 0.0
	var last_feet: Array = [body.steps.feet[0].origin, body.steps.feet[1].origin]
	for frame in 60 * 3:
		await process_frame
		for side in 2:
			var now: Vector3 = body.steps.feet[side].origin
			var lifted: bool = body.steps.stepping and body.steps._foot == side
			if not lifted:
				skated = maxf(skated, Vector2(now.x - last_feet[side].x, now.z - last_feet[side].z).length())
			last_feet[side] = now
	assert(skated < 0.01, "A planted foot stays put while the body turns: it moved %.3f m in a frame." % skated)
	walker.place(stand.origin, facing)
	r.state = "pause"
	r.timer = 1.0
	scene.player.global_position = scene.get_node("Environment/Places/draft-islet/Arrival").global_position

# ---- routines ---------------------------------------------------------------------------------------------------------

func check_routines() -> void:
	var residents = scene.residents
	residents.pauses = Vector2(2.0, 6.0)
	var watch := Watch.new(scene)
	watch.quiet = true
	watch.dump = OS.get_environment("MOVEMENT_DUMP")
	watch.watch_all()
	var total := int(ROUTINE_MINUTES * 60.0 * 60.0)
	var follow_from := int((ROUTINE_MINUTES - FOLLOW_MINUTES) * 60.0 * 60.0)
	var route: Array = []
	for frame in total:
		if frame == follow_from:
			route = watch.player_route()
			residents.set_companion_mode("follow")
		if not route.is_empty():
			route = watch.drive_player(route, DELTA)
		await process_frame
		watch.step(DELTA)
	var totals: Dictionary = watch.report()
	for t in watch.tracks.values():
		# (One who sat on a bench for over half the time has walked less: still out and about, 10 m and more.)
		var least := 10.0 if t.sat > ROUTINE_MINUTES * 30.0 else 15.0
		assert(t.walked > least, "%s goes about its day: %.0f m walked, %.0f s sat." % [t.name, t.walked, t.sat])
	assert(totals["stuck"] == 0, "Nobody is stuck for more than 2 s: %d times (%s)." % [totals["stuck"], events_of(watch, "stuck")])
	assert(totals["gaveup"] == 0, "No walk is given up: %d (%s)." % [totals["gaveup"], events_of(watch, "gave_up")])
	assert(totals["falls"] == 0, "Nobody falls: %d frames (%s)." % [totals["falls"], events_of(watch, "fall")])
	assert(totals["pops"] == 0, "Nobody pops up or down: %d (%s)." % [totals["pops"], events_of(watch, "pop")])
	assert(totals["through"] == 0, "Nobody walks through anything: %d (%s)." % [totals["through"], events_of(watch, "through")])
	assert(totals["circles"] == 0, "Nobody walks in circles: %d (%s)." % [totals["circles"], events_of(watch, "circle")])
	assert(totals["pivots"] == 0, "Nobody pivots on the spot while walking: %d frames." % totals["pivots"])
	assert(totals["skate_s"] < 1.5, "A standing body's planted feet stay put (a few frames over minutes of every body): %.1f s of skating." % totals["skate_s"])
	assert(totals["slip"] < 0.02, "The walk clip keeps pace with the ground: %.1f%% of the walking slips." % (100.0 * totals["slip"]))
	assert(totals["off_floor_s"] < 2.0, "Bodies walk on the drawn floor: %.1f s off it (%s)." % [totals["off_floor_s"], events_of(watch, "off_floor")])

func events_of(watch, kind: String) -> String:
	var found := []
	for e in watch.events:
		if e[0] == kind and found.size() < 4:
			found.append("%s at (%.1f, %.1f, %.1f)" % [e[1], e[2].x, e[2].y, e[2].z])
	return ", ".join(found)
