extends Node
## The Mailman at home in the post (usability fix 17, DECISIONS 129): he lives inside, not on the deck, and what he does
## there is either a calm resident's idle or the mail desk's own records played out in the room, never work the desk
## didn't report.
##
## Idle (residents.gd calls stroll() when a pause at a spot is over): behind the sorting table, by the pigeonholes,
## at the stamp desk by the west glass, or at the front glass with his mug (he takes it from the table behind him, and
## puts it back before anything else). Pauses, looking about and greeting you are residents.gd's, as for everyone.
##
## Working, only from the records (sidecar mail.py snapshot):
##   - while the desk reports a check under way (status "checking": reading, sorting) he stands at the table's end
##     where new letters come, and waits; while the step it reports is recording public-records cases (status `step`
##     "foia", mail.py check_step) he stands at the stamp desk and writes (scripts/characters/work_pose.gd "write": the
##     pen hand moving along a line, the other holding the sheet down, the sheet on the desk only then);
##   - when a check reports what it sorted (`sorted`: each message's number and label, never a word of the mail), seen
##     this session and at most FRESH seconds old, those letters lie in a pile at the table's end and he files them,
##     one motion per letter: takes it from the pile, reads it, and puts it in its bay's next hole. The room's counts
##     are the record's less what he hasn't filed yet (correspondent_post.gd set_held), so they catch up letter by
##     letter and match the record when he is done.
##   - while his conversation turn is using its tools (sidecar activity.py: the owner asked him something and he is
##     reading the mail's records, a letter, or drafting a tidy-up), even while the owner talks with him: for reading
##     he stands behind the sorting table with a letter in his hand, reading it (the "hold" clip); for a tidy-up he
##     writes at the stamp desk; between calls he stays at it; when the turn ends he goes back;
##   - offline, the work stops where it is, the room shows the record as its own rules say, and he goes back to idling;
##     what was sorted before the world connected, or longer ago than FRESH, is never played.
## A big batch is played quicker (TEMPO_AT), never skipped: every letter gets its motion.
## The end of a job or an errand (DECISIONS 167's moment, his since DECISIONS 172), only for one he was seen at this
## session: a job or run of his own seen live that ends done, or his errand (the records delivery he carried to the Lab)
## seen on foot that the Lab accepted, and once he is free he goes to the stamp desk, stamps a slip for it and pins it to
## his job card on the pigeonholes (no card showing: he files it in the Important bay); one that failed or went stuck,
## five seconds slumped where he is while the card says STUCK. Declined, cancelled, or ended before the world connected:
## nothing. The records' own work comes first: a check or a sort arriving puts the moment down.
## While you talk with him (his page open) he stops and faces you, and carries on once you are done.
##
## He never walks through the furniture: the walkers' mesh is rebaked at load with the room's furniture in it
## (scripts/nordic/navigation.gd refine(), DECISIONS 132), so each walk is one walk round the table and the chairs to
## the spot, in through the door from outside, arriving facing the spot's way (scripts/walker.gd). Until that rebake is
## in (the first second after the world loads), the way round the table is RING's legs, as before.
const Walker = preload("res://scripts/walker.gd")
const WorkPose = preload("res://scripts/characters/work_pose.gd")
const InteriorMesh = preload("res://scripts/nordic/interiors/interior_mesh.gd")
const Post = preload("res://scripts/nordic/interiors/correspondent_post.gd")

const OWNER := "correspondent"
## A sort is played if the world saw it arrive, at most this many seconds after the desk recorded it.
const FRESH := 180.0
## The way round the sorting table, as a loop in the post's frame (x, z): behind it (between the table and the
## pigeonholes), down its west end, along its front, up its east end. Every walk inside goes along it.
const RING := [Vector2(2.3, 1.6), Vector2(-2.25, 1.6), Vector2(-1.85, -1.45), Vector2(2.3, -1.45)]
## Spots in the post's frame: where he stands (x, z), which way he faces (degrees about Y, 0 toward the pigeonhole wall)
## and where the spot joins RING (null: the spot is on the ring itself).
const SPOTS := {
	"desk": [Vector2(0.0, 1.6), 180.0, null],
	"pile": [Vector2(1.18, 1.22), 180.0, Vector2(1.18, 1.6)],
	"mug": [Vector2(-0.9, 1.6), 180.0, null],
	"stamp": [Vector2(-2.47, -2.12), -90.0, Vector2(-1.85, -1.45)],
	"window": [Vector2(0.4, -3.2), 180.0, Vector2(0.4, -1.45)],
	"door": [Vector2(1.66, -3.3), 180.0, Vector2(1.66, -1.45)],
}
## Where he writes at the stamp desk (the post's frame: on its top before him at the "stamp" spot), and the steps of a
## check that are written up there (mail.py check_step).
const WRITE_AT := Vector3(-2.93, 0.812, -2.0)
## The slip under the stamp, on the desk before the stamp.
const SLIP_AT := Vector3(-2.95, 0.812, -2.36)
const WRITING_STEPS := ["foia"]
## Before a bay he stands this far from the wall's face.
const HOLE_Z := 2.86
## For a hole higher than he reaches from the floor he files from the kick step (correspondent_post.gd STEP_*): he
## stands behind it, this far from its middle, and steps up on to it. His reach is this share of his arm's length.
const STEP_BACK := 0.3
const STEP_STAND_Z := Post.STEP_PARK.z - STEP_BACK
const REACH_SHARE := 0.95
## The library ladder's foot leans out at this x (the post's frame): he stands this far either side of it.
const LADDER_X := -0.6
const LADDER_CLEAR := 0.45
## The hand goes to a hole this far below its middle (just over its bottom board).
const HOLE_LIP := -0.07
## Seconds of each motion at tempo 1: taking a letter, reading it, stamping, filing; and when in it the thing moves.
## (Each reach long enough for the hand to get there: 2026-10-10, the clips' motions took the letter from the air beside
## the pile and filed it at waist height in front of the wall.)
const PICK := 1.1
const PICK_AT := 0.62
const READ := 1.5
const FILE := 1.3
const FILE_AT := 0.8
const STAMP := 1.5
const STAMP_AT := 0.95
## Where he holds a letter to read it: this far before his chest, this high, a little to his right.
const READING_HOLD := Vector3(-0.06, 1.2, 0.27)
## A batch of more than TEMPO_AT[0] letters is played quicker, up to TEMPO_AT[1] times.
const TEMPO_AT := Vector2(6.0, 2.2)
## His pace about the room (m/s), quicker with the tempo, and every walker's own pace (scripts/walker.gd) after.
const WALK := 1.15
const BASE_WALK := 1.25
## Idle spots and how often each is chosen.
const IDLE := {"desk": 3.0, "holes": 2.5, "window": 2.5, "stamp": 2.0}
const CATEGORIES := ["important", "later", "promotions"]

var world: Node3D
var room: Node3D
var residents: Node
var r  # the Mailman's Resident (residents.gd), once adopted
## Played even while residents are held still (tests, clips).
var force := false
## Multiplies the tempo (tests play a batch quickly).
var speed := 1.0

## Sorts seen this session (id -> true): each is played at most once.
var seen := {}
## What is left to play: {uid, category}.
var queue: Array[Dictionary] = []
## Whether the work loop / an idle errand is running, and its ticket (a new one abandons the old).
var working := false
var errand := false
var ticket := 0
var holding := ""            # "", "letter", "mug"
var hand: Node3D
var in_hand: Node3D
var tempo := 1.0
## Motions played since the world opened, for the tests: {"pick", "read", "file"} -> count, and the categories filed
## in order.
var played := {"pick": 0, "read": 0, "file": 0}
## Seconds spent at his conversation's work this session (the tests).
var chat_seconds := 0.0
## The end of work he was seen at (see the header): "done", "failed" or "" waiting to be played; how many he has played,
## and what he is doing in it ("stamp", "pin", "file", "slump"; the tests); the jobs, runs and errands seen live.
var moment := ""
var moments := 0
var doing := ""
var live_seen := {}
const JOB_LIVE := ["proposed", "running", "waiting", "paused"]
const JOB_FAILED := ["failed", "stuck", "out_of_limits"]
const ERRAND_LIVE := ["queued", "walking", "talking"]
var filed: Array[String] = []

func setup(owner_world: Node3D, post_room: Node3D) -> void:
	world = owner_world
	room = post_room
	residents = world.get("residents")
	if residents == null:
		return
	residents.routines[OWNER] = self
	world.sidecar.mail_changed.connect(func(_mail: Dictionary): on_mail())
	world.sidecar.state_changed.connect(func(_state: String, _detail: String): on_mail())
	if world.sidecar.has_signal("activity_changed"):
		world.sidecar.activity_changed.connect(func(_activity): on_chat())
	world.sidecar.run_changed.connect(on_run_ended)
	if world.sidecar.has_signal("jobs_changed"):
		world.sidecar.jobs_changed.connect(on_jobs_ended)
	if world.sidecar.has_signal("errands_changed"):
		world.sidecar.errands_changed.connect(on_errands_ended)
	# What the desk last sorted before the world opened is history: never played.
	var record: Dictionary = world.sidecar.mail.get("sorted", {})
	if str(record.get("id", "")) != "":
		seen[str(record["id"])] = true

func resident():
	return residents.residents.get(OWNER) if residents else null

## Held still (captures, most tests) unless forced.
func enabled() -> bool:
	return force or not residents.still

# ---- the records ------------------------------------------------------------------------------------------------------

func on_mail() -> void:
	if not world.sidecar.is_ready():
		stop_work()
		return
	var record: Dictionary = world.sidecar.mail.get("sorted", {})
	var id := str(record.get("id", ""))
	if id == "" or seen.has(id):
		return
	seen[id] = true
	if not fresh(str(record.get("at", ""))):
		return
	for item in record.get("items", []):
		var category := str(item.get("category", ""))
		if category in CATEGORIES:
			queue.append({"uid": int(item.get("uid", 0)), "category": category})
	update_held()

## A run of his own seen running, then finished: done or failed (cancelled by the owner is neither).
func on_run_ended(run: Dictionary) -> void:
	if str(run.get("contractor_id", "")) != OWNER:
		return
	var key := "run:" + str(run.get("id", ""))
	var status := str(run.get("status", ""))
	if status == "running":
		live_seen[key] = true
	elif live_seen.has(key):
		live_seen.erase(key)
		end_with({"completed": "done", "failed": "failed", "interrupted": "failed"}.get(status, ""))

## A job of his own seen live, then ended: done, or stuck / failed / out of limits.
func on_jobs_ended(jobs: Dictionary) -> void:
	for item in jobs.get("items", []):
		if not item is Dictionary or str(item.get("agent_id", "")) != OWNER:
			continue
		var key := "job:" + str(item.get("id", ""))
		var state := str(item.get("state", ""))
		if state in JOB_LIVE:
			live_seen[key] = true
		elif live_seen.has(key):
			live_seen.erase(key)
			end_with("done" if state == "done" else ("failed" if state in JOB_FAILED else ""))

## His errand (errands.py: he is its `from`) seen on foot, then past it: accepted (or further) is done, stuck failed,
## declined nothing.
func on_errands_ended(report: Dictionary) -> void:
	for item in report.get("items", []):
		if not item is Dictionary or str(item.get("from", "")) != OWNER:
			continue
		var key := "errand:" + str(item.get("id", ""))
		var state := str(item.get("state", ""))
		if state in ERRAND_LIVE:
			live_seen[key] = true
		elif live_seen.has(key):
			live_seen.erase(key)
			end_with("done" if state in ["accepted", "working", "done"] else ("failed" if state == "stuck" else ""))

func end_with(kind: String) -> void:
	if kind != "" and world.sidecar.is_ready():
		moment = kind

func moment_due() -> bool:
	return moment != "" and world.sidecar.is_ready()

## Within FRESH seconds of now (the server writes UTC times with an offset).
static func fresh(at: String) -> bool:
	if at.length() < 19:
		return false
	var age := Time.get_unix_time_from_system() - Time.get_unix_time_from_datetime_string(at.left(19))
	return age >= -FRESH and age <= FRESH

## The room shows the record less what isn't filed yet: the letters still queued.
func update_held() -> void:
	var counts := {"important": 0, "later": 0, "promotions": 0}
	var pile := 0
	for item in queue:
		counts[item["category"]] += 1
		if not item.get("picked", false):
			pile += 1
	room.set_held(counts, pile)

## Offline (or the world going away): the work stops where it is, and nothing is held back any more.
func stop_work() -> void:
	queue.clear()
	if working:
		ticket += 1
		working = false
		drop_hand()
		write(false)
		var res = resident()
		if res and res.state == "mail":
			residents.pause(res, randf_range(3.0, 6.0))
	update_held()

## His conversation turn using its tools (sidecar activity.py), as the server reports it; {} otherwise and offline.
func chat_work() -> Dictionary:
	if world == null or not world.sidecar.has_method("chat_work"):
		return {}
	return world.sidecar.chat_work(OWNER)

func chat_due() -> bool:
	return not chat_work().is_empty()

## Where his conversation's work is done: "read" (a letter in hand behind the table) or "write" (the stamp desk), the
## last call's while he is between calls.
var chat_place := ""

func on_chat() -> void:
	var chat := chat_work()
	if chat.is_empty():
		chat_place = ""
		return
	if str(chat.get("state", "")) == "tool":
		chat_place = "write" if str(chat.get("action", "")) == "sort" else "read"
	elif chat_place == "":
		chat_place = "read"

## Coming to find the owner (residents.gd begin_find, scripts/finds.gd) takes him: the filing (or an idle walk) is put
## down where it is, what he held with it. The sort's queue stays, so once he is back and pauses he files the rest.
func yield_body() -> void:
	ticket += 1
	working = false
	errand = false
	doing = ""
	drop_hand()
	write(false)
	tempo = 1.0

func checking() -> bool:
	return world.sidecar.is_ready() and str(world.sidecar.mail.get("status", {}).get("state", "")) == "checking"

## The check is at a step he writes up at the stamp desk (public-records cases).
func writing_step() -> bool:
	return checking() and str(world.sidecar.mail.get("status", {}).get("step", "")) in WRITING_STEPS

var pose: SkeletonModifier3D
var sheet: Node3D
## How long he has written this session (the tests).
var written := 0.0

## Writing at the stamp desk, or not: the hands' pose and the sheet under them.
func write(on: bool) -> void:
	if on and (pose == null or not is_instance_valid(pose)):
		pose = WorkPose.on(r.body)
	if pose != null and is_instance_valid(pose):
		pose.desk = room.global_transform * WRITE_AT
		pose.looks = [room.global_transform * WRITE_AT]
		pose.aim = Vector3.INF
		pose.tool = "auto"
		pose.mode = "write" if on else ""
	if on and sheet == null:
		var m := InteriorMesh.new()
		m.box("paper", Vector3(-0.105, 0.0, -0.15), Vector3(0.105, 0.002, 0.15))
		sheet = Node3D.new()
		sheet.name = "WritingSheet"
		sheet.transform = Transform3D(Basis(Vector3.UP, 0.15), WRITE_AT + Vector3(0.0, 0.0, 0.02))
		room.add_child(sheet)
		m.commit(sheet, "Sheet")
	if sheet != null:
		sheet.visible = on

# ---- residents.gd's hooks ----------------------------------------------------------------------------------------------

## Every frame from residents.gd: true while this owns him (working, or on one of its walks).
func update(res, _delta: float, near: bool, talking: bool) -> bool:
	r = res
	if not enabled():
		return false
	if (working or errand) and talking and not chat_due():
		# His page is open: he stops and faces you; the work waits for you (unless the talk asked for the work).
		res.walker.stop()
		res.walker.face(world.player.global_position)
		res.walker.rest_activity = "idle"
		return true
	var due := not queue.is_empty() or checking() or chat_due()
	if working or (errand and not due):
		return true
	if due and (not talking or chat_due()) and (res.state in ["pause", "stroll"] or errand or (res.state == "attend" and res.greet_timer <= 0.0)):
		# The records come first: an idle walk (or a job's end) is given up where it is (the mug goes back before the work).
		errand = false
		doing = ""
		work()
		return true
	if moment_due() and not talking and (res.state in ["pause", "stroll"] or (res.state == "attend" and res.greet_timer <= 0.0)):
		play_moment()
		return true
	if residents.still and res.state == "pause" and not near and not talking:
		# Everyone else is held still (a test or a clip forcing this one): its own pauses run here.
		res.timer -= _delta
		if res.timer <= 0.0:
			idle_errand()
			return true
	return false

## residents.gd: a pause is over; he goes on to another idle spot (by the ways round the furniture).
func stroll(res) -> void:
	r = res
	if not enabled() or errand or working:
		return
	idle_errand()

# ---- the end of a job or an errand -------------------------------------------------------------------------------------

## The moment (see the header), played as an idle walk is: anything the records ask for puts it down.
func play_moment() -> void:
	var kind := moment
	moment = ""
	moments += 1
	errand = true
	ticket += 1
	var mine := ticket
	r.state = "stroll"
	r.ticket += 1
	r.walker.stop()
	tempo = 1.0
	if kind == "failed":
		drop_hand()
		var facing: float = r.body.global_rotation.y
		var ahead: Vector3 = r.body.global_position + Vector3(sin(facing), 0.7, cos(facing)) * Vector3(0.9, 1.0, 0.9)
		hands("slump", ahead)
		doing = "slump"
		await seconds(5.0, mine)
		hands("", ahead)
	elif await finish_slip(mine):
		await seconds(0.6, mine)
	if ticket != mine:
		return
	errand = false
	doing = ""
	r.walker.rest_activity = "idle"
	residents.pause(r, randf_range(3.0, 6.0))

## Done: a slip stamped at the stamp desk, then pinned to his job card (or filed in the Important bay). False when
## abandoned.
func finish_slip(mine: int) -> bool:
	if holding == "mug" and not await put_mug_back(mine):
		return false
	if not await walk_to("stamp", mine):
		return false
	doing = "stamp"
	if not await stamp_slip(mine, func(): take("letter", true)):
		return false
	var card := job_card()
	if card != null and card.visible:
		var at: Vector3 = room.global_transform.affine_inverse() * card.global_position
		var x := clampf(at.x, RING[1].x + 0.1, RING[0].x - 0.1)
		if not await walk_along(route(local_position(), Vector2(x, HOLE_Z), Vector2(clampf(x, RING[1].x, RING[0].x), RING[0].y)), 0.0, mine):
			return false
		doing = "pin"
		var spot: Vector3 = card.global_position + Vector3(0.0, 0.1, 0.0)
		hands("reach", spot)
		pose.reach_palm = -card.global_basis.z.normalized()
		var ok := await seconds(0.9, mine)
		if ok:
			let_go(spot)
			ok = await seconds(1.0, mine)
		hands("", spot)
		return ok
	doing = "file"
	return await file_into("important", mine, func(): let_go(room.global_transform * room.next_cell("important")))

## The hands' pose (work_pose.gd): "point" at `at`, "slump" over it, "" eased out.
func hands(mode: String, at: Vector3) -> void:
	if mode != "" and (pose == null or not is_instance_valid(pose)):
		pose = WorkPose.on(r.body)
	if pose == null or not is_instance_valid(pose):
		return
	pose.desk = at if mode != "reach" else Vector3.INF
	pose.looks = [at]
	pose.aim = at if mode in ["point", "reach"] else Vector3.INF
	pose.tool = "auto"
	pose.reach_palm = Vector3.ZERO
	pose.step_on = Vector3.ZERO
	pose.mode = mode

## His job card on the pigeonholes (interiors.gd job_cards), or null.
func job_card() -> Node3D:
	var interiors = world.get("interiors")
	if interiors == null:
		return null
	var card = interiors.job_cards.get("correspondent_post")
	return card if card != null and is_instance_valid(card) else null

# ---- the work ----------------------------------------------------------------------------------------------------------

func work() -> void:
	working = true
	ticket += 1
	var mine := ticket
	r.state = "mail"
	r.ticket += 1  # whatever residents.gd had him walking to is over
	r.walker.stop()
	if holding == "mug" and not await put_mug_back(mine):
		return
	while ticket == mine:
		if queue.is_empty() and chat_due() and not checking():
			# Answering the owner with his tools: reading behind the table, or writing at the stamp desk.
			on_chat()
			if chat_place == "write":
				if holding == "letter":
					drop_hand()
				if not await walk_to("stamp", mine):
					write(false)
					return
				write(true)
				r.walker.rest_activity = "idle"
			else:
				write(false)
				if not await walk_to("desk", mine):
					return
				if holding != "letter":
					take("letter")
				read_letter(true)
			# Not seconds(): that waits while you talk with him, and here the talk is what asked for the work.
			var left := 0.5
			while left > 0.0 and ticket == mine:
				await get_tree().process_frame
				left -= get_process_delta_time()
			chat_seconds += 0.5
			continue
		if holding == "letter" and queue.is_empty():
			read_letter(false)
			drop_hand()
			r.walker.rest_activity = "idle"
		if queue.is_empty():
			if writing_step():
				# The desk is recording public-records mail: he writes it up at the stamp desk.
				if not await walk_to("stamp", mine):
					write(false)
					return
				write(true)
				await seconds(0.5, mine)
				written += 0.5
				continue
			write(false)
			if checking():
				# The desk is reading: he waits at the table's end where the letters will come.
				if not await walk_to("pile", mine):
					return
				r.walker.rest_activity = "idle"
				await seconds(0.5, mine)
				continue
			break
		write(false)
		tempo = clampf(1.0 + (queue.size() - TEMPO_AT.x) / 10.0, 1.0, TEMPO_AT.y) * speed
		var item: Dictionary = queue[0]
		if not await play_item(item, mine):
			return
		queue.pop_front()
		update_held()
	if ticket != mine:
		return
	working = false
	r.walker.rest_activity = "idle"
	tempo = 1.0
	# Done: back behind the table for a moment.
	residents.pause(r, randf_range(4.0, 9.0))

## One letter: take it, read it, then its bay. False when abandoned.
func play_item(item: Dictionary, mine: int) -> bool:
	if not await walk_to("pile", mine):
		return false
	if not await reach(room.global_transform * (Post.PILE_AT + Vector3(0.0, 0.006 * mini(room.waiting, Post.PILE_MAX), 0.0)), Vector3.ZERO,
			PICK, PICK_AT, mine, func():
				item["picked"] = true
				update_held()
				take("letter")
				played["pick"] += 1):
		return false
	read_letter(true)
	var reading := await seconds(READ * 0.5 / maxf(tempo, 0.01), mine)
	played["read"] += 1
	if not reading or not await seconds(READ * 0.5 / maxf(tempo, 0.01), mine):
		read_letter(false)
		return false
	read_letter(false)
	var category: String = item["category"]
	return await file_into(category, mine, func():
		var into: Vector3 = room.global_transform * room.next_cell(category)
		played["file"] += 1
		filed.append(category)
		# The cell lights as the letter lands (the item is still first in the queue until the motion ends).
		let_go(into, func(): room.set_held(held_after(item), letters_left())))

## To the hole a letter of `category` goes in next and his hand on it: from the floor before it, or, for a hole higher
## than he reaches from there, from the kick step (kicked along the wall's foot to below the hole, stepped up on, and
## down from after). `at_moment` as the letter goes in. False when abandoned.
func file_into(category: String, mine: int, at_moment: Callable) -> bool:
	# The hand to the hole's front just over its bottom board, where a letter is slid in.
	var cell: Vector3 = room.next_cell(category) + Vector3(0.0, HOLE_LIP, 0.0)
	var x := stand_x(cell.x)
	var stepping := cell.y > floor_reach()
	if not stepping:
		if not await walk_along(route(local_position(), Vector2(x, HOLE_Z), Vector2(clampf(x, RING[1].x, RING[0].x), RING[0].y)), 0.0, mine):
			return false
		return await reach(room.global_transform * cell, room.global_basis * Vector3(0.0, 0.0, 1.0), FILE, FILE_AT, mine, at_moment)
	if not await kick_step_to(x, mine):
		return false
	# Up on to it (the pose steps; his feet stay on the step's tread), the hand to the hole, and down again. The step
	# is where he nudged it, before him (he stops where the walk lets him).
	var at := local_position()
	room.step.position = Vector3(at.x, 0.0, Post.STEP_PARK.z)
	var point: Vector3 = room.global_transform * cell
	# Square to the wall first (he came along it), then up.
	r.walker.face_yaw(room.global_rotation.y)
	var turning := 1.5
	while turning > 0.0 and absf(angle_difference(r.body.global_rotation.y, room.global_rotation.y)) > 0.06:
		if not await seconds(0.1, mine):
			return false
		turning -= 0.1
	if not await seconds(0.15, mine):
		return false
	hands("reach", point)
	pose.reach_palm = room.global_basis * Vector3(0.0, 0.0, 1.0)
	pose.tool = ""
	# Up first, the letter held before the chest (reach() then puts the hand to the hole): one does not reach for a
	# hole while stepping up.
	pose.aim = r.body.global_transform * Vector3(-0.15, 1.15, 0.3)
	pose.step_on = room.global_basis * Vector3(0.0, Post.STEP_HEIGHT, maxf(Post.STEP_PARK.z - at.y, 0.0))
	on_step = true
	var ok := await seconds(WorkPose.STEP_SECONDS * 0.7, mine)
	# Nearly up: the hand on its way to the hole as the trailing foot comes up.
	if ok and pose != null and is_instance_valid(pose):
		pose.aim = point
		ok = await seconds(WorkPose.STEP_SECONDS * 0.3, mine)
	if ok:
		ok = await reach(point, room.global_basis * Vector3(0.0, 0.0, 1.0), FILE, FILE_AT, mine, at_moment, false)
	if pose != null and is_instance_valid(pose):
		# Down: the hand comes back before the chest as the feet go back to the floor.
		pose.aim = r.body.global_transform * Vector3(-0.15, 1.15, 0.3)
		pose.step_on = Vector3.ZERO
	on_step = false
	var down := await seconds(WorkPose.STEP_SECONDS + 0.1, mine)
	hands("", point)
	if ok and down:
		stepped += 1
	return ok and down

## Where he stands along the wall to reach a hole at `x` (the post's frame): before it, inside the walk round the table
## and clear of the library ladder's foot.
func stand_x(x: float) -> float:
	x = clampf(x, RING[1].x + 0.1, RING[0].x - 0.1)
	if absf(x - LADDER_X) < LADDER_CLEAR:
		x = LADDER_X + LADDER_CLEAR * (1.0 if x >= LADDER_X else -1.0)
	return x

## How high (over the floor) his fingertips reach standing before the pigeonholes: his own shoulder's height and his
## arm's length (from his rig, so a taller or shorter body reaches as far as it really does), the wall this far ahead.
func floor_reach() -> float:
	var skeleton: Skeleton3D = r.body.get("skeleton")
	if skeleton == null:
		return 2.0
	var points := []
	for bone: String in ["DEF-upper_arm.R", "DEF-forearm.R", "DEF-hand.R", "DEF-f_middle.03.R"]:
		var id := skeleton.find_bone(bone)
		if id < 0:
			return 2.0
		points.append(skeleton.global_transform * skeleton.get_bone_global_rest(id).origin)
	var arm: float = (points[0] as Vector3).distance_to(points[1]) + (points[1] as Vector3).distance_to(points[2]) + (points[2] as Vector3).distance_to(points[3]) + 0.02
	var over: float = (points[0] as Vector3).y - r.body.global_position.y
	var out := Post.WALL_Z.x - HOLE_Z
	return over + sqrt(maxf(arm * arm * REACH_SHARE * REACH_SHARE - out * out, 0.0))

## The kick step along the wall's foot to below `x`: he goes to it, and nudges it along with his foot as he walks to
## his place behind it. False when abandoned.
func kick_step_to(x: float, mine: int) -> bool:
	var step: Node3D = room.step
	if absf(step.position.x - x) > 0.05:
		if not await walk_near(Vector2(step.position.x, STEP_STAND_Z), mine):
			return false
		kicking = true
		follow_step(mine)
		var ok := await walk_near(Vector2(x, STEP_STAND_Z), mine)
		kicking = false
		if not ok:
			return false
	elif not await walk_near(Vector2(x, STEP_STAND_Z), mine):
		return false
	return ticket == mine

## Walks to `spot` (the post's frame), turned toward it first when it is only a step or two away (a walk ends at once
## on a spot close beside it that it isn't heading for). False when abandoned.
func walk_near(spot: Vector2, mine: int) -> bool:
	var here := local_position()
	if here.distance_to(spot) < 0.08:
		return ticket == mine
	if here.distance_to(spot) < 0.7:
		r.walker.face(room.global_transform * Vector3(spot.x, 0.0, spot.y))
		if not await seconds(0.4, mine):
			return false
	return await walk_along(route(here, spot, Vector2(clampf(spot.x, RING[1].x, RING[0].x), RING[0].y)), NAN, mine)

var kicking := false
## Up on the kick step now (the tests and close-ups), and how many holes he has filed from it.
var on_step := false
var stepped := 0

## While he walks along the wall the step rolls along before his feet.
func follow_step(mine: int) -> void:
	var step: Node3D = room.step
	while kicking and ticket == mine and is_instance_valid(r.body):
		var at := local_position()
		step.position.x = lerpf(step.position.x, at.x, 0.35)
		await get_tree().process_frame

## Held-back counts as they stand once `item` (still first in the queue) is filed.
func held_after(item: Dictionary) -> Dictionary:
	var counts := {"important": 0, "later": 0, "promotions": 0}
	for other in queue:
		if other != item:
			counts[other["category"]] += 1
	return counts

func letters_left() -> int:
	return queue.filter(func(item): return not item.get("picked", false)).size()

# ---- motions -----------------------------------------------------------------------------------------------------------

## Plays an activity for `length` seconds (at the tempo), calling `at_moment` `moment` seconds in. False when abandoned.
func motion(activity: String, length: float, moment: float, mine: int, at_moment: Callable) -> bool:
	var pace := maxf(tempo, 0.01)
	var body = r.body
	# The same clip twice running starts over from its beginning.
	if str(body.get("activity")) == activity:
		body.set_activity("idle")
	r.walker.rest_activity = activity
	body.set_activity(activity)
	if body.get("player") != null:
		body.player.speed_scale = minf(pace, 1.6)
	if not await seconds(moment / pace, mine):
		return false
	at_moment.call()
	if not await seconds((length - moment) / pace, mine):
		return false
	r.walker.rest_activity = "hold" if holding != "" else "idle"
	return true

## His right hand out to `point` (world), the fingertips on it, the palm toward `palm` (ZERO: down onto a table), for
## `length` seconds at the tempo; `at_moment` called `moment` seconds in (the letter taken, filed). False when abandoned.
## (`release` false: the pose stays for the caller to end, as from the kick step.) How far the fingertips were from the
## point as the thing moved is kept in `last_reach` (the tests).
func reach(point: Vector3, palm: Vector3, length: float, moment: float, mine: int, at_moment: Callable, release := true) -> bool:
	var pace := maxf(tempo, 0.01)
	r.walker.face(point)
	r.walker.rest_activity = "hold" if holding != "" else "idle"
	var kept: Vector3 = pose.step_on if pose != null and is_instance_valid(pose) and not release else Vector3.ZERO
	hands("reach", point)
	pose.reach_palm = palm
	pose.tool = ""
	pose.step_on = kept
	if not await seconds(moment / pace, mine):
		hands("", point)
		return false
	var tip: Vector3 = pose.posed.get("tip.R", Vector3.INF)
	last_reach = {"miss": tip.distance_to(point) if tip.is_finite() else INF, "height": point.y - room.global_position.y,
		"stepped": pose.step_on != Vector3.ZERO}
	at_moment.call()
	var ok := await seconds((length - moment) / pace, mine)
	if release:
		hands("", point)
	return ok

## The last reach's fingertip miss (metres), its height over the floor and whether it was from the kick step.
var last_reach := {}

## The stamp taken up from the desk in his fist, brought down on a slip before it and put back; `at_moment` as it
## strikes. False when abandoned.
func stamp_slip(mine: int, at_moment: Callable) -> bool:
	var paper: Vector3 = room.global_transform * SLIP_AT
	r.walker.face(paper)
	hands("stamp", paper)
	room.stamp.visible = false
	var ok := await seconds(STAMP_AT, mine)
	if ok:
		room.press_stamp()
		at_moment.call()
		ok = await seconds(STAMP - STAMP_AT, mine)
	hands("", paper)
	room.stamp.visible = true
	return ok

## A letter held up before him to read, his eyes on it (or put down).
func read_letter(on: bool) -> void:
	if not on:
		if pose != null and is_instance_valid(pose) and pose.mode == "reach":
			hands("", Vector3.INF)
		if in_hand != null and is_instance_valid(in_hand):
			in_hand.visible = true
		return
	var body: Node3D = r.body
	var at: Vector3 = body.global_transform * READING_HOLD
	hands("reach", at)
	pose.reach_palm = (body.global_basis * Vector3(0.0, 0.45, -1.0)).normalized()
	# The letter flat in the palm, its face to his eyes (the pose's own, placed from the hand as it is).
	pose.tool = "letter"
	if in_hand != null and is_instance_valid(in_hand):
		in_hand.visible = false
	pose.looks = [at]

## Waits `length` seconds of game time; false if the work was abandoned meanwhile (or he is being talked to: then it
## waits for that to end first).
func seconds(length: float, mine: int) -> bool:
	var left := length
	while left > 0.0:
		await get_tree().process_frame
		if ticket != mine or not is_instance_valid(r.body):
			return false
		if residents.talking_to(OWNER) and not chat_due():
			continue
		left -= get_process_delta_time()
	return ticket == mine

# ---- walking round the furniture ---------------------------------------------------------------------------------------

## Walks to a named spot, by the ring round the table, and turns as the spot says. False when abandoned.
func walk_to(spot: String, mine: int) -> bool:
	var spec: Array = SPOTS[spot]
	return await walk_along(route(local_position(), spec[0], spec[2]), float(spec[1]), mine)

func walk_to_bay(category: String, mine: int) -> bool:
	var x := clampf(room.bay_x(category), RING[1].x + 0.1, RING[0].x - 0.1)
	if category == "later":
		x += 0.25  # clear of the library ladder leaning at the Later bay's west side
	return await walk_along(route(local_position(), Vector2(x, HOLE_Z), Vector2(x, RING[0].y)), 0.0, mine)

## The legs from `from` to a spot: onto the ring, round it the shorter way, off it to the spot.
func route(from: Vector2, to: Vector2, joins) -> Array:
	var legs := []
	var start := on_ring(from)
	var end: Vector2 = joins if joins != null else on_ring(to)
	if from.distance_to(start) > 0.05:
		legs.append(start)
	legs.append_array(ring_between(start, end))
	legs.append(end)
	legs.append(to)
	# Nothing twice in a row (a spot on the ring is its own join).
	var out := []
	for point in legs:
		if out.is_empty() or (out[-1] as Vector2).distance_to(point) > 0.05:
			out.append(point)
	if not out.is_empty() and from.distance_to(out[0]) <= 0.05:
		out.pop_front()
	return out

## The nearest point of the ring to `p`, and where along it (metres from RING[0]).
static func on_ring(p: Vector2) -> Vector2:
	return ring_point(ring_at(p))

static func ring_at(p: Vector2) -> float:
	var best := INF
	var at := 0.0
	var run := 0.0
	for i in RING.size():
		var a: Vector2 = RING[i]
		var b: Vector2 = RING[(i + 1) % RING.size()]
		var t := clampf((p - a).dot(b - a) / (b - a).length_squared(), 0.0, 1.0)
		var d := p.distance_to(a.lerp(b, t))
		if d < best:
			best = d
			at = run + t * a.distance_to(b)
		run += a.distance_to(b)
	return at

static func ring_length() -> float:
	var run := 0.0
	for i in RING.size():
		run += (RING[i] as Vector2).distance_to(RING[(i + 1) % RING.size()])
	return run

static func ring_point(at: float) -> Vector2:
	var run := 0.0
	for i in RING.size():
		var a: Vector2 = RING[i]
		var b: Vector2 = RING[(i + 1) % RING.size()]
		var leg := a.distance_to(b)
		if at <= run + leg:
			return a.lerp(b, (at - run) / leg)
		run += leg
	return RING[0]

## The ring's corners passed going the shorter way from `a` to `b` (both on the ring).
static func ring_between(a: Vector2, b: Vector2) -> Array:
	var length := ring_length()
	var sa := ring_at(a)
	var forward := fposmod(ring_at(b) - sa, length)
	var ahead := forward <= length * 0.5
	var span := forward if ahead else length - forward
	var passed := []
	var run := 0.0
	for i in RING.size():
		# How far along the way taken this corner is.
		var along := fposmod(run - sa, length) if ahead else fposmod(sa - run, length)
		if along > 0.01 and along < span - 0.01:
			passed.append([along, RING[i]])
		run += (RING[i] as Vector2).distance_to(RING[(i + 1) % RING.size()])
	passed.sort_custom(func(p, q): return p[0] < q[0])
	return passed.map(func(entry): return entry[1])

## Where he is now, in the post's frame (x, z).
func local_position() -> Vector2:
	var p: Vector3 = room.global_transform.affine_inverse() * r.body.global_position
	return Vector2(p.x, p.z)

## Inside the post (its room's floor), or outside it.
func inside() -> bool:
	var p := local_position()
	return p.x > -3.4 and p.x < 3.1 and p.y > -3.8 and p.y < 3.6

## Walks the legs one after another (each a straight line: the room's floor is one piece of the navigation mesh), then
## faces `yaw` (degrees in the post's frame; NAN keeps the way he walked). From outside, the door first.
func walk_along(legs: Array, yaw: float, mine: int) -> bool:
	if legs.is_empty():
		return ticket == mine
	var region := world.get_node_or_null("Environment/Navigation")
	if region != null and region.has_meta("refined"):
		# One walk to the spot over the mesh that knows the furniture (no stop at each corner of a fixed loop).
		var spot: Vector2 = legs[-1]
		legs = [spot]
		var facing := room.global_rotation.y + deg_to_rad(yaw) if not is_nan(yaw) else NAN
		return await _walk(legs, yaw, mine, facing)
	return await _walk(legs, yaw, mine, NAN)

func _walk(legs: Array, yaw: float, mine: int, facing: float) -> bool:
	if is_nan(facing) and not inside():
		var door: Vector2 = SPOTS["door"][0]
		legs = [door] + route(door, legs[-1], null) if not legs.is_empty() else [door]
	r.walker.walk_speed = WALK * clampf(tempo, 1.0, 1.7)
	for point: Vector2 in legs:
		var done := [false, false]
		r.walker.go_to(room.global_transform * Vector3(point.x, 0.0, point.y), func(reached: bool):
			done[0] = true
			done[1] = reached, false, true, facing)
		while not done[0]:
			await get_tree().process_frame
			if ticket != mine:
				return false
			if residents.talking_to(OWNER) and not chat_due():
				r.walker.stop()
				while residents.talking_to(OWNER) and not chat_due():
					await get_tree().process_frame
					if ticket != mine:
						return false
				r.walker.go_to(room.global_transform * Vector3(point.x, 0.0, point.y), func(reached: bool):
					done[0] = true
					done[1] = reached, false, true, facing)
		if ticket != mine:
			return false
	r.walker.walk_speed = BASE_WALK
	if not is_nan(yaw):
		r.walker.face_yaw(room.global_rotation.y + deg_to_rad(yaw))
		await seconds(0.35 / maxf(tempo, 1.0), mine)
	return ticket == mine

# ---- idle ------------------------------------------------------------------------------------------------------------

## An idle errand: to another spot (the mug to the window and back), then a pause there (residents.gd).
func idle_errand() -> void:
	errand = true
	ticket += 1
	var mine := ticket
	r.state = "stroll"
	tempo = speed
	var choice := pick_idle()
	if holding == "mug" and choice != "window":
		if not await put_mug_back(mine):
			errand = false
			return
	if choice == "window" and holding != "mug":
		if not await walk_to("mug", mine):
			errand = false
			return
		if not await motion("pickup", PICK, PICK_AT, mine, func():
				room.set_mug_on_table(false)
				take("mug")):
			errand = false
			return
	var ok := false
	match choice:
		"holes":
			ok = await walk_to_bay(CATEGORIES[randi() % CATEGORIES.size()], mine)
		_:
			ok = await walk_to(choice, mine)
	errand = false
	tempo = 1.0
	if not ok:
		return
	r.walker.rest_activity = "hold" if holding == "mug" else "idle"
	r.gaze = r.body.global_rotation.y
	residents.pause(r, randf_range(residents.pauses.x, residents.pauses.y))
	r.walker.rest_activity = "hold" if holding == "mug" else "idle"

var last_idle := "desk"

func pick_idle() -> String:
	var total := 0.0
	for key in IDLE:
		if key != last_idle:
			total += IDLE[key]
	var roll := randf() * total
	for key in IDLE:
		if key == last_idle:
			continue
		roll -= IDLE[key]
		if roll <= 0.0:
			last_idle = key
			return key
	return "desk"

## Back behind the table to set the mug down. False when abandoned.
func put_mug_back(mine: int) -> bool:
	if not await walk_to("mug", mine):
		return false
	if not await motion("pickup", PICK, PICK_AT, mine, func():
			drop_hand()
			room.set_mug_on_table(true)):
		return false
	return true

# ---- what is in his hand ----------------------------------------------------------------------------------------------

func socket() -> Node3D:
	if hand == null or not is_instance_valid(hand):
		hand = r.body.attach("DEF-hand.R") if r.body.has_method("attach") else r.body
	return hand

## Takes a letter (stamped for a slip), or the mug into his right hand.
func take(what: String, stamped: bool = false) -> void:
	drop_hand()
	holding = what
	var held: Node3D
	if what == "mug":
		held = room.mug_mesh()
		held.position = Vector3(0.0, 0.02, 0.05)
	else:
		# Flat in the palm under the thumb, its long side along the fingers (2026-10-10: it hung off the hand bone's
		# socket, out past the knuckles).
		held = room.letter_mesh(stamped)
		held.transform = palm_hold()
	held.name = "Held"
	socket().add_child(held)
	in_hand = held

## A letter's place on the hand's socket: in the palm (WorkPose.in_palm), the envelope's face (its +Z) out of the palm
## and its long side (its X) along the fingers, its middle a little past the palm's toward the fingertips.
func palm_hold() -> Transform3D:
	var skeleton: Skeleton3D = r.body.get("skeleton") if r != null and is_instance_valid(r.body) else null
	if skeleton == null:
		return Transform3D(Basis(Vector3.RIGHT, 0.2), Vector3(0.0, 0.09, 0.03))
	var palm := WorkPose.in_palm(skeleton, 1)
	return Transform3D(palm.basis * LETTER_IN_PALM, palm.origin + palm.basis.z * 0.03)

const LETTER_IN_PALM := Basis(Vector3(0, 0, 1), Vector3(1, 0, 0), Vector3(0, 1, 0))

func drop_hand() -> void:
	if in_hand != null and is_instance_valid(in_hand):
		in_hand.queue_free()
	in_hand = null
	holding = ""

## What he holds goes to `into` (world) and is gone: a letter into its hole, a slip to his job card. `landed` once it is in.
func let_go(into: Vector3, landed: Callable = Callable()) -> void:
	if in_hand == null or not is_instance_valid(in_hand):
		holding = ""
		if landed.is_valid():
			landed.call()
		return
	var flying := in_hand
	in_hand = null
	holding = ""
	fly(flying, into, landed)

func fly(node: Node3D, into: Vector3, landed: Callable) -> void:
	var from := node.global_transform
	node.get_parent().remove_child(node)
	room.add_child(node)
	node.global_transform = from
	var tween := create_tween()
	tween.tween_property(node, "global_position", into, 0.22 / maxf(tempo, 1.0)).set_ease(Tween.EASE_IN)
	tween.tween_callback(func():
		node.queue_free()
		if landed.is_valid():
			landed.call())
