extends Node3D
## A name over a character, drawn as Minecraft draws it: plain white text on a small, semi-transparent dark
## rectangle sized to the text, always facing the camera. It has a size in the world (the name's em is `NAME_EM`
## metres, its capitals about 0.12 m on a 1.8 m character) and so shrinks with the distance as the character does, but
## only between two bounds on screen: up close it is never drawn taller than `MAX_EM_SHARE` of the window (a world-sized
## plate at two metres filled a sixth of the screen's height, and its card ran off the top; DECISIONS 263), and far off
## never smaller than `MIN_EM_PX` pixels of type, until
## it fades out past `fade_start`..`fade_end`. In between (about 6.5 to 13 m on a 1440-pixel window at 80 degrees) it is
## its world size.
## One line, the name (white) and its state after it in the state's colour, "Mason · needs you": the state is as large
## as the name, so it reads as far as the name does, and the plate is a line tall, hugging the capitals. An optional
## detail line sits under it in smaller type. The plate's origin is the middle of its bottom edge, so it grows upward
## from where it is put.
##
## It faces the camera by setting its own transform every frame (no billboard mode): Label3D and the quad then
## share one orientation and size, with no sorting between them to flicker. Unshaded and fog-free, so the scene's
## light and mist never tint it. The text uses the interface's own body face (scripts/ui/fonts.gd, "Label" and
## "Callout" in Tokens.TYPE), so a later change of the UI font applies here too.
## Presentation only: whoever owns the plate says what it shows.
##
## It belongs to the scene (docs/research/case_studies_life.md, action 21): it fades with the proximity zones
## (scripts/proximity.gd: whole within the notice zone, NOTICE_RANGE, thinning across the glance zone, gone by twice
## that), it is depth-tested, so a wall hides it as it hides the body, and while you are talking with its agent (its
## window open) it goes quiet (QUIET), since you know who it is.
const Fonts = preload("res://scripts/ui/fonts.gd")
const Proximity = preload("res://scripts/proximity.gd")

## The name's em in metres, and so the metres per text pixel (the plate is at scale 1 in the world).
const NAME_EM := 0.17
const NAME_SIZE := 64
## The detail line's and the ask card's type, in text pixels (the name's is NAME_SIZE).
const STATUS_SIZE := 44
const PIXEL := NAME_EM / NAME_SIZE
## How tall the face's capitals are, in ems (Chakra Petch: 0.12 m of the 0.17 m em): the plate hugs them.
const CAP := 0.7
## The padding around the capitals, in text pixels (the bottom's takes a descender), and the gap between lines.
const PAD := Vector2(18, 14)
const GAP := 4.0
## The widest a detail line goes before it wraps, in text pixels.
const DETAIL_WIDTH := 660
## The smallest the name's em is drawn, in screen pixels (its capitals are then about 8 px): the plate grows
## beyond its world size only as far as this asks.
const MIN_EM_PX := 11.0
## The largest the name's em is drawn, as a share of the window's height (22.5 px on 1440 pixels, 17 on 1080; never
## under MIN_EM_PX): nearer than that the plate shrinks below its world size, keeping its size on screen.
const MAX_EM_SHARE := 1.0 / 64.0
const BACK := Color(0.0, 0.0, 0.0, 0.62)

## The camera the plates face when it is not the window's own (a tool that photographs the world through a
## viewport of its own, tools/shot.gd, says which). Null: the camera current in the plate's viewport.
static var eye: Camera3D

## Where the plate starts to fade, and where it is gone (metres from the camera): the notice zone's edge, and twice it.
var fade_start := Proximity.NOTICE_RANGE
var fade_end := Proximity.NOTICE_RANGE * 2.0
## Whose plate it is (a contractor's id: scripts/contractor.gd sets it), and what knows who the user is talking to now (a
## weak reference to something with talking_to() -> the id whose window is open, or "": the interface, which the world
## sets). The plate of the agent you are talking with dims to QUIET over QUIET_EASE s.
var owner_id := ""
static var talking: WeakRef
const QUIET := 0.35
const QUIET_EASE := 0.3
var _quiet := 1.0
## The plain words on it ("Name · status" and the detail under), for anything that wants to read them.
var text := ""
## The ask card (DECISIONS 118, 126): a small dark card hung over the plate with what the agent can do, there only while
## `ask_shown` (you are within the read zone and facing it): it eases in and out over ASK_EASE s, never pops. It is part of
## the plate, so it is depth-tested, fades with it, is drawn no larger than the plate's bound on screen (within the read
## zone it always is at that bound: a short card, not one running off the top), and is gone while you talk with the agent
## or while it says something (`said`).
var ask_text := ""
var ask_shown := false
const ASK_EASE := 0.25
## The card's type is STATUS_SIZE at the plate's own scale, set ASK_WIDTH wide, so a grant's line rarely wraps.
const ASK_BACK_ALPHA := 0.78
const ASK_WIDTH := 1250
const ASK_INK := Color(0.86, 0.88, 0.9)
var _ask: Label3D
var _ask_back: MeshInstance3D
var _ask_material: StandardMaterial3D
var _ask_amount := 0.0
## A short line the agent says (scripts/meetings.gd say_over()), white with a dark outline over the plate where the card
## would be, at the name's size and the plate's scale, so it sits on the plate at every distance; "" for none.
var said := ""
const SAID_WIDTH := 2000

var _name: Label3D
var _status: Label3D
var _detail: Label3D
var _said: Label3D
var _back: MeshInstance3D
var _material: StandardMaterial3D
var _status_text := ""
var _status_colour := Color.WHITE
var _alpha := 1.0
var _height := 1.0

func _init() -> void:
	name = "Nameplate"
	# Moved every frame in _process: physics interpolation has nothing to smooth.
	physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	_material = StandardMaterial3D.new()
	_material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_material.albedo_color = BACK
	_material.disable_fog = true
	_material.disable_receive_shadows = true
	_material.render_priority = 1
	_back = MeshInstance3D.new()
	_back.name = "Back"
	_back.mesh = QuadMesh.new()
	_back.material_override = _material
	_back.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(_back)
	# The name and its state share one baseline, each starting where it is put.
	_name = _line("Name", "Label", NAME_SIZE)
	_name.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
	_status = _line("Status", "Callout", NAME_SIZE)
	_status.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
	_detail = _line("Detail", "Callout", STATUS_SIZE)
	_detail.width = DETAIL_WIDTH
	_detail.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_ask_material = _material.duplicate()
	_ask_back = MeshInstance3D.new()
	_ask_back.name = "AskBack"
	_ask_back.mesh = QuadMesh.new()
	_ask_back.material_override = _ask_material
	_ask_back.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_ask_back.visible = false
	add_child(_ask_back)
	_ask = _line("Ask", "Callout", STATUS_SIZE)
	_ask.width = ASK_WIDTH
	_ask.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_ask.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
	_ask.modulate = Color(ASK_INK, 0.0)
	_ask.visible = false
	# Named as the line meetings.gd hung over a body before it was the plate's (tests find it by that name).
	_said = _line("ThreadLine", "Callout", NAME_SIZE)
	_said.width = SAID_WIDTH
	_said.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_said.vertical_alignment = VERTICAL_ALIGNMENT_BOTTOM
	_said.outline_size = 14
	_said.outline_modulate = Color(0, 0, 0, 0.75)
	_said.visible = false

func _line(node_name: String, style: String, size: int) -> Label3D:
	var line := Label3D.new()
	line.name = node_name
	line.font = Fonts.style(style)
	line.font_size = size
	line.pixel_size = PIXEL
	line.outline_size = 0
	line.shaded = false
	line.double_sided = false
	line.alpha_cut = Label3D.ALPHA_CUT_DISABLED
	line.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
	line.render_priority = 2
	line.modulate = Color.WHITE
	add_child(line)
	return line

## What the plate says: the name (white), a status after it in `colour`, and a detail under. Empty parts are left out.
func set_lines(who: String, status := "", colour := Color.WHITE, detail := "") -> void:
	text = who if status == "" else "%s · %s" % [who, status]
	if detail != "":
		text += "\n" + detail
	if _name.text == who and _status_text == status and _detail.text == detail and _status_colour == colour:
		return
	_name.text = who
	_status_text = status
	_status.text = "" if status == "" else " · " + status
	_detail.text = detail
	_status_colour = colour
	_layout()

## The rectangle and the lines on it, in plate units (text pixels * PIXEL), from the bottom up: the detail (if any),
## then the name's line, its capitals PAD.y from the top and its baseline PAD.y from the bottom (or GAP over the detail).
func _layout() -> void:
	var name_width := _name.font.get_string_size(_name.text, HORIZONTAL_ALIGNMENT_LEFT, -1, NAME_SIZE).x
	var status_width := 0.0
	if _status.text != "":
		status_width = _status.font.get_string_size(_status.text, HORIZONTAL_ALIGNMENT_LEFT, -1, NAME_SIZE).x
	var width := name_width + status_width
	var detail_size := Vector2.ZERO
	if _detail.text != "":
		detail_size = _detail.font.get_multiline_string_size(_detail.text, HORIZONTAL_ALIGNMENT_LEFT, DETAIL_WIDTH, STATUS_SIZE)
		width = maxf(width, detail_size.x)
	var under := detail_size.y + GAP if _detail.text != "" else 0.0
	var total := 2.0 * PAD.y + CAP * NAME_SIZE + under
	_height = total
	(_back.mesh as QuadMesh).size = Vector2(width + 2.0 * PAD.x, total) * PIXEL
	_back.position = Vector3(0, total * 0.5 * PIXEL, -0.0005)
	# A label's origin is the middle of its line box, (ascent - descent) / 2 over its baseline.
	var baseline := PAD.y + under
	var left := -(name_width + status_width) * 0.5
	_name.position = Vector3(left, baseline + _middle(_name), 0) * PIXEL
	_status.position = Vector3(left + name_width, baseline + _middle(_status), 0) * PIXEL
	_detail.position = Vector3(0, PAD.y + detail_size.y * 0.5, 0) * PIXEL
	_name.modulate = Color(1, 1, 1, _alpha)
	_status.modulate = Color(_status_colour, _alpha)
	_detail.modulate = Color(0.86, 0.88, 0.9, _alpha)
	_status.visible = _status.text != ""
	_detail.visible = _detail.text != ""
	_layout_ask()
	_layout_said()

func _middle(line: Label3D) -> float:
	return (line.font.get_ascent(line.font_size) - line.font.get_descent(line.font_size)) * 0.5

## What the ask card says (an empty text takes it away), and whether it shows now.
func set_ask(words: String, shown: bool) -> void:
	ask_shown = shown and words != ""
	if words == ask_text:
		return
	ask_text = words
	_layout_ask()

## The card over the plate: sized to its words, its bottom edge a gap above the plate's top.
func _layout_ask() -> void:
	if _ask == null or ask_text == "":
		return
	_ask.text = ask_text
	var size: Vector2 = _ask.font.get_multiline_string_size(ask_text, HORIZONTAL_ALIGNMENT_LEFT, ASK_WIDTH, STATUS_SIZE)
	var box := Vector2(ASK_WIDTH, size.y) + PAD.x * Vector2.ONE * 2.0
	(_ask_back.mesh as QuadMesh).size = box * PIXEL
	var middle := _height + 2.0 * GAP + box.y * 0.5
	_ask_back.position = Vector3(0, middle * PIXEL, -0.0005)
	# Left-aligned text starts at its label's origin: put that at the card's padded left edge.
	_ask.position = Vector3(-ASK_WIDTH * 0.5, middle, 0) * PIXEL

## Says `words` over the plate until told "" (scripts/meetings.gd keeps the time).
func say(words: String) -> void:
	said = words
	_said.text = words
	_layout_said()

## The said line's bottom a gap over the plate's top, where the card would be.
func _layout_said() -> void:
	if _said != null:
		_said.position = Vector3(0, _height + 2.0 * GAP, 0) * PIXEL

func _process(delta: float) -> void:
	var camera: Camera3D = eye if is_instance_valid(eye) else get_viewport().get_camera_3d()
	if camera == null or camera.projection != Camera3D.PROJECTION_PERSPECTIVE:
		visible = false
		return
	var at := global_position
	var distance := camera.global_position.distance_to(at)
	var fade := clampf((fade_end - distance) / maxf(fade_end - fade_start, 0.01), 0.0, 1.0)
	# Eased across the zones' edge, so it thins rather than slides off.
	fade = fade * fade * (3.0 - 2.0 * fade)
	# What it says isn't quieted with its name: you may be reading it.
	_said.visible = said != "" and fade > 0.0
	_said.modulate = Color(1, 1, 1, fade * 0.95)
	var asked: Object = talking.get_ref() if talking != null else null
	var quiet := owner_id != "" and asked != null and asked.has_method("talking_to") and str(asked.call("talking_to")) == owner_id
	_quiet = move_toward(_quiet, QUIET if quiet else 1.0, delta / QUIET_EASE) if delta > 0.0 else (QUIET if quiet else 1.0)
	fade *= _quiet
	var asking := ask_shown and not quiet and said == ""
	_ask_amount = move_toward(_ask_amount, 1.0 if asking else 0.0, delta / ASK_EASE) if delta > 0.0 else (1.0 if asking else 0.0)
	visible = fade > 0.0
	if not visible:
		return
	var ask_alpha := fade * _ask_amount * _ask_amount * (3.0 - 2.0 * _ask_amount)
	_ask.visible = ask_alpha > 0.0
	_ask_back.visible = ask_alpha > 0.0
	_ask.modulate = Color(ASK_INK, ask_alpha)
	_ask_material.albedo_color = Color(BACK, ASK_BACK_ALPHA * ask_alpha)
	if not is_equal_approx(fade, _alpha):
		_alpha = fade
		_name.modulate.a = fade
		_status.modulate.a = fade
		_detail.modulate.a = fade
		_material.albedo_color = Color(BACK, BACK.a * fade)
	# The vertical field of view, whichever way the camera keeps its aspect.
	var half := tan(deg_to_rad(camera.fov) * 0.5)
	if camera.keep_aspect == Camera3D.KEEP_WIDTH:
		var size := camera.get_viewport().get_visible_rect().size
		half /= maxf(size.x / maxf(size.y, 1.0), 0.1)
	global_transform = Transform3D(camera.global_basis.orthonormalized() * scale_for(distance, half, camera.get_viewport().get_visible_rect().size.y), at)

## The plate's scale at `distance` metres: 1 (its world size), less when that would draw the name's em taller than
## MAX_EM_SHARE of the window, more when it would draw it under MIN_EM_PX pixels, on a window `window_height` pixels tall
## seen through a vertical half field of view `half` (its tangent).
static func scale_for(distance: float, half: float, window_height: float) -> float:
	var em_at_one := NAME_EM * window_height / (2.0 * half * maxf(distance, 0.01))
	return clampf(1.0, MIN_EM_PX / em_at_one, maxf(MAX_EM_SHARE * window_height, MIN_EM_PX) / em_at_one)

## How tall the name's em is on screen (pixels) at `distance`, as the plate is drawn.
static func em_pixels(distance: float, half: float, window_height: float) -> float:
	return NAME_EM * scale_for(distance, half, window_height) * window_height / (2.0 * half * maxf(distance, 0.01))
