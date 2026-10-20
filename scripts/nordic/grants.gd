extends Node
## Runtime: the Nordic world's grant architecture (ART_DIRECTION.md, "The charter, shown as architecture"), drawn from
## what the Agora server reports and nothing else. Each node under `Environment/Grants` says in its `grant` metadata
## what makes it appear (scripts/nordic/buildings.gd):
##   {"contractor": id, "prefixes": [...]}  while that contractor's charter grants any capability starting so (the
##                                          Mailman's jetty and boat: mail.* and github.*; Genesis' radio mast:
##                                          user.notify)
##   {"contractor": id, "mode": "ask"}      while it holds any grant whose mode is `ask` (the small amber lamp where its
##                                          boardwalk lands)
##   {"approval": kind}                     while an approval of that kind is pending (the draft islet's formwork:
##                                          contractor.create)
## Until the charter has arrived nothing shows: the architecture explains authority the server holds; it never claims
## it. While the server is offline the charter is as last received (sidecar_client.gd) and pending approvals are
## unknown, so the formwork goes. Hidden pieces have their colliders off too. Presentation only: it grants nothing.
var world: Node3D
var pieces: Array[Node3D] = []

func setup(owner_world: Node3D) -> void:
	world = owner_world
	var root := world.get_node_or_null("Environment/Grants")
	if root:
		for child in root.get_children():
			if child is Node3D and child.has_meta("grant"):
				pieces.append(child)
	var sidecar: Node = world.sidecar
	sidecar.charter_changed.connect(func(_charter): refresh())
	sidecar.approvals_changed.connect(func(_approvals): refresh())
	sidecar.state_changed.connect(func(_state, _detail): refresh())
	refresh()

## Whether a piece's grant holds now.
func holds(grant: Dictionary) -> bool:
	var sidecar: Node = world.sidecar
	if grant.has("approval"):
		if not sidecar.is_ready():
			return false
		for item in sidecar.approvals.get("items", []):
			if item.get("status", "") == "pending" and str(item.get("kind", "")) == str(grant["approval"]):
				return true
		return false
	var record: Dictionary = sidecar.charter_record(str(grant.get("contractor", "")))
	var grants: Dictionary = record.get("grants", {})
	if grant.has("mode"):
		return grants.values().has(grant["mode"])
	for capability in grants:
		for prefix in grant.get("prefixes", []):
			if str(capability).begins_with(str(prefix)):
				return true
	return false

func refresh() -> void:
	# The sea's foam rings round the jetty's piles and the boat's hull (scripts/nordic/waterline.gd) come and go with them.
	var afloat := false
	for piece in pieces:
		if not is_instance_valid(piece):
			continue
		var shown := holds(piece.get_meta("grant"))
		piece.visible = shown
		afloat = afloat or (shown and String(piece.name) in ["Jetty", "Boat"])
		for shape: CollisionShape3D in piece.find_children("*", "CollisionShape3D", true, false):
			shape.set_deferred("disabled", not shown)
		for light: Light3D in piece.find_children("*", "Light3D", true, false):
			light.visible = shown
	var sea := world.get_node_or_null("Environment/Sea") as MeshInstance3D
	if sea and sea.material_override is ShaderMaterial:
		(sea.material_override as ShaderMaterial).set_shader_parameter("grant_contact", 1.0 if afloat else 0.0)

## What shows now, by piece name (for tests and the walk probe's report).
func shown() -> PackedStringArray:
	var names := PackedStringArray()
	for piece in pieces:
		if is_instance_valid(piece) and piece.visible:
			names.append(piece.name)
	return names
