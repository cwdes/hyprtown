extends SceneTree
## The Nordic world's sky display (scripts/nordic/sky_display.gd; DECISIONS 85, 127), driven through the Agora server
## connection's own path (scripts/sidecar_client.gd handle(), the way real messages arrive). Every value binds to a
## record, and every unknown is shown as unknown:
##   - the local day, time and date, live: it follows the clock within a second, in 12-hour time;
##   - mail: the mail desk's important plus can-wait counts (never promotions), "N to read" as the Mail tab words it,
##     its categories underneath, only while the server is connected, the desk set up and the inbox read; otherwise a
##     dim dash with why (offline, not set up, not read yet, mail off), never a number; the offline test model's
##     mailbox is captioned as a sample;
##   - agents: the charter's contractors counted by their latest runs (at work, needs you, free), as the agents' nameplates
##     word them; unknown until the charter arrives;
##   - waiting for you: approvals pending plus questions waiting, as the Approvals button counts them;
##   - Builder: its latest run's state and title; a sample run says so; no run, "free";
##   - the world's own weather (scripts/nordic/weather.gd's stage), captioned as the world's;
##   - offline: what the server had reported stays, greyed, "as last known" with when the connection went; nothing it
##     never reported is shown as known;
##   - nothing on it is clickable: no collider, area or control, no input handling, never among the world's
##     interactables; it hangs high in the sky east over the open sea, facing the islands, exempt from fog, drawn after
##     the mist, and its brightness follows the world's light.
## CPU/state checks only: they say nothing about how it looks (tools/shot.gd --group=sky does).
##   godot --headless --path . --script tests/sky_display_test.gd
const Display = preload("res://scripts/nordic/sky_display.gd")
const SidecarClient = preload("res://scripts/sidecar_client.gd")
const Preview = preload("res://scripts/nordic/interiors/preview.gd")
const Layout = preload("res://scripts/nordic/layout.gd")
const NordicLight = preload("res://scripts/nordic/light.gd")
const Wait = preload("res://tests/wait.gd")
const Clouds = preload("res://scripts/nordic/clouds.gd")

var finished := false

## A stand-in for the world's weather: only its `stage` is read.
class FakeWeather extends Node:
	var stage := "clear"

func _initialize() -> void:
	OS.set_environment("AGORA_PORT", "1")
	run.call_deferred()
	watchdog.call_deferred()

func watchdog() -> void:
	await create_timer(150.0).timeout
	if not finished:
		push_error("Sky display test timed out.")
		quit(1)

func run() -> void:
	type()
	await clock()
	await mail()
	await agents_and_waiting()
	await builder()
	await offline()
	await weather()
	veil()
	await in_the_world()
	finished = true
	Wait.done(self, "PASS: the sky display shows the live local time and date; mail, agents, what waits for you and Builder's run only as the records say (a dim dash with why when unknown, a sample captioned as one, last known greyed and labelled while offline); the world's own weather labelled as the world's; nothing clickable, high east over the sea, exempt from fog, lit by the world's light, with clouds that veil it only now and then, partly, and not at dusk")

## The clouds (the sky's own low cloud, scripts/nordic/clouds.gd, seen through the display from the islands): over six
## hours, sampled across the display, they never hide it, veil it noticeably only a minority of the time, clear it for
## long stretches, and they do show up (a feature nobody sees is no feature).
func veil() -> void:
	var points: Array[Vector2] = []
	for x in range(-180, 181, 20):
		for y in [-80, -55, -30, -12, 0, 10, 20, 31]:
			points.append(Vector2(x, y))
	var steps := 0
	var veiled := 0       # the display's mean veil over 0.18: a cloud you would notice
	var heavy := 0        # any point past 0.5
	var longest := 0
	var run := 0
	var peak := 0.0
	for step in range(0, 6 * 3600, 2):
		var mean := 0.0
		var top := 0.0
		for point in points:
			var v := Display.veil_at(point, float(step))
			mean += v
			top = maxf(top, v)
		mean /= points.size()
		steps += 1
		peak = maxf(peak, top)
		if mean > 0.18:
			veiled += 1
			run += 1
			longest = maxi(longest, run)
		else:
			run = 0
		if top > 0.5:
			heavy += 1
	var share := float(veiled) / steps
	print("veil: noticeably veiled %.1f%% of the time, heavy somewhere %.1f%%, longest veiled spell %d s, peak %.2f" % [share * 100.0, 100.0 * heavy / steps, longest * 2, peak])
	assert(share > 0.01, "Clouds do come: %.3f." % share)
	assert(share < 0.2, "Veiled for a minority of the time only: %.3f." % share)
	assert(peak <= 0.7 and peak > 0.4, "Partly veiled, never hidden: peak %.2f." % peak)
	assert(longest * 2 <= 60, "Each veiled spell clears within a minute: %d s." % (longest * 2))
	# Not at dusk (and never when the light says none): the light's table carries it.
	var overcast: Dictionary = NordicLight.light_values("overcast")["shaders"][Display.SHADER]
	var dusk: Dictionary = NordicLight.light_values("dusk")["shaders"][Display.SHADER]
	assert(float(overcast["veil_strength"]) > 0.0 and float(dusk["veil_strength"]) == 0.0, "Clouds in the day, none at dusk.")
	var display := Display.new()
	display.build()
	display.set_light("dusk")
	assert(display.veil_strength == 0.0, "At dusk nothing veils it.")
	# The clouds are the sky's (scripts/nordic/clouds.gd): their clock runs in every light, and a render may hold it.
	var before := display.cloud_time
	display._process(1.0)
	assert(display.cloud_time > before, "The sky's clouds drift at dusk too.")
	display.set_light("overcast")
	assert(display.veil_strength > 0.0)
	display.hold_clouds(400.0)
	display._process(1.0)
	assert(display.cloud_time == 400.0, "A held clock stands still.")
	display.free()

func stage() -> Dictionary:
	var sidecar: Node = SidecarClient.new()
	sidecar.enabled = false
	root.add_child(sidecar)
	var display: Node3D = Display.new()
	root.add_child(display)
	display.bind(sidecar)
	return {"display": display, "sidecar": sidecar}

func done(staged: Dictionary) -> void:
	staged["display"].queue_free()
	staged["sidecar"].queue_free()

## The server says it is there (as the offline test model's server does).
func connect_up(sidecar: Node) -> void:
	Preview.feed(sidecar, {"type": "ready", "live": false, "model": "", "contractors": []})

## The charter with these contractors (only their ids are read here).
func charter(sidecar: Node, ids: Array) -> void:
	Preview.feed(sidecar, {"type": "charter", "capabilities": [], "delegation": {},
		"contractors": ids.map(func(id): return {"id": id, "name": str(id).capitalize(), "grants": []})})

## A run of `contractor`'s, as the server reports one.
func run_of(contractor: String, run_id: String, status: String, lead_state := "overseeing", source := "task",
		title := "Fix the jetty lamps", started := "2026-10-08T09:00:00+00:00") -> Dictionary:
	var made := Preview.test_run(1, status, ["working"], run_id)
	made.merge({"contractor_id": contractor, "lead_state": lead_state, "source": source, "title": title,
		"started_at": started}, true)
	return made

# ---- the type -----------------------------------------------------------------------------------------------------------

## Every letter of everything the display writes is drawn, one glyph each (no ligature or missing glyph drops one).
func type() -> void:
	for value: String in ["TUE 11:45 PM", "WED 12:00 AM", "OCTOBER 8", "SEPTEMBER 30", "11 to read", "—", "offline",
			"not set up", "not read yet", "mail off", "last check failed", "sample · 3 important · 8 can wait",
			"1 at work", "agents · 1 needs you · 2 free", "2 waiting",
			"for you · 1 approval · 1 question", "Mason · at work", "Mason · —", "finished: Fix the jetty lamps",
			"sample · add a fountain to the court", "Fix the jetty lamps and the r…", "as last known · 10:41 AM",
			"drizzle", "the world's weather", "fifty ffi", "Builder’s"]:
		var made: Dictionary = Display.glyph_mesh(value, 6.0)
		var mesh: Mesh = made["mesh"]
		var letters := value.replace(" ", "").length()
		assert(mesh != null and mesh.get_faces().size() / 6 == letters,
			"'%s': %d glyphs drawn for %d letters." % [value, mesh.get_faces().size() / 6 if mesh else 0, letters])
	assert(Display.glyph_mesh("", 6.0)["mesh"] == null)
	# The hierarchy: the time largest, then the counts, then the quieter row and the captions.
	var cap := func(part: String) -> float: return float(Display.PARTS[part][1])
	assert(cap.call("Time") > cap.call("Mail") and cap.call("Mail") > cap.call("Builder") and cap.call("Builder") > cap.call("BuilderCaption")
		and cap.call("Mail") > cap.call("MailCaption"), "Time largest, then the counts, then the rest.")
	# Laid out without overlaps: in each row the columns' widest likely texts keep apart.
	for row: Array in [[["11 to read", "1 at work", "12 waiting"], Display.SIDE_CAP],
			[["sample · 3 important · 8 can wait", "agents · 1 needs you · 2 free", "for you · 1 approval · 1 question"], Display.CAPTION_CAP],
			[["Mason · needs you", "", "clearing"], Display.ROW2_CAP],
			[["finished: Fix the jetty lamps and the r…", "", "the world's weather"], Display.ROW2_CAPTION_CAP]]:
		var texts: Array = row[0]
		var widths := texts.map(func(value): return (Display.glyph_mesh(value, row[1])["bounds"] as Rect2).size.x if value != "" else 0.0)
		assert(Display.SIDE_X - widths[0] * 0.5 > widths[1] * 0.5 + 4.0 and Display.SIDE_X - widths[2] * 0.5 > widths[1] * 0.5 + 4.0,
			"Row %s: the columns keep apart (%s)." % [texts, widths])

# ---- the time -----------------------------------------------------------------------------------------------------------

func clock() -> void:
	assert(Display.time_text({"weekday": 2, "hour": 23, "minute": 45}) == "TUE 11:45 PM")
	assert(Display.time_text({"weekday": 0, "hour": 0, "minute": 5}) == "SUN 12:05 AM", "Midnight is 12 AM.")
	assert(Display.time_text({"weekday": 6, "hour": 12, "minute": 0}) == "SAT 12:00 PM", "Noon is 12 PM.")
	assert(Display.time_text({"weekday": 1, "hour": 9, "minute": 7}) == "MON 9:07 AM")
	assert(Display.date_text({"month": 10, "day": 8}) == "OCTOBER 8")
	assert(Display.date_text({"month": 1, "day": 31}) == "JANUARY 31")
	var staged := stage()
	var display: Node3D = staged["display"]
	# By default it reads the system's local time.
	var before := Display.time_text(Time.get_datetime_dict_from_system())
	display.show_time()
	var after := Display.time_text(Time.get_datetime_dict_from_system())
	assert(display.text("Time") in [before, after], "The display shows the local time: %s." % display.text("Time"))
	assert(display.text("Date") == Display.date_text(Time.get_datetime_dict_from_system()), "And today's date.")
	# Live: when the clock moves on, the display follows within a second, by itself.
	var now := {"weekday": 2, "hour": 23, "minute": 45, "month": 10, "day": 6}
	display.clock = func() -> Dictionary: return now
	assert(await Wait.until(self, func(): return display.text("Time") == "TUE 11:45 PM", 2.0), "It reads the clock it is given.")
	assert(display.text("Date") == "OCTOBER 6")
	now["minute"] = 46   # (changed in place: a lambda holds its own copy of a local variable)
	assert(await Wait.until(self, func(): return display.text("Time") == "TUE 11:46 PM", 2.0), "The time is live.")
	now.merge({"weekday": 3, "hour": 0, "minute": 0, "day": 7}, true)
	assert(await Wait.until(self, func(): return display.text("Time") == "WED 12:00 AM", 2.0), "The day turns over.")
	assert(display.text("Date") == "OCTOBER 7", "The date with it.")
	done(staged)
	await process_frame

# ---- the mail -----------------------------------------------------------------------------------------------------------

func mail() -> void:
	var staged := stage()
	var display: Node3D = staged["display"]
	var sidecar: Node = staged["sidecar"]
	await process_frame
	unknown(display, "Mail", "offline", "No server, never connected: unknown, said so.")
	connect_up(sidecar)
	unknown(display, "Mail", "", "Connected, but no mail desk report: unknown.")
	Preview.feed(sidecar, Preview.test_mail({}, false, "not_set_up"))
	unknown(display, "Mail", "not set up", "Gmail not set up: unknown, said so.")
	Preview.feed(sidecar, Preview.test_mail({"important": 2}, false, "no_password"))
	unknown(display, "Mail", "not set up", "No password yet: unknown, never the counts.")
	var unread := Preview.test_mail({"important": 2, "later": 3}, false, "ready")
	unread["status"]["checked_at"] = ""
	Preview.feed(sidecar, unread)
	unknown(display, "Mail", "not read yet", "Set up but never read: nothing is counted yet.")
	assert(display.level("Envelope") < 1.0, "The envelope dims with it.")
	# The offline test model's made-up mailbox: its counts, captioned as a sample, as the Mail tab marks it.
	Preview.feed(sidecar, Preview.test_mail({"important": 3, "later": 8, "promotions": 41}))
	assert(display.text("Mail") == "11 to read", "Important plus can wait, never promotions: %s." % display.text("Mail"))
	assert(display.text("MailCaption") == "sample · 3 important · 8 can wait", "The made-up mailbox is captioned as a sample: %s." % display.text("MailCaption"))
	assert(display.level("Envelope") == 1.0 and display.level("Mail") == 1.0 and display.stale("Mail") == 0.0, "A known count is lit.")
	# Real counts: their categories, no sample; they follow every report.
	Preview.feed(sidecar, Preview.test_mail({"important": 2, "later": 0, "promotions": 500}, false))
	assert(display.text("Mail") == "2 to read" and display.text("MailCaption") == "2 important · 0 can wait", "Real counts, by category.")
	Preview.feed(sidecar, Preview.test_mail({"important": 0, "later": 0, "promotions": 9}, false))
	assert(display.text("Mail") == "0 to read", "Nothing relevant: zero, not hidden.")
	var failed := Preview.test_mail({"important": 1, "later": 4}, false, "failed")
	failed["status"]["checked_at"] = "2026-10-06T18:00:00+00:00"
	Preview.feed(sidecar, failed)
	assert(display.text("Mail") == "5 to read" and display.text("MailCaption") == "last check failed · 1 important · 4 can wait",
		"After a failed check: the counts as last read, and that the check failed (%s)." % display.text("MailCaption"))
	Preview.feed(sidecar, Preview.test_mail({"important": 1}, false, "off"))
	unknown(display, "Mail", "mail off", "The charter's mail.read off: unknown, said so.")
	done(staged)
	await process_frame

## A server item shown as unknown: a dim dash (or the item's own word for it) with why, not greyed as last known.
func unknown(display: Node3D, item: String, caption: String, why: String, value := "—") -> void:
	assert(display.text(item) == value, why + " (shows %s)" % display.text(item))
	assert(display.text(item + "Caption") == caption, why + " (caption %s)" % display.text(item + "Caption"))
	assert(display.level(item) < float(Display.PARTS[item][2]) and display.stale(item) == 0.0, why + " (dim, not as last known)")

# ---- agents and what waits for you --------------------------------------------------------------------------------------

func agents_and_waiting() -> void:
	var staged := stage()
	var display: Node3D = staged["display"]
	var sidecar: Node = staged["sidecar"]
	unknown(display, "Agents", "agents · offline", "No server: agents unknown.")
	unknown(display, "Waiting", "for you · offline", "No server: what waits unknown.")
	connect_up(sidecar)
	unknown(display, "Agents", "agents", "Connected, no charter yet: unknown, never all free.")
	charter(sidecar, ["genesis", "builder", "correspondent"])
	assert(display.text("Agents") == "0 at work" and display.text("AgentsCaption") == "agents · 3 free", "The charter's three, none running.")
	Preview.feed(sidecar, run_of("builder", "run-1", "running"))
	assert(display.text("Agents") == "1 at work" and display.text("AgentsCaption") == "agents · 2 free", "A running run: at work.")
	Preview.feed(sidecar, run_of("correspondent", "run-2", "running", "needs_you"))
	assert(display.text("Agents") == "1 at work" and display.text("AgentsCaption") == "agents · 1 needs you · 1 free",
		"A lead waiting on you: needs you (%s)." % display.text("AgentsCaption"))
	# An older run doesn't count: the latest one does.
	Preview.feed(sidecar, run_of("genesis", "run-old", "running", "overseeing", "task", "Old", "2026-10-01T09:00:00+00:00"))
	Preview.feed(sidecar, run_of("genesis", "run-new", "completed", "idle", "task", "New", "2026-10-08T10:00:00+00:00"))
	assert(display.text("Agents") == "1 at work", "Only each one's latest run counts.")
	Preview.feed(sidecar, run_of("builder", "run-1", "completed", "idle"))
	assert(display.text("Agents") == "0 at work", "Finished: free again.")
	# A sample run at work is labelled.
	Preview.feed(sidecar, run_of("builder", "run-s", "running", "overseeing", "sample", "Sample: add a fountain to the court", "2026-10-08T11:00:00+00:00"))
	assert(display.text("AgentsCaption") == "sample · agents · 1 needs you · 1 free", "A sample run's work is a sample: %s." % display.text("AgentsCaption"))
	# What waits: approvals plus questions, as the Approvals button counts.
	assert(display.text("Waiting") == "0 waiting" and display.text("WaitingCaption") == "for you", "Nothing waiting: zero.")
	Preview.feed(sidecar, {"type": "approvals", "pending": 2, "items": []})
	assert(display.text("Waiting") == "2 waiting" and display.text("WaitingCaption") == "for you · 2 approvals")
	Preview.feed(sidecar, {"type": "questions", "waiting": 1, "items": []})
	assert(display.text("Waiting") == "3 waiting" and display.text("WaitingCaption") == "for you · 2 approvals · 1 question",
		"Approvals and questions: %s, %s." % [display.text("Waiting"), display.text("WaitingCaption")])
	assert(display.level("Waiting") == 1.0 and display.level("Agents") == 1.0, "Known counts are lit.")
	done(staged)
	await process_frame

# ---- Builder's run ------------------------------------------------------------------------------------------------------

func builder() -> void:
	var staged := stage()
	var display: Node3D = staged["display"]
	var sidecar: Node = staged["sidecar"]
	unknown(display, "Builder", "offline", "No server: Builder's run unknown.", "Mason · —")
	connect_up(sidecar)
	assert(display.text("Builder") == "Mason · free" and display.text("BuilderCaption") == "no work yet", "No run reported: free, nothing made up.")
	Preview.feed(sidecar, run_of("builder", "run-1", "running"))
	assert(display.text("Builder") == "Mason · at work" and display.text("BuilderCaption") == "Fix the jetty lamps", "Its run and its title.")
	Preview.feed(sidecar, run_of("builder", "run-1", "running", "needs_you"))
	assert(display.text("Builder") == "Mason · needs you", "Its lead waiting on you.")
	Preview.feed(sidecar, run_of("builder", "run-1", "failed", "idle"))
	assert(display.text("Builder") == "Mason · free" and display.text("BuilderCaption") == "failed: Fix the jetty lamps", "How the last one ended.")
	Preview.feed(sidecar, run_of("builder", "run-2", "running", "overseeing", "task",
		"Fix the jetty lamps and the rail along the north boardwalk", "2026-10-08T12:00:00+00:00"))
	assert(display.text("BuilderCaption") == "Fix the jetty lamps and the r…", "A long title shortened: %s." % display.text("BuilderCaption"))
	Preview.feed(sidecar, run_of("builder", "run-3", "running", "overseeing", "sample", "Sample: add a fountain to the court", "2026-10-08T13:00:00+00:00"))
	assert(display.text("BuilderCaption") == "sample · add a fountain to the court", "A sample run says so: %s." % display.text("BuilderCaption"))
	# Another contractor's run is not Builder's.
	Preview.feed(sidecar, run_of("correspondent", "run-4", "running", "overseeing", "task", "Sort", "2026-10-08T14:00:00+00:00"))
	assert(display.text("BuilderCaption") == "sample · add a fountain to the court")
	done(staged)
	await process_frame

# ---- offline: as last known ---------------------------------------------------------------------------------------------

func offline() -> void:
	var staged := stage()
	var display: Node3D = staged["display"]
	var sidecar: Node = staged["sidecar"]
	var now := {"weekday": 4, "hour": 10, "minute": 41, "month": 10, "day": 8}
	display.clock = func() -> Dictionary: return now
	connect_up(sidecar)
	charter(sidecar, ["genesis", "builder"])
	Preview.feed(sidecar, run_of("builder", "run-1", "running"))
	Preview.feed(sidecar, {"type": "approvals", "pending": 1, "items": []})
	Preview.feed(sidecar, Preview.test_mail({"important": 2, "later": 3}, false))
	# The server goes away: what it had reported stays, greyed and dim, labelled as last known with when it went.
	sidecar.set_state("offline", "Sidecar not running.")
	sidecar.mail["status"] = {"sample": false}
	sidecar.mail_changed.emit(sidecar.mail)
	for item: String in ["Mail", "Agents", "Waiting", "Builder"]:
		assert(display.stale(item) == 1.0 and display.level(item) < float(Display.PARTS[item][2]), "%s greyed while offline." % item)
		assert(display.text(item + "Caption") == "as last known · 10:41 AM", "%s labelled as last known: %s." % [item, display.text(item + "Caption")])
	assert(display.text("Mail") == "5 to read" and display.text("Agents") == "1 at work" and display.text("Waiting") == "1 waiting"
		and display.text("Builder") == "Mason · at work", "The values as last known.")
	assert(display.stale("Envelope") == 1.0, "The envelope greys with the count.")
	# Back: live again, no longer grey.
	now["minute"] = 50
	connect_up(sidecar)
	Preview.feed(sidecar, Preview.test_mail({"important": 1, "later": 0}, false))
	assert(display.text("Mail") == "1 to read" and display.stale("Mail") == 0.0 and display.level("Mail") == 1.0, "Live again.")
	assert(display.stale("Agents") == 0.0 and display.text("AgentsCaption") != "as last known · 10:41 AM", "Every item live again.")
	done(staged)
	await process_frame

# ---- the world's weather ------------------------------------------------------------------------------------------------

func weather() -> void:
	var display: Node3D = Display.new()
	root.add_child(display)
	assert(display.text("Weather") == "" and display.text("WeatherCaption") == "", "No weather in the world: nothing said about it.")
	var fake := FakeWeather.new()
	root.add_child(fake)
	display.weather = fake
	for stage_name: String in ["clear", "drizzle", "rain", "clearing"]:
		fake.stage = stage_name
		assert(await Wait.until(self, func(): return display.text("Weather") == stage_name, 2.0), "The world's weather: %s." % stage_name)
		assert(display.text("WeatherCaption") == "the world's weather", "Labelled as the world's, not a forecast.")
	display.free()
	fake.free()

# ---- in the world -------------------------------------------------------------------------------------------------------

func in_the_world() -> void:
	assert(ResourceLoader.exists("res://scenes/nordic_environment.scn"), "Bake the Nordic world first: godot --headless --path . --script tools/bake_environment.gd")
	var scene: Node3D = load("res://scenes/nordic.tscn").instantiate()
	root.add_child(scene)
	await process_frame
	await physics_frame
	var display: Node3D = scene.sky_display
	var environment: Node3D = scene.get_node("Environment")
	assert(display != null and display.get_parent() == environment, "The world hangs the display under its Environment.")
	assert(display.owner == null, "Runtime only, never saved.")
	# Nothing on it is clickable.
	assert(display.find_children("*", "CollisionObject3D", true, false).is_empty(), "No collider or area.")
	assert(display.find_children("*", "Control", true, false).is_empty(), "No controls.")
	for node in [display] + display.find_children("*", "", true, false):
		assert(not node.is_processing_input() and not node.is_processing_unhandled_input(), "%s takes no input." % node.name)
	for entry: Dictionary in scene.interactables:
		var node = entry.get("node")
		assert(not (node is Node and (node == display or display.is_ancestor_of(node))), "Never among the world's interactables.")
	# Where it hangs: east over the open sea, high, facing the islands, far enough to read from anywhere.
	var at := display.global_position
	var lodge: Vector3 = Layout.anchors()["homes"]["lodge"]["frame"].origin
	var cliff: Vector3 = Layout.anchors()["homes"]["genesis_cliff_house"]["frame"].origin
	for island: Dictionary in Layout.ISLANDS:
		for hump: Array in island["humps"]:
			assert(at.x > float(hump[0]) + 300.0, "East of every island, over the sea.")
	var rise := rad_to_deg(atan2(at.y - lodge.y, Vector2(at.x - lodge.x, at.z - lodge.z).length()))
	print("rise from the lodge: %.1f degrees" % rise)
	assert(rise > 16.0 and rise < 21.5, "High in the sky from the lodge's deck (raised, DECISIONS 127), without looking straight up: %.1f degrees." % rise)
	# The cloud deck lies at its height (scripts/nordic/clouds.gd), so the cloud seen at it is at it.
	assert(is_equal_approx(Clouds.HEIGHT, at.y), "The sky's cloud deck at the display's height.")
	assert(display.global_transform.basis.z.normalized().dot((lodge - at).normalized()) > 0.95, "It faces the islands.")
	assert(at.distance_to(cliff) < 900.0, "Within reading distance of the farthest place.")
	# Exempt from the fog, drawn after the mist, never in shadow or the global illumination.
	var shader: Shader = load(Display.SHADER)
	assert("fog_disabled" in shader.code and "unshaded" in shader.code)
	assert("nordic_weather" in shader.code and "instance uniform float grey" in shader.code, "It sits in the weather; stale values grey.")
	for material: ShaderMaterial in [display.type_material, display.line_material, display.glow_material]:
		assert(material.render_priority > 0, "Drawn after the mist.")
	for mesh: GeometryInstance3D in display.find_children("*", "GeometryInstance3D", true, false):
		assert(mesh.cast_shadow == GeometryInstance3D.SHADOW_CASTING_SETTING_OFF)
	# Its brightness follows the world's light: dimmer at dusk so its glow doesn't blow out.
	scene.set_light("overcast")
	var bright: float = display.type_material.get_shader_parameter("energy")
	scene.set_light("dusk")
	var dim: float = display.type_material.get_shader_parameter("energy")
	assert(dim < bright and dim > 0.5, "Dimmer at dusk, still lit: %.2f against %.2f." % [dim, bright])
	assert(display.glow_material.get_shader_parameter("energy") == dim, "The halos follow the light too.")
	scene.set_light("overcast")
	# It follows the world's own connection.
	Preview.feed(scene.sidecar, {"type": "ready", "live": false, "model": "", "contractors": []})
	Preview.feed(scene.sidecar, Preview.test_mail({"important": 4, "later": 1, "promotions": 3}, false))
	assert(display.text("Mail") == "5 to read", "In the world, the display follows the world's mail desk.")
	# And the world's own weather.
	assert(display.weather == scene.weather and display.text("Weather") == str(scene.weather.stage), "The world's weather, from the world's weather.")
	scene.queue_free()
	await process_frame
