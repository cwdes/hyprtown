extends SceneTree
## Finds what floats in the baked Nordic world (tools/grounding.gd: floating pieces, posts short of the rock or the sea
## floor, concrete hanging over the ground, unsupported overhangs, perched rocks, props and trees, stairs that do not
## land flush) and prints each with where it is. Headless:
##   godot --headless --path . --script tools/ground_check.gd               # the report
##   godot --headless --path . --script tools/ground_check.gd -- --out=DIR  # also DIR/grounding.txt and grounding.json
## It bakes nothing: bake first (tools/bake_environment.gd). tests/nordic_grounded_test.gd fails on
## any issue it reports.
const Grounding = preload("res://tools/grounding.gd")

func _initialize() -> void:
	run.call_deferred()

func run() -> void:
	var out := ""
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--out="):
			out = arg.substr(6)
	var path := "res://scenes/nordic_environment.scn"
	if not ResourceLoader.exists(path):
		push_error("Bake the Nordic world first: godot --headless --path . --script tools/bake_environment.gd")
		quit(1)
		return
	var started := Time.get_ticks_msec()
	var environment: Node3D = load(path).instantiate()
	root.add_child(environment)
	await physics_frame
	await physics_frame
	var issues := Grounding.check(environment)
	var text := Grounding.report(issues)
	print(text)
	print("GROUNDING checked in %d ms." % (Time.get_ticks_msec() - started))
	if out != "":
		DirAccess.make_dir_recursive_absolute(out)
		var file := FileAccess.open(out.path_join("grounding.txt"), FileAccess.WRITE)
		file.store_string(text + "\n")
		file.close()
		var rows := []
		for issue: Dictionary in issues:
			var at: Vector3 = issue["at"]
			rows.append({"kind": issue["kind"], "piece": issue["piece"], "at": [snappedf(at.x, 0.01), snappedf(at.y, 0.01), snappedf(at.z, 0.01)],
				"gap": snappedf(float(issue["gap"]), 0.001), "size": snappedf(float(issue["size"]), 0.01), "note": issue["note"]})
		var json := FileAccess.open(out.path_join("grounding.json"), FileAccess.WRITE)
		json.store_string(JSON.stringify(rows, "  ") + "\n")
		json.close()
	quit(0)
