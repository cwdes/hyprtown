extends SceneTree
## Explicit authoring step. Never executes when opening or playing the project.
##   godot --headless --path . --script tools/bake_environment.gd
## Options after `--`: --scene=res://x.scn  --atmosphere=res://x.tres
## (the defaults write the scene the game loads; the options let a bake be tried without touching it).
## The world is assembled by scripts/nordic/nordic.gd into the scene the game loads, with its atmosphere. A binary
## scene: mostly generated mesh data that nobody reviews line by line (built, not committed). The atmosphere is saved
## beside the scene so the look (sky, fog, exposure) can be tuned in the editor without a rebake.
const BUILDER := "res://scripts/nordic/nordic.gd"
const SCENE := "res://scenes/nordic_environment.scn"
const ATMOSPHERE := "res://scenes/nordic_atmosphere.tres"
## Parts smaller than this cast no shadow: fingers and rivets cost shadow-map passes for no visible gain.
const SHADOW_MIN_SIZE := 0.15

func _initialize() -> void:
	var seed = JSON.parse_string(FileAccess.get_file_as_string("res://data/world_seed.json"))
	if not seed is Dictionary:
		push_error("Invalid seed; the existing scene was not overwritten.")
		quit(1)
		return
	var options := {}
	for arg in OS.get_cmdline_user_args():
		var parts := arg.trim_prefix("--").split("=", true, 1)
		options[parts[0]] = parts[1] if parts.size() > 1 else ""
	var builder = load(BUILDER)
	var scene_path: String = options.get("scene", SCENE)
	var atmosphere_path: String = options.get("atmosphere", ATMOSPHERE)
	var environment: Node3D = builder.build(seed)
	assign_owner(environment, environment)
	var skipped_shadows := trim_shadows(environment)
	# What the world is built from, so the game can tell when the code on disk has moved on (scripts/updates.gd).
	environment.set_meta("bake", stamp())
	var atmosphere: WorldEnvironment = environment.get_node("Atmosphere")
	var result := ResourceSaver.save(atmosphere.environment, atmosphere_path, ResourceSaver.FLAG_CHANGE_PATH)
	var scene := PackedScene.new()
	if result == OK:
		result = scene.pack(environment)
	if result == OK:
		result = ResourceSaver.save(scene, scene_path, ResourceSaver.FLAG_COMPRESS)
	if result != OK:
		push_error("Environment bake failed: %s" % error_string(result))
	else:
		print("Baked %s: %d nodes, %d meshes (%d unique), %d small parts without shadows." % [
			scene_path, count(environment, ""), count(environment, "MeshInstance3D"),
			unique_meshes(environment), skipped_shadows])
	environment.free()
	quit(0 if result == OK else 1)

## The sha256 of every script this bake ran, of the seed and of this tool, and when it ran (UTC).
func stamp() -> Dictionary:
	var inputs := {}
	for path in scripts_in("res://scripts"):
		if ResourceLoader.has_cached(path):
			inputs[path] = FileAccess.get_sha256(path)
	for path in ["res://data/world_seed.json", "res://tools/bake_environment.gd"]:
		inputs[path] = FileAccess.get_sha256(path)
	return {"inputs": inputs, "baked_at": Time.get_datetime_string_from_system(true)}

func scripts_in(folder: String) -> PackedStringArray:
	var found := PackedStringArray()
	for file in DirAccess.get_files_at(folder):
		if file.get_extension() == "gd":
			found.append(folder.path_join(file))
	for sub in DirAccess.get_directories_at(folder):
		found.append_array(scripts_in(folder.path_join(sub)))
	return found

func assign_owner(node: Node, owner_root: Node) -> void:
	for child in node.get_children():
		child.owner = owner_root
		# An imported model is saved as a reference; its internals belong to it, not to us.
		if child.scene_file_path == "":
			assign_owner(child, owner_root)

func trim_shadows(root: Node) -> int:
	var trimmed := 0
	for node in root.find_children("*", "MeshInstance3D", true, false):
		var instance := node as MeshInstance3D
		var size := instance.mesh.get_aabb().size * instance.scale.abs()
		if maxf(size.x, maxf(size.y, size.z)) < SHADOW_MIN_SIZE:
			instance.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			trimmed += 1
	return trimmed

func count(root: Node, type: String) -> int:
	return root.find_children("*", type, true, false).size() + (1 if type == "" else 0)

func unique_meshes(root: Node) -> int:
	var seen := {}
	for node in root.find_children("*", "MeshInstance3D", true, false):
		seen[(node as MeshInstance3D).mesh] = true
	return seen.size()
