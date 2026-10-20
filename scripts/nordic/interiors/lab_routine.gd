extends "res://scripts/nordic/interiors/work_routine.gd"
## The Analyst (the Lab lead, DECISIONS 148) at work in the Project Lab, only from the records (2026-10-08; its phases,
## 2026-10-09, DECISIONS 167):
##   - while its newest task run is running and its lead at work (`lead_state` working, delegating, overseeing or
##     reviewing; runs.py, source "lab"), what it does follows the run's `phase` (runs.py phase_of(), from the run's own
##     step words):
##       read     reading or planning: behind the desk, leaning over the papers, its eyes on them
##       write    editing: typing at the keyboard on the desk, its head on the dashboards and the keys
##       run      a script running on the project's data: at the desk's small monitor, leaning in, watching it; the
##                monitor shows the run's steps as they come (the scripts' own output may name people: it stays in the
##                run's log and Claude Code, never on a screen)
##       check    the project's checks: ticking down a checklist sheet with a pen
##       commit   committing the change: a stamp on the sheet, the fist coming down
##     and when the step reads one of the project's files a wall screen shows (`Reading outputs/dashboard/x.csv`; or its
##     chat turn's read_project_file of one), it walks to that screen and points at it, the screen outlined in amber
##     and its page marking the part drawn from that file (lab_screens.py, from the same record), at most one visit
##     every SCREEN_EVERY seconds;
##   - the same typing while its conversation turn is using its tools (reading the project's status or a file, writing
##     up a task: sidecar activity.py), even while the owner talks with it;
##   - when the lab's record gains a finding (the `lab` message's `findings`, seen arriving this session; never what
##     was there when the world connected), it walks to the pin board and pins a card: the arm up at the board
##     where the cards are, one motion per finding (at most PINS at a time);
##   - a run or job of its own seen under way and then ended: done, it pins its job card on the board; failed, it
##     stops a moment slumped, and the card says STUCK in red (job_card.gd).
## When none is so, or the server goes away, it stops where it is and goes back to its ordinary life.
## The yarn: the board draws only the strings the project's board data holds (pin_board.gd, lab.py `board`).
## TODO(DECISIONS 167): the Analyst drawing a string by hand needs a finding that names two board cards by id, and the
## lab's findings record carries no such link yet; until it does, a finding pins its card only.
const Lab = preload("res://scripts/nordic/interiors/lab.gd")
const InteriorMesh = preload("res://scripts/nordic/interiors/interior_mesh.gd")
const Kit = preload("res://scripts/nordic/interiors/interior_kit.gd")

const OWNER := "lab"
const WORK_STATES := ["working", "delegating", "overseeing", "reviewing"]
## Behind the desk in its chair (the room's frame: the chair's floor spot), the keys on the desk before it and the mouse
## to its right (-X: it faces -Z).
const DESK_STAND := Vector3(1.4, 0.0, 0.9)
const KEYS := Vector3(1.4, 0.765, 0.33)
const MOUSE := Vector3(1.08, 0.765, 0.36)
const PINS := 3
## The documents before the keys, at the desk's near edge: the case file it reads, the checklist it ticks and stamps
## (each shown only in its phase).
const PAPERS := Vector3(1.4, 0.765, 0.52)
const SHEET := PAPERS
## The monitor on the desk before the chair, its glass facing the chair (+Z), where a script's run is watched.
const MONITOR := Vector3(1.4, 1.02, 0.0)
## Before the board, close enough to pin a card (its face is z 3.18).
const BOARD_STAND := 2.6
## Before a wall screen: this far out from the -X wall (clear of the records boxes under it).
const SCREEN_OUT := 1.25
const SCREEN_EVERY := 10.0
## Which wall screen shows each of the project's files (sidecar lab_screens.py SOURCES, the same table).
const DASH := "outputs/dashboard/"
const SOURCES := {"headline.csv": "anomalies", "value_hist.csv": "anomalies", "weekly.csv": "anomalies",
	"top_groups.csv": "anomalies", "checks.csv": "flags", "group_period.csv": "flags",
	"duplicates.csv": "flags", "bursts.csv": "flags"}
const TRACKER := "docs/requests/README.txt"
## Lines the desk monitor keeps.
const MONITOR_LINES := 9

## Findings seen (by id, or their text when they carry none), and pins still to make.
var seen := {}
var pins := 0
## Cards pinned this session (the tests).
var pinned := 0
## Screens visited this session, the one it is at ("" none), and the clock since the last visit.
var visits := 0
var at_screen := ""
var screen_clock := SCREEN_EVERY
var last_read := ""
## The desk monitor: the run's steps as they came (this session), and its glass.
var monitor_text: Label3D
var monitor_glow: StandardMaterial3D
var monitor_lines: Array = []
var monitor_run := ""
var sheet: MeshInstance3D
var case_file: MeshInstance3D
## The amber outline round each wall screen, by page: lit while the Analyst reads what that screen shows.
var outlines := {}

func setup(owner_world: Node3D, lab_room: Node3D) -> void:
	setup_routine(owner_world, lab_room, OWNER)
	if residents == null:
		return
	world.sidecar.run_changed.connect(func(run: Dictionary):
		if str(run.get("contractor_id", "")) == OWNER:
			note_step(run)
			changed())
	if world.sidecar.has_signal("lab_changed"):
		world.sidecar.lab_changed.connect(func(lab): on_lab(lab))
	if world.sidecar.has_signal("activity_changed"):
		world.sidecar.activity_changed.connect(func(_activity): show_outline())
	world.sidecar.state_changed.connect(func(_state: String, _detail: String):
		show_outline()
		show_monitor())
	# What the lab held when the world opened is history: never pinned again.
	var known = world.sidecar.get("lab")
	if known is Dictionary:
		for finding in known.get("findings", []):
			seen[key_of(finding)] = true
	var m := InteriorMesh.new()
	m.box("steel", KEYS + Vector3(-0.21, -0.012, -0.07), KEYS + Vector3(0.21, 0.0, 0.07))
	var x := -0.19
	while x < 0.18:
		for row in 3:
			var z := -0.045 + row * 0.035
			m.box("graphite", KEYS + Vector3(x, 0.0, z - 0.013), KEYS + Vector3(x + 0.026, 0.008, z + 0.013))
		x += 0.032
	# The mouse to the right of the keys.
	m.box("steel", MOUSE + Vector3(-0.03, 0.0, -0.05), MOUSE + Vector3(0.03, 0.028, 0.05))
	# The monitor's foot, neck and frame, its glass facing the chair (+Z).
	m.box("graphite", Vector3(MONITOR.x - 0.09, Lab.DESK_TOP, MONITOR.z - 0.1), Vector3(MONITOR.x + 0.09, Lab.DESK_TOP + 0.012, MONITOR.z + 0.04))
	m.box("graphite", Vector3(MONITOR.x - 0.02, Lab.DESK_TOP, MONITOR.z - 0.06), Vector3(MONITOR.x + 0.02, MONITOR.y - 0.1, MONITOR.z - 0.03))
	m.box("steel", MONITOR + Vector3(-0.27, -0.17, -0.03), MONITOR + Vector3(0.27, 0.17, 0.0))
	var holder := Node3D.new()
	holder.name = "AnalystKeyboard"
	room.add_child(holder)
	m.commit(holder, "Keyboard")
	build_monitor(holder)
	# The checklist, landscape at the desk's edge before the keys, ruled with its boxes.
	var paper := InteriorMesh.new()
	paper.box("paper", SHEET + Vector3(-0.15, 0.0, -0.105), SHEET + Vector3(0.15, 0.002, 0.105))
	for row in 6:
		var z := -0.075 + row * 0.03
		paper.box("graphite", SHEET + Vector3(-0.13, 0.002, z - 0.008), SHEET + Vector3(-0.115, 0.0025, z + 0.008))
		paper.box("graphite", SHEET + Vector3(-0.1, 0.002, z - 0.001), SHEET + Vector3(0.11 - 0.03 * (row % 3), 0.0025, z + 0.001))
	sheet = paper.commit(holder, "Checklist", false)
	sheet.visible = false
	# The case file it reads: a manila folder open on the desk, typed sheets in it.
	var file := InteriorMesh.new()
	file.box("kraft", PAPERS + Vector3(-0.31, 0.0, -0.11), PAPERS + Vector3(0.31, 0.003, 0.11))
	for side in [-1.0, 1.0]:
		file.box("paper", PAPERS + Vector3(side * 0.155 - 0.135, 0.003, -0.1), PAPERS + Vector3(side * 0.155 + 0.135, 0.006, 0.1))
		for row in 7:
			var z := -0.08 + row * 0.024
			file.box("graphite", PAPERS + Vector3(side * 0.155 - 0.11, 0.006, z), PAPERS + Vector3(side * 0.155 + 0.1 - 0.02 * (row % 2), 0.0063, z + 0.003))
	case_file = file.commit(holder, "CaseFile", false)
	case_file.visible = false
	for page: String in Lab.SCREENS:
		outlines[page] = outline(holder, Lab.SCREENS[page])
	clicks = load("res://scripts/nordic/interiors/work_sounds.gd").new()
	clicks.name = "KeyboardClicks"
	clicks.position = KEYS
	room.add_child(clicks)
	show_monitor()


## The desk monitor's glass and its words: dark until a run of the Lab's is under way.
func build_monitor(holder: Node3D) -> void:
	var glass_mesh := InteriorMesh.new()
	glass_mesh.box("card", MONITOR + Vector3(-0.255, -0.155, 0.0), MONITOR + Vector3(0.255, 0.155, 0.002))
	var glass: MeshInstance3D = glass_mesh.commit(holder, "MonitorGlass", false)
	monitor_glow = Kit.emissive(Color(0.1, 0.13, 0.14), 0.0, Color(0.025, 0.03, 0.035))
	glass.material_override = monitor_glow
	monitor_text = Label3D.new()
	monitor_text.name = "MonitorLines"
	monitor_text.position = MONITOR + Vector3(-0.24, 0.14, 0.004)
	monitor_text.pixel_size = 0.00042
	monitor_text.font_size = 32
	monitor_text.width = 0.48 / 0.00042
	monitor_text.autowrap_mode = TextServer.AUTOWRAP_OFF
	monitor_text.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
	monitor_text.vertical_alignment = VERTICAL_ALIGNMENT_TOP
	monitor_text.modulate = Color(0.62, 0.86, 0.66)
	monitor_text.outline_size = 0
	monitor_text.shaded = false
	monitor_text.visibility_range_end = 8.0
	holder.add_child(monitor_text)

## A thin amber frame round a wall screen (the -X wall, facing +X), dark until lit.
func outline(holder: Node3D, centre: Vector3) -> MeshInstance3D:
	var m := InteriorMesh.new()
	var w := Lab.SCREEN_SIZE.x * 0.5 + 0.04
	var h := Lab.SCREEN_SIZE.y * 0.5 + 0.04
	var t := 0.022
	var x := centre.x + 0.03
	m.box("card", Vector3(x, centre.y + h - t, centre.z - w), Vector3(x + 0.01, centre.y + h, centre.z + w))
	m.box("card", Vector3(x, centre.y - h, centre.z - w), Vector3(x + 0.01, centre.y - h + t, centre.z + w))
	m.box("card", Vector3(x, centre.y - h, centre.z - w), Vector3(x + 0.01, centre.y + h, centre.z - w + t))
	m.box("card", Vector3(x, centre.y - h, centre.z + w - t), Vector3(x + 0.01, centre.y + h, centre.z + w))
	var frame: MeshInstance3D = m.commit(holder, "ScreenOutline", false)
	frame.material_override = Kit.emissive(Color(1.0, 0.64, 0.25), 3.0, Color(1.0, 0.64, 0.25))
	frame.visible = false
	return frame

static func key_of(finding) -> String:
	if finding is Dictionary:
		return str(finding.get("id", finding.get("path", finding.get("title", JSON.stringify(finding)))))
	return str(finding)

## New findings in the lab's record, seen arriving while the world is connected: a card each to pin.
func on_lab(lab) -> void:
	if not lab is Dictionary or not world.sidecar.is_ready():
		return
	for finding in lab.get("findings", []):
		var key := key_of(finding)
		if not seen.has(key):
			seen[key] = true
			pins = mini(pins + 1, PINS)
	changed()

## Its newest run, while it runs and the server is connected ({} otherwise).
func run() -> Dictionary:
	if world == null or not world.sidecar.is_ready():
		return {}
	var newest: Dictionary = world.sidecar.latest_run(OWNER)
	return newest if str(newest.get("status", "")) == "running" else {}

func run_state() -> String:
	return str(run().get("lead_state", ""))

## The run's phase while it is at work ("" otherwise).
func phase() -> String:
	var current := run()
	return phase_of(current) if str(current.get("lead_state", "")) in WORK_STATES else ""

## The project file the records say is being read now, if a wall screen shows it ("" otherwise): the run's step
## ("Reading outputs/dashboard/x.csv"), else its chat turn's read_project_file call.
static func reading_of(sidecar: Node) -> String:
	if sidecar == null or not sidecar.is_ready():
		return ""
	var newest: Dictionary = sidecar.latest_run(OWNER)
	if str(newest.get("status", "")) == "running":
		var found := path_shown(str(newest.get("lead_detail", "")))
		if found != "":
			return found
	var chat: Dictionary = sidecar.chat_work(OWNER) if sidecar.has_method("chat_work") else {}
	if str(chat.get("state", "")) == "tool" and str(chat.get("tool", "")) == "read_project_file":
		return path_shown(str(chat.get("detail", "")))
	return ""

## A path (or "Reading <path>") a wall screen shows, or "".
static func path_shown(words: String) -> String:
	var path := words.strip_edges().trim_prefix("Reading ").strip_edges()
	if path == TRACKER or (path.begins_with(DASH) and SOURCES.has(path.trim_prefix(DASH))):
		return path
	return ""

## The wall screen showing `path` ("anomalies", "flags", "foia"), or "".
static func screen_of(path: String) -> String:
	if path == TRACKER:
		return "foia"
	return str(SOURCES.get(path.trim_prefix(DASH), "")) if path.begins_with(DASH) else ""

func due() -> bool:
	if world == null or not world.sidecar.is_ready():
		return false
	return pins > 0 or moment_due() or run_state() in WORK_STATES or chat_due()

func work(mine: int) -> void:
	screen_clock = SCREEN_EVERY
	last_read = ""
	while ticket == mine and due():
		if moment_due():
			show_sheet(false)
			if not await play_moment(mine):
				return
			continue
		if pins > 0:
			if not await pin(mine):
				return
			continue
		var reading := reading_of(world.sidecar)
		if reading != "" and reading != last_read and screen_clock >= SCREEN_EVERY:
			last_read = reading
			if not await visit_screen(screen_of(reading), mine):
				return
			continue
		var now := phase()
		show_sheet(now in ["check", "commit"])
		show_file(now == "read")
		if not await at_desk(mine):
			return
		var looks := [at(MONITOR), at(Lab.SCREENS["anomalies"]), at(KEYS), at(Lab.SCREENS["flags"])]
		match now:
			"read":
				# Over the case file, both hands on it, now and then one turning to what it points at.
				work_pose("lean", at(PAPERS + Vector3(0.0, 0.0, 0.06)), [at(PAPERS), at(PAPERS + Vector3(0.12, 0.0, 0.0))], Vector3.INF, 0.8)
				doing = "read"
			"run":
				# Its script on the data: a hand on the mouse, eyes on the monitor's lines, leaning in.
				work_pose("scroll", at(KEYS), [at(MONITOR)], Vector3.INF, 0.6, at(MOUSE))
				doing = "watch"
			"check":
				work_pose("write", at(SHEET), [at(SHEET)])
				doing = "check"
			"commit":
				work_pose("stamp", at(SHEET + Vector3(0.05, 0.0, 0.0)), [at(SHEET)])
				doing = "stamp"
			_:
				work_pose("type", at(KEYS), looks)
		# Stays at it while the phase holds, a few seconds at a time.
		var hold := randf_range(4.0, 8.0)
		while hold > 0.0 and ticket == mine and due() and pins == 0 and not moment_due() and phase() == now:
			if not await seconds(0.25, mine):
				return
			hold -= 0.25
			screen_clock += 0.25
			var next := reading_of(world.sidecar)
			if next != "" and next != last_read and screen_clock >= SCREEN_EVERY:
				break
	show_sheet(false)
	show_file(false)

## In its chair at the desk (false when abandoned). Someone else in it: it works standing behind the desk instead.
func at_desk(mine: int) -> bool:
	if seat != null:
		return true
	if await sit_on(desk_chair(), mine):
		return true
	if ticket != mine:
		return false
	return await walk_to(at(DESK_STAND + Vector3(0.0, 0.0, -0.32)), yaw(PI), mine)

## Up from the chair before walking elsewhere (false when abandoned).
func up(mine: int) -> bool:
	return seat == null or await rise(mine)

## Its desk chair's seat, or null.
func desk_chair() -> Node3D:
	var best: Node3D = null
	var best_d := 0.6
	for each in room.find_children("*", "Marker3D", true, false):
		if each.is_in_group("seats"):
			var d: float = (room.global_transform.affine_inverse() * each.global_position).distance_to(Lab.ANALYST_CHAIR + Vector3(0, 0.5, 0))
			if d < best_d:
				best_d = d
				best = each
	return best

func show_file(on: bool) -> void:
	if case_file != null:
		case_file.visible = on

## To the wall screen that shows what it reads: it stands before it and points at it, the screen outlined, while the
## record says it reads that file (at least a few seconds).
func visit_screen(page: String, mine: int) -> bool:
	if page == "" or not Lab.SCREENS.has(page):
		return ticket == mine
	screen_clock = 0.0
	visits += 1
	var centre: Vector3 = Lab.SCREENS[page]
	if not await up(mine):
		return false
	if not await walk_to(at(Vector3(centre.x + SCREEN_OUT, 0.0, centre.z)), yaw(-PI / 2), mine):
		return false
	at_screen = page
	show_outline()
	var aim := at(centre + Vector3(0.0, randf_range(-0.12, 0.12), randf_range(-0.3, 0.3)))
	work_pose("point", aim, [aim], aim, 0.3)
	doing = "screen"
	var held := 0.0
	while ticket == mine and due() and pins == 0 and not moment_due():
		if not await seconds(0.25, mine):
			at_screen = ""
			show_outline()
			return false
		held += 0.25
		screen_clock += 0.25
		if held >= 3.0 and screen_of(reading_of(world.sidecar)) != page:
			break
		if held >= 6.0:
			# Pointed long enough: it watches the screen, hands down, while the read goes on.
			work_pose("lean", at(Vector3(centre.x + 0.6, 0.95, centre.z)), [at(centre)], Vector3.INF, 0.2)
	at_screen = ""
	show_outline()
	return ticket == mine

## The outline round the screen it is at, lit only while it is there and the record says it reads that screen's file.
func show_outline() -> void:
	var shown := screen_of(reading_of(world.sidecar)) if world != null else ""
	for page in outlines:
		(outlines[page] as MeshInstance3D).visible = page == at_screen and page == shown

func show_sheet(on: bool) -> void:
	if sheet != null:
		sheet.visible = on

## A run's new step, kept for the monitor (this session's, newest last).
func note_step(current: Dictionary) -> void:
	var id := str(current.get("id", ""))
	if id != monitor_run:
		monitor_run = id
		monitor_lines.clear()
	var status := str(current.get("status", ""))
	var line := str(current.get("lead_detail", "")).strip_edges()
	if status != "running":
		line = {"completed": "Done.", "failed": "Failed.", "interrupted": "Stopped: the server restarted.",
			"cancelled": "Stopped by you."}.get(status, "")
	if line != "" and (monitor_lines.is_empty() or monitor_lines[-1] != "> " + line):
		monitor_lines.append("> " + line)
		while monitor_lines.size() > MONITOR_LINES:
			monitor_lines.pop_front()
	show_monitor()

## The monitor's glass from the record: the run's title and its steps as they came while it runs; dark otherwise.
func show_monitor() -> void:
	if monitor_text == null:
		return
	var current := run()
	var on := not current.is_empty()
	var lines: Array = [str(current.get("title", "")).left(52)] if on else []
	if on and str(current.get("source", "")) == "sample":
		lines[0] = "SAMPLE · " + lines[0]
	for each in monitor_lines:
		lines.append(str(each).left(60))
	monitor_text.text = "\n".join(lines) if on else ""
	monitor_glow.emission_energy_multiplier = 1.0 if on else 0.0

## To the board, a card pinned where the cards are: the arm up at the cork, a moment, and back.
func pin(mine: int) -> bool:
	pins -= 1
	show_sheet(false)
	show_file(false)
	if not await up(mine):
		return false
	var x := Lab.BOARD_AT.x + randf_range(-0.8, 0.8)
	if not await walk_to(at(Vector3(x, 0.0, BOARD_STAND)), yaw(0.0), mine):
		return false
	# The card in the hand, pressed to the cork at shoulder height, the thumb on its pin.
	var spot := Vector3(x, Lab.BOARD_AT.y + randf_range(-0.25, 0.05), Lab.BOARD_AT.z - 0.02)
	work_pose("reach", Vector3.INF, [at(spot)], at(spot))
	pose.reach_palm = room.global_basis * Vector3(0.0, 0.0, 1.0)
	pose.tool = "card"
	pinned += 1
	doing = "pin"
	return await seconds(2.2, mine)

func wind_down(mine: int) -> void:
	show_sheet(false)
	show_file(false)
	at_screen = ""
	show_outline()
	await super.wind_down(mine)
	show_monitor()
