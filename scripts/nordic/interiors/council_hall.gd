extends Node3D
## The council hall, furnished (assets/nordic/buildings/council_hall.glb, tools/blender/nordic_council_hall.py;
## DECISIONS 191, 195): where the owner's council sits, talks in twos and threes, reads, and comes back to the table,
## and where its members live between sessions.
##
## The chamber: the round table under the lantern (tools/blender/props/council.py), seven chairs round it, the owner's at
## its head (+Z, under the bust in the niche, facing the door), six for the members, the ring lamp over it, the bema (a
## marble disc in the floor at the table's door side) where a speaker stands. The benches round the chamber are the
## shell's; the room puts their seats on them. Off the chamber: west the reading room (a long table with books and
## lamps, shelves on the blind wall, a lectern by the opening, and at its back end Nietzsche's plain desk under the
## west window), east the alcove by the glass (three chairs round a small table under a pendant) and the exedra (a
## curved stone bench round a bronze lamp); out on the stoa's east end a bench facing the open sea with a lantern.
##
## Behind the drum, the gallery (DECISIONS 195): a walk along the drum's curved back from one wing to the other, and
## off it a row of studies, each a member's own corner furnished as its own time and place (tools/blender/props/
## eras.py; the lenses' from their dossiers' room notes, data/council/*.md), with the hearth and its lounge on the
## door's axis where two of them sit together. West to east: the Contrarian's study (a chess endgame, a slate with one
## curve, the index cards), the Toolmaker's (an early home computer on a plain desk, a snowboard, a shop counter, a
## pegboard of tools), the Athenian corner (Plato's and Aristotle's: a kline, a low table, scrolls, pottery, the
## specimens), the hearth, Grant's headquarters of 1864 (a campaign desk, a map board, a field chest), the Deployer's
## study (a camp table with a field laptop and a pinned map, skis and a waxing bench, a bee frame), Rockefeller's
## office of the 1880s (a roll-top desk, Ledger A, the ticker, the safe, Tarbell on the shelf).
##
## What the council's staging reads (scripts/council.gd; nothing here moves anyone):
##   group "council_seats"       the round table's seven Seat markers (scripts/seating/seat.gd, made by the world's
##                               seating from the table's furniture, children of Furniture); the owner's carries meta
##                               owner = true and is also in the group "council_owner_seat" (never a member's)
##   group "council_speaker"     SpeakerSpot, on the bema, facing the table's middle
##   group "council_entrance"    Entrance, just inside the door, facing in: where the members come in
##   group "council_breakouts"   BreakoutA_Alcove, BreakoutB_Exedra, BreakoutC_Stoa (taken in name order): each a Marker3D
##                               at its place's middle with meta `label`, meta `furniture` (its mesh, whose Seat children
##                               are its seats) and its standing places as Marker3D children named Stand*, facing in
##   group "council_reading"     Reading: the same, in the reading room: the reading table's four chairs, Stand0 at the
##                               lectern (its child Marker3D Book at the open book), Stand1-2 at the shelves, Stand3 at
##                               the table's end
## What the residents read (scripts/council_residents.gd):
##   group "council_studies"     Spot_<name>: a member's corner, the same shape (meta `furniture` Study_<name>, Stand*
##                               with Stand0 at its desk or table), with meta `members` (the member ids whose it is)
##   group "council_lounge"      Hearth: the same, its furniture Lounge (the sofa and chairs), Stand0 before the fire
##   Interior > [Furniture (the table, its chairs, rug and bema), Benches (the benches' seats), SpeakerSpot, Entrance,
##               Alcove, BreakoutA_Alcove, Exedra, BreakoutB_Exedra, Stoa, BreakoutC_Stoa, ReadingRoom, Reading,
##               Study_* and Spot_*, Lounge, Hearth, HearthFire, Flames, Lamps, Plaque, MarbleBust, lights,
##               FurnitureCollision, TableCollision]
const Kit = preload("res://scripts/nordic/interiors/interior_kit.gd")
const InteriorMesh = preload("res://scripts/nordic/interiors/interior_mesh.gd")
const ScanProps = preload("res://scripts/props.gd")
const Props = preload("res://scripts/nordic/props.gd")
const FIRE_SHADER := preload("res://shaders/nordic_fire.gdshader")
const Fire = preload("res://scripts/nordic/interiors/fire.gd")

const CEILING := 4.15
const LANTERN_CEILING := 7.2
## The box: the wings' end planes and the back wall's inside face (the shell's X_END, Z_FRONT, Z_BACK).
const X_END := 13.0
const Z_FRONT := -5.75
const Z_BACK := 13.25
## The drum's inside, its outside, the benches' tiers [inner, outer, seat top], the columns' ring and the niche's sill.
const R_IN := 5.4
const R_OUT := 5.75
const TIERS := [[4.6, 5.0, 0.42], [5.0, 5.4, 0.84]]
const BENCH_ARCS := [[17.0, 73.0], [107.0, 166.0], [194.0, 253.0], [287.0, 343.0]]
const R_COLUMNS := 4.15
const NICHE_SILL := 1.05
## The table's places: the owner's first, at +Z (theta 180), then round it; the chairs' and the owner's radius.
const PLACES := 7
const CHAIR_R := 2.12
const OWNER_R := 2.2
const TABLE_R := 1.5
const TABLE_TOP := 0.75
## The bema, where a speaker stands at the table: on the door's side (theta 0), between the two chairs there.
const BEMA_R := 2.35
## The ring lamp's hoop over the table.
const LAMP_Y := 3.05
## The reading room's table (its middle on the floor, its size), the alcove's table and the exedra's middle.
const READING_TABLE := Vector3(-9.2, 0.0, -3.9)
const READING_SIZE := Vector2(2.8, 0.95)
## The reading room's middle (its open floor between the table, the shelves and the lectern) and the open book's height
## on the lectern's sloping top (tools/blender/props/council.py).
const READING_SPOT := Vector3(-10.0, 0.0, -1.3)
const LECTERN_BOOK := 1.08
## A reader at the lectern stands this far from its middle, close enough to lay its hands by the book without bending.
const LECTERN_STAND := 0.5
const ALCOVE_TABLE := Vector3(9.4, 0.0, -3.7)
const EXEDRA := Vector3(9.6, 0.0, 3.85)
const EXEDRA_R := [1.15, 1.55]
const STOA_Y := -0.03
const STOA_BENCH := Vector3(11.4, STOA_Y, -7.5)
## Where the members come in: just inside the door (the drum's opening on the stoa's side), facing the table.
const ENTRANCE := Vector3(0.0, 0.0, -4.4)
## The shell's lamps (its Lamp_ markers; these when it stands alone): the chamber, the reading room, the alcove, the
## exedra, the gallery's seven (west to east, the hearth's in the middle), Nietzsche's desk.
const LAMPS := [Vector3(0.0, 3.1, 0.0), Vector3(-9.2, 2.5, -3.9), Vector3(9.4, 2.5, -3.7), Vector3(9.6, 3.7, 3.9),
	Vector3(-11.15, 2.5, 9.6), Vector3(-7.5, 2.5, 9.6), Vector3(-3.85, 2.5, 9.6), Vector3(0.0, 2.6, 9.0),
	Vector3(3.85, 2.5, 9.6), Vector3(7.5, 2.5, 9.6), Vector3(11.15, 2.5, 9.6), Vector3(-12.0, 2.3, 3.8)]
## The gallery's studies: each slot's middle x (3.67 m wide between the hearth's 4 m and the walls), and the hearth.
const SLOTS := {"contrarian": -11.17, "toolmaker": -7.5, "athens": -3.83, "grant": 3.83, "deployer": 7.5, "rockefeller": 11.17}
const SLOT_HALF := 1.83
## The studies' front edge (the walk along the drum's back lies before it) and the back wall.
const STUDY_FRONT := 7.8
## The hearth (the shell's Marker_Fire; this when it stands alone), its lounge's middle, and the fire's light.
const FIRE := Vector3(0.0, 0.4, 12.9)
const LOUNGE := Vector3(0.0, 0.0, 10.3)
const FIRE_ENERGY := 1.15
## Pericles in Thucydides 2.40.1, the frieze's inscription, in our own words for the plaque by the door.
const PLAQUE := "WE LOVE BEAUTY WITH THRIFT,\nAND WISDOM WITHOUT SOFTNESS.\nPericles, in Thucydides 2.40"
## Stand-ins for props not built yet (tools/blender/props/eras.py): their footprints, so the plan reads before they do.
const BLOCKS := {
	"kline": Vector3(1.9, 0.55, 0.85), "trapeza": Vector3(0.7, 0.45, 0.5), "capsa": Vector3(0.3, 0.38, 0.3),
	"krater": Vector3(0.5, 0.95, 0.5), "oil_lamp": Vector3(0.12, 0.06, 0.08), "wax_tablet": Vector3(0.22, 0.03, 0.15),
	"specimen_table": Vector3(1.4, 0.78, 0.7), "scroll_nidi": Vector3(1.6, 1.7, 0.4),
	"writing_table": Vector3(1.3, 0.76, 0.7), "cafe_chair": Vector3(0.45, 0.88, 0.45), "writing_ball": Vector3(0.3, 0.25, 0.3),
	"notebooks": Vector3(0.2, 0.1, 0.15), "kerosene_lamp": Vector3(0.18, 0.5, 0.18), "walking_stick": Vector3(0.06, 0.95, 0.06),
	"campaign_desk": Vector3(1.2, 0.75, 0.65), "camp_chair": Vector3(0.5, 0.85, 0.55), "field_chest": Vector3(0.9, 0.5, 0.5),
	"map_board": Vector3(1.2, 1.75, 0.5), "tin_lantern": Vector3(0.14, 0.3, 0.14), "dispatch_case": Vector3(0.35, 0.08, 0.25),
	"cigar_box": Vector3(0.24, 0.07, 0.15), "camp_screen": Vector3(3.0, 2.2, 0.1), "telegraph_key": Vector3(0.16, 0.08, 0.1),
	"coffee_pot": Vector3(0.18, 0.26, 0.18),
	"rolltop_desk": Vector3(1.4, 1.3, 0.8), "swivel_chair": Vector3(0.55, 0.9, 0.55), "ledger": Vector3(0.42, 0.06, 0.3),
	"stock_ticker": Vector3(0.4, 1.3, 0.4), "iron_safe": Vector3(0.7, 1.05, 0.6), "barrister_bookcase": Vector3(1.0, 1.5, 0.4),
	"sample_barrel": Vector3(0.3, 0.42, 0.3), "kerosene_can": Vector3(0.2, 0.3, 0.14),
	"chess_table": Vector3(0.7, 0.72, 0.7), "slate": Vector3(1.66, 1.1, 0.06), "card_rack": Vector3(0.62, 0.15, 0.11),
	"skis": Vector3(0.35, 1.95, 0.3), "camp_table": Vector3(1.2, 0.75, 0.7), "wax_bench": Vector3(1.7, 0.85, 0.3),
	"bee_frame": Vector3(0.6, 0.36, 0.15), "hard_case": Vector3(0.6, 0.25, 0.45), "home_computer": Vector3(0.5, 0.42, 0.5),
	"snowboard": Vector3(0.3, 1.55, 0.15), "shop_counter": Vector3(1.46, 0.95, 0.6), "tool_board": Vector3(1.2, 0.9, 0.06),
	"trust_gauge": Vector3(0.14, 0.1, 0.04), "plain_desk": Vector3(1.4, 0.75, 0.7),
	"kylix": Vector3(0.22, 0.09, 0.22), "camp_stool": Vector3(0.4, 0.45, 0.4),
}

var shell_root: Node3D
var triangles := 0
var boxes := []
## How many of each Blender prop the rooms placed (the interiors' test reads it), and which stood in as blocks.
var props_used := {}
var blocked := {}
## The round table, its chairs, its rug and the bema: the room's "Furniture", whose Seat children are the table's.
var table: MeshInstance3D
var speaker: Marker3D
var entrance: Marker3D
var breakouts: Array[Node3D] = []
var reading: Node3D
var studies := {}
var lounge: Node3D
var fire_light: OmniLight3D
var fire_glow: SpotLight3D

static func polar(r: float, theta: float, y := 0.0) -> Vector3:
	var t := deg_to_rad(theta)
	return Vector3(r * sin(t), y, -r * cos(t))

func _ready() -> void:
	shell_root = Kit.shell(self)
	Kit.dress_shell(shell_root)
	var t := InteriorMesh.new()
	round_table(t)
	table = commit(t, "Furniture")
	var benches := InteriorMesh.new()
	for arc: Array in BENCH_ARCS:
		for tier: Array in TIERS:
			bench_seats(benches, float(arc[0]), float(arc[1]), tier)
	commit(benches, "Benches")
	speaker = Marker3D.new()
	speaker.name = "SpeakerSpot"
	speaker.position = polar(BEMA_R, 0.0)
	speaker.rotation.y = Kit.yaw_towards(speaker.position, Vector3.ZERO)
	speaker.add_to_group("council_speaker")
	add_child(speaker)
	entrance = Marker3D.new()
	entrance.name = "Entrance"
	entrance.position = ENTRANCE
	entrance.rotation.y = Kit.yaw_towards(ENTRANCE, Vector3.ZERO)
	entrance.add_to_group("council_entrance")
	add_child(entrance)
	breakouts = [alcove(), exedra(), stoa_bench()]
	reading = reading_room()
	studies["nietzsche"] = nietzsche_desk()
	studies["contrarian"] = contrarian_study()
	studies["toolmaker"] = toolmaker_study()
	studies["athens"] = athenian_corner()
	studies["grant"] = grant_headquarters()
	studies["deployer"] = deployer_study()
	studies["rockefeller"] = rockefeller_office()
	lounge = hearth_lounge()
	club()
	fire()
	var fixtures := InteriorMesh.new()
	lamps(fixtures)
	commit(fixtures, "Lamps", false)
	bust()
	plaque()
	convene_bell()
	light()
	Kit.colliders(self, boxes)
	table_collider()
	# The seats are made by the world's seating once every room is furnished (scripts/world.gd): mark the table's then.
	declare_seats.call_deferred()

func _process(_delta: float) -> void:
	# The fire's light breathes with the flames (the shader's own breath on the world's clock, Fire.flicker()).
	if fire_light:
		var breath := Fire.now()
		fire_light.light_energy = FIRE_ENERGY * breath
		fire_glow.light_energy = float(fire_glow.get_meta("energy")) * breath * breath

# ---- the chamber --------------------------------------------------------------------------------------------------

## One of the room's merged meshes under it, counted.
func commit(m: RefCounted, label: String, shadows := true, materials := {}) -> MeshInstance3D:
	triangles += m.triangles()
	for prop in m.props_used:
		props_used[prop] = int(props_used.get(prop, 0)) + int(m.props_used[prop])
	return m.commit(self, label, shadows, materials)

## A warm light at each lamp among a mesh's props (Kit.prop_lights), numbered on through the room's meshes so every
## study's lamps keep the PropLight_<n> name (a repeated name is renamed by the tree and lost to the interiors' test).
var prop_light_count := 0

func prop_lights(m: RefCounted) -> void:
	for index in m.lights.size():
		var at: Vector3 = (m.lights[index] as Transform3D).origin
		if m.light_props[index] == "council_tripod":
			# A lampstand's flame, as the exedra's (TripodLight): not one of the lamps.
			Kit.lamp(self, "TripodLight_%d" % (index + 1), at, 0.45, 3.2, false, Color(1.0, 0.62, 0.32))
			continue
		prop_light_count += 1
		var spec: Array = Kit.PROP_LIGHTS.get(m.light_props[index], [0.4, 3.0, Kit.WARM])
		Kit.lamp(self, "PropLight_%d" % prop_light_count, at, spec[0], spec[1], false, spec[2])

## A Blender prop at `at`, turned `yaw`, or while its file is missing (tools/blender/props/eras.py not built yet) a
## block of its footprint in card, so the plan reads before the props do; counted in `blocked`.
func put(m: RefCounted, prop: String, at: Vector3, yaw := 0.0, solid := true) -> bool:
	if Kit.place_prop(m, boxes, prop, at, yaw, solid):
		return true
	var size: Vector3 = BLOCKS.get(prop, Vector3(0.4, 0.4, 0.4))
	var frame := Transform3D(Basis(Vector3.UP, yaw), at)
	m.box("card", Vector3(-size.x * 0.5, 0.0, -size.z * 0.5), Vector3(size.x * 0.5, size.y, size.z * 0.5), frame)
	if solid and size.y > 0.2:
		boxes.append([at + Vector3(0.0, size.y * 0.5, 0.0), size, yaw])
	blocked[prop] = int(blocked.get(prop, 0)) + 1
	return false

## Seats along one tier of one bench, about a pace apart, none right behind a column.
func bench_seats(m: RefCounted, a0: float, a1: float, tier: Array) -> void:
	var r := (float(tier[0]) + float(tier[1])) * 0.5
	var floor_y := float(tier[2]) - 0.42
	var pitch := rad_to_deg(0.74 / r)
	var theta := a0 + pitch * 0.6
	while theta < a1 - pitch * 0.5:
		var off := fposmod(theta - 15.0, 30.0)
		if off > 6.0 and off < 24.0:
			var at := polar(r, theta, floor_y)
			m.seat("council_bench", Transform3D(Basis(Vector3.UP, Kit.yaw_towards(at, Vector3(0.0, floor_y, 0.0))), at))
		theta += pitch

## The table and its seven chairs (the owner's first, at the head (+Z), then the members' round it), the ring lamp over
## it, the round rug under it and the bema: a marble disc in a bronze ring, flush in the floor, where a speaker stands.
func round_table(t: RefCounted) -> void:
	t.cylinder("linen_dark", Vector3(0.0, 0.0, 0.0), 2.72, 0.012, 64)
	var bema := polar(BEMA_R, 0.0, 0.004)
	t.ring("ceramic", bema, 0.32, 0.0, 32)
	t.ring("bronze", bema + Vector3(0.0, 0.001, 0.0), 0.36, 0.32, 32)
	t.prop("council_table", Transform3D.IDENTITY)
	for k in PLACES:
		var theta := 180.0 + 360.0 * k / PLACES
		var at := polar(OWNER_R if k == 0 else CHAIR_R, theta)
		Kit.place_prop(t, boxes, "council_chair_owner" if k == 0 else "council_chair", at, Kit.yaw_towards(at, Vector3.ZERO))
	Kit.place_prop(t, boxes, "council_lamp", Vector3(0.0, LAMP_Y, 0.0), 0.0, false)

## The table's collider: its round top and pedestal as one cylinder (a box would reach the chairs).
func table_collider() -> void:
	var body := StaticBody3D.new()
	body.name = "TableCollision"
	add_child(body)
	var shape := CollisionShape3D.new()
	var cylinder := CylinderShape3D.new()
	cylinder.radius = TABLE_R
	cylinder.height = TABLE_TOP
	shape.shape = cylinder
	shape.position = Vector3(0.0, TABLE_TOP * 0.5, 0.0)
	body.add_child(shape)

## The marble bust in the niche over the owner's chair (Poly Haven's scan, CC0, as the home wing's), facing the door.
func bust() -> void:
	var node := ScanProps.place(self, "marble_bust_01", polar(R_IN + 0.13, 180.0, NICHE_SILL), PI, 1.15)
	node.name = "MarbleBust"

## The bell at the owner's place on the round table: a small bronze hand bell with a walnut handle, the Marker3D
## ConveneBell in "council_bell" at it. E there convenes the council (scripts/council.gd watch_bell(): it opens the
## Council page's question, and once it is sent sits you in your chair), or while a session sits opens its controls.
func convene_bell() -> void:
	var m := InteriorMesh.new()
	var at := polar(TABLE_R - 0.3, 166.0, TABLE_TOP)
	m.cylinder("bronze", at, 0.058, 0.012, 20, Transform3D.IDENTITY, true, true, 0.062)
	m.cylinder("bronze", at + Vector3(0.0, 0.012, 0.0), 0.06, 0.06, 20, Transform3D.IDENTITY, false, false, 0.034)
	m.cylinder("bronze", at + Vector3(0.0, 0.072, 0.0), 0.034, 0.016, 16, Transform3D.IDENTITY, true, false, 0.016)
	m.cylinder("walnut", at + Vector3(0.0, 0.088, 0.0), 0.011, 0.07, 10, Transform3D.IDENTITY, false, false, 0.014)
	m.cylinder("walnut", at + Vector3(0.0, 0.158, 0.0), 0.02, 0.026, 12, Transform3D.IDENTITY, true, false, 0.012)
	commit(m, "Bell", false)
	var bell := Marker3D.new()
	bell.name = "ConveneBell"
	bell.position = at + Vector3(0.0, 0.08, 0.0)
	bell.add_to_group("council_bell")
	add_child(bell)

## A bronze plaque by the door inside, the frieze's words in English.
func plaque() -> void:
	var m := InteriorMesh.new()
	var at := polar(R_IN - 0.01, 16.0, 1.45)
	var yaw := Kit.yaw_towards(at, Vector3(0.0, 1.45, 0.0))
	m.box("bronze", Vector3(-0.3, -0.13, 0.0), Vector3(0.3, 0.13, 0.012), Transform3D(Basis(Vector3.UP, yaw), at))
	commit(m, "Plaque", false)
	var words := Kit.engraving(self, PLAQUE, at + Basis(Vector3.UP, yaw) * Vector3(0.0, 0.0, -0.014), yaw + PI, 0.0016,
		Color(0.85, 0.76, 0.58))
	words.name = "PlaqueWords"

# ---- the places for side conversations ------------------------------------------------------------------------------

## A place for a side conversation, for reading, a member's study or the hearth: its furniture a mesh of its own,
## `label` (the world's seating makes its seats that mesh's Seat children), and the place itself a Marker3D named `spot`
## at its `middle`, in `group`, with meta `label` (`words`), meta `furniture` (the mesh) and its standing places as
## Marker3D children named Stand<n>, each [at, what it faces], facing what it stands at.
func place(m: RefCounted, label: String, spot: String, middle: Vector3, words: String, group: String, stands: Array) -> Marker3D:
	var furniture: MeshInstance3D = commit(m, label)
	var node := Marker3D.new()
	node.name = spot
	node.position = middle
	node.set_meta("label", words)
	node.set_meta("furniture", furniture)
	node.add_to_group(group)
	add_child(node)
	for index in stands.size():
		var stand := Marker3D.new()
		stand.name = "Stand%d" % index
		var at: Vector3 = stands[index][0]
		stand.position = at - middle
		stand.rotation.y = Kit.yaw_towards(at, stands[index][1])
		node.add_child(stand)
	return node

## East, by the glass: three chairs round a small marble table under a pendant.
func alcove() -> Node3D:
	var m := InteriorMesh.new()
	var top := ALCOVE_TABLE + Vector3(0.0, 0.62, 0.0)
	m.cylinder("bronze", ALCOVE_TABLE, 0.2, 0.03, 20, Transform3D.IDENTITY, true)
	m.cylinder("bronze", ALCOVE_TABLE + Vector3(0.0, 0.03, 0.0), 0.025, 0.57, 10)
	m.cylinder("ceramic", top - Vector3(0.0, 0.03, 0.0), 0.4, 0.03, 32, Transform3D.IDENTITY, true, true)
	boxes.append([ALCOVE_TABLE + Vector3(0.0, 0.31, 0.0), Vector3(0.6, 0.62, 0.6), 0.0])
	m.cylinder("jute", ALCOVE_TABLE, 1.45, 0.012, 48)
	for theta in [60.0, 180.0, 300.0]:
		var at := ALCOVE_TABLE + polar(0.95, theta)
		Kit.place_prop(m, boxes, "council_chair", at, Kit.yaw_towards(at, ALCOVE_TABLE))
	return place(m, "Alcove", "BreakoutA_Alcove", ALCOVE_TABLE, "the alcove by the glass", "council_breakouts",
		[[ALCOVE_TABLE + polar(1.25, 120.0), ALCOVE_TABLE], [ALCOVE_TABLE + polar(1.25, 240.0), ALCOVE_TABLE]])

## East, at the back of the wing: an exedra, a stone bench curved round a bronze lampstand, its seats facing each other.
func exedra() -> Node3D:
	var m := InteriorMesh.new()
	var a0 := 92.0
	var a1 := 268.0
	arc_block(m, "floor", EXEDRA, EXEDRA_R[0], EXEDRA_R[1], 0.0, 0.38, a0, a1)
	arc_block(m, "oak", EXEDRA, EXEDRA_R[0] - 0.03, EXEDRA_R[1] + 0.01, 0.38, 0.42, a0, a1)
	# Its high back, as an exedra's: a curved wall of the same stone to shoulder height behind the seats, capped in oak.
	arc_block(m, "floor", EXEDRA, EXEDRA_R[1], EXEDRA_R[1] + 0.14, 0.0, 1.02, a0, a1)
	arc_block(m, "oak", EXEDRA, EXEDRA_R[1] - 0.01, EXEDRA_R[1] + 0.16, 1.02, 1.06, a0, a1)
	var r := (EXEDRA_R[0] + EXEDRA_R[1]) * 0.5
	for theta in [118.0, 149.0, 180.0, 211.0, 242.0]:
		var at := EXEDRA + polar(r, theta)
		m.seat("council_bench", Transform3D(Basis(Vector3.UP, Kit.yaw_towards(at, EXEDRA)), at))
	var steps := 8
	for k in steps:
		var ta := a0 + (a1 - a0) * k / steps
		var tb := a0 + (a1 - a0) * (k + 1) / steps
		var pa := EXEDRA + polar(r, ta)
		var pb := EXEDRA + polar(r, tb)
		var mid := (pa + pb) * 0.5
		boxes.append([mid + Vector3(0.0, 0.21, 0.0), Vector3(pa.distance_to(pb) + 0.05, 0.42, EXEDRA_R[1] - EXEDRA_R[0]),
			atan2(-(pb - pa).z, (pb - pa).x)])
		var back := EXEDRA + polar(EXEDRA_R[1] + 0.07, (a0 + (a1 - a0) * (k + 0.5) / steps))
		boxes.append([back + Vector3(0.0, 0.53, 0.0), Vector3(pa.distance_to(pb) + 0.1, 1.06, 0.16), atan2(-(pb - pa).z, (pb - pa).x)])
	Kit.place_prop(m, boxes, "council_tripod", EXEDRA, 0.4)
	m.cylinder("jute", EXEDRA, 1.1, 0.012, 48)
	Kit.place_prop(m, boxes, "plant_tree", EXEDRA + Vector3(2.15, 0.0, 1.05), 0.7)
	Kit.place_prop(m, boxes, "amphora_small", EXEDRA + Vector3(-1.95, 0.0, 1.2), 2.0)
	return place(m, "Exedra", "BreakoutB_Exedra", EXEDRA, "the exedra", "council_breakouts",
		[[EXEDRA + polar(0.75, 20.0), EXEDRA], [EXEDRA + polar(0.75, 340.0), EXEDRA]])

## Out on the stoa's east end: a bench facing the open sea, a lantern beside it.
func stoa_bench() -> Node3D:
	var m := InteriorMesh.new()
	var east := STOA_BENCH + Vector3(1.0, 0.0, 0.0)
	Kit.place_prop(m, boxes, "bench", STOA_BENCH, Kit.yaw_towards(STOA_BENCH, east))
	Kit.place_prop(m, boxes, "deck_lantern", STOA_BENCH + Vector3(0.05, 0.0, 1.15), 0.0)
	return place(m, "Stoa", "BreakoutC_Stoa", STOA_BENCH + Vector3(-0.6, 0.0, 0.0), "the bench on the stoa", "council_breakouts",
		[[STOA_BENCH + Vector3(-0.6, 0.0, -1.0), STOA_BENCH + Vector3(0.0, 0.0, -0.2)],
		 [STOA_BENCH + Vector3(-0.7, 0.0, 0.7), STOA_BENCH],
		 [Vector3(-6.0, STOA_Y, -8.6), Vector3(-6.0, STOA_Y, -20.0)], [Vector3(5.0, STOA_Y, -8.6), Vector3(5.0, STOA_Y, -20.0)]])

## West: the reading room. A long oak table with books, scrolls and two brass lamps, four chairs; shelves along the blind
## west wall; a lectern with an open book by the opening from the chamber; an amphora in the corner by the glass; at its
## back end a wall of bookcases facing the room (the gallery's studies behind them), with Nietzsche's desk before it.
func reading_room() -> Node3D:
	var m := InteriorMesh.new()
	var c := READING_TABLE
	var half := READING_SIZE * 0.5
	m.box("oak", Vector3(c.x - half.x, 0.71, c.z - half.y), Vector3(c.x + half.x, 0.76, c.z + half.y))
	for leg_x in [c.x - half.x + 0.25, c.x + half.x - 0.3]:
		m.box("steel", Vector3(leg_x, 0.0, c.z - half.y + 0.08), Vector3(leg_x + 0.05, 0.71, c.z - half.y + 0.12))
		m.box("steel", Vector3(leg_x, 0.0, c.z + half.y - 0.12), Vector3(leg_x + 0.05, 0.71, c.z + half.y - 0.08))
		m.box("steel", Vector3(leg_x, 0.6, c.z - half.y + 0.08), Vector3(leg_x + 0.05, 0.66, c.z + half.y - 0.08))
	boxes.append([c + Vector3(0.0, 0.38, 0.0), Vector3(READING_SIZE.x, 0.76, READING_SIZE.y), 0.0])
	m.box("jute", Vector3(c.x - 2.0, 0.0, c.z - 1.55), Vector3(c.x + 2.0, 0.012, c.z + 1.55), Transform3D.IDENTITY,
		Color.WHITE, ["bottom"])
	for x in [c.x - 0.7, c.x + 0.7]:
		chair(m, Transform3D(Basis.IDENTITY, Vector3(x, 0.0, c.z - half.y - 0.42)))
		chair(m, Transform3D(Basis(Vector3.UP, PI), Vector3(x, 0.0, c.z + half.y + 0.42)))
	var on_top := c + Vector3(0.0, 0.76, 0.0)
	Kit.place_prop(m, boxes, "brass_lamp", on_top + Vector3(-1.05, 0.0, 0.18), PI, false)
	Kit.place_prop(m, boxes, "brass_lamp", on_top + Vector3(1.05, 0.0, -0.18), 0.0, false)
	Kit.place_prop(m, boxes, "book_stack_tall", on_top + Vector3(-0.55, 0.0, 0.2), 0.3, false)
	Kit.place_prop(m, boxes, "book_stack", on_top + Vector3(0.35, 0.0, -0.22), -0.4, false)
	Kit.place_prop(m, boxes, "book_stack", on_top + Vector3(0.6, 0.0, 0.25), 1.1, false)
	Kit.place_prop(m, boxes, "scrolls", on_top + Vector3(-0.05, 0.0, 0.05), 0.2, false)
	Kit.place_prop(m, boxes, "paper_stack", on_top + Vector3(0.95, 0.0, 0.22), 0.1, false)
	# The shelves along the blind west wall, facing the room, up to the window; the bookcase wall at the back end.
	for z in [-4.5, -2.65, -0.8, 1.05]:
		Kit.place_prop(m, boxes, "bookshelf", Vector3(-X_END + 0.18, 0.0, z), -PI / 2)
	for x in [-12.1, -10.25, -8.4]:
		Kit.place_prop(m, boxes, "bookshelf", Vector3(x, 0.0, STUDY_FRONT - 1.95), 0.0)
	var lectern := Vector3(-7.3, 0.0, 1.5)
	var reader := Vector3(-6.6, 0.0, 1.25)
	Kit.place_prop(m, boxes, "council_lectern", lectern, Kit.yaw_towards(lectern, reader))
	Kit.place_prop(m, boxes, "basket_scrolls", lectern + Vector3(-0.55, 0.0, 0.5), 0.0)
	Kit.place_prop(m, boxes, "amphora", Vector3(-12.4, 0.0, -5.2), 0.5)
	Kit.place_prop(m, boxes, "plant_floor", Vector3(-6.3, 0.0, -5.2), 0.2)
	prop_lights(m)
	var spot := place(m, "ReadingRoom", "Reading", READING_SPOT, "the reading room", "council_reading",
		[[lectern + (reader - lectern).normalized() * LECTERN_STAND, lectern], [Vector3(-11.9, 0.0, -0.9), Vector3(-12.9, 0.0, -0.9)],
		 [Vector3(-11.9, 0.0, 1.0), Vector3(-12.9, 0.0, 1.0)], [c + Vector3(1.95, 0.0, 0.0), c]])
	# The open book on the lectern's sloping top, where a reader there looks and rests its hands.
	var stand: Node3D = spot.get_node("Stand0")
	var book := Marker3D.new()
	book.name = "Book"
	stand.add_child(book)
	book.position = stand.transform.affine_inverse() * (spot.transform.affine_inverse() * (lectern + (reader - lectern).normalized() * 0.04
		+ Vector3(0.0, LECTERN_BOOK, 0.0)))
	return spot

## A plain walnut chair facing its +Z (toward the table), a seat you can take (as the office's).
func chair(m: RefCounted, frame: Transform3D) -> void:
	for cx in [-0.2, 0.17]:
		for cz in [-0.2, 0.17]:
			m.box("steel", Vector3(cx, 0.0, cz), Vector3(cx + 0.03, 0.45, cz + 0.03), frame)
	m.box("leather", Vector3(-0.21, 0.45, -0.21), Vector3(0.21, 0.49, 0.21), frame)
	for cx in [-0.2, 0.17]:
		m.box("steel", Vector3(cx, 0.49, -0.2), Vector3(cx + 0.03, 0.85, -0.17), frame)
	m.box("walnut", Vector3(-0.21, 0.74, -0.22), Vector3(0.21, 0.85, -0.18), frame)
	m.seat("walnut_chair", frame * Transform3D(Basis(Vector3.UP, PI), Vector3(0.0, 0.0, -0.06)))
	boxes.append([frame * Vector3(0.0, 0.42, -0.02), Vector3(0.45, 0.85, 0.45), frame.basis.get_euler().y])

## An annular block round `centre` from radius r0 to r1, y0 to y1, theta a0 to a1 (degrees, from -Z toward +X): its
## top, its inner and outer faces and its ends.
func arc_block(m: RefCounted, key: String, centre: Vector3, r0: float, r1: float, y0: float, y1: float, a0: float, a1: float, step := 6.0) -> void:
	var n := maxi(1, ceili(absf(a1 - a0) / step))
	for k in n:
		var ta := a0 + (a1 - a0) * k / n
		var tb := a0 + (a1 - a0) * (k + 1) / n
		var ia := centre + polar(r0, ta)
		var ib := centre + polar(r0, tb)
		var oa := centre + polar(r1, ta)
		var ob := centre + polar(r1, tb)
		var up := Vector3(0.0, y1, 0.0)
		var low := Vector3(0.0, y0, 0.0)
		m.tri(key, ia + up, oa + up, ob + up, Vector3.UP)
		m.tri(key, ia + up, ob + up, ib + up, Vector3.UP)
		var mid := deg_to_rad((ta + tb) * 0.5)
		var out := Vector3(sin(mid), 0.0, -cos(mid))
		m.tri(key, oa + low, ob + low, ob + up, out)
		m.tri(key, oa + low, ob + up, oa + up, out)
		m.tri(key, ia + low, ib + up, ib + low, -out)
		m.tri(key, ia + low, ia + up, ib + up, -out)
	for theta in [a0, a1]:
		var side := deg_to_rad(theta)
		var tangent := Vector3(cos(side), 0.0, sin(side)) * (-1.0 if theta == a0 else 1.0)
		var i := centre + polar(r0, theta)
		var o := centre + polar(r1, theta)
		m.tri(key, i + Vector3(0, y0, 0), o + Vector3(0, y0, 0), o + Vector3(0, y1, 0), tangent)
		m.tri(key, i + Vector3(0, y0, 0), o + Vector3(0, y1, 0), i + Vector3(0, y1, 0), tangent)

# ---- the studies (DECISIONS 195) --------------------------------------------------------------------------------------

## A member's study: `place()` in "council_studies" (its spot named Spot_<name>, at its first standing place), with
## the members whose corner it is.
func study(m: RefCounted, label: String, words: String, members: Array, stands: Array) -> Marker3D:
	var node := place(m, label, label.replace("Study_", "Spot_"), stands[0][0], words, "council_studies", stands)
	node.set_meta("members", members)
	return node

## An oriental rug under a study (a club's Heriz or Tabriz, read from across the room): a field, a broad border between
## two guard stripes, a lozenge medallion with its corner pieces, a fringe at the short ends. `colours`: the field,
## the border, the guards, the medallion. Flat (1.4 cm), so you walk over it.
func oriental_rug(m: RefCounted, centre: Vector3, size: Vector2, colours := ["rug_red", "navy", "rug_gold", "navy"], medallion := true) -> void:
	var frame := Transform3D(Basis.IDENTITY, centre)
	var hx := size.x * 0.5
	var hz := size.y * 0.5
	m.box(colours[0], Vector3(-hx, 0.0, -hz), Vector3(hx, 0.012, hz), frame, Color.WHITE, ["bottom"])
	var band := minf(size.x, size.y) * 0.11
	rug_band(m, colours[2], hx - 0.04, hz - 0.04, 0.03, frame)
	rug_band(m, colours[1], hx - 0.07, hz - 0.07, band, frame)
	rug_band(m, colours[2], hx - 0.08 - band, hz - 0.08 - band, 0.03, frame)
	var fx := hx - 0.14 - band
	var fz := hz - 0.14 - band
	var y := 0.0128
	if not medallion:
		return
	# The medallion: a lozenge in the border's colour, a smaller one of the field inside it, a gold heart.
	for entry in [[colours[3], 0.5, y], [colours[0], 0.36, y + 0.0003], [colours[2], 0.12, y + 0.0006]]:
		var a := Vector3(-fx * float(entry[1]), float(entry[2]), 0.0)
		var b := Vector3(0.0, float(entry[2]), -fz * float(entry[1]))
		var c := Vector3(fx * float(entry[1]), float(entry[2]), 0.0)
		var d := Vector3(0.0, float(entry[2]), fz * float(entry[1]))
		m.tri(entry[0], a, b, c, Vector3.UP, frame)
		m.tri(entry[0], a, c, d, Vector3.UP, frame)
	# The corner pieces: a triangle in each corner of the field.
	for sx in [-1.0, 1.0]:
		for sz in [-1.0, 1.0]:
			var corner := Vector3(sx * fx, y, sz * fz)
			m.tri(colours[3], corner, corner - Vector3(sx * fx * 0.24, 0.0, 0.0), corner - Vector3(0.0, 0.0, sz * fz * 0.24), Vector3.UP, frame)
	# The fringe at the short ends (along z when the rug is longer that way, else along x).
	var long_z := hz >= hx
	for side in [-1.0, 1.0]:
		if long_z:
			m.box("rug_ivory", Vector3(-hx + 0.04, 0.0, side * hz - (0.06 if side < 0 else 0.0)), Vector3(hx - 0.04, 0.004, side * hz + (0.06 if side > 0 else 0.0)), frame, Color.WHITE, ["bottom"])
		else:
			m.box("rug_ivory", Vector3(side * hx - (0.06 if side < 0 else 0.0), 0.0, -hz + 0.04), Vector3(side * hx + (0.06 if side > 0 else 0.0), 0.004, hz - 0.04), frame, Color.WHITE, ["bottom"])

## A band round a rug, `width` wide inside the rectangle of half-size (hx, hz), a hair over the field.
func rug_band(m: RefCounted, key: String, hx: float, hz: float, width: float, frame: Transform3D) -> void:
	var y0 := 0.012
	var y1 := 0.0126
	for side in [-1.0, 1.0]:
		var z0 := hz - width if side > 0 else -hz
		m.box(key, Vector3(-hx, y0, z0), Vector3(hx, y1, z0 + width), frame, Color.WHITE, ["bottom"])
		var x0 := hx - width if side > 0 else -hx
		m.box(key, Vector3(x0, y0, -hz + width), Vector3(x0 + width, y1, hz - width), frame, Color.WHITE, ["bottom"])

# ---- the club: the studies as panelled nooks off a gallery (DECISIONS 195, round three) -------------------------------

## The owner, after walking the studies: their plain partitions "read like office cubicles; could be more
## cigar-lounge-esque". So the gallery's south side is a club's: one panelled front the length of the hall at
## FRONT_FACE, raised-and-fielded mahogany to the frieze with a cornice, a doorway with a moulded architrave into each
## study and a wide cased opening into the hearth's room; the studies divided by panelled walls of the same height,
## the back wall panelled to the dado; brass sconces on the front between the doorways. Above the cornice the hall's
## concrete and oak ceiling run on, so it is still one building.
const PANEL := "mahogany"
## The frieze's top, the cornice's, the dado rail's middle.
const PANEL_TOP := 2.5
const CORNICE_TOP := 2.68
const DADO := 0.9
## The studies' front toward the gallery (its face, its thickness), the dividers' half thickness.
const FRONT_FACE := 8.2
const FRONT_DEPTH := 0.2
const WALL_HALF := 0.07
## A study's way in: its clear width and height under the architrave; the architrave's own width.
const OPENING := Vector2(2.0, 2.3)
const CASING := 0.12
## The walls between the studies (x), and each study's front: [west end, east end, the doorway's middle, its width] (the hearth's
## room between the two at +-2.45 has its own wide opening).
const DIVIDERS := [-9.34, -5.67, -2.45, 2.45, 5.67, 9.34]
## The Toolmaker's and the Deployer's doorways are wider and on their desks' axis, off their rooms' middles, so the
## way in from the gallery is straight (the walk probe comes at them along the gallery).
const FRONTS := [[-X_END, -9.34, -11.17, 2.0], [-9.34, -5.67, -7.95, 2.2], [-5.67, -2.45, -4.0, 2.0], [2.45, 5.67, 3.95, 2.0],
	[5.67, 9.34, 7.0, 2.2], [9.34, X_END, 11.17, 2.0]]
const HEARTH_ROOM := 2.45

## A wall's face as a frame: x along it from `start` for its length, y up, +z out of the face along `normal`.
static func face_frame(start: Vector3, normal: Vector3) -> Transform3D:
	var along := Vector3.UP.cross(normal)
	return Transform3D(Basis(along, Vector3.UP, normal), start)

## Raised-and-fielded panelling on one face of a wall, in `frame` (face_frame()) from x 0 to `width`: a skirting, and
## to `height` either a dado (panels under a capping rail) or the full height (short panels under the dado rail, tall
## ones over it, a frieze rail at the top). Stiles and rails stand proud of the wall, the fields a little less, with a
## shadow line round each.
func panelling(m: RefCounted, frame: Transform3D, width: float, height: float) -> void:
	if width < 0.2:
		return
	var skip := ["front", "bottom"]
	# A backing board, so the shadow lines round the fields are wood, not the wall behind.
	m.box(PANEL, Vector3(0.0, 0.0, 0.0), Vector3(width, height, 0.004), frame, Color.WHITE, ["front", "bottom", "top", "left", "right"])
	m.box(PANEL, Vector3(0.0, 0.0, 0.0), Vector3(width, 0.15, 0.026), frame, Color.WHITE, skip)
	var rows := [[0.15, DADO - 0.03]]
	m.box(PANEL, Vector3(0.0, DADO - 0.03, 0.0), Vector3(width, DADO + 0.035, 0.034), frame, Color.WHITE, skip)
	if height > DADO + 0.5:
		rows.append([DADO + 0.035, height - 0.14])
		m.box(PANEL, Vector3(0.0, height - 0.14, 0.0), Vector3(width, height, 0.02), frame, Color.WHITE, skip)
	var count := maxi(1, roundi(width / 0.62))
	var pitch := width / count
	var stile := 0.08
	for row: Array in rows:
		var y0 := float(row[0])
		var y1 := float(row[1])
		m.box(PANEL, Vector3(0.0, y0, 0.0), Vector3(width, y0 + 0.06, 0.016), frame, Color.WHITE, ["front", "bottom"])
		m.box(PANEL, Vector3(0.0, y1 - 0.06, 0.0), Vector3(width, y1, 0.016), frame, Color.WHITE, ["front", "bottom", "top"])
		for k in count + 1:
			var x := k * pitch
			m.box(PANEL, Vector3(maxf(x - stile * 0.5, 0.0), y0 + 0.06, 0.0), Vector3(minf(x + stile * 0.5, width), y1 - 0.06, 0.016),
				frame, Color.WHITE, ["front", "bottom", "top"])
		for k in count:
			var x0 := k * pitch + stile * 0.5 + 0.03
			var x1 := (k + 1) * pitch - stile * 0.5 - 0.03
			if x1 - x0 > 0.1 and y1 - y0 > 0.25:
				m.box(PANEL, Vector3(x0, y0 + 0.09, 0.0), Vector3(x1, y1 - 0.09, 0.011), frame, Color.WHITE, ["front", "bottom"])

## A cornice along a wall's top in `frame` (x along it, +z out of its face), `width` long: a stepped crown moulding
## projecting over the face, its top at CORNICE_TOP.
func cornice(m: RefCounted, frame: Transform3D, width: float, ends := true) -> void:
	var skip := ["front"] if ends else ["front", "left", "right"]
	m.box(PANEL, Vector3(0.0, PANEL_TOP, 0.0), Vector3(width, PANEL_TOP + 0.05, 0.035), frame, Color.WHITE, skip)
	m.box(PANEL, Vector3(0.0, PANEL_TOP + 0.05, 0.0), Vector3(width, PANEL_TOP + 0.11, 0.075), frame, Color.WHITE, skip)
	m.box(PANEL, Vector3(0.0, PANEL_TOP + 0.11, 0.0), Vector3(width, CORNICE_TOP, 0.105), frame, Color.WHITE, skip)

## A free-standing panelled wall along z at `x` from z0 to z1, to the frieze, its cornice on both sides, panelled on
## both faces (or one: `faces` -1 its west face only, 1 its east), solid to the player and the walkers.
func panel_wall(m: RefCounted, x: float, z0: float, z1: float, faces := 0) -> void:
	m.box(PANEL, Vector3(x - WALL_HALF, 0.0, z0), Vector3(x + WALL_HALF, CORNICE_TOP, z1), Transform3D.IDENTITY, Color.WHITE, ["bottom"])
	if faces <= 0:
		var west := face_frame(Vector3(x - WALL_HALF, 0.0, z0), Vector3.LEFT)
		panelling(m, west, z1 - z0, PANEL_TOP)
		cornice(m, west, z1 - z0, false)
	if faces >= 0:
		var east := face_frame(Vector3(x + WALL_HALF, 0.0, z1), Vector3.RIGHT)
		panelling(m, east, z1 - z0, PANEL_TOP)
		cornice(m, east, z1 - z0, false)
	boxes.append([Vector3(x, CORNICE_TOP * 0.5, (z0 + z1) * 0.5), Vector3(WALL_HALF * 2.0, CORNICE_TOP, z1 - z0), 0.0])

## The front of the studies toward the gallery from x0 to x1, with a doorway `width` wide at `mid` (none: width 0):
## piers of panelling either side, a lintel over the doorway to the frieze, the cornice along the gallery's side, and
## round the doorway a moulded architrave on plinth blocks under a small cornice of its own, both faces.
func study_front(m: RefCounted, x0: float, x1: float, mid: float, width := OPENING.x, height := OPENING.y) -> void:
	var z0 := FRONT_FACE
	var z1 := FRONT_FACE + FRONT_DEPTH
	var a := mid - width * 0.5
	var b := mid + width * 0.5
	for pier in [[x0, a], [b, x1]]:
		var p0 := float(pier[0])
		var p1 := float(pier[1])
		if p1 - p0 < 0.02:
			continue
		m.box(PANEL, Vector3(p0, 0.0, z0), Vector3(p1, CORNICE_TOP, z1), Transform3D.IDENTITY, Color.WHITE, ["bottom"])
		boxes.append([Vector3((p0 + p1) * 0.5, CORNICE_TOP * 0.5, (z0 + z1) * 0.5), Vector3(p1 - p0, CORNICE_TOP, z1 - z0), 0.0])
		var outer := p0 if pier == [x0, a] else p1
		var inner := p1 if pier == [x0, a] else p0
		var c0 := minf(outer, inner)
		var c1 := maxf(outer, inner)
		# The panels on the pier's faces, clear of the architrave.
		var clear0 := c0 + (0.0 if pier == [x0, a] else CASING)
		var clear1 := c1 - (CASING if pier == [x0, a] else 0.0)
		panelling(m, face_frame(Vector3(clear1, 0.0, z0), Vector3.BACK * -1.0), clear1 - clear0, PANEL_TOP)
		panelling(m, face_frame(Vector3(clear0, 0.0, z1), Vector3.BACK), clear1 - clear0, PANEL_TOP)
	if width > 0.0:
		m.box(PANEL, Vector3(a, height, z0), Vector3(b, CORNICE_TOP, z1), Transform3D.IDENTITY, Color.WHITE)
		for face in [[z0, -1.0], [z1, 1.0]]:
			var z := float(face[0])
			var s := float(face[1])
			# The architrave: two legs and a head, each a flat band with a raised bead on its inner edge.
			for leg in [[a - CASING, a], [b, b + CASING]]:
				m.box(PANEL, Vector3(leg[0], 0.0, minf(z, z + s * 0.03)), Vector3(leg[1], height + CASING, maxf(z, z + s * 0.03)))
				var bead := float(leg[1]) - 0.025 if leg[0] < a else float(leg[0])
				m.box(PANEL, Vector3(bead, 0.0, minf(z, z + s * 0.045)), Vector3(bead + 0.025, height + 0.025, maxf(z, z + s * 0.045)))
				m.box(PANEL, Vector3(float(leg[0]) - 0.015, 0.0, minf(z, z + s * 0.05)), Vector3(float(leg[1]) + 0.015, 0.22, maxf(z, z + s * 0.05)))
			m.box(PANEL, Vector3(a - CASING, height, minf(z, z + s * 0.03)), Vector3(b + CASING, height + CASING, maxf(z, z + s * 0.03)))
			m.box(PANEL, Vector3(a, height, minf(z, z + s * 0.045)), Vector3(b, height + 0.025, maxf(z, z + s * 0.045)))
			# Its hood: a small cornice over the head.
			m.box(PANEL, Vector3(a - CASING - 0.05, height + CASING, minf(z, z + s * 0.07)), Vector3(b + CASING + 0.05, height + CASING + 0.05, maxf(z, z + s * 0.07)))
	var gallery := face_frame(Vector3(x1, 0.0, z0), Vector3.FORWARD)
	cornice(m, gallery, x1 - x0)
	cornice(m, face_frame(Vector3(x0, 0.0, z1), Vector3.BACK), x1 - x0)

## The club round the studies: the front with its doorways, the walls between the studies, the back wall panelled to
## the dado either side of the hearth and the Contrarian's west wall to the frieze; the hearth's room framed by a wide
## cased opening; a runner down the gallery; brass sconces on the front between the doorways; two tall lacquered
## screens at the gallery's ends before the backs of the reading room's bookcases and the exedra's wall.
func club() -> void:
	var m := InteriorMesh.new()
	for front: Array in FRONTS:
		study_front(m, float(front[0]), float(front[1]), float(front[2]), float(front[3]))
	study_front(m, -HEARTH_ROOM, HEARTH_ROOM, 0.0, 2.0 * HEARTH_ROOM, OPENING.y + 0.1)
	for x: float in DIVIDERS:
		panel_wall(m, x, FRONT_FACE + FRONT_DEPTH, Z_BACK)
	# The back wall to the dado in each study and either side of the chimney breast (HEARTH_HALF 1.2 in the shell).
	var edges: Array = [-X_END] + DIVIDERS + [X_END]
	for k in edges.size() - 1:
		var w0 := float(edges[k]) + (WALL_HALF if k > 0 else 0.0)
		var w1 := float(edges[k + 1]) - (WALL_HALF if k + 1 < edges.size() - 1 else 0.0)
		if absf(w0 + HEARTH_ROOM) < 0.2:
			panelling(m, face_frame(Vector3(-1.2, 0.0, Z_BACK), Vector3.FORWARD), -1.2 - w0, DADO + 0.04)
			panelling(m, face_frame(Vector3(w1, 0.0, Z_BACK), Vector3.FORWARD), w1 - 1.2, DADO + 0.04)
			continue
		panelling(m, face_frame(Vector3(w1, 0.0, Z_BACK), Vector3.FORWARD), w1 - w0, DADO + 0.04)
	var west := face_frame(Vector3(-X_END, 0.0, Z_BACK), Vector3.RIGHT)
	panelling(m, west, Z_BACK - FRONT_FACE - FRONT_DEPTH, PANEL_TOP)
	cornice(m, west, Z_BACK - FRONT_FACE - FRONT_DEPTH, false)
	oriental_rug(m, Vector3(0.0, 0.0, 7.1), Vector2(25.0, 0.95), ["rug_red", "navy", "rug_gold", "rug_red"], false)
	for front: Array in FRONTS:
		var piers: Array = [[float(front[0]), float(front[2]) - float(front[3]) * 0.5 - CASING],
			[float(front[2]) + float(front[3]) * 0.5 + CASING, float(front[1])]]
		for pier: Array in piers:
			if pier[1] - pier[0] > 0.35:
				Kit.place_prop(m, boxes, "wall_sconce", Vector3((pier[0] + pier[1]) * 0.5, 1.75, FRONT_FACE), 0.0, false)
	Kit.place_prop(m, boxes, "club_screen", Vector3(-11.2, 0.0, 6.2), 0.0)
	Kit.place_prop(m, boxes, "club_screen", Vector3(11.3, 0.0, 5.95), PI)
	commit(m, "Club")

## Nietzsche's desk at the reading room's back end, under the west window (Sils-Maria and Turin, the 1880s): a plain
## pine writing table against the wall, a bentwood café chair, the Malling-Hansen writing ball he bought in 1882, a
## stack of cloth notebooks, a kerosene lamp, his walking stick leaning by the desk.
func nietzsche_desk() -> Node3D:
	var m := InteriorMesh.new()
	var desk := Vector3(-X_END + 0.5, 0.0, 3.8)
	m.box("jute", Vector3(-X_END + 0.1, 0.0, 2.4), Vector3(-X_END + 2.6, 0.012, 5.3), Transform3D.IDENTITY, Color.WHITE, ["bottom"])
	put(m, "writing_table", desk, -PI / 2)
	var seat := desk + Vector3(0.85, 0.0, 0.0)
	put(m, "cafe_chair", seat, PI / 2)
	var top := desk + Vector3(0.0, 0.76, 0.0)
	put(m, "writing_ball", top + Vector3(-0.05, 0.0, -0.05), PI / 2, false)
	put(m, "notebooks", top + Vector3(0.1, 0.0, 0.42), 0.3, false)
	put(m, "kerosene_lamp", top + Vector3(-0.15, 0.0, 0.3), 0.0, false)
	put(m, "walking_stick", desk + Vector3(0.1, 0.0, -0.55), 0.2, false)
	prop_lights(m)
	return study(m, "Study_nietzsche", "Nietzsche's desk under the west window", ["nietzsche"],
		[[seat + Vector3(0.55, 0.0, 0.0), desk], [Vector3(-10.6, 0.0, 3.0), Vector3(-X_END, 1.8, 3.8)]])

## The Contrarian's study, the gallery's west end (data/council/contrarian.md, Look and room): a small chess table with
## a bare king-and-pawn endgame on it and Capablanca's Chess Fundamentals open beside the board, two chairs; on the
## back wall a slate with one chalked curve, a steep power law; a rack of nineteen numbered index cards, one turned
## face-down; a leather club chair and a lamp in the corner; a low bookcase on the panelled west wall with a banker's
## lamp on it; an oriental rug.
func contrarian_study() -> Node3D:
	var m := InteriorMesh.new()
	var x: float = SLOTS["contrarian"]
	oriental_rug(m, Vector3(x, 0.0, 10.75), Vector2(2.9, 3.9), ["navy", "rug_red", "rug_gold", "rug_red"])
	var chess := Vector3(x, 0.0, 10.0)
	put(m, "chess_table", chess, 0.0)
	chair(m, Transform3D(Basis.IDENTITY, chess + Vector3(0.0, 0.0, -0.75)))
	chair(m, Transform3D(Basis(Vector3.UP, PI), chess + Vector3(0.0, 0.0, 0.75)))
	var board := Vector3(x, 0.0, Z_BACK - 0.08)
	put(m, "slate", board, 0.0, false)
	var ledge := Vector3(x + 1.0, 0.0, Z_BACK - 0.5)
	Kit.place_prop(m, boxes, "side_cabinet", ledge, 0.0)
	put(m, "card_rack", ledge + Vector3(0.0, 0.78, -0.05), 0.0, false)
	var corner := Vector3(x - 1.2, 0.0, Z_BACK - 1.05)
	Kit.place_prop(m, boxes, "club_chair", corner, Kit.yaw_towards(corner, chess))
	Kit.place_prop(m, boxes, "floor_lamp", Vector3(x - 1.5, 0.0, Z_BACK - 0.35), 0.0)
	var shelf := Vector3(-X_END + 0.2, 0.0, 9.85)
	var facing := Kit.yaw_towards(shelf, shelf + Vector3.RIGHT)
	Kit.place_prop(m, boxes, "low_bookcase", shelf, facing)
	Kit.place_prop(m, boxes, "bankers_lamp", shelf + Vector3(0.02, 1.0, 0.25), facing, false)
	Kit.place_prop(m, boxes, "book_stack", shelf + Vector3(0.0, 1.0, -0.3), 0.4, false)
	prop_lights(m)
	return study(m, "Study_contrarian", "the Contrarian's study", ["contrarian"],
		[[chess + Vector3(0.85, 0.0, -0.75), chess], [board + Vector3(0.3, 0.0, -1.1), board + Vector3(0.0, 1.6, 0.0)]])

## The Toolmaker's study (data/council/toolmaker.md, Look and room): an early home computer on a plain desk, its chair;
## a snowboard against the back wall (Snowdevil, 2004); a shop counter with a cash drawer half open and a parcel tied
## with string (the merchant); a pegboard of hand tools, each outlined in chalk (tools made for others); on the desk a
## small battery-shaped gauge at half charge (the trust battery); a stool; a low bookcase of manuals with a banker's
## lamp; an oriental rug.
func toolmaker_study() -> Node3D:
	var m := InteriorMesh.new()
	var x: float = SLOTS["toolmaker"]
	oriental_rug(m, Vector3(x, 0.0, 10.85), Vector2(2.7, 3.7), ["rug_red", "navy", "rug_ivory", "rug_gold"])
	var desk := Vector3(x - 0.45, 0.0, Z_BACK - 0.7)
	put(m, "plain_desk", desk, 0.0)
	Kit.place_prop(m, boxes, "desk_chair", desk + Vector3(0.0, 0.0, -0.85), PI)
	put(m, "home_computer", desk + Vector3(0.0, 0.75, 0.05), 0.0, false)
	put(m, "trust_gauge", desk + Vector3(-0.55, 0.75, -0.1), 0.3, false)
	put(m, "snowboard", Vector3(x + 1.35, 0.0, Z_BACK - 0.2), 0.1, false)
	put(m, "tool_board", Vector3(x + 0.55, 0.0, Z_BACK - 0.07), 0.0, false)
	var counter := Vector3(x - SLOT_HALF + 0.48, 0.0, 10.3)
	put(m, "shop_counter", counter, PI / 2)
	var shelf := Vector3(x + SLOT_HALF - 0.25, 0.0, 10.4)
	var facing := Kit.yaw_towards(shelf, shelf + Vector3.LEFT)
	Kit.place_prop(m, boxes, "low_bookcase", shelf, facing)
	Kit.place_prop(m, boxes, "bankers_lamp", shelf + Vector3(-0.02, 1.0, -0.2), facing, false)
	Kit.place_prop(m, boxes, "shop_stool", Vector3(x + 0.55, 0.0, 9.45), 0.6)
	prop_lights(m)
	return study(m, "Study_toolmaker", "the Toolmaker's study", ["toolmaker"],
		[[desk + Vector3(0.0, 0.0, -1.45), desk], [counter + Vector3(0.9, 0.0, 0.0), counter]])

## The Athenian corner, Plato's and Aristotle's (Athens, the 4th century BC): a kline along the back wall with a low
## table pulled up to it as at a symposium, a capsa of scrolls, a krater and a kylix, an oil lamp on a stand, a wax
## tablet; Aristotle's table of specimens from the Lesbos years and the pigeonholes of scrolls; under them the club's
## rug.
func athenian_corner() -> Node3D:
	var m := InteriorMesh.new()
	var x: float = SLOTS["athens"]
	oriental_rug(m, Vector3(-4.02, 0.0, 10.85), Vector2(2.6, 3.7), ["rug_gold", "rug_red", "navy", "rug_red"])
	var kline := Vector3(x + 0.2, 0.0, Z_BACK - 0.78)
	put(m, "kline", kline, 0.0)
	var trapeza := kline + Vector3(-0.45, 0.0, -0.95)
	put(m, "trapeza", trapeza, 0.0)
	put(m, "kylix", trapeza + Vector3(0.1, 0.45, 0.05), 0.0, false)
	put(m, "wax_tablet", trapeza + Vector3(-0.15, 0.45, -0.08), 0.3, false)
	put(m, "capsa", kline + Vector3(-1.15, 0.0, -0.5), 0.0)
	put(m, "krater", Vector3(x - 1.45, 0.0, Z_BACK - 0.55), 0.0)
	Kit.place_prop(m, boxes, "council_tripod", Vector3(x + 1.05, 0.0, 10.6), 0.0)
	var specimens := Vector3(x - 0.95, 0.0, 9.35)
	put(m, "specimen_table", specimens, PI / 2)
	put(m, "scroll_nidi", Vector3(x - SLOT_HALF + 0.28, 0.0, 11.1), -PI / 2)
	put(m, "oil_lamp", specimens + Vector3(0.0, 0.78, 0.3), 0.0, false)
	Kit.place_prop(m, boxes, "amphora_small", Vector3(x + 1.05, 0.0, 8.85), 1.0)
	prop_lights(m)
	return study(m, "Study_athens", "the Athenian corner", ["plato", "aristotle"],
		[[trapeza + Vector3(0.0, 0.0, -1.1), kline], [specimens + Vector3(0.85, 0.0, 0.0), specimens],
		 [Vector3(x - 0.9, 0.0, 11.2), Vector3(x - SLOT_HALF, 1.2, 11.1)]])

## Grant's headquarters (City Point, 1864): a folding campaign desk with a camp chair behind it, a field chest with his
## humidor and the coffee pot on it (the ten thousand cigars sent to him after Fort Donelson), a map board on a stand
## with pins along the river, a tin lantern, a dispatch case, an open cigar box, the telegraph key; a canvas screen
## behind, the colour of a tent fly; a camp stool for a visitor; the club's rug under the camp.
func grant_headquarters() -> Node3D:
	var m := InteriorMesh.new()
	var x: float = SLOTS["grant"]
	oriental_rug(m, Vector3(4.05, 0.0, 10.85), Vector2(2.6, 3.7), ["rug_red", "rug_gold", "navy", "navy"])
	put(m, "camp_screen", Vector3(x + 0.22, 0.0, Z_BACK - 0.14), 0.0, false)
	var desk := Vector3(x + 0.22, 0.0, 11.4)
	put(m, "campaign_desk", desk, 0.0)
	put(m, "camp_chair", desk + Vector3(0.0, 0.0, 0.8), 0.0)
	var top := desk + Vector3(0.0, 0.75, 0.0)
	put(m, "tin_lantern", top + Vector3(0.45, 0.0, 0.15), 0.0, false)
	put(m, "dispatch_case", top + Vector3(-0.3, 0.0, 0.12), 0.2, false)
	put(m, "cigar_box", top + Vector3(0.1, 0.0, -0.18), -0.3, false)
	put(m, "telegraph_key", top + Vector3(-0.38, 0.0, -0.18), 0.2, false)
	Kit.place_prop(m, boxes, "paper_stack", top + Vector3(-0.05, 0.0, 0.12), 0.1, false)
	var chest := Vector3(5.08, 0.0, Z_BACK - 0.7)
	put(m, "field_chest", chest, 0.0)
	put(m, "humidor", chest + Vector3(-0.18, 0.5, 0.0), 0.1, false)
	put(m, "coffee_pot", chest + Vector3(0.28, 0.5, 0.05), 0.0, false)
	var board := Vector3(3.05, 0.0, 11.25)
	var looks := Vector3(4.0, 0.0, 10.0)
	put(m, "map_board", board, Kit.yaw_towards(board, looks))
	put(m, "camp_stool", desk + Vector3(0.78, 0.0, -1.0), 0.4)
	prop_lights(m)
	return study(m, "Study_grant", "Grant's headquarters", ["grant"],
		[[desk + Vector3(0.0, 0.0, -1.1), desk], [board + (looks - board).normalized() * 0.95, board + Vector3(0.0, 1.3, 0.0)]])

## The Deployer's study (data/council/deployer.md, Look and room): a folding camp table with a rugged field laptop,
## a paper map with pins and string and a worn paperback on it; a hard case on the floor; cross-country skis and poles
## in the corner by a waxing bench with its iron and glide wax; a honeybee frame in a glass case on the wall; a stool;
## an oriental rug.
func deployer_study() -> Node3D:
	var m := InteriorMesh.new()
	var x: float = SLOTS["deployer"]
	oriental_rug(m, Vector3(x, 0.0, 10.85), Vector2(2.7, 3.7), ["navy", "rug_gold", "rug_red", "rug_red"])
	var desk := Vector3(x - 0.5, 0.0, Z_BACK - 1.1)
	put(m, "camp_table", desk, 0.0)
	Kit.place_prop(m, boxes, "shop_stool", desk + Vector3(0.0, 0.0, -0.8), PI)
	put(m, "hard_case", desk + Vector3(-1.0, 0.0, 0.3), 0.3)
	put(m, "bee_frame", Vector3(x - 0.5, 0.0, Z_BACK - 0.07), 0.0, false)
	put(m, "wax_bench", Vector3(x + 1.0, 0.0, 10.3), PI / 2)
	put(m, "skis", Vector3(x + 1.45, 0.0, Z_BACK - 0.3), 0.0, false)
	Kit.place_prop(m, boxes, "archive_boxes", Vector3(x + 1.1, 0.0, Z_BACK - 0.5), 0.0)
	Kit.place_prop(m, boxes, "desk_lamp", desk + Vector3(0.0, 0.75, 0.25), 0.0, false)
	prop_lights(m)
	return study(m, "Study_deployer", "the Deployer's study", ["deployer"],
		[[desk + Vector3(0.0, 0.0, -1.4), desk], [Vector3(x + 0.35, 0.0, 9.7), Vector3(x + 1.0, 0.9, 10.3)]])

## Rockefeller's office (Cleveland and 26 Broadway, the 1870s and 80s), the gallery's east end: an oak roll-top desk
## with Ledger A open on it under a kerosene lamp, a wooden swivel chair, the stock ticker under its dome, an iron safe,
## a barrister bookcase on the panelled west wall with Tarbell's History of the Standard Oil Company on its shelf, a
## sample barrel and a kerosene can on top of it; at his elbow a small table with a carafe of water and his Bible (he
## neither drank nor smoked, and read his Bible every day: Chernow, Titan); an oriental rug.
func rockefeller_office() -> Node3D:
	var m := InteriorMesh.new()
	var x: float = SLOTS["rockefeller"]
	oriental_rug(m, Vector3(x + 0.05, 0.0, 10.75), Vector2(2.9, 3.9), ["rug_red", "navy", "rug_gold", "navy"])
	var desk := Vector3(x, 0.0, Z_BACK - 0.6)
	put(m, "rolltop_desk", desk, 0.0)
	put(m, "swivel_chair", desk + Vector3(0.0, 0.0, -0.95), PI)
	put(m, "ledger", desk + Vector3(-0.05, 0.78, -0.12), 0.0, false)
	var ledger := Kit.engraving(self, "LEDGER A", desk + Vector3(-0.05, 0.83, -0.02), PI, 0.0012, Color(0.2, 0.12, 0.08))
	ledger.name = "LedgerWords"
	ledger.rotation.x = -PI / 2
	put(m, "kerosene_lamp", desk + Vector3(0.45, 0.78, 0.05), 0.0, false)
	put(m, "stock_ticker", Vector3(x + 1.3, 0.0, Z_BACK - 0.5), 0.0)
	put(m, "iron_safe", Vector3(x - 1.35, 0.0, Z_BACK - 0.55), 0.0)
	var shelf := Vector3(9.41 + 0.2, 0.0, 10.2)
	put(m, "barrister_bookcase", shelf, Kit.yaw_towards(shelf, shelf + Vector3.RIGHT))
	put(m, "sample_barrel", shelf + Vector3(0.0, 1.5, -0.3), 0.0, false)
	put(m, "kerosene_can", shelf + Vector3(0.0, 1.5, 0.3), 0.0, false)
	var tarbell := Kit.engraving(self, "TARBELL · THE HISTORY OF THE STANDARD OIL COMPANY", shelf + Vector3(0.22, 1.1, 0.0), PI / 2, 0.0008, Color(0.85, 0.78, 0.6))
	tarbell.name = "TarbellSpine"
	tarbell.rotation.z = PI / 2
	Kit.place_prop(m, boxes, "paper_stack", desk + Vector3(-0.5, 0.78, 0.1), 0.2, false)
	var side := Vector3(x + 1.25, 0.0, 11.55)
	Kit.place_prop(m, boxes, "side_table", side, 0.0)
	var on_side := side + Vector3(0.0, prop_top("side_table", 0.55), 0.0)
	put(m, "carafe", on_side + Vector3(-0.08, 0.0, -0.06), 0.0, false)
	put(m, "bible", on_side + Vector3(0.1, 0.0, 0.08), 0.5, false)
	prop_lights(m)
	return study(m, "Study_rockefeller", "Rockefeller's office", ["rockefeller"],
		[[desk + Vector3(0.0, 0.0, -1.6), desk], [shelf + Vector3(0.9, 0.0, 0.0), shelf + Vector3(0.0, 1.2, 0.0)]])

## A Blender prop's top (its file's bounds), or `fallback` while it has none.
func prop_top(prop: String, fallback: float) -> float:
	var top := -INF
	for entry: Array in Props.parts(prop)["meshes"]:
		top = maxf(top, ((entry[1] as Transform3D) * (entry[0] as Mesh).get_aabb()).end.y)
	return top if top > -INF else fallback

## The hearth's room on the door's axis: a sofa with its back to the walk, a pair of deep leather club chairs either
## side of the fire turned to each other, a low table between them on an oriental rug, a floor lamp; against the drum's
## back across the walk, the club's drinks cabinet. Where two members sit together.
func hearth_lounge() -> Node3D:
	var m := InteriorMesh.new()
	oriental_rug(m, Vector3(0.0, 0.0, 10.4), Vector2(3.6, 2.7), ["rug_red", "navy", "rug_gold", "navy"])
	Kit.place_prop(m, boxes, "sofa_dark", Vector3(0.0, 0.0, 8.85), PI)
	Kit.place_prop(m, boxes, "coffee_table", LOUNGE, 0.0)
	for side in [-1.0, 1.0]:
		var at := Vector3(side * 1.72, 0.0, 11.65)
		Kit.place_prop(m, boxes, "club_chair", at, Kit.yaw_towards(at, Vector3(-side * 0.4, 0.0, 11.3)))
	Kit.place_prop(m, boxes, "floor_lamp", Vector3(-2.0, 0.0, 12.85), 0.0)
	Kit.place_prop(m, boxes, "book_stack", LOUNGE + Vector3(0.25, 0.42, -0.1), 0.5, false)
	Kit.place_prop(m, boxes, "bar_cabinet", Vector3(0.0, 0.0, 6.02), PI)
	prop_lights(m)
	return place(m, "Lounge", "Hearth", LOUNGE, "the hearth", "council_lounge", [[Vector3(0.0, 0.0, 11.9), Vector3(0.0, 0.8, Z_BACK)]])

## A fire in the hearth: birch logs on the firebox floor, embers, flames, and a warm light that breathes with them
## (as the lodge's, scripts/nordic/interiors/lodge.gd).
func fire() -> void:
	var at := Kit.marker(self, shell_root, "Marker_Fire", Transform3D(Basis.IDENTITY, FIRE)).origin
	var m := InteriorMesh.new()
	for k in 3:
		var log_at := at + Vector3(-0.32 + k * 0.05, 0.06 + (0.08 if k == 1 else 0.0), -0.08 + k * 0.08)
		var lie := Basis(Vector3.FORWARD, PI / 2).rotated(Vector3.UP, -0.25 + k * 0.25)
		m.cylinder("oak_pale", Vector3(0, -0.32, 0), 0.055, 0.64, 9, Transform3D(lie, log_at + Vector3(0.3, 0, 0)))
	m.box("ember", at + Vector3(-0.4, 0.0, -0.18), at + Vector3(0.4, 0.03, 0.18))
	commit(m, "HearthFire", true, {"ember": Kit.emissive(Color(1.0, 0.35, 0.08), 1.6, Color(0.1, 0.03, 0.01))})
	var flames := InteriorMesh.new()
	var rng := RandomNumberGenerator.new()
	rng.seed = 5
	for k in 7:
		var middle := 1.0 - absf(float(k) - 3.0) / 3.5
		var w := rng.randf_range(0.2, 0.4)
		var h := rng.randf_range(0.3, 0.45) + 0.25 * middle
		var turn := Basis(Vector3.UP, rng.randf_range(-1.2, 1.2))
		var base := at + Vector3(-0.27 + 0.09 * k + rng.randf_range(-0.04, 0.04), 0.04, rng.randf_range(-0.08, 0.08))
		flames.face("flame%d" % (k % 5), Vector3(-w * 0.5, 0, 0), Vector3(w, 0, 0), Vector3(0, h, 0), Transform3D(turn, base), Color.WHITE, true)
	var materials := {}
	for k in 5:
		var flame := ShaderMaterial.new()
		flame.shader = FIRE_SHADER
		flame.set_shader_parameter("seed", float(k) * 1.37 + 0.5)
		materials["flame%d" % k] = flame
	flames.commit(self, "Flames", false, materials)
	fire_light = Kit.lamp(self, "FireLight", at + Vector3(0, 0.35, -0.45), FIRE_ENERGY, 6.0, true, Color(1.0, 0.6, 0.32))
	fire_glow = Fire.glow(self, at, 1.4, 2.4, 0.45)

# ---- the light ------------------------------------------------------------------------------------------------------

## A room light at each of the shell's Lamp_ markers: the ring lamp's over the table, a bronze pendant over the reading
## table, the alcove's and each study's table (on long rods from the ceiling), a downlight over the exedra; the tripod's
## flame and the stoa's lantern each a small warm light of its own.
func lamps(m: RefCounted) -> void:
	var points := Kit.lamp_points(self, shell_root, LAMPS)
	if points.size() < 4:
		return
	Kit.lamp(self, "RoomLight_1", Vector3(0.0, LAMP_Y - 0.1, 0.0), 1.2, 6.5, false)
	for index in points.size():
		if index == 0:
			continue
		var at: Vector3 = points[index]
		if index == 3:
			var over := Vector3(at.x, CEILING - 0.03, at.z)
			m.ring("light", over, 0.07, 0.0, 16, Transform3D.IDENTITY, Vector3.DOWN)
			Kit.downlight(self, "RoomLight_%d" % (index + 1), over, 0.6, 5.0, 55.0)
			continue
		m.box("steel", Vector3(at.x - 0.004, at.y + 0.1, at.z - 0.004), Vector3(at.x + 0.004, CEILING, at.z + 0.004))
		m.cylinder("bronze", at, 0.2 if index < 4 else 0.16, 0.16, 24, Transform3D.IDENTITY, false, false, 0.04)
		m.ring("light", at + Vector3(0, 0.015, 0), 0.18 if index < 4 else 0.14, 0.0, 20, Transform3D.IDENTITY, Vector3.DOWN)
		Kit.pendant(self, "RoomLight_%d" % (index + 1), at - Vector3(0, 0.05, 0), 1.1 if index < 4 else 0.85, 5.0 if index < 4 else 4.2, false)
	Kit.lamp(self, "TripodLight", EXEDRA + Vector3(0.0, 1.6, 0.0), 0.45, 3.2, false, Color(1.0, 0.62, 0.32))
	Kit.lamp(self, "StoaLantern", STOA_BENCH + Vector3(0.05, 0.35, 1.15), 0.25, 2.5, false, Color(1.0, 0.7, 0.42))

## Daylight from the oculus on the table and from the clerestory round the chamber, the sky through the wings' glass,
## the west window's slot of light on Nietzsche's desk, the stoa's downlights for the evening, the building's own lights
## as the rooms' fill, and the room's reflections.
func light() -> void:
	# Straight down: the oculus's shaft on the table, the clerestory's wide fall round it (the sky's light: "sky").
	for entry in [["Oculus", LANTERN_CEILING + 0.3, 1.0, 14.0], ["Clerestory", LANTERN_CEILING - 0.3, 0.3, 75.0]]:
		var sky := Kit.downlight(self, entry[0], Vector3(0.0, entry[1], 0.0), entry[2], 9.5, entry[3], false, Kit.SKY)
		sky.light_specular = 0.25
		sky.light_indirect_energy = 1.0
		Kit.room_light(sky, "sky")
	Kit.window_fill(self, "WindowFill_west", Vector3(-8.5, 3.2, -6.4), Vector3(-9.5, 0.0, 0.0), 0.35, 9.0, 70.0)
	Kit.window_fill(self, "WindowFill_east", Vector3(9.5, 3.2, -6.4), Vector3(9.5, 0.0, 0.0), 0.35, 9.0, 70.0)
	Kit.window_fill(self, "WindowFill_end", Vector3(13.6, 3.0, 0.0), Vector3(8.0, 0.0, 0.0), 0.3, 9.0, 70.0)
	Kit.window_fill(self, "WindowFill_end_back", Vector3(13.6, 3.0, 9.0), Vector3(8.0, 0.0, 9.5), 0.3, 9.0, 70.0)
	Kit.window_fill(self, "WindowFill_desk", Vector3(-X_END - 0.3, 2.6, 3.8), Vector3(-10.5, 0.4, 3.8), 0.3, 4.5, 50.0)
	# The bust lit in its niche, a narrow warm light from its head.
	Kit.downlight(self, "NicheLight", polar(R_IN + 0.12, 180.0, 2.55), 0.9, 2.2, 40.0, false, Kit.WARM)
	for x in [-6.0, 0.0, 6.0]:
		Kit.downlight(self, "StoaLight_%d" % (int(x) + 6), Vector3(x, CEILING - 0.02, -7.6), 0.55, 6.0, 70.0)
	Kit.building_lights(self, 0.45, Kit.NEUTRAL)
	Kit.reflections(self, AABB(Vector3(-X_END, 0.0, Z_FRONT), Vector3(2.0 * X_END, LANTERN_CEILING, Z_BACK - Z_FRONT)), Vector3(0.0, 1.6, 0.0))
	# One bounce from the floor, under the lantern: the probe's box spans the wings and the gallery too, which gave
	# several, and the chamber, where they overlapped, is where the frame time goes (each pixel there already sums a
	# dozen lights).
	for light in get_children():
		if light is SpotLight3D and String(light.name).begins_with("Bounce_") and (absf(light.position.x) > 1.0 or light.position.z > 3.0):
			light.free()

# ---- what the council's staging reads -----------------------------------------------------------------------------

## The table's seats into "council_seats" (the owner's marked, and in "council_owner_seat"), once the world's seating
## has made them from the table's furniture. Seats it hasn't made yet (a preview without seating) are left alone.
func declare_seats() -> void:
	if table == null or not is_instance_valid(table):
		return
	for seat in table.get_children():
		if not seat.has_method("is_free") or not str(seat.get("furniture")).begins_with("council_chair"):
			continue
		if not seat.is_in_group("council_seats"):
			seat.add_to_group("council_seats")
		if str(seat.get("furniture")) == "council_chair_owner":
			seat.set_meta("council_owner", true)
			seat.set_meta("owner", true)
			if not seat.is_in_group("council_owner_seat"):
				seat.add_to_group("council_owner_seat")
