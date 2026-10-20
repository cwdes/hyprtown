extends Node3D
## Rare things in the water (docs/research/case_studies_life.md, action 14), so the sea is a place, not a surface:
##   - a fish ring now and then: a few ripples spreading from where a fish rose, somewhere over open water near you,
##     every half minute to a minute and a half (Ghost of Tsushima's 30-second rule, at our scale);
##   - very rarely, a harbour seal's head off the eastern skerries: it comes up, looks about for a quarter of a minute,
##     and slips under, leaving a ring.
## Life 2 (DECISIONS 114):
##   - now and then a fish jumps clear of the water near you, arcs and drops back with a splash and a ring;
##   - a small raft of eiders rides the swell in the lee of the eastern skerries, the drakes black and white, the ducks
##     brown, each diving now and then and coming up a little way off; come near and they paddle away from you;
##   - once in a long while a fishing boat crosses far out past the world's edge, its wake a pale V behind it and its
##     engine a faint drone.
## Nature: nothing here follows a record, and nothing here is ever where a person is (they are over open water only).
const Wind = preload("res://scripts/nordic/wind.gd")
const Ambience = preload("res://scripts/nordic/ambience.gd")
const RING_SHADER := preload("res://shaders/nordic_ring.gdshader")

## Seconds between fish rings, how far from you (m), and a ring's life and size.
const RING_EVERY := Vector2(25.0, 75.0)
const RING_FROM := Vector2(8.0, 45.0)
const RING_LIFE := 2.2
const RING_SIZE := 3.2
## Where the seal comes up (off the eastern skerries' lee), how often (s), how long it stays up, and how near you must
## be for it to bother (m).
const SEAL_SPOTS := [Vector3(31.5, 0.0, -3.0), Vector3(45.5, 0.0, 1.5), Vector3(41.5, 0.0, 33.5)]
const SEAL_EVERY := Vector2(240.0, 480.0)
const SEAL_STAYS := Vector2(10.0, 20.0)
const SEAL_NEAR := 160.0
## A fish jumping: how often (s), how far from you (m), how long it is in the air (s), how high and far it goes (m).
const JUMP_EVERY := Vector2(60.0, 150.0)
const JUMP_FROM := Vector2(10.0, 35.0)
const JUMP_TIME := 0.7
const JUMP_HEIGHT := 0.45
const JUMP_LENGTH := 1.3
## The eiders: where their raft may ride (the first spot clear of every shore), how many (drakes, then ducks), how far
## they spread round it, how often each dives (s) and for how long, and how near you may come before they move off
## (m), and how fast (m/s).
const EIDER_SPOTS := [Vector3(40.0, 0.0, -12.0), Vector3(38.0, 0.0, -4.0), Vector3(36.0, 0.0, 8.0)]
const EIDERS := 7
const DRAKES := 3
const EIDER_SPREAD := 5.0
const DIVE_EVERY := Vector2(25.0, 70.0)
const DIVE_FOR := Vector2(8.0, 18.0)
const EIDER_SHY := 16.0
const PADDLE := 0.5
## The far boat: how often it crosses (s), how far out (x, m east of the islands), along what stretch of z, and how fast.
const BOAT_EVERY := Vector2(240.0, 480.0)
const BOAT_X := Vector2(330.0, 480.0)
const BOAT_Z := Vector2(-260.0, 260.0)
const BOAT_SPEED := 7.0
const WAKE_SHADER := preload("res://shaders/nordic_wake.gdshader")
var world: Node
var rings: Array[MeshInstance3D] = []
var seal: Node3D
var clock := 0.0
var next_ring := 0.0
var next_seal := 0.0
var seal_until := -1.0
var seal_from := 0.0
var listener := Vector3.ZERO
var rng := RandomNumberGenerator.new()
## What happened, for tests and the motion review.
var counts := {"rings": 0, "seals": 0, "jumps": 0, "dives": 0, "boats": 0}
## The jumping fish: its mesh, when it jumped (-1: not now), from where to where; when the next one jumps.
var fish: MeshInstance3D
var jump_from := -1.0
var jump_a := Vector3.ZERO
var jump_b := Vector3.ZERO
var next_jump := 0.0
## The eiders: the raft's centre (where it rides now, and the spot it keeps to) and each bird's state.
var raft := Vector3.INF
var raft_home := Vector3.INF
var eiders: Array[Dictionary] = []
## The far boat: its node (the hull and its wake), whether it is out, where it set off and which way it goes.
var boat: Node3D
var boat_wake: MeshInstance3D
var boat_engine: AudioStreamPlayer3D
var boat_out := false
var boat_from := Vector3.ZERO
var boat_way := Vector3.ZERO
var boat_since := 0.0
var boat_length := 0.0
var next_boat := 0.0

func _init() -> void:
	name = "SeaLife"

func setup(owner_world: Node) -> void:
	world = owner_world
	rng.seed = 14
	var material := ShaderMaterial.new()
	material.shader = RING_SHADER
	var quad := PlaneMesh.new()
	quad.size = Vector2(RING_SIZE, RING_SIZE)
	for k in 3:
		var ring := MeshInstance3D.new()
		ring.name = "Ring%d" % k
		ring.mesh = quad
		ring.material_override = material
		ring.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		ring.visible = false
		add_child(ring)
		rings.append(ring)
	seal = _seal_head()
	seal.visible = false
	add_child(seal)
	next_ring = rng.randf_range(6.0, 20.0)
	next_seal = rng.randf_range(SEAL_EVERY.x * 0.4, SEAL_EVERY.y * 0.6)
	fish = MeshInstance3D.new()
	fish.name = "Fish"
	fish.mesh = _fish_mesh()
	fish.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	fish.visible = false
	add_child(fish)
	next_jump = rng.randf_range(20.0, 60.0)
	_make_eiders()
	_make_boat()
	next_boat = rng.randf_range(60.0, 150.0)

func _process(delta: float) -> void:
	clock += delta
	var ear := Ambience.ear(self)
	if ear != Vector3.INF:
		listener = ear
	for ring in rings:
		if not ring.visible:
			continue
		var age := (clock - float(ring.get_meta("born"))) / RING_LIFE
		if age >= 1.0:
			ring.visible = false
		else:
			ring.set_instance_shader_parameter("age", age)
	if clock > next_ring:
		next_ring = clock + rng.randf_range(RING_EVERY.x, RING_EVERY.y)
		var at := over_water(listener, RING_FROM.x, RING_FROM.y)
		if at != Vector3.INF:
			ring_at(at)
	_seal(delta)
	_jump()
	_eiders(delta)
	_boat(delta)

## A point `low` to `high` metres from `from` over open water (clear of every shore by a few metres), or Vector3.INF.
func over_water(from: Vector3, low: float, high: float) -> Vector3:
	for attempt in 10:
		var angle := rng.randf() * TAU
		var d := rng.randf_range(low, high)
		var p := Vector3(from.x + cos(angle) * d, 0.0, from.z + sin(angle) * d)
		var clear := not Ambience.is_land(p.x, p.z)
		for k in 4:
			var a := TAU * k / 4.0
			clear = clear and not Ambience.is_land(p.x + cos(a) * 3.0, p.z + sin(a) * 3.0)
		if clear:
			return p
	return Vector3.INF

## Starts a ring at `at` (just over the sea's surface, which is level: its swell is drawn, not displaced).
func ring_at(at: Vector3) -> void:
	for ring in rings:
		if ring.visible:
			continue
		ring.global_position = Vector3(at.x, 0.02, at.z)
		ring.rotation.y = rng.randf() * TAU
		ring.set_meta("born", clock)
		ring.set_instance_shader_parameter("age", 0.0)
		ring.visible = true
		counts["rings"] += 1
		return

func _seal(delta: float) -> void:
	if seal_until < 0.0:
		if clock < next_seal:
			return
		next_seal = clock + rng.randf_range(SEAL_EVERY.x, SEAL_EVERY.y)
		var spot: Vector3 = SEAL_SPOTS[rng.randi() % SEAL_SPOTS.size()]
		if listener.distance_to(spot) > SEAL_NEAR:
			return
		seal.global_position = spot + Vector3(rng.randf_range(-3.0, 3.0), -0.4, rng.randf_range(-3.0, 3.0))
		seal.rotation.y = rng.randf() * TAU
		seal.visible = true
		seal_from = clock
		seal_until = clock + rng.randf_range(SEAL_STAYS.x, SEAL_STAYS.y)
		counts["seals"] += 1
		ring_at(seal.global_position)
		return
	# Up over two seconds, looking about (a slow turn this way and that), down over two.
	var up := smoothstep(0.0, 2.0, clock - seal_from) * (1.0 - smoothstep(seal_until - 2.0, seal_until, clock))
	var at := seal.global_position
	seal.global_position.y = lerpf(-0.4, 0.02, up) + Wind.water_height(Vector2(at.x, at.z), Wind.time) * 0.6
	seal.rotation.y += sin((clock - seal_from) * 0.35) * 0.25 * delta
	if clock >= seal_until:
		ring_at(seal.global_position)
		seal.visible = false
		seal_until = -1.0

# ---- a fish jumping --------------------------------------------------------------------------------------------------

func _jump() -> void:
	if jump_from < 0.0:
		if clock < next_jump:
			return
		next_jump = clock + rng.randf_range(JUMP_EVERY.x, JUMP_EVERY.y)
		var at := over_water(listener, JUMP_FROM.x, JUMP_FROM.y)
		if at == Vector3.INF:
			return
		jump(at)
		return
	var u := (clock - jump_from) / JUMP_TIME
	if u >= 1.0:
		fish.visible = false
		jump_from = -1.0
		ring_at(jump_b)
		var ambience := get_parent().get_node_or_null("Ambience") if get_parent() else null
		if ambience and ambience.has_method("play_shot"):
			ambience.play_shot("splash", jump_b)
		return
	var p := jump_a.lerp(jump_b, u) + Vector3(0, JUMP_HEIGHT * sin(PI * u), 0)
	var rise := JUMP_HEIGHT * PI * cos(PI * u)
	var flat := (jump_b - jump_a).normalized()
	var forward := (flat * JUMP_LENGTH + Vector3(0, rise, 0)).normalized()
	fish.global_transform = Transform3D(Basis.looking_at(forward, Vector3.UP), p)

## A fish leaps at `at`: up out of a ring, across and down.
func jump(at: Vector3) -> void:
	var angle := rng.randf() * TAU
	jump_a = Vector3(at.x, -0.05, at.z)
	jump_b = jump_a + Vector3(cos(angle), 0.0, sin(angle)) * JUMP_LENGTH
	jump_from = clock
	fish.visible = true
	counts["jumps"] += 1
	ring_at(jump_a)

## A small silver fish about 0.3 m long, its nose toward -Z.
static func _fish_mesh() -> ArrayMesh:
	var spindle := SphereMesh.new()
	spindle.radius = 0.04
	spindle.height = 0.08
	spindle.radial_segments = 10
	spindle.rings = 5
	var st := SurfaceTool.new()
	st.create_from(spindle, 0)
	var made := st.commit()
	var squeezed := ArrayMesh.new()
	var arrays := made.surface_get_arrays(0)
	var vertices: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	for k in vertices.size():
		var v := vertices[k]
		vertices[k] = Vector3(v.x * 0.6, v.y, v.z * 3.8)
	arrays[Mesh.ARRAY_VERTEX] = vertices
	squeezed.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	var scales := StandardMaterial3D.new()
	scales.albedo_color = Color(0.55, 0.58, 0.58)
	scales.metallic = 0.7
	scales.roughness = 0.28
	squeezed.surface_set_material(0, scales)
	return squeezed

# ---- the eiders ------------------------------------------------------------------------------------------------------

func _make_eiders() -> void:
	for spot: Vector3 in EIDER_SPOTS:
		if over_water(spot, 0.0, 0.01) != Vector3.INF:
			raft_home = spot
			break
	if raft_home == Vector3.INF:
		return
	raft = raft_home
	var drake := _eider_mesh(true)
	var duck := _eider_mesh(false)
	for k in EIDERS:
		var bird := MeshInstance3D.new()
		bird.name = "Eider%d" % k
		bird.mesh = drake if k < DRAKES else duck
		bird.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		bird.visibility_range_end = 220.0
		add_child(bird)
		var angle := rng.randf() * TAU
		eiders.append({"node": bird, "offset": Vector3(cos(angle), 0.0, sin(angle)) * rng.randf_range(0.8, EIDER_SPREAD),
			"yaw": rng.randf() * TAU, "phase": rng.randf() * 10.0, "next_dive": rng.randf_range(DIVE_EVERY.x * 0.3, DIVE_EVERY.y),
			"under": -1.0, "until": 0.0})
	_eiders(0.0)

func _eiders(delta: float) -> void:
	if eiders.is_empty():
		return
	# The raft keeps to its spot, wandering a little; you coming near, it paddles off away from you.
	var wander := raft_home + Vector3(sin(clock * 0.013) * 4.0, 0.0, cos(clock * 0.017) * 4.0)
	var away := Vector3(raft.x - listener.x, 0.0, raft.z - listener.z)
	var goal := wander
	if away.length() < EIDER_SHY:
		goal = raft + away.normalized() * 4.0
	var step := Vector3(goal.x - raft.x, 0.0, goal.z - raft.z)
	if step.length() > 0.01:
		var next := raft + step.normalized() * minf(step.length(), PADDLE * delta)
		# Never onto a shore.
		if over_water(next, 0.0, 0.01) != Vector3.INF:
			raft = next
	for bird in eiders:
		var node: MeshInstance3D = bird["node"]
		var at: Vector3 = raft + (bird["offset"] as Vector3) + Vector3(sin(clock * 0.21 + bird["phase"]) * 0.4, 0.0, cos(clock * 0.17 + bird["phase"]) * 0.4)
		if float(bird["under"]) >= 0.0:
			# Under: gone until it comes up a little way off.
			if clock >= float(bird["until"]):
				bird["under"] = -1.0
				var angle := rng.randf() * TAU
				bird["offset"] = ((bird["offset"] as Vector3) + Vector3(cos(angle), 0.0, sin(angle)) * rng.randf_range(1.0, 3.0)).limit_length(EIDER_SPREAD)
				bird["next_dive"] = clock + rng.randf_range(DIVE_EVERY.x, DIVE_EVERY.y)
				node.visible = true
				ring_at(raft + (bird["offset"] as Vector3))
			continue
		if clock >= float(bird["next_dive"]):
			bird["under"] = clock
			bird["until"] = clock + rng.randf_range(DIVE_FOR.x, DIVE_FOR.y)
			node.visible = false
			counts["dives"] += 1
			ring_at(node.global_position)
			continue
		# Riding the swell, turning slowly, a little bob of its own.
		bird["yaw"] = float(bird["yaw"]) + sin(clock * 0.11 + float(bird["phase"])) * 0.2 * delta
		var heave := Wind.water_height(Vector2(at.x, at.z), Wind.time)
		var tilt := (Wind.water_height(Vector2(at.x + 0.3, at.z), Wind.time) - heave) * 1.5
		node.global_transform = Transform3D(Basis(Vector3.UP, bird["yaw"]) * Basis(Vector3.BACK, tilt), Vector3(at.x, heave - 0.02, at.z))

## An eider on the water, about half a metre long, its bill toward -Z: a drake black-bellied with a white back, breast
## and head under a black cap; a duck all mottled brown.
static func _eider_mesh(drake: bool) -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var white := Color(0.86, 0.85, 0.8)
	var black := Color(0.05, 0.05, 0.05)
	var brown := Color(0.36, 0.25, 0.15)
	var dark_brown := Color(0.24, 0.16, 0.1)
	var parts := [
		# [centre, radii, colour above, colour below]
		[Vector3(0.0, 0.085, 0.02), Vector3(0.12, 0.08, 0.24), white if drake else brown, black if drake else dark_brown],
		[Vector3(0.0, 0.17, -0.17), Vector3(0.055, 0.06, 0.07), white if drake else brown, white if drake else brown],
		[Vector3(0.0, 0.15, -0.25), Vector3(0.022, 0.022, 0.05), Color(0.55, 0.6, 0.45) if drake else Color(0.3, 0.28, 0.22), Color(0.45, 0.48, 0.38)],
	]
	for part: Array in parts:
		var centre: Vector3 = part[0]
		var radii: Vector3 = part[1]
		var rings := 6
		var sides := 10
		for i in rings:
			for j in sides:
				var quad := []
				for corner: Vector2i in [Vector2i(i, j), Vector2i(i + 1, j), Vector2i(i + 1, j + 1), Vector2i(i, j + 1)]:
					var theta := PI * corner.x / rings
					var phi := TAU * corner.y / sides
					var unit := Vector3(sin(theta) * cos(phi), cos(theta), sin(theta) * sin(phi))
					quad.append([centre + unit * radii, unit])
				for index in [0, 1, 2, 0, 2, 3]:
					var vertex: Array = quad[index]
					var up: float = (vertex[1] as Vector3).y
					var colour: Color = (part[3] as Color).lerp(part[2], smoothstep(-0.3, 0.3, up))
					if drake and part == parts[0]:
						# The drake's flanks and stern are black, its back and breast white.
						var along: float = (vertex[1] as Vector3).z
						colour = white if up > 0.35 and along < 0.45 else black
						if along < -0.55:
							colour = white
					# The drake's black cap.
					if drake and part == parts[1] and up > 0.55:
						colour = black
					st.set_color(colour)
					st.set_normal(vertex[1])
					st.add_vertex(vertex[0])
	var mesh := st.commit()
	var feathers := StandardMaterial3D.new()
	feathers.vertex_color_use_as_albedo = true
	feathers.roughness = 0.85
	mesh.surface_set_material(0, feathers)
	return mesh

# ---- the far boat ----------------------------------------------------------------------------------------------------

func _make_boat() -> void:
	boat = Node3D.new()
	boat.name = "FarBoat"
	boat.visible = false
	add_child(boat)
	var hull := MeshInstance3D.new()
	var box := BoxMesh.new()
	box.size = Vector3(2.4, 1.0, 8.0)
	hull.mesh = box
	hull.position = Vector3(0, 0.35, 0)
	var paint := StandardMaterial3D.new()
	paint.albedo_color = Color(0.12, 0.14, 0.17)
	paint.roughness = 0.7
	hull.material_override = paint
	boat.add_child(hull)
	var house := MeshInstance3D.new()
	var cabin := BoxMesh.new()
	cabin.size = Vector3(1.8, 1.6, 2.2)
	house.mesh = cabin
	house.position = Vector3(0, 1.6, 0.8)
	var white := StandardMaterial3D.new()
	white.albedo_color = Color(0.82, 0.82, 0.8)
	white.roughness = 0.6
	house.material_override = white
	boat.add_child(house)
	boat_wake = MeshInstance3D.new()
	var plane := PlaneMesh.new()
	plane.size = Vector2(36.0, 70.0)
	boat_wake.mesh = plane
	# Behind the stern (+Z is aft), on the water.
	boat_wake.position = Vector3(0, 0.03 - 0.0, 4.0 + 35.0)
	var wake := ShaderMaterial.new()
	wake.shader = WAKE_SHADER
	boat_wake.material_override = wake
	boat_wake.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	boat.add_child(boat_wake)
	boat_engine = AudioStreamPlayer3D.new()
	boat_engine.name = "Engine"
	boat_engine.bus = Ambience.OUTSIDE_BUS
	boat_engine.area_mask = 0
	boat_engine.unit_size = float(Ambience.SOUNDS["far_boat"]["unit"])
	boat_engine.max_distance = float(Ambience.SOUNDS["far_boat"]["reach"])
	boat_engine.attenuation_model = AudioStreamPlayer3D.ATTENUATION_INVERSE_DISTANCE
	boat_engine.attenuation_filter_cutoff_hz = 2500.0
	boat_engine.attenuation_filter_db = -18.0
	boat_engine.doppler_tracking = AudioStreamPlayer3D.DOPPLER_TRACKING_DISABLED
	boat.add_child(boat_engine)

func _boat(delta: float) -> void:
	if not boat_out:
		if clock < next_boat:
			return
		next_boat = clock + rng.randf_range(BOAT_EVERY.x, BOAT_EVERY.y)
		cross()
		return
	boat_since += delta
	var u := boat_since / boat_length
	boat.global_position = boat_from + boat_way * boat_since * BOAT_SPEED + Vector3(0, Wind.water_height(Vector2(boat_from.x, boat_from.z), Wind.time) * 2.0, 0)
	# In and out like weather: the wake and the drone fade at either end of the crossing.
	var presence := smoothstep(0.0, 0.12, u) * (1.0 - smoothstep(0.88, 1.0, u))
	boat_wake.set_instance_shader_parameter("strength", presence)
	if boat_engine.playing:
		boat_engine.volume_db = float(boat_engine.get_meta("db")) + linear_to_db(maxf(presence, 0.001))
	if u >= 1.0:
		boat_out = false
		boat.visible = false
		boat_engine.stop()

## A fishing boat sets off across the open sea far out east, north or south, its wake behind it and its engine faint.
func cross() -> void:
	var north := rng.randf() < 0.5
	boat_from = Vector3(rng.randf_range(BOAT_X.x, BOAT_X.y), 0.0, BOAT_Z.y if north else BOAT_Z.x)
	boat_way = Vector3(rng.randf_range(-0.15, 0.15), 0.0, -1.0 if north else 1.0).normalized()
	boat_length = (BOAT_Z.y - BOAT_Z.x) / BOAT_SPEED
	boat_since = 0.0
	boat_out = true
	boat.visible = true
	boat.global_position = boat_from
	# Its bow (-Z) along its way.
	boat.global_basis = Basis.looking_at(boat_way, Vector3.UP)
	counts["boats"] += 1
	var cut: Array = Ambience.SOUNDS["far_boat"]["cuts"][0]
	var sound := Ambience.stream_file(str(cut[0]))
	if Ambience.audible and sound:
		var db := Ambience.gain_db("far_boat", float(cut[3]))
		boat_engine.set_meta("db", db)
		boat_engine.stream = sound
		boat_engine.volume_db = -60.0
		boat_engine.play(float(cut[1]))

## A harbour seal's head and the top of its neck: a smooth dark grey dome with a short muzzle, about 0.3 m long.
static func _seal_head() -> Node3D:
	var head := Node3D.new()
	head.name = "Seal"
	var skin := StandardMaterial3D.new()
	skin.albedo_color = Color(0.16, 0.16, 0.15)
	skin.roughness = 0.32
	skin.metallic_specular = 0.6
	var dome := MeshInstance3D.new()
	var sphere := SphereMesh.new()
	sphere.radius = 0.13
	sphere.height = 0.24
	sphere.radial_segments = 16
	sphere.rings = 8
	dome.mesh = sphere
	dome.scale = Vector3(1.0, 1.0, 1.25)
	dome.material_override = skin
	head.add_child(dome)
	var muzzle := MeshInstance3D.new()
	var snout := SphereMesh.new()
	snout.radius = 0.07
	snout.height = 0.11
	snout.radial_segments = 12
	snout.rings = 6
	muzzle.mesh = snout
	muzzle.position = Vector3(0.0, -0.025, -0.15)
	muzzle.material_override = skin
	head.add_child(muzzle)
	var neck := MeshInstance3D.new()
	var cylinder := CylinderMesh.new()
	cylinder.top_radius = 0.12
	cylinder.bottom_radius = 0.15
	cylinder.height = 0.3
	cylinder.radial_segments = 14
	neck.mesh = cylinder
	neck.position = Vector3(0.0, -0.17, 0.04)
	neck.material_override = skin
	head.add_child(neck)
	return head
