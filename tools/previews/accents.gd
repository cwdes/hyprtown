extends RefCounted
## The agents' accent colours in the world (DECISIONS 262): the cast in a row on the post boardwalk's first leg, over
## open water, for tools/shot.gd to photograph at 3, 7 and 28 m in the world's own light. tools/previews/accents.sh
## renders every look (Nordic.ACCENT_LOOKS) this way and lays the photos out as contact sheets.
##
##   AGORA_PORT=1 ~/.local/bin/gpu-slot tools/run_godot.sh 200 /tmp/a.log --path . --script tools/shot.gd -- \
##       --window=1280x720 --size=2560x1440 --scene=res://scenes/nordic_environment.scn \
##       --build=res://tools/previews/accents.gd --accent=trim --facing=front --light=overcast,dusk --quality=ultra \
##       --still --out=/tmp/a --cam="32.0,3.15,4.65 > 6.0,2.5,-5.75 @72" --sheet=none --seconds=1.0 --wait=60
##
## Options (after `--`): --accent=seam|trim|lit (the look; without it the game's own), --facing=front|back (toward
## the cameras, which accents.sh puts east of the row, or away from them), --row=cast|council.
const Contractor = preload("res://scripts/contractor.gd")
const Nordic = preload("res://scripts/characters/nordic.gd")
const Studio = preload("res://tools/previews/nordic_characters.gd")
const Figures = preload("res://scripts/characters/council_figures.gd")

## The row: the post boardwalk's first leg (scripts/nordic/layout.gd BOARDWALKS["post"]), its deck 1.6 m over the sea.
const FROM := Vector3(3.5, 1.6, 0.5)
const TO := Vector3(8.5, 1.6, -12.0)
const SPACING := 1.1
## The row's middle this far along the leg from the leg's middle, so the lantern on its near edge stands between the
## 3 m groups, out of their pictures.
const SHIFT := -1.65
## Who stands in the row, in order: [record, accent]. Each agent wears its record's accent (data/world_seed.json;
## DECISIONS 264), your body your own colour (Tokens.YOU), a desk agent and a created agent a created agent's accent
## (sidecar charter.CREATED_ACCENTS).
const CAST := [
	[{"id": "genesis", "name": "Genesis", "style": "mantle"}, "b8a45e"],
	[{"id": "builder", "name": "Mason", "style": "tools"}, "7e4521"],
	[{"id": "correspondent", "name": "Mailman", "style": "satchel"}, "375273"],
	[{"id": "lab", "name": "Analyst", "style": ""}, "702b28"],
	[{"id": "you", "name": "You", "style": ""}, "688499"],
	[{"id": "desk.sample", "name": "Desk agent", "style": ""}, "7f9aab"],
	[{"id": "coach", "name": "Coach", "style": ""}, "b98f73"],
]
## The council (data/council/members.json's accents), on the same leg.
const COUNCIL := [["plato", "6f8fb0"], ["aristotle", "8a9a5b"], ["nietzsche", "9c4f6a"], ["grant", "4f6475"],
	["rockefeller", "b39b5a"], ["contrarian", "34465a"], ["deployer", "5d7f6b"], ["toolmaker", "b0573f"]]

static func build(stage: Node3D) -> void:
	var args: Dictionary = Studio.options()
	if args.has("accent"):
		Nordic.accent_look = String(args["accent"])
	stage.tree_exiting.connect(func(): Contractor.release())
	var along := (TO - FROM).normalized()
	var east := Vector3(-along.z, 0.0, along.x)
	var toward: Vector3 = east if String(args.get("facing", "front")) == "front" else -east
	var middle := FROM.lerp(TO, 0.5) + along * SHIFT
	var row: Array = []
	if String(args.get("row", "cast")) == "council":
		for member: Array in COUNCIL:
			row.append([{"id": "council." + String(member[0]), "name": String(member[0]).capitalize(), "style": ""}, member[1]])
	else:
		row = CAST
	for k in row.size():
		var body := Contractor.new()
		body.show_nameplate = false
		body.build(row[k][0], Color(row[k][1]))
		stage.add_child(body)
		body.position = middle + along * ((k - (row.size() - 1) * 0.5) * SPACING)
		body.rotation.y = atan2(toward.x, toward.z)
		body.pose("idle", 0.8)
		var id := String(row[k][0]["id"])
		if id.begins_with("council."):
			Figures.dress(body, id.trim_prefix("council."), Color(row[k][1]))
