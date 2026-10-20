extends RefCounted
## Bake-time: where the plants and the scree's stones sit in the ground (DECISIONS 133). Two small maps seen from
## straight above, splatted on the CPU from what the bake has placed (no window needed, so the bake and the headless
## tests have them too) and handed to the land's rock material (shaders/nordic_rock.gdshader `cover_map`, `scree_map`):
##
## - the cover map over the islands (Flora.ISLANDS_AREA, CELL m a pixel): r how much the plants standing there shade
##   the ground at their roots (a tussock, a heath cushion, a juniper, a fern, and a ring round each tree's foot), so the
##   ground under them is darker and a little greyer; g how much of the ground is under the heath's carpet (heather,
##   crowberry, lingonberry, dwarf birch: their spread a little widened, so a cushion's plants and the ground between
##   them read as one carpet); b the heather's share of that (the rest crowberry's), so the ground takes the colour of
##   the heath over it;
## - the scree map along the fjord wall's foot (SCREE_AREA): r the shade at the foot of each of the scree's stones
##   (scripts/nordic/clutter.gd `scree_laid`), so the fines between them are darker in the gaps.
##
## The plants are drawn at runtime from `Flora`'s saved placements (scripts/nordic/forest.gd); these maps are the
## ground's answer to them, saved with the terrain's material.
##   GroundContact.build(world)   # after the flora, the terrain and the clutter: sets the rock material's maps
const Flora = preload("res://scripts/nordic/flora.gd")
const Materials = preload("res://scripts/nordic/materials.gd")

## Metres a pixel, over the islands and along the scree.
const CELL := 0.125
const SCREE_AREA := Rect2(-108.0, -150.0, 22.0, 300.0)
## What each plant does to the ground under it: [contact (0..1, how dark at its root), reach (a share of the plant's
## half spread over which its shade fades out), heath (0..1, how much of the heath's carpet it is), heather (0..1, its
## share of heather's colour)]. A plant not listed (lichen, reindeer lichen, litter, stones) leaves the ground alone.
const PLANTS := {
	"heather": [0.55, 1.0, 1.0, 1.0],
	"crowberry": [0.3, 1.0, 1.0, 0.0],
	"lingonberry": [0.25, 1.0, 0.8, 0.0],
	"dwarfbirch": [0.5, 0.9, 0.7, 0.35],
	"grass": [0.72, 1.05, 0.0, 0.0],
	"hairgrass": [0.55, 1.0, 0.0, 0.0],
	"sedge": [0.62, 1.0, 0.0, 0.0],
	"fern": [0.45, 0.8, 0.0, 0.0],
	"bilberry": [0.45, 0.9, 0.15, 0.0],
	"juniper": [0.75, 0.85, 0.2, 0.0],
	"fireweed": [0.45, 0.6, 0.0, 0.0],
	"yarrow": [0.35, 0.7, 0.0, 0.0],
}
## How much wider than the plant the heath's carpet reaches (a cushion's plants overlap into one).
const HEATH_REACH := 1.1
## A tree's foot: its shade reaches this far beyond its trunk (m) at this strength.
const ROOT_REACH := 0.75
const ROOT_CONTACT := 0.45
## A scree stone's shade at its foot: this much of its radius beyond it, at this strength.
const STONE_REACH := 0.9
const STONE_CONTACT := 0.75

## Builds both maps from what `world` holds and sets them on the land's rock material. Returns {"cover": Image,
## "scree": Image} (for the tests).
static func build(world: Node3D) -> Dictionary:
	var started := Time.get_ticks_msec()
	var flora := world.get_node_or_null("Flora")
	var instances: Dictionary = flora.get_meta("instances", {}) if flora else {}
	var cover := cover_image(instances)
	var clutter: GDScript = load("res://scripts/nordic/clutter.gd")
	var scree := scree_image(clutter.scree_laid)
	var material := Materials.rock()
	var area := Flora.ISLANDS_AREA
	material.set_shader_parameter("cover_map", ImageTexture.create_from_image(cover))
	material.set_shader_parameter("cover_rect", Vector4(area.position.x, area.position.y, area.size.x, area.size.y))
	material.set_shader_parameter("scree_map", ImageTexture.create_from_image(scree))
	material.set_shader_parameter("scree_rect", Vector4(SCREE_AREA.position.x, SCREE_AREA.position.y, SCREE_AREA.size.x, SCREE_AREA.size.y))
	print("Nordic ground contact: %dx%d cover map, %dx%d scree map (%d stones), %d ms." % [cover.get_width(), cover.get_height(),
		scree.get_width(), scree.get_height(), clutter.scree_laid.size(), Time.get_ticks_msec() - started])
	return {"cover": cover, "scree": scree}

## The cover map (r contact, g heath, b heather's share of it, a 1) from Flora's placements.
static func cover_image(instances: Dictionary) -> Image:
	var map := _Map.new(Flora.ISLANDS_AREA)
	for variant: String in instances:
		var floats: PackedFloat32Array = instances[variant]
		if Flora.TREES.has(variant):
			var spec: Dictionary = Flora.TREES[variant]
			var ratio := maxf(Flora.model_height(variant) / float(spec["height"]), 0.5)
			for start in range(0, floats.size(), Flora.INSTANCE_FLOATS):
				var scale := Vector3(floats[start], floats[start + 4], floats[start + 8]).length()
				var trunk := float(spec["trunk"]) * scale * ratio
				map.splat(Vector2(floats[start + 3], floats[start + 11]), trunk * 0.6, trunk + ROOT_REACH, ROOT_CONTACT)
			continue
		if not PLANTS.has(variant):
			continue
		var look: Array = PLANTS[variant]
		var plant: Dictionary = Flora.PLANTS[variant]
		var ratio := Flora.model_height(variant) / float(plant["height"])
		for start in range(0, floats.size(), Flora.INSTANCE_FLOATS):
			# The plant's own spread on the ground: its table's spread at the size it was placed (its x and z scale).
			var across := (Vector2(floats[start], floats[start + 8]).length() + Vector2(floats[start + 2], floats[start + 10]).length()) * 0.5
			var radius := float(plant["spread"]) * 0.5 * across * ratio
			var reach := radius * float(look[1])
			map.splat(Vector2(floats[start + 3], floats[start + 11]), reach * 0.3, reach, float(look[0]), float(look[2]),
				float(look[3]), radius * HEATH_REACH)
	var bytes := PackedByteArray()
	bytes.resize(map.width * map.height * 4)
	for k in map.width * map.height:
		var weight := map.heath_weight[k]
		bytes[k * 4] = clampi(roundi(map.contact[k] * 255.0), 0, 255)
		bytes[k * 4 + 1] = clampi(roundi(map.heath[k] * 255.0), 0, 255)
		bytes[k * 4 + 2] = clampi(roundi(map.heather[k] / weight * 255.0), 0, 255) if weight > 0.001 else 0
		bytes[k * 4 + 3] = 255
	var image := Image.create_from_data(map.width, map.height, false, Image.FORMAT_RGBA8, bytes)
	image.generate_mipmaps()
	return image

## The scree map (r the shade at the stones' feet) from the stones as laid (x, z, radius).
static func scree_image(stones: Array[Vector3]) -> Image:
	var map := _Map.new(SCREE_AREA)
	for stone: Vector3 in stones:
		var r := stone.z
		map.splat(Vector2(stone.x, stone.y), r * 0.7, r * (1.0 + STONE_REACH) + 0.04, STONE_CONTACT * clampf(r / 0.12, 0.35, 1.0))
	var bytes := PackedByteArray()
	bytes.resize(map.width * map.height)
	for k in map.width * map.height:
		bytes[k] = clampi(roundi(map.contact[k] * 255.0), 0, 255)
	var image := Image.create_from_data(map.width, map.height, false, Image.FORMAT_L8, bytes)
	image.generate_mipmaps()
	return image

## A map being splatted: per pixel the shade (combined as 1 - (1 - a)(1 - b)), the heath's carpet (the same), and the
## carpet's weights in all and heather's (for heather's share).
class _Map:
	extends RefCounted
	var area: Rect2
	var width: int
	var height: int
	var contact := PackedFloat32Array()
	var heath := PackedFloat32Array()
	var heath_weight := PackedFloat32Array()
	var heather := PackedFloat32Array()

	func _init(rect: Rect2) -> void:
		area = rect
		width = roundi(rect.size.x / CELL)
		height = roundi(rect.size.y / CELL)
		contact.resize(width * height)
		heath.resize(width * height)
		heath_weight.resize(width * height)
		heather.resize(width * height)

	## Lays one plant (or tree foot, or stone) at `at`: its shade `strength` within `inner` m, fading out by `outer`;
	## and, with `heath_amount` over 0, the heath's carpet out to `heath_reach`, `heather_amount` of it heather.
	func splat(at: Vector2, inner: float, outer: float, strength: float, heath_amount: float = 0.0,
			heather_amount: float = 0.0, heath_reach: float = 0.0) -> void:
		var reach := maxf(outer, heath_reach if heath_amount > 0.0 else 0.0)
		var i0 := maxi(floori((at.x - reach - area.position.x) / CELL), 0)
		var i1 := mini(ceili((at.x + reach - area.position.x) / CELL), width - 1)
		var j0 := maxi(floori((at.y - reach - area.position.y) / CELL), 0)
		var j1 := mini(ceili((at.y + reach - area.position.y) / CELL), height - 1)
		for j in range(j0, j1 + 1):
			var z := area.position.y + (j + 0.5) * CELL
			for i in range(i0, i1 + 1):
				var d := Vector2(area.position.x + (i + 0.5) * CELL, z).distance_to(at)
				if d > reach:
					continue
				var k := j * width + i
				if d < outer:
					contact[k] = 1.0 - (1.0 - contact[k]) * (1.0 - strength * (1.0 - smoothstep(inner, outer, d)))
				if heath_amount > 0.0 and d < heath_reach:
					var h := heath_amount * (1.0 - smoothstep(heath_reach * 0.45, heath_reach, d))
					heath[k] = 1.0 - (1.0 - heath[k]) * (1.0 - h)
					heath_weight[k] += h
					heather[k] += h * heather_amount
