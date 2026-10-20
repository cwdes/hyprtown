extends SceneTree
## Writes the mannequin's skeleton, as the game plays it, for the Blender character builder (build.py):
## every bone's name, parent and transform in the stance the Nordic bodies are modelled and bound in (the
## first frame of "Idle" after scripts/contractor.gd straightens it), the T-pose it was bound in, the hips'
## height in that stance, and a few frames of the clips the game plays (for clearance checks). Also the
## mannequin's own mesh in the stance, as an OBJ, for proportions only (it is CC0, but it is not committed).
##   godot --headless --path . --script tools/blender/characters/dump_rig.gd -- <rig.json> <mannequin.obj>
## Coordinates are Godot's: +Y up, the figure faces +Z, its left hand at +X. build.py converts them.
const Contractor = preload("res://scripts/contractor.gd")
const Rig = preload("res://scripts/characters/rig.gd")
## Frames of the clips that move the body most, for the posed checks (posed.py): [clip, seconds]. The walk at
## eight phases of its 1.33 s stride, the talk's gestures, the work and the kneel.
const FRAMES := [["Walk", 0.0], ["Walk", 0.17], ["Walk", 0.33], ["Walk", 0.5], ["Walk", 0.67], ["Walk", 0.83],
	["Walk", 1.0], ["Walk", 1.17], ["Jog_Fwd", 0.2], ["Jog_Fwd", 0.55], ["Idle_Talking", 0.4], ["Idle_Talking", 1.2],
	["Idle_Talking", 2.0], ["Idle_Talking", 2.6], ["Interact", 0.3], ["Interact", 0.6], ["Interact", 1.3],
	["PickUp_Table", 0.4], ["PickUp_Table", 0.8], ["Fixing_Kneeling", 1.0], ["Fixing_Kneeling", 2.6],
	["Fixing_Kneeling", 4.0]]

func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	var scene: PackedScene = Contractor.mannequin()
	if scene == null:
		push_error("The mannequin is missing: run `python3 tools/fetch_assets.py`.")
		quit(1)
		return
	var root := scene.instantiate()
	var skeleton: Skeleton3D = root.find_child("Skeleton3D", true, false)
	var player: AnimationPlayer = root.find_child("AnimationPlayer", true, false)
	var idle := player.get_animation(Rig.NEUTRAL_CLIP)
	var rig = Rig.read(skeleton, idle)
	var bones := []
	for bone in skeleton.get_bone_count():
		bones.append({
			"name": skeleton.get_bone_name(bone),
			"parent": skeleton.get_bone_parent(bone),
			"rest_local": _matrix(skeleton.get_bone_rest(bone)),
			"stance": _matrix(rig.neutral[bone]),
		})
	var hips_track := idle.find_track(NodePath("Rig/Skeleton3D:DEF-hips"), Animation.TYPE_POSITION_3D)
	var poses := []
	for frame in FRAMES:
		poses.append({"clip": frame[0], "at": frame[1], "bones": _pose(skeleton, player.get_animation(frame[0]), frame[1])})
	var data := {
		"source": Contractor.MANNEQUIN.get_file(),
		"stance_clip": Rig.NEUTRAL_CLIP,
		"posture": Contractor.POSTURE,
		"hips_stance": _vector(idle.position_track_interpolate(hips_track, 0.0)),
		"bones": bones,
		"poses": poses,
	}
	var out := FileAccess.open(args[0], FileAccess.WRITE)
	out.store_string(JSON.stringify(data, "\t"))
	out.close()
	if args.size() > 1:
		_obj(root.find_child("Mannequin", true, false), rig, args[1])
	print("RIG %d bones -> %s" % [bones.size(), args[0]])
	root.free()
	Contractor.release()
	quit()

## A clip's pose at a time, composed by hand like Rig.read: global transforms per bone.
func _pose(skeleton: Skeleton3D, clip: Animation, at: float) -> Array:
	var count := skeleton.get_bone_count()
	var locals: Array[Transform3D] = []
	for bone in count:
		locals.append(skeleton.get_bone_rest(bone))
	var positions := {}
	var rotations := {}
	for track in clip.get_track_count():
		var bone := skeleton.find_bone(clip.track_get_path(track).get_subname(0))
		if bone < 0:
			continue
		match clip.track_get_type(track):
			Animation.TYPE_POSITION_3D:
				positions[bone] = clip.position_track_interpolate(track, at)
			Animation.TYPE_ROTATION_3D:
				rotations[bone] = clip.rotation_track_interpolate(track, at)
	var result := []
	var globals: Array[Transform3D] = []
	for bone in count:
		var local := locals[bone]
		if rotations.has(bone):
			local.basis = Basis(rotations[bone] as Quaternion)
		if positions.has(bone):
			local.origin = positions[bone]
		var parent := skeleton.get_bone_parent(bone)
		globals.append(local if parent < 0 else globals[parent] * local)
		result.append(_matrix(globals[bone]))
	return result

func _obj(source: MeshInstance3D, rig, path: String) -> void:
	var skin: Skin = source.skin
	var binds: Array[Transform3D] = []
	for bind in skin.get_bind_count():
		var bone := skin.get_bind_bone(bind)
		if bone < 0:
			bone = rig.index[String(skin.get_bind_name(bind)).trim_prefix("DEF-")]
		binds.append(rig.neutral[bone] * skin.get_bind_pose(bind))
	var text := PackedStringArray()
	var offset := 1
	for surface in source.mesh.get_surface_count():
		var arrays := source.mesh.surface_get_arrays(surface)
		var vertices: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
		var bones: PackedInt32Array = arrays[Mesh.ARRAY_BONES]
		var weights: PackedFloat32Array = arrays[Mesh.ARRAY_WEIGHTS]
		var per := bones.size() / vertices.size()
		for v in vertices.size():
			var p := Vector3.ZERO
			for k in per:
				var w := weights[v * per + k]
				if w > 0.0:
					p += (binds[bones[v * per + k]] * vertices[v]) * w
			text.append("v %.5f %.5f %.5f" % [p.x, p.y, p.z])
		var indices: PackedInt32Array = arrays[Mesh.ARRAY_INDEX]
		for t in range(0, indices.size(), 3):
			# Godot winds clockwise; OBJ counter-clockwise.
			text.append("f %d %d %d" % [indices[t] + offset, indices[t + 2] + offset, indices[t + 1] + offset])
		offset += vertices.size()
	var out := FileAccess.open(path, FileAccess.WRITE)
	out.store_string("\n".join(text) + "\n")
	out.close()

func _matrix(t: Transform3D) -> Array:
	return [t.basis.x.x, t.basis.y.x, t.basis.z.x, t.origin.x,
		t.basis.x.y, t.basis.y.y, t.basis.z.y, t.origin.y,
		t.basis.x.z, t.basis.y.z, t.basis.z.z, t.origin.z]

func _vector(v: Vector3) -> Array:
	return [v.x, v.y, v.z]
