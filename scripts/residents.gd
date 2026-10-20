extends Node
## The residents going about their homes: Genesis in the cliff house, the Mason in his hall, the Mailman at the
## post, and contractors created later on their plots. Presentation only: no AI runs here, nothing costs anything,
## and nothing a body does is evidence of work.
## - Idle: a resident strolls between its home's beats (scripts/nordic/nordic.gd lays them out) and its Stand, pausing
##   15-45 s at each and now and then looking about. It never leaves home.
## - Greeting: when the player comes within 5 m (and no wall is between them) it stops, turns to face them
##   and talks with its hands for a moment (the talk clip; no words), then keeps facing them while they are
##   in talking range. While its conversation is open it stays and faces the player.
## - Work: only while the Agora server reports a run of this contractor with status "running" does it go to
##   its work spot (its Stand; Builder's is by the benches) and take the pose the run's `lead_state` asks for.
##   Offline or with no running run, it strolls.
## - Travel: when the player arrives at a place, its resident turns to them, and walks over if it is far.
## Genesis is also the user's companion ("shadow"): while it walks with them (the default, remembered in
## user://interface.cfg) it keeps about 2 m behind and to one side, out of the middle of the view, walks or
## runs to keep up, steps aside rather than block, hangs back while the user talks to someone else, and
## arrives with them when they travel. "Stay here" leaves it where it is; "Go home" sends it back to the
## cliff house. F toggles walking with you and staying (from home it comes to you); G talks to it when it is near.
## - Passing it on: when the Agora server reports that Genesis has just sent a contractor's request to the user's
##   phone (relay.py's "phone_sent": the world is open but the user is away from it), the one who asked walks over
##   to Genesis and they talk with their hands a moment, then it strolls home. Only that report starts it.
## - Genesis asking: when the server reports a consult starting (consult.py: Genesis asks a contractor that reports to
##   it a question), a toast says so and Genesis walks over to the one asked, wherever it is; they talk with their hands
##   a moment, then Genesis goes back to walking with you, staying or home. A consult that failed ends the walk.
## - Errands (scripts/errands.gd, from the server's errands.py records, DECISIONS 166): any agent walks to another
##   (go_ask with a visitor and the errand's id): the Mailman carrying a records delivery to the Analyst, Genesis to a
##   lead whose runs failed twice. A host at work stays at its bench or desk and only turns its head; a free one stops
##   and faces the visitor. A busy host's next visitor waits at its door. The record, not a timer, ends the talk.
## - Meeting: while a thread between agents really runs (scripts/meetings.gd, from the server's `threads` report), its
##   participants stand together facing each other (join_meeting); the speaker of each logged line talks with its hands
##   a moment. When the thread ends they go back to what they were doing (leave_meeting). A lead at work stays at work.
## - Asking Genesis: when the server's `questions` report shows a question its asker filed with Genesis (questions.py)
##   in the last two minutes, seen for the first time and still open, the asker walks over to Genesis in the same way
##   (its lead is waiting, so it has left its bench). Once the question is answered, expires or is withdrawn, or the
##   server goes offline, the walk ends where it is and the asker strolls home (or back to its bench, if its task has
##   picked up again). One walk per question.
const Walker = preload("res://scripts/walker.gd")
const Sitter = preload("res://scripts/seating/sitter.gd")
const Settings = preload("res://scripts/ui/settings.gd")
const Records = preload("res://scripts/ui/records.gd")

## The contractor who can walk with the user.
const COMPANION := "genesis"
## What a lead does at its work spot for each run `lead_state`.
## A lead waiting on a question to Genesis ("waiting", then "needs_you" once it is with the user) is not at work: it
## leaves its bench, so it can take the question over to Genesis.
const WORK_ACTIVITY := {"delegating": "talk", "overseeing": "idle", "reviewing": "talk", "working": "talk", "idle": "idle",
	"waiting": "", "needs_you": ""}
const GREET_RANGE := 5.0
const LEAVE_RANGE := 6.5
const GREET_SECONDS := 2.6
## Arriving at a place, a resident further than this from the player walks over, stopping this far from them.
const MEET_RANGE := 4.2
const MEET_GAP := 1.9
const FOLLOW_DISTANCE := 2.0
const HANG_BACK := 3.6
## G reaches the companion this far away (a little more than E's reach: it walks behind you).
const COMPANION_REACH := 5.5
## How long the asker and Genesis talk when a request is passed on to the phone, and how long it tries to reach Genesis.
const PASS_ON_SECONDS := 3.0
const VISIT_LIMIT := 60.0
## An errand's walk is ended by its record (scripts/errands.gd); this only stops one that never gets there.
const ERRAND_LIMIT := 300.0
## A visitor waiting while its host talks with someone else stands this far off, by the door.
const DOOR_GAP := 3.6
## Someone sitting at home gets up when a visitor coming to it is this near (m), so they meet standing.
const RISE_FOR := 4.5
## A question is news (worth a walk) when its asker filed it this recently, and the asker sets off within this long.
const QUESTION_NEWS := 120
const QUESTION_START := 10.0
## A question's statuses while it is still open (questions.py OPEN).
const QUESTION_OPEN := ["open", "with_genesis", "with_you"]
## A resident's round at home (DECISIONS 132): it walks its spots in a fixed loop (its Stand, then each beat in turn by
## the shortest way round), now and then going back to its Stand between them, and now and then (REST_CHANCE of its
## walks) sits a while on a bench or a lounge chair near its home (REST_RANGE of its Stand, REST_KINDS), getting up
## when you come near, when its run starts or a question takes it to Genesis. Sitting implies nothing; a stool at a
## workbench is never used (that would look like work). The Mailman keeps to his own spots: his routine in and around
## the post is the post's own (another stream of work), so he never rests here.
const REST_CHANCE := 0.25
const REST_RANGE := 11.0
const REST_KINDS := ["bench", "lounge"]
const REST_SECONDS := Vector2(25.0, 50.0)
const RESTS := {"genesis": true, "builder": true}

## One body going about its home. `state`: "pause" (standing at a spot), "stroll" (walking to one),
## "attend" (facing the player), "meet" (walking over to a player who just arrived), "work", "home" (the
## companion on its way back), "stay" (the companion left somewhere), "follow", "bring" (the companion bringing
## the user its own request: scripts/couriers.gd walks it until end_bring()), "return" (walking back to where
## it was left after one), "visit" (walking over to Genesis, whose message to the phone was its request) or "ask"
## (the companion walking over to a contractor it is asking a question).
class Resident:
	var id := ""
	var body: Node3D
	var walker: Node
	var stand := Transform3D.IDENTITY
	var spots: Array[Transform3D] = []
	var state := "pause"
	var timer := 0.0
	var look_timer := 0.0
	var gaze := 0.0
	var spot := 0
	var greeted := false
	var greet_timer := 0.0
	var ticket := 0
	var work := ""
	var sight_timer := 0.0
	var seen := false
	var away := 0.0
	## Seconds left of a short line it is saying (a notice): it talks with its hands meanwhile.
	var talk_timer := 0.0
	## Bringing a request: where it was left, to go back there afterwards (companion_mode says which mode).
	var left_at := Transform3D.IDENTITY
	## Visiting Genesis: seconds on the way, and seconds left talking once there (-1 while still walking).
	var visit_spent := 0.0
	var visit_left := -1.0
	## The question it is taking to Genesis ("" for none, or for a request passed on to the phone), and how long it has
	## waited to set off with it.
	var question := ""
	var question_wait := 0.0
	## The companion asking a contractor (a consult), or anyone on an errand: the one it is walking over to ("" for
	## none), the errand's id ("" for a consult), and how far off it stops (DOOR_GAP while its host is busy).
	var asking := ""
	var errand := ""
	var ask_gap := MEET_GAP
	## In a meeting (a thread between agents, scripts/meetings.gd): where it stands and the middle it faces.
	var meet_spot := Vector3.ZERO
	var meet_centre := Vector3.ZERO
	## Its round: the order it walks its spots in (indices into `spots`), and where in it it is.
	var order: Array[int] = []
	var leg := 0
	## Whether it ever sits down at home, the seat it is going to or sits on (null otherwise), and what sits it down.
	var rests := false
	var seat: Node3D
	var sitter: Node

var world: Node3D
var residents := {}
## Seconds a resident pauses at a spot before strolling on; a clip or a test may shorten them.
var pauses := Vector2(15.0, 45.0)
## Everyone stays at their Stand (development captures of named views): no strolls, no companion.
var still := false
## Questions seen in the server's reports this session (id -> true): each is news at most once.
var questions_seen := {}
## "follow" (walks with the user), "stay" (left where it was) or "home" (at home or on its way).
var companion_mode := "follow"
## Residents whose home has a routine of its own, by contractor id: the Mailman in the Nordic post
## (scripts/nordic/interiors/post_routine.gd), and the agents seen at their work from their records (work_routine.gd:
## Builder in its hall, Genesis at its map table, the Analyst at its desk). Each has update(r, delta, near,
## talking) -> bool (true while it owns the body this frame: at work from the records, or on one of its walks), and a
## home with an idle of its own also stroll(r) (a pause is over: on to another spot). Greeting you, pauses and looking
## about stay here.
var routines := {}

func setup(owner_world: Node3D, hold_still: bool = false) -> void:
	world = owner_world
	still = hold_still
	companion_mode = "follow" if Settings.companion_follows() and not still else "home"
	# The player's capsule is 0.3 m; walkers give them a little more room than that. (The island's small figures
	# are walkers themselves now, scripts/couriers.gd, so everyone keeps clear of them without watching them.)
	Walker.watch(world.player, 0.55)
	for contractor_id in world.bodies:
		adopt(contractor_id)
	world.sidecar.run_changed.connect(func(_run: Dictionary): refresh_work())
	world.sidecar.state_changed.connect(func(_state: String, _detail: String):
		refresh_work()
		if not world.sidecar.is_ready():
			# Offline: whether a question is still open is unknown now.
			for r: Resident in residents.values():
				drop_question(r))
	world.sidecar.questions_changed.connect(on_questions)
	world.sidecar.received.connect(func(message: Dictionary):
		if message.get("type") == "phone_sent":
			pass_on(str(message.get("requested_by", "")))
		elif message.get("type") == "consult":
			on_consult(message))
	var companion: Resident = residents.get(COMPANION)
	if companion and companion_mode == "follow":
		start_following(companion, false)

## Takes charge of a contractor's body: founding residents at their place's Stand, created ones on their plot.
func adopt(contractor_id: String) -> void:
	var body: Node3D = world.bodies.get(contractor_id)
	if residents.has(contractor_id) or body == null or not is_instance_valid(body) or not body.is_inside_tree():
		return
	var resident := Resident.new()
	resident.id = contractor_id
	resident.body = body
	var home := body.get_parent() as Node3D
	var stand := home.get_node_or_null("Stand") as Node3D
	if home.name == "Stand":
		# A created contractor stands on its plot: Court/Commons/Slot<n>/Stand.
		stand = home
		home = home.get_parent() as Node3D
	resident.stand = stand.global_transform if stand else body.global_transform
	resident.spots = [resident.stand]
	var beats := home.get_node_or_null("Beats")
	if beats:
		for spot: Node3D in beats.get_children():
			resident.spots.append(spot.global_transform)
	var walker := Walker.new()
	walker.name = "Walker_" + contractor_id
	walker.mover = body
	walker.body = body
	add_child(walker)
	resident.walker = walker
	if contractor_id == COMPANION:
		# Fallen far behind (the player ran off, or fell and came back to the arrival): it catches up.
		walker.lost.connect(func():
			if resident.state == "follow":
				bring_along(resident))
	resident.gaze = body.global_rotation.y
	resident.order = round_order(resident.spots)
	resident.rests = RESTS.has(contractor_id)
	# Out of step with each other from the start, and soon enough that the world is seen to live.
	resident.timer = randf_range(3.0, 20.0)
	residents[contractor_id] = resident
	refresh_work()

## The order a resident walks its spots in: from its Stand to the nearest beat, then to the nearest beat left from
## there, and so on round (a loop that doesn't cross the home back and forth).
static func round_order(spots: Array[Transform3D]) -> Array[int]:
	var order: Array[int] = [0]
	var left: Array[int] = []
	for index in range(1, spots.size()):
		left.append(index)
	while not left.is_empty():
		var here: Vector3 = spots[order[order.size() - 1]].origin
		var best := 0
		for k in left.size():
			if here.distance_to(spots[left[k]].origin) < here.distance_to(spots[left[best]].origin):
				best = k
		order.append(left[best])
		left.remove_at(best)
	return order

# ---- runs ------------------------------------------------------------------------------------------------------

## Which contractors the server reports working (status "running"), and on what. Unknown while offline.
func refresh_work() -> void:
	var lead_states := {}
	if world.sidecar.is_ready():
		var started := {}
		for run in world.sidecar.runs.values():
			if run.get("status", "") != "running":
				continue
			var who := str(run.get("contractor_id", ""))
			if str(run.get("started_at", "")) >= str(started.get(who, "")):
				started[who] = str(run.get("started_at", ""))
				lead_states[who] = str(run.get("lead_state", "idle"))
	for resident: Resident in residents.values():
		var work: String = WORK_ACTIVITY.get(lead_states[resident.id], "idle") if lead_states.has(resident.id) else ""
		if work == resident.work:
			continue
		var was_working := resident.work != ""
		resident.work = work
		if work == "" and was_working and resident.state == "work":
			# Done (or no longer known): back to strolling after a moment.
			resident.walker.rest_activity = "idle"
			pause(resident, randf_range(4.0, 9.0))

# ---- every frame -----------------------------------------------------------------------------------------------

func _process(delta: float) -> void:
	for resident: Resident in residents.values():
		if is_instance_valid(resident.body):
			update(resident, delta)

func update(r: Resident, delta: float) -> void:
	var walker = r.walker
	r.talk_timer = maxf(r.talk_timer - delta, 0.0)
	if r.question != "" and r.state != "visit":
		# Not set off with its question yet: it gives the walk up after QUESTION_START seconds, whatever it is doing
		# (still at its bench, say), so Genesis never holds the question back for a walk that won't happen.
		r.question_wait += delta
		if r.question_wait > QUESTION_START:
			r.question = ""
	if r.state == "follow":
		follow_update(r, delta)
		return
	if r.state == "ask":
		ask_update(r, delta)
		return
	if r.state == "meeting":
		meeting_update(r)
		return
	if r.state in ["bring", "return", "held", "find"]:
		# Bringing a request (scripts/couriers.gd walks it), or walking back to where it was left; coming to find you
		# with a watch's news (scripts/finds.gd walks it); or held from its routine by a test or the movement review's
		# demo (nothing a record started: no prints, scripts/nordic/traces.gd).
		return
	# Someone walking up to talk: it steps aside only if they would walk right into it.
	walker.yield_reach = 0.45
	walker.yield_lead = 0.15
	var player: Node3D = world.player
	var distance := flat(player.global_position - r.body.global_position).length()
	# Whether it can see the player (no wall between), a few times a second while they are close.
	r.sight_timer -= delta
	if distance < LEAVE_RANGE and r.sight_timer <= 0.0:
		r.sight_timer = 0.25
		r.seen = can_see(r.body)
	var near := distance < LEAVE_RANGE and r.seen and (distance < GREET_RANGE or r.state == "attend")
	var talking := talking_to(r.id) and distance < 10.0
	# Talking with it: its head keeps to you (scripts/characters/notice.gd), never bored.
	var notice = r.body.get("notice")
	if notice != null:
		notice.engaged = talking
	var routine = routines.get(r.id)
	if routine != null and r.question == "" and r.state not in ["home", "stay", "meet", "visit"] and routine.update(r, delta, near, talking):
		# Its home's routine owns it this frame: the Mailman filing, an agent at its work from its records
		# (scripts/nordic/interiors/work_routine.gd), or on the way to it.
		return
	if r.state == "rest":
		# Sitting at home: up when you come near or talk to it, when its run starts, when a question takes it to
		# Genesis, or when it has sat long enough.
		if r.sitter != null and r.sitter.phase == "seated":
			r.timer -= delta
			if r.timer <= 0.0 or near or talking or r.work != "" or r.question != "" or still:
				r.sitter.rise()
		return
	if r.work != "" and r.state not in ["home", "stay"]:
		work_update(r, near or talking)
		return
	if r.state == "visit":
		visit_update(r, delta)
		return
	if r.question != "" and question_visit_update(r):
		return
	match r.state:
		"pause", "stay":
			if near or talking:
				attend(r)
				return
			# A short line said where it stands (a request passed on to the phone): it talks with its hands.
			walker.rest_activity = "talk" if r.talk_timer > 0.0 else "idle"
			if r.state == "pause" and not still:
				r.timer -= delta
				if r.timer <= 0.0:
					stroll(r)
					return
			look_about(r, delta)
		"stroll", "home":
			if (near or talking) and r.state == "stroll":
				walker.stop()
				attend(r)
		"meet":
			pass
		"attend":
			walker.face(player.global_position)
			r.greet_timer -= delta
			if r.greet_timer <= 0.0 and walker.rest_activity == "talk":
				walker.rest_activity = "idle"
			if near or talking:
				r.away = 0.0
			else:
				r.away += delta
				# Gone for a moment (out of range or out of sight): back to what it was doing.
				if r.away > 1.5:
					walker.rest_activity = "idle"
					r.greeted = false
					if r.id == COMPANION and companion_mode == "stay":
						r.state = "stay"
					else:
						pause(r, randf_range(3.0, 8.0))

## Stops and turns to the player; the first time they come near, a greeting on the talk clip.
func attend(r: Resident) -> void:
	r.state = "attend"
	r.away = 0.0
	r.walker.stop()
	r.walker.face(world.player.global_position)
	if not r.greeted:
		r.greeted = true
		r.greet_timer = GREET_SECONDS
		r.walker.rest_activity = "talk"

func pause(r: Resident, seconds: float) -> void:
	r.state = "pause"
	r.timer = seconds
	r.look_timer = randf_range(5.0, 11.0)
	r.walker.face_yaw(r.gaze)

## Walks on to the next spot of its round (never one the player is standing on), back to its Stand now and then
## between beats, or now and then goes to sit a while (go_rest()).
func stroll(r: Resident) -> void:
	if routines.has(r.id) and routines[r.id].has_method("stroll"):
		routines[r.id].stroll(r)
		return
	if r.spots.size() < 2:
		pause(r, randf_range(pauses.x, pauses.y))
		return
	if r.rests and not still and randf() < REST_CHANCE and go_rest(r):
		return
	var index := -1
	for attempt in r.order.size():
		r.leg = (r.leg + 1) % r.order.size()
		var candidate: int = r.order[r.leg]
		# Back to its Stand now and then between beats, rather than always on round the loop.
		if r.spot != 0 and candidate != 0 and randf() < 0.25:
			candidate = 0
		if candidate != r.spot and flat(r.spots[candidate].origin - world.player.global_position).length() > 1.5:
			index = candidate
			break
	if index < 0:
		pause(r, randf_range(pauses.x, pauses.y))
		return
	var target: Transform3D = r.spots[index]
	r.state = "stroll"
	r.spot = index
	r.ticket += 1
	var ticket := r.ticket
	r.walker.go_to(target.origin, func(reached: bool):
		if ticket != r.ticket or r.state != "stroll":
			return
		r.gaze = target.basis.get_euler().y if reached else r.body.global_rotation.y
		pause(r, randf_range(pauses.x, pauses.y)), false, index == 0, target.basis.get_euler().y)

## Sets off to sit a while on a free bench or lounge chair near its Stand (not one you are by): true when it does.
func go_rest(r: Resident) -> bool:
	var seating = world.get("seating")
	if seating == null or r.body.get("skeleton") == null:
		return false
	var seat: Node3D = seating.free_seat_near(r.stand.origin, REST_RANGE, REST_KINDS, world.player.global_position, 3.0)
	if seat == null:
		return false
	var spot: Vector3 = seating.stand_spots(seat, seat.forward())[0]
	var at: Vector3 = r.walker.nearest_floor(spot)
	if flat(at - spot).length() > 0.5:
		return false
	r.state = "stroll"
	r.seat = seat
	r.ticket += 1
	var ticket := r.ticket
	r.walker.go_to(at, func(reached: bool):
		if ticket != r.ticket or r.state != "stroll" or r.seat != seat:
			return
		sit_down(r, reached), false, false, atan2(seat.forward().x, seat.forward().z))
	return true

## At the seat: it sits, if the seat is still free (else it pauses there as after any walk).
func sit_down(r: Resident, reached: bool) -> void:
	var seat := r.seat
	if not reached or seat == null or not is_instance_valid(seat) or not seat.claim(r.body):
		r.seat = null
		pause(r, randf_range(pauses.x, pauses.y))
		return
	if r.sitter == null:
		r.sitter = Sitter.attach(r.body)
		r.sitter.risen.connect(func(): stood_up(r))
	# Held where it sits: the walker neither turns it nor steps it aside while it sits.
	r.walker.stop()
	r.walker.set_process(false)
	r.walker.rest_activity = "sit"
	r.state = "rest"
	r.timer = randf_range(REST_SECONDS.x, REST_SECONDS.y)
	r.sitter.sit(seat)

## Up from the seat: the walker takes it on from where its body stands, the seat is free, and it stands a moment.
func stood_up(r: Resident) -> void:
	if not is_instance_valid(r.body):
		return
	var stood: Transform3D = r.body.global_transform
	if r.seat != null and is_instance_valid(r.seat):
		r.seat.release(r.body)
	r.seat = null
	r.walker.rest_activity = "idle"
	r.walker.set_process(true)
	# Not place(): a walk it was sent on while it got up (an errand, a find) sets off from here.
	r.walker.settle(stood.origin, atan2(stood.basis.z.x, stood.basis.z.z))
	if r.state == "rest":
		r.gaze = r.body.global_rotation.y
		pause(r, randf_range(2.0, 5.0))

## Gets up now if it sits (a travel, the companion called away, an errand, coming to find you): every way out of its
## home but the ones update() handles. It gets up as anyone does (the sitter's rise, under a second), and a walk it is
## sent on meanwhile sets off once it stands (stood_up()); `at_once` (a cut: it is about to be put somewhere else)
## skips the motion. Getting up in a single frame read as a jump.
func stand_now(r: Resident, at_once: bool = false) -> void:
	if r.sitter == null or r.sitter.phase == "standing":
		return
	if at_once:
		r.sitter.rise(0.0)
	elif r.sitter.phase != "rising":
		r.sitter.rise()

## Now and then, standing, it looks off to one side for a few seconds and back.
func look_about(r: Resident, delta: float) -> void:
	r.look_timer -= delta
	if r.look_timer > 0.0:
		return
	if is_equal_approx(r.walker.target_yaw, r.gaze) or is_nan(r.walker.target_yaw):
		r.walker.face_yaw(r.gaze + randf_range(0.6, 1.2) * (1.0 if randf() < 0.5 else -1.0))
		r.look_timer = randf_range(2.5, 4.0)
	else:
		r.walker.face_yaw(r.gaze)
		r.look_timer = randf_range(6.0, 12.0)

## At the work spot doing what the run asks; facing the player if they are near, the work otherwise.
func work_update(r: Resident, near: bool) -> void:
	var walker = r.walker
	var at_spot := flat(r.stand.origin - r.body.global_position).length() < 0.3
	if r.state != "work":
		r.state = "work"
		r.ticket += 1
		if not at_spot:
			walker.go_to(r.stand.origin, Callable(), false, true)
	if walker.is_moving():
		return
	if not at_spot and walker.mode == Walker.Mode.STILL:
		walker.go_to(r.stand.origin, Callable(), false, true)
		return
	walker.rest_activity = r.work
	if near:
		walker.face(world.player.global_position)
	else:
		walker.face_yaw(r.stand.basis.get_euler().y)

# ---- travel ----------------------------------------------------------------------------------------------------

## Where the player should look arriving at `place`: its resident if it is at home, else its Stand.
func focus(place: Node3D) -> Vector3:
	var host := host_of(place)
	if host:
		return host.global_position
	var stand := place.get_node_or_null("Stand") as Node3D
	return stand.global_position if stand else place.global_position

## The body of whoever lives at `place` while it is at home there (at its Stand, a beat, or on the way between them;
## not walking with you, sent away or visiting), or null.
func host_of(place: Node3D) -> Node3D:
	for r: Resident in residents.values():
		if is_instance_valid(r.body) and r.body.get_parent() == place and at_home(r) and r.state != "follow":
			return r.body
	return null

func at_home(r: Resident) -> bool:
	return r.state not in ["follow", "stay", "home", "bring", "return", "visit", "meeting", "find"] or flat(r.body.global_position - r.stand.origin).length() < 12.0

## The player just arrived at `place` (world.teleport): its resident turns to them, and comes over if it is
## far; the companion arrives with them.
func arrived(place: Node3D) -> void:
	for r: Resident in residents.values():
		r.greeted = false
		if not is_instance_valid(r.body):
			continue
		if r.state == "busy":
			# At its work from its records (a routine's): it stays at it, and greets you with its head where it sits.
			continue
		stand_now(r)
		if r.state == "follow":
			bring_along(r)
			continue
		if r.body.get_parent() != place or not at_home(r) or r.state in ["stay", "home", "bring", "return", "visit", "mail", "meeting", "find"]:
			continue
		if routines.has(r.id) and routines[r.id].has_method("stroll"):
			# Inside, he doesn't cross the room to meet you (you land within reach): he turns to you where he is.
			if r.state in ["pause", "attend"]:
				attend(r)
			continue
		var player: Vector3 = world.player.global_position
		if r.work != "" or flat(player - r.body.global_position).length() <= MEET_RANGE:
			if r.work == "":
				attend(r)
			continue
		# Walk over, stopping a little short of the player along the way there (so on their side of any rail).
		var meet := meet_point(r.body.global_position, player)
		r.state = "meet"
		r.ticket += 1
		var ticket := r.ticket
		r.walker.go_to(meet, func(_reached: bool):
			if ticket == r.ticket and r.state == "meet":
				attend(r))

## The point `gap` (MEET_GAP unless given) short of `to` along the walkable path from `from`.
func meet_point(from: Vector3, to: Vector3, gap: float = MEET_GAP) -> Vector3:
	var path := NavigationServer3D.map_get_path(world.get_world_3d().navigation_map, from, to, true)
	if path.is_empty():
		return from
	var left := gap
	for index in range(path.size() - 1, 0, -1):
		var leg := flat(path[index] - path[index - 1]).length()
		if leg >= left:
			return path[index].lerp(path[index - 1], left / leg)
		left -= leg
	return path[0]

# ---- the companion -----------------------------------------------------------------------------------------

func companion() -> Resident:
	return residents.get(COMPANION)

## Whether a contractor is walking with the user (then E leaves it to G unless nothing else is near).
func is_following(contractor_id: String) -> bool:
	var r: Resident = residents.get(contractor_id)
	return r != null and r.state == "follow"

func start_following(r: Resident, appear: bool) -> void:
	stand_now(r)
	r.state = "follow"
	r.ticket += 1
	r.walker.rest_activity = r.work if r.work != "" else "idle"
	if appear or flat(world.player.global_position - r.body.global_position).length() > r.walker.lost_distance:
		bring_along(r)
	r.walker.follow(world.player, FOLLOW_DISTANCE)

## The companion appears a couple of metres behind the player (after travel, or when it fell far behind).
func bring_along(r: Resident) -> void:
	var player: Node3D = world.player
	var forward := -player.global_basis.z
	forward.y = 0.0
	forward = forward.normalized()
	var right := Vector3(-forward.z, 0.0, forward.x)
	var spot: Vector3 = player.global_position - forward * FOLLOW_DISTANCE + right * r.walker.follow_side * FOLLOW_DISTANCE * 0.5
	stand_now(r, true)  # a cut: it appears standing
	r.walker.place(spot, atan2(forward.x, forward.z))
	r.walker.follow(player, FOLLOW_DISTANCE)
	# A brief appear.
	r.body.scale = Vector3.ONE * 0.3
	create_tween().tween_property(r.body, "scale", Vector3.ONE, 0.7).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)

## Following: hanging back while the user talks to someone else; standing, it faces them when they talk to
## it or it is anywhere in their view, faces whoever they are talking to, and otherwise looks where they look.
func follow_update(r: Resident, _delta: float) -> void:
	var walker = r.walker
	var talking_with := talking_partner()
	walker.follow_distance = HANG_BACK if talking_with != "" and talking_with != r.id else FOLLOW_DISTANCE
	# Walking with you, it makes way early.
	walker.yield_reach = 1.0
	walker.yield_lead = 0.6
	walker.rest_activity = "talk" if r.talk_timer > 0.0 else (r.work if r.work != "" else "idle")
	if walker.is_moving():
		return
	var player: Node3D = world.player
	if talking_with == r.id or looked_at(r.body, 8.0, 0.5):
		walker.face(player.global_position)
	elif talking_with != "" and world.bodies.has(talking_with):
		walker.face((world.bodies[talking_with] as Node3D).global_position)
	else:
		var forward := -player.global_basis.z
		walker.face(player.global_position + Vector3(forward.x, 0.0, forward.z) * 6.0)

## "follow", "stay" or "home", from the contractor page, F, or a test. Following is remembered.
func set_companion_mode(mode: String) -> void:
	var r := companion()
	if r == null or mode == companion_mode or mode not in ["follow", "stay", "home"]:
		return
	companion_mode = mode
	Settings.set_companion_follows(mode == "follow")
	if r.state == "find":
		# Coming to find you outranks it (2026-10-09): the order is kept, and it goes there once it has told you.
		if world.ui:
			world.ui.contractor_page.on_companion()
		return
	stand_now(r)
	r.ticket += 1
	match mode:
		"follow":
			start_following(r, false)
		"stay":
			r.walker.stop()
			r.gaze = r.body.global_rotation.y
			r.state = "stay"
			r.walker.rest_activity = "idle"
		"home":
			r.state = "home"
			var ticket := r.ticket
			r.walker.go_to(r.stand.origin, func(_reached: bool):
				if ticket == r.ticket and r.state == "home":
					r.gaze = r.stand.basis.get_euler().y
					pause(r, randf_range(pauses.x, pauses.y))
					if world.ui:
						world.ui.contractor_page.on_companion())
	if world.ui:
		world.ui.contractor_page.on_companion()

## Genesis brings the user its own request (scripts/couriers.gd): it leaves what it was doing (walking with you,
## staying, at home) and the deliverer walks it until end_bring(). False when it can't (held still, already on one).
func begin_bring() -> bool:
	var r := companion()
	if r == null or still or not is_instance_valid(r.body) or r.state in ["bring", "return", "find"]:
		return false
	stand_now(r)
	r.left_at = r.body.global_transform
	r.state = "bring"
	r.ticket += 1
	r.greeted = false
	r.walker.stop()
	r.walker.rest_activity = "idle"
	return true

## Whether Genesis is still on the errand begin_bring() started (pressing F or the page's buttons end it).
func is_bringing() -> bool:
	var r := companion()
	return r != null and r.state == "bring"

## The errand is over: back to its mode. Walking with you, it falls in behind; left somewhere, it walks back
## there; at home, it goes home.
func end_bring() -> void:
	var r := companion()
	if r == null or r.state != "bring":
		return
	resume(r)

## The companion back to its mode after an errand: walking with you, it falls in behind; left somewhere, it walks
## back there (left_at); at home, it goes home.
func resume(r: Resident) -> void:
	r.ticket += 1
	r.walker.rest_activity = "idle"
	match companion_mode:
		"follow":
			start_following(r, false)
		"stay":
			r.state = "return"
			var ticket := r.ticket
			var spot := r.left_at
			r.walker.go_to(spot.origin, func(_reached: bool):
				if ticket == r.ticket and r.state == "return":
					r.state = "stay"
					r.gaze = spot.basis.get_euler().y
					r.walker.face_yaw(r.gaze))
		_:
			r.state = "home"
			var ticket := r.ticket
			r.walker.go_to(r.stand.origin, func(_reached: bool):
				if ticket == r.ticket and r.state == "home":
					r.gaze = r.stand.basis.get_euler().y
					pause(r, randf_range(pauses.x, pauses.y)))

## Coming to find you (the server's `finds` report, scripts/finds.gd): the agent leaves what it was doing and
## scripts/finds.gd walks it until end_find(). It outranks standing orders and routines (2026-10-09, when Genesis, told
## to go home, never came): walking with you, staying, going home or back, a stroll, a seat, greeting someone, an idle
## walk round its home, and its work as its home's routine or a lead's bench shows it (Genesis at the map table on a
## round, Builder at its console, the Mailman filing a sort: animations of records that go on without the body; the
## routine takes it up again afterwards). False while it can't: held still, already on a find, bringing you a request,
## in a thread that really runs between agents, Genesis asking someone (a consult under way), or a question on its way
## to Genesis; those end soon, and finds.gd sends Genesis instead if they don't.
func begin_find(contractor_id: String) -> bool:
	var r: Resident = residents.get(contractor_id)
	if r == null or still or not is_instance_valid(r.body):
		return false
	if r.state in ["find", "bring", "meeting", "ask", "visit", "held"]:
		return false
	var routine = routines.get(contractor_id)
	if routine != null:
		if routine.has_method("yield_body"):
			routine.yield_body()  # its work (or idle walk) is put down where it is
		else:
			routine.set("ticket", int(routine.get("ticket")) + 1)
			routine.set("errand", false)
			routine.set("working", false)
	stand_now(r)
	if r.id == COMPANION and r.state != "return":
		r.left_at = r.body.global_transform
	r.state = "find"
	r.ticket += 1
	r.greeted = false
	r.walker.stop()
	r.walker.rest_activity = "idle"
	return true

## The news is told (or the walk given up): the companion back to its mode, anyone else back to its round at home.
func end_find(contractor_id: String) -> void:
	var r: Resident = residents.get(contractor_id)
	if r == null or r.state != "find":
		return
	r.walker.stop()
	r.walker.rest_activity = "idle"
	if r.id == COMPANION:
		resume(r)
	else:
		pause(r, randf_range(2.0, 4.0))

## Genesis has just sent `requester`'s request to the user's phone (the server's "phone_sent"). Genesis talks with
## its hands; the asker, if it is free (not at work, not away from home on something else), walks over, faces it and
## talks too, then strolls home. Genesis' own requests it simply sends. Nothing here claims more than that report.
func pass_on(requester: String) -> void:
	var genesis := companion()
	if still or genesis == null or not is_instance_valid(genesis.body):
		return
	genesis.talk_timer = PASS_ON_SECONDS
	var r: Resident = residents.get(requester)
	if r == null or r == genesis or not free_to_visit(r):
		return
	visit(r)

## Genesis asking a contractor that reports to it (the server's "consult" record, consult.py). When it starts, a toast
## says so and Genesis walks over to the one asked (go_ask). A consult that failed says so and ends the walk; one that
## is done before Genesis gets there still ends with their moment's talk, then Genesis goes back. Only these records
## start anything; the answer itself is in Genesis' chat.
func on_consult(message: Dictionary) -> void:
	var asked := str(message.get("to", ""))
	var asker := display_name(str(message.get("from", COMPANION)))
	if asked == "" or not world.sidecar.is_ready():
		return
	match str(message.get("state", "")):
		"asking":
			world.ui.toast("%s is asking %s…" % [asker, display_name(asked)])
			go_ask(asked)
		"failed":
			world.ui.toast("%s couldn't ask %s just now." % [asker, display_name(asked)])
			var genesis := companion()
			if genesis and genesis.state == "ask" and genesis.asking == asked:
				finish_ask(genesis)

## Someone sets off to the contractor it is asking: Genesis on a consult or a round (the default visitor), or any agent on
## an errand (scripts/errands.gd, with the errand's id). It leaves what it was doing (walking with you, staying, at
## home, an idle walk or its routine's motions; where the companion was left is kept for "stay") and walks over. Asking
## someone else on the way, it turns to them instead. Not while held still, on another walk (bringing you a request,
## coming to find you, in a meeting), at its bench, or when either has no body here. True when it set off.
func go_ask(asked: String, visitor: String = COMPANION, errand_id: String = "") -> bool:
	var r: Resident = residents.get(visitor)
	var host: Resident = residents.get(asked)
	if still or r == null or not is_instance_valid(r.body) or host == null or host == r \
			or not is_instance_valid(host.body) or r.state in ["bring", "return", "find", "meeting", "held"] \
			or (r.id != COMPANION and r.work != ""):
		return false
	var routine = routines.get(visitor)
	if routine != null and r.id != COMPANION and r.state != "ask":
		if routine.has_method("yield_body"):
			routine.yield_body()  # its idle walk or motions are put down where they are
		else:
			routine.set("ticket", int(routine.get("ticket")) + 1)
	stand_now(r)
	if r.state != "ask":
		if r.id == COMPANION:
			r.left_at = r.body.global_transform
		r.state = "ask"
		r.ticket += 1
		r.greeted = false
		r.walker.stop()
	r.asking = asked
	r.errand = errand_id
	r.ask_gap = MEET_GAP
	r.visit_spent = 0.0
	r.visit_left = -1.0
	r.timer = 0.0
	r.walker.rest_activity = "idle"
	return true

## On its way to the one asked (wherever it is now, looked for again every second), then a moment's talk, both with
## their hands (the one asked turns to it if it is free; at its bench only its head turns), then back to its mode. It
## gives up after VISIT_LIMIT seconds (ERRAND_LIMIT on an errand) rather than chase anyone about. On an errand it stays
## until scripts/errands.gd ends the talk from the record, talking with its hands while it has a line.
func ask_update(r: Resident, delta: float) -> void:
	var asked: Resident = residents.get(r.asking)
	var walker = r.walker
	if asked == null or not is_instance_valid(asked.body):
		finish_ask(r)
		return
	if r.visit_left >= 0.0:
		walker.face(asked.body.global_position)
		if r.errand != "":
			walker.rest_activity = "talk" if r.talk_timer > 0.0 else "idle"
			return
		r.visit_left -= delta
		if r.visit_left < 0.0:
			finish_ask(r)
		return
	r.visit_spent += delta
	var apart := flat(asked.body.global_position - r.body.global_position).length()
	if asked.state == "rest" and apart < RISE_FOR and r.ask_gap <= MEET_GAP:
		# The one it comes to sits at home (not at work): it gets up as the visitor comes near, so they meet standing.
		stand_now(asked)
	if apart <= r.ask_gap + 0.5:
		# Near enough: it slows into its stop over its last steps (the walk cut short), not at once.
		walker.ease_stop()
		walker.face(asked.body.global_position)
		if r.ask_gap > MEET_GAP:
			walker.rest_activity = "idle"  # at the door, waiting its turn
			return
		walker.rest_activity = "idle" if r.errand != "" else "talk"
		r.visit_left = PASS_ON_SECONDS
		var stay := ERRAND_LIMIT if r.errand != "" else PASS_ON_SECONDS
		if free_to_visit(asked):
			stand_now(asked)
			asked.walker.stop()
			asked.gaze = atan2(r.body.global_position.x - asked.body.global_position.x,
				r.body.global_position.z - asked.body.global_position.z)
			pause(asked, stay + randf_range(2.0, 4.0))
			if r.errand == "":
				asked.talk_timer = PASS_ON_SECONDS
	elif r.visit_spent > (ERRAND_LIMIT if r.errand != "" else VISIT_LIMIT):
		finish_ask(r)
	else:
		r.timer -= delta
		if r.timer <= 0.0 or not walker.is_moving():
			r.timer = 1.0
			walker.walk_toward(meet_point(r.body.global_position, asked.body.global_position, r.ask_gap))

## Whether `visitor` is on its errand walk to `asked` and there (talking, not waiting at the door).
func arrived_at(visitor: String) -> bool:
	var r: Resident = residents.get(visitor)
	return r != null and r.state == "ask" and r.visit_left >= 0.0

## A thread between agents is running with this one in it (scripts/meetings.gd): it leaves what it was doing
## (walking with you, strolling, sitting; not work, not an errand bringing you something) and walks to `spot`, then
## faces `centre` until leave_meeting(). False when it can't (no body, held still, at work, on an errand).
func join_meeting(contractor_id: String, spot: Vector3, centre: Vector3) -> bool:
	var r: Resident = residents.get(contractor_id)
	if r == null or still or not is_instance_valid(r.body) or r.work != "" or r.state in ["bring", "return", "held", "find"]:
		return false
	stand_now(r)
	if r.state == "ask":
		r.asking = ""
	if r.id == COMPANION and r.state not in ["meeting", "home"]:
		r.left_at = r.body.global_transform
	r.state = "meeting"
	r.ticket += 1
	r.greeted = false
	r.meet_spot = spot
	r.meet_centre = centre
	r.walker.rest_activity = "idle"
	if flat(spot - r.body.global_position).length() > 0.4:
		r.walker.go_to(spot)
	else:
		r.walker.stop()
	return true

## The thread is over (or the server went away): back to its routine, or for the companion its mode.
func leave_meeting(contractor_id: String) -> void:
	var r: Resident = residents.get(contractor_id)
	if r == null or r.state != "meeting":
		return
	r.walker.stop()
	r.walker.rest_activity = "idle"
	if r.id == COMPANION:
		resume(r)
	else:
		pause(r, randf_range(3.0, 6.0))

## In a meeting: once there, it faces the middle; it talks with its hands while its line is new.
func meeting_update(r: Resident) -> void:
	if not r.walker.is_moving():
		r.walker.face(r.meet_centre)
	r.walker.rest_activity = "talk" if r.talk_timer > 0.0 else "idle"

## The walk to ask someone is over (talked, gave up, or the consult failed): the companion back to its mode, anyone
## else back to its round at home (its routine takes it up again after a pause). The one it talked with goes on.
func finish_ask(r: Resident) -> void:
	var asked: Resident = residents.get(r.asking)
	var was_errand := r.errand != ""
	r.asking = ""
	r.errand = ""
	r.ask_gap = MEET_GAP
	r.walker.stop()
	r.walker.rest_activity = "idle"
	if was_errand and asked != null and asked.state == "pause" and is_instance_valid(asked.body):
		asked.timer = minf(asked.timer, randf_range(2.0, 4.0))
	if r.id == COMPANION:
		resume(r)
	elif r.state == "ask":
		pause(r, randf_range(2.0, 4.0))

## Not at work, not away from home on something else, not walking over already.
func free_to_visit(r: Resident) -> bool:
	return is_instance_valid(r.body) and r.work == "" and r.state in ["pause", "stroll", "attend", "rest"]

func visit(r: Resident) -> void:
	stand_now(r)
	r.state = "visit"
	r.ticket += 1
	r.timer = 0.0
	r.visit_spent = 0.0
	r.visit_left = -1.0

## On its way to Genesis (wherever Genesis is now, looked for again every second), then a moment's talk, then home.
## It gives up after VISIT_LIMIT seconds rather than chase Genesis about.
func visit_update(r: Resident, delta: float) -> void:
	var genesis := companion()
	var walker = r.walker
	if genesis == null or not is_instance_valid(genesis.body):
		r.question = ""
		pause(r, 2.0)
		return
	if r.visit_left >= 0.0:
		r.visit_left -= delta
		walker.face(genesis.body.global_position)
		if r.visit_left < 0.0:
			walker.rest_activity = "idle"
			r.question = ""
			pause(r, randf_range(3.0, 6.0))
		return
	r.visit_spent += delta
	var apart := flat(genesis.body.global_position - r.body.global_position).length()
	if genesis.state == "rest" and apart < RISE_FOR:
		stand_now(genesis)  # Genesis, sitting at home, gets up as it comes near
	if apart <= MEET_GAP + 0.5:
		walker.ease_stop()
		walker.face(genesis.body.global_position)
		walker.rest_activity = "talk"
		genesis.talk_timer = PASS_ON_SECONDS
		r.visit_left = PASS_ON_SECONDS
	elif r.visit_spent > VISIT_LIMIT:
		walker.stop()
		r.question = ""
		pause(r, 2.0)
	else:
		r.timer -= delta
		if r.timer <= 0.0 or not walker.is_moving():
			r.timer = 1.0
			walker.walk_toward(meet_point(r.body.global_position, genesis.body.global_position))

## The server's `questions` report (questions.py). A question seen for the first time, still open and filed in the last
## QUESTION_NEWS seconds sends its asker over to Genesis; a question that is no longer open ends its walk.
func on_questions(report: Dictionary) -> void:
	if not world.sidecar.is_ready():
		return
	var open := {}
	for q in report.get("items", []):
		var id := str(q.get("id", ""))
		if id == "":
			continue
		var status := str(q.get("status", ""))
		if status in QUESTION_OPEN:
			open[id] = true
		if questions_seen.has(id):
			continue
		questions_seen[id] = true
		if status not in QUESTION_OPEN or not recently(str(q.get("asked_at", ""))) or str(q.get("job_id", "")) != "":
			continue  # a job's question goes straight to you (its find), not over to Genesis
		var r: Resident = residents.get(str(q.get("asker", "")))
		if r == null or r.id == COMPANION or still or r.question != "":
			continue
		r.question = id
		r.question_wait = 0.0
	for r: Resident in residents.values():
		if r.question != "" and not open.has(r.question):
			drop_question(r)

## Within QUESTION_NEWS seconds of now (the server writes UTC times with an offset).
static func recently(at: String) -> bool:
	if at.length() < 19:
		return false
	var age := Time.get_unix_time_from_system() - Time.get_unix_time_from_datetime_string(at.left(19))
	return age >= -QUESTION_NEWS and age <= QUESTION_NEWS

## Waiting to set off with a question: it goes as soon as it is free (its lead reported as waiting, nobody talking to
## it); update() gives the walk up after QUESTION_START seconds. True when it has set off.
func question_visit_update(r: Resident) -> bool:
	if free_to_visit(r) and not talking_to(r.id) and not still:
		visit(r)
		return true
	return false

## The question it was taking to Genesis is over (answered, expired, withdrawn) or no longer known (offline): the
## walk ends where it is, and it strolls home after a moment. Genesis stops talking about it.
func drop_question(r: Resident) -> void:
	if r.question == "":
		return
	r.question = ""
	if r.state != "visit":
		return
	if r.visit_left >= 0.0:
		var genesis := companion()
		if genesis != null:
			genesis.talk_timer = 0.0
	r.walker.stop()
	r.walker.rest_activity = "idle"
	pause(r, randf_range(2.0, 4.0))

## Whether someone is taking question `question_id` to Genesis, or about to (Genesis waits for it before bringing the
## question on to the user: scripts/couriers.gd).
func asking(question_id: String) -> bool:
	if question_id == "":
		return false
	for r: Resident in residents.values():
		if r.question == question_id and is_instance_valid(r.body):
			return true
	return false

## The companion says a short line (a notice): it talks with its hands for a moment where it stands.
func speak(seconds: float = 2.4) -> void:
	var r := companion()
	if r != null:
		r.talk_timer = seconds

## In words, for the contractor page and toasts.
func companion_status() -> String:
	var r := companion()
	if r == null:
		return ""
	match companion_mode:
		"follow":
			return "Walks with you"
		"stay":
			return "Staying where you left it"
	if r.state == "home":
		return "On its way home"
	# Its home as the world names it: "the cliff house".
	var home := Records.home_phrase(world, r.id)
	return "At home in " + home if home != "" else "At home"

## F: walk with me, or stay here.
func toggle_companion() -> void:
	var r := companion()
	if r == null:
		return
	var next := "stay" if companion_mode == "follow" else "follow"
	set_companion_mode(next)
	world.ui.toast("%s walks with you." % display_name(r.id) if next == "follow" else "%s stays here." % display_name(r.id))

## G: talk to the companion when it is near.
func talk_to_companion() -> void:
	var r := companion()
	if r == null or not is_instance_valid(r.body):
		return
	if flat(world.player.global_position - r.body.global_position).length() <= COMPANION_REACH:
		world.ui.show_contractor(r.id)
	else:
		world.ui.toast("%s isn't nearby. Press F and it comes to you." % display_name(r.id))

func display_name(contractor_id: String) -> String:
	return str(world.contractor_record(contractor_id).get("name", contractor_id.capitalize()))

## F and G, as single keys: not while typing, and G (like E) not while a panel is open.
func _unhandled_key_input(event: InputEvent) -> void:
	var key := event as InputEventKey
	if key == null or not key.pressed or key.echo or key.ctrl_pressed or key.meta_pressed or key.alt_pressed:
		return
	if world == null or world.player.keyboard_is_busy():
		return
	if key.physical_keycode == KEY_F:
		toggle_companion()
		get_viewport().set_input_as_handled()
	elif key.physical_keycode == KEY_G and not world.player.panel_open:
		talk_to_companion()
		get_viewport().set_input_as_handled()

# ---- looking --------------------------------------------------------------------------------------------------

## The contractor whose conversation is open, or "".
func talking_partner() -> String:
	var ui = world.ui
	if ui == null or not is_instance_valid(ui.modal) or not ui.modal.visible or ui.current_view != "contractor":
		return ""
	return ui.contractor_page.contractor_id

func talking_to(contractor_id: String) -> bool:
	return talking_partner() == contractor_id

## The player looks at `body` from within `reach`: within about 25 degrees of the middle of the view by
## default (`cone` is the cosine; 0.5 is anywhere in view).
func looked_at(body: Node3D, reach: float, cone: float = 0.9) -> bool:
	var camera: Camera3D = world.player.camera
	var toward := body.global_position + Vector3(0, 1.2, 0) - camera.global_position
	if toward.length() > reach:
		return false
	return (-camera.global_basis.z).dot(toward.normalized()) > cone

## No wall between the body's eyes and the player's: three lines of sight (straight, and a shoulder's width
## to either side), so a post or a rail upright does not hide someone standing just beyond it.
func can_see(body: Node3D) -> bool:
	var space := body.get_world_3d().direct_space_state
	var eyes := body.global_position + Vector3(0, 1.5, 0)
	var target: Vector3 = world.player.camera.global_position
	var across := flat(target - eyes).cross(Vector3.UP).normalized() * 0.3
	for offset in [Vector3.ZERO, across, -across]:
		var query := PhysicsRayQueryParameters3D.create(eyes + offset, target + offset)
		query.exclude = [world.player.get_rid()]
		if space.intersect_ray(query).is_empty():
			return true
	return false

static func flat(v: Vector3) -> Vector3:
	return Vector3(v.x, 0.0, v.z)
