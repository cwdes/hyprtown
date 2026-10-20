extends SceneTree
## How far each body's clothes pass into it in every pose the game uses (tests/fit_probe.gd on the poses of
## tools/previews/cast_fit.gd), as a table: per body and pose, the cloth vertices inside the body, the share of all
## its cloth vertices, the deepest (cm) and where. Headless, offline.
##   godot --headless --path . --script tools/fit_report.gd -- [--who=genesis,builder] [--poses=walk,sit] [--step=1]
const CastFit = preload("res://tools/previews/cast_fit.gd")
const FitProbe = preload("res://tests/fit_probe.gd")
const Contractor = preload("res://scripts/contractor.gd")

const ALL := "front,walk,stride,jog,talk,sit,lounge,bench,type,write,stamp,slump,lean,point,kneel,pickup,hold"

func _initialize() -> void:
	OS.set_environment("AGORA_PORT", "1")
	run.call_deferred()

func run() -> void:
	var options := {}
	for arg in OS.get_cmdline_user_args():
		var parts := arg.trim_prefix("--").split("=", true, 1)
		options[parts[0]] = parts[1] if parts.size() > 1 else ""
	var who := String(options.get("who", "genesis,builder,correspondent,lab,townsfolk,you")).split(",", false)
	var poses := String(options.get("poses", ALL)).split(",", false)
	var step := int(options.get("step", "1"))
	var stage := Node3D.new()
	root.add_child(stage)
	var bodies := []
	var x := 0.0
	for w in who:
		for p in poses:
			bodies.append([w, p, CastFit.place(stage, w, p, Vector3(x, 0, 0))])
			x += 3.0
	var probes := []
	for entry in bodies:
		probes.append(FitProbe.new(entry[2], step) if entry[2].get("skeleton") != null else null)
	await create_timer(1.8).timeout
	await process_frame
	await process_frame
	var totals := {}
	for k in bodies.size():
		var entry: Array = bodies[k]
		var body: Node3D = entry[2]
		if probes[k] == null:
			continue
		var result: Dictionary = probes[k].measure()
		var share: float = 100.0 * result["inside"] / maxf(result["cloth"], 1.0)
		var at: Vector3 = body.global_transform.affine_inverse() * result["where"]
		print("FIT %-13s %-7s %5d / %5d  %5.2f%%  deepest %4.1f cm at (%.2f, %.2f, %.2f)" % [entry[0], entry[1],
			result["inside"], result["cloth"], share, result["deepest"] * 100.0, at.x, at.y, at.z])
		totals[entry[0]] = totals.get(entry[0], 0) + result["inside"]
		var fit: Node = body.get_node_or_null("ClothFit")
		if fit != null and options.has("parts"):
			print("      shapes ", fit.weights)
		if options.has("parts"):
			var parts: Dictionary = result["parts"]
			var keys := parts.keys()
			keys.sort_custom(func(x, y): return parts[x] > parts[y])
			print("      ", ", ".join(keys.slice(0, 8).map(func(key): return "%s %d" % [key, parts[key]])))
	print("FIT TOTALS ", totals)
	stage.queue_free()
	await process_frame
	Contractor.release()
	quit()
