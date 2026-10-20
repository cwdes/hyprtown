extends RefCounted
## Tree look-development stage (DECISIONS 120): the baked Nordic world's light and sky with the flora's trees stood in
## rows over the open sea east of the skerries, the sky behind them, drawn as the forest draws them
## (scripts/nordic/forest.gd: its materials and levels of detail, chosen by distance), and nothing else of the forest.
## Needs scenes/nordic_environment.scn. Run with tools/shot.gd:
##
##   tools/shot.gd -- --build=res://tools/previews/nordic_trees.gd --look=none --light=both --quality=ultra \
##       --size=2560x1440 --cam="70,1.7,-60 > 85,7.5,-60 @55"     (the crown from 15 m)
##
## Rows (x, z of the first tree; trees 9 m apart along +z):
##   near   one old pine at (85, -60): from (70, 1.7, -60) its crown at 15 m
##   row    pine_old_a, pine_broad, spruce_tall_a, birch_a, pine_old_b, spruce_mid, birch_b at x 110, z -27..27:
##          from (80, 1.7, 0) at 30 m, (50, 1.7, 0) at 60 m
##   far    the same at x 300, z 53..107: from (150, 1.7, 80) at 150 m, (80, 1.7, 80) at 220 m
## NORDIC_TREES="pine_old_a,pine_broad" changes the rows' variants; NORDIC_LOD=1 draws every tree at that level of detail
## at every distance.
const Forest = preload("res://scripts/nordic/forest.gd")

const ROW := ["pine_old_a", "pine_broad", "spruce_tall_a", "birch_a", "pine_old_b", "spruce_mid", "birch_b"]

static func build(stage: Node3D) -> void:
	var scene := (load("res://scenes/nordic_environment.scn") as PackedScene).instantiate() as Node3D
	stage.add_child(scene)
	var row: Array = ROW
	if OS.get_environment("NORDIC_TREES") != "":
		row = Array(OS.get_environment("NORDIC_TREES").split(","))
	var spots := {}
	_add(spots, "pine_old_a", Vector3(85.0, 0.0, -60.0), 0.3)
	for index in row.size():
		var z := (index - (row.size() - 1) * 0.5) * 9.0
		_add(spots, row[index], Vector3(110.0, 0.0, z), 0.6 + index * 0.9)
		_add(spots, row[index], Vector3(300.0, 0.0, 80.0 + z), 1.2 + index * 0.7)
	var holder := Node3D.new()
	holder.name = "Lineup"
	scene.add_child(holder)
	for variant: String in spots:
		var buffer: PackedFloat32Array = spots[variant]
		var levels := Forest.levels_of(variant)
		var only := int(OS.get_environment("NORDIC_LOD")) if OS.get_environment("NORDIC_LOD") != "" else -1
		for level in levels.size():
			if only >= 0 and level != mini(only, levels.size() - 1):
				continue
			if only >= 0:
				for surface in levels[level].get_surface_count():
					var material := levels[level].surface_get_material(surface) as ShaderMaterial
					material.set_shader_parameter("lod_begin", 0.0)
					material.set_shader_parameter("lod_end", 1.0e6)
			var multimesh := MultiMesh.new()
			multimesh.transform_format = MultiMesh.TRANSFORM_3D
			multimesh.use_custom_data = true
			multimesh.mesh = levels[level]
			multimesh.instance_count = buffer.size() / 16
			multimesh.buffer = buffer
			var instance := MultiMeshInstance3D.new()
			instance.name = "%s_LOD%d" % [variant, level]
			instance.multimesh = multimesh
			instance.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			holder.add_child(instance)
		var caster := MultiMesh.new()
		caster.transform_format = MultiMesh.TRANSFORM_3D
		caster.use_custom_data = true
		caster.mesh = Forest.shadow_caster(variant)
		caster.instance_count = buffer.size() / 16
		caster.buffer = buffer
		var shadow := MultiMeshInstance3D.new()
		shadow.multimesh = caster
		shadow.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_SHADOWS_ONLY
		holder.add_child(shadow)

## One instance of `variant` at `at`, turned by `yaw`, in the saved layout (transform rows, then custom data).
static func _add(spots: Dictionary, variant: String, at: Vector3, yaw: float) -> void:
	var basis := Basis(Vector3.UP, yaw)
	var buffer: PackedFloat32Array = spots.get(variant, PackedFloat32Array())
	for r in 3:
		buffer.append_array([basis.x[r], basis.y[r], basis.z[r], at[r]])
	buffer.append_array([0.5, 0.5, 0.0, 0.0])
	spots[variant] = buffer
