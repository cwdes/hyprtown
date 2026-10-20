extends SceneTree
## Writes each Nordic body's seated pose as the game makes it (the Sitting_Idle clip with scripts/seating/sit_pose.gd
## fitted to an upright chair, tools/previews/cast_fit.gd's "sit"), for the Blender builder's cloth correctives
## (build.py, `corrective`): the clothes are draped again over the seated body and the difference kept as the mesh's
## "Seated" blend shape, which scripts/characters/cloth_fit.gd turns on as the body sits. Every bone's global
## transform in the skeleton's space, in Godot's coordinates (as rig.json's poses).
##   godot --headless --path . --script tools/blender/characters/dump_poses.gd -- <poses.json> [who,...]
## Run it after the bodies are built once (it reads their skeletons); build.sh --poses does both.
const CastFit = preload("res://tools/previews/cast_fit.gd")
const Contractor = preload("res://scripts/contractor.gd")

func _initialize() -> void:
	OS.set_environment("AGORA_PORT", "1")
	run.call_deferred()

func run() -> void:
	var args := OS.get_cmdline_user_args()
	var who := (args[1] if args.size() > 1 else "genesis,builder,correspondent,lab,you,council.plato,council.aristotle,council.nietzsche,council.grant,council.rockefeller,council.contrarian,council.deployer,council.toolmaker").split(",", false)
	var stage := Node3D.new()
	root.add_child(stage)
	var seated := {}
	var bodies := []
	var x := 0.0
	for w in who:
		if not CastFit.WHO.has(w):
			push_error("dump_poses: no such body %s (tools/previews/cast_fit.gd WHO)." % w)
			quit(1)
			return
		var body := CastFit.place(stage, w, "sit@0", Vector3(x, 0, 0))
		x += 3.0
		var skeleton: Skeleton3D = body.get("skeleton")
		if skeleton == null:
			push_error("dump_poses: %s has no skeleton (its model missing? tools/blender/characters/build.sh)." % w)
			quit(1)
			return
		var poses := []
		skeleton.skeleton_updated.connect(func():
			poses.clear()
			for bone in skeleton.get_bone_count():
				poses.append(_matrix(skeleton.get_bone_global_pose(bone))))
		bodies.append([body, poses])
	await create_timer(1.6).timeout
	await process_frame
	await process_frame
	var out := {}
	for entry in bodies:
		var body: Node3D = entry[0]
		out[body.get("kind")] = {"Seated": (entry[1] as Array).duplicate()}
	var file := FileAccess.open(args[0], FileAccess.WRITE)
	file.store_string(JSON.stringify(out, "\t"))
	file.close()
	print("POSES %s -> %s" % [", ".join(out.keys()), args[0]])
	stage.queue_free()
	await process_frame
	Contractor.release()
	quit()

func _matrix(t: Transform3D) -> Array:
	return [t.basis.x.x, t.basis.y.x, t.basis.z.x, t.origin.x,
		t.basis.x.y, t.basis.y.y, t.basis.z.y, t.origin.y,
		t.basis.x.z, t.basis.y.z, t.basis.z.z, t.origin.z]
