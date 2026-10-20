extends Node3D
## Dust in the window light (docs/research/case_studies_life.md, action 16): in the lodge's main room and Builder's
## hall, a few hundred specks drifting very slowly in the band of air inside the glass, lit by whatever light reaches
## them, so they show where the light from the windows and the lamps falls and the room reads as still and lived in.
## Ultra only (they are a few pixels each), and only near the room (past DRAW_RANGE they are under a pixel and would
## only shimmer). Nature: they stand for nothing.

## Which rooms (the interiors' reflection probes are the rooms' boxes: interior_kit.gd reflections()), by building, and
## how many specks in each.
const ROOMS := {"Lodge": 140, "BuildersHall": 180}
## How deep a band inside the glass they drift in (m; the glass is each room box's -Z face) and how high.
const BAND := 2.6
const HEIGHT := Vector2(0.35, 2.7)
const DRAW_RANGE := 18.0

var world: Node
var clouds: Array[GPUParticles3D] = []
var _since := 1.0

func _init() -> void:
	name = "Motes"

func setup(owner_world: Node) -> void:
	world = owner_world
	var buildings := world.get_node_or_null("Environment/Buildings") if world else null
	if buildings == null:
		return
	var speck := QuadMesh.new()
	speck.size = Vector2(0.007, 0.007)
	var look := StandardMaterial3D.new()
	look.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	look.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
	look.vertex_color_use_as_albedo = true
	look.albedo_color = Color(0.96, 0.93, 0.86)
	look.roughness = 1.0
	look.disable_receive_shadows = false
	speck.material = look
	for building: String in ROOMS:
		var interior := buildings.get_node_or_null("%s/Interior" % building) as Node3D
		if interior == null:
			continue
		# The room's own box: the interior's first reflection probe directly under it (the main room).
		var probe: ReflectionProbe = null
		for child in interior.get_children():
			if child is ReflectionProbe and child.has_meta("room"):
				probe = child
				break
		if probe == null:
			continue
		var particles := GPUParticles3D.new()
		particles.name = "Dust%s" % building
		particles.amount = int(ROOMS[building])
		particles.lifetime = 40.0
		particles.preprocess = 40.0
		particles.fixed_fps = 30
		particles.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		particles.visibility_range_end = DRAW_RANGE
		particles.visibility_range_end_margin = 3.0
		particles.visibility_range_fade_mode = GeometryInstance3D.VISIBILITY_RANGE_FADE_SELF
		var size := probe.size
		var band := Vector3(size.x - 1.0, HEIGHT.y - HEIGHT.x, BAND)
		var centre := Vector3(0.0, (HEIGHT.x + HEIGHT.y) * 0.5 - size.y * 0.5, -size.z * 0.5 + BAND * 0.5 + 0.2)
		particles.visibility_aabb = AABB(-band * 0.5 - Vector3.ONE * 0.5, band + Vector3.ONE)
		var process := ParticleProcessMaterial.new()
		process.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_BOX
		process.emission_box_extents = band * 0.5
		process.direction = Vector3.UP
		process.spread = 180.0
		process.initial_velocity_min = 0.004
		process.initial_velocity_max = 0.022
		process.gravity = Vector3(0.0, -0.0015, 0.0)
		process.damping_min = 0.0
		process.damping_max = 0.001
		var fade := Gradient.new()
		fade.set_color(0, Color(1, 1, 1, 0))
		fade.add_point(0.15, Color(1, 1, 1, 0.75))
		fade.add_point(0.85, Color(1, 1, 1, 0.75))
		fade.set_color(fade.get_point_count() - 1, Color(1, 1, 1, 0))
		var fade_texture := GradientTexture1D.new()
		fade_texture.gradient = fade
		process.color_ramp = fade_texture
		process.scale_min = 0.6
		process.scale_max = 1.4
		particles.process_material = process
		particles.draw_pass_1 = speck
		probe.get_parent().add_child(particles)
		particles.transform = Transform3D(probe.transform.basis, probe.transform * centre)
		clouds.append(particles)
	_quality()

## On in Ultra only.
func _quality() -> void:
	var ultra := str(world.get("quality")) == "ultra" if world else false
	for particles in clouds:
		particles.visible = ultra
		particles.emitting = ultra

func _process(delta: float) -> void:
	_since += delta
	if _since > 1.0:
		_since = 0.0
		_quality()
