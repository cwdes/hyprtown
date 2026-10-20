extends Node3D
## The Mailman's mail room (docs/reference/nordic/round2/07_mail_room.jpg), in its post
## (assets/nordic/buildings/correspondent_post.glb): a tall wall of pale-oak pigeonholes over a cabinet on the back
## wall, in three bays (Important, Later, Promotions, left to right as you face it), and a long oak sorting table under
## a dome pendant with three trays, IMPORTANT / LATER / PROMOTIONS, a stool, a jute rug, the library ladder; by the
## west glass a stamp and sorting desk, along the east wall a sideboard, archive boxes, a basket of rolled maps, plants
## (the Blender props, assets/nordic/props/).
##
## It shows the real mail desk's counts and nothing else (never a sender, subject or any mail text): bind(sidecar)
## listens to scripts/sidecar_client.gd's mail_changed and state_changed, the same report the Mail tab draws
## (scripts/ui/pages/mail.gd; sidecar/agora_sidecar/mail.py snapshot(): {status {state, checked_at, sample, ...},
## counts {important, later, promotions, unsorted}, ...}). One lit pigeonhole per message in its bay (up to the bay's
## cells) and a card stack in its tray, the tray lit while it holds any; the counts engraved small on the trays.
## Honestly, as the Mail tab:
##   - no desk, Gmail not set up, no password, the charter's mail.read off, or the inbox never read: dark and empty;
##   - the Agora server offline: the trays keep the stacks as last seen, unlit, and the pigeonholes are dark;
##   - the offline test model's made-up mailbox: its counts, with a card on the table saying it is a sample.
##
## The Mailman works here (scripts/nordic/interiors/post_routine.gd, DECISIONS 129): when the mail desk reports what a
## check sorted (snapshot `sorted`), those letters wait in a pile at the table's end and their counts are held back
## (set_held) until the Mailman has filed each into its bay, one by one, so the room's counts catch up with the record
## letter by letter and match it once he is done. The pile's letters are paper, or chalk for the offline test model's
## sample (scripts/provenance.gd).
const Kit = preload("res://scripts/nordic/interiors/interior_kit.gd")
const InteriorMesh = preload("res://scripts/nordic/interiors/interior_mesh.gd")
const Provenance = preload("res://scripts/provenance.gd")

## Whose room this is.
const OWNER := "correspondent"
## Left to right as you face the wall (from the room, looking +Z, +X is on your left).
const CATEGORIES := ["important", "later", "promotions"]
const TITLES := {"important": "IMPORTANT", "later": "LATER", "promotions": "PROMOTIONS"}
## The wall: its span along X, its depth (to the back wall's face at z 3.7), the cabinet and the pigeonholes' heights.
const WALL_X := Vector2(-3.1, 3.1)
const WALL_Z := Vector2(3.22, 3.7)
const CABINET_TOP := 0.95
const HOLES_Y := Vector2(1.08, 5.7)
const COLUMNS := 8      # per bay
const ROWS := 16
## The rows filled first, from the floor and the kick step (to about 2.5 m; post_routine.gd decides which needs the step
## from the Mailman's own reach); then the rest.
const REACH_ROWS := 4
const STEP_ROWS := 5
## Holes further out than this along the wall (either way) are past the archive boxes and the basket at its ends: they
## fill last, with the high rows.
const REACH_X := 2.8
## The kick step (a round rolling step stool) at the pigeonholes' foot, which he stands on to file into a high hole
## (post_routine.gd): its height and radii, and where it stands at first (it stays where he last used it), its middle
## this far before the wall's face.
const STEP_HEIGHT := 0.42
const STEP_RADII := Vector2(0.2, 0.155)
const STEP_PARK := Vector3(1.95, 0.0, 2.84)
const BOARD := 0.022
## The sorting table under the pendant (Lamp_1), its top's height, and the trays on its far half.
const TABLE := Rect2(-1.65, -0.2, 3.3, 1.05)
const TABLE_TOP := 0.9
const TRAY := Vector3(0.56, 0.12, 0.36)
const TRAY_X := [0.72, 0.0, -0.72]
const TRAY_Z := 0.48
const STACK_MAX := 18
const LAMPS := [Vector3(0.0, 3.2, 0.5), Vector3(0.0, 5.6, 2.0)]
const CEILING := 6.3
## A lit pigeonhole's glow, warm behind its card.
static var CELL_GLOW := Kit.emissive(Color(1.0, 0.7, 0.4), 4.5, Color(0.9, 0.8, 0.65))
static var CELL_CARD := Kit.emissive(Color(1.0, 0.78, 0.52), 1.4, Color(0.92, 0.88, 0.8))
## Where the Mailman takes new letters from: a pile on the table's back edge beyond the Important tray (at most
## PILE_MAX drawn), and where his mug rests behind the table.
const PILE_AT := Vector3(1.34, TABLE_TOP, 0.6)
const PILE_MAX := 24
const MUG_AT := Vector3(-0.9, TABLE_TOP, 0.7)
## The stamp and sorting desk by the west glass (the prop, 1.3 m along the glass, its top at DESK_TOP), the stamp on
## it, and its stool tucked by its north end.
const DESK_AT := Vector3(-3.08, 0.0, -2.1)
const DESK_TOP := 0.81
const STOOL_AT := Vector3(-2.5, 0.0, -1.18)
const STAMP_AT := Vector3(-2.93, DESK_TOP, -2.4)
## Stamp ink, and how long the stamp takes to come down and back up.
static var INK := Kit.emissive(Color(0.55, 0.06, 0.05), 0.0, Color(0.5, 0.07, 0.06))
const STAMP_SECONDS := 0.32

var sidecar: Node
var shell_root: Node3D
## What the room shows now, for the tests and anyone curious: lit pigeonholes and stacked cards per category.
var lit := {"important": 0, "later": 0, "promotions": 0}
var stacked := {"important": 0, "later": 0, "promotions": 0}
var trays_lit := {"important": false, "later": false, "promotions": false}
var sample := false
var cells := {}           # category -> Array of cell rects [x0, y0, x1, y1], in the order they light
var cell_mesh: MeshInstance3D
var stack_meshes := {}
var tray_glows := {}
var tray_lights := {}
var numbers := {}
var sample_card: Node3D
var triangles := 0
## Letters sorted by the last check that the Mailman hasn't filed yet, by category (post_routine.gd sets them): the
## room shows the record's counts less these. `waiting`: letters in the pile.
var held := {"important": 0, "later": 0, "promotions": 0}
var waiting := 0
## The mail desk's report as last shown, and whether the server was connected then.
var last_mail := {}
var last_connected := false
var pile_mesh: MeshInstance3D
var mug: Node3D
var stamp: Node3D
var step: Node3D
## The Blender props furnishing it (assets/nordic/props/), by name: how many of each.
var props_used := {}
## Furniture colliders [centre, size, yaw] (Kit.colliders), the props' own boxes among them.
var boxes := []

func _ready() -> void:
	shell_root = Kit.shell(self)
	Kit.dress_shell(shell_root)
	var m := InteriorMesh.new()
	pigeonholes(m)
	table(m)
	furnishings(m)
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
	var dynamic := Node3D.new()
	dynamic.name = "Mail"
	add_child(dynamic)
	cell_mesh = MeshInstance3D.new()
	cell_mesh.name = "LitPigeonholes"
	cell_mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	dynamic.add_child(cell_mesh)
	for index in CATEGORIES.size():
		tray(dynamic, CATEGORIES[index], TRAY_X[index])
	sample_card = sample_sign(dynamic)
	pile_mesh = MeshInstance3D.new()
	pile_mesh.name = "Pile"
	dynamic.add_child(pile_mesh)
	mug = make_mug(dynamic)
	stamp = make_stamp(dynamic)
	step = make_step(dynamic)
	boxes.append_array([[Vector3(TABLE.get_center().x, TABLE_TOP * 0.5, TABLE.get_center().y), Vector3(TABLE.size.x, TABLE_TOP, TABLE.size.y), 0.0],
		[Vector3(0.0, 1.5, (WALL_Z.x + WALL_Z.y) * 0.5 - 0.1), Vector3(WALL_X.y - WALL_X.x, 3.0, WALL_Z.y - WALL_Z.x + 0.2), 0.0]])
	Kit.colliders(self, boxes)
	show_mail({}, false)

# ---- the mail desk -----------------------------------------------------------------------------------------------------

## Listen to the mail desk as the Agora server reports it, and show it as last reported.
func bind(client: Node) -> void:
	sidecar = client
	sidecar.mail_changed.connect(func(_mail: Dictionary): show_mail(sidecar.mail, sidecar.is_ready()))
	sidecar.state_changed.connect(func(_state: String, _detail: String): show_mail(sidecar.mail, sidecar.is_ready()))
	show_mail(sidecar.mail, sidecar.is_ready())

## What the Mailman hasn't filed yet (post_routine.gd): letters per category, held back from the counts the room shows,
## and the letters waiting in the pile.
func set_held(counts: Dictionary, pile: int) -> void:
	for category in CATEGORIES:
		held[category] = maxi(0, int(counts.get(category, 0)))
	waiting = maxi(0, pile)
	show_mail(last_mail, last_connected)

## Shows a mail desk report (as scripts/sidecar_client.gd keeps it), `connected` while the Agora server is reachable.
func show_mail(mail: Dictionary, connected: bool) -> void:
	last_mail = mail
	last_connected = connected
	var status: Dictionary = mail.get("status", {})
	var state := str(status.get("state", ""))
	var counts: Dictionary = mail.get("counts", {})
	var known := false
	if connected:
		# As the Mail tab: counts only for an inbox that has been read, on a desk that is on and set up.
		known = not counts.is_empty() and str(status.get("checked_at", "")) != "" and state not in ["", "off", "not_set_up", "no_password"]
	else:
		known = not counts.is_empty()   # as last seen; nothing is known to be under way
	var live := connected and known
	sample = known and bool(status.get("sample", false))
	for category in CATEGORIES:
		# Less what the Mailman hasn't filed yet: those wait in the pile, and land one by one.
		var count := maxi(0, int(counts.get(category, 0)) - int(held[category])) if known else 0
		lit[category] = mini(count, cells[category].size()) if live else 0
		stacked[category] = mini(count, STACK_MAX)
		trays_lit[category] = live and count > 0
		numbers[category].text = str(count) if known else ""
		numbers[category].visible = known
	sample_card.visible = sample
	draw()
	draw_pile()

func lit_cells(category: String) -> int:
	return lit[category]

func tray_lit(category: String) -> bool:
	return trays_lit[category]

func stack(category: String) -> int:
	return stacked[category]

func sample_shown() -> bool:
	return sample

## Rebuilds what the counts light: the lit pigeonholes (each a card in its cell, lit from behind) and the trays.
func draw() -> void:
	var m := InteriorMesh.new()
	for category in CATEGORIES:
		var list: Array = cells[category]
		for index in lit[category]:
			var cell: Array = list[index]
			var x0: float = cell[0]
			var y0: float = cell[1]
			var x1: float = cell[2]
			var y1: float = cell[3]
			# The cell glows from within: its back, and the small stack of cards lying in it out to the front.
			m.box("glow", Vector3(x0 + 0.01, y0 + 0.01, WALL_Z.y - 0.035), Vector3(x1 - 0.01, y1 - 0.01, WALL_Z.y - 0.03), Transform3D.IDENTITY, Color.WHITE, ["back"])
			var high := 0.03 + 0.05 * float((index * 7) % 5) / 4.0
			m.box("lit_card", Vector3(x0 + 0.02, y0, WALL_Z.x + 0.03), Vector3(x1 - 0.02, y0 + high, WALL_Z.y - 0.06), Transform3D.IDENTITY, Color.WHITE, ["bottom", "back"])
	cell_mesh.mesh = null
	if m.triangles() > 0:
		var holder := Node3D.new()
		var made: MeshInstance3D = m.commit(holder, "Cells", false, {"glow": CELL_GLOW, "lit_card": CELL_CARD})
		cell_mesh.mesh = made.mesh
		holder.free()
	for category in CATEGORIES:
		var stack_mesh: MeshInstance3D = stack_meshes[category]
		var s := InteriorMesh.new()
		var x: float = TRAY_X[CATEGORIES.find(category)]
		for k in stacked[category]:
			var wobble := 0.008 * sin(float(k) * 2.3)
			var y := TABLE_TOP + 0.016 + float(k) * 0.0055
			s.box("card", Vector3(x - 0.21 + wobble, y, TRAY_Z - 0.13), Vector3(x + 0.21 + wobble, y + 0.004, TRAY_Z + 0.13))
		stack_mesh.mesh = null
		if s.triangles() > 0:
			var holder := Node3D.new()
			stack_mesh.mesh = s.commit(holder, "Stack").mesh
			holder.free()
		(tray_glows[category] as StandardMaterial3D).emission_energy_multiplier = 3.0 if trays_lit[category] else 0.0
		(tray_lights[category] as OmniLight3D).visible = trays_lit[category]

# ---- the room ----------------------------------------------------------------------------------------------------------

## The pigeonhole wall: a cabinet with drawers and a worktop, then three bays of pale-oak pigeonholes to near the
## ceiling, thicker uprights between the bays, a brass plate engraved with each bay's name at its top.
func pigeonholes(m: RefCounted) -> void:
	var z0 := WALL_Z.x
	var z1 := WALL_Z.y
	var width := WALL_X.y - WALL_X.x
	m.box("oak_pale", Vector3(WALL_X.x, 0.0, z0 - 0.08), Vector3(WALL_X.y, CABINET_TOP - 0.04, z1), Transform3D.IDENTITY, Color.WHITE, ["back"])
	m.box("oak", Vector3(WALL_X.x - 0.02, CABINET_TOP - 0.04, z0 - 0.14), Vector3(WALL_X.y + 0.02, CABINET_TOP, z1), Transform3D.IDENTITY, Color.WHITE, ["back"])
	# Drawer fronts: a reveal between them, a small bronze pull on each.
	var drawers := 10
	for k in drawers:
		var dx0 := WALL_X.x + width * k / drawers + 0.012
		var dx1 := WALL_X.x + width * (k + 1) / drawers - 0.012
		for row in 2:
			var dy0 := 0.1 + row * 0.4 + 0.01
			var dy1 := dy0 + 0.37
			m.box("oak_pale", Vector3(dx0, dy0, z0 - 0.1), Vector3(dx1, dy1, z0 - 0.08), Transform3D.IDENTITY, Color.WHITE, ["back"])
			m.box("bronze", Vector3((dx0 + dx1) * 0.5 - 0.05, dy1 - 0.07, z0 - 0.118), Vector3((dx0 + dx1) * 0.5 + 0.05, dy1 - 0.055, z0 - 0.1))
	m.box("soot", Vector3(WALL_X.x, 0.0, z0 - 0.06), Vector3(WALL_X.y, 0.1, z0 - 0.05))
	# The pigeonholes: a back panel, then boards.
	var top := HOLES_Y.y
	m.box("oak_pale", Vector3(WALL_X.x, HOLES_Y.x, z1 - 0.03), Vector3(WALL_X.y, top, z1), Transform3D.IDENTITY, Color.WHITE, ["back"])
	var bay := width / 3.0
	for b in 3:
		var bx0 := WALL_X.x + b * bay
		var bx1 := bx0 + bay
		var category: String = CATEGORIES[2 - b]   # -X is on the right as you face the wall
		var list := []
		var inner0 := bx0 + (0.035 if b > 0 else 0.03)
		var inner1 := bx1 - (0.035 if b < 2 else 0.03)
		var cw := (inner1 - inner0) / COLUMNS
		var rh := (top - HOLES_Y.x) / ROWS
		for r in ROWS + 1:
			var y := HOLES_Y.x + r * rh
			m.box("oak_pale", Vector3(inner0, y - BOARD * 0.5, z0), Vector3(inner1, y + BOARD * 0.5, z1 - 0.03), Transform3D.IDENTITY, Color.WHITE, ["back"])
		for c in range(1, COLUMNS):
			var x := inner0 + c * cw
			m.box("oak_pale", Vector3(x - BOARD * 0.5, HOLES_Y.x, z0), Vector3(x + BOARD * 0.5, top, z1 - 0.03), Transform3D.IDENTITY, Color.WHITE, ["back"])
		for c in COLUMNS:
			for r in ROWS:
				list.append([inner0 + c * cw + BOARD * 0.5, HOLES_Y.x + r * rh + BOARD * 0.5, inner0 + (c + 1) * cw - BOARD * 0.5, HOLES_Y.x + (r + 1) * rh - BOARD * 0.5])
		# The order cells light in: scattered, the same every time, so one more message lights one more cell; the rows
		# within the Mailman's reach (REACH_ROWS, then STEP_ROWS from the kick step) first, since he files each letter by hand.
		var rng := RandomNumberGenerator.new()
		rng.seed = 1100 + b
		var low := list.filter(func(cell): return float(cell[3]) <= HOLES_Y.x + REACH_ROWS * rh + 0.01 and reachable(cell))
		var stepped := list.filter(func(cell): return not low.has(cell) and float(cell[3]) <= HOLES_Y.x + STEP_ROWS * rh + 0.01 and reachable(cell))
		var high := list.filter(func(cell): return not low.has(cell) and not stepped.has(cell))
		for part: Array in [low, stepped, high]:
			for i in range(part.size() - 1, 0, -1):
				var j := rng.randi_range(0, i)
				var swap = part[i]
				part[i] = part[j]
				part[j] = swap
		cells[category] = low + stepped + high
		# Uprights: the outer ones and those between bays, thicker.
		m.box("oak_pale", Vector3(bx0 - (0.0 if b == 0 else 0.035), HOLES_Y.x - 0.02, z0 - 0.01), Vector3(bx0 + (0.03 if b == 0 else 0.035), top + 0.04, z1 - 0.03), Transform3D.IDENTITY, Color.WHITE, ["back"])
		var plate_x := (bx0 + bx1) * 0.5
		m.box("brass", Vector3(plate_x - 0.36, top + 0.07, z0 - 0.012), Vector3(plate_x + 0.36, top + 0.2, z0))
		Kit.engraving(self, TITLES[category], Vector3(plate_x, top + 0.135, z0 - 0.014), PI, 0.0016, Color(0.16, 0.12, 0.07))
	m.box("oak_pale", Vector3(WALL_X.y - 0.03, HOLES_Y.x - 0.02, z0 - 0.01), Vector3(WALL_X.y, top + 0.04, z1 - 0.03), Transform3D.IDENTITY, Color.WHITE, ["back"])
	m.box("oak_pale", Vector3(WALL_X.x - 0.01, top, z0 - 0.04), Vector3(WALL_X.y + 0.01, top + 0.26, z1), Transform3D.IDENTITY, Color.WHITE, ["back"])
	# The library ladder (the prop, 3.5 m) on its brass rail, leaning at the Later bay, its hooks over the rail.
	m.box("brass", Vector3(WALL_X.x, 3.4, z0 - 0.16), Vector3(WALL_X.y, 3.43, z0 - 0.13))
	var lean := acos(3.4 / 3.5)
	var foot := Vector3(-0.6, 0.0, z0 - 0.2 - 3.5 * sin(lean))
	m.prop("library_ladder", Transform3D(Basis(Vector3.RIGHT, lean), foot))

## Whether he can stand before a hole [x0, y0, x1, y1] (not one at the wall's ends, past the boxes and the basket that
## stand there).
static func reachable(cell: Array) -> bool:
	return absf((float(cell[0]) + float(cell[2])) * 0.5) < REACH_X

## The long oak sorting table: a thick top on two trestles with a stretcher, a felt mat, a stool.
func table(m: RefCounted) -> void:
	var x0 := TABLE.position.x
	var x1 := TABLE.end.x
	var z0 := TABLE.position.y
	var z1 := TABLE.end.y
	m.box("oak", Vector3(x0, TABLE_TOP - 0.06, z0), Vector3(x1, TABLE_TOP, z1))
	for x in [x0 + 0.25, x1 - 0.33]:
		m.box("oak", Vector3(x, 0.0, z0 + 0.08), Vector3(x + 0.08, TABLE_TOP - 0.06, z0 + 0.16))
		m.box("oak", Vector3(x, 0.0, z1 - 0.16), Vector3(x + 0.08, TABLE_TOP - 0.06, z1 - 0.08))
		m.box("oak", Vector3(x, TABLE_TOP - 0.16, z0 + 0.08), Vector3(x + 0.08, TABLE_TOP - 0.06, z1 - 0.08))
		m.box("oak", Vector3(x, 0.12, z0 + 0.08), Vector3(x + 0.08, 0.2, z1 - 0.08))
	m.box("oak", Vector3(x0 + 0.3, 0.3, (z0 + z1) * 0.5 - 0.04), Vector3(x1 - 0.3, 0.38, (z0 + z1) * 0.5 + 0.04))
	m.box("linen_dark", Vector3(-1.2, TABLE_TOP, z0 + 0.08), Vector3(0.4, TABLE_TOP + 0.004, z0 + 0.42))
	# A stool on the near side.
	var s := Vector3(0.9, 0.0, z0 - 0.45)
	m.box("oak", s + Vector3(-0.22, 0.44, -0.16), s + Vector3(0.22, 0.48, 0.16))
	for dx in [-0.18, 0.15]:
		for dz in [-0.13, 0.1]:
			m.box("oak", s + Vector3(dx, 0.0, dz), s + Vector3(dx + 0.035, 0.44, dz + 0.035))

## The rest of the room (the Blender props): by the west glass, looking out at the jetty, the stamp and sorting desk
## with its stool; along the east wall an oak sideboard with archive boxes, a ream of paper and a lamp on it; archive
## boxes stacked by the pigeonholes, a basket of rolled maps in the corner, plants. Nothing of it is mail: the
## pigeonholes and the trays stay the only things the counts light.
func furnishings(m: RefCounted) -> void:
	m.box("jute", Vector3(-2.2, 0.0, -1.3), Vector3(2.2, 0.012, 1.6), Transform3D.IDENTITY, Color.WHITE, ["bottom"])
	Kit.place_prop(m, boxes, "sorting_desk", Vector3(-3.08, 0.0, -2.1), -PI / 2)
	Kit.place_prop(m, boxes, "shop_stool", STOOL_AT, 0.0)
	Kit.place_prop(m, boxes, "floor_lamp", Vector3(-3.05, 0.0, -3.25))
	Kit.place_prop(m, boxes, "side_cabinet", Vector3(2.94, 0.0, -1.7), PI / 2)
	Kit.place_prop(m, boxes, "archive_boxes", Vector3(2.94, 0.82, -1.25), PI / 2 + 0.05, false)
	Kit.place_prop(m, boxes, "table_lamp", Vector3(2.98, 0.82, -1.85), 0.0, false)
	Kit.place_prop(m, boxes, "plant_pot", Vector3(2.94, 0.82, -2.22), 0.4, false)
	Kit.place_prop(m, boxes, "archive_boxes", Vector3(2.82, 0.0, 2.55), -0.08)
	Kit.place_prop(m, boxes, "paper_stack", Vector3(2.82, 0.44, 2.55), 0.2, false)
	Kit.place_prop(m, boxes, "basket_scrolls", Vector3(-2.95, 0.0, 2.6))
	Kit.place_prop(m, boxes, "plant_floor", Vector3(2.85, 0.0, -3.5), 1.2)
	postmaster(m)
	var v := Vector3(1.42, TABLE_TOP, -0.02)
	m.cylinder("ceramic", v, 0.07, 0.22, 14, Transform3D.IDENTITY, true, false, 0.05)
	var rng := RandomNumberGenerator.new()
	rng.seed = 31
	for k in 7:
		var tilt := Basis(Vector3(rng.randf_range(-1, 1), 0, rng.randf_range(-1, 1)).normalized(), rng.randf_range(0.08, 0.35))
		m.box("bronze", Vector3(-0.003, 0.0, -0.003), Vector3(0.003, rng.randf_range(0.35, 0.6), 0.003), Transform3D(tilt, v + Vector3(0, 0.15, 0)))

## The postmaster's things on the stamp desk (2026-10-10): a brass letter scale with its weights, sealing wax and a
## brass seal by a candle, a ledger; on its back corner, out of the way of the sheet he writes on and the slip he stamps.
func postmaster(m: RefCounted) -> void:
	var scale := Vector3(-3.18, DESK_TOP, -2.68)
	m.box("walnut", scale + Vector3(-0.09, 0.0, -0.06), scale + Vector3(0.09, 0.025, 0.06))
	m.cylinder("brass", scale + Vector3(0, 0.025, 0), 0.012, 0.16, 10)
	m.box("brass", scale + Vector3(-0.11, 0.18, -0.005), scale + Vector3(0.11, 0.19, 0.005))
	m.cylinder("brass", scale + Vector3(0, 0.185, 0), 0.016, 0.02, 10)
	for side in [-1.0, 1.0]:
		var hang := scale + Vector3(side * 0.1, 0.12, 0)
		m.box("brass", hang + Vector3(-0.002, 0.0, -0.002), hang + Vector3(0.002, 0.065, 0.002))
		m.cylinder("brass", hang, 0.055, 0.008, 18, Transform3D.IDENTITY, true, true, 0.06)
	for k in 4:
		m.cylinder("brass", scale + Vector3(-0.05 + k * 0.03, 0.025, 0.045), 0.009 + k * 0.002, 0.018 + k * 0.006, 10)
	var seal := Vector3(-3.15, DESK_TOP, -1.62)
	for k in 3:
		m.box("card", seal + Vector3(-0.06, 0.0, -0.03 + k * 0.016), seal + Vector3(0.06, 0.011, -0.02 + k * 0.016),
			Transform3D(Basis(Vector3.UP, 0.08 * k), Vector3.ZERO), Color(0.62, 0.08, 0.06))
	m.cylinder("brass", seal + Vector3(0.1, 0.0, 0.0), 0.016, 0.018, 12)
	m.cylinder("walnut", seal + Vector3(0.1, 0.018, 0.0), 0.009, 0.06, 10, Transform3D.IDENTITY, true, false, 0.012)
	m.cylinder("paper", seal + Vector3(0.02, 0.0, 0.07), 0.016, 0.07, 12)
	m.box("leather", Vector3(-3.3, DESK_TOP, -1.98), Vector3(-3.1, DESK_TOP + 0.03, -1.7), Transform3D(Basis(Vector3.UP, -0.05), Vector3.ZERO))

## A dome pendant (07) over the table at Lamp_1, a smaller one high at Lamp_2 lighting the pigeonholes.
func lamps(m: RefCounted) -> void:
	var points := Kit.lamp_points(self, shell_root, LAMPS)
	for index in points.size():
		var at: Vector3 = points[index]
		var r := 0.32 if index == 0 else 0.22
		m.box("bronze", Vector3(at.x - 0.006, at.y + 0.2, at.z - 0.006), Vector3(at.x + 0.006, CEILING, at.z + 0.006))
		m.cylinder("bronze", at + Vector3(0, 0.12, 0), r * 0.25, 0.1, 16, Transform3D.IDENTITY, true)
		m.cylinder("bronze", at, r, 0.12, 24, Transform3D.IDENTITY, false, false, r * 0.25)
		m.ring("light", at + Vector3(0, 0.01, 0), r * 0.92, 0.0, 24, Transform3D.IDENTITY, Vector3.DOWN)
		if index == 0:
			Kit.pendant(self, "RoomLight_%d" % (index + 1), at - Vector3(0, 0.06, 0), 3.2, 6.5, true, Kit.WARM, 64.0)
		else:
			Kit.pendant(self, "RoomLight_%d" % (index + 1), at - Vector3(0, 0.06, 0), 3.2, 8.5, false, Kit.NEUTRAL, 76.0)

## The room's light besides its lamps: the overcast sky's cool light in through the tall front glass and the glass
## towards the jetty, the building's own lights as a soft neutral fill, and the room's reflections.
func daylight() -> void:
	Kit.window_fill(self, "WindowFill_front", Vector3(-0.4, 5.9, -3.75), Vector3(-0.2, 0.0, 2.6), 1.0, 12.0, 70.0)
	Kit.window_fill(self, "WindowFill_jetty", Vector3(-3.25, 4.6, -1.7), Vector3(2.6, 0.0, -0.6), 0.7, 10.0, 70.0)
	Kit.building_lights(self, 0.55, Kit.NEUTRAL)
	Kit.reflections(self, AABB(Vector3(-3.5, 0.0, -3.95), Vector3(6.7, CEILING, 7.65)), Vector3(0.0, 1.5, -1.0))

## A tray on the table: oak sides, a felt bottom, its name engraved on the front, a small count beside it, a light
## strip along its inner back edge, and the card stack (made in draw()).
func tray(parent: Node3D, category: String, x: float) -> void:
	var m := InteriorMesh.new()
	var lo := Vector3(x - TRAY.x * 0.5, TABLE_TOP, TRAY_Z - TRAY.z * 0.5)
	var hi := Vector3(x + TRAY.x * 0.5, TABLE_TOP + TRAY.y, TRAY_Z + TRAY.z * 0.5)
	var t := 0.018
	m.box("oak", lo, Vector3(hi.x, lo.y + 0.012, hi.z))
	m.box("oak", lo, Vector3(hi.x, hi.y, lo.z + t))
	m.box("oak", Vector3(lo.x, lo.y, hi.z - t), hi)
	m.box("oak", lo, Vector3(lo.x + t, hi.y, hi.z))
	m.box("oak", Vector3(hi.x - t, lo.y, lo.z), hi)
	m.box("glow", Vector3(lo.x + t + 0.01, hi.y - 0.03, hi.z - t - 0.006), Vector3(hi.x - t - 0.01, hi.y - 0.018, hi.z - t))
	var glow := Kit.emissive(Kit.AMBER, 0.0, Color(0.3, 0.26, 0.2))
	tray_glows[category] = glow
	triangles += m.triangles()
	m.commit(parent, "Tray_" + category, true, {"glow": glow})
	Kit.engraving(parent, TITLES[category], Vector3(x - 0.04, TABLE_TOP + 0.062, lo.z - 0.002), PI, 0.0011)
	var number := Kit.engraving(parent, "", Vector3(x + 0.215, TABLE_TOP + 0.062, lo.z - 0.002), PI, 0.0011, Color(0.3, 0.2, 0.1))
	number.name = "Count_" + category
	numbers[category] = number
	var stack := MeshInstance3D.new()
	stack.name = "Stack_" + category
	parent.add_child(stack)
	stack_meshes[category] = stack
	var light := Kit.lamp(parent, "TrayLight_" + category, Vector3(x, TABLE_TOP + 0.25, TRAY_Z), 0.9, 1.6, false, Kit.AMBER)
	light.visible = false
	tray_lights[category] = light

## A folded card at the table's near edge, shown only for the offline test model's made-up mailbox (the Mail tab's
## "Sample mailbox from the offline test model" chip).
func sample_sign(parent: Node3D) -> Node3D:
	var card := Node3D.new()
	card.name = "SampleCard"
	card.position = Vector3(-0.2, TABLE_TOP, TABLE.position.y + 0.2)
	card.rotation.y = 0.12
	parent.add_child(card)
	# A tent of card: the front leaf leans back towards the back leaf, their tops meeting.
	var m := InteriorMesh.new()
	var front := Transform3D(Basis(Vector3.RIGHT, 0.32), Vector3(0, 0, -0.047))
	m.box("paper", Vector3(-0.2, 0.0, -0.003), Vector3(0.2, 0.15, 0.0), front)
	m.box("paper", Vector3(-0.2, 0.0, 0.0), Vector3(0.2, 0.15, 0.003), Transform3D(Basis(Vector3.RIGHT, -0.32), Vector3(0, 0, 0.047)))
	m.commit(card, "Card", true)
	var words := Kit.engraving(card, "SAMPLE MAILBOX", front * Vector3(0, 0.095, -0.006), PI, 0.0011, Color(0.42, 0.14, 0.08))
	words.rotation = Vector3(-0.32, PI, 0)
	var detail := Kit.engraving(card, "from the offline test model", front * Vector3(0, 0.05, -0.006), PI, 0.0007, Color(0.2, 0.18, 0.16))
	detail.rotation = Vector3(-0.32, PI, 0)
	return card

# ---- what the Mailman works with (post_routine.gd) ----------------------------------------------------------------------

## The point (in this room's frame) where the next letter of `category` lands: the front of the cell that lights next.
func next_cell(category: String) -> Vector3:
	var list: Array = cells[category]
	var cell: Array = list[mini(lit[category], list.size() - 1)]
	return Vector3((float(cell[0]) + float(cell[2])) * 0.5, (float(cell[1]) + float(cell[3])) * 0.5, WALL_Z.x)

## The middle of a category's bay along the wall (x in this room's frame).
func bay_x(category: String) -> float:
	var bay := (WALL_X.y - WALL_X.x) / 3.0
	return WALL_X.x + bay * (2.5 - float(CATEGORIES.find(category)))

## The pile of letters waiting to be filed: as many as `waiting` (at most PILE_MAX), squared up loosely.
func draw_pile() -> void:
	pile_mesh.mesh = null
	if waiting <= 0:
		return
	var m := InteriorMesh.new()
	for k in mini(waiting, PILE_MAX):
		var xform := Transform3D(Basis(Vector3.UP, 0.12 * sin(float(k) * 1.7)), PILE_AT + Vector3(0.0, 0.004 + float(k) * 0.006, 0.0))
		m.box("card", Vector3(-0.115, 0.0, -0.08), Vector3(0.115, 0.004, 0.08), xform)
	var holder := Node3D.new()
	pile_mesh.mesh = m.commit(holder, "Pile", false, {"card": Provenance.material("card", sample)}).mesh
	holder.free()

## The kick step at the pigeonholes' foot: a dark steel drum narrowing to its top, a black rubber tread and a rubber
## foot ring (it rolls when nudged and sits firm when stood on). Not a collider: it lives against the wall's foot, where
## nobody walks but him.
func make_step(parent: Node3D) -> Node3D:
	var holder := Node3D.new()
	holder.name = "KickStep"
	holder.position = STEP_PARK
	parent.add_child(holder)
	var m := InteriorMesh.new()
	m.cylinder("soot", Vector3.ZERO, STEP_RADII.x + 0.006, 0.03, 20)
	m.cylinder("graphite", Vector3(0.0, 0.03, 0.0), STEP_RADII.x, STEP_HEIGHT - 0.05, 20, Transform3D.IDENTITY, false, false, STEP_RADII.y + 0.01)
	m.cylinder("soot", Vector3(0.0, STEP_HEIGHT - 0.02, 0.0), STEP_RADII.y + 0.01, 0.02, 20, Transform3D.IDENTITY, true, false, STEP_RADII.y)
	m.cylinder("graphite", Vector3(0.0, STEP_HEIGHT - 0.035, 0.0), STEP_RADII.y + 0.012, 0.015, 20)
	m.commit(holder, "Step", true)
	return holder

## The Mailman's mug, resting on the table behind it (he takes it to the window now and then: post_routine.gd).
func make_mug(parent: Node3D) -> Node3D:
	var holder := Node3D.new()
	holder.name = "Mug"
	holder.position = MUG_AT
	parent.add_child(holder)
	holder.add_child(mug_mesh())
	return holder

## A plain stoneware mug, 9 cm tall, its handle toward +X; the same mesh the Mailman holds.
static func mug_mesh() -> MeshInstance3D:
	var m := InteriorMesh.new()
	m.cylinder("ceramic", Vector3.ZERO, 0.04, 0.09, 16, Transform3D.IDENTITY, false, true)
	m.ring("ceramic", Vector3(0, 0.09, 0), 0.04, 0.035, 16)
	m.ring("graphite", Vector3(0, 0.082, 0), 0.036, 0.0, 16)
	m.box("ceramic", Vector3(0.036, 0.022, -0.006), Vector3(0.062, 0.03, 0.006))
	m.box("ceramic", Vector3(0.036, 0.064, -0.006), Vector3(0.062, 0.072, 0.006))
	m.box("ceramic", Vector3(0.054, 0.022, -0.006), Vector3(0.062, 0.072, 0.006))
	var holder := Node3D.new()
	var made := m.commit(holder, "MugMesh", false)
	holder.remove_child(made)
	holder.free()
	return made

## Whether the mug is on the table (false while the Mailman holds it).
func set_mug_on_table(on: bool) -> void:
	mug.visible = on

## The desk stamp: a bronze knob on an oak handle over a small block. press_stamp() brings it down and up again.
func make_stamp(parent: Node3D) -> Node3D:
	var holder := Node3D.new()
	holder.name = "Stamp"
	holder.position = STAMP_AT
	parent.add_child(holder)
	var m := InteriorMesh.new()
	m.box("soot", Vector3(-0.03, 0.0, -0.04), Vector3(0.03, 0.012, 0.04))
	m.box("bronze", Vector3(-0.028, 0.012, -0.038), Vector3(0.028, 0.03, 0.038))
	m.cylinder("oak", Vector3(0, 0.03, 0), 0.011, 0.06, 10)
	m.cylinder("bronze", Vector3(0, 0.09, 0), 0.02, 0.025, 12, Transform3D.IDENTITY, true, true, 0.012)
	m.commit(holder, "StampMesh", true)
	return holder

func press_stamp() -> void:
	var tween := create_tween()
	tween.tween_property(stamp, "position:y", STAMP_AT.y - 0.012, STAMP_SECONDS * 0.4).set_ease(Tween.EASE_IN)
	tween.tween_property(stamp, "position:y", STAMP_AT.y, STAMP_SECONDS * 0.6).set_ease(Tween.EASE_OUT)

## What the Mailman picks up and carries: a letter (paper, or chalk for the sample), stamped red for a slip.
func letter_mesh(stamped: bool = false) -> MeshInstance3D:
	# A C5 envelope (about 23 by 16 cm), so it reads at a room's distance (was 20 by 13).
	var m := InteriorMesh.new()
	m.box("card", Vector3(-0.115, -0.08, -0.002), Vector3(0.115, 0.08, 0.002))
	if stamped:
		m.box("ink", Vector3(0.03, 0.01, 0.0021), Vector3(0.09, 0.06, 0.0028))
	var holder := Node3D.new()
	var made := m.commit(holder, "Letter", false, {"card": Provenance.material("card", sample), "ink": INK})
	holder.remove_child(made)
	holder.free()
	return made
