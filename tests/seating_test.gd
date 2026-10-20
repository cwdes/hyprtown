extends SceneTree
## Seating (scripts/seating/, DECISIONS 102) in the Nordic world: seat markers are made from the furniture's own data
## (the lodge's sofas and chairs, the deck chairs, the benches, the hall's and the post's stools, Genesis's reading
## chairs), none sits inside anything and each has somewhere to stand up to; E is offered "Sit" only near a free seat
## you face, with nothing between; sitting down and getting up go through their states (with and without the motion,
## skipped, by E, Esc, a walking key or travel); a seat someone is on is taken; the seated eye is the body's, the pose
## is fitted to the seat (hips on it, feet on the floor, hands on the armrests); F5 shows you seated; and a seat facing
## a screen offers it to the screen key (C; E seated only gets up, DECISIONS 128). CPU and state checks: they say nothing about how it looks (docs/screenshots/seating does).
##   godot --headless --path . --script tests/seating_test.gd
const Wait = preload("res://tests/wait.gd")
const Motion = preload("res://scripts/ui/motion.gd")
const SeatSpots = preload("res://scripts/seating/seat_spots.gd")
const Sitter = preload("res://scripts/seating/sitter.gd")

var finished := false
var scene: Node3D
var seating: Node
var player: CharacterBody3D

## A screen that offers itself to whoever sits facing it, as the browser screens do (scripts/browser/world_screen.gd).
class FakeScreen extends Node3D:
	var used := 0
	var seated := false
	func seated_prompt(_seat: Node3D) -> String:
		return "Use screen"
	func prompt() -> String:
		return "Use screen"
	func use(from_seat := false) -> void:
		used += 1
		seated = from_seat

func _initialize() -> void:
	OS.set_environment("AGORA_PORT", "1")
	run.call_deferred()
	watchdog.call_deferred()

func watchdog() -> void:
	await create_timer(120.0).timeout
	if not finished:
		push_error("Seating test timed out after an assertion.")
		quit(1)

func run() -> void:
	check_spots()
	assert(ResourceLoader.exists("res://scenes/nordic_environment.scn"), "Bake the Nordic world first.")
	scene = load("res://scenes/nordic.tscn").instantiate()
	root.add_child(scene)
	await process_frame
	await physics_frame
	await physics_frame
	seating = scene.seating
	player = scene.player
	assert(seating != null, "The Nordic world has seating.")
	check_found()
	check_clear()
	await check_offer()
	await check_sitting()
	await check_keys()
	await check_kinds()
	await check_occupied()
	await check_screen()
	await check_view()
	Motion.forced = -1
	finished = true
	# The world goes before the engine does: torn down with the window at exit, the renderer logs a BUG line per light.
	scene.queue_free()
	await process_frame
	Wait.done(self, "PASS")

## The table's spots on the props' own meshes: a surface where people sit, at a seat's height.
func check_spots() -> void:
	for furniture: String in SeatSpots.SPECS:
		var found := SeatSpots.spots(furniture, Transform3D.IDENTITY)
		var spec: Dictionary = SeatSpots.SPECS[furniture]
		assert(found.size() == (spec["x"] as Array).size(), "%s: a spot for each sitter." % furniture)
		for spot in found:
			assert(spot["height"] > 0.3 and spot["height"] < 0.7, "%s: a seat's height (%.2f)." % [furniture, spot["height"]])
	assert(SeatSpots.spots("sofa", Transform3D.IDENTITY).size() == 3 and SeatSpots.spots("bench", Transform3D.IDENTITY).size() == 3)
	assert(SeatSpots.spots("coffee_table", Transform3D.IDENTITY).is_empty(), "Nobody sits on a table.")
	# A prop turned and moved: its spots go with it, facing the way it faces.
	var turned := SeatSpots.spots("deck_chair", Transform3D(Basis(Vector3.UP, PI / 2), Vector3(3, 1, 2)))
	var facing: Vector3 = -(turned[0]["transform"] as Transform3D).basis.z
	assert(facing.is_equal_approx(Vector3(-1, 0, 0)), "A deck chair turned a quarter faces -X.")
	assert(absf((turned[0]["transform"] as Transform3D).origin.y - 1.0 - turned[0]["height"]) < 0.001)

## Markers on the furniture across the world, where it stands.
func check_found() -> void:
	var counts := {}
	for seat: Node3D in seating.seats:
		counts[seat.furniture] = int(counts.get(seat.furniture, 0)) + 1
	print("Seats: %d %s" % [seating.seats.size(), counts])
	var least := {"sofa": 3, "sofa_dark": 3, "armchair": 3, "lounge_chair": 4, "dining_chair": 6, "bar_stool": 3,
		"window_bench": 3, "shop_stool": 5, "reading_chair": 2, "walnut_chair": 1, "lounge_sofa": 2, "deck_chair": 5,
		"bench": 15, "council_chair": 9, "council_chair_owner": 1, "council_bench": 20,
		# The council hall's studies (DECISIONS 195): the kline, Nietzsche's café chair, Grant's camp chair and stool,
		# Rockefeller's swivel chair; walnut chairs at the reading table and the chess table.
		"kline": 1, "cafe_chair": 1, "camp_chair": 1, "camp_stool": 1, "swivel_chair": 1}
	for furniture: String in least:
		assert(int(counts.get(furniture, 0)) >= least[furniture], "Seats on every %s (%d of %d)." % [furniture, counts.get(furniture, 0), least[furniture]])
	var lodge: Node3D = scene.get_node("Environment/Buildings/Lodge/Interior")
	var outdoors: Node3D = scene.get_node("Environment/Props")
	var in_lodge: Array = seating.seats.filter(func(seat: Node3D): return lodge.is_ancestor_of(seat))
	var out_there: Array = seating.seats.filter(func(seat: Node3D): return outdoors.is_ancestor_of(seat))
	assert(in_lodge.size() >= 25, "The lodge's sofas, chairs, stools and window seat (%d)." % in_lodge.size())
	assert(out_there.size() >= 20, "The decks' chairs and sofa and the benches outdoors (%d)." % out_there.size())
	for seat: Node3D in seating.seats:
		assert(seat.kind in seat.KINDS)
		assert(seat.is_in_group(seat.GROUP))
		assert(seat.is_free(), "Nobody sits anywhere yet.")

## No seat inside anything: room over it for a sitter's head, its floor under it where it says, nothing solid where
## the head goes, and somewhere clear to stand up to.
func check_clear() -> void:
	var space := player.get_world_3d().direct_space_state
	var problems := []
	for seat: Node3D in seating.seats:
		var at: Vector3 = seat.global_position
		var where := "%s at %s" % [seat.furniture, at]
		var up := PhysicsRayQueryParameters3D.create(at + Vector3(0, 0.05, 0), at + Vector3(0, 0.95, 0))
		up.exclude = [player.get_rid()]
		var over := space.intersect_ray(up)
		if not over.is_empty():
			problems.append("%s: something over the seat at %s (%s)" % [where, over["position"], over["collider"].name])
		var down := PhysicsRayQueryParameters3D.create(at + Vector3(0, 0.05, 0), at - Vector3(0, 1.5, 0))
		down.exclude = [player.get_rid()]
		var under := space.intersect_ray(down)
		# Held up: the first thing under the seat's surface is the seat itself (its collider) or the floor under it.
		var held_at: float = (under["position"] as Vector3).y if not under.is_empty() else -INF
		# (A cushion's top stands over where the sitter sinks to.)
		if held_at < seat.floor_point().y - 0.15 or held_at > at.y + 0.06:
			problems.append("%s: nothing holds it up (%.2f under a seat at %.2f, its floor %.2f)" % [where, held_at, at.y, seat.floor_point().y])
		var head := PhysicsPointQueryParameters3D.new()
		head.position = at + Vector3(0, 0.75, 0)
		head.exclude = [player.get_rid()]
		if not space.intersect_point(head).is_empty():
			problems.append("%s: a sitter's head would be inside something" % where)
		var standing := false
		for spot: Vector3 in seating.stand_spots(seat, seat.forward()):
			if seating.fits(spot):
				standing = true
				break
		if not standing:
			problems.append("%s: nowhere clear to stand up to" % where)
	for problem in problems:
		print("  ", problem)
	assert(problems.is_empty(), "Every seat is clear (%d problems)." % problems.size())

## A lodge deck chair's seat (outdoors, on the deck before the glass).
func deck_chair() -> Node3D:
	var deck: Node3D = scene.get_node("Environment/Props/Lodge")
	for seat: Node3D in seating.seats:
		if seat.furniture == "deck_chair" and deck.is_ancestor_of(seat):
			return seat
	return null

## Stands the player `ahead` metres in front of `seat` (behind it if negative), looking at it, or `turn` radians off.
func stand_before(seat: Node3D, ahead: float, turn := 0.0) -> void:
	var feet: Vector3 = seat.floor_point() + seat.forward() * ahead
	var look := (seat.global_position - feet)
	look.y = 0.0
	look = look.normalized().rotated(Vector3.UP, turn)
	player.teleport_to(feet + Vector3(0, 0.05, 0), feet + look * 5.0 + Vector3(0, 1.7, 0))
	for frame in 6:
		await physics_frame

func prompt() -> String:
	return str(scene.nearest_interaction().get("prompt", ""))

## "Sit" only near a free seat you face, from where you could sit, with nothing between.
func check_offer() -> void:
	var chair := deck_chair()
	assert(chair != null, "A deck chair on the lodge's deck.")
	await stand_before(chair, 1.1)
	assert(seating.candidate() == chair, "In front of the deck chair, facing it, it is offered.")
	assert(prompt() == "Sit in the deck chair", "The prompt says so: %s" % prompt())
	await stand_before(chair, 1.1, PI)
	assert(seating.candidate() != chair, "Turned away, it is not.")
	await stand_before(chair, 3.0)
	assert(seating.candidate() != chair and not prompt().begins_with("Sit"), "Three metres off, nothing to sit on.")
	await stand_before(chair, -1.0)
	assert(seating.candidate() != chair, "A chair is not climbed into from behind.")
	# A bench has no back: sat on from either side.
	var bench: Node3D = seating.find("bench", 1)
	await stand_before(bench, -0.9)
	assert(seating.candidate() == bench, "A bench is sat on from behind it too.")
	# Through the lodge's glass: the lounge chair by the window, seen from the deck outside, is not offered.
	var lodge: Node3D = scene.get_node("Environment/Buildings/Lodge")
	var inside: Node3D = null
	for seat: Node3D in seating.seats:
		if seat.furniture == "lounge_chair" and lodge.is_ancestor_of(seat) and (lodge.global_transform.affine_inverse() * seat.global_position).z < -6.0:
			inside = seat
	assert(inside != null, "The lounge chair by the lodge's glass.")
	var outside: Vector3 = lodge.global_transform * Vector3(-4.75, 0.0, -8.5)
	player.teleport_to(Vector3(outside.x, inside.floor_point().y + 0.1, outside.z), inside.global_position + Vector3(0, 1.2, 0))
	for frame in 6:
		await physics_frame
	assert(player.global_position.distance_to(inside.floor_point()) < REACH_NEAR, "Near the chair, the glass between.")
	assert(seating.candidate() != inside, "Not through the glass.")

const REACH_NEAR := 2.4

## Watches the player's camera for `seconds` with no input: how far it moved (m) and turned (rad) from its first frame.
func steady_for(seconds: float) -> Dictionary:
	var camera: Camera3D = player.camera
	var from := camera.global_transform
	var moved := 0.0
	var turned := 0.0
	var until := Time.get_ticks_msec() + int(seconds * 1000.0)
	while Time.get_ticks_msec() < until:
		await process_frame
		moved = maxf(moved, camera.global_position.distance_to(from.origin))
		# The look and up vectors, compared directly (a quaternion angle near zero is float noise, ~5e-4 rad).
		turned = maxf(turned, maxf((camera.global_basis.z - from.basis.z).length(), (camera.global_basis.y - from.basis.y).length()))
	return {"moved": moved, "turned": turned}

## Down and up again: the states, the eye, the pose, the seat taken and given back.
func check_sitting() -> void:
	Motion.forced = 0
	var chair := deck_chair()
	# Its first way of sitting in a lounge chair: the ankles crossed, a hand on each armrest.
	chair.set_meta("pose_variant", 0)
	await stand_before(chair, 1.1)
	var before := player.global_position
	# The body's eyes as it settles, where the eye takes its steady anchor: the clip goes on moving the head after that
	# (the anchor is taken once), as far as the frames that follow happen to take it.
	var settled := {}
	seating.seated.connect(func(_seat): settled["eyes"] = seating.sitter.eye_point(), CONNECT_ONE_SHOT)
	scene.interact_nearest()
	assert(seating.phase == "approaching" and seating.seat == chair, "E steps to the seat.")
	assert(player.held and not player.is_physics_processing(), "The body is held: no walking while it sits.")
	assert(not chair.is_free() and chair.occupant == player, "The seat is taken at once.")
	assert(prompt() == "Sit", "E again would skip the motion.")
	assert(await Wait.until(self, func(): return seating.phase == "sitting"), "It steps and turns, then sits.")
	assert(player.global_position.distance_to(before) > 0.05, "Stepped to it, not snapped.")
	assert(await Wait.until(self, func(): return seating.phase == "seated", 4.0), "Seated after the motion.")
	await process_frame
	var eye: Vector3 = player.camera.global_position
	var floor_y: float = chair.floor_point().y
	assert(eye.y - floor_y > 0.85 and eye.y - floor_y < 1.35, "The eye at a seated height (%.2f)." % (eye.y - floor_y))
	assert(eye.distance_to(settled["eyes"]) < 0.03, "The eye is at the body's head (%.3f m off its eyes)." % eye.distance_to(settled["eyes"]))
	assert(eye.is_equal_approx(seating.eye_anchor) and player.eye_hold == seating.eye_anchor, "The eye is the seat's steady anchor.")
	assert(seating.body.visible, "Your body sits there.")
	assert(prompt() == "Get up", "Seated, E gets up.")
	# Steady: with no input the eye does not move or turn for a few seconds, while the body breathes and slumps under
	# it (no wobble when you sit and watch TV: the seated breath reaches the body, never the camera).
	var steady := await steady_for(3.0)
	assert(steady["moved"] < 0.001, "The seated eye holds still: moved %.4f m over 3 s." % steady["moved"])
	assert(steady["turned"] < 0.0001, "And does not turn by itself: %.5f rad." % steady["turned"])
	assert(player.camera.global_position.is_equal_approx(eye), "Still the same anchor.")
	# The pose fitted to the seat: the hips on it (into it by its give), the back against its back, the feet on the
	# floor (the left ankle crossed over the right), the hands open on its armrests.
	var sitter: Node = seating.sitter
	var hips: Vector3 = sitter.bone("DEF-hips").origin
	var give: float = Sitter.GIVE.get(chair.furniture, Sitter.GIVE.get(chair.kind, 0.0))
	assert(absf(hips.y - chair.global_position.y + give - Sitter.PELVIS) < 0.03, "The hips on the seat (%.3f over it)." % (hips.y - chair.global_position.y))
	# Where the seat is: on its spot, back against the backrest, or a little ahead where the seat is deeper than the
	# thighs are long.
	var off: Vector3 = hips - chair.global_position
	assert(absf(off.dot(chair.forward().cross(Vector3.UP))) < 0.03, "Not to one side of the seat.")
	assert(off.dot(chair.forward()) > -0.12 and off.dot(chair.forward()) < 0.15, "On it (%.3f ahead)." % off.dot(chair.forward()))
	assert(chair.has_meta("back"), "The deck chair's backrest is measured on its mesh.")
	var back: Vector2 = chair.get_meta("back")
	var to_back: float = back.x + off.dot(chair.forward())
	assert(to_back > 0.04 and to_back < 0.16, "The back against the backrest (the hips %.3f m before it)." % to_back)
	assert(sitter.pose.recline >= back.y - 0.01, "Leaning back as far as the backrest does (%.2f, %.2f)." % [sitter.pose.recline, back.y])
	var flat := 0
	for foot in ["DEF-foot.L", "DEF-foot.R"]:
		var ankle: Vector3 = sitter.bone(foot).origin
		assert(ankle.y - floor_y > Sitter.ANKLE - 0.03, "%s not through the floor (%.3f)." % [foot, ankle.y - floor_y])
		if absf(ankle.y - floor_y - Sitter.ANKLE) < 0.03:
			flat += 1
		assert((ankle - hips).dot(chair.forward()) > 0.2, "%s ahead of the hips." % foot)
	assert(flat >= 1, "A foot flat on the floor, the other crossed over it.")
	assert(sitter.bone("DEF-foot.L").origin.y > sitter.bone("DEF-foot.R").origin.y + 0.04, "The left ankle over the right.")
	for side in 2:
		var rest: Vector3 = chair.global_transform * (chair.rests[side] as Vector3)
		var hand: Vector3 = sitter.bone(["DEF-hand.L", "DEF-hand.R"][side]).origin
		assert(hand.distance_to(rest) < 0.12, "A hand on each armrest (%.3f off)." % hand.distance_to(rest))
		assert(hand.y > rest.y - 0.01, "Resting on it, not through it.")
	check_open_hands(sitter, "the deck chair")
	# The head turns where you look (the neck and chest sharing it); the eye turns with the look but stays put.
	player.rotation.y = player.look_centre + 0.7
	for frame in 4:
		await process_frame
	var face: Vector3 = sitter.bone("DEF-head").basis.orthonormalized().z
	var body_ahead: Vector3 = chair.forward()
	var turned := Vector2(body_ahead.x, body_ahead.z).angle_to(Vector2(face.x, face.z))
	assert(absf(absf(turned) - 0.7) < 0.25, "The head turns with the look (%.2f rad)." % turned)
	assert(player.camera.global_position.distance_to(eye) < 0.001, "The eye stays on its anchor while the head turns (%.4f m)." % player.camera.global_position.distance_to(eye))
	assert(player.camera.global_position.distance_to(sitter.eye_point()) < 0.12, "Still at the body's head (%.3f m off its eyes)." % player.camera.global_position.distance_to(sitter.eye_point()))
	player.rotation.y = player.look_centre
	# Looking round stays within a natural turn of the seat's facing.
	player.rotation.y = player.look_centre + 3.0
	player.limit_look()
	assert(absf(wrapf(player.rotation.y - player.look_centre, -PI, PI)) <= player.look_range + 0.001)
	# Getting up with E.
	scene.interact_nearest()
	assert(seating.phase == "rising", "E gets up.")
	assert(await Wait.until(self, func(): return seating.phase == "standing", 3.0), "Up after the motion.")
	assert(chair.is_free(), "The seat is free again.")
	assert(not player.held and player.is_physics_processing() and player.eye_hold == null, "Walking again.")
	assert(not seating.body.visible, "The body goes with the seat.")
	assert(seating.fits(player.global_position), "Standing somewhere clear.")
	await process_frame
	assert(absf(player.camera.global_position.y - player.global_position.y - player.EYE) < 0.25, "The eye back at standing height.")
	# E again during the motion skips it.
	await stand_before(chair, 1.1)
	scene.interact_nearest()
	scene.interact_nearest()
	assert(seating.phase == "seated", "E twice: seated at once.")
	seating.stand(true)
	assert(seating.phase == "standing" and chair.is_free(), "Up at once.")
	# Reduce Motion: no motion at all.
	Motion.forced = 1
	await stand_before(chair, 1.1)
	scene.interact_nearest()
	assert(seating.phase == "seated", "With Reduce Motion, seated at once.")
	scene.interact_nearest()
	assert(seating.phase == "standing", "And up at once.")

## The fingers open and resting, not the clip's half fist: each middle finger's tip points within 75 degrees of its
## hand's line.
func check_open_hands(sitter: Node, where: String) -> void:
	for side in [".L", ".R"]:
		var hand: Vector3 = sitter.bone("DEF-hand" + side).basis.y.normalized()
		var tip: Vector3 = sitter.bone("DEF-f_middle.03" + side).basis.y.normalized()
		assert(rad_to_deg(hand.angle_to(tip)) < 75.0, "On %s the %s hand is open (its fingertip %.0f degrees off its line)." % [where, side, rad_to_deg(hand.angle_to(tip))])

## Every kind of seat in each of its ways of sitting: the hips on it (into a soft one), the feet on the floor or a
## stool's ring and never through it, the knees about square on an upright chair with the feet under them, the left
## ankle across the right knee in the lounge chair's second way, the hands open.
func check_kinds() -> void:
	Motion.forced = 1
	for furniture: String in ["dining_chair", "armchair", "sofa_dark", "lounge_chair", "deck_chair", "bench", "shop_stool", "desk_chair", "window_bench",
			"council_chair", "council_chair_owner", "council_bench", "kline", "cafe_chair", "camp_chair", "camp_stool", "swivel_chair"]:
		var each: Node3D = seating.find(furniture, 0)
		assert(each != null, "A %s to sit on." % furniture)
		var ways: Array = Sitter.POSES[each.kind]
		for way in ways.size():
			each.set_meta("pose_variant", way)
			seating.sit_now(each)
			await process_frame
			await process_frame
			var sitter: Node = seating.sitter
			var where := "%s (way %d)" % [furniture, way]
			var floor_y: float = each.floor_point().y
			var hips: Vector3 = sitter.bone("DEF-hips").origin
			var give: float = Sitter.GIVE.get(each.furniture, Sitter.GIVE.get(each.kind, 0.0))
			assert(absf(hips.y - each.global_position.y + give - Sitter.PELVIS) < 0.03, "%s: the hips on the seat." % where)
			if give >= 0.03:
				assert(hips.y - Sitter.PELVIS < each.global_position.y - 0.02, "%s: sunk into the cushion." % where)
			var plan: Dictionary = ways[way]
			var legs := str(plan.get("legs", ""))
			for side in 2:
				var suffix: String = [".L", ".R"][side]
				var ankle: Vector3 = sitter.bone("DEF-foot" + suffix).origin
				var knee: Vector3 = sitter.bone("DEF-shin" + suffix).origin
				var hip_joint: Vector3 = sitter.bone("DEF-thigh" + suffix).origin
				assert(ankle.y - floor_y > Sitter.ANKLE - 0.03, "%s: the %s foot not through the floor." % [where, suffix])
				if legs == "ring" or (legs == "one_down" and side == 0):
					var ring: float = each.get_meta("ring", 0.22)
					assert(absf(ankle.y - floor_y - ring - Sitter.RING_ANKLE) < 0.04, "%s: the %s foot on the ring." % [where, suffix])
				elif legs == "" or (legs == "ankle_on_knee" and side == 1) or (legs == "crossed" and side == 1):
					assert(absf(ankle.y - floor_y - Sitter.ANKLE) < 0.03, "%s: the %s foot flat on the floor (%.3f)." % [where, suffix, ankle.y - floor_y])
				if each.kind == "upright" and legs == "":
					var bend := rad_to_deg((hip_joint - knee).angle_to(ankle - knee))
					assert(bend > 80.0 and bend < 112.0, "%s: the %s knee about square (%.0f degrees)." % [where, suffix, bend])
					assert(Vector2(ankle.x - knee.x, ankle.z - knee.z).length() < 0.12, "%s: the %s foot under its knee." % [where, suffix])
				if legs == "ankle_on_knee" and side == 0:
					var other_knee: Vector3 = sitter.bone("DEF-shin.R").origin
					assert(ankle.distance_to(other_knee) < 0.16, "%s: the left ankle on the right knee (%.2f)." % [where, ankle.distance_to(other_knee)])
					assert((knee - hip_joint).dot(each.forward().cross(Vector3.UP)) < -0.08, "%s: the left knee fallen out." % where)
			check_open_hands(sitter, where)
			each.remove_meta("pose_variant")
			seating.stand(true)
	# Someone resting looks about by themselves; your body looks where you do.
	assert(not seating.sitter.pose.glance, "Your head turns with your view.")

## Esc and the walking keys get up; travelling gets up first.
func check_keys() -> void:
	Motion.forced = 1
	var chair := deck_chair()
	for key in [KEY_ESCAPE, KEY_W, KEY_D, KEY_SPACE]:
		await stand_before(chair, 1.1)
		scene.interact_nearest()
		assert(seating.phase == "seated")
		press(key)
		assert(seating.phase == "standing", "%s gets up." % OS.get_keycode_string(key))
	# With a panel open, Esc closes it and you stay seated.
	await stand_before(chair, 1.1)
	scene.interact_nearest()
	player.panel_open = true
	press(KEY_W)
	assert(seating.phase == "seated", "Keys go to the open panel, not the seat.")
	player.panel_open = false
	scene.teleport(1)
	assert(seating.phase == "standing" and not player.held and chair.is_free(), "Travelling gets up first.")

func press(key: Key) -> void:
	for down in [true, false]:
		var event := InputEventKey.new()
		event.keycode = key
		event.physical_keycode = key
		event.pressed = down
		root.push_input(event)

## A seat someone is on is taken: not offered, and E there does nothing to it.
func check_occupied() -> void:
	Motion.forced = 1
	var chair := deck_chair()
	var someone := Node3D.new()
	scene.add_child(someone)
	assert(chair.claim(someone))
	await stand_before(chair, 1.1)
	assert(seating.candidate() != chair and not prompt().begins_with("Sit in the deck chair"), "A taken seat is not offered.")
	seating.sit(chair)
	assert(seating.phase == "standing" and chair.occupant == someone, "Nor can it be sat on.")
	assert(not chair.claim(player), "Nobody takes it from them.")
	chair.release(player)
	assert(chair.occupant == someone, "Only they give it up.")
	chair.release(someone)
	assert(chair.is_free())
	someone.queue_free()
	# A sofa's other cushions stay free while one is taken.
	var cushions: Array = seating.seats.filter(func(seat: Node3D): return seat.furniture == "sofa_dark")
	seating.sit_now(cushions[0])
	assert(not cushions[0].is_free() and cushions[1].is_free() and cushions[2].is_free())
	seating.stand(true)

## A seat facing a screen offers it while you sit: the screen key uses it (E only gets up), Esc still gets up.
func check_screen() -> void:
	Motion.forced = 1
	# The lodge's live window faces the dark sofa.
	var window: Node3D = scene.interiors.rooms["lodge"].screen
	var watching: Array = seating.seats_facing(window)
	assert(watching.any(func(seat: Node3D): return seat.furniture == "sofa_dark"), "The dark sofa faces the lodge's live window.")
	assert(not watching.any(func(seat: Node3D): return seat.furniture == "dining_chair"), "The dining chairs do not.")
	# It offers nothing to use yet: seated there, E gets up.
	seating.sit_now(watching[0])
	assert(prompt() == "Get up")
	seating.stand(true)
	# A screen that offers itself.
	var chair := deck_chair()
	var screen := FakeScreen.new()
	scene.add_child(screen)
	screen.global_transform = Transform3D(Basis.looking_at(-chair.forward()), chair.global_position + chair.forward() * 3.0 + Vector3(0, 0.8, 0))
	seating.register_screen(screen)
	assert(chair.screen == screen and seating.seats_facing(screen).has(chair), "The deck chair faces it.")
	seating.sit_now(chair)
	assert(prompt() == "Get up", "Seated before it, E gets up (E sits; the screen key uses the screen): %s." % prompt())
	assert(scene.screen_offer().get("prompt", "") == "Use screen", "The screen key offers it: %s." % scene.screen_offer())
	press(KEY_C)
	assert(screen.used == 1 and screen.seated and seating.phase == "seated", "C used it from the seat without getting up.")
	press(KEY_ESCAPE)
	assert(seating.phase == "standing", "Esc still gets up.")
	screen.queue_free()
	await process_frame
	seating.link_screens()
	assert(chair.screen == null)

## F5 seated: yourself from a little way off, and back; the first-person eye keeps the head out of view.
func check_view() -> void:
	Motion.forced = 1
	var chair := deck_chair()
	seating.sit_now(chair)
	assert(seating.view == "first" and seating.sitter.pose.hide_head, "First person: the head kept out of the eye.")
	press(KEY_F5)
	assert(seating.view == "third" and seating.third_camera.current, "F5: seen from outside.")
	assert(not seating.sitter.pose.hide_head, "With a head.")
	await process_frame
	var away: float = seating.third_camera.global_position.distance_to(seating.sitter.eye_point())
	assert(away > 0.6 and away < 3.0, "From a little way off (%.2f)." % away)
	press(KEY_F5)
	assert(seating.view == "first" and player.camera.current, "F5 again: your own eyes.")
	press(KEY_F5)
	seating.stand(true)
	assert(player.camera.current and seating.view == "first", "Getting up returns to your eyes.")
	press(KEY_F5)
	assert(seating.view == "first", "Standing, F5 does nothing.")

