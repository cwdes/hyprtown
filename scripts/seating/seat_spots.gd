extends RefCounted
## Where people sit on each piece of furniture (DECISIONS 102): the seat markers (scripts/seating/seat.gd) are made from
## this table and the furniture's own mesh, never placed by hand. Interiors and the outdoor props record each seat
## piece they place as [name, transform] (scripts/nordic/interiors/interior_mesh.gd `seats`, scripts/nordic/prop_batch.gd
## `seats`) in a node's "seats" metadata; scripts/seating/seating.gd turns those into markers when the world loads.
##
## Each spec is in the furniture's frame (a prop's: metres, Y up, its front facing -Z, the origin on the floor at the
## middle of its footprint):
##   kind     one of Seat.KINDS
##   x        where each sitter sits across it (a sofa has a spot per cushion, a bench one per sitter)
##   z        how far back the hips sit (in front of the back, which the hips bone is about 12 cm ahead of)
##   front    the seat's front edge (the knees go over it: a sitter whose thighs are too short for a deep seat sits
##            further forward, scripts/seating/sitter.gd)
##   top      a ray from this height straight down finds the seat's surface on the mesh (below the arms and pillows)
##   height   the surface, for a seat drawn by a room (no prop mesh to measure)
##   sink     how far a soft cushion gives under the sitter
##   recline  how far the sitter leans back (radians)
##   rests    the armrests' tops where the palms lie, [left, right] (the sitter's left is -X); none: the thighs
##   backed   false for a bench or a stool: sat on from any side
##   turns    a stool: sat on facing whichever way you came
##   ring     a stool's foot ring, its height
const Props = preload("res://scripts/nordic/props.gd")
const Seat = preload("res://scripts/seating/seat.gd")

const SPECS := {
	"sofa": {"kind": "sofa", "x": [-0.673, 0.0, 0.673], "z": 0.0, "front": -0.44, "top": 0.55, "sink": 0.05, "recline": 0.4},
	"sofa_dark": {"kind": "sofa", "x": [-0.64, 0.0, 0.64], "z": 0.0, "front": -0.44, "top": 0.55, "sink": 0.05, "recline": 0.4},
	"lounge_sofa": {"kind": "sofa", "x": [-0.47, 0.47], "z": 0.03, "front": -0.42, "top": 0.5, "sink": 0.04, "recline": 0.18},
	"armchair": {"kind": "upright", "x": [0.0], "z": 0.03, "front": -0.38, "top": 0.56, "sink": 0.05, "recline": 0.12,
		"rests": [Vector3(-0.33, 0.63, -0.24), Vector3(0.33, 0.63, -0.24)]},
	"lounge_chair": {"kind": "lounge", "x": [0.0], "z": 0.15, "front": -0.3, "top": 0.5, "sink": 0.015, "recline": 0.38,
		"rests": [Vector3(-0.34, 0.6, -0.07), Vector3(0.34, 0.6, -0.07)]},
	"deck_chair": {"kind": "lounge", "x": [0.0], "z": 0.08, "front": -0.34, "top": 0.5, "sink": 0.03, "recline": 0.26,
		"rests": [Vector3(-0.33, 0.6, -0.14), Vector3(0.33, 0.6, -0.14)]},
	"dining_chair": {"kind": "upright", "x": [0.0], "z": 0.07, "front": -0.22, "top": 0.6, "sink": 0.0, "recline": 0.02},
	"bar_stool": {"kind": "stool", "x": [0.0], "z": 0.0, "front": -0.17, "top": 0.8, "sink": 0.0, "backed": false, "turns": true, "ring": 0.24},
	"shop_stool": {"kind": "stool", "x": [0.0], "z": 0.0, "front": -0.16, "top": 0.8, "sink": 0.0, "backed": false, "turns": true, "ring": 0.2},
	"bench": {"kind": "bench", "x": [-0.55, 0.0, 0.55], "z": 0.02, "front": -0.2, "top": 0.6, "sink": 0.0, "backed": false},
	# Seats a room draws itself (no prop): the lodge's cushioned window seat, Genesis's reading chairs and map chair.
	"window_bench": {"kind": "bench", "x": [0.0], "z": 0.0, "front": -0.16, "height": 0.42, "sink": 0.02, "recline": 0.05},
	"reading_chair": {"kind": "upright", "x": [0.0], "z": 0.0, "front": -0.47, "height": 0.42, "sink": 0.03, "recline": 0.1,
		"rests": [Vector3(-0.31, 0.6, -0.21), Vector3(0.31, 0.6, -0.21)]},
	"walnut_chair": {"kind": "upright", "x": [0.0], "z": 0.0, "front": -0.27, "height": 0.49, "sink": 0.0, "recline": 0.02},
	# The home base's desk chair (tools/blender/props/home.py): a leather seat at 0.48 m, oak arms either side.
	"desk_chair": {"kind": "upright", "x": [0.0], "z": 0.04, "front": -0.25, "top": 0.6, "sink": 0.02, "recline": 0.08,
		"rests": [Vector3(-0.27, 0.645, -0.04), Vector3(0.27, 0.645, -0.04)]},
	# The council hall's (DECISIONS 191; tools/blender/props/council.py): the members' klismos, the owner's at the head of
	# the table (arms at 0.67 m), and the stone benches round the chamber and in the exedra the room draws itself.
	"council_chair": {"kind": "upright", "x": [0.0], "z": 0.02, "front": -0.24, "top": 0.62, "sink": 0.02, "recline": 0.06},
	"council_chair_owner": {"kind": "upright", "x": [0.0], "z": 0.03, "front": -0.25, "top": 0.62, "sink": 0.02, "recline": 0.08,
		"rests": [Vector3(-0.3, 0.67, -0.04), Vector3(0.3, 0.67, -0.04)]},
	"council_bench": {"kind": "bench", "x": [0.0], "z": 0.0, "front": -0.2, "height": 0.42, "sink": 0.0, "backed": false},
	# The studies' seats (DECISIONS 195; tools/blender/props/eras.py): the kline, reclined on as a lounge chair, its
	# back the bolster end (+X), so the sitter faces -Z with the fulcrum at its right; the bentwood café chair; Grant's
	# camp chair and tripod stool; Rockefeller's swivel chair, which turns.
	"kline": {"kind": "lounge", "x": [0.25], "z": 0.02, "front": -0.4, "top": 0.75, "sink": 0.03, "recline": 0.3, "backed": false},
	"cafe_chair": {"kind": "upright", "x": [0.0], "z": 0.02, "front": -0.2, "top": 0.6, "sink": 0.0, "recline": 0.05},
	"camp_chair": {"kind": "upright", "x": [0.0], "z": 0.0, "front": -0.22, "top": 0.6, "sink": 0.02, "recline": 0.12},
	"camp_stool": {"kind": "stool", "x": [0.0], "z": 0.0, "front": -0.16, "top": 0.6, "sink": 0.0, "backed": false, "turns": true},
	"swivel_chair": {"kind": "upright", "x": [0.0], "z": 0.02, "front": -0.23, "top": 0.65, "sink": 0.0, "recline": 0.06, "turns": true},
	# The club round the studies (DECISIONS 195, round three): the deep leather club chair, sunk into, arms at 0.6 m.
	"club_chair": {"kind": "upright", "x": [0.0], "z": 0.06, "front": -0.36, "top": 0.62, "sink": 0.06, "recline": 0.16,
		"rests": [Vector3(-0.36, 0.6, -0.12), Vector3(0.36, 0.6, -0.12)]},
}

## Measured seat surfaces, by "prop|x|z", and backrests, by "prop|x|z|height".
static var _surfaces := {}
static var _backs := {}
## A backrest is measured this high over the seat (metres): where the small of the back and the shoulder blades lean.
const BACK_LOW := 0.14
const BACK_HIGH := 0.3

static func has(furniture: String) -> bool:
	return SPECS.has(furniture)

## The spots on one piece of furniture placed at `xform`, each {kind, transform (the hips' point on the surface, facing
## the furniture's -Z), height, ...} in the frame `xform` is in. Empty for furniture nobody sits on, or a prop whose
## surface can't be found.
static func spots(furniture: String, xform: Transform3D) -> Array[Dictionary]:
	var found: Array[Dictionary] = []
	if not SPECS.has(furniture):
		return found
	var spec: Dictionary = SPECS[furniture]
	var level := Basis(Vector3.UP, xform.basis.get_euler().y)
	for x: float in spec["x"]:
		var z: float = spec["z"]
		var height: float
		if spec.has("height"):
			height = float(spec["height"])
		else:
			height = surface(furniture, x, z, float(spec["top"]))
			if is_nan(height):
				push_warning("No seat surface on %s at (%.2f, %.2f)." % [furniture, x, z])
				continue
		height -= float(spec.get("sink", 0.0))
		var local := Vector3(x, height, z)
		var rests: Array = []
		for rest: Vector3 in spec.get("rests", []):
			rests.append(rest - local)
		# The backrest, where it is the prop's own: how far behind the spot it is at BACK_LOW and how far it leans back.
		var back := Vector2(NAN, NAN)
		if bool(spec.get("backed", true)) and not spec.has("height"):
			back = backrest(furniture, x, z, height + float(spec.get("sink", 0.0)))
		found.append({
			"furniture": furniture, "kind": spec["kind"], "height": height, "recline": float(spec.get("recline", 0.0)),
			"backed": bool(spec.get("backed", true)), "turns": bool(spec.get("turns", false)), "rests": rests,
			"ring": float(spec.get("ring", 0.0)), "depth": z - float(spec.get("front", z - 0.4)), "back": back,
			"transform": Transform3D(level, xform * local),
		})
	return found

## The highest surface of a prop's mesh under (x, z), below `top` (metres over its floor), or NAN where there is none.
static func surface(prop: String, x: float, z: float, top: float) -> float:
	var key := "%s|%.3f|%.3f" % [prop, x, z]
	if _surfaces.has(key):
		return _surfaces[key]
	var best := NAN
	var from := Vector3(x, top, z)
	for entry: Array in Props.parts(prop)["meshes"]:
		var mesh: Mesh = entry[0]
		var placed: Transform3D = entry[1]
		var faces := mesh.get_faces()
		for index in range(0, faces.size(), 3):
			var hit = Geometry3D.ray_intersects_triangle(from, Vector3.DOWN, placed * faces[index], placed * faces[index + 1], placed * faces[index + 2])
			if hit != null and (is_nan(best) or (hit as Vector3).y > best):
				best = (hit as Vector3).y
	_surfaces[key] = best
	return best

## A prop's backrest behind (x, z) over a seat surface at `seat` (metres over its floor): Vector2(how far behind (x, z)
## its front is at BACK_LOW over the seat, how far it leans back from upright in radians), found by casting rays
## backwards (+Z) at two heights; NANs where there is none, and a NAN lean where what is there does not lean back (a
## throw pillow propped in the corner: the sitter leans on it as far as the seat reclines).
static func backrest(prop: String, x: float, z: float, seat: float) -> Vector2:
	var key := "%s|%.3f|%.3f|%.3f" % [prop, x, z, seat]
	if _backs.has(key):
		return _backs[key]
	var found := Vector2(NAN, NAN)
	var low := _behind(prop, Vector3(x, seat + BACK_LOW, z - 0.1))
	var high := _behind(prop, Vector3(x, seat + BACK_HIGH, z - 0.1))
	if not is_nan(low):
		var lean := atan2(high - low, BACK_HIGH - BACK_LOW) if not is_nan(high) else NAN
		found = Vector2(low - z, lean if lean > -0.05 and lean < 0.7 else NAN)
	_backs[key] = found
	return found

## The nearest of a prop's faces straight behind `from` (+Z, within 0.9 m): its z, or NAN.
static func _behind(prop: String, from: Vector3) -> float:
	var best := NAN
	for entry: Array in Props.parts(prop)["meshes"]:
		var mesh: Mesh = entry[0]
		var placed: Transform3D = entry[1]
		var faces := mesh.get_faces()
		for index in range(0, faces.size(), 3):
			var hit = Geometry3D.ray_intersects_triangle(from, Vector3.BACK, placed * faces[index], placed * faces[index + 1], placed * faces[index + 2])
			if hit != null and (hit as Vector3).z - from.z < 0.9 and (is_nan(best) or (hit as Vector3).z < best):
				best = (hit as Vector3).z
	return best

## Seat markers under `parent` for its "seats" metadata: [[furniture, transform in parent's frame], ...]. Returns them.
static func furnish(parent: Node3D) -> Array[Node3D]:
	var made: Array[Node3D] = []
	for entry: Array in parent.get_meta("seats", []):
		for spot: Dictionary in spots(str(entry[0]), entry[1] as Transform3D):
			var seat: Node3D = Seat.new()
			seat.name = "Seat_%s_%d" % [spot["furniture"], parent.get_child_count()]
			seat.kind = spot["kind"]
			seat.furniture = spot["furniture"]
			seat.seat_height = spot["height"]
			seat.recline = spot["recline"]
			seat.backed = spot["backed"]
			seat.any_facing = spot["turns"]
			seat.rests = spot["rests"]
			seat.depth = spot["depth"]
			if spot["ring"] > 0.0:
				seat.set_meta("ring", spot["ring"])
			if not is_nan((spot["back"] as Vector2).x):
				seat.set_meta("back", spot["back"])
			seat.transform = spot["transform"]
			parent.add_child(seat)
			made.append(seat)
	return made
