extends SceneTree
## The home office's light switch (scripts/nordic/interiors/home_wing.gd, the owner's request of 2026-10-16): the lodge
## on its shell as the world places it, its private wing furnished;
##   - the office's lights are on to begin with: the bar over the desk, the desk lamp, the reading lamp, the building's
##     own fill over the desk, and their shades' and diffuser's glow; the switch offers to turn them off;
##   - its action turns them all off (their glow drawn without emission) and leaves the living room's lamps and the fire
##     as they were; the world's light set again doesn't light them;
##   - its action again turns them all back on, their glow as built.
## And, so the office is properly dark: the candle by the reading chair and the bulbs in the slot over the shelves
## go with the switch (the rest of the lodge's bulbs don't); the office's blinds, up to begin with, come down smoothly
## with the lights off (half way at half the time, all the way after it), dimming the daylight through the office's
## glass and its reflections, the world's light set again keeping it dim; they go up again with the lights on.
##   godot --headless --path . --script tests/home_lights_test.gd
const Preview = preload("res://scripts/nordic/interiors/preview.gd")
const NordicLight = preload("res://scripts/nordic/light.gd")
const Wait = preload("res://tests/wait.gd")

var finished := false

func _initialize() -> void:
	OS.set_environment("AGORA_PORT", "1")
	run.call_deferred()
	watchdog.call_deferred()

func watchdog() -> void:
	await create_timer(120.0).timeout
	if not finished:
		push_error("Home lights test timed out.")
		quit(1)

func run() -> void:
	var stage_root := Node3D.new()
	root.add_child(stage_root)
	var stage := Preview.stage(stage_root, "lodge", {"light": false})
	await process_frame
	var holder: Node3D = stage["holder"]
	var wing: Node3D = stage["interior"].get("wing")
	assert(wing != null, "The lodge's private wing is furnished.")
	var office: Array[Light3D] = wing.office_lights.duplicate()
	office.append_array(wing._building_fill())
	assert(office.size() >= 4, "The bar, the desk lamp, the reading lamp and the building's fill are on the switch: %d." % office.size())
	assert(wing._building_fill().size() >= 1, "The building's own fill over the desk is on it.")
	var glow: Array[MeshInstance3D] = wing.office_glow
	assert(glow.size() == 2 and glow.all(func(mesh): return glowing(mesh) > 0), "The office's shades and the bar's diffuser glow.")
	# The candle and the bulbs over the shelves are on it; the lodge's other bulbs aren't.
	assert(wing.office_lights.any(func(l): return Vector2(l.position.x, l.position.z).distance_to(Vector2(9.68, 7.96)) < 0.3),
		"The candle by the reading chair is on the switch.")
	var bulbs: Array[MeshInstance3D] = wing.shelf_glow
	assert(bulbs.size() >= 1 and bulbs.all(func(mesh): return glowing(mesh) > 0), "The bulbs over the shelves are on it, lit: %d." % bulbs.size())
	var other_bulbs: Array = holder.find_children("Battens", "MeshInstance3D", true, false).filter(func(mesh): return mesh.visible)
	assert(other_bulbs.any(func(mesh): return glowing(mesh) > 0), "The rest of the lodge's bulbs are lit and not on it.")
	# The blinds up to begin with; the daylight through the office's glass as the world's light gives it.
	assert(wing.blinds == 0.0 and not wing.blind_cloth.visible, "The blinds are up to begin with.")
	var windows: Array[Light3D] = wing.office_windows
	assert(windows.size() == 2, "The office's two glass walls let the sky's light in.")
	var daylight: Array = windows.map(func(l): return l.light_energy)
	var probe: ReflectionProbe = wing.office_probe
	var ambient := probe.ambient_color_energy
	# What isn't on it: the living room's lamps, the fire, the daylight.
	var others: Array[Light3D] = []
	for node in wing.find_children("*", "Light3D", false, false):
		if not office.has(node):
			others.append(node)
	assert(others.any(func(l): return l.name == "RoomLight_6") and others.any(func(l): return l.name == "FireLight"),
		"The living room's drum and the fire are not on the office's switch.")
	assert(others.size() >= 8, "The rest of the wing's lights: %d." % others.size())
	# On to begin with.
	assert(wing.office_lit and office.all(func(l): return l.visible), "The office's lights are on to begin with.")
	var entry: Dictionary = wing.switch_entry
	assert(entry["node"] == wing.get_node("LightSwitch") and entry["prompt"] == "Turn off the office lights", "The switch offers to turn them off.")
	# Off.
	entry["action"].call()
	assert(not wing.office_lit and office.all(func(l): return not l.visible), "The switch turns the office's lights off.")
	assert(glow.all(func(mesh): return glowing(mesh) == 0), "Their glow goes off with them.")
	assert(others.all(func(l): return l.visible), "Everything else stays as it was.")
	assert(entry["prompt"] == "Turn on the office lights", "The switch offers to turn them on.")
	assert(bulbs.all(func(mesh): return glowing(mesh) == 0), "The bulbs over the shelves go dark.")
	assert(other_bulbs.any(func(mesh): return glowing(mesh) > 0), "The lodge's other bulbs stay lit.")
	# Nothing from beyond its walls lights the office then: its own meshes leave layer 1 for its own layer, which the
	# living room's fire, lamps and bounce don't light (they reached the shelves through the media wall).
	var own_layer: int = wing.OFFICE_LAYER
	var visuals: Array = wing.office_visuals
	assert(visuals.size() >= 6 and visuals.has(wing.get_node("OfficeFurniture")) and visuals.has(bulbs[0]),
		"The office's furniture, shelves, lamps, bulbs and blinds are on its own layer: %d meshes." % visuals.size())
	assert(visuals.all(func(v): return v.layers == own_layer), "With the switch off they are drawn on the office's layer only.")
	assert(others.filter(func(l): return not windows.has(l)).all(func(l): return not (l.light_cull_mask & own_layer)),
		"No light of the living room lights the office's layer.")
	assert(windows.all(func(l): return l.light_cull_mask & own_layer), "The office's own window light still does.")
	var drop: float = wing.BLIND_TOP - wing.BLIND_FOOT
	wing._move_blinds(wing.BLIND_SECONDS * 0.5)
	assert(wing.blinds > 0.3 and wing.blinds < 0.7 and wing.blind_cloth.visible
		and wing.blind_cloth.scale.y > 0.2 * drop and wing.blind_cloth.scale.y < 0.8 * drop, "Half the time on, the blinds are part way down: %.2f." % wing.blinds)
	wing._move_blinds(wing.BLIND_SECONDS)
	assert(wing.blinds == 1.0 and is_equal_approx(wing.blind_cloth.scale.y, drop)
		and is_equal_approx(wing.blind_rails.position.y, wing.BLIND_FOOT), "After it, they are all the way down.")
	for k in windows.size():
		assert(is_equal_approx(windows[k].light_energy, float(daylight[k]) * wing.BLINDS_DAYLIGHT),
			"The daylight through the glass falls with them: %.3f of %.3f." % [windows[k].light_energy, daylight[k]])
	assert(is_equal_approx(probe.ambient_color_energy, ambient * wing.BLINDS_AMBIENT) and is_equal_approx(probe.intensity, wing.BLINDS_REFLECTIONS),
		"The room's ambient and reflections fall with them.")
	assert(is_equal_approx(float(probe.get_meta("exposure_dim", 1.0)), wing.BLINDS_EXPOSURE), "Nor does the eye brighten the dark room back up.")
	# The office's concrete darkened with them, on the shell only.
	var tint: Decal = wing.office_tint
	assert(tint.visible and is_equal_approx(tint.albedo_mix, wing.OFFICE_TINT), "The office's concrete is tinted dark: %.2f." % tint.albedo_mix)
	assert(visuals.all(func(v): return not (v.layers & tint.cull_mask)), "The tint lies on the shell, not the office's furniture.")
	NordicLight.light_rooms(holder, "dusk")
	assert(office.all(func(l): return not l.visible), "The world's light set again doesn't light them behind the switch.")
	var dusk_sky := float(NordicLight.light_values("dusk").get("rooms", {}).get("sky", 1.0))
	assert(windows.all(func(l): return is_equal_approx(l.light_energy, float(l.get_meta("authored_energy")) * dusk_sky * wing.BLINDS_DAYLIGHT)),
		"Nor does it let the daylight back in past the blinds.")
	# On again.
	entry["action"].call()
	assert(wing.office_lit and office.all(func(l): return l.visible), "The switch turns them back on.")
	assert(glow.all(func(mesh): return glowing(mesh) > 0), "Their glow comes back.")
	assert(entry["prompt"] == "Turn off the office lights", "And offers to turn them off again.")
	assert(bulbs.all(func(mesh): return glowing(mesh) > 0), "The bulbs over the shelves light again.")
	assert(visuals.all(func(v): return v.layers == 1 | own_layer), "The office's meshes are back on layer 1, lit as before.")
	wing._move_blinds(wing.BLIND_SECONDS)
	assert(wing.blinds == 0.0 and not wing.blind_cloth.visible and is_equal_approx(wing.blind_rails.position.y, wing.BLIND_TOP),
		"The blinds go up again.")
	assert(not wing.office_tint.visible and wing.office_tint.albedo_mix == 0.0, "The concrete's tint goes with them.")
	assert(windows.all(func(l): return is_equal_approx(l.light_energy, float(l.get_meta("authored_energy")) * dusk_sky)) and is_equal_approx(probe.intensity, 1.0),
		"The daylight and the reflections come back in full.")
	var blinds_daylight: float = wing.BLINDS_DAYLIGHT
	stage_root.queue_free()
	await process_frame
	finished = true
	Wait.done(self, "PASS: the home office's lights are on to begin with, the switch turns the bar, the lamps, the candle, the building's fill, the bulbs over the shelves and their glow off and on again and brings the blinds down and up with them (the daylight through the glass to %d%%), the living room and the fire untouched, the world's light never relighting them" % int(round(blinds_daylight * 100.0)))

## How many of a mesh's surfaces glow as drawn (its override material, else its own).
func glowing(mesh: MeshInstance3D) -> int:
	var count := 0
	for surface in mesh.mesh.get_surface_count():
		var material := mesh.get_surface_override_material(surface)
		if material == null:
			material = mesh.mesh.surface_get_material(surface)
		if material is BaseMaterial3D and (material as BaseMaterial3D).emission_enabled:
			count += 1
	return count
