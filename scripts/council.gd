extends Node
## The owner's council in the world (DECISIONS 189, 192), only from the Agora server's records (sidecar/agora_sidecar/
## council.py). While its `council` report says a session is sitting, each member is a body in the council's room
## (scripts/characters/council_figures.gd dresses each figure in its own glaze and pieces): they walk in and sit at the
## round table (never the owner's chair), coming in at the room's entrance, and go where the record's `where` puts them,
## and nowhere else:
##   "table"    to its chair at the table, and sits;
##   "reading"  to the reading place: the first to the lectern, the others to the reading table's chairs, then the
##              shelves; while the record says it reads, at the lectern its hands by the book, bent over it
##              (scripts/characters/work_pose.gd "lean"), at the table its head bowed to the book before it; its plate
##              says "reading" (near it, the subtitle says what);
##   "g1" …     to its side conversation's place (the record's `groups`, each with its `spot`): the place's seats first,
##              spread round it, then its standing places, facing in.
## Lines (`council_line`, each with its `place`) are said one at a time in each place, in the order the server logged
## them; different places may talk at once. At the table the speaker rises at its chair; in the reconvened debate (a
## line whose phase is "reconvene") it walks to the speaker's place (the hall's bema) to speak, facing the table, its
## words waiting until it is there, and walks back to its chair and sits. Elsewhere the speaker turns to the others,
## and they to it (the seated turn their heads). Subtitles and the voice are the nearest place's within earshot
## (scripts/voice/voice.gd narrate(), the member's own voice); far off, lines pass quickly. Standing by a side
## conversation tells the server so ({"type": "council", "action": "near"}), so what you say then (in the chat, aloud)
## goes to that group.
## The outcome: news that waits for a pause (Read it) and a card on the table until it is read. Offline, all of it ends.
##
## The room (the contract with the council hall, docs/NORDIC_LAYOUT.md; scripts/nordic/interiors/council_hall.gd):
##   "council_seats"       the table's seats (scripts/seating/seat.gd); one may carry meta "owner" = true, the owner's
##   "council_owner_seat"  the owner's chair (never a member's)
##   "council_speaker"     the speaker's place at the table, facing it
##   "council_breakouts"   two or three places for the side conversations (taken in name order)
##   "council_reading"     the reading place
##   "council_entrance"    where members come in, facing in (they walk in from ENTER_FROM metres outside it)
## A place is a Node3D at its middle, its seats its Seat children and its meta `furniture`'s, its standing places its
## Marker3D children named Stand* (facing what they stand at; a lectern's has a Marker3D child Book at the book).
## Without the hall, the lodge: its dining table and six chairs, the fireside, the sofa by the live window and the
## middle of the room for the side conversations, the back wing's reading corner for reading. With neither (a test's
## stage) it stages nothing: the session is on the Council page.
const ContractorBody = preload("res://scripts/contractor.gd")
const Sitter = preload("res://scripts/seating/sitter.gd")
const Walker = preload("res://scripts/walker.gd")
const Figures = preload("res://scripts/characters/council_figures.gd")
const WorkPose = preload("res://scripts/characters/work_pose.gd")
const Settings = preload("res://scripts/ui/settings.gd")
const Fonts = preload("res://scripts/ui/fonts.gd")

## Within this many metres of the table's middle you hear the table; of a group's or the reading spot, that place.
const EARSHOT := 9.0
const NEAR_GROUP := 4.5
## A subtitle shows at most this many characters (whole sentences where it can).
const PIECE_CHARS := 240
## Read without voice at this many characters a second; far off, a line passes in FAR_SECONDS.
const READ_CPS := 15.0
const FAR_SECONDS := 0.6
## A narrated piece is waited for at most this long beyond its reading time (no audio, a slow engine).
const VOICE_GRACE := 8.0
const STAND_SECONDS := 0.7
## How far from a spot's middle a group or the readers stand, where it has no seats or standing places left.
const RING := 0.9
## The hall's members come in from this far outside its entrance (on the stoa), a moment apart.
const ENTER_FROM := 2.6
const ENTER_GAP := 0.8
## A speaker's words wait at most this long for it to reach the speaker's place.
const PODIUM_WAIT := 10.0
## A reader at a table: its book this far ahead of the seat, on a top this high.
const READING_REACH := 0.4
const READING_TOP := 0.76
## The lodge's places (its own frame) until the council hall exists.
const LODGE_BREAKOUTS := [Vector3(-7.4, 0.0, -2.3), Vector3(7.2, 0.0, -2.1), Vector3(2.2, 0.0, 1.4)]
const LODGE_READING := Vector3(-6.6, 0.0, 3.2)
const LODGE_ENTRANCE := Vector3(3.5, 0.0, -1.0)

var world: Node3D
var report := {}
## The sitting session's brief, or {}.
var live := {}
## member id -> {body, walker, sitter, seat, place, ticket}.
var members := {}
## place -> council_line messages waiting there; place -> the one being said:
## {who, name, kind, place, pieces, index, left, narrating, waited}.
var queues := {}
var saying := {}
var last_n := {}
## The place whose words you hear (subtitles, voice), and the group the server was last told you stand by.
var heard := ""
var near_sent := ""
var near_clock := 0.0
## Outcomes this world has announced.
var told := {}
var room := {}
var card: Node3D
var card_entry := {}
var subtitles: CanvasLayer
var subtitle: Label
var subtitle_panel: PanelContainer

func setup(owner_world: Node3D) -> void:
	world = owner_world
	world.sidecar.received.connect(on_message)
	world.sidecar.state_changed.connect(func(_state: String, _detail: String):
		if not world.sidecar.is_ready():
			queues.clear()
			saying.clear()
			subtitle_panel.visible = false
			dismiss())
	subtitles = CanvasLayer.new()
	subtitles.name = "CouncilSubtitles"
	subtitles.layer = 4
	add_child(subtitles)
	subtitle_panel = PanelContainer.new()
	subtitle_panel.name = "Subtitle"
	var style := StyleBoxFlat.new()
	style.bg_color = Color(0.05, 0.06, 0.07, 0.72)
	style.set_corner_radius_all(8)
	style.content_margin_left = 16
	style.content_margin_right = 16
	style.content_margin_top = 8
	style.content_margin_bottom = 8
	subtitle_panel.add_theme_stylebox_override("panel", style)
	subtitle_panel.set_anchors_preset(Control.PRESET_CENTER_BOTTOM)
	subtitle_panel.anchor_left = 0.18
	subtitle_panel.anchor_right = 0.82
	subtitle_panel.offset_left = 0
	subtitle_panel.offset_right = 0
	subtitle_panel.offset_top = -170
	subtitle_panel.offset_bottom = -110
	subtitle_panel.grow_vertical = Control.GROW_DIRECTION_BEGIN
	subtitle_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	subtitle_panel.visible = false
	subtitles.add_child(subtitle_panel)
	subtitle = Label.new()
	subtitle.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	subtitle.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	subtitle.add_theme_font_override("font", Fonts.style("Callout"))
	subtitle.add_theme_font_size_override("font_size", 20)
	subtitle.add_theme_color_override("font_color", Color(0.95, 0.95, 0.93))
	subtitle_panel.add_child(subtitle)

# ---- the records --------------------------------------------------------------------------------------------------

func on_message(message: Dictionary) -> void:
	match str(message.get("type", "")):
		"council":
			on_report(message)
		"council_line":
			on_line(message)

# ---- the bell at the owner's place: walk into the council room, ring it to convene everyone on a typed question, and
# everyone sits down ------------------------------------------------------------------------------------------------

## The council hall's bell (council_hall.gd convene_bell(), group "council_bell") among the world's interactables: E
## there says "Convene the council" and opens the Council page's own question (ring()), whose Convene sends what it
## always sends; sent from the bell, it also sits you in your chair at the head of the table, and the members walk in
## from wherever they are (follow_record()). While a session sits the bell opens that session's page instead, with its
## controls (step in, reconvene, wrap up). Nothing new reaches the server.
var bell_entry := {}

func watch_bell() -> void:
	if bell_entry.is_empty() or not is_instance_valid(bell_entry["node"]):
		if world == null or world.get("interactables") == null or world.get("ui") == null:
			return
		var bells := get_tree().get_nodes_in_group("council_bell")
		if bells.is_empty():
			return
		bell_entry = {"node": bells[0], "label": "the council's bell", "prompt": "Convene the council", "action": ring}
		world.interactables.append(bell_entry)
	bell_entry["prompt"] = "Convene the council" if live.is_empty() else "The council is sitting: step in"

func ring() -> void:
	var ui = world.get("ui")
	if ui == null:
		return
	if not live.is_empty():
		ui.show_council_session(str(live.get("id", "")))
		return
	ui.show_council()
	ui.council_page.from_bell = true
	ui.council_page.focus_question()

## You, in your chair at the head of the table (the group "council_owner_seat"), walking to it from where you are.
func sit_owner() -> void:
	var seating = world.get("seating")
	var seats := get_tree().get_nodes_in_group("council_owner_seat").filter(func(s): return is_instance_valid(s))
	if seating == null or seats.is_empty():
		return
	seating.sit(seats[0])

func on_report(message: Dictionary) -> void:
	report = message
	var live_id := str(message.get("live", ""))
	live = {}
	for item in message.get("sessions", []):
		if str(item.get("id", "")) == live_id and str(item.get("status", "")) in ["in_session", "synthesizing"]:
			live = item
	if not live.is_empty():
		follow_record()
	elif queues_empty():
		dismiss()
	for item in message.get("sessions", []).slice(0, 3):
		var id := str(item.get("id", ""))
		if str(item.get("outcome_type", "")) != "" and not item.get("seen", false) and not told.has(id):
			told[id] = true
			announce(item)
		elif item.get("seen", false) and str(card_entry.get("session", "")) == id:
			clear_card()

func on_line(message: Dictionary) -> void:
	var id := str(message.get("id", ""))
	var n := int(message.get("n", 0))
	if n <= int(last_n.get(id, 0)):
		return
	last_n[id] = n
	var place := str(message.get("place", "table"))
	if not queues.has(place):
		queues[place] = []
	queues[place].append(message)

func queues_empty() -> bool:
	return saying.is_empty() and queues.values().all(func(q): return q.is_empty())

# ---- the room ---------------------------------------------------------------------------------------------------------

## {seats: [Seat] (the members'), owner_seat: Seat or null, speaker: Node3D or null, breakouts: [place], reading: place,
## entrance: Vector3, inward: Vector3 (from the entrance into the room), centre: Vector3, where: String}: the council's
## room, or {} for none. A place is {middle: Vector3, seats: [Seat], stands: [Marker3D], label: String}: a spot's Seat
## children and its furniture's (meta `furniture`), and its Marker3D children named Stand*.
func find_room() -> Dictionary:
	var tree := get_tree()
	var declared: Array = tree.get_nodes_in_group("council_seats").filter(func(s): return is_instance_valid(s) and s.has_method("is_free"))
	if not declared.is_empty():
		var owners: Array = tree.get_nodes_in_group("council_owner_seat").filter(func(s): return is_instance_valid(s))
		owners.append_array(declared.filter(func(s): return s.get_meta("owner", false)))
		var mine: Node3D = owners[0] if not owners.is_empty() else null
		var seats: Array = declared.filter(func(s): return not owners.has(s))
		var centre := centre_of(declared)
		var spots: Array = tree.get_nodes_in_group("council_breakouts").filter(func(n): return n is Node3D)
		spots.sort_custom(func(a, b): return str(a.name) < str(b.name))
		var breakouts: Array = spots.map(func(n): return place_of(n))
		if breakouts.is_empty():
			breakouts = [centre + Vector3(4, 0, 0), centre + Vector3(-4, 0, 0), centre + Vector3(0, 0, 4)].map(func(p): return bare(p))
		var reading_nodes: Array = tree.get_nodes_in_group("council_reading").filter(func(n): return n is Node3D)
		var entrances: Array = tree.get_nodes_in_group("council_entrance").filter(func(n): return n is Node3D)
		var speaker: Array = tree.get_nodes_in_group("council_speaker")
		var entrance: Vector3 = entrances[0].global_position if not entrances.is_empty() else centre + Vector3(0, 0, 5)
		var inward := Vector3(centre.x - entrance.x, 0.0, centre.z - entrance.z).normalized()
		if not entrances.is_empty():
			inward = -entrances[0].global_basis.z
			inward = Vector3(inward.x, 0.0, inward.z).normalized()
		return {"seats": seats, "owner_seat": mine, "speaker": speaker[0] if not speaker.is_empty() else null,
			"breakouts": breakouts, "centre": centre, "where": "the council hall",
			"reading": place_of(reading_nodes[0]) if not reading_nodes.is_empty() else bare(centre + Vector3(0, 0, -4)),
			"entrance": entrance, "inward": inward, "outside": ENTER_FROM if not entrances.is_empty() else 0.0}
	var seating = world.get("seating")
	var interiors = world.get("interiors")
	var lodge: Node3D = interiors.rooms.get("lodge") if interiors != null else null
	if seating == null or lodge == null:
		return {}
	var chairs: Array = seating.seats.filter(func(s): return is_instance_valid(s) and s.furniture == "dining_chair" and lodge.is_ancestor_of(s))
	if chairs.is_empty():
		return {}
	var frame := lodge.global_transform
	var centre := centre_of(chairs)
	var entrance: Vector3 = frame * LODGE_ENTRANCE
	return {"seats": chairs, "owner_seat": null, "speaker": null, "centre": centre,
		"breakouts": LODGE_BREAKOUTS.map(func(p): return bare(frame * p)), "reading": bare(frame * LODGE_READING),
		"entrance": entrance, "inward": Vector3(centre.x - entrance.x, 0.0, centre.z - entrance.z).normalized(), "outside": 0.0,
		"where": "your table in the lodge"}

## A place declared by the room: its middle, its seats (its own Seat children and its furniture's), its standing places.
static func place_of(node: Node3D) -> Dictionary:
	var seats: Array = node.get_children().filter(func(n): return n.has_method("is_free"))
	var furniture = node.get_meta("furniture", null)
	if furniture is Node and is_instance_valid(furniture):
		seats.append_array(furniture.get_children().filter(func(n): return n.has_method("is_free")))
	var stands: Array = node.get_children().filter(func(n): return n is Marker3D and not n.has_method("is_free") and String(n.name).begins_with("Stand"))
	return {"middle": node.global_position, "seats": seats, "stands": stands, "label": str(node.get_meta("label", ""))}

## A place that is only a point on the floor (the lodge's): its members stand in a ring round it.
static func bare(point: Vector3) -> Dictionary:
	return {"middle": point, "seats": [], "stands": [], "label": ""}

static func centre_of(nodes: Array) -> Vector3:
	var sum := Vector3.ZERO
	for node in nodes:
		sum += node.global_position
	return sum / float(maxi(nodes.size(), 1))

## Where on the floor a member stands at a place: round its middle, `index` of `count`, facing in.
func ring_point(centre: Vector3, index: int, count: int, phase := 0.0) -> Vector3:
	var angle := phase + TAU * float(index) / float(maxi(count, 1))
	return centre + Vector3(sin(angle), 0.0, cos(angle)) * (RING if count > 1 else 0.6)

## The yaw a body standing on `marker` faces (the marker faces along its -Z, as the room's markers and the seats do).
static func facing_of(marker: Node3D) -> float:
	var ahead := -marker.global_basis.z
	return atan2(ahead.x, ahead.z)

## Where each member the record puts at `place` goes, by id: {seat} to sit there, or {at, facing} to stand there, with
## `desk` (a book on a lectern or on the table before the seat) where it reads. At the table each member's own chair; at
## a side conversation the place's seats first (spread round it, so a pair face each other), then its standing places,
## then a ring round its middle; at the reading place the lectern first, then the reading table's chairs, then the rest.
func slots_of(place: String) -> Dictionary:
	var out := {}
	var ids := members_at(place)
	if place == "table":
		for id in ids:
			out[id] = {"seat": members[id]["seat"]}
		return out
	var spot := spot_of(place)
	if spot.is_empty():
		return out
	var bodies: Array = members.values().map(func(m): return m["body"])
	var seats: Array = spot["seats"].filter(func(s): return is_instance_valid(s) and (s.is_free() or bodies.has(s.occupant)))
	var stands: Array = spot["stands"].filter(func(n): return is_instance_valid(n))
	var lecterns: Array = stands.filter(func(n): return n.get_node_or_null("Book") != null)
	var order: Array = []
	if place == "reading":
		order.append_array(lecterns)
		order.append_array(spread(seats, ids.size() - order.size()))
		order.append_array(stands.filter(func(n): return not lecterns.has(n)))
	else:
		order.append_array(spread(seats, ids.size()))
		order.append_array(stands)
	var over := ids.size() - order.size()
	for index in ids.size():
		var id: String = ids[index]
		if index < order.size():
			var node: Node3D = order[index]
			if node.has_method("is_free"):
				out[id] = {"seat": node, "desk": desk_before(node) if place == "reading" else Vector3.INF}
			else:
				out[id] = {"at": node.global_position, "facing": facing_of(node), "desk": node.get_node("Book").global_position if node.get_node_or_null("Book") != null else Vector3.INF}
		else:
			var at := ring_point(spot["middle"], index - order.size(), over, 0.4)
			out[id] = {"at": at, "facing": atan2(spot["middle"].x - at.x, spot["middle"].z - at.z), "desk": Vector3.INF}
	return out

## `count` of `seats`, spread over them (two of five are its ends, facing each other), or all of them.
static func spread(seats: Array, count: int) -> Array:
	if count <= 0:
		return []
	if count >= seats.size():
		return seats.duplicate()
	if count == 1:
		return [seats[seats.size() / 2]]
	var out: Array = []
	for index in count:
		out.append(seats[roundi(float(index) * float(seats.size() - 1) / float(count - 1))])
	return out

## The book before a reader at a table: on the table's top (READING_TOP over the floor), just ahead of the seat.
static func desk_before(seat: Node3D) -> Vector3:
	var floor: Vector3 = seat.floor_point()
	return floor + seat.forward() * READING_REACH + Vector3(0.0, READING_TOP, 0.0)

# ---- the bodies -----------------------------------------------------------------------------------------------------

func follow_record() -> void:
	if room.is_empty():
		room = find_room()
	if room.is_empty():
		return
	var names: Dictionary = live.get("names", {})
	var accents: Dictionary = live.get("accents", {})
	var free: Array = room["seats"].duplicate()
	for id in members:
		free.erase(members[id]["seat"])
	var arriving := 0
	for member_id in live.get("members", []):
		var id := str(member_id)
		if members.has(id):
			continue
		var seat: Node3D = null
		for each in free:
			if each.is_free():
				seat = each
				break
		if seat == null:
			continue  # more members than seats: they speak on the Council page
		free.erase(seat)
		spawn(id, str(names.get(id, id.capitalize())), Color(str(accents.get(id, "8a8f96"))), seat, arriving)
		arriving += 1
	var where: Dictionary = live.get("where", {})
	var moved := {}
	for id in members:
		var place := str(where.get(id, {}).get("place", "table")) if where.get(id) is Dictionary else "table"
		if place != members[id]["place"]:
			moved[place] = true
			moved[members[id]["place"]] = true
			members[id]["place"] = place
	# Everyone at a place someone came to or left takes its slot again if it changed (the place's seats are shared out by
	# who is there).
	var slots := {}
	for place in moved:
		slots[place] = slots_of(place)
	for id in members:
		var m: Dictionary = members[id]
		if m["slot_place"] != m["place"] or (moved.has(m["place"]) and m.get("slot", {}) != slots[m["place"]].get(id, {})):
			go(id, m["place"])
	for id in members:
		var m: Dictionary = members[id]
		if m["place"] == "reading" and is_instance_valid(m["body"]):
			m["body"].set_state_word("reading" if doing_of(id) != "" else "")
		read_pose(id)

## A member's body comes in at the room's entrance (the hall's: outside its door, `outside` metres back, so it walks in),
## the `order`th to come in a moment after the one before.
## A member's body for the session: the resident's own, borrowed from its life in the hall (scripts/council_residents.gd
## claim(); it walks to the table from wherever it was, DECISIONS 195), or, where nobody by that id lives (the lodge's
## table, a member seated mid-session), one made here that comes in at the entrance.
func spawn(id: String, display: String, accent: Color, seat: Node3D, order := 0) -> void:
	var lent: Dictionary = world.council_residents.claim(id) if world.get("council_residents") != null else {}
	var body: Node3D
	var walker: Node
	var sitter: Node
	if lent.is_empty():
		body = ContractorBody.new()
		body.build({"id": "council." + id, "name": display, "style": ""}, accent)
		body.name = "Council_" + id
		add_child(body)
		Figures.dress(body, id, accent)
		walker = Walker.new()
		walker.name = "Walker"
		walker.mover = body
		walker.body = body
		add_child(walker)
		sitter = Sitter.attach(body)
	else:
		body = lent["body"]
		walker = lent["walker"]
		sitter = lent["sitter"]
	var risen := func(): stood_up(id)
	var m := {"body": body, "walker": walker, "sitter": sitter, "seat": seat, "on": null, "place": "", "slot_place": "",
		"ticket": 0, "sat": false, "podium": false, "desk": Vector3.INF, "lent": not lent.is_empty(), "risen": risen,
		"leaves_at": Time.get_ticks_msec() + int(order * ENTER_GAP * 1000.0)}
	members[id] = m
	sitter.risen.connect(risen)
	if lent.is_empty():
		var inward: Vector3 = room["inward"]
		var side := inward.cross(Vector3.UP)
		var start: Vector3 = walker.nearest_floor(room["entrance"] - inward * float(room["outside"]) + side * randf_range(-0.5, 0.5))
		walker.place(start, atan2(inward.x, inward.z))
	plate(id, false)

## Off to `place`: up from its seat first if it sits, then a walk there, then what it does there.
func go(id: String, place: String) -> void:
	var m: Dictionary = members[id]
	m["place"] = place
	m["slot_place"] = place
	m["podium"] = false
	m["facing"] = ""
	m["ticket"] = int(m["ticket"]) + 1
	var ticket: int = m["ticket"]
	m["body"].set_state_word("")
	m["desk"] = Vector3.INF
	read_pose(id)
	if m["sat"]:
		m["sitter"].rise(Sitter.EXIT_SECONDS)
		return  # stood_up() walks on
	var wait := (int(m["leaves_at"]) - Time.get_ticks_msec()) / 1000.0
	if wait > 0.0:
		get_tree().create_timer(wait).timeout.connect(func():
			if members.get(id) == m and m["ticket"] == ticket and not m["sat"]:
				walk(id, ticket))
		return
	walk(id, ticket)

func stood_up(id: String) -> void:
	var m: Dictionary = members.get(id, {})
	if m.is_empty() or not is_instance_valid(m["body"]):
		return
	if m["on"] != null and is_instance_valid(m["on"]):
		m["on"].release(m["body"])
	m["on"] = null
	m["sat"] = false
	var stood: Transform3D = m["body"].global_transform
	m["walker"].rest_activity = "idle"
	m["walker"].set_process(true)
	# Back onto the walkable floor (a chair pushed under the table leaves its sitter by the table's edge, off the mesh).
	m["walker"].settle(m["walker"].nearest_floor(stood.origin), atan2(stood.basis.z.x, stood.basis.z.z))
	if m["podium"]:
		to_podium(id, int(m["ticket"]))
	elif m["place"] != "table" or not m.get("rose_to_speak", false):
		walk(id, int(m["ticket"]))

## To its slot at its place: to a seat, and sits; or to a standing place, and faces in (a reader there reads).
func walk(id: String, ticket: int) -> void:
	var m: Dictionary = members[id]
	var place: String = m["place"]
	var walker: Node = m["walker"]
	var slot: Dictionary = slots_of(place).get(id, {})
	if slot.is_empty():
		return
	m["desk"] = slot.get("desk", Vector3.INF)
	m["slot"] = slot
	if slot.has("seat"):
		var seat: Node3D = slot["seat"]
		var seating = world.get("seating")
		var spot: Vector3 = seating.stand_spots(seat, seat.forward())[0] if seating != null else seat.floor_point()
		walker.go_to(walker.nearest_floor(spot), func(_reached: bool):
			if m["ticket"] == ticket and m["place"] == place:
				sit_down(id, seat), false, false, atan2(seat.forward().x, seat.forward().z))
		return
	var point: Vector3 = slot["at"]
	walker.go_to(point, func(_reached: bool):
		if m["ticket"] != ticket:
			return
		walker.face_yaw(slot["facing"])
		read_pose(id), false, true, slot["facing"])

## Sits on `seat` (its own chair at the table, a place's seat); taken meanwhile (the owner sat there), it stands by it.
func sit_down(id: String, seat: Node3D) -> void:
	var m: Dictionary = members[id]
	if seat == null or not is_instance_valid(seat) or not seat.claim(m["body"]):
		m["walker"].face(seat.global_position if seat != null and is_instance_valid(seat) else place_centre(m["place"]))
		return
	m["walker"].stop()
	m["walker"].set_process(false)
	m["walker"].rest_activity = "sit"
	m["sat"] = true
	m["on"] = seat
	m["sitter"].sit(seat)

## A reader standing at the lectern reads with its hands (scripts/characters/work_pose.gd "lean": both hands on the
## lectern's edge by the book, bent over it) only while the record says it reads; one seated at the reading table bows
## its head to the book before it (look_round()); one with no book before it (at the shelves) just stands there
## reading. Nothing else poses.
func read_pose(id: String) -> void:
	var m: Dictionary = members.get(id, {})
	if m.is_empty() or not is_instance_valid(m["body"]):
		return
	var desk: Vector3 = m["desk"]
	var reading: bool = reads(id) and not m["sat"] and not m["walker"].is_moving() \
		and m["body"].global_position.distance_to(desk) < 1.4
	var pose: Node = m.get("pose")
	if pose == null and reading:
		pose = WorkPose.on(m["body"])
		m["pose"] = pose
	if pose == null or not is_instance_valid(pose):
		return
	if reading:
		pose.desk = desk
		pose.looks = [desk]
		pose.aim = Vector3.INF
		pose.lean_in = 0.0
		pose.tool = ""
		pose.mode = "lean"
	else:
		pose.mode = ""

## The speaker in the reconvened debate goes to the speaker's place (the hall's bema) to speak, facing the table.
func to_podium(id: String, ticket: int) -> void:
	var m: Dictionary = members[id]
	var spot: Node3D = room["speaker"]
	var at := spot.global_position
	var facing := atan2(room["centre"].x - at.x, room["centre"].z - at.z)
	m["walker"].go_to(at, func(_reached: bool):
		if m["ticket"] != ticket or not m["podium"]:
			return
		m["walker"].face_yaw(facing)
		var line: Dictionary = saying.get("table", {})
		if line.get("walking", false) and str(line.get("who", "")) == id:
			line["walking"] = false
			m["body"].set_activity("talk")
			next_piece("table"), false, true, facing)

## The members the record puts at `place`, in the record's order.
func members_at(place: String) -> Array:
	var where: Dictionary = live.get("where", {})
	return members.keys().filter(func(id): return (str(where[id].get("place", "table")) if where.get(id) is Dictionary else "table") == place)

func group_of(place: String) -> Dictionary:
	for group in live.get("groups", []):
		if str(group.get("id", "")) == place:
			return group
	return {}

## The place (as find_room() gives it) the record's `place` is: the reading place, or the group's breakout spot.
func spot_of(place: String) -> Dictionary:
	if room.is_empty() or place == "table":
		return {}
	if place == "reading":
		return room["reading"]
	var spots: Array = room["breakouts"]
	return spots[int(group_of(place).get("spot", 0)) % spots.size()] if not spots.is_empty() else {}

## Where a place is: the table's middle, the reading place's or the group's breakout spot's.
func place_centre(place: String) -> Vector3:
	if room.is_empty():
		return Vector3.INF
	if place == "table":
		return room["centre"]
	var spot := spot_of(place)
	return spot["middle"] if not spot.is_empty() else Vector3.INF

func group_middle(place: String) -> Vector3:
	var centre := place_centre(place)
	return centre if centre.is_finite() else Vector3.ZERO

## Whether `id` is at the reading place with a book before it, and the record says it reads.
func reads(id: String) -> bool:
	var m: Dictionary = members.get(id, {})
	return not m.is_empty() and m["place"] == "reading" and (m["desk"] as Vector3).is_finite() and doing_of(id) != ""

func doing_of(id: String) -> String:
	for task in live.get("research", []):
		if str(task.get("who", "")) == id and str(task.get("state", "")) == "reading":
			return str(task.get("doing", ""))
	return ""

func dismiss() -> void:
	for id in members:
		var m: Dictionary = members[id]
		if m["on"] != null and is_instance_valid(m["on"]) and is_instance_valid(m["body"]):
			m["on"].release(m["body"])
		if is_instance_valid(m["sitter"]) and m["sitter"].risen.is_connected(m["risen"]):
			m["sitter"].risen.disconnect(m["risen"])
		if m.get("lent", false):
			# A resident: back to its life in the hall from where it stands (scripts/council_residents.gd).
			if world.get("council_residents") != null:
				world.council_residents.release(id)
			continue
		if is_instance_valid(m["walker"]):
			m["walker"].queue_free()
		if is_instance_valid(m["body"]):
			m["body"].queue_free()
	members.clear()
	room = {}

## Only a speaker (or a reader) wears its name over its head: six plates over one table read as one blur.
func plate(id: String, shown: bool) -> void:
	var body = members.get(id, {}).get("body")
	if body != null and is_instance_valid(body) and body.get("nameplate") != null and is_instance_valid(body.nameplate):
		body.nameplate.set_process(shown)  # it shows itself by distance each frame (scripts/nameplate.gd)
		body.nameplate.visible = shown

# ---- saying the lines, one at a time in each place --------------------------------------------------------------------

func _process(delta: float) -> void:
	watch_bell()
	heard = nearest_place()
	tell_near(delta)
	for place in queues.keys():
		if not saying.has(place) and not queues[place].is_empty():
			begin(place, queues[place].pop_front())
	for place in saying.keys():
		step(place, delta)
	if live.is_empty() and queues_empty() and not members.is_empty():
		dismiss()  # the session is over and its last line said
	show_subtitle()
	look_round()
	for id in members:
		if members[id]["place"] == "reading":
			read_pose(id)

func begin(place: String, message: Dictionary) -> void:
	var who := str(message.get("from", ""))
	var line := {"who": who, "name": str(message.get("name", who)), "kind": str(message.get("kind", "")), "place": place,
		"pieces": pieces_of(str(message.get("text", ""))), "index": -1, "left": 0.0, "narrating": false, "waited": 0.0}
	saying[place] = line
	if members.has(who):
		var m: Dictionary = members[who]
		m["body"].set_voice_cue("speaking")
		plate(who, true)
		if place == "table" and m["place"] == "table" and podium_for(message):
			# The reconvened debate: the speaker walks to the speaker's place to speak, and the words wait for it.
			line["walking"] = true
			m["podium"] = true
			m["ticket"] = int(m["ticket"]) + 1
			if m["sat"]:
				m["sitter"].rise(Sitter.EXIT_SECONDS)  # stood_up() walks on
			else:
				to_podium(who, int(m["ticket"]))
			return
		if m["sat"] and place == "table":
			m["sitter"].rise(STAND_SECONDS)
			m["rose_to_speak"] = true
		if not m["sat"]:
			m["body"].set_activity("talk")
	next_piece(place)

## Whether this line at the table is said from the speaker's place: in the reconvened debate (the line's own phase, as the
## server logged it), when the room has one.
func podium_for(message: Dictionary) -> bool:
	return room.get("speaker") != null and is_instance_valid(room["speaker"]) \
		and str(message.get("phase", live.get("phase", ""))) == "reconvene"

func step(place: String, delta: float) -> void:
	var line: Dictionary = saying[place]
	if line.get("walking", false):
		# On its way to the speaker's place: the words wait for it, PODIUM_WAIT at most (a walk that can't get there).
		line["waited"] = float(line["waited"]) + delta
		if float(line["waited"]) > PODIUM_WAIT:
			line["walking"] = false
			next_piece(place)
		return
	line["left"] = float(line["left"]) - delta
	line["waited"] = float(line["waited"]) + delta
	if line["narrating"]:
		var voice = world.get("voice")
		var done: bool = voice == null or (voice.reply.is_empty() and not voice.speaker.playing)
		if (done and float(line["waited"]) > 0.4) or float(line["left"]) <= -VOICE_GRACE:
			next_piece(place)
	elif float(line["left"]) <= 0.0:
		next_piece(place)

func next_piece(place: String) -> void:
	var line: Dictionary = saying[place]
	line["index"] = int(line["index"]) + 1
	var pieces: Array = line["pieces"]
	if int(line["index"]) >= pieces.size():
		finish_line(place)
		return
	var words: String = pieces[line["index"]]
	var near := heard == place
	line["waited"] = 0.0
	line["narrating"] = false
	line["left"] = maxf(2.0, words.length() / READ_CPS) if near else FAR_SECONDS
	if near:
		var who := str(line["who"])
		var voice = world.get("voice")
		if who != "owner" and voice != null and Settings.voice_speaks():
			line["narrating"] = voice.narrate("council." + who, words)

func finish_line(place: String) -> void:
	var line: Dictionary = saying[place]
	saying.erase(place)
	var who := str(line.get("who", ""))
	if members.has(who):
		var m: Dictionary = members[who]
		m["body"].set_voice_cue("")
		if not m["sat"]:
			m["body"].set_activity("idle")
		plate(who, m["place"] == "reading")
		if m["podium"]:
			# Said from the speaker's place: back to its chair, and it sits.
			m["podium"] = false
			m["ticket"] = int(m["ticket"]) + 1
			if m["place"] == "table" and not m["sat"]:
				walk(who, int(m["ticket"]))
		elif m.get("rose_to_speak", false):
			m.erase("rose_to_speak")
			if m["place"] == "table":
				m["sat"] = false
				sit_back(who)

## A speaker at the table sits back down at its chair once it has said its piece.
func sit_back(id: String) -> void:
	var m: Dictionary = members[id]
	if m["seat"] == null or not is_instance_valid(m["seat"]) or not m["seat"].claim(m["body"]):
		return
	m["walker"].stop()
	m["walker"].set_process(false)
	m["walker"].rest_activity = "sit"
	m["sat"] = true
	m["on"] = m["seat"]
	m["sitter"].sit(m["seat"], Vector3.ZERO, Sitter.ENTER_SECONDS)

## The place you hear: the nearest one within its earshot (the table EARSHOT, a group or the reading spot NEAR_GROUP).
func nearest_place() -> String:
	if room.is_empty() or world.player == null or live.is_empty() and queues_empty():
		return ""
	var at: Vector3 = world.player.global_position
	var best := ""
	var best_d := INF
	var places := ["table", "reading"]
	for group in live.get("groups", []):
		places.append(str(group.get("id", "")))
	for place in places:
		var centre := place_centre(place)
		if not centre.is_finite():
			continue
		var d := Vector2(at.x - centre.x, at.z - centre.z).length()
		if d <= (EARSHOT if place == "table" else NEAR_GROUP) and d < best_d:
			best = place
			best_d = d
	return best

## Whether you hear the table (the old interface the tests and the voice use).
func hears() -> bool:
	return heard == "table" or nearest_place() == "table"

## Standing by a side conversation: the server hears of it (twice a second at most), so your words go to that group.
func tell_near(delta: float) -> void:
	near_clock -= delta
	if live.is_empty() or near_clock > 0.0:
		return
	near_clock = 0.5
	var group := heard if heard.begins_with("g") else ""
	if group != near_sent:
		near_sent = group
		world.sidecar.send({"type": "council", "action": "near", "id": str(live.get("id", "")), "group": group})

func show_subtitle() -> void:
	var line: Dictionary = saying.get(heard, {})
	if not line.is_empty() and int(line["index"]) >= 0 and int(line["index"]) < line["pieces"].size():
		var words: String = line["pieces"][line["index"]]
		subtitle.text = "%s: %s" % [line["name"], words] if int(line["index"]) == 0 else words
		subtitle_panel.visible = true
		return
	if heard == "reading":
		var lines: Array = []
		for id in members_at("reading"):
			var doing := doing_of(id)
			if doing != "":
				lines.append("%s · %s" % [live.get("names", {}).get(id, id), doing])
		if not lines.is_empty():
			subtitle.text = "\n".join(lines)
			subtitle_panel.visible = true
			return
	subtitle_panel.visible = false

## A speech in pieces of whole sentences, each at most PIECE_CHARS (a longer sentence is cut at a word).
static func pieces_of(text: String) -> Array:
	var out: Array = []
	var sentences := RegEx.create_from_string("(?<=[.!?…])\\s+").sub(text.strip_edges(), "\n", true).split("\n", false)
	var piece := ""
	for sentence in sentences:
		var each := sentence.strip_edges()
		while each.length() > PIECE_CHARS:
			var cut := each.left(PIECE_CHARS).rfind(" ")
			cut = cut if cut > 40 else PIECE_CHARS
			if piece != "":
				out.append(piece)
				piece = ""
			out.append(each.left(cut).strip_edges())
			each = each.substr(cut).strip_edges()
		if piece != "" and piece.length() + each.length() + 1 > PIECE_CHARS:
			out.append(piece)
			piece = ""
		piece = each if piece == "" else piece + " " + each
	if piece != "":
		out.append(piece)
	return out

## Those seated at a place turn their heads to whoever speaks there (you, for your own words; the speaker at the
## speaker's place); those standing in a group turn to face it; with nobody speaking the seated glance about.
func look_round() -> void:
	var targets := {}
	for place in saying:
		var who := str(saying[place].get("who", ""))
		if who == "owner" and world.player != null:
			targets[place] = world.player.global_position + Vector3(0, 1.6, 0)
		elif members.has(who) and is_instance_valid(members[who]["body"]):
			targets[place] = members[who]["body"].global_position + Vector3(0, 1.5, 0)
	for id in members:
		var m: Dictionary = members[id]
		var sitter: Node = m["sitter"]
		var place: String = m["place"]
		var line: Dictionary = saying.get(place, {})
		var speaker := str(line.get("who", ""))
		var target: Vector3 = targets.get(place, Vector3.INF)
		if id == speaker:
			continue
		if not target.is_finite() and m["sat"] and reads(id):
			target = m["desk"]  # bowed over its book
		if m["sat"]:
			if not is_instance_valid(sitter) or sitter.pose == null:
				continue
			if not target.is_finite():
				sitter.pose.glance = true
				continue
			var body: Node3D = m["body"]
			var local: Vector3 = body.global_transform.basis.inverse() * (target - (body.global_position + Vector3(0, 1.2, 0)))
			sitter.pose.glance = false
			sitter.pose.look = Vector2(clampf(atan2(local.x, local.z), -1.3, 1.3), clampf(atan2(local.y, Vector2(local.x, local.z).length()), -0.5, 0.4))
		elif place.begins_with("g") and target.is_finite() and m.get("facing", "") != speaker and not m["walker"].is_moving():
			m["facing"] = speaker
			m["walker"].face(target)

# ---- the outcome ------------------------------------------------------------------------------------------------------

func announce(item: Dictionary) -> void:
	var id := str(item.get("id", ""))
	var words := "The council has a thesis on “%s”." % str(item.get("question", "")) if str(item.get("outcome_type", "")) == "thesis" \
		else "The council ended without a thesis on “%s”." % str(item.get("question", ""))
	if world.get("breakpoints") != null and world.ui != null:
		world.breakpoints.toast(words, "Read it", world.ui.show_council_session.bind(id), 12.0)
	place_card(id, str(item.get("question", "")))

## The outcome card, lying on the table until it is read.
func place_card(session_id: String, question: String) -> void:
	clear_card()
	if room.is_empty():
		room = find_room()
	if room.is_empty():
		return
	var seat: Node3D = room["seats"][0]
	card = Node3D.new()
	card.name = "CouncilCard"
	add_child(card)
	card.global_position = Vector3(room["centre"].x, seat.floor_point().y + 0.765, room["centre"].z)
	var paper := MeshInstance3D.new()
	var box := BoxMesh.new()
	box.size = Vector3(0.21, 0.004, 0.15)
	paper.mesh = box
	var ink := StandardMaterial3D.new()
	ink.albedo_color = Color(0.93, 0.91, 0.86)
	paper.material_override = ink
	card.add_child(paper)
	var label := Label3D.new()
	label.text = "THE COUNCIL'S THESIS\n%s" % question.left(70)
	label.font_size = 28
	label.pixel_size = 0.0011
	label.width = 180.0
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	label.modulate = Color(0.12, 0.12, 0.14)
	label.outline_size = 0
	label.rotation = Vector3(-PI / 2, 0, 0)
	label.position = Vector3(0, 0.003, 0)
	card.add_child(label)
	card_entry = {"node": card, "label": "the council's thesis", "prompt": "Read the council's thesis",
		"action": world.ui.show_council_session.bind(session_id), "session": session_id}
	if world.get("interactables") != null:
		world.interactables.append(card_entry)

func clear_card() -> void:
	if not card_entry.is_empty() and world.get("interactables") != null:
		world.interactables.erase(card_entry)
	card_entry = {}
	if card != null and is_instance_valid(card):
		card.queue_free()
	card = null
