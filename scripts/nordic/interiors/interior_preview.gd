extends Node3D
## A Nordic interior on its own (scenes/nordic/interiors/previews/<building>.tscn): its shell, the interior, a stand-in
## outside and the reference-like view (scripts/nordic/interiors/preview.gd). The lodge's preview stands Builder's hall
## off across the water so its live window has something to show. With `feed` a test feed goes in through the Agora
## server connection's own path: "run" (Builder's hall: a run with three helpers), "mail" (the mail room: the offline
## test model's sample counts). Nothing it shows is real; it is for looking and testing.
const Preview = preload("res://scripts/nordic/interiors/preview.gd")

@export var building := "builders_hall"
@export_enum("fast", "ultra") var quality := "fast"
@export_enum("none", "run", "mail") var feed := "none"

var stage := {}

func _ready() -> void:
	var options := {"quality": quality}
	stage = Preview.lodge_and_hall(self, options) if building == "lodge" else Preview.stage(self, building, options)
	(stage["camera"] as Camera3D).current = true
	var sidecar: Node = stage["sidecar"]
	if feed != "none":
		Preview.feed(sidecar, {"type": "ready", "live": false, "model": "offline test model", "contractors": []})
	match feed:
		"run":
			Preview.feed(sidecar, Preview.test_run(3))
		"mail":
			Preview.feed(sidecar, Preview.test_mail({"important": 3, "later": 12, "promotions": 41}))
