extends Node3D
## Genesis's cliff house, furnished (assets/nordic/buildings/genesis_cliff_house.glb): small, bookish and a little
## mythic, a purposeful miniature of a classical library and hall in the Nordic materials. The library: oak shelves of books along its back and west walls, two leather reading chairs by the
## glass, a navy rug with a brass compass rose, a brass armillary sphere on a stand. The reading
## room, the tall concrete room beside it: bookshelves to the ceiling on two walls with a library ladder, a walnut
## reading table under a low pendant with a large printed map of the Nordic world on it (shaders/nordic_map.gdshader,
## after 01_site_plan.jpg: the same islands as the glass model in Builder's hall), a lectern with an open book before
## the tall narrow window, and high above, a brass ring of light. Warm lamps at the shell's Lamp_ markers. The books
## are the props' paper atlas (books.gd: real-looking spines, gilt titles, covers); the Blender props add a globe, the
## armillary, a brass reading lamp and a candelabra on the map's far corners, candles lit between the reading chairs, a
## basket of rolled maps and stacks of old books and scrolls. Calm, not cluttered; nothing here depends on the Agora
## server.
const Kit = preload("res://scripts/nordic/interiors/interior_kit.gd")
const InteriorMesh = preload("res://scripts/nordic/interiors/interior_mesh.gd")
const Books = preload("res://scripts/nordic/interiors/books.gd")
const MAP_SHADER := preload("res://shaders/nordic_map.gdshader")

const LAMPS := [Vector3(-1.6, 2.8, 0.6), Vector3(2.9, 4.8, 0.4), Vector3(2.9, 2.2, 1.6)]
const LIBRARY_CEILING := 3.4
const TOWER_CEILING := 6.2
## The reading table and the map on it (1.5 x 0.97 m, a 1.55:1 sheet).
const TABLE := Rect2(2.05, 0.55, 1.7, 1.16)
## A chart table, standing height (2026-10-10: at 0.76 m Genesis, 2.2 m tall, bent double and its hands still hung
## 20 cm over the map), with a tall stool for whoever sits at it.
const TABLE_TOP := 0.92
const MAP := Vector2(1.5, 0.97)

var shell_root: Node3D
var map: MeshInstance3D
var books := 0
var triangles := 0
## The landmark: how much more its glass glows than another home's, and its own lights' strength (Kit.building_lights).
const LANDMARK_GLOW := 2.4
const LANDMARK_LIGHT := 1.3
## The Blender props furnishing it (assets/nordic/props/), by name: how many of each.
var props_used := {}
## Furniture colliders [centre, size, yaw] (Kit.colliders), the props' own boxes among them.
var boxes := []

func _ready() -> void:
	shell_root = Kit.shell(self)
	Kit.dress_shell(shell_root)
	Kit.glass_gain(shell_root, LANDMARK_GLOW)
	var m := InteriorMesh.new()
	var rng := RandomNumberGenerator.new()
	rng.seed = 7
	library(m, rng)
	reading_room(m, rng)
	triangles += m.triangles()
	props_used = m.props_used
	m.commit(self, "Furniture")
	Kit.prop_lights(self, m)
	var fixtures := InteriorMesh.new()
	lamps(fixtures)
	triangles += fixtures.triangles()
	# The lamps' own shades cast no shadows: a pendant's shade would print a hard disc on the ceiling.
	fixtures.commit(self, "Lamps", false)
	daylight()
	map = map_sheet()
	boxes.append_array([
		[Vector3(-1.45, 1.7, 3.02), Vector3(5.5, 3.4, 0.36), 0.0],          # the library's back shelves
		[Vector3(-4.02, 1.7, 2.2), Vector3(0.36, 3.4, 1.3), 0.0],           # the west shelves, north of the door
		[Vector3(-4.02, 1.7, -1.35), Vector3(0.36, 3.4, 2.3), 0.0],         # and south of it
		[Vector3(-3.3, 0.4, -1.55), Vector3(0.8, 0.8, 0.8), 0.5],           # a reading chair
		[Vector3(-2.4, 0.4, -1.75), Vector3(0.8, 0.8, 0.8), -0.3],          # the other
		[Vector3(2.9, 3.0, 3.02), Vector3(2.6, 6.0, 0.36), 0.0],            # the reading room's tall shelves
		[Vector3(4.02, 3.0, 1.65), Vector3(0.36, 6.0, 2.3), 0.0],
		[TABLE.get_center().x * Vector3(1, 0, 0) + Vector3(0, TABLE_TOP * 0.5, TABLE.get_center().y), Vector3(TABLE.size.x, TABLE_TOP, TABLE.size.y), 0.0],
		[Vector3(3.05, 0.55, -2.35), Vector3(0.6, 1.1, 0.5), 0.0],          # the lectern
	])
	Kit.colliders(self, boxes)

## Shelving along a wall: oak uprights and shelves, books on each shelf. The shelf runs along frame's +X from 0 to
## `length`, its face at z = 0 and its back at z = `depth`, spines facing the frame's -Z; shelves every `pitch` from
## `base` to `top`.
func shelves(m: RefCounted, rng: RandomNumberGenerator, frame: Transform3D, length: float, depth: float, base: float, top: float, pitch: float, bay := 0.9) -> void:
	var bays := maxi(1, int(round(length / bay)))
	for k in bays + 1:
		var x := length * k / bays
		m.box("oak", Vector3(x - 0.02, 0.0, 0.0), Vector3(x + 0.02, top, depth), frame, Color.WHITE, ["back"])
	m.box("oak", Vector3(-0.02, top, 0.0), Vector3(length + 0.02, top + 0.05, depth), frame, Color.WHITE, ["back"])
	m.box("oak", Vector3(-0.02, 0.0, 0.0), Vector3(length + 0.02, base, depth), frame, Color.WHITE, ["back"])
	var y := base
	while y + pitch <= top + 0.001:
		m.box("oak", Vector3(0.0, y - 0.025, 0.0), Vector3(length, y, depth), frame, Color.WHITE, ["back", "bottom"] if y > base else ["back"])
		for k in bays:
			var x0 := length * k / bays + 0.02
			var x1 := length * (k + 1) / bays - 0.02
			books += Books.row(m, frame * Transform3D(Basis.IDENTITY, Vector3(x0, y, 0.02)), x1 - x0, pitch - 0.03, depth - 0.04, rng, 0.88)
		y += pitch

func library(m: RefCounted, rng: RandomNumberGenerator) -> void:
	# Along the back wall (its face at z 3.2), and the west wall either side of the door (x -4.2).
	shelves(m, rng, Transform3D(Basis.IDENTITY, Vector3(-4.18, 0.0, 2.84)), 5.46, 0.36, 0.12, 3.3, 0.45)
	var west := Basis(Vector3.UP, -PI / 2)   # running north along the wall, spines facing east (+X)
	shelves(m, rng, Transform3D(west, Vector3(-3.84, 0.0, 1.5)), 1.3, 0.36, 0.12, 3.3, 0.45, 0.65)
	shelves(m, rng, Transform3D(west, Vector3(-3.84, 0.0, -2.5)), 2.3, 0.36, 0.12, 3.3, 0.45, 0.8)
	# The rug and its compass rose, brass lines inlaid in navy wool.
	var centre := Vector3(-1.6, 0.0, 0.4)
	m.box("navy", centre + Vector3(-1.5, 0.0, -1.1), centre + Vector3(1.5, 0.012, 1.1), Transform3D.IDENTITY, Color.WHITE, ["bottom"])
	var y := 0.0125
	m.ring("brass", centre + Vector3(0, y, 0), 0.82, 0.8, 48)
	m.ring("brass", centre + Vector3(0, y, 0), 0.6, 0.59, 48)
	for k in 8:
		var angle := TAU * k / 8.0
		var reach := 0.95 if k % 2 == 0 else 0.55
		var dir := Vector3(sin(angle), 0, cos(angle))
		var side := Vector3(dir.z, 0, -dir.x) * (0.07 if k % 2 == 0 else 0.045)
		var tip := centre + dir * reach + Vector3(0, y, 0)
		var root := centre + Vector3(0, y, 0)
		# A point of the star: two thin triangles.
		m.tri("brass", root + side, tip, root)
		m.tri("brass", root - side, root, tip)
	for edge in [-1.42, 1.38]:
		m.box("brass", centre + Vector3(edge, 0.012, -1.02), centre + Vector3(edge + 0.04, 0.0135, 1.02), Transform3D.IDENTITY, Color.WHITE, ["bottom"])
	# Two leather reading chairs by the glass, a small round table between them.
	reading_chair(m, Transform3D(Basis(Vector3.UP, PI + 0.5), Vector3(-3.3, 0.0, -1.55)))
	reading_chair(m, Transform3D(Basis(Vector3.UP, PI - 0.3), Vector3(-2.4, 0.0, -1.75)))
	m.cylinder("walnut", Vector3(-2.85, 0.0, -2.1), 0.03, 0.5, 10)
	m.cylinder("walnut", Vector3(-2.85, 0.5, -2.1), 0.22, 0.03, 24, Transform3D.IDENTITY, true, true)
	m.cylinder("walnut", Vector3(-2.85, 0.0, -2.1), 0.16, 0.02, 20)
	# On it, three pillar candles lit on a brass tray; beside the chairs a stack of old books with scrolls on it.
	m.prop("candles", Transform3D(Basis.IDENTITY, Vector3(-2.85, 0.53, -2.1)))
	m.prop("book_stack_tall", Transform3D(Basis(Vector3.UP, 0.5), Vector3(-3.75, 0.0, -0.75)))
	m.prop("scrolls", Transform3D(Basis(Vector3.UP, 0.9), Vector3(-3.75, 0.166, -0.75)))
	# The armillary sphere by the glass and a globe in the corner by the back shelves (the Blender props).
	Kit.place_prop(m, boxes, "armillary", Vector3(0.6, 0.0, -1.9), 0.3)
	Kit.place_prop(m, boxes, "globe", Vector3(0.55, 0.0, 2.25), -0.5)
	m.prop("book_stack", Transform3D(Basis(Vector3.UP, 0.2), Vector3(-0.35, 0.0, 2.55)))

## A wingless reading chair facing its +Z: walnut legs, a deep leather seat and a high back.
func reading_chair(m: RefCounted, frame: Transform3D) -> void:
	for x in [-0.33, 0.29]:
		for z in [-0.33, 0.29]:
			m.box("walnut", Vector3(x, 0.0, z), Vector3(x + 0.04, 0.22, z + 0.04), frame)
	m.box("leather", Vector3(-0.36, 0.22, -0.36), Vector3(0.36, 0.42, 0.36), frame)
	m.box("leather", Vector3(-0.36, 0.0, 0.0), Vector3(0.36, 0.72, 0.14), frame * Transform3D(Basis(Vector3.RIGHT, -0.18), Vector3(0, 0.36, -0.37)))
	for x in [-0.36, 0.26]:
		m.box("leather", Vector3(x, 0.42, -0.3), Vector3(x + 0.1, 0.6, 0.3), frame)
	# A seat (scripts/seating/seat_spots.gd), facing out of the chair: the hips a little ahead of its back.
	m.seat("reading_chair", frame * Transform3D(Basis(Vector3.UP, PI), Vector3(0.0, 0.0, -0.11)))

func reading_room(m: RefCounted, rng: RandomNumberGenerator) -> void:
	# Shelves to the ceiling on the back wall (z 3.2) and the east wall (x 4.2) north of the slit, a ladder on a rail.
	shelves(m, rng, Transform3D(Basis.IDENTITY, Vector3(1.62, 0.0, 2.84)), 2.56, 0.36, 0.12, 5.95, 0.45, 0.85)
	var east := Basis(Vector3.UP, PI / 2)   # running south along the wall, spines facing west (-X)
	shelves(m, rng, Transform3D(east, Vector3(3.84, 0.0, 2.82)), 2.3, 0.36, 0.12, 5.95, 0.45, 0.77)
	m.box("brass", Vector3(1.62, 4.4, 2.66), Vector3(3.84, 4.43, 2.69))
	# The tall library ladder (the prop, 4.45 m), its hooks over the rail.
	var lean := acos(4.4 / 4.45)
	m.prop("library_ladder_tall", Transform3D(Basis(Vector3.RIGHT, lean), Vector3(2.45, 0.0, 2.6 - 4.45 * sin(lean))))
	# The reading table: walnut on four square legs, the map on it (map_sheet()), brass weights at its corners.
	var x0 := TABLE.position.x
	var x1 := TABLE.end.x
	var z0 := TABLE.position.y
	var z1 := TABLE.end.y
	m.box("walnut", Vector3(x0, TABLE_TOP - 0.05, z0), Vector3(x1, TABLE_TOP, z1))
	for x in [x0 + 0.06, x1 - 0.12]:
		for z in [z0 + 0.06, z1 - 0.12]:
			m.box("walnut", Vector3(x, 0.0, z), Vector3(x + 0.06, TABLE_TOP - 0.05, z + 0.06))
	var c := Vector3(TABLE.get_center().x, TABLE_TOP, TABLE.get_center().y)
	for corner in [Vector2(-1, -1), Vector2(1, -1)]:
		var at := c + Vector3(corner.x * (MAP.x * 0.5 - 0.04), 0.0, corner.y * (MAP.y * 0.5 - 0.04))
		m.cylinder("brass", at + Vector3(0, 0.002, 0), 0.028, 0.035, 12)
	# Brass dividers lying open on the chart, a reading glass on its ivory handle, a rolled chart at the side.
	var dividers := Transform3D(Basis(Vector3.UP, 0.6), c + Vector3(0.18, 0.004, -0.12))
	for side in [-1.0, 1.0]:
		var leg := dividers * Transform3D(Basis(Vector3.UP, side * 0.16), Vector3.ZERO)
		m.box("brass", Vector3(-0.004, 0.0, 0.0), Vector3(0.004, 0.006, 0.17), leg)
	m.cylinder("brass", dividers.origin, 0.012, 0.012, 12)
	var glass := c + Vector3(-0.32, 0.004, -0.2)
	m.ring("brass", glass + Vector3(0, 0.012, 0), 0.055, 0.048, 24)
	m.cylinder("brass", glass, 0.056, 0.012, 24, Transform3D.IDENTITY, false, false)
	m.box("ceramic", glass + Vector3(0.05, 0.002, -0.012), glass + Vector3(0.17, 0.016, 0.012), Transform3D.IDENTITY, Color(0.95, 0.9, 0.78))
	m.cylinder("paper", Vector3(0, 0, 0), 0.03, 0.55, 14, Transform3D(Basis(Vector3.FORWARD, PI / 2), c + Vector3(0.3, 0.03, MAP.y * 0.5 + 0.06)), true, true)
	# The far corners held down by a brass reading lamp, its shade over the map, and a candelabra.
	var lamp_at := c + Vector3(-(MAP.x * 0.5 - 0.06), 0.002, MAP.y * 0.5 - 0.06)
	m.prop("brass_lamp", Transform3D(Basis(Vector3.UP, Kit.yaw_towards(lamp_at, c)), lamp_at))
	m.prop("candelabra", Transform3D(Basis(Vector3.UP, 0.3), c + Vector3(MAP.x * 0.5 - 0.1, 0.002, MAP.y * 0.5 - 0.07)))
	# A basket of rolled maps in the corner by the lectern.
	Kit.place_prop(m, boxes, "basket_scrolls", Vector3(3.85, 0.0, -2.78))
	# A tall stool at the table's south side, pulled out a little.
	Kit.place_prop(m, boxes, "bar_stool", Vector3(3.35, 0.0, 0.2), 0.35)
	# The lectern before the tall window: a walnut column, a sloping desk, an open book of blank pages.
	var l := Vector3(3.05, 0.0, -2.35)
	m.box("walnut", l + Vector3(-0.25, 0.0, -0.2), l + Vector3(0.25, 0.05, 0.2))
	m.box("walnut", l + Vector3(-0.05, 0.05, -0.05), l + Vector3(0.05, 1.0, 0.05))
	var slope := Transform3D(Basis(Vector3.RIGHT, 0.45), l + Vector3(0, 1.02, 0.0))
	m.box("walnut", Vector3(-0.28, -0.03, -0.2), Vector3(0.28, 0.0, 0.2), slope)
	m.box("walnut", Vector3(-0.28, 0.0, 0.17), Vector3(0.28, 0.03, 0.2), slope)
	m.box("leather", Vector3(-0.25, 0.0, -0.17), Vector3(0.25, 0.015, 0.15), slope)
	for side in [-1.0, 1.0]:
		var page := Transform3D(Basis(Vector3.FORWARD, side * 0.08), Vector3(side * 0.115, 0.03, -0.01))
		m.box("paper", Vector3(-0.11, -0.012, -0.15), Vector3(0.11, 0.0, 0.14), slope * page)

## A plain dining-height chair facing its +Z.
func chair(m: RefCounted, frame: Transform3D) -> void:
	for x in [-0.2, 0.17]:
		for z in [-0.2, 0.17]:
			m.box("walnut", Vector3(x, 0.0, z), Vector3(x + 0.03, 0.45, z + 0.03), frame)
	m.box("leather", Vector3(-0.21, 0.45, -0.21), Vector3(0.21, 0.49, 0.21), frame)
	for x in [-0.2, 0.17]:
		m.box("walnut", Vector3(x, 0.49, -0.2), Vector3(x + 0.03, 0.85, -0.17), frame)
	m.box("walnut", Vector3(-0.21, 0.74, -0.22), Vector3(0.21, 0.85, -0.18), frame)
	m.seat("walnut_chair", frame * Transform3D(Basis(Vector3.UP, PI), Vector3(0.0, 0.0, -0.06)))

## The printed map on the reading table: paper under the pendant, the right way up for whoever sits in the chair
## (at the table's -Z side): north away from them (+Z), the cliff (west) on their left (+X).
func map_sheet() -> MeshInstance3D:
	var m := InteriorMesh.new()
	var c := Vector3(TABLE.get_center().x, TABLE_TOP + 0.002, TABLE.get_center().y)
	m.face("map", c + Vector3(MAP.x * 0.5, 0, -MAP.y * 0.5), Vector3(-MAP.x, 0, 0), Vector3(0, 0, MAP.y), Transform3D.IDENTITY, Color.WHITE, true)
	var paper := ShaderMaterial.new()
	paper.shader = MAP_SHADER
	paper.set_shader_parameter("aspect", MAP.x / MAP.y)
	var sheet: MeshInstance3D = m.commit(self, "Map", false, {"map": paper})
	return sheet

## A pendant over the rug, a low one over the map, and high in the reading room a brass ring of small lights.
func lamps(m: RefCounted) -> void:
	var points := Kit.lamp_points(self, shell_root, LAMPS)
	for index in points.size():
		var at: Vector3 = points[index]
		var ceiling := LIBRARY_CEILING if at.x < 1.3 else TOWER_CEILING
		m.box("brass", Vector3(at.x - 0.004, at.y + 0.1, at.z - 0.004), Vector3(at.x + 0.004, ceiling, at.z + 0.004))
		if index == 1:
			# The ring: a hoop of brass hung on three cords, with small warm lights round it.
			var radius := 0.75
			m.ring("brass", at, radius, radius - 0.035, 64)
			m.ring("brass", at + Vector3(0, 0.03, 0), radius, radius - 0.035, 64, Transform3D.IDENTITY, Vector3.DOWN)
			for k in 3:
				var a := TAU * k / 3.0
				var p := at + Vector3(sin(a), 0, cos(a)) * (radius - 0.02)
				m.box("brass", p - Vector3(0.003, 0, 0.003), Vector3(p.x + 0.003, ceiling, p.z + 0.003))
			for k in 12:
				var a := TAU * (k + 0.5) / 12.0
				var p := at + Vector3(sin(a), 0, cos(a)) * (radius - 0.018)
				m.cylinder("light", p - Vector3(0, 0.05, 0), 0.016, 0.05, 8)
			Kit.lamp(self, "RoomLight_%d" % (index + 1), at - Vector3(0, 0.2, 0), 1.9, 8.0, true, Kit.NEUTRAL.lerp(Kit.WARM, 0.5))
		else:
			var r := 0.2 if index == 0 else 0.17
			m.cylinder("brass", at + Vector3(0, 0.1, 0), 0.04, 0.06, 12)
			m.cylinder("brass", at, r, 0.12, 24, Transform3D.IDENTITY, false, false, 0.04)
			m.ring("light", at + Vector3(0, 0.015, 0), r * 0.9, 0.0, 20, Transform3D.IDENTITY, Vector3.DOWN)
			Kit.pendant(self, "RoomLight_%d" % (index + 1), at - Vector3(0, 0.05, 0), 1.8 if index == 0 else 1.5, 5.5, index == 2)

## The rooms' light besides their lamps: the overcast sky's cool light in through the library's glass and the reading
## room's tall window, the building's own lights as a soft neutral fill, and each room's reflections.
func daylight() -> void:
	Kit.window_fill(self, "WindowFill_library", Vector3(-1.5, 3.2, -2.45), Vector3(-1.5, 0.0, 2.6), 0.75, 9.0, 72.0)
	Kit.window_fill(self, "WindowFill_tall", Vector3(3.05, 5.6, -3.0), Vector3(3.0, 0.0, 1.6), 0.6, 9.0, 60.0)
	# The house's own lights warm and strong (they are what lights its window from afar, where the rooms' lamps have
	# faded out): the world's landmark, a warm window high on the cliff seen from the islands (art_direction.md action 5).
	Kit.building_lights(self, LANDMARK_LIGHT, Kit.WARM)
	Kit.reflections(self, AABB(Vector3(-4.2, 0.0, -2.6), Vector3(5.5, LIBRARY_CEILING, 5.8)), Vector3(-1.5, 1.4, 0.4))
	var tower := Kit.reflections(self, AABB(Vector3(1.6, 0.0, -3.2), Vector3(2.6, TOWER_CEILING, 6.4)), Vector3(2.9, 1.4, 0.0))
	tower.name = "ReadingRoomReflections"
