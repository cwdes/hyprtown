extends RefCounted
## One body of the Nordic cast in every pose the game puts it in, in a row on the light grey studio of
## tools/previews/nordic_characters.gd: standing (front, side, back), walking, talking, seated (an upright chair with
## armrests, a lounge chair with the ankles crossed), typing at a desk, stamping, slumped, leaning on a table,
## pointing and kneeling. To judge how the clothes sit on the body in each (nothing through the body, collars and cuffs
## clear), and the look up close. tools/previews/cast_fit.sh films and sheets it for every body.
##
##   tools/run_godot.sh 150 /tmp/f.log --path . --script tools/shot.gd -- --window=1600x900 --size=2400x900 \
##       --build=res://tools/previews/cast_fit.gd --look=none --who=lab --poses=front,side,back,walk \
##       --out=/tmp/f --cam="2.4,1.0,22 > 2.4,0.95,0 @9" --seconds=1.5 --wait=90
##
## --who: genesis, builder, correspondent, lab, townsfolk (the plain figure), you (the owner's own body).
## --poses: a list of the names in POSES, laid out left to right SPACING apart from x = 0.
const Kit = preload("res://scripts/geometry.gd")
const Contractor = preload("res://scripts/contractor.gd")
const Studio = preload("res://tools/previews/nordic_characters.gd")
const Seat = preload("res://scripts/seating/seat.gd")
const Sitter = preload("res://scripts/seating/sitter.gd")
const WorkPose = preload("res://scripts/characters/work_pose.gd")

## The bodies as the game builds them (data/world_seed.json's records; the player's as scripts/seating/seating.gd does).
const WHO := {
	"genesis": [{"id": "genesis", "name": "Genesis", "style": "mantle"}, "b8a45e"],
	"builder": [{"id": "builder", "name": "Mason", "style": "tools"}, "7e4521"],
	"correspondent": [{"id": "correspondent", "name": "Mailman", "style": "satchel"}, "375273"],
	"lab": [{"id": "lab", "name": "Analyst", "style": ""}, "702b28"],
	"townsfolk": [{"id": "coach", "name": "Coach", "style": ""}, "6e7747"],
	"you": [{"id": "you", "name": "You", "style": ""}, "688499"],
	# The council's figures (DECISIONS 195), by the ids scripts/council_residents.gd builds them under.
	"council.plato": [{"id": "council.plato", "name": "Plato", "style": ""}, "6f8fb0"],
	"council.aristotle": [{"id": "council.aristotle", "name": "Aristotle", "style": ""}, "8a9a5b"],
	"council.nietzsche": [{"id": "council.nietzsche", "name": "Nietzsche", "style": ""}, "9c4f6a"],
	"council.grant": [{"id": "council.grant", "name": "Grant", "style": ""}, "4f6475"],
	"council.rockefeller": [{"id": "council.rockefeller", "name": "Rockefeller", "style": ""}, "b39b5a"],
	"council.contrarian": [{"id": "council.contrarian", "name": "The Contrarian", "style": ""}, "34465a"],
	"council.deployer": [{"id": "council.deployer", "name": "The Deployer", "style": ""}, "5d7f6b"],
	"council.toolmaker": [{"id": "council.toolmaker", "name": "The Toolmaker", "style": ""}, "b0573f"],
}

## name: [yaw (degrees, 0 faces the camera), what it does].
const POSES := {
	"front": [0.0, "idle"], "side": [90.0, "idle"], "back": [180.0, "idle"], "three": [-35.0, "idle"],
	"walk": [30.0, "walk:0.33"], "stride": [90.0, "walk:0.9"], "jog": [90.0, "run:0.2"], "talk": [20.0, "talk:1.2"],
	"sit": [60.0, "sit:upright"], "lounge": [40.0, "sit:lounge"], "bench": [75.0, "sit:bench"],
	"type": [70.0, "work:type"], "write": [60.0, "work:write"], "stamp": [55.0, "work:stamp"],
	"slump": [70.0, "work:slump"], "lean": [60.0, "work:lean"], "point": [25.0, "work:point"],
	"kneel": [60.0, "kneel:2.6"], "work": [60.0, "work:0.6"], "pickup": [70.0, "pickup:0.8"], "hold": [30.0, "hold:0.6"],
}
const SPACING := 1.25

static func build(stage: Node3D) -> void:
	var args: Dictionary = Studio.options()
	Studio.studio(stage)
	var paper := Kit.material(Studio.PAPER, 0.0, 0.95)
	Kit.box(stage, Vector3(120, 0.2, 60), Vector3(0, -0.1, 0), paper, false)
	Kit.box(stage, Vector3(120, 40, 0.2), Vector3(0, 20, -3.5), paper, false)
	stage.tree_exiting.connect(func():
		Contractor.release()
		Kit.clear_caches())
	var who := String(args.get("who", "lab"))
	var spacing := float(args.get("spacing", str(SPACING)))
	var names := String(args.get("poses", "front,side,back")).split(",", false)
	for k in names.size():
		# "lab/front": another body in that pose (a lineup of several).
		var parts := names[k].split("/")
		place(stage, parts[0] if parts.size() > 1 else who, parts[-1], Vector3(k * spacing, 0, 0))

static func place(stage: Node3D, who: String, pose_name: String, at: Vector3) -> Node3D:
	var entry: Array = WHO[who]
	# "sit@90": the pose turned to another yaw.
	var turned := pose_name.split("@")
	var spec: Array = POSES[turned[0]]
	var yaw := deg_to_rad(float(turned[1]) if turned.size() > 1 else float(spec[0]))
	var what := String(spec[1]).split(":")
	var holder := Node3D.new()
	holder.name = "%s_%s" % [who, pose_name]
	stage.add_child(holder)
	holder.position = at
	holder.rotation.y = yaw
	var body := Contractor.new()
	body.show_nameplate = false
	body.build(entry[0], Color(entry[1]))
	holder.add_child(body)
	match what[0]:
		"sit":
			_sit(holder, body, what[1])
		"work":
			_work(holder, body, what[1])
		"idle":
			body.pose("idle", 0.8)
		_:
			body.pose(what[0], float(what[1]))
	return body

## A plain seat of `kind` and the body sat on it, at once.
static func _sit(holder: Node3D, body: Node3D, kind: String) -> void:
	var wood := Kit.material(Color("4a3b2e"), 0.0, 0.7)
	var seat := Seat.new()
	seat.kind = kind
	seat.furniture = kind
	var height := {"upright": 0.46, "lounge": 0.38, "bench": 0.45}[kind] as float
	seat.seat_height = height
	seat.depth = 0.24 if kind != "lounge" else 0.3
	seat.backed = kind != "bench"
	seat.recline = 0.32 if kind == "lounge" else 0.06
	if kind == "upright":
		seat.rests = [Vector3(-0.29, 0.2, -0.05), Vector3(0.29, 0.2, -0.05)]
	# The seat faces -Z; turn it to face the holder's +Z (the way the body faces).
	seat.rotation.y = PI
	seat.position = Vector3(0, height, -0.12)
	holder.add_child(seat)
	Kit.box(holder, Vector3(0.52, 0.06, 0.5), Vector3(0, height - 0.03, -0.12), wood)
	if seat.backed:
		var back := Kit.box(holder, Vector3(0.52, 0.6, 0.05), Vector3(0, height + 0.3, -0.42), wood)
		back.rotation.x = -seat.recline
	if kind == "upright":
		for x in [-0.29, 0.29]:
			Kit.box(holder, Vector3(0.06, 0.04, 0.42), Vector3(x, height + 0.2, -0.1), wood)
	var sitter = Sitter.attach(body)
	sitter.sit(seat, Vector3.ZERO, 0.0)

## A work pose before a plain desk or table, the targets set as the rooms' routines set them.
static func _work(holder: Node3D, body: Node3D, mode: String) -> void:
	var wood := Kit.material(Color("4a3b2e"), 0.0, 0.7)
	var top := 0.74 if mode in ["type", "write"] else 0.92
	if mode == "type":
		_sit(holder, body, "bench")
	if mode in ["type", "write", "stamp", "lean"]:
		Kit.box(holder, Vector3(0.9, 0.04, 0.5), Vector3(0, top, 0.55), wood)
	var pose = WorkPose.on(body)
	var ahead := holder.global_transform
	pose.desk = ahead * Vector3(0, top + 0.02, 0.4)
	if mode == "slump":
		pose.desk = ahead * Vector3(0, 0.0, 0.9)
	pose.looks = [ahead * Vector3(0, 1.2, 1.4)]
	pose.aim = ahead * Vector3(-0.6, 1.7, 2.5)
	pose.mode = mode
	if mode != "type":
		body.set_activity("idle")
