extends SceneTree
## Agent screens (DECISIONS 123): the screen in Builder's hall that shows the selected run's change and preview from its
## records, in the agents' own browser profile.
##   - in the Nordic world (headless, offline): the screen hangs on the back wall beside the plinth, facing across the
##     model, at reading size, a world browser screen in the `agents` profile (never the owner's: the home's screens stay
##     `owner`), used by the screen key (C, DECISIONS 128) from its floor in front of it or the hall stool that faces it (seated use);
##   - it shows only what the records say: nothing but its words with the server away or a server that serves no agent
##     pages, "No run selected" with no runs, the newest run's page, the run picked on the Work tab (and the newest again
##     when that is picked); it is reloaded only when what the page is drawn from changes (a result, the state, the
##     review, the merge), never for a helper's step; the bar names the run in words, never the page's key;
##   - with the browser built, the profiles never mix, through the real browser and two test servers: the owner's
##     cookie never reaches the agent pages, an agent page loads nothing from anywhere else and runs no script, the
##     agent profile can't be sent anywhere else, and the owner's profile can't load the agent pages, at the top, in a
##     frame or as a picture, however the address is spelled. (Skipped, and said so, where the browser isn't built.)
##   - `-- --server` (tools/run_tests.sh --e2e, against its throwaway --fake server): the pages the screen would load
##     are the server's, from its records: "No run selected" at first, then a sample run's page, SAMPLE, its change
##     once the run records one; and with the browser built (in a window), the screen draws them.
##   godot --headless --path . --script tests/agent_screens_test.gd
const BrowserEngine = preload("res://scripts/browser/browser_engine.gd")
const WorldScreen = preload("res://scripts/browser/world_screen.gd")
const AgentScreen = preload("res://scripts/browser/agent_screen.gd")
const BuildersHall = preload("res://scripts/nordic/interiors/builders_hall.gd")
const Wait = preload("res://tests/wait.gd")

const KEY := "test-key-test-key-test-key"

var finished := false
var scene: Node3D
var notes: Array[String] = []

func _initialize() -> void:
	if not OS.get_cmdline_user_args().has("--server"):
		OS.set_environment("AGORA_PORT", "1")
	run.call_deferred()
	watchdog.call_deferred()

func watchdog() -> void:
	await create_timer(170.0).timeout
	if not finished:
		push_error("Agent screens test timed out.")
		quit(1)

func run() -> void:
	assert(ResourceLoader.exists("res://scenes/nordic_environment.scn"), "Bake the Nordic world first.")
	if OS.get_cmdline_user_args().has("--server"):
		await against_the_server()
		finished = true
		Wait.done(self, "PASS: against the throwaway server: %s" % ", ".join(notes))
		return
	await in_the_hall()
	await from_the_records()
	await profiles_never_mix()
	finished = true
	Wait.done(self, "PASS: the hall's agent screen hangs on the back wall beside the plinth, in the agents' profile, used with C standing or from the stool facing it; it shows only what the records say (its words offline, No run selected, the newest run, the Work tab's pick) and reloads only when its page's records change; %s" % ", ".join(notes))

func feed(message: Dictionary) -> void:
	scene.sidecar.handle(JSON.stringify(message))

func load_world() -> void:
	scene = load("res://scenes/nordic.tscn").instantiate()
	root.add_child(scene)
	await process_frame
	await physics_frame
	scene.residents.still = true
	scene.sidecar.set_process(false)

func free_world() -> void:
	scene.queue_free()
	await process_frame
	scene = null

# ---- where it stands ---------------------------------------------------------------------------------------------------

func in_the_hall() -> void:
	await load_world()
	var screen = scene.interiors.agent_screen
	assert(screen != null, "Builder's hall has its agent screen.")
	assert(screen is AgentScreen and screen is WorldScreen, "A world browser screen, used like the home's.")
	var hall: Node3D = scene.interiors.rooms["builders_hall"]
	assert(screen.get_parent() == hall and screen.owner == null, "In the hall, runtime only, never baked.")
	var local: Vector3 = hall.global_transform.affine_inverse() * screen.global_position
	assert(local.distance_to(BuildersHall.AGENT_SCREEN_AT) < 0.01, "On the back wall beside the plinth: %s." % local)
	# The bar's end wall by the door, its face at x 14.7 (tools/blender/nordic_builders_hall.py), the well room west of x 4.
	assert(local.x > 14.6 and local.x < 14.7 and absf(local.z) < 3.0, "On the bar's end wall by the door: %s." % local)
	var half: float = screen.panel_size.x * 0.5
	assert(absf(local.z) + half < 4.6, "Within the end wall, clear of the glass and the back wall: %s." % local)
	var faces: Vector3 = hall.global_transform.basis.inverse() * screen.global_transform.basis.z
	assert(faces.x < -0.99, "Facing along the bar, into the room: %s." % faces)
	assert(screen.panel_size.x > 1.5 and screen.panel_size.x < 1.9, "A 75-inch panel, read from a few metres: %.2f m." % screen.panel_size.x)
	assert(screen.resolution == Vector2i(3840, 2160) and is_equal_approx(screen.page_scale, 3.0), "4K, a page 1280 CSS pixels wide.")
	assert(screen.profile == BrowserEngine.AGENTS_PROFILE and screen.profile != BrowserEngine.OWNER_PROFILE, "In the agents' profile.")
	assert(not screen.remember_page and screen.fixed_page(), "Its page follows the records: nothing typed, nothing remembered.")
	for home in scene.browser_screens.screens:
		if home == screen:
			continue
		if str(home.screen_id).begins_with("lab_") or home is AgentScreen:
			# The Project Lab's dashboards (DECISIONS 148) and the chart screen (DECISIONS 204) are agent screens too: the
			# agents' profile, pages from records.
			assert(home.profile == BrowserEngine.AGENTS_PROFILE and home.fixed_page(), "Every agent screen is in the agents' profile.")
		else:
			assert(home.profile == BrowserEngine.OWNER_PROFILE and not home.fixed_page(), "The home's screens stay the owner's.")
	assert(scene.browser_screens.screens.has(screen), "Staged and used by the same controller (--screen-id=builders_hall).")
	assert(scene.browser_screens.find("builders_hall") == screen)
	for candidate: Dictionary in scene.interactables:
		assert(candidate.get("node") != screen.use_spot, "Not E's (E sits and talks): the screen key's.")
	var spot: Vector3 = hall.global_transform.affine_inverse() * (screen.use_spot as Node3D).global_position
	assert(absf(spot.y) < 0.05 and spot.x > 12.0 and spot.x < 14.6 and absf(spot.z) < 3.0, "Its use spot is on the floor before the end wall: %s." % spot)
	scene.player.teleport_to(screen.use_spot.global_position + Vector3(0, 0.05, 0), screen.glass_centre())
	await physics_frame
	await process_frame
	await process_frame
	assert(scene.screen_use.screen_in_view() == screen, "Standing there looking at it, the screen key uses it.")
	# A stool faces it (scripts/seating/): seated, the screen key uses it.
	var seats: Array = scene.seating.seats_facing(screen)
	assert(seats.size() >= 1, "A stool in the hall faces the screen.")
	var stool: Node3D = seats[0]
	assert(stool.furniture == "shop_stool", "It is a hall stool: %s." % stool.furniture)
	var stool_at: Vector3 = hall.global_transform.affine_inverse() * stool.global_position
	assert(Vector2(stool_at.x, stool_at.z).distance_to(Vector2(local.x, local.z)) < 2.6, "A couple of metres from the glass: %s." % stool_at)
	if BrowserEngine.built():
		assert(screen.state == "headless", "Headless, a built browser stays off: %s." % screen.state)
	else:
		assert(screen.state == "unbuilt" and screen.caption.text.contains("isn't built"), "Unbuilt, the glass says so.")
	assert(screen.target == "" and screen.notice.contains("isn't connected"), "Offline: nothing to show, said so: %s." % screen.notice)
	await free_world()

# ---- what it shows -----------------------------------------------------------------------------------------------------

func run_record(id: String, title: String, started: String, extra: Dictionary = {}) -> Dictionary:
	var record := {"id": id, "contractor_id": "builder", "title": title, "source": "task", "status": "running",
		"started_at": started, "helpers": [], "artifacts": []}
	record.merge(extra, true)
	return record

func from_the_records() -> void:
	await load_world()
	var screen = scene.interiors.agent_screen
	var base := "http://127.0.0.1:1/screen/%s/" % KEY
	# The server away: nothing but its words.
	var want: Dictionary = screen.wanted()
	assert(want["url"] == "" and str(want["notice"]).contains("isn't connected"), "Offline: %s" % want)
	# A server that serves no agent pages (an older one), or pages anywhere but this computer's server at its port.
	feed({"type": "ready", "live": true, "model": "test", "contractors": ["genesis", "builder"]})
	assert(screen.wanted()["url"] == "" and str(screen.notice).contains("doesn't serve"), "An older server: said so: %s" % screen.notice)
	feed({"type": "ready", "live": true, "model": "test", "contractors": ["genesis", "builder"],
		"screens": "http://127.0.0.1:9/screen/%s/" % KEY})
	assert(screen.wanted()["url"] == "", "Pages from another port are never loaded.")
	feed({"type": "ready", "live": true, "model": "test", "contractors": ["genesis", "builder"], "screens": base})
	assert(screen.notice == "", "Connected: the page, not words.")
	assert(screen.target == base + "none", "No runs: No run selected: %s." % screen.target)
	assert(screen.address_words() == "Builder's work · no run selected", screen.address_words())
	# Runs: the newest, then the Work tab's pick, then the newest again.
	feed({"type": "runs", "items": [run_record("run_old", "Warmer lamps", "2026-10-07T10:00:00+00:00", {"status": "completed"}),
		run_record("run_new", "A jetty bench", "2026-10-08T10:00:00+00:00")]})
	assert(screen.target == base + "run/run_new", "The newest run: %s." % screen.target)
	assert(screen.address_words().contains("A jetty bench") and not screen.address_words().contains(KEY), "The bar says the run, never the key.")
	var drawn: String = screen.drawn_from
	# A helper's step changes nothing on the page: no reload.
	feed({"type": "run", "id": "run_new", "contractor_id": "builder", "title": "A jetty bench", "source": "task",
		"status": "running", "started_at": "2026-10-08T10:00:00+00:00", "artifacts": [],
		"helpers": [{"id": "h1", "role": "carpenter", "label": "Carpenter", "bench": 0, "state": "working", "detail": "Editing"}]})
	assert(screen.drawn_from == drawn, "A helper's step: the page is as it was.")
	# A result does.
	feed({"type": "run", "id": "run_new", "contractor_id": "builder", "title": "A jetty bench", "source": "task",
		"status": "running", "started_at": "2026-10-08T10:00:00+00:00", "helpers": [],
		"artifacts": [{"id": "run_new-a1", "helper_id": "", "kind": "diff", "title": "Change", "body": "+ bench"}]})
	assert(screen.drawn_from != drawn and screen.target == base + "run/run_new", "A new result: the page is drawn again.")
	drawn = screen.drawn_from
	feed({"type": "run", "id": "run_new", "contractor_id": "builder", "title": "A jetty bench", "source": "task",
		"status": "completed", "started_at": "2026-10-08T10:00:00+00:00", "helpers": [],
		"artifacts": [{"id": "run_new-a1", "helper_id": "", "kind": "diff", "title": "Change", "body": "+ bench"}],
		"review": {"sha": "abc123"}})
	assert(screen.drawn_from != drawn, "Finished with a review: drawn again.")
	# Another contractor's run is not this screen's.
	feed({"type": "run", "id": "run_mail", "contractor_id": "correspondent", "title": "Mail", "source": "task",
		"status": "running", "started_at": "2026-10-08T11:00:00+00:00", "helpers": [], "artifacts": []})
	assert(screen.target == base + "run/run_new", "Another contractor's run changes nothing here.")
	# Picked on the Work tab: that run, until the newest is picked again.
	scene.ui.contractor_page.run_picked.emit("builder", "run_old", false)
	assert(screen.target == base + "run/run_old", "The Work tab's pick: %s." % screen.target)
	assert(screen.address_words().contains("picked on the Work tab"), screen.address_words())
	scene.ui.contractor_page.run_picked.emit("correspondent", "run_mail", false)
	assert(screen.target == base + "run/run_old", "Another contractor's pick changes nothing here.")
	scene.ui.contractor_page.run_picked.emit("builder", "run_new", true)
	assert(screen.target == base + "run/run_new", "Back to the newest.")
	# The server going away: its words again, never a page from before.
	scene.sidecar.set_state("offline", "gone")
	assert(screen.notice.contains("isn't connected") and not screen.showing_picture(), "Offline again: words, no page.")
	await free_world()

# ---- the profiles never mix (the real browser) -----------------------------------------------------------------------

func profiles_never_mix() -> void:
	if not BrowserEngine.built():
		notes.append("the profiles' separation in the real browser SKIPPED (not built here: tools/build_browser.sh)")
		return
	var home := OS.get_user_data_dir().path_join("agent-screens-test")
	_remove(home)
	DirAccess.make_dir_recursive_absolute(home)
	OS.set_environment("AGORA_HOME", home)
	var agent_port := 24000 + randi() % 1500
	var owner_port := agent_port + 1600
	# The agent pages' server stands where the Agora server would (AGORA_PORT); the owner's web is another server.
	OS.set_environment("AGORA_PORT", str(agent_port))
	assert(BrowserEngine.agent_pages() == "http://127.0.0.1:%d/screen/" % agent_port)
	var agent_dir := home.path_join("agent_site")
	var owner_dir := home.path_join("owner_site")
	DirAccess.make_dir_recursive_absolute(agent_dir.path_join("screen/" + KEY))
	DirAccess.make_dir_recursive_absolute(owner_dir)
	var pixel := Image.create(4, 4, false, Image.FORMAT_RGB8)
	pixel.fill(Color.WHITE)
	pixel.save_png(agent_dir.path_join("screen/%s/pixel.png" % KEY))
	pixel.save_png(owner_dir.path_join("pixel.png"))
	_write(agent_dir.path_join("screen/%s/page.html" % KEY), "<!doctype html><title>agent page</title><body>An agent page"
		+ "<img src=\"http://127.0.0.1:%d/pixel.png\"><iframe src=\"http://127.0.0.1:%d/frame.html\"></iframe>" % [owner_port, owner_port]
		+ "<script>document.title = 'a script ran'</script>")
	_write(owner_dir.path_join("cookie.html"), "<!doctype html><title>owner</title><script>document.cookie = 'owner_secret=1; path=/';"
		+ " document.title = 'cookie set'</script>")
	_write(owner_dir.path_join("frame.html"), "<!doctype html><title>frame</title>")
	_write(owner_dir.path_join("embed.html"), "<!doctype html><title>embed</title>"
		+ "<img src=\"http://localhost:%d/screen/%s/pixel.png\">" % [agent_port, KEY]
		+ "<img src=\"http://127.0.0.1:%d/screen/%s/pixel.png?b\">" % [agent_port, KEY]
		+ "<iframe src=\"http://127.0.0.1:%d/screen/%s/page.html\"></iframe>" % [agent_port, KEY])
	var agent_log := home.path_join("agent.log")
	var owner_log := home.path_join("owner.log")
	var servers := [OS.create_process("python3", [ProjectSettings.globalize_path("res://tools/fixture_server.py"), str(agent_port), agent_dir, agent_log]),
		OS.create_process("python3", [ProjectSettings.globalize_path("res://tools/fixture_server.py"), str(owner_port), owner_dir, owner_log])]
	await create_timer(1.0).timeout
	assert(BrowserEngine.start(), "The host starts: %s" % BrowserEngine.status())
	var agent_page := "http://127.0.0.1:%d/screen/%s/page.html" % [agent_port, KEY]
	# The owner's own web, with a cookie on 127.0.0.1 (a cookie ignores ports: one profile would send it everywhere there).
	var owner = BrowserEngine.open(BrowserEngine.OWNER_PROFILE, "http://127.0.0.1:%d/cookie.html" % owner_port, Vector2i(640, 360), 1.0, 30)
	assert(await Wait.until(self, func(): return owner.get_title() == "cookie set", 30.0), "The owner's page ran and set its cookie: %s" % owner.get_title())
	# The agents' profile on its own page.
	var agent = BrowserEngine.open(BrowserEngine.AGENTS_PROFILE, agent_page, Vector2i(640, 360), 1.0, 30)
	assert(await Wait.until(self, func(): return agent.has_frame() and agent.get_title() == "agent page" and not agent.is_loading(), 30.0),
		"The agent page draws: %s" % agent.get_title())
	await create_timer(1.0).timeout
	assert(agent.get_title() == "agent page", "No script runs in an agent page: %s." % agent.get_title())
	var agent_requests := _read(agent_log)
	assert(agent_requests.contains("/screen/%s/page.html\t\n" % KEY), "The agent page was asked for, with no cookie: %s" % agent_requests)
	assert(not agent_requests.contains("owner_secret"), "The owner's cookie never reaches the agent pages.")
	var owner_requests := _read(owner_log)
	assert(not owner_requests.contains("pixel.png") and not owner_requests.contains("frame.html"),
		"An agent page loads nothing from anywhere else (picture or frame): %s" % owner_requests)
	# The agents' profile can't be sent elsewhere.
	var owner_before := _read(owner_log).count("\n")
	agent.navigate("http://127.0.0.1:%d/cookie.html" % owner_port)
	agent.navigate("https://example.com/")
	await create_timer(2.0).timeout
	assert(agent.get_url() == agent_page, "The agent screen stays on its page: %s." % agent.get_url())
	assert(_read(owner_log).count("\n") == owner_before, "Nothing reached the owner's server from the agents' profile: %s" % _read(owner_log))
	# The owner's profile never loads the agent pages: at the top, as pictures or in a frame, however spelled.
	var before := _read(agent_log).count("\n")
	owner.navigate(agent_page)
	owner.navigate("http://localhost:%d/screen/%s/page.html" % [agent_port, KEY])
	await create_timer(1.5).timeout
	assert(not owner.get_url().contains(str(agent_port)), "The owner's browser didn't open the agent page: %s." % owner.get_url())
	owner.navigate("http://127.0.0.1:%d/embed.html" % owner_port)
	assert(await Wait.until(self, func(): return owner.get_title() == "embed" and not owner.is_loading(), 20.0), "The owner's page loads: %s" % owner.get_title())
	await create_timer(1.5).timeout
	assert(_read(agent_log).count("\n") == before, "Nothing of the owner's reached the agent pages: %s" % _read(agent_log))
	# Separate folders under the profiles' root.
	assert(DirAccess.dir_exists_absolute(home.path_join("browser/owner")) and DirAccess.dir_exists_absolute(home.path_join("browser/agents")),
		"Two profiles, each its own folder.")
	owner.close()
	agent.close()
	BrowserEngine.stop()
	for pid in servers:
		OS.kill(pid)
	OS.set_environment("AGORA_PORT", "1")
	_remove(home)
	notes.append("in the real browser the profiles never mix (no cookie across, no load across either way, no script in an agent page)")

# ---- against the throwaway server (tools/run_tests.sh --e2e) ---------------------------------------------------------

func against_the_server() -> void:
	await load_world()
	scene.sidecar.set_process(true)
	assert(await Wait.until(self, func(): return scene.sidecar.is_ready(), 20.0), "Connected to the throwaway server.")
	var screen = scene.interiors.agent_screen
	var base: String = scene.sidecar.screen_pages
	assert(base.begins_with(BrowserEngine.agent_pages()), "The server says where its agent pages are, at its own port: %s" % base.left(30))
	# The runs come just after `ready`: what the server already holds (the end-to-end conversation's, if it ran first).
	await create_timer(1.5).timeout
	var latest: Dictionary = scene.sidecar.latest_run("builder")
	if latest.is_empty():
		assert(screen.target == base + "none", "No runs: %s" % screen.target)
		var none := await fetch(base + "none")
		assert(none.contains("No run selected") and none.contains("SAMPLE"), "The server's own page: No run selected, a sample server's.")
		notes.append("No run selected first")
	# A run to show: the sample (the end-to-end conversation before this may have left a run going, which then stays
	# the newest; either way the screen shows the newest, from its records).
	var before := str(latest.get("id", ""))
	scene.sidecar.start_sample_run("builder")
	await Wait.until(self, func(): return str(scene.sidecar.latest_run("builder").get("id", "")) != before, 15.0)
	var run: Dictionary = scene.sidecar.latest_run("builder")
	assert(not run.is_empty(), "Builder has a run.")
	var run_id := str(run["id"])
	assert(await Wait.until(self, func(): return screen.target == base + "run/" + run_id, 5.0), "The screen follows the newest run: %s" % screen.target)
	var page := await fetch(base + "run/" + run_id)
	assert(page.contains(escaped(str(run.get("title", "")))) and page.contains("SAMPLE"), "Its page is the run's record, a sample's.")
	assert(page.contains("No preview yet"), "No pictures were recorded: said so.")
	assert(await Wait.until(self, func(): return Records_has_diff(scene.sidecar.runs.get(run_id, {})), 90.0), "The run records a change.")
	page = await fetch(base + "run/" + run_id)
	var change := ""
	for artifact in scene.sidecar.runs[run_id].get("artifacts", []):
		if artifact.get("kind", "") == "diff":
			change = str(artifact.get("title", ""))
	assert(page.contains(escaped(change)) and not page.contains("No change yet"), "Once recorded, the change is on the page.")
	notes.append("a run's page from its records (SAMPLE, No preview yet, then its change once recorded)")
	await free_world()

## Text as the pages write it (screens.py esc()).
static func escaped(text: String) -> String:
	return text.replace("&", "&amp;").replace("<", "&lt;").replace(">", "&gt;").replace("\"", "&quot;").replace("'", "&#x27;")

static func Records_has_diff(run: Dictionary) -> bool:
	for artifact in run.get("artifacts", []):
		if artifact.get("kind", "") == "diff":
			return true
	return false

## The page at `url` as the server answers it.
func fetch(url: String) -> String:
	var request := HTTPRequest.new()
	root.add_child(request)
	var result := [null]
	request.request_completed.connect(func(_result, code, _headers, body): result[0] = [code, body])
	assert(request.request(url) == OK)
	await Wait.until(self, func(): return result[0] != null, 10.0)
	request.queue_free()
	assert(result[0] != null and result[0][0] == 200, "The server answers %s." % url.get_slice("/screen/", 0))
	return (result[0][1] as PackedByteArray).get_string_from_utf8()

func _write(path: String, text: String) -> void:
	var file := FileAccess.open(path, FileAccess.WRITE)
	file.store_string(text)
	file.close()

func _read(path: String) -> String:
	return FileAccess.get_file_as_string(path) if FileAccess.file_exists(path) else ""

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
