extends RefCounted
## Bake-time: the Nordic world's land as one height field, from Layout's plan: granite whalebacks for the islands, the
## fjord's cliff in the west with its talus and the waterfall's pool, and the sea floor between. Then the ground is
## shaped for what stands on it: level pads under the buildings, decks, the landing and the ledge, gentle clearings
## for the future plots, the boardwalks' beds on land (cut and filled to keep each deck just over the rock), and the
## stair's flights cut into the cliff, each strip at its flight's height.
##
## The field is built once per bake (field()) and read by every other module (height_at, normal_at), so trees,
## posts and stairs stand on the ground that is drawn. It is drawn in CHUNK-metre tiles (shaders/nordic_rock.gdshader,
## triplanar; deep sea floor nobody can see is left out) with a trimesh collider each where anyone could stand or
## bump into it. Vertex colours carry masks for the shader: r crevices (moss), g soil (forest floor), b clearings and
## paths, a the cliff.
const Layout = preload("res://scripts/nordic/layout.gd")
const Fjord = preload("res://scripts/nordic/fjord.gd")
const Mesher = preload("res://scripts/nordic/mesher.gd")

## The field's extent (x, z) and spacing. It reaches well past the walkable world so the cliff and the sea floor run
## on behind the edges of every view; the far mountains (backdrop.gd) carry on from there.
const AREA := Rect2(-176.0, -150.0, 288.0, 300.0)
const STEP := 0.5
const CHUNK := 32.0
const SEA_FLOOR := -14.0
## Chunks wholly deeper than this are not drawn (the sea is opaque by then) and have no collider.
const DRAWN_BELOW := -4.0
## Chunks wholly higher than this have no collider: nobody can get up there.
const COLLIDE_ABOVE := 48.0

static var _field: Field

## Where the cliff's foot is at `z` (scripts/nordic/fjord.gd: the wall is drawn there).
static func cliff_foot(z: float) -> float:
	return Fjord.foot(z)

## How far (m, horizontally) the cliff stands back from its foot to its rim at `z`.
static func cliff_band(z: float) -> float:
	return Fjord.setback(z)

class Field:
	extends RefCounted
	var width := 0
	var depth := 0
	var heights := PackedFloat32Array()
	## Masks per sample: crevice (moss), soil, clearing/path, cliff.
	var masks := PackedColorArray()
	## More per sample: x scree (loose rock at the wall's foot), y the falls' spray (wet rock).
	var extra := PackedVector2Array()
	## 1 where the fjord's wall (fjord.gd) is drawn over the ground, which is then not drawn itself.
	var covered := PackedByteArray()
	## Where the wall's face is drawn: the ground under it (the scree or the sea floor running on under the rock), at
	## which the ground is drawn there, so a ground triangle reaching under the wall stays under it.
	var under := PackedFloat32Array()
	## The footpaths (0..1 across their width): gravel in the shader (UV2 y).
	var path := PackedFloat32Array()
	## Painted when the ground is drawn (build()), from what stands on it: fallen needles under the trees' crowns (UV2
	## x), and the darkening and moss where a rock, a wall or a deck meets the ground (added to the crevices' mask).
	var litter := PackedFloat32Array()
	var contact := PackedFloat32Array()
	## Under a building's floor and its decks (0..1): dry, shaded ground (the shader's UV y, negative).
	var shelter := PackedFloat32Array()

	func index(i: int, j: int) -> int:
		return clampi(j, 0, depth - 1) * width + clampi(i, 0, width - 1)

	func at(i: int, j: int) -> float:
		return heights[index(i, j)]

	## The height the ground is drawn at (under the wall's face where that is drawn over it).
	func drawn_at(i: int, j: int) -> float:
		var k := index(i, j)
		return minf(heights[k], under[k]) if covered[k] else heights[k]

	func sample(x: float, z: float) -> float:
		var fx := (x - AREA.position.x) / STEP
		var fz := (z - AREA.position.y) / STEP
		var i := floori(fx)
		var j := floori(fz)
		var tx := fx - i
		var tz := fz - j
		# The two triangles each quad is drawn as (a-b-d and b-c-d with the diagonal from b to d), so a point is on
		# the drawn surface exactly.
		var a := at(i, j)
		var b := at(i + 1, j)
		var c := at(i + 1, j + 1)
		var d := at(i, j + 1)
		if tx + tz <= 1.0:
			return a + (b - a) * tx + (d - a) * tz
		return c + (d - c) * (1.0 - tx) + (b - c) * (1.0 - tz)

	func normal(x: float, z: float) -> Vector3:
		var e := STEP
		return Vector3(sample(x - e, z) - sample(x + e, z), 2.0 * e, sample(x, z - e) - sample(x, z + e)).normalized()

## The ground's height at (x, z), as drawn and collided.
static func height_at(x: float, z: float) -> float:
	return field().sample(x, z)

static func normal_at(x: float, z: float) -> Vector3:
	return field().normal(x, z)

static func clear_caches() -> void:
	_field = null
	Fjord.clear_caches()

static func field() -> Field:
	if _field == null:
		_field = _make()
	return _field

# ---- noise ---------------------------------------------------------------------------------------------------------

## A noise sampled over the whole field at once (native code: a few hundred thousand samples in milliseconds), as
## floats in about -1..1, one per sample, row by row.
static func _noise_grid(noise: FastNoiseLite, per_metre: float, width: int, depth: int) -> PackedFloat32Array:
	noise.frequency = per_metre * STEP
	noise.offset = Vector3(AREA.position.x / STEP, AREA.position.y / STEP, 0.0)
	var image := noise.get_image(width, depth, false, false, false)
	if image.get_format() != Image.FORMAT_RF:
		image.convert(Image.FORMAT_RF)
	return image.get_data().to_float32_array()

static func _simplex(seed_value: int, octaves: int = 1) -> FastNoiseLite:
	var noise := FastNoiseLite.new()
	noise.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	noise.seed = seed_value
	if octaves > 1:
		noise.fractal_type = FastNoiseLite.FRACTAL_FBM
		noise.fractal_octaves = octaves
		noise.fractal_gain = 0.5
	else:
		noise.fractal_type = FastNoiseLite.FRACTAL_NONE
	return noise

## A value per cell (-1..1): blocks of rock, each standing a little higher or lower than the next.
static func _cell_values(seed_value: int) -> FastNoiseLite:
	var noise := _cells(seed_value)
	noise.cellular_return_type = FastNoiseLite.RETURN_CELL_VALUE
	noise.domain_warp_amplitude = 2.0
	return noise

## Granite's joints: cells with cracks between them (0 on a crack, about 1 well inside a cell).
static func _cells(seed_value: int) -> FastNoiseLite:
	var noise := FastNoiseLite.new()
	noise.noise_type = FastNoiseLite.TYPE_CELLULAR
	noise.seed = seed_value
	noise.fractal_type = FastNoiseLite.FRACTAL_NONE
	noise.cellular_distance_function = FastNoiseLite.DISTANCE_EUCLIDEAN
	noise.cellular_return_type = FastNoiseLite.RETURN_DISTANCE2_SUB
	noise.cellular_jitter = 1.0
	noise.domain_warp_enabled = true
	noise.domain_warp_type = FastNoiseLite.DOMAIN_WARP_SIMPLEX
	noise.domain_warp_amplitude = 6.0
	noise.domain_warp_frequency = 0.02
	return noise

# ---- the field -----------------------------------------------------------------------------------------------------

static func _make() -> Field:
	var started := Time.get_ticks_msec()
	var f := Field.new()
	f.width = int(AREA.size.x / STEP) + 1
	f.depth = int(AREA.size.y / STEP) + 1
	var count := f.width * f.depth
	var shape := _noise_grid(_simplex(5, 3), 1.0 / 28.0, f.width, f.depth)
	var lumps := _noise_grid(_simplex(7, 4), 1.0 / 11.0, f.width, f.depth)
	var fine := _noise_grid(_simplex(9, 2), 1.0 / 2.6, f.width, f.depth)
	var joints := _noise_grid(_cells(13), 1.0 / 7.5, f.width, f.depth)
	var slabs := _noise_grid(_cells(17), 1.0 / 19.0, f.width, f.depth)
	var crag := _noise_grid(_simplex(19, 4), 1.0 / 9.0, f.width, f.depth)
	# Blocks the shore has broken into: one value per cell.
	var blocks := _noise_grid(_cell_values(15), 1.0 / 3.2, f.width, f.depth)
	# Bigger blocks along the joints, which the ice plucked from the islands' lee ends (and left standing or not).
	var plucks := _noise_grid(_cell_values(16), 1.0 / 6.5, f.width, f.depth)
	f.heights.resize(count)
	f.masks.resize(count)
	f.extra.resize(count)
	f.covered.resize(count)
	f.under.resize(count)
	f.path.resize(count)
	# The sea floor everywhere, and in the west the fjord's wall (fjord.gd): the rock's top wherever the wall is
	# drawn (a little behind its face, so the face is what shows), the land on top beyond its rim, and the scree
	# fallen to its foot.
	var cliff_columns := _column(Layout.CLIFF_FOOT + 30.0)
	for j in f.depth:
		var z := AREA.position.y + j * STEP
		var wall := Fjord.column(z)
		var scree_top := wall.scree
		var scree_x := wall.face_x(scree_top)
		var crown := Fjord.crown_depth(z) - 0.25
		for i in f.width:
			var k := j * f.width + i
			var h := SEA_FLOOR + 1.5 * lumps[k]
			var cliff := 0.0
			var crevice := 0.0
			var loose := 0.0
			if i <= cliff_columns:
				var x := AREA.position.x + i * STEP
				var top := wall.rock_top(x)
				if top == INF:
					var back := wall.top_x - x
					# A gully's notch going back into the land is broken rock, not a smooth ramp.
					var notch := Fjord.gully(z).x * (1.0 - smoothstep(10.0, 34.0, back))
					h = Fjord.plateau(z, back, wall.top) + (0.3 * lumps[k] + notch * (1.8 * crag[k] - 0.9 * joints[k])) * smoothstep(2.0, 8.0, back)
					crevice = notch * 0.5
					if back < crown:
						f.covered[k] = 1
						f.under[k] = h
					cliff = 1.0 - smoothstep(0.0, 5.0, back)
				else:
					# Scree: loose rock lying against the face up to its top, falling away at its angle of rest.
					var talus := scree_top - 0.78 * (x - scree_x) + 0.5 * lumps[k] + 0.35 * crag[k]
					if talus > h:
						h = talus
						loose = 1.0
						crevice = 0.35
					if top > h + 0.25:
						f.covered[k] = 1
						f.under[k] = minf(h, scree_top + 0.5)
						cliff = 1.0
						h = top - Fjord.RECESS * smoothstep(0.3, 2.0, top - h)
			f.heights[k] = h
			f.masks[k] = Color(crevice, 0.0, 0.0, cliff)
			f.extra[k] = Vector2(loose, 0.0)
	# Under the stair cut into the face the ground is the stair's own bench, a little under its steps: the rock that
	# leans out over its lanes (fjord.gd) is drawn, but nobody stands on it.
	var stair := Layout.stair_area().grow(0.5)
	for j in range(_row(stair.position.y), _row(stair.end.y) + 1):
		for i in range(_column(stair.position.x), _column(stair.end.x) + 1):
			var level := Layout.stair_floor(AREA.position.x + i * STEP, AREA.position.y + j * STEP)
			if level > -INF:
				var k := j * f.width + i
				f.heights[k] = minf(f.heights[k], level - 0.3)
	# The islands, each hump over its own bounds only: glacial whalebacks, smooth where the ice rode up them and
	# plucked where it left them (_whaleback).
	for spec: Dictionary in _island_specs():
		var bounds: Rect2 = spec["bounds"]
		# Sheet joints: the granite peels in layers parallel to its back, so its lower slopes step down to the sea
		# in slabs, each island's layers a little thicker or thinner and dipping their own way; on the lee the layers
		# are thick, the blocks the ice plucked out of them.
		var layer: float = spec["layer"]
		var dip: Vector2 = spec["dip"]
		for j in range(_row(bounds.position.y), _row(bounds.end.y) + 1):
			var z := AREA.position.y + j * STEP
			for i in range(_column(bounds.position.x), _column(bounds.end.x) + 1):
				var x := AREA.position.x + i * STEP
				var k := j * f.width + i
				var plucked := maxf(plucks[k], 0.0)
				var hump := _whaleback(spec, x, z, shape[k] + 0.45 * lumps[k], plucked)
				var ih := hump.x
				var d := hump.y
				var lee := hump.z
				# Granite joints: a crack where the cell value is near zero, softened over a metre; rock detail
				# everywhere near the island, boulders and cracks through the shore too. The ice ground the stoss side
				# smooth: less of it there than on the plucked lee.
				var crack := 1.0 - smoothstep(0.0, 0.16, joints[k])
				var big_crack := 1.0 - smoothstep(0.0, 0.1, slabs[k])
				var rough: float = spec["rough"] * (1.0 - smoothstep(1.15, 1.45, d))
				var grain := lerpf(0.55, 1.2, lee)
				# Small joints only in some stretches of rock, so they never make a regular net.
				crack *= smoothstep(0.0, 0.5, crag[k] + 0.2)
				var detail := 0.6 * lumps[k] * grain + 0.14 * fine[k] - 0.3 * crack - 0.55 * big_crack
				ih += detail * rough * (0.6 + 0.6 * smoothstep(0.2, 0.9, d))
				# The lee's blocks stand a little proud or sunk of each other; and everywhere the granite is jointed into
				# blocks a pace or two across, each a little proud of or sunk below the next, so even the ice-smoothed rock
				# is broken, not a slab.
				var edge := smoothstep(0.45, 0.95, d) * (1.0 - smoothstep(1.05, 1.25, d))
				ih += (plucks[k] * 0.55 + blocks[k] * 0.2) * lee * edge * rough
				ih += (blocks[k] * 0.16 + plucks[k] * 0.22 * (1.0 - lee)) * smoothstep(0.1, 0.5, d) * (1.0 - smoothstep(1.05, 1.25, d)) * rough
				var layered := smoothstep(0.35, 0.75, d) * (1.0 - smoothstep(1.08, 1.25, d)) * (1.0 - smoothstep(2.6, 4.2, ih) * (1.0 - lee))
				layered *= lerpf(smoothstep(-0.3, 0.3, crag[k] + 0.25), 1.0, lee) * rough
				if layered > 0.0:
					var thick := layer * lerpf(1.0, 1.8, lee)
					var warp := 0.5 * lumps[k] + x * dip.x + z * dip.y
					var t := (ih + warp) / thick
					var whole := floorf(t)
					var stepped := (whole + smoothstep(lerpf(0.6, 0.8, lee), 0.94, t - whole)) * thick - warp
					ih = lerpf(ih, stepped, layered)
				# At the waterline the slabs are broken into blocks, jumbled a little.
				ih += blocks[k] * 0.32 * smoothstep(0.75, 0.97, d) * (1.0 - smoothstep(1.12, 1.3, d)) * rough
				if ih > f.heights[k]:
					f.heights[k] = ih
					f.covered[k] = 0
					var mask := f.masks[k]
					mask.r = clampf((crack * 0.7 + big_crack * 0.8) * rough, 0.0, 1.0)
					f.masks[k] = mask
	_shape_ground(f)
	_paint_masks(f)
	print("Nordic terrain: %dx%d samples in %d ms." % [f.width, f.depth, Time.get_ticks_msec() - started])
	return f

## Each island's humps with what the field needs: where each reaches the sea floor (bounds), which way the ice rode
## over it (`along`, toward its lee), its size and how its rock is layered.
static func _island_specs() -> Array:
	var specs := []
	for island: Dictionary in Layout.ISLANDS:
		var seed_value: int = island["seed"]
		var humps: Array = island["humps"]
		for index in humps.size():
			var hump: Array = humps[index]
			var centre := Vector2(hump[0], hump[1])
			var length: float = hump[2]
			var width: float = hump[3]
			var bearing := deg_to_rad(Layout.ICE + (float(hump[5]) if hump.size() > 5 else 0.0))
			# No two alike: how far toward its lee end its crest stands, and how blunt that end is.
			var lean := fposmod(seed_value * 0.7548 + index * 0.5698, 1.0)
			var asymmetry := lerpf(0.15, 0.42, lean)
			# Its stoss side reaches out 1 + asymmetry times its half length, and the sea floor falls away beyond it.
			var reach: float = length * (1.0 + asymmetry) * 1.9 + 8.0
			specs.append({"centre": centre, "length": length, "width": width, "height": float(hump[4]),
				"along": Vector2(sin(bearing), -cos(bearing)), "rough": island["rough"], "pluck": island.get("pluck", 1.0),
				"stoss": 1.0 + asymmetry, "lee": 1.0 - asymmetry, "blunt": lerpf(2.6, 3.6, fposmod(lean * 3.3, 1.0)),
				"mean": (length + width) * 0.5,
				"layer": 0.7 + 0.5 * fposmod(seed_value * 0.618, 1.0),
				"dip": Vector2(cos(seed_value * 2.4), sin(seed_value * 2.4)) * 0.035,
				"bounds": Rect2(centre - Vector2(reach, reach), Vector2(reach, reach) * 2.0)})
	return specs

## One hump of an island: a glacial whaleback (a roche moutonnée), long along the way the ice moved (Layout.ICE, north-
## west to south-east). On its stoss side, where the ice rode up it, it rises smooth and convex from a long low tail,
## a streamlined end; past its crest, which stands toward the lee end, where the ice left it and plucked blocks out
## along the joints, it is blunt and flat-topped and breaks off steep, its shore bitten into by the missing blocks
## (`plucked`, 0..1 for the joint block at the point). `wobble` (-1..1) makes the shore wander. Returns its height
## over the sea (under the sea beyond its shore), the distance measure (0 on its crest, 1 on its shore) and how far
## onto its lee the point is (0..1).
static func _whaleback(spec: Dictionary, x: float, z: float, wobble: float, plucked: float) -> Vector3:
	var offset := Vector2(x, z) - (spec["centre"] as Vector2)
	var along: Vector2 = spec["along"]
	var u := offset.dot(along)
	var v := offset.dot(Vector2(-along.y, along.x))
	var length: float = spec["length"]
	var lee := smoothstep(-0.3, 0.3, u / length)
	var pu := absf(u) / (length * float(spec["stoss"] if u < 0.0 else spec["lee"]))
	var pv := absf(v) / float(spec["width"])
	# Round at the streamlined stoss end, blunt (near square) at the lee end.
	var p := lerpf(2.0, float(spec["blunt"]), lee)
	var d := pow(pow(pu, p) + pow(pv, p), 1.0 / p)
	d *= 1.0 + 0.24 * wobble + 0.6 * lee * plucked * float(spec["pluck"])
	var top: float = spec["height"]
	# Its foot: the sea's surface, or for a reef that barely breaks it (or doesn't), a little under its crest.
	var foot := minf(0.0, top - 0.8)
	var h: float
	if d < 1.0:
		var stoss := pow(1.0 - d * d, 0.75)
		var steep := pow(1.0 - pow(d, 4.0), 0.5)
		h = foot + (top - foot) * lerpf(stoss, steep, lee)
	else:
		# Under the sea the stoss slope runs out long and gentle; the lee drops away.
		h = maxf(SEA_FLOOR, foot - (d - 1.0) * float(spec["mean"]) * lerpf(0.75, 1.4, lee))
	return Vector3(h, d, lee)

# ---- shaping the ground for what stands on it ---------------------------------------------------------------------

## A level area: `rect` in the frame of `xform` (its x, z), the ground brought to `level` within it and blended back
## to the land over `blend` metres. `cut_only` only lowers the ground (a notch in a cliff), `soften` smooths what
## detail is left (0 keeps the rock, 1 makes it level).
static func _pad(f: Field, xform: Transform2D, rect: Rect2, level: float, blend: float, soften: float = 1.0, cut_only: bool = false) -> void:
	var inverse := xform.affine_inverse()
	var corners := [rect.position, rect.position + Vector2(rect.size.x, 0), rect.end, rect.position + Vector2(0, rect.size.y)]
	var box := Rect2(xform * corners[0], Vector2.ZERO)
	for corner: Vector2 in corners:
		box = box.expand(xform * corner)
	box = box.grow(blend + STEP)
	for j in range(_row(box.position.y), _row(box.end.y) + 1):
		for i in range(_column(box.position.x), _column(box.end.x) + 1):
			var world := Vector2(AREA.position.x + i * STEP, AREA.position.y + j * STEP)
			var local := inverse * world
			var outside := Vector2(maxf(maxf(rect.position.x - local.x, local.x - rect.end.x), 0.0),
				maxf(maxf(rect.position.y - local.y, local.y - rect.end.y), 0.0)).length()
			if outside > blend:
				continue
			var w := 1.0 - smoothstep(0.0, blend, outside)
			var k := f.index(i, j)
			var h := f.heights[k]
			var target := lerpf(h, level, soften)
			if cut_only:
				target = minf(h, target)
			f.heights[k] = lerpf(h, target, w)

static func _column(x: float) -> int:
	return clampi(int(floor((x - AREA.position.x) / STEP)), 0, int(AREA.size.x / STEP))

static func _row(z: float) -> int:
	return clampi(int(floor((z - AREA.position.y) / STEP)), 0, int(AREA.size.y / STEP))

static func _frame(at: Vector3, facing: float) -> Transform2D:
	# The building's local x and z on the ground: local -Z is its front (Layout.front).
	var basis := Layout.facing_basis(facing)
	var x := basis * Vector3.RIGHT
	var z := basis * Vector3.BACK
	return Transform2D(Vector2(x.x, x.z), Vector2(z.x, z.z), Vector2(at.x, at.z))

## The level ground under each building, in its own frame (x, z): [rect, height from its floor, blend, and true where
## it only cuts the rock down (never fills the sea up)]. The lodge's deck stairs and the hall's steps land at -0.94 and
## -0.67 (assets/nordic/buildings/README.md).
const PADS := {
	"lodge": [[Rect2(-13.5, -16.0, 31.5, 28.5), -1.0, 7.0]],
	# The hall stands on the rock of its island, not on a platform: the ground is made level (filled where it must be)
	# only under its footprint and terrace, and cut down round them, so the rock round it, and behind it, rises at once
	# and its front meets the water as the rock does (04: rock and pines round it).
	"builders_hall": [[Rect2(-16.0, -8.2, 32.0, 16.0), -0.7, 1.0], [Rect2(-17.5, -10.0, 35.0, 19.0), -0.7, 3.0, true]],
	"correspondent_post": [[Rect2(-7.5, -8.5, 12.5, 14.0), -0.45, 4.0]],
	# The Project Lab on the north plot: level under its floor and its deck, where the north path comes in.
	"lab": [[Rect2(-5.2, -5.8, 10.4, 10.4), -0.07, 3.0]],
	# The Workshop on the south-west plot: the knoll's crown cut down only inside its walls (the rock round
	# them left as it is, rising against the south wall, falling away from the north and the west, where the walls go on
	# down to it), and its deck on level ground where the path comes in.
	"claude_code": [[Rect2(-3.7, -3.9, 7.4, 9.5), -0.07, 0.6, true], [Rect2(-3.7, -6.0, 7.4, 2.3), -0.07, 2.0]],
	# The council hall on its islet (DECISIONS 191): level under its walls, its stoa and the rock before its steps, and
	# cut down round them, so the rock behind it rises at once.
	"council_hall": [[Rect2(-13.9, -10.8, 27.8, 24.6), -0.07, 2.5], [Rect2(-14.8, -11.5, 29.6, 26.2), -0.07, 2.5, true]],
}

static func _shape_ground(f: Field) -> void:
	var identity := Transform2D.IDENTITY
	# The falls' pool at the cliff's foot, and the notch in the rim its river comes through.
	var pool := Layout.FALLS_FOOT
	_pad(f, identity, Rect2(pool.x - 5.0, pool.z - 6.0, 10.0, 12.0), -2.5, 4.0, 1.0, true)
	# A low rock shelf between the landing and the falls' pool, so the falls are seen from the landing.
	_pad(f, identity, Rect2(pool.x - 1.0, Layout.LANDING.end.y, 12.0, pool.z - 6.0 - Layout.LANDING.end.y), 0.6, 4.0, 1.0, true)
	var lip := Layout.FALLS_TOP
	_pad(f, identity, Rect2(lip.x - 40.0, lip.z - Layout.FALLS_WIDTH * 0.5, 40.5, Layout.FALLS_WIDTH), lip.y - 0.6, 5.0, 1.0, true)
	# Each building on level ground at the foot of its steps, its walls and posts going down into it (W2's models
	# reach 1.2 to 2.2 m under their floors): the lodge with its deck, the hall with its terrace, the post with its deck.
	for label: String in PADS:
		var spec: Dictionary = Layout.BUILDINGS[label]
		for pad: Array in PADS[label]:
			_pad(f, _frame(spec["at"], spec["facing"]), pad[0], (spec["at"] as Vector3).y + float(pad[1]), pad[2], 1.0,
				pad.size() > 3 and pad[3])
	# The draft islet's bare rock, levelled a little where formwork would stand.
	_pad(f, identity, Layout.DRAFT["pad"], Layout.DRAFT["level"], 4.0, 0.7)
	# Where the formwork would stand (W2's formwork.glb, about 10 by 9 m), dead level, so its props and boards stand on
	# the rock all round when it shows.
	var formwork: Dictionary = Layout.DRAFT["formwork"]
	_pad(f, _frame(formwork["at"], formwork["facing"]), Rect2(-5.4, -4.4, 11.6, 9.8), Layout.DRAFT["level"], 1.8, 1.0)
	# The future plots: clearings, eased toward their own middle's height.
	for plot: Dictionary in Layout.PLOTS:
		if plot.has("used_by"):
			continue  # its building's pad (PADS) levels it
		var centre: Vector2 = plot["centre"]
		var size: Vector2 = plot["size"]
		var level := f.sample(centre.x, centre.y)
		_pad(f, Transform2D(deg_to_rad(plot["turn"]), centre), Rect2(-size * 0.5, size), level, 5.0, 0.75)
	# The rock graded up to the boardwalks' abutments, a step under their far edge (Layout.ABUTMENTS), then the
	# boardwalks' beds on land, then the footpaths graded over them into the plots they lead to, then the landing, the
	# stair and the ledge on the cliff.
	for entry: Array in Layout.ABUTMENTS:
		var frame := Layout.abutment(entry)
		var x := frame.basis * Vector3.RIGHT
		var z := frame.basis * Vector3.BACK
		var flat := Transform2D(Vector2(x.x, x.z), Vector2(z.x, z.z), Vector2(frame.origin.x, frame.origin.z))
		_pad(f, flat, Rect2(-Layout.DECK_WIDTH * 0.5 - 0.3, -Layout.ABUTMENT_OUT - 1.4, Layout.DECK_WIDTH + 0.6, 1.4),
			frame.origin.y - ABUTMENT_STEP, 2.6, 0.9)
	for route: Array in Layout.BOARDWALKS.values():
		_bed(f, route)
	for route: Array in Layout.PATHS.values():
		_path(f, route)
	# The landing at the cliff's foot, where the stair starts, then the ledge cut into the face at the stair's top: the
	# rock's spur under it already comes to its level (fjord.gd), so it only cuts (filling would raise the ground beside
	# it, out over the landing, into a sheer wall).
	_pad(f, identity, Layout.LANDING, Layout.LANDING_Y - 0.2, 3.0)
	_pad(f, identity, Layout.LEDGE, Layout.LEDGE_Y - 0.2, 0.5, 1.0, true)

## The rock beyond an abutment comes up to this far under the deck: a low step off the concrete onto it.
const ABUTMENT_STEP := 0.12

## Under a boardwalk on land the rock is cut to keep 0.3 m under the deck and filled to no more than 0.45 m under it,
## so its chamfered edges (boardwalks.gd) meet the ground and anyone can step on and off; over water it stays as it is.
static func _bed(f: Field, route: Array) -> void:
	const HALF := Layout.DECK_WIDTH * 0.5 + 0.7
	const FADE := 2.5
	var abutted := []
	for index in route.size():
		var ended := false
		for entry: Array in Layout.ABUTMENTS:
			var other: Array = Layout.BOARDWALKS[entry[0]]
			var tip: Vector3 = other[0] if int(entry[1]) == 0 else other[-1]
			ended = ended or ((index == 0 or index == route.size() - 1) and tip.is_equal_approx(route[index]))
		abutted.append(ended)
	for index in route.size() - 1:
		var a: Vector3 = route[index]
		var b: Vector3 = route[index + 1]
		var a2 := Vector2(a.x, a.z)
		var b2 := Vector2(b.x, b.z)
		var box := Rect2(a2, Vector2.ZERO).expand(b2).grow(HALF + FADE + STEP)
		for j in range(_row(box.position.y), _row(box.end.y) + 1):
			for i in range(_column(box.position.x), _column(box.end.x) + 1):
				var p := Vector2(AREA.position.x + i * STEP, AREA.position.y + j * STEP)
				var raw := (p - a2).dot(b2 - a2) / (b2 - a2).length_squared()
				# Beyond an end that lands on an abutment the rock is graded up to it instead.
				if (raw < 0.0 and abutted[index]) or (raw > 1.0 and abutted[index + 1]):
					continue
				var along := clampf(raw, 0.0, 1.0)
				var distance := p.distance_to(a2.lerp(b2, along))
				if distance > HALF + FADE:
					continue
				var deck := lerpf(a.y, b.y, along)
				var k := f.index(i, j)
				var h := f.heights[k]
				var target := h
				if h > deck - 0.3:
					target = deck - 0.3
				elif h > 0.3 and h < deck - 0.45:
					target = deck - 0.45
				var w := 1.0 - smoothstep(HALF, HALF + FADE, distance)
				f.heights[k] = lerpf(h, target, w)

## The deck's height of the boardwalk under `p` (on its middle line, within half its width), or -INF off them all.
static func deck_height(p: Vector2) -> float:
	for route: Array in Layout.BOARDWALKS.values():
		for index in route.size() - 1:
			var a: Vector3 = route[index]
			var b: Vector3 = route[index + 1]
			var a2 := Vector2(a.x, a.z)
			var b2 := Vector2(b.x, b.z)
			var along := clampf((p - a2).dot(b2 - a2) / (b2 - a2).length_squared(), 0.0, 1.0)
			if p.distance_to(a2.lerp(b2, along)) <= Layout.DECK_WIDTH * 0.5:
				return lerpf(a.y, b.y, along)
	return -INF

## The height of the building's deck under `p` (Layout.MODEL_FLOORS, the decks and terraces), or -INF off them all.
static func model_deck_height(p: Vector2) -> float:
	for label: String in Layout.MODEL_FLOORS:
		var spec: Dictionary = Layout.BUILDINGS[label]
		var local := _frame(spec["at"], spec["facing"]).affine_inverse() * p
		for entry: Array in Layout.MODEL_FLOORS[label]:
			if (entry[0] as Rect2).has_point(local):
				return (spec["at"] as Vector3).y + float(entry[1])
	return -INF

## Distance on the ground from (x, z) to a polyline of Vector2 points.
static func path_distance(route: Array, x: float, z: float) -> float:
	var p := Vector2(x, z)
	var best := INF
	for index in route.size() - 1:
		var a: Vector2 = route[index]
		var b: Vector2 = route[index + 1]
		var t := clampf((p - a).dot(b - a) / (b - a).length_squared(), 0.0, 1.0)
		best = minf(best, p.distance_to(a.lerp(b, t)))
	return best

## Under a footpath the rock is graded: level across, and climbing evenly from one of its points to the next (each
## point at the ground's mean height round it), so it has no cracks, steps or steep pitches to trip on. It is graded a
## little wider than it is drawn (Layout.PATH_WIDTH, as wide as a boardwalk).
static func _path(f: Field, route: Array) -> void:
	const HALF := Layout.PATH_WIDTH * 0.5 + 0.3
	const FADE := 2.2
	var levels := PackedFloat32Array()
	for point: Vector2 in route:
		var total := 0.0
		for dz in range(-2, 3):
			for dx in range(-2, 3):
				total += f.sample(point.x + dx, point.y + dz)
		levels.append(total / 25.0)
	# A path leaves a boardwalk: where it starts on one, it starts at the rock the deck's bed leaves under the deck, so
	# the way off the deck onto the path is a step down of a few centimetres, not a drop.
	var deck := deck_height(route[0])
	if deck > -INF:
		levels[0] = deck - 0.35
	# A path that ends on a building's deck (the Workshop's: its knoll falls away under the deck's front)
	# ends at the deck's pad, so the boards meet the gravel flush, whatever the rock round its end was.
	var landing := model_deck_height(route[route.size() - 1])
	if landing > -INF:
		levels[levels.size() - 1] = landing - 0.03
	var box := Rect2(route[0], Vector2.ZERO)
	for point: Vector2 in route:
		box = box.expand(point)
	box = box.grow(HALF + FADE + 1.0)
	for j in range(_row(box.position.y), _row(box.end.y) + 1):
		for i in range(_column(box.position.x), _column(box.end.x) + 1):
			var p := Vector2(AREA.position.x + i * STEP, AREA.position.y + j * STEP)
			var best := INF
			var level := 0.0
			for index in route.size() - 1:
				var a: Vector2 = route[index]
				var b: Vector2 = route[index + 1]
				var t := clampf((p - a).dot(b - a) / (b - a).length_squared(), 0.0, 1.0)
				var d := p.distance_to(a.lerp(b, t))
				if d < best:
					best = d
					level = lerpf(levels[index], levels[index + 1], t)
			if best > HALF + FADE:
				continue
			var k := f.index(i, j)
			f.heights[k] = lerpf(f.heights[k], level, 1.0 - smoothstep(HALF, HALF + FADE, best))

## Masks for the shader once the ground has its final shape: crevices (from the curvature, on top of the joints the
## field was built with), soil where it is level enough to hold some (forest floor), clearings and paths.
static func _paint_masks(f: Field) -> void:
	var heights := f.heights
	var w := f.width
	for j in range(1, f.depth - 1):
		for i in range(1, w - 1):
			var k := j * w + i
			var h := heights[k]
			if h < -3.0:
				continue
			var around := (heights[k - 1] + heights[k + 1] + heights[k - w] + heights[k + w]) * 0.25
			var concave := clampf((around - h) * 3.0, 0.0, 1.0)
			var gx := (heights[k + 1] - heights[k - 1]) / (2.0 * STEP)
			var gz := (heights[k + w] - heights[k - w]) / (2.0 * STEP)
			var slope := Vector2(gx, gz).length()
			var mask := f.masks[k]
			mask.r = clampf(mask.r + concave, 0.0, 1.0)
			# Soil gathers on level ground well above the sea, not on the cliff.
			mask.g = (1.0 - smoothstep(0.25, 0.6, slope)) * smoothstep(1.2, 3.0, h) * (1.0 - mask.a)
			f.masks[k] = mask
	for route: Array in Layout.PATHS.values():
		var box := Rect2(route[0], Vector2.ZERO)
		for point: Vector2 in route:
			box = box.expand(point)
		box = box.grow(3.0)
		var half := Layout.PATH_WIDTH * 0.5
		for j in range(_row(box.position.y), _row(box.end.y) + 1):
			for i in range(_column(box.position.x), _column(box.end.x) + 1):
				var d := path_distance(route, AREA.position.x + i * STEP, AREA.position.y + j * STEP)
				var k := f.index(i, j)
				var mask := f.masks[k]
				mask.b = maxf(mask.b, 1.0 - smoothstep(half - 0.4, half + 0.4, d))
				f.path[k] = maxf(f.path[k], 1.0 - smoothstep(half - 0.5, half + 0.3, d))
				mask.r *= smoothstep(half - 0.6, half + 0.6, d)
				f.masks[k] = mask
	# The falls' spray wets the rock round the fall and its pool (the wall's own share is in fjord.gd).
	var lip := Layout.FALLS_TOP
	var pool := Layout.FALLS_FOOT
	for j in range(_row(minf(lip.z, pool.z) - 30.0), _row(maxf(lip.z, pool.z) + 30.0) + 1):
		for i in range(_column(lip.x - 4.0), _column(pool.x + 32.0) + 1):
			var k := f.index(i, j)
			var p := Vector3(AREA.position.x + i * STEP, f.heights[k], AREA.position.y + j * STEP)
			f.extra[k] = Vector2(f.extra[k].x, Fjord.spray(p))
	for plot: Dictionary in Layout.PLOTS:
		var centre: Vector2 = plot["centre"]
		var size: Vector2 = plot["size"]
		var xform := Transform2D(deg_to_rad(plot["turn"]), centre)
		var inverse := xform.affine_inverse()
		var reach := size.length() * 0.5 + 3.0
		for j in range(_row(centre.y - reach), _row(centre.y + reach) + 1):
			for i in range(_column(centre.x - reach), _column(centre.x + reach) + 1):
				var local := inverse * Vector2(AREA.position.x + i * STEP, AREA.position.y + j * STEP)
				var outside := Vector2(maxf(absf(local.x) - size.x * 0.5, 0.0), maxf(absf(local.y) - size.y * 0.5, 0.0)).length()
				var k := f.index(i, j)
				var mask := f.masks[k]
				mask.b = maxf(mask.b, 1.0 - smoothstep(0.0, 2.5, outside))
				f.masks[k] = mask

# ---- drawing and colliding --------------------------------------------------------------------------------------------

## Draws the ground. `ground` says what stands on it, so the ground can answer (_paint_ground): `rocks`
## ([Vector3 base, radius] each), `trees` ([Vector2 trunk, crown radius] each); the buildings' footings and the
## boardwalks' beds are Layout's. Built after everything placed on the field, so it knows them.
static func build(world: Node3D, material: Material, ground: Dictionary = {}) -> Node3D:
	var f := field()
	_paint_ground(f, ground)
	var root := Node3D.new()
	root.name = "Terrain"
	world.add_child(root)
	var per_chunk := int(CHUNK / STEP)
	var drawn := 0
	var colliders := 0
	var triangles := 0
	for cj in range(0, f.depth - 1, per_chunk):
		for ci in range(0, f.width - 1, per_chunk):
			var i1 := mini(ci + per_chunk, f.width - 1)
			var j1 := mini(cj + per_chunk, f.depth - 1)
			var low := INF
			var high := -INF
			for j in range(cj, j1 + 1):
				for i in range(ci, i1 + 1):
					var h := f.at(i, j)
					low = minf(low, h)
					high = maxf(high, h)
			if high < DRAWN_BELOW:
				continue
			var arrays := _chunk_arrays(f, ci, cj, i1, j1)
			var instance := MeshInstance3D.new()
			instance.name = "Chunk_%d_%d" % [ci / per_chunk, cj / per_chunk]
			var count := (arrays[Mesh.ARRAY_INDEX] as PackedInt32Array).size()
			if count > 0:
				var mesh := ArrayMesh.new()
				mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
				mesh.surface_set_material(0, material)
				instance.mesh = Mesher.with_lods(mesh)
				drawn += 1
				triangles += count / 3
			root.add_child(instance)
			if low < COLLIDE_ABOVE and high > -3.0:
				var body := StaticBody3D.new()
				body.name = "Ground"
				var shape := CollisionShape3D.new()
				var trimesh := ConcavePolygonShape3D.new()
				trimesh.set_faces(_faces(f, ci, cj, i1, j1))
				shape.shape = trimesh
				body.add_child(shape)
				instance.add_child(body)
				colliders += 1
	print("Nordic terrain: %d chunks drawn (%d triangles), %d with colliders." % [drawn, triangles, colliders])
	return root

## Where things meet the ground, the ground answers: a dark, mossy seam round every rock's base (the rock looks set in
## the ground, not dropped on it), round each building's footing and along the boardwalks' edges on land, and fallen
## needles under the trees' crowns, thickest at the trunk (as Horizon's and Ghost of Tsushima's ground does).
static func _paint_ground(f: Field, ground: Dictionary) -> void:
	var count := f.width * f.depth
	f.contact = PackedFloat32Array()
	f.contact.resize(count)
	f.litter = PackedFloat32Array()
	f.litter.resize(count)
	f.shelter = PackedFloat32Array()
	f.shelter.resize(count)
	for rock: Array in ground.get("rocks", []):
		var base: Vector3 = rock[0]
		var radius: float = rock[1]
		var reach := radius * 1.6 + 0.45
		# Only where the ground is near the rock's base (not the sea floor under a rock standing in the water).
		_splat(f, Vector2(base.x, base.z), reach, func(k: int, d: float) -> void:
			var w := (1.0 - smoothstep(radius * 0.8, reach, d)) * (1.0 - smoothstep(0.5, 1.4, absf(f.heights[k] - base.y) - radius * 0.3))
			f.contact[k] = maxf(f.contact[k], w * 0.85))
	for tree: Array in ground.get("trees", []):
		var trunk: Vector2 = tree[0]
		var crown: float = tree[1]
		# A birch or spruce lays fewer needles than a pine, so its moss shows (flora.gd litter_of()).
		var needles: float = tree[2] if tree.size() > 2 else 1.0
		_splat(f, trunk, crown * 1.15, func(k: int, d: float) -> void:
			f.litter[k] = maxf(f.litter[k], (1.0 - smoothstep(crown * 0.25, crown * 1.15, d)) * needles)
			f.contact[k] = maxf(f.contact[k], (1.0 - smoothstep(0.25, 0.9, d)) * 0.6))
	# Where posts, footings and abutments go into the rock (Footings.feet): bedded in grit and small stones (the
	# gravel layer, UV2 y) with a ring of moss and grime round them, so each reads as set in the rock, not stood on it.
	for foot: Array in ground.get("feet", []):
		var at: Vector2 = foot[0]
		var radius: float = foot[1]
		_splat(f, at, radius + 0.7, func(k: int, d: float) -> void:
			if f.heights[k] < 0.2:
				return
			f.path[k] = maxf(f.path[k], (1.0 - smoothstep(radius * 0.4, radius + 0.25, d)) * 0.75)
			f.contact[k] = maxf(f.contact[k], (1.0 - smoothstep(radius * 0.5, radius + 0.7, d)) * 0.8))
	# The buildings' footings: a band of grime and moss along their walls and decks where they meet the ground.
	for label: String in PADS:
		var spec: Dictionary = Layout.BUILDINGS[label]
		var frame := _frame(spec["at"], spec["facing"])
		var rect: Rect2 = (PADS[label][0] as Array)[0]
		var inverse := frame.affine_inverse()
		_splat(f, frame * rect.get_center(), rect.size.length() * 0.5 + 1.6, func(k: int, _d: float) -> void:
			var local := inverse * _sample_point(f, k)
			var outside := Vector2(maxf(maxf(rect.position.x - local.x, local.x - rect.end.x), 0.0),
				maxf(maxf(rect.position.y - local.y, local.y - rect.end.y), 0.0)).length()
			f.contact[k] = maxf(f.contact[k], (1.0 - smoothstep(0.0, 1.4, outside)) * 0.75))
		# Under its floor and decks the ground is dry and shaded: no moss (the grime band stays at the drip line), but dry
		# needles blown in, pale grit and sand where nothing grows (the lodge's deck, seen from the path, had read as a
		# mossy lawn). Where the ground is well under the floor, a little in from the edges.
		var floor_y: float = (spec["at"] as Vector3).y
		var inner := rect.grow(-1.0)
		_splat(f, frame * rect.get_center(), rect.size.length() * 0.5 + 0.5, func(k: int, _d: float) -> void:
			var local := inverse * _sample_point(f, k)
			var inside := minf(minf(local.x - inner.position.x, inner.end.x - local.x), minf(local.y - inner.position.y, inner.end.y - local.y))
			var under := smoothstep(-0.6, 0.9, inside) * smoothstep(0.25, 0.6, floor_y - f.heights[k])
			if under <= 0.0:
				return
			f.shelter[k] = maxf(f.shelter[k], under)
			f.contact[k] = lerpf(f.contact[k], 0.1, under)
			f.path[k] = maxf(f.path[k], under * 0.4)
			f.litter[k] = maxf(f.litter[k], under * 0.7))
	# The boardwalks' edges where they run over land.
	for route: Array in Layout.BOARDWALKS.values():
		for index in route.size() - 1:
			var a: Vector3 = route[index]
			var b: Vector3 = route[index + 1]
			var a2 := Vector2(a.x, a.z)
			var b2 := Vector2(b.x, b.z)
			var steps := maxi(1, ceili(a2.distance_to(b2) / 2.0))
			for step in steps + 1:
				var t := float(step) / steps
				_splat(f, a2.lerp(b2, t), Layout.DECK_WIDTH * 0.5 + 1.4, func(k: int, _d: float) -> void:
					var p := _sample_point(f, k)
					var along := clampf((p - a2).dot(b2 - a2) / (b2 - a2).length_squared(), 0.0, 1.0)
					var d := p.distance_to(a2.lerp(b2, along))
					var w := 1.0 - smoothstep(Layout.DECK_WIDTH * 0.5 - 0.2, Layout.DECK_WIDTH * 0.5 + 1.0, d)
					w *= 1.0 - smoothstep(0.5, 1.0, lerpf(a.y, b.y, along) - f.heights[k])
					w *= smoothstep(0.3, 0.8, f.heights[k])
					f.contact[k] = maxf(f.contact[k], w * 0.7))

static func _sample_point(f: Field, k: int) -> Vector2:
	return Vector2(AREA.position.x + (k % f.width) * STEP, AREA.position.y + (k / f.width) * STEP)

## Calls `paint(k, distance)` for every sample within `reach` of `centre`.
static func _splat(f: Field, centre: Vector2, reach: float, paint: Callable) -> void:
	for j in range(_row(centre.y - reach), _row(centre.y + reach) + 1):
		for i in range(_column(centre.x - reach), _column(centre.x + reach) + 1):
			var d := Vector2(AREA.position.x + i * STEP, AREA.position.y + j * STEP).distance_to(centre)
			if d <= reach:
				paint.call(j * f.width + i, d)

static func _vertex(f: Field, i: int, j: int) -> Vector3:
	return Vector3(AREA.position.x + i * STEP, f.at(i, j), AREA.position.y + j * STEP)

static func _drawn_vertex(f: Field, i: int, j: int) -> Vector3:
	return Vector3(AREA.position.x + i * STEP, f.drawn_at(i, j), AREA.position.y + j * STEP)

static func _chunk_arrays(f: Field, ci: int, cj: int, i1: int, j1: int) -> Array:
	var vertices := PackedVector3Array()
	var normals := PackedVector3Array()
	var colors := PackedColorArray()
	var uvs := PackedVector2Array()
	var uv2s := PackedVector2Array()
	var indices := PackedInt32Array()
	var columns := i1 - ci + 1
	for j in range(cj, j1 + 1):
		for i in range(ci, i1 + 1):
			vertices.append(_drawn_vertex(f, i, j))
			var n := Vector3(f.drawn_at(i - 1, j) - f.drawn_at(i + 1, j), 2.0 * STEP, f.drawn_at(i, j - 1) - f.drawn_at(i, j + 1)).normalized()
			normals.append(n)
			var k := f.index(i, j)
			var mask := f.masks[k]
			mask.r = maxf(mask.r, f.contact[k])
			colors.append(mask)
			# UV y: the falls' spray, or (negative) the shelter of a floor overhead, whichever is more.
			var extra := f.extra[k]
			if f.shelter.size() > k and f.shelter[k] > extra.y:
				extra.y = -f.shelter[k]
			uvs.append(extra)
			uv2s.append(Vector2(f.litter[k], f.path[k]))
	for j in j1 - cj:
		for i in i1 - ci:
			# Where the fjord's wall is drawn over the ground, the ground is not drawn.
			if f.covered[f.index(ci + i, cj + j)] and f.covered[f.index(ci + i + 1, cj + j)] \
					and f.covered[f.index(ci + i, cj + j + 1)] and f.covered[f.index(ci + i + 1, cj + j + 1)]:
				continue
			var a := j * columns + i
			var b := a + 1
			var d := a + columns
			var c := d + 1
			# Clockwise seen from above (Godot's front face), split along b-d as Field.sample assumes.
			indices.append_array(PackedInt32Array([a, b, d, b, c, d]))
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = vertices
	arrays[Mesh.ARRAY_NORMAL] = normals
	arrays[Mesh.ARRAY_COLOR] = colors
	arrays[Mesh.ARRAY_TEX_UV] = uvs
	arrays[Mesh.ARRAY_TEX_UV2] = uv2s
	arrays[Mesh.ARRAY_INDEX] = indices
	return arrays

static func _faces(f: Field, ci: int, cj: int, i1: int, j1: int) -> PackedVector3Array:
	var faces := PackedVector3Array()
	for j in range(cj, j1):
		for i in range(ci, i1):
			var a := _vertex(f, i, j)
			var b := _vertex(f, i + 1, j)
			var c := _vertex(f, i + 1, j + 1)
			var d := _vertex(f, i, j + 1)
			faces.append_array(PackedVector3Array([a, b, d, b, c, d]))
	return faces
