extends Node3D
## The Workshop's screen (DECISIONS 273, 274): a flat glass
## rectangle on the foreman's desk, tilted back so it is square to the eye of whoever sits in the desk's chair. Sitting
## there, the screen key (C, as at every screen: scripts/browser/screen_use.gd) turns the head to the glass and narrows
## the view until the glass fills screen_use's FILL of the window, the room still round its edges; C again, or getting
## up, eases the view back.
##
## Once the view has settled on the glass, the world asks the Agora server to lay the owner's own terminal window over
## it (sidecar/agora_sidecar/terminal.py): foot, on a tmux session in the checkout with Claude Code's agent view, placed
## by the compositor exactly over glass_rect(). The game sends only where the glass is ("show") and "hide": it never
## holds the terminal's keys, which go from the keyboard to the compositor to foot. The terminal never takes the
## keyboard by itself; the owner clicks it to type, so the mouse stays free while it shows. Clicking the room, C, getting
## up or focus leaving the terminal (the server watches the compositor) hides it, still running, and eases the view
## back; the game's window changing size frames the glass again and asks again.
##
## Walking by, the glass shows Claude Code's sessions as plain words from the server's record (`claude agents --json`):
## waiting on you, working, idle. Where the terminal can't be laid here (macOS, another desktop), it says so. Those
## words are kept out of pictures of the window (sidecar_client.gd capture_view). The glass's glow while a session is
## alive comes later from the session's record (claude_code.gd show_sessions()), never from this script.
##
## It is not a browser screen (scripts/browser/world_screen.gd): seats find it by the "screens" group
## (scripts/seating/seating.gd) and screen_use.gd hands the screen key to use() while you sit facing it.
const ScreenUse = preload("res://scripts/browser/screen_use.gd")
const Motion = preload("res://scripts/ui/motion.gd")
const SidecarClient = preload("res://scripts/sidecar_client.gd")
const MONO = preload("res://assets/fonts/plex_mono/IBMPlexMono-Regular.ttf")

## The glass, in metres (16:9), framed to the window by the view (not its pixels).
@export var panel_size := Vector2(0.56, 0.315)
@export var label := "the terminal screen"
const BEZEL := 0.011
const DEPTH := 0.022
## The group of what a seat can face (scripts/seating/seating.gd SCREENS).
const SEAT_GROUP := "screens"

var world: Node3D
var panel: MeshInstance3D
var glass: StandardMaterial3D
## The view eased onto the glass from the chair.
var framed := false
var _before := {}
var _from := {}
var _to := {}
var _t := 1.0
var _mouse := Input.MOUSE_MODE_VISIBLE
## The world's chrome put aside while the glass is framed (screen_use.gd does the same at a browser screen).
var _hidden: Array[Control] = []
## The world's connection to the Agora server (sidecar_client.gd), and its record of the terminal (terminal_changed).
var sidecar: Node = null
var terminal := {}
## The terminal asked for over the framed glass, and shown there (the server said so).
var wants_terminal := false
var terminal_shown := false
## Seconds until the terminal is asked for (once the view has settled on the glass); negative: not waiting to ask.
var _ask_in := -1.0
## Asks again after the game's window changed under the terminal (the server said "moved"), at most MAX_ASKS in a row.
var _asks := 0
## Framed before the server could say whether the terminal can be laid here (not connected yet): asked for once it can.
var _ask_when_able := false
const MAX_ASKS := 5
## The plain words on the glass: the sessions, or why the terminal can't be laid here.
var words: Label3D
const WORDS_PIXEL := 0.00045
const WORDS_MARGIN := 0.022

func _ready() -> void:
	_build()
	add_to_group(SEAT_GROUP)
	set_process(false)
	get_viewport().size_changed.connect(_on_resized)
	show_words()

func setup(owner_world: Node3D) -> void:
	world = owner_world

## The world's connection to the server: the terminal's record arrives on it (claude_code.gd bind()).
func bind(client: Node) -> void:
	sidecar = client
	if sidecar.has_signal("terminal_changed") and not sidecar.terminal_changed.is_connected(_on_terminal):
		sidecar.terminal_changed.connect(_on_terminal)
	if sidecar.has_signal("state_changed") and not sidecar.state_changed.is_connected(_on_connection):
		sidecar.state_changed.connect(_on_connection)
	terminal = sidecar.get("terminal") if sidecar.get("terminal") is Dictionary else {}
	show_words()

## A slim black steel frame round the glass, a back plate, the glass dark and glossy (it shows the room, faintly).
func _build() -> void:
	var steel := StandardMaterial3D.new()
	steel.albedo_color = Color(0.03, 0.032, 0.035)
	steel.roughness = 0.42
	steel.metallic = 0.6
	var frame := MeshInstance3D.new()
	frame.name = "Bezel"
	var box := BoxMesh.new()
	box.size = Vector3(panel_size.x + BEZEL * 2.0, panel_size.y + BEZEL * 2.0, DEPTH)
	frame.mesh = box
	frame.position.z = DEPTH * 0.5
	frame.material_override = steel
	add_child(frame)
	panel = MeshInstance3D.new()
	panel.name = "Glass"
	var quad := QuadMesh.new()
	quad.size = panel_size
	panel.mesh = quad
	panel.position.z = DEPTH + 0.0006
	glass = StandardMaterial3D.new()
	glass.albedo_color = Color(0.012, 0.014, 0.016)
	glass.roughness = 0.05
	glass.metallic = 0.0
	glass.metallic_specular = 0.6
	# No highlight of a lamp on it (a broad white disc on glass this smooth): the room's reflections only.
	glass.specular_mode = BaseMaterial3D.SPECULAR_DISABLED
	panel.material_override = glass
	panel.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(panel)
	# The words: from the glass's top left corner, a hair in front of it, lit as a screen's are (unshaded).
	words = Label3D.new()
	words.name = "Words"
	words.font = MONO
	words.font_size = 32
	words.pixel_size = WORDS_PIXEL
	words.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
	words.vertical_alignment = VERTICAL_ALIGNMENT_TOP
	words.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	words.width = (panel_size.x - WORDS_MARGIN * 2.0) / WORDS_PIXEL
	words.position = Vector3(-panel_size.x * 0.5 + WORDS_MARGIN, panel_size.y * 0.5 - WORDS_MARGIN, DEPTH + 0.0016)
	words.modulate = Color(0.8, 0.82, 0.8)
	words.outline_size = 0
	words.shaded = false
	words.double_sided = false
	words.visibility_range_end = 9.0
	words.add_to_group(SidecarClient.PRIVATE_IN_PICTURES)
	add_child(words)

# ---- the screen key -------------------------------------------------------------------------------------------------

## What the screen key offers (the prompt's words after its keycap).
func prompt() -> String:
	return "Leave the screen" if framed else "Use screen"

## What the screen key offers from a seat facing it.
func seated_prompt(_seat: Node3D) -> String:
	return prompt()

func seated_use(_seat: Node3D) -> void:
	use(true)

## The screen key: from the chair, frames the glass (or lets it go). Standing, nothing (the chair is where it's used).
func use(seated := false) -> void:
	if framed:
		unframe()
	elif seated:
		frame_view()

## The view eased onto the glass, as screen_use.gd's view_onto(): the head turned to its middle, the view narrowed
## until it fills FILL of the window.
func frame_view() -> void:
	var player = world.get("player") if world != null else null
	if player == null or player.camera == null:
		return
	var seating = world.get("seating")
	if seating != null and seating.get("view") == "third" and seating.has_method("toggle_view"):
		seating.toggle_view()
	if seating != null and not seating.stood.is_connected(_on_stood):
		seating.stood.connect(_on_stood)
	framed = true
	_chrome(false)
	var controller = world.get("screen_use")
	if controller != null:
		controller.set("framed_by", self)
	_before = _view_now(player)
	_mouse = Input.mouse_mode
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	_ease(player, view_onto(player.camera.global_position, float(_before["fov"])))
	var why := terminal_why()
	if why == "":
		# Asked for once the view has settled on the glass (glass_rect() is where it lands).
		wants_terminal = true
		_asks = 0
		_ask_in = ScreenUse.EASE + 0.05
		set_process(true)
		_toast("Your terminal opens on the glass: click it to type. Click the room or press %s to leave." % _key_name())
	else:
		_ask_when_able = sidecar != null and (not sidecar.is_ready() or terminal.is_empty())
		_toast("%s %s again to leave." % [why, _key_name()])

## The view back where it was, the mouse as it was; the terminal goes back out of sight, still running.
func unframe() -> void:
	if not framed:
		return
	framed = false
	_chrome(true)
	_let_terminal_go()
	var player = world.get("player") if world != null else null
	if player == null:
		return
	Input.mouse_mode = _mouse
	_ease(player, _before)

func _on_stood(_seat: Node3D) -> void:
	if framed:
		framed = false
		_chrome(true)
		_let_terminal_go()
		Input.mouse_mode = _mouse
		_t = 1.0
		var player = world.get("player")
		if player != null and player.camera != null:
			player.camera.fov = float(_before.get("fov", player.camera.fov))
		set_process(false)

## The world's own chrome (the identity capsule, the ornament) out of the margins round the glass, and back.
func _chrome(shown: bool) -> void:
	var ui = world.get("ui") if world != null else null
	if ui == null or ui.get("chrome") == null:
		return
	if not shown:
		_hidden.clear()
		for control: Control in ui.chrome:
			if control.visible:
				_hidden.append(control)
				control.visible = false
		return
	for control in _hidden:
		if is_instance_valid(control):
			control.visible = not ui.photo_mode
	_hidden.clear()
	var controller = world.get("screen_use")
	if controller != null and controller.get("framed_by") == self:
		controller.set("framed_by", null)

## {yaw, pitch, fov} from `eye` onto the glass's middle, the glass filling ScreenUse.FILL of the window.
func view_onto(eye: Vector3, widest: float) -> Dictionary:
	var to: Vector3 = glass_centre() - eye
	var yaw := atan2(-to.x, -to.z)
	var pitch := atan2(to.y, Vector2(to.x, to.z).length())
	var size := get_viewport().get_visible_rect().size
	var aspect := size.x / maxf(size.y, 1.0)
	var fov := ScreenUse.fit_fov(glass_corners(), eye, Basis.from_euler(Vector3(pitch, yaw, 0.0)), aspect)
	return {"yaw": yaw, "pitch": pitch, "fov": clampf(fov, ScreenUse.MIN_FOV, maxf(widest, ScreenUse.MIN_FOV))}

func _view_now(player: Node3D) -> Dictionary:
	return {"yaw": player.rotation.y, "pitch": player.camera.rotation.x, "fov": player.camera.fov}

func _ease(player: Node3D, to: Dictionary) -> void:
	_from = _view_now(player)
	_to = to
	_t = 0.0
	if Motion.reduced():
		_t = 1.0
		_apply(player, 1.0)
		return
	set_process(true)

func _apply(player: Node3D, k: float) -> void:
	player.rotation.y = lerp_angle(float(_from["yaw"]), float(_to["yaw"]), k)
	player.camera.rotation.x = lerpf(float(_from["pitch"]), float(_to["pitch"]), k)
	player.camera.fov = lerpf(float(_from["fov"]), float(_to["fov"]), k)

func _process(delta: float) -> void:
	var player = world.get("player") if world != null else null
	if player != null and _t < 1.0:
		_t = minf(_t + delta / ScreenUse.EASE, 1.0)
		_apply(player, smoothstep(0.0, 1.0, _t))
	if _ask_in >= 0.0:
		_ask_in -= delta
		if _ask_in < 0.0 and _t >= 1.0:
			ask_for_terminal()
		elif _ask_in < 0.0:
			_ask_in = 0.0
	if (player == null or _t >= 1.0) and _ask_in < 0.0:
		set_process(false)

## Whether the view is still easing onto the glass or back.
func easing() -> bool:
	return _t < 1.0

func _key_name() -> String:
	var Settings: GDScript = load("res://scripts/ui/settings.gd")
	return Settings.screen_key_name()

func _toast(text: String) -> void:
	var ui = world.get("ui") if world != null else null
	if ui != null and ui.has_method("toast"):
		ui.toast(text)

# ---- the terminal ---------------------------------------------------------------------------------------------------

## Why the owner's terminal can't be laid on this glass now, in their words, or "" when the server can.
func terminal_why() -> String:
	if sidecar == null or not sidecar.is_ready():
		return "The Hyprtown server isn't connected, so your terminal can't open on this glass."
	if terminal.is_empty():
		return "This Hyprtown server can't lay your terminal on the glass yet: restart it (About → Server → Restart)."
	if not bool(terminal.get("available", false)):
		return str(terminal.get("why", "Your terminal can't be laid on this glass here."))
	return ""

## The glass on the window, in the window's own pixels (glass_rect() is in the viewport's: the interface's scale and
## the window's stretch put between them).
func window_rect() -> Rect2:
	var rect := glass_rect()
	if rect.size == Vector2.ZERO:
		return rect
	return get_viewport().get_final_transform() * rect

## Asks the server to lay the terminal over the glass where it is on the window now.
func ask_for_terminal() -> void:
	if not framed or not wants_terminal or sidecar == null:
		return
	var rect := window_rect()
	if rect.size == Vector2.ZERO:
		return
	var size: Vector2i = get_window().size
	sidecar.terminal_action("show", {"rect": [rect.position.x, rect.position.y, rect.size.x, rect.size.y],
		"window": [size.x, size.y]})

## The terminal no longer wanted: hidden (the server keeps it running).
func _let_terminal_go() -> void:
	var asked := wants_terminal or terminal_shown
	_ask_when_able = false
	wants_terminal = false
	terminal_shown = false
	_ask_in = -1.0
	if asked and sidecar != null:
		sidecar.terminal_action("hide")

## The view framed on the glass again (the window changed size: the glass is somewhere else on it), then asked again.
func reframe() -> void:
	var player = world.get("player") if world != null else null
	if not framed or player == null or player.camera == null:
		return
	_ease(player, view_onto(player.camera.global_position, float(_before.get("fov", player.camera.fov))))
	if wants_terminal:
		_ask_in = ScreenUse.EASE + 0.05
		set_process(true)

func _on_resized() -> void:
	if framed and wants_terminal:
		reframe()

## The server's record of the terminal: the words on the glass, and what the owner did with it.
func _on_terminal(record: Dictionary) -> void:
	terminal = record
	show_words()
	if framed and _ask_when_able and terminal_why() == "":
		_ask_when_able = false
		wants_terminal = true
		_asks = 0
		_ask_in = 0.05
		set_process(true)
		return
	if not framed or not wants_terminal:
		return
	if str(record.get("answer", "")) == "refused":
		if str(record.get("reason", "")) == "moved" and _asks < MAX_ASKS:
			_asks += 1
			reframe()
			return
		wants_terminal = false
		_toast("%s %s to leave." % [str(record.get("detail", "Your terminal couldn't be shown.")), _key_name()])
		return
	var state := str(record.get("state", ""))
	if state == "shown":
		terminal_shown = true
		_asks = 0
	elif state == "hidden" and terminal_shown:
		terminal_shown = false
		match str(record.get("reason", "")):
			"asked":
				pass
			"moved":
				if _asks < MAX_ASKS:
					_asks += 1
					reframe()
			"closed":
				wants_terminal = false
				_toast("Your terminal closed. %s opens it again." % _key_name())
				unframe()
			_:
				# Focus left it (the owner clicked the room or another window), the game's window went, or the server
				# stopped: the owner left the glass.
				wants_terminal = false
				unframe()

func _on_connection(state: String, _detail: String) -> void:
	if state != "ready" and terminal_shown:
		terminal_shown = false  # the server hides it when this world's connection goes
	show_words()

## A click in the room while the terminal shows over the glass leaves it (the clicks on the glass are the terminal's:
## the compositor gives them to it). The game's own controls (a toast's button) keep theirs.
func _input(event: InputEvent) -> void:
	if not framed or not terminal_shown:
		return
	var button := event as InputEventMouseButton
	if button == null or not button.pressed:
		return
	if button.button_index != MOUSE_BUTTON_LEFT and button.button_index != MOUSE_BUTTON_RIGHT and button.button_index != MOUSE_BUTTON_MIDDLE:
		return
	if get_viewport().gui_get_hovered_control() != null:
		return
	get_viewport().set_input_as_handled()
	unframe()

## The words on the glass, from the server's record only: the sessions waiting on the owner first, then working, then
## idle; or why there are none to show; or why the terminal can't be laid here.
func show_words() -> void:
	if words == null:
		return
	var lines: Array[String] = []
	if sidecar == null or not sidecar.is_ready():
		lines.append("Not connected to the Hyprtown server.")
	elif terminal.is_empty():
		lines.append("This Hyprtown server doesn't report Claude Code's sessions yet.")
	else:
		var sessions: Array = terminal.get("sessions", []) if terminal.get("sessions") is Array else []
		if not bool(terminal.get("sessions_known", false)):
			lines.append(str(terminal.get("sessions_note", "Claude Code's sessions aren't known.")))
		elif sessions.is_empty():
			lines.append("No Claude Code sessions.")
		for row in sessions:
			if row is Dictionary:
				lines.append(session_line(row))
		if not bool(terminal.get("available", false)):
			lines.append("")
			lines.append(str(terminal.get("why", "")))
	words.text = "\n".join(lines)

## One session as the glass says it: "Waiting on you (a permission prompt) · name · ~/folder".
static func session_line(row: Dictionary) -> String:
	var state := str(row.get("state", "unknown"))
	var said: String = {"waiting": "Waiting on you", "working": "Working", "idle": "Idle"}.get(state, "Unknown")
	var waiting_for := str(row.get("waiting_for", ""))
	if state == "waiting" and waiting_for != "":
		said += " (%s)" % waiting_for
	return "%s · %s · %s" % [said, str(row.get("name", "")), str(row.get("folder", ""))]

# ---- where the glass is -------------------------------------------------------------------------------------------

## The middle of the glass, in the world.
func glass_centre() -> Vector3:
	return global_transform * Vector3(0.0, 0.0, DEPTH + 0.0006)

## The glass's four corners, in the world (top left, top right, bottom right, bottom left).
func glass_corners() -> Array[Vector3]:
	var corners: Array[Vector3] = []
	for c: Vector2 in [Vector2(-1, 1), Vector2(1, 1), Vector2(1, -1), Vector2(-1, -1)]:
		corners.append(global_transform * Vector3(c.x * panel_size.x * 0.5, c.y * panel_size.y * 0.5, DEPTH + 0.0006))
	return corners

## A view from `eye` looking at the glass's middle, upright (pictures from the chair).
func seated_view(eye: Vector3) -> Transform3D:
	return Transform3D(Basis.looking_at(glass_centre() - eye, Vector3.UP), eye)

## The glass as the window shows it now (pixels), or an empty rect when it isn't wholly in view: where the plan's
## step 1 lays the terminal window over the game.
func glass_rect() -> Rect2:
	var camera := get_viewport().get_camera_3d() if is_inside_tree() else null
	if camera == null:
		return Rect2()
	var rect := Rect2()
	var first := true
	for corner: Vector3 in glass_corners():
		if camera.is_position_behind(corner):
			return Rect2()
		var at := camera.unproject_position(corner)
		rect = Rect2(at, Vector2.ZERO) if first else rect.expand(at)
		first = false
	return rect
