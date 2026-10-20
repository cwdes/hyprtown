extends Node3D
## Honest traces (docs/research/case_studies_life.md, action 11, §5.4): the world lived in from real records, each
## trace with a source record and a decay, so a glance answers "what changed while I was away" (VISION) and nothing is
## shown that the runtime didn't report.
##
##   trace                                       source record                                  decay
##   steam off the mug on Builder's first bench  a run of the hall's contractor, finished_at    thins over STEAM_SECONDS
##                                               (scripts/sidecar_client.gd runs)
##   the post's desk lamp left on                the mail desk's last read of the inbox,        full for LAMP_FULL, out by
##                                               status.checked_at (sidecar mail.py snapshot)   LAMP_SECONDS
##   damp footprints on boards and stone          a body's walk that a record started: a courier  dry in PRINT_DRY (faster
##                                               on an errand (scripts/couriers.gd: fetch, bring, in a gust: wind.gd)
##                                               return), a resident walking to its bench for a
##                                               running run, to Genesis with a question, Genesis
##                                               bringing its request (scripts/residents.gd)
##
## With no record there is no trace: no steam without a finished run, the lamp dark until the desk has read the inbox,
## no print from a stroll, an idle body or the player. Times are the records' own (UTC), so steam from a run that
## ended an hour ago is already gone when the world opens, and steam from one ten minutes ago is there, thinner.
## Sample versus real (scripts/provenance.gd, hci_thesis.md move 10): a trace from the offline test server or the
## labelled sample run is made in the sample look: the mug in unfired clay with SAMPLE chalked by it, the lamp's light
## chalk-white instead of warm, the prints pale chalk dust instead of damp.
##
## Runtime only (world.gd adds it to the Nordic Environment once the interiors are furnished):
##   var traces := NordicTraces.new()
##   environment.add_child(traces)
##   traces.setup(world)     # world: sidecar, interiors (rooms), couriers, residents, surfaces
const Provenance = preload("res://scripts/provenance.gd")
const Wind = preload("res://scripts/nordic/wind.gd")
const Kit = preload("res://scripts/nordic/interiors/interior_kit.gd")
const InteriorMesh = preload("res://scripts/nordic/interiors/interior_mesh.gd")
const Props = preload("res://scripts/nordic/props.gd")
const STEAM_SHADER := preload("res://shaders/nordic_steam.gdshader")
const DAMP_SHADER := preload("res://shaders/nordic_print_damp.gdshader")
const CHALK_SHADER := preload("res://shaders/nordic_print.gdshader")

## Whose runs warm the mug: the hall's contractor (scripts/nordic/interiors/builders_hall.gd contractor_id).
const HALL_CONTRACTOR := "builder"
## Steam off the mug for this long after a run finished, thinning all the way (seconds).
const STEAM_SECONDS := 25.0 * 60.0
## The mug in the hall's frame: on the plan chest by the door (builders_hall.gd CHEST), at its end nearest the door,
## where it is seen coming in.
const MUG_AT := Vector3(13.4, 0.9, 6.3)
const MUG_RADIUS := 0.042
const MUG_HEIGHT := 0.096
## The lamp on the post's stamp and sorting desk (by the west glass, looking out at the jetty): on at full for
## LAMP_FULL after the inbox was read, then dimming out by LAMP_SECONDS (each later read lights it again).
const LAMP_FULL := 4.0 * 60.0
const LAMP_SECONDS := 20.0 * 60.0
const DESK_PROP := "sorting_desk"
const DESK_AT := Vector3(-3.08, 0.0, -2.1)
const DESK_YAW := -PI / 2
const LAMP_PROP := "brass_lamp"
const LAMP_ENERGY := 0.9
const LAMP_REACH := 2.6
## Footprints: at most PRINTS at once (the oldest dries first), a stride of STRIDE times the body's height apart,
## alternating feet FOOT_GAP either side of the line walked; dry in PRINT_DRY seconds in still air, up to GUST_DRY
## times faster in a full gust. Only where a print shows: boards, oak floors, concrete and rock (not moss or gravel).
const PRINTS := 192
const STRIDE := 0.42
const FOOT_GAP := 0.09
const PRINT_SIZE := Vector2(0.105, 0.27)
const PRINT_DRY := 240.0
const GUST_DRY := 2.2
const PRINTS_ON := ["boards", "wood", "concrete", "rock"]
## Which walks a record started (couriers.gd and residents.gd states).
const ERRAND_STATES := ["fetch", "bring", "return"]
const RESIDENT_STATES := ["work", "busy", "visit", "ask", "bring"]
## How often the slower traces look at their records and the prints' wetness is written (seconds).
const TICK := 0.5

var world: Node
var sidecar: Node
## The current UTC time in seconds (tests and the motion review set it).
var now: Callable = func() -> float: return Time.get_unix_time_from_system()

## What each trace shows now, and from which record (for tests and anyone curious).
var steam := 0.0
var steam_run := ""
var steam_sample := false
var lamp := 0.0
var lamp_read := ""
var lamp_sample := false
## The prints: [{xform, wet, sample, who}], oldest first.
var prints: Array[Dictionary] = []
## Bodies a review tool walks for a sample picture (tools/film_view.gd --force=traces): always drawn as samples, chalk.
var demo := {}

var _mug: Node3D
var _mug_material: Material
var _mug_clay: Material
var _sample_tag: Label3D
var _steam: MeshInstance3D
var _steam_material: ShaderMaterial
var _lamp_root: Node3D
var _lamp_light: OmniLight3D
var _lamp_glow: StandardMaterial3D
## The lamp prop's own lit shade(s), and how bright each was made.
var _shades: Array[BaseMaterial3D] = []
const SHADE_ENERGY := 1.6
## The damp prints (darkening what is under them) and a sample's chalk ones, a MultiMesh each.
var _prints: MultiMeshInstance3D
var _chalk: MultiMeshInstance3D
var _walkers := {}       # body -> [last position, metres since the last print, left foot next]
var _tick := 0.0

func _init() -> void:
	name = "Traces"

func setup(owner_world: Node) -> void:
	world = owner_world
	sidecar = world.get("sidecar") if world else null
	var interiors = world.get("interiors") if world else null
	var rooms: Dictionary = interiors.rooms if interiors != null else {}
	if rooms.has("builders_hall"):
		_build_mug(rooms["builders_hall"])
	if rooms.has("correspondent_post"):
		_build_lamp(rooms["correspondent_post"])
	_build_prints()
	if sidecar != null:
		sidecar.run_changed.connect(func(_run): refresh())
		sidecar.mail_changed.connect(func(_mail): refresh())
		sidecar.state_changed.connect(func(_state, _detail): refresh())
	refresh()

# ---- the records -----------------------------------------------------------------------------------------------------

## Reads the records again and sets each trace (every TICK as well, as the decays run on the clock).
func refresh() -> void:
	var t: float = now.call()
	# The mug: the hall contractor's newest run, if it has finished.
	var run: Dictionary = sidecar.latest_run(HALL_CONTRACTOR) if sidecar != null else {}
	steam = 0.0
	steam_run = ""
	var finished := str(run.get("finished_at", "") if run.get("finished_at") != null else "")
	if not run.is_empty() and str(run.get("status", "")) != "running" and finished.length() >= 19:
		var age := t - seconds(finished)
		if age >= -60.0 and age < STEAM_SECONDS:
			steam_run = str(run.get("id", ""))
			# Thinning all the way, a little faster at first: half as much a third of the way through.
			steam = pow(clampf(1.0 - maxf(age, 0.0) / STEAM_SECONDS, 0.0, 1.0), 1.6)
			steam_sample = Provenance.is_sample(sidecar, run)
	# The lamp: the mail desk's last read, on the terms the mail room and the Mail tab use (an inbox that was read, on
	# a desk that is on and set up).
	lamp = 0.0
	lamp_read = ""
	var mail: Dictionary = sidecar.get("mail") if sidecar != null and sidecar.get("mail") is Dictionary else {}
	var status: Dictionary = mail.get("status", {})
	var checked := str(status.get("checked_at", ""))
	if checked.length() >= 19 and str(status.get("state", "")) not in ["", "off", "not_set_up", "no_password"]:
		var age := t - seconds(checked)
		if age >= -60.0 and age < LAMP_SECONDS:
			lamp_read = checked
			lamp = 1.0 if age <= LAMP_FULL else 1.0 - smoothstep(LAMP_FULL, LAMP_SECONDS, age)
			lamp_sample = bool(status.get("sample", false)) or Provenance.is_sample(sidecar)
	_show()

## An ISO time from the server (UTC) in seconds.
static func seconds(iso: String) -> float:
	return float(Time.get_unix_time_from_datetime_string(iso.left(19)))

func _show() -> void:
	if _mug != null:
		_steam.visible = steam > 0.002
		_steam_material.set_shader_parameter("amount", steam)
		# The mug itself stays (a mug on a bench claims nothing); a sample run's is unfired clay, chalked SAMPLE.
		var sample := steam_run != "" and steam_sample
		(_mug.get_node("Mug") as MeshInstance3D).material_override = _mug_clay if sample else null
		_sample_tag.visible = sample
	if _lamp_root != null:
		var colour := Provenance.CHALK_LIGHT if lamp_sample else Kit.WARM
		_lamp_light.visible = lamp > 0.002
		_lamp_light.light_color = colour
		_lamp_light.light_energy = LAMP_ENERGY * lamp
		_lamp_glow.emission = colour
		_lamp_glow.emission_energy_multiplier = 3.0 * lamp
		for shade in _shades:
			shade.emission = colour
			shade.emission_energy_multiplier = SHADE_ENERGY * lamp

# ---- the mug and its steam -------------------------------------------------------------------------------------------

func _build_mug(hall: Node3D) -> void:
	_mug = Node3D.new()
	_mug.name = "Mug"
	_mug.position = MUG_AT
	hall.add_child(_mug)
	var m := InteriorMesh.new()
	m.cylinder("ceramic", Vector3.ZERO, MUG_RADIUS, MUG_HEIGHT, 18, Transform3D.IDENTITY, false, true)
	# The rim, and the coffee just under it.
	m.ring("ceramic", Vector3(0, MUG_HEIGHT, 0), MUG_RADIUS, MUG_RADIUS - 0.004, 18)
	m.ring("graphite", Vector3(0, MUG_HEIGHT - 0.006, 0), MUG_RADIUS - 0.003, 0.0, 18)
	# A handle toward the aisle.
	m.box("ceramic", Vector3(-0.007, 0.022, -MUG_RADIUS - 0.024), Vector3(0.007, 0.03, -MUG_RADIUS + 0.004))
	m.box("ceramic", Vector3(-0.007, 0.07, -MUG_RADIUS - 0.024), Vector3(0.007, 0.078, -MUG_RADIUS + 0.004))
	m.box("ceramic", Vector3(-0.007, 0.022, -MUG_RADIUS - 0.032), Vector3(0.007, 0.078, -MUG_RADIUS - 0.022))
	m.commit(_mug, "Mug", false)
	_mug_clay = Provenance.material("dish", true)
	_sample_tag = Provenance.write(_mug, Provenance.SAMPLE_WORDS, Vector3(0.0, 0.002, -0.11), 0.0, true, 0.0009, -PI / 2)
	_sample_tag.name = "SampleTag"
	_sample_tag.visible = false
	_steam_material = ShaderMaterial.new()
	_steam_material.shader = STEAM_SHADER
	_steam = MeshInstance3D.new()
	_steam.name = "Steam"
	var card := QuadMesh.new()
	card.size = Vector2(1.0, 1.0)
	card.center_offset = Vector3(0, 0.5, 0)
	_steam.mesh = card
	_steam.material_override = _steam_material
	_steam.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	# 22 cm wide (the wisps wander as they rise), up to 28 cm off the rim.
	_steam.scale = Vector3(0.22, 0.28, 1.0)
	_steam.position = Vector3(0, MUG_HEIGHT - 0.005, 0)
	_steam.custom_aabb = AABB(Vector3(-0.6, 0.0, -0.6), Vector3(1.2, 1.2, 1.2))
	_steam.visible = false
	_mug.add_child(_steam)

# ---- the post's desk lamp --------------------------------------------------------------------------------------------

func _build_lamp(post: Node3D) -> void:
	var desk := Transform3D(Basis(Vector3.UP, DESK_YAW), DESK_AT)
	# Toward the desk's back corner (its back is toward the glass), on its working top where it is there.
	var box := _prop_box(DESK_PROP)
	var spot := Vector2(box.position.x + 0.22, box.end.z - 0.2) if box.size != Vector3.ZERO else Vector2(-0.43, 0.11)
	var corner := Vector3(spot.x, _top_at(DESK_PROP, spot, 0.76), spot.y)
	_lamp_root = Node3D.new()
	_lamp_root.name = "DeskLamp"
	_lamp_root.transform = desk * Transform3D(Basis(Vector3.UP, PI * 0.85), corner)
	post.add_child(_lamp_root)
	_lamp_glow = Kit.emissive(Kit.WARM, 0.0, Color(0.95, 0.9, 0.82))
	var m := InteriorMesh.new()
	var shades := {}
	var bulb := Vector3(0, 0.36, 0.0)
	if not m.prop(LAMP_PROP, Transform3D.IDENTITY):
		# No prop file: a small brass lamp of our own (a base, a stem and a shade).
		m.cylinder("brass", Vector3.ZERO, 0.07, 0.02, 16)
		m.box("brass", Vector3(-0.006, 0.02, -0.006), Vector3(0.006, 0.38, 0.006))
		m.cylinder("brass", Vector3(0, 0.32, 0), 0.1, 0.1, 18, Transform3D.IDENTITY, true, false, 0.05)
	else:
		var markers: Dictionary = Props.parts(LAMP_PROP)["markers"]
		if markers.has("Marker_Light"):
			bulb = (markers["Marker_Light"] as Transform3D).origin
		# The prop's own lit shade glows only when the record lights it: its emission is the trace's.
		for key: String in m.plain:
			var source = Props.material(key, m.plain[key])
			if source is BaseMaterial3D and (source as BaseMaterial3D).emission_enabled:
				var shade := (source as BaseMaterial3D).duplicate() as BaseMaterial3D
				shade.emission_energy_multiplier = 0.0
				shades[key] = shade
				_shades.append(shade)
	m.commit(_lamp_root, "Lamp", false, shades)
	# The bulb's glow, under its shade: what is seen lit from the room.
	var glow := MeshInstance3D.new()
	glow.name = "Bulb"
	var sphere := SphereMesh.new()
	sphere.radius = 0.022
	sphere.height = 0.044
	sphere.radial_segments = 12
	sphere.rings = 6
	glow.mesh = sphere
	glow.material_override = _lamp_glow
	glow.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	glow.position = bulb
	_lamp_root.add_child(glow)
	# Its own light, not one of the room's (Kit.lamp() lights follow the world's light table, and `LampLight` is the name
	# the outdoor lamps go by): only the record sets it.
	_lamp_light = OmniLight3D.new()
	_lamp_light.name = "DeskLight"
	_lamp_light.position = bulb - Vector3(0, 0.04, 0)
	_lamp_light.light_color = Kit.WARM
	_lamp_light.light_indirect_energy = Kit.LAMP_BOUNCE
	_lamp_light.omni_range = LAMP_REACH
	_lamp_light.omni_attenuation = 1.0
	Kit.fade(_lamp_light)
	_lamp_light.visible = false
	_lamp_root.add_child(_lamp_light)

## The height of a prop's highest upward face over `spot` (x, z in its own frame), within a few centimetres of it, or
## `fallback` when there is none (a desk's top under a lamp, not its hutch behind).
static func _top_at(prop: String, spot: Vector2, fallback: float) -> float:
	var top := -INF
	for entry: Array in Props.parts(prop)["meshes"]:
		var mesh: Mesh = entry[0]
		var xform: Transform3D = entry[1]
		for surface in mesh.get_surface_count():
			var arrays := mesh.surface_get_arrays(surface)
			var vertices: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
			var normals: PackedVector3Array = arrays[Mesh.ARRAY_NORMAL]
			for i in vertices.size():
				var v := xform * vertices[i]
				if Vector2(v.x, v.z).distance_to(spot) < 0.12 and (xform.basis * normals[i]).y > 0.9:
					top = maxf(top, v.y)
	return top if top > 0.2 else fallback

## A prop's bounds in its own frame (zero size when the file is missing).
static func _prop_box(prop: String) -> AABB:
	var made: Dictionary = Props.parts(prop)
	var box := AABB()
	var first := true
	for entry: Array in made["meshes"]:
		var part := (entry[1] as Transform3D) * (entry[0] as Mesh).get_aabb()
		box = part if first else box.merge(part)
		first = false
	return box

# ---- footprints ------------------------------------------------------------------------------------------------------

func _build_prints() -> void:
	_prints = _print_layer("Prints", DAMP_SHADER)
	_chalk = _print_layer("ChalkPrints", CHALK_SHADER)

func _print_layer(label: String, shader: Shader) -> MultiMeshInstance3D:
	var material := ShaderMaterial.new()
	material.shader = shader
	var card := PlaneMesh.new()
	card.size = PRINT_SIZE
	var multimesh := MultiMesh.new()
	multimesh.transform_format = MultiMesh.TRANSFORM_3D
	multimesh.use_custom_data = true
	multimesh.mesh = card
	multimesh.instance_count = PRINTS
	multimesh.visible_instance_count = 0
	var layer := MultiMeshInstance3D.new()
	layer.name = label
	layer.multimesh = multimesh
	layer.material_override = material
	layer.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(layer)
	return layer

## The bodies on a walk a record started, with whether that record is a sample: {body: sample}.
func record_walks() -> Dictionary:
	var walking := {}
	var couriers = world.get("couriers") if world else null
	if couriers != null and couriers.has_method("carriers"):
		for c in couriers.carriers():
			if c.state in ERRAND_STATES and is_instance_valid(c.node):
				walking[c.body if is_instance_valid(c.body) else c.node] = Provenance.is_sample(sidecar)
	var residents = world.get("residents") if world else null
	if residents != null and residents.get("residents") is Dictionary:
		for id: String in residents.residents:
			var r = residents.residents[id]
			if r.state in RESIDENT_STATES and is_instance_valid(r.body) and not walking.has(r.body):
				var run: Dictionary = sidecar.latest_run(id) if sidecar != null and r.state in ["work", "busy"] else {}
				walking[r.body] = Provenance.is_sample(sidecar, run)
	for body in demo:
		if is_instance_valid(body):
			walking[body] = true
	return walking

func _physics_process(delta: float) -> void:
	if world == null:
		return
	walk(record_walks())
	_tick -= delta
	if _tick <= 0.0:
		_tick = TICK
		_dry(TICK)
		refresh()

## Follows the bodies on a walk a record started ({body: sample}, as record_walks() gives) a tick on: a print at each
## step on a surface that shows one.
func walk(walking: Dictionary) -> void:
	for body in _walkers.keys():
		if not walking.has(body) or not is_instance_valid(body):
			_walkers.erase(body)
	for body: Node3D in walking:
		var p := body.global_position
		var state: Array = _walkers.get(body, [p, 0.0, true])
		var was: Vector3 = state[0]
		var step := Vector2(p.x - was.x, p.z - was.z)
		state[0] = p
		# Carried or put down (a jump in place), or standing: no step.
		if step.length() > 1.5 or step.length() < 0.0005:
			_walkers[body] = state
			continue
		state[1] = float(state[1]) + step.length()
		var height := float(body.get("height")) if body.get("height") else 1.75
		var stride := STRIDE * height
		if float(state[1]) >= stride:
			state[1] = float(state[1]) - stride
			var heading := step.normalized()
			_tread(Vector3(p.x, p.y, p.z), heading, bool(state[2]), walking[body], body)
			state[2] = not bool(state[2])
		_walkers[body] = state

## A print where a foot comes down: on the surface under it, along the way walked, if the surface shows one.
func _tread(at: Vector3, heading: Vector2, left: bool, sample: bool, body: Node3D) -> void:
	# Facing +Z, the left foot is on +X.
	var side := Vector3(heading.y, 0.0, -heading.x) * (FOOT_GAP if left else -FOOT_GAP)
	var foot := at + side
	var query := PhysicsRayQueryParameters3D.create(foot + Vector3(0, 0.4, 0), foot - Vector3(0, 0.4, 0))
	if body is CollisionObject3D:
		query.exclude = [(body as CollisionObject3D).get_rid()]
	var hit := get_world_3d().direct_space_state.intersect_ray(query)
	if hit.is_empty():
		return
	var surfaces = world.get("surfaces") if world else null
	var kind: String = surfaces.kind_at(hit) if surfaces != null and surfaces.has_method("kind_at") else "rock"
	if kind not in PRINTS_ON:
		return
	var up: Vector3 = hit["normal"]
	var forward := Vector3(heading.x, 0.0, heading.y)
	forward = (forward - up * forward.dot(up)).normalized()
	var right := up.cross(forward).normalized()
	# The card's +Z (UV y from 0 at its -Z edge) runs heel to toe: its -Z is the heel.
	var basis := Basis(right, up, forward)
	var xform := Transform3D(basis, (hit["position"] as Vector3) + up * 0.004)
	prints.append({"xform": xform, "wet": 1.0, "sample": sample, "left": left, "seed": randf(), "kind": kind,
		"who": str(body.get("contractor_id")) if body.get("contractor_id") != null else str(body.name)})
	if prints.size() > PRINTS:
		prints.pop_front()
	_write_prints()

## The prints dry: faster where a gust blows over them (the wind's twin, at each print).
func dry(seconds_passed: float) -> void:
	_dry(seconds_passed)

func _dry(seconds_passed: float) -> void:
	if prints.is_empty():
		return
	var kept: Array[Dictionary] = []
	for entry in prints:
		var p: Vector3 = (entry["xform"] as Transform3D).origin
		var rate := 1.0 + (GUST_DRY - 1.0) * Wind.gust_now(Vector2(p.x, p.z))
		entry["wet"] = float(entry["wet"]) - seconds_passed * rate / PRINT_DRY
		if float(entry["wet"]) > 0.0:
			kept.append(entry)
	prints = kept
	_write_prints()

func _write_prints() -> void:
	var counts := {_prints: 0, _chalk: 0}
	for entry: Dictionary in prints:
		var layer: MultiMeshInstance3D = _chalk if entry["sample"] else _prints
		var index: int = counts[layer]
		counts[layer] = index + 1
		layer.multimesh.set_instance_transform(index, entry["xform"])
		# The card's UV y runs from its -Z edge, so the heel (UV y 0) is behind.
		layer.multimesh.set_instance_custom_data(index, Color(float(entry["wet"]), 1.0 if entry["sample"] else 0.0,
			1.0 if entry["left"] else 0.0, float(entry["seed"])))
	for layer: MultiMeshInstance3D in counts:
		layer.multimesh.visible_instance_count = counts[layer]
