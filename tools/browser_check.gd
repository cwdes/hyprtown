extends SceneTree
## Checks the world browser end to end through the same path the screen uses (the extension's BrowserView, the host,
## Chromium), against tests/fixtures/browser/check.html served from 127.0.0.1, in a throwaway home (never the owner's
## profile). Headless is fine: the browser draws off screen either way.
##   godot --headless --path . --script tools/browser_check.gd [-- --url=<page>] [-- --seconds=N] [-- --shot=<png>] [-- --fps=N]
## It reports what the page saw of the input sent to it (the mouse at a point, clicks, a double click, the right button,
## the wheel, typed text with an accent, physical key codes for WASD, Space and Escape, Ctrl+A), whether the page got the
## pointer lock, what it can do (codecs, WebGL 2 and its renderer, WebAssembly, WebGPU, the Gamepad API, Widevine),
## its animation frame rate, the frames the screen got, the sound that came (a two-tone test after the click), and the
## time from a key sent to the page seeing it and to a changed picture. With --url it only opens that page and reports
## frames and sound for --seconds (a video, a game: for those, AGORA_BROWSER_FLAGS=--autoplay-policy=no-user-gesture-required).
## Prints "CHECK <json>" and "CHECK DONE"; needs tools/build_browser.sh.
const BrowserEngine = preload("res://scripts/browser/browser_engine.gd")

var view: Object
var server_pid := -1
var report := {}
var titles: Array = []

func _initialize() -> void:
	run.call_deferred()

func option(name: String, fallback: String = "") -> String:
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--%s=" % name):
			return arg.get_slice("=", 1) if arg.count("=") == 1 else arg.substr(arg.find("=") + 1)
	return fallback

func run() -> void:
	if not BrowserEngine.built():
		print("CHECK the browser isn't built (tools/build_browser.sh)")
		quit(1)
		return
	var home := OS.get_environment("HOME").path_join(".cache/agora-browser/check-home")
	OS.set_environment("AGORA_HOME", home)
	var url := option("url")
	var port := 0
	if url == "":
		port = 18000 + randi() % 2000
		server_pid = OS.create_process("python3", [ProjectSettings.globalize_path("res://tools/fixture_server.py"), str(port),
			ProjectSettings.globalize_path("res://tests/fixtures/browser")])
		await create_timer(0.8).timeout
		url = "http://127.0.0.1:%d/check.html" % port
	var started := Time.get_ticks_msec()
	if not BrowserEngine.start():
		print("CHECK the host didn't start: ", BrowserEngine.status())
		finish(1)
		return
	view = BrowserEngine.open("check", url, Vector2i(1920, 1080), 1.5, int(option("fps", "60")))
	view.title_changed.connect(func(t: String): titles.append([Time.get_ticks_usec(), t]))
	var left := AudioStreamPlayer3D.new()
	var right := AudioStreamPlayer3D.new()
	root.add_child(left)
	root.add_child(right)
	view.set_speakers(left, right)
	view.set_focused(true)
	if not await until(func(): return view.has_frame(), 20.0):
		print("CHECK no picture: ", BrowserEngine.status())
		finish(1)
		return
	report["first_picture_s"] = (Time.get_ticks_msec() - started) / 1000.0
	report["chromium"] = BrowserEngine.chromium_version()
	if port == 0:
		await watch(float(option("seconds", "15")))
		finish(0)
		return
	await until(func(): return page().has("codecs"), 10.0)
	var p := page()
	for key in ["codecs", "webgl2", "renderer", "wasm", "webgpu", "gamepadApi", "ua"]:
		report[key] = p.get(key)
	await create_timer(1.5).timeout
	report["widevine"] = page().get("widevine")
	report["clearkey"] = page().get("clearkey")
	report["raf_fps"] = page().get("raf")
	# The mouse: device pixels on the screen's page are CSS pixels x 1.5.
	var css := func(x: float, y: float) -> Vector2: return Vector2(x, y) * 1.5
	view.mouse_move(css.call(280, 210))
	await until(func(): return page().get("x", -1) == 280, 3.0)
	report["mouse_at"] = [page().get("x"), page().get("y")]
	view.mouse_button(css.call(280, 210), MOUSE_BUTTON_LEFT, true)
	view.mouse_button(css.call(280, 210), MOUSE_BUTTON_LEFT, false)
	await until(func(): return int(page().get("clicks", 0)) >= 1, 3.0)
	await create_timer(0.5).timeout
	report["click"] = page().get("clicks")
	report["pointer_lock"] = page().get("lock")
	report["pointer_lock_error"] = page().get("lockError", "")
	if page().get("lock", false):
		for i in 10:
			view.mouse_delta(Vector2(15, -6))
			await process_frame
		await create_timer(0.3).timeout
		report["locked_movement"] = [page().get("mx"), page().get("my")]
		# Mouse look: a long turn one way, then the other (each several page widths): the page hears all of it, and
		# never the pointer's jumps back to the middle (no single move bigger than a few steps' worth).
		var turns := []
		for step in [Vector2(24, 3), Vector2(-24, -3)]:
			var before := Vector2(page().get("mx"), page().get("my"))
			for i in 300:
				view.mouse_delta(step)
				await process_frame
			await create_timer(0.3).timeout
			turns.append([Vector2(page().get("mx"), page().get("my")) - before, step * 300 / 1.5])
		report["mouse_look"] = {"heard_sent": turns, "biggest_move": page().get("maxMove")}
	# Audio: the tone the click started.
	await create_timer(1.5).timeout
	var stats: Dictionary = view.get_stats()
	report["audio_received_s"] = float(stats["audio_received"]) / maxf(float(stats["audio_rate"]), 1.0)
	report["audio_rate"] = stats["audio_rate"]
	# A double click and the right button.
	for i in 2:
		view.mouse_button(css.call(300, 200), MOUSE_BUTTON_LEFT, true)
		view.mouse_button(css.call(300, 200), MOUSE_BUTTON_LEFT, false)
	view.mouse_button(css.call(300, 200), MOUSE_BUTTON_RIGHT, true)
	view.mouse_button(css.call(300, 200), MOUSE_BUTTON_RIGHT, false)
	await create_timer(0.5).timeout
	report["dblclick"] = page().get("dbl")
	report["buttons"] = page().get("buttons")
	view.mouse_wheel(css.call(300, 200), Vector2(0, 300))
	await create_timer(0.4).timeout
	report["wheel"] = page().get("wheel")
	# Typing into the field.
	view.mouse_button(css.call(700, 95), MOUSE_BUTTON_LEFT, true)
	view.mouse_button(css.call(700, 95), MOUSE_BUTTON_LEFT, false)
	await create_timer(0.3).timeout
	for c in "Hej på dig":
		press(c)
		await process_frame
	await until(func(): return page().get("text", "") == "Hej på dig", 3.0)
	report["typed"] = page().get("text")
	view.insert_text(" + paste")
	await create_timer(0.3).timeout
	report["inserted"] = page().get("text")
	# Physical keys (a game's): W A S D, Space, Escape, an arrow, Ctrl+A.
	for key in [KEY_W, KEY_A, KEY_S, KEY_D, KEY_SPACE, KEY_ESCAPE, KEY_LEFT]:
		press_key(key)
		await process_frame
	press_key(KEY_A, true)
	await create_timer(0.4).timeout
	var keys: Array = page().get("keys", [])
	report["keys_seen"] = keys.slice(maxi(keys.size() - 8, 0))
	# Latency: a key sent, until the page saw it (its title) and until a changed picture arrived.
	view.mouse_button(css.call(1000, 600), MOUSE_BUTTON_LEFT, true)
	view.mouse_button(css.call(1000, 600), MOUSE_BUTTON_LEFT, false)
	var seen: Array = []
	var drawn: Array = []
	for i in 20:
		await create_timer(0.12).timeout
		var before := int(page().get("keys", []).size())
		var frames_before := int(view.get_stats()["frames"])
		var sent := Time.get_ticks_usec()
		press_key(KEY_K)
		var title_at := -1
		var frame_at := -1
		var deadline := sent + 1000000
		while Time.get_ticks_usec() < deadline and (title_at < 0 or frame_at < 0):
			await process_frame
			BrowserEngine.poll()
			if title_at < 0 and int(page().get("keys", []).size()) != before:
				title_at = Time.get_ticks_usec()
			# The page paints a frame of its own animation anyway; count the second frame after the page saw the key.
			if title_at >= 0 and frame_at < 0 and int(view.get_stats()["frames"]) >= frames_before + 2:
				frame_at = Time.get_ticks_usec()
		if title_at > 0:
			seen.append((title_at - sent) / 1000.0)
		if frame_at > 0:
			drawn.append((frame_at - sent) / 1000.0)
	seen.sort()
	drawn.sort()
	report["key_to_page_ms_median"] = seen[seen.size() / 2] if not seen.is_empty() else -1
	report["key_to_frame_ms_median"] = drawn[drawn.size() / 2] if not drawn.is_empty() else -1
	await watch(3.0)
	finish(0)

## Frames and sound over `seconds`.
func watch(seconds: float) -> void:
	var stats: Dictionary = view.get_stats()
	var frames0 := int(stats["frames"])
	var audio0 := int(stats["audio_received"])
	var t0 := Time.get_ticks_msec()
	var uploads: Array = []
	while Time.get_ticks_msec() - t0 < seconds * 1000.0:
		await process_frame
		uploads.append(float(view.get_stats()["upload_ms"]))
	stats = view.get_stats()
	var span := (Time.get_ticks_msec() - t0) / 1000.0
	report["frames_per_s"] = snappedf((int(stats["frames"]) - frames0) / span, 0.1)
	report["audio_s_per_s"] = snappedf((int(stats["audio_received"]) - audio0) / maxf(float(stats["audio_rate"]), 1.0) / span, 0.01)
	report["upload_ms"] = snappedf(float(stats["upload_ms"]), 0.01)
	report["audio_dropped"] = stats["audio_dropped"]
	report["title"] = view.get_title()
	var shot := option("shot")
	if shot != "":
		view.get_texture().get_image().save_png(shot)

func press(c: String) -> void:
	for down in [true, false]:
		var e := InputEventKey.new()
		e.pressed = down
		e.unicode = c.unicode_at(0)
		var upper := c.to_upper()
		e.keycode = upper.unicode_at(0) as Key if upper.unicode_at(0) < 128 else KEY_E
		e.physical_keycode = e.keycode
		e.key_label = e.keycode
		e.shift_pressed = c != c.to_lower()
		view.key(e)

func press_key(key: Key, ctrl: bool = false) -> void:
	for down in [true, false]:
		var e := InputEventKey.new()
		e.pressed = down
		e.keycode = key
		e.physical_keycode = key
		e.key_label = key
		e.ctrl_pressed = ctrl
		if not ctrl and key >= KEY_A and key <= KEY_Z:
			e.unicode = String.chr(key).to_lower().unicode_at(0)
		elif key == KEY_SPACE:
			e.unicode = 32
		view.key(e)

func page() -> Dictionary:
	var parsed = JSON.parse_string(view.get_title()) if view != null else null
	return parsed if parsed is Dictionary else {}

func until(ready: Callable, seconds: float) -> bool:
	var deadline := Time.get_ticks_msec() + int(seconds * 1000.0)
	while not ready.call():
		if Time.get_ticks_msec() > deadline:
			return false
		await process_frame
	return true

func finish(code: int) -> void:
	print("CHECK ", JSON.stringify(report, "  "))
	view = null
	BrowserEngine.stop()
	if server_pid > 0:
		OS.kill(server_pid)
	print("CHECK DONE")
	quit(code)
