extends Control
## A small map on the "?" sheet (usability finding 6): the world from above, north up, with a dot for each stop on the
## bar (Home, Genesis, Builder, the Mailman, and anyone created since, where they live), "you" as an arrow pointing the
## way you look, and Genesis' dot beside you while it walks with you. Click a dot (or Tab to it and press Enter) to
## travel there, as the bar does. Drawn from where things are in the world, nothing else; travelling grants nothing.
##   Map (this) > Stop0..n (Button, one per stop, over its dot)
const Tokens = preload("res://scripts/ui/tokens.gd")
const DOT := 9.0
const PAD := 26.0
const HEIGHT := 190.0

var world: Node3D
## [{label, at (Vector3), stop}] and the area they span (x, z).
var stops: Array[Dictionary] = []
var area := Rect2()

func setup(owner_world: Node3D) -> void:
	world = owner_world
	name = "Map"
	custom_minimum_size = Vector2(0, HEIGHT)
	size_flags_horizontal = Control.SIZE_EXPAND_FILL
	clip_contents = true
	accessibility_name = "Map: where everyone lives, and you"
	var list: Array[Dictionary] = world.travel_stops()
	for index in list.size():
		var stop: Dictionary = list[index]
		var at := point_of(stop)
		if at == Vector3.INF:
			continue
		stops.append({"label": str(stop["label"]), "at": at, "stop": index})
		var button := Button.new()
		button.name = "Stop%d" % index
		button.flat = true
		button.theme_type_variation = "Ghost"
		button.tooltip_text = str(stop["tooltip"])
		button.accessibility_name = "Travel to " + str(stop["label"])
		button.custom_minimum_size = Vector2(DOT * 2.6, DOT * 2.6)
		button.pressed.connect(world.travel.bind(index))
		add_child(button)
	var points := stops.map(func(entry): return Vector2(entry["at"].x, entry["at"].z))
	points.append(Vector2(world.player.global_position.x, world.player.global_position.z))
	area = Rect2(points[0], Vector2.ZERO)
	for point in points:
		area = area.expand(point)
	area = area.grow(12.0)
	resized.connect(place_buttons)
	set_process(true)

## Where a stop is in the world: a place's Arrival, or a created contractor's body.
func point_of(stop: Dictionary) -> Vector3:
	var node: Node3D = null
	if int(stop["place"]) >= 0:
		node = world.destinations[int(stop["place"])].get_node_or_null("Arrival")
	else:
		node = world.bodies.get(stop["contractor"])
	return node.global_position if node != null and is_instance_valid(node) else Vector3.INF

## A world point (x, z) on the map, north (-z) up, the area fitted inside with its proportions kept.
func to_map(at: Vector3) -> Vector2:
	var room := size - Vector2(PAD, PAD) * 2.0
	var scale := minf(room.x / maxf(area.size.x, 1.0), room.y / maxf(area.size.y, 1.0))
	var drawn := area.size * scale
	var origin := Vector2(PAD, PAD) + (room - drawn) * 0.5
	return origin + (Vector2(at.x, at.z) - area.position) * scale

func place_buttons() -> void:
	for entry in stops:
		var button := get_node_or_null("Stop%d" % entry["stop"]) as Button
		if button:
			button.position = to_map(entry["at"]) - button.custom_minimum_size * 0.5
			button.size = button.custom_minimum_size

func _process(_delta: float) -> void:
	if is_visible_in_tree():
		queue_redraw()

func _draw() -> void:
	var ink := Tokens.resolve(Tokens.SECONDARY)
	var faint := Color(ink, 0.18)
	draw_style_box(get_theme_stylebox("panel", "Surface") if has_theme_stylebox("panel", "Surface") else StyleBoxFlat.new(), Rect2(Vector2.ZERO, size))
	var font := get_theme_font("font", "Label")
	var font_size := 12
	# North.
	var north := Vector2(size.x - 18.0, 16.0)
	draw_line(north + Vector2(0, 10), north - Vector2(0, 6), ink, 1.5, true)
	draw_string(font, north + Vector2(-4, 22), "N", HORIZONTAL_ALIGNMENT_LEFT, -1, 10, ink)
	var here: Vector3 = world.player.global_position
	var near := -1
	var best := 10.0
	for entry in stops:
		var distance := Vector2(entry["at"].x - here.x, entry["at"].z - here.z).length()
		if distance < best:
			best = distance
			near = int(entry["stop"])
	for entry in stops:
		var at := to_map(entry["at"])
		draw_line(at, to_map(here), faint, 1.0, true)
	for entry in stops:
		var at := to_map(entry["at"])
		var accent := Tokens.resolve(Tokens.ACCENT)
		draw_circle(at, DOT * 0.5, accent if int(entry["stop"]) == near else ink, true, -1.0, true)
		draw_string(font, at + Vector2(DOT * 0.7, 4.0), str(entry["label"]), HORIZONTAL_ALIGNMENT_LEFT, -1, font_size, ink)
	# You: an arrow the way you look.
	var you := to_map(here)
	var ahead: Vector3 = -world.player.global_basis.z
	var way := Vector2(ahead.x, ahead.z).normalized() if Vector2(ahead.x, ahead.z).length() > 0.01 else Vector2.UP
	var side := Vector2(-way.y, way.x)
	var primary := Tokens.resolve(Tokens.PRIMARY)
	draw_colored_polygon(PackedVector2Array([you + way * 9.0, you - way * 5.0 + side * 5.0, you - way * 2.0, you - way * 5.0 - side * 5.0]), primary)
	draw_string(font, you + Vector2(8.0, -6.0), "you", HORIZONTAL_ALIGNMENT_LEFT, -1, font_size, primary)
