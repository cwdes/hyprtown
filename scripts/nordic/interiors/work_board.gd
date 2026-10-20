extends Node3D
## The work board in Builder's hall (usability finding 7, fix 12): a dark board hung inside the glass beside where Builder
## stands, facing out over the deck to where you arrive, saying what the hall is working on in letters as tall as
## Builder's own name, so the work reads from the arrival and the door, not only from the Work tab. Every word comes
## from the Agora server's records (AGENTS.md: helpers and their states only from run events), in this order:
##   a run of Builder's reported running   "AT WORK", its title, each helper the run reports and its state (the
##                                         Work tab's words: working, thinking, waiting, needs you, delivering...), when
##                                         it started; the labelled sample run says SAMPLE and that nothing changes
##   a task waiting for your OK to start   "WORK ORDER WAITING FOR YOU", its title, its cap (dollars on the API; on
##                                         Claude Code "your Claude plan", task n of the day's cap), "Approvals"
##   a finished change waiting for you     "READY FOR YOU TO LOOK AT" and its title
##   otherwise                             "NO WORK UNDER WAY", and the last run's title and how it ended
## While the server is unreachable it says "OFFLINE · as last known" in grey over what it last knew: never "free".
## The board is lit (its words glow softly) only for a running run or something waiting for you; otherwise it is dim.
## Presentation only: it starts, approves and changes nothing.
##   WorkBoard > [Board (mesh), Header, Title, Helpers, Footer]
const Kit = preload("res://scripts/nordic/interiors/interior_kit.gd")
const InteriorMesh = preload("res://scripts/nordic/interiors/interior_mesh.gd")
const Records = preload("res://scripts/ui/records.gd")
const Provenance = preload("res://scripts/provenance.gd")

## Where it hangs in the hall's frame: inside the front glass, between Builder's stand and the entrance, its face out.
const PLACE := Vector3(7.6, 2.55, -4.72)
const SIZE := Vector2(3.0, 1.55)
const CEILING := 4.2
## Letter sizes (the em, metres): the title as tall as a nameplate's name (scripts/nameplate.gd NAME_EM, 0.17).
const TITLE_EM := 0.17
const HELPER_EM := 0.12
const SMALL_EM := 0.085
const FONT := 64
const LIT := Color(1.0, 0.86, 0.62)
const AMBER := Color(1.0, 0.66, 0.28)
const DIM := Color(0.55, 0.52, 0.48)
const GREY := Color(0.62, 0.63, 0.65)

@export var contractor_id := "builder"
var world: Node3D
var sidecar: Node
var header: Label3D
var title: Label3D
var helpers: Label3D
var footer: Label3D
## The same lines on the board's back, read from inside the hall.
var inside: Array[Label3D] = []
## What it says now, in one string (tests, tools), and whether it is lit.
var text := ""
var lit := false

func _ready() -> void:
	position = PLACE
	# Its face (+Z of the words) looks out of the glass: the hall's -Z.
	rotation.y = PI
	var m := InteriorMesh.new()
	var half := SIZE * 0.5
	m.box("board", Vector3(-half.x, -half.y, 0.0), Vector3(half.x, half.y, 0.04))
	m.box("frame", Vector3(-half.x - 0.03, half.y, -0.005), Vector3(half.x + 0.03, half.y + 0.035, 0.045))
	m.box("frame", Vector3(-half.x - 0.03, -half.y - 0.035, -0.005), Vector3(half.x + 0.03, -half.y, 0.045))
	for x in [-half.x * 0.7, half.x * 0.7]:
		m.box("frame", Vector3(x - 0.006, half.y + 0.035, 0.014), Vector3(x + 0.006, CEILING - PLACE.y, 0.026))
	m.commit(self, "Board", true, {"board": Kit.material("graphite"), "frame": Kit.material("steel")})
	header = line("Header", SMALL_EM, Vector3(-half.x + 0.12, half.y - 0.1, 0.045))
	title = line("Title", TITLE_EM, Vector3(-half.x + 0.12, half.y - 0.24, 0.045))
	title.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	title.width = (SIZE.x - 0.24) / title.pixel_size
	helpers = line("Helpers", HELPER_EM, Vector3(-half.x + 0.12, 0.03, 0.045))
	footer = line("Footer", SMALL_EM, Vector3(-half.x + 0.12, -half.y + 0.16, 0.045))
	# The same words on its back, into the hall (DECISIONS 190: from inside it was a blank dark panel over the glass).
	for label: Label3D in [header, title, helpers, footer]:
		var back := label.duplicate() as Label3D
		back.name = "Inside" + label.name
		back.position = Vector3(-label.position.x, label.position.y, -0.008)
		back.rotation.y = PI
		add_child(back)
		inside.append(back)

## A line of lit lettering on the board's face (its +Z, out of the glass), read from outside.
func line(node_name: String, em: float, at: Vector3) -> Label3D:
	var label := Label3D.new()
	label.name = node_name
	label.font_size = FONT
	label.pixel_size = em / FONT
	label.position = at
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
	label.vertical_alignment = VERTICAL_ALIGNMENT_TOP
	label.outline_size = 0
	label.shaded = false
	label.double_sided = false
	label.alpha_cut = Label3D.ALPHA_CUT_OPAQUE_PREPASS
	label.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
	add_child(label)
	return label

func bind(owner_world: Node3D) -> void:
	world = owner_world
	sidecar = world.sidecar
	sidecar.run_changed.connect(func(_run): refresh())
	sidecar.approvals_changed.connect(func(_approvals): refresh())
	sidecar.builder_changed.connect(func(_builder): refresh())
	sidecar.state_changed.connect(func(_state, _detail): refresh())
	refresh()

## The words from the records as last received.
func refresh() -> void:
	if sidecar == null:
		return
	var who := lead_name().to_upper()
	var online: bool = sidecar.is_ready()
	var run: Dictionary = sidecar.latest_run(contractor_id)
	var running := str(run.get("status", "")) == "running"
	var order := waiting("task.start")
	var finished := waiting("task.merge")
	var lines := ["", "", "", ""]
	var tone := DIM
	lit = false
	if running:
		var sample := str(run.get("source", "")) == "sample"
		lines[0] = "%s · AT WORK%s" % [who, " · SAMPLE RUN, SCRIPTED: NOTHING CHANGES" if sample else ""]
		lines[1] = str(run.get("title", "")).trim_suffix(".")
		var crew := PackedStringArray()
		for helper: Dictionary in run.get("helpers", []):
			if str(helper.get("state", "")) == "gone":
				continue
			var state := str(helper.get("state", ""))
			crew.append("%s · %s" % [helper.get("label", "Helper"), Records.HELPER_WORDS.get(state, state)])
		lines[2] = "\n".join(crew) if not crew.is_empty() else ("%s is %s" % [lead_name(), lead_words(run)])
		lines[3] = "started %s · every step is on the Work tab" % Records.format_time(str(run.get("started_at", "")))
		tone = Provenance.CHALK_LIGHT if sample else AMBER
		lit = true
	elif not order.is_empty():
		lines[0] = "WORK ORDER WAITING FOR YOU"
		lines[1] = str(order.get("payload", {}).get("title", order.get("summary", ""))).trim_suffix(".")
		if Records.on_claude_code(sidecar.builder):
			# On the owner's Claude Code a task has no dollar cap: it uses their plan, within turn, time and day limits.
			var day := Records.builder_day(sidecar.builder)
			lines[3] = "your Claude plan · task %d of %d today · Approvals" % [int(day[0]) + 1, int(day[1])]
		else:
			lines[3] = "at most $%.2f · decide in Work" % float(order.get("payload", {}).get("budget_usd", 0.0))
		tone = AMBER
		lit = true
	elif not finished.is_empty():
		lines[0] = "READY FOR YOU TO LOOK AT"
		lines[1] = str(finished.get("payload", {}).get("title", "")).trim_suffix(".")
		lines[3] = "decide in Work"
		tone = AMBER
		lit = true
	else:
		lines[0] = "%s · NO WORK UNDER WAY" % who
		if not run.is_empty():
			lines[1] = str(run.get("title", "")).trim_suffix(".")
			lines[3] = "last run %s %s" % [str(run.get("status", "")).replace("_", " "), Records.format_time(str(run.get("finished_at", run.get("started_at", ""))))]
	if not online:
		# Nothing is known to be under way now: the last words, greyed, and said to be the last known.
		lines[0] = "OFFLINE · AS LAST KNOWN · " + lines[0]
		tone = GREY
		lit = false
	header.text = lines[0]
	title.text = lines[1]
	helpers.text = lines[2]
	footer.text = lines[3]
	header.modulate = tone
	title.modulate = (LIT if lit else DIM) if online else GREY
	helpers.modulate = tone
	footer.modulate = DIM if not lit else Color(LIT, 0.8)
	text = "\n".join(PackedStringArray(lines.filter(func(each): return each != "")))
	for k in inside.size():
		var front: Label3D = [header, title, helpers, footer][k]
		inside[k].text = front.text
		inside[k].modulate = front.modulate

## The first pending approval of `kind` this contractor asked for, or {} (unknown offline: the approvals are the server's).
func waiting(kind: String) -> Dictionary:
	if not sidecar.is_ready():
		return {}
	for item in sidecar.approvals.get("items", []):
		if item.get("status", "") == "pending" and str(item.get("kind", "")) == kind and str(item.get("requested_by", "")) == contractor_id:
			return item
	return {}

## The lead's name as the charter has it ("Builder"), or its id in a world without records (a test's stand-in).
func lead_name() -> String:
	return Records.contractor_name(world, contractor_id) if world != null and world.has_method("contractor_record") else contractor_id.capitalize()

## What the lead is doing, in a word, while no helper is reported (runs.py lead_state).
static func lead_words(run: Dictionary) -> String:
	return {"delegating": "handing out the work", "overseeing": "overseeing", "needs_you": "waiting for you",
		"reviewing": "reviewing", "working": "editing", "idle": "between steps"}.get(str(run.get("lead_state", "")), str(run.get("lead_state", "working")))
