extends RefCounted
## The owner's council as the world dresses it (scripts/characters/council_figures.gd, DECISIONS 192): Plato,
## Aristotle, Nietzsche, Grant and Rockefeller in a row on the studio of tools/previews/nordic_characters.gd, standing
## (--pose=front, three, side) or seated in an upright chair (--pose=sit), to judge that each reads apart at a glance.
##
##   AGORA_PORT=1 ~/.local/bin/gpu-slot tools/run_godot.sh 150 /tmp/c.log --path . --script tools/shot.gd -- \
##       --window=1600x900 --size=2400x900 --build=res://tools/previews/council_cast.gd --look=none --pose=front \
##       --out=/tmp/c --cam="2.5,1.1,40 > 2.5,1.1,0 @4.6" --sheet=none --seconds=1.5 --wait=90
const Kit = preload("res://scripts/geometry.gd")
const Contractor = preload("res://scripts/contractor.gd")
const Studio = preload("res://tools/previews/nordic_characters.gd")
const CastFit = preload("res://tools/previews/cast_fit.gd")
const Figures = preload("res://scripts/characters/council_figures.gd")

const MEMBERS := [["plato", "Plato", "6f8fb0"], ["aristotle", "Aristotle", "8a9a5b"], ["nietzsche", "Nietzsche", "9c4f6a"],
	["grant", "Grant", "4f6475"], ["rockefeller", "Rockefeller", "b39b5a"], ["contrarian", "The Contrarian", "34465a"],
	["deployer", "The Deployer", "5d7f6b"], ["toolmaker", "The Toolmaker", "b0573f"]]
const YAW := {"front": 0.0, "three": -35.0, "side": 90.0, "sit": 30.0, "back": 180.0}

static func build(stage: Node3D) -> void:
	var args: Dictionary = Studio.options()
	Studio.studio(stage)
	var paper := Kit.material(Studio.PAPER, 0.0, 0.95)
	Kit.box(stage, Vector3(120, 0.2, 60), Vector3(0, -0.1, 0), paper, false)
	Kit.box(stage, Vector3(120, 40, 0.2), Vector3(0, 20, -3.5), paper, false)
	stage.tree_exiting.connect(func():
		Contractor.release()
		Kit.clear_caches())
	var pose := String(args.get("pose", "front"))
	for k in MEMBERS.size():
		var holder := Node3D.new()
		holder.name = MEMBERS[k][0]
		stage.add_child(holder)
		holder.position = Vector3(k * 1.25, 0, 0)
		holder.rotation.y = deg_to_rad(YAW.get(pose, 0.0))
		var body := Contractor.new()
		body.show_nameplate = false
		body.build({"id": "council." + MEMBERS[k][0], "name": MEMBERS[k][1], "style": ""}, Color(MEMBERS[k][2]))
		holder.add_child(body)
		Figures.dress(body, MEMBERS[k][0], Color(MEMBERS[k][2]))
		if pose == "sit":
			CastFit._sit(holder, body, "upright")
		else:
			body.pose("idle", 0.8)
