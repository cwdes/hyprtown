extends Node
## Where explainers appear in the Nordic world (docs/research/hci_thesis.md §7.1, rule 13: made where the agent lives):
## an `explainer` message from the Agora server (sidecar/agora_sidecar/explainers.py) is built by
## scripts/explainers/explainer.gd on its maker's table, replacing that maker's last one. For now the only maker with a
## table is Genesis (the reading table in the cliff house, over its map), and the only explainers are the offline test
## server's illustrations: `--explainer-demo=bars|tokens` asks a --fake server for one once connected (a live server
## refuses). E at it reads its narration as Genesis' lines, each with "As a page" to open its 2D twin
## (scripts/ui/pages/explainer.gd); one with nothing to say opens the page at once.
const Explainer = preload("res://scripts/explainers/explainer.gd")

## Each maker's table: [the interior it stands in, the tray's centre on the table top, the turn so its front faces the
## reader's side]. Genesis' reading table (genesis_cliff_house.gd TABLE, TABLE_TOP), read from its chair's side (-Z).
const TABLES := {"genesis": ["genesis_cliff_house", Vector3(2.9, 0.762, 1.13), PI]}
const LINE_SECONDS := 4.5

var world: Node3D
## maker -> the object on its table, and the message it was built from (for its page).
var shown := {}
var shown_message := {}
var asked_demo := false
var lines: Array = []
var line_clock := 0.0
var entries := {}

func setup(owner_world: Node3D) -> void:
	world = owner_world
	var sidecar: Node = world.get("sidecar")
	if sidecar == null:
		return
	sidecar.received.connect(func(message: Dictionary):
		if str(message.get("type", "")) == "explainer":
			place(message))
	sidecar.state_changed.connect(func(state: String, _detail: String):
		if state == "ready":
			ask_demo())
	if sidecar.is_ready():
		ask_demo()

func ask_demo() -> void:
	var options: Dictionary = world.launch_options() if world.has_method("launch_options") else {}
	if asked_demo or not options.has("explainer-demo"):
		return
	asked_demo = true
	world.sidecar.send({"type": "explainer_demo", "kind": str(options["explainer-demo"])})

## Builds it on its maker's table (a maker with no table: nowhere, said in the log).
func place(message: Dictionary) -> Node3D:
	var maker := str(message.get("by", ""))
	if not TABLES.has(maker):
		push_warning("An explainer by %s has no table to stand on." % maker)
		return null
	var spot: Array = TABLES[maker]
	var interiors = world.get("interiors")
	var room: Node3D = interiors.rooms.get(spot[0]) if interiors else null
	if room == null:
		return null
	if shown.has(maker) and is_instance_valid(shown[maker]):
		world.interactables.erase(entries.get(maker, {}))
		shown[maker].queue_free()
	var object := Explainer.build(message)
	object.position = spot[1]
	object.rotation.y = spot[2]
	room.add_child(object)
	shown[maker] = object
	var narration: Array = message.get("narration", [])
	entries[maker] = {"node": object, "label": "the explainer", "prompt": "Hear %s explain this" % maker.capitalize()
		if not narration.is_empty() else "Read this explainer", "action": narrate.bind(message)}
	shown_message[maker] = message
	world.interactables.append(entries[maker])
	return object

## Its narration as the maker's lines, one after another (spoken only when asked by voice, like every agent's words),
## each offering its page; with no narration, the page.
var narrating := {}

func narrate(message: Dictionary) -> void:
	var narration: Array = message.get("narration", [])
	if narration.is_empty():
		open_page(message)
		return
	narrating = message
	lines = narration.duplicate()
	line_clock = 0.0

## The explainer's 2D twin.
func open_page(message: Dictionary) -> void:
	var ui = world.get("ui")
	if ui:
		ui.show_explainer(message)

func _process(delta: float) -> void:
	if lines.is_empty():
		return
	line_clock -= delta
	if line_clock > 0.0:
		return
	var notices = world.get("notices")
	if notices:
		notices.say_now("explainer:%d:%d" % [Time.get_ticks_msec(), lines.size()], str(lines.pop_front()), "As a page",
			open_page.bind(narrating))
	line_clock = LINE_SECONDS
