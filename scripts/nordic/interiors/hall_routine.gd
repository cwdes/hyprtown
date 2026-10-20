extends "res://scripts/nordic/interiors/work_routine.gd"
## The Mason at work in its hall (2026-10-08; the Well since DECISIONS 193), only while the Agora server reports its
## run running (runs.py: the newest run of Builder's with status "running"). What it does follows the run's own
## `lead_state`:
##   working     at the console on its standing desk under the loft, typing (its small screen shows the run's own
##               progress line, `lead_detail`, from the record)
##   delegating  at the console, now and then turning to point up at the drafting boards on the loft
##   overseeing  at the well's rim, pointing over the world at one home and another
##   reviewing   before the agent screen in the bar (the run's change, DECISIONS 123), pointing at it
## While its conversation turn is using its tools (writing up a task, reading GitHub: sidecar activity.py) with no
## run at work, it types at the console, whose glass shows what the record says it is doing.
## Two steps of a run have their own moment (its `phase`, runs.py phase_of(), DECISIONS 167): running the checks,
## it climbs to the gantry over the well and leans on its rail, looking the world over home by home (the rim, when the
## gantry can't be reached); committing the change, at the press the fist comes down on the slip like a stamp. A run
## or job of its own seen under way and then ended: done, it walks to its job card by the press and pins it; failed, it
## stops a moment slumped where it is (the card says STUCK).
## And whenever the run reports a new step (a new `lead_detail`, state or result, at most every STEP_EVERY seconds) it
## turns to the agent screen and gestures at it for a moment before going back (from where it stands, when the bar is
## far). Waiting on a question ("waiting", "needs_you") isn't work: residents.gd walks it to Genesis as before. When
## the run is over, or the server goes away, it stops where it is and goes back to its ordinary life.
const Hall = preload("res://scripts/nordic/interiors/builders_hall.gd")
const Kit = preload("res://scripts/nordic/interiors/interior_kit.gd")
const InteriorMesh = preload("res://scripts/nordic/interiors/interior_mesh.gd")

const OWNER := "builder"
## The console on the Mason's standing desk (hall frame): where it stands, the keys' middle, the small screen.
## In the desk's own frame (Hall.DESK, turned by Hall.DESK_XFORM to the rim, facing the map).
const KEYS_LOCAL := Vector3(4.1, 0.915, 6.25)
const SCREEN_LOCAL := Vector3(4.1, 1.12, 6.62)
static var CONSOLE_STAND: Vector3 = Hall.DESK_XFORM * Vector3(4.1, 0.0, 5.4)
static var CONSOLE_KEYS: Vector3 = Hall.DESK_XFORM * KEYS_LOCAL
static var CONSOLE_SCREEN: Vector3 = Hall.DESK_XFORM * SCREEN_LOCAL
## How long it stays on one part of the map while checking (seconds).
const PART_SECONDS := 1.6
## The gantry over the well: where it stands on it (the loft's height) and the rail it leans on, both from the hall.
const GANTRY_RAIL := 1.05
## The slip a change is stamped on: on the press's platen, and where it stands to stamp.
const SLIP := Vector3(12.4, 1.0, 3.02)
const PRESS_STAND := Vector3(12.4, 0.0, 2.2)
const SCREEN_STAND := Vector3(12.9, 0.0, 1.5)
## Facing the screen from SCREEN_STAND (radians in the hall's frame: PI / 2 faces +X).
const SCREEN_YAW := PI / 2
## Beyond this far from the screen's stand (m) a new step is gestured at from where it stands, not walked to.
const SCREEN_WALK := 6.0
## A new step is gestured at no more often than this (seconds).
const STEP_EVERY := 10.0
const WORK_STATES := ["working", "delegating", "overseeing", "reviewing"]

var console: Node3D
var console_text: Label3D
var console_glow: StandardMaterial3D
## The slip stamped when a change is committed (shown only then).
var slip: MeshInstance3D
var last_step := ""
var step_clock := 0.0
## Gestures at the screen for a new step this session (the tests).
var gestures := 0

func setup(owner_world: Node3D, hall: Node3D) -> void:
	setup_routine(owner_world, hall, OWNER)
	if residents == null:
		return
	world.sidecar.run_changed.connect(func(run: Dictionary):
		if str(run.get("contractor_id", "")) == OWNER:
			changed()
			show_console())
	if world.sidecar.has_signal("activity_changed"):
		world.sidecar.activity_changed.connect(func(_activity): show_console())
	build_console()
	clicks = load("res://scripts/nordic/interiors/work_sounds.gd").new()
	clicks.name = "ConsoleClicks"
	clicks.position = CONSOLE_KEYS
	room.add_child(clicks)

## Builder's newest run, while it runs and the server is connected ({} otherwise).
func run() -> Dictionary:
	if world == null or not world.sidecar.is_ready():
		return {}
	var newest: Dictionary = world.sidecar.latest_run(OWNER)
	return newest if str(newest.get("status", "")) == "running" else {}

func lead_state() -> String:
	return str(run().get("lead_state", ""))

func due() -> bool:
	return lead_state() in WORK_STATES or chat_due() or moment_due()

func phase() -> String:
	var current := run()
	return phase_of(current) if str(current.get("lead_state", "")) in WORK_STATES else ""

## What the run reports as its step, in one line: a change in it is a new step.
func step_of(current: Dictionary) -> String:
	return "%s|%s|%d" % [current.get("lead_state", ""), current.get("lead_detail", ""), (current.get("artifacts", []) as Array).size()
		if current.get("artifacts") is Array else 0]

func work(mine: int) -> void:
	last_step = step_of(run())
	step_clock = STEP_EVERY
	show_console()
	while ticket == mine and due():
		if moment_due():
			if not await play_moment(mine):
				return
			continue
		var state := lead_state()
		var now := phase()
		var place := ""
		slip.visible = false
		match state if not now in ["check", "commit"] else now:
			"check":
				place = "model"
				if not await check_from_above(mine):
					return
				doing = "check"
			"commit":
				place = "console"
				if not await walk_to(at(PRESS_STAND), yaw(0.0), mine):
					return
				slip.visible = true
				work_pose("stamp", at(SLIP), [at(SLIP)])
				doing = "stamp"
			"overseeing":
				place = "model"
				if not await walk_to(at(room.rim_stand()), yaw(PI), mine):
					return
				var spot := model_part(room.rim_stand())
				work_pose("point", at(spot), [at(spot)], at(spot), 1.0)
			"reviewing":
				place = "screen"
				if not await walk_to(at(SCREEN_STAND), yaw(SCREEN_YAW), mine):
					return
				work_pose("point", at(Hall.AGENT_SCREEN_AT), [at(Hall.AGENT_SCREEN_AT)], at(Hall.AGENT_SCREEN_AT))
			_:
				place = "console"
				if not await walk_to(at(CONSOLE_STAND), yaw(Hall.DESK_YAW), mine):
					return
				if state == "delegating" and randf() < 0.35:
					var bench := Vector3(Hall.BOARD_X[randi() % Hall.BOARD_X.size()], Hall.LOFT + 1.2, (Hall.BOARD_Z.x + Hall.BOARD_Z.y) * 0.5)
					work_pose("point", at(bench), [at(bench)], at(bench))
				else:
					work_pose("type", at(CONSOLE_KEYS), [at(CONSOLE_SCREEN), at(CONSOLE_KEYS), at(Hall.AGENT_SCREEN_AT)])
		# Stays at it while the state holds, a few seconds at a time; a new step is gestured at on the agent screen.
		var hold := randf_range(3.0, 6.0)
		while hold > 0.0 and ticket == mine and due() and lead_state() == state and phase() == now and not moment_due():
			if not await seconds(0.25, mine):
				return
			hold -= 0.25
			step_clock += 0.25
			if now == "check" and fmod(hold, PART_SECONDS) < 0.25 and pose != null:
				# The next part of the map.
				pose.looks = [at(model_part(Vector3.INF))]
			var step := step_of(run())
			if step != last_step and lead_state() == state and not moment_due():
				last_step = step
				if step_clock >= STEP_EVERY and place != "screen":
					step_clock = 0.0
					if not await gesture_at_screen(mine):
						return
					break

## The checks: up the stair to the gantry over the well, leaning on its rail with the world below (the Plan view's
## own view); when the gantry can't be reached (a walkers' mesh without the loft, a walk that never arrives), the
## rim, both hands on its edge. Either way the eyes go from one home on the map to another.
func check_from_above(mine: int) -> bool:
	var gantry: Vector3 = room.gantry_stand() if room.has_method("gantry_stand") else Vector3.INF
	if gantry != Vector3.INF:
		var before := Time.get_ticks_msec()
		if not await walk_to(at(gantry), yaw(PI / 2), mine):
			return false
		var flat: Vector3 = r.body.global_position - at(gantry)
		flat.y = 0.0
		if flat.length() < 0.6:
			var rail: Vector3 = room.gantry_rail()
			work_pose("lean", at(rail), [at(model_part(Vector3.INF))])
			return ticket == mine
	if not await walk_to(at(room.rim_stand()), yaw(PI), mine):
		return false
	work_pose("lean", at(room.rim_edge()), [at(model_part(room.rim_stand()))])
	return ticket == mine

## A part of the map to look at (hall frame): one of the homes on it (the map's places) within reach of `from` (any,
## from INF), else a point on the world before the rim.
func model_part(from: Vector3) -> Vector3:
	var parts: Array = room.map_parts() if room.has_method("map_parts") else []
	var near: Array = parts if from == Vector3.INF else parts.filter(func(p: Vector3): return Vector2(p.x - from.x, p.z - from.z).length() < 1.8)
	if near.is_empty():
		var rim: Vector3 = room.rim_edge()
		return Vector3(rim.x + randf_range(-0.5, 0.5), rim.y + 0.03, rim.z - randf_range(0.5, 0.9))
	return near[randi() % near.size()]

## Turns to the agent screen and points at it a moment: the run moved on. Walked to from the bar; from the well room
## it points down the hall at it from where it stands.
func gesture_at_screen(mine: int) -> bool:
	gestures += 1
	var flat: Vector3 = r.body.global_position - at(SCREEN_STAND)
	flat.y = 0.0
	if flat.length() <= SCREEN_WALK:
		if not await walk_to(at(SCREEN_STAND), yaw(SCREEN_YAW), mine):
			return false
	else:
		unpose()
		r.walker.face(at(Hall.AGENT_SCREEN_AT))
		if not await seconds(0.35, mine):
			return false
	work_pose("point", at(Hall.AGENT_SCREEN_AT), [at(Hall.AGENT_SCREEN_AT)], at(Hall.AGENT_SCREEN_AT))
	return await seconds(2.6, mine)

func wind_down(mine: int) -> void:
	slip.visible = false
	await super.wind_down(mine)
	show_console()

# ---- the console -------------------------------------------------------------------------------------------------------

## A keyboard and a small screen on the desk's middle, its glass dark until a run is under way; then it shows the run's
## own progress line (`lead_detail`, else its state in words). The slip (stamped at the press) lies on the platen.
func build_console() -> void:
	console = Node3D.new()
	console.name = "BuilderConsole"
	room.add_child(console)
	var m := InteriorMesh.new()
	var frame := Hall.DESK_XFORM
	m.box("steel", KEYS_LOCAL + Vector3(-0.21, -0.015, -0.07), KEYS_LOCAL + Vector3(0.21, -0.003, 0.07), frame)
	var x := -0.19
	while x < 0.18:
		for row in 3:
			var z := -0.045 + row * 0.035
			m.box("graphite", KEYS_LOCAL + Vector3(x, -0.003, z - 0.013), KEYS_LOCAL + Vector3(x + 0.026, 0.005, z + 0.013), frame)
		x += 0.032
	# The screen's stand and its frame, tipped back a little.
	m.box("graphite", Vector3(SCREEN_LOCAL.x - 0.02, Hall.BENCH_TOP, SCREEN_LOCAL.z + 0.03), Vector3(SCREEN_LOCAL.x + 0.02, SCREEN_LOCAL.y - 0.1, SCREEN_LOCAL.z + 0.06), frame)
	var tilt := frame * Transform3D(Basis(Vector3.RIGHT, 0.2), SCREEN_LOCAL)
	m.box("steel", Vector3(-0.24, -0.15, -0.01), Vector3(0.24, 0.15, 0.02), tilt)
	m.commit(console, "Console")
	var paper := InteriorMesh.new()
	paper.box("paper", SLIP + Vector3(-0.075, 0.0, -0.105), SLIP + Vector3(0.075, 0.002, 0.105))
	slip = paper.commit(console, "Slip", false)
	slip.visible = false
	var glass_mesh := InteriorMesh.new()
	glass_mesh.box("card", Vector3(-0.225, -0.135, -0.012), Vector3(0.225, 0.135, -0.01), tilt)
	var glass: MeshInstance3D = glass_mesh.commit(console, "ConsoleGlass", false)
	console_glow = Kit.emissive(Color(0.16, 0.22, 0.24), 0.0, Color(0.03, 0.035, 0.04))
	glass.material_override = console_glow
	console_text = Label3D.new()
	console_text.name = "ConsoleLine"
	console_text.transform = tilt * Transform3D(Basis(Vector3.UP, PI), Vector3(0.0, 0.0, -0.014))
	console_text.pixel_size = 0.0007
	console_text.font_size = 32
	console_text.width = 600.0
	console_text.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	console_text.modulate = Color(0.88, 0.66, 0.36)
	console_text.outline_size = 0
	console_text.shaded = false
	console.add_child(console_text)
	show_console()

## The console's glass from the record: the run's progress line while it runs; dark otherwise (and offline).
func show_console() -> void:
	if console_text == null:
		return
	var current := run()
	var on := lead_state() in WORK_STATES
	var words := str(current.get("lead_detail", ""))
	if words == "":
		words = {"working": "Working on it", "delegating": "Handing out the work", "overseeing": "Watching the helpers",
			"reviewing": "Reviewing the change"}.get(lead_state(), "")
	var title := str(current.get("title", ""))
	var chat := chat_work()
	if not on and not chat.is_empty():
		# No run at work, but the conversation is using its tools: what the record says it is doing.
		on = true
		title = "Answering you"
		words = str(chat.get("label", "")) if str(chat.get("state", "")) == "tool" else "Reading what came back"
	console_text.text = ("%s\n%s" % [title.left(60), words.left(160)]) if on else ""
	console_glow.emission_energy_multiplier = 1.2 if on else 0.0
