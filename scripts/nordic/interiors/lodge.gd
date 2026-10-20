extends Node3D
## Your lodge, furnished (assets/nordic/buildings/lodge.glb; 03_lodge_deck.jpg through the glass): a calm Nordic living
## room in oak, wool, linen and concrete, its furniture the Blender props (assets/nordic/props/). By the fireplace a
## deep sofa, an armchair and a leather lounge chair round a low table on a wool rug, a fire with a real fire light;
## a long oak dining table and six chairs under a pendant; behind it the kitchen, a counter on the inner wall and a
## block with a sink and three stools; facing the live window a dark sofa, a lounge chair and an armchair, a bookcase;
## in the back wing a reading corner, a long cushioned bench under the ribbon window and a low bookcase. Olive trees
## and plants by the glass, floor and table lamps with their own soft light, warm pendants at the shell's Lamp_
## markers. The light is the reference's: grey concrete, pale oak and dark accents in the overcast's cool light from
## the glass, the lamps and the fire warm pools in it (daylight()).
##
## The live window (ART_DIRECTION, Screens): the shell's `WindowScreen` shows what a camera sees of another place in the
## world, Builder's benches by default, through a SubViewport at a modest resolution. It renders only while the
## `viewer` (the player) is in or near the lodge and its screen could be on screen (scripts/nordic/budget.gd);
## otherwise it costs nothing and keeps its last picture. The world
## points it with watch(node) (a node with window_view(), such as Builder's hall's interior, or any node to look at)
## or set_window_view(transform). It shows only what is really there: a camera, never a picture of work.
const Kit = preload("res://scripts/nordic/interiors/interior_kit.gd")
const InteriorMesh = preload("res://scripts/nordic/interiors/interior_mesh.gd")
const Books = preload("res://scripts/nordic/interiors/books.gd")
const FIRE_SHADER := preload("res://shaders/nordic_fire.gdshader")
const Fire = preload("res://scripts/nordic/interiors/fire.gd")
const Budget = preload("res://scripts/nordic/budget.gd")
## The private wing: the owner's home base, its living room and office (DECISIONS 103).
const HomeWing = preload("res://scripts/nordic/interiors/home_wing.gd")

## The live window's picture (5:3, the screen's 3 x 1.8 m).
@export var window_size := Vector2i(640, 384)
## Who must be near for the window to render: the player. Null renders nothing.
var viewer: Node3D
## Whether the window is live: its viewer near (it then renders while its screen could be seen).
var live := false
## While its screen is small in the picture (seen through the glass from the deck or the boardwalk), the window draws
## every second or third frame, not every frame (DECISIONS 124): a whole second scene for a picture a hundred pixels
## high, where 20 or 30 frames a second of a few idling bodies can't be told from 60. Full rate once the screen fills
## THROTTLE_UNTIL of the picture's height or more. `throttle` false draws every frame (tools/budget_probe.gd's A/B).
static var throttle := true
const THROTTLE_UNTIL := 0.25
const THIRD_UNDER := 0.08
## Every how many frames it draws now (1: every frame), and the count toward the next.
var every := 1
var _tick := 0
var _drawing := false
## "In or near the lodge": this rectangle of its floor plan (x, z in its frame: the house, its deck and stairs, a few
## metres round).
const NEAR := Rect2(-20.0, -22.0, 42.0, 38.0)

const CEILING := 3.2
const LAMPS := [Vector3(-6.5, 2.6, -4.0), Vector3(-0.5, 2.6, -4.5), Vector3(5.0, 2.6, -4.0), Vector3(10.0, 2.6, -3.5), Vector3(-7.5, 2.6, 4.0)]
const FIRE := Vector3(-8.9, 0.45, -0.85)
## The fire's light: a warm pool by the hearth, breathing with the flames.
const FIRE_ENERGY := 1.15
## The screen (when there is no shell to show it on): a 3 x 1.8 m quad at (4.5, 1.65, 0.1) facing -Z.
const SCREEN_CENTRE := Vector3(4.5, 1.65, 0.1)

var shell_root: Node3D
var view: SubViewport
var camera: Camera3D
var screen: MeshInstance3D
var fire_light: OmniLight3D
## The fire's glow up the concrete over the hearth (Fire.glow()).
var fire_glow: SpotLight3D
var clock := 0.0
var triangles := 0
## The Blender props furnishing it (assets/nordic/props/), by name: how many of each.
var props_used := {}
## Furniture colliders [centre, size, yaw] (Kit.colliders), the props' own boxes among them.
var boxes := []
## The private wing's furnishings (scripts/nordic/interiors/home_wing.gd).
var wing: Node3D

func _ready() -> void:
	shell_root = Kit.shell(self)
	Kit.dress_shell(shell_root)
	var m := InteriorMesh.new()
	fireside(m)
	dining_and_kitchen(m)
	window_corner(m)
	back_wing(m)
	triangles += m.triangles()
	props_used = m.props_used
	m.commit(self, "Furniture")
	Kit.prop_lights(self, m)
	var fixtures := InteriorMesh.new()
	lamps(fixtures)
	triangles += fixtures.triangles()
	# The lamps' own shades cast no shadows: a pendant's shade would print a hard disc on the ceiling.
	fixtures.commit(self, "Lamps", false)
	fire()
	daylight()
	window()
	wing = HomeWing.new()
	wing.name = "HomeWing"
	add_child(wing)
	boxes.append_array([
		[Vector3(4.5, 0.21, -0.24), Vector3(3.8, 0.42, 0.42), 0.0],       # the sideboard under the window
		[Vector3(-7.5, 0.21, 7.45), Vector3(5.4, 0.42, 0.5), 0.0],        # the window bench
		[Vector3(-11.5, 0.6, 4.0), Vector3(0.36, 1.2, 5.0), 0.0],         # the low bookcase
	])
	Kit.colliders(self, boxes)

func _process(delta: float) -> void:
	clock += delta
	# The fire's light breathes with the flames (the shader's own breath on the world's clock, Fire.flicker()): ambient
	# motion, like the water outside.
	if fire_light:
		var breath := Fire.now()
		fire_light.light_energy = FIRE_ENERGY * breath
		fire_glow.light_energy = float(fire_glow.get_meta("energy")) * breath * breath
	live = viewer_near()
	# Live, it draws only while its screen could be on screen (Budget.in_view): a whole second scene, shadows and
	# all (about 1 ms of GPU a frame at 2560 by 1440), for a picture no one can see; and while the screen is small in
	# the picture, only every second or third frame.
	var draw := live and screen_in_view()
	if draw and not _drawing:
		camera.environment = window_environment()
	_drawing = draw
	every = rate(Budget.camera(self)) if draw else 1
	var wanted := SubViewport.UPDATE_DISABLED
	if draw and every == 1:
		wanted = SubViewport.UPDATE_ALWAYS
	elif draw:
		_tick = (_tick + 1) % every
		wanted = SubViewport.UPDATE_ONCE if _tick == 0 else SubViewport.UPDATE_DISABLED
	if view.render_target_update_mode != wanted or wanted == SubViewport.UPDATE_ONCE:
		view.render_target_update_mode = wanted

## The world's light for the window's small picture, without what costs most and shows least at 640 x 384: global
## illumination, screen-space reflections and light, volumetric fog. Taken afresh each time the window starts
## rendering, so it follows the world's light and quality; null (the world's own) when there is none.
func window_environment() -> Environment:
	var world := view.find_world_3d()
	if world == null or world.environment == null:
		return null
	var lighter := world.environment.duplicate() as Environment
	lighter.sdfgi_enabled = false
	lighter.ssr_enabled = false
	lighter.ssil_enabled = false
	lighter.volumetric_fog_enabled = false
	return lighter

# ---- the live window ----------------------------------------------------------------------------------------------

## Whether the viewer is in or near the lodge (so the window is worth rendering).
func viewer_near() -> bool:
	if viewer == null or not is_instance_valid(viewer) or not viewer.is_inside_tree() or not is_inside_tree():
		return false
	# A tool that draws the world from a camera of its own (Budget.eye: tools/bench.gd, tools/shot.gd) stands where
	# the viewer would.
	var at := Budget.eye.global_position if is_instance_valid(Budget.eye) and Budget.eye.is_inside_tree() else viewer.global_position
	var local := global_transform.affine_inverse() * at
	return NEAR.has_point(Vector2(local.x, local.z))

## Whether the window is live (the viewer near): it then draws whenever its screen could be seen.
func rendering() -> bool:
	return live

## Whether the window's screen could be on the screen of the camera the world is seen from (Budget.camera()).
## Its picture is drawn on the screen's front only (the material culls back faces), so from behind the screen's plane
## it cannot be seen at all, wherever the camera turns.
func screen_in_view() -> bool:
	if screen == null or not screen.is_inside_tree():
		return true
	var eye := Budget.camera(self)
	if eye == null:
		return true
	if _screen_facing != Vector3.ZERO:
		var middle := screen.global_transform * screen.get_aabb().get_center()
		var facing := (screen.global_transform.basis * _screen_facing).normalized()
		if facing.dot(eye.global_position - middle) < -0.5:
			return false
	return Budget.in_view(eye, screen.global_transform * screen.get_aabb())

## Every how many frames the window draws for the eye `eye` (see `throttle`): 1 while its screen is THROTTLE_UNTIL of
## the picture's height or more (or can't be measured), 2 down to THIRD_UNDER, 3 below that.
func rate(eye: Camera3D) -> int:
	var share := screen_share(eye)
	if not throttle or share >= THROTTLE_UNTIL:
		return 1
	return 2 if share >= THIRD_UNDER else 3

## How much of `eye`'s picture the screen spans: its box's larger side on the screen over the picture's height (1 when
## it can't be told: no camera, or a corner behind the eye).
func screen_share(eye: Camera3D) -> float:
	if eye == null or screen == null or not screen.is_inside_tree() or not eye.is_inside_tree():
		return 1.0
	var box := screen.global_transform * screen.get_aabb()
	var low := Vector2(INF, INF)
	var high := -low
	for index in 8:
		var corner := box.get_endpoint(index)
		if eye.is_position_behind(corner):
			return 1.0
		var at := eye.unproject_position(corner)
		low = low.min(at)
		high = high.max(at)
	var viewport := eye.get_viewport()
	var height := float((viewport as SubViewport).size.y) if viewport is SubViewport else viewport.get_visible_rect().size.y
	return maxf(high.x - low.x, high.y - low.y) / height if height > 0.0 else 1.0

## The way the screen's picture faces, in the screen's own frame: its mesh's normal (zero when it can't be read).
var _screen_facing := Vector3.ZERO

func _read_screen_facing() -> void:
	if screen == null or screen.mesh == null or screen.mesh.get_surface_count() == 0:
		return
	var arrays := screen.mesh.surface_get_arrays(0)
	if arrays.size() > Mesh.ARRAY_NORMAL and arrays[Mesh.ARRAY_NORMAL] is PackedVector3Array:
		var normals: PackedVector3Array = arrays[Mesh.ARRAY_NORMAL]
		var sum := Vector3.ZERO
		for normal in normals:
			sum += normal
		if sum.length() > 0.5 * normals.size():
			_screen_facing = sum.normalized()

## Points the window: a node with window_view() (Builder's hall's interior: its benches), else a view of the node
## itself from a few metres off, level with it.
func watch(target: Node3D) -> void:
	if target.has_method("window_view"):
		set_window_view(target.window_view())
		return
	var at := target.global_position
	var eye := at + Vector3(0, 2.2, 5.0)
	set_window_view(Transform3D(Basis.looking_at(at - eye, Vector3.UP), eye))

## Points the window's camera: a transform in the world (the camera looks down its -Z).
func set_window_view(xform: Transform3D, fov := 52.0) -> void:
	camera.transform = xform   # under the SubViewport, its transform is the world's
	camera.fov = fov

func window() -> void:
	view = SubViewport.new()
	view.name = "WindowView"
	view.size = window_size
	view.render_target_update_mode = SubViewport.UPDATE_DISABLED
	view.render_target_clear_mode = SubViewport.CLEAR_MODE_ALWAYS
	view.msaa_3d = Viewport.MSAA_DISABLED
	view.screen_space_aa = Viewport.SCREEN_SPACE_AA_FXAA
	view.positional_shadow_atlas_size = 1024
	view.audio_listener_enable_3d = false
	view.gui_disable_input = true
	add_child(view)
	camera = Camera3D.new()
	camera.name = "WindowCamera"
	camera.fov = 52.0
	camera.near = 0.1
	camera.far = 600.0
	camera.current = true
	view.add_child(camera)
	var picture := StandardMaterial3D.new()
	picture.resource_name = "live_window"
	picture.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	picture.albedo_texture = view.get_texture()
	picture.albedo_color = Color(0.92, 0.92, 0.92)
	screen = shell_root.find_child("WindowScreen", true, false) as MeshInstance3D if shell_root else null
	if screen == null:
		# No shell: a screen of the same size and place, so the interior works on its own.
		screen = MeshInstance3D.new()
		screen.name = "WindowScreen"
		var quad := QuadMesh.new()
		quad.size = Vector2(3.0, 1.8)
		screen.mesh = quad
		screen.position = SCREEN_CENTRE
		screen.rotation.y = PI
		add_child(screen)
	screen.material_override = picture
	_read_screen_facing()

# ---- the room -------------------------------------------------------------------------------------------------------

## Places a prop (Kit.place_prop) facing `towards` (a point) or turned `yaw`, its collider into `boxes`.
func put(m: RefCounted, prop: String, at: Vector3, yaw := 0.0, solid := true) -> void:
	Kit.place_prop(m, boxes, prop, at, yaw, solid)

func facing(m: RefCounted, prop: String, at: Vector3, towards: Vector3, solid := true) -> void:
	Kit.place_prop(m, boxes, prop, at, Kit.yaw_towards(at, towards), solid)

## By the fire: a deep sofa with its back to the glass, a low table, an armchair and a leather lounge chair turned to
## the fire, all on a wool rug; a floor lamp behind the sofa, an olive tree in the corner by the glass.
func fireside(m: RefCounted) -> void:
	put(m, "rug", Vector3(-9.0, 0.0, -3.5), 0.0, false)
	put(m, "sofa", Vector3(-9.0, 0.0, -4.55), PI)
	put(m, "coffee_table", Vector3(-9.0, 0.0, -3.2))
	put(m, "book_stack", Vector3(-9.35, 0.36, -3.22), 0.2, false)
	put(m, "bowl", Vector3(-8.55, 0.36, -3.12), 0.0, false)
	facing(m, "armchair", Vector3(-6.75, 0.0, -3.35), Vector3(-9.0, 0.0, -2.2))
	facing(m, "lounge_chair", Vector3(-11.05, 0.0, -2.65), Vector3(-8.6, 0.0, -3.4))
	put(m, "floor_lamp", Vector3(-10.85, 0.0, -5.35))
	put(m, "plant_tree", Vector3(-11.0, 0.0, -7.2), 0.6)
	# A chair by the glass, turned to the skerries, a small table and a book beside it.
	facing(m, "lounge_chair", Vector3(-4.7, 0.0, -6.95), Vector3(-3.6, 0.0, -12.0))
	put(m, "side_table", Vector3(-5.45, 0.0, -7.05))
	put(m, "book_stack", Vector3(-5.45, 0.49, -7.05), 0.7, false)
	# Split birch stacked in the hearth bench's end.
	var rng := RandomNumberGenerator.new()
	rng.seed = 12
	for row in 3:
		for k in 5 - row:
			var base := Vector3(-10.85 + k * 0.12 + row * 0.06, 0.42 + 0.06 + row * 0.11, -1.35)
			m.cylinder("oak_pale", Vector3.ZERO, 0.055, 0.42, 7, Transform3D(Basis(Vector3.RIGHT, PI / 2).rotated(Vector3.UP, rng.randf_range(-0.05, 0.05)), base + Vector3(0, 0, -0.21)))

## The dining table under the second pendant, six chairs; the kitchen behind it: a long counter against the inner wall
## (a hob, an open shelf of jars and plates) and a block with a sink facing it, three stools on its dining side.
func dining_and_kitchen(m: RefCounted) -> void:
	put(m, "dining_table", Vector3(-0.6, 0.0, -5.2))
	for x in [-1.4, -0.6, 0.2]:
		put(m, "dining_chair", Vector3(x, 0.0, -6.03), PI)
		put(m, "dining_chair", Vector3(x, 0.0, -4.37), 0.0)
	# The vase at the west end.
	put(m, "vase_branches", Vector3(-1.48, 0.74, -5.2), 0.0, false)
	put(m, "kitchen_counter", Vector3(-1.0, 0.0, -0.31))
	put(m, "kitchen_island", Vector3(-1.0, 0.0, -2.6), PI)
	for x in [-1.8, -1.0, -0.2]:
		put(m, "bar_stool", Vector3(x, 0.0, -3.38))

## Facing the live window: a dark sofa turned to the screen, a low table, a leather lounge chair and an armchair on a
## rug; a floor lamp, a lamp on the sideboard under the window, a bookcase on the inner wall with a trailing plant on
## it, an olive tree by the east glass.
func window_corner(m: RefCounted) -> void:
	var screen := Vector3(4.5, 0.0, 0.1)
	put(m, "rug", Vector3(6.9, 0.0, -3.25), 0.0, false)
	facing(m, "sofa_dark", Vector3(7.1, 0.0, -4.1), screen)
	var table_at := Vector3(6.25, 0.0, -2.65)
	put(m, "coffee_table", table_at, Kit.yaw_towards(Vector3(7.1, 0.0, -4.1), screen))
	put(m, "book_stack", table_at + Vector3(0.3, 0.36, 0.05), -0.4, false)
	facing(m, "lounge_chair", Vector3(9.45, 0.0, -2.5), screen)
	# (Off the way from the front door to the east door, which it stood square in: walkers came round it and turned
	# back into the doorway in an S, DECISIONS 183.)
	facing(m, "armchair", Vector3(9.1, 0.0, -3.8), Vector3(6.5, 0.0, -2.6))
	put(m, "floor_lamp", Vector3(10.65, 0.0, -1.55))
	put(m, "plant_tree", Vector3(11.15, 0.0, -7.2), 2.2)
	# The sideboard under the window: oak, doors, a ceramic jug, a lamp and a few books.
	m.box("oak", Vector3(2.6, 0.06, -0.45), Vector3(6.4, 0.42, -0.04))
	m.box("steel", Vector3(2.7, 0.0, -0.4), Vector3(6.3, 0.06, -0.1))
	for k in range(1, 4):
		var x := 2.6 + 3.8 * k / 4.0
		m.box("soot", Vector3(x - 0.004, 0.08, -0.452), Vector3(x + 0.004, 0.4, -0.45))
	m.cylinder("ceramic", Vector3(2.95, 0.42, -0.25), 0.08, 0.26, 14, Transform3D.IDENTITY, true, false, 0.05)
	put(m, "table_lamp", Vector3(6.05, 0.42, -0.24), 0.0, false)
	var rng := RandomNumberGenerator.new()
	rng.seed = 4
	Books.row(m, Transform3D(Basis.IDENTITY, Vector3(5.2, 0.42, -0.4)), 0.6, 0.3, 0.22, rng, 1.0, true)
	put(m, "bookshelf", Vector3(7.35, 0.0, -0.19))
	put(m, "plant_pot", Vector3(8.0, 2.2, -0.15), 0.3, false)
	put(m, "plant_floor", Vector3(11.35, 0.0, -0.55), 0.8)

## The back wing: a reading corner on a rug (a lounge chair and an armchair round a small round table, a floor lamp),
## the long cushioned bench under the ribbon window, a low bookcase along the west wall, a plant by the courtyard glass.
func back_wing(m: RefCounted) -> void:
	put(m, "rug", Vector3(-7.7, 0.0, 4.0), PI / 2, false)
	facing(m, "lounge_chair", Vector3(-9.55, 0.0, 3.45), Vector3(-7.6, 0.0, 4.4))
	facing(m, "armchair", Vector3(-6.25, 0.0, 4.15), Vector3(-7.9, 0.0, 4.2))
	put(m, "side_table", Vector3(-7.9, 0.0, 4.55))
	put(m, "book_stack", Vector3(-7.95, 0.49, 4.55), 0.5, false)
	put(m, "floor_lamp", Vector3(-10.6, 0.0, 2.55))
	put(m, "plant_floor", Vector3(-3.75, 0.0, 6.95), 2.0)
	# The long cushioned bench under the ribbon window.
	m.box("oak", Vector3(-10.2, 0.0, 7.2), Vector3(-4.8, 0.32, 7.7))
	m.box("linen", Vector3(-10.15, 0.32, 7.22), Vector3(-4.85, 0.42, 7.68))
	for x in [-9.6, -8.3, -6.0]:
		m.box("linen_dark", Vector3(x, 0.42, 7.5), Vector3(x + 0.5, 0.82, 7.66), Transform3D.IDENTITY)
		# A seat at each cushion (scripts/seating/seat_spots.gd), the hips a little ahead of it, facing the room.
		m.seat("window_bench", Transform3D(Basis.IDENTITY, Vector3(x + 0.25, 0.0, 7.38)))
	put(m, "book_stack", Vector3(-5.3, 0.42, 7.42), -0.3, false)
	# A low bookcase along the west wall.
	var x0 := -11.7
	var x1 := -11.36
	m.box("oak", Vector3(x0, 0.0, 1.5), Vector3(x1, 0.04, 6.5))
	m.box("oak", Vector3(x0, 1.16, 1.5), Vector3(x1, 1.2, 6.5))
	for z in [1.5, 2.75, 4.0, 5.25, 6.46]:
		m.box("oak", Vector3(x0, 0.04, z), Vector3(x1, 1.16, z + 0.04))
	m.box("oak", Vector3(x0, 0.58, 1.5), Vector3(x1, 0.61, 6.5))
	var rng := RandomNumberGenerator.new()
	rng.seed = 9
	var turn := Basis(Vector3.UP, -PI / 2)   # spines facing +X, into the room
	for z in [1.54, 2.79, 4.04, 5.29]:
		for y in [0.04, 0.61]:
			Books.row(m, Transform3D(turn, Vector3(x1 - 0.005, y, z)), 1.17, 0.54, 0.3, rng, 0.92, true)
	put(m, "vase_branches", Vector3(-11.53, 1.2, 2.2), 0.0, false)
	put(m, "plant_pot", Vector3(-11.53, 1.2, 5.6), 1.0, false)

## Pendants at the shell's Lamp_ markers: a black dome on a cord, warm light under it.
func lamps(m: RefCounted) -> void:
	var points := Kit.lamp_points(self, shell_root, LAMPS)
	# The first five are the main room's and the back wing's; the private wing hangs its own at the rest.
	for index in mini(points.size(), LAMPS.size()):
		var at: Vector3 = points[index]
		m.box("steel", Vector3(at.x - 0.004, at.y + 0.2, at.z - 0.004), Vector3(at.x + 0.004, CEILING, at.z + 0.004))
		m.cylinder("steel", at + Vector3(0, 0.14, 0), 0.05, 0.08, 14)
		m.cylinder("steel", at, 0.24, 0.15, 24, Transform3D.IDENTITY, false, false, 0.05)
		m.ring("light", at + Vector3(0, 0.02, 0), 0.2, 0.0, 20, Transform3D.IDENTITY, Vector3.DOWN)
		Kit.pendant(self, "RoomLight_%d" % (index + 1), at - Vector3(0, 0.05, 0), 2.6, 6.5, index == 1 or index == 2)

## The room's light besides its lamps: the overcast sky's cool light in through the front and east glass, the back
## wing's ribbon window and its courtyard glass (Kit.window_fill(), from just inside each, so nothing outside is lit
## by it); the building's own lights at the Lamp_ markers as a soft neutral fill; and reflections of the room for the
## oak floor and the glass, one for each wing.
func daylight() -> void:
	for x in [-8.6, -2.6, 3.4, 9.2]:
		Kit.window_fill(self, "WindowFill_front_%d" % int(x + 20.0), Vector3(x, 3.0, -7.75), Vector3(x, 0.0, -1.0), 1.1, 11.0, 70.0)
	Kit.window_fill(self, "WindowFill_east", Vector3(11.75, 3.0, -4.0), Vector3(4.0, 0.0, -4.0), 0.9, 11.0, 70.0)
	Kit.window_fill(self, "WindowFill_ribbon", Vector3(-7.5, 3.0, 7.45), Vector3(-7.5, 0.0, 2.0), 0.4, 9.0, 65.0)
	Kit.window_fill(self, "WindowFill_courtyard", Vector3(-3.3, 3.0, 4.3), Vector3(-9.5, 0.0, 4.3), 0.45, 9.0, 65.0)
	Kit.building_lights(self, 0.6, Kit.NEUTRAL)
	Kit.reflections(self, AABB(Vector3(-11.7, 0.0, -7.95), Vector3(23.7, CEILING, 7.95)), Vector3(0.0, 1.5, -4.0))
	var wing := Kit.reflections(self, AABB(Vector3(-11.7, 0.0, 0.3), Vector3(8.6, CEILING, 7.4)), Vector3(-7.5, 1.5, 4.0))
	wing.name = "WingReflections"

## A fire in the fireplace: birch logs on the firebox floor, embers, flames, and a warm light that breathes with them.
func fire() -> void:
	var at := Kit.marker(self, shell_root, "Marker_Fire", Transform3D(Basis.IDENTITY, FIRE)).origin
	var m := InteriorMesh.new()
	for k in 3:
		var log_at := at + Vector3(-0.32 + k * 0.05, 0.06 + (0.08 if k == 1 else 0.0), -0.08 + k * 0.08)
		var lie := Basis(Vector3.FORWARD, PI / 2).rotated(Vector3.UP, -0.25 + k * 0.25)
		m.cylinder("oak_pale", Vector3(0, -0.32, 0), 0.055, 0.64, 9, Transform3D(lie, log_at + Vector3(0.3, 0, 0)))
	m.box("ember", at + Vector3(-0.4, 0.0, -0.18), at + Vector3(0.4, 0.03, 0.18))
	m.commit(self, "Hearth", true, {"ember": Kit.emissive(Color(1.0, 0.35, 0.08), 1.6, Color(0.1, 0.03, 0.01))})
	# Flames of every size over the logs, each licking up and dying back on its own beat (five motions among seven
	# tongues, the tall ones in the middle), so they never move or stand as one.
	var flames := InteriorMesh.new()
	var rng := RandomNumberGenerator.new()
	rng.seed = 2
	for k in 7:
		var middle := 1.0 - absf(float(k) - 3.0) / 3.5
		var w := rng.randf_range(0.2, 0.4)
		var h := rng.randf_range(0.3, 0.45) + 0.25 * middle
		var turn := Basis(Vector3.UP, rng.randf_range(-1.2, 1.2))
		var base := at + Vector3(-0.27 + 0.09 * k + rng.randf_range(-0.04, 0.04), 0.04, rng.randf_range(-0.08, 0.08))
		flames.face("flame%d" % (k % 5), Vector3(-w * 0.5, 0, 0), Vector3(w, 0, 0), Vector3(0, h, 0), Transform3D(turn, base), Color.WHITE, true)
	var materials := {}
	for k in 5:
		var flame := ShaderMaterial.new()
		flame.shader = FIRE_SHADER
		flame.set_shader_parameter("seed", float(k) * 1.37)
		materials["flame%d" % k] = flame
	flames.commit(self, "Flames", false, materials)
	fire_light = Kit.lamp(self, "FireLight", at + Vector3(0, 0.35, -0.45), FIRE_ENERGY, 6.0, true, Color(1.0, 0.6, 0.32))
	fire_glow = Fire.glow(self, at, 1.4, 2.4, 0.45)
