extends SceneTree
## Jump probe: can jumping (scripts/player.gd, Space) take the player anywhere walking can't? From points all over the
## walkable floor (the navigation mesh, every --grid metres) the real player capsule (player.move(), the player's own
## rules: the sea's wading limit, the reach, the fall net) runs in eight directions for a second and a half twice: once
## walking, once jumping again each time it lands. Every floor it stands on is noted, and what it is (the collider).
## Headless, in about a minute:
##   godot --headless --path . --script tools/jump_probe.gd [-- --grid=4]
## A floor the jumping runs stood on more than RISE metres higher than any the walks stood on near there (and than the
## navigation mesh) is printed, grouped by place:
##   "JUMP fine"  on the islands' land or rock (below ISLANDS_TOP: a hop onto a boulder, up a knoll) or on furniture no
##                more than HIGH metres up (a table): the place is still the world's
##   "JUMP out"   on anything else (a rail, a roof, a wall's top, a tree's trunk, a prop, the cliff)
## and "JUMP deep" wherever a jumping run stood over water deeper than the player wades. It ends with
## "JUMP done: <n> out, <m> deep" (0 and 0 is what the world wants).
const TICK := 1.0 / 60.0
const RUN := 90
const RISE := 0.6
const HIGH := 2.5
## A step or bench in a building's own shell (a council chamber's tiers of benches) no more than this high is furniture.
const SHELL_STEP := 1.0
## No island rises this high (m): land higher than this that only a jump reached is the cliff.
const ISLANDS_TOP := 12.0
const CELL := 1.0

var walked := {}
var found := {}
var deep := {}
var sea_floor := NAN

func _initialize() -> void:
	OS.set_environment("AGORA_PORT", "1")
	run.call_deferred()

func run() -> void:
	var grid := 4.0
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--grid="):
			grid = float(arg.trim_prefix("--grid="))
	var scene: Node3D = load("res://scenes/nordic.tscn").instantiate()
	root.add_child(scene)
	scene.residents.still = true
	scene.couriers.still = true
	for frame in 10:
		await physics_frame
	var player: CharacterBody3D = scene.player
	player.set_physics_process(false)
	if not is_nan(player.sea_level):
		sea_floor = player.sea_level - player.wade - 0.05
	var map: RID = scene.get_world_3d().navigation_map
	# The navigation map is put together over the first frames.
	for frame in 300:
		if NavigationServer3D.map_get_iteration_id(map) > 0 and not NavigationServer3D.map_get_regions(map).is_empty() \
				and NavigationServer3D.map_get_closest_point(map, player.global_position) != Vector3.ZERO:
			break
		await physics_frame
	var bounds: Rect2 = player.bounds
	var starts: Array[Vector3] = []
	var x := bounds.position.x
	while x <= bounds.end.x:
		var z := bounds.position.y
		while z <= bounds.end.y:
			for height in [0.0, 12.0, 30.0]:
				var near := NavigationServer3D.map_get_closest_point(map, Vector3(x, height, z))
				if Vector2(near.x - x, near.z - z).length() < grid * 0.5 and not starts.any(func(s): return s.distance_to(near) < 1.0):
					starts.append(near)
			z += grid
		x += grid
	var directions: Array[Vector3] = []
	for k in 8:
		directions.append(Vector3.FORWARD.rotated(Vector3.UP, TAU * k / 8.0))
	for jumping in [false, true]:
		for start in starts:
			for direction in directions:
				_run(player, map, start, direction, jumping)
	var places := {}
	for key: Vector2i in found:
		var place := Vector2i(floori(key.x / 5.0), floori(key.y / 5.0))
		if not places.has(place) or float(found[key]["over"]) > float(places[place]["over"]):
			places[place] = found[key]
	var out := 0
	for place in places:
		var spot: Dictionary = places[place]
		# The islands' land and rock are fine however high a hop or two climbs them (a knoll walking can't get up); the
		# cliff is not, nor the top of a tall piece of furniture.
		var on: String = spot["on"]
		var land := on.contains("Terrain/") or on.contains("Rocks/") or on.contains("Flora/Boulder")
		var fine: bool = (spot["at"] as Vector3).y < ISLANDS_TOP and (land or (float(spot["over"]) <= HIGH and on.contains("FurnitureCollision"))
			or (float(spot["over"]) <= SHELL_STEP and on.begins_with("Buildings/") and on.ends_with("/Model/Collision")))
		out += 0 if fine else 1
		print("JUMP %s  at %s: %.2f m over the walks' floor, on %s (a run from %s toward %s)" % ["fine" if fine else "out ",
			_v(spot["at"]), spot["over"], spot["on"], _v(spot["start"]), _v(spot["toward"])])
	for key in deep:
		print("JUMP deep  at %s: over water %.2f m deep (a run from %s toward %s)" % [_v(deep[key]["at"]), -float(deep[key]["floor"]),
			_v(deep[key]["start"]), _v(deep[key]["toward"])])
	print("JUMP done: %d out, %d deep (%d places a jump reaches higher than walking, %d starting points, %d runs each way)" % [
		out, deep.size(), places.size(), starts.size(), starts.size() * directions.size()])
	scene.queue_free()
	await process_frame
	quit(0)

func _run(player: CharacterBody3D, map: RID, start: Vector3, direction: Vector3, jumping: bool) -> void:
	player.teleport_to(start + Vector3(0.0, 0.15, 0.0), start + direction * 5.0)
	# Standing first, as anyone who jumps has been.
	for tick in 6:
		player.move(TICK, Vector3.ZERO, player.SPEED)
	for tick in RUN:
		if jumping:
			player.request_jump()
		player.move(TICK, direction, player.RUN_SPEED)
		if not player.is_on_floor():
			continue
		var at := player.global_position
		var key := Vector2i(floori(at.x / CELL), floori(at.z / CELL))
		if not jumping:
			walked[key] = maxf(float(walked.get(key, -INF)), at.y)
			continue
		if not is_nan(sea_floor):
			var under: float = player._floor_below(Vector3.ZERO)
			if under < sea_floor and not deep.has(key):
				deep[key] = {"at": at, "floor": under, "start": start, "toward": direction}
		var floor_walked := -INF
		for dx in [-1, 0, 1]:
			for dz in [-1, 0, 1]:
				floor_walked = maxf(floor_walked, float(walked.get(key + Vector2i(dx, dz), -INF)))
		var mesh := NavigationServer3D.map_get_closest_point(map, at)
		var over := at.y - maxf(floor_walked, mesh.y if Vector2(mesh.x - at.x, mesh.z - at.z).length() < 5.0 else -INF)
		if over > RISE and (not found.has(key) or over > float(found[key]["over"])):
			found[key] = {"at": at, "over": minf(over, 99.0), "on": _standing_on(player, at), "start": start, "toward": direction}

## What the player stands on at `at`: the collider under its middle or, standing on an edge, under its rim (the
## collider's path in the environment).
func _standing_on(player: CharacterBody3D, at: Vector3) -> String:
	for offset in [Vector3.ZERO, Vector3(0.25, 0, 0), Vector3(-0.25, 0, 0), Vector3(0, 0, 0.25), Vector3(0, 0, -0.25)]:
		var query := PhysicsRayQueryParameters3D.create(at + offset + Vector3(0, 0.3, 0), at + offset - Vector3(0, 0.4, 0))
		query.exclude = [player.get_rid()]
		var hit := player.get_world_3d().direct_space_state.intersect_ray(query)
		if not hit.is_empty() and hit["collider"] is Node:
			var path := String((hit["collider"] as Node).get_path())
			return path.substr(path.find("/Environment/") + 13) if path.contains("/Environment/") else path
	return "an edge"

static func _v(v: Vector3) -> String:
	return "(%.1f, %.1f, %.1f)" % [v.x, v.y, v.z]
