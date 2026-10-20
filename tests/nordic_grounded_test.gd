extends SceneTree
## Nothing in the Nordic world floats: every building,
## deck, slab, stair, boardwalk post, jetty pile, lantern post, prop, rock and tree meets the ground, the sea floor or
## what it rests on, concrete never hangs over the rock without a footing, no deck reaches further than its timber
## spans from a post, and stairs and boardwalk ends land flush (tools/grounding.gd; `tools/ground_check.gd` prints the
## same report with positions). Headless, on the baked scene.
const Wait = preload("res://tests/wait.gd")
const Grounding = preload("res://tools/grounding.gd")
const Contractor = preload("res://scripts/contractor.gd")
var finished := false

func _initialize() -> void:
	OS.set_environment("AGORA_PORT", "1")
	run.call_deferred()
	watchdog.call_deferred()

func watchdog() -> void:
	await create_timer(120.0).timeout
	if not finished:
		push_error("Grounded test timed out after an assertion.")
		quit(1)

func run() -> void:
	assert(ResourceLoader.exists("res://scenes/nordic_environment.scn"), "Bake the Nordic world first: godot --headless --path . --script tools/bake_environment.gd")
	var environment: Node3D = load("res://scenes/nordic_environment.scn").instantiate()
	root.add_child(environment)
	await physics_frame
	await physics_frame
	# The check finds what it is meant to: a post stopped short over the water and a slab lifted off the rock.
	await check_catches(environment)
	var issues := Grounding.check(environment)
	if not issues.is_empty():
		print(Grounding.report(issues))
	assert(issues.is_empty(), "Nothing floats: %d issues (%s); run tools/ground_check.gd for where." % [issues.size(), Grounding.summary(issues)])
	# The contractors' bodies were dressed in the cast as the scene entered the tree: let go of the shared models.
	environment.queue_free()
	await process_frame
	Contractor.release()
	finished = true
	Wait.done(self, "PASS")

## A planted post that stops 1 m over the sea floor and a concrete slab 20 cm over the rock are both reported.
func check_catches(environment: Node3D) -> void:
	var Terrain: GDScript = load("res://scripts/nordic/terrain.gd")
	var Mesher: GDScript = load("res://scripts/nordic/mesher.gd")
	var Materials: GDScript = load("res://scripts/nordic/materials.gd")
	var buildings := environment.get_node("Buildings")
	var wet := Vector2(-64.0, -2.0)   # the channel under the west boardwalk
	var sea_floor: float = Terrain.height_at(wet.x, wet.y)
	var dry := Vector2(-20.0, -12.0)  # the main island's rock
	var rock: float = Terrain.height_at(dry.x, dry.y)
	var probes := {
		"ProbePost": [Vector3(wet.x - 0.06, sea_floor + 1.0, wet.y - 0.06), Vector3(wet.x + 0.06, 1.4, wet.y + 0.06)],
		"ProbeSlab": [Vector3(dry.x - 1.0, rock + 0.2, dry.y - 1.0), Vector3(dry.x + 1.0, rock + 0.5, dry.y + 1.0)],
	}
	for label: String in probes:
		var holder := Node3D.new()
		holder.name = label
		buildings.add_child(holder)
		var st: SurfaceTool = Mesher.begin()
		Mesher.block(st, probes[label][0], probes[label][1])
		Mesher.instance(holder, "Model", Mesher.commit(st, Materials.concrete()))
	var issues := Grounding.check(environment)
	var found := {}
	for issue: Dictionary in issues:
		found[String(issue["piece"]) + " " + String(issue["kind"])] = true
	assert(found.has("Buildings/ProbePost post_short"), "A post short of the sea floor is caught: %s" % str(found.keys()))
	assert(found.has("Buildings/ProbeSlab floating"), "A slab over the rock is caught: %s" % str(found.keys()))
	for label: String in probes:
		buildings.get_node(label).free()
