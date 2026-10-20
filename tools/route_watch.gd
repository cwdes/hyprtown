extends RefCounted
## The route probe's eye (tools/route_probe.gd, tests/agent_walks_test.gd): stages one of tools/route_scenes.gd's walks in
## a fresh Nordic world and watches every body that walks it frame by frame, counting what reads as choppy on top of
## tools/movement_watch.gd's counts. probe(tree, name) returns the counts (see tools/route_probe.gd for what each is),
## with `bodies` (each body's frames: [t, position, yaw, ground speed, activity, walker mode]) and `scene` gone.
const Watch = preload("res://tools/movement_watch.gd")
const Walker = preload("res://scripts/walker.gd")
const Scenes = preload("res://tools/route_scenes.gd")
const Layout = preload("res://scripts/nordic/layout.gd")
const FollowCamera = preload("res://tools/follow_camera.gd")
const DELTA := 1.0 / 60.0
## Print each event as it happens.
var verbose := true
## Called once a frame with the staged scene and the frame's index, while the route runs (a test's own checks).
var each_frame := Callable()
## The tracking camera as it was before DECISIONS 181 (tools/follow_camera.gd `legacy`), for a before and after.
var legacy_camera := false
## `near`: the seconds the tracking camera stood nearer the body than this share of its distance (pulled in to something
## between them, glass among it before DECISIONS 183).
const NEAR_SHARE := 0.7

static func _fmt(v) -> String:
	return "%.2f" % v if v is float else str(v)

class Body:
	var id := ""
	var r
	var frames: Array = []
	var stalls := 0
	var still_for := 0.0
	var dips := 0
	var dip_from := -1.0
	var brakes := 0
	var braking := false
	var gait := 0.0
	var wobble := 0
	var last_turn_sign := 0
	var last_turn_at := -10.0
	var turn := 0.0
	var offmesh := 0.0
	var snaps := 0
	var lurches := 0
	var edge := 0.0
	var was_seated := false
	var over := 0.0
	var arrivals: Array = []
	## Turning on the spot mid-walk (it was walking a moment before), and of those, at a stair's landing.
	var spot_turns := 0
	var landing_turns := 0
	var spot_after_stairs: Array = []
	var was_turning := false
	var ended_at := -10.0
	var walked_at := -10.0
	var stair_at := -10.0
	## Doorways: the most a crossing swung to both sides of its line (an S, metres), and the crossings.
	var door := 0.0
	var door_turn := 0.0
	## The hardest it slowed from a jog (over 3 m/s), m/s².
	var run_brake := 0.0
	var doors := 0

## Only the doors and stairs routes' first half (tools/route_scenes.gd `short`).
var short := false

func probe(tree: SceneTree, name: String, csv_dir := "") -> Dictionary:
	seed(5)
	var scene: Node3D = load("res://scenes/nordic.tscn").instantiate()
	tree.root.add_child(scene)
	for frame in 10:
		await tree.physics_frame
	Scenes.show_grants(scene)
	var region: NavigationRegion3D = scene.get_node("Environment/Navigation")
	var deadline := Time.get_ticks_msec() + 60000
	while not region.has_meta("refined") and Time.get_ticks_msec() < deadline:
		await tree.process_frame
	for frame in 4:
		await tree.process_frame
	scene.player.global_position = scene.get_node("Environment/Places/draft-islet/Arrival").global_position
	var staged := Scenes.stage(scene, name, short)
	if staged.is_empty():
		print("  (residents here: %s)" % str(scene.residents.residents.keys()))
		scene.queue_free()
		await tree.process_frame
		return {}
	var watch := Watch.new(scene)
	watch.quiet = true
	watch.dump = OS.get_environment("ROUTE_DUMP")
	var bodies: Array[Body] = []
	for id in staged["bodies"]:
		var r = scene.residents.residents[id]
		watch.add_track(id, r.walker, r.body, r.body)
		var b := Body.new()
		b.id = id
		b.r = r
		r.walker.arrived.connect(func(reached: bool):
			b.ended_at = b.frames.size() * DELTA
			if reached:
				b.arrivals.append([b.frames.size(), r.body.global_position]))
		bodies.append(b)
	var map: RID = scene.get_world_3d().navigation_map
	# The tracking camera on the body the clips follow, as tools/film_view.gd runs it: how long it loses the body.
	var camera := FollowCamera.new(scene, 3.6)
	camera.legacy = legacy_camera
	var tracked: Node3D = scene.residents.residents[staged["track"]].body
	# ROUTE_EYE=follow: the view's own camera rides with the tracking camera (the walkers near the eye look along their
	# lines as often as they do on screen, not a quarter as often as from the islet the player stands on).
	var eye: Camera3D = null
	if OS.get_environment("ROUTE_EYE") == "follow":
		eye = Camera3D.new()
		scene.add_child(eye)
		eye.make_current()
	var hidden := 0.0
	var hidden_from := -1.0
	var near := 0.0
	var limit := int(float(staged["seconds"]) * 60.0)
	var done_at := -1
	var frame := 0
	while frame < limit and (done_at < 0 or frame < done_at + 120):
		if each_frame.is_valid():
			each_frame.call(scene, staged, frame)
		if staged.has("tick"):
			staged["tick"].call()
		await tree.process_frame
		watch.step(DELTA)
		for b in bodies:
			sample(b, map, frame)
		var view := camera.step(tracked, DELTA, frame == 0)
		if eye != null:
			eye.global_transform = view
		if frame > 0 and camera.gap < camera.distance * NEAR_SHARE:
			near += DELTA
		if frame > 0 and not camera.sees:
			hidden += DELTA
			if hidden_from < 0.0:
				hidden_from = frame * DELTA
		elif hidden_from >= 0.0:
			if verbose and frame * DELTA - hidden_from > 0.3:
				var at := tracked.global_position
				print("  hidden    %-14s from the camera %.1f s from t=%.2f at (%.1f, %.2f, %.1f), the camera %.1f m off" % [staged["track"],
					frame * DELTA - hidden_from, hidden_from, at.x, at.y, at.z, camera.gap])
			hidden_from = -1.0
		if done_at < 0 and staged["done"].call():
			done_at = frame
		frame += 1
	var result := {"seconds": frame / 60.0, "unfinished": 0 if done_at >= 0 else 1, "hidden": hidden, "near": near, "spot": 0, "landing": 0,
		"door": 0.0, "door_turn": 0.0, "doors": 0, "run_brake": 0.0}
	for b in bodies:
		overshoot(b)
		for at: float in b.spot_after_stairs:
			# Between two flights: climbing (or going down) before it and again after.
			var k := int(at / DELTA)
			var before: float = b.frames[k][1].y - b.frames[maxi(k - 120, 0)][1].y
			var after: float = b.frames[mini(k + 240, b.frames.size() - 1)][1].y - b.frames[k][1].y
			if absf(before) > 0.3 and absf(after) > 0.3 and signf(before) == signf(after):
				b.landing_turns += 1
				if verbose: print("  landing   %-14s the turn on the spot at t=%.2f was at a stair's landing" % [b.id, at])
		doorways(b)
		result["spot"] += b.spot_turns
		result["landing"] += b.landing_turns
		result["door"] = maxf(result["door"], b.door)
		result["door_turn"] = maxf(result["door_turn"], b.door_turn)
		result["run_brake"] = maxf(result["run_brake"], b.run_brake)
		result["doors"] += b.doors
		result["stalls"] = result.get("stalls", 0) + b.stalls
		result["dips"] = result.get("dips", 0) + b.dips
		result["brakes"] = result.get("brakes", 0) + b.brakes
		result["gait"] = result.get("gait", 0.0) + b.gait
		result["wobble"] = result.get("wobble", 0) + b.wobble
		result["turn"] = maxf(result.get("turn", 0.0), b.turn)
		result["offmesh"] = result.get("offmesh", 0.0) + b.offmesh
		result["snaps"] = result.get("snaps", 0) + b.snaps
		result["lurches"] = result.get("lurches", 0) + b.lurches
		result["edge"] = result.get("edge", 0.0) + b.edge
		result["over"] = maxf(result.get("over", 0.0), b.over)
		if csv_dir != "":
			write_csv(csv_dir, name, b)
	var w := watch.report()
	result["stuck"] = w["stuck"]
	result["pops"] = w["pops"]
	result["pivots"] = w["pivots"]
	result["slip"] = w["slip"]
	result["through"] = w["through"]
	result["falls"] = w["falls"]
	var keys := ["seconds", "unfinished", "hidden", "near", "spot", "landing", "door", "door_turn", "doors", "stalls", "dips", "brakes", "run_brake", "gait", "wobble", "turn", "offmesh", "snaps", "lurches", "edge", "over",
		"stuck", "pops", "pivots", "slip", "through", "falls"]
	if verbose: print("ROUTE %s " % name + " ".join(keys.map(func(k): return "%s=%s" % [k, _fmt(result[k])])))
	for e in watch.events:
		if verbose: print("  %-9s %-14s at (%.1f, %.2f, %.1f) %s" % [e[0], e[1], e[2].x, e[2].y, e[2].z, str(e[3]) if e.size() > 3 else ""])
	scene.queue_free()
	for k in 3:
		await tree.process_frame
	return result

## One frame of a body: its ground speed and heading from where it stands, against the frame before.
func sample(b: Body, map: RID, frame: int) -> void:
	var node: Node3D = b.r.body
	var walker = b.r.walker
	var here := node.global_position
	var yaw := node.global_rotation.y
	var activity := str(node.get("activity"))
	var sitter = b.r.sitter
	var seated: bool = sitter != null and str(sitter.phase) in ["seated", "sitting"]
	if b.was_seated and sitter != null and str(sitter.phase) == "standing":
		b.snaps += 1
		if verbose: print("  snap      %-14s got up in a frame at (%.1f, %.2f, %.1f)" % [b.id, here.x, here.y, here.z])
	b.was_seated = seated and str(sitter.phase) == "seated"
	var entry := [frame * DELTA, here, yaw, 0.0, activity, int(walker.mode)]
	# Turning on the spot mid-walk: it sets about a turn on the spot within a second of walking at pace (not a walk's
	# first turn toward its way, nor one on setting off again from where a walk just ended); at a stair's landing when it
	# was on a stair's slope within two seconds before and goes on up (or down) after it (between two flights: at a stair's
	# foot or head, where the way goes on over level ground, it may double back).
	var now := frame * DELTA
	if absf(float(walker.stair_slope)) > 0.12:
		b.stair_at = now
	if float(walker.speed) > 0.6:
		b.walked_at = now
	var turning: bool = walker.turning_first
	if turning and not b.was_turning and now - b.walked_at < 1.0 and now - b.ended_at > 1.0 and walker.mode != Walker.Mode.STILL:
		b.spot_turns += 1
		if now - b.stair_at < 2.0:
			b.spot_after_stairs.append(now)
		if verbose: print("  spot      %-14s turns on the spot mid-walk at (%.1f, %.2f, %.1f) t=%.2f" % [b.id, here.x, here.y, here.z, now])
		if verbose and OS.has_environment("ROUTE_DEBUG"):
			print("    yaw=%.2f corner=%d path=%s" % [walker.yaw, walker.corner, walker.path.slice(maxi(walker.corner - 3, 0), walker.corner + 5)])
	b.was_turning = turning
	if not b.frames.is_empty():
		var last: Array = b.frames[b.frames.size() - 1]
		var moved := Vector2(here.x - last[1].x, here.z - last[1].z).length()
		var cut := moved > 0.5 or seated or activity == "sit"
		var speed := 0.0 if cut else moved / DELTA
		entry[3] = speed
		if not cut and speed > float(walker.speed) * 1.5 + 0.4:
			# Moved further than it walks: pushed or put somewhere (a lurch).
			b.lurches += 1
			if verbose: print("  lurch     %-14s at (%.1f, %.2f, %.1f) %.2f m/s walking %.2f: blocked=%d aim=%d corner=%d/%d aside=%s wait=%.2f" % [b.id,
				here.x, here.y, here.z, speed, walker.speed, walker._blocked, walker._aim, walker.corner, walker.path.size(),
				str(walker.step_aside), walker.waiting])
		if not cut:
			var rate := wrapf(yaw - float(last[2]), -PI, PI) / DELTA
			if speed > 0.3:
				b.turn = maxf(b.turn, absf(rate))
				if absf(rate) > 0.4:
					var sign_now := signi(int(signf(rate)))
					if b.last_turn_sign != 0 and sign_now != b.last_turn_sign and frame * DELTA - b.last_turn_at < 0.5:
						b.wobble += 1
						if verbose: print("  wobble    %-14s at (%.1f, %.2f, %.1f) t=%.2f aim=%d corner=%d/%d blocked=%d" % [b.id, here.x, here.y, here.z,
							frame * DELTA, walker._aim, walker.corner, walker.path.size(), walker._blocked])
					b.last_turn_sign = sign_now
					b.last_turn_at = frame * DELTA
			if activity == "walk" and speed > 2.4 or activity == "run" and speed < 2.2 and speed > 0.3:
				b.gait += DELTA
			# Halting mid-walk.
			var going: bool = walker.mode == Walker.Mode.GO and walker.remaining() > 1.0 and not walker.turning_first and walker.waiting <= 0.0
			if going and speed < 0.1:
				b.still_for += DELTA
				if b.still_for >= 0.25 and b.still_for - DELTA < 0.25:
					b.stalls += 1
					if verbose: print("  stall     %-14s at (%.1f, %.2f, %.1f) %.1f m left" % [b.id, here.x, here.y, here.z, walker.remaining()])
			else:
				b.still_for = 0.0
			# Braking: the pace over the last 0.1 s against the 0.1 s before.
			if b.frames.size() >= 12:
				var v_now := (float(b.frames[b.frames.size() - 1][3]) + speed) * 0.5
				var v_then := (float(b.frames[b.frames.size() - 6][3]) + float(b.frames[b.frames.size() - 7][3])) * 0.5
				var decel := (v_then - v_now) / (5.0 * DELTA)
				if v_then > 3.0:
					if decel > 3.0 and decel > b.run_brake and verbose:
						print("  runbrake  %-14s at (%.1f, %.2f, %.1f) t=%.2f %.1f m/s² from %.2f m/s" % [b.id, here.x, here.y, here.z, frame * DELTA, decel, v_then])
					b.run_brake = maxf(b.run_brake, decel)
				if decel > 3.0 and v_then > 0.4:
					if not b.braking:
						b.brakes += 1
						if verbose: print("  brake     %-14s at (%.1f, %.2f, %.1f) %.1f m/s² from %.2f m/s" % [b.id, here.x, here.y, here.z, decel, v_then])
					b.braking = true
				elif decel < 1.5:
					b.braking = false
			# A dip: under 40% of the pace a second ago, then back over 80% of it within two seconds, mid-walk.
			if b.frames.size() >= 60:
				var before := float(b.frames[b.frames.size() - 60][3])
				if b.dip_from < 0.0 and before > 0.9 and speed < before * 0.4 and walker.mode != Walker.Mode.STILL:
					b.dip_from = before
				elif b.dip_from >= 0.0:
					if speed > b.dip_from * 0.8:
						b.dips += 1
						if verbose: print("  dip       %-14s at (%.1f, %.2f, %.1f) from %.2f m/s" % [b.id, here.x, here.y, here.z, b.dip_from])
						b.dip_from = -1.0
					elif walker.mode == Walker.Mode.STILL:
						b.dip_from = -1.0
		if not cut and speed > 0.05:
			var under := Walker.mesh_under(map, here, 0.5, 0.5, 1.0)
			if Vector2(under.x - here.x, under.z - here.z).length() > 0.08:
				b.offmesh += DELTA
				if verbose and is_equal_approx(fmod(b.offmesh, 0.5), DELTA): print("  offmesh   %-14s at (%.1f, %.2f, %.1f) t=%.2f" % [b.id, here.x, here.y, here.z, frame * DELTA])
				if OS.has_environment("ROUTE_DEBUG") and is_equal_approx(fmod(b.offmesh, 0.5), DELTA):
					print("    under=%s corner=%d path=%s blocked=%d aim=%d" % [under, walker.corner, walker.path, walker._blocked, walker._aim])
			# A foot over the sea: within a foot's reach of where it stands, the ground below is under water.
			if b.frames.size() % 3 == 0 and over_water(node, here):
				b.edge += DELTA * 3.0
				if is_equal_approx(fmod(b.edge, 1.0), DELTA * 3.0):
					if verbose: print("  edge      %-14s at (%.1f, %.2f, %.1f)" % [b.id, here.x, here.y, here.z])
	b.frames.append(entry)

## Whether the ground a foot's reach (FOOT_REACH) from `at`, any way round, is under the sea: the body's edge over the
## water off a boardwalk or a deck.
const FOOT_REACH := 0.2
func over_water(node: Node3D, at: Vector3) -> bool:
	var space := node.get_world_3d().direct_space_state
	for k in 8:
		var angle := TAU * k / 8.0
		var p := at + Vector3(sin(angle), 0.0, cos(angle)) * FOOT_REACH
		var query := PhysicsRayQueryParameters3D.create(p + Vector3(0, 0.6, 0), p - Vector3(0, 2.5, 0))
		query.exclude = Walker.ground_exclude
		var hit := space.intersect_ray(query)
		if hit.is_empty() or (hit["position"] as Vector3).y < Layout.SEA_LEVEL + 0.02:
			return true
	return false

## How far each walk's end was overshot: along the way it came in (over its last second), how far past where it ended the
## body went before coming back.
func overshoot(b: Body) -> void:
	for arrival in b.arrivals:
		var at: int = arrival[0]
		var end: Vector3 = arrival[1]
		if at < 60:
			continue
		var from: Vector3 = b.frames[at - 60][1]
		var way := Vector2(end.x - from.x, end.z - from.z)
		if way.length() < 0.3:
			continue
		way = way.normalized()
		var most := 0.0
		for k in range(at - 60, mini(at + 90, b.frames.size())):
			if k > at and int(b.frames[k][5]) != int(Walker.Mode.STILL):
				break  # walking on to its next spot is not an overshoot
			var p: Vector3 = b.frames[k][1]
			most = maxf(most, Vector2(p.x - end.x, p.z - end.z).dot(way))
		if most > 0.1:
			if verbose: print("  over      %-14s %.2f m past (%.1f, %.2f, %.1f) at t=%.2f" % [b.id, most, end.x, end.y, end.z, at * DELTA])
		b.over = maxf(b.over, most)

## Each time the body went through a doorway (Walker.thresholds): its track within DOOR_SLAB of the doorway's marker
## along the way through it (the narrow part of the floor, its throat, can be a little way in from it) and DOOR_SIDE to
## either side, and how far it swung the wrong way there (door_swing(): an S), in metres.
const DOOR_SLAB := 2.0
const DOOR_SIDE := 2.0
func doorways(b: Body) -> void:
	for door_index in Walker.thresholds.size():
		var door: Dictionary = Walker.thresholds[door_index]
		var at: Vector3 = door["at"]
		var across: Vector3 = door["across"]
		var side_way := Vector3(-across.z, 0.0, across.x)
		var inside := false
		var first := 0
		for k in b.frames.size() + 1:
			var near := false
			if k < b.frames.size():
				var p: Vector3 = b.frames[k][1]
				var offset := Walker.flat(p - at)
				near = absf(offset.dot(across)) < DOOR_SLAB and absf(offset.dot(side_way)) < DOOR_SIDE and absf(p.y - at.y) < 1.2
			if near and not inside:
				inside = true
				first = k
			elif not near and inside:
				inside = false
				var a: Vector3 = b.frames[first][1]
				var z: Vector3 = b.frames[k - 1][1]
				# Through the doorway's line, not just past it.
				if signf(Walker.flat(a - at).dot(across)) == signf(Walker.flat(z - at).dot(across)) or k - first < 10:
					continue
				var chord := Vector2(z.x - a.x, z.z - a.z)
				if chord.length() < 1.0:
					continue
				var swing := door_swing(b, first, k)
				# And the turning it undid: all its turning there less the turn it made (radians).
				var turned := 0.0
				var turning := 0.0
				for j in range(first + 1, k):
					var step := wrapf(float(b.frames[j][2]) - float(b.frames[j - 1][2]), -PI, PI)
					turned += step
					turning += absf(step)
				b.door_turn = maxf(b.door_turn, turning - absf(turned))
				b.doors += 1
				b.door = maxf(b.door, swing)
				if verbose: print("  door      %-14s through %s: an S of %.2f m, %.2f rad turned back at t=%.2f" % [b.id, door.get("name", ""), swing,
					turning - absf(turned), first * DELTA])

## The S in a stretch of track (frames `first` to `end`), in metres: turning through the doorway, how far it swung out
## against the turn off the line it came in on or the line it left on; going straight through, the lesser of how far it swung to either side of the straight line from end to
## end (a curve to one side is a turn; out to both sides, a swerve and one back).
func door_swing(b: Body, first: int, end: int) -> float:
	var a: Vector3 = b.frames[first][1]
	var z: Vector3 = b.frames[end - 1][1]
	var turned := 0.0
	for j in range(first + 1, end):
		turned += wrapf(float(b.frames[j][2]) - float(b.frames[j - 1][2]), -PI, PI)
	if absf(turned) < 0.3:
		var chord := Vector2(z.x - a.x, z.z - a.z).normalized()
		var normal := Vector2(-chord.y, chord.x)
		var left := 0.0
		var right := 0.0
		for j in range(first, end):
			var q: Vector3 = b.frames[j][1]
			var side := Vector2(q.x - a.x, q.z - a.z).dot(normal)
			left = maxf(left, side)
			right = maxf(right, -side)
		return minf(left, right)
	# The ways in and out: over its first and last half metre.
	var way_in := Vector2.ZERO
	for j in range(first, end):
		var q: Vector3 = b.frames[j][1]
		if Vector2(q.x - a.x, q.z - a.z).length() > 0.5:
			way_in = Vector2(q.x - a.x, q.z - a.z).normalized()
			break
	var way_out := Vector2.ZERO
	for j in range(end - 1, first - 1, -1):
		var q: Vector3 = b.frames[j][1]
		if Vector2(z.x - q.x, z.z - q.z).length() > 0.5:
			way_out = Vector2(z.x - q.x, z.z - q.z).normalized()
			break
	if way_in == Vector2.ZERO or way_out == Vector2.ZERO:
		return 0.0
	# (Yaw turns from +Z toward +X; in plan (x, z) that is clockwise, so the turn's side is the sign flipped.)
	var toward := -signf(turned)
	var most := 0.0
	for j in range(first, end):
		var q: Vector3 = b.frames[j][1]
		var from_in := Vector2(q.x - a.x, q.z - a.z)
		var from_out := Vector2(q.x - z.x, q.z - z.z)
		# Against the turn: off the line in, and off the line out (traced back), to the side away from the turn.
		most = maxf(most, -toward * way_in.cross(from_in))
		most = maxf(most, -toward * way_out.cross(from_out))
	return most

func write_csv(csv_dir: String, route: String, b: Body) -> void:
	DirAccess.make_dir_recursive_absolute(csv_dir)
	var file := FileAccess.open("%s/%s_%s.csv" % [csv_dir, route, b.id], FileAccess.WRITE)
	file.store_line("t,x,y,z,yaw,speed,activity,mode")
	for f in b.frames:
		file.store_line("%.3f,%.3f,%.3f,%.3f,%.4f,%.3f,%s,%d" % [f[0], f[1].x, f[1].y, f[1].z, f[2], f[3], f[4], f[5]])
