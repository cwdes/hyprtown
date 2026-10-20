extends Node3D
## The Workshop, furnished (assets/nordic/buildings/claude_code.glb, tools/blender/nordic_claude_code.py):
## the room where the owner runs their own Claude Code
## session, each subagent the session starts working at a bench. A long hall under north lights:
##   the desk      walnut, on the concrete dais at the west end, facing back down the hall to the door, the way a
##                 foreman's desk faces the shop: its screen (claude_code_screen.gd) at seated height, square to the
##                 chair, so the owner sees the room over its top edge; the desk chair behind it (a seat facing the
##                 screen: C frames the glass)
##   the benches   three along each side wall, BENCH_Z: an oak bench on steel trestles under a pegboard of tools, a
##                 stool before it (a worker sits facing the wall, side-on to the desk), a pendant lamp over it
##   the board     of sessions inside the door, on the north wall (SESSIONS: ruled rows, blank)
##   the door lamp over the door, outside, under the porch's middle tooth
##
## What lights and moves here comes only from Claude Code's own reports (the plan's §4; AGENTS.md: nothing moves or
## lights for work the runtime hasn't reported). None reach the world yet, so the benches are empty, every bench lamp
## and the door lamp are dark, the board's rows are blank and the screen is dark glass. show_sessions() is where the
## session record will arrive (the server's, from Claude Code's hooks and `claude agents --json`): a bench's lamp lit
## while its worker is there (SubagentStart to SubagentStop), the door lamp while a session waits on the owner (a
## permission prompt, input needed), the board's rows the sessions listed. Nothing calls it yet but with nothing.
## The room's own fill (at the shell's Lamp_ markers) and the daylight are the room's, as in every home: they say
## nothing about work.
const Kit = preload("res://scripts/nordic/interiors/interior_kit.gd")
const InteriorMesh = preload("res://scripts/nordic/interiors/interior_mesh.gd")
const Screen = preload("res://scripts/nordic/interiors/claude_code_screen.gd")
const Typeface = preload("res://scripts/typeface.gd")
const MONO = preload("res://assets/fonts/plex_mono/IBMPlexMono-Regular.ttf")

## The shell's levels and faces (tools/blender/nordic_claude_code.py).
const WALL := 3.3
const GLASS := -3.9
const WEST := 5.2
const DAIS := 0.45
const DAIS_FRONT := 3.1
const LOW := 2.75
const HIGH := 3.8
## The teeth's depth: each north light's glass stands on the tooth north of it, from LOW + SLAB to HIGH.
const SLAB := 0.28
const TEETH := [[-3.7, -3.7 + 7.4 / 3.0], [-3.7 + 7.4 / 3.0, 3.7 - 7.4 / 3.0], [3.7 - 7.4 / 3.0, 3.7]]
## The benches' middles along the hall (z), the same on both walls; each BENCH_LENGTH long, BENCH_DEPTH from the wall,
## its top at BENCH_TOP. Indices 0 to 2 are the north wall's, door to desk, 3 to 5 the south wall's.
const BENCH_Z := [-1.65, 0.0, 1.65]
const BENCH_LENGTH := 1.3
const BENCH_DEPTH := 0.7
const BENCH_TOP := 0.9
## A bench's pendant: its shade's rim this high over the floor, over the bench's middle.
const PENDANT_Y := 1.95
## The desk (x, z in the room's frame) on the dais, and its top over the dais.
const DESK := Rect2(-0.95, 3.35, 1.9, 0.7)
const DESK_TOP := 0.74
## The desk chair's middle on the dais (facing -Z: the desk, the screen and the hall).
const CHAIR := Vector3(0.0, DAIS, 4.5)
## The seated eye in the desk chair (scripts/seating/: the steady anchor at the body's head, measured seated after the
## motion); the screen is turned square to it.
const EYE := Vector3(0.0, DAIS + 1.233, CHAIR.z - 0.082)
## The screen's glass: its middle SCREEN_DISTANCE from the eye, SCREEN_DOWN below the eye's level, its face square to
## the eye. Its top edge stands eight degrees under the eye's level, so the owner sees the hall over it, and its foot
## clears the desk.
const SCREEN_DISTANCE := 0.6
const SCREEN_DOWN := deg_to_rad(24.0)
## The glass: a 25-inch panel at 16:9 (the view, not its size, fits it to the window).
const SCREEN_SIZE := Vector2(0.56, 0.315)
const SCREEN_AT := EYE + Vector3(0.0, -sin(SCREEN_DOWN), -cos(SCREEN_DOWN)) * SCREEN_DISTANCE
## The board of sessions on the north wall inside the door: its middle and size (facing +X, the room).
const BOARD_AT := Vector3(-WALL + 0.035, 1.55, -3.05)
const BOARD_SIZE := Vector2(1.1, 0.76)
const BOARD_ROWS := 6
## The lamp over the door, outside under the porch's middle tooth: its lantern's middle.
const DOOR_LAMP_AT := Vector3(0.0, 2.88, -4.42)
## The lamps' colours when lit: a bench's warm, the door's the colour every home's sign burns while something waits
## for the owner (door_signs.gd WAITING).
const BENCH_WARM := Color(1.0, 0.74, 0.46)
const WAITING := Color(1.0, 0.36, 0.16)
## The room, inside its glass and walls (its own frame).
const ROOM := AABB(Vector3(-WALL, 0.0, GLASS), Vector3(WALL * 2.0, HIGH, WEST - GLASS))

var shell_root: Node3D
var screen: Node3D
## Each bench's lamp: {"glow": its bulb's material, "light": its SpotLight3D}, by bench index.
var bench_lamps: Array = []
var door_lamp := {}
var board_rows: Array[Label3D] = []
var boxes := []
var triangles := 0

func _ready() -> void:
	shell_root = Kit.shell(self)
	Kit.dress_shell(shell_root)
	var m := InteriorMesh.new()
	for index in 6:
		bench(m, index)
	desk(m)
	door_end(m)
	triangles += m.triangles()
	m.commit(self, "Furniture")
	var fixtures := InteriorMesh.new()
	for index in 6:
		pendant(fixtures, index)
	door_lamp_fixture(fixtures)
	triangles += fixtures.triangles()
	fixtures.commit(self, "Lamps", false)
	board()
	screen = Screen.new()
	screen.name = "Screen"
	screen.panel_size = SCREEN_SIZE
	screen.transform = Transform3D(Basis.looking_at(SCREEN_AT - EYE, Vector3.UP), SCREEN_AT) \
		.translated_local(Vector3(0.0, 0.0, -Screen.DEPTH))
	add_child(screen)
	daylight()
	Kit.colliders(self, boxes)
	show_sessions({})
	_north_lights.call_deferred()

func watch_world(world: Node3D) -> void:
	if screen != null:
		screen.setup(world)

## The world's connection to the Agora server (interiors.gd): the terminal's record reaches the screen on it.
func bind(sidecar: Node) -> void:
	if screen != null:
		screen.bind(sidecar)

# ---- the benches ------------------------------------------------------------------------------------------------------

## Bench `index`'s frame: its origin on the floor at the wall, at the bench's middle, +X out from the wall into the
## room (a worker on its stool faces -X: the wall).
static func bench_frame(index: int) -> Transform3D:
	var north := index < 3
	var z: float = BENCH_Z[index % 3]
	if north:
		return Transform3D(Basis.IDENTITY, Vector3(-WALL, 0.0, z))
	return Transform3D(Basis(Vector3.UP, PI), Vector3(WALL, 0.0, z))

## A joiner's bench against the wall: a thick oak top on square oak legs with a shelf under it, a vise at its end, a
## pegboard of hand tools over it on the wall, and a stool before it.
func bench(m: RefCounted, index: int) -> void:
	var f := bench_frame(index)
	var half := BENCH_LENGTH * 0.5
	var d := BENCH_DEPTH
	var top := BENCH_TOP
	m.box("oak", Vector3(0.02, top - 0.075, -half), Vector3(d, top, half), f)
	# Two black steel trestles, each two legs joined over the floor and under the top; the shelf's oak boards on them.
	for z in [-half + 0.08, half - 0.12]:
		for x in [0.07, d - 0.11]:
			m.box("steel", Vector3(x, 0.0, z), Vector3(x + 0.04, top - 0.075, z + 0.04), f)
		m.box("steel", Vector3(0.07, top - 0.115, z), Vector3(d - 0.07, top - 0.075, z + 0.04), f)
		m.box("steel", Vector3(0.07, 0.14, z), Vector3(d - 0.07, 0.17, z + 0.04), f)
	m.box("oak", Vector3(0.07, 0.17, -half + 0.08), Vector3(d - 0.07, 0.2, half - 0.08), f)
	# On the shelf: a box of timber offcuts or a parts tray, a coil; different on each bench.
	var rng := RandomNumberGenerator.new()
	rng.seed = 41 + index
	m.prop("parts_bins", f * Transform3D(Basis(Vector3.UP, -PI / 2), Vector3(0.3, 0.2, rng.randf_range(-0.2, 0.2))))
	# The vise at the bench's door end, on its front edge.
	m.prop("vise", f * Transform3D(Basis(Vector3.UP, -PI / 2), Vector3(d - 0.08, top, -half + 0.22)))
	# On the top: the few things a bench keeps (no work lies on it: nothing is being made).
	m.prop("spools", f * Transform3D(Basis(Vector3.UP, rng.randf_range(-0.3, 0.3) - PI / 2), Vector3(0.18, top, half - 0.35)))
	# The pegboard of tools on the wall over it.
	m.prop("pegboard", f * Transform3D(Basis(Vector3.UP, -PI / 2), Vector3(0.0, top + 0.16, 0.0)))
	boxes.append([f * Vector3(d * 0.5 + 0.01, top * 0.5, 0.0), Vector3(d - 0.02, top, BENCH_LENGTH), f.basis.get_euler().y])
	# The stool before it, facing the wall.
	m.prop("shop_stool", f * Transform3D(Basis(Vector3.UP, PI / 2), Vector3(d + 0.38, 0.0, 0.05)))

## The soffit's height over x (inside): each tooth rises from its valley to its ridge.
static func soffit(x: float) -> float:
	for tooth: Array in TEETH:
		var a: float = tooth[0]
		var b: float = tooth[1]
		if x >= a and x <= b:
			return LOW + (b - x) / (b - a) * (HIGH - LOW)
	return LOW

## A bench's pendant: a black steel dome on a rod from the soffit, its bulb and its light dark until a worker is there.
func pendant(m: RefCounted, index: int) -> void:
	var f := bench_frame(index)
	var local := Vector3(BENCH_DEPTH * 0.55, PENDANT_Y, 0.0)
	var at := f * local
	var ceiling := soffit(at.x) - 0.02
	m.box("steel", Vector3(at.x - 0.005, at.y + 0.2, at.z - 0.005), Vector3(at.x + 0.005, ceiling, at.z + 0.005))
	m.cylinder("steel", at + Vector3(0, 0.17, 0), 0.03, 0.04, 14)
	m.cylinder("steel", at, 0.2, 0.17, 28, Transform3D.IDENTITY, true, false, 0.05)
	m.cylinder("steel", Vector3(at.x, at.y + 0.2, at.z), 0.06, 0.02, 14)
	var bulb := MeshInstance3D.new()
	bulb.name = "BenchLamp_%d" % index
	var disc := CylinderMesh.new()
	disc.top_radius = 0.17
	disc.bottom_radius = 0.17
	disc.height = 0.004
	disc.radial_segments = 24
	bulb.mesh = disc
	bulb.position = at + Vector3(0, 0.01, 0)
	var glow := Kit.emissive(BENCH_WARM, 0.0, Color(0.05, 0.05, 0.05))
	bulb.material_override = glow
	bulb.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(bulb)
	var light := Kit.pendant(self, "BenchLight_%d" % index, at - Vector3(0, 0.03, 0), 3.0, 4.0, true, BENCH_WARM, 58.0)
	# Lit only by the session's record (show_sessions()), never scaled by the light's room share as a lamp of the room's.
	light.remove_meta("room")
	light.visible = false
	bench_lamps.append({"glow": glow, "light": light})

# ---- the desk ---------------------------------------------------------------------------------------------------------

## The foreman's desk: a walnut top on walnut pedestals with a closed front toward the hall, the screen standing in a slot
## near its back edge (its stand behind the glass), a lamp-less top (the screen is its light) with a notebook;
## the desk chair behind it.
func desk(m: RefCounted) -> void:
	var x0 := DESK.position.x
	var x1 := DESK.end.x
	var z0 := DESK.position.y
	var z1 := DESK.end.y
	var y := DAIS
	var top := DAIS + DESK_TOP
	m.box("walnut", Vector3(x0, top - 0.045, z0), Vector3(x1, top, z1))
	# The pedestals at either end, and the front panel toward the hall, set back under the top's edge.
	for x in [x0 + 0.03, x1 - 0.48]:
		m.box("walnut", Vector3(x, y, z0 + 0.04), Vector3(x + 0.45, top - 0.045, z1 - 0.03))
	m.box("walnut", Vector3(x0 + 0.48, y + 0.1, z0 + 0.04), Vector3(x1 - 0.48, top - 0.045, z0 + 0.065))
	# The pedestals' drawer lines, toward the chair.
	for x in [x0 + 0.03, x1 - 0.48]:
		for k in 3:
			var dy: float = y + 0.12 + k * 0.2
			m.box("soot", Vector3(x + 0.02, dy, z1 - 0.031), Vector3(x + 0.43, dy + 0.006, z1 - 0.028))
	# The screen's stand: a black steel blade rising out of a slot in the top behind the glass.
	var stand := SCREEN_AT + (SCREEN_AT - EYE).normalized() * 0.03
	m.box("steel", Vector3(-0.09, top - 0.05, stand.z - 0.012), Vector3(0.09, stand.y - 0.05, stand.z + 0.012))
	m.box("soot", Vector3(-0.32, top, SCREEN_AT.z - 0.03), Vector3(0.32, top + 0.002, SCREEN_AT.z + 0.07))
	# A notebook and a pencil to the right of the screen, a mug to its left.
	m.prop("notebooks", Transform3D(Basis(Vector3.UP, 0.25), Vector3(0.62, top, 3.8)))
	boxes.append([Vector3(DESK.get_center().x, y + DESK_TOP * 0.5, DESK.get_center().y), Vector3(DESK.size.x, DESK_TOP, DESK.size.y), 0.0])
	Kit.place_prop(m, boxes, "desk_chair", CHAIR, 0.0, false)

# ---- the door end -----------------------------------------------------------------------------------------------------

## By the door, opposite the board: a tool chest against the south wall.
func door_end(m: RefCounted) -> void:
	Kit.place_prop(m, boxes, "tool_chest", Vector3(WALL - 0.3, 0.0, -3.1), PI / 2)

## The board of sessions: a graphite slate in an oak frame, its title and ruled rows painted in the code face, the rows
## blank (no session is reported: show_sessions()).
func board() -> void:
	var holder := Node3D.new()
	holder.name = "SessionsBoard"
	holder.transform = Transform3D(Basis(Vector3.UP, PI / 2), BOARD_AT)
	add_child(holder)
	var m := InteriorMesh.new()
	var half := BOARD_SIZE * 0.5
	m.box("oak", Vector3(-half.x - 0.04, -half.y - 0.04, -0.03), Vector3(half.x + 0.04, half.y + 0.04, 0.0))
	m.commit(holder, "Frame")
	var slate := MeshInstance3D.new()
	slate.name = "Slate"
	var quad := QuadMesh.new()
	quad.size = BOARD_SIZE
	slate.mesh = quad
	slate.position = Vector3(0, 0, 0.002)
	var face := StandardMaterial3D.new()
	face.albedo_color = Color(0.1, 0.11, 0.12)
	face.roughness = 0.8
	slate.material_override = face
	holder.add_child(slate)
	var paint := Color(0.86, 0.85, 0.8)
	_paint(holder, "SESSIONS", Vector3(0.0, half.y - 0.085, 0.004), 0.0011, Typeface.file(500), paint)
	var rule := InteriorMesh.new()
	var pitch := (BOARD_SIZE.y - 0.2) / BOARD_ROWS
	for k in BOARD_ROWS:
		var y := half.y - 0.17 - k * pitch
		rule.box("paper", Vector3(-half.x + 0.07, y - 0.001, 0.003), Vector3(half.x - 0.07, y + 0.001, 0.0035), Transform3D.IDENTITY, Color(0.55, 0.55, 0.53))
		board_rows.append(_paint(holder, "", Vector3(0.0, y - pitch * 0.5, 0.004), 0.0007, MONO, paint))
	rule.commit(holder, "Rules", false)

func _paint(parent: Node3D, text: String, at: Vector3, pixel: float, font: Font, colour: Color) -> Label3D:
	var label := Label3D.new()
	label.text = text
	label.font = font
	label.font_size = 64
	label.pixel_size = pixel
	label.position = at
	label.modulate = colour
	label.outline_size = 0
	label.shaded = true
	label.double_sided = false
	label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	label.visibility_range_end = 16.0
	parent.add_child(label)
	return label

## The lamp over the door: a frosted glass lantern in a black steel cage on a rod from the porch's soffit.
func door_lamp_fixture(m: RefCounted) -> void:
	var at := DOOR_LAMP_AT
	var ceiling := soffit(at.x) - 0.02
	m.box("steel", Vector3(at.x - 0.005, at.y + 0.13, at.z - 0.005), Vector3(at.x + 0.005, ceiling, at.z + 0.005))
	m.box("steel", at + Vector3(-0.075, 0.11, -0.075), at + Vector3(0.075, 0.13, 0.075))
	m.box("steel", at + Vector3(-0.07, -0.13, -0.07), at + Vector3(0.07, -0.11, 0.07))
	for x in [-0.07, 0.058]:
		for z in [-0.07, 0.058]:
			m.box("steel", at + Vector3(x, -0.11, z), at + Vector3(x + 0.012, 0.11, z + 0.012))
	var lantern := MeshInstance3D.new()
	lantern.name = "DoorLamp"
	var core := BoxMesh.new()
	core.size = Vector3(0.12, 0.21, 0.12)
	lantern.mesh = core
	lantern.position = at
	var glow := Kit.emissive(WAITING, 0.0, Color(0.16, 0.15, 0.13))
	glow.roughness = 0.25
	lantern.material_override = glow
	lantern.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(lantern)
	var light := OmniLight3D.new()
	light.name = "DoorLampLight"
	light.position = at - Vector3(0, 0.05, 0)
	light.light_color = WAITING
	light.omni_range = 5.0
	light.shadow_enabled = false
	Kit.fade(light)
	light.visible = false
	add_child(light)
	door_lamp = {"glow": glow, "light": light}

# ---- the light --------------------------------------------------------------------------------------------------------

func daylight() -> void:
	Kit.building_lights(self, 0.55, Kit.WARM)
	Kit.reflections(self, ROOM, Vector3(0.0, 1.5, 0.0))
	north_lights()

## The sky's light through the north lights: an area light along each strip of glass, just inside it, shining south
## and down into the hall (as Kit.window_lights() does for a glass wall; it lays none for glass this shallow, and would
## turn the southern valley's strip the wrong way). Named as the kit's, so the exposure zone draws them only while the
## room can be seen (interiors/exposure_zone.gd).
const NORTH_LIGHT_ENERGY := 1.4

func north_lights() -> void:
	if not ClassDB.class_exists("AreaLight3D"):
		return
	var Budget: GDScript = load("res://scripts/nordic/budget.gd")
	var length := WEST - GLASS
	for index in TEETH.size():
		var a: float = TEETH[index][0]
		var glass_x := a + 0.1 if index == 0 else a
		var light: Light3D = ClassDB.instantiate("AreaLight3D")
		light.name = "WindowLight_north_%d" % index
		light.position = Vector3(glass_x + 0.12, (LOW + SLAB + HIGH) * 0.5, (GLASS + WEST) * 0.5)
		light.basis = Basis.looking_at(Vector3(1.0, -0.55, 0.0).normalized(), Vector3.UP)
		light.light_color = Kit.DAYLIGHT
		light.light_energy = NORTH_LIGHT_ENERGY * length / Kit.WINDOW_BAY
		light.light_specular = 0.3
		light.light_indirect_energy = 0.0
		light.set("light_size", 0.0)
		light.set("area_size", Vector2(length, HIGH - LOW - SLAB))
		light.set("area_range", 8.0)
		light.shadow_enabled = false
		light.light_cull_mask = Budget.INDOOR_MASK
		Kit.fade(light)
		Kit.room_light(light, "window")
		add_child(light)

## The north lights' spill. The kit lays a warm spill out through every glass plane, onto the deck before it; the
## north lights have none under them, and their spill would pool warm light on the benches at dusk, as if their lamps
## were lit: taken out. Run after the room's furnishing (interiors.gd lays it after _ready()).
func _north_lights() -> void:
	for child in get_children():
		var light := child as Light3D
		if light == null:
			continue
		if String(light.name).begins_with("WindowSpill_") and light.position.y > LOW:
			light.queue_free()

# ---- the records ------------------------------------------------------------------------------------------------------

## The session record as the server will report it (none does yet: the plan's step 3). Each field lights only what
## it says, and an empty record leaves every lamp dark and the board blank:
##   "benches"  the benches with a worker at them now (indices 0 to 5): their lamps lit
##   "waiting"  true while a session waits on the owner: the door lamp lit
##   "sessions" the board's rows, each {"name", "folder", "state"}
func show_sessions(record: Dictionary) -> void:
	var at_work: Array = record.get("benches", [])
	for index in bench_lamps.size():
		var on := at_work.has(index)
		var lamp: Dictionary = bench_lamps[index]
		(lamp["glow"] as StandardMaterial3D).emission_energy_multiplier = 6.0 if on else 0.0
		(lamp["light"] as Light3D).visible = on
	var waiting := bool(record.get("waiting", false))
	if not door_lamp.is_empty():
		(door_lamp["glow"] as StandardMaterial3D).emission_energy_multiplier = 5.0 if waiting else 0.0
		(door_lamp["light"] as Light3D).visible = waiting
		(door_lamp["light"] as Light3D).light_energy = 2.4 if waiting else 0.0
	var sessions: Array = record.get("sessions", [])
	for index in board_rows.size():
		var row: Dictionary = sessions[index] if index < sessions.size() and sessions[index] is Dictionary else {}
		board_rows[index].text = "" if row.is_empty() else "%s  %s  %s" % [row.get("name", ""), row.get("folder", ""), row.get("state", "")]

## What the room shows now (tests): the bench lamps lit, whether the door lamp is, the board's rows with words.
func shown() -> Dictionary:
	var lit := []
	for index in bench_lamps.size():
		if (bench_lamps[index]["light"] as Light3D).visible:
			lit.append(index)
	var rows := board_rows.filter(func(row: Label3D): return row.text != "").size()
	return {"benches": lit, "waiting": not door_lamp.is_empty() and (door_lamp["light"] as Light3D).visible, "rows": rows}
