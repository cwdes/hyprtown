extends SceneTree
## Where plants and rocks meet the ground (DECISIONS 133): the cover and scree maps the bake hands the land's rock
## material (scripts/nordic/ground_contact.gd), the plants' own variety laid over them without moving any, the crowberry
## and lingonberry mats' cards drawn from above, and the cliff's sculpted gneiss kept from stacking into a ladder.
## CPU/state checks only: they say nothing about how it looks.
const Wait = preload("res://tests/wait.gd")
const Flora = preload("res://scripts/nordic/flora.gd")
const GroundContact = preload("res://scripts/nordic/ground_contact.gd")
const CliffRock = preload("res://scripts/nordic/cliff_rock.gd")
var finished := false

func _initialize() -> void:
	OS.set_environment("AGORA_PORT", "1")
	run.call_deferred()
	watchdog.call_deferred()

func watchdog() -> void:
	await create_timer(90.0).timeout
	if not finished:
		push_error("Ground contact test timed out after an assertion.")
		quit(1)

func run() -> void:
	assert(ResourceLoader.exists("res://scenes/nordic_environment.scn"), "Bake the Nordic world first.")
	var environment: Node3D = (load("res://scenes/nordic_environment.scn") as PackedScene).instantiate()
	check_maps(environment)
	check_variety()
	check_mats()
	check_cliff()
	environment.free()
	finished = true
	Wait.done(self, "PASS ground_contact_test")

## The terrain's material carries both maps over their areas, and the cover map says what grows where: shade and the
## heath's carpet under heather, shade under a juniper and round a tree's foot, nothing on bare ground far from any plant.
func check_maps(environment: Node3D) -> void:
	var chunk := environment.find_child("Chunk_*", true, false) as MeshInstance3D
	assert(chunk != null and chunk.mesh != null, "The land is drawn.")
	var material := chunk.mesh.surface_get_material(0) as ShaderMaterial
	var cover := material.get_shader_parameter("cover_map") as Texture2D
	var scree := material.get_shader_parameter("scree_map") as Texture2D
	assert(cover != null and scree != null, "The bake gives the ground both maps.")
	var area := Flora.ISLANDS_AREA
	assert(material.get_shader_parameter("cover_rect") == Vector4(area.position.x, area.position.y, area.size.x, area.size.y))
	assert(cover.get_width() == roundi(area.size.x / GroundContact.CELL) and cover.get_height() == roundi(area.size.y / GroundContact.CELL))
	assert(scree.get_height() == roundi(GroundContact.SCREE_AREA.size.y / GroundContact.CELL))
	# The same map again from the saved placements (the bake's is on the GPU here): it is made from them alone.
	var instances: Dictionary = environment.get_node("Flora").get_meta("instances")
	var image := GroundContact.cover_image(instances)
	assert(image.get_width() == cover.get_width() and image.get_height() == cover.get_height())
	var at := func(p: Vector2) -> Color:
		return image.get_pixel(clampi(int((p.x - area.position.x) / GroundContact.CELL), 0, image.get_width() - 1),
			clampi(int((p.y - area.position.y) / GroundContact.CELL), 0, image.get_height() - 1))
	var heather_seen := 0
	var heath_under := 0
	var heather_colour := 0
	var buffer: PackedFloat32Array = instances["heather"]
	for start in range(0, buffer.size(), Flora.INSTANCE_FLOATS):
		var c: Color = at.call(Vector2(buffer[start + 3], buffer[start + 11]))
		heather_seen += 1
		if c.g > 0.5 and c.r > 0.25:
			heath_under += 1
		if c.b > 0.3:
			heather_colour += 1
	assert(heath_under > heather_seen * 0.95, "Under a heather the ground is shaded heath (%d of %d)." % [heath_under, heather_seen])
	assert(heather_colour > heather_seen * 0.8, "And takes some of heather's colour (%d of %d)." % [heather_colour, heather_seen])
	buffer = instances["juniper"]
	for start in range(0, buffer.size(), Flora.INSTANCE_FLOATS):
		assert((at.call(Vector2(buffer[start + 3], buffer[start + 11])) as Color).r > 0.5, "A juniper shades its root.")
	buffer = instances["pine_old_a"]
	var rooted := 0
	var island_pines := 0
	for start in range(0, buffer.size(), Flora.INSTANCE_FLOATS):
		var p := Vector2(buffer[start + 3], buffer[start + 11])
		if area.has_point(p):
			island_pines += 1
			if (at.call(p + Vector2(0.45, 0.0)) as Color).r > 0.2:
				rooted += 1
	assert(island_pines > 0 and rooted == island_pines, "A ring of shade round every pine's foot (%d of %d)." % [rooted, island_pines])
	# Bare ground: a point with no plant or tree within 3 m has nothing on it.
	var near := {}
	for variant: String in instances:
		var floats: PackedFloat32Array = instances[variant]
		for start in range(0, floats.size(), Flora.INSTANCE_FLOATS):
			near[Vector2i(floori(floats[start + 3] / 3.0), floori(floats[start + 11] / 3.0))] = true
	var bare := 0
	for j in range(1, int(area.size.y / 3.0) - 1, 3):
		for i in range(1, int(area.size.x / 3.0) - 1, 3):
			var cell := Vector2i(floori(area.position.x / 3.0) + i, floori(area.position.y / 3.0) + j)
			var empty := true
			for dj in range(-1, 2):
				for di in range(-1, 2):
					if near.has(cell + Vector2i(di, dj)):
						empty = false
			if empty:
				var c: Color = at.call(Vector2(cell) * 3.0 + Vector2(1.5, 1.5))
				assert(c.r == 0.0 and c.g == 0.0, "Nothing grows here, so nothing shades it: %s" % [Vector2(cell) * 3.0])
				bare += 1
	assert(bare > 50, "Bare ground was checked (%d places)." % bare)
	# The scree map from stones laid by hand: dark at a stone's foot, nothing a metre off.
	var stones: Array[Vector3] = [Vector3(-95.0, 0.0, 0.2), Vector3(-95.0, 4.0, 0.5)]
	var scree_image := GroundContact.scree_image(stones)
	var pixel := func(p: Vector2) -> float:
		return scree_image.get_pixel(int((p.x - GroundContact.SCREE_AREA.position.x) / GroundContact.CELL),
			int((p.y - GroundContact.SCREE_AREA.position.y) / GroundContact.CELL)).r
	assert(pixel.call(Vector2(-95.0, 0.0)) > 0.5 and pixel.call(Vector2(-95.0, 4.0)) > 0.6, "Dark at the stones' feet.")
	assert(pixel.call(Vector2(-95.0, 2.0)) == 0.0 and pixel.call(Vector2(-93.0, 0.0)) == 0.0, "Not between them.")

## A plant's variety changes its size, lean and colour, never where it stands or how deep its foot is.
func check_variety() -> void:
	for variant: String in Flora.VARIETY:
		var xform := Transform3D(Basis(Vector3.UP, 0.7).scaled(Vector3.ONE * 0.8), Vector3(12.3, 4.5, -7.1))
		var item := [variant, xform, Color(0.2, 0.3, 0.4, 0.5)]
		Flora._vary(item, xform.origin.x, xform.origin.z)
		var after: Transform3D = item[1]
		assert(after.origin == xform.origin, "%s stays where it was placed." % variant)
		assert(not after.basis.is_equal_approx(xform.basis), "%s varies." % variant)
		var custom: Color = item[2]
		assert(is_equal_approx(custom.g, 0.3) and is_equal_approx(custom.b, 0.4) and is_equal_approx(custom.a, 0.5), "Only its colour's roll changes.")
		var again := [variant, xform, Color(0.2, 0.3, 0.4, 0.5)]
		Flora._vary(again, xform.origin.x, xform.origin.z)
		assert((again[1] as Transform3D).is_equal_approx(after) and again[2] == item[2], "The same place, the same plant.")

## Crowberry and lingonberry lie under cards drawn from above: near-flat cards mapped to the mats cell.
func check_mats() -> void:
	for variant in ["crowberry", "lingonberry"]:
		var scene := (load("res://assets/nordic/flora/%s.glb" % variant) as PackedScene).instantiate()
		var lod := scene.find_child("LOD0", true, false) as MeshInstance3D
		var flat := 0
		for surface in lod.mesh.get_surface_count():
			var arrays := lod.mesh.surface_get_arrays(surface)
			var vertices: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
			var uvs: PackedVector2Array = arrays[Mesh.ARRAY_TEX_UV]
			var indices: PackedInt32Array = arrays[Mesh.ARRAY_INDEX]
			for t in range(0, indices.size(), 3):
				var a := vertices[indices[t]]
				var normal := (vertices[indices[t + 1]] - a).cross(vertices[indices[t + 2]] - a).normalized()
				var uv := (uvs[indices[t]] + uvs[indices[t + 1]] + uvs[indices[t + 2]]) / 3.0
				# The mats cell: the atlas's fourth column, second row (Godot's v runs down).
				if absf(normal.y) > 0.9 and uv.x > 0.75 and uv.y > 0.25 and uv.y < 0.5:
					flat += 1
		scene.free()
		assert(flat >= 4, "%s's mat lies flat, drawn from above (%d triangles)." % [variant, flat])

## The sculpted gneiss: never the ladder-like mass, the same mass never twice close by, none stacked over another.
func check_cliff() -> void:
	if not ResourceLoader.exists(CliffRock.SOURCE):
		return
	var items := CliffRock.plan_wall()
	assert(items.size() > 12, "The wall still has its masses (%d)." % items.size())
	for k in items.size():
		var a: Array = items[k]
		assert(not CliffRock.LADDERS.has(a[0]), "No ladder of ledges.")
		var pa := (a[1] as Transform3D).origin
		for m in range(k + 1, items.size()):
			var b: Array = items[m]
			var pb := (b[1] as Transform3D).origin
			var apart := Vector2(pa.z, pa.y).distance_to(Vector2(pb.z, pb.y))
			assert(a[0] != b[0] or apart >= CliffRock.SAME_REACH, "The same mass twice close by.")
			assert(absf(pa.z - pb.z) >= CliffRock.STACK_REACH.x or absf(pa.y - pb.y) >= CliffRock.STACK_REACH.y, "Stacked masses.")
