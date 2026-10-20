extends SceneTree
## Runtime behaviors (DECISIONS 58): world.gd loads each script in a behaviors folder as a node under Behaviors, in
## name order, calls its setup(world), and leaves out a script that isn't a Node. Every shipped behavior (Builder's
## doors and whatever follows) loads.
##   godot --headless --path . --script tests/behaviors_test.gd
const Wait = preload("res://tests/wait.gd")
var finished := false
var scene: Node3D

func _initialize() -> void:
	OS.set_environment("AGORA_PORT", "1")  # never an Agora server the developer happens to be running
	run.call_deferred()
	watchdog.call_deferred()

func watchdog() -> void:
	await create_timer(120.0).timeout
	if not finished:
		push_error("Behaviors test timed out.")
		quit(1)

func run() -> void:
	scene = load("res://scenes/nordic.tscn").instantiate()
	root.add_child(scene)
	await process_frame
	scene.sidecar.set_process(false)
	assert(scene.behaviors != null and scene.behaviors.name == "Behaviors", "The world has its Behaviors node.")
	var shipped := PackedStringArray()
	for file in DirAccess.get_files_at(scene.BEHAVIORS):
		var script_name := file.trim_suffix(".remap")
		if script_name.ends_with(".gd") and not shipped.has(script_name):
			shipped.append(script_name)
	assert(scene.behaviors.get_child_count() == shipped.size(), "Each shipped behavior is a node: %s." % ", ".join(shipped))
	scene.load_behaviors("res://tests/fixtures/behaviors")
	await process_frame
	assert(scene.behaviors.get_child_count() == shipped.size() + 1, "One more behavior: the one that isn't a Node is left out.")
	var probe: Node = scene.behaviors.get_node_or_null("Probe")
	assert(probe != null and probe.get("world") == scene and probe.get_meta("set_up_with_player", false),
		"It was set up with the world, and could see the player.")
	finished = true
	scene.queue_free()
	await process_frame
	Wait.done(self, "PASS: runtime behaviors: each script in the folder becomes a node under Behaviors and is set up with the world; a script that isn't a Node is left out; every shipped one loads")
