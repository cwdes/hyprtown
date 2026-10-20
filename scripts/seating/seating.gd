extends Node
## Sitting down (DECISIONS 102): walk up to a chair, a sofa, a bench or a stool, face it, and E sits you on it; E, Esc or
## a walking key gets you up. The seats are markers (scripts/seating/seat.gd) the world makes when it loads from the
## furniture's own data (scripts/seating/seat_spots.gd: every node with "seats" metadata, which the interiors and the
## outdoor props leave), so every lounge chair, sofa cushion, bench, deck chair and stool in the Nordic world can be sat
## on without one being placed by hand.
##
## Sitting down is short and continuous, never a cut: you step to the seat and turn (APPROACH), then your own body sits
## (the mannequin's Sitting_Enter on the Nordic figure, scripts/seating/sitter.gd) while the eye goes down with its
## head; E again, or Reduce Motion, skips it. Seated, the eye is your body's (looking down you see your knees and your
## hands at rest), and you look round within a natural turn of the seat's facing. F5 shows you seated from a little way
## off and back. A seat someone is on is occupied, and nobody is offered it.
##
## A seat can face a screen (`Seat.screen`): a node in the "screens" group (register_screen()) that a seat looks at
## from within SCREEN_REACH. E seated is always "Get up" (E sits, DECISIONS 128); while you sit facing a screen that
## answers seated_prompt(seat) with words, the screen key (C) uses it (scripts/browser/screen_use.gd), and Esc or a
## walking key still gets you up; `seated` and `stood` say when you sit down and get up. The lodge's live window is
## one (it offers nothing to use yet).
const Seat = preload("res://scripts/seating/seat.gd")
const SeatSpots = preload("res://scripts/seating/seat_spots.gd")
const Sitter = preload("res://scripts/seating/sitter.gd")
const ContractorBody = preload("res://scripts/contractor.gd")
const Motion = preload("res://scripts/ui/motion.gd")
const Tokens = preload("res://scripts/ui/tokens.gd")

## You sat down on `seat` (seated, after the motion) and got up from it.
signal seated(seat: Node3D)
signal stood(seat: Node3D)

## A free seat is offered within this level distance of you (m), within AIM of the way you face, its floor no more
## than CLIMB above or below yours, with nothing between you and it.
const REACH := 1.7
const AIM := 0.9
const CLIMB := 0.8
## Stepping to the seat: this fast (m/s), between these times (s).
const APPROACH_SPEED := 2.4
const APPROACH_MIN := 0.15
const APPROACH_MAX := 0.6
## Seated, the view turns this far either way from the seat's facing (a stool's further).
const LOOK_RANGE := 1.9
const STOOL_LOOK := 2.6
## A seat faces a screen within this distance and angle (the screen's middle off the seat's facing), the screen's face
## turned towards it.
const SCREENS := "screens"
const SCREEN_REACH := 9.0
const SCREEN_AIM := 0.4
## The view of yourself seated (F5): this far from your chest, starting in front of you and to one side.
const THIRD_DISTANCE := 2.2
const THIRD_TURN := 0.6
const THIRD_PITCH := 0.25
## The eye over the feet standing (the player's own, scripts/player.gd EYE).
const STANDING_EYE := 1.7
## Your body's colour (its seam and its knitted yoke): your own, a deepened glacier blue, so it is told from the agents
## and matches your avatar in the interface (DECISIONS 264).
const BODY_SEAM := Tokens.YOU

var world: Node3D
var player: CharacterBody3D
var seats: Array[Node3D] = []
## "standing", "approaching" (stepping to the seat), "sitting" (going down), "seated" or "rising".
var phase := "standing"
## The seat you are on (or stepping to, or getting up from).
var seat: Node3D
## Your own body, seated (made the first time you sit; hidden while you stand).
var body: Node3D
var sitter: Node
## "first" (your eyes) or "third" (F5: yourself seated, from a little way off).
var view := "first"
var third_camera: Camera3D
var _orbit := Vector2(0.0, THIRD_PITCH)
var _facing := Vector3.FORWARD
var _clock := 0.0
var _length := 0.0
var _from := Vector3.ZERO
var _to := Vector3.ZERO
var _yaw_from := 0.0
var _yaw_to := 0.0
## The eye where sitting down started, less where the body's eyes were then (blended out as it goes); getting up,
## the steady eye less the body's.
var _eye_gap := Vector3.ZERO
## The first-person eye while seated: a steady anchor at the body's head (Sitter.eye_anchor()), taken once the body
## is seated and never moved while you sit. The body breathes, slumps and turns its head after the look (seen in the
## F5 view); the camera does not go with it, only your own look turns it (no wobble while you sit and
## watch TV). ZERO while standing.
var eye_anchor := Vector3.ZERO
## Where you stand once up (a clear spot by the seat), and where you stood before you sat.
var _stand_at := Vector3.ZERO
var _came_from := Vector3.INF
## Frames left before an instant sit (sit_now(), Reduce Motion) takes the eye's anchor again: it was taken as the body
## sat, before its seated pose had been drawn, at the standing head's height.
var _settle := 0

func setup(owner_world: Node3D) -> void:
	world = owner_world
	player = world.get("player")
	set_process(false)
	var environment := world.get_node_or_null("Environment")
	if environment:
		find_seats(environment)
	if player:
		player.get_up_requested.connect(func(): stand())
	var lodge = world.get("interiors").rooms.get("lodge") if world.get("interiors") != null else null
	if lodge != null and lodge.get("screen") != null:
		# The lodge's live window: a screen the sofa and chairs in its corner face.
		register_screen(lodge.screen)

## Makes the markers for every node under `root` that carries "seats" metadata. Returns how many.
func find_seats(root: Node) -> int:
	var count := 0
	var holders := [root] if root.has_meta("seats") else []
	holders.append_array(root.find_children("*", "Node3D", true, false).filter(func(node: Node): return node.has_meta("seats")))
	for holder: Node3D in holders:
		for made in SeatSpots.furnish(holder):
			seats.append(made)
			count += 1
	link_screens()
	return count

## Makes `screen` (a Node3D facing its -Z or +Z, at its middle) one that seats can face: the seats that look at it get
## it as their `screen`. A screen may answer seated_prompt(seat) -> String and use(seated) to be used seated (the
## screen key, scripts/browser/screen_use.gd).
func register_screen(screen: Node3D) -> void:
	if not screen.is_in_group(SCREENS):
		screen.add_to_group(SCREENS)
	link_screens()

## Gives each seat the screen it faces, if any.
func link_screens() -> void:
	if not is_inside_tree():
		return
	var screens := get_tree().get_nodes_in_group(SCREENS)
	for each: Node3D in seats:
		if not is_instance_valid(each):
			continue
		each.screen = null
		var best := SCREEN_REACH
		for candidate: Node3D in screens:
			var to := centre_of(candidate) - each.global_position
			to.y = 0.0
			var distance := to.length()
			if distance >= best or distance < 0.5:
				continue
			# The seat looks at the screen, and the screen's face is towards the seat (not edge on).
			var square := absf(face_of(candidate).dot(to / distance))
			if each.forward().angle_to(to / distance) < SCREEN_AIM and square > 0.6:
				best = distance
				each.screen = candidate

## A screen's middle: its mesh's, where it has one (a shell's screen keeps its node at the building's origin).
static func centre_of(screen: Node3D) -> Vector3:
	var shape := screen as MeshInstance3D
	if shape != null and shape.mesh != null:
		return screen.global_transform * shape.mesh.get_aabb().get_center()
	return screen.global_position

## Which way a screen faces (either way along it): its mesh's thinnest axis (a quad or a thin panel, however its
## node is turned), else its node's Z.
static func face_of(screen: Node3D) -> Vector3:
	var shape := screen as MeshInstance3D
	if shape != null and shape.mesh != null:
		var size := shape.mesh.get_aabb().size
		var axis := Vector3.AXIS_X if size.x <= size.y and size.x <= size.z else (Vector3.AXIS_Y if size.y <= size.z else Vector3.AXIS_Z)
		var normal := screen.global_basis[axis]
		normal.y = 0.0
		if normal.length() > 0.001:
			return normal.normalized()
	var ahead := screen.global_basis.z
	ahead.y = 0.0
	return ahead.normalized() if ahead.length() > 0.001 else Vector3.FORWARD

## The seats that face `screen`.
func seats_facing(screen: Node3D) -> Array[Node3D]:
	var facing: Array[Node3D] = []
	for each in seats:
		if is_instance_valid(each) and each.screen == screen:
			facing.append(each)
	return facing

# ---- what E does ------------------------------------------------------------------------------------------------------

## While you sit (or are sitting down or getting up), what E does: get up (the screen the seat faces is the screen
## key's, scripts/browser/screen_use.gd). Empty while you stand.
func held_interaction() -> Dictionary:
	match phase:
		"standing":
			return {}
		"rising":
			return {"prompt": "Get up", "action": skip}
		"approaching", "sitting":
			# E again skips the motion; Esc or a walking key gets up.
			return {"prompt": "Sit", "action": skip}
	return {"prompt": "Get up", "action": stand}

## A free seat of one of `kinds` within `radius` of `centre` (level distance, its floor within 2 m of the centre's),
## none within `clear` of `avoid` (the player), the nearest first; null if there is none. For anyone who would sit.
func free_seat_near(centre: Vector3, radius: float, kinds: Array, avoid := Vector3.INF, clear := 0.0) -> Node3D:
	var best: Node3D = null
	var best_distance := radius
	for each in seats:
		if not is_instance_valid(each) or not each.is_free() or not (each.kind in kinds or each.furniture in kinds):
			continue
		var at: Vector3 = each.global_position
		var distance := Vector2(at.x - centre.x, at.z - centre.z).length()
		if distance > best_distance or absf(each.floor_point().y - centre.y) > 2.0:
			continue
		if avoid.is_finite() and Vector2(at.x - avoid.x, at.z - avoid.z).length() < clear:
			continue
		best_distance = distance
		best = each
	return best

## The free seat you are near and facing, as {prompt, action, distance}, or {} when there is none.
func offer() -> Dictionary:
	var spot := candidate()
	if spot == null:
		return {}
	var flat := spot.global_position - player.global_position
	flat.y = 0.0
	return {"prompt": spot.prompt(), "action": sit.bind(spot), "distance": flat.length()}

## The free seat you are near and facing, the nearest to where you look; null when there is none (or you are seated,
## or a panel is open).
func candidate() -> Node3D:
	if phase != "standing" or player == null or player.panel_open or not player.is_inside_tree():
		return null
	var feet := player.global_position
	var look := -player.global_basis.z
	look.y = 0.0
	look = look.normalized()
	var best: Node3D = null
	var best_score := INF
	for each in seats:
		if not is_instance_valid(each) or not each.is_free() or not each.is_visible_in_tree():
			continue
		var flat: Vector3 = each.global_position - feet
		flat.y = 0.0
		var distance := flat.length()
		if distance > REACH or absf(each.floor_point().y - feet.y) > CLIMB:
			continue
		var angle := 0.0 if distance < 0.3 else look.angle_to(flat / distance)
		if angle > AIM:
			continue
		# A chair or a sofa is sat on from its front or side, never climbed into from behind.
		if each.backed and not each.any_facing and distance > 0.3 and each.forward().dot(-flat / distance) < -0.2:
			continue
		var score := distance + angle * 0.6
		if score < best_score and in_sight(each):
			best_score = score
			best = each
	return best

## Nothing solid between your chest and the air over the seat (a glass wall, a table you would climb over).
func in_sight(each: Node3D) -> bool:
	var from := player.global_position + Vector3(0.0, 1.2, 0.0)
	var to: Vector3 = each.global_position + Vector3(0.0, 0.45, 0.0)
	var query := PhysicsRayQueryParameters3D.create(from, to)
	query.exclude = [player.get_rid()]
	var hit := player.get_world_3d().direct_space_state.intersect_ray(query)
	return hit.is_empty() or (hit["position"] as Vector3).distance_to(to) < 0.45

# ---- sitting down and getting up --------------------------------------------------------------------------------------

## The n-th seat of a piece of furniture (by its name: "sofa_dark", "bench"), in the order they were found; null if
## there are not that many.
func find(furniture: String, index := 0) -> Node3D:
	var found := seats.filter(func(each: Node3D): return is_instance_valid(each) and each.furniture == furniture)
	return found[index] if index >= 0 and index < found.size() else null

## Seats you on `target` at once, from wherever you are (screenshots, tests): no stepping, no motion.
func sit_now(target: Node3D) -> void:
	stand(true)
	player.teleport_to(target.floor_point() + target.forward() * 0.6, target.global_position + target.forward() * 3.0)
	sit(target)
	skip()

## Sits you on `target`: you step to it and turn, then sit (or all at once with Reduce Motion).
func sit(target: Node3D) -> void:
	if phase != "standing" or target == null or not is_instance_valid(target):
		return
	if not target.claim(player):
		if world.get("ui") != null:
			world.ui.toast("Someone is sitting there.")
		return
	if not ensure_body():
		target.release(player)
		return
	seat = target
	var look := -player.global_basis.z
	look.y = 0.0
	_facing = look.normalized() if seat.any_facing and look.length() > 0.01 else seat.forward()
	# Where the body stands before it sits: in front of the seat, as the clip has it.
	sitter.seat = seat
	sitter.facing = _facing
	body.visible = false
	sitter.place()
	_to = body.global_position
	_from = player.global_position
	_came_from = _from
	_yaw_from = player.rotation.y
	_yaw_to = atan2(-_facing.x, -_facing.z)
	player.held = true
	player.set_physics_process(false)
	player.velocity = Vector3.ZERO
	_collide(false)
	phase = "approaching"
	_clock = 0.0
	_length = clampf(Vector2(_to.x - _from.x, _to.z - _from.z).length() / APPROACH_SPEED, APPROACH_MIN, APPROACH_MAX)
	set_process(true)
	if Motion.reduced():
		_down(true)

## Gets you up: from the seat (the body stands, the eye rises with its head), or straight away while you were only
## stepping to it. `instant` skips the motion (travelling, a reload).
func stand(instant := false) -> void:
	match phase:
		"standing":
			return
		"approaching":
			_up_done()
			return
		"sitting":
			sitter.finish()
	if phase == "rising":
		if instant:
			skip()
		return
	phase = "rising"
	_stand_at = clear_spot()
	_clock = 0.0
	_length = 0.0 if instant or Motion.reduced() else Sitter.EXIT_SECONDS
	# From the steady eye to the body's head as it is now (a breath, a turn off), blended out as the body rises.
	_eye_gap = (eye_anchor if eye_anchor != Vector3.ZERO else sitter.eye_anchor()) - sitter.eye_anchor()
	sitter.rise(_length)
	set_process(true)
	if sitter.phase == "standing":
		_up_done()

## Skips the rest of sitting down or getting up.
func skip() -> void:
	match phase:
		"approaching":
			_down(true)
		"sitting":
			sitter.finish()
			_seated()
		"rising":
			sitter.finish()
			_up_done()

## Steps from the approach into sitting down.
func _down(instant := false) -> void:
	player.global_position = _to
	player.rotation.y = _yaw_to
	player.look_centre = _yaw_to
	player.look_range = STOOL_LOOK if seat.kind == "stool" else LOOK_RANGE
	body.visible = true
	_show_body(true)
	var eye_from: Vector3 = player.camera.global_position
	phase = "sitting"
	sitter.sit(seat, _facing, 0.0 if instant else Sitter.ENTER_SECONDS)
	_eye_gap = eye_from - sitter.eye_anchor()
	_clock = 0.0
	_length = 0.0 if instant else Sitter.ENTER_SECONDS
	if instant:
		_seated()
		_settle = 2

func _seated() -> void:
	phase = "seated"
	# The eye settles on its steady anchor here and stays: breathing and the head's turn move the body, not the camera.
	eye_anchor = sitter.eye_anchor()
	player.eye_hold = eye_anchor
	seated.emit(seat)

func _up_done() -> void:
	var left := seat
	if left != null and is_instance_valid(left):
		left.release(player)
	seat = null
	phase = "standing"
	set_process(false)
	_show_body(false)
	if body:
		body.visible = false
	if third_camera and third_camera.current:
		player.camera.make_current()
	view = "first"
	if _stand_at != Vector3.ZERO:
		player.global_position = _stand_at
	_stand_at = Vector3.ZERO
	eye_anchor = Vector3.ZERO
	player.eye_hold = null
	player.look_centre = NAN
	player.held = false
	_collide(true)
	player.velocity = Vector3.ZERO
	player.set_physics_process(true)
	player.reset_physics_interpolation()
	if left != null:
		stood.emit(left)

func _process(delta: float) -> void:
	_clock += delta
	if sitter != null and sitter.pose != null and phase != "standing":
		# The body's head turns where you look (its neck and chest share a wide turn; the eye goes with it).
		var yaw := wrapf(player.rotation.y - player.look_centre, -PI, PI) if is_finite(player.look_centre) else 0.0
		sitter.pose.look = Vector2(yaw, player.camera.rotation.x - 0.05)
	var t := clampf(_clock / maxf(_length, 0.001), 0.0, 1.0) if _length > 0.0 else 1.0
	match phase:
		"approaching":
			var eased := smoothstep(0.0, 1.0, t)
			player.global_position = _from.lerp(_to, eased)
			player.rotation.y = lerp_angle(_yaw_from, _yaw_to, eased)
			if t >= 1.0:
				_down()
		"sitting":
			# Down with the body's head, onto the steady anchor it settles on.
			player.eye_hold = sitter.eye_anchor() + _eye_gap * (1.0 - smoothstep(0.0, 1.0, t))
			if sitter.phase == "seated":
				_seated()
		"seated":
			if _settle > 0:
				_settle -= 1
				if _settle == 0:
					eye_anchor = sitter.eye_anchor()
			# Steady: no breathing, slump or head turn reaches the camera.
			player.eye_hold = eye_anchor
		"rising":
			# The eye goes up with the body's head (from the steady anchor, the gap to the head blended out), and on to
			# the standing eye over the clear spot.
			var standing := _stand_at + Vector3(0.0, STANDING_EYE, 0.0)
			var eased := smoothstep(0.0, 1.0, t)
			player.eye_hold = (sitter.eye_anchor() + _eye_gap * (1.0 - eased)).lerp(standing, smoothstep(0.45, 1.0, t))
			if sitter.phase == "standing":
				_up_done()
	if view == "third" and third_camera != null:
		_place_third()

## A clear place to stand by the seat: where the body stood to sit if the player fits there, else a step further out,
## else beside it, else behind it.
func clear_spot() -> Vector3:
	for spot: Vector3 in stand_spots(seat, _facing):
		if fits(spot):
			return spot
	return body.global_position

## Where you might stand by `each`, facing `facing`, best first: on the floor where the body stands to sit (in front of
## the seat, as the clip has it), a step and two further out; where you came from; along the front to either side (past
## a sofa's end, between a low table and the next chair); beside the seat; behind it.
func stand_spots(each: Node3D, facing: Vector3) -> Array[Vector3]:
	var ahead: float = -(sitter.seated_hips as Vector3).z if sitter != null else 0.35
	var floor_y: float = each.floor_point().y
	var under := Vector3(each.global_position.x, floor_y, each.global_position.z)
	var root := under + facing * ahead
	var right := facing.cross(Vector3.UP).normalized()
	var spots: Array[Vector3] = [root, root + facing * 0.2, root + facing * 0.4, root + facing * 0.6]
	if _came_from.is_finite() and each == seat and _came_from.distance_to(under) < REACH + 0.5:
		spots.append(_came_from)
	for side: float in [0.7, 1.2, 1.7]:
		for out: Vector3 in [right, -right]:
			spots.append(root + facing * 0.2 + out * side)
			spots.append(under + out * side)
	spots.append(under - facing * 0.75)
	return spots

## Whether the player's capsule stands free at `feet`.
func fits(feet: Vector3) -> bool:
	var shape := CapsuleShape3D.new()
	shape.radius = 0.3
	shape.height = 1.7
	var query := PhysicsShapeQueryParameters3D.new()
	query.shape = shape
	# Its foot a little off the floor: a step or a slope underfoot is walked off, not stood in.
	query.transform = Transform3D(Basis.IDENTITY, feet + Vector3(0.0, 0.97, 0.0))
	query.exclude = [player.get_rid()]
	return player.get_world_3d().direct_space_state.intersect_shape(query, 1).is_empty()

func _collide(on: bool) -> void:
	for child in player.get_children():
		if child is CollisionShape3D:
			(child as CollisionShape3D).disabled = not on

# ---- your body --------------------------------------------------------------------------------------------------------

## Your body, made the first time you sit: the Nordic figure (the plain one created contractors wear) with
## your own colour (Tokens.YOU) in its seam and yoke. False when the figures or the clips are missing.
func ensure_body() -> bool:
	if body != null and sitter != null and sitter.pose != null:
		return true
	if body == null:
		body = ContractorBody.new()
		body.show_nameplate = false
		body.build({"id": "you", "name": "You", "style": ""}, BODY_SEAM)
		body.name = "YourBody"
		body.visible = false
		add_child(body)
		if body.get("skeleton") == null:
			push_warning("Seating: no body to sit with (the Nordic figures or the mannequin's clips are missing).")
			return false
		sitter = Sitter.attach(body)
		if sitter.pose != null:
			sitter.pose.glance = false
	return sitter.pose != null

## Shows the body (its clips playing) or hides it (nothing playing). In first person its head is kept out of the eye.
func _show_body(on: bool) -> void:
	if body == null or sitter == null:
		return
	sitter.animation.active = on
	sitter.pose.hide_head = view == "first"

# ---- the view ---------------------------------------------------------------------------------------------------------

## F5 while seated: see yourself seated from a little way off, and back.
func toggle_view() -> void:
	if phase == "standing" or phase == "approaching":
		return
	if view == "first":
		view = "third"
		if third_camera == null:
			third_camera = Camera3D.new()
			third_camera.name = "SeatedView"
			third_camera.top_level = true
			add_child(third_camera)
		third_camera.fov = player.camera.fov
		third_camera.attributes = player.camera.attributes
		third_camera.environment = player.camera.environment
		_orbit = Vector2(open_side(), THIRD_PITCH)
		_place_third()
		third_camera.make_current()
	else:
		view = "first"
		player.camera.make_current()
	_show_body(true)

## Turns the seated view (F5) to `degrees` round from straight ahead of you (positive to your left), at `pitch`
## degrees up.
func turn_view(degrees: float, pitch := rad_to_deg(THIRD_PITCH)) -> void:
	_orbit = Vector2(atan2(_facing.x, _facing.z) + deg_to_rad(degrees), deg_to_rad(pitch))
	if view == "third" and third_camera != null:
		_place_third()

## Where the seated view starts: in front of you and to one side, whichever side has the most room (a wall, a table
## or a glass pane nearer on the other), else straight ahead or beside.
func open_side() -> float:
	var ahead := atan2(_facing.x, _facing.z)
	var chest: Vector3 = steady_eye() - Vector3(0.0, 0.3, 0.0)
	var best := ahead + THIRD_TURN
	var room := -1.0
	for turn: float in [THIRD_TURN, -THIRD_TURN, 0.0, 2.0 * THIRD_TURN, -2.0 * THIRD_TURN]:
		var out := Vector3(sin(ahead + turn) * cos(THIRD_PITCH), sin(THIRD_PITCH), cos(ahead + turn) * cos(THIRD_PITCH))
		var query := PhysicsRayQueryParameters3D.create(chest, chest + out * THIRD_DISTANCE)
		query.exclude = [player.get_rid()]
		var hit := player.get_world_3d().direct_space_state.intersect_ray(query)
		var clear := THIRD_DISTANCE if hit.is_empty() else chest.distance_to(hit["position"])
		if clear > room + 0.05:
			room = clear
			best = ahead + turn
	return best

## The eye the views are built round: the steady seated anchor once seated, the body's own while it sits down or
## gets up (so the F5 view orbits a still point too, while the body it shows breathes and turns its head).
func steady_eye() -> Vector3:
	return eye_anchor if phase == "seated" and eye_anchor != Vector3.ZERO else sitter.eye_anchor()

## The seated view: round your chest at THIRD_DISTANCE (nearer where a wall or furniture is in the way).
func _place_third() -> void:
	var chest: Vector3 = steady_eye() - Vector3(0.0, 0.3, 0.0)
	var out := Vector3(sin(_orbit.x) * cos(_orbit.y), sin(_orbit.y), cos(_orbit.x) * cos(_orbit.y))
	var wanted: Vector3 = chest + out * THIRD_DISTANCE
	var query := PhysicsRayQueryParameters3D.create(chest, wanted)
	query.exclude = [player.get_rid()]
	var hit := player.get_world_3d().direct_space_state.intersect_ray(query)
	if not hit.is_empty():
		wanted = chest + out * maxf(chest.distance_to(hit["position"]) - 0.2, 0.5)
	third_camera.global_transform = Transform3D(Basis.looking_at(chest - wanted, Vector3.UP), wanted)

func _unhandled_input(event: InputEvent) -> void:
	if phase == "standing" or player == null or player.panel_open:
		return
	var key := event as InputEventKey
	if key and key.pressed and not key.echo and key.physical_keycode == KEY_F5 and not player.keyboard_is_busy():
		toggle_view()
		get_viewport().set_input_as_handled()
		return
	if view == "third" and event is InputEventMouseMotion and Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
		# Seen from outside, dragging walks the view round you.
		_orbit.x -= event.relative.x * player.LOOK_SENSITIVITY
		_orbit.y = clampf(_orbit.y + event.relative.y * player.LOOK_SENSITIVITY, -0.15, 1.2)
		get_viewport().set_input_as_handled()
