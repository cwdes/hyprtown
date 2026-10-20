extends SceneTree
## The Browser panel (B) on the world browser (DECISIONS 123), headless:
##   - where the browser isn't built, the panel says so (and how to build it) and opens nothing; headless with it built,
##     it says it runs only in a window;
##   - with stand-in pages (the panel's own seams: no browser runs): open, it opens the owner's page at the panel's size
##     in device pixels, with its sound and keys, and says it is starting until a picture comes; the page's state fills
##     the address, Back and Forward, the title and the status line; Back, Reload and the address act on the page; a
##     click focuses the page and lands on its pixel; keys and the wheel go to it and not to the world's shortcuts, and
##     Escape closes the panel (never sent to the page); a copy reaches the clipboard and says so; a page's message box,
##     file chooser and download are answered and said; a page's new window shows on top and Back returns from it; a
##     crash and a stopped browser are said, with Start again; closing hides and silences the page and B shows it again
##     where it was; the wide window stays within the bands;
##   - with the browser built: the real panel opens a real page in the owner's profile in a throwaway home, draws it,
##     and can't be sent to the Agora server's agent pages (tests/agent_screens_test.gd has the rest of that).
##   godot --headless --path . --script tests/browser_test.gd
## Structure and state only: this does not judge how the page looks.
const Wait = preload("res://tests/wait.gd")
const BrowserEngine = preload("res://scripts/browser/browser_engine.gd")
const BrowserPage = preload("res://scripts/ui/pages/browser.gd")
var finished := false
var scene: Node3D
var ui: CanvasLayer
var page
var opened: Array = []
var engine := "ready"
var notes: Array[String] = []

## A page as the world browser's BrowserView is to the panel: its signals, and what was asked of it.
class StandIn extends RefCounted:
	signal frame_drawn
	signal address_changed(url: String)
	signal title_changed(title: String)
	signal loading_changed(loading: bool)
	signal popup_opened(view: Object, foreground: bool)
	signal closed
	signal crashed(reason: String)
	signal notice(text: String)
	signal clipboard(text: String)
	signal cursor_changed(kind: int)
	signal dialog_requested(request: int, kind: int, origin: String, message: String, default_text: String)
	signal file_dialog_requested(request: int, mode: int, title: String, default_path: String, filters: PackedStringArray)
	signal download_asked(download: int, name: String, size: int, mime: String)
	var calls: Array = []
	var url := ""
	var title := ""
	var loading := false
	var back := false
	var forward := false
	var drawn := false
	var frame := Vector2i(1280, 720)
	var picture: ImageTexture
	var hidden := true
	var muted := true
	func _init(start: String) -> void:
		url = start
		var image := Image.create(16, 9, false, Image.FORMAT_RGBA8)
		image.fill(Color(0.9, 0.9, 0.92))
		picture = ImageTexture.create_from_image(image)
	func draw() -> void:
		drawn = true
		frame_drawn.emit()
	func last(method: String) -> Array:
		for index in range(calls.size() - 1, -1, -1):
			if calls[index][0] == method:
				return calls[index]
		return []
	func count(method: String) -> int:
		return calls.filter(func(call): return call[0] == method).size()
	func navigate(text: String) -> String:
		calls.append(["navigate", text])
		return ""
	func go_back() -> void: calls.append(["go_back"])
	func go_forward() -> void: calls.append(["go_forward"])
	func reload(ignore_cache: bool) -> void: calls.append(["reload", ignore_cache])
	func stop() -> void: calls.append(["stop"])
	func close() -> void:
		calls.append(["close"])
		closed.emit()
	func set_hidden(value: bool) -> void:
		hidden = value
		calls.append(["set_hidden", value])
	func set_muted(value: bool) -> void:
		muted = value
		calls.append(["set_muted", value])
	func set_focused(value: bool) -> void: calls.append(["set_focused", value])
	func set_frame_rate(fps: int) -> void: calls.append(["set_frame_rate", fps])
	func resize(size: Vector2i, scale: float) -> void:
		frame = size
		calls.append(["resize", size, scale])
	func set_stereo_speaker(player) -> void: calls.append(["set_stereo_speaker", player])
	func mouse_move(at: Vector2) -> void: calls.append(["mouse_move", at])
	func mouse_leave() -> void: calls.append(["mouse_leave"])
	func mouse_button(at: Vector2, button: int, pressed: bool) -> void: calls.append(["mouse_button", at, button, pressed])
	func mouse_wheel(at: Vector2, delta: Vector2) -> void: calls.append(["mouse_wheel", at, delta])
	func key(event: InputEventKey) -> void: calls.append(["key", event.keycode, event.pressed])
	func insert_text(text: String) -> void: calls.append(["insert_text", text])
	func answer_dialog(request: int, ok: bool, text: String) -> void: calls.append(["answer_dialog", request, ok, text])
	func choose_files(request: int, paths: PackedStringArray) -> void: calls.append(["choose_files", request, paths])
	func answer_download(download: int, accept: bool) -> void: calls.append(["answer_download", download, accept])
	func get_texture() -> Texture2D: return picture
	func has_frame() -> bool: return drawn
	func get_frame_size() -> Vector2i: return frame
	func get_url() -> String: return url
	func get_title() -> String: return title
	func is_loading() -> bool: return loading
	func can_go_back() -> bool: return back
	func can_go_forward() -> bool: return forward

func _initialize() -> void:
	# Hermetic: never talk to an Agora server the developer happens to be running.
	OS.set_environment("AGORA_PORT", "1")
	run.call_deferred()
	watchdog.call_deferred()

func watchdog() -> void:
	await create_timer(180.0).timeout
	if not finished:
		push_error("Browser test timed out after an assertion or an unfinished transition.")
		quit(1)

func frames(count: int = 2) -> void:
	for index in count:
		await process_frame

func key(code: Key, unicode: int = 0, pressed: bool = true, command: bool = false) -> InputEventKey:
	var event := InputEventKey.new()
	event.keycode = code
	event.physical_keycode = code
	event.unicode = unicode
	event.pressed = pressed
	if command:
		if OS.get_name() == "macOS":
			event.meta_pressed = true
		else:
			event.ctrl_pressed = true
	return event

func mouse(button: MouseButton, at: Vector2, pressed: bool = true) -> InputEventMouseButton:
	var event := InputEventMouseButton.new()
	event.button_index = button
	event.position = at
	event.global_position = at
	event.pressed = pressed
	return event

func run() -> void:
	scene = load("res://scenes/nordic.tscn").instantiate()
	root.add_child(scene)
	await process_frame
	ui = scene.ui
	page = ui.browser_page
	scene.sidecar.set_process(false)
	root.content_scale_size = Vector2i.ZERO
	root.size = Vector2i(1440, 900)
	await frames()
	await check_unbuilt()
	# The panel's seams: stand-in pages, so the panel's own behaviour is checked wherever the browser is built or not.
	BrowserPage.pretend_built = true
	BrowserPage.run_headless = true
	page.start_engine = func() -> bool: return engine != "stopped"
	page.engine_status = func() -> String: return engine
	page.open_page = func(url: String, size: Vector2i, scale: float, fps: int) -> Object:
		var stand_in := StandIn.new(url)
		opened.append([stand_in, url, size, scale, fps])
		return stand_in
	await check_open_and_state()
	await check_toolbar()
	await check_page_input()
	await check_said()
	await check_new_window()
	await check_crash_and_stop()
	await check_closing_and_b()
	await check_bands()
	BrowserPage.pretend_built = false
	BrowserPage.run_headless = false
	await check_real_engine()
	finished = true
	for entry in opened:
		BrowserPage.forget(entry[0])
	opened.clear()
	page.forget_all()
	page.texture = null
	scene.queue_free()
	await process_frame
	Wait.done(self, "PASS: unbuilt the Browser says so and opens nothing; with pages it opens the owner's page at the panel's size in device pixels with sound and keys, says it is starting until a picture comes, fills the address, Back, Forward, title and status from the page; Back, Reload and the address act on it; a click focuses and lands on its pixel, keys and the wheel go to it and not the world, Escape closes the panel; copies, message boxes, file choosers and downloads are answered and said; a new window shows on top and Back returns; a crash and a stopped browser are said with Start again; closing hides and silences the page and B shows it again; the window keeps to the bands; %s" % ", ".join(notes))

func check_unbuilt() -> void:
	BrowserPage.pretend_unbuilt = true
	ui.show_browser()
	ui.finish_transitions()
	await frames()
	assert(ui.current_view == "browser" and ui.shell.title_label.text == "Browser")
	assert(ui.content.find_child("Unavailable", true, false) != null, "Unbuilt, the Browser says there is no browser here.")
	assert(ui.content.find_child("PageView", true, false) == null)
	assert(not (ui.content.find_child("Address", true, false) as LineEdit).editable)
	assert(page.status_line.text.contains("tools/build_browser.sh") or page.status_line.text.contains("Linux"), page.status_line.text)
	assert(page.pages.is_empty(), "Nothing opens.")
	ui.close_panel(false)
	await frames()
	BrowserPage.pretend_unbuilt = false
	if BrowserEngine.built():
		ui.show_browser()
		ui.finish_transitions()
		await frames()
		assert(page.status_line.text == "The browser runs only in a window.", "Headless, built: said so: %s" % page.status_line.text)
		ui.close_panel(false)
		await frames()

func check_open_and_state() -> void:
	ui.show_browser()
	ui.finish_transitions()
	await Wait.until(self, func(): return not opened.is_empty(), 3.0)
	assert(opened.size() == 1, "Open, the panel opens the owner's page once: %s" % opened.size())
	var first: StandIn = opened[0][0]
	var view: TextureRect = ui.content.find_child("PageView", true, false)
	var scale: float = view.get_viewport().get_final_transform().get_scale().x
	assert(opened[0][1] == page.remembered(), "Where it last was, else DuckDuckGo: %s" % opened[0][1])
	assert(opened[0][2] == Vector2i(roundi(view.size.x * scale), roundi(view.size.y * scale)) and opened[0][2].x > 600,
		"At the panel's size in device pixels: %s for %s" % [opened[0][2], view.size])
	assert(not first.hidden and not first.muted and first.last("set_stereo_speaker").size() == 2 and first.last("set_stereo_speaker")[1] is AudioStreamPlayer,
		"Shown, with its sound from the panel's own player.")
	assert(first.last("set_frame_rate") == ["set_frame_rate", BrowserPage.PANEL_FPS])
	assert(page.status_line.text == "Starting the browser…", "Until a picture comes: %s" % page.status_line.text)
	assert(view.texture == null, "No picture the browser didn't draw.")
	first.url = "https://example.com/"
	first.title = "Example Domain"
	first.back = true
	first.loading = true
	first.address_changed.emit(first.url)
	first.draw()
	assert(view.texture == first.picture, "The page's own texture is drawn.")
	assert(page.address.text == "https://example.com/" and ui.shell.subtitle_label.text == "Example Domain")
	assert(not page.back_button.disabled and page.forward_button.disabled and not page.reload_button.disabled)
	assert(page.status_line.text == "Loading…")
	first.loading = false
	first.loading_changed.emit(false)
	assert(page.status_line.text == "")

func check_toolbar() -> void:
	var first: StandIn = page.current()
	page.back_button.pressed.emit()
	assert(first.last("go_back") == ["go_back"])
	page.reload_button.pressed.emit()
	assert(first.last("reload") == ["reload", false])
	page.address.text = "how tall is the eiffel tower"
	page.address.text_submitted.emit(page.address.text)
	assert(first.last("navigate") == ["navigate", "how tall is the eiffel tower"])
	await frames()
	assert(page.view.has_focus(), "After Enter the keyboard goes to the page.")

func check_page_input() -> void:
	var first: StandIn = page.current()
	var view: TextureRect = page.view
	page.address.grab_focus()
	await frames()
	first.calls.clear()
	var middle := view.get_global_rect().get_center()
	root.push_input(mouse(MOUSE_BUTTON_LEFT, middle))
	root.push_input(mouse(MOUSE_BUTTON_LEFT, middle, false))
	await frames()
	assert(view.has_focus(), "A click gives the page the keyboard.")
	var down: Array = first.last("mouse_button")
	assert(not down.is_empty() and (down[1] as Vector2).distance_to(Vector2(first.frame) * 0.5) < 2.0, "The middle of the view is the middle of the page: %s of %s" % [down, first.frame])
	assert(first.count("mouse_button") == 2 and first.last("set_focused") == ["set_focused", true])
	# Keys go to the page: a letter and B (which opens and closes the browser elsewhere) type there.
	first.calls.clear()
	var where: Vector3 = scene.player.global_position
	for pressed in [key(KEY_A, 97), key(KEY_A, 0, false), key(KEY_B, 98), key(KEY_SLASH, 63), key(KEY_ENTER)]:
		root.push_input(pressed)
	await frames()
	assert(first.calls.filter(func(c): return c[0] == "key").map(func(c): return c[1]) == [KEY_A, KEY_A, KEY_B, KEY_SLASH, KEY_ENTER], str(first.calls))
	assert(ui.current_view == "browser" and ui.modal.visible and scene.player.global_position.is_equal_approx(where),
		"The page's keys never reach the world's shortcuts.")
	assert(scene.player.keyboard_is_busy(), "The page with the keyboard counts as typing.")
	# The wheel scrolls the page.
	root.push_input(mouse(MOUSE_BUTTON_WHEEL_DOWN, middle))
	await frames()
	assert(first.last("mouse_wheel")[2].y > 0.0, str(first.last("mouse_wheel")))
	# A copy (Ctrl+C reaches the page; the browser hands its selection back) reaches the clipboard and says so.
	first.clipboard.emit("selected words")
	assert(page.status_line.text == "Copied.")
	if DisplayServer.has_feature(DisplayServer.FEATURE_CLIPBOARD):
		DisplayServer.clipboard_set("from the clipboard")
		root.push_input(key(KEY_V, 118, true, true))
		await frames()
		assert(first.last("insert_text") == ["insert_text", "from the clipboard"], "Paste types the clipboard into the page.")

func check_said() -> void:
	var first: StandIn = page.current()
	page.local_notice = ""
	first.dialog_requested.emit(4, 1, "https://example.com", "Leave this page?", "")
	assert(first.last("answer_dialog") == ["answer_dialog", 4, false, ""], "A confirm is answered Cancel.")
	assert(page.status_line.text.contains("Leave this page?") and page.status_line.text.contains("Cancel"), page.status_line.text)
	first.download_asked.emit(7, "a.dmg", 1000, "application/octet-stream")
	assert(first.last("answer_download") == ["answer_download", 7, false] and page.status_line.text.contains("a.dmg"), page.status_line.text)
	first.file_dialog_requested.emit(9, 0, "Upload", "", PackedStringArray())
	assert(first.last("choose_files") == ["choose_files", 9, PackedStringArray()] and page.status_line.text.contains("file"))
	first.notice.emit("A page asked for the camera; this browser gives pages neither.")
	assert(page.status_line.text.begins_with("A page asked for the camera"))
	page.notice_until = 0
	page.refresh()

func check_new_window() -> void:
	var first: StandIn = page.current()
	var popup := StandIn.new("https://example.org/")
	first.popup_opened.emit(popup, true)
	assert(page.current() == popup and first.hidden and first.muted, "A page's new window shows on top; the one under it is hidden and silent.")
	assert(not popup.hidden and popup.last("resize")[1] == first.frame)
	popup.draw()
	assert(page.view.texture == popup.picture)
	assert(not page.back_button.disabled, "Back returns from a new window.")
	page.back_button.pressed.emit()
	BrowserPage.forget(popup)
	assert(popup.last("close") == ["close"] and page.current() == first and not first.hidden and not first.muted,
		"Back with nowhere back to go closes the window and shows the page under it.")
	assert(page.view.texture == first.picture)

func check_crash_and_stop() -> void:
	var first: StandIn = page.current()
	first.crashed.emit("The page crashed.")
	assert(page.status_line.text == "The page crashed. Reload to try again.", page.status_line.text)
	assert(page.view.texture == null, "No picture from before the crash.")
	first.address_changed.emit(first.url)
	assert(page.view.texture == first.picture, "Reloaded, the page again.")
	engine = "stopped"
	page.poll()
	assert(page.pages.is_empty() and page.start_again.visible and page.status_line.text.contains("stopped"), page.status_line.text)
	engine = "ready"
	page.start_again.pressed.emit()
	assert(opened.size() == 2 and page.current() == opened[1][0], "Start again opens the page again.")
	(page.current() as StandIn).draw()

func check_closing_and_b() -> void:
	var shown: StandIn = page.current()
	scene.player._input(key(KEY_ESCAPE))
	ui.finish_transitions()
	await Wait.until(self, func(): return shown.hidden, 3.0)
	assert(not ui.modal.visible and shown.hidden and shown.muted and shown.last("close").is_empty(),
		"Escape closes the panel: the page hidden and silent, not closed.")
	assert(shown.last("key").is_empty() or shown.last("key")[1] != KEY_ESCAPE, "Escape is never the page's here.")
	root.push_input(key(KEY_B, 98))
	await frames()
	ui.finish_transitions()
	await Wait.until(self, func(): return not shown.hidden, 3.0)
	assert(ui.current_view == "browser" and not shown.hidden and opened.size() == 2, "B shows the same page again, no new one.")
	assert(ui.hud.browser_button.name == "Browser" and ui.hud.browser_button.get_parent().name == "OrnamentRow")

## The wide window docks at the right and keeps clear of the ornament at the supported sizes; expanded, it keeps to
## the bands.
func check_bands() -> void:
	for size in [Vector2i(1100, 700), Vector2i(1920, 1200)]:
		root.size = size
		await frames()
		for expanded in [false, true]:
			ui.show_browser()
			if ui.expanded != expanded:
				ui.toggle_focus()
			ui.finish_transitions()
			await frames()
			var rect: Rect2 = ui.modal.get_global_rect()
			var where := "%s%s" % [size, " expanded" if expanded else ""]
			if expanded:
				assert(rect.position.y >= 64.0 - 0.5 and rect.end.y <= size.y - 92 + 0.5, "The browser stays within the bands at " + where)
			else:
				assert(absf(rect.end.x - (size.x - 24.0)) <= 1.0 and rect.position.y >= 20.0 - 0.5, "The browser docks at the right at " + where)
			assert(not rect.grow(11.5).intersects(ui.hud.ornament.get_global_rect()), "The browser keeps clear of the ornament at " + where)
			assert(rect.position.x >= 0.0 and rect.end.x <= size.x, "The browser stays on screen at " + where)
		if ui.expanded:
			ui.toggle_focus()
	ui.close_panel(false)
	root.size = Vector2i(1440, 900)
	await frames()

## The real browser, where it is built: a real page in the owner's profile, in a throwaway home.
func check_real_engine() -> void:
	if not BrowserEngine.built():
		notes.append("the real browser SKIPPED (not built here: tools/build_browser.sh)")
		return
	var home := OS.get_user_data_dir().path_join("browser-panel-test")
	_remove(home)
	OS.set_environment("AGORA_HOME", home)
	var port := 26000 + randi() % 2000
	var server := OS.create_process("python3", [ProjectSettings.globalize_path("res://tools/fixture_server.py"), str(port),
		ProjectSettings.globalize_path("res://tests/fixtures/browser")])
	await create_timer(1.0).timeout
	# A fresh panel on the real browser.
	page.forget_all()
	page.texture = null
	page.shown = {}
	page.open_page = func(url: String, size: Vector2i, scale: float, fps: int) -> Object:
		return BrowserEngine.open(BrowserEngine.OWNER_PROFILE, url, size, scale, fps)
	page.start_engine = func() -> bool: return BrowserEngine.start()
	page.engine_status = func() -> String: return BrowserEngine.status()
	BrowserPage.run_headless = true
	ui.show_browser()
	ui.finish_transitions()
	assert(await Wait.until(self, func(): return page.current() != null, 20.0), "A real page opens: %s" % BrowserEngine.status())
	page.navigate("http://127.0.0.1:%d/reading.html" % port)
	assert(await Wait.until(self, func(): return page.state().get("state", "") == "ready" and page.current().get_url().ends_with("reading.html") and not page.current().is_loading(), 30.0),
		"The page loads and draws: %s" % page.state())
	assert(page.view.texture != null and page.view.texture == page.current().get_texture(), "The panel shows the page's own texture.")
	assert(DirAccess.dir_exists_absolute(home.path_join("browser/owner")), "In the owner's profile, in the throwaway home.")
	# The owner's browser never opens the Agora server's agent pages (here the server's port is 1).
	page.navigate("http://127.0.0.1:1/screen/a-key-a-key-a-key-a-key/none")
	await create_timer(1.5).timeout
	assert(page.current().get_url().ends_with("reading.html"), "The owner's panel stays off the agent pages: %s" % page.current().get_url())
	ui.close_panel(false)
	await frames()
	BrowserEngine.stop()
	BrowserPage.run_headless = false
	OS.kill(server)
	_remove(home)
	notes.append("the real browser drew a page in the owner's profile and refused the agent pages")

func _remove(path: String) -> void:
	if not DirAccess.dir_exists_absolute(path):
		return
	var dir := DirAccess.open(path)
	if dir == null:
		return
	dir.include_hidden = true
	for file in dir.get_files():
		dir.remove(file)
	for sub in dir.get_directories():
		_remove(path.path_join(sub))
	DirAccess.remove_absolute(path)
