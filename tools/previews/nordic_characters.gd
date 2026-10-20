extends RefCounted
## The Nordic cast in the game's own renderer (tools/shot.gd builds the stage), against a light grey studio like
## docs/reference/nordic/round2/10_characters_A_ceramic.jpg: the in-engine look of the models, animated.
##
##   tools/run_godot.sh 150 /tmp/n.log --path . --resolution 1600x1000 --script tools/shot.gd -- \
##       --build=res://tools/previews/nordic_characters.gd --look=none --layout=turntable --who=genesis \
##       --out=/tmp/n --cam="0,1.2,40 > 0,1.1,0 @4.5"
##
## Options (after `--`):
##   --layout=turntable  one character three times: front, side, back
##            scale      everyone front on in height order, with metre lines and names
##            poses      one character in idle, talk, walk, work
##            motion     everyone mid-clip: walking, talking, working (the clips play on every body)
##   --who=genesis,builder,correspondent,townsfolk
##   --pose=idle:0.8     activity:seconds (the idle clip, part way in)
##   --spacing=1.0       between the figures of a turntable
const Kit = preload("res://scripts/geometry.gd")
const Contractor = preload("res://scripts/contractor.gd")

const WHO := {
	"genesis": {"record": {"id": "genesis", "name": "Genesis", "style": "mantle"}, "accent": "b8a45e", "label": "GENESIS  2.2 m"},
	"builder": {"record": {"id": "builder", "name": "Builder", "style": "tools"}, "accent": "7e4521", "label": "BUILDER  1.8 m"},
	"correspondent": {"record": {"id": "correspondent", "name": "Mailman", "style": "satchel"}, "accent": "375273", "label": "CORRESPONDENT  1.75 m"},
	# The plain figure a created agent wears (townsfolk.glb).
	"townsfolk": {"record": {"id": "coach", "name": "Coach", "style": ""}, "accent": "8a8f96", "label": "PLAIN FIGURE  1.7 m"},
}
const POSES := [["idle", 0.8], ["talk", 0.7], ["walk", 0.33], ["walk", 0.9], ["work", 0.5]]
const PAPER := Color(0.6, 0.6, 0.6)

static func options() -> Dictionary:
	var result := {}
	for arg in OS.get_cmdline_user_args():
		var parts := arg.trim_prefix("--").split("=", true, 1)
		result[parts[0]] = parts[1] if parts.size() > 1 else ""
	return result

static func build(stage: Node3D) -> void:
	var args := options()
	var layout: String = args.get("layout", "turntable")
	var who: Array = String(args.get("who", "genesis,builder,correspondent,townsfolk")).split(",")
	var spacing := float(args.get("spacing", "1.0"))
	var pose := String(args.get("pose", "idle:0.8")).split(":")
	studio(stage)
	var paper := Kit.material(PAPER, 0.0, 0.95)
	Kit.box(stage, Vector3(80, 0.2, 60), Vector3(0, -0.1, 0), paper, false)
	Kit.box(stage, Vector3(80, 40, 0.2), Vector3(0, 20, -2.5), paper, false)
	stage.tree_exiting.connect(func():
		Contractor.release()
		Kit.clear_caches())
	match layout:
		"turntable":
			for k in 3:
				place(stage, who[0], Vector3(-spacing + spacing * k, 0, 0), [0.0, 90.0, 180.0][k], pose[0], float(pose[1]))
		"motion":
			var cast := [["genesis", "walk", 0.33], ["builder", "work", 0.5], ["correspondent", "talk", 0.7],
				["townsfolk", "walk", 0.9]]
			for k in cast.size():
				place(stage, cast[k][0], Vector3((k - 1.5) * spacing, 0, 0), 0.0, cast[k][1], cast[k][2])
		"poses":
			for k in POSES.size():
				place(stage, who[0], Vector3((k - (POSES.size() - 1) * 0.5) * spacing, 0, 0), 0.0, POSES[k][0], POSES[k][1])
		"scale":
			var order := ["genesis", "builder", "correspondent", "townsfolk"]
			for k in order.size():
				var x := (k - 1.5) * spacing
				place(stage, order[k], Vector3(x, 0, 0), 0.0, pose[0], float(pose[1]))
				var name := Kit.label(stage, WHO[order[k]]["label"], Vector3(x, 2.55, -2.3), 30)
				name.pixel_size = 0.0034
				name.modulate = Color("2e2e2e")
			for k in 6:
				var height := 0.5 * float(k)
				Kit.box(stage, Vector3(spacing * 5.2, 0.006, 0.006), Vector3(0.0, height + 0.003, -2.38), Kit.material(Color("4a4a4a")))
				var mark := Kit.label(stage, "%.1f m" % height, Vector3(-spacing * 2.75, height + 0.07, -2.3), 26)
				mark.pixel_size = 0.0035
				mark.modulate = Color("3a3a3a")

## Soft, even studio light like the reference sheet: a pale sky to light from, a soft key from the front left with
## shadows, a fill and a rim; glow on, so a seam reads as a light.
static func studio(stage: Node3D) -> void:
	var material := ProceduralSkyMaterial.new()
	material.sky_top_color = Color("8d9196")
	material.sky_horizon_color = Color("d9d9d6")
	material.ground_horizon_color = Color("c8c8c4")
	material.ground_bottom_color = Color("55524d")
	var sky := Sky.new()
	sky.sky_material = material
	var environment := Environment.new()
	environment.background_mode = Environment.BG_COLOR
	environment.background_color = PAPER
	environment.sky = sky
	environment.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
	environment.ambient_light_energy = 0.7
	environment.reflected_light_source = Environment.REFLECTION_SOURCE_SKY
	environment.tonemap_mode = Environment.TONE_MAPPER_AGX
	environment.ssao_enabled = true
	environment.glow_enabled = true
	environment.glow_intensity = 0.6
	environment.glow_bloom = 0.05
	environment.glow_hdr_threshold = 1.2
	var world := WorldEnvironment.new()
	world.environment = environment
	stage.add_child(world)
	for spec in [[Vector3(-0.45, -0.5, -0.75), Color("fff6ea"), 1.6, true], [Vector3(0.7, -0.25, -0.7), Color("e8eeff"), 0.35, false], [Vector3(0.2, -0.4, 1.0), Color("fff1e0"), 0.6, false]]:
		var light := DirectionalLight3D.new()
		light.basis = Basis.looking_at(spec[0])
		light.light_color = spec[1]
		light.light_energy = spec[2]
		light.shadow_enabled = spec[3]
		light.shadow_blur = 2.0
		stage.add_child(light)

static func place(stage: Node3D, kind: String, at: Vector3, yaw_degrees: float, activity: String, seconds: float) -> Node3D:
	var entry: Dictionary = WHO[kind]
	var body := Contractor.new()
	body.show_nameplate = false
	body.build(entry["record"], Color(entry["accent"]))
	stage.add_child(body)
	body.position = at
	body.rotation.y = deg_to_rad(yaw_degrees)
	body.pose(activity, seconds)
	if body.costume != null:
		var mesh: Mesh = body.costume.mesh
		var triangles := 0
		for surface in mesh.get_surface_count():
			triangles += mesh.surface_get_array_index_len(surface) / 3
		print("CHARACTER %s: %d triangles, %d surfaces, %.3f m" % [kind, triangles, mesh.get_surface_count(), body.height])
	return body
