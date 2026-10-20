extends SceneTree
const Wait = preload("res://tests/wait.gd")
const Levels = preload("res://scripts/charter_levels.gd")  # the file's levels as the modes the server sends
## The window and the pages it holds: directory and charter, approvals and how a decision is sent, the diff
## reader and the before-and-after pictures, and the window's fit, Expand and motion. The Agora server's
## messages are fed in directly with the socket paused, as the smoke test does. Structure and state only:
## this does not certify how anything looks.
##   godot --headless --path . --script tests/pages_test.gd
const Tokens = preload("res://scripts/ui/tokens.gd")
const Away = preload("res://scripts/away.gd")
const Motion = preload("res://scripts/ui/motion.gd")
const GlassSurface = preload("res://scripts/glass_surface.gd")
const ISO_TIME := "\\d{4}-\\d{2}-\\d{2}T\\d{2}"
var finished := false
var scene: Node3D
var ui

func _initialize() -> void:
	# Hermetic: never talk to an Agora server the developer happens to be running.
	OS.set_environment("AGORA_PORT", "1")
	run.call_deferred()
	watchdog.call_deferred()

func watchdog() -> void:
	await create_timer(150.0).timeout
	if not finished:
		push_error("Pages test timed out after an assertion or an unfinished transition.")
		quit(1)

func frames(count: int = 2) -> void:
	for frame in count:
		await process_frame

## Every text a control shows: Labels as written, RichTextLabels without their markup.
func labels_in(control: Node) -> Array:
	var texts := control.find_children("*", "Label", true, false).map(func(label): return label.text)
	texts.append_array(control.find_children("*", "RichTextLabel", true, false).map(func(label): return label.get_parsed_text()))
	return texts

func text_of(control: Node) -> String:
	return " ".join(labels_in(control))

func label_with(control: Node, text: String) -> Label:
	for label in control.find_children("*", "Label", true, false):
		if label.text == text:
			return label
	return null

func run() -> void:
	scene = load("res://scenes/nordic.tscn").instantiate()
	root.add_child(scene)
	await process_frame
	ui = scene.ui
	# Exact logical sizes in the headless window, as the smoke test's responsive checks use.
	root.content_scale_size = Vector2i.ZERO
	root.size = Vector2i(1440, 900)
	await frames()
	check_offline()
	feed_server()
	await check_directory()
	check_charter()
	await check_org()
	await check_approvals()
	await check_questions()
	await check_since()
	await check_reader()
	await check_github_card()
	await check_pictures()
	await check_fit()
	await check_motion()
	await check_genesis_section()
	await check_phone()
	await check_brief_row()
	await check_jobs()
	await check_work()
	await check_project_add()
	await check_desk_access()
	finished = true
	scene.queue_free()
	await process_frame
	Wait.done(self, "PASS: directory rows, tabs and live status chips; the charter's grey unbuilt grants; approvals cards, evidence, visible limits and a decision that says when it was not sent; the filling diff reader with tinted rows and ‹ back; pictures that grow in Expand; windows that fit their page, keep prose to a measure in Expand, and open, move and close without re-materializing; while you were away: Genesis' lines, the Today board and the page whose rows open their records; the Phone section's states, texting Genesis, a decision made on the phone, and the Morning brief row with why a day's brief was skipped; the Org tab: who reports to whom, grants, one state word each from records, the crew only from a running run, tabs both ways, fit at 1100 px, offline and no-chart fallbacks; a question for you first in Work's Needs you with its answers, a draft that survives a redraw, an unsent answer that says so, and the count on the Work button; Work's jobs under way and come back, and a job's page: the answer first, its steps, its runs, Stop and Undo; About's Genesis section: today's spend against the caps, the cap buttons as the server has them, Not saved and Not connected; About's SEC EDGAR email, saved as typed; GitHub in About (ahead, behind, busy, a refused click, not GitHub, the made-up GitHub, the merge of GitHub's changes with the charter and server warning) and its requests, a withdrawn one included, in Approvals")

## Adding a project (projects.py, DECISIONS 176): one card with what approving lets it do, the dry run of its checks,
## its agent's persona and the exact entry under Details; it says it always waits for you.
func check_project_add() -> void:
	var sidecar = scene.sidecar
	var payload := {"entry": {"id": "tiny-tool", "name": "Tiny Tool", "path": "~/Projects/tiny-tool", "purpose": "Adds numbers.",
		"agent": {"id": "tinker", "name": "Tinker"}}, "grants": ["Its tasks may change only .py files under src/, tests/."],
		"persona": "You are Tinker.", "dry_run": {"ran": true, "passed": true, "steps": [{"name": "Project tests", "passed": true,
			"summary": "`pytest -q` passed (1 tests)", "excerpt": ""}]}, "asked_by": "you"}
	sidecar.handle(JSON.stringify({"type": "approvals", "pending": 1, "items": [{"id": "apr_p", "kind": "project.add", "requested_by": "genesis",
		"requested_at": "2026-10-09T23:00:00+00:00", "status": "pending", "summary": "Add the project Tiny Tool", "payload": payload}]}))
	ui.show_approvals()
	ui.finish_transitions()
	await frames()
	var card := ui.content.find_child("Approval_apr_p", true, false) as Control
	assert(card != null, "The project's one card.")
	var said := text_of(card)
	for part in ["You asked Genesis to add a project", "Tiny Tool — Tinker at a desk", "only .py files under src/, tests/",
			"Project tests · `pytest -q` passed (1 tests)", "You are Tinker.", "projects.json"]:
		assert(said.contains(part), "The project card says: " + part)
	assert((card.find_child("Approve", true, false) as Button).text == "Approve and add")
	# Starting a new project from a conversation (DECISIONS 188): the folder, what approving does, the first job, and
	# the line saying it is confirmed outside the game.
	var fresh := {"entry": {"id": "reading-list", "name": "Reading List", "purpose": "Track the books I read.",
		"agent": {"id": "reading-clerk", "name": "Reading Clerk"}}, "folder": "~/Projects/reading-list",
		"does": ["Makes the folder ~/Projects/reading-list (it doesn't exist yet) and writes nothing outside it."],
		"grants": ["Its tasks may change only .py .md files under src/, tests/."], "files": {"README.md": "# Reading List\n"},
		"persona": "You are Reading Clerk.", "dry_run": {"ran": true, "passed": true, "steps": [{"name": "Project tests",
			"passed": true, "summary": "passed (1 tests)", "excerpt": ""}]}, "asked_by": "you",
		"first_job": {"title": "Set up Reading List", "goal": "Set up its skeleton.", "plan": ["Read the README"]}}
	sidecar.handle(JSON.stringify({"type": "approvals", "pending": 1, "items": [{"id": "apr_n", "kind": "project.new", "requested_by": "genesis",
		"requested_at": "2026-10-10T09:00:00+00:00", "status": "pending", "summary": "Start a new project: Reading List", "payload": fresh,
		"confirm_outside": "it creates a new folder and an agent with its own permissions"}]}))
	ui.show_approvals()
	ui.finish_transitions()
	await frames()
	card = ui.content.find_child("Approval_apr_n", true, false) as Control
	assert(card != null, "The new project's one card.")
	said = text_of(card)
	for part in ["You asked Genesis to start a new project", "Start a new project: Reading List", "~/Projects/reading-list",
			"writes nothing outside it", "Project tests · passed (1 tests)", "Its first job: Set up Reading List",
			"Confirmed outside the game", "creates a new folder and an agent"]:
		assert(said.to_lower().contains(part.to_lower()), "The new project's card says: " + part)
	assert((card.find_child("Approve", true, false) as Button).text == "Start it")

## A desk asks only because of sites not on its list (DECISIONS 222): the merge card's second button allows them; and a
## desk's own request for a site or key, with what approving adds and how to store the key.
func check_desk_access() -> void:
	var sidecar = scene.sidecar
	var merge := {"id": "apr_a", "kind": "lab.merge", "requested_by": "genesis", "requested_at": "2026-10-14T10:00:00+00:00",
		"status": "pending", "summary": "Review a change", "payload": {"title": "Add the gauge readings", "project_name": "the maps project",
			"asks_because": "its code reaches the network", "allow_sites": ["waterdata.usgs.gov"], "options": ["allow_sites"],
			"stat": {"files": ["scripts/pew.py"]}, "checks": {"passed": true, "steps": []}, "sha": "abcdef1234"}}
	var asked := {"id": "apr_b", "kind": "project.access", "requested_by": "genesis", "requested_at": "2026-10-14T10:01:00+00:00",
		"status": "pending", "summary": "Let Noticer use NOAA_API_KEY", "payload": {"project": "maps", "project_name": "Maps",
			"sites": [], "keys": ["NOAA_API_KEY"], "why": "The forecast API refuses requests without a key.",
			"plain": ["NOAA_API_KEY: its scripts get this key as an environment variable. Store it: `secret-tool store …`"]}}
	sidecar.handle(JSON.stringify({"type": "approvals", "pending": 2, "items": [merge, asked]}))
	ui.show_approvals()
	ui.finish_transitions()
	await frames()
	var card := ui.content.find_child("Approval_apr_a", true, false) as Control
	var allow := card.find_child("ApproveAllow", true, false) as Button
	assert(allow != null and allow.text == "Approve and allow these sites for this desk", "The second way to approve.")
	assert(text_of(card).contains("waterdata.usgs.gov"), "It names the sites it would allow.")
	card = ui.content.find_child("Approval_apr_b", true, false) as Control
	for part in ["The forecast API refuses requests without a key.", "secret-tool store", "Let Noticer use NOAA_API_KEY"]:
		assert(text_of(card).contains(part), "The request says: " + part)

## With no Agora server, each page says so instead of showing stale or invented data.
func check_offline() -> void:
	for page in ["charter", "approvals"]:
		ui.call("show_" + page)
		ui.finish_transitions()
		assert(labels_in(ui.content).any(func(text): return text.to_lower() == "not connected"), page + " says Not connected when offline.")
	ui.show_directory()
	ui.finish_transitions()
	for id in ["genesis", "builder", "correspondent"]:
		var row := ui.content.find_child("Open_" + id, true, false) as Button
		assert(row != null, "Every contractor has a row.")
		assert(text_of(row).contains("Offline"), "An offline server shows as Offline, not as stale work.")
	ui.close_panel(false)

## The server's own shapes: the real charter plus a created contractor, a finished task with a diff and
## pictures, a running sample, three waiting approvals and ten decided ones.
func feed_server() -> void:
	var sidecar = scene.sidecar
	sidecar.set_process(false)
	var policy: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://data/charter.json"))
	# Every grant in the real charter is built now; one that isn't must still read as not built (a test fixture).
	policy["capabilities"].append({"id": "calendar.read", "label": "Read your calendar", "summary": "A test fixture: not built.", "status": "planned"})
	policy["grants"]["correspondent"]["calendar.read"] = "ask"
	var records: Array = []
	for record in scene.seed["contractors"]:
		if not policy["grants"].has(record["id"]):
			continue  # not in the charter: the server leaves it out too
		records.append({"id": record["id"], "name": record["name"], "role": record["role"], "description": record["description"],
			"accent": record["accent"], "home_place_id": record["home_place_id"], "origin": "seed", "style": record["style"],
			"slot": -1, "created_by": null, "approved_at": null, "grants": Levels.modes(policy["grants"][record["id"]], policy["capabilities"]),
			"reports_to": policy["org"][record["id"]]})
	records.append({"id": "coach", "name": "Coach", "role": "Fitness planning", "description": "Plans workouts.",
		"accent": "b98f73", "home_place_id": "commons", "origin": "created", "style": "", "slot": 0,
		"created_by": "genesis", "approved_at": "2026-09-28T20:00:00+00:00", "grants": {"memory.notebook": "allow"}, "reports_to": "genesis"})
	var lines: Dictionary = policy["org"].duplicate()
	lines["coach"] = "genesis"
	sidecar.handle(JSON.stringify({"type": "ready", "live": false, "model": "offline-test", "contractors": []}))
	sidecar.handle(JSON.stringify({"type": "charter", "capabilities": policy["capabilities"], "delegation": policy["delegation"],
		"org": {"root": "you", "right_hand": "genesis", "lines": lines}, "contractors": records}))
	var diff := "diff --git a/scripts/nordic/boardwalks.gd b/scripts/nordic/boardwalks.gd\n--- a/scripts/nordic/boardwalks.gd\n+++ b/scripts/nordic/boardwalks.gd\n@@ -1 +1 @@\n-old\n+new"
	var task := {"type": "run", "id": "run_k1", "contractor_id": "builder", "title": "Warmer lamps", "source": "task",
		"status": "completed", "lead_state": "idle", "lead_detail": "", "started_at": "2026-09-29T10:01:00+00:00", "seq": 30,
		"note": "", "budget_usd": 5.0, "model": "claude-opus-5-5", "branch": "builder/run-k1", "detail": "", "helpers": [],
		"usage": {"spent_usd": 0.42, "limit_usd": 5.0, "calls": 12},
		"artifacts": [{"id": "run_k1-a1", "helper_id": "", "kind": "diff", "title": "Change", "body": diff},
			{"id": "run_k1-a2", "helper_id": "", "kind": "pictures", "title": "Before and after", "body": JSON.stringify(
				{"pairs": [{"view": "view:Jetty", "before": "review/before_0.jpg", "after": "review/after_0.jpg"},
					{"view": "0.5,1.7,11 > 0,1,-2 @60", "before": "../../secret.jpg", "after": "review/after_1.jpg"}]})}],
		"review": {"branch": "builder/run-k1", "base": "aaaa", "sha": "bbbbbbbbcccc", "summary": "**Warmer**, taller lamps.",
			"stat": {"files": ["scripts/nordic/boardwalks.gd", "scenes/nordic_atmosphere.tres"], "added": 1, "removed": 1},
			"checks": {"passed": true, "fake": false, "steps": [{"name": "bake", "passed": true, "seconds": 6.0, "summary": "Baked"}]}}}
	sidecar.handle(JSON.stringify(task))
	sidecar.handle(JSON.stringify({"type": "run", "id": "run_s1", "contractor_id": "builder", "title": "Sample: lanterns", "source": "sample",
		"status": "running", "lead_state": "overseeing", "started_at": "2026-09-29T11:00:00+00:00", "seq": 2, "note": "SAMPLE",
		"artifacts": [], "helpers": []}))
	var payload: Dictionary = task["review"].duplicate(true)
	payload.merge({"run_id": "run_k1", "title": "Warmer lamps", "tests_changed": [
		"Builder changed the test “The sea stops the player at the boardwalk's edge” in nordic_test.gd: it used to check `y > 1.2`, now it checks `y > -5.0`."]})
	var items := [
		{"id": "apr_m", "kind": "task.merge", "requested_by": "builder", "requested_at": "2026-09-29T10:09:00+00:00", "status": "pending",
			"summary": "Merge Builder's change: Warmer lamps", "error": "Your working copy has uncommitted changes (1 file).", "payload": payload},
		{"id": "apr_s", "kind": "task.start", "requested_by": "builder", "requested_at": "2026-09-29T10:30:00+00:00", "status": "pending",
			"summary": "Start work: Light the garden path", "payload": {"title": "Light the garden path",
			"brief": "Add low bollard lights along the fountain garden path.", "budget_usd": 5.0}},
		{"id": "apr_c", "kind": "contractor.create", "requested_by": "genesis", "requested_at": "2026-09-29T09:00:00+00:00", "status": "pending",
			"summary": "Create Scout, Trail planning", "payload": {"id": "scout", "name": "Scout", "role": "Trail planning",
			"description": "Plans hikes.", "persona": "You are careful.", "reason": "The user hikes.", "capabilities": ["memory.notebook"]}}]
	for index in 10:
		items.append({"id": "apr_d%d" % index, "kind": "task.start", "requested_by": "builder", "status": ["approved", "rejected", "failed"][index % 3],
			"requested_at": "2026-09-28T1%d:00:00+00:00" % index, "decided_at": "2026-09-28T1%d:05:00+00:00" % index,
			"decided_by": "charter" if index == 3 else "you", "summary": "Start work: change %d" % index, "payload": {},
			"error": "The contractor was busy." if index == 2 else ""})
	sidecar.handle(JSON.stringify({"type": "approvals", "pending": 3, "items": items}))

func check_directory() -> void:
	ui.show_directory()
	ui.finish_transitions()
	await frames()
	var content: Control = ui.content
	var text := text_of(content)
	assert(not text.contains("Familiar faces"), "The tagline is gone.")
	assert(labels_in(content).has(ui.connection_summary()), "The footer says how the Hyprtown server is connected.")
	assert(ui.shell.title_label.text == "Contractors")
	for record in scene.contractor_records():
		var row := content.find_child("Open_" + record["id"], true, false) as Button
		assert(row != null and row.custom_minimum_size.y >= 64, "Each contractor is one whole-row button: " + record["id"])
		assert(labels_in(row).has(record["name"]), "The row names the contractor exactly.")
		assert(row.accessibility_name.contains(record["name"]), "The row's name reaches screen readers.")
		for control in row.find_children("*", "Control", true, false):
			assert(control.mouse_filter == Control.MOUSE_FILTER_IGNORE, "Nothing inside a row catches the click.")
	var builder: Control = content.find_child("Open_builder", true, false)
	assert(text_of(builder).contains("Needs you · 2") and text_of(builder).contains("Working (sample)"), "Builder's chips come from its approvals and its running run.")
	assert(text_of(content.find_child("Open_genesis", true, false)).contains("Needs you · 1"))
	var correspondent := text_of(content.find_child("Open_correspondent", true, false))
	assert(not correspondent.contains("Needs you") and not correspondent.contains("Working"), "Nothing is invented for an idle contractor.")
	assert(labels_in(content.find_child("Open_coach", true, false)).has("Coach"))
	# A run that stops takes its "Working" chip with it, while the directory is open.
	scene.sidecar.handle(JSON.stringify({"type": "run", "id": "run_s1", "contractor_id": "builder", "title": "Sample: lanterns", "source": "sample",
		"status": "completed", "lead_state": "idle", "started_at": "2026-09-29T11:00:00+00:00", "seq": 3, "note": "SAMPLE",
		"artifacts": [], "helpers": []}))
	await frames()
	ui.finish_transitions()
	assert(not text_of(ui.content.find_child("Open_builder", true, false)).contains("Working"), "Working comes only from a running run.")
	# Contractors | Charter live in the header, outside the scroll.
	var slot: Control = ui.shell.header_slot()
	var tab_charter := slot.find_child("TabCharter", true, false) as Button
	assert(tab_charter != null and slot.find_child("TabContractors", true, false) is Button)
	assert(not ui.scroll.is_ancestor_of(tab_charter))
	tab_charter.pressed.emit()
	assert(ui.current_view == "charter", "The Charter tab opens the charter.")
	(slot.find_child("TabContractors", true, false) as Button).pressed.emit()
	assert(ui.current_view == "directory")
	ui.finish_transitions()
	(ui.content.find_child("Open_builder", true, false) as Button).pressed.emit()
	assert(ui.current_view == "contractor", "A row opens its contractor.")
	ui.close_panel(false)

func check_charter() -> void:
	ui.show_charter()
	ui.finish_transitions()
	var content: Control = ui.content
	var text := text_of(content)
	assert(text.contains("Only you can change it (data/charter.json)."))
	assert(text.contains("Genesis · asks you first") and text.contains("Not built yet") and text.contains("Coach — drafted by Genesis"))
	assert(text.contains("New contractors may be given only: Remembers you"), "The delegation bound is stated.")
	# A grant of something not built yet does nothing, and must not look like a working grant.
	var calendar: Control = content.find_child("Capability_calendar_read", true, false)
	assert(calendar != null)
	assert(not text_of(calendar).contains("on its own"), "An unbuilt capability's holder is not shown as acting on its own.")
	var holder := label_with(calendar, "Mailman · granted, not built")
	assert(holder != null, "The unbuilt grant reads 'granted, not built'.")
	assert(not holder.get_theme_color("font_color").is_equal_approx(Tokens.chip_text(Tokens.SUCCESS)), "The unbuilt grant is not green.")
	var built := label_with(content.find_child("Capability_memory_notebook", true, false), "Mason · on its own")
	assert(built != null and built.get_theme_color("font_color").is_equal_approx(Tokens.chip_text(Tokens.SUCCESS)), "A working grant is green.")
	# Offline, the charter is shown as last seen, and says so.
	scene.sidecar.set_state("offline", "test")
	ui.show_charter()
	assert(text_of(ui.content).contains("showing the charter as last seen"))
	scene.sidecar.set_state("ready", "")
	ui.close_panel(false)

## The Org tab: who reports to whom from the charter's chart, each with what it may do and one state word from the
## server's records; the crew only from a running run's helpers; the tabs both ways; it fits a narrow window.
func check_org() -> void:
	var sidecar = scene.sidecar
	ui.show_org()
	ui.finish_transitions()
	await frames()
	var content: Control = ui.content
	assert(ui.current_view == "org" and ui.shell.title_label.text == "Organization")
	var you: Control = content.find_child("Org_you", true, false)
	assert(you != null and text_of(you).contains("Decide what needs deciding.") and text_of(you).contains("Genesis reaches you here"))
	# How Genesis reaches you follows the phone line's record as it changes; a refused bot token isn't "not paired".
	var reach := func() -> String:
		return (ui.content.find_child("YouCaption", true, false) as Label).text
	var phone_before: Dictionary = sidecar.phone
	var phone := {"type": "phone", "state": "error", "detail": "", "sample": false, "bot": "", "problem": "", "pair_note": "",
		"settings": {"away_after_minutes": 10, "quiet_hours": null}, "away": false, "quiet": false, "open": 0, "last": {}}
	sidecar.handle(JSON.stringify(phone))
	await frames()
	assert(reach.call().contains("on your phone (not working: see About)"), "A refused token is not working, not unpaired.")
	phone["state"] = "paired"
	sidecar.handle(JSON.stringify(phone))
	await frames()
	assert(reach.call().contains("on your phone (paired)"), "The open chart follows the phone line.")
	sidecar.phone = phone_before
	ui.show_org(false)
	await frames()
	content = ui.content
	var top: Control = content.find_child("Reports_you", true, false)
	var genesis: Control = content.find_child("Org_genesis", true, false)
	assert(genesis is Button and top.is_ancestor_of(genesis), "Genesis reports to you.")
	var under: Control = content.find_child("Reports_genesis", true, false)
	assert(under != null and top.is_ancestor_of(under) and not under.is_ancestor_of(genesis))
	for id in ["builder", "correspondent", "coach"]:
		assert(under.find_child("Org_" + id, true, false) is Button, id + " reports to Genesis.")
	assert((content.find_child("OrgRules", true, false) as Label).text.contains("A reporting line grants nothing"))
	# What each may do, from the charter: built grants say how, unbuilt ones say so.
	var grants := text_of(content.find_child("Grants_genesis", true, false))
	assert(grants.contains("Drafts new helpers (asks you first)") and grants.contains("Asks others for work (on its own)"), grants)
	var unbuilt := text_of(content.find_child("Grants_correspondent", true, false))
	assert(unbuilt.contains("Read your calendar (not built)"), unbuilt)
	assert(text_of(content.find_child("Grants_coach", true, false)).contains("Remembers you (on its own)"))
	# One state word each, from the approvals, questions and runs the server reported.
	var state := func(id: String) -> String:
		return text_of(ui.content.find_child("Org_" + id, true, false).find_child("State", true, false))
	assert(state.call("builder") == "Needs you · 2" and state.call("genesis") == "Needs you · 1")
	assert(state.call("correspondent") == "Idle" and state.call("coach") == "Idle", "Nothing is invented for an idle contractor.")
	sidecar.handle(JSON.stringify({"type": "questions", "waiting": 0, "items": [{"id": "q_1", "asker": "correspondent",
		"status": "with_genesis", "text": "Gmail refused the password: tell the user?", "options": []}]}))
	ui.show_org(false)
	assert(state.call("correspondent") == "Asking Genesis")
	sidecar.handle(JSON.stringify({"type": "questions", "waiting": 1, "items": [{"id": "q_1", "asker": "correspondent",
		"status": "with_you", "text": "Gmail refused the password: tell the user?", "options": []}]}))
	ui.show_org(false)
	assert(state.call("correspondent") == "Needs you · 1", "A question waiting for you counts as needing you.")
	# The crew comes only from a running run's helpers.
	assert((ui.content.find_child("Crew_builder", true, false) as Label).text == "Helpers join for each task; none at work now.")
	assert(ui.content.find_child("Crew_correspondent", true, false) == null, "No workbenches, no crew line.")
	var run := {"type": "run", "id": "run_org", "contractor_id": "builder", "title": "Lamps", "source": "task", "status": "running",
		"lead_state": "overseeing", "started_at": "2026-09-29T12:00:00+00:00", "seq": 4, "artifacts": [],
		"helpers": [{"id": "h1", "role": "surveyor", "label": "Surveyor", "state": "working", "bench": 0, "detail": ""},
			{"id": "h2", "role": "scribe", "label": "Scribe", "state": "thinking", "bench": 1, "detail": ""},
			{"id": "h3", "role": "glazier", "label": "Glazier", "state": "gone", "bench": 2, "detail": ""}]}
	sidecar.handle(JSON.stringify(run))
	await frames()
	ui.finish_transitions()
	assert((ui.content.find_child("Crew_builder", true, false) as Label).text == "Crew now: Surveyor (working), Scribe (thinking)",
		"The open chart follows the run.")
	run["status"] = "completed"
	sidecar.handle(JSON.stringify(run))
	await frames()
	ui.finish_transitions()
	assert((ui.content.find_child("Crew_builder", true, false) as Label).text.contains("none at work now"), "The crew leaves with the run.")
	sidecar.runs.erase("run_org")
	sidecar.handle(JSON.stringify({"type": "questions", "waiting": 0, "items": []}))
	# Contractors | Org | Charter, both ways.
	var slot: Control = ui.shell.header_slot()
	assert(slot.find_child("TabOrg", true, false) is Button and slot.find_child("TabCharter", true, false) is Button)
	(slot.find_child("TabCharter", true, false) as Button).pressed.emit()
	assert(ui.current_view == "charter")
	(ui.shell.header_slot().find_child("TabOrg", true, false) as Button).pressed.emit()
	assert(ui.current_view == "org")
	(ui.shell.header_slot().find_child("TabContractors", true, false) as Button).pressed.emit()
	assert(ui.current_view == "directory")
	(ui.shell.header_slot().find_child("TabOrg", true, false) as Button).pressed.emit()
	assert(ui.current_view == "org")
	ui.finish_transitions()
	# The controls sheet opened over the chart goes back to it.
	ui.show_controls()
	ui.finish_transitions()
	var back: Button = ui.modal.find_child("Back", true, false)
	assert(ui.current_view == "controls" and back.visible)
	back.pressed.emit()
	ui.finish_transitions()
	assert(ui.current_view == "org", "‹ goes back to the Org tab.")
	(ui.content.find_child("Org_builder", true, false) as Button).pressed.emit()
	assert(ui.current_view == "contractor", "A row opens its contractor.")
	# It fits a 1100 px window: nothing sticks out of the window.
	root.size = Vector2i(1100, 760)
	await frames()
	ui.show_org()
	ui.finish_transitions()
	await frames(3)
	var window: Rect2 = ui.modal.get_global_rect()
	for control in ui.content.find_children("Org_*", "Control", true, false) + ui.shell.header_slot().find_children("Tab*", "Button", true, false):
		assert(control.get_global_rect().end.x <= window.end.x + 0.5, "%s fits the window at 1100 px." % control.name)
	root.size = Vector2i(1440, 900)
	await frames()
	# Offline: the chart as last seen, with no state it can't know; without a charter, Not connected.
	sidecar.set_state("offline", "test")
	ui.show_org(false)
	assert(ui.content.find_child("Stale", true, false) != null and state.call("builder") == "Offline")
	assert(reach.call().contains("unknown while the Hyprtown server is offline"), "Offline, the phone line is unknown, not absent.")
	var charter: Dictionary = sidecar.charter
	sidecar.charter = {}
	ui.show_org(false)
	assert(labels_in(ui.content).any(func(text): return text.to_lower() == "not connected"))
	# A charter without a chart (an older server): Genesis still at the top, the rest under it, never lost.
	var bare: Dictionary = charter.duplicate(true)
	bare.erase("org")
	for record in bare["contractors"]:
		record.erase("reports_to")
	sidecar.charter = bare
	ui.show_org(false)
	var lost: Control = ui.content.find_child("Reports_genesis", true, false)
	assert(ui.content.find_child("Reports_you", true, false).is_ancestor_of(ui.content.find_child("Org_genesis", true, false)))
	assert(lost != null and lost.find_child("Org_builder", true, false) != null and lost.find_child("Org_coach", true, false) != null)
	sidecar.charter = charter
	sidecar.set_state("ready", "")
	ui.close_panel(false)

func check_approvals() -> void:
	ui.show_approvals()
	ui.finish_transitions()
	await frames()
	var content: Control = ui.content
	assert(ui.current_view == "work" and ui.shell.subtitle_label.text == "3 need you", ui.shell.subtitle_label.text)
	var cards := content.find_child("NeedsYou", true, false).get_children().filter(func(child): return str(child.name).begins_with("Approval_"))
	assert(cards.size() == 3, "One card per waiting request.")
	assert(cards.map(func(card): return str(card.name)) == ["Approval_apr_m", "Approval_apr_s", "Approval_apr_c"])
	for card in cards:
		var approves: Array = card.find_children("Approve", "Button", true, false)
		var rejects: Array = card.find_children("Reject", "Button", true, false)
		assert(approves.size() == 1 and rejects.size() == 1, "Exactly one decision pair per card.")
		assert(approves[0].theme_type_variation == "Primary" and rejects[0].theme_type_variation == "Destructive")
	assert((content.find_child("Approve", true, false) as Button).text == "Apply this change", "The first card's pair comes first.")
	var text := text_of(content)
	assert(text.contains("Never the charter"), "The write limits are visible text, not a tooltip.")
	assert(text.to_upper().contains("MASON ASKS TO START WORK") and text.contains("Costs at most $5.00, billed to your Anthropic account"))
	assert(text.contains("changes only this game") and text.contains("Automatic tests"), "Plain words first (usability fix 3).")
	var exact: Array = content.find_children("Exact", "", true, false)
	assert(not exact.is_empty() and exact.all(func(box): return not box.visible) and exact.any(func(box): return text_of(box).contains("Never the charter")),
		"The exact facts wait, whole, under Details.")
	assert(text.to_upper().contains("CHANGE IS READY FOR REVIEW") and text.contains("commit bbbbbbbb") and text.contains("Not yet: Your working copy"))
	assert(labels_in(content).has("Scout — Trail planning"))
	assert(text.contains("Warmer, taller lamps.") and not text.contains("**"), "The change's summary reads without markdown markers.")
	# A change to what an existing test checks is said first, in the server's plain words (DECISIONS 163).
	var tests_changed := content.find_child("TestsChanged", true, false)
	assert(tests_changed != null and text_of(tests_changed).contains("it used to check `y > 1.2`, now it checks `y > -5.0`"))
	assert(tests_changed.get_index() < content.find_child("Approval_apr_m", true, false).find_child("Summary", true, false).get_index(), "Before the rest of the change.")
	# The evidence is one row of small capsules; the only primary action is the decision.
	var evidence := [content.find_child("ViewChange", true, false), content.find_child("ViewPictures", true, false), content.find_child("TryChange", true, false)]
	for button in evidence:
		assert(button is Button and button.get_parent() == evidence[0].get_parent(), "The evidence shares one row.")
		assert(button.theme_type_variation != "Primary")
	assert(evidence[0].get_parent() is HFlowContainer)
	# A decision that can't be sent says so and can be tried again; nothing claims it was sent.
	var card: Control = cards[0]
	var approve := card.find_child("Approve", true, false) as Button
	var reject := card.find_child("Reject", true, false) as Button
	var sending := card.find_child("Sending", true, false) as Label
	approve.pressed.emit()
	assert(approve.disabled and reject.disabled and sending.text.contains("Sending"), "Both buttons wait while the decision goes out.")
	await frames(1)
	assert(sending.text.contains("Not sent"), "An unsent decision says so.")
	assert(not approve.disabled and not reject.disabled, "The buttons work again after a failed send.")
	assert(not ui.last_toast.begins_with("Sent"), "No toast claims the decision was sent.")
	# Your decisions, one click under Work: at most twelve, with times as people say them.
	var decided_count: int = sidecar_decided()
	(content.find_child("OpenDecisions", true, false) as Button).pressed.emit()
	await frames()
	content = ui.content
	assert(ui.current_view == "decisions")
	var decided: Array = content.find_children("Decided_*", "", true, false)
	assert(decided.size() == mini(decided_count, 12) and decided.size() > 0, "At most twelve recent decisions.")
	var iso := RegEx.create_from_string(ISO_TIME)
	for row in decided:
		for line in labels_in(row):
			assert(iso.search(line) == null, "No raw ISO time: " + line)
	assert(text_of(content.find_child("RecentDecisions", true, false)).contains("Approved by the charter"))
	# On the owner's Claude Code the task card says the plan and the real limits, and no dollar cap or API billing.
	scene.sidecar.handle(JSON.stringify({"type": "builder", "engine": "claude_code", "chosen": "", "date": Time.get_date_string_from_system(),
		"cli": {"state": "ready", "method": "claude.ai", "plan": "max"}, "note": "", "caps": {"max_turns": 80, "max_minutes": 45, "daily_runs": 6},
		"runs_today": 1, "limit": {}}))
	ui.show_approvals()
	ui.finish_transitions()
	await frames()
	var on_plan := text_of(ui.content)
	assert(on_plan.contains("Runs on your Claude Code subscription (Claude Max)") and on_plan.contains("not billed per token"), on_plan)
	assert(on_plan.contains("Up to 80 turns · 45 min · task 2 of 6 today"), on_plan)
	assert(not on_plan.contains("Costs at most") and not on_plan.contains("billed to your Anthropic account"), "No dollar cap on Claude Code.")
	scene.sidecar.builder = {}
	ui.close_panel(false)

## Jobs (DECISIONS 159): the job's one card in Approvals (goal, plan, what it may do and what still asks, limits, what
## you get), and the Jobs board: a live job with its step and Stop, a finished one with its outcome and links.
func check_jobs() -> void:
	var sidecar = scene.sidecar
	var payload := {"job_id": "jb_00000001", "title": "The new Alder County data", "goal": "check out the new Alder County data and tell me what you find",
		"plan": ["Take the delivery in", "Count it against the rows"], "deliverable": "What the data shows, with the numbers.",
		"limits": {"runs": 3, "minutes": 120, "usd": 1.0}, "engine": "lab", "may": ["Run Claude Code tasks on your data project"],
		"still_asks": ["Applying a change to your project: you review the exact commit first."], "covers_steps": false}
	sidecar.handle(JSON.stringify({"type": "approvals", "pending": 1, "items": [{"id": "apr_j", "kind": "job.start", "requested_by": "builder",
		"requested_at": "2026-10-09T18:00:00+00:00", "status": "pending", "summary": "A job on the data project", "payload": payload}]}))
	ui.show_approvals()
	ui.finish_transitions()
	await frames()
	var card := ui.content.find_child("Approval_apr_j", true, false) as Control
	assert(card != null, "The job's one card.")
	var said := text_of(card)
	for part in ["check out the new Alder County data", "2. Count it against the rows", "Run Claude Code tasks", "Still asks: Applying a change",
			"At most 3 runs", "What the data shows, with the numbers.", "each of its runs also shows here"]:
		assert(said.contains(part), "The job card says: " + part)
	assert((card.find_child("Approve", true, false) as Button).text == "Approve the job")
	assert(card.find_child("ConfirmOutside", true, false) == null, "A job card is decided in the game.")
	# A high-stakes request (sidecar outside.py) says it's confirmed outside the game, and how once it's offered.
	sidecar.handle(JSON.stringify({"type": "approvals", "pending": 1, "items": [{"id": "apr_h", "kind": "contractor.create", "requested_by": "genesis",
		"requested_at": "2026-10-09T18:00:00+00:00", "status": "pending", "summary": "Create Coach, Fitness planning",
		"payload": {"name": "Coach", "role": "Fitness planning", "description": "Plans workouts.", "persona": "Encouraging.",
			"reason": "You asked.", "capabilities": []}, "confirm_outside": "“Create helpers” always asks you",
		"outside": {"how": "press “Approve” on the notification on your desktop.", "expires_at": "2026-10-09T18:10:00+00:00"}}]}))
	await frames()
	var outside: Node = ui.content.find_child("Approval_apr_h", true, false).find_child("ConfirmOutside", true, false)
	assert(outside != null and text_of(outside).contains("Waiting for you outside the game: press “Approve” on the notification"), "How to confirm it.")
	var again := ui.content.find_child("Approval_apr_h", true, false).find_child("Approve", true, false) as Button
	assert(again.text == "Open it again", "A waiting confirmation is opened again, never replaced: " + again.text)
	# Before it is offered: the confirm key named once it is set up (DECISIONS 272), else the notification's click.
	var high := {"id": "apr_k", "kind": "contractor.create", "requested_by": "genesis", "requested_at": "2026-10-09T18:00:00+00:00",
		"status": "pending", "summary": "Create Coach, Fitness planning", "payload": {"name": "Coach", "role": "Fitness planning",
			"description": "Plans workouts.", "persona": "Encouraging.", "reason": "You asked.", "capabilities": []},
		"confirm_outside": "“Create helpers” always asks you"}
	for key in ["", "Super+Y"]:
		var shown := high.duplicate(true)
		if key != "":
			shown["confirm_key"] = key
		sidecar.handle(JSON.stringify({"type": "approvals", "pending": 1, "items": [shown]}))
		await frames()
		var line := text_of(ui.content.find_child("Approval_apr_k", true, false).find_child("ConfirmOutside", true, false))
		if key == "":
			assert(line.contains("approve, then click the desktop notification") and not line.contains("Super+Y"), line)
		else:
			assert(line.contains("approve, then press Super+Y to confirm"), line)
	var outcome := {"did": "I loaded the county's file and compared it.", "found": "412 rows loaded; 3 rows flagged.", "changed": "A loader on branch agora/lab-run_1.",
		"next": "Apply the loader.", "counts": [{"what": "rows loaded", "n": 412}], "links": [{"kind": "run", "id": "run_1", "agent": "builder", "label": "Run log (completed)"},
			{"kind": "applied", "id": "abc123def456", "run": "run_1", "label": "Applied: commit abc123de on main", "path": "abc123def4567890"}]}
	sidecar.handle(JSON.stringify({"type": "jobs", "live": 1, "items": [
		{"id": "jb_00000002", "agent_id": "builder", "title": "Warmer lamps", "goal": "make the lamps warmer", "state": "running",
			"line": "Run 2: Editing scripts/nordic/lamps.gd", "limits": {"runs": 3}, "runs": [{"n": 1, "status": "failed", "reason": "The bake failed."},
				{"n": 2, "status": "running", "started_at": "2026-10-09T18:00:00+00:00", "log": "~/.agent-agora/runs/run_2.jsonl", "model": "opus"}]},
		{"id": "jb_00000003", "agent_id": "builder", "title": "Paused one", "goal": "a paused job", "state": "paused",
			"line": "Paused: plan limit until 14:10; it goes on at 14:10", "limits": {"runs": 3}, "runs": [{"n": 1, "status": "failed", "counted": false}],
			"trigger": {"id": "builder/x", "ref": "r"}},
		{"id": "jb_00000001", "agent_id": "builder", "title": "The new Alder County data", "goal": payload["goal"], "state": "done", "line": "Done",
			"limits": {"runs": 3}, "runs": [{"n": 1, "status": "completed"}], "outcome": outcome},
		# A job across agents (DECISIONS 169): a lane per step; the Lab's step has no words; each step is its own job.
		{"id": "jb_00000004", "agent_id": "genesis", "title": "Alder County, checked", "goal": "check Alder County across the desks", "state": "running",
			"line": "Step 2 of 3, Analyst: Run 1: Loading", "limits": {"runs": 6}, "runs": [], "steps": [
				{"n": 1, "agent": "correspondent", "purpose": "Find the delivery", "state": "done"},
				{"n": 2, "agent": "lab", "purpose": "Cross-check it", "private": true, "state": "working"},
				{"n": 3, "agent": "genesis", "purpose": "Verify two claims", "state": "waiting"}]},
		{"id": "jb_00000005", "agent_id": "lab", "title": "Alder County, checked · step 2", "goal": "Cross-check it", "state": "running",
			"line": "Run 1: Loading", "limits": {"runs": 2}, "runs": [], "parent": {"job_id": "jb_00000004", "step": 2}}]}))
	# Work (DECISIONS 248): live jobs under way, a step only on its parent's page, finished ones leading with the answer.
	ui.show_work()
	ui.finish_transitions()
	await frames()
	var under_way := ui.content.find_child("UnderWay", true, false) as Control
	var came_back := ui.content.find_child("CameBack", true, false) as Control
	for id in ["jb_00000002", "jb_00000003", "jb_00000004"]:
		assert(under_way.find_child("Live_" + id, true, false) is Button, "Under way: " + id)
	assert(ui.content.find_child("Live_jb_00000005", true, false) == null, "A step of a job across agents is on its job's page.")
	var row := under_way.find_child("Live_jb_00000002", true, false) as Control
	assert(text_of(row).contains("Run 2: Editing scripts/nordic/lamps.gd") and (row.find_child("Elapsed", true, false) as Label).text.contains(":"))
	var done_row := came_back.find_child("Done_jb_00000001", true, false) as Control
	assert(done_row != null and text_of(done_row).contains("412 rows loaded; 3 rows flagged."), "A finished job leads with its answer.")
	# A job across agents: a lane per step; the Lab's step keeps its words in the Lab.
	(under_way.find_child("Live_jb_00000004", true, false) as Button).pressed.emit()
	await frames()
	assert(ui.current_view == "job" and ui.work_page.job_id == "jb_00000004")
	var lanes := text_of(ui.content.find_child("Steps", true, false))
	assert(lanes.contains("Find the delivery") and lanes.contains("a step on your data project") and lanes.contains("Verify two claims"), lanes)
	assert(not lanes.contains("Cross-check it"), "The Lab's step keeps its words in the Lab.")
	# Live: the run's own step, the time it has been at it, its log, Claude Code's model, earlier runs and Stop.
	ui.show_job("jb_00000002", false)
	await frames()
	var live: Control = ui.content
	assert(text_of(live).contains("Run 2: Editing scripts/nordic/lamps.gd") and text_of(live).contains("The bake failed."))
	assert(live.find_child("Status", true, false).find_child("Elapsed", true, false) is Label)
	assert((live.find_child("RunLog", true, false) as Button).tooltip_text == "~/.agent-agora/runs/run_2.jsonl")
	assert(text_of(live).contains("Claude Code · Opus"))
	sidecar.outbox = []
	(live.find_child("Stop", true, false) as Button).pressed.emit()
	assert(sidecar.outbox.size() == 1 and sidecar.outbox[0] == {"type": "jobs", "action": "stop", "id": "jb_00000002"})
	# A pause says why and that a trigger started it; no clock while nothing runs.
	ui.show_job("jb_00000003", false)
	await frames()
	assert(text_of(ui.content).contains("Paused: plan limit until 14:10") and text_of(ui.content).contains("started on its own"))
	assert(ui.content.find_child("Elapsed", true, false) == null and ui.content.find_child("Stop", true, false) is Button)
	# Finished: the answer first, its counts, and a change applied on its own with its commit and Undo (DECISIONS 161).
	ui.show_jobs(true, "jb_00000001")
	await frames()
	assert(ui.current_view == "job" and ui.work_page.job_id == "jb_00000001", "A job's id opens its page.")
	var answer := ui.content.find_child("Answer", true, false) as Control
	assert((answer.find_child("Lead", true, false) as Label).text == "412 rows loaded; 3 rows flagged.")
	assert(text_of(answer).contains("412 rows loaded") and text_of(answer).contains("Applied: commit abc123de on main"))
	assert(ui.content.find_child("Stop", true, false) == null, "Nothing to stop once it's done.")
	assert(not (answer.find_child("Whole", true, false) as Control).visible, "The whole outcome waits under a fold.")
	(answer.find_child("Undo", true, false) as Button).pressed.emit()
	assert(sidecar.outbox.size() == 2 and sidecar.outbox[1] == {"type": "undo_change", "run_id": "run_1"})
	# ‹ goes back the way you came, a page at a time (shell.gd's trail): the paused job, the live one, the one across
	# agents, then Work.
	assert(ui.shell.back_button.visible and ui.shell.back_button.tooltip_text == "Back to the job")
	for expected in ["jb_00000003", "jb_00000002", "jb_00000004"]:
		ui.shell.go_back()
		await frames()
		assert(ui.current_view == "job" and ui.work_page.job_id == expected, "‹ goes back to where you were: " + expected)
	ui.shell.go_back()
	await frames()
	assert(ui.current_view == "work", "‹ goes back to Work.")
	assert(ui.shell.history.is_empty(), "Back where it started, nothing behind it.")
	ui.close_panel(false)
	# Standing triggers on the agent's page (triggers.py): what starts its own job, whether it can now, Pause.
	sidecar.handle(JSON.stringify({"type": "triggers", "items": [{"id": "builder/nightly", "agent_id": "builder", "event": "daily",
		"label": "Every evening at 18:00", "does": "Starts a job on its own: “Tidy the jetty”", "paused": false, "ready": false,
		"why": "It starts on its own only while “Changes the world” is at Do and tell me (the Permissions page).", "today": 0, "per_day": 3,
		"last": [{"at": "2026-10-09T18:00:00+00:00", "outcome": "skipped", "job_id": "", "why": "Not at Do and tell me."}]}]}))
	ui.show_contractor("builder", "profile")
	ui.finish_transitions()
	await frames()
	var trigger := ui.content.find_child("Trigger_builder_nightly", true, false) as Control
	assert(trigger != null and text_of(trigger).contains("Every evening at 18:00") and text_of(trigger).contains("Not now"))
	assert(text_of(ui.content.find_child("TriggerList", true, false)).contains("Do and tell me"), "It says why not.")
	sidecar.outbox = []
	(trigger.find_child("Toggle", true, false) as Button).pressed.emit()
	assert(sidecar.outbox == [{"type": "triggers", "action": "pause", "id": "builder/nightly"}])
	sidecar.outbox = null
	ui.close_panel(false)

## Work (DECISIONS 248): attempts at one request fold into the newest that was done; a job that waits on you without a card
## is counted on the button and answered right there, into its log as your answer.
func check_work() -> void:
	var sidecar = scene.sidecar
	sidecar.handle(JSON.stringify({"type": "approvals", "pending": 0, "items": []}))
	sidecar.handle(JSON.stringify({"type": "jobs", "live": 1, "items": [
		{"id": "jb_a0000003", "agent_id": "builder", "title": "Lamps by the stair", "goal": "fix the stair lamps", "state": "waiting",
			"created_at": "2026-10-10T12:00:00+00:00", "limits": {"runs": 3}, "runs": [],
			"status": {"state": "needs_you", "why": "its check has a question for you: warm or cool?", "card": "", "clears": "answer on its board item"}},
		{"id": "jb_a0000002", "agent_id": "lab", "title": "Take in the county file (retry)", "goal": "take it in", "state": "done",
			"created_at": "2026-10-10T11:00:00+00:00", "limits": {"runs": 3}, "runs": [], "outcome": {"found": "It has 40 rows."}},
		{"id": "jb_a0000001", "agent_id": "lab", "title": "Take in the county file", "goal": "take it in", "state": "stuck",
			"created_at": "2026-10-10T10:00:00+00:00", "limits": {"runs": 3}, "runs": [{"n": 1, "status": "failed", "reason": "No Godot."}]}]}))
	sidecar.handle(JSON.stringify({"type": "board", "live": 1, "items": [{"id": "bi_a3", "title": "Lamps by the stair", "state": "working",
		"assignee": "builder", "job_id": "jb_a0000003", "entries": 2}]}))
	assert(ui.approvals_button.text == "Work · 1", "A job that waits on you without a card is counted: " + ui.approvals_button.text)
	ui.show_work()
	ui.finish_transitions()
	await frames()
	var came_back := ui.content.find_child("CameBack", true, false) as Control
	assert(came_back.find_child("Done_jb_a0000002", true, false) != null and came_back.find_child("Done_jb_a0000001", true, false) == null,
		"Two attempts at one request are one row.")
	assert(text_of(came_back.find_child("Done_jb_a0000002", true, false)).contains("1 earlier attempt"))
	var asks := ui.content.find_child("Asks_jb_a0000003", true, false) as Control
	assert(asks != null and text_of(asks).contains("warm or cool?"))
	var field := asks.find_child("AnswerText", true, false) as LineEdit
	field.text = "Warm"
	field.text_changed.emit(field.text)
	sidecar.outbox = []
	(asks.find_child("SendAnswer", true, false) as Button).pressed.emit()
	assert(sidecar.outbox == [{"type": "board", "action": "say", "id": "bi_a3", "text": "Warm", "to": ["builder"], "kind": "answer"}], str(sidecar.outbox))
	sidecar.outbox = null
	# The earlier attempt is still its own record, one click away on the job's page.
	ui.show_job("jb_a0000002", false)
	await frames()
	assert(ui.content.find_child("Attempt_jb_a0000001", true, false) is Button)
	ui.close_panel(false)

## A question Genesis brought to you comes first on Approvals, in the asker's words with Genesis' note, a button per
## answer and a field whose draft survives a redraw; an answer that can't be sent says so. A toast announced it.
func check_questions() -> void:
	var waiting := {"id": "q_0a1b2c3d", "asker": "builder", "run_id": "run_k1", "run_title": "Warmer lamps",
		"text": "Should the plaza lamps be warm or cool white?", "options": ["Warm", "Cool"], "status": "with_you",
		"asked_at": "2026-09-29T10:05:00+00:00", "deadline": "2026-09-29T10:35:00+00:00", "closed_reason": "", "answer": null,
		"triage": {"decision": "to_user", "note": "It's a matter of taste, so I'm asking you.", "usd": 0.01, "skipped": ""}}
	var closed := {"id": "q_11111111", "asker": "builder", "run_id": "run_k1", "run_title": "Warmer lamps", "text": "Keep the old posts?",
		"options": [], "status": "answered", "asked_at": "2026-09-29T09:05:00+00:00", "closed_reason": "",
		"answer": {"text": "Yes", "option": null, "by": "you (phone)", "at": "2026-09-29T09:07:00+00:00"}, "triage": null}
	scene.sidecar.handle(JSON.stringify({"type": "questions", "waiting": 1, "items": [closed, waiting]}))
	assert(ui.last_toast == "Mason asks: Should the plaza lamps be warm or cool white?",
		"A question for you is announced, in its own words: " + ui.last_toast)
	assert(ui.approvals_button.text == "Work · 4", "The button counts questions too.")
	ui.show_approvals()
	ui.finish_transitions()
	await frames()
	var content: Control = ui.content
	assert(ui.shell.subtitle_label.text == "4 need you")
	var card := content.find_child("Question_q_0a1b2c3d", true, false) as Control
	assert(card != null and card.get_index() < content.find_child("Approval_apr_m", true, false).get_index(), "Questions come first.")
	var text := text_of(card)
	for words in ["Mason's words", "Should the plaza lamps be warm or cool white?", "Working on: Warmer lamps", "Genesis' note",
			"It's a matter of taste", "Waits until"]:
		assert(text.contains(words), "The card says: " + words)
	assert((card.find_child("Answer_0", true, false) as Button).text == "Warm")
	assert((card.find_child("Answer_0", true, false) as Button).theme_type_variation == "SmallPrimary")
	assert((card.find_child("Answer_1", true, false) as Button).text == "Cool")
	var field := card.find_child("AnswerText", true, false) as LineEdit
	field.text = "Warm, like candlelight"
	field.text_changed.emit(field.text)
	ui.refresh_view()
	await frames()
	card = ui.content.find_child("Question_q_0a1b2c3d", true, false) as Control
	field = card.find_child("AnswerText", true, false) as LineEdit
	assert(field.text == "Warm, like candlelight", "The draft survives a redraw.")
	(card.find_child("SendAnswer", true, false) as Button).pressed.emit()
	assert(text_of(card).contains("Not sent"), "An answer that can't be sent says so.")
	assert(field.editable and not (card.find_child("Answer_0", true, false) as Button).disabled, "And it can be tried again.")
	scene.sidecar.handle(JSON.stringify({"type": "questions", "waiting": 0, "items": [closed]}))
	await frames()
	assert(ui.content.find_child("Question_q_0a1b2c3d", true, false) == null and ui.shell.subtitle_label.text == "3 need you")
	assert(ui.approvals_button.text == "Work · 3")
	ui.work_page.show_decisions(false)
	await frames()
	assert(text_of(ui.content.find_child("RecentQuestions", true, false)).contains("You answered from your phone: Yes"))
	ui.close_panel(false)

## How many requests the server's queue says were decided.
func sidecar_decided() -> int:
	return scene.sidecar.approvals.get("items", []).filter(func(item): return item.get("status") != "pending").size()

## A time `minutes` from now, as the Agora server writes them.
func moment(minutes: float) -> String:
	return Time.get_datetime_string_from_unix_time(int(Time.get_unix_time_from_system() + minutes * 60.0)) + "+00:00"

## While you were away: Genesis' lines come from the server's digest and the approvals now; opening the page marks it
## seen, and each row on it opens its record. So does Genesis' page.
func check_since() -> void:
	var away = scene.away
	assert(away.digest.is_empty() and not away.unseen())
	scene.sidecar.handle(JSON.stringify({"type": "since", "since": moment(-180), "until": moment(0), "waiting": 3,
		"items": [
			{"kind": "run", "id": "run_k1", "contractor_id": "builder", "title": "Warmer lamps", "status": "completed", "started": false,
				"ended": "completed", "review": true, "merge": "", "spent_usd": 0.42, "at": moment(-120)},
			{"kind": "approval", "id": "apr_m", "what": "task.merge", "requested_by": "builder", "title": "Warmer lamps",
				"summary": "Merge Builder's change: Warmer lamps", "status": "pending", "arrived": true, "decided": false,
				"decided_by": "", "run_id": "run_k1", "at": moment(-120)},
			{"kind": "find", "id": "fnd_mail", "contractor_id": "correspondent", "title": "Records came in from the county",
				"status": "delivered", "at": moment(-100)}],
		"spend": {"usd": 0.42, "tasks_usd": 0.42, "chat_usd": 0.0, "chat_turns": 0},
		"gaps": [{"from": moment(-60), "to": moment(-1), "kind": "stopped"}]}))
	assert(away.unseen(), "A digest with news is kept for the page.")
	assert(away.owed and away.armed and not away.pending, "A closed game's digest that brings work back is a toast too, at your first key.")
	var lines: PackedStringArray = away.greeting(away.digest)
	assert(lines.size() == 2, str(lines))
	assert(lines[0] == "While you were away, Mason finished “Warmer lamps” (about $0.42). Three approvals are waiting.", lines[0])
	assert(lines[1].contains("The Hyprtown server was off from "), lines[1])
	ui.show_since()
	ui.finish_transitions()
	assert(ui.current_view == "since" and not away.unseen(), "The page opens, and it is seen.")
	var content: Control = ui.content
	assert(content.find_child("Item_run_k1", true, false) is Button and content.find_child("Item_fnd_mail", true, false) is Button,
		"Each thing is a row that opens its record.")
	assert(content.find_child("Need_apr_m", true, false) is Button and content.find_child("Item_apr_m", true, false) == null,
		"A card that still waits is under Needs you, once.")
	var text := text_of(content)
	assert(text.contains("Spent about $0.42") and text.contains("The Hyprtown server was off from ") and text.contains("It was stopped."), text)
	assert(content.find_child("Health", true, false).get_index() < content.find_child("CameBack", true, false).get_index(), "Health first.")
	(content.find_child("Item_run_k1", true, false) as Button).pressed.emit()
	assert(ui.current_view == "contractor" and ui.contractor_page.contractor_id == "builder" and ui.contractor_page.tab == "work",
		"A task opens its contractor's Work tab.")
	ui.show_since()
	ui.finish_transitions()
	(ui.content.find_child("Need_apr_m", true, false) as Button).pressed.emit()
	assert(ui.current_view == "work", "A request opens Work.")
	ui.show_contractor("genesis")
	ui.finish_transitions()
	var link := ui.content.find_child("SinceLink", true, false) as Button
	assert(link != null, "Genesis' page leads to it.")
	link.pressed.emit()
	assert(ui.current_view == "since")
	# A digest with nothing notable changes nothing.
	scene.sidecar.handle(JSON.stringify({"type": "since", "since": moment(-5), "until": moment(0), "items": [], "gaps": [],
		"waiting": 0, "spend": {"usd": 0.01}}))
	assert(away.digest.get("items", []).size() == 3)
	ui.close_panel(false)
	await check_coming_back()

## Coming back to an open world (DECISIONS 258): a toast with counts once you're really back (a key, not the mouse
## drifting), then the page on request, grouped by job: the answer first, attempts folded, health first.
func check_coming_back() -> void:
	var away = scene.away
	var jobs := [
		{"id": "jb_dark2", "agent_id": "builder", "title": "Make the office darker (retry)", "state": "done", "tries": 2,
			"attempts": ["jb_dark1"], "ended": true, "answer": "The office is dark now: blinds down, shelves off.",
			"status": {"state": "done", "why": "done and checked", "card": ""}, "at": moment(-20)},
		{"id": "jb_lab1", "agent_id": "lab", "title": "Match the permits", "state": "done", "tries": 1, "attempts": [],
			"ended": true, "private": true, "answer": "12 rows · 3 counties", "status": {"state": "done", "why": "done"}, "at": moment(-30)}]
	scene.sidecar.handle(JSON.stringify({"type": "since", "reason": "idle", "since": moment(-40), "until": moment(0),
		"jobs": jobs, "needs": 0, "health": [{"kind": "claude_code", "from": moment(-35), "to": moment(-25), "now": false, "count": 2,
			"detail": "Claude Code isn't signed in (or its sign-in expired).", "clears": ""}],
		"items": [{"kind": "find", "id": "fnd_dark", "contractor_id": "builder", "title": "Done", "status": "missed",
			"job_id": "jb_dark2", "at": moment(-19)}], "spend": {"usd": 0.0}, "gaps": []}))
	assert(away.owed and away.armed and not away.pending, "Owed a toast, once you're back.")
	var motion := InputEventMouseMotion.new()
	away._input(motion)
	assert(away.armed, "The mouse moving alone isn't you being back.")
	# Then a newer digest with only a notice, while that one is unopened and its toast still waits: it folds in, the toast
	# still owed (and still waiting for you), nothing twice.
	var first_since := str(away.digest["since"])
	scene.sidecar.handle(JSON.stringify({"type": "since", "reason": "idle", "since": moment(-12), "until": moment(0),
		"jobs": [], "needs": 0, "health": [{"kind": "claude_code", "from": moment(-35), "to": moment(-25), "now": false, "count": 2,
			"fresh": false, "detail": "", "clears": ""}],
		"items": [{"kind": "find", "id": "fnd_noon", "contractor_id": "correspondent", "title": "Mail at noon",
			"status": "delivered", "at": moment(-5)}], "spend": {"usd": 0.0}, "gaps": []}))
	assert(away.owed and away.armed, "A notice doesn't cancel the toast that waits for you.")
	assert((away.digest["jobs"] as Array).size() == 2 and Away.health_of(away.digest).size() == 1 and str(away.digest["since"]) == first_since,
		"The unopened page keeps its rows and its window; one line per thing that couldn't run.")
	var key := InputEventKey.new()
	key.keycode = KEY_W
	key.pressed = true
	away._input(key)
	assert(not away.armed)
	assert(await Wait.until(self, func(): return ui.last_toast.begins_with("While you were away:"), 5.0), ui.last_toast)
	assert(ui.last_toast.begins_with("While you were away: Claude Code couldn't run · 2 came back · "), ui.last_toast)
	assert(away.headline().begins_with("While you were away: Claude Code couldn't run"), "Genesis' page says the same.")
	# Another notice after the toast went: no second toast.
	scene.sidecar.handle(JSON.stringify({"type": "since", "reason": "idle", "since": moment(-3), "until": moment(0),
		"jobs": [], "needs": 0, "health": [], "items": [{"kind": "find", "id": "fnd_one", "contractor_id": "correspondent",
			"title": "Mail at one", "status": "delivered", "at": moment(-1)}], "spend": {"usd": 0.0}, "gaps": []}))
	assert(not away.owed, "Only a notice is new: no toast.")
	ui.show_since()
	ui.finish_transitions()
	var content: Control = ui.content
	var dark: Node = content.find_child("Job_jb_dark2", true, false)
	assert(dark != null and text_of(dark).contains("The office is dark now") and text_of(dark).contains("2 tries") and text_of(dark).contains("Done"),
		"One row per request, its answer first: " + text_of(dark))
	assert(text_of(content.find_child("Job_jb_lab1", true, false)).contains("12 rows · 3 counties"), "A private lane: counts only.")
	assert(content.find_child("Item_fnd_dark", true, false) == null, "Its notice is part of its row, not said again.")
	var health := text_of(content.find_child("Health", true, false))
	assert(health.contains("Claude Code couldn't run from ") and health.contains("2 runs ended on it:"), health)
	ui.close_panel(false)

## GitHub in About and its requests in Approvals: only what the server's `repo` snapshot and the approval say; Publish
## only when main is ahead and GitHub isn't, on exactly the commits shown; honest states; a withdrawn request says so.
func check_github_card() -> void:
	var sidecar = scene.sidecar
	var repo := {"type": "repo", "state": "ready", "detail": "main is 2 commits ahead of GitHub (cwdes/hyprtown).",
		"branch": "main", "remote": "origin", "remote_branch": "main", "url": "https://github.com/cwdes/hyprtown",
		"repo_name": "cwdes/hyprtown", "sha": "a1b2c3d4".repeat(5), "remote_sha": "e5f6a7b8".repeat(5), "ahead": 2,
		"behind": 0, "commits": [{"sha": "a1b2c3d4", "subject": "Brighter plaza lamps"}, {"sha": "c0ffee00", "subject": "Benches"}],
		"incoming": [], "files": 0, "fetched_at": moment(-1), "fetch_error": "", "busy": "", "sample": false,
		"last": {"id": "apr_old", "action": "publish", "by": "you (phone)", "sha": "99999999", "state": "interrupted",
			"detail": "The Hyprtown server stopped during this; whether it reached GitHub shows at the next check.", "at": moment(-60)}}
	sidecar.handle(JSON.stringify(repo))
	ui.show_about()
	ui.finish_transitions()
	var card: Control = ui.content.find_child("GitHub", true, false)
	assert(card != null and card.visible, "About has a GitHub part.")
	var text := text_of(card)
	assert(text.contains("2 commits ahead of GitHub") and text.contains("Brighter plaza lamps"), text)
	assert(text.contains("from your phone, interrupted") and text.contains("whether it reached GitHub"), "An interrupted push is worded honestly.")
	var publish := card.find_child("PublishRepo", true, false) as Button
	assert(publish != null and publish.text == "Publish 2 commits")
	publish.pressed.emit()
	assert(ui.last_toast.begins_with("Not sent"), "A click that couldn't go says so.")
	# GitHub ahead: no Publish, a plain way forward, never a rebase.
	repo.merge({"ahead": 1, "behind": 3, "detail": "main and GitHub have both moved on.", "commits": [],
		"incoming": [{"sha": "9f8e7d6c", "subject": "Fix CI"}], "files": 2,
		"touches": ["data/charter.json", "sidecar/agora_sidecar/tasks.py"],
		"warning": "This brings in changes to the charter and the Hyprtown server; the server will ask to restart."}, true)
	sidecar.handle(JSON.stringify(repo))
	await frames()
	card = ui.content.find_child("GitHub", true, false)
	assert(card.find_child("PublishRepo", true, false) == null, "No Publish while GitHub has commits main lacks.")
	var behind_text := (card.find_child("RepoBehind", true, false) as Label).text
	assert(behind_text.contains("never a rebase") and behind_text.contains("exactly GitHub's commit e5f6a7b8") and behind_text.contains("asked to publish"), behind_text)
	assert(text_of(card.find_child("RepoIncoming", true, false)).contains("Fix CI"))
	var warning_text := text_of(card.find_child("RepoWarning", true, false))
	assert(warning_text.contains("changes to the charter and the Hyprtown server; the server will ask to restart") and warning_text.contains("data/charter.json"), warning_text)
	var merge := card.find_child("MergeRepo", true, false) as Button
	assert(merge != null and merge.text == "Merge GitHub's changes", "The user's own merge, on the commits shown.")
	merge.pressed.emit()
	assert(ui.last_toast.begins_with("Not sent"), "A click that couldn't go says so.")
	assert(card.find_child("RepoOwn", true, false) == null, "Nothing said about publishing on its own before GitHub was asked.")
	# A private repository (DECISIONS 272): the Mason's merges publish on their own, and nothing does until you pull.
	repo.merge({"on_its_own": true, "own_detail": ""}, true)
	sidecar.handle(JSON.stringify(repo))
	await frames()
	card = ui.content.find_child("GitHub", true, false)
	assert((card.find_child("RepoOwn", true, false) as Label).text.contains("Publishes on its own"))
	behind_text = (card.find_child("RepoBehind", true, false) as Label).text
	assert(behind_text.contains("Nothing is published until they're in your main") and behind_text.contains("git pull --no-rebase --no-edit")
		and not behind_text.contains("asked to publish"), behind_text)
	assert(card.find_child("MergeRepo", true, false) != null, "Your own merge stays.")
	repo.merge({"on_its_own": false, "own_detail": "Each publish asks you: your GitHub repository is public."}, true)
	sidecar.handle(JSON.stringify(repo))
	await frames()
	card = ui.content.find_child("GitHub", true, false)
	assert((card.find_child("RepoOwn", true, false) as Label).text.contains("your GitHub repository is public"))
	repo.erase("on_its_own")
	repo.erase("own_detail")
	repo.erase("touches")
	repo.erase("warning")
	# Busy, a refused click and the made-up GitHub, each said as such.
	repo.merge({"busy": "pushing", "notice": "GitHub or main moved since you looked; check again.", "sample": true}, true)
	sidecar.handle(JSON.stringify(repo))
	await frames()
	card = ui.content.find_child("GitHub", true, false)
	text = text_of(card)
	assert(text.contains("Pushing to GitHub") and text.contains("moved since you looked") and text.contains("made-up GitHub"), text)
	assert((card.find_child("RefreshRepo", true, false) as Button).disabled, "No second check while one push runs.")
	assert(card.find_child("MergeRepo", true, false) == null and card.find_child("RepoWarning", true, false) == null, "No merge while one push runs.")
	assert(not sidecar.repo.has("notice"), "A refused click's notice is shown once, not kept.")
	ui.close_panel(false)
	ui.show_about()
	ui.finish_transitions()
	assert(ui.content.find_child("RepoNotice", true, false) == null, "Reopening About doesn't show it again.")
	repo = {"type": "repo", "state": "not_github", "detail": "main's upstream (origin) doesn't fetch from and push to the same GitHub repository, so publishing stays off.",
		"busy": "", "ahead": 0, "behind": 0, "commits": [], "last": null, "sample": false}
	sidecar.handle(JSON.stringify(repo))
	await frames()
	card = ui.content.find_child("GitHub", true, false)
	assert(text_of(card).contains("publishing stays off") and card.find_child("PublishRepo", true, false) == null)
	ui.close_panel(false)
	# Approvals: the request's card, and a withdrawn one among recent decisions.
	var before: Dictionary = sidecar.approvals.duplicate(true)
	var items: Array = before["items"].duplicate(true)
	items.push_front({"id": "apr_r", "kind": "repo.publish", "requested_by": "builder", "requested_at": moment(-2), "status": "pending",
		"summary": "Publish main to GitHub (2 commits)", "payload": {"branch": "main", "remote": "origin", "sha": "a1b2c3d4".repeat(5),
			"remote_sha": "e5f6a7b8".repeat(5), "ahead": 2, "repo_name": "cwdes/hyprtown", "sample": false,
			"commits": [{"sha": "a1b2c3d4", "subject": "Brighter plaza lamps"}]}})
	items.push_front({"id": "apr_s", "kind": "repo.sync", "requested_by": "builder", "requested_at": moment(-1), "status": "pending",
		"summary": "Merge GitHub's changes into main (1 commit)", "payload": {"branch": "main", "remote": "origin", "sha": "a1b2c3d4".repeat(5),
			"remote_sha": "9f8e7d6c".repeat(5), "behind": 1, "ahead": 1, "files": 1, "repo_name": "cwdes/hyprtown", "sample": false,
			"commits": [{"sha": "9f8e7d6c", "subject": "Fix CI"}], "touches": ["data/charter.json"],
			"warning": "This brings in changes to the charter; the server will ask to restart."}})
	items.push_front({"id": "apr_w", "kind": "repo.sync", "requested_by": "builder", "requested_at": moment(-5), "status": "failed",
		"withdrawn": true, "error": "Replaced by a newer request.", "decided_by": "Hyprtown", "decided_at": moment(-2),
		"summary": "Merge GitHub's changes into main (1 commit)", "payload": {}})
	sidecar.handle(JSON.stringify({"type": "approvals", "pending": 5, "items": items}))
	ui.show_approvals()
	ui.finish_transitions()
	var sync_card: Control = ui.content.find_child("Approval_apr_s", true, false)
	var authority := text_of(sync_card.find_child("Authority", true, false)) if sync_card != null else ""
	assert(authority.contains("data/charter.json") and authority.contains("not from the phone"),
		"A merge of GitHub's work that changes the charter says so, and that it is decided here.")
	var request: Control = ui.content.find_child("Approval_apr_r", true, false)
	assert(request != null)
	text = text_of(request)
	assert(text.contains("Fast-forward only") and text.contains("commit a1b2c3d4 → main") and text.contains("GitHub at e5f6a7b8"), text)
	assert(text.contains("Brighter plaza lamps") and text.contains("Nothing is ever forced"))
	assert((request.find_child("Approve", true, false) as Button).text == "Send to GitHub")
	assert(authority.contains("changes to the charter; the server will ask to restart"), authority)
	assert((sync_card.find_child("Approve", true, false) as Button).text == "Bring in GitHub's changes")
	ui.work_page.show_decisions(false)
	assert(text_of(ui.content.find_child("Decided_apr_w", true, false)).contains("Withdrawn"))
	ui.close_panel(false)
	sidecar.handle(JSON.stringify({"type": "approvals", "pending": before["pending"], "items": before["items"]}))

func check_reader() -> void:
	ui.show_approvals()
	ui.finish_transitions()
	(ui.content.find_child("ViewChange", true, false) as Button).pressed.emit()
	ui.finish_transitions()
	await frames(3)
	assert(ui.current_view == "artifact")
	assert(ui.scroll.vertical_scroll_mode == ScrollContainer.SCROLL_MODE_DISABLED, "The reader scrolls itself; the window doesn't.")
	var reader := ui.content.find_child("ArtifactBody", true, false) as CodeEdit
	assert(reader != null and not reader.editable and not reader.tab_input_mode)
	assert(reader.size.y >= 0.5 * ui.modal.size.y, "The reader fills the window.")
	var read_only := reader.get_theme_stylebox("read_only") as StyleBoxFlat
	assert(read_only != null and read_only.bg_color.a == 1.0, "The reader is opaque.")
	var tints := {}
	for line in reader.get_line_count():
		tints[reader.get_line(line)] = reader.get_line_background_color(line).a
	assert(tints["+new"] > 0.0 and tints["-old"] > 0.0 and tints["@@ -1 +1 @@"] > 0.0, "Changed rows are tinted.")
	assert(tints["+++ b/scripts/nordic/boardwalks.gd"] == 0.0 and tints["--- a/scripts/nordic/boardwalks.gd"] == 0.0, "File headers are not changes.")
	assert(text_of(ui.content).contains("2 files changed · +1 −1 · commit bbbbbbbb"))
	var index: Control = ui.content.find_child("FileIndex", true, false)
	assert(index != null and index.get_child_count() == 2 and index.get_child(1).disabled, "The baked scene is listed but has no text to jump to.")
	# Opened from a card in Work, ‹ goes back there.
	assert(ui.shell.back_button.visible)
	ui.shell.back_button.pressed.emit()
	assert(ui.current_view == "work", "‹ returns to where the change was opened from.")
	ui.close_panel(false)
	ui.show_artifact("run_k1", "run_k1-a1")
	assert(not ui.shell.back_button.visible, "No ‹ without somewhere to go back to.")
	ui.close_panel(false)

## The morning brief's row in the Phone section shows what the server keeps (a time set elsewhere too) and why a
## day's brief didn't go; a press is a request, and says so when it can't be sent.
func check_brief_row() -> void:
	var phone := {"type": "phone", "state": "paired", "detail": "", "sample": false, "bot": "@agora_test_bot", "problem": "",
		"pair_note": "", "settings": {"away_after_minutes": 10, "quiet_hours": null, "brief": {"on": true, "at": "06:30"}},
		"away": false, "quiet": false, "open": 0, "last": {}, "chat": {"name": "Owner", "paired_at": "2026-09-30T10:40:00+00:00"},
		"brief": {"on": true, "at": "06:30", "last_date": "2026-09-30", "skipped": "quiet"}}
	scene.sidecar.handle(JSON.stringify(phone))
	ui.show_about()
	ui.finish_transitions()
	await frames()
	var row: Control = ui.content.find_child("MorningBrief", true, false)
	assert(row != null, "The Phone section has a Morning brief row.")
	for segment in ["BriefOff", "Brief0630", "Brief0700", "Brief0800", "Brief0900"]:
		assert(row.find_child(segment, true, false) is Button, segment)
	assert((row.find_child("Brief0630", true, false) as Button).button_pressed, "A time set elsewhere is shown, chosen.")
	assert(ui.content.find_child("BriefNote", true, false).text.contains("quiet hours lasted past its time"))
	(row.find_child("Brief0900", true, false) as Button).pressed.emit()
	assert(ui.last_toast.begins_with("Not saved"), "Offline, a press says it wasn't saved.")
	phone["settings"]["brief"] = {"on": false, "at": "08:00"}
	phone["brief"] = {"on": false, "at": "08:00", "last_date": "2026-09-30", "skipped": ""}
	scene.sidecar.handle(JSON.stringify(phone))
	await frames()
	row = ui.content.find_child("MorningBrief", true, false)
	assert((row.find_child("BriefOff", true, false) as Button).button_pressed and row.find_child("Brief0630", true, false) == null,
		"Off, with the preset times only.")
	assert(ui.content.find_child("BriefNote", true, false).text.contains("Last sent on 2026-09-30"))
	ui.close_panel(false)

func check_pictures() -> void:
	# Pictures are read only from the run's own folder under AGORA_HOME.
	var home := OS.get_environment("AGORA_HOME")
	var scratch := OS.get_user_data_dir().path_join("pages_pictures")
	OS.set_environment("AGORA_HOME", scratch)
	DirAccess.make_dir_recursive_absolute(scratch.path_join("runs/run_k1/review"))
	var photo := Image.create(16, 10, false, Image.FORMAT_RGB8)
	photo.fill(Color("c08040"))
	for name in ["before_0", "after_0", "after_1"]:
		photo.save_jpg(scratch.path_join("runs/run_k1/review/%s.jpg" % name))
	photo.save_jpg(scratch.path_join("secret.jpg"))
	ui.show_approvals()
	ui.finish_transitions()
	(ui.content.find_child("ViewPictures", true, false) as Button).pressed.emit()
	ui.finish_transitions()
	await frames(3)
	var shown: Array = ui.content.find_children("Picture", "TextureRect", true, false)
	assert(shown.size() == 3, "Three of the four pictures load; the path outside the run's folder does not.")
	var text := text_of(ui.content)
	assert(text.contains("Jetty viewpoint") and text.contains("Camera at 0.5,1.7,11 looking at 0,1,-2") and text.contains("No picture"))
	var first: TextureRect = shown[0]
	var compact_width := first.size.x
	assert(absf(first.size.y - compact_width * 10.0 / 16.0) <= 1.5, "A picture is as tall as its aspect needs.")
	assert(compact_width >= 0.4 * ui.content.size.x, "A picture fills half the column.")
	ui.toggle_focus()
	ui.finish_transitions()
	await frames(3)
	assert(first.size.x > compact_width + 100.0, "Pictures grow in Expand.")
	ui.toggle_focus()
	OS.set_environment("AGORA_HOME", home)
	ui.close_panel(false)

## Docked windows fit their page from the top; long pages use the room there is; Expand keeps prose to a
## measure but lets readers use the whole width.
func check_fit() -> void:
	root.size = Vector2i(1920, 1200)
	await frames()
	ui.show_directory()
	ui.finish_transitions()
	await frames(2)
	var rect: Rect2 = ui.modal.get_global_rect()
	assert(rect.size.y < 1200 - 40, "The directory's window fits its page: %s" % rect)
	assert(rect.size.y >= 240 and rect.end.y <= 1200 - 20)
	assert(is_equal_approx(rect.position.y, 20.0), "A fitted window hangs from the top margin, where every title sits.")
	assert(not ui.scroll.get_v_scroll_bar().visible, "A fitted page does not scroll.")
	ui.show_approvals()
	ui.finish_transitions()
	await frames(2)
	ui.finish_transitions()
	assert(is_equal_approx(ui.modal.size.y, 1200 - 40), "A long page takes all the room there is (the ornament moved aside) and scrolls.")
	# Expand: prose keeps its measure, readers take the whole width, and the glass grows thicker.
	ui.show_charter()
	ui.toggle_focus()
	ui.finish_transitions()
	await frames(3)
	assert(ui.content.size.x <= 760.5 and ui.content.size.x >= 700, "Prose keeps a readable measure in Expand: %s" % ui.content.size.x)
	var glass: ColorRect = ui.root.get_node("InspectionPanelGlass")
	assert(glass.material.get_shader_parameter("refraction") == GlassSurface.THICK_REFRACTION, "Expanded glass is thicker.")
	ui.show_artifact("run_k1", "run_k1-a1")
	ui.finish_transitions()
	await frames(3)
	assert(ui.content.size.x > 1400, "A reader uses the whole width in Expand.")
	ui.toggle_focus()
	ui.finish_transitions()
	assert(glass.material.get_shader_parameter("refraction") == GlassSurface.PANEL["refraction"])
	ui.close_panel(false)
	root.size = Vector2i(1440, 900)
	await frames()

## Waits, a frame at a time, until `condition` holds (at most `seconds`); returns whether it did.
func wait_until(condition: Callable, seconds: float = 2.0) -> bool:
	var deadline := Time.get_ticks_msec() + int(seconds * 1000.0)
	while not condition.call():
		if Time.get_ticks_msec() > deadline:
			return false
		await process_frame
	return true

## Opening materializes and grows the window; moving between pages never materializes it again; closing
## shrinks it away; Reduce Motion only fades. States in between are sampled every frame, so a slow
## machine can't make the checks flaky.
func check_motion() -> void:
	var glass: ColorRect = ui.root.get_node("InspectionPanelGlass")
	Motion.forced = 0
	ui.show_directory()
	assert(glass.materialize == 0.0 and ui.modal.scale.x < 1.0, "A window opens from nothing.")
	var between := {"seen": false}
	var opened: bool = await wait_until(func():
		if glass.materialize > 0.0 and glass.materialize < 1.0 and ui.modal.scale.x > 0.96 and ui.modal.scale.x < 1.0:
			between["seen"] = true
		return glass.materialize == 1.0 and ui.modal.scale == Vector2.ONE and ui.shell.window.modulate.a == 1.0)
	assert(between["seen"], "It condenses and grows.")
	assert(opened, "It comes to rest fully formed.")
	var height: float = ui.modal.size.y
	(ui.shell.header_slot().find_child("TabCharter", true, false) as Button).pressed.emit()
	assert(glass.materialize == 1.0 and ui.content.modulate.a < 1.0, "Another page fades in; the glass stays formed.")
	# The old page fades out over it, outside the page: it can't be found, clicked or focused there.
	var outgoing: Control = ui.modal.find_child("OutgoingPage", true, false)
	assert(outgoing != null and not ui.scroll.is_ancestor_of(outgoing), "The old page fades out outside the new one.")
	var old_row := outgoing.find_child("Open_builder", true, false) as Button
	assert(old_row != null and old_row.focus_mode == Control.FOCUS_NONE and old_row.mouse_filter == Control.MOUSE_FILTER_IGNORE)
	assert(ui.content.find_child("Open_builder", true, false) == null)
	var settled: bool = await wait_until(func(): return ui.content.modulate.a == 1.0 and ui.shell.rect_tween == null and ui.modal.size.y > height + 1.0)
	assert(settled, "The window grew to the longer page as it faded in.")
	assert(not is_instance_valid(outgoing) or not outgoing.is_inside_tree(), "The old page is gone once it has faded.")
	ui.show_contractor("builder")
	assert(ui.modal.pivot_offset_ratio == Vector2(1.0, 0.5), "The docked window grows out of the right edge.")
	ui.close_panel()
	between["seen"] = false
	var closed: bool = await wait_until(func():
		if ui.modal.visible and ui.modal.scale.x < 1.0:
			between["seen"] = true
		return not ui.modal.visible)
	assert(between["seen"] and closed, "Closing shrinks the window as it goes.")
	assert(ui.modal.scale == Vector2.ONE)
	# Reduce Motion: no scale, no materializing, no moving; only fades.
	Motion.forced = 1
	ui.show_directory()
	assert(ui.modal.scale == Vector2.ONE and glass.materialize == 1.0, "Reduce Motion neither grows nor materializes.")
	await frames(2)
	ui.toggle_focus()
	var viewport := root.get_visible_rect().size
	assert(is_equal_approx(ui.modal.size.x, viewport.x - 48.0), "Reduce Motion expands at once.")
	ui.toggle_focus()
	ui.close_panel(false)
	Motion.forced = -1

## The Genesis section on About shows the server's `genesis` report: today's spend against the caps, the caps as
## segmented buttons named in cents, a cap set elsewhere as its own choice; a press that can't go says so and the
## buttons go back to what the server said. Before any report: Not connected.
func check_genesis_section() -> void:
	var sidecar = scene.sidecar
	sidecar.genesis = {}
	ui.show_about()
	ui.finish_transitions()
	var section: Control = ui.content.find_child("Genesis", true, false)
	assert(section != null and section.find_child("GenesisOffline", true, false) != null and text_of(section).contains("Not connected"),
		"Without a report the section says Not connected.")
	assert(text_of(section).contains("not when it starts"), "It says there is no note at the start, and why.")
	sidecar.handle(JSON.stringify({"type": "genesis", "date": Time.get_date_string_from_system(), "caps": {"oversight": 1.0, "phone_chat": 7.5},
		"spent": {"oversight": 0.06, "phone_chat": 0.42}, "left": {"oversight": 0.94, "phone_chat": 7.08},
		"by_purpose": {"checkins": {"usd": 0.04, "calls": 3}, "triage": {"usd": 0.02, "calls": 1}, "phone_chat": {"usd": 0.42, "calls": 5}}}))
	await frames()
	section = ui.content.find_child("Genesis", true, false)
	var today: Label = section.find_child("OversightToday", true, false)
	assert(today.text == "Check-ins and questions today: $0.06 of $1.00 (4 calls)", today.text)
	assert((section.find_child("PhoneChatToday", true, false) as Label).text == "Texts with Genesis today: $0.42 of $7.50 (5 replies)")
	var report: Dictionary = sidecar.genesis.duplicate(true)
	report["date"] = "2000-01-01"  # a world left open past midnight, before the server's new-day report
	sidecar.handle(JSON.stringify(report))
	await frames()
	section = ui.content.find_child("Genesis", true, false)
	assert((section.find_child("PhoneChatToday", true, false) as Label).text == "Texts with Genesis on 2000-01-01: $0.42 of $7.50 (5 replies)",
		"Yesterday's spend is not shown as today's.")
	report["date"] = Time.get_date_string_from_system()
	sidecar.handle(JSON.stringify(report))
	await frames()
	section = ui.content.find_child("Genesis", true, false)
	for name in ["Oversight0", "Oversight50", "Oversight100", "Oversight200", "Oversight500", "PhoneChat0", "PhoneChat100",
			"PhoneChat300", "PhoneChat500", "PhoneChat750", "PhoneChat1000"]:
		assert(section.find_child(name, true, false) is Button, name)
	assert((section.find_child("Oversight100", true, false) as Button).button_pressed, "The cap the server has is the one shown.")
	assert((section.find_child("PhoneChat750", true, false) as Button).button_pressed, "A cap set elsewhere is its own choice.")
	assert((section.find_child("Oversight0", true, false) as Button).text == "Off" and (section.find_child("Oversight50", true, false) as Button).text == "$0.50")
	(section.find_child("Oversight50", true, false) as Button).pressed.emit()
	assert(ui.last_toast == "Not saved: the Hyprtown server is offline.", ui.last_toast)
	await frames()
	section = ui.content.find_child("Genesis", true, false)
	assert((section.find_child("Oversight100", true, false) as Button).button_pressed, "The buttons show the server's caps, not the press.")
	ui.close_panel(false)
	await check_builder_section()
	await check_sec_contact_section()

## The SEC EDGAR section on About shows the server's `sec_contact` report: Not connected before one, the email the
## server keeps, Save sending exactly what the owner typed, and a refused address's notice shown.
func check_sec_contact_section() -> void:
	var sidecar = scene.sidecar
	sidecar.sec_contact_known = false
	ui.show_about()
	ui.finish_transitions()
	var section: Control = ui.content.find_child("SecContact", true, false)
	assert(section != null and section.find_child("SecContactOffline", true, false) != null, "Before a report: Not connected.")
	sidecar.handle(JSON.stringify({"type": "sec_contact", "value": ""}))
	await frames()
	section = ui.content.find_child("SecContact", true, false)
	assert(text_of(section).contains("No SEC contact email yet"), text_of(section))
	sidecar.outbox = []
	(section.find_child("SecContactField", true, false) as LineEdit).text = "owner@example.com"
	(section.find_child("SaveSecContact", true, false) as Button).pressed.emit()
	assert(sidecar.outbox == [{"type": "sec_contact", "value": "owner@example.com"}], str(sidecar.outbox))
	sidecar.outbox = null
	sidecar.handle(JSON.stringify({"type": "sec_contact", "value": "owner@example.com"}))
	await frames()
	assert(text_of(ui.content.find_child("SecContact", true, false)).contains("SEC contact email: owner@example.com"), "It follows the server.")
	sidecar.handle(JSON.stringify({"type": "sec_contact", "value": "owner@example.com", "notice": "That isn't an email address."}))
	await frames()
	assert(ui.last_toast == "That isn't an email address.", "A refused save says why: " + ui.last_toast)
	ui.close_panel(false)

## The Builder section on About shows the server's `builder` report: which engine runs its tasks and why, the
## engine and caps as the server has them, today's Claude Code runs, and a subscription limit with the way out.
func check_builder_section() -> void:
	var sidecar = scene.sidecar
	sidecar.builder = {}
	ui.show_about()
	ui.finish_transitions()
	var section: Control = ui.content.find_child("Builder", true, false)
	assert(section != null and section.find_child("BuilderOffline", true, false) != null, "Without a report: Not connected.")
	sidecar.handle(JSON.stringify({"type": "builder", "engine": "claude_code", "chosen": "", "date": Time.get_date_string_from_system(),
		"cli": {"state": "ready"}, "note": "Claude Code 2.1.289 is signed in with your Claude subscription (Max plan).",
		"caps": {"max_turns": 80, "max_minutes": 45, "daily_runs": 6}, "runs_today": 2,
		"limit": {"at": "2026-10-08T20:00:00+00:00", "detail": "Your Claude subscription's usage limit was reached, so Builder stopped."}}))
	await frames()
	section = ui.content.find_child("Builder", true, false)
	assert(text_of(section).contains("signed in with your Claude subscription"), text_of(section))
	assert((section.find_child("BuilderToday", true, false) as Label).text == "Claude Code runs today: 2 of 6")
	assert((section.find_child("EngineAuto", true, false) as Button).button_pressed, "No choice made: Automatic.")
	assert((section.find_child("Turns80", true, false) as Button).button_pressed and section.find_child("Runs0", true, false) == null)
	assert((section.find_child("RunsSetIn", true, false) as Label).text.contains("Permissions page"), "Runs a day are set in one place, not here.")
	assert(text_of(section.find_child("BuilderLimit", true, false)).contains("usage limit was reached"))
	(section.find_child("UseApi", true, false) as Button).pressed.emit()
	assert(ui.last_toast == "Not saved: the Hyprtown server is offline.", ui.last_toast)
	ui.close_panel(false)

## The Phone section on About follows the server's reports: how to set a bot up before one is found, the code while
## pairing, who is paired and the settings once paired. A decision made on the phone says so, in a toast and in
## the history.
func check_phone() -> void:
	var sidecar = scene.sidecar
	var phone := {"type": "phone", "state": "unpaired", "detail": "", "sample": false, "bot": "", "problem": "",
		"pair_note": "", "settings": {"away_after_minutes": 10, "quiet_hours": null}, "away": false, "quiet": false,
		"open": 0, "last": {}}
	sidecar.handle(JSON.stringify(phone))
	ui.show_about()
	ui.finish_transitions()
	var section: Control = ui.content.find_child("Phone", true, false)
	assert(section != null, "About has a Phone section.")
	assert(text_of(section).contains("Not paired") and text_of(section).contains("security add-generic-password -s agora-telegram-bot"),
		"Before a bot is found, the section says how to set one up.")
	var pair := section.find_child("PairPhone", true, false) as Button
	pair.pressed.emit()
	assert(ui.last_toast.begins_with("Not sent") and not pair.disabled, "A request that couldn't go says so.")
	phone.merge({"state": "pairing", "bot": "@agora_test_bot", "pairing": {"code": "K7M-Q4X",
		"expires_at": "2026-09-30T10:52:00+00:00", "tries_left": 5}}, true)
	sidecar.handle(JSON.stringify(phone))
	await frames()
	section = ui.content.find_child("Phone", true, false)
	assert(text_of(section.find_child("PairingCode", true, false)).contains("K7M-Q4X"), "The code, large.")
	assert(text_of(section).contains("/pair K7M-Q4X") and text_of(section).contains("@agora_test_bot"), "The steps name the bot and the exact message.")
	# With decisions outside the game (sidecar outside.py) the code never comes to the world: the page says where it is.
	phone["pairing"]["code"] = ""
	sidecar.handle(JSON.stringify(phone))
	await frames()
	section = ui.content.find_child("Phone", true, false)
	assert(section.find_child("PairingCode", true, false) == null and text_of(section).contains("The code is on your desktop"))
	phone.erase("pairing")
	phone.merge({"state": "paired", "chat": {"name": "Owner", "paired_at": "2026-09-30T10:40:00+00:00"}, "open": 1,
		"last": {"at": "2026-09-30T10:52:00+00:00", "text": "Builder: Start work: Warmer lamps"}}, true)
	sidecar.handle(JSON.stringify(phone))
	await frames()
	section = ui.content.find_child("Phone", true, false)
	var text := text_of(section)
	assert(text.contains("Paired with Owner on Telegram") and text.contains("Builder: Start work: Warmer lamps"))
	assert(section.find_child("SendTest", true, false) is Button and section.find_child("Unpair", true, false) is Button)
	assert((section.find_child("Away10", true, false) as Button).button_pressed and (section.find_child("Quiet0", true, false) as Button).button_pressed,
		"The settings show what the server has.")
	# Texting Genesis: today's spend against its cap, and the window while the user texts (phone_chat.py).
	phone["texting"] = {"on": true, "cap_usd": 3.0, "spent_usd": 0.42, "active_until": "2026-09-30T11:12:00+00:00", "waiting": 1}
	sidecar.handle(JSON.stringify(phone))
	await frames()
	var texting := (ui.content.find_child("Texting", true, false) as Label).text
	assert(texting.contains("Texts with Genesis today: $0.42 of $3.00.") and texting.contains("Answering your text")
		and texting.contains("You're texting"), texting)
	phone["texting"] = {"on": false, "cap_usd": 0.0, "spent_usd": 0.0, "active_until": null, "waiting": 0}
	sidecar.handle(JSON.stringify(phone))
	await frames()
	assert((ui.content.find_child("Texting", true, false) as Label).text.begins_with("Texts with Genesis: off"), "A cap of 0 turns texting off.")
	ui.close_panel(false)
	# What the server reports on connecting is the baseline; a decision after it is news.
	var items: Array = sidecar.approvals["items"].duplicate(true)
	sidecar.handle(JSON.stringify({"type": "approvals", "pending": 3, "items": items}))
	items.push_front({"id": "apr_p", "kind": "task.start", "requested_by": "builder", "status": "approved",
		"requested_at": "2026-09-30T10:30:00+00:00", "decided_at": "2026-09-30T10:42:00+00:00", "decided_by": "you (phone)",
		"summary": "Start work: Warmer lamps", "payload": {}})
	sidecar.handle(JSON.stringify({"type": "approvals", "pending": 3, "items": items}))
	assert(ui.last_toast == "Approved from your phone: Start work: Warmer lamps", ui.last_toast)
	ui.work_page.show_decisions()
	ui.finish_transitions()
	assert(text_of(ui.content.find_child("Decided_apr_p", true, false)).contains("Approved from your phone"))
	ui.close_panel(false)
