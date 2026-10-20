extends RefCounted
## The Browser: the user's own web browser in a panel (B), on the world browser (DECISIONS 100, 123): Chromium in a
## process tree of its own (scripts/browser/browser_engine.gd, browser/), in the owner's profile (the same as the home's
## screens: AGORA_HOME/browser/owner, never the agents'), its page drawn into a texture this panel shows. The user's
## mouse, wheel, keys and pasted text go to the page. No contractor has any part in it, no model sees it, and nothing a
## contractor makes loads into it (the host keeps the agent pages out of this profile, browser/protocol's policy.rs).
## It replaced the Agora server's headless Chrome (DECISIONS 55), which streamed pictures over the world's connection.
##   Content > Toolbar [PageBack, PageForward, Reload, Address]
##             PageFrame > PageView (the page; it takes the keyboard once clicked)
##             StatusRow [StatusDot, StatusLine, StartAgain]
## Where the browser isn't built (tools/build_browser.sh; Linux only for now) the panel says so; headless (the tests)
## it says it runs only in a window. The page is drawn only while it shows in the panel, at the panel's size; otherwise
## it paints nothing and is silent (muted), and keeps its place for next time. Escape keeps its
## meaning everywhere (it closes the panel). Ctrl+V pastes your clipboard into the page, Ctrl+C and X copy the page's
## selection to it (the browser's own clipboard is its own), Ctrl+L goes to the address.
const Tokens = preload("res://scripts/ui/tokens.gd")
const Kit = preload("res://scripts/ui/kit.gd")
const BrowserEngine = preload("res://scripts/browser/browser_engine.gd")
const VIEW := "browser"
const HOME_URL := "https://duckduckgo.com/"
## A resize is told once the panel has kept its size this long (it animates between sizes).
const RESIZE_DELAY := 0.25
## Device pixels per notch of a mouse wheel, as the world's screens.
const WHEEL_STEP := 100.0
## Frames a second while the page shows in the panel.
const PANEL_FPS := 60
## A notice (a dismissed message box, a refused download) stays on the status line this long.
const NOTICE_SECONDS := 12.0
## The server takes at most this much pasted text at once (and so does this).
const MAX_PASTE := 20000
## CEF cursor kinds (agora_browser_protocol::cursor) as Godot's.
const CURSORS := {0: Control.CURSOR_ARROW, 1: Control.CURSOR_POINTING_HAND, 2: Control.CURSOR_IBEAM, 3: Control.CURSOR_WAIT,
	4: Control.CURSOR_CROSS, 5: Control.CURSOR_MOVE, 6: Control.CURSOR_HSIZE, 7: Control.CURSOR_VSIZE,
	8: Control.CURSOR_FORBIDDEN, 9: Control.CURSOR_HELP, 11: Control.CURSOR_BUSY, 12: Control.CURSOR_DRAG}

## Something the toolbar or the status line shows changed.
signal changed

var ui: CanvasLayer
## Opens a page of the owner's profile: (url, size in device pixels, device pixels per CSS pixel, fps) -> a BrowserView
## or null; and starts the browser. Tests swap them for stand-ins.
var open_page: Callable = func(url: String, size: Vector2i, scale: float, fps: int) -> Object:
	return BrowserEngine.open(BrowserEngine.OWNER_PROFILE, url, size, scale, fps)
var start_engine: Callable = func() -> bool: return BrowserEngine.start()
var engine_status: Callable = func() -> String: return BrowserEngine.status()
## Tests set this to run the panel's browser in a headless run (it draws off screen either way).
static var run_headless := false
## Tests set these to see what a computer without the browser built shows, or to drive the panel with stand-in pages
## where it isn't built, whatever this one has.
static var pretend_unbuilt := false
static var pretend_built := false

var view: TextureRect
var address: LineEdit
var back_button: Button
var forward_button: Button
var reload_button: Button
var status_dot: Panel
var status_line: Label
var start_again: Button
## The pages, the one shown last (a page's new window goes on top; closing it, or Back with nowhere back to go, returns
## to the one under it).
var pages: Array = []
## The page's picture (its view's own texture), or null while there is none to show.
var texture: Texture2D
## What the page is drawn at now ({width, height, scale}: interface pixels and device pixels per one); {} while nothing
## shows it.
var shown := {}
var resize_waiting := false
## The page's own sound: one player of both channels (the panel has no place in the world).
var speaker: AudioStreamPlayer
## The notice on show, and until when (ticks, ms); a line of this world's own for a moment ("Copied.").
var notice := ""
var notice_until := 0
var local_notice := ""
## While the page shows, how the browser stands is looked at twice a second (a browser that stopped says so).
var poll_timer: Timer

func setup(owner_ui: CanvasLayer) -> void:
	ui = owner_ui
	poll_timer = Timer.new()
	poll_timer.name = "BrowserPoll"
	poll_timer.wait_time = 0.5
	poll_timer.timeout.connect(poll)
	ui.add_child(poll_timer)
	# The world going (closing, or reloading in place): the pages go with it (each holds what this panel connected to it).
	ui.tree_exiting.connect(func():
		for page in pages:
			page.close()
		forget_all())

## The browser stopped or failed: its pages are gone (Start again opens one), and that is said.
func poll() -> void:
	var engine := str(engine_status.call())
	if (engine == "stopped" or engine.begins_with("failed")) and not pages.is_empty():
		forget_all()
		texture = null
	refresh()

## "" when the browser can run here, else why not, in the words the panel says.
func unavailable() -> String:
	if pretend_unbuilt or not (pretend_built or BrowserEngine.built()):
		if OS.get_name() != "Linux":
			return "The browser runs on Linux for now."
		return "The browser isn't built on this computer: tools/build_browser.sh builds it."
	if DisplayServer.get_name() == "headless" and not run_headless:
		return "The browser runs only in a window."
	return ""

func show(animate: bool = true) -> void:
	ui.shell.begin("Browser", {"subtitle": "", "view": VIEW, "placement": "wide", "layout": "fill", "wide": true,
		"animate": animate})
	if not ui.modal.visibility_changed.is_connected(sync):
		ui.modal.visibility_changed.connect(sync)
	build(ui.content)
	refresh()
	sync.call_deferred()

func is_open() -> bool:
	return ui.current_view == VIEW and is_instance_valid(ui.modal) and ui.modal.visible

## The page shown now, or null.
func current() -> Object:
	return pages.back() if not pages.is_empty() else null

# ---- building -------------------------------------------------------------------------------------------------

func build(content: VBoxContainer) -> void:
	var bar := Kit.row(content, 6)
	bar.name = "Toolbar"
	back_button = Kit.icon_button(bar, "←", go_back, "Back", "Back to the page before")
	back_button.name = "PageBack"
	forward_button = Kit.icon_button(bar, "→", func(): _with_page("go_forward"), "Forward")
	forward_button.name = "PageForward"
	reload_button = Kit.icon_button(bar, "↻", reload_or_stop, "Reload", "Reload the page")
	reload_button.name = "Reload"
	address = LineEdit.new()
	address.name = "Address"
	address.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	address.select_all_on_focus = true
	address.placeholder_text = "Search DuckDuckGo or type an address"
	address.accessibility_name = "Address, or words to search for"
	address.text_submitted.connect(navigate)
	bar.add_child(address)
	var why := unavailable()
	if why != "":
		for control: Control in [back_button, forward_button, reload_button]:
			control.disabled = true
		address.editable = false
		var card := Kit.card(content)
		card.get_parent().name = "Unavailable"
		Kit.label(card, "No browser here", "Subhead")
		Kit.paragraph(card, why, "Body")
		view = null
	else:
		var frame := PanelContainer.new()
		frame.name = "PageFrame"
		var backdrop := StyleBoxFlat.new()
		backdrop.bg_color = Tokens.READING
		frame.add_theme_stylebox_override("panel", backdrop)
		frame.size_flags_vertical = Control.SIZE_EXPAND_FILL
		frame.clip_contents = true
		content.add_child(frame)
		view = TextureRect.new()
		view.name = "PageView"
		view.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		view.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		view.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		view.size_flags_vertical = Control.SIZE_EXPAND_FILL
		view.focus_mode = Control.FOCUS_ALL
		view.mouse_filter = Control.MOUSE_FILTER_STOP
		view.accessibility_name = "The web page"
		# Drawn pixel for pixel: the page is made at the panel's own size in device pixels.
		view.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR
		# While it has the keyboard, every key is the page's (scripts/player.gd: the keyboard is busy).
		view.set_meta("takes_keys", true)
		view.gui_input.connect(on_view_input)
		view.resized.connect(on_view_resized)
		view.tree_exiting.connect(on_view_leaving)
		view.focus_entered.connect(view.queue_redraw)
		view.focus_exited.connect(view.queue_redraw)
		view.mouse_exited.connect(func():
			var page = current()
			if page != null:
				page.mouse_leave())
		view.draw.connect(draw_focus)
		frame.add_child(view)
		view.texture = texture if texture != null and shown_picture() else null
	var line := Kit.row(content, 8)
	line.name = "StatusRow"
	line.custom_minimum_size.y = 28
	status_dot = Kit.status_dot(line, Tokens.OFFLINE, 8)
	status_dot.name = "StatusDot"
	status_line = Kit.label(line, "", "Callout", Tokens.SECONDARY)
	status_line.name = "StatusLine"
	status_line.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	status_line.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	status_line.mouse_filter = Control.MOUSE_FILTER_PASS
	start_again = Kit.button(line, "Start again", start_browser_again, "Small")
	start_again.name = "StartAgain"
	start_again.size_flags_vertical = Control.SIZE_SHRINK_CENTER

## The keyboard ring around the page while it has the keys, so it is clear where typing goes.
func draw_focus() -> void:
	if is_instance_valid(view) and view.has_focus():
		view.draw_rect(Rect2(Vector2.ONE, view.size - Vector2(2, 2)), Color(Tokens.ACCENT, 0.9), false, 2.0)

# ---- how it stands -----------------------------------------------------------------------------------------------

## The page's state as the toolbar and the status line read it: {state: "unavailable" |
## "off" | "starting" | "ready" | "stopped" | "failed" | "crashed", detail, url, title, loading, can_back, can_forward}.
func state() -> Dictionary:
	var why := unavailable()
	if why != "":
		return {"state": "unavailable", "detail": why}
	var engine := str(engine_status.call())
	if engine == "stopped" or engine.begins_with("failed"):
		return {"state": "stopped" if engine == "stopped" else "failed", "detail": BrowserEngine.status_words(engine).replace("\n", " ")}
	var page = current()
	if page == null:
		return {"state": "off" if engine == "off" else "starting", "detail": ""}
	if page.get_meta("crashed", "") != "":
		return {"state": "crashed", "detail": str(page.get_meta("crashed")), "url": page.get_url(), "title": page.get_title()}
	return {"state": "ready" if engine == "ready" and page.has_frame() else "starting", "detail": "",
		"url": page.get_url(), "title": page.get_title(), "loading": page.is_loading(),
		"can_back": page.can_go_back() or pages.size() > 1, "can_forward": page.can_go_forward()}

## Whether the page's picture is the page now (drawn since it opened, not crashed, the browser running).
func shown_picture() -> bool:
	return texture != null and state().get("state", "") == "ready"

## Toolbar, title and status line from the page as it stands.
func refresh() -> void:
	changed.emit()
	if not is_instance_valid(status_line) or not is_open():
		return
	var now := state()
	var ready: bool = now.get("state", "") == "ready"
	back_button.disabled = not (ready and now.get("can_back", false))
	forward_button.disabled = not (ready and now.get("can_forward", false))
	reload_button.disabled = current() == null or now.get("state", "") == "unavailable"
	if not address.has_focus() and now.get("state", "") != "unavailable":
		var url := str(now.get("url", ""))
		address.text = "" if url == "about:blank" else url
	ui.shell.set_title("Browser", str(now.get("title", "")) if ready else "")
	if is_instance_valid(view):
		view.texture = texture if shown_picture() else null
	var said := status(now)
	status_line.text = said[0]
	status_line.tooltip_text = said[0]
	(status_dot.get_theme_stylebox("panel") as StyleBoxFlat).bg_color = Tokens.resolve(said[1])
	status_dot.visible = said[0] != ""
	start_again.visible = now.get("state", "") in ["stopped", "failed"]

## What the status line says now, and its dot's colour.
func status(now: Dictionary) -> Array:
	match str(now.get("state", "")):
		"unavailable":
			return [str(now.get("detail", "")), Tokens.NEEDS_YOU]
		"off", "starting":
			return ["Starting the browser…", Tokens.INFO]
		"stopped", "failed":
			return [str(now.get("detail", "")), Tokens.FAILED]
		"crashed":
			return ["%s Reload to try again." % now.get("detail", ""), Tokens.FAILED]
	if local_notice != "":
		return [local_notice, Tokens.SUCCESS]
	if Time.get_ticks_msec() < notice_until:
		return [notice, Tokens.NEEDS_YOU]
	if now.get("loading", false):
		return ["Loading…", Tokens.INFO]
	return ["", Tokens.OFFLINE]

## A notice on the status line for a while (a page's message box, a refused download).
func say(text: String) -> void:
	notice = text
	notice_until = Time.get_ticks_msec() + int(NOTICE_SECONDS * 1000.0)
	refresh()
	await ui.get_tree().create_timer(NOTICE_SECONDS + 0.1).timeout
	refresh()

## A line of this world's own on the status line for a moment ("Copied.").
func say_locally(text: String) -> void:
	local_notice = text
	refresh()
	await ui.get_tree().create_timer(2.5).timeout
	if local_notice == text:
		local_notice = ""
		refresh()

# ---- the pages ------------------------------------------------------------------------------------------------------

## Opens the panel's page (its last address, else DuckDuckGo) at `wanted`, starting the browser if need be. False when
## it can't (said on the status line).
func open_first(wanted: Dictionary) -> bool:
	if unavailable() != "":
		return false
	if not start_engine.call():
		refresh()
		return false
	var page = open_page.call(remembered(), device_size(wanted), float(wanted["scale"]), fps_for())
	if page == null:
		refresh()
		return false
	adopt(page)
	return true

## Takes `page` in as the one shown (a page's new window goes on top of the one that opened it).
func adopt(page: Object) -> void:
	var below = current()
	if below != null:
		below.set_hidden(true)
		below.set_muted(true)
		below.set_focused(false)
	pages.append(page)
	page.frame_drawn.connect(on_frame.bind(page))
	page.address_changed.connect(func(url: String):
		if page.has_meta("crashed"):
			page.remove_meta("crashed")
		if page == current():
			remember(url)
		refresh())
	page.title_changed.connect(func(_title: String): refresh())
	page.loading_changed.connect(func(_loading: bool): refresh())
	page.popup_opened.connect(func(popup: Object, _foreground: bool):
		adopt(popup)
		place(popup))
	page.closed.connect(on_closed.bind(page))
	page.crashed.connect(func(why: String):
		page.set_meta("crashed", why)
		refresh())
	page.notice.connect(func(text: String): say(text))
	page.clipboard.connect(on_copied)
	page.cursor_changed.connect(func(kind: int):
		if is_instance_valid(view) and page == current():
			view.mouse_default_cursor_shape = CURSORS.get(kind, Control.CURSOR_ARROW))
	# What a page asks of the person in front of it: the panel answers as the server's browser did, and says so.
	page.dialog_requested.connect(func(request: int, kind: int, _origin: String, message: String, _default: String):
		page.answer_dialog(request, kind == 0, "")
		say("The page said: “%s” (%s)." % [message.left(160), "dismissed" if kind == 0 else "answered Cancel"]))
	page.file_dialog_requested.connect(func(request: int, _mode: int, _title: String, _path: String, _filters: PackedStringArray):
		page.choose_files(request, PackedStringArray())
		say("The page wanted a file; this panel doesn't hand it one. The home's screens do."))
	page.download_asked.connect(func(download: int, file_name: String, _size: int, _mime: String):
		page.answer_download(download, false)
		say("“%s” wasn't saved: this panel doesn't save downloads. The home's screens do." % file_name))
	place(page)
	texture = null
	refresh()

## Gives `page` what it needs to show where it shows now: its size, frame rate, sound and keys.
func place(page: Object) -> void:
	if page != current():
		return
	if shown.is_empty():
		page.set_hidden(true)
		page.set_muted(true)
		page.set_focused(false)
		return
	page.resize(device_size(shown), float(shown["scale"]))
	page.set_frame_rate(fps_for())
	page.set_hidden(false)
	page.set_muted(false)
	page.set_stereo_speaker(stereo())
	page.set_focused(active() and is_instance_valid(view) and view.has_focus())

func on_frame(page: Object) -> void:
	if page != current():
		return
	var picture: Texture2D = page.get_texture()
	if picture != texture:
		texture = picture
		refresh()
	elif is_instance_valid(view) and view.texture == null and shown_picture():
		view.texture = texture
		changed.emit()

func on_closed(page: Object) -> void:
	var index := pages.find(page)
	if index < 0:
		return
	pages.remove_at(index)
	forget(page)
	if index == pages.size():
		texture = null
		var below = current()
		if below != null:
			place(below)
			on_frame(below)
	refresh()

## Lets go of a page: what this panel connected to its signals (each holds the page, so a page kept them alive).
static func forget(page: Object) -> void:
	for sig in page.get_signal_list():
		for connection in page.get_signal_connection_list(sig["name"]):
			page.disconnect(sig["name"], connection["callable"])

func forget_all() -> void:
	for page in pages:
		forget(page)
	pages.clear()

func on_copied(text: String) -> void:
	if text == "":
		return
	if DisplayServer.has_feature(DisplayServer.FEATURE_CLIPBOARD):
		DisplayServer.clipboard_set(text)
	say_locally("Copied.")

## The player of the page's sound, made once (on the Master bus: it is the panel's, not the room's).
func stereo() -> AudioStreamPlayer:
	if speaker == null or not is_instance_valid(speaker):
		speaker = AudioStreamPlayer.new()
		speaker.name = "BrowserSound"
		ui.add_child(speaker)
	return speaker

## Where it opens: the last web page the panel showed (kept in the browser's own private folder), else DuckDuckGo.
func remembered() -> String:
	var settings := ConfigFile.new()
	settings.load(BrowserEngine.profile_root().path_join("screens.cfg"))
	return str(settings.get_value("panel", "url", HOME_URL))

func remember(url: String) -> void:
	if not url.begins_with("http") or not DirAccess.dir_exists_absolute(BrowserEngine.profile_root()):
		return
	var settings := ConfigFile.new()
	settings.load(BrowserEngine.profile_root().path_join("screens.cfg"))
	settings.set_value("panel", "url", url)
	settings.save(BrowserEngine.profile_root().path_join("screens.cfg"))

# ---- where the page shows ------------------------------------------------------------------------------------------

## The page area: its size in interface pixels and the device pixels each is drawn with.
func view_size() -> Dictionary:
	var scale := view.get_viewport().get_final_transform().get_scale().x if view.is_inside_tree() else 1.0
	return {"width": roundi(view.size.x), "height": roundi(view.size.y), "scale": snappedf(scale, 0.01)}

static func device_size(size: Dictionary) -> Vector2i:
	var scale := float(size.get("scale", 1.0))
	return Vector2i(maxi(roundi(float(size["width"]) * scale), 16), maxi(roundi(float(size["height"]) * scale), 16))

func fps_for() -> int:
	return PANEL_FPS

## Whether the page is on screen in the panel now (the window open on it, not closing, laid out).
func active() -> bool:
	return is_instance_valid(view) and view.is_inside_tree() and is_open() and not ui.shell.closing \
		and view.size.x >= 1.0 and view.size.y >= 1.0

## Where the page shows, and at what size: the panel's while it is on screen, else nowhere (hidden and silent, keeping
## its place).
func sync() -> void:
	var wanted := view_size() if active() else {}
	if wanted == shown:
		return
	shown = wanted
	if is_instance_valid(poll_timer) and poll_timer.is_inside_tree():
		if wanted.is_empty():
			poll_timer.stop()
		elif poll_timer.is_stopped():
			poll_timer.start()
	if wanted.is_empty():
		var page = current()
		if page != null:
			place(page)
		refresh()
		return
	if current() == null:
		open_first(wanted)
	else:
		place(current())
	refresh()

func on_view_leaving() -> void:
	# Still in the tree as this runs: decide once it has gone (or moved into a fading copy of the old page).
	sync.call_deferred()

func on_view_resized() -> void:
	if shown.is_empty():
		sync.call_deferred()
		return
	if resize_waiting:
		return
	resize_waiting = true
	await ui.get_tree().create_timer(RESIZE_DELAY).timeout
	resize_waiting = false
	if active():
		sync()

# ---- the user's requests -----------------------------------------------------------------------------------------

func navigate(text: String) -> void:
	if text.strip_edges() == "":
		return
	var page = current()
	if page == null:
		say_locally(unavailable() if unavailable() != "" else "The browser isn't running.")
		return
	var why: String = page.navigate(text)
	if why != "":
		say(why)
		return
	if is_instance_valid(view):
		view.grab_focus()

func _with_page(method: String) -> void:
	var page = current()
	if page != null:
		page.call(method)

## Back: the page's own history, else (a window a page opened) back to the page that opened it.
func go_back() -> void:
	var page = current()
	if page == null:
		return
	if page.can_go_back() or pages.size() < 2:
		page.go_back()
	else:
		page.close()

func reload_or_stop() -> void:
	var page = current()
	if page == null:
		return
	if page.is_loading():
		page.stop()
	else:
		page.reload(false)

func start_browser_again() -> void:
	forget_all()
	texture = null
	var wanted := shown if not shown.is_empty() else (view_size() if is_instance_valid(view) else {})
	if not wanted.is_empty():
		open_first(wanted)
	refresh()

# ---- input on the page -------------------------------------------------------------------------------------------

func on_view_input(event: InputEvent) -> void:
	var page = current()
	if page == null:
		return
	if event is InputEventMouseButton:
		mouse_button(event, page)
	elif event is InputEventMouseMotion:
		page.mouse_move(page_point(event.position, page))
	elif event is InputEventPanGesture:
		page.mouse_wheel(page_point(event.position, page), event.delta * 24.0)
	elif event is InputEventKey:
		if not key(event, page):
			return
	else:
		return
	view.accept_event()

func mouse_button(event: InputEventMouseButton, page: Object) -> void:
	var at := page_point(event.position, page)
	match event.button_index:
		MOUSE_BUTTON_LEFT, MOUSE_BUTTON_RIGHT, MOUSE_BUTTON_MIDDLE:
			if event.pressed:
				view.grab_focus()
				page.set_focused(true)
			page.mouse_button(at, event.button_index, event.pressed)
		MOUSE_BUTTON_WHEEL_UP, MOUSE_BUTTON_WHEEL_DOWN, MOUSE_BUTTON_WHEEL_LEFT, MOUSE_BUTTON_WHEEL_RIGHT:
			if not event.pressed:
				return
			var notches := event.factor if event.factor > 0.0 else 1.0
			var delta: Vector2 = {MOUSE_BUTTON_WHEEL_UP: Vector2(0, -1), MOUSE_BUTTON_WHEEL_DOWN: Vector2(0, 1),
				MOUSE_BUTTON_WHEEL_LEFT: Vector2(-1, 0), MOUSE_BUTTON_WHEEL_RIGHT: Vector2(1, 0)}[event.button_index] * WHEEL_STEP * notches
			if event.shift_pressed and delta.x == 0.0:
				delta = Vector2(delta.y, 0.0)
			page.mouse_wheel(at, delta)
		MOUSE_BUTTON_XBUTTON1:
			if event.pressed:
				go_back()
		MOUSE_BUTTON_XBUTTON2:
			if event.pressed:
				page.go_forward()

## A key on the page. False when it isn't the page's (Escape: it closes the panel, as everywhere).
func key(event: InputEventKey, page: Object) -> bool:
	if event.physical_keycode == KEY_ESCAPE:
		return false
	var shortcut := event.is_command_or_control_pressed() and not event.alt_pressed
	if shortcut and event.keycode in [KEY_V, KEY_L]:
		if event.pressed and not event.echo:
			if event.keycode == KEY_V:
				var text := DisplayServer.clipboard_get() if DisplayServer.has_feature(DisplayServer.FEATURE_CLIPBOARD) else ""
				if text != "":
					page.insert_text(text.left(MAX_PASTE))
			else:
				address.grab_focus()
				address.select_all()
		return true
	if (event.keycode == KEY_F5 or (shortcut and event.keycode == KEY_R)) and event.pressed:
		page.reload(event.shift_pressed)
		return true
	page.key(event)
	return true

## Where a point of the view is on the page, in the page's device pixels.
func page_point(local: Vector2, page: Object) -> Vector2:
	var drawn := drawn_rect()
	if drawn.size.x <= 0.0 or drawn.size.y <= 0.0:
		return Vector2.ZERO
	var size := Vector2(page.get_frame_size()) if page.has_frame() else drawn.size
	return ((local - drawn.position) / drawn.size * size).clamp(Vector2.ZERO, size)

## Where the picture is drawn in the view (it keeps its shape, centred).
func drawn_rect() -> Rect2:
	if texture == null or not is_instance_valid(view):
		return Rect2(Vector2.ZERO, view.size if is_instance_valid(view) else Vector2.ZERO)
	var picture := Vector2(texture.get_size())
	if picture.x <= 0.0 or picture.y <= 0.0:
		return Rect2(Vector2.ZERO, view.size)
	var fit := minf(view.size.x / picture.x, view.size.y / picture.y)
	return Rect2((view.size - picture * fit) * 0.5, picture * fit)
