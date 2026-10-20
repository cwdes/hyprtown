extends RefCounted
## The movement review's tracking camera: a few metres behind a walking body and to one side, a little above its eyes,
## looking at its chest (tools/film_view.gd --track and --demo=route:<name>; tools/route_watch.gd runs the same camera
## to count how long it loses the body, `hidden`). It keeps its place relative to the body (the body's own motion is
## what a clip reads, not the camera's lag), its heading follows the body's slowly, and it keeps the body in sight: of a
## few places round the one it would like (to either side, nearer, higher), it goes to the nearest one with a clear
## line to the body's head and chest past walls, rails, rock, trunks and the trees' crowns (`Sight`), quickly when the
## body is out of sight from where it is, gently otherwise; never into the body itself.
##   var cam := FollowCamera.new(world, 3.6)
##   camera.global_transform = cam.step(body, delta, first_frame)
## `legacy` is the camera as it was before DECISIONS 181 (eased toward one place, pulled in to a wall it hits), for a
## before and after.

var distance := 5.5
var legacy := false
var sight: Sight
## Where it is (world), the offset from the body it keeps (eased toward the one it picked), and the body's heading it
## follows.
var position := Vector3.INF
var offset := Vector3.ZERO
var heading := Vector3.ZERO
var _last := Vector3.INF
var _goal := Vector3.ZERO
var _clock := 0
var _was := Vector3.INF
var _ahead := Vector3.INF
## Whether it saw the body at the last step (head or chest in a clear line), and how far off it is.
var sees := true
var gap := 0.0

func _init(world: Node3D, keep: float = 5.5) -> void:
	distance = keep
	sight = Sight.new(world)

## One frame: where the camera goes, looking at the body's chest. `snap` cuts to its place.
func step(body: Node3D, delta: float, snap: bool) -> Transform3D:
	var at := body.global_position
	# A cut (a find starting again out of your view): the camera cuts with it.
	if _last.is_finite() and _last.distance_to(at) > 3.0:
		snap = true
	_last = at
	# Bodies face +Z (scripts/walker.gd turns them toward where they walk with atan2(x, z)).
	var forward := Vector3(body.global_basis.z.x, 0.0, body.global_basis.z.z)
	forward = forward.normalized() if forward.length() > 0.01 else Vector3.FORWARD
	var chest := at + Vector3(0, 1.0, 0)
	if legacy:
		heading = forward if snap or heading == Vector3.ZERO else heading.slerp(forward, clampf(delta * 0.8, 0.0, 1.0)).normalized()
		var right := heading.cross(Vector3.UP).normalized()
		var want := at - heading * distance + right * distance * 0.45 + Vector3(0, 2.2, 0)
		var head := at + Vector3(0, 1.5, 0)
		var hit := sight.ray(head, want)
		if not hit.is_empty():
			want = head + (hit["position"] - head) * 0.85
		position = want if snap or not position.is_finite() else position.lerp(want, clampf(delta * 2.5, 0.0, 1.0))
	else:
		heading = forward if snap or heading == Vector3.ZERO else heading.slerp(forward, clampf(delta * 0.9, 0.0, 1.0)).normalized()
		_clock -= 1
		var here := at + offset
		var seen := not snap and position.is_finite() and sight.sees(here, at)
		# Where the body will be in a moment (0.6 s on at its pace): a place that sees it there too is preferred.
		var moving := (at - _was) / maxf(delta, 0.001) if _was.is_finite() and not snap else Vector3.ZERO
		_was = at
		_ahead = at + Vector3(moving.x, 0.0, moving.z).limit_length(6.0) * 0.6
		if snap or _clock <= 0 or not seen:
			_goal = pick(at, offset if not snap and position.is_finite() else Vector3.INF)
			_clock = 4
		# Eased toward the place it picked, relative to the body (so it keeps up with a jog), quickly while the body is
		# out of sight from where it is.
		offset = _goal if snap or not position.is_finite() else offset.lerp(_goal, clampf(delta * (9.0 if not seen else 1.6), 0.0, 1.0))
		position = at + offset
	sees = sight.sees(position, at)
	gap = Vector2(position.x - at.x, position.z - at.z).length()
	var look := chest - position
	if look.length() < 0.05:
		return Transform3D(Basis(), position)
	return Transform3D(Basis.looking_at(look.normalized(), Vector3.UP), position)

## The offset from the body (at `at`) to put the camera at: the one it would like (behind, to the right) if it has a clear
## line to the body and room to stand, else the nearest place round it that has (to either side, nearer, higher), the
## one now (`now`) favoured so it doesn't hop between two equally good ones.
func pick(at: Vector3, now: Vector3) -> Vector3:
	var right := heading.cross(Vector3.UP).normalized()
	var best := Vector3.INF
	var best_cost := INF
	var head := at + Vector3(0, 1.5, 0)
	for scale: float in [1.0, 0.78, 0.58]:
		for side: float in [0.45, 0.0, -0.45, 0.9, -0.9]:
			for rise: float in [2.2, 3.4]:
				var want := -heading * distance * scale + right * distance * side + Vector3(0, rise, 0)
				var cost := (1.0 - scale) * 6.0 + absf(side - 0.45) * 2.0 + (rise - 2.2) * 1.2
				if now.is_finite():
					cost += (want - now).length() * 0.6
				if cost >= best_cost:
					continue
				# Room for the camera there (no wall or rock between it and the body's head) and the body in sight.
				if not sight.ray(head, at + want).is_empty() or not sight.sees(at + want, at):
					continue
				# (Still seeing it a moment on, where it is going: else a little dearer.)
				if _ahead.is_finite() and not sight.sees(at + want, _ahead):
					cost += 1.5
					if cost >= best_cost:
						continue
				best = want
				best_cost = cost
	if best.is_finite():
		return best
	# Nowhere clear: up over the body, close, looking down on it (as near as the walls allow).
	var over := -heading * distance * 0.4 + Vector3(0, 3.0, 0)
	var hit := sight.ray(head, at + over)
	return (hit["position"] - at) * 0.85 if not hit.is_empty() else over

## Whether a line of sight is clear: the colliders (walls, rails, rock, trunks; the player's capsule left out) and
## the trees' crowns, which have none (each a cylinder from where its branches start to its top, a little narrower than
## the crown: scripts/nordic/flora.gd's TREES, its placements on Environment/Flora), and the taller shrubs. Glass is
## seen through: a hit on a building's glazing (a collider box round a pane drawn with `nordic_glass`) goes on past it,
## so the camera neither pulls in to the glass nor counts the body behind it as hidden (DECISIONS 183).
class Sight:
	const Flora = preload("res://scripts/nordic/flora.gd")
	## Where each tree's crown starts, as a share of its height, and how wide the crown blocks the view (a share of its
	## radius: crowns are open at their edges).
	const CROWN_BASE := {"pine_old_a": 0.45, "pine_old_b": 0.45, "pine_young": 0.3, "pine_bent": 0.2, "spruce_tall_a": 0.12,
		"spruce_tall_b": 0.12, "spruce_mid": 0.1, "spruce_small": 0.05, "snag": 0.5, "pine_broad": 0.35, "pine_mound": 0.05,
		"birch_a": 0.3, "birch_b": 0.3}
	const CROWN_SHARE := 0.7
	const CELL := 8.0
	var space: PhysicsDirectSpaceState3D
	var exclude: Array[RID] = []
	## Cell -> [[centre x, z, radius, bottom, top], ...]
	var crowns := {}
	## Cell -> [[a, b, c], ...]: the glazing's triangles (world).
	var glass := {}

	func _init(world: Node3D) -> void:
		space = world.get_world_3d().direct_space_state
		var player = world.get("player")
		if player is CollisionObject3D:
			exclude.append((player as CollisionObject3D).get_rid())
		_gather_glass(world.get_node_or_null("Environment/Buildings"))
		var flora := world.get_node_or_null("Environment/Flora")
		if flora == null or not flora.has_meta("instances"):
			return
		var placed: Dictionary = flora.get_meta("instances")
		for variant: String in placed:
			var spec: Dictionary = Flora.TREES.get(variant, {})
			var radius := 0.0
			var base := 0.0
			var height := 0.0
			if not spec.is_empty():
				radius = float(spec["crown"]) * CROWN_SHARE
				base = float(CROWN_BASE.get(variant, 0.3))
				height = Flora.model_height(variant)
			elif variant == "juniper":
				radius = 0.5
				height = 1.6
			else:
				continue
			var floats: PackedFloat32Array = placed[variant]
			for k in range(0, floats.size(), Flora.INSTANCE_FLOATS):
				var origin := Vector3(floats[k + 3], floats[k + 7], floats[k + 11])
				var sy := Vector3(floats[k + 1], floats[k + 5], floats[k + 9]).length()
				var sx := Vector3(floats[k], floats[k + 4], floats[k + 8]).length()
				var entry := [origin.x, origin.z, radius * sx, origin.y + height * sy * base, origin.y + height * sy]
				var key := Vector2i(floori(origin.x / CELL), floori(origin.z / CELL))
				if not crowns.has(key):
					crowns[key] = []
				crowns[key].append(entry)

	## The first collider on the line from `a` to `b` that is not glass, or {}.
	func ray(a: Vector3, b: Vector3) -> Dictionary:
		var query := PhysicsRayQueryParameters3D.create(a, b)
		query.exclude = exclude
		var hit := space.intersect_ray(query)
		var along := (b - a).normalized()
		# Through a pane: on from just inside its collider, its far side (facing away) not counted.
		for through in 4:
			if hit.is_empty() or not on_glass(hit["position"], along):
				return hit
			var on := PhysicsRayQueryParameters3D.create(hit["position"] + along * 0.005, b)
			on.exclude = exclude
			on.hit_back_faces = false
			hit = space.intersect_ray(on)
		return hit

	## Whether `point`, hit by a line going `along`, is on a pane's collider: the line meets the pane's own surface just
	## past it (the collider is a box a few centimetres either side of the pane).
	func on_glass(point: Vector3, along: Vector3) -> bool:
		for entry: Array in glass.get(Vector2i(floori(point.x / CELL), floori(point.z / CELL)), []):
			var met = Geometry3D.ray_intersects_triangle(point - along * 0.02, along, entry[0], entry[1], entry[2])
			if met != null and (met as Vector3).distance_to(point) < GLASS_DEPTH:
				return true
		return false

	## How far past a hit the pane may lie (its collider's half thickness, slanted).
	const GLASS_DEPTH := 0.3

	## The triangles of every surface drawn with the glazing's material under `node`, by cell.
	func _gather_glass(node: Node) -> void:
		if node == null:
			return
		if node is MeshInstance3D and (node as MeshInstance3D).mesh != null:
			var instance := node as MeshInstance3D
			for surface in instance.mesh.get_surface_count():
				var material := instance.get_active_material(surface)
				if material == null or material.resource_name != "nordic_glass":
					continue
				var arrays := instance.mesh.surface_get_arrays(surface)
				var vertices: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
				var indices: PackedInt32Array = arrays[Mesh.ARRAY_INDEX] if arrays[Mesh.ARRAY_INDEX] != null else PackedInt32Array()
				var count := indices.size() if not indices.is_empty() else vertices.size()
				var to_world := instance.global_transform
				for k in range(0, count - 2, 3):
					var tri := []
					for corner in 3:
						tri.append(to_world * vertices[indices[k + corner] if not indices.is_empty() else k + corner])
					var low: Vector3 = (tri[0] as Vector3).min(tri[1]).min(tri[2])
					var high: Vector3 = (tri[0] as Vector3).max(tri[1]).max(tri[2])
					for cx in range(floori((low.x - GLASS_DEPTH) / CELL), floori((high.x + GLASS_DEPTH) / CELL) + 1):
						for cz in range(floori((low.z - GLASS_DEPTH) / CELL), floori((high.z + GLASS_DEPTH) / CELL) + 1):
							var key := Vector2i(cx, cz)
							if not glass.has(key):
								glass[key] = []
							glass[key].append(tri)
		for child in node.get_children():
			_gather_glass(child)

	## Whether the camera at `eye` sees the body standing at `feet`: its head or its chest in a clear line, and not
	## standing in the body itself.
	func sees(eye: Vector3, feet: Vector3) -> bool:
		if Vector2(eye.x - feet.x, eye.z - feet.z).length() < 1.0 and eye.y - feet.y < 2.6:
			return false
		for height: float in [1.6, 1.05]:
			var target := feet + Vector3(0, height, 0)
			if ray(eye, target).is_empty() and not through_crown(eye, target):
				return true
		return false

	## Whether the line from `a` to `b` passes through a tree's crown.
	func through_crown(a: Vector3, b: Vector3) -> bool:
		var low := Vector2i(floori((minf(a.x, b.x) - 5.0) / CELL), floori((minf(a.z, b.z) - 5.0) / CELL))
		var high := Vector2i(floori((maxf(a.x, b.x) + 5.0) / CELL), floori((maxf(a.z, b.z) + 5.0) / CELL))
		var a2 := Vector2(a.x, a.z)
		var d2 := Vector2(b.x - a.x, b.z - a.z)
		var length_sq := maxf(d2.length_squared(), 0.0001)
		for cx in range(low.x, high.x + 1):
			for cz in range(low.y, high.y + 1):
				for entry: Array in crowns.get(Vector2i(cx, cz), []):
					var centre := Vector2(entry[0], entry[1])
					var radius: float = entry[2]
					# The line's nearest point to the trunk's axis, in plan; the height of the line there.
					var t := clampf((centre - a2).dot(d2) / length_sq, 0.0, 1.0)
					if (a2 + d2 * t - centre).length() > radius:
						continue
					var y := lerpf(a.y, b.y, t)
					if y > entry[3] and y < entry[4]:
						return true
		return false
