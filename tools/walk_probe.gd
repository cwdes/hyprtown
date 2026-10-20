extends SceneTree
## Physics walk probe: the real player capsule walks between landmarks in the world (scenes/nordic.tscn,
## nordic_legs()) and reports which ones it can reach (with a little obstacle sidestepping), where it got stuck, and
## whether it ever fell through a floor. Headless is fine, and in simulated time (--fixed-fps 60: a fixed 1/60 s a
## frame, as fast as the machine allows) it takes seconds rather than minutes, with the same result:
##   tools/run_godot.sh 240 /tmp/walk.log --headless --fixed-fps 60 --path . --script tools/walk_probe.gd
## It is a development probe, not a pass/fail test: a stuck report may just be a rail in the way, so read the position
## it names. Landmarks are world coordinates (docs/NORDIC_LAYOUT.md); a third number is the least height (m) at which
## the player counts as there, for points up a stair over a floor or on ground with a lower level under it, and a
## fourth the most, for points under one (standing on the floor above doesn't count), and a fifth how near (m, 0.7 if
## not given) counts as there. It walks from the lodge's deck to each future plot, along the boardwalks to the
## Mailman's post, the draft islet and Builder's hall, to the landing at the cliff's foot and up the stair to the cliff
## house and down again, under the same rule as the player (it wades no deeper than knee-deep into the sea,
## player.wade_limit). Landmarks named "@..." are places: it prints the walking time between each and the next
## ("TRIP"), at the player's walking pace.
const SPEED := 5.0

func _initialize() -> void:
	OS.set_environment("AGORA_PORT", "1")
	run.call_deferred()

func run() -> void:
	var scene: Node3D = load("res://scenes/nordic.tscn").instantiate()
	root.add_child(scene)
	for frame in 5:
		await physics_frame
	var player: CharacterBody3D = scene.player
	player.set_physics_process(false)
	var lowest := INF
	var stuck := 0
	var legs: Array = nordic_legs(scene)
	var trip_from := ""
	var trip_time := 0.0
	var trip_length := 0.0
	print("WALK start ", player.global_position)
	for leg in legs:
		var target: Vector3 = leg[1]
		var least: float = leg[2] if leg.size() > 2 else -INF
		var most: float = leg[3] if leg.size() > 3 else INF
		var reach: float = leg[4] if leg.size() > 4 else 0.7
		var started := player.global_position
		var elapsed := 0.0
		var sidestep := 0.0
		var side := 1.0
		var last_progress := started.distance_to(target)
		var last_check := 0.0
		var reached := false
		while elapsed < 60.0:
			var to := Vector3(target.x - player.global_position.x, 0, target.z - player.global_position.z)
			if to.length() < reach and player.global_position.y >= least and player.global_position.y <= most:
				reached = true
				break
			var direction := to.normalized()
			if sidestep > 0.0:
				direction = direction.rotated(Vector3.UP, side * 1.2).normalized()
				sidestep -= 1.0 / 60.0
			player.velocity.x = direction.x * SPEED
			player.velocity.z = direction.z * SPEED
			player.velocity.y -= 18.0 / 60.0
			player.velocity = player.wade_limit(player.velocity, 1.0 / 60.0)
			var before: Vector3 = player.global_position
			player.move_and_slide()
			trip_length += Vector2(player.global_position.x - before.x, player.global_position.z - before.z).length()
			lowest = minf(lowest, player.global_position.y)
			elapsed += 1.0 / 60.0
			if elapsed - last_check > 1.0:
				last_check = elapsed
				var remaining := player.global_position.distance_to(target)
				if remaining > last_progress - 0.4 and sidestep <= 0.0:
					sidestep = 1.5
					side = -side
				last_progress = remaining
			await physics_frame
		trip_time += elapsed
		if reached:
			print("WALK ok      %-22s %5.1fs  y=%.2f" % [leg[0], elapsed, player.global_position.y])
			if str(leg[0]).begins_with("@"):
				if trip_from != "" and trip_from != leg[0]:
					print("TRIP %-16s -> %-16s %5.1f s  %5.0f m" % [trip_from.trim_prefix("@"), str(leg[0]).trim_prefix("@"), trip_time, trip_length])
				trip_from = leg[0]
				trip_time = 0.0
				trip_length = 0.0
		else:
			stuck += 1
			print("WALK STUCK   %-22s at %s (target %s)" % [leg[0], player.global_position, target])
			player.global_position = target + Vector3(0, 0.2, 0)
			player.velocity = Vector3.ZERO
			await physics_frame
	print("WALK done: %d of %d landmarks unreachable, lowest y %.2f" % [stuck, legs.size(), lowest])
	scene.queue_free()
	await process_frame
	quit()

## The Nordic world's legs, from its plan (scripts/nordic/layout.gd) and the places' Arrival markers in the scene: the
## boardwalks node by node (a little under the deck counts as on it), the plots by a way round the lodge, the stair
## flight by flight with least heights (standing below a flight doesn't count).
## The council hall's walk, in its frame: in at the door, round the table, to the alcove and the exedra in the east wing,
## round the back of the table, into the reading room to the lectern, the table's end and Nietzsche's desk, then the
## gallery behind the drum (DECISIONS 195): each study's standing place from west to east with the hearth between,
## back along the drum's curve to the east wing and out.
const COUNCIL_WALK := [["in the door", Vector3(0.0, 0.0, -4.9)], ["before the table", Vector3(0.0, 0.0, -3.4)],
	["round the table", Vector3(3.2, 0.0, -1.3)], ["east opening", Vector3(5.0, 0.0, 0.0)],
	["east wing", Vector3(6.7, 0.0, 0.0)], ["alcove", Vector3(8.32, 0.0, -3.08)], ["exedra", Vector3(9.86, 0.0, 3.15)],
	["east wing again", Vector3(6.6, 0.0, 0.3)], ["east opening again", Vector3(4.9, 0.0, 0.0)],
	["inside the east opening", Vector3(3.4, 0.0, 0.2)], ["back round the table", Vector3(2.4, 0.0, 2.6)], ["behind the owner's chair", Vector3(0.0, 0.0, 3.6)],
	["behind the head of the table", Vector3(-2.4, 0.0, 2.6)], ["toward the west opening", Vector3(-3.6, 0.0, 0.3)], ["west opening", Vector3(-5.0, 0.0, 0.0)],
	["reading room", Vector3(-6.6, 0.0, 0.2)], ["lectern", Vector3(-6.6, 0.0, 1.25)],
	["reading table", Vector3(-7.25, 0.0, -3.9)], ["Nietzsche's desk", Vector3(-11.1, 0.0, 3.8)],
	["past the bookcases", Vector3(-9.0, 0.0, 4.5)], ["the gallery's west end", Vector3(-9.0, 0.0, 7.5)],
	["before the Contrarian's study", Vector3(-11.17, 0.0, 7.5)], ["the Contrarian's study", Vector3(-11.17, 0.0, 8.25)],
	["before the Contrarian's study again", Vector3(-11.17, 0.0, 7.5)], ["before the Toolmaker's study", Vector3(-7.95, 0.0, 7.5)],
	["the Toolmaker's study", Vector3(-7.95, 0.0, 11.1)], ["before the Toolmaker's study again", Vector3(-7.95, 0.0, 7.5)],
	["before the Athenian corner", Vector3(-3.93, 0.0, 7.5)], ["the Athenian corner", Vector3(-3.93, 0.0, 10.45)],
	["before the Athenian corner again", Vector3(-3.93, 0.0, 7.6)], ["behind the drum", Vector3(-1.9, 0.0, 7.8)],
	["beside the sofa", Vector3(-1.9, 0.0, 9.6)], ["by the low table", Vector3(-0.9, 0.0, 10.9)], ["the hearth", Vector3(0.0, 0.0, 11.9)],
	["by the low table again", Vector3(0.9, 0.0, 10.9)], ["beside the sofa again", Vector3(1.9, 0.0, 9.6)],
	["behind the drum again", Vector3(1.9, 0.0, 7.8)], ["before Grant's headquarters", Vector3(3.73, 0.0, 7.6)],
	["Grant's headquarters", Vector3(3.73, 0.0, 10.3)], ["before Grant's headquarters again", Vector3(3.73, 0.0, 7.6)],
	["before the Deployer's study", Vector3(7.0, 0.0, 7.6)], ["the Deployer's study", Vector3(7.0, 0.0, 10.75)],
	["before the Deployer's study again", Vector3(7.0, 0.0, 7.6)], ["before Rockefeller's office", Vector3(11.17, 0.0, 7.6)],
	["Rockefeller's office", Vector3(11.17, 0.0, 11.05)], ["before Rockefeller's office again", Vector3(11.17, 0.0, 7.6)],
	["along the drum's back", Vector3(8.0, 0.0, 6.6)], ["past the exedra's end", Vector3(6.0, 0.0, 5.0)],
	["east wing from the gallery", Vector3(6.6, 0.0, 0.3)]]
## The Mason's hall's walk (DECISIONS 193), in its frame: up the steps, in at the door, along the glass past the bar and
## the well, round to the loft stair's foot by the glass in the far corner, up the stair to the loft, and back (each
## point with a least height: standing on the floor under the stair or the loft doesn't count; the loft's far corner
## reached closely, so the way down keeps clear of the corner of the rails round the stair's head).
const HALL_WALK := [["up the steps", Vector3(12.25, -0.03, -6.4)], ["in the door", Vector3(12.25, 0.0, -4.3)],
	["along the glass", Vector3(6.0, 0.0, -3.8)], ["past the well", Vector3(-8.0, 0.0, -3.9)],
	["to the loft stair", Vector3(-12.6, 0.0, -4.6)], ["the loft stair's foot", Vector3(-13.95, 0.0, -4.65), 0.35],
	["up the loft stair", Vector3(-13.95, 1.8, -1.8)], ["the loft stair's head", Vector3(-13.95, 3.6, 1.4)],
	["the loft's far corner", Vector3(-13.95, 3.6, 4.6), 0.3], ["the loft", Vector3(-9.8, 3.6, 4.4)]]

## Each plot building's way in (Layout.DOORWAYS, in its model's frame: just inside its door, and a clear spot in its
## room; the layout's since DECISIONS 187, so a new building brings its own).
func nordic_legs(scene: Node3D) -> Array:
	var Layout = load("res://scripts/nordic/layout.gd")
	var DOORWAYS: Dictionary = Layout.DOORWAYS
	# Every plot has a way the probe walks (a plot added for a new building brings one, DECISIONS 187).
	if Layout.PLOT_WAYS.size() != Layout.PLOTS.size():
		push_error("Layout.PLOTS has %d plots but PLOT_WAYS %d ways: give each plot its way in." % [Layout.PLOTS.size(),
			Layout.PLOT_WAYS.size()])
	for index in Layout.PLOTS.size():
		var used := str((Layout.PLOTS[index] as Dictionary).get("used_by", ""))
		if used != "" and not DOORWAYS.has(used):
			push_error("Plot %d holds %s, which has no Layout.DOORWAYS entry (its way in at the door)." % [index, used])
	var at := func(id: String) -> Vector3: return (scene.get_node("Environment/Places/%s/Arrival" % id) as Node3D).global_position
	var legs := [["@lodge", at.call("lodge")]]
	var deck := func(route: String, reverse: bool = false) -> Array:
		var points: Array = (Layout.BOARDWALKS[route] as Array).duplicate()
		if reverse:
			points.reverse()
		var out := []
		for index in points.size():
			var p: Vector3 = points[index]
			out.append(["%s %d" % [route, (points.size() - 1 - index) if reverse else index], p, p.y - 0.4])
		return out
	# Along the footpaths to each plot and back to the lodge between them.
	var ground := func(spot: Vector2) -> Vector3: return Vector3(spot.x, _ground(scene, spot), spot.y)
	var path := func(route: String, reverse: bool = false) -> Array:
		var points: Array = (Layout.PATHS[route] as Array).duplicate()
		if reverse:
			points.reverse()
		var out := []
		for index in points.size():
			out.append(["%s path %d" % [route, index], ground.call(points[index])])
		return out
	var plot := func(index: int) -> Array:
		var marker := scene.get_node("Environment/Plots/Plot%d" % index) as Node3D
		return ["@plot %d" % index, marker.global_position]
	# Off the lodge's deck by its side stair (Marker_StairEast) onto the west boardwalk, or by its front stair
	# (Marker_StairFront) onto the east one: a point on the deck above each stair.
	var on_deck := func(local: Vector3) -> Vector3: return Layout.model_point("lodge", local)
	var side_deck := ["lodge, side deck", on_deck.call(Vector3(14.4, 0.0, -6.5)), Layout.LODGE_FLOOR - 0.5]
	var front_deck := ["lodge, front deck", on_deck.call(Vector3(6.0, 0.0, -12.0)), Layout.LODGE_FLOOR - 0.5]
	# Each plot (Layout.PLOT_WAYS): off the deck by which stair, along which boardwalk as far as which of its nodes,
	# then which paths (each from which of its points, and to which: so the walk follows the paths rather than cutting
	# through the wood between them).
	for index in Layout.PLOT_WAYS.size():
		var way: Array = Layout.PLOT_WAYS[index]
		var out := [side_deck if way[0] == "side" else front_deck]
		out.append_array((deck.call(way[1]) as Array).slice(0, int(way[2]) + 1))
		for step: Array in way[3]:
			out.append_array((path.call(step[0]) as Array).slice(int(step[1]), int(step[2]) + 1 if step.size() > 2 else 2147483647))
		legs.append_array(out)
		var used := str((Layout.PLOTS[index] as Dictionary).get("used_by", ""))
		if used != "":
			# A building stands on it (the Project Lab, say): to its arrival, in at its door, to
			# the room's middle (each in its model's frame).
			var place := used
			var door: Vector3 = DOORWAYS[used][0]
			# Its place's arrival, or, for a building that has no place of its own (the Mason's), its deck before the door.
			var arrival: Vector3 = at.call(place) if scene.has_node("Environment/Places/%s/Arrival" % place) else \
				Layout.model_point(used, (Layout.MODEL_MARKERS.get(used, {}) as Dictionary).get("Marker_Entrance", door + Vector3(0, 0, -1.5)))
			legs.append(["@" + place, arrival])
			legs.append([place + ", in the door", Layout.model_point(used, door)])
			legs.append(["@" + place + ", inside", Layout.model_point(used, DOORWAYS[used][1])])
			out.append([place + ", in the door", Layout.model_point(used, door)])
		else:
			legs.append(plot.call(index))
		out.reverse()
		for leg: Array in out:
			legs.append([leg[0] + " (back)"] + leg.slice(1))
		legs.append(["@lodge", at.call("lodge")])
	# East to the Mailman, the draft islet, and back.
	legs.append(front_deck)
	legs.append_array(deck.call("east"))
	legs.append_array(deck.call("post"))
	legs.append(["@post", at.call("correspondence")])
	legs.append_array(deck.call("post", true))
	legs.append_array(deck.call("draft"))
	legs.append(["@draft islet", at.call("draft-islet")])
	legs.append_array(deck.call("draft", true))
	# The council hall (DECISIONS 191): its boardwalk leaves the draft boardwalk's turn; up its steps onto the stoa, in at
	# the door, round the table to the alcove and the exedra, round the back to the reading room, and out again.
	var turn: Vector3 = Layout.BOARDWALKS["draft"][1]
	legs.append(["draft 1", turn, turn.y - 0.4])
	legs.append_array(deck.call("council"))
	legs.append(["@council hall", at.call("council-hall")])
	var hall := []
	for step: Array in COUNCIL_WALK:
		hall.append(["council hall, " + str(step[0]), Layout.model_point("council_hall", step[1]), Layout.COUNCIL_AT.y - 0.3])
	legs.append_array(hall)
	hall.reverse()
	for leg: Array in hall.slice(1):
		legs.append([leg[0] + " (out)"] + leg.slice(1))
	legs.append(["@council hall (out)", at.call("council-hall")])
	legs.append_array(deck.call("council", true))
	legs.append(["draft 0", Layout.BOARDWALKS["draft"][0], (Layout.BOARDWALKS["draft"][0] as Vector3).y - 0.4])
	legs.append_array(deck.call("east", true))
	legs.append(front_deck)
	legs.append(["@lodge", at.call("lodge")])
	# West to Builder's hall, then the landing and up the cliff: the hall boardwalk leaves the west one at its junction.
	legs.append(side_deck)
	var west: Array = deck.call("west")
	var junction: int = (Layout.BOARDWALKS["west"] as Array).find(Layout.BOARDWALKS["hall"][0])
	legs.append_array(west.slice(0, junction))
	legs.append_array(deck.call("hall"))
	legs.append(["@hall", at.call("world-workshop")])
	var mason := []
	for step: Array in HALL_WALK:
		var local: Vector3 = step[1]
		mason.append(["Mason's hall, " + str(step[0]), Layout.model_point("builders_hall", local), Layout.HALL_AT.y + local.y - 0.3,
			INF, step[2] if step.size() > 2 else 0.7])
	legs.append_array(mason)
	mason.reverse()
	for leg: Array in mason.slice(1):
		legs.append([leg[0] + " (out)"] + leg.slice(1))
	legs.append(["@hall (out)", at.call("world-workshop")])
	legs.append_array(deck.call("hall", true))
	legs.append_array(west.slice(junction + 1))
	legs.append(["@landing", at.call("cliff-landing")])
	var stair := _stair_legs(Layout)
	legs.append_array(stair)
	legs.append(["@cliff house", at.call("genesis-pavilion"), Layout.LEDGE_Y - 0.5])
	stair.reverse()
	for leg: Array in stair:
		legs.append([leg[0] + " (down)", leg[1], leg[2]])
	legs.append(["@landing", at.call("cliff-landing")])
	var back: Array = deck.call("west", true)
	legs.append_array(back)
	legs.append(side_deck)
	legs.append(["@lodge", at.call("lodge")])
	# Home (DECISIONS 103): in at the front door, through the main room and the doorway into the private wing, past the
	# sofa to the media wall's door, to the office's desk, and back out to the deck.
	var house := []
	for step: Array in [["lodge, front door", Vector3(3.8, 0.0, -9.0)], ["lodge, main room", Vector3(3.8, 0.0, -6.5)],
			["lodge, window corner", Vector3(8.9, 0.0, -1.6)], ["home, living room", Vector3(9.1, 0.0, 1.4)],
			["home, media wall door", Vector3(9.2, 0.0, 4.4)], ["home, office door", Vector3(9.25, 0.0, 6.1)]]:
		house.append([step[0], on_deck.call(step[1]), Layout.LODGE_FLOOR - 0.3])
	legs.append_array(house)
	legs.append(["@office", on_deck.call(Vector3(6.2, 0.0, 6.7)), Layout.LODGE_FLOOR - 0.3])
	house.reverse()
	for leg: Array in house:
		legs.append([leg[0] + " (out)"] + leg.slice(1))
	legs.append(["@lodge", at.call("lodge")])
	return legs

## The floor's height under (x, z): the first thing a ray from high above meets.
func _ground(scene: Node3D, spot: Vector2) -> float:
	var query := PhysicsRayQueryParameters3D.create(Vector3(spot.x, 80.0, spot.y), Vector3(spot.x, -20.0, spot.y))
	var hit := scene.get_world_3d().direct_space_state.intersect_ray(query)
	return (hit["position"] as Vector3).y if not hit.is_empty() else 0.0

func _stair_legs(Layout) -> Array:
	# Across the landing to the first flight's foot at its south-west corner, then up each flight along the face from
	# its foot to the turn at its head, across the turn into the next lane, and from the last onto the ledge
	# (Layout.stair_way()), each point with a least height (standing on the flight or the face below doesn't count).
	var legs := []
	var way: Array = Layout.stair_way()
	legs.append(["stair foot, on the landing", way[0], Layout.LANDING_Y - 0.3])
	for k in Layout.STAIR_FLIGHTS:
		var foot: Vector3 = way[1 + 2 * k]
		var head: Vector3 = way[2 + 2 * k]
		var ends: Array = Layout.flight_ends(k)
		var middle: Vector3 = (ends[0] as Vector3).lerp(ends[1], 0.5)
		# Into the middle of the lane at each foot, as anyone takes a stair (not along its rail).
		legs.append(["flight %d, foot" % k, foot, foot.y - 0.4, INF, 0.25])
		legs.append(["flight %d, middle" % k, middle, middle.y - 0.6])
		legs.append(["flight %d, head" % k, head, head.y - 0.4])
	legs.append(["onto the ledge", way[way.size() - 1], Layout.LEDGE_Y - 0.4])
	return legs
