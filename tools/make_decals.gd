extends SceneTree
## Paints the Nordic world's weathering decals (LOOK_PLAYBOOK action 16; scripts/nordic/decals.gd places them) into
## assets/nordic/decals/: our own art, made from fixed seeds, so the same script gives the same pictures. Each is an
## sRGB colour with straight alpha (how much of the decal lies on the surface), painted at the proportions it is laid
## at and kept square (SIZE), as Godot's decal atlas packs squares of one size without fault (a tall and a wide one
## of other sizes in the same atlas lost the tall one):
##   drip.png    rain run off a sill or a wall's top: a faint wash under the edge and runs of uneven length below it
##   damp.png    the damp at a wall's foot: dark and wet at the bottom, a ragged tide of damp over it, moss low down
##   tide.png    the old high-water mark on what stands in the sea: algae low, a pale salt line at its top
##   godot --headless --path . --script tools/make_decals.gd
const OUT := "res://assets/nordic/decals/"
const SIZE := 512

func _init() -> void:
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(OUT))
	_drip()
	_damp()
	_tide()
	print("DECALS DONE")
	quit()

func _noise(seed_value: int, frequency: float, octaves: int = 3) -> FastNoiseLite:
	var noise := FastNoiseLite.new()
	noise.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	noise.seed = seed_value
	noise.frequency = frequency
	noise.fractal_type = FastNoiseLite.FRACTAL_FBM
	noise.fractal_octaves = octaves
	return noise

func _save(albedo: Image, name: String) -> void:
	albedo.resize(SIZE, SIZE, Image.INTERPOLATE_LANCZOS)
	albedo.save_png(OUT + name + ".png")

## Runs of water off an edge: x across the decal, y down from the edge (the top of the picture).
func _drip() -> void:
	var w := 256
	var h := 1024
	var albedo := Image.create(w, h, false, Image.FORMAT_RGBA8)
	var random := RandomNumberGenerator.new()
	random.seed = 7101
	var wobble := _noise(7102, 0.003, 2)
	var grain := _noise(7103, 0.08, 3)
	var runs: Array = []
	for k in 11:
		runs.append({"x": random.randf_range(0.06, 0.94) * w, "width": random.randf_range(5.0, 22.0),
			"length": random.randf_range(0.25, 1.0) * h, "dark": random.randf_range(0.45, 1.0)})
	for y in h:
		for x in w:
			var t := float(y) / h
			# The wash just under the edge.
			var a := 0.3 * (1.0 - smoothstep(0.0, 0.22, t)) * (0.7 + 0.3 * grain.get_noise_2d(x, y))
			for run: Dictionary in runs:
				var cx: float = run["x"] + wobble.get_noise_2d(run["x"], y) * 4.0
				var across := absf(x - cx) / float(run["width"])
				var along := float(y) / float(run["length"])
				var body := exp(-across * across * 1.2) * (1.0 - smoothstep(0.35, 1.0, along)) * float(run["dark"])
				a = maxf(a, body * (0.75 + 0.25 * grain.get_noise_2d(x * 0.5, y)))
			a = clampf(a * 0.95, 0.0, 1.0)
			albedo.set_pixel(x, y, Color(0.085, 0.09, 0.08, a))
	_soft_edges(albedo, 6, 0)
	_save(albedo, "drip")

## The damp at a wall's foot: the bottom of the picture is the ground.
func _damp() -> void:
	var w := 1024
	var h := 256
	var albedo := Image.create(w, h, false, Image.FORMAT_RGBA8)
	var edge := _noise(7201, 0.006, 3)
	var fine := _noise(7202, 0.05, 3)
	var moss := _noise(7203, 0.035, 4)
	for y in h:
		for x in w:
			var up := 1.0 - float(y) / h
			var line := 0.45 + 0.16 * edge.get_noise_2d(x, 0.0) + 0.07 * edge.get_noise_2d(x * 4.3, 9.0) + 0.04 * fine.get_noise_2d(x, y)
			var damp := 1.0 - smoothstep(line - 0.18, line + 0.02, up)
			# A darker tide mark at the damp's top, where the water dried out last.
			var mark := exp(-pow((up - line + 0.02) / 0.025, 2.0)) * 0.35
			var a := clampf(damp * (0.7 + 0.25 * (1.0 - up)) + mark * damp, 0.0, 0.92)
			var colour := Color(0.075, 0.078, 0.068)
			# Moss and algae low down, in patches.
			var green := smoothstep(0.15, 0.45, moss.get_noise_2d(x, y) + 0.25 * (1.0 - up) - 0.15) * (1.0 - smoothstep(0.1, 0.4, up))
			colour = colour.lerp(Color(0.16, 0.2, 0.08), green)
			a = maxf(a, green * 0.85)
			albedo.set_pixel(x, y, Color(colour.r, colour.g, colour.b, a))
	_soft_edges(albedo, 60, 12)
	_save(albedo, "damp")

## The high-water mark: the bottom of the picture is under the sleeve's wet band (shaders/nordic_damp.gdshader).
func _tide() -> void:
	var w := 512
	var h := 256
	var albedo := Image.create(w, h, false, Image.FORMAT_RGBA8)
	var wobble := _noise(7301, 0.01, 2)
	var fine := _noise(7302, 0.08, 3)
	for y in h:
		for x in w:
			var up := 1.0 - float(y) / h
			var top := 0.72 + 0.06 * wobble.get_noise_2d(x, 0.0)
			# Algae and wet grime, thick low down, thinning up to the mark.
			var algae := (1.0 - smoothstep(0.1, top - 0.05, up)) * (0.7 + 0.3 * fine.get_noise_2d(x, y))
			var salt := exp(-pow((up - top) / 0.02, 2.0)) * smoothstep(-0.4, 0.2, wobble.get_noise_2d(x * 3.0, 50.0))
			var wa := algae * 0.7
			var ws := salt * 0.45
			var colour := (Color(0.095, 0.11, 0.085) * wa + Color(0.5, 0.5, 0.47) * ws) / maxf(wa + ws, 1e-4)
			var a := clampf(maxf(wa, ws), 0.0, 1.0) * smoothstep(0.0, 0.08, up)
			albedo.set_pixel(x, y, Color(colour.r, colour.g, colour.b, a))
	_save(albedo, "tide")

## Fades the alpha to 0 within `sides` pixels of the left and right edges and `ends` of the top and bottom, so a
## decal never shows its box.
func _soft_edges(image: Image, sides: int, ends: int) -> void:
	for y in image.get_height():
		for x in image.get_width():
			var f := 1.0
			if sides > 0:
				f *= smoothstep(0.0, sides, mini(x, image.get_width() - 1 - x))
			if ends > 0:
				f *= smoothstep(0.0, ends, mini(y, image.get_height() - 1 - y))
			if f < 1.0:
				var c := image.get_pixel(x, y)
				c.a *= f
				image.set_pixel(x, y, c)
