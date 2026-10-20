extends Node3D
## The Nordic world's gulls (docs/research/case_studies_life.md, action 3): a couple of dozen herring gulls over the
## water, the scale cue that moves and the first thing in the world that notices you. Nature: no gull's flight, perch
## or call ever follows a record (a gull never lands on Builder's hall because a run started).
##   - Most circle: each round an anchor over the water (the post's jetty, the outer skerries, the falls' pool), on a
##     circle whose radius and height wander, banked into the turn, gliding most of the way and flapping in bursts
##     (more often as it climbs). Fewer at dusk.
##   - Some sit: on the tops of the boardwalks' lamp posts nearest the water and on the jetty's mooring piles (only
##     while the jetty is there: it is grant architecture), wings folded. Come within about 8 m (sooner at a run) and
##     a sitting gull lifts off, beating hard, climbs away from you and joins a circle; after a while circling, a gull
##     glides down to a free perch away from you and settles.
## One MultiMesh (a small mesh made here, its wings moved by shaders/nordic_gull.gdshader from each bird's numbers);
## everything else is a few lines of arithmetic per bird per frame. scripts/nordic/ambience.gd asks calling_bird() for
## where a gull's call comes from, so a call comes from a gull you can see.
##
## Life 2 (DECISIONS 114): about a third of them are common gulls (smaller, a darker grey back, a greenish-yellow bill;
## their calls a ring-billed gull's, its closest relative, from a common gull you can see), and now and then, by day, a
## white-tailed eagle soars high over the fjord on broad flat wings for a minute or two, drifting off east.
const Layout = preload("res://scripts/nordic/layout.gd")
const Wind = preload("res://scripts/nordic/wind.gd")
const SHADER := preload("res://shaders/nordic_gull.gdshader")
const Ambience = preload("res://scripts/nordic/ambience.gd")

## How many in each light (circling and sitting together), of MAX made.
const COUNT := {"overcast": 20, "dusk": 9}
const MAX := 24
## The anchors they circle: [centre over the water (x, z), base height, the circles' radius range]. The jetty and the
## post's bay; the outer skerries east; the falls' pool, high under the cliff; the channel off the hall.
const ANCHORS := [
	[Vector2(40.0, -33.0), 9.0, Vector2(9.0, 18.0)],
	[Vector2(30.0, -12.0), 12.0, Vector2(12.0, 24.0)],
	[Vector2(52.0, 8.0), 14.0, Vector2(14.0, 28.0)],
	[Vector2(-88.0, 12.0), 16.0, Vector2(8.0, 16.0)],
	[Vector2(10.0, 30.0), 11.0, Vector2(12.0, 22.0)],
]
## Flight: metres a second on the circle, and a gull's size (scale of the mesh: about 1.35 m across the wings).
const SPEED := Vector2(7.0, 10.0)
const SIZE := Vector2(0.92, 1.08)
## The common gulls: every third gull, this size (about 1.1 m across the wings).
const COMMON_EVERY := 3
const COMMON_SIZE := Vector2(0.78, 0.86)
## The white-tailed eagle: how often it comes (s), how long it soars, its circle's radius and height over the fjord
## (where its circle starts, over the cliff, and where it drifts to, east past the skerries), its size (about 2.3 m
## across the wings) and speed; and its colours (shaders/nordic_gull.gdshader's uniforms: brown, a paler head).
const EAGLE_EVERY := Vector2(150.0, 330.0)
const EAGLE_SOARS := Vector2(70.0, 120.0)
const EAGLE_RADIUS := Vector2(45.0, 70.0)
const EAGLE_HEIGHT := Vector2(70.0, 95.0)
const EAGLE_FROM := Vector2(-95.0, -10.0)
const EAGLE_TO := Vector2(140.0, 30.0)
const EAGLE_SIZE := 1.7
const EAGLE_SPEED := 11.0
## How near (m) you may come before a sitting gull lifts, walking and at a run.
const SHY := 8.0
const SHY_RUNNING := 12.0
## Seconds a gull circles before it may come down to sit, and how long a lift-off and a landing take.
const CIRCLE_TIME := Vector2(35.0, 110.0)
const TAKEOFF := 2.6
const LANDING := 4.5

var world: Node
var multimesh: MultiMesh
var mesh_instance: MultiMeshInstance3D
var gulls: Array[Dictionary] = []
## Perches: [{"at": Vector3, "facing": float, "grant": String or "", "taken": int (gull index or -1)}].
var perches: Array[Dictionary] = []
var rng := RandomNumberGenerator.new()
var clock := 0.0
var listener := Vector3.ZERO
var _last_listener := Vector3.ZERO
var _listener_speed := 0.0
var light := "overcast"
## The eagle: its mesh, whether it is up, when it came and goes, and when it comes next.
var eagle: MultiMeshInstance3D
var eagle_up := false
var eagle_from := 0.0
var eagle_until := 0.0
var eagle_next := 0.0
var eagle_seed := 0.0
## How many times it has come, for tests and the review.
var eagles := 0
func _init() -> void:
	name = "Birds"

func setup(owner_world: Node) -> void:
	world = owner_world
	rng.seed = 3
	_perches()
	multimesh = MultiMesh.new()
	multimesh.transform_format = MultiMesh.TRANSFORM_3D
	multimesh.use_custom_data = true
	multimesh.mesh = gull_mesh()
	multimesh.instance_count = MAX
	mesh_instance = MultiMeshInstance3D.new()
	mesh_instance.name = "Gulls"
	mesh_instance.multimesh = multimesh
	var material := ShaderMaterial.new()
	material.shader = SHADER
	mesh_instance.material_override = material
	mesh_instance.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	# Placed every frame from _process (their flight is smooth already): no physics interpolation between ticks.
	mesh_instance.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	# Gulls are small: past 260 m they are under a pixel.
	mesh_instance.visibility_range_end = 260.0
	add_child(mesh_instance)
	for k in MAX:
		var common := k % COMMON_EVERY == COMMON_EVERY - 1
		var gull := {
			"anchor": k % ANCHORS.size(),
			"seed": rng.randf() * 100.0,
			"speed": rng.randf_range(SPEED.x, SPEED.y) * (0.9 if common else 1.0),
			"size": rng.randf_range(COMMON_SIZE.x, COMMON_SIZE.y) if common else rng.randf_range(SIZE.x, SIZE.y),
			"common": common,
			"turn": 1.0 if rng.randf() < 0.5 else -1.0,
			"state": "circle",
			"until": rng.randf_range(CIRCLE_TIME.x, CIRCLE_TIME.y),
			"perch": -1,
			"flap": 0.0,
			"fold": 0.0,
			"phase": rng.randf(),
			"at": Vector3.ZERO,
			"basis": Basis.IDENTITY,
		}
		gulls.append(gull)
	# A few start sitting.
	for k in 4:
		var perch := _free_perch(Vector3.INF)
		if perch >= 0:
			_sit(k, perch)
	_make_eagle()
	update_light()
	_place_all(0.0)

## The perches: the boardwalks' lamp posts nearest the water (their tops), and the jetty's four mooring piles.
func _perches() -> void:
	var environment := world.get_node_or_null("Environment") if world else null
	if environment == null:
		return
	var boardwalks := environment.get_node_or_null("Boardwalks")
	if boardwalks:
		var lamps := boardwalks.find_children("LampLight*", "", true, false)
		for k in range(0, lamps.size(), 3):
			var lamp := lamps[k] as Node3D
			perches.append({"at": lamp.global_position + Vector3(0.0, 0.28, 0.0), "facing": rng.randf() * TAU, "grant": "", "taken": -1})
	var jetty := Transform3D(Layout.facing_basis(Layout.JETTY["facing"]), Layout.JETTY["at"])
	for local in [Vector3(1.55, 0.9, -9.75), Vector3(-1.55, 0.9, -9.75), Vector3(1.55, 0.9, -5.0), Vector3(-1.55, 0.9, -5.0)]:
		perches.append({"at": jetty * local, "facing": rng.randf() * TAU, "grant": "Jetty", "taken": -1})

func _perch_there(perch: Dictionary) -> bool:
	if perch["grant"] == "":
		return true
	var piece := world.get_node_or_null("Environment/Grants/" + str(perch["grant"])) as Node3D if world else null
	return piece != null and piece.is_visible_in_tree()

## A free perch at least 15 m from `away` (Vector3.INF: anywhere), -1 if none.
func _free_perch(away: Vector3) -> int:
	var choices: Array[int] = []
	for k in perches.size():
		var perch := perches[k]
		if perch["taken"] >= 0 or not _perch_there(perch):
			continue
		if away != Vector3.INF and (perch["at"] as Vector3).distance_to(away) < 15.0:
			continue
		choices.append(k)
	return choices[rng.randi() % choices.size()] if not choices.is_empty() else -1

func _sit(index: int, perch: int) -> void:
	var gull := gulls[index]
	gull["state"] = "perched"
	gull["perch"] = perch
	gull["fold"] = 1.0
	gull["flap"] = 0.0
	perches[perch]["taken"] = index
	gull["at"] = perches[perch]["at"]
	gull["basis"] = Basis(Vector3.UP, perches[perch]["facing"])

## How many fly in this light (the rest are hidden).
func update_light() -> void:
	var name_now = world.get("light") if world else null
	light = name_now if name_now is String and COUNT.has(name_now) else "overcast"
	multimesh.visible_instance_count = int(COUNT[light])

func _process(delta: float) -> void:
	clock += delta
	var ear := Ambience.ear(self)
	if ear != Vector3.INF:
		listener = ear
	if delta > 0.0:
		_listener_speed = lerpf(_listener_speed, listener.distance_to(_last_listener) / delta, 1.0 - exp(-delta / 0.3))
	_last_listener = listener
	if int(clock * 2.0) != int((clock - delta) * 2.0):
		update_light()
	_place_all(delta)
	_eagle(delta)

func _place_all(delta: float) -> void:
	var shown := multimesh.visible_instance_count
	for k in gulls.size():
		var gull := gulls[k]
		if k >= shown:
			# Out of this light's count: a sitting one gives its perch back.
			if gull["state"] == "perched":
				perches[gull["perch"]]["taken"] = -1
				gull["state"] = "circle"
			continue
		_step(k, gull, delta)
		multimesh.set_instance_transform(k, Transform3D(gull["basis"], gull["at"]))
		# A common gull's size is passed negative: the shader gives it its darker back and greenish bill.
		var size: float = gull["size"] * (-1.0 if gull.get("common", false) else 1.0)
		multimesh.set_instance_custom_data(k, Color(gull["phase"], gull["flap"], gull["fold"], size))

## Where a gull is on its circle at `t`: [position, velocity].
func circle_at(gull: Dictionary, t: float) -> Array:
	var anchor: Array = ANCHORS[gull["anchor"]]
	var s: float = gull["seed"]
	var range_r: Vector2 = anchor[2]
	var r := lerpf(range_r.x, range_r.y, 0.5 + 0.5 * sin(t * 0.07 + s))
	var centre: Vector2 = anchor[0] + Vector2(sin(t * 0.031 + s * 1.3), cos(t * 0.027 + s * 0.7)) * 6.0
	var angle: float = (t * float(gull["speed"]) / r) * float(gull["turn"]) + s
	var h: float = float(anchor[1]) + 3.0 * sin(t * 0.19 + s * 2.1) + 1.5 * sin(t * 0.43 + s)
	var p := Vector3(centre.x + cos(angle) * r, h, centre.y + sin(angle) * r)
	return [p]

func _step(index: int, gull: Dictionary, delta: float) -> void:
	var t := clock + float(gull["seed"]) * 7.0
	match str(gull["state"]):
		"perched":
			var shy := SHY_RUNNING if _listener_speed > 6.0 else SHY
			var perch: Dictionary = perches[gull["perch"]]
			if listener.distance_to(gull["at"]) < shy or not _perch_there(perch):
				_lift(index, gull)
		"takeoff", "landing":
			gull["progress"] = float(gull["progress"]) + delta / float(gull["duration"])
			var u: float = clampf(gull["progress"], 0.0, 1.0)
			var from: Vector3 = gull["from"]
			var to: Vector3 = gull["to"] if gull["state"] == "landing" else (circle_at(gull, t)[0] as Vector3)
			var ease_u := u * u * (3.0 - 2.0 * u) if gull["state"] == "landing" else 1.0 - pow(1.0 - u, 2.0)
			var p := from.lerp(to, ease_u)
			# A rise in the middle of a lift-off; a glide down onto the perch, the last metre dropped into.
			p.y += sin(u * PI) * (2.5 if gull["state"] == "takeoff" else 1.5)
			_face(gull, p, delta)
			gull["at"] = p
			if gull["state"] == "takeoff":
				gull["flap"] = lerpf(1.0, 0.6, u)
				gull["fold"] = maxf(0.0, 1.0 - u * 4.0)
			else:
				gull["flap"] = smoothstep(0.7, 0.95, u) * 0.9
				gull["fold"] = smoothstep(0.92, 1.0, u)
			if u >= 1.0:
				if gull["state"] == "landing":
					var perch_index: int = gull["perch"]
					gull["state"] = "perched"
					gull["at"] = perches[perch_index]["at"]
					gull["basis"] = Basis(Vector3.UP, (gull["basis"] as Basis).get_euler().y)
				else:
					gull["state"] = "circle"
					gull["until"] = clock + rng.randf_range(CIRCLE_TIME.x, CIRCLE_TIME.y)
		_:
			var p: Vector3 = circle_at(gull, t)[0]
			var before: Vector3 = gull["at"]
			_face(gull, p, delta)
			gull["at"] = p
			# Glide, with bursts of beats now and then and when climbing.
			var climb := (p.y - before.y) / maxf(delta, 0.001) if delta > 0.0 else 0.0
			var burst := smoothstep(0.75, 0.95, sin(t * 0.37 + float(gull["seed"]) * 3.0))
			var target := clampf(maxf(burst, climb * 0.8), 0.0, 1.0)
			gull["flap"] = move_toward(float(gull["flap"]), target, delta * 2.0)
			gull["fold"] = 0.0
			if clock > float(gull["until"]):
				var perch := _free_perch(listener)
				if perch >= 0:
					gull["state"] = "landing"
					gull["perch"] = perch
					perches[perch]["taken"] = index
					gull["from"] = p
					gull["to"] = perches[perch]["at"]
					gull["progress"] = 0.0
					gull["duration"] = maxf(LANDING, p.distance_to(perches[perch]["at"]) / 8.0)
				else:
					gull["until"] = clock + 20.0
	# Each wingbeat on its own phase, sped while flapping hard (the shader beats from nordic_time + this).
	gull["phase"] = fposmod(float(gull["phase"]), 1.0)

## A sitting gull lifts off, away from the listener, and joins its circle.
func _lift(index: int, gull: Dictionary) -> void:
	var perch: int = gull["perch"]
	if perch >= 0:
		perches[perch]["taken"] = -1
	gull["perch"] = -1
	gull["state"] = "takeoff"
	gull["from"] = gull["at"]
	gull["progress"] = 0.0
	gull["duration"] = TAKEOFF
	# Its circle's nearest anchor away from you.
	var best := 0
	var best_score := -INF
	for k in ANCHORS.size():
		var anchor: Array = ANCHORS[k]
		var centre := Vector3((anchor[0] as Vector2).x, 0.0, (anchor[0] as Vector2).y)
		var score := -centre.distance_to(gull["at"]) + centre.distance_to(listener) * 0.5
		if score > best_score:
			best_score = score
			best = k
	gull["anchor"] = best

## Turns the gull along its path, banked into the turn.
func _face(gull: Dictionary, p: Vector3, delta: float) -> void:
	var before: Vector3 = gull["at"]
	var travel := p - before
	if travel.length() < 0.0005 or delta <= 0.0:
		return
	var forward := travel.normalized()
	var flat := Vector3(forward.x, 0.0, forward.z).normalized()
	var old_flat := Vector3(-(gull["basis"] as Basis).z.x, 0.0, -(gull["basis"] as Basis).z.z).normalized()
	# Bank: the turn's rate times the speed over g (a coordinated turn), eased.
	var yaw_rate := old_flat.signed_angle_to(flat, Vector3.UP) / delta if old_flat.length() > 0.5 else 0.0
	var bank := clampf(atan(yaw_rate * travel.length() / delta / 9.8), -0.7, 0.7)
	gull["bank"] = lerpf(float(gull.get("bank", 0.0)), bank, 1.0 - exp(-delta / 0.4))
	var look := Basis.looking_at(Vector3(forward.x, clampf(forward.y, -0.4, 0.4), forward.z), Vector3.UP)
	gull["basis"] = look * Basis(Vector3.BACK, float(gull["bank"]))

## A gull in the air between 15 and 70 m from `from`, for a call to come from; Vector3.INF if none.
func calling_bird(from: Vector3) -> Vector3:
	var choices: Array[Vector3] = []
	for k in mini(gulls.size(), multimesh.visible_instance_count):
		var gull := gulls[k]
		if gull["state"] == "perched":
			continue
		var d := from.distance_to(gull["at"])
		if d > 15.0 and d < 70.0:
			choices.append(gull["at"])
	return choices[rng.randi() % choices.size()] if not choices.is_empty() else Vector3.INF

## A gull in the air between 15 and 70 m from `from` for a call to come from, and the voice it calls in ("gull" for a
## herring gull, "small_gull" for a common gull); {} if none.
func calling(from: Vector3) -> Dictionary:
	var choices: Array[Dictionary] = []
	for k in mini(gulls.size(), multimesh.visible_instance_count):
		var gull := gulls[k]
		if gull["state"] == "perched":
			continue
		var d := from.distance_to(gull["at"])
		if d > 15.0 and d < 70.0:
			choices.append({"at": gull["at"], "voice": "small_gull" if gull.get("common", false) else "gull"})
	return choices[rng.randi() % choices.size()] if not choices.is_empty() else {}

# ---- the eagle -------------------------------------------------------------------------------------------------------

func _make_eagle() -> void:
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_custom_data = true
	mm.mesh = multimesh.mesh
	mm.instance_count = 1
	eagle = MultiMeshInstance3D.new()
	eagle.name = "Eagle"
	eagle.multimesh = mm
	var material := ShaderMaterial.new()
	material.shader = SHADER
	material.set_shader_parameter("white", Color(0.27, 0.2, 0.14))
	material.set_shader_parameter("mantle", Color(0.33, 0.25, 0.17))
	material.set_shader_parameter("tip", Color(0.1, 0.08, 0.07))
	material.set_shader_parameter("bill", Color(0.86, 0.74, 0.3))
	# Broad wings held flat, a slow beat now and then.
	material.set_shader_parameter("beat", 1.4)
	eagle.material_override = material
	eagle.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	eagle.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	eagle.visibility_range_end = 700.0
	eagle.visible = false
	add_child(eagle)
	eagle_next = rng.randf_range(EAGLE_EVERY.x * 0.3, EAGLE_EVERY.y * 0.6)

## Comes by day every few minutes: up over the cliff, one slow wandering circle drifting east, and gone.
func _eagle(_delta: float) -> void:
	if not eagle_up:
		if clock < eagle_next:
			return
		eagle_next = clock + rng.randf_range(EAGLE_EVERY.x, EAGLE_EVERY.y)
		if light != "overcast":
			return
		eagle_up = true
		eagle_from = clock
		eagle_until = clock + rng.randf_range(EAGLE_SOARS.x, EAGLE_SOARS.y)
		eagle_seed = rng.randf() * 100.0
		eagle.visible = true
		eagles += 1
	var at := eagle_at(clock)
	var ahead := eagle_at(clock + 0.5)
	var forward := (ahead - at).normalized()
	# Banked into its turn a little, as a soaring bird is.
	eagle.multimesh.set_instance_transform(0, Transform3D(Basis.looking_at(forward, Vector3.UP) * Basis(Vector3.BACK, 0.18), at))
	var beats := smoothstep(0.85, 0.97, sin(clock * 0.21 + eagle_seed))
	eagle.multimesh.set_instance_custom_data(0, Color(fposmod(eagle_seed, 1.0), beats * 0.35, 0.0, EAGLE_SIZE))
	if clock >= eagle_until:
		eagle_up = false
		eagle.visible = false

## Where the eagle is at `t`: on a circle whose centre drifts from over the cliff to east past the skerries.
func eagle_at(t: float) -> Vector3:
	var u := clampf((t - eagle_from) / maxf(eagle_until - eagle_from, 1.0), 0.0, 1.0)
	var centre := EAGLE_FROM.lerp(EAGLE_TO, u)
	var radius := lerpf(EAGLE_RADIUS.x, EAGLE_RADIUS.y, 0.5 + 0.5 * sin(t * 0.05 + eagle_seed))
	var angle := (t - eagle_from) * EAGLE_SPEED / radius + eagle_seed
	var height := lerpf(EAGLE_HEIGHT.x, EAGLE_HEIGHT.y, 0.5 + 0.5 * sin(t * 0.03 + eagle_seed * 2.0))
	return Vector3(centre.x + cos(angle) * radius, height, centre.y + sin(angle) * radius)

## How many are flying and sitting now, for tests and the motion review.
func census() -> Dictionary:
	var result := {"flying": 0, "perched": 0, "shown": multimesh.visible_instance_count, "common": 0, "eagle": eagle_up}
	for k in mini(gulls.size(), multimesh.visible_instance_count):
		if gulls[k].get("common", false):
			result["common"] += 1
		if gulls[k]["state"] == "perched":
			result["perched"] += 1
		else:
			result["flying"] += 1
	return result

# ---- the mesh --------------------------------------------------------------------------------------------------------

## A herring gull about 0.6 m long and 1.35 m across the wings (at size 1), its nose toward -Z: a spindle of a body
## with a bill, and each wing an arm (to the elbow) and a hand swept back to a point, flat and double-sided.
## COLOR: r how far out along the wing, g 1 on the wings, b 1 on the bill (shaders/nordic_gull.gdshader).
static func gull_mesh() -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	# The body: rings along Z (z, radius, height factor).
	var stations := [[-0.24, 0.0, 1.0], [-0.2, 0.03, 1.0], [-0.14, 0.042, 1.0], [-0.09, 0.036, 1.0], [0.0, 0.06, 0.9],
		[0.1, 0.055, 0.8], [0.2, 0.03, 0.5], [0.3, 0.012, 0.25]]
	var sides := 6
	var rings: Array = []
	for station: Array in stations:
		var ring: Array[Vector3] = []
		for s in sides:
			var a := TAU * s / sides
			ring.append(Vector3(cos(a) * float(station[1]), sin(a) * float(station[1]) * float(station[2]) + 0.01, float(station[0])))
		rings.append(ring)
	for k in rings.size() - 1:
		for s in sides:
			var s2 := (s + 1) % sides
			var quad := [rings[k][s], rings[k + 1][s], rings[k + 1][s2], rings[k][s2]]
			_quad(st, quad, Color(0, 0, 0))
	# The bill: a short wedge forward of the head.
	var b0 := Vector3(0.0, 0.012, -0.24)
	_tri(st, [b0 + Vector3(-0.01, 0.0, 0.0), b0 + Vector3(0.0, -0.004, -0.06), b0 + Vector3(0.01, 0.0, 0.0)], Color(0, 0, 1))
	_tri(st, [b0 + Vector3(-0.01, -0.012, 0.0), b0 + Vector3(0.0, -0.004, -0.06), b0 + Vector3(0.01, -0.012, 0.0)], Color(0, 0, 1))
	# The wings: root, elbow and tip; the arm's chord 0.2 m, the hand swept back to a point.
	var span := 0.68
	var elbow := 0.3
	for side in [-1.0, 1.0]:
		var root_front := Vector3(side * 0.04, 0.03, -0.07)
		var root_back := Vector3(side * 0.04, 0.03, 0.12)
		var elbow_front := Vector3(side * elbow, 0.03, -0.06)
		var elbow_back := Vector3(side * elbow, 0.03, 0.13)
		var tip_front := Vector3(side * span, 0.03, 0.07)
		var tip_back := Vector3(side * (span - 0.06), 0.03, 0.15)
		var arm := [root_front, elbow_front, elbow_back, root_back]
		var hand := [elbow_front, tip_front, tip_back, elbow_back]
		for part in [arm, hand]:
			var points: Array = part
			if side < 0.0:
				points = [points[3], points[2], points[1], points[0]]
			_quad(st, points, Color(), true)
	st.generate_normals()
	return st.commit()

static func _quad(st: SurfaceTool, points: Array, colour: Color, wing := false) -> void:
	_tri(st, [points[0], points[1], points[2]], colour, wing)
	_tri(st, [points[0], points[2], points[3]], colour, wing)

static func _tri(st: SurfaceTool, points: Array, colour: Color, wing := false) -> void:
	for p: Vector3 in points:
		var c := colour
		if wing:
			c = Color(absf(p.x) / 0.68, 1.0, 0.0)
		st.set_color(c)
		st.add_vertex(p)
