extends RefCounted
## Bake-time: the fjord's west wall (Layout.CLIFF_FOOT, CLIFF_HEIGHT) as a rock face of its own rather than the steep
## part of a height field. A height field can only draw a wall as stretched slopes; this face is a grid over the wall
## itself (columns along the fjord, rows up the face), pushed out and in by what makes a granite wall read from the
## air and from its foot:
##
##   - its profile: a steep wall that stands back `setback` metres from its foot to its rim, with up to three benches
##     (ledges where moss, soil and the odd pine take hold) that come and go along it;
##   - its joints: granite breaks into blocks along near-vertical joints and sheet joints; each block stands out or
##     back and leans a little its own way, so the face is crags, pillars, overhangs and cracks, at two sizes;
##   - gullies cut down it (notching the rim, a scree cone at each foot), buttresses between them, and a skyline
##     broken by the gullies and by the tops of the big blocks;
##   - the places set against it: the landing, the stair and Genesis' ledge in a niche cut into the face (clear of the
##     stair tower), and the waterfall's water-worn alcove with the river's notch in the rim.
##
## The face and the height field agree: Terrain asks `column(z)` for each of its rows and takes the rock's top at each
## x from it (`rock_top`), sunk a little behind the face where the face is drawn (`covered`), so colliders, trees on
## ledges, posts and the falls all stand on the rock that is drawn. `ledges()` lists the benches wide enough for a
## tree (a hook for the flora). The face is drawn in chunks (`build`) in the cliff's own material
## (shaders/nordic_cliff.gdshader: banded gneiss, its joints, streaks, lichen and moss, with no shadow maps: its own sun
## shadow is traced here, sun_seen()), a crown of rows over the rim onto the forest floor in the land's rock material so
## the two surfaces meet without a seam, and it carries on north and south of the height field, coarser, as far as the
## far land (backdrop.gd) shows the cliff. Per vertex it carries what the shader needs of it: the water running down
## it from the benches and gullies (runoff), an overhang's shelter, the falls' spray and the sun it sees.
const Layout = preload("res://scripts/nordic/layout.gd")
const Mesher = preload("res://scripts/nordic/mesher.gd")

## Columns every STEP metres along z inside the height field (Terrain.AREA), every FAR_STEP beyond it, out to FAR.
const STEP := 0.5
const FAR_STEP := 2.0
const NEAR := Vector2(-150.0, 150.0)
const FAR := Vector2(-700.0, 520.0)
## Rows from BOTTOM (under the sea) to the rim, then CROWN rows back over the rim onto the land on top.
const ROWS := 150
const BOTTOM := -12.0
const CROWN := 8
## How far back the crown reaches (m), near and far; how far above the land on top it lies (so it, not the land under
## it, is drawn).
const CROWN_DEPTH := 5.0
const FAR_CROWN_DEPTH := 30.0
const CROWN_LIFT := 0.12
const FAR_CROWN_LIFT := 0.6
## How far the height field is sunk behind the face where the face is drawn over it (the field is not drawn there, so
## this only keeps what stands on it, a tree or a tuft of moss on a bench, just into the drawn rock).
const RECESS := 0.06
## Columns per drawn chunk.
const CHUNK_COLUMNS := 64
## The face's unevenness at the grid's own size (m). (The wall's shape is what the land, the rocks and the trees are
## placed by: changing it moves them all.)
const FINE := 0.28
## The shading normal is taken over this many rows and columns either side, so it follows the blocks, not the grid.
const NORMAL_SPAN := 3

static var _line := _simplex(21, 3)
static var _fine := _simplex(23, 3)
static var _wobble := _simplex(29, 2)
static var _features: Dictionary = {}
static var _columns: Dictionary = {}

static func _simplex(seed_value: int, octaves: int) -> FastNoiseLite:
	var noise := FastNoiseLite.new()
	noise.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	noise.seed = seed_value
	noise.fractal_type = FastNoiseLite.FRACTAL_FBM if octaves > 1 else FastNoiseLite.FRACTAL_NONE
	noise.fractal_octaves = octaves
	noise.frequency = 1.0
	return noise

static func clear_caches() -> void:
	_columns.clear()
	_features.clear()
	_stair_landings.clear()

# ---- the wall's plan -------------------------------------------------------------------------------------------------

## How much the stretch with the landing, the stair, the ledge and the falls holds the wall to its plan (1 there).
static func held(z: float) -> float:
	return exp(-pow((z + 10.0) / 55.0, 2.0))

## Where the cliff's foot is at `z`: it wanders in bays and buttresses, but holds close to Layout.CLIFF_FOOT along the
## stretch with the landing, the stair and the falls, which are placed against it.
static func foot(z: float) -> float:
	var hold := 1.0 - 0.85 * held(z)
	return Layout.CLIFF_FOOT - 1.5 * held(z) + hold * (16.0 * _line.get_noise_1d(z * 0.0055) + 6.0 * _line.get_noise_1d(z * 0.024 + 40.0))

## How far (m) the rim stands back from the foot.
static func setback(z: float) -> float:
	return lerpf(24.0 + 10.0 * _line.get_noise_1d(z * 0.008 + 120.0), 11.0, held(z))

static func _hash(a: int, b: int, salt: int) -> float:
	var h := (a * 73856093) ^ (b * 19349663) ^ (salt * 83492791)
	h = (h ^ (h >> 13)) * 1274126177
	h = h ^ (h >> 16)
	return float(h & 0xffffff) / 16777216.0

## Gullies, scree cones and buttresses along the wall, from a seeded generator (never in the held stretch, which has
## its own shapes).
static func features() -> Dictionary:
	if not _features.is_empty():
		return _features
	var random := RandomNumberGenerator.new()
	random.seed = 9071
	var gullies: Array = []
	var cones: Array = []
	var z := FAR.x
	while z < FAR.y:
		z += random.randf_range(28.0, 70.0)
		if z > -62.0 and z < 40.0:
			continue
		# [z, half width, depth]
		gullies.append([z, random.randf_range(4.0, 9.0), random.randf_range(5.0, 11.0)])
		cones.append([z + random.randf_range(-2.0, 2.0), random.randf_range(7.0, 14.0), random.randf_range(3.0, 7.5)])
	z = FAR.x
	while z < FAR.y:
		z += random.randf_range(35.0, 95.0)
		if z > -50.0 and z < 30.0:
			continue
		cones.append([z, random.randf_range(5.0, 11.0), random.randf_range(1.5, 4.0)])
	_features = {"gullies": gullies, "cones": cones}
	return _features

## 0..1 how far into a gully z is, and its depth (m).
static func gully(z: float) -> Vector2:
	var best := Vector2.ZERO
	for g: Array in features()["gullies"]:
		var d := absf(z - float(g[0])) / float(g[1])
		if d < 1.0:
			var shape := pow(1.0 - d, 1.4)
			if shape > best.x:
				best = Vector2(shape, float(g[2]))
	return best

## The height of the scree at the wall's foot at z (m above the sea; 0 where there is none).
static func scree(z: float) -> float:
	var h := 0.4 + 0.5 * _wobble.get_noise_1d(z * 0.09)
	for c: Array in features()["cones"]:
		var d := absf(z - float(c[0])) / float(c[1])
		if d < 1.0:
			h = maxf(h, float(c[2]) * (1.0 - d * d))
	# Nothing piles up against the landing, the stair or the falls' pool.
	return h * (1.0 - held(z) * 0.97)

## The rim's height at z: high and broken, notched by the gullies and stepped by the tops of the big blocks; low where
## the river comes over (the falls' lip).
static func rim(z: float) -> float:
	var h := rim_base(z)
	var column := floori((z + 2.5 * _wobble.get_noise_1d(z * 0.05)) / 13.0)
	h += 4.0 * (_hash(column, 7, 41) - 0.5)
	h -= gully(z).x * gully(z).y * 1.4
	var lip := Layout.FALLS_TOP
	var notch := 1.0 - smoothstep(Layout.FALLS_WIDTH * 0.5, Layout.FALLS_WIDTH * 0.5 + 6.0, absf(z - lip.z))
	return lerpf(h, minf(h, lip.y - 0.6), notch)

## The rim's height at z without its notches and steps: what the land on top settles to inland.
static func rim_base(z: float) -> float:
	return Layout.CLIFF_HEIGHT + 9.0 * _line.get_noise_1d(z * 0.0065 + 300.0) + 3.5 * _line.get_noise_1d(z * 0.03 + 77.0)

## The land on top, `back` metres west of the rim's edge: forest floor rising gently inland (a gully's notch filling
## in over some 30 m as it goes back), the river's channel through it to the falls' lip.
static func plateau(z: float, back: float, top: float) -> float:
	var base := lerpf(top, maxf(top, rim_base(z)), smoothstep(2.0, 32.0, back))
	var h := base + minf(back, 60.0) * 0.28 + maxf(back - 60.0, 0.0) * 0.12
	h += 1.2 * _wobble.get_noise_2d(back * 0.07, z * 0.07) * smoothstep(0.0, 4.0, back)
	var lip := Layout.FALLS_TOP
	var channel := 1.0 - smoothstep(Layout.FALLS_WIDTH * 0.5, Layout.FALLS_WIDTH * 0.5 + 5.0, absf(z - lip.z))
	return lerpf(h, minf(h, lip.y - 0.6 + back * 0.02), channel)

# ---- the joints ----------------------------------------------------------------------------------------------------

## Granite's blocks at one size: near-vertical joints every `width` m along the wall, sheet joints every `height` m up
## it (both wavering), each block standing out by its own offset and leaning its own way. Returns the face's offset
## (m, + out) and how near a joint the point is (1 on it).
static func _blocks(z: float, y: float, width: float, height: float, amount: float, lean: float, salt: int) -> Vector2:
	var zz := z + width * 0.35 * _wobble.get_noise_2d(y * 0.6 / height, float(salt))
	var column := floori(zz / width)
	var u := zz / width - column
	# Each column's sheet joints are its own, so blocks never line up in courses.
	var yy := y + height * (_hash(column, 1, salt) + 0.3 * _wobble.get_noise_2d(z * 0.5 / width, 50.0 + salt))
	var row := floori(yy / height)
	var v := yy / height - row
	var offset := (_hash(column, row, salt + 1) - 0.5) * 2.0 * amount
	var lean_y := (_hash(column, row, salt + 2) - 0.5) * lean
	var lean_z := (_hash(column, row, salt + 3) - 0.5) * lean
	offset += lean_y * (v - 0.5) * height + lean_z * (u - 0.5) * width
	var joint := 1.0 - smoothstep(0.0, 0.35, minf(minf(u, 1.0 - u) * width, minf(v, 1.0 - v) * height))
	return Vector2(offset, joint)

# ---- one column --------------------------------------------------------------------------------------------------

class Column:
	extends RefCounted
	var z := 0.0
	## Rows up the face: heights and the face's x (rock lies west of it), and how near a joint or crack each is.
	var ys := PackedFloat32Array()
	var xs := PackedFloat32Array()
	var cracks := PackedFloat32Array()
	## The furthest out the face reaches at or above each row (for the rock's top at an x).
	var reach := PackedFloat32Array()
	var top := 0.0
	var top_x := 0.0
	var scree := 0.0
	## How much water runs down each row (0..1: gathered on the benches and in the gullies over it, spreading and
	## drying as it goes down), and how much rock juts out over it (0..1: dry, out of the rain, in the overhang's shade).
	var runoff := PackedFloat32Array()
	var shelter := PackedFloat32Array()

	## The face's x at height y (between rows).
	func face_x(y: float) -> float:
		var count := ys.size()
		if y <= ys[0]:
			return xs[0]
		if y >= ys[count - 1]:
			return xs[count - 1]
		var f := (y - ys[0]) / (ys[count - 1] - ys[0]) * (count - 1)
		var r := mini(floori(f), count - 2)
		return lerpf(xs[r], xs[r + 1], f - r)

	## The rock's top at x: the highest row whose face reaches x, between rows by the face's run; -INF east of it all.
	func rock_top(x: float) -> float:
		var count := ys.size()
		if x > reach[0]:
			return -INF
		if x <= top_x:
			return INF
		# reach[] falls (never rises) from the bottom row up: find the highest row still reaching x.
		var lo := 0
		var hi := count - 1
		while hi - lo > 1:
			var mid := (lo + hi) >> 1
			if reach[mid] >= x:
				lo = mid
			else:
				hi = mid
		var a := reach[lo]
		var b := reach[hi]
		if a <= b + 0.0001:
			return ys[lo]
		return lerpf(ys[lo], ys[hi], clampf((a - x) / (a - b), 0.0, 1.0))

## The face at z, cached (Terrain asks for its rows, the falls and the flora for theirs).
static func column(z: float) -> Column:
	var key := roundi(z * 8.0)
	if _columns.has(key):
		return _columns[key]
	var c := _make_column(z)
	_columns[key] = c
	return c

static func _make_column(z: float) -> Column:
	var c := Column.new()
	c.z = z
	var x_foot := foot(z)
	var top := rim(z)
	var band := setback(z)
	var hold := held(z)
	var g := gully(z)
	c.top = top
	c.scree = scree(z)
	# Benches: up to three, each stepping the wall back where it is (they come and go along it).
	var benches: Array = []
	var stepped := 0.0
	for k in 3:
		var at := top * (0.27 + 0.23 * k) + 6.0 * _line.get_noise_1d(z * 0.017 + 500.0 + 90.0 * k)
		var there := smoothstep(0.05, 0.45, _line.get_noise_1d(z * 0.011 + 700.0 + 130.0 * k))
		var depth := there * (2.5 + 3.0 * (_line.get_noise_1d(z * 0.05 + 33.0 * k) * 0.5 + 0.5)) * (1.0 - 0.5 * hold)
		benches.append([at, depth])
		stepped += depth
	var run := maxf(band - stepped, 6.0)
	var buttress := 5.0 * _line.get_noise_1d(z * 0.021 + 900.0) * (1.0 - 0.6 * hold)
	c.ys.resize(ROWS + 1)
	c.xs.resize(ROWS + 1)
	c.cracks.resize(ROWS + 1)
	for r in ROWS + 1:
		var y := BOTTOM + (top - BOTTOM) * float(r) / ROWS
		var t := clampf(y / top, 0.0, 1.0)
		var x := x_foot - run * (0.7 * t + 0.3 * t * t)
		# Under the sea the wall goes on down, a little further out.
		x += maxf(-y, 0.0) * 0.12
		for bench: Array in benches:
			x -= float(bench[1]) * smoothstep(float(bench[0]) - 0.6, float(bench[0]) + 0.6, y)
		# The rim rolls back a little over its last metres.
		x -= 3.0 * pow(smoothstep(top - 7.0, top, y), 2.0)
		# Gullies cut in deeper toward the top; buttresses stand out, most near their foot.
		x -= g.x * g.y * smoothstep(-6.0, top * 0.55, y)
		x += buttress * (1.0 - 0.5 * t)
		var big := _blocks(z, y, 11.0, 17.0, 2.0, 0.45, 100)
		var small := _blocks(z, y, 3.6, 5.5, 0.6, 0.6, 200)
		var relief := big.x + small.x + FINE * _fine.get_noise_2d(z * 0.9, y * 0.9)
		x += relief
		var crack := maxf(big.y, small.y * 0.7)
		x = _places(z, y, x, top, relief)
		c.ys[r] = y
		c.xs[r] = x
		c.cracks[r] = crack + g.x * 0.5 * smoothstep(-2.0, 10.0, y)
	# Overhangs, but no roofs: going up, the face leans out at most a metre a row.
	for r in range(1, ROWS + 1):
		c.xs[r] = minf(c.xs[r], c.xs[r - 1] + 1.0)
	c.reach.resize(ROWS + 1)
	var most := -INF
	for r in range(ROWS, -1, -1):
		most = maxf(most, c.xs[r])
		c.reach[r] = most
	c.top_x = c.xs[ROWS]
	_water(c, g.x)
	return c

## Rows of the face over this many metres are looked at for an overhang.
const SHELTER_REACH := 4.0
## Running water halves over this many metres of face below where it gathered.
const RUNOFF_HALF := 14.0

## The face's water and shelter (Column.runoff, Column.shelter): rain gathers on the benches and in a gully's notch at
## the rim and runs on down the face below them, spreading and drying as it goes; an overhang throws it clear, so the
## rock under the lip is dry and its water carries on below.
static func _water(c: Column, gully_share: float) -> void:
	var count := ROWS + 1
	c.runoff.resize(count)
	c.shelter.resize(count)
	var row_height := (c.top - BOTTOM) / ROWS
	var reach := maxi(1, ceili(SHELTER_REACH / row_height))
	var keep := pow(0.5, row_height / RUNOFF_HALF)
	var noise := 0.5 + 0.5 * _wobble.get_noise_1d(c.z * 0.31 + 11.0)
	var water := (0.35 + 0.65 * gully_share) * (0.4 + 0.6 * noise)
	for r in range(ROWS, -1, -1):
		var over := 0.0
		for k in range(1, reach + 1):
			if r + k > ROWS:
				break
			over = maxf(over, c.xs[r + k] - c.xs[r] - 0.25 * k * row_height)
		c.shelter[r] = smoothstep(0.15, 1.1, over)
		# A bench (the face steps back going up) catches the rain and lets it go over its lip.
		if r < ROWS:
			water += clampf((c.xs[r] - c.xs[r + 1]) / row_height - 0.6, 0.0, 2.0) * 0.18
		water *= keep
		c.runoff[r] = clampf(water, 0.0, 1.0) * (1.0 - c.shelter[r])

## The places set against the wall: the stair and the ledge's niche, the landing's foot, the falls' alcove. `relief`
## is the part of x that is the joints' (so a place's own face keeps some of it).
static func _places(z: float, y: float, x: float, top: float, relief: float) -> float:
	# The ledge juts from the face at LEDGE_Y, and the cliff house stands in a niche cut into the wall behind it, open
	# to the sky (its mast is 13.6 m tall); the stair up to it is cut into the face south of it (_stair). The wall keeps
	# its own relief round them, only held clear of them.
	var ledge := Layout.LEDGE
	var ledge_y := Layout.LEDGE_Y
	if z > ledge.position.y - 3.0 and z < ledge.end.y + 3.0:
		# Nothing pokes up past the ledge's edge under it.
		if y > ledge_y - 4.0 and y < ledge_y + 0.5:
			x = minf(x, ledge.end.x - 0.1)
		# The ledge is a terrace on a spur of the rock: under it the rock comes out to its edge (its concrete is only a
		# deck), and falls back to the face below.
		var spur := smoothstep(ledge.position.y - 0.6, ledge.position.y - 0.1, z) * (1.0 - smoothstep(ledge.end.y + 0.1, ledge.end.y + 0.6, z))
		if spur > 0.0 and y < ledge_y - 0.35:
			var under := smoothstep(ledge_y - 9.0, ledge_y - 2.5, y)
			x = maxf(x, lerpf(x, ledge.end.x - 0.15 + clampf(relief, -0.8, 0.0) * 0.4, under * spur))
		var inside := smoothstep(ledge.position.y - 0.8, ledge.position.y + 0.2, z) * (1.0 - smoothstep(ledge.end.y - 0.2, ledge.end.y + 0.8, z))
		if y > ledge_y - 0.35 and inside > 0.0:
			x = lerpf(x, minf(x, ledge.position.x - 0.6 + minf(relief, 0.0) * 0.3), inside)
	# The landing's and the shelf's foot: the wall stands just behind them.
	var low := Layout.LANDING
	if z > low.position.y - 2.0 and z < Layout.FALLS_FOOT.z - 4.0:
		x = lerpf(x, minf(x, low.position.x - 0.4 + minf(relief, 0.0) * 0.3), 1.0 - smoothstep(4.0, 7.0, y))
	# The falls' alcove: worn smooth-ish by the water, leaning back to the lip as the water leans out, deepest
	# behind the water.
	var lip := Layout.FALLS_TOP
	var pool := Layout.FALLS_FOOT
	var s := clampf(y / lip.y, 0.0, 1.0)
	var across := absf(z - lerpf(pool.z, lip.z, s))
	var alcove := 1.0 - smoothstep(Layout.FALLS_WIDTH * 0.5 + 1.5, Layout.FALLS_WIDTH * 0.5 + 9.0, across)
	if alcove > 0.0:
		var behind := lerpf(pool.x - 2.0, lip.x - 0.5, pow(s, 0.9)) - 1.6 * (1.0 - smoothstep(0.0, Layout.FALLS_WIDTH * 0.5 + 2.0, across))
		x = lerpf(x, behind + clampf(relief, -1.2, 1.2) * 0.45, alcove)
	return _stair(z, y, x, relief)

## The stair up to the ledge (Layout.STAIR_*: its flights climb along the face, each in a lane further into the cliff
## than the one below) is cut into the rock: each lane is a notch in the face, a bench under it (the rock brought out
## to its open edge where the face falls back) and a cut wall behind it (a little rough) to HEADROOM over its steps,
## and over that the face goes on as it would, so the rock leans out over the lanes and hides them from below, as a
## path cut into a cliff is. Beyond the turns the rock stands out across their far ends, walling them in. (The face
## over a lane is drawn only: the height field under the stair is the stair's own level, Terrain.)
const HEADROOM := 2.6

static func _stair(z: float, y: float, x: float, relief: float) -> float:
	var cut := clampf(relief, -1.0, 0.0) * 0.35
	if z >= Layout.STAIR_NORTH and z <= Layout.STAIR_SOUTH:
		var half := Layout.STAIR_WIDTH * 0.5
		# The lanes there are (the first ends at its foot, beside the landing's south-west corner), lowest first, so a
		# higher lane's bench and notch win over the face a lower one leaves.
		var lowest := 0 if z <= Layout.LANDING.end.y + 0.5 else 1
		for k in range(lowest, Layout.STAIR_FLIGHTS):
			var h := Layout.stair_height(k, z)
			var bench := Layout.LANDING_Y - 2.0 if k == 0 else h - 2.5
			if y >= bench and y < h - 0.3:
				# The bench in the face's own jointed blocks (standing out and set back, leaning), and some of its
				# relief, so under the flight it reads as the face beside it, never a plane.
				x = maxf(x, Layout.stair_lane(k) + half - 0.1 + clampf(relief, -1.2, 0.8) * 0.4 + _blocks(z, y, 2.2, 1.4, 0.4, 0.35, 77).x)
			elif y >= h - 0.3 and y < h + HEADROOM:
				x = Layout.stair_lane(k) - half - 0.05 + cut
		return x
	# The turns' far ends: rock across them (the first lane's foot opens onto the landing, the last lane onto the ledge),
	# rounded off into the face round it, with the face's own jointed relief.
	if _stair_landings.is_empty():
		_stair_landings = Layout.stair_landings()
	for j in range(1, Layout.STAIR_FLIGHTS):
		var rect: Rect2 = _stair_landings[j]["rect"]
		var level: float = _stair_landings[j]["y"]
		var past := Layout.STAIR_NORTH - z if j % 2 == 1 else z - Layout.STAIR_SOUTH
		if past <= 0.0 or past > 3.0:
			continue
		var wall := (1.0 - smoothstep(1.4, 3.0, past)) * smoothstep(level - 1.6, level - 0.8, y) * (1.0 - smoothstep(level + 2.4, level + 4.0, y))
		x = maxf(x, lerpf(x, rect.end.x + 0.3 + clampf(relief, -1.2, 0.8) * 0.6, wall))
	return x

static var _stair_landings: Array = []

## The rock's top at (x, z) from the wall (INF west of the rim's edge, where the land on top is; -INF east of the
## wall), and whether the face is drawn over that point (so the height field there is not drawn).
static func rock_top(x: float, z: float) -> float:
	return column(z).rock_top(x)

# ---- the hook for the flora ------------------------------------------------------------------------------------------

## Benches on the face wide enough for a tree to cling to: [position (on the rock), room (m back to the wall above)],
## every `spacing` m along the wall inside the height field. The flora may plant on them (the trees are its business).
static func ledges(spacing: float = 3.0) -> Array:
	var found: Array = []
	var z := NEAR.x + 2.0
	while z < NEAR.y - 2.0:
		var c := column(z)
		var r := 2
		while r < ROWS - 4:
			var y := c.ys[r]
			if y < 6.0 or y > c.top - 6.0:
				r += 1
				continue
			# A bench: the face steps back at least 1.6 m within a metre of height, and the rows above stay back.
			var back := c.xs[r] - c.xs[r + 2]
			if back > 1.6 and c.xs[r + 4] < c.xs[r] - 1.4:
				var x := (c.xs[r] + c.xs[r + 2]) * 0.5
				found.append([Vector3(x, c.ys[r + 1], z), back])
				r += 6
			else:
				r += 1
		z += spacing
	return found

# ---- drawing -------------------------------------------------------------------------------------------------------

## The columns' z along the whole wall: STEP apart inside NEAR, FAR_STEP beyond.
static func column_zs() -> PackedFloat32Array:
	var zs := PackedFloat32Array()
	var z := FAR.x
	while z < NEAR.x - 0.001:
		zs.append(z)
		z += FAR_STEP
	z = NEAR.x
	while z <= NEAR.y + 0.001:
		zs.append(z)
		z += STEP
	z = NEAR.y + FAR_STEP
	while z <= FAR.y + 0.001:
		zs.append(z)
		z += FAR_STEP
	return zs

## How far west of the rim's edge the drawn crown reaches at z (the land on top is not drawn under it).
static func crown_depth(z: float) -> float:
	return CROWN_DEPTH if z >= NEAR.x - 0.001 and z <= NEAR.y + 0.001 else FAR_CROWN_DEPTH

static func crown_lift(z: float) -> float:
	return CROWN_LIFT if z >= NEAR.x - 0.001 and z <= NEAR.y + 0.001 else FAR_CROWN_LIFT

## Where the falls wet the rock: 1 in the spray round the fall and its pool, fading out over some metres.
static func spray(p: Vector3) -> float:
	var lip := Layout.FALLS_TOP
	var pool := Layout.FALLS_FOOT
	var s := clampf(1.0 - p.y / lip.y, 0.0, 1.0)
	var line := Vector2(lerpf(lip.x, pool.x, s), lerpf(lip.z, pool.z, s))
	var d := Vector2(p.x, p.z).distance_to(line)
	var width := Layout.FALLS_WIDTH * 0.5 + lerpf(3.0, 14.0, s * s)
	return 1.0 - smoothstep(width * 0.5, width, d)

## The wall drawn in chunks: its face in the cliff's own material (`face`: shaders/nordic_cliff.gdshader, its detail
## fading with distance), the crown over the rim in the land's (`crown`), so the two surfaces on the land on top meet
## without a seam. (Without `face`, the face is drawn in the crown's material.)
static func build(world: Node3D, crown: Material, face: Material = null) -> Node3D:
	var started := Time.get_ticks_msec()
	var root := Node3D.new()
	root.name = "Fjord"
	world.add_child(root)
	var zs := column_zs()
	var columns: Array[Column] = []
	for z in zs:
		columns.append(column(z))
	var rows := ROWS + 1 + CROWN
	# Every vertex once (chunks share their edge columns).
	var points := PackedVector3Array()
	points.resize(zs.size() * rows)
	for ci in zs.size():
		var c := columns[ci]
		for r in ROWS + 1:
			points[ci * rows + r] = Vector3(c.xs[r], c.ys[r], c.z)
		var depth := crown_depth(c.z)
		for k in CROWN:
			var back := depth * pow(float(k + 1) / CROWN, 1.3)
			points[ci * rows + ROWS + 1 + k] = Vector3(c.top_x - back, plateau(c.z, back, c.top) + crown_lift(c.z) * smoothstep(0.0, 1.5, back), c.z)
	var drawn := 0
	var triangles := 0
	var start := 0
	while start < zs.size() - 1:
		var end := mini(start + CHUNK_COLUMNS, zs.size() - 1)
		var mesh := _chunk(points, columns, zs, rows, start, end)
		mesh.surface_set_material(0, face if face else crown)
		mesh.surface_set_material(1, crown)
		var instance := MeshInstance3D.new()
		instance.name = "Wall_%d" % drawn
		instance.mesh = Mesher.with_lods(mesh)
		root.add_child(instance)
		drawn += 1
		triangles += (end - start) * (rows - 1) * 2
		start = end
	print("Nordic fjord: the wall in %d chunks (%d triangles), %d columns, in %d ms." % [drawn, triangles, zs.size(), Time.get_ticks_msec() - started])
	return root

## Toward each light's sun (scripts/nordic/light.gd: overcast, dusk), for the face's own sun shadow (sun_seen()).
static var _suns: Array[Vector3] = []

static func _sun_directions() -> Array[Vector3]:
	if _suns.is_empty():
		var light: GDScript = load("res://scripts/nordic/light.gd")
		for name in ["overcast", "dusk"]:
			_suns.append(light.sun_toward(light.light_values(name)))
	return _suns

## How much of the sun a point of the face at `p` (its normal `n`) sees, toward `toward` (0..1): the face is drawn
## without shadow maps (nordic_cliff.gdshader), so its own shadow is traced here, through the wall's columns, softened
## as the sun's disc would soften it. The sun stands behind the cliff in both lights, so most of the face is in shade.
static func sun_seen(p: Vector3, n: Vector3, toward: Vector3) -> float:
	# (A face turned a little from the sun still sees it where the drawn detail turns toward it.)
	if n.dot(toward) < -0.4:
		return 0.0
	var lit := 1.0
	var t := 0.35
	while t < 90.0:
		var q := p + n * 0.2 + toward * t
		if q.y > 120.0:
			break
		var z := _snap(q.z)
		var c := column(z)
		var inside := -INF
		if q.y <= c.top:
			inside = c.face_x(q.y) - q.x
		else:
			# Over the rim: the land on top (rising inland), as plateau() lays it.
			var back := c.top_x - q.x
			if back > 0.0:
				inside = (plateau(z, back, c.top) - q.y)
		if inside > -2.0:
			lit = minf(lit, clampf(1.0 - (inside + 0.1) / (t * 0.09 + 0.15), 0.0, 1.0))
			if lit <= 0.0:
				return 0.0
		t = t * 1.12 + 0.12
	return lit

## The nearest drawn column's z (STEP apart inside NEAR, FAR_STEP beyond), so tracing reuses the cached columns.
static func _snap(z: float) -> float:
	z = clampf(z, FAR.x, FAR.y)
	if z >= NEAR.x and z <= NEAR.y:
		return NEAR.x + roundf((z - NEAR.x) / STEP) * STEP
	if z < NEAR.x:
		return NEAR.x - roundf((NEAR.x - z) / FAR_STEP) * FAR_STEP
	return NEAR.y + roundf((z - NEAR.y) / FAR_STEP) * FAR_STEP

## A chunk's two surfaces: the face (rows 0 to ROWS) and the crown (the rim's row and the CROWN rows over it).
static func _chunk(points: PackedVector3Array, columns: Array[Column], zs: PackedFloat32Array, rows: int, start: int, end: int) -> ArrayMesh:
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, _surface(points, columns, zs, rows, start, end, 0, ROWS))
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, _surface(points, columns, zs, rows, start, end, ROWS, rows - 1))
	return mesh

static func _surface(points: PackedVector3Array, columns: Array[Column], zs: PackedFloat32Array, rows: int, start: int, end: int,
		first: int, last: int) -> Array:
	var vertices := PackedVector3Array()
	var normals := PackedVector3Array()
	var colors := PackedColorArray()
	var uvs := PackedVector2Array()
	var uvs2 := PackedVector2Array()
	var indices := PackedInt32Array()
	var count := zs.size()
	var span := last - first + 1
	var face := first == 0
	for ci in range(start, end + 1):
		var c := columns[ci]
		for r in range(first, last + 1):
			var p := points[ci * rows + r]
			vertices.append(p)
			# The normal from the grid round the vertex: up the face (and on over the crown) crossed with along it.
			var up := points[ci * rows + mini(r + NORMAL_SPAN, rows - 1)] - points[ci * rows + maxi(r - NORMAL_SPAN, 0)]
			var side := points[mini(ci + NORMAL_SPAN, count - 1) * rows + r] - points[maxi(ci - NORMAL_SPAN, 0) * rows + r]
			var n := up.cross(side).normalized()
			normals.append(n)
			var crack := 0.0
			var hollow := 0.0
			if r <= ROWS:
				crack = c.cracks[r]
				# Hollows: the face further back than the rows and columns round it.
				var around := (points[ci * rows + maxi(r - 2, 0)].x + points[ci * rows + mini(r + 2, ROWS)].x
					+ points[maxi(ci - 2, 0) * rows + r].x + points[mini(ci + 2, count - 1) * rows + r].x) * 0.25
				hollow = clampf((around - p.x) * 0.6, 0.0, 1.0)
			# Masks as the terrain's: r crevices (moss), g soil (on the benches, where the face turns up), b none,
			# a the cliff; uv: x scree, y the falls' spray; uv2 (the face's own, nordic_cliff.gdshader): x the water
			# running down it, y the shelter of an overhang.
			var soil := smoothstep(0.55, 0.85, n.y) * (1.0 if r <= ROWS else 0.7) * smoothstep(2.0, 6.0, p.y)
			# On the face (its own surface, nordic_cliff.gdshader) b and uv x are how much of the sun it sees in each light
			# (overcast, dusk: sun_seen()); on the crown they are the land's (none).
			var sun := Vector2.ZERO
			if face:
				var suns := _sun_directions()
				sun = Vector2(sun_seen(p, n, suns[0]), sun_seen(p, n, suns[1]))
			colors.append(Color(clampf(crack * 0.6 + hollow, 0.0, 1.0), soil, sun.x, 1.0 if r <= ROWS else 0.3))
			uvs.append(Vector2(sun.y, spray(p)))
			uvs2.append(Vector2(c.runoff[r], c.shelter[r]) if r <= ROWS else Vector2.ZERO)
	for ci in end - start:
		for r in span - 1:
			var a := ci * span + r
			var b := a + span
			var cc := b + 1
			var d := a + 1
			# Seen from the east (the face's front, where +z is to the left): clockwise.
			indices.append_array(PackedInt32Array([a, b, d, b, cc, d]))
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = vertices
	arrays[Mesh.ARRAY_NORMAL] = normals
	arrays[Mesh.ARRAY_COLOR] = colors
	arrays[Mesh.ARRAY_TEX_UV] = uvs
	arrays[Mesh.ARRAY_TEX_UV2] = uvs2
	arrays[Mesh.ARRAY_INDEX] = indices
	return arrays
