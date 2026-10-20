extends Node3D
## A screen in the world with a real browser on it (DECISIONS 100): a wall monitor or TV you walk up to and use like
## a normal browser (the screen key, C, standing or seated: scripts/browser/screen_use.gd, DECISIONS 128), whose sound comes from its own two edges (a stereo pair of
## AudioStreamPlayer3D, the page's left and right channels, falling off with distance like a TV across a room).
## Reusable: the home base has two (scripts/browser/screens.gd: the office's wall screen and the living room's TV).
##
## Honest at every step: a checkout without the browser built says so on the glass, and so do a browser starting,
## stopped or failed, and a page that crashed. The picture is only ever the page the browser drew.
##
## It costs nothing until the player first comes near (WAKE_DISTANCE): then the browser starts and the screen's page
## opens (the last one it showed, else `home_url`). Out of sight or far off it stops painting (its page still runs, so
## music plays on); idle it paints at most IDLE_FPS a second, in use as often as the monitor shows a frame (use_fps()).
const BrowserEngine = preload("res://scripts/browser/browser_engine.gd")
const SHADER := preload("res://scripts/browser/world_screen.gdshader")
const Typeface = preload("res://scripts/typeface.gd")
const Settings = preload("res://scripts/ui/settings.gd")

signal tabs_changed
signal page_changed

## Which screen this is (where it keeps its last page and volume).
@export var screen_id := "lodge"
## The glass, in metres (a 75-inch panel by default).
@export var panel_size := Vector2(1.66, 0.934)
## The page's size in device pixels, and device pixels per CSS pixel (1.5: a page 1280 CSS pixels wide, sharp
## at 1920, readable from a sofa).
@export var resolution := Vector2i(1920, 1080)
@export var page_scale := 1.5
## Whose browser profile it shows: the owner's own screens "owner"; an agent screen (agent_screen.gd) "agents", which
## the browser keeps to the Agora server's agent pages (and the owner's never loads those).
@export var profile := BrowserEngine.OWNER_PROFILE
## Whether it keeps the page it last showed for next time (the owner's screens do; an agent screen's page follows
## the records instead).
@export var remember_page := true
@export var home_url := "https://duckduckgo.com/"
## From the panel's centre down to the floor in front of it (the use spot: where the screen is measured from).
@export var floor_below := 1.9
## Indoors the sound gets a little of the room (a short reverb).
@export var indoors := true
@export var label := "the screen"

const WAKE_DISTANCE := 14.0
const SHOW_DISTANCE := 30.0
const IDLE_FPS := 30
## In use, the page paints as often as the monitor refreshes (a game on a 144 Hz monitor gets 144), within these.
const USE_FPS_MIN := 60
const USE_FPS_MAX := 240
const BEZEL := 0.014
const DEPTH := 0.035
## How far in front of the glass its use spot is, on the floor (where pictures stand to use it, and what "near" means).
const USE_SPOT := 1.6
## The screens' sound bus: the master's, with a little room.
const BUS := "Screens"
## The group of what a seat can face (scripts/seating/seating.gd SCREENS).
const SEAT_GROUP := "screens"
const DEFAULT_VOLUME := 0.8

var world: Node3D
var panel: MeshInstance3D
var material: ShaderMaterial
var caption: Label3D
var use_spot: Node3D
var notifier: VisibleOnScreenNotifier3D
## Open pages (BrowserView objects) and which shows; each has its own pair of speakers (`speakers[view id]`), so a
## song in a page you switched away from plays on.
var tabs: Array = []
var active := -1
var speakers := {}
## "unbuilt", "headless", "off", "starting", "live", "failed".
var state := "off"
var reason := ""
var in_use := false
## Words the glass shows instead of the page while there is nothing true to show on it ("" to show the page): an
## agent screen with the Agora server away, say. The page paints nothing meanwhile.
var notice := ""
var volume := DEFAULT_VOLUME
var _clock := 0.0
var _on := 0.0
var _gloss := 1.0
var _painting := {}
var _exposure := 1.0
## Pages kept across a world reload in place (the world is rebuilt; the browser and its pages are not).
static var parked := {}
## Tests set this to run a screen's browser in a headless run (it draws off screen either way).
static var run_headless := false

func _ready() -> void:
	_build()
	set_process(false)
	# Seats facing it offer it (scripts/seating/seating.gd links every node in this group to the seats that look at it,
	# and asks seated_prompt() and seated_use()).
	add_to_group(SEAT_GROUP)

func setup(owner_world: Node3D) -> void:
	world = owner_world
	volume = float(_settings().get_value(screen_id, "volume", DEFAULT_VOLUME))
	# Not among the world's interactables: E sits and talks; the screen key uses the screen in view (screen_use.gd).
	if not BrowserEngine.built():
		_set_state("unbuilt")
	elif DisplayServer.get_name() == "headless" and not run_headless:
		_set_state("headless")
	else:
		_set_state("off")
		if parked.has(screen_id):
			_adopt(parked[screen_id])
			parked.erase(screen_id)
		set_process(true)

func _exit_tree() -> void:
	# A world reloading in place hands its pages to the next one (the browser keeps running between them).
	if not tabs.is_empty():
		for view in tabs:
			view.set_speakers(null, null)
			view.set_hidden(true)
		parked[screen_id] = {"tabs": tabs.duplicate(), "active": active}

# ---- the object --------------------------------------------------------------------------------------------------

func _build() -> void:
	var frame := MeshInstance3D.new()
	frame.name = "Bezel"
	var box := BoxMesh.new()
	box.size = Vector3(panel_size.x + BEZEL * 2.0, panel_size.y + BEZEL * 2.0, DEPTH)
	frame.mesh = box
	frame.position.z = DEPTH * 0.5
	var satin := StandardMaterial3D.new()
	satin.albedo_color = Color(0.028, 0.03, 0.033)
	satin.roughness = 0.38
	satin.metallic = 0.55
	frame.material_override = satin
	add_child(frame)
	panel = MeshInstance3D.new()
	panel.name = "Panel"
	var quad := QuadMesh.new()
	quad.size = panel_size
	panel.mesh = quad
	panel.position.z = DEPTH + 0.0006
	material = ShaderMaterial.new()
	material.shader = SHADER
	panel.material_override = material
	add_child(panel)
	caption = Label3D.new()
	caption.name = "Caption"
	caption.font = Typeface.file(400)
	caption.font_size = 44
	caption.pixel_size = 0.0009
	caption.width = panel_size.x * 0.8 / caption.pixel_size
	caption.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	caption.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	caption.modulate = Color(0.72, 0.78, 0.84)
	caption.outline_size = 0
	caption.shaded = false
	caption.double_sided = false
	caption.position.z = DEPTH + 0.002
	add_child(caption)
	use_spot = Node3D.new()
	use_spot.name = "UseSpot"
	use_spot.position = Vector3(0.0, -floor_below, USE_SPOT)
	add_child(use_spot)
	notifier = VisibleOnScreenNotifier3D.new()
	notifier.name = "Seen"
	notifier.aabb = AABB(Vector3(-panel_size.x * 0.5, -panel_size.y * 0.5, 0.0), Vector3(panel_size.x, panel_size.y, DEPTH))
	add_child(notifier)

## Two speakers per page at the panel's edges, facing the room: left and right channels.
func _speakers_for(view: Object) -> Array:
	var id: int = view.get_id()
	if speakers.has(id):
		return speakers[id]
	var pair: Array = []
	for side in [-1.0, 1.0]:
		var speaker := AudioStreamPlayer3D.new()
		speaker.name = "Speaker%s_%d" % ["L" if side < 0.0 else "R", id]
		speaker.position = Vector3(side * (panel_size.x * 0.5 + 0.02), -panel_size.y * 0.3, DEPTH)
		# A speaker's forward is its -Z; the room is the screen's +Z.
		speaker.rotation.y = PI
		speaker.attenuation_model = AudioStreamPlayer3D.ATTENUATION_INVERSE_DISTANCE
		speaker.unit_size = 3.0
		speaker.max_db = 2.0
		speaker.max_distance = 32.0
		# Twice the project's 3D panning (0.5): a TV's left and right read as left and right from the sofa.
		speaker.panning_strength = 2.0
		speaker.emission_angle_enabled = true
		speaker.emission_angle_degrees = 75.0
		speaker.emission_angle_filter_attenuation_db = -14.0
		speaker.attenuation_filter_cutoff_hz = 6000.0
		speaker.attenuation_filter_db = -18.0
		speaker.doppler_tracking = AudioStreamPlayer3D.DOPPLER_TRACKING_DISABLED
		speaker.bus = _bus()
		speaker.volume_db = linear_to_db(maxf(volume, 0.0001))
		add_child(speaker)
		pair.append(speaker)
	speakers[id] = pair
	return pair

func _bus() -> String:
	if not indoors:
		return "Master"
	if AudioServer.get_bus_index(BUS) < 0:
		AudioServer.add_bus()
		var index := AudioServer.bus_count - 1
		AudioServer.set_bus_name(index, BUS)
		AudioServer.set_bus_send(index, "Master")
		# A little of the room: a short, damped reverb under the dry sound.
		var room := AudioEffectReverb.new()
		room.room_size = 0.32
		room.damping = 0.65
		room.spread = 0.8
		room.hipass = 0.15
		room.dry = 1.0
		room.wet = 0.11
		room.predelay_msec = 12.0
		AudioServer.add_bus_effect(index, room)
	return BUS

# ---- state ---------------------------------------------------------------------------------------------------------

## What the screen key offers here (the prompt's words after its keycap).
func prompt() -> String:
	match state:
		"unbuilt":
			return "Use screen (the browser isn't built)"
		"failed":
			return "Start the screen's browser again"
	return "Use screen"

func _set_state(new_state: String, why: String = "") -> void:
	state = new_state
	reason = why
	_refresh_caption()
	page_changed.emit()

func _refresh_caption() -> void:
	var words := ""
	match state:
		"unbuilt":
			words = BrowserEngine.status_words("unbuilt")
		"headless":
			words = "The browser runs only in a window."
		"off":
			words = notice if notice != "" else "%s · use the screen" % Settings.screen_key_name()
		"starting":
			words = BrowserEngine.status_words("starting")
		"failed":
			words = reason + "\n%s starts it again." % Settings.screen_key_name()
		"live":
			var view = current()
			if notice != "":
				words = notice
			elif view == null:
				words = "No page open."
			elif view.get_meta("crashed", "") != "":
				words = "%s\nReload to try again." % view.get_meta("crashed")
			elif not view.has_frame():
				words = "Loading…"
	caption.text = words
	caption.visible = words != ""

func current() -> Object:
	return tabs[active] if active >= 0 and active < tabs.size() else null

func showing_picture() -> bool:
	var view = current()
	return state == "live" and notice == "" and view != null and view.has_frame() and view.get_meta("crashed", "") == ""

## The page a screen opens when it wakes: the one it last showed, else its home page. (An agent screen's is the page of
## the run its records select.)
func start_url() -> String:
	return str(_settings().get_value(screen_id, "url", home_url)) if remember_page else home_url

## Whether the page is fixed by the screen rather than typed (an agent screen): no address to type, no new tabs.
func fixed_page() -> bool:
	return false

## What the bar's address field says while it can't be typed in ("" shows the page's own address).
func address_words() -> String:
	return ""

## Shows `words` on the glass instead of the page ("" gives the page back).
func set_notice(words: String) -> void:
	if words == notice:
		return
	notice = words
	_refresh_caption()
	_update_painting(true)
	page_changed.emit()

# ---- life ------------------------------------------------------------------------------------------------------------

## The screen key at the screen (screen_use.gd use_in_view()), standing or from a seat (`seated`): the controller
## turns the eye to it and narrows the view onto it. Unbuilt, headless or failed to start, it says so instead.
func use(seated := false) -> void:
	match state:
		"unbuilt":
			_toast("The browser isn't built on this computer: tools/build_browser.sh builds it (README, \"The world browser\").")
			return
		"headless":
			_toast("The browser runs only in a window.")
			return
	if state != "live" and not wake():
		return
	if seated:
		# Seen from the seat's own eyes (F5's view of yourself seated gives way first).
		var seating = world.get("seating") if world != null else null
		if seating != null and seating.get("view") == "third" and seating.has_method("toggle_view"):
			seating.toggle_view()
	var controller = world.get("screen_use") if world != null else null
	if controller != null:
		controller.enter(self, seated)

## Standing at it (what the screen key did before it was the screen key's: tests, tools).
func interact() -> void:
	use(false)

## What the screen key offers from a seat facing it (scripts/seating/ links seats to the screens they face), or ""
## for nothing: headless, a seat offers only getting up.
func seated_prompt(_seat: Node3D) -> String:
	return "" if state == "headless" else prompt()

## Used from a seat facing it.
func seated_use(_seat: Node3D) -> void:
	use(true)

## The middle of the glass, in the world.
func glass_centre() -> Vector3:
	return global_transform * Vector3(0.0, 0.0, DEPTH + 0.0006)

## The glass's four corners, in the world (top left, top right, bottom right, bottom left).
func glass_corners() -> Array[Vector3]:
	var corners: Array[Vector3] = []
	for c: Vector2 in [Vector2(-1, 1), Vector2(1, 1), Vector2(1, -1), Vector2(-1, -1)]:
		corners.append(global_transform * Vector3(c.x * panel_size.x * 0.5, c.y * panel_size.y * 0.5, DEPTH + 0.0006))
	return corners

## A view from `eye` looking at the glass's middle, upright (screens.gd's pictures from a seat).
func seated_view(eye: Vector3) -> Transform3D:
	var centre := global_transform * Vector3(0.0, 0.0, DEPTH)
	return Transform3D(Basis.looking_at(centre - eye, Vector3.UP), eye)

## Starts the browser and opens this screen's page, if not already. False when it can't.
func wake() -> bool:
	if state in ["unbuilt", "headless"]:
		return false
	if state == "live" and not tabs.is_empty():
		return true
	if not BrowserEngine.start():
		_set_state("failed", BrowserEngine.status_words(BrowserEngine.status()))
		return false
	_set_state("starting")
	var view = BrowserEngine.open(profile, start_url(), resolution, page_scale, IDLE_FPS)
	if view == null:
		_set_state("failed", BrowserEngine.status_words(BrowserEngine.status()))
		return false
	add_tab(view, true)
	_set_state("live")
	return true

func _adopt(saved: Dictionary) -> void:
	for view in saved.get("tabs", []):
		if view != null and not view.is_closed():
			add_tab(view, false)
	if not tabs.is_empty():
		select_tab(clampi(int(saved.get("active", 0)), 0, tabs.size() - 1))
		_set_state("live")

func add_tab(view: Object, activate: bool) -> void:
	tabs.append(view)
	var pair := _speakers_for(view)
	view.set_speakers(pair[0], pair[1])
	view.frame_drawn.connect(_on_view_changed.bind(view))
	view.address_changed.connect(_on_address.bind(view))
	view.title_changed.connect(func(_title: String): _on_view_changed(view))
	view.loading_changed.connect(func(_loading: bool): _on_view_changed(view))
	view.popup_opened.connect(func(popup: Object, foreground: bool): add_tab(popup, foreground))
	view.closed.connect(_on_closed.bind(view))
	view.crashed.connect(func(why: String):
		view.set_meta("crashed", why)
		_on_view_changed(view))
	view.notice.connect(_toast)
	# A page holds the pointer only while someone uses the screen.
	view.pointer_lock_changed.connect(func(locked: bool):
		if locked and (not in_use or view != current()):
			view.release_pointer())
	view.clipboard.connect(func(text: String): DisplayServer.clipboard_set(text))
	view.dialog_requested.connect(_on_dialog.bind(view))
	view.file_dialog_requested.connect(_on_file_dialog.bind(view))
	view.download_asked.connect(_on_download_asked.bind(view))
	view.download_changed.connect(_on_download_changed.bind(view))
	if activate or active < 0:
		select_tab(tabs.size() - 1)
	else:
		view.set_hidden(true)
	tabs_changed.emit()

func select_tab(index: int) -> void:
	if index < 0 or index >= tabs.size():
		return
	active = index
	_painting.clear()
	for i in tabs.size():
		var view = tabs[i]
		if i != index:
			view.set_hidden(true)
			_painting[view.get_id()] = false
	var view = tabs[index]
	material.set_shader_parameter("page", view.get_texture())
	view.set_frame_rate(use_fps() if in_use else IDLE_FPS)
	_update_painting(true)
	if in_use:
		view.set_focused(true)
	_refresh_caption()
	page_changed.emit()
	tabs_changed.emit()

func close_tab(index: int) -> void:
	if index < 0 or index >= tabs.size():
		return
	tabs[index].close()

func new_tab(url: String = "") -> void:
	if fixed_page() and not tabs.is_empty():
		return
	var view = BrowserEngine.open(profile, url if url != "" else (start_url() if fixed_page() else home_url), resolution, page_scale, use_fps() if in_use else IDLE_FPS)
	if view != null:
		add_tab(view, true)

func _on_closed(view: Object) -> void:
	var index := tabs.find(view)
	if index < 0:
		return
	tabs.remove_at(index)
	var id: int = view.get_id()
	for speaker in speakers.get(id, []):
		speaker.queue_free()
	speakers.erase(id)
	if tabs.is_empty():
		active = -1
		if state == "live":
			# The last page closed itself (window.close()): the screen opens its home page again.
			new_tab()
	else:
		select_tab(clampi(index - 1 if index > 0 else 0, 0, tabs.size() - 1))
	tabs_changed.emit()

func _on_view_changed(view: Object) -> void:
	if view == current():
		_refresh_caption()
		page_changed.emit()

func _on_address(url: String, view: Object) -> void:
	if view.has_meta("crashed"):
		view.remove_meta("crashed")
	if view == current() and remember_page and url.begins_with("http"):
		var settings := _settings()
		settings.set_value(screen_id, "url", url)
		_save_settings(settings)
	_on_view_changed(view)

func set_volume(linear: float) -> void:
	volume = clampf(linear, 0.0, 1.0)
	for pair in speakers.values():
		for speaker in pair:
			speaker.volume_db = linear_to_db(maxf(volume, 0.0001))
	var settings := _settings()
	settings.set_value(screen_id, "volume", volume)
	_save_settings(settings)

func _process(delta: float) -> void:
	var target_on := 1.0 if showing_picture() else 0.0
	if _on != target_on:
		_on = move_toward(_on, target_on, delta * 4.0)
		material.set_shader_parameter("on", _on)
		caption.visible = caption.text != "" and _on < 0.5
	# Switched off it is dark glass that catches the room; showing a page, a matte panel with a hint of the room;
	# in use, the page alone.
	var target_gloss := 1.0 if target_on == 0.0 else (0.0 if in_use else 0.3)
	if _gloss != target_gloss:
		_gloss = move_toward(_gloss, target_gloss, delta * 3.0)
		material.set_shader_parameter("gloss", _gloss)
	_clock -= delta
	if _clock > 0.0:
		return
	_clock = 0.25
	_follow_exposure()
	var near := _player_distance()
	if state == "off" and near < WAKE_DISTANCE:
		wake()
	if state == "starting" or state == "live":
		_update_painting(false)
		if state == "starting" and BrowserEngine.status() == "ready":
			_set_state("live")
		elif BrowserEngine.status() == "stopped" and state == "live":
			_set_state("failed", "The browser stopped.")
			tabs.clear()
			active = -1

## The panel's light is divided by the scene's exposure (world_screen.gdshader), so a page shows its own colours under
## any of the world's lights (dusk opens the exposure up).
func _follow_exposure() -> void:
	if not is_inside_tree():
		return
	var environment := get_world_3d().environment if get_world_3d() != null else null
	var camera := get_viewport().get_camera_3d()
	if camera != null and camera.environment != null:
		environment = camera.environment
	var exposure := environment.tonemap_exposure if environment != null else 1.0
	if not is_equal_approx(_exposure, exposure):
		_exposure = exposure
		material.set_shader_parameter("exposure", exposure)

## Paints the active page only while it can be seen (in view, within SHOW_DISTANCE) or is in use.
func _update_painting(force: bool) -> void:
	var view = current()
	if view == null:
		return
	# (A headless run has no camera to be seen by: a test that runs the browser there counts the screen as seen.)
	var in_view := notifier.is_on_screen() or (run_headless and DisplayServer.get_name() == "headless")
	var seen := notice == "" and (in_use or (_player_distance() < SHOW_DISTANCE and in_view))
	var id: int = view.get_id()
	if force or _painting.get(id, null) != seen:
		_painting[id] = seen
		view.set_hidden(not seen)

func _player_distance() -> float:
	var player = world.get("player") if world != null else null
	if player == null or not is_instance_valid(player) or not is_inside_tree():
		return INF
	return (player as Node3D).global_position.distance_to(use_spot.global_position)

# ---- the use (scripts/browser/screen_use.gd calls these) ---------------------------------------------------------------

static func use_fps() -> int:
	var hz := DisplayServer.screen_get_refresh_rate()
	return clampi(roundi(hz), USE_FPS_MIN, USE_FPS_MAX) if hz > 0.0 else USE_FPS_MIN

func begin_use() -> void:
	in_use = true
	var view = current()
	if view != null:
		view.set_frame_rate(use_fps())
		view.set_focused(true)
	_update_painting(true)

func end_use() -> void:
	in_use = false
	var view = current()
	if view != null:
		view.set_frame_rate(IDLE_FPS)
		view.set_focused(false)
		view.mouse_leave()
	_update_painting(true)

## The page's pixel under a world-space ray, or (-1, -1) when the ray misses the glass.
func page_point(origin: Vector3, direction: Vector3) -> Vector2:
	var to_local := global_transform.affine_inverse()
	var o := to_local * origin
	var d := to_local.basis * direction
	var z := DEPTH + 0.0006
	if absf(d.z) < 0.000001:
		return Vector2(-1, -1)
	var t := (z - o.z) / d.z
	if t <= 0.0:
		return Vector2(-1, -1)
	var hit := o + d * t
	var uv := Vector2(hit.x / panel_size.x + 0.5, 0.5 - hit.y / panel_size.y)
	if uv.x < 0.0 or uv.x > 1.0 or uv.y < 0.0 or uv.y > 1.0:
		return Vector2(-1, -1)
	var view = current()
	var size: Vector2 = Vector2(view.get_frame_size()) if view != null and view.has_frame() else Vector2(resolution)
	return uv * size

# ---- what a page asks while nobody is using the screen ------------------------------------------------------------------

func _controller():
	var controller = world.get("screen_use") if world != null else null
	return controller if controller != null and controller.screen == self else null

func _on_dialog(request: int, kind: int, origin: String, message: String, default_text: String, view: Object) -> void:
	var controller = _controller()
	if controller != null:
		controller.show_dialog(view, request, kind, origin, message, default_text)
	else:
		view.answer_dialog(request, kind == 0, "")

func _on_file_dialog(request: int, mode: int, title: String, default_path: String, filters: PackedStringArray, view: Object) -> void:
	var controller = _controller()
	if controller != null:
		controller.choose_files(view, request, mode, title, default_path, filters)
	else:
		view.choose_files(request, PackedStringArray())

func _on_download_asked(download: int, file_name: String, size: int, mime: String, view: Object) -> void:
	var controller = _controller()
	if controller != null:
		controller.ask_download(view, download, file_name, size, mime)
	else:
		view.answer_download(download, false)
		_toast("A page wanted to download “%s”; use the screen to save it." % file_name)

func _on_download_changed(_download: int, _received: int, _total: int, done: bool, failed: bool, path: String, _view: Object) -> void:
	if done:
		_toast("Saved %s" % path.replace(OS.get_environment("HOME"), "~"))
	elif failed:
		_toast("The download of %s stopped." % path.get_file())

func _toast(text: String) -> void:
	if world != null and world.get("ui") != null:
		world.ui.toast(text)

# ---- what it remembers (in the browser's own private folder, beside the profiles) -----------------------------------------

func _settings() -> ConfigFile:
	var settings := ConfigFile.new()
	settings.load(BrowserEngine.profile_root().path_join("screens.cfg"))
	return settings

func _save_settings(settings: ConfigFile) -> void:
	# Only once the browser has made its private folder (0700).
	if DirAccess.dir_exists_absolute(BrowserEngine.profile_root()):
		settings.save(BrowserEngine.profile_root().path_join("screens.cfg"))
