extends RefCounted
## Bake-time: where the boardwalks turn or meet (boardwalks.gd), a joint of decking laid to the turn instead of a square
## landing with its corners standing proud of the ways, so the docks and boardwalks never meet at sharp corners. Where
## two legs meet, the deck curves round between them at its
## full width, its boards fanning across the curve (a boardwalk turning as the ones in Nordic parks do); where three
## or more meet (the junction islet, the hall's junction) a hub, its inside corners filleted and its outside corners
## rounded, its boards square to the way in. Under it, as under W2's pieces: a slim fascia under the boards' ends
## round its edge, and set well back in the deck's shadow a rim stringer, joists and posts down to the rock or the sea
## floor (the edge reads as the boards and a fascia, about 9 cm, not a deep frame). Levelled at the node's height, so
## every leg meets it flush.
##
##   Joints.reach(legs)            how far along each leg the joint runs (the leg's segments start there)
##   Joints.outline(centre, legs)  its outline on the ground (x, z), counter-clockwise seen from above
##   Joints.build(...)             its boards, fascia, joists and posts into the route's surfaces, and its colliders
const Terrain = preload("res://scripts/nordic/terrain.gd")
const Mesher = preload("res://scripts/nordic/mesher.gd")
const Footings = preload("res://scripts/nordic/footings.gd")

## Half the deck's width (Layout.DECK_WIDTH / 2).
const HALF := 1.3
## The least reach along each leg (W2's landing was 4.4 m square: its half).
const LEAST := 2.2
## The inside of a turn is a curve of about this radius (less where the legs meet at a sharp angle, so the joint stays
## short); the outside follows it at the deck's width.
const FILLET := 1.6
## How far along a leg a joint may reach for its curve.
const LONGEST := 3.4
## Boards: as W2's (0.14 m wide, 3 cm thick, gaps of 8 mm), across the way.
const BOARD := 0.14
const PITCH := 0.148
const BOARD_DEPTH := 0.03
## The frame under the boards (a rim stringer and joists): as deep as W2's stringers, set back SET_BACK from the
## deck's edge (tools/blender/nordic_paths.py's SET_BACK), so it stays in the deck's shadow.
const FRAME_DEPTH := 0.2
const SET_BACK := 0.32
const JOIST := 0.07
## The fascia under the boards' ends: a slim board FASCIA_DEPTH deep, FASCIA thick, FASCIA_IN in from their ends.
const FASCIA := 0.022
const FASCIA_DEPTH := 0.06
const FASCIA_IN := 0.01
## Posts, as W2's: 12 cm square, at most this far apart round the edge, under the rim stringer.
const POST := 0.12
const POST_SPACING := 2.1
const POST_IN := SET_BACK - POST * 0.5
## How many straight pieces an arc is drawn with per radian.
const ARC_STEPS := 7.0
## The deck material's photograph: one UV unit is 1.5 m, five planks across a tile (assets/nordic/materials).
const DECK_TILE := 1.5
const PLANKS := 5

## The legs' directions at a node (unit vectors on the ground, x and z), sorted counter-clockwise by angle.
static func sorted(legs: Array) -> Array:
	var result := legs.duplicate()
	result.sort_custom(func(a: Vector2, b: Vector2) -> bool: return a.angle() < b.angle())
	return result

## The fillet radius and how far along the legs it reaches for the inside corner between two legs `angle` radians
## apart (counter-clockwise), or [0, 0] where the corner opens outward (more than a half turn).
static func _fillet(angle: float) -> Array:
	if angle >= PI - 0.02:
		return [0.0, 0.0]
	var half := angle * 0.5
	var radius := clampf((LONGEST - 0.25) * tan(half) - HALF, 0.25, FILLET)
	var along := (HALF + radius) / tan(half)
	return [radius, along]

## How far along each leg the joint reaches.
static func reach(legs: Array) -> float:
	var ordered := sorted(legs)
	var result := LEAST
	for i in ordered.size():
		var a: Vector2 = ordered[i]
		var b: Vector2 = ordered[(i + 1) % ordered.size()]
		var angle := fposmod(b.angle() - a.angle(), TAU)
		if ordered.size() == 1:
			break
		result = maxf(result, float(_fillet(angle)[1]) + 0.3)
	return result

## The joint's outline on the ground (x, z), counter-clockwise seen from above, each point with its kind: [Vector2,
## "end" (a leg's far end, where a segment meets it) | "edge" | "arc"].
static func outline(centre: Vector2, legs: Array) -> Array:
	var ordered := sorted(legs)
	var length := reach(legs)
	var points := []
	var count := ordered.size()
	for i in count:
		var d: Vector2 = ordered[i]
		var n := Vector2(-d.y, d.x)
		var next: Vector2 = ordered[(i + 1) % count]
		var m := Vector2(-next.y, next.x)
		var angle := fposmod(next.angle() - d.angle(), TAU)
		if count == 1:
			angle = TAU
		# This leg's far end, from its right corner to its left.
		points.append([centre + d * length - n * HALF, "end"])
		points.append([centre + d * length + n * HALF, "end"])
		if angle < PI - 0.02:
			# An inside corner: a fillet tangent to this leg's left edge and the next leg's right edge.
			var fillet := _fillet(angle)
			var radius: float = fillet[0]
			var bisector := Vector2.from_angle(d.angle() + angle * 0.5)
			var c := centre + bisector * (HALF + radius) / sin(angle * 0.5)
			var from := (-n).angle()
			var to := m.angle()
			var sweep := wrapf(to - from, -PI, PI)
			var steps := maxi(2, ceili(absf(sweep) * ARC_STEPS))
			for k in steps + 1:
				points.append([c + Vector2.from_angle(from + sweep * k / steps) * radius, "arc"])
		elif angle > PI + 0.02:
			# An outside corner: round, about the node, unless the pair is a turn of two legs, whose outside follows its
			# inside's curve at the deck's width (the other side of the same turn).
			if count == 2:
				var inside := TAU - angle
				var fillet := _fillet(inside)
				var radius: float = fillet[0] + 2.0 * HALF
				var bisector := Vector2.from_angle(d.angle() - inside * 0.5)
				var c := centre + bisector * (HALF + float(fillet[0])) / sin(inside * 0.5)
				# The arc about c from the point on this leg's left edge to the next leg's right edge, the short way.
				var a0 := (centre + n * HALF + d * float(fillet[1]) - c).angle()
				var a1 := (centre - m * HALF + next * float(fillet[1]) - c).angle()
				var sweep := wrapf(a1 - a0, -PI, PI)
				var steps := maxi(2, ceili(absf(sweep) * ARC_STEPS * 1.5))
				for k in steps + 1:
					points.append([c + Vector2.from_angle(a0 + sweep * k / steps) * radius, "arc"])
			else:
				var a0 := n.angle()
				var sweep := wrapf((-m).angle() - a0, 0.0, TAU)
				var steps := maxi(2, ceili(sweep * ARC_STEPS))
				for k in steps + 1:
					points.append([centre + Vector2.from_angle(a0 + sweep * k / steps) * HALF, "arc"])
		else:
			points.append([centre + n * HALF, "edge"])
	# Drop points that repeat.
	var result := []
	for p: Array in points:
		if result.is_empty() or (result[-1][0] as Vector2).distance_to(p[0]) > 0.005:
			result.append(p)
	if result.size() > 1 and (result[0][0] as Vector2).distance_to(result[-1][0]) < 0.005:
		result.pop_back()
	return result

static func _polygon(points: Array) -> PackedVector2Array:
	var result := PackedVector2Array()
	for p: Array in points:
		result.append(p[0])
	return result

## Builds the joint at `centre` (its deck's top at centre.y) into `deck` (boards and fascia: the deck material) and
## `posts` (the frame and posts: the black timber), with colliders under `group` (convex pieces, chamfered `chamfer` m).
static func build(group: Node3D, label: String, centre: Vector3, legs: Array, deck: SurfaceTool, posts: SurfaceTool, chamfer: float) -> void:
	var flat := Vector2(centre.x, centre.z)
	var points := outline(flat, legs)
	var polygon := _polygon(points)
	var y := centre.y
	var ordered := sorted(legs)
	if ordered.size() == 2:
		_fan_boards(deck, flat, ordered, y)
	else:
		_parallel_boards(deck, polygon, ordered[0], y)
	_fascia(deck, points, y, BOARD_DEPTH, FASCIA_DEPTH, FASCIA_IN, FASCIA)
	# The frame, in the shadow: a rim stringer round the outline set back SET_BACK, and joists inside it.
	var frame := _inset_points(points, SET_BACK - JOIST * 0.5)
	if not frame.is_empty():
		_fascia(posts, frame, y, BOARD_DEPTH, FRAME_DEPTH, 0.0, JOIST)
		_joists(posts, _polygon(frame), ordered[0], y)
	_posts(posts, points, flat, y)
	var index := 0
	for piece: PackedVector2Array in Geometry2D.decompose_polygon_in_convex(polygon):
		var top := PackedVector3Array()
		for p in piece:
			top.append(Vector3(p.x, y, p.y))
		Mesher.slab_collider(group, "%s_%d" % [label, index], top, 0.45, chamfer)
		index += 1

## A board: the polygon `shape` (x, z) at the deck's top, BOARD_DEPTH thick, its photographed plank `plank` along
## `grain` (the board's long way).
static func _board(st: SurfaceTool, shape: PackedVector2Array, y: float, grain: Vector2, plank: int, offset: float) -> void:
	if shape.size() < 3:
		return
	var across := Vector2(-grain.y, grain.x)
	# Its plank's band across the photograph, and along it the board's length at the photograph's scale.
	var low := INF
	var high := -INF
	for p in shape:
		low = minf(low, p.dot(across))
		high = maxf(high, p.dot(across))
	var uv := func(p: Vector2) -> Vector2:
		var u := (0.02 + 0.2 * plank) + 0.16 * clampf((p.dot(across) - low) / maxf(high - low, 0.001), 0.0, 1.0)
		return Vector2(u, p.dot(grain) / DECK_TILE + offset)
	var triangles := Geometry2D.triangulate_polygon(shape)
	for t in range(0, triangles.size(), 3):
		var a := shape[triangles[t]]
		var b := shape[triangles[t + 1]]
		var c := shape[triangles[t + 2]]
		# Clockwise seen from above is Godot's front face for an upward face.
		if (b - a).cross(c - a) < 0.0:
			var swap := b
			b = c
			c = swap
		for p: Vector2 in [a, b, c]:
			st.set_normal(Vector3.UP)
			st.set_uv(uv.call(p))
			st.add_vertex(Vector3(p.x, y, p.y))
	# Its edges.
	var turn := 1.0 if _area(shape) > 0.0 else -1.0
	for k in shape.size():
		var p := shape[k]
		var q := shape[(k + 1) % shape.size()]
		var edge := q - p
		if edge.length() < 0.002:
			continue
		var out := Vector2(edge.y, -edge.x).normalized() * turn
		var normal := Vector3(out.x, 0.0, out.y)
		var span := edge.length()
		Mesher.quad(st, Vector3(p.x, y - BOARD_DEPTH, p.y), Vector3(q.x, y - BOARD_DEPTH, q.y), Vector3(q.x, y, q.y), Vector3(p.x, y, p.y),
			normal, Vector2(0.02 + 0.2 * plank, 0.0), Vector2(0.02 + 0.2 * plank + 0.02, 0.0),
			Vector2(0.02 + 0.2 * plank + 0.02, span / DECK_TILE), Vector2(0.02 + 0.2 * plank, span / DECK_TILE))

## Signed area: positive when counter-clockwise in (x, z) as Vector2 (x right, y = z down the page).
static func _area(shape: PackedVector2Array) -> float:
	var total := 0.0
	for k in shape.size():
		total += shape[k].cross(shape[(k + 1) % shape.size()])
	return total * 0.5

static func _hash(k: int) -> int:
	return int(fposmod(sin(k * 12.9898) * 43758.5453, 1.0) * 997.0)

## Boards for a turn of two legs: across each leg's straight part, then fanned round the curve.
static func _fan_boards(st: SurfaceTool, centre: Vector2, legs: Array, y: float) -> void:
	var length := reach(legs)
	var a: Vector2 = legs[0]
	var b: Vector2 = legs[1]
	var angle := fposmod(b.angle() - a.angle(), TAU)
	# The inside of the turn is between a and b counter-clockwise when that is under a half turn; else the other way.
	var first := a
	var second := b
	if angle > PI:
		first = b
		second = a
		angle = TAU - angle
	var fillet := _fillet(angle)
	var radius: float = fillet[0]
	var along: float = fillet[1]
	if angle >= PI - 0.02:
		# Straight on: boards square to the way the whole length.
		_straight(st, centre, first, -length, length, y, 0)
		return
	var serial := 0
	serial = _straight(st, centre, first, along, length, y, serial)
	serial = _straight(st, centre, second, along, length, y, serial)
	# The curve: about c, from first's left edge round to second's right edge (inside radius `radius`, outside
	# radius + the deck's width), boards radial.
	var bisector := Vector2.from_angle(first.angle() + angle * 0.5)
	var c := centre + bisector * (HALF + radius) / sin(angle * 0.5)
	var n1 := Vector2(-first.y, first.x)
	var a0 := (-n1).angle()
	var m2 := Vector2(-second.y, second.x)
	var a1 := m2.angle()
	var sweep := wrapf(a1 - a0, -PI, PI)
	var middle := radius + HALF
	var count := maxi(1, roundi(absf(sweep) * middle / PITCH))
	var step := sweep / count
	var gap := (PITCH - BOARD) / middle * signf(sweep)
	for k in count:
		var f0 := a0 + step * k + gap * 0.5
		var f1 := a0 + step * (k + 1) - gap * 0.5
		var inner0 := c + Vector2.from_angle(f0) * radius
		var inner1 := c + Vector2.from_angle(f1) * radius
		var outer0 := c + Vector2.from_angle(f0) * (radius + 2.0 * HALF)
		var outer1 := c + Vector2.from_angle(f1) * (radius + 2.0 * HALF)
		var grain := (outer0 - inner0).normalized()
		_board(st, PackedVector2Array([inner0, inner1, outer1, outer0]), y, grain, _hash(serial) % PLANKS, float(_hash(serial + 7)) / 997.0)
		serial += 1

## Boards across a leg from `from` to `to` metres along it from the joint's centre; returns the next board's serial.
static func _straight(st: SurfaceTool, centre: Vector2, d: Vector2, from: float, to: float, y: float, serial: int) -> int:
	var n := Vector2(-d.y, d.x)
	# As many boards as fit at about PITCH, the pitch stretched to fill the stretch exactly, so the boards run on
	# without a gap into the curve (or the hub) at one end and the next segment at the other.
	var count := maxi(0, roundi((to - from) / PITCH))
	if count == 0:
		return serial
	var pitch := (to - from) / count
	var board := pitch - (PITCH - BOARD)
	# From the far end in, so the boards meet the next segment's at its end.
	for k in count:
		var t1 := to - k * pitch
		var t0 := t1 - board
		_board(st, PackedVector2Array([centre + d * t0 - n * HALF, centre + d * t1 - n * HALF, centre + d * t1 + n * HALF,
			centre + d * t0 + n * HALF]), y, n, _hash(serial) % PLANKS, float(_hash(serial + 7)) / 997.0)
		serial += 1
	return serial

## Boards for a hub: square to its first leg, each clipped to the outline.
static func _parallel_boards(st: SurfaceTool, polygon: PackedVector2Array, d: Vector2, y: float) -> void:
	var n := Vector2(-d.y, d.x)
	var low := INF
	var high := -INF
	var wide := 0.0
	for p in polygon:
		low = minf(low, p.dot(d))
		high = maxf(high, p.dot(d))
		wide = maxf(wide, absf(p.dot(n)))
	var serial := 0
	var t := high
	while t - BOARD > low - 0.001:
		var strip := PackedVector2Array([d * (t - BOARD) - n * (wide + 50.0), d * t - n * (wide + 50.0), d * t + n * (wide + 50.0), d * (t - BOARD) + n * (wide + 50.0)])
		# Centred on the outline's own middle line across.
		for piece: PackedVector2Array in Geometry2D.intersect_polygons(strip, polygon):
			_board(st, piece, y, n, _hash(serial) % PLANKS, float(_hash(serial + 7)) / 997.0)
		serial += 1
		t -= PITCH

## A band round the outline `points` (each [Vector2, kind]), `depth` deep from `below` under the deck's top, `thick`
## thick, set `inset` in from the outline, except across the legs' ends (where the segments' own frames meet it): the
## slim fascia under the boards' ends, and (on an outline set back) the rim stringer.
static func _fascia(st: SurfaceTool, points: Array, y: float, below: float, depth: float, inset: float, thick: float) -> void:
	var count := points.size()
	var polygon := _polygon(points)
	var turn := 1.0 if _area(polygon) > 0.0 else -1.0
	var top := y - below
	var bottom := y - below - depth
	var run := 0.0
	for k in count:
		var p: Vector2 = points[k][0]
		var q: Vector2 = points[(k + 1) % count][0]
		if points[k][1] == "end" and points[(k + 1) % count][1] == "end" and _same_leg(p, q, inset):
			continue
		var edge := q - p
		var span := edge.length()
		if span < 0.002:
			continue
		var out := Vector2(edge.y, -edge.x).normalized() * turn
		p -= out * inset
		q -= out * inset
		var inward := -out * thick
		var normal := Vector3(out.x, 0.0, out.y)
		var u0 := run / 1.6
		var u1 := (run + span) / 1.6
		run += span
		# Outer face, bottom, inner face.
		Mesher.quad(st, Vector3(p.x, bottom, p.y), Vector3(q.x, bottom, q.y), Vector3(q.x, top, q.y), Vector3(p.x, top, p.y), normal,
			Vector2(u0, 0.0), Vector2(u1, 0.0), Vector2(u1, 0.13), Vector2(u0, 0.13))
		var pi := p + inward
		var qi := q + inward
		Mesher.quad(st, Vector3(p.x, bottom, p.y), Vector3(q.x, bottom, q.y), Vector3(qi.x, bottom, qi.y), Vector3(pi.x, bottom, pi.y),
			Vector3.DOWN, Vector2(u0, 0.0), Vector2(u1, 0.0), Vector2(u1, 0.03), Vector2(u0, 0.03))
		Mesher.quad(st, Vector3(pi.x, bottom, pi.y), Vector3(qi.x, bottom, qi.y), Vector3(qi.x, top, qi.y), Vector3(pi.x, top, pi.y), -normal,
			Vector2(u0, 0.0), Vector2(u1, 0.0), Vector2(u1, 0.13), Vector2(u0, 0.13))

## Whether two outline points are a leg's two far corners (a deck's width apart, less twice `inset` on an outline set
## back that far).
static func _same_leg(p: Vector2, q: Vector2, inset := 0.0) -> bool:
	return absf(p.distance_to(q) - 2.0 * (HALF - inset)) < 0.01

## The outline `points` set back `by` metres all round (each [Vector2, kind]): a leg's far ends keep their place along
## the leg (moved in across it only), so the frame meets the segment's stringers. Empty if nothing is left.
static func _inset_points(points: Array, by: float) -> Array:
	var polygon := _polygon(points)
	var turn := 1.0 if _area(polygon) > 0.0 else -1.0
	var count := points.size()
	var result := []
	for k in count:
		var p: Vector2 = points[k][0]
		var prev: Vector2 = points[(k - 1 + count) % count][0]
		var next: Vector2 = points[(k + 1) % count][0]
		var kind: String = points[k][1]
		# The inward normals of the edges either side; across a leg's end the edge is not set back.
		var n_in := -Vector2((p - prev).y, -(p - prev).x).normalized() * turn
		var n_out := -Vector2((next - p).y, -(next - p).x).normalized() * turn
		var end_before: bool = points[(k - 1 + count) % count][1] == "end" and kind == "end" and _same_leg(prev, p)
		var end_after: bool = kind == "end" and points[(k + 1) % count][1] == "end" and _same_leg(p, next)
		var moved: Vector2
		if end_before:
			moved = p + n_out * by
		elif end_after:
			moved = p + n_in * by
		else:
			var bisector := n_in + n_out
			var cosine := maxf(n_in.dot(bisector.normalized()), 0.35) if bisector.length() > 0.001 else 1.0
			moved = p + (bisector.normalized() if bisector.length() > 0.001 else n_in) * by / cosine
		result.append([moved, kind])
	var inner := _polygon(result)
	if inner.size() < 3 or _area(inner) * _area(polygon) <= 0.0:
		return []
	return result

## Joists under the boards: parallel to the first leg, every 0.6 m across, clipped to the outline.
static func _joists(st: SurfaceTool, polygon: PackedVector2Array, d: Vector2, y: float) -> void:
	var n := Vector2(-d.y, d.x)
	var reach := 0.0
	var low := INF
	var high := -INF
	for p in polygon:
		reach = maxf(reach, absf(p.dot(n)))
		low = minf(low, p.dot(d))
		high = maxf(high, p.dot(d))
	var offset := -reach - 0.3
	while offset < reach + 0.3:
		var line := PackedVector2Array([d * (low - 1.0) + n * offset, d * (high + 1.0) + n * offset])
		for piece: PackedVector2Array in Geometry2D.intersect_polyline_with_polygon(line, polygon):
			if piece.size() < 2:
				continue
			var a := piece[0]
			var b := piece[piece.size() - 1]
			var middle := (a + b) * 0.5
			var length := a.distance_to(b) - 0.1
			if length < 0.2:
				continue
			var basis := Basis.looking_at(Vector3(d.x, 0.0, d.y), Vector3.UP)
			Mesher.box(st, Transform3D(basis, Vector3(middle.x, y - BOARD_DEPTH - FRAME_DEPTH * 0.5, middle.y)),
				Vector3(JOIST, FRAME_DEPTH, length), 1.0 / DECK_TILE)
		offset += 0.6

## Posts round the edge, set in, at most POST_SPACING apart (none at the legs' ends: the segments carry those), and
## one at the middle; each down to the rock or the sea floor and a little into it.
static func _posts(st: SurfaceTool, points: Array, centre: Vector2, y: float) -> void:
	var polygon := _polygon(points)
	var spots: Array[Vector2] = []
	# A pair at each leg's end, where the leg's segments meet it.
	for k in points.size():
		var p: Array = points[k]
		var q: Array = points[(k + 1) % points.size()]
		if p[1] == "end" and q[1] == "end" and _same_leg(p[0], q[0]):
			spots.append((p[0] as Vector2).lerp(q[0], SET_BACK / (2.0 * HALF)))
			spots.append((q[0] as Vector2).lerp(p[0], SET_BACK / (2.0 * HALF)))
	var ends := spots.size()
	var count := points.size()
	var perimeter := 0.0
	for k in count:
		perimeter += (points[k][0] as Vector2).distance_to(points[(k + 1) % count][0])
	var every := perimeter / maxf(1.0, ceilf(perimeter / POST_SPACING))
	var travelled := 0.0
	var next := every * 0.5
	for k in count:
		var p: Vector2 = points[k][0]
		var q: Vector2 = points[(k + 1) % count][0]
		var span := p.distance_to(q)
		while next <= travelled + span:
			var at := p.lerp(q, (next - travelled) / maxf(span, 0.001))
			var crowded := false
			for e in ends:
				crowded = crowded or spots[e].distance_to(at) < 0.9
			if not crowded:
				spots.append(at)
			next += every
		travelled += span
	if Geometry2D.is_point_in_polygon(centre, polygon):
		spots.append(centre)
	var top := y - BOARD_DEPTH - FRAME_DEPTH + 0.02
	for spot in spots:
		# Set in from the edge, toward the outline's middle.
		var inner := _inset(spot, polygon, POST_IN + POST * 0.5)
		var ground := Terrain.height_at(inner.x, inner.y)
		if top < ground:
			continue
		var foot := minf(ground - 0.3, top - 0.3)
		Mesher.block(st, Vector3(inner.x - POST * 0.5, foot, inner.y - POST * 0.5), Vector3(inner.x + POST * 0.5, top, inner.y + POST * 0.5), 1.0 / 1.6)
		Footings.mark(Vector3(inner.x, ground, inner.y), 0.3)

## `p` on the outline moved `by` metres inside it (along the inward normal of the nearest edge).
static func _inset(p: Vector2, polygon: PackedVector2Array, by: float) -> Vector2:
	var best := INF
	var normal := Vector2.ZERO
	var turn := 1.0 if _area(polygon) > 0.0 else -1.0
	for k in polygon.size():
		var a := polygon[k]
		var b := polygon[(k + 1) % polygon.size()]
		var closest := Geometry2D.get_closest_point_to_segment(p, a, b)
		var d := closest.distance_to(p)
		if d < best and a.distance_to(b) > 0.01:
			best = d
			var edge := b - a
			normal = -Vector2(edge.y, -edge.x).normalized() * turn
	var moved := p + normal * by
	return moved if Geometry2D.is_point_in_polygon(moved, polygon) else p
