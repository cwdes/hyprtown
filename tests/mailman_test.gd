extends SceneTree
const Levels = preload("res://scripts/charter_levels.gd")  # the file's levels as the modes the server sends
## The Mailman's everyday job (usability fix 17, DECISIONS 129), in the Nordic world, fed with the Agora server's own
## message shapes (headless, offline):
##   - he lives in the post: his Stand and every beat inside it, and he idles there (never on the deck);
##   - nothing moves for mail without a record: no motion for a snapshot without a sort, for a sort from before the world
##     opened or long ago, or twice for the same sort;
##   - a fresh sort is played one motion per letter, into its own bay, the room's counts held back until each lands and
##     equal to the record's once he is done;
##   - offline the work stops and nothing stays held back; a sample mailbox's letters are chalk;
##   - Public records (DECISIONS 145): each case with its status and next step, a delivery's saved files, Track for an
##     agency not tracked, and the "handed to the Lab" line once, at a pause.
##   godot --headless --path . --script tests/mailman_test.gd
const Post = preload("res://scripts/nordic/interiors/correspondent_post.gd")
const PostRoutine = preload("res://scripts/nordic/interiors/post_routine.gd")
const Wait = preload("res://tests/wait.gd")

var finished := false
var scene: Node3D
var ui: CanvasLayer
var room: Node3D
var routine: Node
var policy: Dictionary

func _initialize() -> void:
	OS.set_environment("AGORA_PORT", "1")
	run.call_deferred()
	watchdog.call_deferred()

func watchdog() -> void:
	await create_timer(200.0).timeout
	if not finished:
		push_error("Mailman test timed out after an assertion.")
		quit(1)

func feed(message: Dictionary) -> void:
	scene.sidecar.handle(JSON.stringify(message))

func frames(count: int = 3) -> void:
	for i in count:
		await process_frame

func run() -> void:
	root.content_scale_size = Vector2i.ZERO
	root.size = Vector2i(1440, 900)
	assert(ResourceLoader.exists("res://scenes/nordic_environment.scn"), "Bake the Nordic world first.")
	scene = load("res://scenes/nordic.tscn").instantiate()
	root.add_child(scene)
	await frames()
	scene.residents.still = true
	scene.sidecar.set_process(false)
	ui = scene.ui
	room = scene.interiors.rooms["correspondent_post"]
	routine = scene.interiors.post_routine
	assert(routine != null and scene.residents.routines.get("correspondent") == routine, "The post has the Mailman's routine.")
	await lives_inside()
	connect_charter()
	await frames()
	await nothing_without_a_record()
	await a_sort_played()
	await old_and_repeated()
	await public_records()
	await talking_holds()
	await offline_stops()
	await sample_is_chalk()
	await routes_round_the_table()
	finished = true
	Wait.done(self, "PASS mailman_test")

## The charter as the server sends it.
func connect_charter() -> void:
	policy = JSON.parse_string(FileAccess.get_file_as_string("res://data/charter.json"))
	var records: Array = []
	for record in scene.seed["contractors"]:
		if not policy["grants"].has(record["id"]):
			continue  # not in the charter: the server leaves it out too
		var grants: Dictionary = Levels.modes(policy["grants"][record["id"]], policy["capabilities"])
		records.append({"id": record["id"], "name": record["name"], "role": record["role"], "description": record["description"],
			"accent": record["accent"], "home_place_id": record["home_place_id"], "origin": "seed", "style": record["style"],
			"slot": -1, "created_by": null, "approved_at": null, "grants": grants})
	feed({"type": "ready", "live": true, "model": "test", "contractors": records.map(func(r): return r["id"])})
	feed({"type": "charter", "capabilities": policy["capabilities"], "delegation": policy["delegation"], "contractors": records})
	feed({"type": "approvals", "pending": 0, "items": []})

static func now_iso(offset_seconds: float = 0.0) -> String:
	return Time.get_datetime_string_from_unix_time(int(Time.get_unix_time_from_system() + offset_seconds)) + "+00:00"

## A mail desk report: the inbox counts and the sort record (or none).
func mail(counts: Dictionary, sorted: Dictionary = {}, sample := false, state := "ready") -> Dictionary:
	return {"type": "mail", "status": {"state": state, "checked_at": now_iso(-5), "sample": sample, "address": "you@example.com",
		"every_minutes": 15}, "window_days": 7, "counts": counts, "important": [], "lists": [], "promotions_in_inbox": 0,
		"tidy": {"pending": "", "last": {}}, "spend_today": {"usd": 0.0, "calls": 0, "model": ""}, "sorted": sorted}

func inside(point: Vector3) -> bool:
	var local: Vector3 = room.global_transform.affine_inverse() * point
	return local.x > -3.4 and local.x < 3.1 and local.z > -3.8 and local.z < 3.6

func mailman() -> Node3D:
	return scene.bodies["correspondent"]

# ---- he lives in the post -------------------------------------------------------------------------------------------

func lives_inside() -> void:
	var place: Node3D = mailman().get_parent()
	assert(inside((place.get_node("Stand") as Node3D).global_position), "His Stand is inside the post.")
	for spot: Node3D in place.get_node("Beats").get_children():
		assert(inside(spot.global_position), "Every beat is inside the post: %s." % spot.name)
	assert(inside(mailman().global_position), "He starts inside.")
	# Idle, he goes about the room by the ways round the furniture, and stays in it.
	routine.force = true
	routine.speed = 4.0
	scene.residents.pauses = Vector2(0.3, 0.6)
	var r = scene.residents.residents["correspondent"]
	var visited := {}
	# On the game's own clock (a busy machine runs fewer, longer frames: the walks take as many game seconds).
	var played := 0.0
	while visited.size() < 3 and played < 120.0:
		await process_frame
		played += scene.get_process_delta_time()
		assert(inside(mailman().global_position), "He never leaves the post while idle.")
		if r.state == "pause":
			visited[snappedf(mailman().global_position.x, 0.5) * 100.0 + snappedf(mailman().global_position.z, 0.5)] = true
	assert(visited.size() >= 3, "He idles at several spots: %d." % visited.size())
	assert(routine.played["file"] == 0 and routine.played["pick"] == 0, "Idle is never work.")

# ---- nothing without a record ----------------------------------------------------------------------------------------

func nothing_without_a_record() -> void:
	feed(mail({"important": 3, "later": 4, "promotions": 6, "unsorted": 0}))
	await create_timer(1.5).timeout
	assert(routine.queue.is_empty() and routine.played["pick"] == 0, "No sort record, no motion.")
	assert(room.lit_cells("important") == 3 and room.waiting == 0, "The room shows the record as it is.")

func a_sort_played() -> void:
	var items := [{"uid": 11, "category": "important"}, {"uid": 12, "category": "promotions"},
		{"uid": 13, "category": "later"}, {"uid": 14, "category": "important"}]
	feed(mail({"important": 5, "later": 5, "promotions": 7, "unsorted": 0},
		{"id": "sort_a", "at": now_iso(-2), "sample": false, "items": items}))
	await frames(2)
	assert(routine.queue.size() == 4, "Every sorted letter is queued: %d." % routine.queue.size())
	assert(room.waiting == 4, "They wait in the pile.")
	assert(room.lit_cells("important") == 3 and room.lit_cells("later") == 4 and room.lit_cells("promotions") == 6,
		"The counts are held back until each letter lands.")
	assert(await Wait.until(self, func(): return routine.played["file"] == 4 and not routine.working, 60.0), "He files all four.")
	assert(routine.played["pick"] == 4 and routine.played["read"] == 4, "One take and one read per letter.")
	assert(routine.filed == ["important", "promotions", "later", "important"], "Each into its own bay, in order: %s." % [routine.filed])
	assert(room.lit_cells("important") == 5 and room.lit_cells("later") == 5 and room.lit_cells("promotions") == 7,
		"Once he is done the room's counts are the record's.")
	assert(room.waiting == 0 and room.held["important"] == 0, "Nothing left in the pile or held back.")
	assert(inside(mailman().global_position), "He worked inside.")

func old_and_repeated() -> void:
	var before: int = routine.played["pick"]
	# The same sort again (the next snapshot carries it), and a sort from an hour ago: neither is played.
	feed(mail({"important": 5, "later": 5, "promotions": 7, "unsorted": 0},
		{"id": "sort_a", "at": now_iso(-2), "sample": false, "items": [{"uid": 11, "category": "important"}]}))
	feed(mail({"important": 6, "later": 5, "promotions": 7, "unsorted": 0},
		{"id": "sort_old", "at": now_iso(-3600), "sample": false, "items": [{"uid": 15, "category": "important"}]}))
	await create_timer(1.0).timeout
	assert(routine.queue.is_empty() and routine.played["pick"] == before, "Seen or old sorts are never played.")
	assert(room.lit_cells("important") == 6, "The room shows the record.")

## Public records: the card shows each case from its record, Track sends exactly that case, and the "handed to the Lab"
## line waits for a pause and is shown once.
func public_records() -> void:
	var line := "Vermont Department of Natural Resources sent records (3 files) — handed to the Lab"
	var report := mail({"important": 6, "later": 6, "promotions": 7, "unsorted": 0})
	report["foia"] = {"state": "on", "detail": "", "save": {"state": "on", "detail": ""}, "failure": "",
		"checked_at": now_iso(-5), "told": [{"id": "told_test1", "at": now_iso(-5), "line": line, "link": {}}],
		"cases": [
			{"id": "vt-dept-of-natural-resources", "agency": "Vermont Department of Natural Resources", "reference": "",
				"status": "delivered", "status_words": "Records delivered", "next_step": "Records saved and handed to the Project Lab.",
				"opened_at": now_iso(-90), "updated_at": now_iso(-60), "tracked": true, "tracked_by": "note",
				"events": [{"uid": 5010, "kind": "delivery", "at": now_iso(-60), "subject": "Your public records request",
					"address": "foia@dnr.state.example"}],
				"deliveries": [{"uid": 5010, "at": now_iso(-60), "state": "saved", "detail": "3 files",
					"files": [{"name": "records.csv", "path": "vt-dept-of-natural-resources/records.csv", "size": 2048,
						"sha256": "ab".repeat(32), "type": "text/csv", "source": "attachment", "host": ""}],
					"refused": [], "handoff_id": "handoff_test"}]},
			{"id": "records-office", "agency": "Records Office", "reference": "", "status": "delivered",
				"status_words": "Records delivered", "next_step": "Records arrived from an agency you don't track: track it to let the Mailman save them.",
				"opened_at": now_iso(-30), "updated_at": now_iso(-30), "tracked": false, "tracked_by": "", "events": [],
				"deliveries": [{"uid": 5030, "at": now_iso(-30), "state": "not_tracked", "detail": "", "files": [],
					"refused": [], "handoff_id": ""}]}]}
	ui.show_contractor("genesis")
	await frames(3)
	feed(report)
	await frames(2)
	assert(scene.foia.said == [line], "The line is raised once: %s." % [scene.foia.said])
	assert(scene.breakpoints.held.any(func(entry): return entry["text"] == line), "Held while a page is open.")
	ui.close_panel(false)
	assert(await Wait.until(self, func(): return scene.breakpoints.held.is_empty(), 5.0), "Let out at the pause.")
	feed(report)
	await frames(2)
	assert(scene.foia.said.size() == 1, "Not again with each report.")
	ui.show_contractor("correspondent", "mail")
	await frames(4)
	var card: Node = ui.content.find_child("PublicRecords", true, false)
	assert(card != null, "The Mail tab has Public records.")
	var words: String = " ".join(card.find_children("*", "Label", true, false).map(func(l): return l.text))
	for expected in ["Vermont Department of Natural Resources", "Records delivered", "records.csv", "2.0 KB",
			"Saved for the Lab", "Records Office", "track it", "never opens"]:
		assert(words.contains(expected), "%s: %s" % [expected, words])
	assert(card.find_child("Track_vt-dept-of-natural-resources", true, false) == null, "A tracked case has no Track.")
	var track := card.find_child("Track_records-office", true, false) as Button
	assert(track != null, "An untracked case has Track.")
	scene.sidecar.outbox = []
	track.pressed.emit()
	assert(scene.sidecar.outbox == [{"type": "foia_track", "case_id": "records-office"}], str(scene.sidecar.outbox))
	scene.sidecar.outbox = null
	ui.close_panel(false)
	await frames(2)

## While you talk with him, the work waits; it goes on once you are done.
func talking_holds() -> void:
	var items := [{"uid": 51, "category": "later"}, {"uid": 52, "category": "later"}]
	var before: int = routine.played["file"]
	feed(mail({"important": 6, "later": 8, "promotions": 7, "unsorted": 0},
		{"id": "sort_talk", "at": now_iso(-1), "sample": false, "items": items}))
	assert(await Wait.until(self, func(): return routine.working, 10.0))
	ui.show_contractor("correspondent")
	await frames(3)
	var filed_then: int = routine.played["file"]
	await create_timer(2.0).timeout
	assert(routine.played["file"] == filed_then, "Nothing is filed while you talk with him.")
	assert(not scene.residents.residents["correspondent"].walker.is_moving(), "He stands, facing you.")
	ui.close_panel(false)
	assert(await Wait.until(self, func(): return routine.played["file"] == before + 2 and not routine.working, 30.0), "Then he files both.")

# ---- offline, sample -------------------------------------------------------------------------------------------------

func offline_stops() -> void:
	var items := []
	for uid in range(31, 37):
		items.append({"uid": uid, "category": "promotions"})
	feed(mail({"important": 6, "later": 6, "promotions": 13, "unsorted": 0},
		{"id": "sort_c", "at": now_iso(-1), "sample": false, "items": items}))
	assert(await Wait.until(self, func(): return routine.played["file"] >= 6, 30.0), "He starts filing.")
	scene.sidecar.set_state("offline", "test")
	await frames(3)
	assert(routine.queue.is_empty() and not routine.working, "Offline the work stops where it is.")
	assert(room.waiting == 0 and room.held["promotions"] == 0, "Nothing stays held back.")
	assert(routine.holding == "" , "Nothing left in his hand.")

func sample_is_chalk() -> void:
	connect_charter()
	var items := [{"uid": 41, "category": "important"}]
	feed(mail({"important": 7, "later": 6, "promotions": 13, "unsorted": 0},
		{"id": "sort_d", "at": now_iso(-1), "sample": true, "items": items}, true))
	assert(await Wait.until(self, func(): return routine.holding == "letter", 20.0), "He takes the sample letter.")
	var letter: MeshInstance3D = routine.in_hand
	var material := letter.mesh.surface_get_material(0)
	assert(material.resource_name.begins_with("sample_"), "A sample letter is chalk: %s." % material.resource_name)
	assert(await Wait.until(self, func(): return not routine.working, 20.0))

func routes_round_the_table() -> void:
	# Every way between two spots stays off the table (inflated by a body's width).
	var table := Rect2(Post.TABLE.position - Vector2(0.3, 0.3), Post.TABLE.size + Vector2(0.6, 0.6))
	var spots := ["desk", "pile", "mug", "stamp", "window", "door"]
	for a in spots:
		for b in spots:
			var from: Vector2 = PostRoutine.SPOTS[a][0]
			var legs: Array = routine.route(from, PostRoutine.SPOTS[b][0], PostRoutine.SPOTS[b][2])
			var at := from
			for point: Vector2 in legs:
				for k in 21:
					var p := at.lerp(point, k / 20.0)
					assert(not table.has_point(p), "The way %s to %s crosses the table at %s." % [a, b, p])
				at = point
