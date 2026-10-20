extends SceneTree
## The owner's council in the Nordic world (DECISIONS 189, 192), fed with the Agora server's own message shapes
## (headless, offline):
##   - a sitting session brings its members in at the council hall's door as bodies dressed as their figures, who walk
##     to its round table and sit (the owner's chair at its head left free; the lodge's dining chairs without the hall);
##     with no session nobody is there; the walkers' mesh joins the door, the chairs and every place;
##   - its lines are said one at a time in each place: at the table the speaker stands and the others turn to it;
##     near the table the words show as subtitles;
##   - the record moves them: readers to the reading room (the first to the lectern, its hands by the book, the next to the
##     reading table, its head bowed to its book, while the record says it reads; what they read shows near it), groups to their places, where
##     they sit and two groups talk at once; standing by one tells the server; back to the table, they sit; in the
##     reconvened debate the speaker walks to the speaker's place to speak, facing the table, and back to its chair;
##   - the Council page seats and removes members, convenes, opens a session with where everyone is and its sources,
##     the wait-for-you card, your words and its controls, and its outcome's Do it sends that one action;
##   - an ended session's outcome is news with Read it and a card on the table; the members leave; offline it all ends.
##   godot --headless --path . --script tests/council_test.gd
const Wait = preload("res://tests/wait.gd")
const WorkPose = preload("res://scripts/characters/work_pose.gd")
## The members come in within this many metres of the hall's entrance (outside its door, a little apart).
const ENTER_FROM_MOST := 3.6

var finished := false
var scene: Node3D
var ui: CanvasLayer
var council: Node

func _initialize() -> void:
	OS.set_environment("AGORA_PORT", "1")
	run.call_deferred()
	watchdog.call_deferred()

func watchdog() -> void:
	await create_timer(240.0).timeout
	if not finished:
		push_error("Council test timed out after an assertion.")
		quit(1)

func feed(message: Dictionary) -> void:
	scene.sidecar.handle(JSON.stringify(message))

func frames(count: int = 3) -> void:
	for i in count:
		await process_frame

func sent(kind: String, action: String = "") -> Array:
	return scene.sidecar.outbox.filter(func(m): return str(m.get("type", "")) == kind and (action == "" or str(m.get("action", "")) == action))

func text_of(control: Node) -> String:
	var texts := control.find_children("*", "Label", true, false).map(func(label): return label.text)
	return " ".join(texts)

func run() -> void:
	root.content_scale_size = Vector2i.ZERO
	root.size = Vector2i(1440, 900)
	assert(ResourceLoader.exists("res://scenes/nordic_environment.scn"), "Bake the Nordic world first.")
	scene = load("res://scenes/nordic.tscn").instantiate()
	root.add_child(scene)
	await frames()
	scene.sidecar.set_process(false)
	ui = scene.ui
	council = scene.council
	scene.sidecar.outbox = []
	feed({"type": "ready", "live": true, "model": "test", "contractors": ["genesis", "builder", "correspondent"]})
	await living()
	await sitting()
	await one_at_a_time()
	await moving()
	await page()
	await outcome()
	await offline()
	finished = true
	scene.queue_free()
	await process_frame
	Wait.done(self, "PASS: the council's members live in the hall, each in its corner, with E to talk to one alone (one call a reply, under the chat's caps); a sitting session borrows their bodies, dressed as their figures, to sit at its round table (the owner's chair free; the lodge's without the hall); lines are said one at a time in each place, the speaker standing and the others turned to it, with subtitles near; readers go to the lectern and the reading table and read there, groups sit at their places (two talking at once, the server told which you stand by) and come back to sit; in the reconvened debate the speaker speaks from the speaker's place and goes back; the Council page shows where everyone is, the sources, the wait for you and its controls, and Do it; an outcome is news with a card on the table and the members go back to their lives; offline the staging ends and the residents stay")

## The members at home (scripts/council_residents.gd, DECISIONS 195): with no server report yet, the catalogue's
## default five live in the hall, each in its own corner, with a Talk to prompt; the member page sends one chat
## action and shows the reply.
func living() -> void:
	var residents: Node = scene.council_residents
	assert(residents != null and residents.members.size() == 5, "The default five live in the hall (%d)." % residents.members.size())
	for id in ["contrarian", "deployer", "toolmaker", "grant", "rockefeller"]:
		assert(residents.members.has(id), "%s lives here." % id)
		var body: Node3D = residents.members[id].body
		var study: Node3D = residents.members[id].study
		assert(is_instance_valid(body) and body.global_position.distance_to(study.global_position) < 6.0, "%s is at its own corner." % id)
		assert(study.get_meta("members", []).has(id), "The corner is its own.")
	assert(not residents.members.has("plato"), "The philosophers are on the bench, not seated.")
	assert(scene.interactables.any(func(e): return str(e.get("prompt", "")) == "Talk to The Toolmaker"), "E near one talks to it.")
	scene.sidecar.outbox = []
	ui.show_member("grant")
	assert(ui.current_view == "member:grant", "The member's page opens.")
	ui.member_page.saying = "What would you do on Monday?"
	ui.member_page.say()
	await frames()
	var asked: Array = sent("council", "chat")
	assert(asked.size() == 1 and asked[0]["member"] == "grant" and asked[0]["text"] == "What would you do on Monday?", "One chat action, the words as typed.")
	assert(ui.member_page.waiting, "It waits for the reply.")
	feed({"type": "council_chat", "error": false, "member": "grant", "name": "Grant", "text": "[offline test model] Grant, to you alone: pick the objective.",
		"usd": 0.011, "spent_today": 0.011, "replies_today": 1, "caps": {"chat_usd": 0.5, "chat_replies": 40}})
	await frames()
	assert(not ui.member_page.waiting and text_of(ui.content).contains("pick the objective"), "The reply shows on the page.")
	assert(residents.talking_to("grant"), "While its page is open it keeps facing you.")
	ui.close_panel(false)
	await frames()
	# The bell at the owner's place (scripts/council.gd ring()): E there opens the Council page's own question, whose
	# Convene sends what it always sends, and sits you in your chair at the head of the table.
	var bells := get_nodes_in_group("council_bell")
	assert(bells.size() == 1, "A bell at the owner's place on the round table.")
	var rung: Array = scene.interactables.filter(func(e): return e.get("node") == bells[0])
	assert(rung.size() == 1 and str(rung[0]["prompt"]) == "Convene the council", "E at the bell: Convene the council.")
	scene.sidecar.outbox = []
	(rung[0]["action"] as Callable).call()
	await frames()
	assert(ui.current_view == "council" and ui.council_page.from_bell, "It opens the Council page's question.")
	ui.council_page.asking = "Should the Lab share its tools?"
	ui.council_page.convene()
	await frames()
	var started: Array = sent("council", "start")
	assert(started.size() == 1 and started[0] == {"type": "council", "action": "start", "question": "Should the Lab share its tools?"},
		"The Council page's own start, the words as typed.")
	assert(scene.seating.seat != null and scene.seating.seat.is_in_group("council_owner_seat"), "And you sit down in your chair.")
	scene.seating.stand(true)
	await frames()

const MEMBERS := ["plato", "aristotle", "nietzsche", "grant", "rockefeller"]
const NAMES := {"plato": "Plato", "aristotle": "Aristotle", "nietzsche": "Nietzsche", "grant": "Grant", "rockefeller": "Rockefeller"}

func where_all(place: String) -> Dictionary:
	var out := {}
	for id in MEMBERS:
		out[id] = {"place": place}
	return out

func brief(status: String, extra: Dictionary = {}) -> Dictionary:
	var item := {"id": "cnc_0000aaaa", "question": "Should I open-source this project this year?", "asked": {"via": "page"},
		"members": MEMBERS, "names": NAMES, "accents": {"plato": "6f8fb0", "aristotle": "8a9a5b", "nietzsche": "9c4f6a",
		"grant": "4f6475", "rockefeller": "b39b5a"}, "status": status, "phase": "convene", "floor": null, "floors": {},
		"where": where_all("table"), "groups": [], "research": [], "hold": null, "phase_until": "", "minutes": 20,
		"evidence": 0, "tainted": false, "research_allowed": true, "speeches": 0, "lines": 0, "usd": 0.0,
		"created_at": "2026-10-10T20:00:00+00:00", "ended_at": "", "stop_reason": "", "outcome_type": "", "provisional": false,
		"thesis": "", "seen": false, "waiting_owner": 0, "sample": false}
	item.merge(extra, true)
	return item

func report(sessions: Array, live: String) -> Dictionary:
	var catalogue: Array = []
	for id in MEMBERS + ["thucydides"]:
		catalogue.append({"id": id, "name": NAMES.get(id, "Thucydides"), "role": "a member", "lived": "", "voiced": true,
			"lens": false, "default": id != "thucydides", "accent": "8a8f96", "card": "%s: a card." % NAMES.get(id, "Thucydides")})
	return {"type": "council", "on": true, "research": true, "catalogue": catalogue, "roster": MEMBERS, "most_seated": 6,
		"caps": {"session_usd": 5.0, "daily_usd": 15.0, "max_speeches": 80, "minutes": 20}, "spent_today": 0.12,
		"models": {"members": "claude-sonnet-5-5", "chair": "claude-haiku-5-5", "synthesis": "claude-opus-5-5"},
		"live": live, "sessions": sessions}

func line(n: int, who: String, words: String, kind: String = "opening", place: String = "table", phase: String = "convene") -> Dictionary:
	return {"type": "council_line", "id": "cnc_0000aaaa", "n": n, "from": who, "name": NAMES.get(who, "You"), "kind": kind,
		"phase": phase, "place": place, "text": words, "line": words, "at": "2026-10-10T20:00:0%dZ" % (n % 10)}

func seated(id: String) -> bool:
	return council.members.has(id) and council.members[id]["sat"] and council.members[id]["sitter"].phase == "seated"

func near(id: String, point: Vector3, metres: float) -> bool:
	var at: Vector3 = council.members[id]["body"].global_position
	return Vector2(at.x - point.x, at.z - point.z).length() <= metres

func sitting() -> void:
	assert(council.members.is_empty(), "No session, nobody at the table.")
	feed(report([brief("in_session")], "cnc_0000aaaa"))
	await frames(5)
	assert(council.members.size() == 5, "Each member comes in as a body.")
	# Dressed as its figure: Grant's own body (the Blender one, its hat part of it, DECISIONS 195), or, while that model
	# is missing, the plain figure with the hat on its head (council_figures.gd).
	var grant: Node3D = council.members["grant"]["body"]
	assert(str(grant.get("kind")) == "grant" or grant.find_child("Head", true, false) != null, "Dressed as its figure (Grant's own body, or the hat on the head).")
	# They live in the hall (scripts/council_residents.gd, DECISIONS 195): the session borrows their bodies where they
	# stand, in their corners or wherever their life took them, within the hall; nobody appears at the door.
	var residents: Node = scene.council_residents
	assert(MEMBERS.all(func(id): return residents.is_lent(id) and council.members[id]["body"] == residents.members[id].body),
		"Each member's body is the resident's own, lent to the session.")
	assert(MEMBERS.all(func(id): return near(id, council.room["centre"], 18.0)), "They come from their corners in the hall.")
	assert(await Wait.until(self, func(): return MEMBERS.all(func(id): return seated(id)), 60.0), "They walk to the table and sit.")
	for id in MEMBERS:
		var seat: Node3D = council.members[id]["seat"]
		assert(seat.furniture == "council_chair" and seat.is_in_group("council_seats") and council.members[id]["on"] == seat, "The council hall's round table.")
	var owner: Node3D = council.room["owner_seat"]
	assert(owner != null and owner.furniture == "council_chair_owner" and owner.get_meta("owner", false) and owner.is_in_group("council_owner_seat") and owner.is_free(),
		"The chair at the head of the table stays yours.")
	var centre: Vector3 = council.room["centre"]
	assert(council.room["speaker"] != null and council.room["breakouts"].size() == 3, "The hall has a speaker's place and three places for side conversations.")
	var labels: Array = council.room["breakouts"].map(func(p): return p["label"])
	assert(labels == ["the alcove by the glass", "the exedra", "the bench on the stoa"], "Taken in name order: %s" % [labels])
	for place: Dictionary in council.room["breakouts"] + [council.room["reading"]]:
		assert(Vector2(place["middle"].x - centre.x, place["middle"].z - centre.z).length() > 5.0, "Each place where it is, off the table: %s" % place["label"])
		assert(not place["seats"].is_empty() and place["stands"].size() >= 2, "Each place has its seats and standing places: %s" % place["label"])
	assert(council.room["reading"]["stands"].any(func(n): return n.get_node_or_null("Book") != null), "The reading room's lectern.")
	# Without the hall's table, the lodge's.
	var declared: Array = get_nodes_in_group("council_seats")
	for seat in declared:
		seat.remove_from_group("council_seats")
	assert(council.find_room()["seats"].all(func(s): return s.furniture == "dining_chair"), "Without the hall, the lodge's dining chairs.")
	for seat in declared:
		seat.add_to_group("council_seats")
	await walkable()
	scene.player.global_position = centre + Vector3(1.8, 0.0, 0.0)
	await frames()
	assert(council.hears(), "Near the table you hear the council.")

## The walkers' mesh (rebaked with the rooms' furniture) takes a body from the door and from behind every chair at the
## table to the speaker's place and every standing place of every side conversation and of the reading room, and back.
func walkable() -> void:
	var region: NavigationRegion3D = scene.get_node("Environment/Navigation")
	assert(await Wait.until(self, func(): return region.has_meta("refined"), 60.0), "The walkers' mesh is rebaked with the hall's furniture.")
	await frames(2)
	var map := region.get_navigation_map()
	var stands: Array = [council.room["speaker"]]
	for place: Dictionary in council.room["breakouts"] + [council.room["reading"]]:
		stands.append_array(place["stands"])
	assert(stands.size() >= 9, "Each place has its standing places.")
	var far := ""
	var froms: Array = [[council.room["entrance"], "Entrance"]]
	for seat in council.room["seats"] + [council.room["owner_seat"]]:
		froms.append([seat.floor_point() - seat.forward() * 0.75, seat.name])
	for from: Array in froms:
		for stand in stands:
			for ends in [[from[0], stand.global_position], [stand.global_position, from[0]]]:
				var path := NavigationServer3D.map_get_path(map, ends[0], ends[1], true)
				if path.is_empty() or path[path.size() - 1].distance_to(ends[1]) > 0.6 or path[0].distance_to(ends[0]) > 0.6:
					far += " %s->%s" % [from[1], stand.get_parent().name + "/" + stand.name]
	assert(far == "", "Walkable between the door, the table, the side conversations and the reading room; not:" + far)

func one_at_a_time() -> void:
	feed(line(1, "plato", "First, what do you mean by open? Define it before we argue. A craft has an end."))
	feed(line(2, "aristotle", "Start from the end and work back to the first step in your power this week."))
	await frames(3)
	assert(str(council.saying.get("table", {}).get("who", "")) == "plato", "The first line is said.")
	assert(council.queues["table"].size() == 1, "The next waits its turn: never two at once in one place.")
	assert(await Wait.until(self, func(): return council.members["plato"]["sitter"].phase in ["rising", "standing"], 3.0), "The speaker stands.")
	assert(council.members["aristotle"]["sitter"].phase == "seated", "The others stay seated.")
	assert(council.members["grant"]["sitter"].pose.glance == false, "The others turn to the speaker.")
	assert(council.subtitle_panel.visible and council.subtitle.text.begins_with("Plato:"), "Near the table, the words as subtitles.")
	assert(await Wait.until(self, func(): return str(council.saying.get("table", {}).get("who", "")) == "aristotle", 20.0), "Then the next speaker.")
	assert(await Wait.until(self, func(): return seated("plato"), 5.0), "The last speaker sits back down.")
	assert(await Wait.until(self, func(): return council.queues_empty(), 20.0), "Every line said.")

func moving() -> void:
	var where := where_all("table")
	where["nietzsche"] = {"place": "reading"}
	where["grant"] = {"place": "reading"}
	feed(report([brief("in_session", {"phase": "research", "where": where, "research": [{"id": "r1", "who": "nietzsche",
		"question": "How long do maintainers take per review?", "state": "reading", "doing": "Reading “Review times” (example.com)", "pages": 1, "findings": 0},
		{"id": "r2", "who": "grant", "question": "What do platforms allow?", "state": "reading", "doing": "Reading “Rules” (example.org)", "pages": 1, "findings": 0}]})], "cnc_0000aaaa"))
	var reading: Dictionary = council.room["reading"]
	var lectern: Node3D = reading["stands"].filter(func(n): return n.get_node_or_null("Book") != null)[0]
	assert(await Wait.until(self, func(): return near("nietzsche", lectern.global_position, 0.35), 60.0), "The first reader walks to the lectern.")
	assert(await Wait.until(self, func(): return seated("grant") and reading["seats"].has(council.members["grant"]["on"]), 60.0), "The next sits at the reading table.")
	assert(await Wait.until(self, func(): return WorkPose.on(council.members["nietzsche"]["body"]).mode == "lean", 5.0),
		"At the lectern it reads with its hands by the book, as the record says it reads.")
	var bowed: Node = council.members["grant"]["sitter"].pose
	assert(await Wait.until(self, func(): return not bowed.glance and bowed.look.y < -0.2, 5.0), "At the table it bows its head to its book.")
	scene.player.global_position = reading["middle"] + Vector3(0.8, 0.0, 0.8)
	assert(await Wait.until(self, func(): return council.subtitle_panel.visible and council.subtitle.text.contains("Reading “Review times”"), 5.0), "Near it, what it reads.")
	# Side conversations: two groups at once, each at its place, sitting on its seats.
	var groups := [{"id": "g1", "spot": 0, "members": ["plato", "nietzsche"], "topic": "what open means", "state": "talking", "turns": 0},
		{"id": "g2", "spot": 1, "members": ["aristotle", "grant", "rockefeller"], "topic": "costs", "state": "talking", "turns": 0}]
	where = {"plato": {"place": "g1"}, "nietzsche": {"place": "g1"}, "aristotle": {"place": "g2"}, "grant": {"place": "g2"}, "rockefeller": {"place": "g2"}}
	feed(report([brief("in_session", {"phase": "breakouts", "where": where, "groups": groups})], "cnc_0000aaaa"))
	assert(WorkPose.on(council.members["nietzsche"]["body"]).mode == "", "Off to talk, it stops reading.")
	var g1: Dictionary = council.room["breakouts"][0]
	var g2: Dictionary = council.room["breakouts"][1]
	assert(await Wait.until(self, func(): return ["plato", "nietzsche"].all(func(id): return seated(id) and g1["seats"].has(council.members[id]["on"])) \
		and ["aristotle", "grant", "rockefeller"].all(func(id): return seated(id) and g2["seats"].has(council.members[id]["on"])), 60.0),
		"Each group walks to its place and sits there.")
	scene.player.global_position = g1["middle"] + Vector3(-1.2, 0.0, 0.0)
	feed(line(3, "plato", "Open the code, not the world.", "breakout", "g1"))
	feed(line(4, "grant", "What does it cost a month?", "breakout", "g2"))
	await frames(3)
	assert(council.saying.has("g1") and council.saying.has("g2"), "Two groups talk at once, each in its place.")
	assert(council.subtitle.text.begins_with("Plato:"), "You hear the group you stand by.")
	assert(council.members["nietzsche"]["sitter"].pose.glance == false, "The other turns its head to the speaker.")
	assert(await Wait.until(self, func(): return sent("council", "near").any(func(m): return m.get("group", "") == "g1"), 3.0), "The server hears which group you stand by.")
	# Back to the table: they sit again.
	feed(report([brief("in_session", {"phase": "reconvene", "groups": groups})], "cnc_0000aaaa"))
	assert(await Wait.until(self, func(): return MEMBERS.all(func(id): return seated(id) and council.members[id]["on"] == council.members[id]["seat"]), 60.0),
		"Reconvened, they walk back and sit.")
	scene.player.global_position = council.room["centre"] + Vector3(1.8, 0.0, 0.0)
	await frames()
	# The reconvened debate: the speaker walks to the speaker's place, says its piece there facing the table, and goes back.
	var spot: Node3D = council.room["speaker"]
	feed(line(5, "aristotle", "We found that a review takes about two days, and that is the first number to test.", "report", "table", "reconvene"))
	await frames(3)
	assert(council.saying["table"].get("walking", false) and not council.subtitle_panel.visible, "The words wait for the speaker to reach the speaker's place.")
	assert(await Wait.until(self, func(): return near("aristotle", spot.global_position, 0.3) and council.subtitle.text.begins_with("Aristotle:"), 20.0),
		"At the speaker's place it speaks.")
	# It starts to speak on arrival, while the walker is still turning (face_yaw sets a target yaw, and how far there is
	# to turn depends on which way it came in), so give the turn a few seconds to finish; it must end up facing the table.
	var to_table: Vector3 = (council.room["centre"] - spot.global_position).normalized()
	assert(await Wait.until(self, func(): return council.members["aristotle"]["body"].global_basis.z.dot(to_table) > 0.8, 3.0), "Facing the table.")
	assert(council.members["plato"]["sitter"].pose.glance == false and seated("plato"), "The others stay seated and turn to it.")
	assert(await Wait.until(self, func(): return council.saying.is_empty() and seated("aristotle") and council.members["aristotle"]["on"] == council.members["aristotle"]["seat"], 30.0),
		"Said, it walks back to its chair and sits.")

func page() -> void:
	ui.show_council(false)
	await frames()
	assert(ui.current_view == "council", "The Council page opens.")
	var remove := ui.content.find_child("Member_grant", true, false).find_child("Remove", true, false) as Button
	remove.pressed.emit()
	assert(sent("council", "roster").back().get("remove", "") == "grant", "Remove is one card.")
	var seat := ui.content.find_child("Candidate_thucydides", true, false).find_child("Seat", true, false) as Button
	seat.pressed.emit()
	assert(sent("council", "roster").back().get("add", "") == "thucydides", "Seat is one card.")
	assert(ui.content.find_child("Live", true, false) != null, "A sitting session is on top.")
	ui.show_council_session("cnc_0000aaaa", false)
	await frames()
	assert(sent("council", "session").back()["id"] == "cnc_0000aaaa", "Opening a session asks for it whole.")
	var whole := brief("in_session", {"phase": "research", "hold": {"missing": ["nobody has looked anything up yet"]},
		"research": [{"id": "r1", "who": "nietzsche", "question": "How long do maintainers take per review?", "state": "reading", "doing": "Reading “Review times”"}],
		"evidence": [{"id": "E1", "by": "nietzsche", "claim": "Reviews take two days.", "url": "https://example.com/reviews",
			"title": "Review times", "site": "example.com", "published": "2026-09-01", "read_at": "2026-10-10T20:01:00", "quote": "two days per review", "quoted": true}]})
	whole.merge({"type": "council_session", "transcript": [line(1, "plato", "Define open."), line(2, "owner", "Simplicity matters most.", "constraint"),
		line(3, "plato", "Open the code.", "breakout", "g1")], "outcome": null}, true)
	feed(whole)
	await frames()
	assert(ui.content.find_child("Line_3", true, false) != null and text_of(ui.content).contains("side conversation 1"), "Every line as it was said, and where.")
	assert(ui.content.find_child("Reading_r1", true, false) != null, "Who reads what.")
	assert(ui.content.find_child("Source_E1", true, false) != null and text_of(ui.content).contains("https://example.com/reviews"), "Each source with its address.")
	(ui.content.find_child("Hold", true, false).find_child("Continue", true, false) as Button).pressed.emit()
	assert(sent("council", "continue").size() == 1, "Waiting for you: Continue.")
	var field := ui.content.find_child("Interject", true, false) as LineEdit
	field.text_changed.emit("send Nietzsche to research release cycles")
	(ui.content.find_child("Send", true, false) as Button).pressed.emit()
	var said: Dictionary = sent("council", "interject").back()
	assert(said["id"] == "cnc_0000aaaa" and said["text"] == "send Nietzsche to research release cycles", "Your words go to the council.")
	(ui.content.find_child("Reconvene", true, false) as Button).pressed.emit()
	assert(sent("council", "reconvene").size() == 1, "Reconvene now.")
	(ui.content.find_child("Synthesize", true, false) as Button).pressed.emit()
	assert(sent("council", "synthesize").size() == 1, "Wrap up.")
	ui.close_panel(false)
	await frames()

func outcome() -> void:
	var ended := brief("closed", {"phase": "synthesis", "outcome_type": "thesis", "thesis": "Open the code, keep the world's art private.",
		"ended_at": "2026-10-10T20:20:00+00:00", "speeches": 15, "lines": 17})
	feed(report([ended], ""))
	await frames(3)
	assert(await Wait.until(self, func(): return ui.last_toast.contains("The council has a thesis"), 5.0), "The outcome is news.")
	assert(council.card != null and scene.interactables.any(func(e): return e.get("session", "") == "cnc_0000aaaa"), "A card on the table.")
	assert(await Wait.until(self, func(): return council.members.is_empty(), 5.0), "The members leave once the last line is said.")
	var residents: Node = scene.council_residents
	assert(MEMBERS.all(func(id): return residents.members.has(id) and not residents.is_lent(id) and is_instance_valid(residents.members[id].body)),
		"Back to their lives in the hall, their bodies kept.")
	ui.show_council_session("cnc_0000aaaa", false)
	var whole := ended.duplicate()
	whole.merge({"type": "council_session", "transcript": [line(1, "plato", "Define open.")], "evidence": [], "outcome": {"type": "thesis",
		"thesis": "Open the code, keep the world's art private.", "provisional": false, "tainted": true,
		"evidence": [{"text": "Reviews take two days.", "sources": [{"id": "E1", "url": "https://example.com/reviews", "site": "example.com"}]}],
		"options": [{"text": "Rotate reviewers", "numbers": "two days a review", "risks": "fewer experts", "sources": []}],
		"arguments": [{"by": "aristotle", "text": "It is in your power."}], "missing": ["no buyer was asked"],
		"objection": {"by": "rockefeller", "text": "Support costs."}, "dissents": [{"member": "nietzsche", "text": "Borrowed ambition."}],
		"checks": [{"member": "nietzsche", "stance": "dissent", "text": "No."}],
		"actions": [{"n": 1, "text": "List what must stay private.", "why": "", "done": null},
			{"n": 2, "text": "Decide who reviews first.", "why": "", "done": null, "owner": true}], "by": "claude-opus-5-5"}}, true)
	feed(whole)
	await frames()
	assert(ui.content.find_child("Thesis", true, false) != null and text_of(ui.content).contains("Nietzsche: Borrowed ambition."), "The thesis and the dissent by name.")
	assert(ui.content.find_child("Evidence", true, false) != null and text_of(ui.content).contains("E1: example.com"), "The evidence with its sources.")
	assert(text_of(ui.content).contains("waits for your OK"), "After reading, Do it says what Genesis files waits for you.")
	assert(ui.content.find_child("Do_2", true, false) == null and text_of(ui.content).contains("Yours to do"), "No Do it for what only you can do.")
	(ui.content.find_child("Do_1", true, false) as Button).pressed.emit()
	var asked: Dictionary = sent("council", "do").back()
	assert(asked["id"] == "cnc_0000aaaa" and int(asked["n"]) == 1, "Do it sends that one action.")
	assert(sent("council", "seen").size() >= 1, "Read, it is marked seen.")
	ui.close_panel(false)
	feed(report([ended.merged({"seen": true}, true)], ""))
	await frames()
	assert(council.card == null, "Seen, the card is taken off the table.")

func offline() -> void:
	feed(report([brief("in_session")], "cnc_0000aaaa"))
	await frames(3)
	assert(council.members.size() == 5, "Back for a new session.")
	scene.sidecar.set_state("offline", "test")
	await frames()
	assert(council.members.is_empty() and council.saying.is_empty(), "Offline, the council's staging ends.")
