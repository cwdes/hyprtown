extends RefCounted
## Bake-time: the stepped plinth round Builder's hall, so you walk in without jumping, from any side.
## The hall's floor is 0.70 m over the levelled rock round it (terrain.gd PADS) and W2's model reaches it only by the
## flight at its door; everywhere else the terrace's edge and the walls' foot were a 0.7 m wall. The plinth wraps the
## whole footprint in the hall's own board-formed concrete: a course at -0.53, a ledge 0.6 m wide at -0.35 (half the
## floor's height) and a course at -0.19 under the terrace's -0.03, every riser 0.16 to 0.18 m, as the door's steps.
## Laid in the hall's frame (assets/nordic/buildings/README.md: front -Z, floor at 0), beside `Model`:
##   Buildings/BuildersHall/Plinth           its concrete, into the rock
##   Buildings/BuildersHall/PlinthCollision  ramps along its nosings and its ledge
## The player's capsule (scripts/player.gd) has no step-up of its own and rides no more than ~9 cm before an edge is a
## wall, so the courses are walked on ramps no steeper than the door's steps (35 degrees: DECISIONS 63), hipped at the
## corners, with the ledge flat between them. The door's flight is W2's and is left as it is; the plinth stops at its
## sides, and its lowest course short of the boardwalk's end and the ask lamp beside it (buildings.gd _ask_lamp()).
const Terrain = preload("res://scripts/nordic/terrain.gd")
const Mesher = preload("res://scripts/nordic/mesher.gd")
const Footings = preload("res://scripts/nordic/footings.gd")

## The footprint the plinth wraps (tools/blender/nordic_builders_hall.py: the end and back walls' outer faces and the
## terrace's front edge; the back wall is 2 m deeper since DECISIONS 193).
const X0 := -15.0
const X1 := 15.0
const Z0 := -7.0
const Z1 := 7.3
const TERRACE := -0.03
## Each course: [from, to] out from the footprint, and its top.
const COURSES := [[0.0, 0.3, -0.19], [0.3, 0.9, -0.35], [0.9, 1.2, -0.53]]
const LEDGE := -0.35
const LEDGE_OUT := 0.9
## The ramps' rise per metre: the door's own flight (0.64 m over 0.9 m).
const SLOPE := 0.64 / 0.9
## Where the colliders end below (under the rock at -0.70).
const DEEP := -0.8
## The door's flight across the front (x), and where the lowest course and its ramp stop either side of it.
const STAIR := Vector2(11.0, 13.5)
const CLEAR := Vector2(10.4, 14.1)
## The concrete's photograph tiles every 1.8 m (assets/nordic/materials/materials.json).
const TILE := 1.8

static var _to_hall = null

## Whether the world point (x, z) lies on the plinth or within `room` metres of its outer edge (its courses are walked
## like a stair, round every corner): the heath keeps off it (flora.gd), as it keeps off the decks.
static func covers(x: float, z: float, room: float) -> bool:
	if _to_hall == null:
		var Layout: GDScript = load("res://scripts/nordic/layout.gd")
		_to_hall = [Layout.building_transform("builders_hall").affine_inverse()]
	var local: Vector3 = (_to_hall[0] as Transform3D) * Vector3(x, 0.0, z)
	var out: float = float(COURSES[-1][1]) + room
	return local.x > X0 - out and local.x < X1 + out and local.z > Z0 - out and local.z < Z1 + out

## Lays the plinth under `holder` (the hall's frame), in the concrete of `model` (W2's hall).
static func build(holder: Node3D, model: Node3D) -> void:
	var frame := holder.global_transform if holder.is_inside_tree() else holder.transform
	var st := Mesher.begin()
	for course: Array in COURSES:
		var gap := CLEAR if float(course[0]) >= LEDGE_OUT else STAIR
		for box: Array in _ring(float(course[0]), float(course[1]), float(course[2]), gap):
			Mesher.block(st, _sunk(box[0], box[1], frame), box[1], 1.0 / TILE)
	# The terrace stops 0.3 m short of the far end's wall line (the end wall starts behind it): filled to its level.
	var low := Vector3(X0, 0.0, Z0)
	var high := Vector3(-14.7, TERRACE, -5.06)
	Mesher.block(st, _sunk(low, high, frame), high, 1.0 / TILE)
	# Indexed, as the model's own surfaces are: the weathering decals (decals.gd) read every concrete surface's index.
	st.index()
	Mesher.instance(holder, "Plinth", Mesher.with_lods(Mesher.commit(st, _concrete(model))))
	_colliders(holder)
	# Its foot in the rock, for the ground's grime and moss round it.
	var out: float = COURSES[-1][1]
	var round_it := [Vector3(X0 - out, 0.0, Z0 - out), Vector3(X1 + out, 0.0, Z0 - out), Vector3(X1 + out, 0.0, Z1 + out),
		Vector3(X0 - out, 0.0, Z1 + out)]
	for k in 4:
		var a: Vector3 = round_it[k]
		var b: Vector3 = round_it[(k + 1) % 4]
		var steps := ceili(a.distance_to(b))
		for t in steps:
			Footings.mark(frame * a.lerp(b, (t + 0.5) / steps), 0.35)

## A course `from`..`to` out from the footprint, `top` high, as boxes that never overlap: the front and back run past
## the corners, the ends between them. The front leaves `gap` (x) open.
static func _ring(from: float, to: float, top: float, gap: Vector2) -> Array:
	var result := []
	for span: Vector2 in [Vector2(X0 - to, gap.x), Vector2(gap.y, X1 + to)]:
		result.append([Vector3(span.x, 0.0, Z0 - to), Vector3(span.y, top, Z0 - from)])
	result.append([Vector3(X0 - to, 0.0, Z1 + from), Vector3(X1 + to, top, Z1 + to)])
	result.append([Vector3(X1 + from, 0.0, Z0 - from), Vector3(X1 + to, top, Z1 + from)])
	result.append([Vector3(X0 - to, 0.0, Z0 - from), Vector3(X0 - from, top, Z1 + from)])
	return result

## `low` with its foot taken 0.3 m into the rock under the box `low`..`high` (at least to -1.0), wherever the ground
## falls away beyond the level pad.
static func _sunk(low: Vector3, high: Vector3, frame: Transform3D) -> Vector3:
	var ground := INF
	var nx := ceili(high.x - low.x) + 1
	var nz := ceili(high.z - low.z) + 1
	for i in nx + 1:
		for j in nz + 1:
			var p := frame * Vector3(lerpf(low.x, high.x, float(i) / nx), 0.0, lerpf(low.z, high.z, float(j) / nz))
			ground = minf(ground, Terrain.height_at(p.x, p.z) - frame.origin.y)
	return Vector3(low.x, minf(-1.0, ground - 0.3), low.z)

## The hall's own board-formed concrete (its photographed surface, as buildings.gd gave it), else the footings'.
static func _concrete(model: Node3D) -> Material:
	for mesh: MeshInstance3D in model.find_children("*", "MeshInstance3D", true, false):
		if mesh.mesh == null:
			continue
		for surface in mesh.mesh.get_surface_count():
			var material := mesh.get_surface_override_material(surface)
			if material == null:
				material = mesh.mesh.surface_get_material(surface)
			if material and material.resource_name == "nordic_concrete":
				return material
	return Footings.material()

## The walked surface: a hipped ramp from the terrace down to the ledge all round (on the door's flight it lies in the
## flight's own ramp), the ledge flat, and a hipped ramp from it down to the rock, open at the door's flight.
static func _colliders(holder: Node3D) -> void:
	var body := StaticBody3D.new()
	body.name = "PlinthCollision"
	holder.add_child(body)
	var upper := TERRACE - (LEDGE - 0.1)
	var spread := upper / SLOPE
	var points := PackedVector3Array()
	for corner: Vector2 in [Vector2(X0, Z0), Vector2(X1, Z0), Vector2(X1, Z1), Vector2(X0, Z1)]:
		points.append(Vector3(corner.x, TERRACE, corner.y))
		points.append(Vector3(corner.x + signf(corner.x) * spread, TERRACE - upper, corner.y + signf(corner.y) * spread))
	_hull(body, points)
	# The ledge: the front either side of the flight and the back past the corners, the ends between.
	var o := LEDGE_OUT
	for box: Array in [[Vector3(X0 - o, DEEP, Z0 - o), Vector3(STAIR.x, LEDGE, Z0)], [Vector3(STAIR.y, DEEP, Z0 - o), Vector3(X1 + o, LEDGE, Z0)],
			[Vector3(X0 - o, DEEP, Z1), Vector3(X1 + o, LEDGE, Z1 + o)], [Vector3(X1, DEEP, Z0), Vector3(X1 + o, LEDGE, Z1)],
			[Vector3(X0 - o, DEEP, Z0), Vector3(X0, LEDGE, Z1)]]:
		var shape := CollisionShape3D.new()
		var cube := BoxShape3D.new()
		cube.size = box[1] - box[0]
		shape.shape = cube
		shape.position = (box[0] + box[1]) * 0.5
		body.add_child(shape)
	# The ramps down from the ledge, mitred where two sides meet (a hip), square at the flight.
	var profile := [Vector2(o, LEDGE), Vector2(o + (LEDGE - DEEP) / SLOPE, DEEP), Vector2(o, DEEP)]
	for run: Array in [[0, X0, true, CLEAR.x, false], [0, CLEAR.y, false, X1, true], [1, X0, true, X1, true],
			[2, Z0, true, Z1, true], [3, Z0, true, Z1, true]]:
		var side: int = run[0]
		points = PackedVector3Array()
		for p: Vector2 in profile:
			points.append(_out(side, float(run[1]) - (p.x if run[2] else 0.0), p.x, p.y))
			points.append(_out(side, float(run[3]) + (p.x if run[4] else 0.0), p.x, p.y))
		_hull(body, points)

## A point `d` out from the footprint's `side` (0 front, 1 back, 2 the +X end, 3 the -X end), `u` along it, `y` high.
static func _out(side: int, u: float, d: float, y: float) -> Vector3:
	match side:
		0:
			return Vector3(u, y, Z0 - d)
		1:
			return Vector3(u, y, Z1 + d)
		2:
			return Vector3(X1 + d, y, u)
	return Vector3(X0 - d, y, u)

static func _hull(body: StaticBody3D, points: PackedVector3Array) -> void:
	var shape := CollisionShape3D.new()
	var hull := ConvexPolygonShape3D.new()
	hull.points = points
	shape.shape = hull
	body.add_child(shape)
