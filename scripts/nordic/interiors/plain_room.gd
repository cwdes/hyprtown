extends Node3D
## The room of a building that brings no furniture of its own (DECISIONS 187: a new building of the Mason's, before or
## without its scripts/nordic/interiors/<building>.gd): its shell dressed as every room's is, a warm light at each of
## its Lamp_ markers, the sky's light in through its glass, and a reflection probe over its floor. What the model holds
## (a council's stools, say) is all the furniture it has.
const Kit = preload("res://scripts/nordic/interiors/interior_kit.gd")
const Buildings = preload("res://scripts/nordic/buildings.gd")

var shell_root: Node3D

func _ready() -> void:
	shell_root = Kit.shell(self)
	if shell_root == null:
		return
	Kit.dress_shell(shell_root)
	Kit.building_lights(self, 0.9, Kit.WARM)
	var box := Buildings.extent(shell_root)
	if box.size.length() > 0.0:
		# The room: the model's bounds from the floor to the ceiling (the roof and the deck before it are outside).
		var floor_box := AABB(Vector3(box.position.x + 0.3, 0.0, box.position.z + 0.3),
			Vector3(maxf(box.size.x - 0.6, 1.0), 3.5, maxf(box.size.z - 0.6, 1.0)))
		Kit.reflections(self, floor_box, floor_box.get_center())
