extends Node
## Using a browser screen (scripts/browser/world_screen.gd) like a normal browser (DECISIONS 100, 106, 126). The screen
## key (C by default, Settings.screen_key(); V is push-to-talk, E sits and talks) uses the screen in view, standing or
## seated (screen_in_view(): the one the seat faces, else the one you look at within REACH): the body stays where it is
## (standing on its feet, or sitting, the eye its own) and the head turns to the screen's middle while the view narrows
## until the glass fills FILL of the window, its width or its height, whichever fits first (EASE seconds; at once with
## Reduce Motion): the owner's hybrid of the natural view and the zoom (DECISIONS 128). The walk and the world's keys
## stop, and the page takes the mouse (where the ray through the pointer meets the glass), the wheel and every key:
## text, shortcuts, a game's WASD and Space. The right button dragged off the page (or with Alt anywhere) turns your head
## to look round the room, within a seat's own reach; the pointer stays yours. A small glass bar at the top has back,
## forward, reload, the address, the tabs, the volume, full screen and Leave. Leaving (the screen key again, Leave, or
## Esc held) eases the view back to where it was; seated, you are still sitting.
##
## Full screen (F11, the bar's button, or a page asking for it, as a video does): the page fills the game's window as a
## flat picture, drawn by the browser at the window's own size, every input going straight to it; F11 again goes back to
## the room. The bar shows when the pointer touches the window's top edge.
##
## Esc belongs to the page (games and pages use it): a tap goes to the page, also leaving a page's fullscreen or
## pointer lock; holding Esc for HOLD_TO_LEAVE seconds leaves the screen. Leave on the bar does the same, and so does
## the screen key, except while the page has a text field focused (the key is typed there; the browser says when,
## BrowserView.is_editing()) or holds the pointer (a game's key).
## Seated (scripts/seating/: a sofa facing the TV, the desk chair facing the office's screen, DECISIONS 103), leaving
## the screen leaves you sitting, looking where you looked.
## The browser has no shortcuts of its own off screen, so these are the game's: Ctrl+L the address, F5 or Ctrl+R
## reload, Alt+Left/Right back and forward, Ctrl+T a new tab, Ctrl+W close it, Ctrl+Tab the next, Ctrl+plus/minus/0
## zoom, F11 full screen. The page's clipboard lives inside the browser: Ctrl+C and X copy its selection to yours, Ctrl+V
## types yours in.
##
## The world still reaches you here (DECISIONS 257): what needs you and what came back show on an overlay of their own
## (screen_notices.gd), and left Alt+J (Settings.ANSWER_KEY) opens the answer sheet over the page, never the page's,
## also while a game holds the pointer (this amends DECISIONS 254's "every key goes to the page"). While the sheet is
## open the page hears nothing: what it held is let go (a key-up for each key and button), the pointer shows, and a
## game keeps its pointer lock, never told (taken back, Chromium wants a fresh click before it gives it again); closing
## the sheet (Esc, Alt+J, a click beside it) captures the mouse again and the page has its input back. Keys and buttons
## pressed in the sheet are never the page's, not even their release. While the page doesn't hold the pointer, a click
## on the overlay's card or pill opens the sheet too. Input to the page counts as you being here
## (sidecar_client.gd note_input()), so hours of a game never read as away.
const Kit = preload("res://scripts/ui/kit.gd")
const Tokens = preload("res://scripts/ui/tokens.gd")
const BrowserEngine = preload("res://scripts/browser/browser_engine.gd")
const Player = preload("res://scripts/player.gd")
const Settings = preload("res://scripts/ui/settings.gd")
const Motion = preload("res://scripts/ui/motion.gd")
const ScreenNotices = preload("res://scripts/browser/screen_notices.gd")
const AnswerSheet = preload("res://scripts/browser/answer_sheet.gd")

const HOLD_TO_LEAVE := 0.5
## In use, the glass fills this much of the window: its width or its height, whichever fits first (DECISIONS 128).
const FILL := 0.76
## The view turns and narrows onto the screen, and back, over this long (s).
const EASE := 0.35
## It never narrows past this (vertical degrees), nor widens past the field of view you have.
const MIN_FOV := 10.0
## Standing, the screen key uses a screen whose glass is within REACH metres, within AIM radians of where you look, its
## face towards you and nothing between.
const REACH := 7.0
const AIM := 0.6
## How far short of the glass the line of sight to it stops (m).
const SIGHT_SHORT := 0.45
## How long the hint stays over a page that fills the window.
const FULLSCREEN_HINT_SECONDS := 3.0
const BAR_HEIGHT := 48.0
## Toasts held while a screen is used: at most this many come as you leave; each shows this long in the hint line.
const HELD_TOASTS := 4
const FLASH_SECONDS := 4.0
const BAR_WIDTH := 980.0
## Wheel notches as pixels.
const WHEEL_STEP := 100.0
## CEF cursor kinds (agora_browser_protocol::cursor) as Godot's.
const CURSORS := {0: Input.CURSOR_ARROW, 1: Input.CURSOR_POINTING_HAND, 2: Input.CURSOR_IBEAM, 3: Input.CURSOR_WAIT,
	4: Input.CURSOR_CROSS, 5: Input.CURSOR_MOVE, 6: Input.CURSOR_HSIZE, 7: Input.CURSOR_VSIZE, 8: Input.CURSOR_FORBIDDEN,
	9: Input.CURSOR_HELP, 11: Input.CURSOR_BUSY, 12: Input.CURSOR_DRAG}
const CURSOR_NONE := 10

var world: Node3D
var ui
var player: Node3D
var camera: Camera3D
## The screen in use, or null.
var screen = null
## A screen whose glass the view is framed on without a page of its own (the Workshop's,
## scripts/nordic/interiors/claude_code_screen.gd), or null: the world's prompts keep off it as off a page.
var framed_by: Node = null
var leaving := false
## Whether the screen is used from a seat (the body stays held in it).
var seated := false
var esc_held := -1.0
var pointer_locked := false
var hovering := false
## The head turning (the right button held off the page, or with Alt).
var looking := false
## The page filling the window, and whether it was the page that asked (a video's full screen button).
var fullscreen := false
var fullscreen_by_page := false
var zoom := 0.0
var _saved := {}
var _hidden_chrome: Array[Control] = []
var _watched: Object = null
var _had_3d := false
var _hint_until := 0.0
## The view before the screen was used ({yaw, pitch, fov}), what it eases from and to, and how far along (1: done).
var _before := {}
var _ease_from := {}
var _ease_to := {}
var _ease_t := 1.0
## Where the body was when the ease began (a travel meanwhile ends it).
var _ease_at := Vector3.ZERO
## What reaches you while you use a screen, and the answer sheet (screen_notices.gd).
var notices: Node
## Left Alt held (the answer sheet's chord: AltGr, the right one, types characters on other layouts), and the pointer
## on the overlay's card or pill.
var left_alt := false
var _over_notices := false
## The page's keys and buttons held now ({code: the press}, {button: where}), so opening the sheet can let them go;
## keys held when it opened (the sheet ignores them until let go); keys and buttons pressed in the sheet (their release
## is never the page's), and those whose release is still to come after it closed.
var _page_keys := {}
var _page_buttons := {}
var _held_before := {}
var _sheet_keys := {}
var _sheet_buttons := {}
var _eaten := {}
var _eaten_buttons := {}
## Toasts held while the screen is used (takes_toast()), and until when one shows in the hint line.
var _held_toasts: Array = []
var _flash_until := 0.0
## Record toasts taken unshown at a screen, by subject.
var _dropped := {}

# The overlay.
var chrome: Control
## Full screen: the page over a black ground, at the window's own pixels.
var backdrop: ColorRect
var page_rect: TextureRect
var bar_holder: Control
var bar: HBoxContainer
var fullscreen_glyph: Control
var back_button: Button
var forward_button: Button
var reload_button: Button
var reload_glyph: Control
var address: LineEdit
var plus_button: Button
var tabs_strip: HBoxContainer
var volume: HSlider
var hint: Label
var hint_box: PanelContainer
var dialog: PanelContainer
var dialog_text: Label
var dialog_field: LineEdit
var dialog_ok: Button
var dialog_cancel: Button
var quiet_button: Button
var quiet_glyph: Control
var _dialog_answer: Callable = Callable()

func setup(owner_world: Node3D) -> void:
	world = owner_world
	ui = world.ui
	player = world.player
	set_process(false)
	set_process_input(false)
	notices = ScreenNotices.new()
	notices.name = "ScreenNotices"
	add_child(notices)
	notices.setup(world, self)

func in_use() -> bool:
	return screen != null

# ---- which screen ---------------------------------------------------------------------------------------------------

## The screen the screen key would use now, or null: seated, the screen your seat faces (one usable from a seat);
## else the one you look at, its glass within REACH and AIM, its face towards you, nothing in between.
func screen_in_view() -> Node3D:
	if player == null or not player.is_inside_tree() or player.camera == null:
		return null
	var seating = world.get("seating")
	if seating != null and seating.get("phase") != "standing":
		if seating.phase != "seated":
			return null
		var seat = seating.seat
		var facing = seat.screen if seat != null else null
		if facing != null and is_instance_valid(facing) and facing.has_method("seated_prompt") and facing.has_method("use"):
			return facing
	var eye: Vector3 = player.camera.global_position
	var look: Vector3 = -player.camera.global_basis.z
	var best: Node3D = null
	var best_score := INF
	for each in _screens():
		if not is_instance_valid(each) or not each.is_visible_in_tree():
			continue
		var centre: Vector3 = each.glass_centre()
		var to: Vector3 = centre - eye
		var distance := to.length()
		if distance > REACH or distance < 0.2 or each.global_basis.z.dot(-to / distance) < 0.15:
			continue
		var angle := look.angle_to(to / distance)
		if angle > AIM:
			continue
		var score := angle + distance * 0.02
		# The ray stops short of the glass: a wall's collider may stand a little proud of the wall a screen hangs on.
		if score < best_score and _in_sight(eye, centre - to / distance * minf(SIGHT_SHORT, distance * 0.5)):
			best_score = score
			best = each
	return best

## The screens the controller uses (scripts/browser/screens.gd's).
func _screens() -> Array:
	var screens = world.get("browser_screens")
	return screens.screens if screens != null else []

## Nothing solid between the eye and the glass (a wall between rooms, the lodge's glass).
func _in_sight(eye: Vector3, to: Vector3) -> bool:
	var query := PhysicsRayQueryParameters3D.create(eye, to)
	query.exclude = [player.get_rid()]
	return player.get_world_3d().direct_space_state.intersect_ray(query).is_empty()

## What the screen key would do now, for the prompt: {prompt, action, node}, or {} when nothing (no screen in view, or
## one that can't be used here: headless).
func offer() -> Dictionary:
	if in_use():
		return {}
	var target := screen_in_view()
	if target == null or target.get("state") == "headless":
		return {}
	var seating = world.get("seating")
	if seating != null and seating.get("phase") == "seated" and target.has_method("seated_prompt") and str(target.seated_prompt(seating.seat)) == "":
		return {}
	return {"prompt": target.prompt(), "action": use_in_view, "node": target}

## The screen key: leaves the screen in use, else uses the screen in view (or says there is none).
func use_in_view() -> void:
	if in_use():
		leave()
		return
	var target := screen_in_view()
	if target == null:
		ui.toast("No screen in view: look at one, or sit facing it, and press %s." % Settings.screen_key_name())
		return
	target.use(player.get("held") == true)

# ---- the view onto it -----------------------------------------------------------------------------------------------

## The view onto `target` from the eye where it is: {yaw, pitch, fov}, the head turned to the glass's middle and the
## field of view narrowed until the glass fills FILL of the window (never wider than `widest`).
func view_onto(target: Node3D, widest: float) -> Dictionary:
	var eye: Vector3 = player.camera.global_position
	var to: Vector3 = target.glass_centre() - eye
	var yaw := atan2(-to.x, -to.z)
	var pitch := clampf(atan2(to.y, Vector2(to.x, to.z).length()), -1.1, 1.0)
	var size := get_viewport().get_visible_rect().size
	var aspect := size.x / maxf(size.y, 1.0)
	var fov := fit_fov(target.glass_corners(), eye, Basis.from_euler(Vector3(pitch, yaw, 0.0)), aspect)
	return {"yaw": yaw, "pitch": pitch, "fov": clampf(fov, MIN_FOV, maxf(widest, MIN_FOV))}

## The vertical field of view (degrees) at which a glass with these `corners`, seen from `eye` looking along `basis`,
## fills `fill` of a window `aspect` times as wide as it is tall: its width or its height, whichever fits first.
static func fit_fov(corners: Array[Vector3], eye: Vector3, basis: Basis, aspect: float, fill := FILL) -> float:
	var inverse := basis.inverse()
	var tan_x := 0.0
	var tan_y := 0.0
	for corner in corners:
		var v := inverse * (corner - eye)
		if v.z > -0.05:
			return 179.0  # the glass reaches behind the eye: as wide as can be
		tan_x = maxf(tan_x, absf(v.x / -v.z))
		tan_y = maxf(tan_y, absf(v.y / -v.z))
	var half := maxf(tan_y / fill, tan_x / (fill * aspect))
	return rad_to_deg(2.0 * atan(half))

## The view now: {yaw, pitch, fov}.
func _view_now() -> Dictionary:
	return {"yaw": player.rotation.y, "pitch": camera.rotation.x, "fov": camera.fov}

## Eases the view to `to` over EASE seconds (at once with Reduce Motion).
func _ease_view(to: Dictionary) -> void:
	_ease_from = _view_now()
	_ease_to = to
	_ease_t = 0.0
	_ease_at = player.global_position
	if Motion.reduced():
		_ease_t = 1.0
		_set_view(to)
	set_process(true)

func _set_view(view: Dictionary) -> void:
	player.rotation.y = float(view["yaw"])
	camera.rotation.x = float(view["pitch"])
	camera.fov = float(view["fov"])

func _step_ease(delta: float) -> void:
	if _ease_t >= 1.0:
		return
	_ease_t = minf(_ease_t + delta / EASE, 1.0)
	var k := smoothstep(0.0, 1.0, _ease_t)
	player.rotation.y = lerp_angle(float(_ease_from["yaw"]), float(_ease_to["yaw"]), k)
	camera.rotation.x = lerpf(float(_ease_from["pitch"]), float(_ease_to["pitch"]), k)
	camera.fov = lerpf(float(_ease_from["fov"]), float(_ease_to["fov"]), k)

## Whether the view is still easing onto the screen or back.
func easing() -> bool:
	return _ease_t < 1.0

## Skips the rest of the ease (the head turned by hand meanwhile).
func _finish_ease() -> void:
	if easing():
		_ease_t = 1.0
		_set_view(_ease_to)

## The window changed size while in use: the glass fills the same part of it.
func _refit() -> void:
	if screen == null or leaving or fullscreen:
		return
	var onto := view_onto(screen, float(_before.get("fov", camera.fov)))
	if easing():
		_ease_to["fov"] = onto["fov"]
	else:
		camera.fov = float(onto["fov"])

# ---- entering and leaving ---------------------------------------------------------------------------------------------

func enter(target, from_seat := false) -> void:
	if screen != null or target == null:
		return
	screen = target
	leaving = false
	camera = player.camera
	seated = from_seat or player.get("held") == true
	_saved = {"mouse": Input.mouse_mode,
		"flags": {"process": player.is_processing(), "physics_process": player.is_physics_processing(),
			"process_input": player.is_processing_input(), "process_unhandled_input": player.is_processing_unhandled_input()}}
	ui.close_panel(false)
	# The world's own chrome steps aside, its toasts too (they would sit under the bar): what reaches you at a screen
	# shows on its own overlay (screen_notices.gd), and the toasts come back as you leave. The bar takes the top.
	_hidden_chrome.clear()
	for control in ui.chrome:
		if control.visible:
			_hidden_chrome.append(control)
			control.visible = false
	_set_toasts_shown(false)
	ui.hud.hide_prompt(false)
	# The walk, the jump and the world's keys stop while the screen is used. The eye stays where it is, standing or
	# seated, at the field of view it has (the player still places it: process stays as it was).
	player.velocity = Vector3.ZERO
	for flag in ["physics_process", "process_input", "process_unhandled_input"]:
		player.call("set_" + flag, false)
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	esc_held = -1.0
	zoom = 0.0
	looking = false
	screen.begin_use()
	screen.page_changed.connect(refresh)
	screen.tabs_changed.connect(refresh_tabs)
	_build_chrome()
	chrome.visible = true
	refresh()
	refresh_tabs()
	_clear_held()
	set_process(true)
	set_process_input(true)
	notices.on_enter()
	# The head turns to the glass and the view narrows onto it; the body stays where it is.
	_finish_ease()
	_before = _view_now()
	_ease_view(view_onto(screen, camera.fov))
	if not get_tree().root.size_changed.is_connected(_refit):
		get_tree().root.size_changed.connect(_refit)

func leave() -> void:
	if screen == null or leaving:
		return
	leaving = true
	# The sheet goes with the screen (no pointer to give back: the screen is put down).
	notices.close_sheet()
	_clear_held()
	set_fullscreen(false)
	_close_dialog()
	if address.has_focus():
		address.release_focus()
	_unlock_pointer()
	_stop_looking()
	var view = screen.current()
	if view != null and hovering:
		view.mouse_leave()
	hovering = false
	Input.set_default_cursor_shape(Input.CURSOR_ARROW)
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	screen.end_use()
	chrome.visible = false
	_finish_leaving()
	notices.on_leave()

func _finish_leaving() -> void:
	if get_tree().root.size_changed.is_connected(_refit):
		get_tree().root.size_changed.disconnect(_refit)
	if screen.page_changed.is_connected(refresh):
		screen.page_changed.disconnect(refresh)
	if screen.tabs_changed.is_connected(refresh_tabs):
		screen.tabs_changed.disconnect(refresh_tabs)
	_watch(null)
	screen = null
	leaving = false
	# The player as it was: walking, or held in a seat (scripts/seating/ holds the body still while seated).
	var flags: Dictionary = _saved.get("flags", {})
	for flag in ["process", "physics_process", "process_input", "process_unhandled_input"]:
		player.call("set_" + flag, bool(flags.get(flag, true)))
	seated = false
	for control in _hidden_chrome:
		if is_instance_valid(control):
			control.visible = not ui.photo_mode
	_hidden_chrome.clear()
	_set_toasts_shown(true)
	_let_out_toasts()
	set_process_input(false)
	# The view eases back to where it was (the walk and the keys are already yours again).
	if not _before.is_empty():
		_ease_view(_before)
		_before = {}
	if not easing():
		set_process(false)

func _process(delta: float) -> void:
	if easing():
		if screen == null and (Input.mouse_mode == Input.MOUSE_MODE_CAPTURED or player.global_position.distance_to(_ease_at) > 0.5):
			# Easing back, the head is turned by hand again, or you travelled: that has the view (it still widens back).
			_ease_t = 1.0
			camera.fov = float(_ease_to["fov"])
		else:
			_step_ease(delta)
	if screen == null:
		if not easing():
			set_process(false)
		return
	if esc_held >= 0.0:
		esc_held += delta
		_show_hint("Keep holding Esc to leave" if esc_held < HOLD_TO_LEAVE else "")
		if esc_held >= HOLD_TO_LEAVE:
			esc_held = -1.0
			leave()
			return
	if _flash_until > 0.0 and Time.get_ticks_msec() / 1000.0 >= _flash_until:
		_flash_until = 0.0
		_show_hint("")
	if fullscreen and hint_box != null:
		# Over a page that fills the window the hint shows a moment, then gets out of the way (Esc's brings it back).
		hint_box.visible = esc_held >= 0.0 or Time.get_ticks_msec() / 1000.0 < _hint_until
	# Follow which page shows (a new tab, a closed one).
	if screen != null and screen.current() != _watched:
		_watch(screen.current())
		refresh()

func _watch(view: Object) -> void:
	if _watched != null and is_instance_valid(_watched):
		for pair in [["cursor_changed", _on_cursor], ["pointer_lock_changed", _on_pointer_lock], ["fullscreen_changed", _on_fullscreen],
				["editing_changed", _on_editing]]:
			if _watched.has_signal(pair[0]) and _watched.is_connected(pair[0], pair[1]):
				_watched.disconnect(pair[0], pair[1])
		# A page that filled the window goes back to the screen's own size when another shows.
		if fullscreen and view != null and not _watched.is_closed():
			_watched.resize(screen.resolution, screen.page_scale)
	_watched = view
	if view != null:
		view.cursor_changed.connect(_on_cursor)
		view.pointer_lock_changed.connect(_on_pointer_lock)
		view.fullscreen_changed.connect(_on_fullscreen)
		if view.has_signal("editing_changed"):
			view.editing_changed.connect(_on_editing)
		if fullscreen:
			page_rect.texture = view.get_texture()
			_fit_to_window()

# ---- full screen ------------------------------------------------------------------------------------------------------

## The page fills the game's window (on) or goes back to the screen in the room. `by_page`: the page asked (a video's
## full screen button); it is left with the page's own full screen.
func set_fullscreen(on: bool, by_page := false) -> void:
	if screen == null or on == fullscreen:
		return
	var view = screen.current()
	fullscreen = on
	fullscreen_by_page = on and by_page
	if on:
		_stop_looking()
		if hovering and view != null:
			view.mouse_leave()
		hovering = false
		page_rect.texture = view.get_texture() if view != null else null
		backdrop.visible = true
		_fit_to_window()
		if not get_tree().root.size_changed.is_connected(_fit_to_window):
			get_tree().root.size_changed.connect(_fit_to_window)
		# Nothing of the world shows behind it: the world isn't drawn at all meanwhile.
		_had_3d = get_viewport().disable_3d
		get_viewport().disable_3d = true
		bar_holder.visible = false
		_hint_until = Time.get_ticks_msec() / 1000.0 + FULLSCREEN_HINT_SECONDS
		_show_hint("Full screen · F11 back to the room · %s or hold Esc to leave" % Settings.screen_key_name())
	else:
		if get_tree().root.size_changed.is_connected(_fit_to_window):
			get_tree().root.size_changed.disconnect(_fit_to_window)
		backdrop.visible = false
		page_rect.texture = null
		if view != null:
			if view.is_fullscreen():
				view.exit_fullscreen()
			view.resize(screen.resolution, screen.page_scale)
		get_viewport().disable_3d = _had_3d
		bar_holder.visible = true
		hint_box.visible = true
		_show_hint("")
	if fullscreen_glyph != null:
		fullscreen_glyph.kind = "windowed" if on else "fullscreen"
		fullscreen_glyph.queue_redraw()

## Full screen, the page is drawn at the window's own size in pixels (and at the desktop's scale), so each of its
## pixels is one of the window's.
func _fit_to_window() -> void:
	var view = screen.current() if screen != null else null
	if not fullscreen or view == null:
		return
	var pixels := Vector2i(get_tree().root.size)
	var scale := clampf(DisplayServer.screen_get_scale(), 1.0, 3.0)
	if view.get_frame_size() != pixels:
		view.resize(pixels, scale)

# ---- input --------------------------------------------------------------------------------------------------------------

func _input(event: InputEvent) -> void:
	if screen == null or leaving:
		return
	# Input to the page is you being here (DECISIONS 257): the server's idle time, which decides when the phone takes over.
	if world.get("sidecar") != null:
		world.sidecar.note_input(event)
	if event is InputEventKey:
		var pressed_key := event as InputEventKey
		if pressed_key.keycode == KEY_ALT and pressed_key.location != KEY_LOCATION_RIGHT:
			left_alt = pressed_key.pressed
		if answer_chord(pressed_key):
			# Left Alt+J: the answer sheet, open or closed; never the page's, its release neither.
			if pressed_key.pressed and not pressed_key.echo:
				toggle_sheet()
			if pressed_key.pressed:
				_eaten[_code(pressed_key)] = true
			get_viewport().set_input_as_handled()
			return
	if sheet_open():
		_sheet_input(event)
		return
	if event is InputEventKey and (not event.pressed or event.echo) and _eaten.has(_code(event as InputEventKey)):
		# Pressed in the sheet (or the chord) and still held after it closed: its repeats and its release aren't the
		# page's (Esc held on would open a game's menu). A fresh press is.
		if not event.pressed:
			_eaten.erase(_code(event as InputEventKey))
		get_viewport().set_input_as_handled()
		return
	if event is InputEventMouseButton and not event.pressed and _eaten_buttons.has(event.button_index):
		_eaten_buttons.erase(event.button_index)
		get_viewport().set_input_as_handled()
		return
	var view = screen.current()
	var focus := get_viewport().gui_get_focus_owner()
	var in_chrome := focus != null and chrome.is_ancestor_of(focus)
	# Typing in the address bar or a dialog's field: the field has the keys (Esc gives them back to the page).
	if event is InputEventKey and in_chrome and focus is LineEdit:
		if event.pressed and event.physical_keycode == KEY_ESCAPE:
			focus.release_focus()
			if focus == address:
				refresh()
			elif dialog.visible:
				_answer_dialog(false)
			get_viewport().set_input_as_handled()
		return
	if event is InputEventKey and dialog.visible:
		# A dialog is open: Enter answers it, Esc dismisses it, nothing reaches the page.
		if event.pressed and not event.echo:
			if event.physical_keycode in [KEY_ENTER, KEY_KP_ENTER]:
				_answer_dialog(true)
			elif event.physical_keycode == KEY_ESCAPE:
				_answer_dialog(false)
		get_viewport().set_input_as_handled()
		return
	# Looking round: the right button pressed off the page (or with Alt anywhere) turns the head while held, as the
	# right button does in the world; on the page it is the page's.
	if looking:
		if event is InputEventMouseMotion:
			player.rotate_y(-event.relative.x * Player.LOOK_SENSITIVITY)
			camera.rotation.x = clampf(camera.rotation.x - event.relative.y * Player.LOOK_SENSITIVITY, -1.1, 1.0)
			player.limit_look()
		elif event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_RIGHT and not event.pressed:
			_stop_looking()
		if event is InputEventMouse:
			get_viewport().set_input_as_handled()
			return
	if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_RIGHT and event.pressed and not pointer_locked \
			and not fullscreen and not _over_chrome(event.position) and (event.alt_pressed or _page_point(event.position).x < 0.0):
		_start_looking()
		get_viewport().set_input_as_handled()
		return
	if _over_notices and event is InputEventMouseMotion and not notices.hit(event.position):
		_over_notices = false
		Input.set_default_cursor_shape(Input.CURSOR_ARROW)  # the page's own comes back as the pointer meets it
	if event is InputEventMouse and not pointer_locked and notices.hit(event.position):
		_over_notices = true
		# The overlay's card or pill, while the page doesn't hold the pointer: a click opens the answer sheet (under a
		# pointer lock the pointer isn't there to click with: Alt+J is the way in).
		if hovering and view != null:
			view.mouse_leave()
			hovering = false
		if Input.mouse_mode == Input.MOUSE_MODE_HIDDEN:
			Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
		Input.set_default_cursor_shape(Input.CURSOR_POINTING_HAND)
		if event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
			open_sheet()
		get_viewport().set_input_as_handled()
		return
	if fullscreen and event is InputEventMouseMotion and not pointer_locked:
		# The bar comes down when the pointer touches the window's top edge, and goes when it leaves it.
		if event.position.y <= 2.0:
			bar_holder.visible = true
		elif bar_holder.visible and event.position.y > bar_holder.get_global_rect().end.y + 24.0 and not address.has_focus():
			bar_holder.visible = false
	if event is InputEventMouse:
		if not pointer_locked and _over_chrome(event.position):
			if hovering and view != null:
				view.mouse_leave()
				hovering = false
				Input.set_default_cursor_shape(Input.CURSOR_ARROW)
				if Input.mouse_mode == Input.MOUSE_MODE_HIDDEN:
					Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
			return
		if event is InputEventMouseButton and event.pressed and in_chrome:
			focus.release_focus()
	if view == null:
		return
	if event is InputEventKey:
		_key(event, view)
		get_viewport().set_input_as_handled()
	elif event is InputEventMouseMotion:
		if pointer_locked:
			view.mouse_delta(event.relative)
		else:
			var at := _page_point(event.position)
			if at.x >= 0.0:
				view.mouse_move(at)
				if not hovering:
					hovering = true
					_on_cursor(view.get_cursor())
			elif hovering:
				view.mouse_leave()
				hovering = false
				Input.set_default_cursor_shape(Input.CURSOR_ARROW)
				Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
		get_viewport().set_input_as_handled()
	elif event is InputEventMouseButton:
		_button(event, view)
		get_viewport().set_input_as_handled()
	elif event is InputEventPanGesture:
		var at := _page_point(event.position)
		if at.x >= 0.0:
			view.mouse_wheel(at, event.delta * 24.0)
		get_viewport().set_input_as_handled()

func _key(event: InputEventKey, view: Object) -> void:
	var key := event.keycode if event.keycode != KEY_NONE else event.physical_keycode
	if leaves(event, view):
		# The screen key again leaves (its release, too, is the game's, not the page's).
		if event.pressed and not event.echo:
			leave()
		return
	if key == KEY_F11:
		# Full screen and back (the window's own F11 waits while a screen is used, scripts/ui/chrome.gd).
		if event.pressed and not event.echo:
			set_fullscreen(not fullscreen)
		return
	if event.physical_keycode == KEY_ESCAPE:
		if event.pressed and not event.echo:
			esc_held = 0.0
			if pointer_locked:
				_unlock_pointer()
			if view.is_fullscreen():
				view.exit_fullscreen()
		elif not event.pressed:
			esc_held = -1.0
			_show_hint("")
		_to_page(view, event)
		return
	# While a game holds the pointer, every key is the game's: Ctrl is crouch, and Ctrl+W closed the tab mid-game
	# (and Ctrl+V typed the clipboard in). Esc gives the pointer back, and the shortcuts are the browser's again.
	if event.pressed and not pointer_locked:
		var ctrl := event.ctrl_pressed or event.meta_pressed
		if ctrl and key == KEY_L:
			# An agent screen's page is the records', not typed (agent_screen.gd).
			if not screen.fixed_page():
				_focus_address()
			return
		if ctrl and key == KEY_V and not event.alt_pressed:
			# The page's clipboard is the browser's own: yours is typed in.
			var text := DisplayServer.clipboard_get()
			if text != "":
				view.insert_text(text)
			return
		if key == KEY_F5 or (ctrl and key == KEY_R):
			view.reload(event.shift_pressed)
			return
		if event.alt_pressed and key == KEY_LEFT:
			view.go_back()
			return
		if event.alt_pressed and key == KEY_RIGHT:
			view.go_forward()
			return
		if ctrl and key == KEY_T:
			if not screen.fixed_page():
				screen.new_tab()
				_focus_address()
			return
		if ctrl and key == KEY_W:
			screen.close_tab(screen.active)
			return
		if ctrl and key == KEY_TAB and screen.tabs.size() > 1:
			var step := -1 if event.shift_pressed else 1
			screen.select_tab(posmod(screen.active + step, screen.tabs.size()))
			return
		if ctrl and key in [KEY_EQUAL, KEY_PLUS, KEY_KP_ADD]:
			_zoom(0.5)
			return
		if ctrl and key in [KEY_MINUS, KEY_KP_SUBTRACT]:
			_zoom(-0.5)
			return
		if ctrl and key in [KEY_0, KEY_KP_0]:
			_zoom(-zoom)
			return
	_to_page(view, event)

## A key to the page, kept while it is held (the sheet opening lets it go).
func _to_page(view: Object, event: InputEventKey) -> void:
	if event.pressed:
		_page_keys[_code(event)] = event
		_eaten.erase(_code(event))  # pressed again: this release will be the page's
	else:
		_page_keys.erase(_code(event))
	view.key(event)

## A key's identity for holding and letting go: where it is on the keyboard, else what it types.
static func _code(event: InputEventKey) -> int:
	return int(event.physical_keycode) if event.physical_keycode != KEY_NONE else int(event.keycode)

## Whether `event` is the answer sheet's chord: the physical Settings.ANSWER_KEY with left Alt alone held.
func answer_chord(event: InputEventKey) -> bool:
	return _code(event) == Settings.ANSWER_KEY and event.alt_pressed and left_alt \
		and not (event.ctrl_pressed or event.meta_pressed or event.shift_pressed)

## Whether `event` is the screen key leaving: bare (Ctrl+C still copies), and only while the page isn't typing into a
## text field (BrowserView.is_editing(): the browser says when one has the keyboard) or holding the pointer (a game).
func leaves(event: InputEventKey, view: Object) -> bool:
	if event.physical_keycode != Settings.screen_key() or event.ctrl_pressed or event.meta_pressed or event.alt_pressed:
		return false
	return not pointer_locked and not editing(view)

## Whether the page has a text field focused (the screen key is typed there, not leaving).
static func editing(view: Object) -> bool:
	return view != null and view.has_method("is_editing") and bool(view.call("is_editing"))

func _button(event: InputEventMouseButton, view: Object) -> void:
	var at := _page_point(event.position)
	if pointer_locked:
		at = Vector2(view.get_frame_size()) * 0.5
	match event.button_index:
		MOUSE_BUTTON_LEFT, MOUSE_BUTTON_RIGHT, MOUSE_BUTTON_MIDDLE:
			if at.x >= 0.0 or not event.pressed:
				var where := at if at.x >= 0.0 else Vector2.ZERO
				if event.pressed:
					_page_buttons[event.button_index] = where
					_eaten_buttons.erase(event.button_index)
				else:
					_page_buttons.erase(event.button_index)
				view.mouse_button(where, event.button_index, event.pressed)
		MOUSE_BUTTON_WHEEL_UP, MOUSE_BUTTON_WHEEL_DOWN, MOUSE_BUTTON_WHEEL_LEFT, MOUSE_BUTTON_WHEEL_RIGHT:
			if event.pressed and at.x >= 0.0:
				var notches := event.factor if event.factor > 0.0 else 1.0
				var delta := Vector2.ZERO
				match event.button_index:
					MOUSE_BUTTON_WHEEL_UP:
						delta.y = -WHEEL_STEP * notches
					MOUSE_BUTTON_WHEEL_DOWN:
						delta.y = WHEEL_STEP * notches
					MOUSE_BUTTON_WHEEL_LEFT:
						delta.x = -WHEEL_STEP * notches
					MOUSE_BUTTON_WHEEL_RIGHT:
						delta.x = WHEEL_STEP * notches
				if event.shift_pressed and delta.x == 0.0:
					delta = Vector2(delta.y, 0.0)
				view.mouse_wheel(at, delta)
		MOUSE_BUTTON_XBUTTON1:
			if event.pressed:
				view.go_back()
		MOUSE_BUTTON_XBUTTON2:
			if event.pressed:
				view.go_forward()

## The page's pixel under the pointer, or (-1, -1) off the glass (full screen: off the window).
func _page_point(position: Vector2) -> Vector2:
	if fullscreen and page_rect != null:
		var rect := page_rect.get_global_rect()
		var view = screen.current()
		if view == null or not rect.has_point(position) or rect.size.x <= 0.0:
			return Vector2(-1, -1)
		var size: Vector2 = Vector2(view.get_frame_size()) if view.has_frame() else Vector2(screen.resolution)
		return (position - rect.position) / rect.size * size
	if camera == null:
		return Vector2(-1, -1)
	return screen.page_point(camera.project_ray_origin(position), camera.project_ray_normal(position))

func _start_looking() -> void:
	_finish_ease()
	looking = true
	var view = screen.current() if screen != null else null
	if hovering and view != null:
		view.mouse_leave()
	hovering = false
	Input.set_default_cursor_shape(Input.CURSOR_ARROW)
	Input.mouse_mode = Input.MOUSE_MODE_CAPTURED

func _stop_looking() -> void:
	if looking:
		looking = false
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE

func _over_chrome(position: Vector2) -> bool:
	for control in [bar_holder, tabs_strip.get_parent(), dialog]:
		if control != null and control.is_visible_in_tree() and (control as Control).get_global_rect().has_point(position):
			return true
	return false

func _on_cursor(kind: int) -> void:
	if not hovering or pointer_locked:
		return
	if kind == CURSOR_NONE:
		Input.mouse_mode = Input.MOUSE_MODE_HIDDEN
		return
	if Input.mouse_mode == Input.MOUSE_MODE_HIDDEN:
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	Input.set_default_cursor_shape(CURSORS.get(kind, Input.CURSOR_ARROW))

func _on_pointer_lock(locked: bool) -> void:
	pointer_locked = locked
	if sheet_open():
		return  # the sheet has the pointer; closing it gives the page what it holds then
	Input.mouse_mode = Input.MOUSE_MODE_CAPTURED if locked else Input.MOUSE_MODE_VISIBLE
	if locked:
		_show_hint("The page has the mouse · Esc gives it back")

## A text field in the page took the keyboard or gave it back: the hint says how to leave now.
func _on_editing(_on: bool) -> void:
	if esc_held < 0.0 and not fullscreen:
		_show_hint("")

## Takes the pointer back from the page (it hears pointerlockchange, as with a real browser's Esc).
func _unlock_pointer() -> void:
	if pointer_locked:
		pointer_locked = false
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
		var view = screen.current() if screen != null else null
		if view != null:
			view.release_pointer()

## A page asked for its own full screen (a video's button) or left it: it fills the window, and goes back with it.
func _on_fullscreen(on: bool) -> void:
	if on and not fullscreen:
		set_fullscreen(true, true)
	elif not on and fullscreen and fullscreen_by_page:
		set_fullscreen(false)
	if on:
		_hint_until = Time.get_ticks_msec() / 1000.0 + FULLSCREEN_HINT_SECONDS
		_show_hint("Full screen · Esc leaves it")

func _zoom(step: float) -> void:
	var view = screen.current()
	if view == null:
		return
	zoom = clampf(zoom + step, -3.0, 4.0)
	view.set_zoom(zoom)

func _focus_address() -> void:
	address.grab_focus()
	address.select_all()

# ---- the answer sheet ---------------------------------------------------------------------------------------------------

func sheet_open() -> bool:
	return notices != null and notices.sheet_open()

func toggle_sheet() -> void:
	if sheet_open():
		close_sheet()
	else:
		open_sheet()

## Opens the answer sheet over the page. The page never hears it: what it holds is let go (a key-up for every key and
## button, Alt included), the pointer shows, and a game keeps its pointer lock without being told.
func open_sheet() -> void:
	if screen == null or leaving or sheet_open():
		return
	var view = screen.current()
	if view != null:
		for code in _page_keys:
			var up := (_page_keys[code] as InputEventKey).duplicate() as InputEventKey
			up.pressed = false
			up.echo = false
			view.key(up)
		for button in _page_buttons:
			view.mouse_button(_page_buttons[button], button, false)
		if hovering:
			view.mouse_leave()
	_held_before = {}
	for code in _page_keys:
		_held_before[code] = true
	_page_keys.clear()
	_page_buttons.clear()
	_sheet_keys.clear()
	_sheet_buttons.clear()
	hovering = false
	_stop_looking()
	esc_held = -1.0
	_show_hint("")
	if address != null and address.has_focus():
		address.release_focus()
	Input.set_default_cursor_shape(Input.CURSOR_ARROW)
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	notices.open_sheet()
	_show_hint("")

## Closes the sheet: the page has its input back, and a game the pointer it held (captured again, no click needed).
func close_sheet() -> void:
	if not sheet_open():
		return
	notices.close_sheet()
	for code in _sheet_keys:
		_eaten[code] = true
	for code in _held_before:
		_eaten[code] = true
	for button in _sheet_buttons:
		_eaten_buttons[button] = true
	_sheet_keys.clear()
	_sheet_buttons.clear()
	_held_before.clear()
	if pointer_locked:
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
	_show_hint("")

## While the sheet is open nothing reaches the page: the sheet's own controls take the mouse and a field it has focused
## the keys; Esc closes it, Left and Right step through it, a click beside it closes it; every other key is held back
## (Enter never presses a button). Keys held from before it opened, and presses in its first moment, are ignored.
func _sheet_input(event: InputEvent) -> void:
	var sheet = notices.sheet
	if event is InputEventKey:
		var key := event as InputEventKey
		var code := _code(key)
		if _held_before.has(code):
			if not key.pressed:
				_held_before.erase(code)
			get_viewport().set_input_as_handled()
			return
		if key.pressed:
			_sheet_keys[code] = true
		else:
			_sheet_keys.erase(code)
		if key.pressed and sheet.age() < AnswerSheet.SETTLE:
			get_viewport().set_input_as_handled()
			return
		if key.pressed and not key.echo and key.physical_keycode == KEY_ESCAPE:
			close_sheet()
			get_viewport().set_input_as_handled()
			return
		var focus := get_viewport().gui_get_focus_owner()
		if focus is LineEdit and sheet.contains(focus):
			return  # typed into its field: Enter there sends a typed answer
		if key.pressed and not key.echo and code in [KEY_LEFT, KEY_RIGHT] and not (key.alt_pressed or key.ctrl_pressed or key.meta_pressed):
			sheet.step(-1 if code == KEY_LEFT else 1)
		get_viewport().set_input_as_handled()
		return
	if event is InputEventMouseButton:
		var button := event as InputEventMouseButton
		if button.pressed:
			_sheet_buttons[button.button_index] = true
		else:
			_sheet_buttons.erase(button.button_index)
		if button.pressed and sheet.settled() < AnswerSheet.SETTLE:
			# Just opened, or just moved on to the next item: this press was meant for what was there before (a double
			# click, a game's fire button still going). It decides nothing.
			_sheet_buttons.erase(button.button_index)
			_eaten_buttons[button.button_index] = true
			get_viewport().set_input_as_handled()
			return
		if not sheet.rect().has_point(button.position):
			if button.pressed and button.button_index in [MOUSE_BUTTON_LEFT, MOUSE_BUTTON_RIGHT, MOUSE_BUTTON_MIDDLE]:
				close_sheet()
			get_viewport().set_input_as_handled()
		return
	if event is InputEventPanGesture and not sheet.rect().has_point((event as InputEventPanGesture).position):
		get_viewport().set_input_as_handled()

## The world's toasts would sit under the bar: while a screen is used they step aside (those up as it begins come back
## as it ends, if their time isn't up).
func _set_toasts_shown(on: bool) -> void:
	var toasts = ui.hud.get("toasts") if ui != null and ui.get("hud") != null else null
	if toasts != null and toasts.layer != null:
		toasts.layer.visible = on

## A toast while the screen is used (interface.gd toast()): one about a card, a question or an agent's find is the
## overlay's, which shows what needs you and its count, so it goes; any other (a download saved, an address the browser
## couldn't open, the Agora server not coming back) shows a moment in the screen's hint line now and is held, to come as
## a toast at the pause when you leave (the newest HELD_TOASTS, each once). Returns true: it is taken.
func takes_toast(text: String, action_text: String, action: Callable, seconds: float, key: String) -> bool:
	if key.begins_with("approval:") or key.begins_with("question:") or key.begins_with("find:"):
		# Taken unshown: a walk-over at the pause may not count it as already in front of you (finds.gd record_toasted()).
		if key.begins_with("approval:"):
			for id in key.trim_prefix("approval:").split("|"):
				_dropped["card:" + id] = true
		elif key.begins_with("question:"):
			_dropped[key] = true
		return true
	_held_toasts = _held_toasts.filter(func(held: Dictionary) -> bool: return held["text"] != text)
	_held_toasts.append({"text": text, "action_text": action_text, "action": action, "seconds": seconds, "key": key})
	if _held_toasts.size() > HELD_TOASTS:
		_held_toasts.pop_front()
	_flash(text)
	return true

## Whether a toast about `subject` ("card:<id>", "question:<id>", or a job by its question) came while a screen was in
## use and was taken unshown.
func dropped_toast(subject: String) -> bool:
	if _dropped.has(subject):
		return true
	if subject.begins_with("job:"):
		var ref := subject.trim_prefix("job:")
		return world.sidecar.questions.get("items", []).any(func(q): return str(q.get("job_id", "")) == ref \
			and _dropped.has("question:" + str(q.get("id", ""))))
	return false

## Says `text` in the hint line for FLASH_SECONDS (full screen too), then the hint goes back to what it says at rest.
func _flash(text: String) -> void:
	if hint == null:
		return
	_flash_until = Time.get_ticks_msec() / 1000.0 + FLASH_SECONDS
	_hint_until = maxf(_hint_until, _flash_until)
	hint.text = text
	if hint_box != null:
		hint_box.visible = true

## Leaving: the held toasts come, one by one, at the pause (scripts/breakpoints.gd).
func _let_out_toasts() -> void:
	var points = world.get("breakpoints")
	for held in _held_toasts:
		if points != null:
			points.toast(held["text"], held["action_text"], held["action"], held["seconds"], Callable(), held["key"])
		else:
			ui.toast(held["text"], held["action_text"], held["action"], held["seconds"], held["key"])
	_held_toasts.clear()

## Nothing held: entering, leaving.
func _clear_held() -> void:
	for held in [_page_keys, _page_buttons, _held_before, _sheet_keys, _sheet_buttons, _eaten, _eaten_buttons]:
		held.clear()
	left_alt = false

## The glass in use as the window shows it (the overlay keeps to the margin beside it), or an empty rect.
func glass_rect() -> Rect2:
	if screen == null or camera == null or fullscreen or not camera.is_inside_tree():
		return Rect2()
	var rect := Rect2()
	var first := true
	for corner: Vector3 in screen.glass_corners():
		if camera.is_position_behind(corner):
			return Rect2()
		var at := camera.unproject_position(corner)
		rect = Rect2(at, Vector2.ZERO) if first else rect.expand(at)
		first = false
	return rect

func _notification(what: int) -> void:
	if what == NOTIFICATION_APPLICATION_FOCUS_OUT:
		left_alt = false  # Alt+Tab away: its release never comes here

func _toggle_quiet() -> void:
	ScreenNotices.quiet = not ScreenNotices.quiet
	_refresh_quiet()

func _refresh_quiet() -> void:
	if quiet_button == null:
		return
	quiet_glyph.kind = "bell_off" if ScreenNotices.quiet else "bell"
	quiet_glyph.queue_redraw()
	quiet_button.tooltip_text = ("Quiet is on: what needs you goes straight to the pill, without a chime, until you close the game"
		if ScreenNotices.quiet else "Quiet: what needs you goes straight to the pill, without a chime, until you close the game")
	quiet_button.accessibility_name = "Quiet, on" if ScreenNotices.quiet else "Quiet, off"

# ---- the overlay ----------------------------------------------------------------------------------------------------------

func _build_chrome() -> void:
	if chrome != null:
		return
	chrome = Control.new()
	chrome.name = "ScreenChrome"
	chrome.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	chrome.mouse_filter = Control.MOUSE_FILTER_IGNORE
	ui.root.add_child(chrome)
	# Full screen: the page itself, over black, under the bar (hidden until then).
	backdrop = ColorRect.new()
	backdrop.name = "ScreenFullBackdrop"
	backdrop.color = Color.BLACK
	backdrop.mouse_filter = Control.MOUSE_FILTER_IGNORE
	backdrop.visible = false
	chrome.add_child(backdrop)
	backdrop.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	page_rect = TextureRect.new()
	page_rect.name = "ScreenFullPage"
	page_rect.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	page_rect.stretch_mode = TextureRect.STRETCH_SCALE
	# Drawn at the window's own pixels: one page pixel to one of the window's.
	page_rect.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	page_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	backdrop.add_child(page_rect)
	page_rect.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var holder := PanelContainer.new()
	bar_holder = holder
	holder.name = "ScreenBar"
	holder.theme_type_variation = "GlassButtonHolder"
	holder.custom_minimum_size = Vector2(minf(BAR_WIDTH, chrome.size.x - 48.0), BAR_HEIGHT)
	chrome.add_child(holder)
	holder.anchor_left = 0.5
	holder.anchor_right = 0.5
	holder.offset_top = Tokens.CHROME_TOP
	holder.grow_horizontal = Control.GROW_DIRECTION_BOTH
	var margin := MarginContainer.new()
	for side in ["left", "right"]:
		margin.add_theme_constant_override("margin_" + side, 10)
	holder.add_child(margin)
	bar = Kit.row(margin, 6)
	bar.name = "ScreenBarRow"
	back_button = Kit.icon_button(bar, "‹", func(): _with_view("go_back"), "Back", "Back · Alt+Left")
	forward_button = Kit.icon_button(bar, "›", func(): _with_view("go_forward"), "Forward", "Forward · Alt+Right")
	reload_button = Kit.icon_button(bar, "", _reload_or_stop, "Reload", "Reload · F5")
	reload_glyph = Glyph.new()
	reload_glyph.kind = "reload"
	reload_button.add_child(reload_glyph)
	reload_glyph.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	for b in [back_button, forward_button, reload_button]:
		b.theme_type_variation = "IconGhost"
		b.focus_mode = Control.FOCUS_NONE
	address = LineEdit.new()
	address.name = "Address"
	address.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	address.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	address.placeholder_text = "Search or type an address"
	address.select_all_on_focus = true
	address.accessibility_name = "Address"
	address.text_submitted.connect(_on_address_submitted)
	bar.add_child(address)
	var plus := Kit.icon_button(bar, "+", func():
		screen.new_tab()
		_focus_address(), "New tab", "New tab · Ctrl+T")
	plus.theme_type_variation = "IconGhost"
	plus.focus_mode = Control.FOCUS_NONE
	plus_button = plus
	var speaker := Glyph.new()
	speaker.kind = "speaker"
	speaker.custom_minimum_size = Vector2(24, 32)
	speaker.tooltip_text = "Volume"
	bar.add_child(speaker)
	volume = HSlider.new()
	volume.name = "Volume"
	volume.min_value = 0.0
	volume.max_value = 1.0
	volume.step = 0.01
	volume.custom_minimum_size = Vector2(96, 0)
	volume.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	volume.focus_mode = Control.FOCUS_NONE
	volume.accessibility_name = "Volume"
	volume.value_changed.connect(func(value: float): screen.set_volume(value))
	bar.add_child(volume)
	# Quiet: what needs you goes straight to the pill, without a chime (screen_notices.gd), for the session.
	quiet_button = Kit.icon_button(bar, "", _toggle_quiet, "Quiet")
	quiet_button.name = "Quiet"
	quiet_button.theme_type_variation = "IconGhost"
	quiet_button.focus_mode = Control.FOCUS_NONE
	quiet_glyph = Glyph.new()
	quiet_glyph.kind = "bell"
	quiet_button.add_child(quiet_glyph)
	quiet_glyph.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_refresh_quiet()
	var full_button := Kit.icon_button(bar, "", func(): set_fullscreen(not fullscreen), "Full screen", "Full screen · F11")
	full_button.name = "FullScreen"
	full_button.theme_type_variation = "IconGhost"
	full_button.focus_mode = Control.FOCUS_NONE
	fullscreen_glyph = Glyph.new()
	fullscreen_glyph.kind = "fullscreen"
	full_button.add_child(fullscreen_glyph)
	fullscreen_glyph.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var leave_button := Kit.button(bar, "Leave", leave, "Ghost")
	leave_button.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	leave_button.tooltip_text = "Leave the screen · %s, or hold Esc" % Settings.screen_key_name()
	leave_button.focus_mode = Control.FOCUS_NONE
	ui.add_glass(holder, BAR_HEIGHT * 0.5, "capsule")
	# The tabs, under the bar, when there are more than one.
	var strip_holder := PanelContainer.new()
	strip_holder.name = "ScreenTabs"
	strip_holder.theme_type_variation = "GlassButtonHolder"
	chrome.add_child(strip_holder)
	strip_holder.anchor_left = 0.5
	strip_holder.anchor_right = 0.5
	strip_holder.offset_top = Tokens.CHROME_TOP + BAR_HEIGHT + 8.0
	strip_holder.grow_horizontal = Control.GROW_DIRECTION_BOTH
	var strip_margin := MarginContainer.new()
	for side in ["left", "right"]:
		strip_margin.add_theme_constant_override("margin_" + side, 8)
	strip_holder.add_child(strip_margin)
	tabs_strip = Kit.row(strip_margin, 4)
	tabs_strip.name = "ScreenTabsRow"
	ui.add_glass(strip_holder, 18.0, "capsule")
	# A line of help at the bottom, and what Esc is doing.
	hint_box = PanelContainer.new()
	hint_box.name = "ScreenHint"
	hint_box.theme_type_variation = "GlassButtonHolder"
	hint_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	chrome.add_child(hint_box)
	hint_box.anchor_left = 0.5
	hint_box.anchor_right = 0.5
	hint_box.anchor_top = 1.0
	hint_box.anchor_bottom = 1.0
	hint_box.offset_bottom = -20.0
	hint_box.grow_horizontal = Control.GROW_DIRECTION_BOTH
	hint_box.grow_vertical = Control.GROW_DIRECTION_BEGIN
	var hint_margin := MarginContainer.new()
	for side in ["left", "right"]:
		hint_margin.add_theme_constant_override("margin_" + side, 16)
	for side in ["top", "bottom"]:
		hint_margin.add_theme_constant_override("margin_" + side, 6)
	hint_margin.mouse_filter = Control.MOUSE_FILTER_IGNORE
	hint_box.add_child(hint_margin)
	hint = Kit.label(hint_margin, "", "Caption", Tokens.SECONDARY)
	ui.add_glass(hint_box, 16.0, "capsule")
	# A page's alert, confirm or prompt; a download to save.
	dialog = PanelContainer.new()
	dialog.name = "ScreenDialog"
	dialog.theme_type_variation = "Card"
	dialog.visible = false
	chrome.add_child(dialog)
	dialog.set_anchors_preset(Control.PRESET_CENTER)
	dialog.grow_horizontal = Control.GROW_DIRECTION_BOTH
	dialog.grow_vertical = Control.GROW_DIRECTION_BOTH
	dialog.custom_minimum_size = Vector2(440, 0)
	var column := Kit.column(dialog, 12)
	dialog_text = Kit.paragraph(column, "", "Body", Tokens.PRIMARY)
	dialog_text.custom_minimum_size.x = 400
	dialog_field = LineEdit.new()
	dialog_field.name = "DialogField"
	dialog_field.text_submitted.connect(func(_text: String): _answer_dialog(true))
	column.add_child(dialog_field)
	var buttons := Kit.row(column, 8)
	buttons.alignment = BoxContainer.ALIGNMENT_END
	dialog_cancel = Kit.button(buttons, "Cancel", func(): _answer_dialog(false), "Ghost")
	dialog_ok = Kit.button(buttons, "OK", func(): _answer_dialog(true), "Primary")
	ui.add_glass(dialog, Tokens.RADIUS_CARD, "panel")
	chrome.visible = false

func _with_view(method: String) -> void:
	var view = screen.current() if screen != null else null
	if view != null:
		view.call(method)

func _reload_or_stop() -> void:
	var view = screen.current() if screen != null else null
	if view == null:
		return
	if view.is_loading():
		view.stop()
	else:
		view.reload(false)

func _on_address_submitted(text: String) -> void:
	var view = screen.current() if screen != null else null
	if view == null:
		return
	var why: String = view.navigate(text)
	if why != "":
		ui.toast(why)
		return
	address.release_focus()

## The bar as the page stands: its address (unless being typed), back and forward, reload or stop.
func refresh() -> void:
	if screen == null or chrome == null:
		return
	var view = screen.current()
	back_button.disabled = view == null or not view.can_go_back()
	forward_button.disabled = view == null or not view.can_go_forward()
	var loading: bool = view != null and view.is_loading()
	reload_glyph.kind = "stop" if loading else "reload"
	reload_glyph.queue_redraw()
	reload_button.tooltip_text = "Stop" if loading else "Reload · F5"
	# An agent screen's page follows its records: what it shows in words, nothing to type, no new tab.
	var fixed: bool = screen.fixed_page()
	address.editable = not fixed
	address.focus_mode = Control.FOCUS_NONE if fixed else Control.FOCUS_ALL
	plus_button.visible = not fixed
	if fixed:
		address.text = screen.address_words()
	elif not address.has_focus():
		address.text = "" if view == null or view.get_url() == "about:blank" else view.get_url()
	volume.set_value_no_signal(screen.volume)
	if esc_held < 0.0:
		_show_hint("")

func refresh_tabs() -> void:
	if screen == null or tabs_strip == null:
		return
	for child in tabs_strip.get_children():
		child.queue_free()
	var strip_holder := tabs_strip.get_parent().get_parent() as Control
	strip_holder.visible = screen.tabs.size() > 1
	for i in screen.tabs.size():
		var view = screen.tabs[i]
		var title: String = view.get_title() if view.get_title() != "" else view.get_url()
		if title.length() > 28:
			title = title.substr(0, 27) + "…"
		var tab := Kit.button(tabs_strip, title, screen.select_tab.bind(i), "Segment" if i != screen.active else "Primary")
		tab.focus_mode = Control.FOCUS_NONE
		tab.tooltip_text = view.get_title()
		var close := Kit.icon_button(tabs_strip, "×", screen.close_tab.bind(i), "Close tab", "Close tab · Ctrl+W")
		close.theme_type_variation = "IconGhost"
		close.focus_mode = Control.FOCUS_NONE
		close.custom_minimum_size = Vector2(24, 24)

func _show_hint(text: String) -> void:
	if hint == null or (text == "" and _flash_until > 0.0):
		return
	if text == "" and esc_held < 0.0:
		text = resting_hint()
	hint.text = text

## What the hint says while nothing else is going on: how to leave as things stand (the screen key types while the
## page has a text field focused, and is the game's while it holds the pointer).
func resting_hint() -> String:
	if sheet_open():
		return "The answer sheet has the keys · Esc or %s goes back" % Settings.answer_chord_name()
	if pointer_locked:
		return "The page has the mouse · Esc gives it back"
	var view = screen.current() if screen != null else null
	if editing(view):
		return "Typing in the page · hold Esc to leave · F11 full screen"
	return "%s or hold Esc to leave · F11 full screen · right-drag off the page to look round" % Settings.screen_key_name()

# ---- what the page asks ----------------------------------------------------------------------------------------------

## A page's alert (kind 0), confirm (1) or prompt (2).
func show_dialog(view: Object, request: int, kind: int, origin: String, message: String, default_text: String) -> void:
	var host := origin.get_slice("//", 1).get_slice("/", 0) if origin.contains("//") else origin
	dialog_text.text = "%s says:\n\n%s" % [host, message] if host != "" else message
	dialog_field.visible = kind == 2
	dialog_field.text = default_text
	dialog_cancel.visible = kind != 0
	dialog_ok.text = "OK"
	_dialog_answer = func(ok: bool): view.answer_dialog(request, ok, dialog_field.text)
	_open_dialog()

## A download: ask before anything is saved.
func ask_download(view: Object, download: int, file_name: String, size: int, _mime: String) -> void:
	var amount := "" if size <= 0 else " (%s)" % String.humanize_size(size)
	dialog_text.text = "Save “%s”%s to %s?" % [file_name, amount, BrowserEngine.downloads_dir().replace(OS.get_environment("HOME"), "~")]
	dialog_field.visible = false
	dialog_cancel.visible = true
	dialog_ok.text = "Save"
	_dialog_answer = func(ok: bool): view.answer_download(download, ok)
	_open_dialog()

func _open_dialog() -> void:
	dialog.visible = true
	if dialog_field.visible:
		dialog_field.grab_focus()
		dialog_field.select_all()

func _answer_dialog(ok: bool) -> void:
	if _dialog_answer.is_valid():
		_dialog_answer.call(ok)
	_close_dialog()

func _close_dialog() -> void:
	_dialog_answer = Callable()
	if dialog != null:
		dialog.visible = false

## A page's file chooser: the desktop's own (through its portal), or Godot's where there is none.
func choose_files(view: Object, request: int, mode: int, title: String, default_path: String, filters: PackedStringArray) -> void:
	var godot_mode := DisplayServer.FILE_DIALOG_MODE_OPEN_FILE
	match mode:
		1:
			godot_mode = DisplayServer.FILE_DIALOG_MODE_OPEN_FILES
		2:
			godot_mode = DisplayServer.FILE_DIALOG_MODE_OPEN_DIR
		3:
			godot_mode = DisplayServer.FILE_DIALOG_MODE_SAVE_FILE
	var patterns := PackedStringArray()
	for f in filters:
		if f.begins_with("."):
			patterns.append("*" + f)
	var start := default_path.get_base_dir() if default_path.contains("/") else OS.get_environment("HOME")
	var answer := func(status: bool, paths: PackedStringArray, _filter: int) -> void:
		view.choose_files(request, paths if status else PackedStringArray())
	if DisplayServer.has_feature(DisplayServer.FEATURE_NATIVE_DIALOG_FILE):
		DisplayServer.file_dialog_show(title if title != "" else "Choose a file for the page", start, default_path.get_file(),
			false, godot_mode, PackedStringArray([";".join(patterns)]) if not patterns.is_empty() else PackedStringArray(), answer)
	else:
		var picker := FileDialog.new()
		picker.access = FileDialog.ACCESS_FILESYSTEM
		picker.file_mode = [FileDialog.FILE_MODE_OPEN_FILE, FileDialog.FILE_MODE_OPEN_FILES, FileDialog.FILE_MODE_OPEN_DIR, FileDialog.FILE_MODE_SAVE_FILE][clampi(mode, 0, 3)]
		picker.current_dir = start
		picker.use_native_dialog = false
		ui.add_child(picker)
		var done := func(paths: PackedStringArray) -> void:
			view.choose_files(request, paths)
			picker.queue_free()
		picker.file_selected.connect(func(path: String): done.call(PackedStringArray([path])))
		picker.files_selected.connect(func(paths: PackedStringArray): done.call(paths))
		picker.dir_selected.connect(func(path: String): done.call(PackedStringArray([path])))
		picker.canceled.connect(func(): done.call(PackedStringArray()))
		picker.popup_centered_ratio(0.6)


## The bar's two drawn icons (the interface's typeface has no reload arrow or speaker): a reload arrow, a stop cross,
## a speaker. Drawn in the interface's ink, centred in its rect.
class Glyph extends Control:
	var kind := "reload"

	func _ready() -> void:
		mouse_filter = Control.MOUSE_FILTER_IGNORE if kind != "speaker" else Control.MOUSE_FILTER_PASS

	func _draw() -> void:
		var ink := Tokens.PRIMARY if kind != "speaker" else Tokens.SECONDARY
		var c := size * 0.5
		match kind:
			"reload":
				draw_arc(c, 6.5, deg_to_rad(-60.0), deg_to_rad(240.0), 24, ink, 1.6, true)
				var tip := c + Vector2(cos(deg_to_rad(-60.0)), sin(deg_to_rad(-60.0))) * 6.5
				draw_colored_polygon(PackedVector2Array([tip + Vector2(-3.6, -2.6), tip + Vector2(2.6, -3.4), tip + Vector2(1.2, 2.8)]), ink)
			"stop":
				draw_line(c + Vector2(-5, -5), c + Vector2(5, 5), ink, 1.6, true)
				draw_line(c + Vector2(-5, 5), c + Vector2(5, -5), ink, 1.6, true)
			"fullscreen", "windowed":
				# Four corners pointing out (fill the window) or in (back to the room).
				var out := kind == "fullscreen"
				for corner in [Vector2(-1, -1), Vector2(1, -1), Vector2(1, 1), Vector2(-1, 1)]:
					var tip: Vector2 = c + corner * (7.0 if out else 2.0)
					var back: Vector2 = -corner * 4.0 if out else corner * 4.0
					draw_polyline(PackedVector2Array([tip + Vector2(back.x, 0), tip, tip + Vector2(0, back.y)]), ink, 1.6, true)
			"bell", "bell_off":
				# A small bell (Quiet off), struck through (Quiet on).
				var top := c + Vector2(0, -1.5)
				draw_arc(top, 4.5, PI, TAU, 16, ink, 1.6, true)
				draw_line(top + Vector2(-4.5, 0), c + Vector2(-6, 4), ink, 1.6, true)
				draw_line(top + Vector2(4.5, 0), c + Vector2(6, 4), ink, 1.6, true)
				draw_line(c + Vector2(-7, 4), c + Vector2(7, 4), ink, 1.6, true)
				draw_circle(c + Vector2(0, 6.4), 1.5, ink)
				if kind == "bell_off":
					draw_line(c + Vector2(-7, -7), c + Vector2(7, 7), ink, 1.6, true)
			"speaker":
				draw_colored_polygon(PackedVector2Array([c + Vector2(-7, -2.5), c + Vector2(-4, -2.5), c + Vector2(0, -6),
					c + Vector2(0, 6), c + Vector2(-4, 2.5), c + Vector2(-7, 2.5)]), ink)
				draw_arc(c + Vector2(1, 0), 4.0, deg_to_rad(-50.0), deg_to_rad(50.0), 10, ink, 1.4, true)
				draw_arc(c + Vector2(1, 0), 7.0, deg_to_rad(-50.0), deg_to_rad(50.0), 12, ink, 1.4, true)
