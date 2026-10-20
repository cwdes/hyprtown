extends SceneTree
## The nameplates (scripts/nameplate.gd): a size in the world, so the plate shrinks with the distance like the
## character beside it, between a bound up close (the name's em never drawn taller than MAX_EM_SHARE of the window) and a
## floor (never under MIN_EM_PX pixels), and a fade-out; one line tall, the state after the name; a spoken line over it.
##   godot --headless --path . --script tests/nameplate_test.gd
const Wait = preload("res://tests/wait.gd")
const Nameplate = preload("res://scripts/nameplate.gd")
const Proximity = preload("res://scripts/proximity.gd")
var finished := false

## Stands in for the interface: who the user is talking to.
class Talking:
	var id := ""
	func talking_to() -> String:
		return id

func _initialize() -> void:
	run.call_deferred()

func run() -> void:
	var camera := Camera3D.new()
	camera.fov = 75.0
	root.add_child(camera)
	camera.make_current()
	var plate := Nameplate.new()
	plate.set_lines("Genesis", "working", Color.WHITE, "Reading a file")
	root.add_child(plate)
	await process_frame
	var height := 1080.0
	var half := tan(deg_to_rad(75.0) * 0.5)

	# The size in the world: the name's em is NAME_EM metres, and the plate is at scale 1 between its bounds.
	assert(absf(Nameplate.NAME_EM - 0.17) < 0.05, "The name's em is a head-sized fraction of a person, in metres.")
	assert(absf(Nameplate.PIXEL * Nameplate.NAME_SIZE - Nameplate.NAME_EM) < 0.0001, "PIXEL is the em over the font size.")
	plate.global_position = Vector3(0, 0, -9.0)
	plate._process(0.0)
	assert(is_equal_approx(plate.global_transform.basis.get_scale().x, 1.0), "At 9 m it is its world size.")

	# Up close it is never drawn taller than MAX_EM_SHARE of the window (it once ran off the top of the screen): the node shrinks.
	var bound := Nameplate.MAX_EM_SHARE * height
	for distance in [1.0, 2.0, 3.0, 5.0]:
		assert(absf(Nameplate.em_pixels(distance, half, height) - bound) < 0.01, "At %s m the em sits on the bound: %f px." % [distance, Nameplate.em_pixels(distance, half, height)])
	plate.global_position = Vector3(0, 0, -2.0)
	plate._process(0.0)
	assert(plate.global_transform.basis.get_scale().x < 0.5, "At 2 m the node itself is scaled down to the bound.")
	assert(bound > 1.5 * Nameplate.MIN_EM_PX and bound < 30.0, "The bound sits well over the floor and is modest: %f px." % bound)

	# Beyond the bound it gets smaller with the distance down to the floor, and never grows as you step back.
	var last := INF
	for distance in [1.0, 3.0, 6.0, 8.0, 10.0, 12.0, 20.0]:
		var px: float = Nameplate.em_pixels(distance, half, height)
		assert(px <= last + 0.001, "The name's em never grows as you step back, at %s m (%f px, last %f)." % [distance, px, last])
		last = px
	assert(Nameplate.em_pixels(8.0, half, height) > 1.15 * Nameplate.em_pixels(10.0, half, height), "Between the bounds farther looks smaller.")

	# The floor: never under MIN_EM_PX, and no bigger than needed for it.
	for distance in [15.0, 20.0, 30.0, 45.0]:
		var px: float = Nameplate.em_pixels(distance, half, height)
		assert(absf(px - Nameplate.MIN_EM_PX) < 0.01, "At %s m the em sits on the floor: %f px." % [distance, px])
	assert(Nameplate.MIN_EM_PX >= 8.0 and Nameplate.MIN_EM_PX <= 14.0, "The floor is a gentle one.")
	plate.global_position = Vector3(0, 0, -25.0)
	plate._process(0.0)
	assert(is_equal_approx(plate.global_transform.basis.get_scale().x, Nameplate.scale_for(25.0, half, root.get_visible_rect().size.y)), "The node itself is scaled to the floor at 25 m.")

	# The fade: whole before fade_start, thinner after, gone by fade_end; the plate then hides.
	# With the proximity zones (scripts/proximity.gd): whole in the notice zone, gone by twice its reach.
	assert(is_equal_approx(plate.fade_start, Proximity.NOTICE_RANGE) and plate.fade_end <= 30.0 and plate.fade_start < plate.fade_end, "Whole within the notice zone, gone by 30 m.")
	plate.global_position = Vector3(0, 0, -(plate.fade_start - 1.0))
	plate._process(0.0)
	assert(plate.visible and is_equal_approx(plate._alpha, 1.0), "Whole inside the fade.")
	plate.global_position = Vector3(0, 0, -(plate.fade_start + plate.fade_end) * 0.5)
	plate._process(0.0)
	assert(plate.visible and plate._alpha > 0.3 and plate._alpha < 0.7, "Half faded half way: %f." % plate._alpha)
	plate.global_position = Vector3(0, 0, -(plate.fade_end + 1.0))
	plate._process(0.0)
	assert(not plate.visible, "Hidden past fade_end.")
	# Quiet while you talk with its agent: dimmed, not hidden; back when you are done.
	plate.owner_id = "builder"
	var talking := Talking.new()
	talking.id = "builder"
	Nameplate.talking = weakref(talking)
	plate.global_position = Vector3(0, 0, -5.0)
	plate._process(0.0)
	assert(plate.visible and absf(plate._alpha - Nameplate.QUIET) < 0.01, "Quiet while its agent's window is open: %f." % plate._alpha)
	talking.id = ""
	plate._process(0.0)
	assert(is_equal_approx(plate._alpha, 1.0), "Whole again once the window closes.")
	Nameplate.talking = null

	# One line: the state after the name, the plate about a line of capitals tall (it was two lines, 0.45 m).
	plate.set_lines("Mason", "needs you", Color.ORANGE)
	assert(plate.text == "Mason · needs you", plate.text)
	var status: Label3D = plate.get_node("Status")
	var title: Label3D = plate.get_node("Name")
	assert(is_equal_approx(status.position.y, title.position.y) and status.position.x > title.position.x, "The state follows the name on its line.")
	var back: QuadMesh = (plate.get_node("Back") as MeshInstance3D).mesh
	assert(back.size.y < 0.25 and back.size.y > Nameplate.NAME_EM * Nameplate.CAP, "A line tall: %f m." % back.size.y)
	# A spoken line over the plate, at its scale; the card waits while it shows.
	plate.set_ask("Can do\n· Remember things you tell it", true)
	plate.say("Mason finished “Darker computer room”")
	plate._process(0.0)
	var said: Label3D = plate.find_child("ThreadLine", false, false)
	assert(said.visible and said.position.y > back.size.y and not plate.get_node("Ask").visible, "The line over the plate, the card waiting.")
	plate.say("")
	plate._process(0.0)
	assert(not said.visible and plate.get_node("Ask").visible, "Said, then the card again.")

	finished = true
	Wait.done(self, "PASS: nameplates keep a world size between a bound up close and a pixel floor far off, fade out by 30 m with the proximity zones, go quiet while you talk with their agent, read one line, and carry a spoken line over them")
