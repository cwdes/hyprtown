extends RefCounted
## Bake-time: where the Nordic world's trees, ground cover and loose rocks grow (docs/reference/nordic/round2/02, 03,
## 04, 06): dense, natural Scots pine and Norway spruce forest on the islands, in stands of mixed ages with gaps and
## dead snags, low wind-bent pines on the exposed shores and skerries, spruce in the sheltered hollows, the forest on
## the cliff's top and trees clinging to its ledges; under them fallen needles, heather, crowberry, ferns, moss, grass
## and small stones, and lichen crusts on the bare rock tops, varied by soil, slope and exposure; rounded granite
## boulders along every shore.
##
## The trees and plants are Blender's (tools/blender/flora/, assets/nordic/flora/: three levels of detail each) and are
## drawn at runtime by scripts/nordic/forest.gd as MultiMeshes, which a headless bake cannot save (DECISIONS 28): this
## module saves only where each one stands, as metadata on `Flora` (`instances`: variant name -> PackedFloat32Array,
## INSTANCE_FLOATS per instance: the transform's three rows, then the shader's custom data). The bake keeps what must
## collide: a trunk collider for each tree anyone can reach (`Flora/Trunks`), and the boulders (merged per cell, the
## rock shader) with theirs.
##
## Nothing grows on a building's or deck's footprint, a plot (each stays a clearing: a little grass at most), a
## boardwalk's or path's way, the stair, the landing or the ledge, below the splash line, on rock too steep to hold a
## root, or in the arrival view's line out to sea.
const Layout = preload("res://scripts/nordic/layout.gd")
const Terrain = preload("res://scripts/nordic/terrain.gd")
const Rocks = preload("res://scripts/nordic/rocks.gd")
const Materials = preload("res://scripts/nordic/materials.gd")
const Kit = preload("res://scripts/geometry.gd")
const HallPlinth = preload("res://scripts/nordic/hall_plinth.gd")
## How far off the Mason's hall's stepped plinth the heath keeps (a plant's spread): nothing lies on its courses.
const PLINTH_ROOM := 0.35

## The variants (assets/nordic/flora/<name>.glb): `height` is what the model is drawn at (read from the model when
## it is there), `crown` the crown's radius and `trunk` the trunk's radius at that height, `spacing` how close another
## tree may stand (a share of the two crowns), `lean` the most a tree leans, in degrees.
const TREES := {
	"pine_old_a": {"height": 17.5, "crown": 3.4, "trunk": 0.26},
	"pine_old_b": {"height": 17.5, "crown": 3.4, "trunk": 0.26},
	"pine_young": {"height": 7.0, "crown": 1.9, "trunk": 0.13},
	"pine_bent": {"height": 5.0, "crown": 2.4, "trunk": 0.15},
	"spruce_tall_a": {"height": 20.0, "crown": 2.9, "trunk": 0.28},
	"spruce_tall_b": {"height": 20.0, "crown": 2.9, "trunk": 0.28},
	"spruce_mid": {"height": 10.5, "crown": 2.1, "trunk": 0.17},
	"spruce_small": {"height": 3.2, "crown": 1.0, "trunk": 0.07},
	"snag": {"height": 10.5, "crown": 0.9, "trunk": 0.18},
	"pine_broad": {"height": 12.0, "crown": 4.4, "trunk": 0.24},
	"pine_mound": {"height": 2.6, "crown": 1.9, "trunk": 0.08},
	"birch_a": {"height": 11.0, "crown": 2.0, "trunk": 0.14},
	"birch_b": {"height": 8.0, "crown": 2.1, "trunk": 0.11},
}
const PLANTS := {
	"heather": {"height": 0.4, "spread": 0.8},
	"crowberry": {"height": 0.11, "spread": 1.0},
	"fern": {"height": 0.6, "spread": 0.9},
	# The dwarf shrubs of a boreal pine forest's floor: bilberry, lingonberry (DECISIONS 109).
	"bilberry": {"height": 0.3, "spread": 0.5},
	"lingonberry": {"height": 0.12, "spread": 0.7},
	# Reindeer-lichen cushions on the thin soil of the bare rock tops: the ground's palest accent.
	"reindeer": {"height": 0.08, "spread": 0.5},
	# The grasses (the grass-depth round): a tussock with some culms in seed, wavy hair-grass (the pine forest's and the
	# heath's), a sedge on the moist shore and in the crevices.
	"grass": {"height": 0.42, "spread": 0.6},
	"hairgrass": {"height": 0.3, "spread": 0.45},
	"sedge": {"height": 0.34, "spread": 0.6},
	# The clearings' and paths' herbs: fireweed gone to fluff, yarrow's faded heads.
	"fireweed": {"height": 1.1, "spread": 0.8},
	"yarrow": {"height": 0.4, "spread": 0.35},
	# Dwarf birch: a low bush turned red and orange among the heath where it is moister.
	"dwarfbirch": {"height": 0.5, "spread": 0.8},
	"moss": {"height": 0.12, "spread": 0.6},
	"juniper": {"height": 1.6, "spread": 1.4},
	"stones": {"height": 0.16, "spread": 0.6},
	# Lying flat on the ground: fallen needles and cones under the trees, lichen crusts on the bare rock tops.
	"litter": {"height": 0.05, "spread": 1.4, "flat": true},
	"lichen": {"height": 0.03, "spread": 0.8, "flat": true},
}
## Ground cover the ground now paints itself (terrain.gd and nordic_rock.gdshader: fallen needles under the crowns, moss
## in the crevices and on the forest floor), so it is not placed: its cards laid patches of their own colour on the
## ground's (orange discs of needles, flat green cushions) that never matched it (DECISIONS 82).
const PAINTED := ["litter", "moss"]
## Floats per instance in the saved placements (a MultiMesh's own layout with custom data: the transform's three
## rows, then custom: x colour variation, y the level-of-detail dither, z the thinning threshold, w dryness).
const INSTANCE_FLOATS := 16

## How the stands are laid out: a candidate every TREE_STEP metres (jittered), kept where the forest's density says
## and where no other tree stands too near.
const TREE_STEP := 1.7
const PLANT_STEP := 0.5
## The open heath grows in cushions (LOOK_PLAYBOOK action 12; 03, 06: heather and crowberry in a continuous carpet over
## the rock, not single plants on bare ground): a noise of about CUSHION metres says where they are; inside one the
## heath stands densely enough that its plants overlap (another heather or crowberry between the grid's, from a random
## sequence of its own, so every other plant and boulder keeps its place), between them the rock shows.
const CUSHION := 2.6
## The islands' extent (x, z) and the cliff's.
const ISLANDS_AREA := Rect2(-96.0, -72.0, 160.0, 136.0)
const CELL := 24.0

# ---- where things may grow --------------------------------------------------------------------------------------

## Round each building (its own frame, x and z): its footprint, its decks and terraces, and a few metres more.
const KEEP_CLEAR := {
	"lodge": Rect2(-15.0, -17.5, 35.0, 31.0),
	# Its front kept open to the water (04: rock and low heath between the glass and the boardwalk, no trees).
	"builders_hall": Rect2(-18.5, -16.0, 37.0, 26.5),
	"correspondent_post": Rect2(-9.0, -10.0, 16.0, 17.0),
	"genesis_cliff_house": Rect2(-7.0, -6.0, 14.0, 12.0),
	# The Project Lab on the north plot, its deck and a little room round both.
	"lab": Rect2(-8.0, -7.0, 17.5, 13.5),
	# The Workshop on the south-west plot, its deck and room round it: no branch reaches its north
	# lights, and the path's last leg stays open, so the gable is seen straight on from where the path turns to it.
	"claude_code": Rect2(-6.0, -8.0, 12.0, 16.0),
	# The council hall on its islet (DECISIONS 191): its stoa's view up the boardwalk kept open, pines behind it, far
	# enough that no branch reaches through its back wall or its lantern.
	# (The heath comes 4.5 m inside these rectangles: the hall's walls stand 13.35 m out, so this reaches 20.)
	"council_hall": Rect2(-20.0, -16.0, 40.0, 38.0),
}

## The owner's home wing (DECISIONS 103; the lodge's frame: tools/blender/nordic_lodge.py's WING_*, its roof's cantilever
## included): no tree's crown comes within reach of its glass (2026-10-08: a pine's branches crossed the office's panes
## and showed in the seated view to the screen), whatever the keep-clear areas allow a tree at a building's edge.
const WING := Rect2(1.2, 0.3, 9.3, 11.7)

## Whether a tree of crown radius `crown` at (x, z) stands so near the home wing's glass that a branch could reach it
## (the crown's radius scaled up for its longest limbs, and a few metres more).
static func near_wing(x: float, z: float, crown: float) -> bool:
	var spec: Dictionary = Layout.BUILDINGS["lodge"]
	var at: Vector3 = spec["at"]
	var local := Vector2(Vector2(x, z) - Vector2(at.x, at.z)).rotated(-deg_to_rad(float(spec["facing"])))
	var dx := maxf(maxf(WING.position.x - local.x, local.x - WING.end.x), 0.0)
	var dz := maxf(maxf(WING.position.y - local.y, local.y - WING.end.y), 0.0)
	return Vector2(dx, dz).length() < crown * 1.4 + 3.5

## Half a way's width (a boardwalk's, a footpath's): the ways' clearances below are this and so much more.
const HALF_WAY := Layout.DECK_WIDTH * 0.5

## True where nothing may grow: footprints, decks, plots, ways, the stair, the arrival view's line out to sea.
## `margin` widens (or, negative, narrows) every keep-clear area; `way` is how far from a boardwalk's or footpath's
## middle nothing grows; `plots` and `view` keep the plots and the arrival's view clear too.
static func blocked(x: float, z: float, margin: float = 0.0, way: float = HALF_WAY + 1.8, plots: bool = true, view: bool = true) -> bool:
	var p := Vector2(x, z)
	for label: String in KEEP_CLEAR:
		var spec: Dictionary = Layout.BUILDINGS[label]
		var at: Vector3 = spec["at"]
		# The building's own frame: its basis turns by -facing about Y, which on the ground is a turn of +facing.
		var local := Vector2(p - Vector2(at.x, at.z)).rotated(-deg_to_rad(float(spec["facing"])))
		if (KEEP_CLEAR[label] as Rect2).grow(margin).has_point(local):
			return true
	for rect: Rect2 in [Layout.LANDING, Layout.LEDGE, Layout.stair_area(), (Layout.DRAFT["pad"] as Rect2).grow(1.0)]:
		if rect.grow(maxf(2.0 + margin, 0.0)).has_point(p):
			return true
	if plots and in_plot(p, 2.5 + margin):
		return true
	for route: Array in Layout.BOARDWALKS.values():
		for index in route.size() - 1:
			var a := Vector2(route[index].x, route[index].z)
			var b := Vector2(route[index + 1].x, route[index + 1].z)
			var t := clampf((p - a).dot(b - a) / (b - a).length_squared(), 0.0, 1.0)
			if p.distance_to(a.lerp(b, t)) < way + maxf(margin, 0.0):
				return true
	# The ways stay clear whatever the margin (a boulder may sit nearer a building's corner than a tree, never on a way).
	for route: Array in Layout.PATHS.values():
		if Terrain.path_distance(route, x, z) < way - 0.6 + maxf(margin, 0.0):
			return true
	if not view:
		return false
	# The arrival's view east over the water stays open (to trees: plants are below it), as far as the skerries beyond
	# it, whose trees stay (03: the post's islet wooded across the water).
	var arrival: Vector2 = Layout.PLACES[0]["arrival"]
	var look: Vector3 = Layout.PLACES[0]["look"]
	var ahead := Vector2(look.x, look.z) - arrival
	var to := p - arrival
	if to.length() < 44.0 and to.dot(ahead.normalized()) > 0.0 and absf(to.normalized().angle_to(ahead.normalized())) < 0.22:
		return true
	# And near the deck its right side stays open (03: the trees frame the view on the left).
	var right := Vector2(-ahead.normalized().y, ahead.normalized().x)
	if to.length() < 22.0 and to.dot(right) > 0.0 and to.dot(ahead) > -4.0:
		return true
	return false

## Whether `p` is on a future plot, or within `margin` metres of one.
static func in_plot(p: Vector2, margin: float = 0.0) -> bool:
	for plot: Dictionary in Layout.PLOTS:
		var local := (p - (plot["centre"] as Vector2)).rotated(-deg_to_rad(plot["turn"]))
		var size: Vector2 = plot["size"]
		if absf(local.x) < size.x * 0.5 + margin and absf(local.y) < size.y * 0.5 + margin:
			return true
	return false

## The terrain's masks at (x, z) (terrain.gd: r crevices, g soil, b clearings and paths, a the cliff).
static func masks_at(x: float, z: float) -> Color:
	var f := Terrain.field()
	return f.masks[f.index(roundi((x - Terrain.AREA.position.x) / Terrain.STEP), roundi((z - Terrain.AREA.position.y) / Terrain.STEP))]

## How exposed (x, z) is to the open water, 0 to 1: the share of eight directions in which the sea is within `reach`
## metres, weighted toward the nearer.
static func exposure(x: float, z: float, reach: float = 9.0) -> float:
	var open := 0.0
	for k in 8:
		var direction := Vector2.from_angle(TAU * k / 8.0)
		for step: float in [0.45, 1.0]:
			var p := Vector2(x, z) + direction * reach * step
			if Terrain.height_at(p.x, p.y) < 0.3:
				open += 1.0 if step < 0.5 else 0.6
				break
	return clampf(open / 8.0, 0.0, 1.0)

# ---- the model heights ------------------------------------------------------------------------------------------

static var _heights := {}

## The height a variant's model is drawn at: its LOD0's top, or the table's when the model is missing.
static func model_height(variant: String) -> float:
	if _heights.has(variant):
		return _heights[variant]
	var nominal: float = (TREES.get(variant, PLANTS.get(variant, {"height": 1.0})) as Dictionary)["height"]
	var height := nominal
	var path := "res://assets/nordic/flora/%s.glb" % variant
	if ResourceLoader.exists(path):
		var scene := (load(path) as PackedScene).instantiate()
		var lod := scene.find_child("LOD0", true, false) as MeshInstance3D
		if lod and lod.mesh:
			height = lod.mesh.get_aabb().end.y
		scene.free()
	_heights[variant] = height
	return height

# ---- building ---------------------------------------------------------------------------------------------------

static func build(world: Node3D) -> void:
	var root := Node3D.new()
	root.name = "Flora"
	world.add_child(root)
	var trunks := Node3D.new()
	trunks.name = "Trunks"
	root.add_child(trunks)
	var placed := {}   # variant -> PackedFloat32Array
	var counts := {"island": 0, "ledge": 0, "top": 0, "plants": 0}
	var trees := _Stand.new()
	_island_trees(trees)
	counts["island"] = trees.items.size()
	for item: Array in trees.items:
		var spec: Dictionary = TREES[item[0]]
		var xform: Transform3D = item[1]
		_trunk(trunks, xform.origin, float(spec["trunk"]) * xform.basis.get_scale().y * maxf(model_height(item[0]) / float(spec["height"]), 0.5))
	var cliff := _Stand.new()
	_cliff_trees(cliff, counts)
	for stand: _Stand in [trees, cliff]:
		for item: Array in stand.items:
			_add(placed, item[0], item[1], item[2])
	var plants: Array = []
	var rocks: Array = []
	_ground(plants, rocks, trees)
	counts["plants"] = plants.size()
	for item: Array in plants:
		_add(placed, item[0], item[1], item[2])
	placed = _pack(placed)
	root.set_meta("instances", placed)
	root.set_meta("cell", CELL)
	_merge_boulders(root, rocks)
	_boulder_colliders(root, rocks)
	var by_variant := PackedStringArray()
	for variant: String in placed:
		by_variant.append("%s %d" % [variant, (placed[variant] as PackedFloat32Array).size() / INSTANCE_FLOATS])
	print("Nordic flora: %d trees on the islands, %d on the cliff's ledges, %d on its top, %d plants, %d boulders (%s)." % [
		counts["island"], counts["ledge"], counts["top"], counts["plants"], rocks.size(), ", ".join(by_variant)])

## Trees placed so far, with a grid to find near neighbours quickly.
class _Stand:
	extends RefCounted
	var items: Array = []   # [variant, Transform3D, custom Color]
	var grid := {}          # Vector2i -> [[Vector2 position, crown radius], ...]
	const GRID := 4.0

	## Whether a tree of crown radius `crown` at `p` stands clear of the others (crowns may overlap a share).
	func fits(p: Vector2, crown: float, share: float) -> bool:
		var key := Vector2i(floori(p.x / GRID), floori(p.y / GRID))
		for dj in range(-2, 3):
			for di in range(-2, 3):
				for other: Array in grid.get(key + Vector2i(di, dj), []):
					if p.distance_to(other[0]) < (crown + float(other[1])) * share:
						return false
		return true

	func add(variant: String, xform: Transform3D, custom: Color, crown: float) -> void:
		items.append([variant, xform, custom])
		var p := Vector2(xform.origin.x, xform.origin.z)
		var key := Vector2i(floori(p.x / GRID), floori(p.y / GRID))
		if not grid.has(key):
			grid[key] = []
		grid[key].append([p, crown])

	## How crowded (0..1) the ground round `p` is within `radius` metres: for the forest floor's plants.
	func cover(p: Vector2, radius: float) -> float:
		var key := Vector2i(floori(p.x / GRID), floori(p.y / GRID))
		var total := 0.0
		var reach := ceili(radius / GRID)
		for dj in range(-reach, reach + 1):
			for di in range(-reach, reach + 1):
				for other: Array in grid.get(key + Vector2i(di, dj), []):
					var d := p.distance_to(other[0])
					if d < radius + float(other[1]):
						total += 1.0 - clampf(d / (radius + float(other[1])), 0.0, 1.0)
		return clampf(total, 0.0, 1.0)

## Trees that compose a judging view as its reference does, each in its building's own frame (x, z): Builder's hall
## with birches at its ends and spruce behind it (04, its island's kind), the Mailman's post with a pine behind it (06),
## the lodge deck's view past a broad pine (03). Each is placed first, where it stands on land clear of the ways and
## decks, and the forest grows round it.
const ANCHORS := [
	["builders_hall", Vector2(-17.5, -5.0), "birch_a", 0.95],
	["builders_hall", Vector2(17.0, -1.0), "birch_a", 0.9],
	["builders_hall", Vector2(-9.0, 10.0), "spruce_tall_b", 0.7],
	["builders_hall", Vector2(5.0, 12.0), "spruce_mid", 0.9],
	["builders_hall", Vector2(15.0, 9.5), "spruce_tall_a", 0.6],
	["correspondent_post", Vector2(-3.0, 6.5), "pine_old_a", 0.7],
	["correspondent_post", Vector2(5.5, 5.0), "pine_bent", 1.0],
	# The broad pine the lodge deck's view looks past (03: a crooked umbrella of a pine framing the skerries).
	["lodge", Vector2(-7.4, -19.9), "pine_broad", 0.95],
]

static func _anchors(stand: _Stand, random: RandomNumberGenerator) -> void:
	for anchor: Array in ANCHORS:
		var local: Vector2 = anchor[1]
		var at := Layout.model_point(anchor[0], Vector3(local.x, 0.0, local.y))
		var h := Terrain.height_at(at.x, at.z)
		if h < 1.0 or blocked(at.x, at.z, -3.0, HALF_WAY + 1.2, true, false):
			continue
		var variant: String = anchor[2]
		var spec: Dictionary = TREES[variant]
		var size: float = anchor[3]
		var yaw := deg_to_rad(45.0) if variant == "pine_bent" else random.randf() * TAU
		stand.add(variant, _placed(at.x, at.z, h - 0.12, yaw, size * float(spec["height"]) / model_height(variant), random, 3.0),
			Color(random.randf(), random.randf(), 0.0, 0.2), float(spec["crown"]) * size)

## One dominant species per island (art direction action 9: "the memory of a place"): what grows on each island's
## stands (`kind`, below) and how dense they are (a share of the groves' density). The lodge's island is Scots pine and
## heath, the hall's birch and spruce in the falls' spray, the post's skerry bare granite and crowberry with a few
## wind-bent pines, the draft islet and the read-only islet bare; each skerry beyond has its own (a dark spruce island
## among the pine ones), so the archipelago reads island by island.
const ISLAND_FOREST := {
	"main": {"kind": "pine", "density": 0.72}, "hall": {"kind": "birch", "density": 0.95},
	"post": {"kind": "bent", "density": 0.32}, "junction": {"kind": "bent", "density": 0.3},
	"stepping": {"kind": "bent", "density": 0.25}, "draft": {"kind": "", "density": 0.0},
	"readonly": {"kind": "", "density": 0.0}, "rocks": {"kind": "", "density": 0.0},
	"north": {"kind": "spruce", "density": 0.9}, "southwest": {"kind": "spruce", "density": 0.85},
	"south": {"kind": "pine", "density": 0.75}, "far_northeast": {"kind": "pine", "density": 0.75},
	"northwest": {"kind": "pine", "density": 0.5}, "southeast": {"kind": "bent", "density": 0.55},
	"far_east": {"kind": "bent", "density": 0.4},
}
## Each kind's trees: the canopy (first pass), the young filling its gaps (second) and the stand's edge
## (_stand_edges), as [variant, cumulative share]; and what grows where it is exposed to the open water.
const KINDS := {
	"pine": {"canopy": [["pine_old_a", 0.3], ["pine_old_b", 0.55], ["pine_broad", 0.9], ["snag", 0.96], ["spruce_tall_b", 1.0]],
		"young": [["pine_young", 0.55], ["pine_mound", 0.85], ["pine_bent", 0.95], ["spruce_small", 1.0]],
		"edge": [["pine_mound", 0.45], ["pine_young", 0.85], ["pine_broad", 1.0]],
		"exposed": [["pine_bent", 0.75], ["pine_mound", 0.92], ["snag", 1.0]]},
	"spruce": {"canopy": [["spruce_tall_a", 0.45], ["spruce_tall_b", 0.85], ["spruce_mid", 0.96], ["snag", 1.0]],
		"young": [["spruce_mid", 0.5], ["spruce_small", 1.0]],
		"edge": [["spruce_small", 0.5], ["spruce_mid", 1.0]],
		"exposed": [["spruce_small", 0.6], ["pine_bent", 1.0]]},
	"birch": {"canopy": [["birch_a", 0.5], ["birch_b", 0.72], ["spruce_tall_b", 0.92], ["spruce_mid", 0.97], ["snag", 1.0]],
		"young": [["birch_b", 0.55], ["spruce_small", 0.8], ["spruce_mid", 1.0]],
		"edge": [["birch_b", 0.6], ["spruce_small", 1.0]],
		"exposed": [["birch_b", 0.6], ["spruce_small", 1.0]]},
	"bent": {"canopy": [["pine_bent", 0.8], ["pine_mound", 0.95], ["snag", 1.0]],
		"young": [["pine_bent", 0.6], ["pine_mound", 1.0]],
		"edge": [["pine_mound", 1.0]],
		"exposed": [["pine_bent", 0.85], ["pine_mound", 1.0]]},
}

## The ground under and between each island's trees follows its kind (art direction action 9's ground half): "heath"
## under the pines (a dry pine heath: heather in drifts, lingonberry and crowberry, reindeer lichen, few ferns), "moss"
## under the hall's birch and the spruce (a moss carpet, painted, with bilberry and ferns in it and little heather) and
## "crowberry" on the bent-pine and bare skerries (wind-cropped crowberry mats, grass in the crevices, lichen; no ferns
## or bilberry). Each community's picks, as [variant, cumulative share]: the forest floor in its moister and drier
## drifts, open rock and heath in its heather and other drifts, the crevices. A painted pick (moss, litter) places
## nothing, so a mossier island has fewer plants, never more.
const GROUND_OF := {"pine": "heath", "birch": "moss", "spruce": "moss", "bent": "crowberry", "": "crowberry"}
const GROUNDS := {
	"heath": {
		"floor_moist": [["fern", 0.14], ["bilberry", 0.3], ["litter", 0.42], ["moss", 0.54], ["lingonberry", 0.76], ["crowberry", 0.88], ["heather", 0.96], ["grass", 1.0]],
		"floor_dry": [["litter", 0.22], ["moss", 0.4], ["lingonberry", 0.6], ["crowberry", 0.74], ["heather", 0.84], ["bilberry", 0.89], ["reindeer", 0.93], ["grass", 0.97], ["stones", 1.0]],
		"open_drift": [["heather", 0.48], ["crowberry", 0.6], ["lingonberry", 0.74], ["grass", 0.87], ["moss", 0.92], ["juniper", 0.95], ["stones", 1.0]],
		"open": [["heather", 0.3], ["crowberry", 0.54], ["lingonberry", 0.65], ["grass", 0.78], ["moss", 0.91], ["juniper", 0.95], ["stones", 1.0]],
		"crevice": [["moss", 0.45], ["crowberry", 0.75], ["heather", 0.9], ["grass", 1.0]]},
	"moss": {
		"floor_moist": [["moss", 0.4], ["fern", 0.6], ["bilberry", 0.82], ["litter", 0.88], ["lingonberry", 0.93], ["crowberry", 1.0]],
		"floor_dry": [["moss", 0.46], ["bilberry", 0.7], ["litter", 0.78], ["fern", 0.84], ["lingonberry", 0.92], ["crowberry", 1.0]],
		"open_drift": [["heather", 0.3], ["crowberry", 0.44], ["bilberry", 0.54], ["grass", 0.74], ["moss", 0.92], ["juniper", 0.94], ["stones", 1.0]],
		"open": [["moss", 0.3], ["grass", 0.52], ["crowberry", 0.66], ["heather", 0.78], ["bilberry", 0.88], ["juniper", 0.91], ["stones", 1.0]],
		"crevice": [["moss", 0.62], ["crowberry", 0.8], ["fern", 0.88], ["grass", 1.0]]},
	"crowberry": {
		"floor_moist": [["crowberry", 0.44], ["grass", 0.56], ["litter", 0.68], ["moss", 0.82], ["lingonberry", 0.91], ["heather", 1.0]],
		"floor_dry": [["crowberry", 0.46], ["litter", 0.66], ["moss", 0.76], ["grass", 0.82], ["lingonberry", 0.88], ["heather", 0.95], ["reindeer", 1.0]],
		"open_drift": [["crowberry", 0.48], ["heather", 0.6], ["grass", 0.76], ["moss", 0.88], ["reindeer", 0.92], ["stones", 1.0]],
		"open": [["crowberry", 0.54], ["grass", 0.7], ["heather", 0.76], ["moss", 0.9], ["reindeer", 0.94], ["stones", 1.0]],
		"crevice": [["moss", 0.45], ["grass", 0.65], ["crowberry", 1.0]]},
}
## How far the wind crops a crowberry mat on a "crowberry" island where it is most exposed: lower and wider.
const CROPPED := Vector3(1.25, 0.6, 1.25)

## How thick a carpet of fallen needles a tree lays under its crown (terrain.gd paints it; the moss shows where it is
## thin): a pine's full, a spruce's thinner in its moss, a birch's little (it drops leaves, and moss grows under it).
static func litter_of(variant: String) -> float:
	if variant.begins_with("birch"):
		return 0.3
	if variant.begins_with("spruce"):
		return 0.65
	return 1.0

## The ground community ("heath", "moss" or "crowberry") of the island at (x, z).
static func ground_at(x: float, z: float) -> String:
	return GROUND_OF.get(str(ISLAND_FOREST.get(island_at(x, z), {"kind": ""})["kind"]), "crowberry")

static func _pick(table: Array, roll: float) -> String:
	for entry: Array in table:
		if roll < float(entry[1]):
			return entry[0]
	return ""

## The island (Layout.ISLANDS id) whose humps (x, z) is in or nearest to (each hump's ellipse along the ice's way);
## "" out at sea.
static func island_at(x: float, z: float) -> String:
	var best := ""
	var nearest := 1.6
	for island: Dictionary in Layout.ISLANDS:
		for hump: Array in island["humps"]:
			var bearing := deg_to_rad(Layout.ICE + (float(hump[5]) if hump.size() > 5 else 0.0))
			var along := Vector2(sin(bearing), -cos(bearing))
			var offset := Vector2(x - float(hump[0]), z - float(hump[1]))
			var u := offset.dot(along) / float(hump[2])
			var v := offset.dot(Vector2(-along.y, along.x)) / float(hump[3])
			var d := sqrt(u * u + v * v)
			if d < nearest:
				nearest = d
				best = island["id"]
	return best

static var _crests := {}

## The highest crest of an island's humps.
static func island_crest(id: String) -> float:
	if _crests.is_empty():
		for island: Dictionary in Layout.ISLANDS:
			var top := 0.0
			for hump: Array in island["humps"]:
				top = maxf(top, float(hump[4]))
			_crests[island["id"]] = top
	return float(_crests.get(id, 1.0))

## How bare the granite is left at (x, z) on ground `h` with normal `n` (art direction action 4: "bare the
## ice-polished north-west slopes and crowns"), 0 to 1: the stoss slopes the ice polished (facing north-west, up the
## ice's way) and each island's crown (its top fifth) hold little soil and few trees.
static func bareness(x: float, z: float, h: float, n: Vector3, island: String) -> float:
	var bearing := deg_to_rad(Layout.ICE)
	var upstream := -Vector2(sin(bearing), -cos(bearing))
	var facing := Vector2(n.x, n.z)
	var stoss := smoothstep(0.06, 0.3, facing.dot(upstream))
	var crown := smoothstep(0.72, 0.9, h / maxf(island_crest(island), 1.0))
	return clampf(stoss * 0.8 + crown * 0.65, 0.0, 1.0)

## The sightlines kept open (art direction action 4): from the lodge to the cliff house and to Builder's hall, and
## from the junction islet to the post, each a line between two eyes (x, y, z) with its half-width at the near end and
## at the far one. A tree whose top would stand in one is not grown.
static func sightlines() -> Array:
	var lodge: Vector3 = Layout.BUILDINGS["lodge"]["at"]
	var cliff: Vector3 = Layout.BUILDINGS["genesis_cliff_house"]["at"]
	var hall: Vector3 = Layout.BUILDINGS["builders_hall"]["at"]
	var post: Vector3 = Layout.BUILDINGS["correspondent_post"]["at"]
	var arrival: Vector2 = Layout.PLACES[0]["arrival"]
	var deck := Vector3(arrival.x, lodge.y + 1.7, arrival.y)
	return [
		[lodge + Vector3(0, 3.0, 0), cliff + Vector3(0, 2.5, 0), 3.0, 7.0],
		[deck, hall + Vector3(0, 2.5, 0), 3.0, 8.0],
		[Vector3(5.5, 4.3, 1.0), post + Vector3(0, 2.0, 0), 2.5, 5.0],
	]

## Whether a tree at (x, z) standing on `ground` with its top `tall` metres up would stand in a sightline.
static func in_sightline(x: float, z: float, ground: float, tall: float) -> bool:
	var p := Vector2(x, z)
	for line: Array in sightlines():
		var a: Vector3 = line[0]
		var b: Vector3 = line[1]
		var a2 := Vector2(a.x, a.z)
		var b2 := Vector2(b.x, b.z)
		var t := clampf((p - a2).dot(b2 - a2) / (b2 - a2).length_squared(), 0.0, 1.0)
		if t <= 0.02 or t >= 0.97:
			continue
		var width := lerpf(float(line[2]), float(line[3]), t)
		if p.distance_to(a2.lerp(b2, t)) < width and ground + tall > lerpf(a.y, b.y, t) - 1.0:
			return true
	return false

## The islands' forest: a candidate every TREE_STEP metres, kept with the density of its site; the species by its
## island (ISLAND_FOREST) and its site (exposed shores: what that island's kind grows in the wind), thinned on the
## ice-polished slopes and crowns, kept out of the sightlines, and each tree only where it leaves room for its
## neighbours' crowns.
static func _island_trees(stand: _Stand) -> void:
	var groves := _noise(4242, 0.032, 3)
	var random := RandomNumberGenerator.new()
	random.seed = 1234
	_anchors(stand, random)
	var area := ISLANDS_AREA
	var candidates: Array = []
	var z := area.position.y
	while z < area.end.y:
		var x := area.position.x
		while x < area.end.x:
			candidates.append(Vector2(x + random.randf_range(-0.8, 0.8) * TREE_STEP, z + random.randf_range(-0.8, 0.8) * TREE_STEP))
			x += TREE_STEP
		z += TREE_STEP
	# Big trees first, so the young fill the gaps between them rather than crowding them out.
	for pass_index in 2:
		for p: Vector2 in candidates:
			var roll := random.randf()
			var pick := random.randf()
			var size_roll := random.randf()
			var yaw_roll := random.randf()
			var h := Terrain.height_at(p.x, p.y)
			if h < 1.15 or p.x < Terrain.cliff_foot(p.y) + 3.0:
				continue
			var n := Terrain.normal_at(p.x, p.y)
			if n.y < 0.74:
				continue
			var island := island_at(p.x, p.y)
			var forest: Dictionary = ISLAND_FOREST.get(island, {"kind": "", "density": 0.0})
			if forest["kind"] == "":
				continue
			var kind: Dictionary = KINDS[forest["kind"]]
			var mask := masks_at(p.x, p.y)
			var exposed := exposure(p.x, p.y)
			var grove := smoothstep(-0.75, -0.05, groves.get_noise_2dv(p))
			var soil := mask.g
			var density := grove * clampf(0.6 + 0.4 * soil + 0.3 * mask.r, 0.0, 1.0) * (1.0 - 0.35 * exposed) * smoothstep(1.15, 1.9, h)
			density *= float(forest["density"]) * (1.0 - bareness(p.x, p.y, h, n, island))
			var variant := ""
			if pass_index == 0:
				if roll > density:
					continue
				variant = _pick(kind["exposed"] if exposed > 0.45 or h < 2.0 else kind["canopy"], pick)
			else:
				if roll > density * 0.7 + 0.08 * (1.0 - exposed) * float(forest["density"]):
					continue
				variant = _pick(kind["exposed"] if exposed > 0.45 or h < 2.0 else kind["young"], pick)
			if variant == "":
				continue
			var spec: Dictionary = TREES[variant]
			# Spruce keeps its branches down to the ground: it stands further from a way than a pine, whose crown is high.
			var low := variant.begins_with("spruce") or variant in ["pine_bent", "pine_young", "pine_mound", "birch_b"]
			var way := HALF_WAY + (2.8 if low else 1.9)
			if blocked(p.x, p.y, -2.0, way):
				continue
			# Close round a building (04: trees stand right by the hall) only a tall tree, whose crown is over the roof.
			if blocked(p.x, p.y, -0.5, way) and not (variant.begins_with("pine_old") or variant in ["pine_broad", "snag", "birch_a"]):
				continue
			# Thin soil on the islands: their tall trees stay a good deal shorter than on the mainland (03, 04: two or
			# three times a pavilion's height).
			var tall_kind := variant.begins_with("pine_old") or variant.begins_with("spruce_tall")
			var island_scale := 0.78 if tall_kind else 0.9 if variant == "pine_broad" else 1.0
			var size := lerpf(0.8, 1.2, size_roll) * lerpf(0.75, 1.0, smoothstep(1.5, 4.0, h)) * lerpf(1.0, 0.8, exposed) * island_scale
			var crown := float(spec["crown"]) * size
			if near_wing(p.x, p.y, crown) or not stand.fits(p, crown, 0.5 if pass_index == 0 else 0.42):
				continue
			if in_sightline(p.x, p.y, h, float(spec["height"]) * size):
				continue
			var lean := 4.0 if not variant == "pine_bent" else 6.0
			# Bent pines lean away from the prevailing south-westerly, toward the north-east, more or less (the model leans
			# toward its +X, which a turn of 45 degrees takes to the north-east).
			var yaw := yaw_roll * TAU if variant != "pine_bent" else deg_to_rad(45.0) + (yaw_roll - 0.5) * 1.2
			var xform := _placed(p.x, p.y, _foot(p.x, p.y, h) - 0.12, yaw, size * float(spec["height"]) / model_height(variant), random, lean, n, 0.15)
			stand.add(variant, xform, Color(random.randf(), random.randf(), 0.0, clampf(exposed * 1.2, 0.0, 1.0) * random.randf_range(0.5, 1.0)), crown)
	# Twice over the grid, each time a little shifted, so the gaps close.
	_stand_edges(stand, candidates, groves, 4545)
	_stand_edges(stand, candidates, groves, 4646)

## The forest's mass (LOOK_PLAYBOOK action 17; 02: the islands' forest a continuous dark mass with a layered edge, not
## single trees with the ground between): a dense understorey where a stand meets the open (the groves' noise at its
## edge) and filling the gaps inside the stands, crowding closer than the canopy's own spacing. A mixed one, as the
## references' canopy is (DECISIONS 96): at the edge low rounded pine mounds, young pines and a few small spruces;
## inside, broad pines, young pines and spruce of every age, so the mass has rounded and flat crowns among the spires.
## From a random sequence of its own, so every tree placed before keeps its place.
static func _stand_edges(stand: _Stand, candidates: Array, groves: FastNoiseLite, seed_value: int) -> void:
	var random := RandomNumberGenerator.new()
	random.seed = seed_value
	for p: Vector2 in candidates:
		var at := p + Vector2(random.randf_range(-0.85, 0.85), random.randf_range(-0.85, 0.85))
		var roll := random.randf()
		var pick := random.randf()
		var size_roll := random.randf()
		var yaw_roll := random.randf()
		var h := Terrain.height_at(at.x, at.y)
		if h < 1.6 or at.x < Terrain.cliff_foot(at.y) + 3.0:
			continue
		var n := Terrain.normal_at(at.x, at.y)
		if n.y < 0.72:
			continue
		var island := island_at(at.x, at.y)
		var forest: Dictionary = ISLAND_FOREST.get(island, {"kind": "", "density": 0.0})
		if forest["kind"] == "":
			continue
		var grove := smoothstep(-0.75, -0.05, groves.get_noise_2dv(at))
		# The edge: where the stand thins to the open; inside it: the gaps between the canopy's trunks.
		var edge := smoothstep(0.15, 0.4, grove) * (1.0 - smoothstep(0.6, 0.85, grove))
		var inside := smoothstep(0.6, 0.9, grove) * 0.8
		var exposed := exposure(at.x, at.y)
		var keep := (edge + inside) * (1.0 - 0.6 * exposed) * float(forest["density"]) * 0.8 * (1.0 - bareness(at.x, at.y, h, n, island))
		if exposed > 0.7 or roll > keep:
			continue
		var kind: Dictionary = KINDS[forest["kind"]]
		var variant := _pick(kind["edge"] if inside < edge else kind["young"], pick)
		if variant == "":
			continue
		var spec: Dictionary = TREES[variant]
		var way := HALF_WAY + (1.9 if variant == "pine_broad" else 2.8)
		if blocked(at.x, at.y, -2.0, way) or blocked(at.x, at.y, -0.5, way):
			continue
		var size := lerpf(0.75, 1.15, size_roll) * lerpf(0.8, 1.0, smoothstep(2.0, 4.0, h))
		var crown := float(spec["crown"]) * size
		if near_wing(at.x, at.y, crown) or not stand.fits(at, crown, 0.27):
			continue
		if in_sightline(at.x, at.y, h, float(spec["height"]) * size):
			continue
		var xform := _placed(at.x, at.y, _foot(at.x, at.y, h) - 0.12, yaw_roll * TAU, size * float(spec["height"]) / model_height(variant) * (0.78 if variant == "spruce_tall_b" else 1.0), random, 3.0, n, 0.15)
		# Darker than the canopy (custom.x toward the variant's darker end).
		stand.add(variant, xform, Color(random.randf_range(0.7, 1.0), random.randf(), 0.0, 0.0), crown)

## The forest on the cliff's top, and the trees that cling to the benches of its face (scripts/nordic/fjord.gd's
## ledges(): 04 has pines and spruces all the way up the wall beside the falls).
static func _cliff_trees(stand: _Stand, counts: Dictionary) -> void:
	var random := RandomNumberGenerator.new()
	random.seed = 777
	var groves := _noise(5151, 0.03, 3)
	var z := Terrain.AREA.position.y + 3.0
	while z < Terrain.AREA.end.y - 3.0:
		var foot := Terrain.cliff_foot(z)
		var x := Terrain.AREA.position.x + 3.0
		while x < foot + 2.0:
			var px := x + random.randf_range(-1.2, 1.2)
			var pz := z + random.randf_range(-1.2, 1.2)
			x += 2.6
			var h := Terrain.height_at(px, pz)
			var n := Terrain.normal_at(px, pz)
			if n.y < 0.7 or h < 5.0 or blocked(px, pz, 1.0):
				continue
			if px > Layout.FALLS_TOP.x - 7.0 and absf(pz - Layout.FALLS_TOP.z) < 8.0:
				continue
			var on_ledge := h < Layout.CLIFF_HEIGHT - 7.0
			if on_ledge:
				# The face is the fjord's own mesh: its benches come from it (below), not from the height field.
				continue
			var grove := smoothstep(-0.45, 0.2, groves.get_noise_2d(px, pz))
			if random.randf() > (0.42 if on_ledge else 0.62) * grove + (0.05 if on_ledge else 0.12):
				continue
			var pick := random.randf()
			var variant := ""
			if on_ledge:
				variant = "pine_bent" if pick < 0.35 else "pine_young" if pick < 0.6 else "spruce_small" if pick < 0.8 else "spruce_mid" if pick < 0.95 else "snag"
			else:
				variant = "spruce_tall_a" if pick < 0.3 else "spruce_tall_b" if pick < 0.55 else "pine_old_a" if pick < 0.68 \
					else "pine_old_b" if pick < 0.8 else "spruce_mid" if pick < 0.93 else "snag" if pick < 0.96 else "pine_young"
			var spec: Dictionary = TREES[variant]
			var size := random.randf_range(0.8, 1.2) * (0.8 if on_ledge else 1.0)
			var crown := float(spec["crown"]) * size
			if near_wing(px, pz, crown) or not stand.fits(Vector2(px, pz), crown, 0.6):
				continue
			var yaw := random.randf() * TAU
			if variant == "pine_bent":
				# Out over the fjord, toward the light (the model leans toward its +X).
				yaw = random.randf_range(-0.8, 0.8)
			stand.add(variant, _placed(px, pz, _foot(px, pz, h) - 0.2, yaw, size * float(spec["height"]) / model_height(variant), random, 5.0, n, 0.2),
				Color(random.randf(), random.randf(), 0.0, random.randf_range(0.0, 0.6) if on_ledge else 0.0), crown)
			counts["ledge" if on_ledge else "top"] += 1
		z += 2.6
	_ledge_trees(stand, counts, random)

## Low pines and small spruces on the face's benches: the wider the bench, the bigger the tree it holds; bent pines
## lean out over the fjord. None by the stair, the ledge, the landing or the falls.
static func _ledge_trees(stand: _Stand, counts: Dictionary, random: RandomNumberGenerator) -> void:
	var Fjord: GDScript = load("res://scripts/nordic/fjord.gd")
	if Fjord == null or not Fjord.has_method("ledges"):
		return
	for ledge: Array in Fjord.ledges(2.0):
		var at: Vector3 = ledge[0]
		var room: float = ledge[1]
		if random.randf() > 0.88 or blocked(at.x, at.z, 3.0):
			continue
		if absf(at.z - Layout.FALLS_TOP.z) < 10.0:
			continue
		var pick := random.randf()
		var variant := ""
		if room < 2.4:
			variant = "pine_bent" if pick < 0.5 else "spruce_small" if pick < 0.8 else "pine_young"
		else:
			variant = "pine_bent" if pick < 0.3 else "pine_young" if pick < 0.55 else "spruce_mid" if pick < 0.85 else "spruce_small" if pick < 0.95 else "snag"
		var spec: Dictionary = TREES[variant]
		var size := random.randf_range(0.65, 1.0) * clampf(room / 3.0, 0.6, 1.1)
		var crown := float(spec["crown"]) * size
		if near_wing(at.x, at.z, crown) or not stand.fits(Vector2(at.x, at.z), crown, 0.5):
			continue
		# Out over the fjord, toward the light (a bent pine leans toward its model's +X).
		var yaw := random.randf_range(-0.8, 0.8) if variant == "pine_bent" else random.randf() * TAU
		stand.add(variant, _placed(at.x, at.z, _foot(at.x, at.z, at.y) - 0.25, yaw, size * float(spec["height"]) / model_height(variant), random, 6.0),
			Color(random.randf(), random.randf(), 0.0, random.randf_range(0.2, 0.7)), crown)
		counts["ledge"] += 1

## The ground cover on the islands and the boulders along their shores. The community (which plants grow together)
## follows the site: crevices hold moss and crowberry, soil under the trees moss, fern and crowberry, bare rock tops
## heather, crowberry and grass sparsely (the lichened rock shows between), the shore grass and stones; patches of
## each come from a slow noise, so heather grows in drifts rather than evenly.
static func _ground(plants: Array, rocks: Array, trees: _Stand) -> void:
	var Nordic: GDScript = load("res://scripts/nordic/nordic.gd")
	var random := RandomNumberGenerator.new()
	random.seed = 4321
	var patches := _noise(6262, 0.09, 2)
	var community := _noise(6363, 0.05, 2)
	var thin := _noise(6464, 0.18, 2)
	var cushions := _noise(6565, 1.0 / CUSHION, 2)
	var extra := RandomNumberGenerator.new()
	extra.seed = 6566
	var stones := RandomNumberGenerator.new()
	stones.seed = 6767
	var area := ISLANDS_AREA
	var z := area.position.y
	while z < area.end.y:
		var x := area.position.x
		while x < area.end.x:
			# Boulders: along the shore, a few on the slopes; from a random sequence of their own, so they stay where
			# they are whatever the plants do.
			var bx := x + stones.randf_range(-0.45, 0.45) * PLANT_STEP
			var bz := z + stones.randf_range(-0.45, 0.45) * PLANT_STEP
			var bh := Terrain.height_at(bx, bz)
			var px := x + random.randf_range(-0.45, 0.45) * PLANT_STEP
			var pz := z + random.randf_range(-0.45, 0.45) * PLANT_STEP
			x += PLANT_STEP
			if bh >= 0.75 and bx >= Terrain.cliff_foot(bz) + 2.0:
				var bn := Terrain.normal_at(bx, bz)
				var shore_roll := stones.randf()
				if bh < 1.6 and shore_roll < 0.014 and not blocked(bx, bz, -1.5, HALF_WAY + 1.4):
					rocks.append([stones.randi() % 4, _placed(bx, bz, bh - 0.3, stones.randf() * TAU, stones.randf_range(0.4, 1.05), stones)])
					continue
				if bn.y < 0.45 and bn.y > 0.35 and shore_roll < 0.002 and not blocked(bx, bz, -1.5, HALF_WAY + 1.4):
					rocks.append([stones.randi() % 4, _placed(bx, bz, bh - 0.25, stones.randf() * TAU, stones.randf_range(0.5, 1.0), stones)])
					continue
			var h := Terrain.height_at(px, pz)
			if h < 0.75 or px < Terrain.cliff_foot(pz) + 2.0:
				continue
			var n := Terrain.normal_at(px, pz)
			var p := Vector2(px, pz)
			if n.y < 0.45:
				continue
			# Plants grow up to a building's walls and round its decks, never through a deck: nothing where a floor
			# (a deck, a terrace, the landing) stands over the ground.
			if blocked(px, pz, -4.5, HALF_WAY + 0.65, false, false) or Nordic.floor_height(px, pz) > h + 0.02 \
					or HallPlinth.covers(px, pz, PLINTH_ROOM):
				continue
			var mask := masks_at(px, pz)
			var plot := in_plot(p, 1.0)
			var on_path := false
			for route: Array in Layout.PATHS.values():
				if Terrain.path_distance(route, px, pz) < Layout.PATH_WIDTH * 0.5 + 0.2:
					on_path = true
					break
			var exposed := exposure(px, pz, 7.0)
			var shore := 1.0 - smoothstep(1.2, 2.4, h)
			var shade := trees.cover(p, 2.5)
			var soil := mask.g
			var crevice := mask.r
			# How much of the ground is covered here: soil and crevices hold plants, bare rock tops few, steep rock fewer.
			var cover := clampf(0.22 + 0.7 * soil + 0.5 * crevice + 0.3 * shade, 0.0, 1.0)
			cover *= lerpf(0.55, 1.15, smoothstep(-0.4, 0.4, patches.get_noise_2dv(p)))
			cover *= smoothstep(0.45, 0.72, n.y)
			if plot:
				cover *= 0.3
			if on_path:
				cover *= 0.25
			# The open heath (the last of the communities below) in cushions; the rest as before.
			var heath := not (plot or on_path) and shore <= 0.5 and not (crevice > 0.5 and soil < 0.4) and not (shade > 0.35 and soil > 0.3)
			var cushion := smoothstep(-0.2, 0.3, cushions.get_noise_2dv(p))
			if heath:
				cover = clampf(cover * lerpf(0.25, 1.9, cushion), 0.0, 1.0)
				if cushion > 0.45 and n.y > 0.6:
					_cushion_fill(plants, extra, px + PLANT_STEP * 0.5, pz + PLANT_STEP * 0.5, cushion, community.get_noise_2dv(p), exposed)
			if random.randf() > cover:
				continue
			var mood := community.get_noise_2dv(p)
			var pick := random.randf()
			var variant := ""
			# What the island's trees make of the ground (GROUNDS): its community's picks.
			var ground := ground_at(px, pz)
			var floor_kind: Dictionary = GROUNDS[ground]
			if plot or on_path:
				variant = "grass" if pick < 0.75 else "moss" if pick < 0.9 else "stones"
			elif shore > 0.5:
				variant = "grass" if pick < 0.5 else "stones" if pick < 0.6 else "heather" if pick < 0.84 else "crowberry"
			elif crevice > 0.5 and soil < 0.4:
				variant = _pick(floor_kind["crevice"], pick)
			elif shade > 0.35 and soil > 0.3:
				# The forest floor: needles, moss and the dwarf shrubs, ferns in the moister drifts the community noise
				# marks (bilberry with them, lingonberry where it is drier; DECISIONS 109), as the island's trees have it.
				variant = _pick(floor_kind["floor_moist" if mood > 0.15 else "floor_dry"], pick)
			elif soil < 0.25 and crevice < 0.3 and n.y > 0.85 and pick < (0.45 if ground == "crowberry" else 0.35):
				# Bare rock tops: lichen crusts, the rock showing between them, and on the thin soil in their
				# hollows pale reindeer-lichen cushions (more of them on the bare skerries).
				variant = "reindeer" if pick < 0.16 else "lichen"
			else:
				# Open rock and heath: in drifts where the community noise says (heather's on a pine island).
				variant = _pick(floor_kind["open_drift" if mood < -0.1 else "open"], pick)
			# Which grass, herb or shrub of its kind (the grass-depth round), by a hash of where it stands, not the random
			# sequence, so every plant keeps its place and the counts stay as they were.
			variant = _kind_of(variant, ground, px, pz, shore > 0.5, plot, on_path, shade > 0.35 and soil > 0.3,
				crevice > 0.5 and soil < 0.4, mood)
			if variant == "juniper" and (exposed > 0.6 or blocked(px, pz, -1.0, HALF_WAY + 1.6, true)):
				variant = "heather"
			var spec: Dictionary = PLANTS[variant]
			var size := random.randf_range(0.7, 1.3) * lerpf(1.0, 0.75, exposed)
			if heath and variant in ["heather", "crowberry"]:
				# A cushion's middle stands fuller.
				size *= lerpf(0.9, 1.25, cushion)
			var dry := clampf(exposed * 0.8 + (1.0 - soil) * 0.3, 0.0, 1.0) * random.randf_range(0.6, 1.0)
			# The thinning threshold: the further from the camera, the fewer plants with a higher one are drawn
			# (forest.gd); the patch noise makes the ones that stay longest the dense patches' middles.
			var keep := clampf(random.randf() * 0.8 + 0.2 * (0.5 - thin.get_noise_2dv(p)), 0.0, 1.0)
			var plant: Array
			var cropped := ground == "crowberry" and variant == "crowberry"
			if spec.get("flat", false):
				# Lying on the rock: its own size, following the ground's slope.
				plant = [variant, _placed(px, pz, h + 0.035, random.randf() * TAU, size, random, 0.0, n, 1.0), Color(random.randf(), random.randf(), keep, dry)]
			else:
				plant = [variant, _placed(px, pz, h - 0.04, random.randf() * TAU, size * float(spec["height"]) / model_height(variant), random, 3.0, n, 0.7),
					Color(random.randf(), random.randf(), keep, dry)]
				if cropped:
					# Wind-cropped on the bare skerries: a lower, wider mat, the more so the more exposed.
					plant[1].basis = plant[1].basis * Basis.from_scale(Vector3.ONE.lerp(CROPPED, clampf(0.4 + exposed, 0.0, 1.0)))
			# Chosen and placed all the same, so every other plant keeps its place.
			if not PAINTED.has(variant):
				_vary(plant, px, pz)
				plants.append(plant)
		z += PLANT_STEP

## The grass, herb or shrub a pick of `variant` grows as at (x, z) (the grass-depth round): a "grass" pick is a tussock,
## wavy hair-grass (most of it under the trees and on the heath), a sedge (on the moist shore, in the crevices), and on
## the clearings and by the paths yarrow and fireweed; a "crowberry" pick in the heath's moister drifts is now and then a
## dwarf birch. Chosen by a hash of the place, not the random sequence, so nothing else moves.
static func _kind_of(variant: String, ground: String, x: float, z: float, shore: bool, plot: bool, on_path: bool,
		under_trees: bool, crevice: bool, mood: float) -> String:
	var h := place_hash(x, z)
	if variant == "grass":
		if plot:
			return "fireweed" if h < 0.12 else "yarrow" if h < 0.3 else "hairgrass" if h < 0.5 else "grass"
		if on_path:
			return "yarrow" if h < 0.25 else "hairgrass" if h < 0.5 else "grass"
		if shore:
			return "sedge" if h < 0.4 else "grass"
		if under_trees:
			return "hairgrass" if h < 0.75 else "grass"
		if crevice:
			return "sedge" if h < 0.35 else "hairgrass" if h < 0.6 else "grass"
		return "hairgrass" if h < 0.5 else "yarrow" if h < 0.58 else "grass"
	if variant == "crowberry" and ground != "crowberry" and not under_trees and mood > 0.15 and h < 0.2:
		return "dwarfbirch"
	return variant

## How the heath's and the herbs' plants differ from one to the next (the ground-contact round, DECISIONS 133), so a
## heath of one model per kind doesn't read as the same spray repeated from ten metres: [width (min max, x and z each
## their own), height (min max), lean (degrees, at most), clumping (how much of the plant's colour follows its patch
## rather than its own roll)]. Each by hashes of its place, after it is placed, so no plant moves.
const VARIETY := {
	"heather": [Vector2(0.8, 1.22), Vector2(0.78, 1.25), 0.0, 0.65],
	"crowberry": [Vector2(0.82, 1.2), Vector2(0.75, 1.2), 0.0, 0.6],
	"lingonberry": [Vector2(0.82, 1.2), Vector2(0.8, 1.2), 0.0, 0.6],
	"dwarfbirch": [Vector2(0.85, 1.18), Vector2(0.8, 1.25), 5.0, 0.4],
	# Fireweed in its stands: some short and leaning, some tall, crimson or gone bronze (PLANT_LOOK's variation).
	"fireweed": [Vector2(0.85, 1.15), Vector2(0.65, 1.35), 14.0, 0.3],
	"yarrow": [Vector2(0.85, 1.15), Vector2(0.75, 1.3), 10.0, 0.2],
}
static var _clumps: FastNoiseLite

## Lays a plant's VARIETY over it (`item`: [variant, Transform3D, custom]): its own width and height, a lean, and its
## colour drawn toward its patch's (clumps a few metres across: neighbours alike, the next patch other).
static func _vary(item: Array, x: float, z: float) -> void:
	if not VARIETY.has(item[0]):
		return
	if _clumps == null:
		_clumps = _noise(6868, 0.33, 2)
	var spec: Array = VARIETY[item[0]]
	var across: Vector2 = spec[0]
	var tall: Vector2 = spec[1]
	var a := place_hash(x * 1.7 + 3.1, z * 1.3 - 7.7)
	var b := place_hash(x * 0.9 - 5.3, z * 2.1 + 1.9)
	var c := place_hash(x * 2.3 + 0.7, z * 0.7 + 4.3)
	var xform: Transform3D = item[1]
	xform.basis = xform.basis * Basis.from_scale(Vector3(lerpf(across.x, across.y, a), lerpf(tall.x, tall.y, b), lerpf(across.x, across.y, 1.0 - a)))
	if float(spec[2]) > 0.0:
		var axis := Vector3(cos(c * TAU), 0.0, sin(c * TAU))
		xform.basis = Basis(axis, deg_to_rad(float(spec[2])) * b) * xform.basis
	item[1] = xform
	var custom: Color = item[2]
	custom.r = clampf(lerpf(custom.r, _clumps.get_noise_2d(x, z) * 0.6 + 0.5, float(spec[3])), 0.0, 1.0)
	item[2] = custom

## A number 0..1 fixed to the place (x, z).
static func place_hash(x: float, z: float) -> float:
	var v := sin(x * 12.9898 + z * 78.233) * 43758.5453
	return v - floorf(v)

## One more heather or crowberry inside a heath cushion, near (x, z), where the ground holds it and nothing is in the
## way (as _ground() checks), so the cushion closes over the rock.
static func _cushion_fill(plants: Array, random: RandomNumberGenerator, x: float, z: float, cushion: float, mood: float, exposed: float) -> void:
	var Nordic: GDScript = load("res://scripts/nordic/nordic.gd")
	var px := x + random.randf_range(-0.2, 0.2)
	var pz := z + random.randf_range(-0.2, 0.2)
	if random.randf() > cushion:
		return
	var h := Terrain.height_at(px, pz)
	if h < 1.6 or px < Terrain.cliff_foot(pz) + 2.0:
		return
	var n := Terrain.normal_at(px, pz)
	if n.y < 0.6 or blocked(px, pz, -4.5, HALF_WAY + 0.65, false, false) or Nordic.floor_height(px, pz) > h + 0.02 \
			or in_plot(Vector2(px, pz), 1.0) or HallPlinth.covers(px, pz, PLINTH_ROOM):
		return
	for route: Array in Layout.PATHS.values():
		if Terrain.path_distance(route, px, pz) < Layout.PATH_WIDTH * 0.5 + 0.2:
			return
	# Heather's and crowberry's cushions as before, but crowberry's on the bare skerries.
	var ground := ground_at(px, pz)
	var heather := (0.65 if mood < -0.1 else 0.4) if ground != "crowberry" else 0.15
	var variant := "heather" if random.randf() < heather else "crowberry"
	var spec: Dictionary = PLANTS[variant]
	var size := random.randf_range(0.8, 1.3) * lerpf(1.0, 0.75, exposed) * lerpf(0.9, 1.25, cushion)
	var dry := clampf(exposed * 0.8, 0.0, 1.0) * random.randf_range(0.6, 1.0)
	var keep := clampf(random.randf() * 0.8 + 0.1, 0.0, 1.0)
	var xform := _placed(px, pz, h - 0.04, random.randf() * TAU, size * float(spec["height"]) / model_height(variant), random, 3.0, n, 0.7)
	if ground == "crowberry" and variant == "crowberry":
		xform.basis = xform.basis * Basis.from_scale(Vector3.ONE.lerp(CROPPED, clampf(0.4 + exposed, 0.0, 1.0)))
	var plant := [variant, xform, Color(random.randf(), random.randf(), keep, dry)]
	_vary(plant, px, pz)
	plants.append(plant)

## Where a trunk's foot stands at (x, z) on ground `h`: the lowest ground round it, so on a slope or a bench's edge
## the trunk is set into the uphill rock rather than showing air under its downhill side (tools/grounding.gd).
static func _foot(x: float, z: float, h: float) -> float:
	var lowest := h
	for k in 6:
		var angle := TAU * k / 6.0
		lowest = minf(lowest, Terrain.height_at(x + cos(angle) * 0.4, z + sin(angle) * 0.4))
	return lowest

## Standing at (x, ground, z), turned by `yaw`, scaled, leaning up to `lean` degrees at random and tilted `follow`
## of the way to the ground's normal `n`.
static func _placed(x: float, z: float, ground: float, yaw: float, scale: float, random: RandomNumberGenerator, lean: float = 0.0,
		n: Vector3 = Vector3.UP, follow: float = 0.0) -> Transform3D:
	var basis := Basis(Vector3.UP, yaw)
	if lean > 0.0:
		basis = Basis(Vector3(random.randf_range(-1, 1), 0, random.randf_range(-1, 1)).normalized(), deg_to_rad(random.randf_range(0.0, lean))) * basis
	if follow > 0.0 and n.y < 0.999:
		var axis := Vector3.UP.cross(n).normalized()
		basis = Basis(axis, Vector3.UP.angle_to(n) * follow) * basis
	var stretch := random.randf_range(0.92, 1.08)
	return Transform3D(basis * Basis.from_scale(Vector3(scale, scale * stretch, scale)), Vector3(x, ground, z))

## Appends one instance to its variant's placements, in a MultiMesh's own layout (forest.gd hands it over as is).
## The floats gather in an Array (a packed array taken from a Dictionary is a copy); _pack() packs them at the end.
static func _add(placed: Dictionary, variant: String, xform: Transform3D, custom: Color) -> void:
	if not placed.has(variant):
		placed[variant] = []
	var b := xform.basis
	var o := xform.origin
	(placed[variant] as Array).append_array([b.x.x, b.y.x, b.z.x, o.x, b.x.y, b.y.y, b.z.y, o.y, b.x.z, b.y.z, b.z.z, o.z,
		custom.r, custom.g, custom.b, custom.a])

static func _pack(placed: Dictionary) -> Dictionary:
	var packed := {}
	for variant: String in placed:
		packed[variant] = PackedFloat32Array(placed[variant])
	return packed

static func _noise(seed_value: int, frequency: float, octaves: int) -> FastNoiseLite:
	var noise := FastNoiseLite.new()
	noise.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	noise.seed = seed_value
	noise.frequency = frequency
	noise.fractal_type = FastNoiseLite.FRACTAL_FBM
	noise.fractal_octaves = octaves
	return noise

static func _trunk(parent: Node3D, at: Vector3, radius: float) -> void:
	var body := StaticBody3D.new()
	body.name = "Trunk"
	var shape := CollisionShape3D.new()
	var cylinder := CylinderShape3D.new()
	cylinder.radius = clampf(radius, 0.12, 0.45)
	# Taller than anyone can jump from a rock beside it (scripts/player.gd), so no one stands on a trunk's top.
	cylinder.height = 6.0
	shape.shape = cylinder
	shape.position = at + Vector3(0, 2.9, 0)
	body.add_child(shape)
	parent.add_child(body)

# ---- boulders ---------------------------------------------------------------------------------------------------

## A granite boulder of radius about 1 (scripts/nordic/rocks.gd makes the Nordic world's rocks), UV its cell of the
## rocks' baked atlas, as the loose rocks draw it.
static func boulder_mesh(variant: int) -> ArrayMesh:
	return Rocks.loose_mesh(variant % Rocks.BOULDERS)

## The boulders merged per CELL, in the loose rocks' material (their baked normals, occlusion and cavity).
static func _merge_boulders(root: Node3D, rocks: Array) -> void:
	var cells := {}
	for item: Array in rocks:
		var xform: Transform3D = item[1]
		var key := Vector2i(floori(xform.origin.x / CELL), floori(xform.origin.z / CELL))
		if not cells.has(key):
			cells[key] = SurfaceTool.new()
			(cells[key] as SurfaceTool).begin(Mesh.PRIMITIVE_TRIANGLES)
		(cells[key] as SurfaceTool).append_from(Kit.cached("nordic|boulder|%d" % item[0], func(): return boulder_mesh(item[0])), 0, xform)
	var group := Node3D.new()
	group.name = "Boulders"
	root.add_child(group)
	for key: Vector2i in cells:
		var merged := (cells[key] as SurfaceTool).commit()
		merged.surface_set_material(0, Materials.loose_rock())
		var instance := MeshInstance3D.new()
		instance.name = "Cell_%d_%d" % [key.x, key.y]
		instance.mesh = merged
		group.add_child(instance)

## Boulders big enough to stand in the way get a rounded collider.
static func _boulder_colliders(root: Node3D, rocks: Array) -> void:
	var group := Node3D.new()
	group.name = "BoulderColliders"
	root.add_child(group)
	for item: Array in rocks:
		var xform: Transform3D = item[1]
		var size := xform.basis.get_scale().x
		if size < 0.7:
			continue
		var body := StaticBody3D.new()
		body.name = "Boulder"
		var shape := CollisionShape3D.new()
		var sphere := SphereShape3D.new()
		sphere.radius = size * 0.7
		shape.shape = sphere
		shape.position = xform.origin + Vector3(0, size * 0.1, 0)
		body.add_child(shape)
		group.add_child(body)
