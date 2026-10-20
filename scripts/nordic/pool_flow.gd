extends RefCounted
## Bake-time: how the water runs in the falls' plunge pool (DECISIONS 95 left its foam "a dense even dapple from close
## by": it was carried straight out from the plunge and east, through the hall's island). The pool is a narrow channel
## between the fjord's wall and Builder's island, with boulders in it; this works out how water leaving the plunge
## finds its way round them and out of the channel's ends, and hands the sea (shaders/nordic_sea.gdshader `pool_flow`)
## a map from which it draws the falls' foam as streaks carried along that flow.
##
##   1. The water over a square round the plunge, at CELL: open where the ground lies under the sea, short of the
##      wall's foot and outside every rock that breaks the surface.
##   2. Potential flow: a potential held high at the plunge and at zero where the square's edge is open water, the
##      shore and the rocks closed (relaxed over the grid); the water runs down its slope, so it spreads from the
##      plunge, squeezes between the boulders, slows in their lee and in the bays, and leaves by the channel's ends.
##   3. Each cell's streamline (which way the water left the plunge, `angle`) and age (seconds since) taken from the
##      point a cell upstream of it, swept out from the plunge until nothing changes. Streaks drawn in (angle, age - time)
##      move with the water at its own speed, part round a rock and close again behind it, stretch where the water
##      speeds up and bunch where it slows; foam thins with age. Water the flow never brings from the plunge within
##      MAX_AGE (dead water in the bays) is marked old.
## The map (RGBA half floats): r the angle (radians, 0 along the wall's outward normal), g the age (s), b the speed
## (m/s), a 1 + how much foam gathers there (dead water and the lee of rocks hold old foam; the shore too), 0 on land.
## It costs under a second of the bake.
const Layout = preload("res://scripts/nordic/layout.gd")
const Terrain = preload("res://scripts/nordic/terrain.gd")
const Rocks = preload("res://scripts/nordic/rocks.gd")
const Falls = preload("res://scripts/nordic/falls.gd")

## The square's side (m), its cell (m), and its centre's offset from the plunge (out from the wall, east).
const SIZE := 64.0
const CELL := 1.0
const OFFSET := Vector2(14.0, 0.0)
## How fast the water leaves the plunge (m/s, at SOURCE metres out), and the plunge's radius.
const LAUNCH := 1.4
const SOURCE := 2.5
## Relaxation sweeps and over-relaxation.
const SWEEPS := 500
const OMEGA := 1.9
## The oldest water the map tells apart (s): older is dead water.
const MAX_AGE := 90.0

## Builds the map for the pool as `world` now stands (after the rocks) and hands it to the sea.
static func build(world: Node3D) -> void:
	var sea := world.get_node_or_null("Sea") as MeshInstance3D
	if sea == null:
		return
	var started := Time.get_ticks_msec()
	var result := solve()
	var material := sea.material_override as ShaderMaterial
	material.set_shader_parameter("pool_flow", ImageTexture.create_from_image(result["image"]))
	material.set_shader_parameter("pool_area", result["area"])
	print("Nordic pool flow: %d water cells, %d traced to the plunge, %d ms." % [result["water"], result["traced"],
		Time.get_ticks_msec() - started])

## The map and its area: {"image", "area" (Vector4: x, z of its corner, width, depth), "water", "traced"}.
static func solve() -> Dictionary:
	var landing := Falls.landing()
	# The water lands in the wall's alcove, a little behind the foot: the pool's water spreads from just out of it.
	var plunge := Vector2(maxf(landing.x, Terrain.cliff_foot(landing.z) + 1.2), landing.z)
	var n := int(SIZE / CELL)
	var corner := plunge + OFFSET - Vector2(SIZE, SIZE) * 0.5
	# 1. Water or not.
	var rocks: Array = []
	for item: Array in Rocks.placed:
		var xform: Transform3D = item[1]
		var size: float = item[2]
		var at := Vector2(xform.origin.x, xform.origin.z)
		if at.distance_to(plunge + OFFSET) > SIZE:
			continue
		if xform.origin.y + size * 0.45 > 0.0:
			rocks.append([at, size * 0.55])
	var water := PackedByteArray()
	water.resize(n * n)
	var count := 0
	for j in n:
		for i in n:
			var p := corner + Vector2(i + 0.5, j + 0.5) * CELL
			var wet := Terrain.height_at(p.x, p.y) < -0.1 and p.x > Terrain.cliff_foot(p.y) + 0.3
			if wet:
				for rock: Array in rocks:
					if p.distance_to(rock[0]) < float(rock[1]):
						wet = false
						break
			if not wet and p.distance_to(plunge) < SOURCE:
				wet = p.x > Terrain.cliff_foot(p.y)
			water[j * n + i] = 1 if wet else 0
			count += 1 if wet else 0
	# 2. The potential: 1 at the plunge, 0 on the square's open edge, no flow through land.
	var phi := PackedFloat32Array()
	phi.resize(n * n)
	var fixed := PackedByteArray()
	fixed.resize(n * n)
	for j in n:
		for i in n:
			var k := j * n + i
			var p := corner + Vector2(i + 0.5, j + 0.5) * CELL
			if water[k] and p.distance_to(plunge) < SOURCE:
				fixed[k] = 1
				phi[k] = 1.0
			elif water[k] and (i == 0 or j == 0 or i == n - 1 or j == n - 1):
				fixed[k] = 1
				phi[k] = 0.0
			else:
				phi[k] = 0.5
	for sweep in SWEEPS:
		for j in range(1, n - 1):
			for i in range(1, n - 1):
				var k := j * n + i
				if not water[k] or fixed[k]:
					continue
				var total := 0.0
				var weight := 0
				for nb in [k - 1, k + 1, k - n, k + n]:
					if water[nb]:
						total += phi[nb]
						weight += 1
				if weight > 0:
					phi[k] += OMEGA * (total / weight - phi[k])
	# The velocity at each cell (down the potential's slope; no flow into land), scaled so the water leaves the plunge
	# at LAUNCH.
	var vx := PackedFloat32Array()
	var vz := PackedFloat32Array()
	vx.resize(n * n)
	vz.resize(n * n)
	for j in n:
		for i in n:
			var k := j * n + i
			if not water[k]:
				continue
			vx[k] = -_slope(phi, water, n, i, j, 1, 0)
			vz[k] = -_slope(phi, water, n, i, j, 0, 1)
	var near_speed := 0.0
	var near_cells := 0
	for j in n:
		for i in n:
			var k := j * n + i
			var p := corner + Vector2(i + 0.5, j + 0.5) * CELL
			var r := p.distance_to(plunge)
			if water[k] and r > SOURCE and r < SOURCE + 1.5:
				near_speed += Vector2(vx[k], vz[k]).length()
				near_cells += 1
	var scale := LAUNCH / maxf(near_speed / maxi(near_cells, 1), 1e-5)
	for k in n * n:
		vx[k] *= scale
		vz[k] *= scale
	# 3. Each cell's streamline and age from the point a cell upstream of it (bilinear over the water cells known so
	# far), swept until nothing changes: the plunge's cells first, then outward along the flow.
	var age := PackedFloat32Array()
	var angle := PackedFloat32Array()
	var known := PackedByteArray()
	age.resize(n * n)
	angle.resize(n * n)
	known.resize(n * n)
	for k in n * n:
		if water[k] and fixed[k] and phi[k] > 0.5:
			var p := corner + Vector2(k % n + 0.5, k / n + 0.5) * CELL - plunge
			angle[k] = atan2(p.y, p.x)
			known[k] = 1
	for sweep in SWEEPS / 2:
		var changed := 0
		for k in n * n:
			if not water[k] or (fixed[k] and phi[k] > 0.5):
				continue
			var v := Vector2(vx[k], vz[k])
			var speed := v.length()
			if speed < 1e-4:
				continue
			var at := Vector2(k % n + 0.5, k / n + 0.5) - v / speed
			var up := _upstream(angle, age, known, water, n, at)
			if up.z <= 0.0:
				continue
			var t := up.y + CELL / speed
			if not known[k] or absf(angle[k] - up.x) > 1e-4 or absf(age[k] - t) > 1e-3:
				changed += 1
			angle[k] = up.x
			age[k] = minf(t, MAX_AGE)
			known[k] = 1
		if changed == 0:
			break
	var image := Image.create(n, n, false, Image.FORMAT_RGBAH)
	var traced := 0
	for j in n:
		for i in n:
			var k := j * n + i
			if not water[k]:
				image.set_pixel(i, j, Color(0.0, MAX_AGE, 0.0, 0.0))
				continue
			var speed_here := Vector2(vx[k], vz[k]).length()
			var reached := known[k] == 1 and age[k] < MAX_AGE
			var shore := 0.0
			for nb in [k - 1, k + 1, k - n, k + n]:
				if nb >= 0 and nb < n * n and not water[nb]:
					shore = 1.0
			# Foam gathers where the water is old or dead, and against the shore and the rocks.
			var gather := clampf((0.0 if reached else 0.6) + 0.35 * shore + 0.5 * clampf(1.0 - speed_here / 0.12, 0.0, 1.0), 0.0, 1.0)
			traced += 1 if reached else 0
			image.set_pixel(i, j, Color(angle[k], age[k] if reached else MAX_AGE, speed_here, 1.0 + gather))
	return {"image": image, "area": Vector4(corner.x, corner.y, SIZE, SIZE), "water": count, "traced": traced}

## The streamline and age at `at` (cells), bilinear over the known water cells round it: Vector3(angle, age, weight).
static func _upstream(angle: PackedFloat32Array, age: PackedFloat32Array, known: PackedByteArray, water: PackedByteArray,
		n: int, at: Vector2) -> Vector3:
	var x := at.x - 0.5
	var y := at.y - 0.5
	var x0 := floori(x)
	var y0 := floori(y)
	var fx := x - x0
	var fy := y - y0
	var a := 0.0
	var t := 0.0
	var weight := 0.0
	for c in 4:
		var cx := x0 + (c & 1)
		var cy := y0 + (c >> 1)
		if cx < 0 or cy < 0 or cx >= n or cy >= n:
			continue
		var k := cy * n + cx
		if not water[k] or not known[k]:
			continue
		var w := (fx if c & 1 else 1.0 - fx) * (fy if c >> 1 else 1.0 - fy)
		a += angle[k] * w
		t += age[k] * w
		weight += w
	if weight < 0.05:
		return Vector3.ZERO
	return Vector3(a / weight, t / weight, weight)

## The potential's slope along (di, dj) at a cell, one-sided beside land, none between two land cells.
static func _slope(phi: PackedFloat32Array, water: PackedByteArray, n: int, i: int, j: int, di: int, dj: int) -> float:
	var k := j * n + i
	var ia := i - di
	var ja := j - dj
	var ib := i + di
	var jb := j + dj
	var a_ok := ia >= 0 and ja >= 0 and water[ja * n + ia] == 1
	var b_ok := ib < n and jb < n and water[jb * n + ib] == 1
	if a_ok and b_ok:
		return (phi[jb * n + ib] - phi[ja * n + ia]) / (2.0 * CELL)
	if b_ok:
		return (phi[jb * n + ib] - phi[k]) / CELL
	if a_ok:
		return (phi[k] - phi[ja * n + ia]) / CELL
	return 0.0
