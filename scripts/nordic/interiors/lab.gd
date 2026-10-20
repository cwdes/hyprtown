extends Node3D
## The Project Lab, furnished (assets/nordic/buildings/lab.glb, tools/blender/nordic_lab.py; DECISIONS 148): the Lab
## lead's analysis room on the north plot. The long concrete back wall carries the pin board
## (pin_board.gd), a north-light slot in the roof washing down it; three wall screens on the concrete -X wall show the
## lab's dashboards (scripts/browser/lab_screen.gd, placed by interiors.gd); the Analyst's newest chart is pinned on
## the board's left end (CHART_AT, DECISIONS 204); a long steel-and-oak desk in the middle with
## a black anglepoise lamp at its end, its warm beam raking across the cork so every pin throws a shadow; banker's boxes
## of records under the screens.
##
## From the records only (the `lab` message, sidecar/agora_sidecar/lab.py; scripts/sidecar_client.gd `lab_changed`):
## the board's cards and strings, and the task card pinned on it while the Lab lead's task runs or waits for review.
## The desk lamp is the board's light, lit always; it says nothing about work. Until the charter names the Lab lead the
## board stands bare (`lab.state` "absent").
const Kit = preload("res://scripts/nordic/interiors/interior_kit.gd")
const InteriorMesh = preload("res://scripts/nordic/interiors/interior_mesh.gd")
const PinBoard = preload("res://scripts/nordic/interiors/pin_board.gd")

const CEILING := 3.5
const LAMPS := [Vector3(-1.6, 2.9, -1.2), Vector3(1.6, 2.9, -1.2)]
## The board on the back wall's inside face (z 3.2), its cork's centre, facing the room (-Z).
const BOARD_AT := Vector3(-0.4, 1.72, 3.18)
## The desk (x, z in the room's frame) and its top.
const DESK := Rect2(-0.5, -0.15, 3.0, 0.8)
const DESK_TOP := 0.76
## The Analyst's desk chair behind the desk (facing -Z, the desk and its monitor before it): it works seated, the keys,
## the papers it reads, the checklist and the stamp all within reach (2026-10-10: it stood 0.4 m back from a 0.76 m
## desk, its hands 15 cm over the keys).
const ANALYST_CHAIR := Vector3(1.4, 0.0, 0.9)
## The screens on the -X wall (its inside face x -4.25), facing +X: their centres, left to right as you face them.
const SCREENS := {"foia": Vector3(-4.19, 1.62, -2.3), "anomalies": Vector3(-4.19, 1.62, -0.75), "flags": Vector3(-4.19, 1.62, 0.8)}
const SCREEN_SIZE := Vector2(1.3, 0.731)
## The Analyst's newest chart (DECISIONS 204): a screen pinned on the board's left end (pin_board.gd CHART_CENTRE), its
## back's middle on the chart's mount, facing the room (-Z). Placed by interiors.gd (scripts/browser/chart_screen.gd).
const CHART_AT := Vector3(BOARD_AT.x - PinBoard.CHART_CENTRE.x, BOARD_AT.y + PinBoard.CHART_CENTRE.y, BOARD_AT.z - 0.04)
## The room inside its glass and walls (its own frame): where the Lab's chart may be seen from.
const ROOM := AABB(Vector3(-4.25, 0.0, -3.5), Vector3(8.65, CEILING, 6.7))
## Where E at the board is offered from: before its middle, at standing height.
const BOARD_SPOT := Vector3(-0.4, 1.4, 2.2)

var shell_root: Node3D
var board: Node3D
var board_spot: Node3D
var desk_light: SpotLight3D
var boxes := []
var triangles := 0
var client: Node

func _ready() -> void:
	shell_root = Kit.shell(self)
	Kit.dress_shell(shell_root)
	var m := InteriorMesh.new()
	desk(m)
	records_boxes(m)
	evidence(m)
	triangles += m.triangles()
	m.commit(self, "Furniture")
	Kit.prop_lights(self, m)
	var fixtures := InteriorMesh.new()
	lamps(fixtures)
	desk_lamp(fixtures)
	triangles += fixtures.triangles()
	fixtures.commit(self, "Lamps", false)
	board = PinBoard.new()
	board.name = "Board"
	board.transform = Transform3D(Basis(Vector3.UP, PI), BOARD_AT)
	add_child(board)
	board_spot = Node3D.new()
	board_spot.name = "BoardSpot"
	board_spot.position = BOARD_SPOT
	add_child(board_spot)
	daylight()
	boxes.append_array([
		[Vector3(DESK.get_center().x, DESK_TOP * 0.5, DESK.get_center().y), Vector3(DESK.size.x, DESK_TOP, DESK.size.y), 0.0],
		[Vector3(-3.9, 0.2, -1.5), Vector3(0.6, 0.4, 1.6), 0.0],
	])
	Kit.colliders(self, boxes)
	show_lab({})

## A long desk: an oak top on black steel trestles, papers, a stack of case files, a mug.
func desk(m: RefCounted) -> void:
	var x0 := DESK.position.x
	var x1 := DESK.end.x
	var z0 := DESK.position.y
	var z1 := DESK.end.y
	m.box("oak", Vector3(x0, DESK_TOP - 0.04, z0), Vector3(x1, DESK_TOP, z1))
	for x in [x0 + 0.15, x1 - 0.2]:
		m.box("steel", Vector3(x, 0.0, z0 + 0.05), Vector3(x + 0.05, DESK_TOP - 0.04, z0 + 0.09))
		m.box("steel", Vector3(x, 0.0, z1 - 0.09), Vector3(x + 0.05, DESK_TOP - 0.04, z1 - 0.05))
		m.box("steel", Vector3(x, DESK_TOP - 0.1, z0 + 0.05), Vector3(x + 0.05, DESK_TOP - 0.04, z1 - 0.05))
	m.prop("paper_stack", Transform3D(Basis(Vector3.UP, 0.15), Vector3(x0 + 0.45, DESK_TOP, z0 + 0.3)))
	m.prop("paper_stack", Transform3D(Basis(Vector3.UP, -0.4), Vector3(x0 + 1.1, DESK_TOP, z0 + 0.45)))
	m.prop("book_stack", Transform3D(Basis(Vector3.UP, 0.5), Vector3(x0 + 2.45, DESK_TOP, z0 + 0.2)))
	# Loose index cards waiting to be pinned, and a coil of red yarn.
	for k in 5:
		var at := Vector3(x0 + 0.75 + k * 0.07, DESK_TOP + 0.002 + k * 0.001, z0 + 0.62 - k * 0.02)
		m.box("paper", at, at + Vector3(0.15, 0.001, 0.1), Transform3D(Basis(Vector3.UP, 0.2 * k - 0.3), Vector3.ZERO))
	m.cylinder("leather", Vector3(x0 + 0.5, DESK_TOP, z0 + 0.22), 0.05, 0.03, 14)
	# The Analyst's own chair behind it.
	Kit.place_prop(m, boxes, "desk_chair", ANALYST_CHAIR, 0.0, false)
	# A wool rug under it, and a chair at its front for whoever comes in to go through the board.
	m.box("jute", Vector3(x0 - 0.6, 0.0, z0 - 1.1), Vector3(x1 + 0.4, 0.012, z1 + 0.9), Transform3D.IDENTITY, Color.WHITE, ["bottom"])
	chair(m, Transform3D(Basis.IDENTITY, Vector3(DESK.get_center().x - 0.5, 0.0, z0 - 0.42)))

## A plain chair facing its +Z (toward the desk), a seat you can take.
func chair(m: RefCounted, frame: Transform3D) -> void:
	for x in [-0.2, 0.17]:
		for z in [-0.2, 0.17]:
			m.box("steel", Vector3(x, 0.0, z), Vector3(x + 0.03, 0.45, z + 0.03), frame)
	m.box("leather", Vector3(-0.21, 0.45, -0.21), Vector3(0.21, 0.49, 0.21), frame)
	for x in [-0.2, 0.17]:
		m.box("steel", Vector3(x, 0.49, -0.2), Vector3(x + 0.03, 0.85, -0.17), frame)
	m.box("oak", Vector3(-0.21, 0.74, -0.22), Vector3(0.21, 0.85, -0.18), frame)
	m.seat("walnut_chair", frame * Transform3D(Basis(Vector3.UP, PI), Vector3(0.0, 0.0, -0.06)))

## The analyst's furniture (each workplace reads as its job at a glance): a light
## table by the side glass, its opal top lit softly always (room furniture, like the desk lamp: it says nothing about
## work), photographs, a contact sheet, a strip of negatives and a brass loupe on it; evidence boxes stacked at the
## board's foot, tagged; a steel card-file cabinet by the screens. Clear of the ways to the screens and the board.
const LIGHT_TABLE := Rect2(3.35, -1.55, 0.72, 1.3)
const LIGHT_TABLE_TOP := 0.9

func evidence(m: RefCounted) -> void:
	var x0 := LIGHT_TABLE.position.x
	var x1 := LIGHT_TABLE.end.x
	var z0 := LIGHT_TABLE.position.y
	var z1 := LIGHT_TABLE.end.y
	var top := LIGHT_TABLE_TOP
	# Black steel legs and a frame, the opal glass inset in it.
	for x in [x0 + 0.03, x1 - 0.06]:
		for z in [z0 + 0.03, z1 - 0.06]:
			m.box("steel", Vector3(x, 0.0, z), Vector3(x + 0.03, top - 0.04, z + 0.03))
	m.box("steel", Vector3(x0, top - 0.06, z0), Vector3(x1, top - 0.02, z1))
	m.box("steel", Vector3(x0, top - 0.02, z0), Vector3(x1, top, z0 + 0.03))
	m.box("steel", Vector3(x0, top - 0.02, z1 - 0.03), Vector3(x1, top, z1))
	m.box("steel", Vector3(x0, top - 0.02, z0), Vector3(x0 + 0.03, top, z1))
	m.box("steel", Vector3(x1 - 0.03, top - 0.02, z0), Vector3(x1, top, z1))
	m.box("steel", Vector3(x0 + 0.05, 0.18, z0 + 0.05), Vector3(x1 - 0.05, 0.2, z1 - 0.05))
	m.box("light_soft", Vector3(x0 + 0.03, top - 0.012, z0 + 0.03), Vector3(x1 - 0.03, top - 0.01, z1 - 0.03))
	# Photographs laid on the glass (dark prints with a white border), a contact sheet, a strip of negatives.
	var rng := RandomNumberGenerator.new()
	rng.seed = 23
	for k in 6:
		var at := Vector3(rng.randf_range(x0 + 0.14, x1 - 0.14), top - 0.008 + k * 0.0006, rng.randf_range(z0 + 0.15, z1 - 0.15))
		var turn := Transform3D(Basis(Vector3.UP, rng.randf_range(-0.4, 0.4)), at)
		m.box("paper", Vector3(-0.065, 0.0, -0.05), Vector3(0.065, 0.001, 0.05), turn)
		m.box("graphite", Vector3(-0.055, 0.001, -0.04), Vector3(0.055, 0.0015, 0.04), turn, Color(0.8, 0.78, 0.75))
	var strip := Transform3D(Basis(Vector3.UP, 0.12), Vector3((x0 + x1) * 0.5, top - 0.008, z0 + 0.2))
	m.box("soot", Vector3(-0.025, 0.0, -0.22), Vector3(0.025, 0.0012, 0.22), strip)
	var loupe := Vector3(x0 + 0.2, top - 0.008, z1 - 0.25)
	m.cylinder("brass", loupe, 0.024, 0.045, 14, Transform3D.IDENTITY, true, false, 0.018)
	# Evidence boxes stacked at the board's foot (its right end), a red tag on each, and a steel card-file cabinet by
	# the screens' wall.
	for k in 4:
		var at := Vector3(2.15 + (k % 2) * 0.45, (k / 2) * 0.44, 2.88)
		Kit.place_prop(m, boxes, "archive_boxes", at, PI + 0.06 * (k - 1.5), k < 2)
		m.box("card", at + Vector3(-0.06, 0.25, -0.172), at + Vector3(0.06, 0.32, -0.17), Transform3D.IDENTITY, Color(0.8, 0.2, 0.15))
	Kit.place_prop(m, boxes, "record_cabinet", Vector3(-3.95, 0.0, 2.15), PI / 2)
	boxes.append([Vector3((x0 + x1) * 0.5, top * 0.5, (z0 + z1) * 0.5), Vector3(x1 - x0, top, z1 - z0), 0.0])

## Banker's boxes of records under the screens: the requests' replies, kraft card, a label on each end.
func records_boxes(m: RefCounted) -> void:
	for k in 3:
		var z := -2.25 + k * 0.52
		m.box("kraft", Vector3(-4.2, 0.0, z), Vector3(-3.6, 0.27, z + 0.42))
		m.box("paper", Vector3(-3.598, 0.1, z + 0.12), Vector3(-3.597, 0.2, z + 0.3))
	m.box("kraft", Vector3(-4.18, 0.27, -2.15), Vector3(-3.62, 0.54, -1.75), Transform3D(Basis(Vector3.UP, 0.06), Vector3.ZERO))

## Pendants at the shell's Lamp_ markers.
func lamps(m: RefCounted) -> void:
	var points := Kit.lamp_points(self, shell_root, LAMPS)
	for index in points.size():
		var at: Vector3 = points[index]
		m.box("steel", Vector3(at.x - 0.004, at.y + 0.1, at.z - 0.004), Vector3(at.x + 0.004, CEILING, at.z + 0.004))
		m.cylinder("steel", at, 0.16, 0.14, 24, Transform3D.IDENTITY, false, false, 0.03)
		m.ring("light", at + Vector3(0, 0.015, 0), 0.14, 0.0, 20, Transform3D.IDENTITY, Vector3.DOWN)
		Kit.pendant(self, "RoomLight_%d" % (index + 1), at - Vector3(0, 0.05, 0), 1.2, 5.5, index == 0)

## The anglepoise at the desk's +X end: a black base, two arms, a cone head turned to the board, and its warm beam
## raking across the cork from the side, low, so the cards and pins throw shadows.
func desk_lamp(m: RefCounted) -> void:
	var base := Vector3(DESK.end.x - 0.25, DESK_TOP, DESK.end.y - 0.18)
	var elbow := base + Vector3(-0.1, 0.42, 0.12)
	var head := elbow + Vector3(-0.22, 0.12, 0.22)
	m.cylinder("graphite", base, 0.08, 0.025, 18)
	_rod(m, base + Vector3(0, 0.025, 0), elbow)
	_rod(m, elbow, head)
	var aim := (BOARD_AT + Vector3(-1.6, -0.15, 0) - head).normalized()
	var turn := Basis.looking_at(aim, Vector3.UP) * Basis(Vector3.RIGHT, -PI / 2)
	m.cylinder("graphite", Vector3(0, -0.02, 0), 0.03, 0.05, 14, Transform3D(turn, head))
	m.cylinder("graphite", Vector3(0, 0.03, 0), 0.04, 0.13, 18, Transform3D(turn, head), false, false, 0.11)
	m.ring("light", Vector3(0, 0.155, 0), 0.1, 0.0, 18, Transform3D(turn, head), Vector3.UP)
	desk_light = SpotLight3D.new()
	desk_light.name = "DeskLamp"
	desk_light.light_color = Kit.AMBER
	desk_light.light_energy = 9.0
	desk_light.spot_range = 7.5
	desk_light.spot_angle = 30.0
	desk_light.spot_angle_attenuation = 0.8
	desk_light.shadow_enabled = true
	Kit.fade(desk_light)  # Like every other room light: its shadow ends at SHADOW_FADE, the light at LIGHT_FADE.
	desk_light.transform = Transform3D(Basis.looking_at(aim, Vector3.UP), head + aim * 0.14)
	add_child(desk_light)

func _rod(m: RefCounted, a: Vector3, b: Vector3) -> void:
	var along := b - a
	var basis := Basis.looking_at(along.normalized(), Vector3.FORWARD if absf(along.normalized().y) < 0.99 else Vector3.RIGHT)
	basis = basis * Basis(Vector3.RIGHT, -PI / 2)
	m.cylinder("graphite", Vector3.ZERO, 0.009, along.length(), 8, Transform3D(basis, a), true, true)

## The daylight in through the front and side glass and down the board from the roof's slot.
func daylight() -> void:
	Kit.window_fill(self, "WindowFill_front", Vector3(0.0, 3.0, -4.2), Vector3(0.0, 0.0, 1.0), 0.6, 9.0, 72.0)
	Kit.window_fill(self, "WindowFill_side", Vector3(5.2, 3.0, 0.0), Vector3(-1.0, 0.0, 0.0), 0.5, 9.0, 72.0)
	Kit.downlight(self, "BoardWash", Vector3(-0.4, 3.45, 2.75), 0.5, 4.5, 75.0)
	Kit.building_lights(self, 0.9, Kit.WARM)
	Kit.reflections(self, ROOM, Vector3(0.0, 1.4, 0.0))

# ---- the records ----------------------------------------------------------------------------------------------

## Follows the Lab's record of the project as the server reports it (kept as last seen while offline).
func bind(sidecar: Node) -> void:
	client = sidecar
	if sidecar.has_signal("lab_changed"):
		sidecar.lab_changed.connect(func(lab): show_lab(lab))
	show_lab(sidecar.get("lab") if sidecar.get("lab") is Dictionary else {})

func show_lab(lab: Dictionary) -> void:
	if board == null:
		return
	if str(lab.get("state", "")) in ["", "absent"]:
		board.show_board({"absent": true})
		return
	board.show_board(lab)
