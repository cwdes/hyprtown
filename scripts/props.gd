extends RefCounted
## Places third-party models listed in assets/manifest.json (fetched by tools/fetch_assets.py).
## A missing asset leaves a small marker and a warning instead of breaking the scene.
const Kit = preload("res://scripts/geometry.gd")

static var _resolutions := {}

static func path(asset: String) -> String:
	if _resolutions.is_empty():
		var manifest: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://assets/manifest.json"))
		_resolutions = manifest["polyhaven"]["models"]
	var resolution: String = _resolutions.get(asset, "1k")
	return "res://assets/external/polyhaven/models/%s/%s_%s.gltf" % [asset, asset, resolution]

## Poly Haven models are real-world scale. `lift` raises one whose origin is not at its base
## (e.g. WoodenTable_03 sits 0.37 m below its origin), scaled along with the model.
static func place(parent: Node3D, asset: String, at: Vector3, yaw: float = 0.0, size: float = 1.0, lift: float = 0.0) -> Node3D:
	var file := path(asset)
	var node: Node3D
	if ResourceLoader.exists(file):
		node = load(file).instantiate()
	else:
		push_warning("Missing asset %s: run `python3 tools/fetch_assets.py`." % asset)
		node = Node3D.new()
		Kit.box(node, Vector3.ONE * 0.1, Vector3(0, 0.05, 0), Kit.material(Color("ff00ff")))
	node.name = asset
	node.position = at + Vector3(0, lift * size, 0)
	node.rotation.y = yaw
	node.scale = Vector3.ONE * size
	parent.add_child(node)
	return node
