extends RefCounted
## The nameplates in a row (a name alone, with a status, with a detail), as tools/shot.gd photographs them:
##   godot --path . --resolution 1600x900 --script tools/shot.gd -- --build=res://tools/previews/nameplates.gd \
##       --out=/tmp/plates --cam="0,1.7,7 > 0,2,0 @60" --size=1600x900
const Nameplate = preload("res://scripts/nameplate.gd")

static func build(stage: Node3D) -> void:
	var ground := MeshInstance3D.new()
	var slab := BoxMesh.new()
	slab.size = Vector3(30, 0.1, 12)
	ground.mesh = slab
	ground.position = Vector3(0, -0.05, 0)
	stage.add_child(ground)
	var says := [["Genesis", "", Color.WHITE, ""], ["Mailman", "", Color.WHITE, ""],
		["Architect", "working", Color("8fd18f"), ""],
		["Architect", "working", Color("8fd18f"), "Reading data/world_seed.json and the nordic layout notes"],
		["Reviewer", "server offline", Color("c3c8cb"), ""]]
	for index in says.size():
		var plate := Nameplate.new()
		plate.position = Vector3((index - 2) * 1.6, 1.9, 0)
		stage.add_child(plate)
		plate.set_lines(says[index][0], says[index][1], says[index][2], says[index][3])
