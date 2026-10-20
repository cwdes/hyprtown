extends SceneTree
## The clothes keep out of the body (DECISIONS 178): each clothed Nordic body, posed as the game poses it (standing,
## walking, seated in an upright chair, typing at a desk on a bench, stamping a sheet: tools/previews/cast_fit.gd's
## stage), skinned on the CPU with the blend shapes it has set (tests/fit_probe.gd), has at most a small share of its
## cloth vertices inside its shell and none deep in it. The limits are what the fourth pass reached, with a little
## room: a fold tucked a centimetre into a sleeve's top under a coat's shoulder is allowed, a knee through a coat is not.
##   godot --headless --path . --script tests/character_fit_test.gd
const Wait = preload("res://tests/wait.gd")
const CastFit = preload("res://tools/previews/cast_fit.gd")
const FitProbe = preload("res://tests/fit_probe.gd")
const Contractor = preload("res://scripts/contractor.gd")

const WHO := ["genesis", "builder", "correspondent", "lab", "you",
	# The council's figures (DECISIONS 195, tools/blender/characters/era_attire.py).
	"council.plato", "council.aristotle", "council.nietzsche", "council.grant", "council.rockefeller", "council.contrarian",
	"council.deployer", "council.toolmaker"]
const POSES := ["front", "walk", "sit", "type", "stamp"]
## The most of a body's cloth vertices that may be inside it (a share), and how deep any one may be (metres).
const SHARE := 0.025
const DEEPEST := 0.08
## Every second cloth vertex is tested: the whole cast in every pose stays a few seconds.
const STEP := 2

var finished := false

func _initialize() -> void:
	OS.set_environment("AGORA_PORT", "1")
	run.call_deferred()
	watchdog.call_deferred()

func watchdog() -> void:
	await create_timer(120.0).timeout
	if not finished:
		push_error("Character fit test timed out.")
		quit(1)

func run() -> void:
	var stage := Node3D.new()
	root.add_child(stage)
	var bodies := []
	var x := 0.0
	for who in WHO:
		for pose in POSES:
			var body := CastFit.place(stage, who, pose, Vector3(x, 0, 0))
			x += 3.0
			assert(body.get("skeleton") != null, "%s has a skeleton." % who)
			bodies.append([who, pose, body, FitProbe.new(body, STEP)])
	# The work and seated poses ease in over half a second.
	await create_timer(1.6).timeout
	await process_frame
	await process_frame
	var worst := ""
	var worst_share := 0.0
	for entry in bodies:
		var result: Dictionary = entry[3].measure()
		assert(int(result["cloth"]) > 0, "%s wears clothes." % entry[0])
		var share := float(result["inside"]) / float(result["cloth"])
		if share > worst_share:
			worst_share = share
			worst = "%s %s" % [entry[0], entry[1]]
		assert(share <= SHARE, "%s %s: %.1f%% of its cloth is inside the body (%s)." % [entry[0], entry[1], share * 100.0, result["parts"]])
		assert(float(result["deepest"]) <= DEEPEST, "%s %s: cloth %.1f cm inside the body (%s)." % [entry[0], entry[1],
			float(result["deepest"]) * 100.0, result["parts"]])
	# Seated, the long clothes are draped again over the lap: the shape is in.
	for entry in bodies:
		if entry[1] == "sit":
			var fit: Node = entry[2].get_node_or_null("ClothFit")
			assert(fit != null and float(fit.weights.get("Seated", 0.0)) > 0.9, "%s sits with its Seated shape in." % entry[0])
	print("FIT worst %s %.2f%%" % [worst, worst_share * 100.0])
	stage.queue_free()
	await process_frame
	Contractor.release()
	finished = true
	Wait.done(self, "PASS character_fit_test")
