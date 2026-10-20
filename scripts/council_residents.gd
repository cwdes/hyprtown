extends Node
## The council's members at home in the council hall (DECISIONS 195). Whoever sits on the owner's council (the roster
## the Agora server reports; offline, the catalogue's defaults in data/council/members.json) is a body in the hall
## whenever the world runs, not only while a session sits. Between sessions each lives in its own corner
## (scripts/nordic/interiors/council_hall.gd's Study_* nodes): it stands at its desk or table, sits there with a book,
## writes at its desk, goes to the hearth (now and then two of them sit there together), reads in the reading room,
## walks out onto the stoa, or stands at the glass looking at the water. Presentation only: idle life, never work.
## Nothing here reads a model's words; no research, speech or debate is ever shown here (the session engine,
## scripts/council.gd, borrows the bodies for that: claim() and release()).
##
## Near one, it turns to you; E talks to it one-on-one (scripts/ui/pages/member.gd, one model call a reply, under the
## chat's own cap). While its page is open it keeps facing you.
##
## The hall's contract (docs/NORDIC_LAYOUT.md): Spot_<name> markers in "council_studies" (meta `members`, Stand*
## children, meta `furniture` whose Seat children are its seats), Hearth in "council_lounge", Reading in
## "council_reading", BreakoutA_Alcove and BreakoutC_Stoa in "council_breakouts". A member without a study of its own
## (a seated extra: Thucydides, say) lives at the reading room.
const ContractorBody = preload("res://scripts/contractor.gd")
const Walker = preload("res://scripts/walker.gd")
const Sitter = preload("res://scripts/seating/sitter.gd")
const WorkPose = preload("res://scripts/characters/work_pose.gd")
const Carried = preload("res://scripts/characters/carried.gd")
const Layout = preload("res://scripts/nordic/layout.gd")

const CATALOGUE := "res://data/council/members.json"
const FIGURES := "res://scripts/characters/council_figures.gd"
## Within this far (and seen), a member turns to you; beyond that it goes back to its life.
const GREET_RANGE := 3.2
const LEAVE_RANGE := 4.6
const GREET_SECONDS := 2.4
## How long it pauses standing, and how long it sits (seconds, at random between).
const PAUSE := Vector2(12.0, 35.0)
const SIT := Vector2(40.0, 110.0)
## What it does next, by weight: at its own corner standing, sitting there with a book, writing at its desk, by the
## fire, in the reading room, out on the stoa, at the glass.
const DOINGS := {"corner": 3.0, "read": 2.5, "write": 2.0, "fire": 2.0, "reading_room": 1.2, "stoa": 1.2, "view": 1.0}
## A member choosing the fire while someone already sits there joins them this often.
const JOIN := 0.8

## One member: its body and what it is doing. `state`: "pause" (standing at a spot), "stroll" (walking to one),
## "sit" (on a seat), "attend" (facing you), "held" (a capture: still at its corner), "lent" (the session engine's).
class Member:
	var id := ""
	var display := ""
	var accent := Color.GRAY
	var body: Node3D
	var walker: Node
	var sitter: Node
	var study: Node3D
	var state := "pause"
	var doing := ""
	var timer := 0.0
	var look_timer := 0.0
	var gaze := 0.0
	var ticket := 0
	var seat: Node3D
	var pose: SkeletonModifier3D
	var book: Node3D
	var greeted := false
	var away := 0.0
	var sight_timer := 0.0
	var seen := false
	var entry := {}

var world: Node3D
var hall: Node3D
var members := {}
var catalogue := {}
var roster: Array = []
## Everyone holds at its corner (development captures of named views).
var still := false
var _figures: GDScript

func setup(owner_world: Node3D, hold_still: bool = false) -> void:
	world = owner_world
	still = hold_still
	if ResourceLoader.exists(FIGURES):
		_figures = load(FIGURES)
	read_catalogue()
	var interiors = world.get("interiors")
	hall = interiors.rooms.get("council_hall") if interiors != null else null
	if hall == null:
		return
	if world.get("sidecar") != null:
		world.sidecar.received.connect(func(message: Dictionary):
			if str(message.get("type", "")) == "council" and message.get("roster") is Array:
				seat(message["roster"]))
	seat(roster)

## The catalogue: who may sit, their names and accents, and who sits by default (offline, the residents).
func read_catalogue() -> void:
	var file := FileAccess.open(CATALOGUE, FileAccess.READ)
	if file == null:
		return
	var data = JSON.parse_string(file.get_as_text())
	if not data is Dictionary:
		return
	for entry in data.get("members", []):
		if not entry is Dictionary:
			continue
		var id := str(entry.get("id", ""))
		catalogue[id] = {"name": str(entry.get("name", id.capitalize())), "accent": Color(str(entry.get("accent", "8a8f96")))}
		if entry.get("default", false):
			roster.append(id)

## Who lives here now: the roster's members come in, anyone no longer seated leaves (never while lent to a session).
func seat(ids: Array) -> void:
	if hall == null:
		return
	var wanted: Array = []
	for id in ids:
		if catalogue.has(str(id)):
			wanted.append(str(id))
	for id in wanted:
		if not members.has(id):
			spawn(id)
	for id in members.keys():
		if id not in wanted and members[id].state != "lent":
			leave(id)

## Where a member's own corner is: the study whose `members` names it, else the reading room.
func study_of(id: String) -> Node3D:
	for node in get_tree().get_nodes_in_group("council_studies"):
		if node is Node3D and hall.is_ancestor_of(node) and id in Array(node.get_meta("members", [])):
			return node
	for node in get_tree().get_nodes_in_group("council_reading"):
		if node is Node3D and hall.is_ancestor_of(node):
			return node
	return null

func spawn(id: String) -> void:
	var study := study_of(id)
	if study == null:
		return
	var m := Member.new()
	m.id = id
	m.display = str(catalogue[id]["name"])
	m.accent = catalogue[id]["accent"]
	m.study = study
	var body := ContractorBody.new()
	body.build({"id": "council." + id, "name": m.display, "style": ""}, m.accent)
	body.name = "Resident_" + id
	add_child(body)
	if _figures != null:
		_figures.dress(body, id, m.accent)
	m.body = body
	var walker := Walker.new()
	walker.name = "Walker_" + id
	walker.mover = body
	walker.body = body
	add_child(walker)
	m.walker = walker
	m.sitter = Sitter.attach(body)
	m.sitter.risen.connect(func(): stood_up(id))
	var spots := stands(study)
	var at: Vector3 = walker.nearest_floor(spots[0][0]) if not spots.is_empty() else study.global_position
	var yaw: float = spots[0][1] if not spots.is_empty() else 0.0
	walker.place(at, yaw)
	m.gaze = yaw
	m.timer = randf_range(4.0, 20.0)
	members[id] = m
	if world.get("interactables") != null and world.get("ui") != null and world.ui.has_method("show_member"):
		m.entry = {"node": body, "label": m.display, "prompt": "Talk to " + m.display, "action": world.ui.show_member.bind(id)}
		world.interactables.append(m.entry)
	if still:
		hold_at_corner(m)

## Held for a capture (tools/shot.gd): at its corner with a book, seated where its seat is (no walk: put there and
## sat at once), or standing at its corner's first spot where it has no seat.
func hold_at_corner(m: Member) -> void:
	if m.state == "lent" or not is_instance_valid(m.body):
		return
	m.ticket += 1
	unpose(m)
	if m.seat != null and is_instance_valid(m.seat) and m.seat.occupant == m.body:
		m.seat.release(m.body)
	m.seat = null
	if m.sitter.phase != "standing":
		m.sitter.rise(0.0)
	m.walker.stop()
	m.walker.set_process(true)
	var spots := stands(m.study)
	var at: Vector3 = m.walker.nearest_floor(spots[0][0]) if not spots.is_empty() else m.body.global_position
	m.walker.place(at, spots[0][1] if not spots.is_empty() else m.gaze)
	var seats := free_seats(m.study, at)
	if seats.is_empty():
		pause(m, 1.0e9)
		return
	m.doing = "read"
	m.seat = seats[0]
	m.walker.place(m.walker.nearest_floor(m.seat.floor_point() + m.seat.forward() * 0.4), atan2(m.seat.forward().x, m.seat.forward().z))
	sit_down(m, true)
	m.sitter.finish()

## Everyone held at its corner from now on (a capture), or let live again.
func hold(value: bool) -> void:
	still = value
	if still:
		for m: Member in members.values():
			hold_at_corner(m)

func leave(id: String) -> void:
	var m: Member = members.get(id)
	if m == null:
		return
	members.erase(id)
	if not m.entry.is_empty() and world.get("interactables") != null:
		world.interactables.erase(m.entry)
	if m.seat != null and is_instance_valid(m.seat) and is_instance_valid(m.body):
		m.seat.release(m.body)
	if is_instance_valid(m.walker):
		m.walker.queue_free()
	if is_instance_valid(m.body):
		m.body.queue_free()

## A place's standing spots: [[position, yaw], ...] from its Stand* children (world frame).
static func stands(place: Node3D) -> Array:
	var out := []
	for child in place.get_children():
		if child is Marker3D and String(child.name).begins_with("Stand"):
			out.append([child.global_position, child.global_rotation.y])
	return out

## A place's free seats (the Seat children of its furniture, the mesh its meta `furniture` names), nearest to `near`
## first.
func free_seats(place: Node3D, near: Vector3) -> Array:
	var out := []
	var furniture: Node = place.get_meta("furniture", place)
	for child in furniture.get_children():
		if child.has_method("is_free") and child.is_free():
			out.append(child)
	out.sort_custom(func(a, b): return a.global_position.distance_to(near) < b.global_position.distance_to(near))
	return out

func place_in(group: String, label: String = "") -> Node3D:
	for node in get_tree().get_nodes_in_group(group):
		if node is Node3D and hall.is_ancestor_of(node) and (label == "" or String(node.name) == label):
			return node
	return null

# ---- the session engine borrows a body ------------------------------------------------------------------------------

## The body, walker and sitter of a resident member for a session (scripts/council.gd), up from its seat and out of
## its routine; {} when nobody by that id lives here.
func claim(id: String) -> Dictionary:
	if not members.has(id) and catalogue.has(id) and hall != null:
		# Seated for this session before the roster's report reached us (the engine hears the report first): it lives
		# here from now on, as anyone seated does.
		spawn(id)
	var m: Member = members.get(id)
	if m == null or not is_instance_valid(m.body):
		return {}
	m.ticket += 1
	unpose(m)
	put_book_away(m)
	if m.seat != null and is_instance_valid(m.seat):
		m.seat.release(m.body)
		m.seat = null
	if m.sitter.phase != "standing":
		m.sitter.rise(0.0)
	m.walker.stop()
	m.walker.set_process(true)
	m.walker.rest_activity = "idle"
	m.state = "lent"
	if not m.entry.is_empty() and world.get("interactables") != null:
		world.interactables.erase(m.entry)
	return {"body": m.body, "walker": m.walker, "sitter": m.sitter}

## The session is over: the member takes up its life again from where it stands.
func release(id: String) -> void:
	var m: Member = members.get(id)
	if m == null or m.state != "lent" or not is_instance_valid(m.body):
		return
	if m.seat != null and is_instance_valid(m.seat):
		m.seat.release(m.body)
	m.seat = null
	if m.sitter.phase != "standing":
		m.sitter.rise(0.0)
	var stood: Transform3D = m.body.global_transform
	m.walker.rest_activity = "idle"
	m.walker.set_process(true)
	m.walker.settle(m.walker.nearest_floor(stood.origin), atan2(stood.basis.z.x, stood.basis.z.z))
	if m.body.get("nameplate") != null and is_instance_valid(m.body.nameplate):
		m.body.nameplate.set_process(true)
	m.body.set_state_word("")
	if not m.entry.is_empty() and world.get("interactables") != null and not world.interactables.has(m.entry):
		world.interactables.append(m.entry)
	pause(m, randf_range(3.0, 8.0))

func is_lent(id: String) -> bool:
	return members.has(id) and members[id].state == "lent"

# ---- every frame -----------------------------------------------------------------------------------------------------

func _process(delta: float) -> void:
	for m: Member in members.values():
		if is_instance_valid(m.body) and m.state != "lent":
			update(m, delta)

func update(m: Member, delta: float) -> void:
	if still:
		return  # held for a capture: seated at its corner (spawn()), or standing where it was put
	var player: Node3D = world.player
	var distance := flat(player.global_position - m.body.global_position).length()
	m.sight_timer -= delta
	if distance < LEAVE_RANGE and m.sight_timer <= 0.0:
		m.sight_timer = 0.25
		m.seen = can_see(m.body)
	var talking := talking_to(m.id)
	var near := (distance < LEAVE_RANGE and m.seen and (distance < GREET_RANGE or m.state == "attend")) or talking
	var notice = m.body.get("notice")
	if notice != null:
		notice.engaged = talking
	match m.state:
		"sit":
			if m.sitter.phase == "seated":
				m.timer -= delta
				if m.timer <= 0.0 or (near and distance < 2.2) or talking:
					unpose(m)
					m.sitter.rise()
			return
		"pause":
			if near:
				attend(m)
				return
			m.walker.rest_activity = "idle"
			m.timer -= delta
			if m.timer <= 0.0:
				stroll(m)
				return
			look_about(m, delta)
		"stroll":
			if near:
				m.walker.stop()
				attend(m)
		"attend":
			m.walker.face(player.global_position)
			m.timer -= delta
			if m.timer <= 0.0 and m.walker.rest_activity == "talk":
				m.walker.rest_activity = "idle"
			if near:
				m.away = 0.0
			else:
				m.away += delta
				if m.away > 1.5:
					m.walker.rest_activity = "idle"
					m.greeted = false
					pause(m, randf_range(3.0, 8.0))

## Stops and turns to you; the first time, a word with its hands (the talk clip: no words).
func attend(m: Member) -> void:
	m.state = "attend"
	m.away = 0.0
	m.walker.stop()
	m.walker.face(world.player.global_position)
	if not m.greeted:
		m.greeted = true
		m.timer = GREET_SECONDS
		m.walker.rest_activity = "talk"

func pause(m: Member, seconds: float) -> void:
	m.state = "pause"
	m.timer = seconds
	m.look_timer = randf_range(5.0, 11.0)
	m.walker.face_yaw(m.gaze)

func look_about(m: Member, delta: float) -> void:
	m.look_timer -= delta
	if m.look_timer > 0.0:
		return
	if is_equal_approx(m.walker.target_yaw, m.gaze) or is_nan(m.walker.target_yaw):
		m.walker.face_yaw(m.gaze + randf_range(0.6, 1.2) * (1.0 if randf() < 0.5 else -1.0))
		m.look_timer = randf_range(2.5, 4.0)
	else:
		m.walker.face_yaw(m.gaze)

## Off to something else: a weighted pick among DOINGS; what can't be done now (no free seat, no spot) falls through
## to standing at its own corner.
func stroll(m: Member) -> void:
	var total := 0.0
	for key in DOINGS:
		total += float(DOINGS[key])
	var roll := randf() * total
	var doing := "corner"
	for key in DOINGS:
		roll -= float(DOINGS[key])
		if roll <= 0.0:
			doing = key
			break
	if doing == "fire" and anyone_at(place_in("council_lounge")) and randf() > JOIN:
		doing = "corner"
	if not begin(m, doing):
		begin(m, "corner")

func anyone_at(place: Node3D) -> bool:
	if place == null:
		return false
	var furniture: Node = place.get_meta("furniture", place)
	for child in furniture.get_children():
		if child.has_method("is_free") and not child.is_free():
			return true
	return false

## Sets off on `doing`: true when there is somewhere to go.
func begin(m: Member, doing: String) -> bool:
	m.doing = doing
	m.ticket += 1
	var ticket := m.ticket
	match doing:
		"corner", "view", "stoa", "reading_room":
			var place: Node3D = m.study
			if doing == "view":
				place = place_in("council_breakouts", "BreakoutA_Alcove")
			elif doing == "stoa":
				place = place_in("council_breakouts", "BreakoutC_Stoa")
			elif doing == "reading_room":
				place = place_in("council_reading")
			var spots := stands(place) if place != null else []
			if spots.is_empty():
				return false
			var spot: Array = spots[0] if doing == "corner" else spots[randi() % spots.size()]
			var at: Vector3 = m.walker.nearest_floor(spot[0])
			if flat(at - spot[0]).length() > 0.6:
				return false
			m.state = "stroll"
			m.walker.go_to(at, func(reached: bool):
				if ticket != m.ticket or m.state != "stroll":
					return
				m.gaze = float(spot[1]) if reached else m.body.global_rotation.y
				pause(m, randf_range(PAUSE.x, PAUSE.y)), false, false, float(spot[1]))
			return true
		"read", "write", "fire":
			var place: Node3D = m.study if doing != "fire" else place_in("council_lounge")
			if place == null:
				return false
			var seats := free_seats(place, m.body.global_position)
			if doing == "write":
				# Writing wants a desk: a chair facing one (an upright seat); a kline or a bench won't do.
				seats = seats.filter(func(s): return str(s.get("kind")) == "upright")
			if seats.is_empty():
				return false
			var chosen: Node3D = seats[0] if doing == "write" else seats[randi() % seats.size()]
			var seating = world.get("seating")
			var spot: Vector3 = seating.stand_spots(chosen, chosen.forward())[0] if seating != null else chosen.floor_point()
			var at: Vector3 = m.walker.nearest_floor(spot)
			if flat(at - spot).length() > 0.6:
				return false
			m.seat = chosen
			m.state = "stroll"
			m.walker.go_to(at, func(reached: bool):
				if ticket != m.ticket or m.state != "stroll" or m.seat != chosen:
					return
				sit_down(m, reached), false, false, atan2(chosen.forward().x, chosen.forward().z))
			return true
	return false

func sit_down(m: Member, reached: bool) -> void:
	var seat := m.seat
	if not reached or seat == null or not is_instance_valid(seat) or not seat.claim(m.body):
		m.seat = null
		pause(m, randf_range(PAUSE.x, PAUSE.y))
		return
	m.walker.stop()
	m.walker.set_process(false)
	m.walker.rest_activity = "sit"
	m.state = "sit"
	m.timer = randf_range(SIT.x, SIT.y)
	m.sitter.sit(seat)
	if m.doing == "read":
		take_book(m)
	elif m.doing == "write":
		write_at(m, seat)

func stood_up(id: String) -> void:
	var m: Member = members.get(id)
	if m == null or not is_instance_valid(m.body) or m.state == "lent":
		return  # lent: the session engine's own rising (scripts/council.gd stood_up)
	unpose(m)
	put_book_away(m)
	var stood: Transform3D = m.body.global_transform
	if m.seat != null and is_instance_valid(m.seat):
		m.seat.release(m.body)
	m.seat = null
	m.walker.rest_activity = "idle"
	m.walker.set_process(true)
	m.walker.settle(stood.origin, atan2(stood.basis.z.x, stood.basis.z.z))
	if m.state == "sit":
		m.gaze = m.body.global_rotation.y
		pause(m, randf_range(2.0, 5.0))

## A book in the left hand while it reads (scripts/characters/carried.gd's, shared mesh).
func take_book(m: Member) -> void:
	if m.body.get("skeleton") == null or not m.body.has_method("attach"):
		return
	if m.book == null or not is_instance_valid(m.book):
		var socket: Node3D = m.body.attach("DEF-hand.L")
		var item := MeshInstance3D.new()
		item.mesh = Carried.book()
		item.transform = Transform3D(Basis(Vector3.RIGHT, PI / 2), Vector3(0.0, 0.08, 0.03))
		socket.add_child(item)
		m.book = item
	m.book.visible = true

func put_book_away(m: Member) -> void:
	if m.book != null and is_instance_valid(m.book):
		m.book.visible = false

## The hands writing at the desk before the chair: a pen over a sheet half a metre ahead of the seat at desk height.
func write_at(m: Member, seat: Node3D) -> void:
	if m.body.get("skeleton") == null:
		return
	if m.pose == null or not is_instance_valid(m.pose):
		m.pose = WorkPose.on(m.body)
		if m.pose == null:
			return
	var desk: Vector3 = seat.floor_point() + seat.forward() * 0.5 + Vector3(0.0, 0.75, 0.0)
	m.pose.desk = desk
	m.pose.looks = []
	m.pose.aim = Vector3.INF
	m.pose.lean_in = 0.0
	m.pose.tool = "auto"
	m.pose.mode = "write"

func unpose(m: Member) -> void:
	if m.pose != null and is_instance_valid(m.pose):
		m.pose.mode = ""

# ---- helpers ---------------------------------------------------------------------------------------------------------

## Where the owner stands, for push-to-talk (scripts/voice/voice.gd "place"): "council_hall" inside the hall while no
## member's one-on-one page is open, else "". The server then gives words said to nobody there to Genesis while no
## session sits, so "can the council deliberate on …" reaches the convening path (council.Council.hears_in, DECISIONS 196).
func owner_place() -> String:
	var player = world.get("player") if world != null else null
	if hall == null or not is_instance_valid(hall) or player == null:
		return ""
	var ui = world.get("ui")
	var page = ui.get("member_page") if ui != null else null
	if player.panel_open and page != null and str(page.get("open_id")) != "":
		return ""
	var at: Vector3 = hall.to_local(player.global_position)
	for room: Array in Layout.COUNCIL_SITE["rooms"]:
		if (room[0] as Rect2).has_point(Vector2(at.x, at.z)) and absf(at.y - float(room[1])) < 3.0:
			return "council_hall"
	return ""

## Whose page is open: the member page's id, so the one you talk with keeps facing you.
func talking_to(id: String) -> bool:
	var ui = world.get("ui")
	if ui == null or world.player == null or not world.player.panel_open:
		return false
	var page = ui.get("member_page")
	return page != null and str(page.get("open_id")) == id

func can_see(body: Node3D) -> bool:
	var space := body.get_world_3d().direct_space_state
	var eyes := body.global_position + Vector3(0, 1.5, 0)
	var target: Vector3 = world.player.camera.global_position
	var query := PhysicsRayQueryParameters3D.create(eyes, target)
	query.exclude = [world.player.get_rid()]
	return space.intersect_ray(query).is_empty()

static func flat(v: Vector3) -> Vector3:
	return Vector3(v.x, 0.0, v.z)
