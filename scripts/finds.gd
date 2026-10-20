extends Node
## Agents come to find you (DECISIONS 150). Only the Agora server's records start anything: a find in its `finds`
## report (sidecar/agora_sidecar/presence.py), made when a watch fired (watches.py: a task finished, a request was
## decided, a reply arrived, a reminder came due), whose status is "coming" or "waiting". Nothing walks otherwise.
## - Who: the find's `walker` (the agent itself when it may come to find you, else Genesis). Coming to find you
##   outranks its standing orders and routines (2026-10-09, when Genesis, told earlier to go home, went home instead):
##   walking with you, staying, going home, strolls and seats, and its work as its home shows it (Genesis at the map
##   table on a round, Builder at its console, the Mailman filing) are put down at once (residents.gd begin_find()).
##   Only another errand to you, a thread between agents, a consult or a question on its way are waited for; after
##   FREE_WAIT seconds Genesis comes instead, and with nobody to walk the line waits for your next pause as a toast.
##   Held still (captures), the same toast.
## - The walk: on foot along the paths, never a cut you can see (scripts/walker.gd), to a spot GAP metres in front of
##   you where the ground allows (else GAP short of you along the path), looked for again every second as you move;
##   further than JOG_FROM along the way it jogs. A way that would take longer than REACH_SECONDS (or none at all, or you
##   travelled meanwhile) is not walked all through: it starts again LAST_STRETCH metres before you along the way, at a
##   spot out of your view while it is itself out of your view, and walks the rest. It stops there and faces you.
## - At a screen nobody walks (DECISIONS 257): a find that begins, or is on its way, while you use a screen is held
##   ("screen": its walker goes back to what it was doing) and the screen's overlay previews it
##   (scripts/browser/screen_notices.gd). Leaving the screen lets it go (release_held()): as usual, or, after a long
##   while with two or more things waiting, into one "While you played" toast, delivered as a toast.
## - Breakpoints (scripts/breakpoints.gd): while you are in the middle of something (a page, talking) it waits there,
##   facing you, and the server hears it is waiting; at the pause it says its one line: over its head in short (as a
##   thread's line is, scripts/meetings.gd; what comes before its first ": " or ". ", at most OVER_HEAD characters,
##   over_head()), in full in a toast with Open (the record's own page), aloud in its voice when
##   spoken replies are on (scripts/voice/voice.gd narrate()), and in its chat (the server's record).
## - Delivered means you got it: you press Open, talk to it, or have the line on screen SEEN seconds while you are near,
##   in the world (no page), the window focused and you active (input in the last ACTIVE seconds). Only then does the
##   server hear "delivered" (with that `ack`); otherwise, after ACK_WINDOW seconds, "unseen", and it is in your Missed
##   while you were away list (the Since you left page, the "?" sheet), offered once at your next free moment, and the
##   agent tries once more later (the server's RETRY_AFTER). Then it goes back to what it was doing (the companion to
##   walking with you, staying or home; anyone else to its home and its work).
## - The server learns where you are from the presence report, which this keeps: the place you are nearest and why
##   you are busy, if you are. Position is not a grant.
## Offline, or once the server says the find went another way (your phone, another world), the walk ends where it is.
## One notice per thing (DECISIONS 256): a find whose subject settled elsewhere ("withdrawn": the card decided, the
## question answered, the job gone on) or that you opened on its own page (delivered, how "page") ends wherever it is,
## said or not: the walker goes back to what it was doing, its line over its head and in its voice stops, its toast
## closes (or, held for a pause, never shows), and it is never brought again. The agent saying a card's or a
## question's line (a job's question included) takes that record's own toast's place.
const Settings = preload("res://scripts/ui/settings.gd")
const COMPANION := "genesis"
## The polite distance it stops at, and how near counts as arrived.
const GAP := 2.0
const ARRIVED := 2.8
## Further than this once arrived, it follows you again.
const FOLLOW_AGAIN := 4.5
## Seconds it waits to be free before Genesis comes instead; seconds of walking (stuck) before it gives up and the line
## becomes a toast.
const FREE_WAIT := 90.0
const WALK_LIMIT := 150.0
## The walk: a way longer than REACH_SECONDS at its pace starts again LAST_STRETCH metres before you, out of your view
## (at most JUMPS times a find); along the way further than JOG_FROM metres it jogs.
const REACH_SECONDS := 40.0
const LAST_STRETCH := 14.0
const JUMPS := 3
const JOG_FROM := 24.0
const WALK_FROM := 16.0
## A spot farther than this from your eyes counts as out of view.
const VIEW_RANGE := 160.0
## You got it: on screen SEEN seconds while you were within NEAR metres of it, active (input within ACTIVE seconds); it
## waits ACK_WINDOW seconds for that, and stays LINGER seconds after.
const SEEN := 3.0
const NEAR := 9.0
const ACTIVE := 45.0
const ACK_WINDOW := 12.0
const LINGER := 4.0
## The most of its line shown over its head (characters; an answer-first line in full ran off the top of the screen).
const OVER_HEAD := 60
## How often the place you are nearest is looked for (seconds), and how near a place's arrival counts as at it (m).
const PLACE_EVERY := 2.0
const PLACE_RANGE := 45.0

var world: Node3D
## Finds being brought now, by id: {item, who, phase: "free" | "walk" | "there" | "said" | "toast" | "shown" | "screen",
## spent, timer, waiting_sent, jumps, seen, acked, key (the toast it is shown in, when not its own)}.
var active := {}
## Finds handled this session (id -> how): never brought twice, except one the server tries again after you missed it.
var handled := {}
## Missed finds offered to you this session (id -> true), and seconds until that is looked at again.
var offered := {}
var _offer_timer := 2.0
## Tests: 1 the window has focus, 0 it hasn't, -1 ask the window; and how long a walk may take (seconds).
var focus_override := -1
var reach_seconds := REACH_SECONDS
var _place_timer := 0.0
var _sent_place := "~"
var _sent_busy := "~"

func setup(owner_world: Node3D) -> void:
	world = owner_world
	world.sidecar.finds_changed.connect(on_finds)
	world.sidecar.state_changed.connect(func(_state: String, _detail: String):
		if not world.sidecar.is_ready():
			end_all())

# ---- the records ---------------------------------------------------------------------------------------------------

func on_finds(report: Dictionary) -> void:
	if not world.sidecar.is_ready():
		end_all()
		return
	var open := {}
	for item in report.get("items", []):
		var id := str(item.get("id", ""))
		var status := str(item.get("status", ""))
		if status == "missed" and handled.get(id, "") == "unseen":
			handled.erase(id)  # the server has it as missed: its one more try may come
		if active.has(id) and (status == "withdrawn" or (status == "delivered" and str(item.get("how", "")) == "page")):
			drop(id)
			continue
		if id == "" or status not in ["coming", "waiting"] or handled.has(id):
			continue
		open[id] = true
		if not active.has(id):
			begin(item)
	for id in active.keys():
		if not open.has(id) and active[id]["phase"] not in ["said", "shown"]:
			finish(id)  # it went another way: the phone, another world

func begin(item: Dictionary) -> void:
	var id := str(item.get("id", ""))
	var who := str(item.get("walker", ""))
	var entry := {"item": item, "who": who, "phase": "free", "spent": 0.0, "timer": 0.0, "waiting_sent": false,
		"jumps": 0, "seen": 0.0, "acked": ""}
	active[id] = entry
	if world.breakpoints.at_screen():
		hold_at_screen(entry)  # nobody walks while you use a screen: its overlay previews it
		return
	send_off(id, entry)

## Who brings it: its walker, Genesis when its own agent has no body here, else a toast at your next pause.
func send_off(id: String, entry: Dictionary) -> void:
	var who := str(entry["who"])
	if who == "" or world.residents.still:
		as_toast(id)  # nobody may walk over to you (or everyone is held still): a toast at your next pause
	elif not world.residents.residents.has(who):
		if who != COMPANION and world.residents.residents.has(COMPANION):
			entry["who"] = COMPANION  # its own agent has no body here: Genesis brings it
		else:
			as_toast(id)

# ---- each frame ----------------------------------------------------------------------------------------------------

func _process(delta: float) -> void:
	report_presence(delta)
	for id in active.keys():
		if active.has(id):
			step(id, active[id], delta)
	offer_missed(delta)

func step(id: String, entry: Dictionary, delta: float) -> void:
	if entry["phase"] == "screen" and entry.get("why", "") == "watching" and not world.breakpoints.walk_held():
		release_one(id, entry)  # you stood up, or the screen you sat facing went dark: it comes now
		return
	if entry["phase"] in ["toast", "screen"]:
		return
	if entry["phase"] in ["free", "walk", "there"] and world.breakpoints.walk_held():
		hold_at_screen(entry)
		return
	if entry["phase"] == "shown":
		acknowledging(id, entry, null, delta)
		return
	var r = world.residents.residents.get(entry["who"])
	if r == null or not is_instance_valid(r.body):
		as_toast(id)
		return
	var player: Node3D = world.player
	var distance := flat(player.global_position - r.body.global_position).length()
	match entry["phase"]:
		"free":
			if world.residents.begin_find(entry["who"]):
				entry["phase"] = "walk"
				entry["spent"] = 0.0
				entry["timer"] = 0.0
				return
			entry["spent"] += delta
			if entry["spent"] > FREE_WAIT:
				if entry["who"] != COMPANION and world.residents.residents.has(COMPANION):
					entry["who"] = COMPANION
					entry["spent"] = 0.0
				else:
					as_toast(id)
		"walk":
			entry["spent"] += delta
			if distance <= ARRIVED:
				# It slows into its stop over its last steps, then faces you (not a stop in a single stride).
				r.walker.ease_stop()
				r.walker.face(player.global_position)
				entry["phase"] = "there"
				return
			if entry["spent"] > WALK_LIMIT:
				world.residents.end_find(entry["who"])
				as_toast(id)
				return
			entry["timer"] -= delta
			if entry["timer"] <= 0.0 or not r.walker.is_moving():
				entry["timer"] = 1.0
				walk_on(entry, r)
		"there":
			if distance > FOLLOW_AGAIN:
				entry["phase"] = "walk"
				entry["timer"] = 0.0
				return
			if not r.walker.is_moving():
				r.walker.face(player.global_position)
			if world.breakpoints.busy():
				# You're in the middle of something: it waits here, facing you, and says so to the server once.
				r.walker.rest_activity = "idle"
				if not entry["waiting_sent"]:
					entry["waiting_sent"] = true
					world.sidecar.find_report(id, "waiting")
				return
			if (entry["waiting_sent"] or entry.get("held", false)) and shown_already(id, entry):
				pass_over(id, entry)
				return
			say(id, entry, r)
		"said":
			acknowledging(id, entry, r, delta)

## On along the way to you (asked again every second, as you move): jogging when it is far, and when the way would
## take too long (or there is none) starting again the last stretch before you, out of your view.
func walk_on(entry: Dictionary, r) -> void:
	var from: Vector3 = r.body.global_position
	var to: Vector3 = world.player.global_position
	var way := way_to(from, to)
	var length := path_length(way) if reaches(way, to) else INF
	var pace: float = r.walker.run_speed if length > JOG_FROM else r.walker.walk_speed
	if length / maxf(pace, 0.5) > reach_seconds and entry["jumps"] < JUMPS and not in_view(from) and jump(entry, r):
		from = r.body.global_position
		length = path_length(way_to(from, to))
		entry["jogging"] = false
	# Jogging from further than JOG_FROM, walking from nearer than WALK_FROM, and between them as it was (you walking
	# about would otherwise switch it every second); asked again every second, the walk goes on unless you moved.
	var jogging: bool = length > JOG_FROM or (entry.get("jogging", false) and length > WALK_FROM)
	entry["jogging"] = jogging
	r.walker.walk_toward(approach_spot(r), jogging, 0.8)

## Starts again a short walk from you: LAST_STRETCH metres before you along the way (or a little further back), else a
## spot round about you whose own way to you is short, whichever is first out of your view. False if none is.
func jump(entry: Dictionary, r) -> bool:
	var to: Vector3 = world.player.global_position
	var spots: Array[Vector3] = []
	var way := way_to(r.body.global_position, to)
	if reaches(way, to):
		for back in [LAST_STRETCH, LAST_STRETCH + 6.0, LAST_STRETCH + 12.0, LAST_STRETCH - 5.0]:
			spots.append(back_along(way, back))
	var map: RID = world.get_world_3d().navigation_map
	for radius in [LAST_STRETCH, LAST_STRETCH * 0.7, LAST_STRETCH * 1.5]:
		for k in 8:
			var angle := TAU * k / 8.0
			var at := NavigationServer3D.map_get_closest_point(map, to + Vector3(sin(angle), 0.0, cos(angle)) * radius)
			var back_way := way_to(at, to)
			if reaches(back_way, to) and path_length(back_way) < radius * 2.5:
				spots.append(at)
	for spot in spots:
		if flat(spot - to).length() > GAP * 2.0 and not in_view(spot):
			var toward := to - spot
			r.walker.place(spot, atan2(toward.x, toward.z))
			entry["jumps"] += 1
			return true
	return false

func way_to(from: Vector3, to: Vector3) -> PackedVector3Array:
	return NavigationServer3D.map_get_path(world.get_world_3d().navigation_map, from, to, true)

## Whether a way ends at `to` (the navigation server's way to somewhere it can't reach ends nearest it instead).
static func reaches(way: PackedVector3Array, to: Vector3) -> bool:
	return not way.is_empty() and flat(way[way.size() - 1] - to).length() < 3.0 and absf(way[way.size() - 1].y - to.y) < 2.5

static func path_length(way: PackedVector3Array) -> float:
	var length := 0.0
	for index in range(1, way.size()):
		length += way[index].distance_to(way[index - 1])
	return length

## The point `back` metres before the end of `way`.
static func back_along(way: PackedVector3Array, back: float) -> Vector3:
	var left := back
	for index in range(way.size() - 1, 0, -1):
		var leg: float = way[index].distance_to(way[index - 1])
		if leg >= left:
			return way[index].lerp(way[index - 1], left / leg)
		left -= leg
	return way[0]

## Whether you could see someone standing at `point`: in the camera's view, near enough, and nothing in between.
func in_view(point: Vector3) -> bool:
	var camera: Camera3D = world.player.camera if world.player != null else null
	if camera == null or not camera.is_inside_tree():
		return false
	var head := point + Vector3(0.0, 1.4, 0.0)
	if camera.global_position.distance_to(head) > VIEW_RANGE or not camera.is_position_in_frustum(head):
		return false
	var query := PhysicsRayQueryParameters3D.create(camera.global_position, head)
	query.exclude = [world.player.get_rid()]
	var hit := world.get_world_3d().direct_space_state.intersect_ray(query)
	return hit.is_empty() or (hit["position"] as Vector3).distance_to(head) < 0.6

## In front of you, GAP metres off, where the walkers' ground is; else GAP short of you along the path.
func approach_spot(r) -> Vector3:
	var player: Node3D = world.player
	var forward := -player.global_basis.z
	forward.y = 0.0
	if forward.length() < 0.01:
		forward = Vector3.FORWARD
	forward = forward.normalized()
	var want: Vector3 = player.global_position + forward * GAP
	var map: RID = world.get_world_3d().navigation_map
	var near: Vector3 = NavigationServer3D.map_get_closest_point(map, want)
	if flat(near - want).length() < 0.8 and absf(near.y - player.global_position.y) < 1.2:
		return near
	return world.residents.meet_point(r.body.global_position, player.global_position, GAP)

# ---- saying it -----------------------------------------------------------------------------------------------------

func say(id: String, entry: Dictionary, r) -> void:
	var item: Dictionary = entry["item"]
	var message := str(item.get("message", ""))
	var agent := str(item.get("agent_id", entry["who"]))
	entry["phase"] = "said"
	entry["timer"] = ACK_WINDOW
	entry["seen"] = 0.0
	handled[id] = "in_person"
	world.meetings.say_over(entry["who"], line_for(entry["who"], agent, over_head(message)))
	r.talk_timer = 3.0
	close_record_toast(str(item.get("subject", "")))
	world.ui.toast(named(entry["who"], line_for(entry["who"], agent, message)), "Open",
		opened.bind(id, item.get("card", {}), agent), ACK_WINDOW, key_of(id))
	world.sidecar.find_report(id, "shown")
	if Settings.voice_speaks():
		world.voice.narrate(entry["who"], line_for(entry["who"], agent, message))

## The line said (or shown as a toast): whether you got it. Open, talking to it, or SEEN seconds of it on screen while
## you are near and attending make it delivered; ACK_WINDOW seconds without, it is missed. It stays while you talk to it.
func acknowledging(id: String, entry: Dictionary, r, delta: float) -> void:
	if entry.has("key") and not waited_for_toast(id, entry):
		return
	var talking: bool = r != null and world.residents.talking_to(entry["who"])
	var distance := INF
	if r != null:
		distance = flat(world.player.global_position - r.body.global_position).length()
		if not r.walker.is_moving():
			r.walker.face(world.player.global_position)
	if entry["acked"] == "":
		var voice = world.get("voice")
		var speaking: bool = voice != null and str(voice.phase) in ["listening", "hearing", "confirming"]
		if talking or (r != null and speaking and distance <= NEAR):
			acknowledge(id, entry, "spoke")
		elif attending(id, r):
			entry["seen"] += delta
			if entry["seen"] >= SEEN:
				acknowledge(id, entry, "seen")
	if talking:
		return
	entry["timer"] -= delta
	if entry["timer"] <= 0.0 or (r != null and distance > NEAR * 1.5):
		if entry["acked"] == "":
			handled[id] = "unseen"
			world.sidecar.find_report(id, "unseen", how_of(entry))
		if r != null:
			world.residents.end_find(entry["who"])
		active.erase(id)

func acknowledge(id: String, entry: Dictionary, how: String) -> void:
	entry["acked"] = how
	entry["timer"] = minf(entry["timer"], LINGER)
	world.sidecar.find_report(id, "delivered", how_of(entry), how)

static func how_of(entry: Dictionary) -> String:
	return "toast" if entry["phase"] in ["toast", "shown"] else "in_person"

## Whether you are taking it in now: the window focused, you in the world (no page) and active, and the line in front
## of you (its toast up, or the agent near and in your view).
func attending(id: String, r) -> bool:
	if not focused() or world.breakpoints.busy() or idle_seconds() > ACTIVE:
		return false
	var up := toast_up(id)
	if r == null:
		return up
	if flat(world.player.global_position - r.body.global_position).length() > NEAR:
		return false
	return up or world.residents.looked_at(r.body, NEAR, 0.5)

func focused() -> bool:
	if focus_override >= 0:
		return focus_override == 1
	if DisplayServer.get_name() == "headless":
		return true
	return get_window().has_focus()

func idle_seconds() -> float:
	return (Time.get_ticks_msec() - int(world.sidecar.get("last_input_msec"))) / 1000.0

func toast_up(id: String) -> bool:
	var hud = world.ui.get("hud") if world.ui != null else null
	var toasts = hud.get("toasts") if hud != null else null
	return toasts != null and toasts.keys().has(str(active.get(id, {}).get("key", key_of(id))))

static func key_of(id: String) -> String:
	return "find:" + id

## The line as the walker says it: Genesis bringing another agent's news says whose it is.
func line_for(who: String, agent: String, message: String) -> String:
	if who == agent or message.begins_with(name_of(agent)):
		return message
	return "From %s: %s" % [name_of(agent), message]

## The line's short form over its head (the toast, the voice and its chat have it in full): what comes before its first
## ": " or ". " outside quotes (`Mason finished “Darker computer room”`), at most OVER_HEAD characters, cut at a word
## with "…".
static func over_head(message: String) -> String:
	var short := message.strip_edges()
	var quoted := false
	for index in short.length() - 1:
		var c := short[index]
		if c == "“" or c == "”" or c == "\"":
			quoted = c == "“" or (c == "\"" and not quoted)
		elif (c == ":" or c == ".") and short[index + 1] == " " and not quoted and index > 0:
			short = short.substr(0, index)
			break
	if short.length() > OVER_HEAD:
		var cut := short.substr(0, OVER_HEAD).rfind(" ")
		short = short.substr(0, cut if cut * 2 > OVER_HEAD else OVER_HEAD).strip_edges().trim_suffix(",") + "…"
	return short

## Nobody can walk over: the line waits for your next pause as a toast, with Open; whether you got it is then watched.
func as_toast(id: String) -> void:
	var entry: Dictionary = active.get(id, {})
	if entry.is_empty():
		return
	entry["phase"] = "toast"
	var item: Dictionary = entry["item"]
	var agent := str(item.get("agent_id", ""))
	handled[id] = "toast"
	world.breakpoints.toast(named(agent, str(item.get("message", ""))), "Open",
		opened.bind(id, item.get("card", {}), agent), ACK_WINDOW, func():
			entry["phase"] = "shown"
			entry["timer"] = ACK_WINDOW
			entry["seen"] = 0.0
			close_record_toast(str(item.get("subject", "")))
			world.sidecar.find_report(id, "shown"), key_of(id))

## Open, on its toast: you have it. (Pressed after the find was given up as missed, it is taken off the Missed list.)
func opened(id: String, card, agent: String) -> void:
	var entry: Dictionary = active.get(id, {})
	if not entry.is_empty() and entry["acked"] == "":
		acknowledge(id, entry, "opened")
	elif entry.is_empty() and handled.get(id, "") == "unseen":
		world.sidecar.find_report(id, "opened")
	open_card(card, agent)

## Open: the record's own page.
func open_card(card, agent: String) -> void:
	var kind := str(card.get("kind", "")) if card is Dictionary else ""
	var ref := str(card.get("id", "")) if card is Dictionary else ""
	match kind:
		"run":
			world.ui.show_contractor(str(card.get("agent", agent)) if card.get("agent", "") != "" else agent, "work")
		"approval", "question":
			world.ui.show_approvals(true, ref)
		"thread":
			world.ui.show_thread(ref)
		"mail":
			world.ui.show_contractor(agent, "mail")
		"job":
			world.ui.show_jobs(true, ref)
		_:
			world.ui.show_contractor(agent)

func finish(id: String) -> void:
	var entry: Dictionary = active.get(id, {})
	active.erase(id)
	if entry.is_empty():
		return
	if entry["phase"] in ["walk", "there", "said"]:
		world.residents.end_find(entry["who"])

## Settled elsewhere, or opened on its own page: it ends where it is, its toast closes or never shows, and it is never
## brought again.
func drop(id: String) -> void:
	handled[id] = "dropped"
	var key := key_of(id)
	var breakpoints = world.get("breakpoints")
	if breakpoints != null:
		breakpoints.held.assign(breakpoints.held.filter(func(held): return str(held.get("key", "")) != key))
	var toasts = toast_layer()
	if toasts != null:
		toasts.dismiss_where(func(shown: String) -> bool: return shown == key)
	var entry: Dictionary = active.get(id, {})
	if not entry.is_empty() and entry["phase"] == "said":
		world.meetings.clear_line(entry["who"])
		var voice = world.get("voice")
		if voice != null and str(voice.reply.get("request_id", "")).begins_with("narrate-") \
				and str(voice.reply.get("contractor_id", "")) == entry["who"]:
			voice.stop_speaking()
	finish(id)

## A card's or a question's own toast ("approval:<ids>", "question:<id>", scripts/ui/chrome.gd; a job's question by its
## job) gives way to the agent saying its line: one toast for one thing.
func close_record_toast(subject: String) -> void:
	var toasts = toast_layer()
	var ref := subject.get_slice(":", 1)
	var asked := ""
	if subject.begins_with("question:"):
		asked = ref
	elif subject.begins_with("job:"):
		for q in world.sidecar.questions.get("items", []):
			if str(q.get("job_id", "")) == ref and str(q.get("status", "")) == "with_you":
				asked = str(q.get("id", ""))
	if toasts == null or (asked == "" and not subject.begins_with("card:")):
		return
	if asked != "":
		toasts.dismiss_where(func(shown: String) -> bool: return shown == "question:" + asked)
		return
	for slot in toasts.shown.duplicate():
		var ids := Array(str(slot["key"]).trim_prefix("approval:").split("|"))
		if not str(slot["key"]).begins_with("approval:") or not ids.has(ref):
			continue
		if ids.size() == 1:
			toasts.dismiss(slot)
		else:  # "2 requests are waiting": it stays for the others
			ids.erase(ref)
			slot["key"] = "approval:" + "|".join(PackedStringArray(ids))

## "Mason: …", unless the line already starts with the name ("Mason finished …").
func named(who: String, line: String) -> String:
	return line if line.begins_with(name_of(who)) else "%s: %s" % [name_of(who), line]

func toast_layer():
	var hud = world.ui.get("hud") if world.ui != null else null
	return hud.get("toasts") if hud != null else null

func end_all() -> void:
	for id in active.keys():
		finish(id)

## Whether `who` is on its way to you or waiting near you now.
func coming(who: String) -> bool:
	for entry in active.values():
		if entry["who"] == who and entry["phase"] in ["free", "walk", "there"]:
			return true
	return false

# ---- at a screen ---------------------------------------------------------------------------------------------------

## You began using a screen with it on its way: the walk ends (the walker goes back to what it was doing) and it waits.
func hold_at_screen(entry: Dictionary) -> void:
	if entry["phase"] in ["walk", "there"]:
		world.residents.end_find(entry["who"])
	entry["phase"] = "screen"
	entry["held"] = true
	# Using the screen: its overlay has it, and leaving lets it go (release_held()). Sitting facing one that shows a page:
	# it waits for you to stand up or the page to go (step()).
	entry["why"] = "screen" if world.breakpoints.at_screen() else "watching"

## At the pause (it waited while you were busy, or at a screen), whether what it would say was already in front of you
## and still waits on you: its card's or question's own toast showed (scripts/ui/chrome.gd), or a surface showed this
## find (its `shown_at`: a toast, the screen's overlay). Then it isn't said again (one notice per thing, DECISIONS 257):
## Work's count holds it, and the phone has it if you go away. A tell whose answer line no surface has shown still comes.
func shown_already(id: String, entry: Dictionary) -> bool:
	var item: Dictionary = entry["item"]
	for fresh in world.sidecar.finds.get("items", []):
		if fresh is Dictionary and str(fresh.get("id", "")) == id:
			item = fresh
	var subject := str(item.get("subject", ""))
	var said := str(item.get("shown_at", "")) != ""
	if str(item.get("class", "")) == "tell" and not said:
		return false  # a tell whose own answer line no surface showed still comes
	return waits_on_you(subject) and (said or overlay_showed(subject) or record_toasted(subject))

## Whether the screen's overlay showed `subject`'s card this session (scripts/browser/screen_notices.gd displayed()).
func overlay_showed(subject: String) -> bool:
	var screen_use = world.get("screen_use")
	var notices = screen_use.get("notices") if screen_use != null else null
	return notices != null and notices.displayed(subject)

## Whether `subject` still waits on you: a pending card, a question with you, a job waiting on you (Work's sets).
func waits_on_you(subject: String) -> bool:
	var ref := subject.get_slice(":", 1)
	if subject.begins_with("card:"):
		return world.sidecar.approvals.get("items", []).any(func(a): return str(a.get("id", "")) == ref and str(a.get("status", "")) == "pending")
	if subject.begins_with("question:"):
		return world.sidecar.questions.get("items", []).any(func(q): return str(q.get("id", "")) == ref and str(q.get("status", "")) == "with_you")
	if subject.begins_with("job:"):
		if world.sidecar.questions.get("items", []).any(func(q): return str(q.get("job_id", "")) == ref and str(q.get("status", "")) == "with_you"):
			return true
		var work = world.ui.get("work_page") if world.ui != null else null
		return work != null and work.asking_jobs().any(func(job): return str(job.get("id", "")) == ref)
	return false

## Whether the subject's own toast was shown (a card's or a question's, a job's question's by its job; chrome.gd).
func record_toasted(subject: String) -> bool:
	var hud = world.ui.get("hud") if world.ui != null else null
	var screen_use = world.get("screen_use")
	if hud == null or (screen_use != null and screen_use.dropped_toast(subject)):
		return false  # its toast came while you used a screen, which took it unshown (screen_use.gd takes_toast())
	var ref := subject.get_slice(":", 1)
	if subject.begins_with("card:"):
		return hud.announced_approvals.has(ref)
	if subject.begins_with("question:"):
		return hud.announced_questions.has(ref)
	if subject.begins_with("job:"):
		return world.sidecar.questions.get("items", []).any(func(q): return str(q.get("job_id", "")) == ref and hud.announced_questions.has(str(q.get("id", ""))))
	return false

## Not said again: the walker goes back, and the server hears it was shown (it stays waiting on you; not delivered).
func pass_over(id: String, entry: Dictionary) -> void:
	handled[id] = "shown"
	world.sidecar.find_report(id, "shown")
	finish(id)

## The finds held while you used a screen: [{id, item}].
func held_at_screen() -> Array:
	var out := []
	for id in active:
		if active[id]["phase"] == "screen":
			out.append({"id": id, "item": active[id]["item"]})
	return out

## You left the screen: held finds go as usual (`summary` false: the one waiting walks over), or wait for the one toast
## keyed `key` (scripts/browser/screen_notices.gd), whose Open leads to the page `opens`: delivered when you have that
## toast as any toast is, or that page opens (waited_for_toast()).
func release_held(summary: bool, key: String = "", opens: String = "") -> void:
	for id in active.keys():
		var entry: Dictionary = active[id]
		if entry["phase"] != "screen":
			continue
		if summary:
			handled[id] = "toast"
			entry["phase"] = "shown"
			entry["timer"] = ACK_WINDOW
			entry["seen"] = 0.0
			entry["key"] = key
			entry["opens"] = opens
		else:
			release_one(id, entry)

## Lets one held find go: passed over when what it says was already in front of you and still waits on you, else on its
## way as usual (held again if you still sit facing a screen that shows a page).
func release_one(id: String, entry: Dictionary) -> void:
	if shown_already(id, entry):
		pass_over(id, entry)  # its card showed (at the screen, or its toast) and still waits on you: nobody comes to say it
		return
	entry["phase"] = "free"
	entry["spent"] = 0.0
	send_off(id, entry)

## Folded into a toast that is still to come (the screen's "While you played", or the coming-back toast it gives way
## to): it waits for that toast, neither counting down nor missed, and is opened when the page its Open leads to opens.
## Once the toast is up, the usual ACK_WINDOW starts. Returns whether it is up (or already acknowledged).
func waited_for_toast(id: String, entry: Dictionary) -> bool:
	if entry.get("up", false) or entry["acked"] != "":
		return true
	if toast_up(id):
		entry["up"] = true
		entry["timer"] = ACK_WINDOW
		entry["seen"] = 0.0
		return true
	var opens := str(entry.get("opens", ""))
	if opens != "" and world.ui.modal.visible and world.ui.current_view == opens:
		acknowledge(id, entry, "opened")
		entry["up"] = true
		return true
	return false

## Open on that toast: each find it held is opened.
func summary_opened(key: String) -> void:
	for id in active.keys():
		var entry: Dictionary = active[id]
		if str(entry.get("key", "")) == key and entry["acked"] == "":
			acknowledge(id, entry, "opened")

# ---- missed while you were away -------------------------------------------------------------------------------------

## The server's Missed while you were away list (presence.py): finds you didn't get, newest first.
func missed() -> Array:
	return world.sidecar.finds.get("missed", []) if world.sidecar.is_ready() else []

## Missed ones you haven't been offered this session: once, calmly, the next time you are free (in the world, the window
## focused, active, nothing being brought to you), a toast saying who, with See (the list on the Since you left page).
func offer_missed(delta: float) -> void:
	_offer_timer -= delta
	if _offer_timer > 0.0:
		return
	_offer_timer = 1.0
	var fresh: Array = missed().filter(func(item): return not offered.has(str(item.get("id", ""))))
	if fresh.is_empty() or not active.is_empty() or not focused() or world.breakpoints.busy() or idle_seconds() > ACTIVE:
		return
	var names := PackedStringArray()
	for item in fresh:
		offered[str(item.get("id", ""))] = true
		var who := name_of(str(item.get("agent_id", "")))
		if not names.has(who):
			names.append(who)
	var count: int = missed().size()
	world.ui.toast("Missed while you were away: %d from %s." % [count, ", ".join(names)], "See",
		world.ui.show_since, 10.0, "missed")

## Opening a missed one from the list: you have it now (the server takes it off the list), and its record opens.
func open_missed(item: Dictionary) -> void:
	world.sidecar.find_report(str(item.get("id", "")), "opened")
	open_card(item.get("card", {}), str(item.get("agent_id", "")))

## Clearing the list: you have seen them all.
func clear_missed() -> void:
	for item in missed():
		world.sidecar.find_report(str(item.get("id", "")), "cleared")

# ---- where you are -------------------------------------------------------------------------------------------------

## The place you are nearest and why you're busy, for the server's presence report: sent when either changes.
func report_presence(delta: float) -> void:
	var busy: String = world.breakpoints.busy_reason() if world.breakpoints != null else ""
	_place_timer -= delta
	var place := _sent_place
	if _place_timer <= 0.0:
		_place_timer = PLACE_EVERY
		place = nearest_place()
	if place == _sent_place and busy == _sent_busy:
		return
	world.sidecar.presence_info = {"place": place, "busy": busy}
	if world.sidecar.is_ready():
		world.sidecar.send_presence()
		_sent_place = place
		_sent_busy = busy

func nearest_place() -> String:
	var destinations = world.get("destinations")
	if destinations == null or world.player == null:
		return ""
	var best := ""
	var best_distance := PLACE_RANGE
	for index in destinations.size():
		var place: Node3D = destinations[index]
		if place == null or not is_instance_valid(place) or index >= world.seed["places"].size():
			continue
		var arrival := place.get_node_or_null("Arrival") as Node3D
		var at: Vector3 = arrival.global_position if arrival != null else place.global_position
		var distance := flat(world.player.global_position - at).length()
		if distance < best_distance:
			best_distance = distance
			best = str(world.seed["places"][index].get("id", ""))
	return best

func name_of(contractor_id: String) -> String:
	return str(world.contractor_record(contractor_id).get("name", contractor_id.capitalize()))

static func flat(v: Vector3) -> Vector3:
	return Vector3(v.x, 0.0, v.z)
