extends Node
## Couriers: Genesis brings the user its own requests in person (its drafts for new contractors, and a question a
## contractor asked it that it passed on to the user). Only what the Agora server reports starts a delivery; what the
## other agents send waits on its page (Approvals, the Work tab, the Mail tab). Presentation only: no AI runs here,
## nothing costs anything, and a walk is never evidence of work.
##
## Genesis brings its request from wherever it is, holding an envelope (in the asker's colour for a question), walks to
## the user and stops a couple of metres in front, facing them; if they move, it follows at its own walking pace. E
## opens the item: Approvals with its card in view. Once every item is opened or resolved (decided anywhere: the card,
## the phone; a question expired or withdrawn), it puts the envelope away and goes back to walking with you, staying,
## or home (scripts/residents.gd). Walked away from, it waits a little and goes back, and that item is not brought
## again this session (the Approvals button keeps its count). Walking with you, it hangs back while you talk to
## someone else and brings it afterwards; a question it brings once the asker's walk over to it is done
## (scripts/residents.gd). While the server is offline nothing is sent, and an errand under way ends. While you use a
## screen nobody walks (DECISIONS 257): an errand under way goes back to waiting, and what it carries reaches you through
## the screen's overlay (scripts/browser/screen_notices.gd: it is a card or question, so it waits on you there); it is
## brought once you leave the screen, unless the "While you played" toast carried it (delivered_at_screen()). It is never
## given up as ignored for being left standing at a screen.
const Walker = preload("res://scripts/walker.gd")
const Records = preload("res://scripts/ui/records.gd")
const Kit = preload("res://scripts/geometry.gd")
const COMPANION := "genesis"
## It presents this far in front of the user: nearer, what it holds sinks behind the E prompt and the ornament of
## someone looking straight ahead.
const PRESENT_DISTANCE := 2.4
## The user moves off: beyond REAPPROACH it comes closer once they stand; beyond WALKED_AWAY it waits, then goes.
const REAPPROACH := 3.6
const WALKED_AWAY := 8.0
const WAIT_SECONDS := 8.0
## Standing before the user this long (no window open) without being opened, it goes back.
const PATIENCE := 45.0
## An errand that has not reached the user in this long is given up.
const ERRAND_LIMIT := 150.0
## A failed run found on connecting is brought only if it ended this recently and is its contractor's latest.
const RECENT_FAILURE := 12 * 3600
## The envelope's seal.
const SEAL_GOLD := Color("d2a84c")
## Genesis holds its draft in its right hand, facing the way it faces.
const IN_HAND := Vector3(0.0, 0.02, 0.07)

## One thing to bring, as the Agora server reported it.
class Item:
	var key := ""
	## "approval", "failure", "mail" or "question".
	var kind := ""
	var id := ""
	var sender := ""
	## The approval's kind, the run's status, or "mail".
	var what := ""
	var title := ""
	## Who asked a question (its sender is Genesis, who brings it).
	var asker := ""

## Genesis with its own request. `state`: "idle" (not bringing anything), "bring" (to the user), "present" (before
## them) or "wait" (they walked off).
class Carrier:
	var node: Node3D
	var body: Node3D
	var walker: Node
	var companion := false
	var state := "idle"
	var sender := ""
	var items: Array[Item] = []
	var envelope: Node3D
	var entry := {}
	var timer := 0.0
	var clock := 0.0
	var patience := 0.0
	var away := 0.0
	var retarget := 0.0
	var target := Vector3.INF
	var ticket := 0
	var spoke := false
	## Getting no nearer to where it is going: the nearest it has been, and for how long not nearer.
	var nearest := INF
	var stall := 0.0

var world: Node3D
## Genesis while it brings its own request, or null.
var companion: Carrier
## Everything seen this session that may be brought, by key ("approval:<id>", "run:<id>", "mail:<uid>").
var items := {}
## Keys waiting for Genesis to bring them, oldest first.
var waiting: Array[String] = []
## Keys never to bring again this session, with why: opened, seen, resolved, ignored, old.
var done := {}
## Real task runs seen running this session: their failure is news whenever it arrives.
var running := {}
## Captures of named views hold everyone still: no deliveries.
var still := false
var check_clock := 0.0

func setup(owner_world: Node3D, hold_still: bool = false) -> void:
	world = owner_world
	still = hold_still
	var sidecar: Node = world.sidecar
	sidecar.approvals_changed.connect(on_approvals)
	sidecar.mail_changed.connect(on_mail)
	sidecar.questions_changed.connect(on_questions)
	sidecar.received.connect(on_message)
	sidecar.state_changed.connect(on_state)

func _exit_tree() -> void:
	for c in carriers():
		c.entry = {}
		c.items.clear()
	companion = null

func held() -> bool:
	return still or (world.residents != null and world.residents.still)

## Genesis while it brings something, as a list (scripts/nordic/traces.gd reads the walks a record started).
func carriers() -> Array[Carrier]:
	var all: Array[Carrier] = []
	if companion != null:
		all.append(companion)
	return all

# ---- what the Agora server reports --------------------------------------------------------------------------

func on_approvals(approvals: Dictionary) -> void:
	# Disconnecting empties the list: that says nothing about any request.
	if not world.sidecar.is_ready():
		return
	var pending := {}
	for record in approvals.get("items", []):
		if record.get("status") == "pending":
			pending[str(record.get("id", ""))] = record
	for id in pending:
		var record: Dictionary = pending[id]
		var payload: Dictionary = record.get("payload", {})
		var title := str(payload.get("title", payload.get("name", record.get("summary", ""))))
		add_item("approval:" + id, "approval", id, str(record.get("requested_by", "")), str(record.get("kind", "")), title)
	for key in items.keys():
		if str(key).begins_with("approval:") and not pending.has(str(key).trim_prefix("approval:")):
			finish_item(key, "resolved")
	dispatch()

## Important mail the desk sorted: brought while it is fresh (arrived in the last day) and the user hasn't seen it.
func on_mail(mail: Dictionary) -> void:
	if not world.sidecar.is_ready():
		return
	for message in mail.get("important", []):
		var id := str(int(message.get("uid", 0)))
		var key := "mail:" + id
		if message.get("seen", false):
			finish_item(key, "seen")
			done[key] = "seen"
		elif not message.get("fresh", false):
			if not items.has(key):
				done[key] = "old"
		else:
			add_item(key, "mail", id, "correspondent", "mail", "%s: %s" % [message.get("from", ""), message.get("subject", "")])
	dispatch()

## Questions contractors asked Genesis (questions.py): one waiting for the user (`with_you`) Genesis brings; one that
## is no longer waiting (answered, expired, withdrawn) is over.
func on_questions(report: Dictionary) -> void:
	if not world.sidecar.is_ready():
		return
	var waiting_now := {}
	for q in report.get("items", []):
		var id := str(q.get("id", ""))
		if q.get("status") != "with_you" or id == "" or str(q.get("job_id", "")) != "":
			continue  # a job's question is brought by its own agent (its find, scripts/finds.gd), not by Genesis
		waiting_now[id] = true
		var item := add_item("question:" + id, "question", id, COMPANION, "question", str(q.get("text", "")))
		if item != null:
			item.asker = str(q.get("asker", ""))
	for key in items.keys():
		if str(key).begins_with("question:") and not waiting_now.has(str(key).trim_prefix("question:")):
			finish_item(key, "resolved")
	dispatch()

## Runs: the snapshot on connecting ("runs") and each change ("run"). Only real tasks that end failed or interrupted.
func on_message(message: Dictionary) -> void:
	match message.get("type"):
		"runs":
			for run in message.get("items", []):
				consider_run(run)
			dispatch()
		"run":
			consider_run(message)
			dispatch()

func consider_run(run: Dictionary) -> void:
	if run.get("source") != "task":
		return
	var id := str(run.get("id", ""))
	var status := str(run.get("status", ""))
	if status == "running":
		running[id] = true
		return
	if status not in ["failed", "interrupted"]:
		return
	var key := "run:" + id
	if items.has(key) or done.has(key):
		return
	if not running.has(id) and not recent_failure(run):
		done[key] = "old"
		return
	add_item(key, "failure", id, str(run.get("contractor_id", "")), status, str(run.get("title", "")))

## A failure the world did not see happen is news only if it is recent and nothing has run for that contractor since.
func recent_failure(run: Dictionary) -> bool:
	var ended := str(run.get("finished_at", ""))
	if ended.length() < 19:
		return false
	var age := Time.get_unix_time_from_system() - Time.get_unix_time_from_datetime_string(ended.left(19))
	if age > RECENT_FAILURE:
		return false
	var latest: Dictionary = world.sidecar.latest_run(str(run.get("contractor_id", "")))
	return latest.get("id", "") == run.get("id", "")

func on_state(state: String, _detail: String) -> void:
	if state == "ready":
		# What is still waiting arrives again with the server's snapshots, and is looked at then.
		return
	# Offline: nothing about any item is known now. An errand under way ends; what it carried was not delivered, so it
	# is looked at again when the server is back.
	if companion != null:
		companion.items.clear()
		finish(companion)
	items.clear()
	waiting.clear()

func add_item(key: String, kind: String, id: String, sender: String, what: String, title: String) -> Item:
	if items.has(key) or done.has(key) or id == "" or sender == "":
		return null
	var item := Item.new()
	item.key = key
	item.kind = kind
	item.id = id
	item.sender = sender
	item.what = what
	item.title = title
	items[key] = item
	waiting.append(key)
	return item

## An item is over (opened, seen, resolved, read, ignored): it is never brought again this session, and Genesis, if it
## carries it, lets it go (and goes back once it carries nothing).
func finish_item(key: String, why: String) -> void:
	if not items.has(key):
		return
	done[key] = why
	items.erase(key)
	waiting.erase(key)
	var c := companion
	if c == null:
		return
	var kept: Array[Item] = []
	for item in c.items:
		if item.key != key:
			kept.append(item)
	if kept.size() == c.items.size():
		return
	c.items = kept
	if c.items.is_empty():
		finish(c)
	else:
		refresh(c)

# ---- sending --------------------------------------------------------------------------------------------------

## Hands Genesis what it brings: added to what it is already bringing, or a new errand. Only Genesis' own items are
## brought (the others' wait on their pages). Nothing goes out while the server is offline or the world is held.
func dispatch() -> void:
	if not world.sidecar.is_ready() or held() or at_screen():
		return
	for key in waiting.duplicate():
		var item: Item = items.get(key)
		if item == null:
			waiting.erase(key)
			continue
		if item.sender != COMPANION:
			continue
		# A question whose asker is still taking it over to Genesis: Genesis brings it on once they have talked.
		if item.kind == "question" and world.residents.asking(item.id):
			continue
		if companion != null and companion.state != "idle":
			companion.items.append(item)
			waiting.erase(key)
			refresh(companion)
			continue
		if start_companion(item):
			waiting.erase(key)

func begin_bringing(c: Carrier) -> void:
	c.state = "bring"
	c.retarget = 0.0
	c.target = Vector3.INF
	if c.envelope == null:
		show_envelope(c)
	register(c)

## Genesis brings its own request, from wherever it is; false while it can't (held, or still walking back).
func start_companion(item: Item) -> bool:
	var residents = world.residents
	var talking: String = residents.talking_partner()
	# Busy with someone else: Genesis waits until the conversation is over.
	if talking != "" and talking != COMPANION:
		return false
	var r = residents.companion()
	if r == null or not residents.begin_bring():
		return false
	var c := Carrier.new()
	c.companion = true
	c.node = r.body
	c.walker = r.walker
	c.sender = COMPANION
	c.items = [item]
	c.walker.yield_reach = 0.45
	c.walker.yield_lead = 0.15
	companion = c
	begin_bringing(c)
	return true

# ---- every frame ----------------------------------------------------------------------------------------------

func _process(delta: float) -> void:
	if world == null:
		return
	check_clock -= delta
	if check_clock <= 0.0:
		check_clock = 0.25
		check_seen()
		dispatch()
	if companion != null:
		var talking: String = world.residents.talking_partner()
		if at_screen() and is_instance_valid(companion.node) and world.residents.is_bringing():
			# You began using a screen: nobody walks over meanwhile; what it carries waits, and the overlay shows it.
			postpone_companion()
		elif not world.residents.is_bringing() or not is_instance_valid(companion.node):
			# F, or the page's buttons, sent Genesis elsewhere: the errand is over (the count stays in Approvals).
			drop_companion()
		elif talking != "" and talking != COMPANION:
			# The user is talking to someone else: Genesis hangs back and brings it once they are done.
			if world.residents.companion_mode == "follow":
				postpone_companion()
			else:
				companion.walker.stop()
				companion.walker.face(world.player.global_position)
				hold_in_hand(companion)
		else:
			match companion.state:
				"bring":
					bring_update(companion, delta)
				"present":
					present_update(companion, delta)
				"wait":
					wait_update(companion, delta)
			hold_in_hand(companion)

## Walking to the user, keeping up with where they are; it presents once it stands before them. When the way to
## the spot in front passes by the user, it goes round them first (a walker keeps out of the user's way, so a path
## through where they stand would never get there).
func bring_update(c: Carrier, delta: float) -> void:
	c.clock += delta
	if c.clock > ERRAND_LIMIT:
		give_up(c)
		return
	var here := flat(c.node.global_position)
	var player := flat(world.player.global_position)
	if c.target.is_finite():
		var left := here.distance_to(c.target)
		if left < c.nearest - 0.2:
			c.nearest = left
			c.stall = 0.0
		else:
			c.stall += delta
		if c.stall > 3.0:
			# Getting no nearer (someone in the way): close enough, it presents where it is; otherwise a new way.
			if here.distance_to(player) < REAPPROACH:
				arrive(c)
				return
			c.target = Vector3.INF
			c.retarget = 0.0
	c.retarget -= delta
	if c.retarget > 0.0:
		return
	c.retarget = 0.3
	var spot := meeting_spot(c)
	var via := round_the_user(c, spot)
	var goal := via if via.is_finite() else spot
	if c.target.is_finite() and flat(goal - c.target).length() < 0.7 and c.walker.mode != Walker.Mode.STILL:
		return
	if not via.is_finite() and flat(spot - here).length() < 0.25:
		arrive(c)
		return
	c.target = goal
	c.nearest = here.distance_to(goal)
	c.stall = 0.0
	c.ticket += 1
	var ticket := c.ticket
	c.walker.go_to(goal, func(reached: bool):
		if ticket != c.ticket or c.state != "bring":
			return
		if via.is_finite():
			# Round the user: on to the spot in front.
			c.target = Vector3.INF
			c.retarget = 0.0
		elif reached or flat(world.player.global_position - c.node.global_position).length() < REAPPROACH:
			arrive(c))

## A point beside the user, on the carrier's side and a little ahead, when the straight way from the carrier to
## `spot` passes within 1.2 m of them; INF when it does not.
func round_the_user(c: Carrier, spot: Vector3) -> Vector3:
	var player := flat(world.player.global_position)
	var from := flat(c.node.global_position)
	var closest := Geometry3D.get_closest_point_to_segment(player, from, spot)
	if closest.distance_to(player) > 1.2 or from.distance_to(player) > 7.0:
		return Vector3.INF
	var ahead := (spot - player).normalized()
	var side := Vector3(-ahead.z, 0.0, ahead.x)
	if (from - player).dot(side) < 0.0:
		side = -side
	return flat(c.walker.nearest_floor(player + side * 1.6 + ahead * 0.3))

## Far off, it heads for the user; closer in, for the spot right in front of them, or when that is taken (a wall,
## someone standing there) a free spot a little to one side: the least turned, and of two alike the nearer, so it
## does not squeeze round the user to reach the far side.
func meeting_spot(c: Carrier) -> Vector3:
	var player: Node3D = world.player
	var here := flat(player.global_position)
	var from := flat(c.node.global_position)
	if from.distance_to(here) > 7.0:
		return flat(c.walker.nearest_floor(here + (from - here).normalized() * PRESENT_DISTANCE))
	var forward := flat(-player.global_basis.z).normalized()
	var best := Vector3.INF
	var best_score := INF
	for turn: float in [0.0, 0.6, -0.6, 1.0, -1.0, 1.4, -1.4]:
		var want := here + forward.rotated(Vector3.UP, turn) * PRESENT_DISTANCE
		var at := flat(c.walker.nearest_floor(want))
		if at.distance_to(want) > 0.2 or not clear_of_others(c, at):
			continue
		var score := absf(turn) * 2.5 + at.distance_to(from) * 0.4
		if score < best_score:
			best_score = score
			best = at
	return best if best.is_finite() else flat(c.walker.nearest_floor(here + forward * PRESENT_DISTANCE))

## Nobody stands there (another walker, a resident).
func clear_of_others(c: Carrier, at: Vector3) -> bool:
	for other in Walker.everyone:
		if other != c.walker and is_instance_valid(other.mover) and flat(other.mover.global_position).distance_to(at) < 1.0:
			return false
	return true

func arrive(c: Carrier) -> void:
	c.state = "present"
	c.away = 0.0
	c.walker.stop()
	c.walker.face(world.player.global_position)

## Before the user, facing them, the envelope held out. It comes closer if they step back and stand, waits if
## they walk off, and goes back once they have left it long enough.
func present_update(c: Carrier, delta: float) -> void:
	var player: Node3D = world.player
	var distance := flat(player.global_position - c.node.global_position).length()
	c.walker.face(player.global_position)
	if c.companion and not c.spoke and not world.ui.modal.visible and distance < REAPPROACH + 1.0:
		c.spoke = true
		world.notices.say_now("bring:" + ",".join(PackedStringArray(c.items.map(func(item): return item.key))), companion_line(c))
		c.walker.rest_activity = "talk"
		c.timer = 2.6
	if c.companion and c.timer > 0.0:
		c.timer -= delta
		if c.timer <= 0.0:
			c.walker.rest_activity = "idle"
	if distance > WALKED_AWAY:
		c.state = "wait"
		c.timer = WAIT_SECONDS
		return
	var moving := flat((player as CharacterBody3D).velocity).length() > 0.5
	if distance > REAPPROACH:
		c.away += delta
		if c.away > 1.2 and not moving:
			c.state = "bring"
			c.retarget = 0.0
			c.target = Vector3.INF
		return
	c.away = 0.0
	if not world.ui.modal.visible:
		c.patience += delta
	if c.patience > PATIENCE:
		give_up(c)

func wait_update(c: Carrier, delta: float) -> void:
	c.timer -= delta
	c.walker.face(world.player.global_position)
	if flat(world.player.global_position - c.node.global_position).length() < WALKED_AWAY - 2.0:
		c.state = "bring"
		c.retarget = 0.0
		c.target = Vector3.INF
		return
	if c.timer <= 0.0:
		give_up(c)

## Whether you are using a screen, or sitting facing one that shows a page (scripts/breakpoints.gd walk_held()): nobody
## walks into that view.
func at_screen() -> bool:
	var points = world.get("breakpoints")
	return points != null and points.walk_held()

## The "While you played" toast, as you left a screen, carried Genesis' waiting requests: they aren't brought again.
func delivered_at_screen() -> void:
	for key in waiting.duplicate():
		var item: Item = items.get(key)
		if item != null and item.sender == COMPANION:
			done[key] = "overlay"
			items.erase(key)
			waiting.erase(key)

## Leaving a screen with few things waiting: Genesis' requests whose card the overlay showed there (`shown`, subjects
## "card:<id>" / "question:<id>") aren't walked over again, as an agent's find isn't (scripts/finds.gd pass_over());
## the rest it brings as usual.
func shown_at_screen(shown: Dictionary) -> void:
	for key in waiting.duplicate():
		var item: Item = items.get(key)
		if item == null or item.sender != COMPANION:
			continue
		var subject := ("question:" if item.kind == "question" else "card:") + item.id
		if shown.has(subject):
			done[key] = "shown"
			items.erase(key)
			waiting.erase(key)

## Left unopened: what it carried is not brought again this session, and it goes back.
func give_up(c: Carrier) -> void:
	for item in c.items:
		done[item.key] = "ignored"
		items.erase(item.key)
		waiting.erase(item.key)
	c.items.clear()
	finish(c)

## Done: the envelope is put away, and Genesis goes back to its mode.
func finish(c: Carrier) -> void:
	unregister(c)
	put_away(c)
	c.items.clear()
	c.sender = ""
	c.ticket += 1
	companion = null
	c.walker.rest_activity = "idle"
	world.residents.end_bring()
	dispatch.call_deferred()

## Genesis' errand ended elsewhere (F, the page's buttons): tidy up without moving it; nothing is brought again.
func drop_companion() -> void:
	var c := companion
	companion = null
	for item in c.items:
		done[item.key] = "ignored"
		items.erase(item.key)
	c.items.clear()
	unregister(c)
	put_away(c)
	# Cut off mid-line: no gesture left behind.
	if c.walker.rest_activity == "talk":
		c.walker.rest_activity = "idle"

## Genesis walks with the user, who has started talking to someone else: it falls back behind them (hanging back,
## scripts/residents.gd) and brings its request again when the conversation is over.
func postpone_companion() -> void:
	var c := companion
	companion = null
	for index in c.items.size():
		waiting.insert(index, c.items[index].key)
	c.items.clear()
	unregister(c)
	put_away(c)
	c.walker.rest_activity = "idle"
	world.residents.end_bring()

## The user travelled (the number keys): Genesis, if it walks with them and brings something, arrives with them and
## carries on.
func player_travelled() -> void:
	if companion == null or world.residents.companion_mode != "follow":
		return
	var player: Node3D = world.player
	var forward := flat(-player.global_basis.z).normalized()
	companion.ticket += 1
	var behind := player.global_position - forward * 2.0 + Vector3(-forward.z, 0, forward.x)
	companion.walker.place(behind, atan2(forward.x, forward.z))
	companion.target = Vector3.INF
	companion.retarget = 0.0
	companion.state = "bring"
	# A brief appear, as when it arrives with you walking behind.
	companion.node.scale = Vector3.ONE * 0.3
	var appear := create_tween().tween_property(companion.node, "scale", Vector3.ONE, 0.7)
	appear.set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)

# ---- opening --------------------------------------------------------------------------------------------------

## E on Genesis while it brings something.
func open_companion() -> void:
	if companion != null:
		open(companion)

## E: the first thing it carries. Approvals open together (the page shows them all, the carried one in view); a
## failure opens its contractor's Work tab.
func open(c: Carrier) -> void:
	if c.items.is_empty():
		return
	# Questions and approvals are on one page, a question's card first.
	var approvals := c.items.filter(func(item): return item.kind == "question")
	approvals.append_array(c.items.filter(func(item): return item.kind == "approval"))
	if not approvals.is_empty():
		for item in approvals:
			finish_item(item.key, "opened")
		world.ui.show_approvals(true, approvals[0].id)
		return
	var first: Item = c.items[0]
	if first.kind == "mail":
		# The Mail tab shows them all.
		for item in c.items.filter(func(item): return item.kind == "mail"):
			finish_item(item.key, "opened")
		world.ui.show_contractor(first.sender, "mail")
		return
	finish_item(first.key, "opened")
	world.ui.show_contractor(first.sender, "work")

## Seen another way counts as opened: the Approvals page, the contractor's Work or Mail tab.
func check_seen() -> void:
	var ui = world.ui
	if ui == null or not ui.modal.visible:
		return
	for key in items.keys():
		var item: Item = items[key]
		var seen := false
		match ui.current_view:
			"approvals", "work":
				seen = item.kind in ["approval", "question"]
			"contractor":
				var tab: String = ui.contractor_page.tab
				seen = ui.contractor_page.contractor_id == item.sender and ((item.kind == "failure" and tab == "work")
					or (item.kind == "mail" and tab == "mail"))
		if seen:
			finish_item(key, "seen")

func register(c: Carrier) -> void:
	unregister(c)
	# The action finds the carrier when pressed: a carrier holding a callable bound to itself would never be freed.
	c.entry = {"node": c.node, "label": "%s envelope" % possessive(c.sender), "prompt": prompt(c),
		"action": open_companion, "priority": true}
	world.interactables.append(c.entry)

func unregister(c: Carrier) -> void:
	if not c.entry.is_empty():
		world.interactables.erase(c.entry)
		c.entry = {}

## The envelope bundle and the prompt follow what it carries now.
func refresh(c: Carrier) -> void:
	if not c.entry.is_empty():
		c.entry["prompt"] = prompt(c)
	if c.envelope != null:
		put_away(c, false)
		show_envelope(c)

# ---- words ----------------------------------------------------------------------------------------------------

## "Review Genesis' draft", "Hear the Mason's question".
func prompt(c: Carrier) -> String:
	var owner := possessive(c.sender)
	var count := c.items.size()
	var questions := c.items.filter(func(item): return item.kind == "question")
	if c.companion and not questions.is_empty():
		if questions.size() < count:
			return "See what %s brings" % who(c.sender)
		var askers := questions.map(func(item): return item.asker)
		if askers.all(func(asker): return asker == askers[0]):
			return "Hear %s %s" % [possessive(askers[0]), "question" if count == 1 else "questions"]
		return "Hear the questions"
	var drafts := c.items.all(func(item): return item.what == "contractor.create")
	var what := ("draft" if count == 1 else "drafts") if drafts else ("request" if count == 1 else "requests")
	return "Review %s %s" % [owner, what]

## What Genesis says when it stands before you with its own request.
func companion_line(c: Carrier) -> String:
	var questions := c.items.filter(func(item): return item.kind == "question")
	if c.items.size() == 1 and questions.size() == 1:
		return upper_first("%s has a question I can't answer for you." % who(c.items[0].asker))
	if questions.size() == c.items.size():
		return "I have %d questions I can't answer for you." % c.items.size()
	if not questions.is_empty():
		return "I have %d things that need you: questions, and requests for your approval." % c.items.size()
	var drafts := c.items.filter(func(item): return item.what == "contractor.create")
	if c.items.size() == 1 and drafts.size() == 1:
		return "Here is my draft for a new contractor, %s. It needs your approval." % c.items[0].title
	if drafts.size() == c.items.size():
		return "I have %d drafts for new contractors. They need your approval." % c.items.size()
	if c.items.size() == 1:
		return "I have a request that needs your approval."
	return "I have %d requests that need your approval." % c.items.size()

## "Builder", "the Mailman", or a created contractor's name.
func who(contractor_id: String) -> String:
	var name := Records.contractor_name(world, contractor_id)
	return "the " + name if name == "Mailman" else name

func possessive(contractor_id: String) -> String:
	var name := who(contractor_id)
	return name + ("'" if name.ends_with("s") else "'s")

static func upper_first(text: String) -> String:
	return text.left(1).to_upper() + text.substr(1)

# ---- the envelope ---------------------------------------------------------------------------------------------

## The sender's envelope, or a small bundle of them, appearing in the carrier's hands.
## `grow`: it appears in the hands; otherwise (an errand taken up again after a load) it is simply there.
func show_envelope(c: Carrier, grow: bool = true) -> void:
	if c.envelope != null:
		return
	# A question is in its asker's colour, whoever carries it.
	var first: Item = c.items[0] if not c.items.is_empty() else null
	var record: Dictionary = world.contractor_record(first.asker if first != null and first.asker != "" else c.sender)
	var tint := Color(str(record.get("accent", "bdc9ac")))
	var bundle := Node3D.new()
	bundle.name = "Envelope"
	var count := clampi(c.items.size(), 1, 3)
	for index in count:
		var piece := MeshInstance3D.new()
		piece.name = "Envelope%d" % index
		piece.mesh = Kit.cached("envelope|%s" % tint.to_html(), func(): return envelope_mesh(tint))
		piece.material_override = Kit.vertex_color(0.7)
		# A bundle fans out, so it reads as more than one: the first in front, the others behind and turned.
		piece.position = Vector3((index - (count - 1) * 0.5) * 0.055, index * 0.02, -index * 0.01)
		piece.rotation.z = deg_to_rad([0.0, -10.0, 9.0][index])
		bundle.add_child(piece)
	c.envelope = bundle
	c.node.add_child(bundle)
	bundle.scale = Vector3.ONE * 0.9
	hold_in_hand(c)
	if not grow:
		return
	# It appears in the hands.
	var grown := bundle.scale
	bundle.scale = grown * 0.2
	create_tween().tween_property(bundle, "scale", grown, 0.35).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)

## Genesis holds its draft at its right hand, upright and facing where Genesis faces.
func hold_in_hand(c: Carrier) -> void:
	if c.envelope == null or not is_instance_valid(c.envelope):
		return
	var body := c.node
	var skeleton: Skeleton3D = body.get("skeleton")
	var hand := Vector3(0.24, 1.0, 0.18)
	if skeleton:
		var bone := skeleton.find_bone("DEF-hand.R")
		if bone >= 0:
			hand = body.to_local(skeleton.global_transform * skeleton.get_bone_global_pose(bone).origin)
	c.envelope.position = hand + IN_HAND
	c.envelope.basis = Basis(Vector3.RIGHT, deg_to_rad(-12.0)).scaled(c.envelope.basis.get_scale())

## The envelope goes (it shrinks away in the hands, or at once).
func put_away(c: Carrier, animate: bool = true) -> void:
	var bundle := c.envelope
	c.envelope = null
	if bundle == null or not is_instance_valid(bundle):
		return
	if not animate:
		bundle.queue_free()
		return
	var tween := create_tween()
	tween.tween_property(bundle, "scale", bundle.scale * 0.05, 0.3).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_IN)
	tween.tween_callback(bundle.queue_free)

## A 25 x 17 cm envelope in the sender's colour: the paper a little lighter, the flap darker, a gold seal. Faces +Z.
static func envelope_mesh(tint: Color) -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var w := 0.125
	var h := 0.085
	var t := 0.005
	var paper := tint.lerp(Color("f4ecdc"), 0.3)
	var back := paper.darkened(0.12)
	# The body: front, back and edges.
	var corners := [Vector3(-w, -h, t), Vector3(w, -h, t), Vector3(w, h, t), Vector3(-w, h, t)]
	quad(st, corners[0], corners[1], corners[2], corners[3], Vector3.BACK, paper)
	quad(st, Vector3(w, -h, -t), Vector3(-w, -h, -t), Vector3(-w, h, -t), Vector3(w, h, -t), Vector3.FORWARD, back)
	quad(st, Vector3(-w, h, t), Vector3(w, h, t), Vector3(w, h, -t), Vector3(-w, h, -t), Vector3.UP, back)
	quad(st, Vector3(-w, -h, -t), Vector3(w, -h, -t), Vector3(w, -h, t), Vector3(-w, -h, t), Vector3.DOWN, back)
	quad(st, Vector3(w, -h, t), Vector3(w, -h, -t), Vector3(w, h, -t), Vector3(w, h, t), Vector3.RIGHT, back)
	quad(st, Vector3(-w, -h, -t), Vector3(-w, -h, t), Vector3(-w, h, t), Vector3(-w, h, -t), Vector3.LEFT, back)
	# The flap: a V from the top corners, a shade deeper, just proud of the front.
	var z := t + 0.0012
	var tip := Vector3(0.0, -0.012, z)
	triangle(st, Vector3(-w, h, z), Vector3(w, h, z), tip, Vector3.BACK, tint.darkened(0.08))
	# The folds from the bottom corners, as thin darker strips.
	for side: float in [-1.0, 1.0]:
		var corner := Vector3(side * w, -h, z)
		var toward := (Vector3(0.0, 0.004, z) - corner).normalized()
		var across := Vector3(-toward.y, toward.x, 0.0) * 0.0018
		var end := Vector3(0.0, 0.004, z) - toward * 0.03
		quad(st, corner - across, end - across, end + across, corner + across, Vector3.BACK, paper.darkened(0.18))
	# The seal on the flap's point.
	var seal := tip + Vector3(0.0, 0.004, 0.0012)
	for k in 14:
		var a0 := TAU * k / 14.0
		var a1 := TAU * (k + 1) / 14.0
		var rim0 := seal + Vector3(cos(a0), sin(a0), 0) * 0.017
		var rim1 := seal + Vector3(cos(a1), sin(a1), 0) * 0.017
		triangle(st, seal, rim0, rim1, Vector3.BACK, SEAL_GOLD)
	return st.commit()

static func quad(st: SurfaceTool, a: Vector3, b: Vector3, c: Vector3, d: Vector3, normal: Vector3, tint: Color) -> void:
	triangle(st, a, b, c, normal, tint)
	triangle(st, a, c, d, normal, tint)

## One triangle facing `normal` (Godot's front faces wind clockwise seen from the front).
static func triangle(st: SurfaceTool, a: Vector3, b: Vector3, c: Vector3, normal: Vector3, tint: Color) -> void:
	var order := [a, b, c] if (b - a).cross(c - a).dot(normal) < 0.0 else [a, c, b]
	for v: Vector3 in order:
		st.set_color(tint)
		st.set_normal(normal)
		st.add_vertex(v)

static func flat(v: Vector3) -> Vector3:
	return Vector3(v.x, 0.0, v.z)
