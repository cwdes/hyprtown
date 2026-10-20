extends Node
## Agents meeting in the world while they really talk (DECISIONS 142). Only the Agora server's records start anything:
## a thread whose status is "talking" in its `threads` report (sidecar/agora_sidecar/threads.py) brings its
## participants together, and each `thread_line` (a new message, as logged) shows its short line over the speaker's
## head and sets it talking with its hands for a moment. When the thread ends, stops, or the server goes away, the
## meeting ends where it is and everyone goes back to what they were doing. Nothing walks or speaks otherwise.
## - Where: the one asked (the thread's second participant) stays where it is, or one at work stays at its bench, and
##   the others walk over and stand round it, all facing the middle (scripts/residents.gd join_meeting()).
## - You walking up: within EARSHOT metres of anyone in the meeting, a toast says what they are talking about with
##   Transcript (the Talk page's thread), once a thread; and each new line is read aloud in its speaker's voice (the
##   server's speech of the logged line, scripts/voice/voice.gd narrate(): only when spoken replies are on). Further
##   off, nothing is heard.
## - The summary: a thread that ended with a summary the owner hasn't had is news that can wait for a pause
##   (scripts/breakpoints.gd), with Transcript; once shown, the server marks it delivered.
## - Genesis' rounds: a round that did something ({"type": "round"}) is said the same way, and when it started no
##   thread (it asked an agent for work), Genesis walks over to that agent (residents.go_ask()).
const Settings = preload("res://scripts/ui/settings.gd")
const Fonts = preload("res://scripts/ui/fonts.gd")
## Within this many metres of someone in a meeting you hear it (DECISIONS 142: about 4 m).
const EARSHOT := 4.0
## How long a line stays over its speaker's head, and how long the speaker talks with its hands.
const LINE_SECONDS := 7.0
const TALK_SECONDS := 2.6
## Those who walk over stand this far from the one they meet (each a little further round).
const GAP := 1.5

var world: Node3D
## Meetings now, by thread id: {participants, host, joined: [ids that left their routine for it], heard: bool}.
var meetings := {}
## Lines over heads: contractor id -> {node: Label3D, left: seconds}.
var lines := {}
## Threads whose summary this world has already given (this session), and rounds already said.
var delivered := {}

func setup(owner_world: Node3D) -> void:
	world = owner_world
	world.sidecar.threads_changed.connect(on_threads)
	world.sidecar.received.connect(on_message)
	world.sidecar.state_changed.connect(func(_state: String, _detail: String):
		if not world.sidecar.is_ready():
			end_all())

# ---- the records --------------------------------------------------------------------------------------------------

func on_threads(report: Dictionary) -> void:
	if not world.sidecar.is_ready():
		end_all()
		return
	var talking := {}
	for item in report.get("items", []):
		var id := str(item.get("id", ""))
		if str(item.get("status", "")) == "talking":
			talking[id] = true
			if not meetings.has(id):
				begin(id, item)
		elif str(item.get("summary", "")) != "" and not item.get("delivered", false) and not delivered.has(id):
			deliver(item)
	for id in meetings.keys():
		if not talking.has(id):
			finish(id)

func on_message(message: Dictionary) -> void:
	match str(message.get("type", "")):
		"thread_line":
			on_line(message)
		"round":
			on_round(message)

## A new message: its line over the speaker's head, its hands moving a moment; read aloud when you are near.
func on_line(message: Dictionary) -> void:
	var who := str(message.get("from", ""))
	var words := str(message.get("line", ""))
	if who == "" or words == "":
		return
	say_over(who, words)
	var resident = world.residents.residents.get(who)
	if resident != null:
		resident.talk_timer = TALK_SECONDS
	var id := str(message.get("id", ""))
	if meetings.has(id) and near(meetings[id]) and Settings.voice_speaks():
		world.voice.narrate(who, words)

func on_round(message: Dictionary) -> void:
	var to := str(message.get("to", ""))
	var words := {"check_in": "checking in with %s", "nudge": "nudging %s along", "follow_up": "following up with %s on a stalled task",
		"delegate": "asking %s for work", "unstick": "walking over to %s about work that failed twice"}
	var action := str(message.get("action", ""))
	if to == "" or not words.has(action):
		return
	world.breakpoints.toast("Genesis is on its rounds: %s." % (words[action] % name_of(to)), "Genesis",
		world.ui.show_contractor.bind("genesis"), 6.0)
	# A thread brings them together as a meeting; an errand walks Genesis over itself (scripts/errands.gd), as does a
	# board entry to an agent who lives elsewhere (the server files its walk, DECISIONS 201).
	if str(message.get("thread_id", "")) == "" and str(message.get("errand_id", "")) == "" \
			and str(message.get("item_id", "")) == "":
		world.residents.go_ask(to)

# ---- meetings -----------------------------------------------------------------------------------------------------

func begin(id: String, item: Dictionary) -> void:
	var people: Array = item.get("participants", []).map(func(p): return str(p))
	var bodies := {}
	for who in people:
		var r = world.residents.residents.get(who)
		if r != null and is_instance_valid(r.body):
			bodies[who] = r
	var meeting := {"participants": people, "host": "", "joined": [], "heard": false,
		"purpose": str(item.get("purpose", ""))}
	meetings[id] = meeting
	if bodies.size() < 2 or world.residents.still:
		return  # someone has no body here: the thread is on the Talk page, nobody walks
	# The one asked hosts, unless someone is at work: the work stays where it is.
	var host: String = str(people[1]) if people.size() > 1 and bodies.has(people[1]) else str(bodies.keys()[0])
	for who in bodies:
		if bodies[who].work != "":
			host = who
			break
	meeting["host"] = host
	var at: Vector3 = bodies[host].body.global_position
	var spots := {host: at}
	var step := 0
	for who in bodies:
		if who == host:
			continue
		spots[who] = world.residents.meet_point(bodies[who].body.global_position, at, GAP + 0.35 * step)
		step += 1
	var centre := Vector3.ZERO
	for spot in spots.values():
		centre += spot
	centre /= float(spots.size())
	for who in spots:
		if world.residents.join_meeting(who, spots[who], centre):
			meeting["joined"].append(who)

func finish(id: String) -> void:
	var meeting: Dictionary = meetings.get(id, {})
	meetings.erase(id)
	for who in meeting.get("joined", []):
		if not in_other_meeting(who):
			world.residents.leave_meeting(who)

func end_all() -> void:
	for id in meetings.keys():
		finish(id)
	for who in lines.keys():
		clear_line(who)

func in_other_meeting(who: String) -> bool:
	for meeting in meetings.values():
		if meeting.get("joined", []).has(who):
			return true
	return false

## Whether you are within earshot of anyone in the meeting.
func near(meeting: Dictionary) -> bool:
	for who in meeting.get("participants", []):
		var body: Node3D = world.bodies.get(who)
		if body != null and is_instance_valid(body) and world.player.global_position.distance_to(body.global_position) <= EARSHOT:
			return true
	return false

func deliver(item: Dictionary) -> void:
	var id := str(item.get("id", ""))
	delivered[id] = true
	var people: Array = item.get("participants", [])
	var who := names(people)
	world.breakpoints.toast("%s talked: %s" % [who, str(item.get("summary", ""))], "Transcript",
		world.ui.show_thread.bind(id), 10.0, func(): world.sidecar.thread_seen(id))

# ---- each frame ---------------------------------------------------------------------------------------------------

func _process(delta: float) -> void:
	for id in meetings:
		var meeting: Dictionary = meetings[id]
		if not meeting["heard"] and near(meeting):
			meeting["heard"] = true
			var who := names(meeting["participants"])
			world.ui.toast("%s are talking: %s" % [who, meeting["purpose"]], "Transcript", world.ui.show_thread.bind(id), 6.0)
	for who in lines.keys():
		var entry: Dictionary = lines[who]
		entry["left"] -= delta
		if entry["left"] <= 0.0 or not is_instance_valid(entry["node"]):
			clear_line(who)

## A short line over a body's head, facing the camera, for LINE_SECONDS: said by its name plate (scripts/nameplate.gd
## say()), just over the plate where the Can do card would be (that card waits meanwhile; scripts/nordic/agent_asks.gd
## asks speaking()), at the plate's own size and scale, so it sits on the plate at every distance.
func say_over(who: String, words: String) -> void:
	var body: Node3D = world.bodies.get(who)
	if body == null or not is_instance_valid(body):
		return
	clear_line(who)
	var plate = body.get("nameplate")
	if plate is Node3D and is_instance_valid(plate) and plate.has_method("say"):
		plate.say(words)
		lines[who] = {"node": plate, "left": LINE_SECONDS}
		return
	# A body without a plate: a label of its own over its head.
	var label := Label3D.new()
	label.name = "ThreadLine"
	label.text = words
	label.font = Fonts.style("Callout")
	label.font_size = 40
	label.pixel_size = 0.004
	label.width = 900.0
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	label.fixed_size = false
	label.shaded = false
	label.outline_size = 10
	label.outline_modulate = Color(0, 0, 0, 0.7)
	label.modulate = Color(1, 1, 1, 0.95)
	label.position = Vector3(0, 2.6, 0)
	label.vertical_alignment = VERTICAL_ALIGNMENT_BOTTOM
	body.add_child(label)
	lines[who] = {"node": label, "left": LINE_SECONDS}

## Whether a line of `who`'s from a thread shows over it now.
func speaking(who: String) -> bool:
	return lines.has(who)

func clear_line(who: String) -> void:
	var entry: Dictionary = lines.get(who, {})
	lines.erase(who)
	if not entry.is_empty() and is_instance_valid(entry["node"]):
		if entry["node"].has_method("say"):
			entry["node"].say("")
		else:
			entry["node"].queue_free()

## "Genesis and Builder", "Genesis, Builder and Mailman".
func names(ids: Array) -> String:
	var shown := PackedStringArray(ids.map(func(p): return name_of(str(p))))
	if shown.size() <= 1:
		return "".join(shown)
	return ", ".join(shown.slice(0, shown.size() - 1)) + " and " + shown[shown.size() - 1]

func name_of(contractor_id: String) -> String:
	return str(world.contractor_record(contractor_id).get("name", contractor_id.capitalize()))
