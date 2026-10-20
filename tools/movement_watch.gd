extends RefCounted
## Watches walking bodies frame by frame and counts what reads as awkward in their movement (DECISIONS 132): stuck
## (meaning to walk and getting nowhere for over 2 s), giving up a walk, a vertical pop (more than 6 cm in a frame),
## turning on the spot with the feet sliding (no stepping turn), a planted foot skating while the body stands, pivoting
## sharply while walking (over 4 rad/s), the feet sliding while it walks (the clip's pace off the body's by more than
## 15%), standing off the drawn floor (floating or sunk more than 8 cm), walking through a collider, and circling
## (turning a full circle while getting under 2 m anywhere and arriving nowhere). Used by tools/movement_probe.gd (the report and the map)
## and tests/movement_test.gd (the counts held to zero). Sampled once a frame at a fixed 1/60 s (--fixed-fps 60).
const Layout = preload("res://scripts/nordic/layout.gd")
const Walker = preload("res://scripts/walker.gd")

const STUCK_SECONDS := 2.0
const POP := 0.06
const SPIN_RATE := 1.2
const PIVOT_RATE := 4.0
const SLIP := 0.15
const OFF_FLOOR := 0.08

var scene: Node3D
var space: PhysicsDirectSpaceState3D
var tracks := {}
var events: Array = []
## A body's name: its state is kept for each frame and printed when it gets stuck.
var dump := ""
var quiet := false
var minutes := 0.0
var _frames := 0

func _init(world: Node3D) -> void:
	scene = world
	space = world.get_world_3d().direct_space_state

## Watches every resident the world has.
func watch_all() -> void:
	for r in scene.residents.residents.values():
		add_track(r.id, r.walker, r.body, r.body)

## One frame of everyone.
func step(delta: float) -> void:
	_frames += 1
	minutes += delta / 60.0
	for t: Track in tracks.values():
		sample(t, delta)

class Track:
	var name := ""
	var walker: Node
	var node: Node3D
	var body: Node3D
	var last := Vector3.INF
	var last_yaw := 0.0
	var window: Array = []
	var stuck_for := 0.0
	var stuck_episodes := 0
	var stuck_seconds := 0.0
	var gave_up := 0
	var pops := 0
	var spin := 0.0
	var skate := 0.0
	var pivots := 0
	var slip := 0.0
	var off_floor := 0.0
	var worst_off := 0.0
	var through := 0
	var circles := 0
	var walked := 0.0
	var walking := 0.0
	var arrivals := 0
	## Frames it stood in the sea (fallen off the walkable world).
	var falls := 0
	## The frame it last got where it was going.
	var arrived_frame := -100000
	var turn_window: Array = []
	var points: PackedVector3Array = []
	var last_feet: Array = []
	var was_sitting := false
	var sat := 0.0

func add_track(label: String, walker: Node, node: Node3D, body: Node3D) -> void:
	var t := Track.new()
	t.name = label
	t.walker = walker
	t.node = node
	t.body = body
	t.last_yaw = node.global_rotation.y
	walker.arrived.connect(func(reached: bool):
		if reached:
			t.arrivals += 1
			t.arrived_frame = _frames
		else:
			t.gave_up += 1
			events.append(["gave_up", t.name, node.global_position]))
	tracks[label] = t

## The player walks the boardwalks from the lodge to the post, back and out to the hall: Genesis walks with them.
func player_route() -> Array:
	var points: Array = []
	var map: RID = scene.get_world_3d().navigation_map
	var stops := [Layout.BOARDWALKS["east"][0], Layout.BOARDWALKS["post"][2], Layout.BOARDWALKS["east"][1],
		Layout.BOARDWALKS["west"][2], Layout.BOARDWALKS["hall"][1]]
	var at: Vector3 = NavigationServer3D.map_get_closest_point(map, stops[0])
	scene.player.global_position = at
	for stop in stops:
		var path := NavigationServer3D.map_get_path(map, at, stop, true)
		for p in path:
			points.append(p)
		if not path.is_empty():
			at = path[path.size() - 1]
	return points

func drive_player(route: Array, delta: float) -> Array:
	var player: CharacterBody3D = scene.player
	var here := player.global_position
	var target: Vector3 = route[0]
	var step := Vector3(target.x - here.x, 0, target.z - here.z)
	var pace := 3.2
	if step.length() < pace * delta:
		player.global_position = target
		player.velocity = Vector3.ZERO
		route.pop_front()
		return route
	var v := step.normalized() * pace
	player.velocity = v
	player.global_position = here + v * delta + Vector3(0, (target.y - here.y) * minf(1.0, 6.0 * delta), 0)
	player.global_rotation.y = atan2(-v.x, -v.z)
	return route

func sample(t: Track, delta: float) -> void:
	if not is_instance_valid(t.node):
		return
	var here := t.node.global_position
	var yaw := t.node.global_rotation.y
	if t.last == Vector3.INF:
		t.last = here
		t.last_yaw = yaw
		return
	var moved := Vector3(here.x - t.last.x, 0, here.z - t.last.z).length()
	var rise := here.y - t.last.y
	var speed := moved / delta
	var turn := wrapf(yaw - t.last_yaw, -PI, PI) / delta
	var sitting: bool = t.body != null and str(t.body.get("activity")) == "sit"
	var stood_up := t.was_sitting and not sitting
	t.was_sitting = sitting
	if sitting:
		t.sat += delta
	t.walked += moved
	if t.points.is_empty() or t.points[t.points.size() - 1].distance_to(here) > 0.5:
		t.points.append(here)
	# A cut (placed, a teleport, getting up off a bench) is not a step.
	if here.y < Layout.SEA_LEVEL - 0.2:
		t.falls += 1
		if t.falls == 1:
			events.append(["fall", t.name, here, here.y])
	var cut := moved > 0.6 or stood_up or absf(turn) > 30.0
	if not cut and not sitting:
		if absf(rise) > POP:
			t.pops += 1
			events.append(["pop", t.name, here, rise])
		if speed < 0.15 and absf(turn) > SPIN_RATE and not turning_step(t):
			t.spin += delta
		# A standing body's planted feet (scripts/characters/turn_steps.gd): a foot that is not stepping must not move.
		var steps = t.body.get("steps") if t.body else null
		if steps != null and steps.standing and steps._weight >= 1.0 and steps._valid:
			var feet: Array = [steps.feet[0].origin, steps.feet[1].origin]
			if t.last_feet.size() == 2:
				for side in 2:
					var lifted: bool = steps.stepping and steps._foot == side
					var slid := Vector2(feet[side].x - t.last_feet[side].x, feet[side].z - t.last_feet[side].z).length()
					if not lifted and slid > 0.004:
						t.skate += delta
			t.last_feet = feet
		else:
			t.last_feet = []
		if speed > 0.3 and absf(turn) > PIVOT_RATE:
			t.pivots += 1
			if t.pivots % 30 == 1:
				events.append(["pivot", t.name, here, turn])
		var activity := str(t.body.get("activity")) if t.body else ""
		if activity in ["walk", "run"] and t.body.get("player") != null:
			t.walking += delta
			var clip := clip_pace(t.body)
			if speed > 0.05 and absf(clip - speed) > SLIP * maxf(speed, 0.4):
				t.slip += delta
		if speed > 0.05:
			var floor := floor_under(here)
			if floor.is_finite():
				var off := here.y - floor.y
				if absf(off) > OFF_FLOOR:
					t.off_floor += delta
					if absf(off) > absf(t.worst_off):
						t.worst_off = off
					if int(t.off_floor * 60.0) % 60 == 1:
						events.append(["off_floor", t.name, here, off])
			if crosses_solid(t.last, here):
				t.through += 1
				events.append(["through", t.name, here, 0.0])
	# Stuck: meaning to walk (a path or a destination left) and getting nowhere for STUCK_SECONDS.
	var wants: bool = t.walker.mode != Walker.Mode.STILL and t.walker.is_moving() and t.walker.waiting <= 0.0 and not t.walker.turning_first
	if t.walker.mode == Walker.Mode.FOLLOW:
		wants = not t.walker.settled and not t.walker.is_lost and t.walker.leader != null \
			and Walker.flat(t.walker.leader.global_position - here).length() > t.walker.follow_distance + 1.5
	t.window.append([here, wants, ("%s yaw=%.2f spd=%.2f vel=%s corner=%d/%d wait=%.2f tf=%s safe=%s age=%d" % [str(here), t.walker.yaw,
		t.walker.speed, str(t.walker.velocity), t.walker.corner, t.walker.path.size(), t.walker.waiting, str(t.walker.turning_first) + " want=" + str(t.walker._wanted),
		str(t.walker._safe), t.walker._safe_age]) if t.name == dump else ""])
	if t.window.size() > int(STUCK_SECONDS * 60.0):
		t.window.pop_front()
		var first: Vector3 = t.window[0][0]
		var all_want := t.window.all(func(entry): return entry[1])
		if all_want and Walker.flat(here - first).length() < 0.3:
			if t.stuck_for == 0.0:
				t.stuck_episodes += 1
				events.append(["stuck", t.name, here, context(t)])
				if t.name == dump:
					print("DUMP %s stuck at %s, path %s" % [t.name, here, t.walker.path])
					for k in range(0, t.window.size(), 6):
						print("   ", t.window[k][2])
			t.stuck_for += delta
			t.stuck_seconds += delta
		else:
			t.stuck_for = 0.0
	# Circling: a full turn of heading within 8 s while staying within 2 m.
	t.turn_window.append([here, turn * delta, speed > 0.1])
	if t.turn_window.size() > 480:
		t.turn_window.pop_front()
	if t.turn_window.size() == 480 and frame_count(t) % 60 == 0:
		var total := 0.0
		var far := 0.0
		var start: Vector3 = t.turn_window[0][0]
		for entry in t.turn_window:
			if entry[2]:
				total += entry[1]
			far = maxf(far, Walker.flat(entry[0] - start).length())
		# (Not a body going about a small room on its errands: one that got where it was going in the meantime.)
		if absf(total) > TAU and far < 2.0 and _frames - t.arrived_frame > 480:
			t.circles += 1
			events.append(["circle", t.name, here, total])
			if t.name == dump:
				print("DUMP %s circling at %s, path %s" % [t.name, here, t.walker.path])
				for k in range(0, t.window.size(), 6):
					print("   ", t.window[k][2])
			t.turn_window.clear()
	t.last = here
	t.last_yaw = yaw

## What a stuck walker was doing: its mode, pace, whether it waits for someone or turns first, the corner it heads for
## and how far, the nearest other body and the player.
func context(t: Track) -> String:
	var w = t.walker
	var here: Vector3 = t.node.global_position
	var nearest := INF
	for other: Track in tracks.values():
		if other != t and is_instance_valid(other.node):
			nearest = minf(nearest, Walker.flat(other.node.global_position - here).length())
	var corner := "-"
	if w.corner < w.path.size():
		corner = "%s (%.2f m)" % [str(w.path[w.corner]), Walker.flat(w.path[w.corner] - here).length()]
	return "mode=%d speed=%.2f waiting=%.1f turning=%s corner=%d/%d %s left=%.1f nearest=%.1f player=%.1f safe=%s" % [w.mode, w.speed,
		w.waiting, w.turning_first, w.corner, w.path.size(), corner, w.remaining(), nearest,
		Walker.flat(scene.player.global_position - here).length(), w._safe]

func frame_count(_t: Track) -> int:
	return _frames

## A body turning on the spot whose feet step as it turns (scripts/characters/turn_steps.gd) is not sliding them: its
## planted feet are measured instead (`skate`).
func turning_step(t: Track) -> bool:
	var steps = t.body.get("steps") if t.body else null
	return steps != null and steps.standing

## The pace the body's clip carries it at now (m/s): its speed scale times the clip's own speed at its size, times the
## share of the clip's step its feet take (a tread on stairs, a jog's shorter step; scripts/contractor.gd step_share()).
func clip_pace(body: Node3D) -> float:
	var player: AnimationPlayer = body.get("player")
	var clip := 5.87 if str(body.get("activity")) == "run" else 1.05
	var size: float = body.get("_scale")
	var share: float = body.call("step_share") if body.has_method("step_share") else 1.0
	return player.speed_scale * clip * size * share

## The drawn floor under a point (the first collider a ray down from 0.9 m over it meets, past a boardwalk's slope
## beside its boards: scripts/walker.gd over_boards()), or INF.
func floor_under(at: Vector3) -> Vector3:
	var query := PhysicsRayQueryParameters3D.create(at + Vector3(0, 0.9, 0), at - Vector3(0, 1.5, 0))
	query.exclude = [scene.player.get_rid()]
	var hit := space.intersect_ray(query)
	if not hit.is_empty() and not Walker.over_boards(hit["collider"], hit["position"]):
		query.exclude = [scene.player.get_rid(), (hit["collider"] as CollisionObject3D).get_rid()]
		var under := space.intersect_ray(query)
		if not under.is_empty():
			hit = under
	return hit["position"] if not hit.is_empty() else Vector3.INF

## Whether the body walked through something solid between two frames: a ray at the knee and one at the chest.
func crosses_solid(a: Vector3, b: Vector3) -> bool:
	for height in [0.55, 1.2]:
		var query := PhysicsRayQueryParameters3D.create(a + Vector3(0, height, 0), b + Vector3(0, height, 0))
		query.exclude = [scene.player.get_rid()]
		query.hit_back_faces = false
		if not space.intersect_ray(query).is_empty():
			return true
	return false

## The walkable contract checked on the navigation mesh itself: over every polygon on a 0.2 m grid, the colliders' floor
## under each sample (a ray down from just over the mesh); where two neighbouring samples' floors differ by more than
## a step (0.22 m) with no ramp between, the mesh crosses a ledge a body would float over or sink into. Also where the
## mesh lies more than 0.25 m off the floor. [point, step, mesh over floor], one per 1 m cell.
func ledges() -> Array:
	var region: NavigationRegion3D = scene.get_node("Environment/Navigation")
	var mesh := region.navigation_mesh
	var vertices := mesh.get_vertices()
	var grid := 0.2
	var samples := {}
	for index in mesh.get_polygon_count():
		var polygon := mesh.get_polygon(index)
		var flat := PackedVector2Array()
		var low := INF
		var high := -INF
		for v in polygon:
			flat.append(Vector2(vertices[v].x, vertices[v].z))
		var box := Rect2(flat[0], Vector2.ZERO)
		for p in flat:
			box = box.expand(p)
		for gx in range(int(floor(box.position.x / grid)), int(ceil(box.end.x / grid)) + 1):
			for gz in range(int(floor(box.position.y / grid)), int(ceil(box.end.y / grid)) + 1):
				var p := Vector2(gx * grid, gz * grid)
				if not Geometry2D.is_point_in_polygon(p, flat):
					continue
				var y := _plane_height(vertices, polygon, p)
				samples[Vector2i(gx, gz)] = y
	var map: RID = scene.get_world_3d().navigation_map
	var floors := {}
	for key: Vector2i in samples:
		var at := Vector3(key.x * grid, samples[key], key.y * grid)
		var query := PhysicsRayQueryParameters3D.create(at + Vector3(0, 0.6, 0), at - Vector3(0, 1.0, 0))
		var hit := space.intersect_ray(query)
		floors[key] = hit["position"].y if not hit.is_empty() else INF
	var found := {}
	for key: Vector2i in floors:
		var here: float = floors[key]
		if not is_finite(here):
			continue
		var cell := Vector2i(int(floor(key.x * grid)), int(floor(key.y * grid)))
		var off: float = samples[key] - here
		for step in [Vector2i(1, 0), Vector2i(0, 1)]:
			var other: Vector2i = key + step
			if not floors.has(other) or not is_finite(floors[other]):
				continue
			var rise: float = floors[other] - here
			if absf(rise) > 0.22 and not found.has(cell):
				found[cell] = [Vector3(key.x * grid, here, key.y * grid), rise, off]
		if absf(off) > 0.25 and not found.has(cell):
			found[cell] = [Vector3(key.x * grid, here, key.y * grid), 0.0, off]
	return found.values()

static func _plane_height(vertices: PackedVector3Array, polygon: PackedInt32Array, p: Vector2) -> float:
	# The polygon fanned from its first corner: the triangle the point is in, its height there.
	for i in range(1, polygon.size() - 1):
		var a := vertices[polygon[0]]
		var b := vertices[polygon[i]]
		var c := vertices[polygon[i + 1]]
		var bary := Geometry3D.get_triangle_barycentric_coords(Vector3(p.x, 0, p.y), Vector3(a.x, 0, a.z), Vector3(b.x, 0, b.z), Vector3(c.x, 0, c.z))
		if bary.x >= -0.001 and bary.y >= -0.001 and bary.z >= -0.001:
			return a.y * bary.x + b.y * bary.y + c.y * bary.z
	return vertices[polygon[0]].y

func report() -> Dictionary:
	var totals := {"stuck": 0, "stuck_s": 0.0, "gaveup": 0, "pops": 0, "spin_s": 0.0, "skate_s": 0.0, "pivots": 0, "slip_s": 0.0,
		"off_floor_s": 0.0, "through": 0, "circles": 0, "arrivals": 0, "walked": 0.0, "walking_s": 0.0, "falls": 0}
	print("%-14s %8s %6s %6s %6s %5s %7s %7s %7s %8s %8s %7s %8s %7s %6s" % ["body", "walked", "arrive", "stuck", "gaveup",
		"pops", "spin s", "skate s", "pivots", "slip %", "off s", "worst", "through", "circle", "sat s"])
	for t: Track in tracks.values():
		var slip_share := 100.0 * t.slip / maxf(t.walking, 0.001)
		print("%-14s %7.0fm %6d %6d %6d %5d %7.1f %7.1f %7d %7.1f%% %8.1f %+6.2fm %8d %7d %6.0f" % [t.name, t.walked, t.arrivals,
			t.stuck_episodes, t.gave_up, t.pops, t.spin, t.skate, t.pivots, slip_share, t.off_floor, t.worst_off, t.through, t.circles,
			t.sat])
		totals["stuck"] += t.stuck_episodes
		totals["stuck_s"] += t.stuck_seconds
		totals["gaveup"] += t.gave_up
		totals["pops"] += t.pops
		totals["spin_s"] += t.spin
		totals["skate_s"] += t.skate
		totals["pivots"] += t.pivots
		totals["slip_s"] += t.slip
		totals["off_floor_s"] += t.off_floor
		totals["through"] += t.through
		totals["circles"] += t.circles
		totals["arrivals"] += t.arrivals
		totals["walked"] += t.walked
		totals["walking_s"] += t.walking
		totals["falls"] += t.falls
	if not quiet:
		var shown := {}
		for e in events:
			var key := "%s %s %d %d" % [e[0], e[1], int(e[2].x), int(e[2].z)]
			if shown.has(key):
				continue
			shown[key] = true
			print("  %-9s %-14s at (%.1f, %.2f, %.1f) %s" % [e[0], e[1], e[2].x, e[2].y, e[2].z, str(e[3]) if e.size() > 3 else ""])
	print("MOVEMENT minutes=%.1f bodies=%d walked=%.0fm arrivals=%d stuck=%d stuck_s=%.1f gaveup=%d pops=%d spin_s=%.1f skate_s=%.1f pivots=%d slip=%.1f%% off_floor_s=%.1f through=%d circles=%d falls=%d" % [
		minutes, tracks.size(), totals["walked"], totals["arrivals"], totals["stuck"], totals["stuck_s"], totals["gaveup"],
		totals["pops"], totals["spin_s"], totals["skate_s"], totals["pivots"], 100.0 * totals["slip_s"] / maxf(totals["walking_s"], 0.001),
		totals["off_floor_s"], totals["through"], totals["circles"], totals["falls"]])
	totals["slip"] = totals["slip_s"] / maxf(totals["walking_s"], 0.001)
	return totals

## The navigation mesh from above (4 px a metre over Layout.REACH), shaded by height, the bodies' tracks in white and
## the events in colour: stuck red, gave up magenta, pop yellow, off the floor orange, through cyan, circling blue.
func draw_map(map_path: String) -> void:
	var scale := 4.0
	var reach := Layout.REACH
	var image := Image.create(int(reach.size.x * scale), int(reach.size.y * scale), false, Image.FORMAT_RGB8)
	image.fill(Color(0.08, 0.1, 0.16))
	var region: NavigationRegion3D = scene.get_node("Environment/Navigation")
	var mesh := region.navigation_mesh
	var vertices := mesh.get_vertices()
	var to_px := func(p: Vector3) -> Vector2: return Vector2((p.x - reach.position.x) * scale, (p.z - reach.position.y) * scale)
	for index in mesh.get_polygon_count():
		var polygon := mesh.get_polygon(index)
		var points := PackedVector2Array()
		var height := 0.0
		for v in polygon:
			points.append(to_px.call(vertices[v]))
			height += vertices[v].y
		height /= polygon.size()
		var shade := Color(0.2, 0.5, 0.25).lerp(Color(0.85, 0.9, 0.6), clampf(height / 12.0, 0.0, 1.0))
		_fill_polygon(image, points, shade)
	for t: Track in tracks.values():
		for i in range(1, t.points.size()):
			_line(image, to_px.call(t.points[i - 1]), to_px.call(t.points[i]), Color(1, 1, 1, 1))
	var colours := {"stuck": Color.RED, "gave_up": Color.MAGENTA, "pop": Color.YELLOW, "off_floor": Color.ORANGE,
		"through": Color.CYAN, "circle": Color.DODGER_BLUE, "pivot": Color.HOT_PINK}
	for e in events:
		var p: Vector2 = to_px.call(e[2])
		for dx in range(-3, 4):
			for dy in range(-3, 4):
				var x := int(p.x) + dx
				var y := int(p.y) + dy
				if x >= 0 and y >= 0 and x < image.get_width() and y < image.get_height():
					image.set_pixel(x, y, colours.get(e[0], Color.WHITE))
	image.save_png(map_path)
	print("Map: " + map_path)

func _fill_polygon(image: Image, points: PackedVector2Array, colour: Color) -> void:
	var box := Rect2(points[0], Vector2.ZERO)
	for p in points:
		box = box.expand(p)
	for y in range(int(box.position.y), int(box.end.y) + 1):
		for x in range(int(box.position.x), int(box.end.x) + 1):
			if x >= 0 and y >= 0 and x < image.get_width() and y < image.get_height() \
					and Geometry2D.is_point_in_polygon(Vector2(x + 0.5, y + 0.5), points):
				image.set_pixel(x, y, colour)
	for i in points.size():
		_line(image, points[i], points[(i + 1) % points.size()], colour.darkened(0.35))

func _line(image: Image, a: Vector2, b: Vector2, colour: Color) -> void:
	var steps := int(maxf(a.distance_to(b), 1.0))
	for i in steps + 1:
		var p := a.lerp(b, float(i) / steps)
		if p.x >= 0 and p.y >= 0 and p.x < image.get_width() and p.y < image.get_height():
			image.set_pixel(int(p.x), int(p.y), colour)
