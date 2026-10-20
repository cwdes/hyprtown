extends SceneTree
## The Nordic world's third life batch (docs/research/case_studies_life.md, actions 11, 15, 17, 18, 19, 20, 21):
##   - honest traces (scripts/nordic/traces.gd): steam off Builder's mug only after a run that finished, thinning with
##     the time since and gone after STEAM_SECONDS; the post's desk lamp only after the inbox was read, full, then
##     dimming out; damp prints only where a record sent a body walking (never a stroll), on boards and stone, drying;
##     the sample look (clay mug, chalk light, chalk prints) for the offline test server's and the sample run's records;
##   - one sound palette (scripts/chimes.gd): the glass tone made in code; an approval newly waiting, a reply, a run of
##     this session's completed and fresh important mail ring once, from the body when it is near; what was already
##     waiting doesn't; a run that failed or was never seen running doesn't;
##   - the interface's continuity (scripts/ui/shell.gd): E at Builder opens its window growing out of Builder's point on
##     the screen, the world dims under it, and both come back on closing; the nameplates fade with the proximity zones
##     (tests/nameplate_test.gd checks the plate itself);
##   - the sky display's light in the cloud: a catch card behind it, stronger at dusk, the display's own brightness as
##     the light table sets it;
##   - trunk lag: the flora's slow sway takes the gust late (the shader include's heavy gust), the flutter at once;
##   - spray: a burst off a skerry's rock as a swell crest comes in, a drift off the falls' pool as a gust peaks, and the
##     falls' mist leaning downwind in a gust; nothing in it reads a record.
## CPU/state checks only, offline, no audio hardware: they say nothing about how it looks or sounds (tools/
## review_motion.sh films it).
##   godot --headless --path . --script tests/nordic_life_3_test.gd
const Wait = preload("res://tests/wait.gd")
const Layout = preload("res://scripts/nordic/layout.gd")
const Wind = preload("res://scripts/nordic/wind.gd")
const Traces = preload("res://scripts/nordic/traces.gd")
const Chimes = preload("res://scripts/chimes.gd")
const Spray = preload("res://scripts/nordic/spray.gd")
const Shell = preload("res://scripts/ui/shell.gd")
const SkyDisplay = preload("res://scripts/nordic/sky_display.gd")
const NordicLight = preload("res://scripts/nordic/light.gd")
const Ambience = preload("res://scripts/nordic/ambience.gd")

var finished := false
var scene: Node3D
var now := 0.0

func _initialize() -> void:
	OS.set_environment("AGORA_PORT", "1")
	run.call_deferred()
	watchdog.call_deferred()

func watchdog() -> void:
	await create_timer(150.0).timeout
	if not finished:
		push_error("Nordic life 3 test timed out.")
		quit(1)

func run() -> void:
	assert(ResourceLoader.exists("res://scenes/nordic_environment.scn"), "Bake the Nordic world first: godot --headless --path . --script tools/bake_environment.gd")
	scene = load("res://scenes/nordic.tscn").instantiate()
	root.add_child(scene)
	await process_frame
	await physics_frame
	now = Time.get_unix_time_from_system()
	scene.traces.now = func() -> float: return now
	steam()
	lamp()
	await prints()
	chimes()
	await window()
	sky()
	trunks()
	spray()
	scene.queue_free()
	await create_timer(0.3).timeout
	finished = true
	Wait.done(self, "PASS: steam only after a finished run, thinning and gone; the desk lamp only after a read, dimming out; prints only from a record's walk, on boards and stone, drying, chalk for a sample; the glass tone rings for news only, from the body when near; a window grows out of Builder and the world dims under it; light in the cloud round the sky display; the trunks take the gust late; spray at the rocks on a crest and at the falls in a gust")

static func iso(seconds: float) -> String:
	return Time.get_datetime_string_from_unix_time(int(seconds)) + "+00:00"

func steam() -> void:
	var traces = scene.traces
	var sidecar = scene.sidecar
	traces.refresh()
	assert(traces.steam == 0.0 and not traces._steam.visible, "No steam without a run.")
	sidecar.live = true
	sidecar.runs = {"r1": {"id": "r1", "contractor_id": "builder", "status": "running", "source": "task",
		"started_at": iso(now - 900), "finished_at": null}}
	traces.refresh()
	assert(traces.steam == 0.0, "No steam while the run is still running (nobody has put the mug down yet).")
	sidecar.runs["r1"]["status"] = "completed"
	sidecar.runs["r1"]["finished_at"] = iso(now - 120)
	traces.refresh()
	assert(traces.steam > 0.8 and traces._steam.visible and traces.steam_run == "r1", "Steam just after the run finished (%.2f)." % traces.steam)
	assert(not traces.steam_sample and not traces._sample_tag.visible, "A real run's mug is the hall's own.")
	var fresh: float = traces.steam
	sidecar.runs["r1"]["finished_at"] = iso(now - 15 * 60)
	traces.refresh()
	assert(traces.steam > 0.05 and traces.steam < fresh * 0.6, "Thinner fifteen minutes on (%.2f)." % traces.steam)
	sidecar.runs["r1"]["finished_at"] = iso(now - Traces.STEAM_SECONDS - 30)
	traces.refresh()
	assert(traces.steam == 0.0 and not traces._steam.visible, "Gone once the steam's time is over.")
	# Another contractor's run warms nothing in Builder's hall.
	sidecar.runs = {"r2": {"id": "r2", "contractor_id": "correspondent", "status": "completed", "source": "task",
		"started_at": iso(now - 300), "finished_at": iso(now - 60)}}
	traces.refresh()
	assert(traces.steam == 0.0, "Only the hall's contractor's runs.")
	# The labelled sample run: the sample look.
	sidecar.runs = {"r3": {"id": "r3", "contractor_id": "builder", "status": "completed", "source": "sample",
		"started_at": iso(now - 300), "finished_at": iso(now - 60)}}
	traces.refresh()
	assert(traces.steam > 0.8 and traces.steam_sample and traces._sample_tag.visible, "A sample run's steam comes with a clay mug chalked SAMPLE.")
	sidecar.runs = {}
	sidecar.live = false
	traces.refresh()

func lamp() -> void:
	var traces = scene.traces
	var sidecar = scene.sidecar
	sidecar.live = true
	sidecar.mail = {}
	traces.refresh()
	assert(traces.lamp == 0.0 and not traces._lamp_light.visible, "The desk lamp is dark until the inbox has been read.")
	sidecar.mail = {"status": {"state": "ready", "checked_at": iso(now - 60), "sample": false}, "counts": {"important": 1}}
	traces.refresh()
	assert(is_equal_approx(traces.lamp, 1.0) and traces._lamp_light.visible and not traces.lamp_sample, "The lamp on just after a read.")
	assert(traces._lamp_light.light_color == preload("res://scripts/nordic/interiors/interior_kit.gd").WARM, "A real read's lamp is warm.")
	sidecar.mail["status"]["checked_at"] = iso(now - 12 * 60)
	traces.refresh()
	assert(traces.lamp > 0.05 and traces.lamp < 0.9, "Dimming twelve minutes on (%.2f)." % traces.lamp)
	sidecar.mail["status"]["checked_at"] = iso(now - Traces.LAMP_SECONDS - 10)
	traces.refresh()
	assert(traces.lamp == 0.0 and not traces._lamp_light.visible, "Out once its time is over.")
	sidecar.mail = {"status": {"state": "off", "checked_at": iso(now - 60)}}
	traces.refresh()
	assert(traces.lamp == 0.0, "No lamp for a desk the charter has turned off.")
	sidecar.mail = {"status": {"state": "ready", "checked_at": iso(now - 60), "sample": true}}
	traces.refresh()
	assert(traces.lamp > 0.9 and traces.lamp_sample and traces._lamp_light.light_color == preload("res://scripts/provenance.gd").CHALK_LIGHT, "The sample mailbox's read lights the lamp chalk-white.")
	sidecar.mail = {}
	sidecar.live = false
	traces.refresh()
	# The lamp is the trace's own light: the world's light table never reaches it.
	assert(not traces._lamp_light.has_meta("room"), "The desk lamp is not one of the room's lights.")

func prints() -> void:
	var traces = scene.traces
	# A stroll leaves nothing: only walks a record started count.
	var genesis = scene.residents.residents["genesis"]
	var was: String = genesis.state
	genesis.state = "pause"
	assert(not traces.record_walks().has(genesis.body), "A resident going about its home leaves no prints.")
	genesis.state = "visit"
	assert(traces.record_walks().has(genesis.body), "A resident walking over to Genesis with a question is a record's walk.")
	genesis.state = was
	assert(not traces.record_walks().has(scene.player), "Your own walk is never a trace.")
	# A body walking the post's boardwalk (boards) on an errand: a print a stride apart.
	var walker := Node3D.new()
	walker.name = "Errand"
	scene.add_child(walker)
	var points: Array = Layout.BOARDWALKS.values()[0]
	var a: Vector3 = points[0]
	var b: Vector3 = points[1]
	var floor := ray_down(a.lerp(b, 0.3))
	assert(not floor.is_empty(), "The boardwalk is under the walk.")
	var start: Vector3 = floor["position"]
	var heading := Vector3(b.x - a.x, 0.0, b.z - a.z).normalized()
	traces.prints.clear()
	traces._walkers.clear()
	for step in 40:
		walker.global_position = start + heading * 0.1 * step
		traces.walk({walker: false})
	assert(traces.prints.size() >= 4 and traces.prints.size() <= 7, "About a print a stride (%d over 4 m)." % traces.prints.size())
	for entry: Dictionary in traces.prints:
		assert(entry["kind"] in Traces.PRINTS_ON and not entry["sample"], "A damp print on %s." % entry["kind"])
	var lefts: int = traces.prints.filter(func(entry): return entry["left"]).size()
	assert(lefts > 0 and lefts < traces.prints.size(), "Both feet.")
	assert(traces._prints.multimesh.visible_instance_count == traces.prints.size() and traces._chalk.multimesh.visible_instance_count == 0, "Each print drawn, damp.")
	# Standing still adds none.
	var count: int = traces.prints.size()
	for step in 10:
		traces.walk({walker: false})
	assert(traces.prints.size() == count, "None standing.")
	# They dry: half way in still air, wetter than a gust leaves them; gone by PRINT_DRY.
	traces.dry(Traces.PRINT_DRY * 0.4)
	assert(traces.prints.size() == count and float(traces.prints[0]["wet"]) < 0.65, "Drying (%.2f)." % float(traces.prints[0]["wet"]))
	traces.dry(Traces.PRINT_DRY)
	assert(traces.prints.is_empty() and traces._prints.multimesh.visible_instance_count == 0, "Dry and gone.")
	# A sample's walk: chalk.
	traces._walkers.clear()
	for step in 30:
		walker.global_position = start + heading * 0.1 * step
		traces.walk({walker: true})
	assert(not traces.prints.is_empty() and traces.prints.all(func(entry): return entry["sample"]), "A sample's prints are chalk.")
	assert(traces._chalk.multimesh.visible_instance_count == traces.prints.size() and traces._prints.multimesh.visible_instance_count == 0, "Drawn in chalk, none damp.")
	traces.prints.clear()
	traces.dry(0.0)
	walker.queue_free()
	await physics_frame

func ray_down(at: Vector3) -> Dictionary:
	var query := PhysicsRayQueryParameters3D.create(at + Vector3(0, 3.0, 0), at - Vector3(0, 30.0, 0))
	query.exclude = [scene.player.get_rid()]
	return scene.get_world_3d().direct_space_state.intersect_ray(query)

func chimes() -> void:
	var chimes = scene.chimes
	var sidecar = scene.sidecar
	# The glass tone: made in code, a soft attack, about -1 dBFS at its peak, a muted shorter one for a sample.
	var glass: AudioStreamWAV = Chimes.tone(Chimes.E5)
	var clay: AudioStreamWAV = Chimes.tone(Chimes.E5, true)
	assert(glass.format == AudioStreamWAV.FORMAT_16_BITS and glass.data.size() == int(Chimes.LENGTH * Chimes.RATE) * 2, "A 16-bit glass tone of its length.")
	assert(clay.data.size() < glass.data.size(), "The sample's tone is shorter.")
	var top := 0
	for i in range(0, glass.data.size(), 2):
		top = maxi(top, absi(glass.data.decode_s16(i)))
	assert(top > 25000 and top < 32767, "Its peak just under full scale before the level (%d)." % top)
	assert(absi(glass.data.decode_s16(0)) < 200, "It starts softly, not with a click.")
	assert(Chimes.LEVEL <= -20.0, "Quiet.")
	sidecar.state = "ready"
	chimes.played.clear()
	# Already waiting when the world connected: no chime.
	chimes._on_approvals({"items": [{"id": "a1", "status": "pending", "requested_by": "builder"}]})
	assert(chimes.played.is_empty(), "What was already waiting doesn't ring.")
	chimes._on_approvals({"items": [{"id": "a1", "status": "pending", "requested_by": "builder"},
		{"id": "a2", "status": "pending", "requested_by": "builder"}]})
	assert(chimes.played.size() == 1 and chimes.played[-1]["motif"] == "approval" and chimes.played[-1]["from"] == "builder", "A new request rings once, from Builder.")
	# The same request asked again on newer commits (it replaces a2: sidecar publish.py) doesn't ring again (259).
	chimes._on_approvals({"items": [{"id": "a1", "status": "pending", "requested_by": "builder"},
		{"id": "a3", "status": "pending", "requested_by": "builder", "payload": {"replaces": "a2"}}]})
	assert(chimes.played.size() == 1, "A request that replaces one already seen doesn't ring.")
	# Runs: one seen running that completes rings; one that fails, or one never seen running, doesn't.
	chimes._on_run({"id": "r1", "contractor_id": "builder", "status": "running"})
	chimes._on_run({"id": "r1", "contractor_id": "builder", "status": "completed"})
	assert(chimes.played[-1]["motif"] == "done", "A run finished: the resolving motif.")
	var rung: int = chimes.played.size()
	chimes._on_run({"id": "r2", "contractor_id": "builder", "status": "running"})
	chimes._on_run({"id": "r2", "contractor_id": "builder", "status": "failed"})
	chimes._on_run({"id": "r3", "contractor_id": "builder", "status": "completed"})
	assert(chimes.played.size() == rung, "Nothing for a failed run or one finished before this session.")
	# A reply, from the agent's body: positional when you are near it, flat from the panel when far.
	scene.player.global_position = scene.bodies["correspondent"].global_position + Vector3(2.0, 0.0, 0.0)
	chimes._clock += 5.0
	chimes._on_message({"type": "done", "contractor_id": "correspondent", "request_id": "q1"})
	assert(chimes.played[-1]["motif"] == "reply" and chimes.played[-1]["positional"], "A reply rings from the Mailman's body when you are by it.")
	scene.player.global_position = scene.bodies["correspondent"].global_position + Vector3(200.0, 0.0, 0.0)
	chimes._clock += 5.0
	chimes._on_message({"type": "done", "contractor_id": "correspondent", "request_id": "q2"})
	assert(chimes.played[-1]["motif"] == "reply" and not chimes.played[-1]["positional"], "Far off, it rings from the panel.")
	rung = chimes.played.size()
	chimes._on_message({"type": "done", "contractor_id": "correspondent", "request_id": "q3", "stop_reason": "error"})
	chimes._on_message({"type": "delta", "contractor_id": "correspondent", "request_id": "q3"})
	assert(chimes.played.size() == rung, "No chime for a failed reply or a piece of one.")
	# Mail: the first report sets what is known; fresh important mail after it rings from the post.
	chimes._on_mail({"important": [{"uid": 1, "fresh": true}], "status": {}})
	assert(chimes.played.size() == rung, "Mail already there when the world connected doesn't ring.")
	chimes._on_mail({"important": [{"uid": 1, "fresh": true}, {"uid": 2, "fresh": true}], "status": {}})
	assert(chimes.played[-1]["motif"] == "mail" and chimes.played[-1]["from"] == "post", "New important mail rings at the post.")
	# The offline test server's records ring the muted tone.
	sidecar.live = false
	chimes._clock += 5.0
	chimes._on_message({"type": "done", "contractor_id": "builder", "request_id": "q4"})
	assert(chimes.played[-1]["sample"], "A sample's chime is the muted one.")
	sidecar.state = "offline"
	# Nothing in the palette sounds on a timer or for nature: every ring comes from a record's handler.
	var source := FileAccess.get_file_as_string("res://scripts/chimes.gd")
	assert(source.count("ring(\"") == 5, "Five records ring (a request, a question, a run done, a reply, mail), each once in the code.")

func window() -> void:
	var player = scene.player
	player.set_physics_process(true)
	var stop: int = scene.stop_of("builder")
	scene.travel(stop)
	await Wait.until(self, func(): return not scene.nearest_interaction().is_empty(), 5.0)
	var shell = scene.ui.shell
	var builder: Node3D = scene.bodies["builder"]
	await process_frame
	var point: Vector2 = shell.point_of(builder)
	assert(point.is_finite(), "Builder is on the screen after travelling to it.")
	# Opened (E at it, or its name said): its window grows out of its point on the screen.
	scene.ui.show_contractor("builder")
	assert(player.panel_open, "Builder's window opened.")
	assert(shell.from_world() and shell.origin_point.distance_to(point) < 40.0, "It grows out of Builder's point on the screen (%s, Builder at %s)." % [shell.origin_point, point])
	await Wait.until(self, func(): return shell.modal.scale.x < 0.9, 2.0)
	assert(shell.modal.scale.x < 0.9, "It starts small, at Builder.")
	await Wait.until(self, func(): return is_equal_approx(shell.modal.scale.x, 1.0) and shell.dim.color.a > Shell.DIM * 0.95, 3.0)
	assert(is_equal_approx(shell.modal.scale.x, 1.0), "It grows into the dock.")
	assert(shell.dim.visible and absf(shell.dim.color.a - Shell.DIM) < 0.01, "The world dims under the window (%.2f)." % shell.dim.color.a)
	assert(shell.dim.get_index() == 0, "The dim lies under everything the interface draws.")
	scene.ui.close_panel()
	await Wait.until(self, func(): return not shell.modal.visible and not shell.dim.visible, 3.0)
	assert(not shell.modal.visible and not shell.dim.visible and shell.origin == null, "Closed: back into Builder, the world as it was.")
	# E names what it acts on, for the window to grow out of.
	player.global_position = builder.global_position + Vector3(builder.global_basis.z.x, 0.0, builder.global_basis.z.z).normalized() * 2.0 + Vector3(0, 0.1, 0)
	var nearest: Dictionary = scene.nearest_interaction()
	assert(nearest.get("node") == builder, "E by Builder acts on Builder's body (%s)." % nearest.get("prompt", ""))
	# From the interface (no thing in the world): as before, from the dock's edge.
	scene.ui.show_approvals()
	assert(not shell.from_world(), "A window opened from the interface opens from its edge.")
	scene.ui.close_panel(false)
	assert(not shell.dim.visible, "No dim once closed at once.")

func sky() -> void:
	var display = scene.sky_display
	assert(display.catch_card != null and display.catch_card.material_override.get_shader_parameter("mode") == 3, "A catch card behind the display.")
	for light in ["overcast", "dusk"]:
		display.set_light(light)
		var values: Dictionary = NordicLight.light_values(light)["shaders"][SkyDisplay.SHADER]
		assert(is_equal_approx(float(display.type_material.get_shader_parameter("energy")), float(values["energy"])), "The display's own brightness is the light table's (%s)." % light)
		assert(is_equal_approx(float(display.catch_material.get_shader_parameter("catch_strength")), SkyDisplay.CATCH[light]), "The cloud's catch in %s." % light)
	assert(SkyDisplay.CATCH["dusk"] > SkyDisplay.CATCH["overcast"], "A little more at dusk, like a lighthouse beam.")
	display.set_light(scene.light)

func trunks() -> void:
	var wind := FileAccess.get_file_as_string("res://shaders/nordic_wind.gdshaderinc")
	var flora := FileAccess.get_file_as_string("res://shaders/nordic_flora.gdshaderinc")
	assert(wind.contains("float nordic_gust_heavy(") and wind.contains("const float NORDIC_TRUNK_LAG = 1.1;"), "The heavy gust in the wind's include.")
	assert(flora.contains("nordic_gust_heavy(origin.xz, time)") and flora.contains("nordic_gust_late(origin.xz, time, NORDIC_LIMB_LAG)"), "The trunk's sway takes it late, a limb a little late.")
	assert(flora.contains("* strength;\n") or flora.contains("* strength;"), "The flutter takes the gust at once.")
	# The gust as a trunk takes it (the include's sum on the CPU twin) rises through a half about a second after the gust
	# itself does, each time a gust comes.
	var p := Vector2(-20.0, 10.0)
	var lags: Array[float] = []
	var rose_at := -1.0
	var was_g := 1.0
	var was_heavy := 1.0
	for i in 2400:
		var t := 100.0 + i * 0.05
		var g := Wind.gust(p, t)
		var heavy := (Wind.gust(p, t - 0.55) + 2.0 * Wind.gust(p, t - 1.1) + Wind.gust(p, t - 1.65)) * 0.25
		if was_g < 0.5 and g >= 0.5:
			rose_at = t
		if was_heavy < 0.5 and heavy >= 0.5 and rose_at > 0.0:
			lags.append(t - rose_at)
			rose_at = -1.0
		was_g = g
		was_heavy = heavy
	assert(not lags.is_empty(), "Gusts came.")
	for lag in lags:
		assert(lag > 0.7 and lag < 1.6, "The trunk's gust rises about a second late (%s s)." % [lags])

func spray() -> void:
	var spray = null
	for child in scene.get_node("Environment").get_children():
		if child is Spray:
			spray = child
	assert(spray != null, "The spray is in the world.")
	assert(spray.rocks.size() >= 6, "Spray points on the outer skerries' seaward rocks (%d)." % spray.rocks.size())
	for rock: Dictionary in spray.rocks:
		var at: Vector3 = rock["at"]
		assert(Ambience.is_land(at.x, at.z) and not Ambience.is_land(at.x + Wind.SWELL_FROM.x * 2.0, at.z + Wind.SWELL_FROM.y * 2.0), "Each at a rock's seaward edge (%s)." % at)
	var source := FileAccess.get_file_as_string("res://scripts/nordic/spray.gd")
	for word in ["sidecar", "run_", "approval", "helpers", "lead_state"]:
		assert(not source.contains(word), "The spray reads no record (%s)." % word)
	# Stand by the first rock and let the swell come in: bursts as crests arrive.
	var rock: Vector3 = spray.rocks[0]["at"]
	scene.player.set_physics_process(false)
	var eye := scene.get_viewport().get_camera_3d()
	eye.global_position = rock + Vector3(-6.0, 1.0, 0.0)
	var before: int = spray.bursts
	for i in 400:
		Wind.set_time(200.0 + i * 0.05)
		spray._process(0.05)
	assert(spray.bursts > before, "Spray thrown up as a swell crest comes in.")
	assert(spray.rocks[0]["particles"].emitting or spray.bursts > before, "The burst's particles emit.")
	# Far from every rock: none.
	eye.global_position = Vector3(-60.0, 40.0, -200.0)
	before = spray.bursts
	for i in 200:
		Wind.set_time(300.0 + i * 0.05)
		spray._process(0.05)
	assert(spray.bursts == before, "No bursts far from you.")
	# At the falls: a drift when a gust peaks over the pool, and the mist leaning downwind in a gust.
	assert(spray.drift != null and spray._leaning.size() >= 2, "The falls' drift and its mist to lean.")
	eye.global_position = spray.pool + Vector3(8.0, 2.0, 0.0)
	var drifts: int = spray.drifts
	var leaned := false
	for i in 1200:
		Wind.set_time(400.0 + i * 0.05)
		spray._process(0.05)
		var entry: Array = spray._leaning[0]
		var gravity: Vector3 = Spray.gravity_of(entry[0])
		if Vector2(gravity.x - entry[1].x, gravity.z - entry[1].z).dot(Wind.WIND) > Spray.LEAN * 0.7:
			leaned = true
	assert(spray.drifts > drifts, "A drift torn off the pool as a gust peaks over it.")
	assert(leaned, "The falls' mist leans downwind in a gust.")
