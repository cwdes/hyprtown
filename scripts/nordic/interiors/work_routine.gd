extends Node
## An agent seen doing its work in its home, only while a record says the work is under way (2026-10-08; the model is
## DECISIONS 129's Mailman, scripts/nordic/interiors/post_routine.gd). A routine for one resident: residents.gd asks it
## every frame (`routines`, update()) whether it owns the body; it does while the records report work (due()) and while
## it is on its way into or out of it. The work itself is a walk to the work's place, maybe a seat, and a procedural
## pose of the hands (scripts/characters/work_pose.gd): typing at a keyboard, writing, leaning over a table, pointing
## at a screen. When the record says the work is over (or the server goes away) it stops where it is: the pose eases
## out, it gets up if it sat, and it goes back to its ordinary life (residents.gd's strolls and pauses).
##
## Each room's routine extends this with due() (the record) and work(mine) (what it does, in steps that each give up
## when `ticket` moves on). Nothing here reads a model's words or makes a record; everything it shows is drawn from what
## the Agora server reported.
const WorkPose = preload("res://scripts/characters/work_pose.gd")
const Sitter = preload("res://scripts/seating/sitter.gd")
const Synth = preload("res://scripts/nordic/interiors/work_sounds.gd")

## Whose routine it is (a contractor id).
var owner_id := ""
var world: Node3D
var room: Node3D
var residents: Node
var r  # its Resident (residents.gd), once seen
## Played even while residents are held still (tests, clips).
var force := false
## Whether the work loop runs, and its ticket (a new one abandons the old).
var working := false
var ticket := 0
## The seat it sits on at work (null standing), and the pose of its hands.
var seat: Node3D
var pose: SkeletonModifier3D
## What it is doing now, in a word ("" idle; "type", "write", "lean", "point", "walk", "book"…), for the tests and clips.
var doing := ""
## Its keyboard's quiet clicks (work_sounds.gd), heard only near it.
var clicks: Node3D
## The end of work it saw under way this session (DECISIONS 167): "done" (it pins its job card) or "failed" (a pause,
## slumped, where it is), "" for none. Only for a run or job seen running here: what had ended before the world
## connected is history. How many it has played (the tests).
var moment := ""
var moments := 0
var live_seen := {}
const JOB_LIVE := ["proposed", "running", "waiting", "paused"]
## How far from its job card it stands to pin it (metres: a pinned card, and one laid on a table from its edge).
const PIN_REACH := 0.5
const PIN_REACH_TABLE := 0.75
const JOB_FAILED := ["failed", "stuck", "out_of_limits"]
## The run phases' words when a record carries no `phase` (runs.py phase_of(): an older server's).
const STATE_PHASES := {"working": "write", "reviewing": "read", "delegating": "delegate", "overseeing": "oversee",
	"waiting": "wait", "needs_you": "wait"}

func setup_routine(owner_world: Node3D, home: Node3D, contractor_id: String) -> void:
	world = owner_world
	room = home
	owner_id = contractor_id
	residents = world.get("residents")
	if residents == null:
		return
	residents.routines[owner_id] = self
	world.sidecar.state_changed.connect(func(_state: String, _detail: String): changed())
	if world.sidecar.has_signal("activity_changed"):
		world.sidecar.activity_changed.connect(func(_activity): changed())
	world.sidecar.run_changed.connect(func(run: Dictionary): on_run_ended(run))
	if world.sidecar.has_signal("jobs_changed"):
		world.sidecar.jobs_changed.connect(func(jobs: Dictionary): on_jobs_ended(jobs))

func resident():
	return residents.residents.get(owner_id) if residents else null

func enabled() -> bool:
	return force or not residents.still

## Whether the records say the work is under way now (each routine's own record, and chat_due()). Never true offline.
func due() -> bool:
	return chat_due()

## Its conversation turn using its tools, as the server reports it (sidecar activity.py; {} otherwise and offline):
## `action` ("search", "read", "note", "mail", "status", "propose"...) says what, `state` "tool" while a call runs and
## "thinking" between calls.
func chat_work() -> Dictionary:
	if world == null or world.sidecar == null or not world.sidecar.has_method("chat_work"):
		return {}
	return world.sidecar.chat_work(owner_id)

## The owner's own conversation has it working: it goes to its work even while they talk with it (the talk is what
## asked for the work), and keeps at it rather than waiting for them.
func chat_due() -> bool:
	return not chat_work().is_empty()

## A run of its own seen running, then finished: done or failed (cancelled by the owner is neither).
func on_run_ended(run: Dictionary) -> void:
	if str(run.get("contractor_id", "")) != owner_id:
		return
	var key := "run:" + str(run.get("id", ""))
	var status := str(run.get("status", ""))
	if status == "running":
		live_seen[key] = true
	elif live_seen.has(key):
		live_seen.erase(key)
		end_with({"completed": "done", "failed": "failed", "interrupted": "failed"}.get(status, ""))

## A job of its own seen live, then ended: done, or stuck/failed/out of limits.
func on_jobs_ended(jobs: Dictionary) -> void:
	for item in jobs.get("items", []):
		if not item is Dictionary or str(item.get("agent_id", "")) != owner_id:
			continue
		var key := "job:" + str(item.get("id", ""))
		var state := str(item.get("state", ""))
		if state in JOB_LIVE:
			live_seen[key] = true
		elif live_seen.has(key):
			live_seen.erase(key)
			end_with("done" if state == "done" else ("failed" if state in JOB_FAILED else ""))

func end_with(kind: String) -> void:
	if kind == "" or world == null or not world.sidecar.is_ready():
		return
	moment = kind
	if working and not due():
		stop_work()

## Whether a moment waits to be played (each routine's due() includes it).
func moment_due() -> bool:
	return moment != "" and world != null and world.sidecar.is_ready()

## The run's phase (runs.py `phase`, or from its state for a record without one).
static func phase_of(run: Dictionary) -> String:
	var phase := str(run.get("phase", ""))
	return phase if phase != "" else str(STATE_PHASES.get(str(run.get("lead_state", "")), ""))

## The moment played: "done", to the home's job card and a hand up pinning it; "failed", a pause where it is, slumped,
## the head down (seated at a desk it slumps there). False when abandoned.
func play_moment(mine: int) -> bool:
	var kind := moment
	moment = ""
	moments += 1
	if kind == "failed":
		var ahead: Vector3 = r.body.global_position + Vector3(sin(r.body.global_rotation.y), 0.0, cos(r.body.global_rotation.y)) * 0.9
		work_pose("slump", ahead + Vector3(0.0, 0.2 if seat == null else 0.7, 0.0))
		doing = "slump"
		return await seconds(5.0, mine)
	var card := job_card()
	if card == null or not card.visible:
		return ticket == mine
	if seat != null and not await rise(mine):
		return false
	var face: Vector3 = card.global_basis.z.normalized()
	# Close enough to put a hand on it (2026-10-10: it pointed from 0.8 m off, the hand never reaching the card).
	var reach := PIN_REACH
	var laid_flat := absf(face.y) > 0.7
	if laid_flat:
		# A card laid on a table: from where its words stand upright, at the table's edge.
		face = -card.global_basis.y.normalized()
		reach = PIN_REACH_TABLE
	var stand: Vector3 = card.global_position + Vector3(face.x, 0.0, face.z).normalized() * reach
	stand.y = r.body.global_position.y
	if not await walk_to(stand, atan2(-face.x, -face.z), mine):
		return false
	var spot: Vector3 = card.global_position
	# The hand on the card, the pin pressed home with the fingertips (a laid card: the palm down on it).
	work_pose("reach", Vector3.INF, [spot], spot, 0.6)
	pose.reach_palm = Vector3.ZERO if laid_flat else -face
	doing = "pin"
	return await seconds(2.4, mine)

## The home's job card (interiors.gd job_cards), or null.
func job_card() -> Node3D:
	var interiors = world.get("interiors") if world != null else null
	if interiors == null:
		return null
	for building in interiors.job_cards:
		var card: Node3D = interiors.job_cards[building]
		if is_instance_valid(card) and str(card.get("agent_id")) == owner_id:
			return card
	return null

## The records changed: work starts on the next frame if it is due; if it isn't any more, it stops where it is.
func changed() -> void:
	scan_endings()
	if working and not due():
		stop_work()

## Whether its newest run or a job of its own has just ended (whichever record's signal came first): the moment set
## before deciding the work is over, so the routine plays it rather than winding down first.
func scan_endings() -> void:
	if world == null or world.sidecar == null:
		return
	var newest: Dictionary = world.sidecar.latest_run(owner_id)
	if not newest.is_empty():
		on_run_ended(newest)
	var jobs = world.sidecar.get("jobs")
	if jobs is Dictionary:
		on_jobs_ended(jobs)

# ---- residents.gd's hook -----------------------------------------------------------------------------------------------

## Every frame from residents.gd: true while this owns the body (at work, or on its way to it).
func update(res, _delta: float, _near: bool, talking: bool) -> bool:
	r = res
	if not enabled():
		return false
	if working:
		return true
	if due() and (not talking or chat_due()) and (res.state in ["pause", "stroll", "rest", "work"] or (res.state == "attend" and res.greet_timer <= 0.0)):
		start()
		return true
	return false

func start() -> void:
	working = true
	ticket += 1
	var mine := ticket
	r.state = "busy"
	r.ticket += 1  # whatever residents.gd had it walking to is over
	if r.sitter != null and r.sitter.phase != "standing" and seat == null:
		# Sitting on a bench at home: up first (residents.gd's stood_up frees the bench).
		r.sitter.rise()
		while r.sitter.phase != "standing":
			await get_tree().process_frame
			if ticket != mine:
				return
	r.walker.stop()
	await work(mine)
	if ticket != mine:
		return
	await wind_down(mine)

## What it does at work, step by step while due() (each routine's own). Returns when the work is over or abandoned.
func work(_mine: int) -> void:
	pass

## The work is over: the pose eases out, it gets up if it sat, and after a moment it goes back to its own life.
func wind_down(mine: int) -> void:
	unpose()
	if seat != null:
		await rise(mine)
	if ticket != mine:
		return
	working = false
	doing = ""
	r.walker.rest_activity = "idle"
	r.gaze = r.body.global_rotation.y
	residents.pause(r, randf_range(3.0, 7.0))

## Offline, or the record says the work is over: it stops where it is (abandoning the step it was on) and winds down.
func stop_work() -> void:
	if not working:
		return
	ticket += 1
	var mine := ticket
	if r != null and is_instance_valid(r.body):
		r.walker.stop()
		await wind_down(mine)
	else:
		working = false

## Coming to find the owner (residents.gd begin_find, scripts/finds.gd) takes the body: the work is put down where it
## is (the pose eases out; begin_find gets it up from a seat). The record still says what it says, so once the find is
## over and it pauses, update() takes the work up again.
func yield_body() -> void:
	ticket += 1
	working = false
	doing = ""
	unpose()
	seat = null

# ---- steps -------------------------------------------------------------------------------------------------------------

## Waits `length` seconds of game time; false if the work was abandoned meanwhile. While the owner talks with it, the
## hands rest and it waits for them.
func seconds(length: float, mine: int) -> bool:
	var left := length
	while left > 0.0:
		await get_tree().process_frame
		if ticket != mine or r == null or not is_instance_valid(r.body):
			return false
		if residents.talking_to(owner_id) and not chat_due():
			var kept: String = pose.mode if pose != null else ""
			if pose != null:
				pose.mode = ""
			while residents.talking_to(owner_id) and not chat_due():
				await get_tree().process_frame
				if ticket != mine:
					return false
			if pose != null:
				pose.mode = kept
			continue
		left -= get_process_delta_time()
	return ticket == mine

## Walks to `point` (world), arriving facing `yaw` (radians, as walker.face_yaw; NAN keeps the way it walked). False when
## abandoned. The pose is put away first (hands down to walk).
func walk_to(point: Vector3, yaw: float, mine: int) -> bool:
	var flat: Vector3 = r.body.global_position - point
	flat.y = 0.0
	if flat.length() < 0.35:
		# Already there: it only turns (the hands keep at what they were doing until the next pose).
		if not is_nan(yaw):
			r.walker.face_yaw(yaw)
		return ticket == mine
	unpose()
	var done := [false, false]
	doing = "walk"
	r.walker.go_to(point, func(reached: bool):
		done[0] = true
		done[1] = reached, false, true, yaw)
	# A walk that never arrives (a spot the walkers' mesh can't reach) is given up where it is after a while.
	var limit: float = 10.0 + r.body.global_position.distance_to(point) / maxf(r.walker.walk_speed, 0.5) * 2.0
	while not done[0]:
		await get_tree().process_frame
		if ticket != mine:
			return false
		limit -= get_process_delta_time()
		if limit <= 0.0:
			r.walker.stop()
			break
		if residents.talking_to(owner_id) and not chat_due():
			r.walker.stop()
			r.walker.face(world.player.global_position)
			while residents.talking_to(owner_id) and not chat_due():
				await get_tree().process_frame
				if ticket != mine:
					return false
			r.walker.go_to(point, func(reached: bool):
				done[0] = true
				done[1] = reached, false, true, yaw)
	if not is_nan(yaw):
		r.walker.face_yaw(yaw)
		if not await seconds(0.35, mine):
			return false
	return ticket == mine

## Sits down on `chair` (claimed; false if someone else has it or the walk there failed). Walks to the floor in front of
## it first.
func sit_on(chair: Node3D, mine: int) -> bool:
	if chair == null or not is_instance_valid(chair) or not chair.is_free() and chair.occupant != r.body:
		return false
	var seating = world.get("seating")
	var spot: Vector3 = chair.floor_point() + chair.forward() * 0.45
	if seating != null and seating.has_method("stand_spots"):
		spot = seating.stand_spots(chair, chair.forward())[0]
	var facing := atan2(chair.forward().x, chair.forward().z)
	if not await walk_to(spot, facing, mine):
		return false
	if not chair.claim(r.body):
		return false
	if r.sitter == null:
		r.sitter = Sitter.attach(r.body)
		r.sitter.risen.connect(func(): residents.stood_up(r))
	seat = chair
	r.seat = chair
	r.walker.stop()
	r.walker.set_process(false)
	r.walker.rest_activity = "sit"
	r.sitter.sit(chair)
	doing = "sit"
	while r.sitter.phase == "sitting":
		await get_tree().process_frame
		if ticket != mine:
			return false
	return ticket == mine

## Gets up (the seat freed by residents.gd's stood_up). Waits for the motion; false when abandoned.
func rise(mine: int) -> bool:
	unpose()
	if r.sitter != null and r.sitter.phase in ["seated", "sitting"]:
		r.sitter.rise()
	seat = null
	while r.sitter != null and r.sitter.phase == "rising":
		await get_tree().process_frame
		if ticket != mine:
			return false
	return ticket == mine

## The hands at work: `mode` (work_pose.gd MODES) at `desk`, looking at `looks`, pointing at (or reaching for) `aim`,
## the mouse (for "scroll") at `mouse`. What the right hand holds follows the mode (work_pose.gd `tool`).
func work_pose(mode: String, desk: Vector3, looks: Array = [], aim := Vector3.INF, lean := 0.0, mouse := Vector3.INF) -> void:
	if pose == null or not is_instance_valid(pose):
		pose = WorkPose.on(r.body)
		if pose == null:
			return
		pose.tapped.connect(func(_side: int): click())
	pose.desk = desk
	pose.looks = looks
	pose.aim = aim
	pose.lean_in = lean
	pose.tool = "auto"
	pose.reach_palm = Vector3.ZERO
	pose.step_on = Vector3.ZERO
	pose.mouse_at = mouse
	pose.mode = mode
	doing = mode

func unpose() -> void:
	if pose != null and is_instance_valid(pose):
		pose.mode = ""

## A key's click at the keyboard, quiet, and only if the owner is near (work_sounds.gd).
func click() -> void:
	if clicks != null and is_instance_valid(clicks) and clicks.has_method("click"):
		clicks.click()

## A point in the room's frame, in the world.
func at(local: Vector3) -> Vector3:
	return room.global_transform * local

## A way to face in the room's frame (radians about Y, 0 facing the room's +Z), as a world yaw.
func yaw(local: float) -> float:
	return room.global_rotation.y + local
