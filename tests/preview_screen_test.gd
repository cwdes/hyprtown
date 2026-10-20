extends SceneTree
## A project's live preview screen (DECISIONS 205), bound to a stand-in server (headless, offline, no world): it opens
## only its own project's preview address from the desks message, in the project's own profile (never the owner's or the
## agents'), says why on its glass when there is nothing to show, and reloads only for a new build.
##   godot --headless --path . --script tests/preview_screen_test.gd
const PreviewScreen = preload("res://scripts/browser/preview_screen.gd")
const BrowserEngine = preload("res://scripts/browser/browser_engine.gd")
const Wait = preload("res://tests/wait.gd")

const URL := "http://rain-map-0123456789abcdef.preview.localhost:8799/"

class StandIn extends Node:
	signal state_changed(state: String, detail: String)
	signal received(message: Dictionary)
	var up := false
	func is_ready() -> bool:
		return up

func _initialize() -> void:
	OS.set_environment("AGORA_PORT", "1")
	run.call_deferred()

func desks(preview) -> Dictionary:
	var item := {"id": "rain-map", "name": "Rain Map", "agent_id": "rain-clerk"}
	if preview != null:
		item["preview"] = preview
	return {"type": "desks", "items": [{"id": "data-project", "name": "Data project", "preview": null}, item]}

func run() -> void:
	var server := StandIn.new()
	var world := _World.new(server)
	root.add_child(world)
	world.add_child(server)
	var screen = PreviewScreen.new()
	screen.project_id = "rain-map"
	world.add_child(screen)
	screen.bind(world)
	assert(screen.profile == "preview-rain-map", "Its own profile, never the owner's or the agents'.")
	assert(screen.notice.begins_with("The Hyprtown server isn't connected"), "Offline it says so.")
	server.up = true
	server.received.emit({"type": "desks", "items": []})
	assert(screen.notice == "No project works here yet.", screen.notice)
	server.received.emit(desks(null))
	assert(screen.notice.begins_with("Rain Map has no live preview"), screen.notice)
	server.received.emit(desks({"url": "http://other-0123456789abcdef.preview.localhost:8799/", "profile": "preview-other",
		"state": "ready", "commit": "abc"}))
	assert(screen.notice != "" and screen.target == "", "Another project's address is never shown here.")
	server.received.emit(desks({"url": URL, "profile": "preview-rain-map", "state": "idle", "commit": ""}))
	assert(screen.notice == "" and screen.target == URL, "Its own preview, from the desks message.")
	assert(screen.start_url() == URL)
	var first: String = screen.drawn_from
	server.received.emit(desks({"url": URL, "profile": "preview-rain-map", "state": "idle", "commit": ""}))
	assert(screen.drawn_from == first, "The same message changes nothing.")
	server.received.emit(desks({"url": URL, "profile": "preview-rain-map", "state": "ready", "commit": "4f1c2a9b7d10"}))
	assert(screen.drawn_from != first, "A new build reloads it.")
	assert(screen.address_words() == "Rain Map · live preview · built from 4f1c2a9b7d10", screen.address_words())
	world.queue_free()
	await in_the_real_browser()
	Wait.done(self, "PASS: the preview screen opens only its own project's preview in its own profile, says why when there's nothing to show, and reloads only for a new build; %s" % note)

var note := ""

## With the browser built: a preview's site runs in its profile (script, its own data, a blob: worker) and loads
## nothing from anywhere else; it can't be sent elsewhere; the owner's profile and another project's can't open it.
func in_the_real_browser() -> void:
	if not BrowserEngine.built():
		note = "the real browser SKIPPED (not built here: tools/build_browser.sh)"
		return
	var home := OS.get_user_data_dir().path_join("preview-screen-test")
	_remove(home)
	DirAccess.make_dir_recursive_absolute(home.path_join("site"))
	OS.set_environment("AGORA_HOME", home)
	var port := 25600 + randi() % 1500
	var owner_port := port + 1600
	OS.set_environment("AGORA_PORT", str(port))  # the preview's server stands where the Agora server would
	var site := home.path_join("site")
	DirAccess.make_dir_recursive_absolute(home.path_join("owner"))
	_write(site.path_join("data.json"), "{\"n\": 7}")
	_write(site.path_join("index.html"), "<!doctype html><title>preview</title><body>A site"
		+ "<img src=\"http://127.0.0.1:%d/pixel.png\"><script>" % owner_port
		+ "fetch('data.json').then(r => r.json()).then(d => { const w = new Worker(URL.createObjectURL("
		+ "new Blob(['postMessage(1)'], {type: 'text/javascript'}))); w.onmessage = () => { document.title = 'preview ' + d.n + ' worker'; }; });"
		+ "</script>")
	_write(home.path_join("owner/page.html"), "<!doctype html><title>owner</title>")
	var owner_log := home.path_join("owner.log")
	var servers := [OS.create_process("python3", [ProjectSettings.globalize_path("res://tools/fixture_server.py"), str(port), site, home.path_join("site.log")]),
		OS.create_process("python3", [ProjectSettings.globalize_path("res://tools/fixture_server.py"), str(owner_port), home.path_join("owner"), owner_log])]
	await create_timer(1.0).timeout
	assert(BrowserEngine.start(), "The host starts: %s" % BrowserEngine.status())
	var url := "http://rain-map-0123456789abcdef.preview.localhost:%d/index.html" % port
	var preview = BrowserEngine.open("preview-rain-map", url, Vector2i(640, 360), 1.0, 30)
	assert(await Wait.until(self, func(): return preview.get_title() == "preview 7 worker", 30.0),
		"The site's script ran, read its own data and started a blob: worker: %s" % preview.get_title())
	assert(not _read(owner_log).contains("pixel.png"), "A preview loads nothing from anywhere else.")
	preview.navigate("http://127.0.0.1:%d/page.html" % owner_port)
	preview.navigate("https://example.com/")
	await create_timer(1.5).timeout
	assert(preview.get_url() == url, "The preview stays on its own address: %s" % preview.get_url())
	assert(_read(owner_log) == "", "Nothing reached another server from the preview's profile: %s" % _read(owner_log))
	var owner = BrowserEngine.open(BrowserEngine.OWNER_PROFILE, "http://127.0.0.1:%d/page.html" % owner_port, Vector2i(640, 360), 1.0, 30)
	assert(await Wait.until(self, func(): return owner.get_title() == "owner" and not owner.is_loading(), 20.0), "The owner's page loads.")
	var asked := _read(home.path_join("site.log")).count("\n")
	owner.navigate(url)
	var other = BrowserEngine.open("preview-other", url, Vector2i(640, 360), 1.0, 30)
	var agents = BrowserEngine.open(BrowserEngine.AGENTS_PROFILE, url, Vector2i(640, 360), 1.0, 30)
	await create_timer(2.0).timeout
	assert(not owner.get_url().contains("preview.localhost"), "The owner's browser never opens a preview: %s" % owner.get_url())
	assert(_read(home.path_join("site.log")).count("\n") == asked, "Neither the owner's, another project's nor the agents' profile reached it.")
	for view in [preview, owner, other, agents]:
		view.close()
	BrowserEngine.stop()
	for pid in servers:
		OS.kill(pid)
	OS.set_environment("AGORA_PORT", "1")
	assert(DirAccess.dir_exists_absolute(home.path_join("browser/preview-rain-map")), "The preview has a profile folder of its own.")
	_remove(home)
	note = "in the real browser a preview runs its site (script, its own data, a blob: worker) and reaches nothing else, and no other profile opens it"

func _write(path: String, text: String) -> void:
	var file := FileAccess.open(path, FileAccess.WRITE)
	file.store_string(text)
	file.close()

func _remove(path: String) -> void:
	var dir := DirAccess.open(path) if DirAccess.dir_exists_absolute(path) else null
	if dir == null:
		return
	dir.include_hidden = true
	for file in dir.get_files():
		dir.remove(file)
	for sub in dir.get_directories():
		_remove(path.path_join(sub))
	DirAccess.remove_absolute(path)

func _read(path: String) -> String:
	return FileAccess.get_file_as_string(path) if FileAccess.file_exists(path) else ""

## The world as the screen binds to it: only its `sidecar`.
class _World extends Node3D:
	var sidecar: Node
	func _init(server: Node) -> void:
		sidecar = server
