extends Node3D
## The owner's home base (DECISIONS 103): the private wing of the lodge (assets/nordic/buildings/lodge.glb, made by
## tools/blender/nordic_lodge.py's wing()), furnished. Added by the lodge's interior (scripts/nordic/interiors/lodge.gd)
## as `HomeWing`, in the lodge's frame. Calm and livable, in the lodge's grey-and-oak language: the warmth is in the
## lamps, the fire, the oak and the wool, never a coloured wash.
##
## The living room: a deep wool sofa facing the TV on the thick concrete media wall (the TV is a real browser screen,
## scripts/browser/screens.gd, hung at the shell's Marker_Screen_living; sitting on the sofa offers it), a low oak
## console under it, a linear fire set into the wall beside it, a leather lounge chair and an armchair turned to it, a
## coffee table on a wool rug; against the inner wall a record cabinet with a turntable and a drinks cabinet; a linen
## drum pendant, a floor lamp, olive trees and plants.
##
## The office: a writing desk facing the big wall screen on the courtyard wall (Marker_Screen_office; sitting at the
## desk offers it), a leather desk chair, an architect's lamp; built-in oak shelves along the media wall, books and a
## few calm objects on them; a low bench under the screen; by the corner of the glass, a reading chair looking out
## west, a floor lamp and a side table; a linear pendant over the desk; roller blinds over its glass, down with the
## light switch off.
##
## Nothing here stands for work: no screen but the two real ones, nothing lit for a reason the server didn't report.
const Kit = preload("res://scripts/nordic/interiors/interior_kit.gd")
const InteriorMesh = preload("res://scripts/nordic/interiors/interior_mesh.gd")
const Books = preload("res://scripts/nordic/interiors/books.gd")
const FIRE_SHADER := preload("res://shaders/nordic_fire.gdshader")
const Fire = preload("res://scripts/nordic/interiors/fire.gd")
const Props = preload("res://scripts/props.gd")
const NordicProps = preload("res://scripts/nordic/props.gd")
const Switches = preload("res://scripts/nordic/switches.gd")

## The wing's rooms in the lodge's frame (tools/blender/nordic_lodge.py: WING_*, MEDIA): the living room and the
## office, floor to ceiling.
const LIVING := AABB(Vector3(1.5, 0.0, 0.3), Vector3(8.64, 3.5, 4.7))
const OFFICE := AABB(Vector3(1.5, 0.0, 5.45), Vector3(8.64, 3.5, 4.15))
const CEILING := 3.5
## The TV and the office's screen (the shell's markers; these when it stands alone), where the seats face.
const TV := Vector3(4.7, 1.3, 5.0)
const WALL_SCREEN := Vector3(1.5, 1.45, 7.45)
## The desk's middle on the floor (the chair 0.85 m on, its sitter about 3.3 m from the screen).
const DESK := Vector3(3.95, 0.0, 7.45)
## The marble bust's plinth in the living room's corner by the glass (the scan's 0.5 m on a 1.0 m plinth), its yaw,
## and the scan's triangles (assets/external/polyhaven/models/marble_bust_01, 2k).
const BUST_AT := Vector3(9.7, 0.0, 4.7)
const PLINTH_HEIGHT := 1.0
const BUST_YAW := -1.9
const BUST_TRIANGLES := 17456
## The bronze horse's head (Poly Haven's horse_head, CC0, 0.42 m on its own stone base) at the console's end by the TV,
## turned to the room, and its triangles.
const HORSE_AT := Vector3(2.72, 0.36, 4.78)
const HORSE_YAW := -2.2
const HORSE_TRIANGLES := 12068
## Two Dürer engravings (the Met's CC0 photographs, assets/manifest.json "prints") framed over the sofa on the inner
## wall, Knight, Death and the Devil and Melencolia I: each frame's middle on the wall's face, the plate's height, the
## frame's outside (a wide paper mat inside a thin black frame).
const PRINTS := {"knight_death_devil": Vector3(4.24, 1.66, 0.3), "melencolia_i": Vector3(5.16, 1.66, 0.3)}
const PRINT_HEIGHT := 0.56
const FRAME := Vector2(0.72, 0.9)
## The celestial globe (tools/blender/props/antiquities.py's stand, the painted sky celestial.jpg on its sphere,
## tools/blender/props/celestial.py) by the reading chair; its axis 30 degrees from upright in the meridian's plane, as
## the stand's (a sky for about 60 degrees north).
const GLOBE_AT := Vector3(9.45, 0.0, 7.2)
const GLOBE_YAW := 2.3
const GLOBE_RADIUS := 0.228
const GLOBE_TEXTURE := "res://assets/nordic/props/textures/celestial.jpg"
## The seated eye at the desk (the desk chair's seat, 0.5 m up, and the head over it): what the desk holds stays below
## the line from here to the screen's lower edge (0.83 m up the wall, 3.3 m off) over the width of the screen, or
## outside the cone it makes, as the lamp does.
const SEATED_EYE := Vector3(4.8, 1.2, 7.45)
## The linear fire's slot (its bottom middle, the shell's Marker_LinearFire) and its light.
const FIRE := Vector3(7.45, 0.42, 5.15)
const FIRE_WIDTH := 1.4
const FIRE_ENERGY := 0.7
## The pendants: the living room's drum over the coffee table and the office's bar over the desk (Lamp_6, Lamp_7).
const LAMPS := [Vector3(4.8, 2.9, 2.7), Vector3(4.1, 2.9, 7.45)]
## Beyond this distance its furniture and books aren't drawn (the room's own light and glow still show through the
## glass from afar, and the bake's InteriorLight at each Lamp_ marker keeps the windows warm).
const DRAW_RANGE := 70.0
## The office's light switch (so the desk can be darker while you use the computer): on the media wall's
## office face on the jamb between its doorway and the south glass (the strip on the other side is hidden behind the
## shelves), at hand height. E there, from inside the office, turns off the bar over the desk, the desk lamp, the
## reading lamp, the building's own fill over the desk, the candle, the bulbs in the slot over the shelves and their
## glow, and on again; on to begin with. The wall screen and the fire aren't on it.
const SWITCH := Vector3(10.03, 1.1, 5.45)
## The office's roller blinds (so the room is properly dark with the switch off): one in each bay of
## its two glass walls, just inside the glass ([plane axis, the plane, from, to] along the other axis), dark linen in a
## black steel cassette under the ceiling. They come down with the lights off and go up with them on, over
## BLIND_SECONDS; down, the sky's light in through the office's glass falls to BLINDS_DAYLIGHT of itself, the room's
## ambient to BLINDS_AMBIENT and its reflections to BLINDS_REFLECTIONS. Up to begin with.
const BLINDS := [["x", 10.1, 5.5, 7.42], ["x", 10.1, 7.48, 9.44],
	["z", 9.5, 1.55, 3.67], ["z", 9.5, 3.73, 5.82], ["z", 9.5, 5.88, 7.97], ["z", 9.5, 8.03, 10.04]]
const BLIND_TOP := CEILING - 0.1
const BLIND_FOOT := 0.03
const BLIND_SECONDS := 2.5
const BLINDS_DAYLIGHT := 0.03
const BLINDS_AMBIENT := 0.08
const BLINDS_REFLECTIONS := 0.2
## Down, the picture's exposure lift inside the office by day (interiors/exposure_zone.gd) falls to this much of itself:
## a dark room, not one the eye brightens back up.
const BLINDS_EXPOSURE := 0.25
## The office's own render layer (the shelves stayed lit with the switch off without it). The living room's
## fire, lamps, floor bounce and window light, the lodge's and the glass's daylight are unshadowed and reached the
## shelves through the media wall. Every light but the office's own lights everything except this layer, and with the
## switch off the office's furniture, shelves, lamps and blinds are drawn on this layer only (on layer 1 too while lit).
const OFFICE_LAYER := 1 << 13
## The office's concrete walls, floor and ceiling darkened with the switch off: a black decal
## filling the room, on the shell's meshes only (OFFICE_SHELL; not its glass, nor the office's own meshes), mixed in to
## OFFICE_TINT with the blinds (their albedo to 1 - OFFICE_TINT of itself) and out again with them.
const OFFICE_SHELL := 1 << 15
const OFFICE_TINT := 0.6

var shell_root: Node3D
## The lights on the switch (the building's fill under the shell's Lamp_ marker over the desk is found when switched),
## the meshes whose glow goes with them, and whether they are on.
var office_lights: Array[Light3D] = []
var office_glow: Array[MeshInstance3D] = []
var office_lit := true
## The bulbs of the shell's slot over the office's shelves, taken out of the lodge's batten (shelf_bulbs()).
var shelf_glow: Array[MeshInstance3D] = []
## What the office draws of its own (on OFFICE_LAYER, and layer 1 while lit).
var office_visuals: Array[GeometryInstance3D] = []
## How far down the blinds are (0 up, 1 down), where they are going (down with the switch off, or on their own for a
## picture: set_switch()), their linen (one mesh, scaled down from the cassettes) and their bottom rails (moved with it);
## the sky's light in through the office's glass and its reflections, dimmed with them.
var blinds := 0.0
var blinds_down := false
var blind_cloth: MeshInstance3D
var blind_rails: MeshInstance3D
var office_windows: Array[Light3D] = []
var office_probe: ReflectionProbe
var office_tint: Decal
## The switch among the world's interactables while the player is in the office (setup()).
var switch_spot: Node3D
var switch_entry := {}
var world: Node3D
var fire_light: OmniLight3D
## The fire's glow up the concrete of the media wall over the slot (Fire.glow()).
var fire_glow: SpotLight3D
var clock := 0.0
var triangles := 0
var props_used := {}
var boxes := []

func _ready() -> void:
	shell_root = Kit.shell(get_parent())
	var m := InteriorMesh.new()
	# The office's lamps a mesh of their own, so their shades' glow goes off with the switch.
	var office_lamps := InteriorMesh.new()
	# The office's furniture a mesh of its own too, so it can leave the light from beyond its walls (OFFICE_LAYER).
	var room := InteriorMesh.new()
	living_room(m)
	office(room, office_lamps)
	triangles += m.triangles() + room.triangles() + office_lamps.triangles()
	props_used = m.props_used.duplicate()
	for used: Dictionary in [room.props_used, office_lamps.props_used]:
		for prop: String in used:
			props_used[prop] = int(props_used.get(prop, 0)) + int(used[prop])
	var furniture := m.commit(self, "Furniture")
	_draw_range(furniture)
	var office_furniture := room.commit(self, "OfficeFurniture")
	_draw_range(office_furniture)
	office_visuals.append(office_furniture)
	var lamps := office_lamps.commit(self, "OfficeLamps")
	_draw_range(lamps)
	office_glow.append(lamps)
	office_visuals.append(lamps)
	bust()
	horse()
	engravings()
	celestial_sphere()
	Kit.prop_lights(self, m)
	# Their lights numbered on from the room's (a repeated PropLight_<n> would be renamed by the tree).
	for index in office_lamps.lights.size():
		var spec: Array = Kit.PROP_LIGHTS.get(office_lamps.light_props[index], [0.4, 3.0, Kit.WARM])
		office_lights.append(Kit.lamp(self, "PropLight_%d" % (m.lights.size() + index + 1),
			(office_lamps.lights[index] as Transform3D).origin, spec[0], spec[1], false, spec[2]))
	var fixtures := InteriorMesh.new()
	pendants(fixtures)
	triangles += fixtures.triangles()
	_draw_range(fixtures.commit(self, "Lamps", false))
	shelf_bulbs()
	blinds_mesh()
	fire()
	daylight()
	var own: Array = [blind_cloth, blind_rails, get_node_or_null("BlindCassettes"), get_node_or_null("CelestialSphere")]
	own.append_array(office_glow)
	own.append_array(shelf_glow)
	for visual in own:
		if visual is GeometryInstance3D and not office_visuals.has(visual):
			office_visuals.append(visual)
	for visual in office_visuals:
		visual.layers = 1 | OFFICE_LAYER
	tint_mesh()
	Kit.colliders(self, boxes)
	switch_spot = Node3D.new()
	switch_spot.name = "LightSwitch"
	switch_spot.position = SWITCH + Vector3(0.0, 0.0, 0.02)
	add_child(switch_spot)
	switch_entry = {"node": switch_spot, "label": "the office's light switch", "prompt": _switch_prompt(),
		"action": func(): set_office_lights(not office_lit)}
	add_to_group(Switches.GROUP)

## The world's interactables and player: the switch is offered while the player is in the office.
func setup(given: Node3D) -> void:
	world = given

func _process(delta: float) -> void:
	clock += delta
	_offer_switch()
	_move_blinds(delta)
	# The fire's light and its glow up the wall breathe with its flames (Fire.flicker(), the shader's own breath).
	if fire_light:
		var breath := Fire.now()
		fire_light.light_energy = FIRE_ENERGY * breath
		fire_glow.light_energy = float(fire_glow.get_meta("energy")) * breath * breath

# ---- the office's light switch ----------------------------------------------------------------------------------------

## The switch among the world's interactables only while the player stands in the office (through the media wall it
## would otherwise answer E in the living room).
func _offer_switch() -> void:
	if world == null or world.get("interactables") == null or not is_inside_tree():
		return
	var player = world.get("player")
	var inside: bool = is_instance_valid(player) and player is Node3D \
		and OFFICE.grow(0.2).has_point(global_transform.affine_inverse() * (player as Node3D).global_position)
	var listed: bool = world.interactables.has(switch_entry)
	if inside and not listed:
		world.interactables.append(switch_entry)
	elif listed and not inside:
		world.interactables.erase(switch_entry)

func _switch_prompt() -> String:
	return "Turn off the office lights" if office_lit else "Turn on the office lights"

## The office's lamps on or off. Hidden rather than dimmed, so the world's light (scripts/nordic/light.gd, which sets
## their energy at dusk or by day) never lights them again behind the switch; their glow drawn without emission.
func set_office_lights(on: bool) -> void:
	office_lit = on
	blinds_down = not on
	var lights: Array[Light3D] = office_lights.duplicate()
	lights.append_array(_building_fill())
	for light in lights:
		if is_instance_valid(light):
			light.visible = on
	for mesh in office_glow + shelf_glow:
		for surface in mesh.mesh.get_surface_count():
			var lit := mesh.mesh.surface_get_material(surface) as BaseMaterial3D
			if lit == null or not lit.emission_enabled:
				continue
			var dark: BaseMaterial3D = null
			if not on:
				dark = lit.duplicate() as BaseMaterial3D
				dark.emission_enabled = false
			mesh.set_surface_override_material(surface, dark)
	_shut_out(not on)
	if not switch_entry.is_empty():
		switch_entry["prompt"] = _switch_prompt()

## With the switch off the office's own meshes leave layer 1, and every other light in the lodge (its rooms', the
## wing's living room's, the building's fill there, the glass's daylight) lights everything but OFFICE_LAYER: none of
## them reaches the shelves through the media wall any more. What still lights the office then: its window fills (down
## with the blinds), the sun, the wall screen. A light keeps the pairs it made with a mesh whose layers change, and one
## freed later with a pair its mask no longer allows logs an engine bug (scripts/nordic/budget.gd outdoors()), so each
## light whose mask lacks OFFICE_LAYER is hidden while the layers change and shown again after, pairing anew.
func _shut_out(dark: bool) -> void:
	var own: Array = office_lights.duplicate()
	own.append_array(_building_fill())
	own.append_array(office_windows)
	var holder := get_parent().get_parent() if get_parent() != null and get_parent().get_parent() != null else get_parent()
	var around: Node = holder.get_parent() if holder != null and holder.get_parent() != null else holder
	if around == null:
		return
	for node in holder.find_children("*", "Light3D", true, false):
		if not own.has(node) and not (node is DirectionalLight3D):
			(node as Light3D).light_cull_mask &= ~OFFICE_LAYER
	var hidden: Array[Light3D] = []
	for node in around.find_children("*", "Light3D", true, false):
		var light := node as Light3D
		if light.visible and not light.light_cull_mask & OFFICE_LAYER:
			light.visible = false
			hidden.append(light)
	for visual in office_visuals:
		if is_instance_valid(visual):
			visual.layers = OFFICE_LAYER if dark else 1 | OFFICE_LAYER
	for light in hidden:
		light.visible = true

## What switches here, for a picture in another state (scripts/nordic/switches.gd): the office's lights (the switch,
## which brings the blinds with them) and its blinds alone.
func switches() -> Array[Dictionary]:
	return [
		{"name": "office lights", "kind": "lights", "place": "lodge office", "values": ["on", "off"],
			"value": "on" if office_lit else "off"},
		{"name": "office blinds", "kind": "blinds", "place": "lodge office", "values": ["up", "down"],
			"value": "down" if blinds_down else "up"}]

## One of them there at once (no 2.5 s fall): the lights as the switch sets them, the blinds as asked.
func set_switch(name: String, value: String) -> void:
	if name == "office lights":
		set_office_lights(value == "on")
	elif name == "office blinds":
		blinds_down = value == "down"
	_move_blinds(BLIND_SECONDS)

## The blinds on their way to where the switch has them (down with the lights off), eased in and out, and the office's
## daylight and ambient with them.
func _move_blinds(delta: float) -> void:
	var target := 1.0 if blinds_down else 0.0
	if blinds == target or blind_cloth == null:
		return
	blinds = move_toward(blinds, target, delta / BLIND_SECONDS)
	var down := smoothstep(0.0, 1.0, blinds)
	var drop := (BLIND_TOP - BLIND_FOOT) * down
	blind_cloth.visible = drop > 0.005
	blind_cloth.scale = Vector3(1.0, maxf(drop, 0.001), 1.0)
	blind_rails.position.y = BLIND_TOP - drop
	for light in office_windows:
		_dim(light, lerpf(1.0, BLINDS_DAYLIGHT, down))
	if office_tint != null:
		office_tint.albedo_mix = OFFICE_TINT * down
		office_tint.visible = down > 0.0
	if office_probe != null:
		_dim(office_probe, lerpf(1.0, BLINDS_AMBIENT, down))
		office_probe.intensity = lerpf(1.0, BLINDS_REFLECTIONS, down)
		office_probe.set_meta("exposure_dim", lerpf(1.0, BLINDS_EXPOSURE, down))

## Dims a light's energy or a probe's ambient to `dim` of what the world's light gives it (its `dim`, which
## scripts/nordic/light.gd keeps when it sets the light again).
func _dim(node: Node, dim: float) -> void:
	var was := float(node.get_meta("dim", 1.0))
	node.set_meta("dim", dim)
	if node is Light3D:
		(node as Light3D).light_energy *= dim / was
	elif node is ReflectionProbe:
		(node as ReflectionProbe).ambient_color_energy *= dim / was

## The bulbs the shell's warm slot over the office's shelves became (Kit.dress_shell()'s battens: one mesh with every
## slot in the lodge) taken out into a mesh of their own beside it, so they go dark with the switch and the rest don't.
func shelf_bulbs() -> void:
	if shell_root == null:
		return
	for node in shell_root.find_children("Battens", "MeshInstance3D", true, false):
		var battens := node as MeshInstance3D
		if battens.mesh == null:
			continue
		var frame := Kit.relative(battens, self)
		var rest := ArrayMesh.new()
		var office_part := ArrayMesh.new()
		for surface in battens.mesh.get_surface_count():
			var arrays := battens.mesh.surface_get_arrays(surface)
			var points: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
			var raw: Variant = arrays[Mesh.ARRAY_INDEX]
			var index := PackedInt32Array(range(points.size()))
			if raw is PackedInt32Array and raw.size() > 0:
				index = raw
			var others := PackedInt32Array()
			var office_only := PackedInt32Array()
			for t in range(0, index.size() - 2, 3):
				var middle := frame * ((points[index[t]] + points[index[t + 1]] + points[index[t + 2]]) / 3.0)
				if OFFICE.has_point(middle):
					office_only.append_array([index[t], index[t + 1], index[t + 2]])
				else:
					others.append_array([index[t], index[t + 1], index[t + 2]])
			for k in 2:
				var part := office_only if k == 1 else others
				if part.is_empty():
					continue
				var copy := arrays.duplicate()
				copy[Mesh.ARRAY_INDEX] = part
				var into: ArrayMesh = office_part if k == 1 else rest
				into.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, copy)
				into.surface_set_material(into.get_surface_count() - 1, battens.mesh.surface_get_material(surface))
		if office_part.get_surface_count() == 0:
			continue
		battens.mesh = rest
		battens.visible = rest.get_surface_count() > 0
		var shelf := MeshInstance3D.new()
		shelf.name = "OfficeBattens"
		shelf.mesh = office_part
		shelf.transform = battens.transform
		shelf.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		shelf.gi_mode = GeometryInstance3D.GI_MODE_DISABLED
		battens.get_parent().add_child(shelf)
		shelf_glow.append(shelf)

## The blinds: the cassettes under the ceiling (still), the linen hanging from them (one mesh a metre tall, scaled to
## its drop) and the bottom rails (moved to its foot). The linen casts shadows (it shuts out the sun) and is drawn in
## world-space UVs, so its weave doesn't stretch as it unrolls.
func blinds_mesh() -> void:
	var cassettes := InteriorMesh.new()
	var cloth := InteriorMesh.new()
	var rails := InteriorMesh.new()
	for blind: Array in BLINDS:
		var along_x: bool = blind[0] == "z"
		var plane: float = blind[1]
		var span := func(a: float, b: float, y0: float, y1: float, inward: float, outward: float) -> Array:
			if along_x:
				return [Vector3(a, y0, plane - inward), Vector3(b, y1, plane + outward)]
			return [Vector3(plane - inward, y0, a), Vector3(plane + outward, y1, b)]
		var start: float = blind[2]
		var stop: float = blind[3]
		var box: Array = span.call(start - 0.02, stop + 0.02, BLIND_TOP, CEILING, 0.06, 0.03)
		cassettes.box("steel", box[0], box[1])
		box = span.call(start, stop, -1.0, 0.0, 0.003, 0.003)
		cloth.box("linen_dark", box[0], box[1])
		box = span.call(start, stop, -0.03, 0.0, 0.012, 0.012)
		rails.box("steel", box[0], box[1])
	triangles += cassettes.triangles() + cloth.triangles() + rails.triangles()
	_draw_range(cassettes.commit(self, "BlindCassettes", false))
	var linen := (Kit.material("linen_dark") as BaseMaterial3D).duplicate() as BaseMaterial3D
	linen.uv1_triplanar = true
	linen.uv1_world_triplanar = true
	blind_cloth = cloth.commit(self, "BlindCloth", true, {"linen_dark": linen})
	blind_cloth.position.y = BLIND_TOP
	blind_cloth.scale = Vector3(1.0, 0.001, 1.0)
	blind_cloth.visible = false
	blind_cloth.gi_mode = GeometryInstance3D.GI_MODE_DYNAMIC
	_draw_range(blind_cloth)
	blind_rails = rails.commit(self, "BlindRails", false)
	blind_rails.position.y = BLIND_TOP
	blind_rails.gi_mode = GeometryInstance3D.GI_MODE_DYNAMIC
	_draw_range(blind_rails)

## The dark tint over the office's concrete (OFFICE_TINT): the shell's meshes take it (its glass doesn't), one black
## decal fills the room a little past its faces (short of the walls' far sides), projected on every face alike.
func tint_mesh() -> void:
	if shell_root == null:
		return
	for node in shell_root.find_children("*", "GeometryInstance3D", true, false):
		if not office_visuals.has(node) and not String(node.name).contains("Glass"):
			(node as VisualInstance3D).layers |= OFFICE_SHELL
	var black := Image.create(4, 4, false, Image.FORMAT_RGBA8)
	black.fill(Color.BLACK)
	var room := OFFICE.grow(0.03)
	office_tint = Decal.new()
	office_tint.name = "OfficeTint"
	office_tint.texture_albedo = ImageTexture.create_from_image(black)
	office_tint.size = room.size
	office_tint.position = room.get_center()
	office_tint.cull_mask = OFFICE_SHELL
	office_tint.normal_fade = 0.0
	office_tint.upper_fade = 0.0
	office_tint.lower_fade = 0.0
	office_tint.albedo_mix = 0.0
	office_tint.visible = false
	add_child(office_tint)

## The building's own warm lights (buildings.gd's InteriorLight_*, beside the lodge's interior) that hang in the office.
func _building_fill() -> Array[Light3D]:
	var found: Array[Light3D] = []
	var holder := get_parent().get_parent() if get_parent() != null else null
	if holder == null:
		return found
	for child in holder.get_children():
		if child is OmniLight3D and String(child.name).begins_with("InteriorLight") \
				and OFFICE.grow(0.3).has_point(Kit.relative(child, self).origin):
			found.append(child)
	return found

func _draw_range(instance: MeshInstance3D) -> void:
	if instance == null:
		return
	instance.visibility_range_end = DRAW_RANGE
	instance.visibility_range_end_margin = 8.0
	instance.visibility_range_fade_mode = GeometryInstance3D.VISIBILITY_RANGE_FADE_SELF

## The marble bust, Poly Haven's scan (CC0), on the granite plinth in the living
## room's corner by the glass: turned to face the room.
func bust() -> void:
	var node := Props.place(self, "marble_bust_01", BUST_AT + Vector3(0.0, PLINTH_HEIGHT, 0.0), BUST_YAW, 1.0)
	node.name = "MarbleBust"
	triangles += BUST_TRIANGLES
	for child in node.find_children("*", "MeshInstance3D", true, false):
		_draw_range(child)

## The bronze horse's head on the console's end (a node of its own, with the scan's own materials).
func horse() -> void:
	var node := Props.place(self, "horse_head", HORSE_AT, HORSE_YAW, 1.0)
	node.name = "BronzeHorse"
	triangles += HORSE_TRIANGLES
	for child: MeshInstance3D in node.find_children("*", "MeshInstance3D", true, false):
		_draw_range(child)
		# An old, dark bronze rather than the scan's bright polish: no gold that shouts.
		for surface in child.mesh.get_surface_count():
			var own := child.mesh.surface_get_material(surface) as BaseMaterial3D
			if own != null:
				var aged := own.duplicate() as BaseMaterial3D
				aged.albedo_color = Color(0.5, 0.44, 0.38)
				child.set_surface_override_material(surface, aged)

## The engravings over the sofa: a thin black frame, a mat of warm paper, the plate (the photograph cropped to the
## plate's rectangle, assets/manifest.json's "plate"). Without the photographs (fetch_assets.py not run) the mats are
## blank.
func engravings() -> void:
	var manifest: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://assets/manifest.json"))
	var files: Dictionary = manifest.get("prints", {}).get("files", {})
	var m := InteriorMesh.new()
	for name: String in PRINTS:
		var at: Vector3 = PRINTS[name]
		var w := FRAME.x * 0.5
		var h := FRAME.y * 0.5
		var bar := 0.022
		var deep := 0.028
		var wall := at.z
		m.box("steel", Vector3(at.x - w, at.y + h - bar, wall), Vector3(at.x + w, at.y + h, wall + deep))
		m.box("steel", Vector3(at.x - w, at.y - h, wall), Vector3(at.x + w, at.y - h + bar, wall + deep))
		m.box("steel", Vector3(at.x - w, at.y - h + bar, wall), Vector3(at.x - w + bar, at.y + h - bar, wall + deep))
		m.box("steel", Vector3(at.x + w - bar, at.y - h + bar, wall), Vector3(at.x + w, at.y + h - bar, wall + deep))
		m.box("paper", Vector3(at.x - w + bar, at.y - h + bar, wall), Vector3(at.x + w - bar, at.y + h - bar, wall + deep - 0.008))
		var entry: Dictionary = files.get(name, {})
		var plate: Array = entry.get("plate", [0.0, 0.0, 1.0, 1.0])
		var quad := QuadMesh.new()
		quad.size = Vector2(PRINT_HEIGHT * _aspect(entry, plate), PRINT_HEIGHT)
		var sheet := MeshInstance3D.new()
		sheet.name = "Print_%s" % name
		sheet.mesh = quad
		sheet.position = Vector3(at.x, at.y + 0.015, wall + deep - 0.0075)
		sheet.material_override = _print_material(entry, plate)
		sheet.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(sheet)
		_draw_range(sheet)
		triangles += 2
	triangles += m.triangles()
	_draw_range(m.commit(self, "Engravings", false))

## The plate's width over its height (from the photograph's proportions, assets/manifest.json's "pixels").
func _aspect(entry: Dictionary, plate: Array) -> float:
	var size: Array = entry.get("pixels", [1, 1])
	return (float(plate[2]) - float(plate[0])) * float(size[0]) / maxf(1.0, (float(plate[3]) - float(plate[1])) * float(size[1]))

func _print_material(entry: Dictionary, plate: Array) -> StandardMaterial3D:
	var made := StandardMaterial3D.new()
	made.resource_name = "nordic_print"
	made.roughness = 0.85
	var path := "res://assets/external/prints/%s" % entry.get("file", "")
	if entry.has("file") and ResourceLoader.exists(path):
		made.albedo_texture = load(path)
		made.uv1_scale = Vector3(float(plate[2]) - float(plate[0]), float(plate[3]) - float(plate[1]), 1.0)
		made.uv1_offset = Vector3(float(plate[0]), float(plate[1]), 0.0)
		made.albedo_color = Color(0.92, 0.9, 0.86)   # the paper a shade under the mat's, so the plate sits in it
		made.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
	else:
		made.albedo_color = Color("d9d2c2")
	return made

## The celestial globe's sphere on its stand (at the stand's Marker_Globe), the painted sky on it, its axis tilted in
## the meridian ring's plane as the stand's is, turned a little about it.
func celestial_sphere() -> void:
	var centre: Variant = NordicProps.marker("celestial_globe", "Marker_Globe")
	var local: Vector3 = (centre as Transform3D).origin if centre is Transform3D else Vector3(0, 0.8, 0)
	var sphere := SphereMesh.new()
	sphere.radius = GLOBE_RADIUS
	sphere.height = GLOBE_RADIUS * 2.0
	sphere.radial_segments = 48
	sphere.rings = 24
	var made := StandardMaterial3D.new()
	made.resource_name = "nordic_celestial"
	made.roughness = 0.38
	if ResourceLoader.exists(GLOBE_TEXTURE):
		made.albedo_texture = load(GLOBE_TEXTURE)
		made.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
	else:
		made.albedo_color = Color("1a1f33")
	var globe := MeshInstance3D.new()
	globe.name = "CelestialSphere"
	globe.mesh = sphere
	globe.material_override = made
	var stand := Transform3D(Basis(Vector3.UP, GLOBE_YAW), GLOBE_AT)
	globe.transform = stand * Transform3D(Basis(Vector3(0, 0, 1), deg_to_rad(30.0)) * Basis(Vector3.UP, 1.1), local)
	add_child(globe)
	_draw_range(globe)
	triangles += 48 * 24 * 2

## The plinth: a dark socle, a granite shaft, a cap, and its collider (the bust stands on its top).
func plinth(m: RefCounted, at: Vector3) -> void:
	var half := 0.17
	m.box("soot", Vector3(at.x - half + 0.02, 0.0, at.z - half + 0.02), Vector3(at.x + half - 0.02, 0.03, at.z + half - 0.02))
	m.box("granite", Vector3(at.x - half, 0.03, at.z - half), Vector3(at.x + half, PLINTH_HEIGHT - 0.03, at.z + half))
	m.box("granite", Vector3(at.x - half - 0.015, PLINTH_HEIGHT - 0.03, at.z - half - 0.015), Vector3(at.x + half + 0.015, PLINTH_HEIGHT, at.z + half + 0.015))
	boxes.append([Vector3(at.x, PLINTH_HEIGHT * 0.5, at.z), Vector3(half * 2.0, PLINTH_HEIGHT, half * 2.0), 0.0])

func put(m: RefCounted, prop: String, at: Vector3, yaw := 0.0, solid := true) -> void:
	Kit.place_prop(m, boxes, prop, at, yaw, solid)

func facing(m: RefCounted, prop: String, at: Vector3, towards: Vector3, solid := true) -> void:
	Kit.place_prop(m, boxes, prop, at, Kit.yaw_towards(at, towards), solid)

# ---- the living room ------------------------------------------------------------------------------------------------

## The sofa square to the TV about 3.1 m off (an 85-inch picture fills a comfortable part of the view from there), the
## chairs turned to it from either side, a low console under it; records and drinks against the inner wall.
func living_room(m: RefCounted) -> void:
	put(m, "rug", Vector3(4.7, 0.0, 3.15), 0.0, false)
	put(m, "sofa", Vector3(4.7, 0.0, 1.95), PI)
	put(m, "coffee_table", Vector3(4.7, 0.0, 3.2))
	var stacks := RandomNumberGenerator.new()
	stacks.seed = 1010
	Books.begin_case()
	Books.stack(m, Transform3D(Basis(Vector3.UP, 0.3), Vector3(4.35, 0.36, 3.23)), 3, stacks)
	put(m, "bowl", Vector3(5.15, 0.36, 3.13), 0.0, false)
	facing(m, "lounge_chair", Vector3(2.5, 0.0, 3.0), Vector3(4.1, 0.0, 4.85))
	facing(m, "armchair", Vector3(7.05, 0.0, 3.05), Vector3(5.3, 0.0, 4.75))
	put(m, "side_table", Vector3(6.35, 0.0, 1.8))
	put(m, "table_lamp", Vector3(6.35, 0.49, 1.8), 0.0, false)
	put(m, "floor_lamp", Vector3(1.9, 0.0, 3.75))
	# Against the inner wall: the records (a turntable on top) and the drinks.
	put(m, "record_cabinet", Vector3(2.5, 0.0, 0.54), PI)
	put(m, "bar_cabinet", Vector3(7.3, 0.0, 0.55), PI)
	# A low oak console under the TV: a run of books, and at its end by the TV the bronze horse's head (horse(), a node
	# of its own).
	m.box("oak", Vector3(2.3, 0.12, 4.56), Vector3(6.1, 0.36, 5.0))
	m.box("steel", Vector3(2.4, 0.0, 4.62), Vector3(6.0, 0.12, 4.94))
	m.box("soot", Vector3(4.198, 0.14, 4.554), Vector3(4.202, 0.34, 4.56))
	boxes.append([Vector3(4.2, 0.18, 4.78), Vector3(3.8, 0.36, 0.44), 0.0])
	var rng := RandomNumberGenerator.new()
	rng.seed = 31
	Books.begin_case()
	Books.row(m, Transform3D(Basis.IDENTITY, Vector3(5.35, 0.36, 4.62)), 0.6, 0.28, 0.24, rng, 1.0, true)
	# The antiquities (DECISIONS 103's "a few calm objects", grown on 2026-10-08, refined 2026-10-10): the Poly Haven
	# marble bust on a granite plinth in the corner by the glass (bust()), the bronze horse on the console, two
	# black-gloss amphorae on the floor between the cabinets under the two Dürer engravings (engravings()), a book lying
	# open on the coffee table.
	plinth(m, BUST_AT)
	put(m, "amphora", Vector3(4.5, 0.0, 0.58), 0.3)
	put(m, "amphora_small", Vector3(5.02, 0.0, 0.62), 1.2)
	Books.open(m, Transform3D(Basis(Vector3.UP, -0.25), Vector3(4.95, 0.36, 3.42)), Vector3.ZERO, 0.13, 0.2, 0.014, 9, Color(0.98, 0.97, 0.95))
	put(m, "plant_tree", Vector3(1.95, 0.0, 4.45), 1.1)
	put(m, "plant_floor", Vector3(9.65, 0.0, 2.65), 2.4)
	# The drinks cabinet: a stoneware jug and a few books (no dry branches).
	m.cylinder("ceramic", Vector3(7.7, 0.92, 0.55), 0.07, 0.22, 14, Transform3D.IDENTITY, true, false, 0.045)
	Books.stack(m, Transform3D(Basis(Vector3.UP, 0.6), Vector3(7.0, 0.92, 0.52)), 2, stacks, 0.22, 0.16)

# ---- the office ------------------------------------------------------------------------------------------------------

## The desk square to the wall screen about 3 m off, the chair at it; shelves along the media wall; a low bench under
## the screen; a reading chair by the corner of the glass; the light switch by the door. Its lamps go in `lamps`.
func office(m: RefCounted, lamps: RefCounted) -> void:
	# The desk: its sitter's side (-Z in its frame) toward the room, so whoever sits faces the screen (-X).
	# Its back edge 2 m from the screen, so the screen's own E spot (1.6 m before the glass) stays clear of it.
	var d := DESK
	put(m, "desk", d, -PI / 2)
	put(m, "desk_chair", d + Vector3(0.85, 0.0, 0.0), PI / 2)
	# Nothing on the desk rises into the line from the seated eye to the screen (2026-10-08; SEATED_EYE): the lamp
	# stands at the desk's end, turned to lean along it, its arm and shade outside that cone, a low stack of books at
	# the other end; no plant, no figure.
	put(lamps, "desk_lamp", d + Vector3(-0.28, 0.744, 0.84), -PI / 2 - 1.1, false)
	var desk_books := RandomNumberGenerator.new()
	desk_books.seed = 74
	Books.stack(m, Transform3D(Basis(Vector3.UP, 1.3), d + Vector3(-0.2, 0.744, -0.72)), 3, desk_books)
	# What lies on the desk, seen from the chair (tools/blender/props/antiquities.py's desk_set): the leather mat, a
	# notebook, a fountain pen, the inkwell, a mug, a letter opener, all under 0.1 m.
	put(m, "desk_set", d + Vector3(0.0, 0.74, 0.0), -PI / 2, false)
	put(m, "rug", d + Vector3(0.0, 0.0, 0.0), PI / 2, false)
	# A low oak bench under the screen, books and a bowl on it.
	m.box("oak", Vector3(1.5, 0.3, 6.25), Vector3(1.9, 0.36, 8.65))
	for z in [6.3, 8.55]:
		m.box("steel", Vector3(1.55, 0.0, z - 0.03), Vector3(1.85, 0.3, z + 0.03))
	boxes.append([Vector3(1.7, 0.18, 7.45), Vector3(0.4, 0.36, 2.4), 0.0])
	var rng := RandomNumberGenerator.new()
	rng.seed = 47
	# The run ends 0.1 m inside the bench's end (it ran 0.35 m past it into the air before 2026-10-10).
	Books.begin_case()
	Books.row(m, Transform3D(Basis(Vector3.UP, -PI / 2), Vector3(1.55, 0.36, 8.05)), 0.5, 0.3, 0.26, rng, 1.0, true)
	put(m, "bowl", Vector3(1.72, 0.36, 6.6), 0.0, false)
	# The armillary sphere by the west glass.
	put(m, "armillary", Vector3(6.4, 0.0, 9.0), 0.0)
	shelves(m)
	# The reading chair by the corner of the glass, looking out west; a lamp and a table by it; an olive tree in the
	# corner between the courtyard wall and the west glass.
	facing(m, "armchair", Vector3(8.75, 0.0, 8.7), Vector3(7.2, 0.0, 11.5))
	put(m, "side_table", Vector3(9.55, 0.0, 8.1))
	Books.open(m, Transform3D(Basis(Vector3.UP, 0.4), Vector3(9.48, 0.49, 8.16)), Vector3.ZERO, 0.11, 0.17, 0.012, 3, Color(0.97, 0.96, 0.94))
	# A candle by the book (lit, on the switch with the lamps; its small light the prop's own), the reading lamp behind
	# the chair, and the celestial globe on its stand nearer the shelves (celestial_sphere() puts the sky on it).
	put(lamps, "candles", Vector3(9.68, 0.49, 7.96), 0.6, false)
	put(lamps, "floor_lamp", Vector3(9.65, 0.0, 9.2))
	put(m, "celestial_globe", GLOBE_AT, GLOBE_YAW)
	put(m, "plant_tree", Vector3(2.1, 0.0, 9.08), 0.4)
	# The light switch: a brass plate on the concrete with a dark rocker (E there, set_office_lights()).
	m.box("brass", SWITCH + Vector3(-0.04, -0.06, 0.0), SWITCH + Vector3(0.04, 0.06, 0.008))
	m.box("soot", SWITCH + Vector3(-0.014, -0.025, 0.008), SWITCH + Vector3(0.014, 0.025, 0.018))

## Built-in oak shelves along the media wall from the courtyard wall to the door: uprights every 1.2 m, six shelves up
## to 2.6 m, books on most, a few objects on others, a plinth with drawers under them.
func shelves(m: RefCounted) -> void:
	var x0 := 1.5
	var x1 := 8.4
	var z0 := 5.45
	var z1 := 5.83
	var top := 2.62
	m.box("oak", Vector3(x0, 0.0, z0), Vector3(x1, 0.42, z1))
	m.box("soot", Vector3(x0 + 0.02, 0.0, z1), Vector3(x1 - 0.02, 0.06, z1 + 0.002))
	var bays := 6
	var bay := (x1 - x0) / bays
	for k in bays:
		var x := x0 + bay * (k + 0.5)
		m.box("soot", Vector3(x - 0.002, 0.08, z1), Vector3(x + 0.002, 0.4, z1 + 0.002))
		m.box("brass", Vector3(x - 0.08, 0.36, z1), Vector3(x + 0.08, 0.37, z1 + 0.012))
	for k in bays + 1:
		var x := clampf(x0 + bay * k, x0 + 0.015, x1 - 0.015)
		m.box("oak", Vector3(x - 0.015, 0.42, z0), Vector3(x + 0.015, top, z1))
	var levels := [0.42, 0.86, 1.3, 1.74, 2.18]
	for y: float in levels + [top - 0.03]:
		m.box("oak", Vector3(x0, y, z0), Vector3(x1, y + 0.03, z1 - 0.01))
	boxes.append([Vector3((x0 + x1) * 0.5, top * 0.5, (z0 + z1) * 0.5), Vector3(x1 - x0, top, z1 - z0), 0.0])
	var rng := RandomNumberGenerator.new()
	rng.seed = 23
	var turn := Basis(Vector3.UP, PI)   # spines facing +Z, into the office
	# Each bay is a bookcase of its own (no work shown twice in it, Books.begin_case()), with one shelf given to a few
	# calm objects and part of a run of books, at a different height in each bay so they step across the wall.
	var object_shelf := [3, 1, 4, 0, 2, 3]
	for k in bays:
		Books.begin_case()
		for j in levels.size():
			var left := x0 + bay * k + 0.015
			var right := left + bay - 0.03
			var floor_y: float = levels[j] + 0.03
			var clear: float = (levels[j + 1] if j + 1 < levels.size() else top - 0.03) - floor_y
			if j == object_shelf[k]:
				objects(m, k, left, floor_y, clear, z1, rng)
				Books.row(m, Transform3D(turn, Vector3(right, floor_y, z1 - 0.005)), 0.5, clear, 0.3, rng, 0.95, true)
				continue
			Books.row(m, Transform3D(turn, Vector3(right, floor_y, z1 - 0.005)), right - left, clear, 0.3, rng, 0.88, true)

## A bay's object shelf, its left part (the books take the right 0.5 m): a stoneware or granite vase, a bowl, a stack
## of books lying flat, the one trailing plant; never two bays alike.
func objects(m: RefCounted, k: int, left: float, floor_y: float, clear: float, front: float, rng: RandomNumberGenerator) -> void:
	var z := front - 0.18
	var vase := func(material: String, x: float, tall: float, radius: float) -> void:
		m.cylinder(material, Vector3(x, floor_y, z), radius, minf(clear - 0.06, tall), 18, Transform3D.IDENTITY, true, false, radius * 0.92)
	match k:
		0:
			put(m, "plant_pot", Vector3(left + 0.3, floor_y + 0.13, z), 0.4, false)
		1:
			vase.call("granite", left + 0.16, 0.3, 0.055)
			put(m, "bowl", Vector3(left + 0.45, floor_y, z), 0.0, false)
		2:
			Books.stack(m, Transform3D(Basis(Vector3.UP, PI + 0.1), Vector3(left + 0.22, floor_y, z)), 5, rng, 0.26, 0.19)
			vase.call("ceramic", left + 0.5, 0.2, 0.06)
		3:
			put(m, "bowl", Vector3(left + 0.28, floor_y, z), 0.0, false)
		4:
			Books.stack(m, Transform3D(Basis(Vector3.UP, PI - 0.15), Vector3(left + 0.2, floor_y, z)), 3, rng)
			vase.call("ceramic", left + 0.48, 0.3, 0.05)
		_:
			vase.call("granite", left + 0.25, 0.2, 0.07)

# ---- the light --------------------------------------------------------------------------------------------------------

## A linen drum over the coffee table (Lamp_6) and a long black bar over the desk (Lamp_7), each with its warm light
## down (the drum's light shadowed, grounding the sofa and the table; the bar's not: a shadowed light costs a shadow
## map); their shades cast no shadows (a shade would print a hard disc on the ceiling).
func pendants(m: RefCounted) -> void:
	var points := Kit.lamp_points(self, shell_root, [])
	var drum: Vector3 = points[5] if points.size() > 6 else LAMPS[0]
	var bar: Vector3 = points[6] if points.size() > 6 else LAMPS[1]
	m.box("steel", Vector3(drum.x - 0.004, drum.y + 0.22, drum.z - 0.004), Vector3(drum.x + 0.004, CEILING, drum.z + 0.004))
	# The drum: linen round its side, closed over the top, a glowing diffuser across its foot.
	m.cylinder("linen", drum - Vector3(0, 0.05, 0), 0.34, 0.28, 32, Transform3D.IDENTITY, true, false)
	m.ring("light_soft", drum - Vector3(0, 0.045, 0), 0.335, 0.0, 32, Transform3D.IDENTITY, Vector3.DOWN)
	Kit.pendant(self, "RoomLight_6", drum - Vector3(0, 0.08, 0), 2.2, 6.0, true)
	for dz in [-0.6, 0.6]:
		m.box("steel", Vector3(bar.x - 0.003, bar.y + 0.04, bar.z + dz - 0.003), Vector3(bar.x + 0.003, CEILING, bar.z + dz + 0.003))
	m.box("steel", Vector3(bar.x - 0.045, bar.y - 0.02, bar.z - 0.75), Vector3(bar.x + 0.045, bar.y + 0.04, bar.z + 0.75))
	# The bar's diffuser a mesh of its own: it goes dark with the office's switch.
	var diffuser := InteriorMesh.new()
	diffuser.box("light_soft", Vector3(bar.x - 0.035, bar.y - 0.022, bar.z - 0.72), Vector3(bar.x + 0.035, bar.y - 0.02, bar.z + 0.72))
	triangles += diffuser.triangles()
	var glow := diffuser.commit(self, "OfficePendantGlow", false)
	_draw_range(glow)
	office_glow.append(glow)
	var desk_light := Kit.pendant(self, "RoomLight_7", bar - Vector3(0, 0.05, 0), 1.8, 5.0, false, Kit.WARM, 70.0)
	desk_light.spot_angle_attenuation = 0.9
	office_lights.append(desk_light)

## The sky's light in through the glass (cool, from just inside each glass wall), the building's lights at the wing's
## Lamp_ markers as its fill (the lodge's daylight() sets them all), a reflection probe for each room (box-projected,
## with its bounce: Kit.reflections()).
func daylight() -> void:
	for z in [1.6, 3.9]:
		Kit.window_fill(self, "WindowFill_south_%d" % int(z * 10), Vector3(10.0, 3.0, z), Vector3(5.0, 0.0, z), 0.9, 10.0, 70.0)
	Kit.window_fill(self, "WindowFill_court", Vector3(1.6, 3.0, 2.6), Vector3(7.0, 0.0, 2.6), 0.45, 9.0, 65.0)
	office_windows.append(Kit.window_fill(self, "WindowFill_office_south", Vector3(10.0, 3.0, 7.5), Vector3(5.0, 0.0, 7.5), 0.8, 10.0, 70.0))
	office_windows.append(Kit.window_fill(self, "WindowFill_office_west", Vector3(5.8, 3.0, 9.45), Vector3(5.8, 0.0, 6.0), 0.8, 9.0, 70.0))
	var living := Kit.reflections(self, LIVING, Vector3(4.7, 1.3, 2.4))
	living.name = "LivingReflections"
	office_probe = Kit.reflections(self, OFFICE, Vector3(5.8, 1.3, 7.6))
	office_probe.name = "OfficeReflections"
	# The lamps' light bounced up off the office's floor (Kit.bounce()) goes with them.
	for child in get_children():
		if child is SpotLight3D and (child as SpotLight3D).light_color == Kit.BOUNCE and OFFICE.has_point((child as SpotLight3D).position):
			office_lights.append(child)

## The linear fire in the media wall: a bed of embers along the slot, low flames over it, a warm light that breathes.
func fire() -> void:
	var at := Kit.marker(self, shell_root, "Marker_LinearFire", Transform3D(Basis.IDENTITY, FIRE)).origin
	var m := InteriorMesh.new()
	m.box("granite", at + Vector3(-FIRE_WIDTH * 0.5 + 0.02, 0.0, -0.13), at + Vector3(FIRE_WIDTH * 0.5 - 0.02, 0.04, 0.12))
	m.box("ember", at + Vector3(-FIRE_WIDTH * 0.5 + 0.06, 0.04, -0.05), at + Vector3(FIRE_WIDTH * 0.5 - 0.06, 0.055, 0.05))
	m.commit(self, "FireBed", true, {"ember": Kit.emissive(Color(1.0, 0.38, 0.1), 1.8, Color(0.1, 0.03, 0.01))})
	# A gas fire's flames: one curtain along the burner (the fire shader's curtain: a ragged top rising and falling along
	# it, tongues that part and merge), and a lower one just behind it on its own beat, so the slot has depth and never
	# reads as a row of teeth.
	var flames := InteriorMesh.new()
	var length := FIRE_WIDTH - 0.1
	var tall := 0.34
	for row in 2:
		var h := tall * (1.0 if row == 0 else 0.8)
		flames.face("flame%d" % row, Vector3(-length * 0.5, 0, 0), Vector3(length, 0, 0), Vector3(0, h, 0), Transform3D(Basis.IDENTITY, at + Vector3(0.0, 0.05, -0.03 + 0.055 * row)), Color.WHITE, true)
	var materials := {}
	for row in 2:
		var flame := ShaderMaterial.new()
		flame.shader = FIRE_SHADER
		flame.set_shader_parameter("curtain", 1.0)
		flame.set_shader_parameter("span", length)
		flame.set_shader_parameter("height", tall * (1.0 if row == 0 else 0.8))
		flame.set_shader_parameter("seed", 3.1 + float(row) * 1.71)
		flame.set_shader_parameter("strength", 0.85 if row == 0 else 0.55)
		materials["flame%d" % row] = flame
	flames.commit(self, "Flames", false, materials)
	fire_light = Kit.lamp(self, "FireLight", at + Vector3(0, 0.22, -0.4), FIRE_ENERGY, 4.5, false, Color(1.0, 0.6, 0.32))
	fire_glow = Fire.glow(self, at, 1.2, 1.9, 0.3)
