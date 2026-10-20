extends Node3D
## The job card pinned in an agent's home (DECISIONS 167): a card on the home's board or wall, in hand lettering, that
## says what the agent's job is and where it stands, from the records only (scripts/nordic/work_signs.gd):
##   working   "AT WORK", the job's title, its live line (jobs.py `line`; a run's step or a chat call when there is no job)
##   waiting   an amber tab across its top, "WAITING FOR YOU", and what waits (the job's OK, a step's approval)
##   done      "DONE" and the job's title, a green tick in the corner
##   failed    "STUCK" stamped in red across it, and its last line
## Nothing (no job, no run, no work) hides the card; so does the server going away (the card never claims work the
## server can't vouch for). Inside the agent's own home the Lab's card says its job's title too: the owner's own board.
##   JobCard > [Paper, Pin, Header, Title, Line, Tab, Stamp, Tick]
const Kit = preload("res://scripts/nordic/interiors/interior_kit.gd")
const WorkSigns = preload("res://scripts/nordic/work_signs.gd")
const CARD_SHADER = preload("res://shaders/index_card.gdshader")
const HAND = preload("res://assets/fonts/permanent_marker/PermanentMarker-Regular.ttf")

const SIZE := Vector2(0.5, 0.34)
const INK := Color(0.08, 0.09, 0.16)
const RED := Color(0.72, 0.08, 0.07)
const AMBER := Color(0.95, 0.6, 0.16)
const GREEN := Color(0.12, 0.46, 0.22)
const HEADERS := {"working": "AT WORK", "waiting": "WAITING FOR YOU", "done": "DONE", "failed": "STUCK", "stopped": "STOPPED", "paused": "PAUSED", "queued": "QUEUED"}

@export var agent_id := ""
var sidecar: Node
var paper: MeshInstance3D
var paper_material: ShaderMaterial
var header: Label3D
var title: Label3D
var line: Label3D
var tab: MeshInstance3D
var stamp: Label3D
var tick: Label3D
## What it says now (tests): the reading it was drawn from, and its words in one string.
var reading := {}
var text := ""

func _ready() -> void:
	paper = MeshInstance3D.new()
	paper.name = "Paper"
	var quad := QuadMesh.new()
	quad.size = SIZE
	paper.mesh = quad
	paper_material = ShaderMaterial.new()
	paper_material.shader = CARD_SHADER
	paper_material.set_shader_parameter("paper", Color(0.97, 0.94, 0.84))
	paper_material.set_shader_parameter("ruled", 1.0)
	paper_material.set_shader_parameter("header", 1.0)
	paper_material.set_shader_parameter("lines", 6.0)
	paper.material_override = paper_material
	add_child(paper)
	var pin := MeshInstance3D.new()
	pin.name = "Pin"
	var sphere := SphereMesh.new()
	sphere.radius = 0.015
	sphere.height = 0.022
	sphere.radial_segments = 10
	sphere.rings = 5
	pin.mesh = sphere
	pin.position = Vector3(0.0, SIZE.y * 0.5 - 0.025, 0.012)
	var pin_material := StandardMaterial3D.new()
	pin_material.albedo_color = RED
	pin_material.roughness = 0.3
	pin.material_override = pin_material
	add_child(pin)
	# The amber tab across the top while something waits for the owner.
	tab = MeshInstance3D.new()
	tab.name = "Tab"
	var strip := QuadMesh.new()
	strip.size = Vector2(SIZE.x + 0.04, 0.075)
	tab.mesh = strip
	tab.position = Vector3(0.0, SIZE.y * 0.5 - 0.02, 0.003)
	tab.material_override = Kit.emissive(AMBER, 0.6, AMBER)
	add_child(tab)
	header = words("Header", Vector3(0.0, SIZE.y * 0.5 - 0.075, 0.004), 0.0006, 760.0)
	title = words("Title", Vector3(0.0, 0.0, 0.004), 0.00052, 860.0)
	line = words("Line", Vector3(0.0, -SIZE.y * 0.5 + 0.06, 0.004), 0.00036, 1250.0)
	line.modulate = Color(0.22, 0.22, 0.3)
	stamp = words("Stamp", Vector3(0.02, -0.01, 0.006), 0.0012, 600.0)
	stamp.text = "STUCK"
	stamp.modulate = Color(RED, 0.85)
	stamp.rotation.z = deg_to_rad(16.0)
	tick = words("Tick", Vector3(SIZE.x * 0.5 - 0.06, SIZE.y * 0.5 - 0.075, 0.005), 0.0011, 200.0)
	tick.text = "✓"
	tick.modulate = GREEN
	visible = false

func words(node_name: String, at: Vector3, pixel: float, width: float) -> Label3D:
	var label := Label3D.new()
	label.name = node_name
	label.font = HAND
	label.font_size = 64
	label.pixel_size = pixel
	label.position = at
	label.modulate = INK
	label.outline_size = 0
	label.shaded = true
	label.double_sided = false
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	label.width = width
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	# Read up close in the room; nothing to draw from across it.
	label.visibility_range_end = 9.0
	add_child(label)
	return label

## Follows the records: jobs, runs, approvals, chat turns and the agent's own desk.
func bind(owner_sidecar: Node) -> void:
	sidecar = owner_sidecar
	for signal_name in ["jobs_changed", "run_changed", "approvals_changed", "activity_changed",
			"mail_changed", "rounds_changed", "board_changed"]:
		if sidecar.has_signal(signal_name):
			sidecar.connect(signal_name, func(_value): refresh())
	sidecar.state_changed.connect(func(_state: String, _detail: String): refresh())
	refresh()

func refresh() -> void:
	if sidecar == null or paper == null:
		return
	reading = WorkSigns.status(sidecar, agent_id)
	var state := str(reading.get("state", ""))
	visible = state != ""
	if not visible:
		text = ""
		return
	header.text = HEADERS.get(state, state.to_upper())
	header.modulate = {"waiting": INK, "failed": RED, "done": GREEN}.get(state, INK)
	title.text = str(reading.get("title", "")).left(90)
	line.text = str(reading.get("line", "")).left(160)
	tab.visible = state == "waiting"
	stamp.visible = state == "failed"
	tick.visible = state == "done"
	text = "%s | %s | %s" % [header.text, title.text, line.text]
