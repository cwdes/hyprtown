extends RefCounted
## Runtime: a box-projected reflection probe outside each pavilion (LOOK_PLAYBOOK action 8), so its glass and its wet
## deck reflect what stands round it (the cliff, the trees, the other homes, the lamps and its own lit rooms) rather
## than only the open sky, and off-screen too, where the screen-space reflections have nothing. Each is captured once
## (update Once: no cost per frame) from in front of the glass, over the deck, and box-projected onto a box round the
## building, its deck and the water before it. The rooms' own probes inside (interior_kit.gd reflections()) stay.
##
## Added at runtime, after the forest and the interiors (scripts/world.gd), never baked: a probe captured in the bake's
## world (no window, no forest) would be empty. A probe captures once, when it enters the tree; when the light changes
## (scripts/nordic/light.gd set_light) recapture() takes each out of the tree and puts it back, so it captures again in
## the new light.
##   Probes.add(environment)       Environment/Buildings/<Name>/OutsideReflections
##   Probes.recapture(environment)
const Layout = preload("res://scripts/nordic/layout.gd")

const NAME := "OutsideReflections"
## How far the box reaches past the building's footprint (its own frame: x either side, z before the glass and behind
## it), how low (the water) and how high, and where in front of the glass it captures from (m above the floor).
const REACH := {"side": 8.0, "front": 30.0, "back": 3.0, "below": 3.0, "above": 9.0, "eye": 1.8, "ahead": 4.0}
## How far it draws the world into its capture.
const MAX_DISTANCE := 600.0

static func add(environment: Node) -> Array[ReflectionProbe]:
	var made: Array[ReflectionProbe] = []
	var buildings := environment.get_node_or_null("Buildings")
	if buildings == null:
		return made
	for label: String in Layout.BUILDINGS:
		var holder := buildings.get_node_or_null(label.to_pascal_case()) as Node3D
		if holder == null or holder.get_node_or_null(NAME) != null:
			continue
		var size: Vector3 = Layout.BUILDINGS[label]["size"]
		var low := Vector3(-size.x * 0.5 - REACH["side"], -REACH["below"], -size.z * 0.5 - REACH["front"])
		var high := Vector3(size.x * 0.5 + REACH["side"], size.y + REACH["above"], size.z * 0.5 + REACH["back"])
		var box := AABB(low, high - low)
		var probe := ReflectionProbe.new()
		probe.name = NAME
		probe.position = box.get_center()
		probe.size = box.size
		probe.origin_offset = Vector3(0.0, REACH["eye"], -size.z * 0.5 - REACH["ahead"]) - box.get_center()
		probe.box_projection = true
		probe.interior = false
		probe.enable_shadows = true
		probe.update_mode = ReflectionProbe.UPDATE_ONCE
		# The light's own ambient stays (it was tuned without probes): the probe gives reflections only.
		probe.ambient_mode = ReflectionProbe.AMBIENT_DISABLED
		probe.blend_distance = 2.0
		probe.max_distance = MAX_DISTANCE
		holder.add_child(probe)
		made.append(probe)
	return made

## Captures every outside probe again (after the light changed).
static func recapture(environment: Node) -> void:
	for probe in environment.find_children(NAME, "ReflectionProbe", true, false):
		var parent := probe.get_parent()
		var index := probe.get_index()
		parent.remove_child(probe)
		parent.add_child(probe)
		parent.move_child(probe, index)
