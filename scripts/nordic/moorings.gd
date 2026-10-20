extends Node3D
## The Mailman's boat at its mooring (docs/research/case_studies_life.md, action 4): it rides the swell where it lies
## alongside the jetty, heaving, pitching and rolling with the same swell the foam round every pile breathes with
## (scripts/nordic/wind.gd swell(): four samples under the hull, bow, stern and either side), heeled a little and
## nudged at its lines by the gusts the trees bend in, and its two mooring lines sag and come taut as it moves.
##
## The boat is grant architecture: it is there only while the Mailman's charter grants mail or GitHub
## (scripts/nordic/grants.gd), and it stands for that grant. So it never leaves its mooring here: it bobs in place (no
## more than a few centimetres and a few degrees), and nothing in its motion follows a record. Its lines are children of
## the boat's holder, so they come and go with it.
const Layout = preload("res://scripts/nordic/layout.gd")
const Wind = preload("res://scripts/nordic/wind.gd")

## The hull (boat.glb, tools/blender/nordic_waterside.py): 5 m long, its origin on the waterline, the bow toward -Z,
## about 1.6 m across; where the swell is sampled under it.
const HALF_LENGTH := 2.3
const HALF_BEAM := 0.75
## Where the lines are made fast on the boat (its local frame: the stem heads, a hand under the sheer) and on the jetty
## (the jetty's frame: the tops of its mooring piles, tools/blender/nordic_waterside.py jetty()).
const BOAT_CLEATS := [Vector3(0.0, 0.62, -2.35), Vector3(0.0, 0.58, 2.3)]
const JETTY_PILES := [Vector3(1.55, 0.86, -9.75), Vector3(1.55, 0.86, -5.0), Vector3(-1.55, 0.86, -9.75), Vector3(-1.55, 0.86, -5.0)]
## How a small boat answers: it lags the water (seconds to follow), and how far the gusts heel it and swing it on its
## lines (radians at a full gust).
const LAG := 0.55
const HEEL := 0.035
const SWING := 0.025
## The lines are this much longer than the gap they span at rest (so they hang in a shallow curve and come nearly taut
## as the boat drops or swings away), and drawn this thick.
const SLACK := 1.035
const ROPE_RADIUS := 0.014
const ROPE_SEGMENTS := 14
const ROPE_SIDES := 5
## Farther than this from the eye the boat holds still (it is a few pixels then).
const RIDE_RANGE := 260.0

var boat: Node3D
var jetty: Node3D
## What rides: the boat's model (or placeholder hull) and its wet band, each with its transform at rest (the saved
## world's nodes are moved, never re-parented, so the saved scene stays as it was).
var riders: Array = []
## The boat's motion now, in its holder's frame (applied to each rider over its rest).
var ride := Transform3D.IDENTITY
var lines: Array = []   # [{"mesh": ImmediateMesh, "boat": Vector3 (ride local), "pile": Vector3 (world), "length": float}]
## The motion now (metres and radians), eased.
var heave := 0.0
var pitch := 0.0
var roll := 0.0
var yaw := 0.0
var material: StandardMaterial3D

func _init() -> void:
	name = "Moorings"

## Finds the boat and the jetty under Environment/Grants (nothing to do where they aren't built).
func setup(environment: Node3D) -> void:
	var grants := environment.get_node_or_null("Grants")
	boat = grants.get_node_or_null("Boat") as Node3D if grants else null
	jetty = grants.get_node_or_null("Jetty") as Node3D if grants else null
	if boat == null:
		return
	for child in boat.get_children():
		if child is Node3D and String(child.name) in ["Model", "Hull", "Waterline"]:
			riders.append([child, (child as Node3D).transform])
	material = StandardMaterial3D.new()
	material.albedo_color = Color(0.17, 0.15, 0.12)
	material.roughness = 0.92
	if jetty == null:
		return
	var piles: Array[Vector3] = []
	for local: Vector3 in JETTY_PILES:
		piles.append(jetty.global_transform * local)
	var used: Array[Vector3] = []
	for cleat: Vector3 in BOAT_CLEATS:
		var on_boat := boat.global_transform * cleat
		var best := Vector3.INF
		for pile in piles:
			if used.has(pile):
				continue
			if best == Vector3.INF or pile.distance_to(on_boat) < best.distance_to(on_boat):
				best = pile
		used.append(best)
		var holder := MeshInstance3D.new()
		holder.name = "Line%d" % lines.size()
		holder.top_level = true
		holder.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		holder.material_override = material
		var mesh := ImmediateMesh.new()
		holder.mesh = mesh
		boat.add_child(holder)
		holder.global_transform = Transform3D.IDENTITY
		lines.append({"mesh": mesh, "boat": cleat, "pile": best, "length": on_boat.distance_to(best) * SLACK})
	_draw_lines()

func _process(delta: float) -> void:
	if boat == null or riders.is_empty() or not boat.is_visible_in_tree():
		return
	var camera := get_viewport().get_camera_3d()
	if camera and camera.global_position.distance_to(boat.global_position) > RIDE_RANGE:
		return
	var target := motion(Wind.time)
	var follow := 1.0 - exp(-delta / LAG)
	heave = lerpf(heave, target.x, follow)
	pitch = lerpf(pitch, target.y, follow)
	roll = lerpf(roll, target.z, follow)
	var gust := Wind.gust_now(Vector2(boat.global_position.x, boat.global_position.z))
	yaw = lerpf(yaw, (gust - 0.5) * SWING, 1.0 - exp(-delta / 2.5))
	ride = Transform3D(Basis.from_euler(Vector3(pitch, yaw, roll)), Vector3(0.0, heave, 0.0))
	for rider: Array in riders:
		(rider[0] as Node3D).transform = ride * (rider[1] as Transform3D)
	_draw_lines()

## Where the water puts the boat at clock `t`: Vector3(heave m, pitch rad, roll rad), before easing. From the water's
## height under the bow, the stern and either side, and a heel away from the wind in a gust.
func motion(t: float) -> Vector3:
	var frame := boat.global_transform
	var bow := _water(frame * Vector3(0.0, 0.0, -HALF_LENGTH), t)
	var stern := _water(frame * Vector3(0.0, 0.0, HALF_LENGTH), t)
	var port := _water(frame * Vector3(-HALF_BEAM, 0.0, 0.0), t)
	var starboard := _water(frame * Vector3(HALF_BEAM, 0.0, 0.0), t)
	var lift := (bow + stern + port + starboard) * 0.25
	# Bow up is a positive turn about +X (the bow is -Z); port (−X) up rolls it about −Z.
	var nose := atan2(bow - stern, HALF_LENGTH * 2.0)
	var list := atan2(starboard - port, HALF_BEAM * 2.0)
	var at := Vector2(frame.origin.x, frame.origin.z)
	var wind_side := (frame.basis.inverse() * Vector3(Wind.WIND.x, 0.0, Wind.WIND.y)).x
	list -= Wind.gust(at, t) * HEEL * signf(wind_side if wind_side != 0.0 else 1.0)
	return Vector3(lift, nose, list)

func _water(p: Vector3, t: float) -> float:
	return Wind.water_height(Vector2(p.x, p.z), t)

## Each line from its cleat on the boat (as it rides now) to its pile: a shallow parabola sagging by how much longer the
## line is than the gap (taut, straight, when the gap is its length), drawn as a thin tube.
func _draw_lines() -> void:
	for line: Dictionary in lines:
		var a: Vector3 = boat.global_transform * ride * (line["boat"] as Vector3)
		var b: Vector3 = line["pile"]
		var span := a.distance_to(b)
		var length: float = line["length"]
		var sag := sqrt(maxf(3.0 * span * (length - span) / 8.0, 0.0))
		line["sag"] = sag
		var mesh: ImmediateMesh = line["mesh"]
		mesh.clear_surfaces()
		mesh.surface_begin(Mesh.PRIMITIVE_TRIANGLES)
		var points: Array[Vector3] = []
		for k in ROPE_SEGMENTS + 1:
			var u := float(k) / ROPE_SEGMENTS
			points.append(a.lerp(b, u) + Vector3.DOWN * sag * 4.0 * u * (1.0 - u))
		var rings: Array = []
		for k in points.size():
			var along := (points[mini(k + 1, points.size() - 1)] - points[maxi(k - 1, 0)]).normalized()
			var side := along.cross(Vector3.UP).normalized()
			if side.length() < 0.5:
				side = Vector3.RIGHT
			var up := side.cross(along).normalized()
			var ring: Array[Vector3] = []
			for s in ROPE_SIDES:
				var angle := TAU * s / ROPE_SIDES
				ring.append(points[k] + (side * cos(angle) + up * sin(angle)) * ROPE_RADIUS)
			rings.append(ring)
		for k in points.size() - 1:
			for s in ROPE_SIDES:
				var s2 := (s + 1) % ROPE_SIDES
				var p0: Vector3 = rings[k][s]
				var p1: Vector3 = rings[k][s2]
				var p2: Vector3 = rings[k + 1][s2]
				var p3: Vector3 = rings[k + 1][s]
				var normal := ((p0 + p1) * 0.5 - points[k]).normalized()
				for v in [p0, p2, p1, p0, p3, p2]:
					mesh.surface_set_normal(normal)
					mesh.surface_add_vertex(v)
		mesh.surface_end()

## How the boat sits now, for tests: {"heave", "pitch", "roll", "yaw", "sags"}.
func state() -> Dictionary:
	var sags := []
	for line: Dictionary in lines:
		sags.append(line.get("sag", 0.0))
	return {"heave": heave, "pitch": pitch, "roll": roll, "yaw": yaw, "sags": sags}
