extends Node3D
## The Mason's hall, the Well (DECISIONS 193): the place where the world itself is made, measured and changed,
## furnished in the Nordic shell (assets/nordic/buildings/builders_hall.glb, tools/blender/nordic_builders_hall.py)
## for the work the Mason does: editing the world's own code, running its checks, merging on its own with
## before-and-after pictures and Undo (DECISIONS 160, 165, 170), soon building new buildings for its plots.
##   - the bar at the door end, short and full: the long oak table down its middle (the job card propped on it), the
##     press where a change is committed against the partition, the plan chest by the door (the mug, the armillary
##     sphere); the agent screen on the end wall by the door (DECISIONS 123) and the work board in the glass;
##   - then the threshold: the ceiling lifts from 4.2 to 7.7 m and the light changes, cool daylight down through the
##     rooflight onto the world in the middle of the floor: the map at 1:18 (scripts/nordic/world_map.gd, made from the
##     world at every bake, its own table baked with it) in a concrete well with an oak rim at waist height, the fjord's
##     face a low relief at its far end; on it, from records only, a pin where each agent is (on the roof over whoever
##     is indoors) and a home's windows lit while the runtime reports its agent at work (WorkSigns, DECISIONS 167), the
##     grant pieces only while the world shows them;
##   - under the loft along the back wall, the Mason's standing desk with its console, and shelving with the studio's
##     library, rolled drawings and card models; on the loft (3.6 m, up the stair along the far end) three drafting
##     boards, overlooking the well; the gantry across the well from the loft to the front glass, where the
##     world is seen as its Plan view sees it;
##   - at the far end, between the stair and the well, a lounge chair turned to the channel, and the samples of what the
##     world is made of (concrete, oak, glass, copper, granite) round a plaster capital on a low plinth; the stair's foot
##     (set back from the glass, loft_stair()) and the way to it along the glass and from the well's walkway are kept
##     clear (STAIR_CLEAR).
## The oak floor carries the room's warm pools.
##
## Nothing here is placed from the map's script constants: the map's node (the bake's WorldMap, found beside this
## interior) says where it is and how big (its transform and `area`, `scale`, `rim_top` metadata), and everything
## added to it (pins, lit windows, grant pieces, the Mason's rim) is placed from that node,
## so a stale bake can only be out of date, never apart from its table (DECISIONS 193). A disagreement with the
## script's own idea of the map is logged. Nothing here moves or lights for work the runtime has not reported.
const Kit = preload("res://scripts/nordic/interiors/interior_kit.gd")
const InteriorMesh = preload("res://scripts/nordic/interiors/interior_mesh.gd")
const Books = preload("res://scripts/nordic/interiors/books.gd")
const WorldMap = preload("res://scripts/nordic/world_map.gd")
const WorkSigns = preload("res://scripts/nordic/work_signs.gd")

## The shell (tools/blender/nordic_builders_hall.py): the bar from SPLIT to the door end, the well room beyond; the
## back wall's inner face; the loft's floor and front edge; the bar's ceiling and the well room's roof.
const SPLIT := 7.5
const BACK := 7.0
const LOFT := 3.6
const LOFT_Z := 3.6
const BAR_CEILING := 3.4
const TALL := 7.7
## The hall's floor inside the glass, the back wall and the end walls (x, z).
const FLOOR := Rect2(-14.7, -4.93, 29.4, 11.9)
## The Mason's standing desk at the well's east rim, facing the world (hall_routine.gd's console stands on it): oak on
## black steel. Drawn in its own frame (DESK, its console along its +Z edge) and turned by DESK_XFORM to stand at
## DESK_AT with its console toward -X, the map. The plan chest beside it (CHEST_RIM) and its stool.
const BENCH_TOP := 0.9
const DESK := Rect2(3.0, 6.2, 2.2, 0.8)
const DESK_AT := Vector3(5.1, 0.0, 1.6)
const DESK_YAW := -PI / 2
static var DESK_XFORM := Transform3D(Basis(Vector3.UP, DESK_YAW), DESK_AT - Basis(Vector3.UP, DESK_YAW) * Vector3(DESK.get_center().x, 0.0, DESK.get_center().y))
const CHEST_RIM := Rect2(4.3, -1.5, 1.5, 0.98)
const DESK_STOOL := Vector3(6.3, 0.0, 2.75)
## The plan shelves in the bar, between the long table and the back wall: a low oak run of rolled drawings.
const SHELVES := Rect2(8.5, 2.4, 3.2, 0.42)
## The long table freestanding down the bar's middle, in line with the doorway (the Mason's job card stands on it by
## the press, interiors.gd JOB_CARDS): oak on black steel, a shelf under it with the studio's boxes of samples.
const BAR_TABLE := Rect2(8.6, -0.9, 3.6, 1.0)
## The three drafting boards on the loft, against the back wall, each tilted toward the well, the first nearest the
## door. BOARD_Z: the board's room edge and its wall edge.
const BOARD_X: Array[float] = [-5.6, -8.4, -11.2]
const BOARD_Z := Vector2(5.9, 6.7)
## Fallback lamp points (the shell's Lamp_1..7) when the interior stands without its shell.
const LAMPS := [Vector3(12.0, 3.1, -0.6), Vector3(9.0, 3.1, -0.6), Vector3(0.0, 6.4, 1.0), Vector3(-6.5, 6.6, 1.0),
	Vector3(-12.0, 6.4, 1.0), Vector3(-3.0, 3.1, 5.4), Vector3(-10.5, 3.1, 5.4)]
## The agent screen (scripts/browser/agent_screen.gd, DECISIONS 123: the selected run's change and preview, from its
## records): a 75-inch panel hung on the bar's end wall by the door, facing down the bar; read from the stool set
## AGENT_STOOL m in front of it, or standing there. Its glass's centre (hall frame; the end wall's face is x 14.7),
## and which way it faces (yaw: 0 faces +Z, -PI/2 faces -X).
const AGENT_SCREEN_AT := Vector3(14.696, 1.5, 1.5)
const AGENT_SCREEN_YAW := -PI / 2
const AGENT_STOOL := 1.8
## The partition across the bar behind the plan shelves (oak-clad, to 2.6 m, PARTITION_Z its front face): the press
## stands at its door end, and the back of the bar behind it is the store (the plan chest).
const PARTITION := Rect2(7.9, 3.6, 3.7, 0.3)
const PARTITION_TOP := 2.6
## The press at the partition's door end, where a change is committed (hall_routine.gd stamps the slip on its platen).
const PRESS := Vector3(12.4, 0.0, 3.1)
const PRESS_TOP := 1.0
## The plan chest by the door (the mug's place, traces.gd; the armillary sphere on it).
const CHEST := Rect2(13.0, 6.0, 1.5, 0.98)
## The samples' plinth at the far end, its long side along the end wall, between the stair and the well's walkway: big
## enough to hold every sample (assets/nordic/props/stats.json: material_samples spans 2.4 by 2.1 m round the capital;
## on the old 1.3 by 0.9 m block by the stair's foot they hung off its edges round the stair's foot).
const SAMPLES := Vector3(-11.35, 0.0, 1.9)
const SAMPLES_TOP := 0.42
const SAMPLES_SIZE := Vector2(2.6, 2.24)
const SAMPLES_YAW := PI / 2
## The lounge chair at the far end, turned out to the channel.
const LOUNGE := Vector3(-10.3, 0.0, -0.5)
## The floor the loft stair's foot needs clear (hall frame, x and z): the open floor between the glass and its foot
## (the stair along the far end wall, x -14.5 to -13.4, from STAIR_FOOT_Z) and the way to it along the glass and from
## the well's walkway.
const STAIR_CLEAR := Rect2(-14.7, -4.93, 4.0, 3.2)
## The loft stair set back from the glass (loft_stair(); its foot used to face the glass 0.43 m off it,
## a cramped way on): the shell's flight (tools/blender/nordic_builders_hall.py: 1.1 m wide, treads x -14.5 to -13.4
## from z -4.5, 20 risers of 0.18 on 0.27 to the loft's return at z 0.9, 3.6 up) as it was, same width and pitch,
## moved STAIR_SET_BACK treads up the far end: its first step from z -4.5 to -4.23, so 0.70 m of open floor lies
## between the glass (its inner face z -4.93) and it, not 0.43. One tread is as far as it goes at the shell's pitch:
## tools/walk_probe.gd's "up the loft stair" (z -1.8) counts only 1.5 m up. Its head lands that much further along the
## return (z 0.9 to 1.17), whose first part over the flight goes. The shell's flight, its rail and that part of the
## return go from its meshes and colliders (STAIR_SHELL and STAIR_OLD_RAIL: triangles with every corner inside; those
## all past z 3.5 are the loft's front rail and stay) and are drawn again here.
const STAIR_X := Vector2(-14.5, -13.4)
const STAIR_RISERS := 20
const STAIR_RISE := 0.18
const STAIR_RUN := 0.27
const STAIR_SET_BACK := 1
const STAIR_FOOT_Z := -4.5 + STAIR_SET_BACK * STAIR_RUN
const LOFT_FLOOR := 3.6
const LOFT_RETURN_X := -13.4
const LOFT_EDGE_Z := 3.6
const LOFT_FRONT_Z := 3.57
const STAIR_SHELL := AABB(Vector3(-14.72, -0.5, -4.6), Vector3(1.36, 8.6, 8.25))
const STAIR_OLD_RAIL := AABB(Vector3(-13.47, -0.5, -5.7), Vector3(0.11, 8.6, 9.35))
const STAIR_OLD_KEEP_Z := 3.5
const STAIR_RAIL := 1.05
## The way in at the door (the shell's DOOR, x 11.5 to 13.0, in the glass line at z -5.0) and on into the bar: nothing
## stands here.
const DOOR_CLEAR := Rect2(11.3, -4.93, 1.9, 2.5)
## The room's light (lamps()): the bar's downlights faint, warm pools over the table, the press and the chest; the well
## room lit by the sky through the rooflight (a shadowing light straight down on the world, the sky's share of the
## light, so it goes with the day) and three spots in the rooflight's reveal (the lamps' share, so the world is lit at
## dusk); the clerestory's cool wash; pools under the loft; the building's own lights low as a fill.
const AISLE_ENERGY := 0.3
const POOL_ENERGY := 2.0
const POOL_ANGLE := 36.0
const SKY_ENERGY := 7.0
const WELL_LAMP_ENERGY := 3.2
const BUILDING_LIGHT := 0.15
const GLASS_GAIN := 0.1
const FLOOR_BOUNCE := 0.35
## A cleaner white than the room's lamps (about 4300 K), so the model shows its true colours.
const TABLE_WHITE := Color(1.0, 0.92, 0.82)
## A home's windows on the map while the runtime reports its agent at work (WorkSigns' `busy`).
const WINDOW_GLOW := Color(1.0, 0.72, 0.42)
const WINDOW_ENERGY := 3.0
## How often the map's overlays are read again (seconds): the agents' pins, the lit windows, the grant pieces.
const OVERLAY_EVERY := 0.25
const STATUS_EVERY := 1.0

var sidecar: Node
var world: Node3D
## Who is where (the world's scripts/residents.gd, by contractor id): the agents' bodies, for their pins.
var residents: Node
var shell_root: Node3D
var triangles := 0
## The Blender props furnishing it (assets/nordic/props/), by name: how many of each.
var props_used := {}
## Furniture colliders [centre, size, yaw] (Kit.colliders).
var boxes := []
## The map in the well (the bake's Environment/Buildings/BuildersHall/WorldMap; null where the hall stands without
## the baked world, a preview), its frame as the bake laid it (map_area, map_scale, rim_top: from its metadata, never
## from the script), its pins by agent id, and the homes lit now (building names).
var map: Node3D
var map_area := Rect2()
var map_scale := 0.025
var rim_top := 0.95
var pins := {}
var lit_homes: Array[String] = []
var _glow: StandardMaterial3D
var _overlay_clock := 0.0
var _status_clock := 0.0

func _ready() -> void:
	shell_root = Kit.shell(self)
	Kit.dress_shell(shell_root)
	loft_stair()
	find_map()
	# The floor is the shell's oak (DECISIONS 193: the dark polished overlay read as a garage).
	var m := InteriorMesh.new()
	desk(m)
	for x in BOARD_X:
		board(m, x)
	bar_table(m)
	shelving(m)
	plan_chest(m, CHEST, true)
	plan_chest(m, CHEST_RIM, false)
	plan_shelves(m)
	partition(m)
	press(m)
	samples(m)
	# The stool from which the agent screen is used seated: in front of it, facing it (a seat that faces a screen offers
	# it, scripts/seating/seating.gd); another at the desk.
	var stool := agent_stool_spot()
	Kit.place_prop(m, boxes, "shop_stool", stool, Kit.yaw_towards(stool, AGENT_SCREEN_AT))
	Kit.place_prop(m, boxes, "shop_stool", DESK_STOOL, Kit.yaw_towards(DESK_STOOL, DESK_AT))
	# A chair by the glass at the far end, turned out to the channel and the main island: the hall's own view
	# (art_direction.md action 7), where its resident sits when it is not at work.
	Kit.place_prop(m, boxes, "lounge_chair", LOUNGE, Kit.yaw_towards(LOUNGE, Vector3(-12.4, 0.0, -10.0)))
	triangles += m.triangles()
	props_used = m.props_used
	m.commit(self, "Furniture", true, {"copper": copper(), "stoneware": plain(Color(0.34, 0.32, 0.29), 0.6),
		"aluminium": metal(Color(0.72, 0.73, 0.74)), "iron": plain(Color(0.12, 0.12, 0.125), 0.5)})
	lamps()
	Kit.colliders(self, boxes)

# ---- the map in the well ----------------------------------------------------------------------------------------------

## Finds the bake's map (beside this interior under the hall) and takes its frame from it; lays the overlays on it.
## Without the baked world (a preview) the well is bare.
func find_map() -> void:
	var parent := get_parent()
	map = parent.get_node_or_null("WorldMap") as Node3D if parent else null
	if map == null:
		return
	map_area = map.get_meta("area", WorldMap.AREA)
	map_scale = float(map.get_meta("scale", WorldMap.SCALE))
	rim_top = float(map.get_meta("rim_top", map.position.y + WorldMap.RIM_OVER_SEA))
	if map_area != WorldMap.AREA or not is_equal_approx(map_scale, WorldMap.SCALE):
		push_warning("The Mason's map was baked at %s, 1:%d; the code now says %s, 1:%d. Following the bake (rebuild the world to catch up)." % [
			map_area, roundi(1.0 / map_scale), WorldMap.AREA, roundi(1.0 / WorldMap.SCALE)])
	_glow = Kit.emissive(WINDOW_GLOW, WINDOW_ENERGY, Color(0.5, 0.42, 0.32))
	for piece in map.get_children():
		if String(piece.name).begins_with("Grant_"):
			piece.visible = false   # until the world shows the piece (overlays())
	overlays()
	statuses()

## A world point (the Environment's frame) in the map's own units, as the bake laid it (world_map.gd to_table(), with
## the baked area and scale).
func to_map(world_point: Vector3) -> Vector3:
	var centre := map_area.get_center()
	return Vector3((world_point.x - centre.x) * map_scale, world_point.y * map_scale, (world_point.z - centre.y) * map_scale)

## The model's edge in the hall's frame (x, z), from the baked map.
func map_edge() -> Rect2:
	var size := map_area.size * map_scale
	return Rect2(map.position.x - size.x * 0.5, map.position.z - size.y * 0.5, size.x, size.y)

## Hall-frame points to look the map over by (the Mason's checks): the top of each building on it, else the well's.
func map_parts() -> Array[Vector3]:
	var parts: Array[Vector3] = []
	if map != null and map.has_meta("places"):
		var places: Dictionary = map.get_meta("places")
		for name: String in places:
			parts.append(map.position + (places[name] as Vector3) + Vector3(0, 0.03, 0))
	if parts.is_empty():
		var centre := well_centre()
		for k in 5:
			parts.append(centre + Vector3((k - 2) * 0.3, 0.05, (k % 3 - 1) * 0.6))
	return parts

## The well's middle at its rim's height (hall frame): the map's place, else the shell's marker, else where the
## shell puts its well.
func well_centre() -> Vector3:
	if map != null:
		return Vector3(map.position.x, rim_top, map.position.z)
	return Kit.marker(self, shell_root, "Marker_ModelPlinth", Transform3D(Basis.IDENTITY, Vector3(-6.5, 0.95, 1.0))).origin

## Where the Mason stands to lean over the world (the rim's back side, facing the glass across the well) and where
## its hands go on the rim. Both from the map.
func rim_stand() -> Vector3:
	var outer := rim_outer()
	return Vector3(outer.get_center().x, 0.0, outer.end.y + 0.32)

func rim_edge() -> Vector3:
	var outer := rim_outer()
	return Vector3(outer.get_center().x, rim_top, outer.end.y - 0.1)

## The oak rim's outer edge in the hall's frame (x, z): the bake's `rim_outer` (from the shell's Marker_WellOuter_A/B),
## else the model's edge grown by the well's clearance and parapet.
func rim_outer() -> Rect2:
	if map != null and map.has_meta("rim_outer"):
		return map.get_meta("rim_outer")
	var edge := map_edge() if map != null else Rect2(-8.3, -0.45, 3.6, 2.35)
	return edge.grow(0.55)

## The gantry over the well (the shell's Marker_Gantry: its middle at the loft's height): where the Mason stands on it
## to look the world over, by its rail on the door side, and the rail it leans on (hall frame).
func gantry_stand() -> Vector3:
	var gantry := Kit.marker(self, shell_root, "Marker_Gantry", Transform3D(Basis.IDENTITY, Vector3(-1.6, LOFT, 0.5))).origin
	return Vector3(gantry.x, gantry.y, gantry.z + 0.05)

func gantry_rail() -> Vector3:
	var gantry := Kit.marker(self, shell_root, "Marker_Gantry", Transform3D(Basis.IDENTITY, Vector3(-1.6, LOFT, 0.5))).origin
	return Vector3(gantry.x, gantry.y + 1.05, gantry.z - 0.22)

## The world this hall stands in (interiors.gd): its agents' bodies, for the pins on the map.
func watch_world(owner_world: Node3D) -> void:
	world = owner_world
	residents = world.get("residents")
	overlays()

func _process(delta: float) -> void:
	if map == null:
		return
	_overlay_clock += delta
	_status_clock += delta
	if _overlay_clock >= OVERLAY_EVERY:
		_overlay_clock = 0.0
		overlays()
	if _status_clock >= STATUS_EVERY:
		_status_clock = 0.0
		statuses()

## Each agent's pin where its body is now (on the land or the deck under it, on the map's frame): outdoors a pin
## standing where it stands; indoors (a roof over it on the map's grid of roofs) a pin pushed into the roof over it, its
## head on the roof, so it never stands through one. And the grant pieces as the world shows them.
func overlays() -> void:
	if map == null:
		return
	var bodies := {}
	if is_instance_valid(residents) and residents.get("residents") is Dictionary:
		for id: String in residents.residents:
			var body = residents.residents[id].body
			if is_instance_valid(body) and body.is_inside_tree():
				bodies[id] = body
	for id: String in pins.keys():
		if not bodies.has(id):
			pins[id].queue_free()
			pins.erase(id)
	var environment := get_parent().get_parent().get_parent() if get_parent() and get_parent().get_parent() else null
	var frame := (environment as Node3D).global_transform if environment is Node3D else Transform3D.IDENTITY
	var edge := Rect2(Vector2(-map_area.size.y, -map_area.size.x) * map_scale * 0.5, Vector2(map_area.size.y, map_area.size.x) * map_scale)
	for id: String in bodies:
		var body: Node3D = bodies[id]
		var at := to_map(frame.affine_inverse() * body.global_position)
		var pin: Node3D = pins.get(id)
		if pin == null:
			pin = make_pin(body.get("accent") if body.get("accent") is Color else Color(0.8, 0.75, 0.6))
			pin.name = "Pin_" + id
			map.add_child(pin)
			pins[id] = pin
		pin.visible = edge.has_point(Vector2(at.x, at.z))
		var roof := roof_over(frame.affine_inverse() * body.global_position)
		pin.set_meta("indoors", not is_nan(roof))
		pin.get_node("Pin").visible = is_nan(roof)
		pin.get_node("Tack").visible = not is_nan(roof)
		pin.position = Vector3(at.x, maxf(at.y, 0.0) if is_nan(roof) else roof * map_scale, at.z)
	var grants := environment.get_node_or_null("Grants") if environment else null
	for piece in map.get_children():
		var label := String(piece.name)
		if label.begins_with("Grant_"):
			var real := grants.get_node_or_null(label.trim_prefix("Grant_")) as Node3D if grants else null
			piece.visible = real != null and real.visible

## The roof's height (world metres) over a point of the world (the Environment's frame) when there is one well over
## it (the map's grid of roofs: the agent there is indoors), else NAN.
func roof_over(point: Vector3) -> float:
	if map == null or not map.has_meta("roofs"):
		return NAN
	var roofs: Dictionary = map.get_meta("roofs")
	var size: Vector2i = roofs["size"]
	var cell: float = roofs["cell"]
	var i := floori((point.x - map_area.position.x) / cell)
	var j := floori((point.z - map_area.position.y) / cell)
	if i < 0 or j < 0 or i >= size.x or j >= size.y:
		return NAN
	var top: float = (roofs["heights"] as PackedFloat32Array)[j * size.x + i]
	return top if top > point.y + ROOF_CLEAR else NAN

## A map pin: a brass needle with a round head in the agent's colour (Pin), and the same head pushed into a roof on a
## short needle (Tack) for whoever is indoors.
const PIN_HEIGHT := 0.12
const TACK_HEIGHT := 0.012
## A roof this far over the body (m) means it is indoors.
const ROOF_CLEAR := 1.6

func make_pin(colour: Color) -> Node3D:
	var pin := Node3D.new()
	var head := StandardMaterial3D.new()
	head.albedo_color = colour
	head.roughness = 0.3
	head.metallic_specular = 0.7
	for kind in ["Pin", "Tack"]:
		var tall := PIN_HEIGHT if kind == "Pin" else TACK_HEIGHT
		var m := InteriorMesh.new()
		m.cylinder("brass", Vector3.ZERO, 0.0014, tall, 6)
		m.cylinder("head", Vector3(0, tall - 0.002, 0), 0.0065, 0.009, 10, Transform3D.IDENTITY, true, true, 0.005)
		m.commit(pin, kind, false, {"head": head})
	pin.get_node("Tack").visible = false
	return pin

## The homes' windows on the map lit while the runtime reports their agent at work (never otherwise; offline none).
func statuses() -> void:
	if map == null:
		return
	var busy: Array[String] = []
	if sidecar != null:
		for agent_id: String in WorkSigns.HOMES:
			if WorkSigns.status(sidecar, agent_id).get("busy", false):
				busy.append(String(WorkSigns.HOMES[agent_id]).to_pascal_case())
	for piece in map.get_children():
		var label := String(piece.name)
		if label.begins_with("Windows_"):
			(piece as MeshInstance3D).material_override = _glow if busy.has(label.trim_prefix("Windows_")) else null
	lit_homes = busy

# ---- the connection -------------------------------------------------------------------------------------------------

## Listen to the Agora server (scripts/sidecar_client.gd): the homes' windows on the map follow what it reports.
func bind(client: Node) -> void:
	sidecar = client
	sidecar.state_changed.connect(func(_state: String, _detail: String): statuses())
	statuses()

## A view of the hall for the lodge's live window: from high in the bar by the glass, through the threshold over the
## well to the loft.
func window_view() -> Transform3D:
	var eye := Vector3(3.4, 3.0, -3.8)
	var look := well_centre() + Vector3(0, 0.2, 0.2)
	return global_transform * Transform3D(Basis.looking_at(look - eye, Vector3.UP), eye)

## Where the agent screen's stool stands (hall frame, on the floor): AGENT_STOOL in front of the glass's centre.
static func agent_stool_spot() -> Vector3:
	var ahead := Vector3(sin(AGENT_SCREEN_YAW), 0.0, cos(AGENT_SCREEN_YAW))
	return Vector3(AGENT_SCREEN_AT.x, 0.0, AGENT_SCREEN_AT.z) + ahead * AGENT_STOOL

# ---- the room ---------------------------------------------------------------------------------------------------------

## The polished overlay the studio of 186 laid over its concrete floor; not laid since 193 (the floor is oak), kept for
## a room that wants a dark mirror.
func floor_slab() -> void:
	var m := InteriorMesh.new()
	m.box("polished", Vector3(FLOOR.position.x, 0.0, FLOOR.position.y), Vector3(FLOOR.end.x, 0.0015, FLOOR.end.y),
		Transform3D.IDENTITY, Color.WHITE, ["bottom", "left", "right", "front", "back"])
	triangles += m.triangles()
	m.commit(self, "Floor", false, {"polished": polished_concrete()})

## The polished concrete: the honed floor's photograph (Kit "floor"), darkened to a charcoal and polished, so the
## floor is a dark mirror for its warm pools (05; art_direction.md action 13).
const FLOOR_TINT := Color(0.4, 0.4, 0.42)
const FLOOR_ROUGHNESS := 0.16

static func polished_concrete() -> BaseMaterial3D:
	var made := (Kit.material("floor") as BaseMaterial3D).duplicate() as BaseMaterial3D
	made.resource_name = "interior_polished"
	made.roughness = FLOOR_ROUGHNESS if made is ORMMaterial3D else FLOOR_ROUGHNESS * 0.75
	made.albedo_color = made.albedo_color * FLOOR_TINT
	made.metallic_specular = 0.7
	return made

static func metal(colour: Color) -> StandardMaterial3D:
	var made := plain(colour, 0.35)
	made.metallic = 0.9
	return made

static func plain(colour: Color, roughness: float) -> StandardMaterial3D:
	var made := StandardMaterial3D.new()
	made.albedo_color = colour
	made.roughness = roughness
	return made

## Copper: a sample's sheet and the plan chest's pulls, warm metal gone a little dull.
static func copper() -> StandardMaterial3D:
	var made := StandardMaterial3D.new()
	made.resource_name = "interior_copper"
	made.albedo_color = Color(0.72, 0.42, 0.27)
	made.metallic = 0.9
	made.roughness = 0.34
	return made

## The loft stair set back from the glass (see STAIR_X): the shell's flight, its rail and the return's first part over
## the new flight taken out of its meshes and colliders (old_stair()), then the shell's stair drawn again from
## STAIR_FOOT_Z as it drew it (oak treads on steel risers, two stringers, the rail up its open side), the return from the
## stair's head with its steel edge and rail, and their colliders: one ramp along the nosings at the shell's pitch
## (DECISIONS 63: 33.7 degrees, no steeper than 37), the return, and the rails', 4 m tall so no hop lands on them.
## Without the shell (a bare preview) no stair.
func loft_stair() -> void:
	if shell_root == null:
		return
	var to_hall := global_transform.affine_inverse()
	for node in shell_root.find_children("*", "MeshInstance3D", true, false):
		var drawn := node as MeshInstance3D
		if drawn.mesh is ArrayMesh and not is_ancestor_of(drawn):
			strip_old_stair(drawn, to_hall * drawn.global_transform)
	for node in shell_root.find_children("*", "CollisionShape3D", true, false):
		var shape_node := node as CollisionShape3D
		var concave := shape_node.shape as ConcavePolygonShape3D
		if concave == null or is_ancestor_of(shape_node):
			continue
		var xform := to_hall * shape_node.global_transform
		var faces := concave.get_faces()
		var kept := PackedVector3Array()
		for t in range(0, faces.size() - 2, 3):
			if not old_stair(xform * faces[t], xform * faces[t + 1], xform * faces[t + 2]):
				kept.push_back(faces[t])
				kept.push_back(faces[t + 1])
				kept.push_back(faces[t + 2])
		if kept.size() < faces.size():
			var trimmed := ConcavePolygonShape3D.new()
			trimmed.backface_collision = concave.backface_collision
			trimmed.set_faces(kept)
			shape_node.shape = trimmed
	var m := InteriorMesh.new()
	var head_z := STAIR_FOOT_Z + STAIR_RISERS * STAIR_RUN
	for k in STAIR_RISERS:
		var y := (k + 1) * STAIR_RISE
		var z0 := STAIR_FOOT_Z + k * STAIR_RUN
		m.box("stair_oak", Vector3(STAIR_X.x, y - 0.04, z0), Vector3(STAIR_X.y, y, z0 + STAIR_RUN))
		m.box("steel", Vector3(STAIR_X.x, y - STAIR_RISE, z0 + STAIR_RUN - 0.03), Vector3(STAIR_X.y, y - 0.04, z0 + STAIR_RUN))
	# The stringers under the treads' ends, their tops just under the treads (they stand on or over the nosings' line).
	for x in [STAIR_X.x + 0.04, STAIR_X.y - 0.04]:
		run_box(m, "steel", Vector3(x, -0.15, STAIR_FOOT_Z), Vector3(x, LOFT_FLOOR - 0.15, head_z), 0.04, 0.28)
	# The return from the stair's head: concrete with an oak top and its steel edge along the well side.
	m.box("concrete", Vector3(-14.7, LOFT_FLOOR - 0.28, head_z), Vector3(LOFT_RETURN_X - 0.06, LOFT_FLOOR - 0.04, LOFT_EDGE_Z), Transform3D.IDENTITY, Color.WHITE, ["top"])
	m.box("stair_oak", Vector3(-14.7, LOFT_FLOOR - 0.04, head_z), Vector3(LOFT_RETURN_X - 0.06, LOFT_FLOOR, LOFT_EDGE_Z), Transform3D.IDENTITY, Color.WHITE, ["bottom"])
	m.box("steel", Vector3(LOFT_RETURN_X - 0.06, LOFT_FLOOR - 0.4, head_z), Vector3(LOFT_RETURN_X, LOFT_FLOOR, LOFT_EDGE_Z))
	stair_rail(m, Vector3(STAIR_X.y, 0.0, STAIR_FOOT_Z), Vector3(STAIR_X.y, LOFT_FLOOR, head_z))
	var rail_x := LOFT_RETURN_X - 0.03
	stair_rail(m, Vector3(rail_x, LOFT_FLOOR, head_z), Vector3(rail_x, LOFT_FLOOR, LOFT_FRONT_Z))
	var smoked := (Kit.material("oak") as BaseMaterial3D).duplicate() as BaseMaterial3D
	smoked.albedo_color = smoked.albedo_color * Kit.SMOKED_OAK
	m.commit(self, "LoftStair", true, {"stair_oak": smoked})
	triangles += m.triangles()
	var body := StaticBody3D.new()
	body.name = "LoftStairCollision"
	add_child(body)
	var width := STAIR_X.y - STAIR_X.x
	var centre_x := (STAIR_X.x + STAIR_X.y) * 0.5
	var low := Vector3(centre_x, 0.0, STAIR_FOOT_Z)
	var high := Vector3(centre_x, LOFT_FLOOR, head_z)
	var slope := Basis(Vector3.RIGHT, -atan2(high.y - low.y, high.z - low.z))
	var length := low.distance_to(high)
	# The ramp: its top on the nosings' line, 0.2 m thick under it.
	slab(body, Vector3(width, 0.2, length), Transform3D(slope, (low + high) * 0.5 - slope.y * 0.1))
	var return_x := (-14.7 + LOFT_RETURN_X) * 0.5
	slab(body, Vector3(LOFT_RETURN_X + 14.7, 0.3, LOFT_EDGE_Z - head_z), Transform3D(Basis.IDENTITY, Vector3(return_x, LOFT_FLOOR - 0.15, (head_z + LOFT_EDGE_Z) * 0.5)))
	# The rails': up the flight square to it, 2 m up from its line each way (as the shell's rails'), and along the
	# return from a little down the flight, so no gap opens where the two meet.
	slab(body, Vector3(0.06, 4.0, length), Transform3D(slope, Vector3(STAIR_X.y, 2.0, 0.0) + Vector3(0.0, low.y + high.y, low.z + high.z) * 0.5))
	slab(body, Vector3(0.06, 4.0, LOFT_FRONT_Z - head_z + 0.3), Transform3D(Basis.IDENTITY, Vector3(rail_x, LOFT_FLOOR + 2.0, (head_z - 0.3 + LOFT_FRONT_Z) * 0.5)))

## Whether a triangle (hall frame) is part of the shell's stair, its rail or the return (STAIR_SHELL, STAIR_OLD_RAIL):
## all its corners in one, not all of them at the loft's front rail, and not lying on the floor.
static func old_stair(a: Vector3, b: Vector3, c: Vector3) -> bool:
	if a.z > STAIR_OLD_KEEP_Z and b.z > STAIR_OLD_KEEP_Z and c.z > STAIR_OLD_KEEP_Z:
		return false
	if absf(a.y) < 0.002 and absf(b.y) < 0.002 and absf(c.y) < 0.002:
		return false
	for box: AABB in [STAIR_SHELL, STAIR_OLD_RAIL]:
		if box.has_point(a) and box.has_point(b) and box.has_point(c):
			return true
	return false

## A shell mesh without the old stair (old_stair()); `xform` takes the mesh's frame to the hall's.
static func strip_old_stair(drawn: MeshInstance3D, xform: Transform3D) -> void:
	var result := without_old_stair(drawn.mesh as ArrayMesh, xform)
	if result != null:
		drawn.mesh = result

## `source` without the old stair's triangles; null where it has none.
static func without_old_stair(source: ArrayMesh, xform: Transform3D) -> ArrayMesh:
	var result := ArrayMesh.new()
	var stripped := false
	for surface in source.get_surface_count():
		if source.surface_get_primitive_type(surface) != Mesh.PRIMITIVE_TRIANGLES:
			return null
		var arrays := source.surface_get_arrays(surface)
		if arrays.size() <= Mesh.ARRAY_INDEX or arrays[Mesh.ARRAY_VERTEX] == null:
			return null
		var vertices: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
		var placed := PackedVector3Array()
		placed.resize(vertices.size())
		for k in vertices.size():
			placed[k] = xform * vertices[k]
		var indices := PackedInt32Array()
		if arrays[Mesh.ARRAY_INDEX] != null:
			indices = arrays[Mesh.ARRAY_INDEX]
		else:
			indices.resize(vertices.size())
			for k in vertices.size():
				indices[k] = k
		var kept := PackedInt32Array()
		for t in range(0, indices.size() - 2, 3):
			if old_stair(placed[indices[t]], placed[indices[t + 1]], placed[indices[t + 2]]):
				continue
			kept.push_back(indices[t])
			kept.push_back(indices[t + 1])
			kept.push_back(indices[t + 2])
		stripped = stripped or kept.size() < indices.size()
		if kept.is_empty():
			continue
		arrays[Mesh.ARRAY_INDEX] = kept
		result.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
		result.surface_set_material(result.get_surface_count() - 1, source.surface_get_material(surface))
		result.surface_set_name(result.get_surface_count() - 1, source.surface_get_name(surface))
	# No shadow mesh: the importer's still holds the old flight, so the stripped mesh casts its own shadow.
	return result if stripped else null

## A rail as the shell draws them (its rail()): posts every 1.4 m or so, a handrail STAIR_RAIL up and two wires, a to b.
func stair_rail(m: RefCounted, a: Vector3, b: Vector3) -> void:
	var count := maxi(1, int(a.distance_to(b) / 1.4))
	for k in count + 1:
		var p := a.lerp(b, float(k) / count)
		m.box("steel", p + Vector3(-0.015, 0.0, -0.015), p + Vector3(0.015, STAIR_RAIL, 0.015))
	run_box(m, "steel", a + Vector3(0, STAIR_RAIL, 0), b + Vector3(0, STAIR_RAIL, 0), 0.04, 0.03)
	for h in [0.35, 0.7]:
		run_box(m, "steel", a + Vector3(0, h, 0), b + Vector3(0, h, 0), 0.012, 0.012)

## A slim box along a to b (both at one x, so it runs in the y-z plane), `w` across and `h` square to its run.
func run_box(m: RefCounted, key: String, a: Vector3, b: Vector3, w: float, h: float) -> void:
	var along := b - a
	var xform := Transform3D(Basis(Vector3.RIGHT, -atan2(along.y, along.z)), a)
	m.box(key, Vector3(-w * 0.5, -h * 0.5, 0.0), Vector3(w * 0.5, h * 0.5, Vector2(along.y, along.z).length()), xform)

## One box collider under `body`, `size` at `xform`.
static func slab(body: StaticBody3D, size: Vector3, xform: Transform3D) -> void:
	var shape := CollisionShape3D.new()
	var cube := BoxShape3D.new()
	cube.size = size
	shape.shape = cube
	shape.transform = xform
	body.add_child(shape)

## The Mason's standing desk under the loft: a thick oak top on black steel, drawers under one end, and on it, round
## the console (hall_routine.gd builds the keys and the screen at its middle), a tray of pencils and pens, a roll of
## tracing paper, a scale rule and a stack of prints.
func desk(m: RefCounted) -> void:
	var x0 := DESK.position.x
	var x1 := DESK.end.x
	var z0 := DESK.position.y
	var z1 := DESK.end.y
	m.box("oak", Vector3(x0, BENCH_TOP - 0.05, z0), Vector3(x1, BENCH_TOP, z1), DESK_XFORM)
	m.box("steel", Vector3(x0, BENCH_TOP - 0.065, z0 - 0.006), Vector3(x1, BENCH_TOP - 0.004, z0), DESK_XFORM)
	var leg := 0.045
	for lx in [x0 + 0.05, x1 - 0.05 - leg]:
		for lz in [z0 + 0.04, z1 - 0.04 - leg]:
			m.box("steel", Vector3(lx, 0.0, lz), Vector3(lx + leg, BENCH_TOP - 0.05, lz + leg), DESK_XFORM, Color.WHITE, ["top", "bottom"])
		m.box("steel", Vector3(lx, 0.14, z0 + 0.04), Vector3(lx + leg, 0.18, z1 - 0.04), DESK_XFORM)
	m.box("steel", Vector3(x0 + 0.05, BENCH_TOP - 0.11, z0 + 0.04), Vector3(x1 - 0.05, BENCH_TOP - 0.05, z0 + 0.075), DESK_XFORM)
	m.box("steel", Vector3(x0 + 0.05, BENCH_TOP - 0.11, z1 - 0.075), Vector3(x1 - 0.05, BENCH_TOP - 0.05, z1 - 0.04), DESK_XFORM)
	# The drawer pedestal at the far end, its drawers' lines in steel and brass pulls.
	var px0 := x0 + 0.12
	m.box("oak", Vector3(px0, 0.06, z0 + 0.08), Vector3(px0 + 0.5, BENCH_TOP - 0.11, z1 - 0.08), DESK_XFORM)
	for k in 4:
		var dy := 0.06 + (BENCH_TOP - 0.17) * (k + 1) / 4.0
		m.box("steel", Vector3(px0 + 0.03, dy - 0.004, z0 + 0.076), Vector3(px0 + 0.47, dy + 0.004, z0 + 0.08), DESK_XFORM)
		m.box("brass", Vector3(px0 + 0.21, dy - 0.05, z0 + 0.068), Vector3(px0 + 0.29, dy - 0.035, z0 + 0.08), DESK_XFORM)
	# What lies on it, clear of the keys (x -2.51..-2.09) and the console's screen.
	var top := BENCH_TOP
	var cx := DESK.get_center().x
	m.box("walnut", Vector3(cx - 0.92, top, z0 + 0.45), Vector3(cx - 0.78, top + 0.02, z0 + 0.67), DESK_XFORM)   # the pencil tray
	for k in 5:
		m.box("graphite" if k % 2 == 0 else "brass", Vector3(cx - 0.91 + k * 0.025, top + 0.02, z0 + 0.47), Vector3(cx - 0.9 + k * 0.025, top + 0.028, z0 + 0.65), DESK_XFORM)
	m.cylinder("paper", Vector3.ZERO, 0.035, 0.7, 12, DESK_XFORM * Transform3D(Basis(Vector3.BACK, -PI / 2), Vector3(cx + 0.45, top + 0.035, z0 + 0.62)), true, true)
	m.box("card", Vector3(cx + 0.55, top, z0 + 0.08), Vector3(cx + 0.97, top + 0.012, z0 + 0.34), DESK_XFORM)   # a stack of prints
	m.box("paper", Vector3(cx + 0.56, top + 0.012, z0 + 0.09), Vector3(cx + 0.96, top + 0.016, z0 + 0.33), DESK_XFORM)
	m.box("steel", Vector3(cx - 0.6, top, z0 + 0.06), Vector3(cx - 0.3, top + 0.012, z0 + 0.09), DESK_XFORM)   # the scale rule
	boxes.append([DESK_AT + Vector3(0.0, BENCH_TOP * 0.5, 0.0), Vector3(DESK.size.x, BENCH_TOP, DESK.size.y), DESK_YAW])

## A drafting board's top in `tilt`'s frame (its origin the board's middle): oak, a sheet pinned on it with a drawing
## in graphite (`kind` chooses one of three: a plan and elevation, a section, a site plan), the parallel rule across it
## on its wires, and the pencil ledge.
func drawing(m: RefCounted, tilt: Transform3D, kind: int) -> void:
	m.box("oak", Vector3(-0.55, -0.025, -0.36), Vector3(0.55, 0.0, 0.36), tilt)
	m.box("paper", Vector3(-0.42, 0.0, -0.3), Vector3(0.42, 0.002, 0.3), tilt)
	var lines: Array = [
		[[-0.32, -0.2, 0.1, -0.19], [-0.32, -0.04, 0.1, -0.03], [-0.32, -0.2, -0.31, -0.03], [0.09, -0.2, 0.1, -0.03],
			[-0.18, -0.2, -0.17, -0.03], [-0.05, -0.2, -0.04, -0.03], [-0.32, 0.05, 0.3, 0.06], [-0.3, 0.06, -0.29, 0.2],
			[0.28, 0.06, 0.29, 0.2], [-0.34, 0.2, 0.32, 0.215], [0.18, -0.2, 0.32, -0.19], [0.18, -0.12, 0.32, -0.11]],
		[[-0.35, 0.18, 0.35, 0.19], [-0.3, -0.12, -0.29, 0.18], [0.29, -0.12, 0.3, 0.18], [-0.34, -0.13, 0.34, -0.12],
			[-0.3, 0.02, 0.3, 0.03], [-0.1, -0.12, -0.09, 0.02], [0.12, -0.12, 0.13, 0.02], [-0.38, -0.2, 0.38, -0.19]],
		[[-0.34, -0.24, 0.34, -0.235], [-0.34, 0.24, 0.34, 0.245], [-0.34, -0.24, -0.335, 0.24], [0.335, -0.24, 0.34, 0.24],
			[-0.2, -0.1, 0.05, -0.09], [-0.2, -0.1, -0.19, 0.08], [0.04, -0.1, 0.05, 0.08], [-0.2, 0.08, 0.05, 0.09],
			[0.12, 0.0, 0.28, 0.01], [0.12, 0.0, 0.13, 0.15], [-0.3, 0.14, 0.0, 0.145], [0.18, -0.2, 0.3, -0.19]],
	][kind % 3]
	for line: Array in lines:
		m.box("graphite", Vector3(line[0], 0.002, line[1]), Vector3(line[2], 0.0026, line[3]), tilt)
	m.box("steel", Vector3(-0.52, 0.0, 0.05 - kind * 0.06), Vector3(0.52, 0.012, 0.09 - kind * 0.06), tilt)
	m.box("oak", Vector3(0.2, 0.0, 0.14), Vector3(0.36, 0.008, 0.15), tilt, Color(0.9, 0.8, 0.4))
	m.box("oak", Vector3(-0.55, -0.025, -0.4), Vector3(0.55, 0.03, -0.36), tilt)
	for corner in [Vector2(-0.4, -0.28), Vector2(0.4, -0.28), Vector2(-0.4, 0.28), Vector2(0.4, 0.28)]:
		m.box("brass", Vector3(corner.x - 0.005, 0.002, corner.y - 0.005), Vector3(corner.x + 0.005, 0.006, corner.y + 0.005), tilt)

## A drafting board on the loft against the back wall at `x`: a board tilted toward the well on a black steel trestle,
## a drawing on it and a stool before it. Drawn in the board's own frame (board_frame(): its -Z toward the well, its +Z
## toward the wall).
func board(m: RefCounted, x: float) -> void:
	var place := board_frame(x)
	var d := (BOARD_Z.y - BOARD_Z.x) * 0.5
	for dx in [-0.52, 0.49]:
		m.box("steel", Vector3(dx, 0.0, -d + 0.05), Vector3(dx + 0.03, 0.88, -d + 0.08), place)
		m.box("steel", Vector3(dx, 0.0, d - 0.08), Vector3(dx + 0.03, 1.06, d - 0.05), place)
		m.box("steel", Vector3(dx, 0.1, -d + 0.05), Vector3(dx + 0.03, 0.13, d - 0.05), place)
	m.box("steel", Vector3(-0.52, 0.1, -0.015), Vector3(0.52, 0.13, 0.015), place)
	# The board faces the well: its near edge low, its far edge (toward the wall) high, read from the stool before it.
	var tilt := place * Transform3D(Basis(Vector3.RIGHT, -0.3), Vector3(0.0, 0.97, 0.0))
	drawing(m, tilt, int(absf(x) * 3.0))
	var seed_x := int(absf(x) * 10.0)
	Kit.place_prop(m, boxes, "shop_stool", place * Vector3(0.25 if seed_x % 2 == 0 else -0.2, 0.0, -d - 0.45), place.basis.get_euler().y + 0.3 * float(seed_x % 3 - 1))
	boxes.append([place.origin + Vector3(0.0, 0.5, 0.0), Vector3(1.1, 1.0, BOARD_Z.y - BOARD_Z.x), 0.0])

## A drafting board's own frame (hall frame): at its middle on the loft's floor, its -Z toward the well.
static func board_frame(x: float) -> Transform3D:
	return Transform3D(Basis.IDENTITY, Vector3(x, LOFT, (BOARD_Z.x + BOARD_Z.y) * 0.5))

## Open shelving under the loft along the back wall, from the desk to the stair: steel uprights, oak shelves with a
## soft light strip under each, and the studio's library (stock_shelf()).
const SHELF_BAYS: Array[Vector2] = [Vector2(-13.2, -9.2), Vector2(-8.9, -4.6)]
const SHELF_Z := Vector2(6.52, 6.95)
const SHELF_LEVELS: Array[float] = [0.42, 1.02, 1.62, 2.22, 2.82]

func shelving(m: RefCounted) -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 7
	Books.begin_case()
	for bay in SHELF_BAYS:
		for x in [bay.x, bay.y - 0.03]:
			for z in [SHELF_Z.x + 0.01, SHELF_Z.y - 0.04]:
				m.box("steel", Vector3(x, 0.0, z), Vector3(x + 0.03, LOFT - 0.3, z + 0.03), Transform3D.IDENTITY, Color.WHITE, ["bottom", "top"])
		for y in SHELF_LEVELS:
			m.box("oak", Vector3(bay.x + 0.035, y - 0.03, SHELF_Z.x), Vector3(bay.y - 0.035, y, SHELF_Z.y), Transform3D.IDENTITY, Color.WHITE, ["back"])
			m.box("shelf_light", Vector3(bay.x + 0.06, y - 0.036, SHELF_Z.x + 0.03), Vector3(bay.y - 0.06, y - 0.03, SHELF_Z.x + 0.05), Transform3D.IDENTITY, Color.WHITE, ["top"])
			stock_shelf(m, rng, bay.x + 0.08, bay.y - 0.08, y, y > 2.5)
		m.box("steel", Vector3(bay.x + 0.035, 0.0, SHELF_Z.x + 0.02), Vector3(bay.y - 0.035, 0.08, SHELF_Z.y), Transform3D.IDENTITY, Color.WHITE, ["back", "bottom"])
		boxes.append([Vector3((bay.x + bay.y) * 0.5, 1.6, (SHELF_Z.x + SHELF_Z.y) * 0.5), Vector3(bay.y - bay.x, 3.2, SHELF_Z.y - SHELF_Z.x), 0.0])

## A shelf of the studio's library: runs of books and binders, rolled drawings lying in a pile or standing in a
## basket, white card models of pavilions, boxes of samples and drawings, the odd bowl or vase; the top shelf boxes
## and rolls only.
func stock_shelf(m: RefCounted, rng: RandomNumberGenerator, x0: float, x1: float, y: float, top: bool) -> void:
	var z := (SHELF_Z.x + SHELF_Z.y) * 0.5
	var s := x0 + rng.randf_range(0.0, 0.12)
	while s < x1 - 0.2:
		var room := x1 - s
		var kind := rng.randi_range(0, 7) if not top else rng.randi_range(2, 4)
		if kind <= 2 and room > 0.45:
			# Books, spines out.
			var length := minf(room - 0.05, rng.randf_range(0.35, 0.8))
			Books.row(m, Transform3D(Basis.IDENTITY, Vector3(s, y, SHELF_Z.x + 0.03)), length, 0.5, 0.3, rng, 0.95)
			s += length + rng.randf_range(0.05, 0.15)
		elif kind == 3 and room > 0.5:
			# Rolled drawings in a pile, ends out.
			var count := rng.randi_range(3, 6)
			var width := rng.randf_range(0.3, 0.45)
			for k in count:
				var r := rng.randf_range(0.03, 0.045)
				var px := s + 0.05 + float(k % 3) * width / 3.0 + rng.randf_range(-0.01, 0.01)
				var py := y + r + float(k / 3) * r * 1.7
				m.cylinder("paper" if k % 4 != 1 else "kraft", Vector3.ZERO, r, 0.36, 10, Transform3D(Basis(Vector3.RIGHT, PI / 2), Vector3(px, py, SHELF_Z.x + 0.04)), true, true)
			s += width + 0.12
		elif kind == 4:
			# A box of drawings or samples, a label on its end.
			var w := rng.randf_range(0.26, 0.42)
			var h := rng.randf_range(0.1, 0.3)
			m.box("kraft" if rng.randf() < 0.5 else "card", Vector3(s, y, SHELF_Z.x + 0.05), Vector3(s + w, y + h, SHELF_Z.y - 0.04))
			m.box("paper", Vector3(s + w * 0.3, y + h * 0.45, SHELF_Z.x + 0.049), Vector3(s + w * 0.7, y + h * 0.7, SHELF_Z.x + 0.05))
			s += w + rng.randf_range(0.02, 0.08)
		elif kind == 5 and room > 0.4:
			# A white card model of a pavilion: a long low block over a plinth, a slab roof overhanging.
			var w := rng.randf_range(0.26, 0.36)
			m.box("ceramic", Vector3(s, y, z - 0.1), Vector3(s + w, y + 0.02, z + 0.1))
			m.box("paper", Vector3(s + 0.03, y + 0.02, z - 0.07), Vector3(s + w - 0.05, y + 0.08, z + 0.06))
			m.box("ceramic", Vector3(s + 0.01, y + 0.08, z - 0.09), Vector3(s + w - 0.02, y + 0.088, z + 0.08))
			s += w + rng.randf_range(0.08, 0.2)
		elif kind == 6:
			# Binders, upright, spines out.
			var n := rng.randi_range(3, 6)
			for k in n:
				m.box("graphite" if k % 3 else "linen_dark", Vector3(s + k * 0.065, y, SHELF_Z.x + 0.06), Vector3(s + k * 0.065 + 0.06, y + 0.32, SHELF_Z.y - 0.06))
				m.box("paper", Vector3(s + k * 0.065 + 0.015, y + 0.22, SHELF_Z.x + 0.059), Vector3(s + k * 0.065 + 0.045, y + 0.27, SHELF_Z.x + 0.06))
			s += n * 0.065 + rng.randf_range(0.06, 0.16)
		elif room > 0.25:
			# A stoneware bowl or a small bronze.
			if rng.randf() < 0.5:
				m.cylinder("stoneware", Vector3(s + 0.1, y, z), 0.07, 0.07, 14, Transform3D.IDENTITY, true, false, 0.1)
			else:
				m.box("bronze", Vector3(s + 0.06, y, z - 0.03), Vector3(s + 0.12, y + 0.18, z + 0.03))
			s += 0.25
		else:
			s += 0.1

## The plan chest by the door: wide shallow drawers of drawings in two stacks, oak with black steel edges and brass
## label holders, on a recessed plinth; its top (0.9 m) holds the mug (traces.gd) and an armillary sphere.
func plan_chest(m: RefCounted, rect: Rect2, by_the_door: bool) -> void:
	var x0 := rect.position.x
	var x1 := rect.end.x
	var z0 := rect.position.y
	var z1 := rect.end.y
	m.box("graphite", Vector3(x0 + 0.04, 0.0, z0 + 0.06), Vector3(x1 - 0.04, 0.08, z1 - 0.02))
	m.box("oak", Vector3(x0, 0.08, z0), Vector3(x1, 0.86, z1))
	m.box("oak", Vector3(x0 - 0.01, 0.86, z0 - 0.01), Vector3(x1 + 0.01, BENCH_TOP, z1 + 0.01))
	m.box("steel", Vector3(x0 - 0.012, 0.86, z0 - 0.012), Vector3(x1 + 0.012, 0.866, z1 + 0.012))
	var mid := (x0 + x1) * 0.5
	m.box("steel", Vector3(mid - 0.008, 0.1, z0 - 0.004), Vector3(mid + 0.008, 0.84, z0))
	for k in 7:
		var y0 := 0.1 + k * 0.106
		for half in [[x0 + 0.02, mid - 0.012], [mid + 0.012, x1 - 0.02]]:
			m.box("steel", Vector3(half[0], y0 + 0.098, z0 - 0.004), Vector3(half[1], y0 + 0.102, z0))
			var c: float = (half[0] + half[1]) * 0.5
			m.box("brass", Vector3(c - 0.05, y0 + 0.045, z0 - 0.006), Vector3(c + 0.05, y0 + 0.075, z0))
			m.box("paper", Vector3(c - 0.043, y0 + 0.05, z0 - 0.0065), Vector3(c + 0.043, y0 + 0.07, z0 - 0.006))
			m.box("copper", Vector3(c - 0.09, y0 + 0.03, z0 - 0.02), Vector3(c - 0.06, y0 + 0.038, z0))
			m.box("copper", Vector3(c + 0.06, y0 + 0.03, z0 - 0.02), Vector3(c + 0.09, y0 + 0.038, z0))
	if by_the_door:
		Kit.place_prop(m, boxes, "armillary", Vector3(x0 + 0.32, BENCH_TOP, z0 + 0.5), 0.4, false)
		m.box("paper", Vector3(x0 + 0.62, BENCH_TOP, z0 + 0.3), Vector3(x0 + 0.92, BENCH_TOP + 0.004, z0 + 0.72), turned(0.08, Vector3(x0 + 0.77, BENCH_TOP, z0 + 0.51)))
	else:
		# The rim's chest: the world's drawings, one unrolled on top with a scale rule across it.
		m.box("paper", Vector3(x0 + 0.2, BENCH_TOP, z0 + 0.15), Vector3(x0 + 1.1, BENCH_TOP + 0.003, z0 + 0.8), turned(-0.05, Vector3(x0 + 0.65, BENCH_TOP, z0 + 0.475)))
		m.box("steel", Vector3(x0 + 0.35, BENCH_TOP + 0.003, z0 + 0.42), Vector3(x0 + 0.95, BENCH_TOP + 0.012, z0 + 0.46))
		m.cylinder("paper", Vector3.ZERO, 0.03, 0.6, 12, Transform3D(Basis(Vector3.BACK, -PI / 2), Vector3(x0 + 1.05, BENCH_TOP + 0.03, z0 + 0.82)), true, true)
	boxes.append([Vector3(rect.get_center().x, 0.45, rect.get_center().y), Vector3(rect.size.x, BENCH_TOP, rect.size.y), 0.0])

## A turn about the vertical through `pivot` (a sheet laid a little askew on its own table).
static func turned(angle: float, pivot: Vector3) -> Transform3D:
	var basis := Basis(Vector3.UP, angle)
	return Transform3D(basis, pivot - basis * pivot)

## The partition (PARTITION): oak boards on a black steel frame, open above to the soffit, a concrete plinth.
func partition(m: RefCounted) -> void:
	var x0 := PARTITION.position.x
	var x1 := PARTITION.end.x
	var z0 := PARTITION.position.y
	var z1 := PARTITION.end.y
	m.box("concrete", Vector3(x0, 0.0, z0), Vector3(x1, 0.12, z1))
	m.box("oak", Vector3(x0 + 0.02, 0.12, z0 + 0.02), Vector3(x1 - 0.02, PARTITION_TOP, z1 - 0.02))
	for x in [x0, x1 - 0.05]:
		m.box("steel", Vector3(x, 0.0, z0), Vector3(x + 0.05, PARTITION_TOP + 0.05, z1))
	m.box("steel", Vector3(x0, PARTITION_TOP, z0), Vector3(x1, PARTITION_TOP + 0.05, z1))
	boxes.append([Vector3(PARTITION.get_center().x, PARTITION_TOP * 0.5, PARTITION.get_center().y), Vector3(PARTITION.size.x, PARTITION_TOP, PARTITION.size.y), 0.0])

## The long table down the bar (BAR_TABLE): a thick oak top on black steel, a shelf under it with the studio's boxes of
## samples. It stands in line with the doorway: solid, so you walk round it, not through it.
func bar_table(m: RefCounted) -> void:
	var b := BAR_TABLE
	m.box("oak", Vector3(b.position.x, BENCH_TOP - 0.05, b.position.y), Vector3(b.end.x, BENCH_TOP, b.end.y))
	for x in [b.position.x + 0.05, b.end.x - 0.09]:
		for z in [b.position.y + 0.05, b.end.y - 0.09]:
			m.box("steel", Vector3(x, 0.0, z), Vector3(x + 0.04, BENCH_TOP - 0.05, z + 0.04), Transform3D.IDENTITY, Color.WHITE, ["top", "bottom"])
	m.box("steel", Vector3(b.position.x + 0.05, 0.18, b.position.y + 0.05), Vector3(b.end.x - 0.05, 0.21, b.end.y - 0.05))
	m.box("oak", Vector3(b.position.x + 0.1, 0.21, b.position.y + 0.08), Vector3(b.end.x - 0.1, 0.235, b.end.y - 0.08))
	for k in 3:
		m.box("kraft" if k != 1 else "card", Vector3(b.position.x + 0.3 + k * 1.1, 0.235, b.position.y + 0.15), Vector3(b.position.x + 1.0 + k * 1.1, 0.235 + 0.2 + 0.05 * k, b.end.y - 0.2))
	boxes.append([Vector3(b.get_center().x, BENCH_TOP * 0.5, b.get_center().y), Vector3(b.size.x, BENCH_TOP, b.size.y), 0.0])

## The plan shelves in the bar (SHELVES): a low oak run on black steel between the long table and the back wall,
## its top a counter of rolled drawings, kraft boxes below.
func plan_shelves(m: RefCounted) -> void:
	var x0 := SHELVES.position.x
	var x1 := SHELVES.end.x
	var z0 := SHELVES.position.y
	var z1 := SHELVES.end.y
	m.box("oak", Vector3(x0, BENCH_TOP - 0.04, z0), Vector3(x1, BENCH_TOP, z1))
	m.box("oak", Vector3(x0 + 0.02, 0.42, z0 + 0.02), Vector3(x1 - 0.02, 0.45, z1 - 0.02))
	for x in [x0, (x0 + x1) * 0.5 - 0.02, x1 - 0.04]:
		for z in [z0, z1 - 0.04]:
			m.box("steel", Vector3(x, 0.0, z), Vector3(x + 0.04, BENCH_TOP - 0.04, z + 0.04), Transform3D.IDENTITY, Color.WHITE, ["top", "bottom"])
	m.box("steel", Vector3(x0, 0.0, z0), Vector3(x1, 0.03, z1))
	var k := 0
	for row: Array in [[0.0, 5], [0.03, 3]]:
		for j in int(row[1]):
			var r := 0.026 + 0.004 * float((k + j) % 3)
			var z: float = z0 + 0.07 + j * 0.068 + 0.034 * float(row[0] > 0.0)
			var length := 0.9 + 0.12 * float((k + 2 * j) % 3)
			var x: float = x0 + 0.25 + 0.3 * float((j * 7 + k) % 5) + length * 0.5
			x = minf(x, x1 - 0.12 - length * 0.5)
			m.cylinder("paper" if (j + k) % 4 != 2 else "kraft", Vector3.ZERO, r, length, 12,
				Transform3D(Basis(Vector3.BACK, PI / 2), Vector3(x, BENCH_TOP + r + float(row[0]), z)), true, true)
		k += 1
	for j in 3:
		m.box("kraft" if j != 1 else "card", Vector3(x0 + 0.15 + j * 1.0, 0.45, z0 + 0.06), Vector3(x0 + 0.95 + j * 1.0, 0.45 + 0.26 + 0.04 * j, z1 - 0.06))
	boxes.append([Vector3(SHELVES.get_center().x, BENCH_TOP * 0.5, SHELVES.get_center().y), Vector3(SHELVES.size.x, BENCH_TOP, SHELVES.size.y), 0.0])

## The press at the bench's door end: a cast-iron block on an oak base, a steel screw with its wheel over a brass
## platen: the Mason's stamp made large, where a change is committed (hall_routine.gd); the job card leans by it.
func press(m: RefCounted) -> void:
	var at := PRESS
	m.box("oak", at + Vector3(-0.42, 0.0, -0.3), at + Vector3(0.42, 0.06, 0.3))
	m.box("iron", at + Vector3(-0.3, 0.06, -0.22), at + Vector3(0.3, PRESS_TOP - 0.04, 0.22))
	m.box("brass", at + Vector3(-0.17, PRESS_TOP - 0.04, -0.17), at + Vector3(0.17, PRESS_TOP, 0.17))
	for dx in [-0.26, 0.22]:
		m.box("iron", at + Vector3(dx, PRESS_TOP - 0.04, -0.03), at + Vector3(dx + 0.04, PRESS_TOP + 0.62, 0.03))
	m.box("iron", at + Vector3(-0.3, PRESS_TOP + 0.58, -0.05), at + Vector3(0.3, PRESS_TOP + 0.66, 0.05))
	m.cylinder("steel", at + Vector3(0.0, PRESS_TOP + 0.1, 0.0), 0.03, 0.56, 10)
	m.cylinder("iron", at + Vector3(0.0, PRESS_TOP + 0.66, 0.0), 0.2, 0.03, 20)
	m.cylinder("iron", at + Vector3(0.0, PRESS_TOP + 0.08, 0.0), 0.12, 0.02, 16)
	boxes.append([at + Vector3(0.0, 0.6, 0.0), Vector3(0.84, 1.2, 0.6), 0.0])

## The samples of what the world is built of on a low concrete plinth at the far end: concrete, oak, glass, copper and
## granite round a plaster cast of a Doric capital (tools/blender/props/studio.py), every piece on the plinth (the
## samples' middle, the capital's place, set so their extent is centred on it).
func samples(m: RefCounted) -> void:
	var frame := Transform3D(Basis(Vector3.UP, SAMPLES_YAW), SAMPLES)
	var half := SAMPLES_SIZE * 0.5
	m.box("concrete", Vector3(-half.x, 0.0, -half.y), Vector3(half.x, SAMPLES_TOP, half.y), frame)
	var middle := frame * Vector3(0.1, SAMPLES_TOP, 0.06)
	Kit.place_prop(m, boxes, "doric_capital", middle, SAMPLES_YAW + 0.12, false)
	Kit.place_prop(m, boxes, "material_samples", middle, SAMPLES_YAW, false)
	boxes.append([SAMPLES + Vector3(0.0, SAMPLES_TOP * 0.5, 0.0), Vector3(SAMPLES_SIZE.x, SAMPLES_TOP, SAMPLES_SIZE.y), SAMPLES_YAW])

## The room's light (art_direction.md action 13). The bar: a faint neutral downlight at each of the shell's bar
## lamps, warm pools over the table, the press and the chest. The well room: the sky's light straight
## down through the rooflight onto the world (shadowing, the trees and roofs on their shadows as in an aerial
## photograph; the light's "sky" share, so it goes with the day), three spots in the rooflight's reveal (the lamps'
## share, so the world is lit at dusk), the clerestory's cool wash on the walls, pools under the loft over the desk
## and the shelves, a spot on the samples; the building's own lights low as a soft fill; a probe for each room's
## reflections. These are the room's own lights, steady with a run or without.
func lamps() -> void:
	var m := InteriorMesh.new()
	var points := Kit.lamp_points(self, shell_root, LAMPS)
	var centre := well_centre()
	var pools: Array[Vector3] = []
	for x in [9.2, 10.4, 11.6]:
		pools.append(Vector3(x, BAR_CEILING, BAR_TABLE.get_center().y))   # over the long table
	pools.append(Vector3(PRESS.x, BAR_CEILING, PRESS.z - 0.4))
	pools.append(Vector3(CHEST.get_center().x, BAR_CEILING, 6.2))
	pools.append(Vector3(PARTITION.get_center().x, BAR_CEILING, PARTITION.position.y - 0.5))
	pools.append(Vector3(SHELVES.get_center().x, BAR_CEILING, SHELVES.get_center().y))
	pools.append(Vector3(DESK_AT.x + 0.3, TALL - 0.3, DESK_AT.z))
	for x in [-12.2, -9.9, -6.8]:
		pools.append(Vector3(x, LOFT - 0.3, 6.3))
	var index := 0
	for at: Vector3 in points:
		# At the shell's own lamp markers: the bar's at its ceiling, the well room's high in it and under its loft.
		var y: float = BAR_CEILING if at.x > SPLIT else at.y
		var spot := Vector3(at.x, y, at.z)
		m.ring("steel", spot - Vector3(0, 0.004, 0), 0.09, 0.065, 20, Transform3D.IDENTITY, Vector3.DOWN)
		m.ring("downlight", spot - Vector3(0, 0.006, 0), 0.066, 0.0, 16, Transform3D.IDENTITY, Vector3.DOWN)
		Kit.downlight(self, "RoomLight_%d" % (index + 1), spot - Vector3(0, 0.03, 0), AISLE_ENERGY, 8.5 if y < 5.0 else 11.0, 48.0, false)
		index += 1
	for k in pools.size():
		var at: Vector3 = pools[k]
		m.ring("steel", at - Vector3(0, 0.004, 0), 0.09, 0.065, 20, Transform3D.IDENTITY, Vector3.DOWN)
		m.ring("downlight", at - Vector3(0, 0.006, 0), 0.066, 0.0, 16, Transform3D.IDENTITY, Vector3.DOWN)
		var pool := Kit.downlight(self, "PoolLight_%d" % k, at - Vector3(0, 0.03, 0), POOL_ENERGY, 5.5, POOL_ANGLE, false, Kit.WARM)
		pool.spot_angle_attenuation = 1.8
	var sample_at := Vector3(SAMPLES.x, TALL, SAMPLES.z)
	m.ring("steel", sample_at - Vector3(0, 0.004, 0), 0.09, 0.065, 20, Transform3D.IDENTITY, Vector3.DOWN)
	var sample_light := Kit.downlight(self, "SampleLight", sample_at - Vector3(0, 0.03, 0), 3.0, 9.0, 22.0, false, Kit.WARM)
	sample_light.spot_angle_attenuation = 1.4
	rooflight(m, centre)
	triangles += m.triangles()
	m.commit(self, "Lamps", false)
	# The sky in through the glass front and the clerestory band (the well room's walls' tops), as soft cool cones.
	for x in [-12.0, -7.0, -2.0, 2.5, 7.5]:
		Kit.window_fill(self, "WindowFill_%d" % int(x + 20.0), Vector3(x, 3.95, -4.75), Vector3(x, 0.0, 3.4), 1.1, 13.0, 72.0)
	for x in [-12.0, -7.0, -2.0, 2.0]:
		Kit.window_fill(self, "Clerestory_%d" % int(x + 20.0), Vector3(x, TALL - 0.4, -4.8), Vector3(x, 1.0, -1.5), 0.9, 11.0, 70.0)
		Kit.window_fill(self, "ClerestoryBack_%d" % int(x + 20.0), Vector3(x, TALL - 0.4, BACK - 0.2), Vector3(x, LOFT + 0.5, 4.0), 0.9, 9.0, 70.0)
	# The building's own lights low (at 0.9 they printed a bright pool on the ceiling over each); its glazing glows a
	# little more from outside instead (Kit.glass_gain()).
	Kit.building_lights(self, BUILDING_LIGHT, Kit.NEUTRAL, 8.0)
	Kit.glass_gain(shell_root, GLASS_GAIN)
	Kit.reflections(self, AABB(Vector3(SPLIT, 0.0, -4.9), Vector3(14.7 - SPLIT, BAR_CEILING, BACK + 4.9)), Vector3(9.5, 1.6, 0.6))
	Kit.reflections(self, AABB(Vector3(-14.7, 0.0, -4.9), Vector3(SPLIT + 14.7, TALL, BACK + 4.9)), Vector3(-3.0, 1.6, -1.0))
	# The dark floor throws little back up: the bounce off it (Kit.bounce()) weaker, so the ceiling keeps no pools.
	for light in find_children("Bounce_*", "SpotLight3D", false, false):
		light.set_meta("authored_energy", float(light.get_meta("authored_energy", light.light_energy)) * FLOOR_BOUNCE)
		light.light_energy *= FLOOR_BOUNCE

## The rooflight's light over the well: the sky's, straight down on the world (shadowing, the "sky" kind: the day's
## share), and three neutral spots set in its reveal (the "lamps" kind: dusk's), one casting the relief's shadows.
func rooflight(m: RefCounted, centre: Vector3) -> void:
	var sky := SpotLight3D.new()
	sky.name = "Rooflight"
	sky.position = Vector3(centre.x, TALL - 0.05, centre.z)
	sky.rotation = Vector3(-PI / 2, 0, 0)
	sky.light_color = Kit.SKY
	sky.light_energy = SKY_ENERGY
	sky.light_indirect_energy = 1.0
	sky.spot_range = 9.5
	sky.spot_angle = 36.0
	sky.spot_angle_attenuation = 0.5
	sky.shadow_enabled = true
	sky.shadow_blur = 2.0
	sky.shadow_bias = 0.03
	Kit.fade(sky)
	Kit.room_light(sky, "sky")
	add_child(sky)
	for k in 3:
		var z := centre.z + (k - 1) * 1.0
		m.ring("steel", Vector3(centre.x, TALL - 0.004, z), 0.09, 0.065, 20, Transform3D.IDENTITY, Vector3.DOWN)
		m.ring("downlight", Vector3(centre.x, TALL - 0.006, z), 0.066, 0.0, 16, Transform3D.IDENTITY, Vector3.DOWN)
		var spot := Kit.downlight(self, "WellLight_%d" % k, Vector3(centre.x, TALL - 0.03, z), WELL_LAMP_ENERGY, 9.5, 30.0, k == 1, TABLE_WHITE)
		spot.spot_angle_attenuation = 1.1
		spot.shadow_blur = 0.8
