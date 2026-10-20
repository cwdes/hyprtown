extends Node
## Runtime: the interior exposure zone (docs/research/light_atmosphere.md action 11; God of War's "exposure lights",
## Unreal's eye adaptation in stops per second, without a histogram). One exposure cannot hold a glass room by day and
## the overcast outside it: tuned for the outside, a room seen from inside is a stop or more too dark, and lit to look
## right inside it glows like a lamp shop from the deck. So while the eye is inside a furnished room the picture's
## exposure is raised by the light's `rooms` "exposure" stops (scripts/nordic/light.gd: +0.75 by day, none at
## dusk, when the room's own lamps are the light), eased in and out over about half a second as you cross the
## threshold, as an eye adapts. The rooms are their reflection probes' boxes (Kit.reflections()), which carry the stops
## the light set on them; a jump of the eye (a teleport, a tool's next view) takes the new exposure at once.
## The light's own exposure is the base: when scripts/nordic/light.gd sets the Environment's exposure (a change of
## light), that becomes the base this multiplies.
##   interiors.add_child(ExposureZone.new())   # scripts/nordic/interiors/interiors.gd, once the rooms are built

const Budget = preload("res://scripts/nordic/budget.gd")

## How fast the exposure follows (stops a second), and how far the eye may move in one frame before it counts as a
## jump (m).
const RATE := 2.5
const JUMP := 3.0
## A room's box shrunk by this much (m) across, so standing in a doorway or against the glass is still outside.
const INSET := 0.25
## How near (m) the eye must be to a room's window light for it to be drawn (_gate()).
const WINDOW_NEAR := 30.0

var probes: Array[ReflectionProbe] = []
## The daylight through the rooms' glass (Kit.window_lights()): drawn only while lit in this light and in view.
var windows: Array[Light3D] = []
## The exposure the light set, and what this node last wrote over it.
var base := 1.0
var _written := -1.0
## The stops in use now (eased), and where the eye was last frame.
var stops := 0.0
var _last := Vector3.INF
var _environment: Environment

## The rooms: every furnished room's probe under `root` (the world's buildings); the exposure is the world's
## `Atmosphere`'s (a sibling of `root`), else the viewport's world's.
func watch(root: Node) -> void:
	for node in root.find_children("*", "ReflectionProbe", true, false):
		if node.has_meta("room"):
			probes.append(node)
	for node in root.find_children("WindowLight_*", "Light3D", true, false):
		windows.append(node)
	var atmosphere := root.get_parent().get_node_or_null("Atmosphere") as WorldEnvironment if root.get_parent() else null
	if atmosphere != null:
		_environment = atmosphere.environment

func _process(delta: float) -> void:
	var environment := _find_environment()
	if environment == null:
		return
	if not is_equal_approx(environment.tonemap_exposure, _written):
		base = environment.tonemap_exposure
	var eye := Budget.camera(self)
	var target := 0.0
	var jumped := true
	if eye != null:
		var at := eye.global_position
		target = room_stops(at)
		jumped = _last == Vector3.INF or at.distance_to(_last) > JUMP
		_last = at
	if jumped:
		stops = target
	else:
		stops = move_toward(stops, target, RATE * delta)
	_written = base * pow(2.0, stops)
	environment.tonemap_exposure = _written
	_gate(eye)

## Each window light on only while its light gives it a share, the eye is within WINDOW_NEAR of it and the room behind it
## could be on screen: an area light costs every object drawn while it is in view (docs/research/light_atmosphere.md
## action 10; on every room within the lights' fade it cost the route views about a millisecond), and from further off the
## daylight in a room hardly shows through its glass.
func _gate(eye: Camera3D) -> void:
	for light in windows:
		if not is_instance_valid(light):
			continue
		var on := light.light_energy > 0.0
		if on and eye != null:
			# What it can light: everything within its range of its rectangle (a whole glass plane, Kit.window_lights())
			# on the side it faces (its -Z); near means within WINDOW_NEAR of the rectangle's nearest point.
			var reach := float(light.get("area_range"))
			var size: Vector2 = light.get("area_size") if light.get("area_size") is Vector2 else Vector2.ZERO
			var lit := light.global_transform * AABB(Vector3(-size.x * 0.5 - reach, -size.y * 0.5 - reach, -reach),
				Vector3(size.x + reach * 2.0, size.y + reach * 2.0, reach))
			var local := light.global_transform.affine_inverse() * eye.global_position
			var nearest := light.global_transform * Vector3(clampf(local.x, -size.x * 0.5, size.x * 0.5),
				clampf(local.y, -size.y * 0.5, size.y * 0.5), 0.0)
			on = nearest.distance_to(eye.global_position) < WINDOW_NEAR and Budget.in_view(eye, lit, 1.0)
		if light.visible != on:
			light.visible = on

## The stops of the room `at` is in (its probe's), or 0 outside every room.
func room_stops(at: Vector3) -> float:
	for probe in probes:
		if not is_instance_valid(probe) or not probe.is_inside_tree():
			continue
		var local := probe.global_transform.affine_inverse() * at
		var half := probe.size * 0.5 - Vector3(INSET, 0.0, INSET)
		if absf(local.x) < half.x and absf(local.z) < half.z and absf(local.y) < half.y + 0.5:
			# `exposure_dim`: a room that has darkened itself (the home office's blinds) isn't brightened back up.
			return float(probe.get_meta("exposure", 0.0)) * float(probe.get_meta("exposure_dim", 1.0))
	return 0.0

## Whether the eye is in a room now (the exposure raised or on its way).
func inside() -> bool:
	return stops > 0.01

func _find_environment() -> Environment:
	if _environment != null:
		return _environment
	var world := get_viewport().find_world_3d() if is_inside_tree() else null
	_environment = world.environment if world != null else null
	return _environment
