extends Node
## Runtime: furnishes the Nordic world's homes (scripts/nordic/interiors/README.md). For each building the world has
## placed (Environment/Buildings/<Name>, its shell under it as `Model`), it instances that building's interior scene
## (scenes/nordic/interiors/<building>.tscn) as a child of the building at its origin, beside the shell, and binds the
## live ones to the Agora server connection the world already has: Builder's hall to the run events, the mail room to
## the mail desk. The lodge's live window watches the Mason's studio and renders only while the player is near.
## Interiors are runtime nodes (they carry scripts), so they are never baked into the saved world.
##
##   var interiors := NordicInteriors.new()
##   interiors.name = "Interiors"
##   world.add_child(interiors)
##   interiors.setup(world)    # world: has `sidecar` (scripts/sidecar_client.gd) and `player`, and $Environment/Buildings
const NordicLight = preload("res://scripts/nordic/light.gd")
const Kit = preload("res://scripts/nordic/interiors/interior_kit.gd")
const WorkBoard = preload("res://scripts/nordic/interiors/work_board.gd")
const ExposureZone = preload("res://scripts/nordic/interiors/exposure_zone.gd")
const AgentScreen = preload("res://scripts/browser/agent_screen.gd")
const LabScreen = preload("res://scripts/browser/lab_screen.gd")
const LabRoom = preload("res://scripts/nordic/interiors/lab.gd")
const BuildersHall = preload("res://scripts/nordic/interiors/builders_hall.gd")
const PostRoutine = preload("res://scripts/nordic/interiors/post_routine.gd")
const LabRoutine = preload("res://scripts/nordic/interiors/lab_routine.gd")
const HallRoutine = preload("res://scripts/nordic/interiors/hall_routine.gd")
const CliffRoutine = preload("res://scripts/nordic/interiors/cliff_routine.gd")
const ChartScreen = preload("res://scripts/browser/chart_screen.gd")
const JobCard = preload("res://scripts/nordic/interiors/job_card.gd")
const PinBoard = preload("res://scripts/nordic/interiors/pin_board.gd")
const DoorSigns = preload("res://scripts/nordic/door_signs.gd")
const WorkSigns = preload("res://scripts/nordic/work_signs.gd")
## Where each home's job card is (DECISIONS 167), in its room's frame (the card's face, +Z, toward whoever reads it):
## propped on the long table in the Mason's bar by the press, pinned to the Mailman's pigeonholes, laid on the corner of
## Genesis' map table. The Lab's goes on its pin board (under the task card).
const JOB_CARDS := {
	"builders_hall": Transform3D(Basis(Vector3.UP, PI) * Basis(Vector3.RIGHT, -0.28), Vector3(11.4, 1.07, -0.3)),
	"correspondent_post": Transform3D(Basis(Vector3.UP, PI), Vector3(2.35, 1.45, 3.3)),
	"genesis_cliff_house": Transform3D(Basis(Vector3.UP, PI) * Basis(Vector3.RIGHT, -PI / 2), Vector3(3.5, 0.932, 1.5)),
}
const SCENES := {
	"lodge": "res://scenes/nordic/interiors/lodge.tscn",
	"builders_hall": "res://scenes/nordic/interiors/builders_hall.tscn",
	"correspondent_post": "res://scenes/nordic/interiors/correspondent_post.tscn",
	"genesis_cliff_house": "res://scenes/nordic/interiors/genesis_cliff_house.tscn",
	"lab": "res://scenes/nordic/interiors/lab.tscn",
	"council_hall": "res://scenes/nordic/interiors/council_hall.tscn",
}

## building -> its interior node, for those the world has.
var rooms := {}
## The work board hung inside the hall's glass (scripts/nordic/interiors/work_board.gd).
var work_board: Node3D
## The agent screen by the studio's plinth (scripts/browser/agent_screen.gd): the selected run's change and preview.
var agent_screen: Node3D
## The Project Lab's wall screens (scripts/browser/lab_screen.gd), by page: the dashboards from the project's files.
var lab_screens := {}
## The Mailman's life in the post: idling in it, and filing what the mail desk reports it sorted (post_routine.gd).
var post_routine: Node
## The agents seen at their work, only while their records say it is under way (work_routine.gd): Builder in its hall,
## Genesis at its map table, the Analyst at its desk and board.
var hall_routine: Node
var cliff_routine: Node
## The Analyst at its desk and its board (lab_routine.gd).
var lab_routine: Node
## The chart screens (chart_screen.gd, DECISIONS 204), by agent: "lab" (the Lab's board).
var chart_screens := {}
## Each home's job card (job_card.gd), by building, and the signs of work outside (door_signs.gd).
var job_cards := {}
var door_signs: Node3D

func setup(world: Node3D) -> void:
	var buildings := world.get_node_or_null("Environment/Buildings")
	if buildings == null:
		push_warning("No Environment/Buildings: the Nordic interiors have nowhere to go.")
		return
	for building: String in room_sources():
		var holder := buildings.get_node_or_null(building.to_pascal_case()) as Node3D
		if holder == null:
			continue
		var room := furnish(holder, building)
		if room.has_method("bind") and world.get("sidecar") != null:
			room.bind(world.sidecar)
		if room.has_method("watch_world"):
			room.watch_world(world)
	var lodge = rooms.get("lodge")
	if lodge != null:
		lodge.viewer = world.get("player")
		if rooms.has("builders_hall"):
			lodge.watch(rooms["builders_hall"])
		# The home office's light switch, offered while you are in the office.
		var wing = lodge.get("wing")
		if wing != null and world.get("interactables") != null:
			wing.setup(world)
	var post = rooms.get("correspondent_post")
	if post != null and world.get("residents") != null and world.get("sidecar") != null:
		post_routine = PostRoutine.new()
		post_routine.name = "PostRoutine"
		post.add_child(post_routine)
		post_routine.setup(world, post)
	var cliff = rooms.get("genesis_cliff_house")
	if cliff != null and world.get("residents") != null and world.get("sidecar") != null:
		cliff_routine = CliffRoutine.new()
		cliff_routine.name = "CliffRoutine"
		cliff.add_child(cliff_routine)
		cliff_routine.setup(world, cliff)
	var hall = rooms.get("builders_hall")
	if hall != null and world.get("residents") != null and world.get("sidecar") != null:
		hall_routine = HallRoutine.new()
		hall_routine.name = "HallRoutine"
		hall.add_child(hall_routine)
		hall_routine.setup(world, hall)
	if hall != null:
		# What the hall is working on, readable from where you arrive (usability finding 7).
		work_board = WorkBoard.new()
		work_board.name = "WorkBoard"
		hall.add_child(work_board)
		work_board.bind(world)
		# The selected run's change and preview, as the Agora server's page from its records, in the agents' own browser
		# profile (DECISIONS 123). A world browser screen like the home's, standing by the plinth.
		agent_screen = AgentScreen.new()
		agent_screen.name = "AgentScreen"
		agent_screen.screen_id = "builders_hall"
		agent_screen.panel_size = Vector2(1.66, 0.934)
		agent_screen.resolution = Vector2i(3840, 2160)
		agent_screen.page_scale = 3.0
		agent_screen.transform = Transform3D(Basis(Vector3.UP, BuildersHall.AGENT_SCREEN_YAW), BuildersHall.AGENT_SCREEN_AT)
		agent_screen.floor_below = BuildersHall.AGENT_SCREEN_AT.y
		hall.add_child(agent_screen)
		if world.get("interactables") != null:
			agent_screen.setup(world)
		agent_screen.bind(world)
	var lab = rooms.get("lab")
	if lab != null:
		furnish_lab(world, lab)
	if world.get("sidecar") != null:
		# Its newest chart (DECISIONS 204), pinned on the Lab's board (inside only).
		if lab != null:
			var lab_chart := chart_screen(world, lab, "lab", PinBoard.CHART_SIZE, Transform3D(Basis(Vector3.UP, PI), LabRoom.CHART_AT))
			lab_chart.private_room = lab
			lab_chart.private_box = LabRoom.ROOM
			lab_chart.inside = lab_chart._measure_inside()
			lab_chart.follow()
			chart_screens["lab"] = lab_chart
		if world.get("residents") != null and world.get("sidecar") != null:
			lab_routine = LabRoutine.new()
			lab_routine.name = "LabRoutine"
			lab.add_child(lab_routine)
			lab_routine.setup(world, lab)
	if world.get("sidecar") != null:
		job_signs(world, buildings)
	# The rooms' lights in the world's light (scripts/nordic/light.gd `rooms`), which was set before they were built.
	var light = world.get("light")
	NordicLight.light_rooms(buildings, light if light is String else NordicLight.DEFAULT_LIGHT)
	# The picture's exposure raised inside a room by day, and the daylight through the glass drawn only for rooms in view.
	var zone := ExposureZone.new()
	zone.name = "ExposureZone"
	add_child(zone)
	zone.watch(buildings)

## Each agent's job card in its home and the signs of its work outside (DECISIONS 167), from the records.
func job_signs(world: Node3D, buildings: Node3D) -> void:
	for agent_id: String in WorkSigns.HOMES:
		var building: String = WorkSigns.HOMES[agent_id]
		var room = rooms.get(building)
		if room == null:
			continue
		var card := JobCard.new()
		card.name = "JobCard"
		card.agent_id = agent_id
		if building == "lab" and room.get("board") != null:
			var board: Node3D = room.board
			card.position = Vector3(PinBoard.SIZE.x * 0.5 - PinBoard.TASK_STRIP * 0.5, 0.12, 0.065)
			card.rotation.z = deg_to_rad(2.5)
			board.add_child(card)
		elif JOB_CARDS.has(building):
			card.transform = JOB_CARDS[building]
			room.add_child(card)
		else:
			card.free()
			continue
		card.bind(world.sidecar)
		job_cards[building] = card
	door_signs = DoorSigns.new()
	add_child(door_signs)
	door_signs.setup(world, buildings)

## The Project Lab (DECISIONS 148): its three dashboard screens on the -X wall, in the agents' own browser profile, and
## E at the board: the card in view opens with its sources on the Lab lead's Lab tab.
func furnish_lab(world: Node3D, lab: Node3D) -> void:
	for page: String in LabRoom.SCREENS:
		var screen := LabScreen.new()
		screen.name = "LabScreen_" + page
		screen.page = page
		screen.screen_id = "lab_" + page
		screen.panel_size = LabRoom.SCREEN_SIZE
		screen.resolution = Vector2i(2560, 1440)
		screen.page_scale = 2.0
		screen.transform = Transform3D(Basis(Vector3.UP, PI / 2), LabRoom.SCREENS[page])
		screen.floor_below = LabRoom.SCREENS[page].y
		lab.add_child(screen)
		if world.get("interactables") != null:
			screen.setup(world)
		screen.bind(world)
		lab_screens[page] = screen
	if world.get("interactables") != null and world.get("ui") != null:
		world.interactables.append({"node": lab.board_spot, "label": "the board", "prompt": "See this card's sources",
			"action": func(): world.ui.show_lab(board_card_in_view(world, lab))})

## A chart screen in `room` showing `agent`'s newest chart: a page 1280 CSS pixels wide, 4K-sharp on a large glass.
func chart_screen(world: Node3D, room: Node3D, agent: String, size: Vector2, at: Transform3D) -> Node3D:
	var screen := ChartScreen.new()
	screen.name = "ChartScreen"
	screen.contractor_id = agent
	screen.screen_id = "charts_" + agent
	screen.label = "the Analyst's chart"
	screen.panel_size = size
	screen.resolution = Vector2i(3840, roundi(3840.0 * size.y / size.x))
	screen.page_scale = 3.0
	screen.transform = at
	screen.floor_below = at.origin.y
	room.add_child(screen)
	if world.get("interactables") != null:
		screen.setup(world)
	screen.bind(world)
	return screen

## The board's card the camera looks at (the centre of the view meets the cork), or "" for none.
static func board_card_in_view(world: Node3D, lab: Node3D) -> String:
	var camera := world.get_viewport().get_camera_3d() if world.is_inside_tree() else null
	if camera == null or lab.board == null:
		return ""
	var board: Node3D = lab.board
	var origin := camera.global_position
	var along := -camera.global_transform.basis.z
	var plane := Plane(board.global_transform.basis.z.normalized(), board.global_position)
	var hit = plane.intersects_ray(origin, along)
	if hit == null:
		return ""
	var local: Vector3 = board.global_transform.affine_inverse() * (hit as Vector3)
	return board.card_at(Vector2(local.x, local.y), 0.35)

## Instances `building`'s interior under its holder, at the holder's origin.
## A building without a scene here (the Mason's new ones, DECISIONS 187) is furnished by its own script, by name: a
## Node3D script at scripts/nordic/interiors/<building>.gd, built like the others (README.md: its _ready() finds its
## shell and builds its furniture). A script, not a scene: a task never writes scenes (a scene can carry code the
## checks don't read).
const ROOM_SCRIPT := "res://scripts/nordic/interiors/%s.gd"

## A council chamber's staging (DECISIONS 187, for the council of DECISIONS 189, scripts/council.gd): a model that
## carries `Marker_CouncilSeat_<n>` (tools/blender/mason_parts.py council(): each facing the speaker, its stool just
## behind it) gets a seat on each stool (scripts/seating/seat.gd, a bench's, in the group `council_seats`, where the
## council sits its members), `Marker_CouncilSpeaker` a spot in the group `council_speaker`, and
## `Marker_CouncilSeat_Owner` a seat you can sit on (the room's "seats" metadata, which scripts/seating/seating.gd makes
## into a seat when the world loads). Returns how many council seats it made.
const SeatScript = preload("res://scripts/seating/seat.gd")
const COUNCIL_STOOL_TOP := 0.45
const COUNCIL_STOOL_BEHIND := 0.4

static func council_staging(room: Node3D) -> int:
	var shell := Kit.shell(room)
	if shell == null:
		return 0
	var made := 0
	for marker: Node3D in shell.find_children("Marker_Council*", "Node3D", true, false):
		var at := Kit.relative(marker, room)
		var label := String(marker.name)
		if label.begins_with("Marker_CouncilSpeaker"):
			var spot := Marker3D.new()
			spot.name = "CouncilSpeaker"
			spot.transform = at
			spot.add_to_group("council_speaker")
			room.add_child(spot)
		elif label.begins_with("Marker_CouncilSeat_Owner"):
			# The window bench's spec: a backless seat about the stool's height, sat on facing the speaker.
			var seats: Array = room.get_meta("seats", [])
			seats.append(["window_bench", at.translated_local(Vector3(0.0, 0.0, COUNCIL_STOOL_BEHIND))])
			room.set_meta("seats", seats)
		elif label.trim_prefix("Marker_CouncilSeat_").is_valid_int():
			var seat: Node3D = SeatScript.new()
			seat.name = "CouncilSeat_" + label.trim_prefix("Marker_CouncilSeat_")
			seat.kind = "bench"
			seat.furniture = "council stool"
			seat.seat_height = COUNCIL_STOOL_TOP
			seat.backed = false
			seat.transform = at.translated_local(Vector3(0.0, COUNCIL_STOOL_TOP, COUNCIL_STOOL_BEHIND))
			seat.add_to_group("council_seats")
			room.add_child(seat)
			made += 1
	return made

## A building with neither: its shell dressed and lit, nothing more (plain_room.gd).
const PLAIN_ROOM := "res://scripts/nordic/interiors/plain_room.gd"

## The rooms the world furnishes: each building with a scene here, then each other building in the layout, by its
## room script of its own or else the plain room.
static func room_sources() -> Dictionary:
	var Layout: GDScript = load("res://scripts/nordic/layout.gd")
	var sources := SCENES.duplicate()
	for building: String in Layout.BUILDINGS:
		if not sources.has(building):
			sources[building] = ROOM_SCRIPT % building if ResourceLoader.exists(ROOM_SCRIPT % building) else PLAIN_ROOM
	return sources

func furnish(holder: Node3D, building: String) -> Node3D:
	var source: String = room_sources()[building]
	var room: Node3D
	if source.ends_with(".gd"):
		room = (load(source) as GDScript).new() as Node3D
	else:
		room = (load(source) as PackedScene).instantiate()
	room.name = "Interior"
	holder.add_child(room)
	council_staging(room)
	# Its light falling out through the glass onto the deck before it.
	Kit.window_spill(room, Kit.shell(room))
	# The overcast's daylight in through its glazing (an area light per glass plane; none at dusk).
	Kit.window_lights(room, Kit.shell(room))
	rooms[building] = room
	return room
