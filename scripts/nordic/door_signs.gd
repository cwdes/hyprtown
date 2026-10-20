extends Node3D
## Signs of work outside each agent's home (DECISIONS 167: a village you can read from outside):
## while the records say an agent is at work (scripts/nordic/work_signs.gd `busy`), its home's glass glows warm (the
## glazing's `work_glow`, shaders/nordic_glass.gdshader, on top of the light's own glow), and the lantern on a post by
## its door is lit, the slate under it chalked with the work's line (legible within a few metres; from afar, the lantern's
## glow). When something there waits for the owner (`waiting`), the lantern burns amber-red and the slate says WAITING
## FOR YOU. Idle, both are dark and the slate carries only the agent's name. Offline, all of it is dark.
## No agent's home has a chimney (only the lodge, the owner's own, has one: scripts/nordic/smoke.gd), so there is no
## smoke for work.
##
## Cheap: a few small merged meshes per sign, one unshadowed OmniLight lit only with its lantern, the words a Label3D
## drawn only near, and nothing in _process but the glow easing toward what the records say.
##   DoorSigns > Sign_<building> > [Post, Lantern (glass), LanternLight, Slate > [Name, Line]]
const Kit = preload("res://scripts/nordic/interiors/interior_kit.gd")
const InteriorMesh = preload("res://scripts/nordic/interiors/interior_mesh.gd")
const WorkSigns = preload("res://scripts/nordic/work_signs.gd")
const Records = preload("res://scripts/ui/records.gd")
const CHALK_FONT = preload("res://assets/fonts/permanent_marker/PermanentMarker-Regular.ttf")

## Where each home's sign stands, in the building's own frame (origin on its floor, -Z out of its glass): on its deck
## beside the door (Layout.MODEL_MARKERS' Marker_Entrance), facing out.
const SIGN_AT := {
	"lab": Vector3(-0.15, -0.04, -4.85),
	"correspondent_post": Vector3(3.0, -0.04, -5.1),
	"builders_hall": Vector3(10.8, -0.03, -6.3),
	"genesis_cliff_house": Vector3(-5.9, 0.0, 1.9),
	# The Workshop: on the deck before its frame, north of the path's axis (the owner comes from there).
	"claude_code": Vector3(-2.05, -0.04, -5.2),
}
## Buildings that are no agent's home but sign themselves the same way: the slate chalked with their name, and no
## lantern (the Workshop's lamp for a session waiting on the owner hangs over its door, its room's:
## scripts/nordic/interiors/claude_code.gd).
const NAMED := {"claude_code": "WORKSHOP"}
## The sign's turn about Y in the building's frame (its face, +Z, out of the glass: PI), where it isn't the front.
const SIGN_TURN := {"genesis_cliff_house": -PI / 2}
const POST_HEIGHT := 1.5
const SLATE := Vector2(0.62, 0.4)
const SLATE_AT := 1.0
const LANTERN_AT := 1.62
## The lantern's light: warm at work, amber-red waiting for the owner.
const WARM := Color(1.0, 0.72, 0.42)
const WAITING := Color(1.0, 0.36, 0.16)
const LANTERN_ENERGY := 5.0
const LIGHT_ENERGY := 2.4
## How much the glass glows for work (the shader's work_glow at full), and how fast it comes and goes (per second).
const GLASS_GLOW := 2.2
const EASE := 0.6

var world: Node3D
var sidecar: Node
## Per building: {"agent", "sign", "lantern" (material), "light", "name", "line", "glass" (materials), "glow", "want"}.
var homes := {}

func _init() -> void:
	name = "DoorSigns"

func setup(owner_world: Node3D, buildings: Node3D) -> void:
	world = owner_world
	sidecar = world.get("sidecar")
	for agent_id: String in WorkSigns.HOMES:
		var building: String = WorkSigns.HOMES[agent_id]
		var holder := buildings.get_node_or_null(building.to_pascal_case()) as Node3D
		if holder == null:
			continue
		homes[building] = build(holder, building, agent_id)
	for building: String in NAMED:
		var holder := buildings.get_node_or_null(building.to_pascal_case()) as Node3D
		if holder != null:
			homes[building] = build(holder, building, "", false)
	if sidecar != null:
		for signal_name in ["jobs_changed", "run_changed", "approvals_changed", "activity_changed",
				"mail_changed", "rounds_changed", "board_changed", "charter_changed"]:
			if sidecar.has_signal(signal_name):
				sidecar.connect(signal_name, func(_value): refresh())
		sidecar.state_changed.connect(func(_state: String, _detail: String): refresh())
	refresh()

## One sign by `building`'s door, and its glazing found.
func build(holder: Node3D, building: String, agent_id: String, with_lantern := true) -> Dictionary:
	var sign := Node3D.new()
	sign.name = "Sign_" + building
	sign.transform = Transform3D(Basis(Vector3.UP, SIGN_TURN.get(building, PI)), SIGN_AT[building])
	holder.add_child(sign)
	var m := InteriorMesh.new()
	# A black steel post on a small foot, an arm at its top and a lantern hung from it; the slate on the post's face.
	m.box("graphite", Vector3(-0.1, 0.0, -0.1), Vector3(0.1, 0.03, 0.1))
	m.box("graphite", Vector3(-0.025, 0.03, -0.025), Vector3(0.025, POST_HEIGHT, 0.025))
	var lantern := Vector3(0.18, LANTERN_AT, 0.0)
	if with_lantern:
		m.box("graphite", Vector3(-0.025, POST_HEIGHT - 0.04, -0.025), Vector3(0.22, POST_HEIGHT, 0.025))
		m.box("graphite", lantern + Vector3(-0.09, 0.12, -0.09), lantern + Vector3(0.09, 0.15, 0.09))
		m.box("graphite", lantern + Vector3(-0.08, -0.14, -0.08), lantern + Vector3(0.08, -0.12, 0.08))
		for x in [-0.08, 0.065]:
			for z in [-0.08, 0.065]:
				m.box("graphite", lantern + Vector3(x, -0.12, z), lantern + Vector3(x + 0.015, 0.12, z + 0.015))
		m.box("graphite", lantern + Vector3(-0.006, 0.15, -0.006), lantern + Vector3(0.006, POST_HEIGHT - LANTERN_AT - 0.04 + 0.02, 0.006))
	else:
		m.box("graphite", Vector3(-0.03, POST_HEIGHT - 0.01, -0.03), Vector3(0.03, POST_HEIGHT + 0.01, 0.03))
	# The slate: a dark board in a thin oak frame, on the post's +Z face.
	var half := SLATE * 0.5
	m.box("oak", Vector3(-half.x - 0.02, SLATE_AT - half.y - 0.02, 0.025), Vector3(half.x + 0.02, SLATE_AT + half.y + 0.02, 0.04))
	m.commit(sign, "Post")
	var board := MeshInstance3D.new()
	board.name = "Slate"
	var quad := QuadMesh.new()
	quad.size = SLATE
	board.mesh = quad
	board.position = Vector3(0.0, SLATE_AT, 0.0405)
	var slate := StandardMaterial3D.new()
	slate.albedo_color = Color(0.11, 0.12, 0.13)
	slate.roughness = 0.85
	board.material_override = slate
	sign.add_child(board)
	var label_name := chalk(board, "Name", Vector3(0.0, half.y - 0.06, 0.001), 0.00085)
	var label_line := chalk(board, "Line", Vector3(0.0, -0.045, 0.001), 0.0006)
	label_line.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	label_line.width = (SLATE.x - 0.05) / label_line.pixel_size
	if not with_lantern:
		return {"agent": agent_id, "sign": sign, "lantern": null, "light": null, "name": label_name, "line": label_line,
			"glass": [], "glow": 0.0, "want": 0.0, "reading": {}}
	var glass := MeshInstance3D.new()
	glass.name = "Lantern"
	var core := BoxMesh.new()
	core.size = Vector3(0.14, 0.23, 0.14)
	glass.mesh = core
	glass.position = lantern
	var glow := Kit.emissive(WARM, 0.0, Color(0.16, 0.15, 0.13))
	glow.roughness = 0.2
	glass.material_override = glow
	glass.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	sign.add_child(glass)
	var light := OmniLight3D.new()
	light.name = "LanternLight"
	light.position = lantern + Vector3(0.0, -0.05, 0.0)
	light.light_color = WARM
	light.light_energy = 0.0
	light.omni_range = 4.5
	light.shadow_enabled = false
	light.distance_fade_enabled = true
	light.distance_fade_begin = 40.0
	light.distance_fade_length = 15.0
	light.visible = false
	sign.add_child(light)
	return {"agent": agent_id, "sign": sign, "lantern": glow, "light": light, "name": label_name, "line": label_line,
		"glass": glazing(holder.get_node_or_null("Model") as Node3D), "glow": 0.0, "want": 0.0, "reading": {}}

func chalk(parent: Node3D, node_name: String, at: Vector3, pixel: float) -> Label3D:
	var label := Label3D.new()
	label.name = node_name
	label.font = CHALK_FONT
	label.font_size = 64
	label.pixel_size = pixel
	label.position = at
	label.modulate = Color(0.92, 0.91, 0.86)
	label.outline_size = 0
	label.shaded = false
	label.double_sided = false
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	# Legible near; from afar the lantern says it.
	label.visibility_range_end = 14.0
	parent.add_child(label)
	return label

## The shell's furnished glazing (Kit.glazing(): ShaderMaterials named nordic_glass), each once.
static func glazing(shell: Node3D) -> Array:
	var found: Array = []
	if shell == null:
		return found
	for node in shell.find_children("*", "MeshInstance3D", true, false):
		var instance := node as MeshInstance3D
		for surface in instance.get_surface_override_material_count():
			var made := instance.get_surface_override_material(surface) as ShaderMaterial
			if made != null and made.resource_name == "nordic_glass" and not found.has(made):
				found.append(made)
	return found

## Each home's signs from the records as last received.
func refresh() -> void:
	for building: String in homes:
		var home: Dictionary = homes[building]
		if NAMED.has(building):
			# No agent's: its name only (what it is doing is its room's to show).
			(home["name"] as Label3D).text = NAMED[building]
			continue
		var reading := WorkSigns.status(sidecar, home["agent"])
		home["reading"] = reading
		var busy := bool(reading.get("busy", false))
		var waiting := bool(reading.get("waiting", false))
		var lit := busy or waiting
		var colour := WAITING if waiting else WARM
		var lantern: StandardMaterial3D = home["lantern"]
		lantern.emission = colour
		lantern.emission_energy_multiplier = LANTERN_ENERGY if lit else 0.0
		lantern.albedo_color = colour * 0.6 if lit else Color(0.16, 0.15, 0.13)
		var light: OmniLight3D = home["light"]
		light.visible = lit
		light.light_color = colour
		light.light_energy = LIGHT_ENERGY if lit else 0.0
		(home["name"] as Label3D).text = agent_name(home["agent"]).to_upper() if str(home["agent"]) != "" else ""
		var words := ""
		if waiting:
			words = "WAITING FOR YOU\n" + WorkSigns.public_line(reading)
		elif busy:
			var title := WorkSigns.public_title(reading)
			var line := WorkSigns.public_line(reading)
			words = (title + "\n" if title != "" and title != line else "") + line
		(home["line"] as Label3D).text = words.strip_edges().left(140)
		(home["line"] as Label3D).modulate = Color(1.0, 0.62, 0.4) if waiting else Color(0.92, 0.91, 0.86)
		home["want"] = GLASS_GLOW if busy else 0.0
	set_process(true)

func agent_name(agent_id: String) -> String:
	if world != null and world.has_method("contractor_record"):
		return Records.contractor_name(world, agent_id)
	return agent_id.capitalize()

## The glass's glow eased toward what the records say; idle again once every home has arrived.
func _process(delta: float) -> void:
	var moving := false
	for building: String in homes:
		var home: Dictionary = homes[building]
		var now := move_toward(float(home["glow"]), float(home["want"]), delta * EASE * GLASS_GLOW)
		if now != float(home["glow"]):
			home["glow"] = now
			for made: ShaderMaterial in home["glass"]:
				made.set_shader_parameter("work_glow", now)
			moving = true
	if not moving:
		set_process(false)

## Whether a home's signs are lit now (tests): {"lantern", "glass" (its target), "words"}.
func shown(building: String) -> Dictionary:
	var home: Dictionary = homes.get(building, {})
	if home.is_empty():
		return {}
	if home["light"] == null:
		return {"lantern": false, "glass": 0.0, "glow": 0.0, "words": (home["line"] as Label3D).text, "waiting": false}
	return {"lantern": (home["light"] as OmniLight3D).visible, "glass": float(home["want"]), "glow": float(home["glow"]),
		"words": (home["line"] as Label3D).text, "waiting": bool((home["reading"] as Dictionary).get("waiting", false))}
