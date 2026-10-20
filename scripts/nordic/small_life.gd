extends Node3D
## Small life at dusk (docs/research/case_studies_life.md, action 16; DECISIONS 114): moths round the lamps near you,
## a few to a lamp, fluttering in and out of the light; and a cloud of midges hanging over the heath near you, dancing
## in place. Only at dusk, only near you (the nearest lamps within MOTHS_WITHIN, a swarm within a few metres), so they
## cost nothing anywhere else. One MultiMesh each, placed on the CPU (a few dozen points of arithmetic a frame).
## Nature: nothing here follows a record; a lamp's moths come with the dusk, not with anything a lamp might mean.
const Ambience = preload("res://scripts/nordic/ambience.gd")

## Moths: how many lamps get them (the nearest), how many to a lamp, how near the lamp must be (m), how far they range
## round the light (m), and their size (m across the wings).
const MOTH_LAMPS := 4
const MOTHS_EACH := 5
const MOTHS_WITHIN := 16.0
const MOTH_RANGE := 0.45
const MOTH_SIZE := 0.035
## Midges: how many in a swarm, how wide it is (m), how high over the ground (m), how far from you it may hang (m), how
## long it stays before it is somewhere else near you (s), and how big each is (m).
const MIDGES := 60
const SWARM := Vector3(0.7, 0.5, 0.7)
const SWARM_HEIGHT := 1.5
const SWARM_FROM := Vector2(3.0, 9.0)
const SWARM_STAYS := 40.0
const MIDGE_SIZE := 0.008

var world: Node
var lamps: Array[Node3D] = []
var moths: MultiMeshInstance3D
var midges: MultiMeshInstance3D
var swarm := Vector3.INF
var swarm_since := INF
var clock := 0.0
var listener := Vector3.ZERO
var rng := RandomNumberGenerator.new()
## What is out now, for tests and the review: moths round how many lamps, and whether the midges are.
var moth_lamps := 0
var midges_out := false
## The first moth and the lamp it is round (tests).
var first_moth := Vector3.INF
var nearest_lamp := Vector3.INF

func _init() -> void:
	name = "SmallLife"

func setup(owner_world: Node) -> void:
	world = owner_world
	rng.seed = 16
	var environment := world.get_node_or_null("Environment") if world else null
	if environment:
		for light in environment.find_children("LampLight*", "OmniLight3D", true, false):
			lamps.append(light as Node3D)
	moths = _points("Moths", MOTH_LAMPS * MOTHS_EACH, MOTH_SIZE, Color(0.74, 0.69, 0.6), 0.25)
	midges = _points("Midges", MIDGES, MIDGE_SIZE, Color(0.08, 0.08, 0.07), 0.0)

## A MultiMesh of small quads facing the camera: `count` of them, `size` across, `colour`, glowing `glow` (a moth
## catches the lamp's light).
func _points(label: String, count: int, size: float, colour: Color, glow: float) -> MultiMeshInstance3D:
	var quad := QuadMesh.new()
	quad.size = Vector2(size, size * 0.6)
	var material := StandardMaterial3D.new()
	material.billboard_mode = BaseMaterial3D.BILLBOARD_ENABLED
	material.billboard_keep_scale = true
	material.albedo_color = colour
	material.roughness = 1.0
	material.cull_mode = BaseMaterial3D.CULL_DISABLED
	if glow > 0.0:
		material.emission_enabled = true
		material.emission = colour
		material.emission_energy_multiplier = glow
	quad.material = material
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.mesh = quad
	mm.instance_count = count
	mm.visible_instance_count = 0
	var node := MultiMeshInstance3D.new()
	node.name = label
	node.multimesh = mm
	node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	node.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	# Placed in world space every frame.
	node.top_level = true
	add_child(node)
	return node

func dusk() -> bool:
	return world != null and world.get("light") == "dusk"

func _process(delta: float) -> void:
	clock += delta
	var ear := Ambience.ear(self)
	if ear != Vector3.INF:
		listener = ear
	_moths()
	_midges(delta)

func _moths() -> void:
	var mm := moths.multimesh
	if not dusk():
		mm.visible_instance_count = 0
		moth_lamps = 0
		return
	var near: Array = []
	for lamp in lamps:
		if is_instance_valid(lamp) and lamp.is_visible_in_tree():
			var d := lamp.global_position.distance_to(listener)
			if d < MOTHS_WITHIN:
				near.append([d, lamp])
	near.sort_custom(func(a: Array, b: Array) -> bool: return a[0] < b[0])
	moth_lamps = mini(near.size(), MOTH_LAMPS)
	var index := 0
	for k in moth_lamps:
		var lamp: Node3D = near[k][1]
		var centre := lamp.global_position
		for m in MOTHS_EACH:
			var s := float(k * 13 + m * 7) + lamp.get_instance_id() % 97
			# Darting about the light on loops of their own, now and then out a little way and back.
			var t := clock * (1.6 + 0.3 * sin(s))
			var out := MOTH_RANGE * (0.45 + 0.55 * absf(sin(clock * 0.37 + s * 1.7)))
			var p := centre + Vector3(sin(t + s) * out, 0.15 * sin(t * 2.3 + s) + 0.05 * sin(t * 7.0 + s), cos(t * 1.3 + s * 0.5) * out)
			# The wings' flicker: the quad squeezed and opened quickly.
			var beat := 0.35 + 0.65 * absf(sin(clock * 38.0 + s * 3.0))
			mm.set_instance_transform(index, Transform3D(Basis.from_scale(Vector3(beat, 1.0, 1.0)), p))
			if index == 0:
				first_moth = p
				nearest_lamp = centre
			index += 1
	mm.visible_instance_count = index

func _midges(delta: float) -> void:
	var mm := midges.multimesh
	if not dusk():
		mm.visible_instance_count = 0
		midges_out = false
		swarm = Vector3.INF
		return
	swarm_since += delta
	if swarm == Vector3.INF or swarm_since > SWARM_STAYS or swarm.distance_to(listener) > SWARM_FROM.y * 2.0:
		swarm = _heath_near()
		swarm_since = 0.0
	midges_out = swarm != Vector3.INF
	if not midges_out:
		mm.visible_instance_count = 0
		return
	for k in MIDGES:
		var s := float(k) * 1.618
		# Each dances on its own quick loop inside the cloud, the cloud itself rising and falling a little.
		var p := swarm + Vector3(
			SWARM.x * sin(clock * (2.1 + fmod(s, 1.3)) + s * 3.1) * (0.4 + 0.6 * fmod(s * 7.3, 1.0)),
			SWARM.y * sin(clock * (3.3 + fmod(s, 0.9)) + s * 1.7) * 0.6 + 0.12 * sin(clock * 0.5),
			SWARM.z * cos(clock * (1.7 + fmod(s, 1.1)) + s * 2.3) * (0.4 + 0.6 * fmod(s * 3.7, 1.0)))
		mm.set_instance_transform(k, Transform3D(Basis.IDENTITY, p))
	mm.visible_instance_count = MIDGES

## A spot over the heath (moss underfoot: scripts/nordic/surfaces.gd) a few metres from you, out of the way of where
## you look straight ahead, or Vector3.INF if there is none near.
func _heath_near() -> Vector3:
	var surfaces = world.get("surfaces") if world else null
	if surfaces == null or not is_inside_tree():
		return Vector3.INF
	var space := get_world_3d().direct_space_state
	for attempt in 12:
		var angle := rng.randf() * TAU
		var d := rng.randf_range(SWARM_FROM.x, SWARM_FROM.y)
		var at := listener + Vector3(cos(angle) * d, 0.0, sin(angle) * d)
		var query := PhysicsRayQueryParameters3D.create(at + Vector3(0, 6.0, 0), at - Vector3(0, 12.0, 0))
		var hit := space.intersect_ray(query)
		if hit.is_empty() or surfaces.kind_at(hit) != "moss":
			continue
		return (hit["position"] as Vector3) + Vector3(0, SWARM_HEIGHT, 0)
	return Vector3.INF
