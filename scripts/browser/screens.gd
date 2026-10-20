extends Node
## Where the world's browser screens stand (scripts/browser/world_screen.gd), and the one controller that uses them
## (scripts/browser/screen_use.gd). The owner's home base (the lodge's private wing, DECISIONS 103) has two, both the
## owner's own browser: a 100-inch wall screen in the office, which the desk faces, and an 85-inch TV in the living
## room, which the sofa faces. Each hangs at its marker in the lodge's shell (tools/blender/nordic_lodge.py:
## Marker_Screen_office on the courtyard wall, Marker_Screen_living on the media wall; a marker faces out into its
## room along its -Z), else at the place written here. Seats facing one offer it (scripts/seating/, Seat.screen).
const WorldScreen = preload("res://scripts/browser/world_screen.gd")
const ScreenUse = preload("res://scripts/browser/screen_use.gd")

## Each screen: its building, id (where it keeps its last page and volume), the shell's marker, else its glass's
## centre in the building's frame and which way it faces (yaw: 0 faces +Z), the glass's size (m), the page's size in
## device pixels and device pixels per CSS pixel, and what the prompt calls it.
## Both are 4K panels (DECISIONS 106): drawn at 3840 by 2160 with a full chain of mipmaps, a page is sharp however near
## you come and averaged, not shimmering, from the desk or the sofa; how big its text is is set by its CSS width.
##   The office: 100 inches (2.21 by 1.25 m), 3840 by 2160 at 2.5 (a page 1536 CSS pixels wide, a desktop's width).
##   The TV: 85 inches (1.88 by 1.06 m), 3840 by 2160 at 3 (a page 1280 CSS pixels wide, larger text for the sofa).
const PLACES := [
	{"building": "Lodge", "id": "office", "marker": "Marker_Screen_office", "at": Vector3(1.5, 1.45, 7.45), "yaw": PI / 2.0,
		"size": Vector2(2.214, 1.245), "resolution": Vector2i(3840, 2160), "scale": 2.5, "label": "the office screen"},
	{"building": "Lodge", "id": "living", "marker": "Marker_Screen_living", "at": Vector3(4.7, 1.3, 5.0), "yaw": PI,
		"size": Vector2(1.882, 1.059), "resolution": Vector2i(3840, 2160), "scale": 3.0, "label": "the TV"},
]
## How far the glass's back stands off the wall.
const STANDOFF := 0.004

var screens: Array = []

func setup(world: Node3D) -> void:
	var buildings := world.get_node_or_null("Environment/Buildings")
	if buildings == null:
		return
	for place: Dictionary in PLACES:
		var holder := buildings.get_node_or_null(str(place["building"])) as Node3D
		if holder == null:
			continue
		var screen := WorldScreen.new()
		screen.name = "Screen_" + str(place["id"])
		screen.screen_id = place["id"]
		screen.panel_size = place["size"]
		screen.resolution = place["resolution"]
		screen.page_scale = place["scale"]
		screen.label = place["label"]
		screen.transform = where(holder, place)
		screen.floor_below = screen.position.y
		holder.add_child(screen)
		screen.setup(world)
		screens.append(screen)
	# Screens the rooms stood themselves (the agent screen in Builder's hall, scripts/browser/agent_screen.gd) are used
	# the same way and staged by the same options (--screen-id=builders_hall).
	for other in world.get_tree().get_nodes_in_group(WorldScreen.SEAT_GROUP):
		if other is WorldScreen and not screens.has(other):
			screens.append(other)
	if not screens.is_empty():
		var controller := ScreenUse.new()
		controller.name = "ScreenUse"
		world.add_child(controller)
		controller.setup(world)
		world.set("screen_use", controller)
		# Seats already found (scripts/seating/seating.gd) learn which screens they face; seats found later link to
		# every screen in the group by themselves (WorldScreen.SEAT_GROUP).
		var seating = world.get("seating")
		if seating != null and seating.has_method("register_screen"):
			for screen in screens:
				seating.register_screen(screen)

## The seat `--screen=seated` sits on: the `--screen-seat`-th facing `screen`, else the one most square to it; null
## when none faces it.
static func _seat_for(seating, screen: Node3D, options: Dictionary) -> Node3D:
	if seating == null or not seating.has_method("seats_facing"):
		return null
	var facing: Array[Node3D] = seating.seats_facing(screen)
	if facing.is_empty():
		return null
	if options.has("screen-seat"):
		return facing[clampi(int(options["screen-seat"]), 0, facing.size() - 1)]
	var best: Node3D = facing[0]
	var best_off := INF
	for each in facing:
		var local: Vector3 = screen.global_transform.affine_inverse() * each.global_position
		if absf(local.x) < best_off:
			best_off = absf(local.x)
			best = each
	return best

## A screen's place in its building's frame: at its marker in the shell (facing the marker's -Z, out into the room),
## else as written; its glass's back STANDOFF off the wall.
static func where(holder: Node3D, place: Dictionary) -> Transform3D:
	var at: Vector3 = place["at"]
	var yaw: float = place["yaw"]
	var shell := holder.get_node_or_null("Model")
	var marker := shell.find_child(str(place["marker"]), true, false) as Node3D if shell != null else null
	if marker != null:
		var placed := holder.global_transform.affine_inverse() * marker.global_transform if holder.is_inside_tree() and marker.is_inside_tree() else _relative(marker, holder)
		at = placed.origin
		var out := -placed.basis.z
		yaw = atan2(out.x, out.z)
	var basis := Basis(Vector3.UP, yaw)
	return Transform3D(basis, at + basis.z * STANDOFF)

static func _relative(node: Node3D, frame: Node3D) -> Transform3D:
	var result := Transform3D.IDENTITY
	var walk: Node = node
	while walk != null and walk != frame:
		if walk is Node3D:
			result = (walk as Node3D).transform * result
		walk = walk.get_parent()
	return result

## The screen called `id`, or null.
func find(id: String) -> Node3D:
	for screen in screens:
		if screen.screen_id == id:
			return screen
	return null

## For pictures and timing (world.gd's --capture, tools/bench.gd): `--screen=use` stands at the screen (or at
## `--screen-from=x,y,z` in its frame, on the floor) and uses it as the screen key does (DECISIONS 128: the head turned
## to the glass, the view narrowed onto it), `--screen=look` stands in the room looking at it (from `--screen-from`, else
## 3.2 m back and a little aside), `--screen=seat` puts the eye where a seated body's would be (at `--screen-from`, at
## that height: a seat's view of it), and `--screen=seated` sits on a seat facing it (`--screen-seat=<n>`, the n-th of
## seats_facing(), else the one most square to it: the desk chair, the sofa's middle cushion, the hall's stool) and
## uses it from there as the screen key does (without such a seat, the eye at `--screen-from` as `seat` puts it);
## `--screen-id=office|living|builders_hall` chooses the screen (the first, else);
## `--screen-url=<address>` opens that page, and `--screen-full` (with use or seated) fills the window with it (F11).
## Waits until the page has drawn (or 20 s) and the view has eased onto the screen.
func stage(world: Node3D, options: Dictionary) -> void:
	if screens.is_empty():
		return
	var screen = find(str(options.get("screen-id", ""))) if options.has("screen-id") else null
	if screen == null:
		screen = screens[0]
	var how := str(options.get("screen", "use"))
	# With vsync, a window the compositor never shows (agents' renders go to a hidden workspace) waits on every frame.
	DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
	var from := Vector3(0.9, -0.25, 3.2)
	if options.has("screen-from"):
		var parts := str(options["screen-from"]).split(",")
		from = Vector3(float(parts[0]), float(parts[1]), float(parts[2]))
	var seating = world.get("seating")
	var chair: Node3D = _seat_for(seating, screen, options) if how == "seated" else null
	var sitting := how == "seat" or (how == "seated" and chair == null)
	var spot: Vector3 = screen.use_spot.global_position if (how == "use" and not options.has("screen-from")) or sitting else screen.global_transform * Vector3(from.x, -screen.floor_below, from.z)
	world.player.teleport_to(spot + Vector3(0, 0.05, 0), screen.global_position)
	if chair != null:
		seating.sit_now(chair)
	if how == "look":
		var eye: Vector3 = screen.global_transform * Vector3(from.x, from.y, from.z)
		world.player.camera.rotation.x = atan2((screen.global_position - eye).y, Vector2(screen.global_position.x - eye.x, screen.global_position.z - eye.z).length())
	await world.get_tree().create_timer(0.3).timeout
	if sitting:
		# The eye where a seated body's would be (at `--screen-from`), looking at the screen; the player's own eye
		# stays out of it.
		world.player.set_process(false)
		world.player.camera.global_transform = screen.seated_view(screen.global_transform * from)
		if how == "seat" and world.get("ui") != null and world.ui.has_method("set_photo_mode"):
			world.ui.set_photo_mode(true)
	# An agent screen has a page only once the server has said where its pages are (scripts/browser/agent_screen.gd).
	if screen.get("target") != null:
		var known := Time.get_ticks_msec() + 15000
		while str(screen.target) == "" and Time.get_ticks_msec() < known:
			await world.get_tree().process_frame
	if not screen.wake():
		return
	if how == "use":
		world.screen_use.enter(screen)
	elif how == "seated":
		# Used from the seat: the eye stays the seat's, the head turned to the glass and the view narrowed onto it.
		world.screen_use.enter(screen, true)
	var view = screen.current()
	if options.has("screen-url") and view != null:
		await world.get_tree().create_timer(0.5).timeout
		view.navigate(str(options["screen-url"]))
	var deadline := Time.get_ticks_msec() + 20000
	while Time.get_ticks_msec() < deadline and (view == null or not view.has_frame() or view.is_loading()):
		await world.get_tree().process_frame
		view = screen.current()
	deadline = Time.get_ticks_msec() + 3000
	while Time.get_ticks_msec() < deadline and world.screen_use.easing():
		await world.get_tree().process_frame
	# `--screen-full`: in use, the page fills the window (F11), at the window's own pixels.
	if options.has("screen-full") and world.screen_use.in_use():
		world.screen_use.set_fullscreen(true)
		deadline = Time.get_ticks_msec() + 10000
		view = screen.current()
		while Time.get_ticks_msec() < deadline and view != null and view.get_frame_size() == screen.resolution:
			await world.get_tree().process_frame
		await world.get_tree().create_timer(1.0).timeout
