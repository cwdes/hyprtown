extends Node3D
## The Project Lab's pin board (DECISIONS 148): a big corkboard on the lab's back wall, pinned with index cards
## (people, events, records, organizations, places, patterns, documents) and red yarn between them, each
## string with a paper tag saying why it is there. Every card and string comes from the Lab's record of the project
## (sidecar/agora_sidecar/lab.py `board`: the project's own board data), never invented; no record, no cards ("NO BOARD DATA YET" chalked on the cork). Data from the offline test
## server's sample is chalked SAMPLE, its cards greyed as chalk is.
##
## A card for the Lab lead's current task, from the run's records only, is pinned at the top right while a task runs or
## waits for review: its title and the state the run last reported. Nothing on the board moves.
##
## Frame: the node sits on the wall's face, its +Z out of the wall toward the room, +X to the viewer's right, y up, the
## cork's centre at its origin. `card_at(point)` names the card nearest a point on the cork (E at the board: lab.gd).
const Kit = preload("res://scripts/nordic/interiors/interior_kit.gd")
const InteriorMesh = preload("res://scripts/nordic/interiors/interior_mesh.gd")
const CORK_SHADER = preload("res://shaders/cork.gdshader")
const CARD_SHADER = preload("res://shaders/index_card.gdshader")
const HAND = preload("res://assets/fonts/permanent_marker/PermanentMarker-Regular.ttf")

const SIZE := Vector2(7.0, 2.5)
const CARD := Vector2(0.38, 0.25)
const ROWS := 6
## Column order across the board, left to right, and each kind's paper and pin.
const ORDER := ["person", "event", "pattern", "record", "place", "organization", "document", "entity"]
const PAPER := {"person": Color(0.97, 0.95, 0.9), "event": Color(0.96, 0.9, 0.58), "pattern": Color(0.86, 0.85, 0.8),
	"record": Color(0.95, 0.92, 0.84), "place": Color(0.97, 0.8, 0.78), "organization": Color(0.78, 0.86, 0.94),
	"document": Color(0.9, 0.9, 0.86), "entity": Color(0.93, 0.93, 0.9)}
const PINS := {"person": Color(0.75, 0.08, 0.08), "event": Color(0.12, 0.12, 0.12), "pattern": Color(0.9, 0.62, 0.05),
	"record": Color(0.12, 0.3, 0.72), "place": Color(0.1, 0.5, 0.25), "organization": Color(0.75, 0.75, 0.78),
	"document": Color(0.5, 0.2, 0.55), "entity": Color(0.4, 0.4, 0.4)}
const KIND_WORDS := {"person": "PERSON", "event": "EVENT", "pattern": "PATTERN", "record": "RECORD",
	"place": "PLACE", "organization": "ORGANIZATION", "document": "DOCUMENT", "entity": "ENTITY"}
const INK := Color(0.08, 0.09, 0.16)
## The board's right end, kept clear for the current task's card.
const TASK_STRIP := 0.85
const YARN := Color(0.42, 0.015, 0.025)
## The board's left end (as you face it), kept clear for the Analyst's newest chart, a screen pinned there among the
## evidence (DECISIONS 204; placed by interiors.gd at lab.gd CHART_AT): its glass's middle on the cork and its size.
const CHART_STRIP := 1.55
const CHART_CENTRE := Vector2(-SIZE.x * 0.5 + 0.15 + CHART_STRIP * 0.5, 0.12)
const CHART_SIZE := Vector2(1.3, 0.731)

## What the board shows now (tests read these): card id -> its node, its centre on the cork (x, y), and the strings.
var cards := {}
var centres := {}
var strings: Array = []
var records := {}
var sample := false
var task_card: Node3D
var task_text: Label3D
var _drawn := ""

func _ready() -> void:
	frame_and_cork()

## The cork in an oak frame, the lamp's raking light catching its grain.
func frame_and_cork() -> void:
	var cork := MeshInstance3D.new()
	cork.name = "Cork"
	var box := BoxMesh.new()
	box.size = Vector3(SIZE.x, SIZE.y, 0.03)
	cork.mesh = box
	cork.position = Vector3(0, 0, 0.015)
	var material := ShaderMaterial.new()
	material.shader = CORK_SHADER
	cork.material_override = material
	add_child(cork)
	var m := InteriorMesh.new()
	var w := SIZE.x * 0.5 + 0.06
	var h := SIZE.y * 0.5 + 0.06
	m.box("oak", Vector3(-w, -h, 0.0), Vector3(w, -h + 0.06, 0.06))
	m.box("oak", Vector3(-w, h - 0.06, 0.0), Vector3(w, h, 0.06))
	m.box("oak", Vector3(-w, -h + 0.06, 0.0), Vector3(-w + 0.06, h - 0.06, 0.06))
	m.box("oak", Vector3(w - 0.06, -h + 0.06, 0.0), Vector3(w, h - 0.06, 0.06))
	# The chart's mount: a black board behind the screen, pinned to the cork at its corners like the cards.
	var c := CHART_CENTRE
	var cw := CHART_SIZE.x * 0.5 + 0.035
	var ch := CHART_SIZE.y * 0.5 + 0.035
	m.box("graphite", Vector3(c.x - cw, c.y - ch, 0.03), Vector3(c.x + cw, c.y + ch, 0.04))
	m.commit(self, "Frame")
	for corner in [Vector2(-1, 1), Vector2(1, 1), Vector2(1, -1), Vector2(-1, -1)]:
		_pin(self, Vector3(c.x + corner.x * (cw - 0.018), c.y + corner.y * (ch - 0.018), 0.04), Color(0.75, 0.08, 0.08))

## Draws the board from the Lab's record (`lab` message): {"board": {cards, strings}, "sample", "run"}.
func show_board(lab: Dictionary) -> void:
	if lab.get("absent", false):
		# The Lab lead hasn't joined: the cork stands bare, nothing chalked on it.
		if _drawn != "absent":
			_drawn = "absent"
			_clear()
		show_task({})
		return
	var board: Dictionary = lab.get("board", {}) if lab.get("board") is Dictionary else {}
	var signature := JSON.stringify([board, lab.get("sample", false)])
	if signature != _drawn:
		_drawn = signature
		sample = bool(lab.get("sample", false))
		_clear()
		_draw(board)
	show_task(lab.get("run", {}) if lab.get("run") is Dictionary else {})

func _clear() -> void:
	for child in get_children():
		if child.name.begins_with("Pinned") or child.name in ["Yarn", "Tags", "Chalk"]:
			child.free()
	cards.clear()
	centres.clear()
	records.clear()
	strings = []

func _draw(board: Dictionary) -> void:
	var list: Array = board.get("cards", []) if board.get("cards") is Array else []
	if list.is_empty():
		_chalk("NO BOARD DATA YET", Vector3(0, 0.2, 0.035), 0.0038)
		_chalk("the project has no board.json or case documents to pin", Vector3(0, -0.05, 0.035), 0.0016)
		return
	if sample:
		_chalk("SAMPLE · OFFLINE TEST SERVER", Vector3(0.0, -SIZE.y * 0.5 + 0.12, 0.035), 0.0016)
	# Columns: each kind in order, as many columns as it needs at ROWS a column.
	var by_kind := {}
	for card in list:
		var kind := str(card.get("kind", "entity"))
		if not ORDER.has(kind):
			kind = "entity"
		by_kind[kind] = by_kind.get(kind, []) + [card]
	var columns: Array = []
	for kind in ORDER:
		var group: Array = by_kind.get(kind, [])
		var count := ceili(group.size() / float(ROWS))
		for c in count:
			columns.append(group.slice(c * ROWS, (c + 1) * ROWS))
	var usable := SIZE.x - 0.4 - TASK_STRIP - CHART_STRIP
	var step := usable / maxf(columns.size(), 1)
	for c in columns.size():
		var column: Array = columns[c]
		var x := -SIZE.x * 0.5 + 0.2 + CHART_STRIP + step * (c + 0.5)
		var top := SIZE.y * 0.5 - 0.32
		var span := SIZE.y - 0.62
		for r in column.size():
			var card: Dictionary = column[r]
			var y := top - span * (r + 0.5) / float(column.size()) + span * 0.5 / float(column.size()) - 0.05
			if column.size() == 1:
				y = 0.0
			var seed := absi(hash(str(card.get("id", ""))))
			var jitter := Vector2(((seed % 97) / 97.0 - 0.5) * minf(0.1, step - CARD.x), ((seed / 97 % 89) / 89.0 - 0.5) * 0.06)
			var tilt := ((seed / 9973 % 101) / 101.0 - 0.5) * deg_to_rad(12.0)
			_pin_card(card, Vector2(x, y) + jitter, tilt)
	_yarn(board.get("strings", []) if board.get("strings") is Array else [])

func _pin_card(card: Dictionary, at: Vector2, tilt: float) -> void:
	var id := str(card.get("id", ""))
	var kind := str(card.get("kind", "entity"))
	var node := Node3D.new()
	node.name = "Pinned_%d" % cards.size()
	node.position = Vector3(at.x, at.y, 0.032 + 0.0006 * (cards.size() % 7))
	node.rotation.z = tilt
	add_child(node)
	var paper := MeshInstance3D.new()
	var quad := QuadMesh.new()
	quad.size = CARD
	paper.mesh = quad
	var material := ShaderMaterial.new()
	material.shader = CARD_SHADER
	material.set_shader_parameter("paper", PAPER.get(kind, PAPER["entity"]))
	material.set_shader_parameter("ruled", 1.0 if kind in ["record", "person", "entity"] else 0.0)
	material.set_shader_parameter("header", 1.0 if kind in ["record", "person"] else 0.0)
	material.set_shader_parameter("chalky", 1.0 if sample else 0.0)
	paper.material_override = material
	paper.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
	node.add_child(paper)
	var heading := _words(node, KIND_WORDS.get(kind, "ENTITY"), Vector3(0, CARD.y * 0.5 - 0.05, 0.002), 0.00034, 1000.0)
	heading.autowrap_mode = TextServer.AUTOWRAP_OFF
	heading.modulate = Color(0.55, 0.12, 0.1) if kind == "person" else Color(0.25, 0.25, 0.3)
	_words(node, str(card.get("label", "")), Vector3(0, 0.005, 0.002), 0.00056, 620.0)
	var detail := str(card.get("detail", ""))
	if detail != "":
		_words(node, detail, Vector3(0, -CARD.y * 0.5 + 0.04, 0.002), 0.00029, 1180.0).modulate = Color(0.2, 0.2, 0.28)
	_pin(node, Vector3(0, CARD.y * 0.5 - 0.022, 0.0), PINS.get(kind, PINS["entity"]))
	cards[id] = node
	records[id] = card
	# The pin's place on the cork, where the yarn is wound.
	centres[id] = Vector2(at.x, at.y) + Vector2(0, CARD.y * 0.5 - 0.022).rotated(tilt)

func _words(parent: Node3D, text: String, at: Vector3, pixel: float, width: float) -> Label3D:
	var label := Label3D.new()
	label.text = text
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
	parent.add_child(label)
	return label

func _pin(parent: Node3D, at: Vector3, colour: Color) -> void:
	var head := MeshInstance3D.new()
	var sphere := SphereMesh.new()
	sphere.radius = 0.014
	sphere.height = 0.02
	head.mesh = sphere
	head.position = at + Vector3(0, 0, 0.012)
	var material := StandardMaterial3D.new()
	material.albedo_color = colour
	material.roughness = 0.25
	material.clearcoat_enabled = true
	head.material_override = material
	parent.add_child(head)
	var shaft := MeshInstance3D.new()
	var rod := CylinderMesh.new()
	rod.top_radius = 0.0035
	rod.bottom_radius = 0.0035
	rod.height = 0.012
	shaft.mesh = rod
	shaft.rotation.x = PI / 2
	shaft.position = at + Vector3(0, 0, 0.004)
	shaft.material_override = Kit.material("brass")
	parent.add_child(shaft)

## Red yarn from pin to pin, sagging under its own weight, a paper tag at each string's middle with why it is there.
func _yarn(list: Array) -> void:
	var mesh := ArrayMesh.new()
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var tags := Node3D.new()
	tags.name = "Tags"
	add_child(tags)
	var tagged := {}
	for string in list:
		var a := str(string.get("from", ""))
		var b := str(string.get("to", ""))
		if not centres.has(a) or not centres.has(b):
			continue
		strings.append(string)
		var p0: Vector2 = centres[a]
		var p1: Vector2 = centres[b]
		var length := p0.distance_to(p1)
		var sag := 0.03 + length * 0.05
		var points: Array[Vector3] = []
		for k in 13:
			var t := k / 12.0
			var p := p0.lerp(p1, t)
			points.append(Vector3(p.x, p.y - sag * sin(PI * t), 0.05 + 0.004 * sin(PI * t)))
		_tube(st, points, 0.0032)
		# One tag per string, where along it the tag covers no card and no other tag.
		var middle := _clear_spot(points) + Vector3(0, -0.01, 0.004)
		var key := "%d:%d" % [roundi(middle.x * 6.0), roundi(middle.y * 6.0)]
		if not tagged.has(key):
			tagged[key] = true
			_tag(tags, str(string.get("tag", string.get("why", ""))), middle, atan2(p1.y - p0.y, p1.x - p0.x))
	var yarn := MeshInstance3D.new()
	yarn.name = "Yarn"
	st.generate_normals()
	yarn.mesh = st.commit(mesh)
	var wool := StandardMaterial3D.new()
	wool.albedo_color = YARN
	wool.roughness = 1.0
	yarn.material_override = wool
	add_child(yarn)

## A point along the string (from its middle outwards) that lies on bare cork, not on a card.
func _clear_spot(points: Array[Vector3]) -> Vector3:
	for k in [6, 5, 7, 4, 8, 3, 9, 2, 10]:
		var p: Vector3 = points[k]
		var bare := true
		for id in cards:
			var at: Vector3 = (cards[id] as Node3D).position
			if absf(p.x - at.x) < CARD.x * 0.5 + 0.05 and absf(p.y - at.y) < CARD.y * 0.5 + 0.03:
				bare = false
				break
		if bare:
			return p
	return points[6]

## A thin square tube through points.
func _tube(st: SurfaceTool, points: Array[Vector3], radius: float) -> void:
	for k in points.size() - 1:
		var a := points[k]
		var b := points[k + 1]
		var along := (b - a).normalized()
		var side := along.cross(Vector3.BACK).normalized() * radius
		var up := Vector3.BACK * radius
		var ring_a := [a + side, a + up, a - side, a - up]
		var ring_b := [b + side, b + up, b - side, b - up]
		for i in 4:
			var j := (i + 1) % 4
			st.add_vertex(ring_a[i])
			st.add_vertex(ring_b[i])
			st.add_vertex(ring_b[j])
			st.add_vertex(ring_a[i])
			st.add_vertex(ring_b[j])
			st.add_vertex(ring_a[j])

func _tag(parent: Node3D, words: String, at: Vector3, angle: float) -> void:
	var tag := Node3D.new()
	tag.position = at
	# Hung level-ish, a little turned with its string.
	tag.rotation.z = clampf(wrapf(angle, -PI / 2, PI / 2), -0.25, 0.25)
	parent.add_child(tag)
	var paper := MeshInstance3D.new()
	var quad := QuadMesh.new()
	var width := clampf(0.0115 * words.length() + 0.025, 0.06, 0.2)
	quad.size = Vector2(width, 0.028)
	paper.mesh = quad
	var material := ShaderMaterial.new()
	material.shader = CARD_SHADER
	material.set_shader_parameter("paper", Color(0.93, 0.89, 0.78))
	material.set_shader_parameter("ruled", 0.0)
	material.set_shader_parameter("header", 0.0)
	material.set_shader_parameter("chalky", 1.0 if sample else 0.0)
	paper.material_override = material
	tag.add_child(paper)
	var label := _words(tag, words, Vector3(0, 0, 0.001), 0.00032, 700.0)
	label.autowrap_mode = TextServer.AUTOWRAP_OFF
	label.modulate = Color(0.45, 0.06, 0.06)

func _chalk(words: String, at: Vector3, pixel: float) -> void:
	var holder := get_node_or_null("Chalk") as Node3D
	if holder == null:
		holder = Node3D.new()
		holder.name = "Chalk"
		add_child(holder)
	var label := _words(holder, words, at, pixel, 2400.0)
	label.modulate = Color(0.93, 0.92, 0.88)

## The Lab lead's current task, from its run's records: shown while it runs or waits for review.
func show_task(run: Dictionary) -> void:
	var status := str(run.get("status", ""))
	var reviewing: bool = run.get("review") is Dictionary and not (run.get("review") as Dictionary).is_empty() \
		and not (run.get("merge") is Dictionary and not (run.get("merge") as Dictionary).is_empty())
	var visible_now := status == "running" or (status == "completed" and reviewing)
	if task_card == null:
		task_card = Node3D.new()
		task_card.name = "TaskCard"
		task_card.position = Vector3(SIZE.x * 0.5 - TASK_STRIP * 0.5, SIZE.y * 0.5 - 0.42, 0.06)
		task_card.rotation.z = deg_to_rad(-3.0)
		add_child(task_card)
		var paper := MeshInstance3D.new()
		var quad := QuadMesh.new()
		quad.size = Vector2(0.7, 0.5)
		paper.mesh = quad
		var material := ShaderMaterial.new()
		material.shader = CARD_SHADER
		material.set_shader_parameter("paper", Color(0.98, 0.93, 0.45))
		material.set_shader_parameter("ruled", 0.0)
		material.set_shader_parameter("header", 0.0)
		paper.material_override = material
		task_card.add_child(paper)
		task_text = _words(task_card, "", Vector3(0, -0.02, 0.002), 0.00045, 1350.0)
		_pin(task_card, Vector3(0, 0.22, 0.0), Color(0.75, 0.08, 0.08))
	task_card.visible = visible_now
	if visible_now:
		var state := "waiting for your review" if status == "completed" else str(run.get("lead_detail", "")).strip_edges()
		task_text.text = "NOW: %s\n%s\n(Claude Code, your subscription)" % [str(run.get("title", "")), state if state != "" else "working"]

## The card whose pin is nearest `point` (in the board's frame, metres) within `reach`, or "".
func card_at(point: Vector2, reach := 0.3) -> String:
	var best := ""
	var nearest := reach
	for id in cards:
		var centre: Vector2 = (cards[id] as Node3D).position.x * Vector2.RIGHT + (cards[id] as Node3D).position.y * Vector2.UP
		var distance := centre.distance_to(point)
		if distance < nearest:
			nearest = distance
			best = id
	return best
