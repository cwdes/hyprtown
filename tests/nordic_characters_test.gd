extends SceneTree
## The Nordic cast (assets/nordic/characters, scripts/characters/nordic.gd): every body loads, stands its height
## (within 5 cm, standing and in the idle clip), is skinned to the mannequin's own skeleton (every bone, the same
## local axes, so every clip the game plays finds its bones), and walks with its feet on the floor. Walking at any
## pace, the planted foot keeps still on the ground (the clip's stride matched to the pace); standing, the weight shifts
## from foot to foot (DECISIONS 104) while the feet stay where the clip plants them. The Analyst and your own body wear
## figures of their own (DECISIONS 178), and the long clothes carry their draped-again shapes, which
## scripts/characters/cloth_fit.gd turns on as a body sits or steps.
##   godot --headless --path . --script tests/nordic_characters_test.gd
const Wait = preload("res://tests/wait.gd")
const Contractor = preload("res://scripts/contractor.gd")
const Rig = preload("res://scripts/characters/rig.gd")
const Nordic = preload("res://scripts/characters/nordic.gd")
const Notice = preload("res://scripts/characters/notice.gd")
const TOLERANCE := 0.05
const CAST := {
	"genesis": {"id": "genesis", "name": "Genesis", "style": "mantle"},
	"builder": {"id": "builder", "name": "Builder", "style": "tools"},
	"correspondent": {"id": "correspondent", "name": "Mailman", "style": "satchel"},
	# The plain figure a created contractor wears (townsfolk.glb).
	"townsfolk": {"id": "coach", "name": "Coach", "style": ""},
	"analyst": {"id": "lab", "name": "Analyst", "style": ""},
	# The council's figures (DECISIONS 195), built under "council.<id>" by scripts/council_residents.gd.
	"plato": {"id": "council.plato", "name": "Plato", "style": ""},
	"aristotle": {"id": "council.aristotle", "name": "Aristotle", "style": ""},
	"nietzsche": {"id": "council.nietzsche", "name": "Nietzsche", "style": ""},
	"grant": {"id": "council.grant", "name": "Grant", "style": ""},
	"rockefeller": {"id": "council.rockefeller", "name": "Rockefeller", "style": ""},
	"contrarian": {"id": "council.contrarian", "name": "The Contrarian", "style": ""},
	"deployer": {"id": "council.deployer", "name": "The Deployer", "style": ""},
	"toolmaker": {"id": "council.toolmaker", "name": "The Toolmaker", "style": ""},
}
## The bodies whose clothes carry correctives (tools/blender/characters/correct.py), and the shapes each must have.
const SHAPES := {"genesis": ["Seated", "StepL", "StepR", "LiftL", "LiftR"], "builder": ["Seated", "StepL", "StepR"],
	"correspondent": ["Seated", "StepL", "StepR"], "analyst": ["Seated"],
	"owner": ["Seated"], "plato": ["Seated", "StepL", "StepR"], "aristotle": ["Seated", "StepL", "StepR"],
	"nietzsche": ["Seated", "StepL", "StepR"], "grant": ["Seated", "StepL", "StepR"], "rockefeller": ["Seated", "StepL", "StepR"],
	"contrarian": ["Seated"], "deployer": ["Seated"], "toolmaker": ["Seated"]}
var finished := false

func _initialize() -> void:
	OS.set_environment("AGORA_PORT", "1")
	run.call_deferred()
	watchdog.call_deferred()

func watchdog() -> void:
	await create_timer(180.0).timeout
	if not finished:
		push_error("Nordic characters test timed out.")
		quit(1)

func run() -> void:
	var stage := Node3D.new()
	root.add_child(stage)
	var mannequin: Skeleton3D = Contractor.mannequin().instantiate().find_child("Skeleton3D", true, false)
	var probe := mannequin.get_parent().get_parent()
	var idle: Animation = Contractor._library.get_animation(Rig.NEUTRAL_CLIP)
	var stance = Rig.read(mannequin, idle)
	for kind in CAST:
		var body := spawn(stage, CAST[kind], Color("6e7747"))
		assert(body.kind == kind, "%s wears the Nordic %s body (%s)." % [kind, kind, body.kind])
		var spec: float = Nordic.HEIGHTS[kind]
		assert(absf(body.height - spec) <= TOLERANCE, "%s stands %.3f m, the spec %.2f m." % [kind, body.height, spec])
		check_skeleton(kind, body.skeleton, mannequin, stance)
		check_clips(kind, body)
		await check_posed_height(kind, body, spec)
		check_walk(kind, body)
		check_stride(kind, body)
		await check_life(kind, body)
		await check_notice(kind, body)
		assert(not Nordic.surfaces(body.costume, Nordic.SEAM).is_empty(), "%s has its seam." % kind)
		if kind in ["genesis", "builder", "correspondent", "analyst"]:
			check_colour_high(kind, body)
		await check_shapes(kind, body)
	# Your own body: the owner's figure on the plain figure's skeleton (the seated eye unchanged), with no notice of itself.
	var you := spawn(stage, {"id": "you", "name": "You", "style": ""}, Color("8fc3e6"))
	assert(you.kind == "owner", "Your body wears the owner's figure (%s)." % you.kind)
	assert(absf(you.height - Nordic.HEIGHTS["owner"]) <= TOLERANCE, "Your body stands %.3f m." % you.height)
	check_skeleton("owner", you.skeleton, mannequin, stance)
	assert(you.notice == null, "Your own body does not notice you.")
	check_colour_high("owner", you)
	await check_shapes("owner", you)
	var plain := spawn(stage, CAST["townsfolk"], Color("6e7747"))
	assert(plain.skeleton.get_bone_global_rest(plain.skeleton.find_bone("DEF-head")).origin.is_equal_approx(
		you.skeleton.get_bone_global_rest(you.skeleton.find_bone("DEF-head")).origin), "Your head is where the plain figure's is.")
	# The seam takes the record's colour, a created contractor's and the founding cast's alike (DECISIONS 264: one colour
	# per agent, in the world and the interface).
	var created := spawn(stage, {"id": "coach", "name": "Coach", "style": ""}, Color("b98f73"))
	assert(created.kind == "townsfolk" and created.seam_color == Color("b98f73"), "A created contractor's seam is its colour.")
	var genesis := spawn(stage, CAST["genesis"], Color("b8a45e"))
	assert(genesis.seam_color == Color("b8a45e"), "Genesis wears its record's colour.")
	var seam: int = Nordic.surfaces(genesis.costume, Nordic.SEAM)[0]
	genesis.set_seam(Color.RED)
	var lit := genesis.costume.get_surface_override_material(seam) as BaseMaterial3D
	assert(lit.emission == Color.RED and lit.emission_energy_multiplier > 0.5, "set_seam() recolours the seam.")
	# The colour on its clothes (DECISIONS 262, 264): dyed with it itself unless the look is the seam alone, and the
	# seam's glow film lit with it.
	var trims := Nordic.surfaces(genesis.costume, Nordic.ACCENT)
	assert(not trims.is_empty(), "Genesis' coat has its trim.")
	var dyed := genesis.costume.get_surface_override_material(trims[0]) as BaseMaterial3D
	assert((dyed == null) == (Nordic.accent_look == "seam"), "The trim is dyed in the %s look." % Nordic.accent_look)
	assert(dyed == null or (dyed.albedo_color == Color.RED and dyed.albedo_texture == null), "set_seam() dyes the trim its colour.")
	var films := Nordic.surfaces(genesis.costume, Nordic.SEAM_GLOW)
	assert(not films.is_empty() and genesis.costume.get_surface_override_material(films[0]) is ShaderMaterial,
		"The seam's glow film is lit.")
	genesis.glow(0.0)
	assert((genesis.costume.get_surface_override_material(seam) as BaseMaterial3D).emission_energy_multiplier < lit.emission_energy_multiplier * 0.1,
		"glow(0) dims the seam.")

	probe.free()
	stage.queue_free()
	await process_frame
	Contractor.release()
	finished = true
	Wait.done(self, "PASS")

## The agent's colour sits high on its clothes (DECISIONS 264: across the shoulders, the top third coloured and the cloth
## below dark), so it reads from either side across the water: the dyed cloth's middle above 60% of the figure's height.
func check_colour_high(kind: String, body: Node3D) -> void:
	var sum := 0.0
	var count := 0
	for surface in Nordic.surfaces(body.costume, Nordic.ACCENT):
		for v: Vector3 in body.costume.mesh.surface_get_arrays(surface)[Mesh.ARRAY_VERTEX]:
			sum += v.y
			count += 1
	assert(count > 0, "%s wears its colour." % kind)
	var middle: float = sum / count / (body.costume as MeshInstance3D).get_aabb().end.y
	assert(middle > 0.6, "%s wears its colour high: its middle at %.0f%% of its height." % [kind, middle * 100.0])

func spawn(stage: Node3D, record: Dictionary, accent: Color) -> Node3D:
	var body := Contractor.new()
	body.show_nameplate = false
	body.build(record, accent)
	stage.add_child(body)
	return body

## Every bone the mannequin has, by name, with the parent it has and the local axes it has in the stance: the
## clips set local rotations, so equal axes mean the same pose.
func check_skeleton(kind: String, skeleton: Skeleton3D, mannequin: Skeleton3D, stance) -> void:
	assert(skeleton != null, "%s has a skeleton." % kind)
	assert(skeleton.get_bone_count() == mannequin.get_bone_count(), "%s has the mannequin's %d bones." % [kind, mannequin.get_bone_count()])
	for bone in mannequin.get_bone_count():
		var name := mannequin.get_bone_name(bone)
		var own := skeleton.find_bone(name)
		assert(own >= 0, "%s has the bone %s." % [kind, name])
		var parent := mannequin.get_bone_parent(bone)
		var own_parent := skeleton.get_bone_parent(own)
		assert((parent < 0 and own_parent < 0) or (own_parent >= 0 and skeleton.get_bone_name(own_parent) == mannequin.get_bone_name(parent)),
			"%s's %s hangs from the same bone." % [kind, name])
		var local: Transform3D = stance.neutral[bone] if parent < 0 else stance.neutral[parent].affine_inverse() * stance.neutral[bone]
		var angle := rad_to_deg(local.basis.get_rotation_quaternion().angle_to(skeleton.get_bone_rest(own).basis.get_rotation_quaternion()))
		assert(angle < 0.5, "%s's %s has the mannequin's axes (off by %.2f degrees)." % [kind, name, angle])

## A body with correctives has its shapes and the node that sets them; sat down (both thighs well forward) its
## "Seated" shape comes in, standing it is out.
func check_shapes(kind: String, body: Node3D) -> void:
	var wants: Array = SHAPES.get(kind, [])
	var fit: Node = body.get_node_or_null("ClothFit")
	if wants.is_empty():
		assert(fit == null, "%s has no correctives to set." % kind)
		return
	assert(fit != null, "%s sets its cloth's correctives." % kind)
	var mesh: ArrayMesh = body.costume.mesh
	for shape in wants:
		assert(range(mesh.get_blend_shape_count()).any(func(i): return String(mesh.get_blend_shape_name(i)) == shape), "%s's mesh has its %s shape." % [kind, shape])
	body.pose("idle", 0.0)
	await process_frame
	await process_frame
	assert(float(fit.weights.get("Seated", 0.0)) < 0.05, "%s standing: not seated." % kind)
	body.player.play("Sitting_Idle", 0.0)
	await process_frame
	await process_frame
	assert(float(fit.weights.get("Seated", 0.0)) > 0.9, "%s in the seated clip: its Seated shape is in (%s)." % [kind, fit.weights])
	body.set_activity("idle")

## Every track of every clip the game plays reaches a bone of this body.
func check_clips(kind: String, body: Node3D) -> void:
	var root: Node = body.player.get_node(body.player.root_node)
	for clip in Contractor.CLIPS.values():
		var animation: Animation = body.player.get_animation(clip)
		assert(animation != null, "%s can play %s." % [kind, clip])
		for track in animation.get_track_count():
			var path: NodePath = animation.track_get_path(track)
			var target := root.get_node_or_null(NodePath(path.get_concatenated_names()))
			assert(target == body.skeleton, "%s's %s track %s reaches its skeleton." % [kind, clip, path])
			assert(body.skeleton.find_bone(String(path.get_subname(0))) >= 0, "%s has %s's bone %s." % [kind, clip, path.get_subname(0)])

## The top of the head (the highest vertex of the mesh), skinned by hand through the idle clip, stays at the height.
func check_posed_height(kind: String, body: Node3D, spec: float) -> void:
	var mesh: ArrayMesh = body.costume.mesh
	var skin: Skin = body.costume.skin
	var top := Vector3(0, -INF, 0)
	var top_bones := PackedInt32Array()
	var top_weights := PackedFloat32Array()
	for surface in mesh.get_surface_count():
		var arrays := mesh.surface_get_arrays(surface)
		var vertices: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
		var bones: PackedInt32Array = arrays[Mesh.ARRAY_BONES]
		var weights: PackedFloat32Array = arrays[Mesh.ARRAY_WEIGHTS]
		var per := bones.size() / vertices.size()
		for v in vertices.size():
			if vertices[v].y > top.y:
				top = vertices[v]
				top_bones = bones.slice(v * per, v * per + per)
				top_weights = weights.slice(v * per, v * per + per)
	body.pose("idle", 0.0)
	var heights: Array[float] = []
	for at in [0.0, 0.6, 1.2, 1.8]:
		body.player.seek(at, true)
		await process_frame
		var p := Vector3.ZERO
		for k in top_bones.size():
			if top_weights[k] <= 0.0:
				continue
			var bone := skin.get_bind_bone(top_bones[k])
			if bone < 0:
				bone = body.skeleton.find_bone(skin.get_bind_name(top_bones[k]))
			p += (body.skeleton.get_bone_global_pose(bone) * skin.get_bind_pose(top_bones[k]) * top) * top_weights[k]
		heights.append(p.y * body.body_scale)
	for h in heights:
		assert(absf(h - spec) <= TOLERANCE, "%s stands %.3f m in the idle clip, the spec %.2f m." % [kind, h, spec])

## In the walk the toes come down to the floor and never through it: the legs and the clip's motion scale agree.
func check_walk(kind: String, body: Node3D) -> void:
	body.pose("walk", 0.0)
	var skeleton: Skeleton3D = body.skeleton
	var lowest := INF
	var length: float = body.player.current_animation_length
	for k in 24:
		body.player.seek(length * k / 24.0, true)
		skeleton.force_update_all_bone_transforms()
		for bone in ["DEF-toe.L", "DEF-toe.R"]:
			lowest = minf(lowest, skeleton.get_bone_global_pose(skeleton.find_bone(bone)).origin.y)
	var standing := skeleton.get_bone_global_rest(skeleton.find_bone("DEF-toe.L")).origin.y
	assert(absf(lowest - standing) < 0.03, "%s's toes reach the floor in the walk (lowest %.3f m, standing %.3f m)." % [kind, lowest, standing])
	body.set_activity("idle")

## Walked at a pace, as a walker moves it, the foot that is down stays put on the ground: the clip plays as fast as the
## body goes over the ground (Contractor.CLIP_WALK_SPEED, the body's motion scale), not faster (the feet slip back) or
## slower (they skate forward).
func check_stride(kind: String, body: Node3D) -> void:
	var skeleton: Skeleton3D = body.skeleton
	var start := body.position
	for pace in [0.7, 1.25, 1.8]:
		body.set_activity("walk")
		body.set_pace(pace)
		body.player.play("Walk", 0.0)
		body.player.seek(0.0, true)
		var dt := 1.0 / 60.0
		var feet: Array[Vector3] = []
		for frame in 180:
			body.player.advance(dt)
			body.position.z += pace * dt
			skeleton.force_update_all_bone_transforms()
			feet.append(skeleton.global_transform * skeleton.get_bone_global_pose(skeleton.find_bone("DEF-foot.L")).origin)
		var low := INF
		for foot in feet:
			low = minf(low, foot.y)
		var slips: Array[float] = []
		for k in range(1, feet.size()):
			if feet[k].y < low + 0.012 and feet[k - 1].y < low + 0.012:
				slips.append((feet[k].z - feet[k - 1].z) / dt)
		slips.sort()
		var slip: float = slips[slips.size() / 2]
		assert(absf(slip) < 0.04, "%s's planted foot keeps still walking at %.2f m/s (it moves %.3f m/s)." % [kind, pace, slip])
	body.position = start
	body.set_activity("idle")

## Standing, the weight goes over onto one foot now and then: the hips move a little, the feet stay planted.
## Come near and it turns its head to you (scripts/characters/notice.gd), within its reach; behind it, or far, it does
## not; stop in front of it, looking at it, and it nods.
func check_notice(kind: String, body: Node3D) -> void:
	var notice = body.notice
	assert(notice != null, "%s has a notice." % kind)
	var frame: Transform3D = body.skeleton.global_transform
	Notice.eye_still = 0.0
	Notice.eye = frame * Vector3(0.0, 1.6, 20.0)
	await wait_seconds(0.6)
	assert(not notice.noticing and notice.weight == 0.0, "%s does not notice you 20 m off." % kind)
	# Ahead and to its left, 3 m off: after a beat its head turns to you.
	var at := Vector3(1.8, 1.6, 2.2)
	Notice.eye = frame * at
	await Wait.until(self, func(): return notice.weight > 0.5, 3.0)
	assert(notice.noticing, "%s notices you within reach." % kind)
	await wait_seconds(0.8)
	var head: Vector3 = body.skeleton.get_bone_global_pose(body.skeleton.find_bone("DEF-head")).origin
	var toward: Vector3 = (at - head).normalized()
	var off: float = rad_to_deg(notice.facing.angle_to(toward))
	assert(off < 14.0, "%s's head turns to you (%.1f degrees off)." % [kind, off])
	assert(notice.facing.x > 0.3, "%s looks to its left, where you are." % kind)
	# Far round to its side: the head goes as far as a neck goes, no further.
	Notice.eye = frame * Vector3(3.0, 1.6, -0.4)
	await wait_seconds(1.2)
	var turned: float = atan2(notice.facing.x, notice.facing.z)
	assert(turned < Notice.TURN + 0.15 and turned > 0.8, "%s turns within its reach (%.2f rad)." % [kind, turned])
	# Straight behind it: it lets go.
	Notice.eye = frame * Vector3(0.0, 1.6, -3.0)
	await Wait.until(self, func(): return notice.weight == 0.0, 3.0)
	assert(not notice.noticing, "%s does not notice you behind it." % kind)
	# Walk round in front, stop and look at it: a nod.
	var nods: int = notice.nods
	var front := frame * Vector3(0.0, 1.6, 2.2)
	Notice.eye = front
	Notice.eye_look = ((frame * head) - front).normalized()
	Notice.eye_still = 1.0
	await Wait.until(self, func(): return notice.nods > nods, 4.0)
	assert(notice.nods == nods + 1, "%s nods once when you stop in front of it." % kind)
	await wait_seconds(1.5)
	assert(notice.nods == nods + 1, "%s nods once, not again and again." % kind)
	assert(notice.weight <= Notice.WEIGHT + 0.001, "%s's look is no more than its share." % kind)
	Notice.eye = Vector3.INF
	Notice.eye_still = 0.0
	await Wait.until(self, func(): return notice.weight == 0.0, 3.0)

func wait_seconds(seconds: float) -> void:
	var until := Time.get_ticks_msec() + int(seconds * 1000.0)
	while Time.get_ticks_msec() < until:
		await process_frame

func check_life(kind: String, body: Node3D) -> void:
	var life = body.life
	assert(life != null and life.standing and life.active, "%s stands with life in it." % kind)
	body.player.play("Idle", 0.0)
	# Over onto the left foot, now.
	life._target = 0.0
	life._hold = 0.0
	var moved := 0.0
	var slipped := 0.0
	var until := Time.get_ticks_msec() + 2600
	while Time.get_ticks_msec() < until:
		await process_frame
		if life.posed.has("DEF-hips"):
			moved = maxf(moved, (life.posed["DEF-hips"].origin - life.posed["clip_hips"].origin).length())
			for foot in ["DEF-foot.L", "DEF-foot.R"]:
				slipped = maxf(slipped, (life.posed[foot].origin - life.posed["clip_" + foot].origin).length())
	assert(moved > 0.01, "%s's weight shifts (the hips moved %.3f m)." % [kind, moved])
	assert(slipped < 0.01, "%s's feet stay planted as it does (%.3f m)." % [kind, slipped])
	body.pose("idle", 0.0)
	assert(not life.active, "A frozen moment is the clip's own.")
	body.set_activity("walk")
	assert(life.active and not life.standing, "Walking, the standing life eases out.")
	body.set_activity("idle")
