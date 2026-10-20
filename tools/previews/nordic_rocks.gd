extends RefCounted
## The Nordic world's loose rocks alone (scripts/nordic/rocks.gd, tools/blender/rocks/rocks.py), in their own material
## (Materials.loose_rock(): the baked atlas under the granite's grain), lined up on a sand-grey floor in two rows: the
## boulders and slabs at 1.6 m across, the stones in front at 0.5 m. Photograph it in the shared light:
##   tools/run_godot.sh 300 <log> --path . --resolution 1600x1000 --script tools/shot.gd -- \
##     --build=res://tools/previews/nordic_rocks.gd --out=<dir>/rocks --size=2560x1440 \
##     --cam="0,2.2,7 > 0,0.4,0 @50"          the lineup
##     --cam="-4.5,1.4,2.6 > -4.5,0.5,0 @45"  the first boulders at arm's length
## With --set... nothing: tune the shader's atlas uniforms (atlas_green, atlas_strength) here to judge the bake.
const Rocks = preload("res://scripts/nordic/rocks.gd")
const Materials = preload("res://scripts/nordic/materials.gd")

static func build(stage: Node3D) -> void:
	var floor := MeshInstance3D.new()
	var plane := PlaneMesh.new()
	plane.size = Vector2(60, 60)
	floor.mesh = plane
	var grey := StandardMaterial3D.new()
	grey.albedo_color = Color(0.32, 0.31, 0.29)
	grey.roughness = 0.95
	floor.material_override = grey
	stage.add_child(floor)
	var material := Materials.loose_rock()
	# A row behind with the atlas off (its normal map flat), to see what the bake adds.
	var flat := material.duplicate() as ShaderMaterial
	flat.set_shader_parameter("atlas_strength", 0.0)
	for variant in Rocks.BOULDERS + Rocks.SLABS:
		var instance := MeshInstance3D.new()
		instance.mesh = Rocks.loose_mesh(variant)
		instance.material_override = flat
		instance.transform = Transform3D(Basis.IDENTITY.scaled(Vector3.ONE * 0.8), Vector3((variant - 7.0) * 1.75, 0.24, -2.6))
		stage.add_child(instance)
	for variant in Rocks.BOULDERS + Rocks.SLABS + Rocks.STONES:
		var instance := MeshInstance3D.new()
		instance.mesh = Rocks.loose_mesh(variant)
		instance.material_override = material
		var stone := variant >= Rocks.BOULDERS + Rocks.SLABS
		var size := 0.25 if stone else 0.8
		var column := variant - Rocks.BOULDERS - Rocks.SLABS if stone else variant
		var x := (column - 7.0) * 1.75 if not stone else (column - 1.5) * 0.8
		instance.transform = Transform3D(Basis.IDENTITY.scaled(Vector3.ONE * size), Vector3(x, size * 0.3, 2.2 if stone else 0.0))
		stage.add_child(instance)
