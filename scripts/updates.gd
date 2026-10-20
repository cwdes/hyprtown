extends Node
## Merged changes come into the running world by themselves; the world stays open.
##
## What loads, and when (this node, the world's "Updates"):
## - Only a real task run whose merge the user approved and whose merged world the Agora server baked: its run events
##   say merge.status "merged", baking false, baked true. Nothing a contractor made loads before its merge, and a
##   merge whose world did not bake loads nothing (its Work card says why and offers to rebuild the world).
## - A run this world saw on its way there loads with no button. One merged before this world loaded is already in
##   it, unless the baked scene on disk is newer than the one running.
## - Someone typing (an editable text field has the keyboard) or waiting on a reply is not interrupted: the load waits
##   until they stop, and offers "Load now". Otherwise a short line says "Builder's change is in — loading it…", the
##   world pauses a moment and comes back around the player, and Genesis (or a toast) says it is in.
## - What gets loaded is whatever the game runs that differs on disk from what it loaded: scripts (.gd), shaders
##   (.gdshader, .gdshaderinc), other resources it still holds, and the baked world. After a merge that is the merged
##   commit (merges need a clean working copy, and tasks work in their own worktrees, never in this checkout).
##
## The world (scenes/nordic.tscn) loads again from its baked scene (scenes/nordic_environment.scn). It used to wait for
## its next start, so a merged change never showed until the owner quit by hand (DECISIONS 162).
##
## Each step is said in the game's log as "Updates: …", so a change that didn't show can be traced.
##
## How it loads in place (Godot 4.7, a game run from the project folder):
## - Every script the game has loaded stays cached for good (GDScriptCache), so a changed one is only picked up if the
##   cached script itself changes: its source is read again and GDScript.reload() compiles it into the same object, so
##   every preload and const that holds it runs the new code. A loaded script that preloads a changed one is
##   recompiled after it (constants are folded into the scripts that use them). Each is first compiled on a scratch
##   copy. One that does not compile even in a fresh Godot is broken: the world keeps running without it and says so,
##   rather than restart into it.
## - Reloading frees a script's compiled functions, so none of them may be running: a copy of this node under the
##   tree's root (the driver) frees the world first, so no instance is left and statics start afresh as in a new
##   game, reloads the scripts, gives shaders still in use their new code, reads the baked world again and loads the
##   world, all in one frame, so no frame is drawn without it. The world's own shaders and resources were freed with
##   it and load from disk.
## - What the player had (where they stood and looked, Genesis' mode, where the residents were, the open page and its
##   drafts, what was already announced or delivered) waits on the tree's root meanwhile, not in a static of a script
##   that may be reloaded. The connection to the Agora server lives on: the driver hands
##   it to the new world, which replays what it last heard, so nothing flashes offline or is announced twice. Then it
##   renews itself (sidecar_client.gd renew()): the server greets a fresh connection, which takes over, so what only a
##   greeting carries reaches the new world too. On 2026-10-13 the replay alone left the council's record out: the
##   Council page waited for it for good and the council never came to its table.
## - When it can't load in place (a script compiles only in a fresh start, declares a class_name, or is this file; an
##   error while the world loads again), the game restarts instead, into the same place (--carry, a file with that
##   state), and says why.
##
## The baked world also says what it was built from (a stamp tools/bake_environment.gd saves in it: the sha256 of
## every script it ran, the seed and the tool). When the files on disk no longer match (another branch checked out,
## a merge whose world did not bake), the world offers once to rebuild itself; only a click runs the bake, as a
## headless Godot on this checkout exactly as by hand, and the result loads in place.
## The world's scene and its baked world (scene_path, environment_path).
const SCENE := "res://scenes/nordic.tscn"
const ENVIRONMENT := "res://scenes/nordic_environment.scn"
const SELF := "res://scripts/updates.gd"
const CONNECTION := "res://scripts/sidecar_client.gd"
const BAKE := "tools/bake_environment.gd"
## The tree root's meta that carries the player's state across a load, and the mark that a --carry was read.
const CARRY := &"agora_carry"
const CARRY_USED := &"agora_carry_used"
## Where a restart finds that state.
const CARRY_FILE := "user://carry.json"
## The driver's name under the tree's root.
const DRIVER := "AgoraReload"
## Folders whose loaded scripts, shaders and resources a change can touch; the rest is art, docs, tools and the
## Agora server, which the game never loads as code.
const SCAN := ["res://scripts", "res://shaders", "res://scenes"]
## Seconds without typing before a waiting change loads, and how long its line shows before the world pauses.
const SETTLE := 0.8
const CUE := 1.2
## Frames the new world is watched for errors; frames it draws under the last frame of the old one (a body is
## skinned only on its second), and how long that cover takes to fade.
const WATCH_FRAMES := 20
const COVER_FRAMES := 3
const COVER_FADE := 0.3
## The Agora server's bake of a merge gives up after 240 s: "building the world" for longer than this has stopped.
const BAKE_LIMIT := 360

## Collects the errors raised while scripts compile and the world loads again: script and shader errors, and engine
## errors raised under script code. Warnings and the engine's own chatter are left alone; with `world_only`, so is
## anything not raised by the world's own scripts and shaders (a tool or test driving it).
class Catcher extends Logger:
	var mutex := Mutex.new()
	var errors := PackedStringArray()
	var world_only := false

	func _log_error(_function: String, file: String, line: int, code: String, rationale: String, _editor_notify: bool,
			error_type: int, script_backtraces: Array[ScriptBacktrace]) -> void:
		if error_type == ERROR_TYPE_WARNING or (error_type == ERROR_TYPE_ERROR and script_backtraces.is_empty()):
			return
		if world_only:
			var origin := file
			if not script_backtraces.is_empty() and script_backtraces[0].get_frame_count() > 0:
				origin = script_backtraces[0].get_frame_file(0)
			if not (origin.begins_with("res://scripts/") or origin.begins_with("res://shaders/") or origin.begins_with("res://scenes/")):
				return
		var text := code if rationale == "" else "%s %s" % [code, rationale]
		# Asked of a script something outside the world still uses; it is then reloaded keeping its instances.
		if text.contains("Cannot reload script while instances exist"):
			return
		if file != "" and not file.begins_with("gdscript://") and file != "built-in":
			text += " (%s:%d)" % [file.trim_prefix("res://"), line]
		mutex.lock()
		errors.append(text.strip_edges())
		mutex.unlock()

	func first() -> String:
		mutex.lock()
		var text := errors[0] if not errors.is_empty() else ""
		mutex.unlock()
		return text

var world: Node3D
## This world's scene and its baked world.
var scene_path := SCENE
var environment_path := ENVIRONMENT
## Why changes don't load here, as last said in the log ("" while they do).
var said_inactive := ""
## Run id -> true: said in the log to be merged without a baked world.
var unbaked_said := {}
## Run id -> true: loaded into this world, or merged before it loaded.
var applied := {}
## Run id -> true: seen before its merged world was baked.
var seen := {}
## Run id -> its snapshot: merged and baked, waiting to load. The id "rebuild" is the world rebuilt here.
var waiting := {}
## Run id -> why its change was not loaded: it does not compile.
var broken := {}
## Run id -> true: it was being baked when the connection dropped.
var baking_at_drop := {}
## Seconds the user has not been typing, and of the loading line still to show (-1 while there is none).
var quiet := 0.0
var cue_left := -1.0
## "Load now" was offered for what is waiting.
var offered := false
## The last load was asked for by hand: it loads even if nothing on disk changed.
var forced := false
## The baked scene's modification time when this world loaded it, and when it loaded (unix seconds).
var scene_time := 0
var loaded_at := 0.0
## The stale inputs a rebuild was last offered for, so the offer is made once.
var stale_offered := ""
## The rebuild running in the background ({thread}), or empty.
var rebuilding := {}
## The last merge of GitHub's changes this world has heard of (publish.py's `last`), "" before the first report.
var synced := ""
var repo_heard := false

# ---- the driver: a copy of this node under the tree's root, for one load ----------------------------------------
var driving := false
var plan := PackedStringArray()
## What the load is for ({what, runs}), shown when it is done.
var result := {}
var carry := {}
var connection: Node
var catcher: Catcher
var frames := 0
var environment: Resource
## The last frame of the old world, over everything until the new one has drawn itself.
var cover: TextureRect
var cover_tween: Tween

func setup(owner_world: Node3D, from: Dictionary) -> void:
	world = owner_world
	var kept: Dictionary = from.get("updates", {})
	applied = kept.get("applied", {})
	seen = kept.get("seen", {})
	stale_offered = str(kept.get("stale_offered", ""))
	scene_time = FileAccess.get_modified_time(environment_path)
	loaded_at = Time.get_unix_time_from_system()
	world.sidecar.run_changed.connect(on_run)
	world.sidecar.state_changed.connect(on_state)
	world.sidecar.repo_changed.connect(on_repo)

# ---- what is on its way, and what has arrived --------------------------------------------------------------------

## A run's latest snapshot. Only a merged task whose world is baked ever loads.
func on_run(run: Dictionary) -> void:
	if run.get("source") != "task":
		return
	var id := str(run.get("id", ""))
	var merge: Dictionary = run.get("merge", {})
	var status := str(merge.get("status", ""))
	# A change merged on its own and then undone (the sidecar's automerge.py) loads as a merge does: the world without it.
	if status == "undone":
		id += ":undo"
	if merge.is_empty() or (status in ["merged", "undone"] and merge.get("baking", false)):
		# Still to be reviewed or decided, or merged (or undone) and being baked.
		seen[id] = true
		if bake_stopped(run):
			offer_rebuild()
		return
	if status not in ["merged", "undone"]:
		return
	if not merge.get("baked", false):
		# Merged, but the Agora server did not build its world: the files on disk are ahead of the world.
		if not applied.has(id) and not unbaked_said.has(id):
			unbaked_said[id] = true
			note("%s merged, but its world wasn't baked: nothing loads (the world offers to rebuild)" % id)
		offer_rebuild()
		return
	if applied.has(id) or waiting.has(id):
		return
	if seen.has(id) or newer_on_disk():
		waiting[id] = run
		quiet = 0.0
		offered = false
		var why := inactive_reason()
		note("%s merged and baked; it loads into the world once nobody is typing%s" % [id,
			"" if why == "" else " (but %s)" % why])
	else:
		applied[id] = true
	# The Work card offers what fits: loading now, or the change being in.
	world.ui.contractor_page.on_run(run)

## Losing the connection while a merged world is being baked: if the run still says so once it is back, the server
## that was baking stopped (on this machine the connection only drops when the server does).
func on_state(state: String, _detail: String) -> void:
	if state == "ready":
		return
	for run in world.sidecar.runs.values():
		if run.get("merge", {}).get("baking", false):
			baking_at_drop[str(run.get("id", ""))] = true

## GitHub's changes merged into the checked-out branch (publish.py) change the world's code without a run to load:
## a new one offers the rebuild, as changed code does. The first report after connecting is only where things stand.
func on_repo(repo: Dictionary) -> void:
	if repo.is_empty():
		repo_heard = false  # the connection closed: the next report is where things stand again
		return
	var last = repo.get("last")
	var key := ""
	if last is Dictionary and last.get("action", "") == "sync" and last.get("state", "") == "done":
		key = "%s@%s" % [last.get("id", ""), last.get("finished_at", last.get("at", ""))]
	var news := repo_heard and key != "" and key != synced
	repo_heard = true
	if key != "":
		synced = key
	if news:
		offer_rebuild()

## A merged run still "building the world with it" whose bake has stopped: it was baking when the connection dropped
## and still says so now it is back, or it has said so for longer than a bake can take.
func bake_stopped(run: Dictionary) -> bool:
	if not run.get("merge", {}).get("baking", false):
		return false
	if baking_at_drop.has(str(run.get("id", ""))) and world.sidecar.is_ready():
		return true
	var at := str(run.get("updated_at", ""))
	return at.length() >= 19 and Time.get_unix_time_from_system() - Time.get_unix_time_from_datetime_string(at.left(19)) > BAKE_LIMIT

## What a merged run's Work card offers: "building" (the server is baking its world), "stopped" (that bake stopped),
## "unbaked" (merged without a baked world), "waiting" (loading soon), "broken" (it does not compile here), "in" (in
## this world), "merged" (merged and baked before; loading it again is up to the user), or "" (not merged).
func card_state(run: Dictionary) -> String:
	var id := str(run.get("id", ""))
	var merge: Dictionary = run.get("merge", {})
	if merge.get("status", "") != "merged":
		return ""
	if waiting.has(id):
		return "waiting"
	if broken.has(id):
		return "broken"
	if applied.has(id):
		return "in"
	if merge.get("baking", false):
		return "stopped" if bake_stopped(run) else "building"
	return "merged" if merge.get("baked", false) else "unbaked"

## The baked scene on disk is newer than the one this world loaded.
func newer_on_disk() -> bool:
	return FileAccess.get_modified_time(environment_path) > scene_time

## Changes load only into the game itself (either world): not into a test or tool that loads the world on its own, a
## capture, or a preview window (a sandboxed copy with no server).
func active() -> bool:
	return inactive_reason() == ""

## Why changes don't load into this world, or "".
func inactive_reason() -> String:
	var options: Dictionary = world.launch_options()
	if world != get_tree().current_scene:
		return "this world isn't the game's running scene"
	if not world.sidecar.enabled:
		return "this world has no Hyprtown server"
	if options.has("capture") or options.has("preview"):
		return "this is a capture or a preview"
	return ""

## A step of loading a change, in the game's log.
static func note(text: String) -> void:
	print("Updates: " + text)

## Typing (an editable text field has the keyboard), or waiting on a contractor's reply.
func busy() -> bool:
	var focused := get_viewport().gui_get_focus_owner()
	if (focused is LineEdit and (focused as LineEdit).editable) or (focused is TextEdit and (focused as TextEdit).editable):
		return true
	return world.ui.pending_request != ""

func _process(delta: float) -> void:
	if driving:
		drive()
		return
	if not rebuilding.is_empty():
		check_rebuild()
	if cue_left >= 0.0:
		cue_left -= delta
		if cue_left < 0.0:
			begin()
		return
	if waiting.is_empty():
		return
	var why := inactive_reason()
	if why != said_inactive:
		said_inactive = why
		if why != "":
			note("%s waits: %s" % [", ".join(waiting.keys()), why])
	if why != "":
		return
	if busy():
		quiet = 0.0
		if not offered:
			offered = true
			note("%s waits until you're done typing or the reply comes (\"Load now\" offered)" % ", ".join(waiting.keys()))
			world.ui.toast("%s. It loads when you're done typing." % phrase("ready"), "Load now", load_now)
		return
	quiet += delta
	if quiet >= SETTLE:
		start()

## The window came back to the front: the code on disk may have changed meanwhile (another branch checked out).
func _notification(what: int) -> void:
	if what == NOTIFICATION_APPLICATION_FOCUS_IN and world != null and not driving:
		offer_rebuild()

## "Load now" (a toast, or the Work card): what is waiting loads without waiting; `run`'s change loads again.
func load_now(run: Dictionary = {}) -> void:
	if not active():
		world.ui.toast("Only the game itself loads changes.")
		return
	if not run.is_empty():
		var id := str(run.get("id", ""))
		broken.erase(id)
		waiting[id] = run
	forced = true
	start()

## The loading line, then (after CUE seconds) the load. Not while the world is being rebuilt here: its result comes
## in the same load.
func start() -> void:
	if cue_left >= 0.0 or not rebuilding.is_empty() or get_tree().root.has_node(DRIVER):
		return
	cue_left = CUE
	note("loading %s into the world: \"%s…\"" % [", ".join(waiting.keys()), phrase("loading")])
	world.ui.toast("%s…" % phrase("loading"), "", Callable(), CUE + 4.0)
	# The baked world is read on a thread meanwhile, as new objects that share nothing with the running world, so the
	# pause is shorter. The driver takes it; a load that doesn't go ahead lets it go.
	ResourceLoader.load_threaded_request(environment_path, "", true, ResourceLoader.CACHE_MODE_IGNORE)

## The baked world read for a load that isn't going ahead.
func drop_environment() -> void:
	if ResourceLoader.load_threaded_get_status(environment_path) != ResourceLoader.THREAD_LOAD_INVALID_RESOURCE:
		ResourceLoader.load_threaded_get(environment_path)

## What is waiting, in words: "Builder's change", "Builder's changes", "The changes" (from several contractors),
## or the world rebuilt here.
func what() -> String:
	var names := {}
	for id in waiting:
		if id == "rebuild":
			continue
		var who := str(waiting[id].get("contractor_id", ""))
		names[str(world.contractor_record(who).get("name", who.capitalize()))] = true
	if names.is_empty():
		return "The rebuilt world" if waiting.has("rebuild") else "The change"
	var runs := waiting.size() - (1 if waiting.has("rebuild") else 0)
	if names.size() > 1 or names.keys()[0] == "":
		return "The changes"
	return "%s's change%s" % [names.keys()[0], "s" if runs > 1 else ""]

## The loading lines: "ready" (while the user types), "loading", and (after) "in".
func phrase(moment: String) -> String:
	var change := what()
	var plural := change.ends_with("s")
	if change == "The rebuilt world":
		return {"ready": "The world is rebuilt", "loading": "The world is rebuilt — loading it",
			"in": "The world is rebuilt from your code."}[moment]
	return {"ready": "%s %s in" % [change, "are" if plural else "is"],
		"loading": "%s %s in — loading %s" % [change, "are" if plural else "is", "them" if plural else "it"],
		"in": "%s %s in your world now." % [change, "are" if plural else "is"]}[moment]

## Works out what to load and compiles the changed scripts on scratch copies, then hands the load to a driver outside
## the world; restarts when something compiles only in a fresh start; keeps running when the code is broken.
func begin() -> void:
	var order := reload_plan()
	var loading := {"in": phrase("in"), "what": what(), "runs": waiting.keys()}
	var was_forced := forced
	forced = false
	if order.is_empty() and not newer_on_disk() and not was_forced:
		# Nothing this world runs changed on disk (merged into another checkout than the one it runs from): nothing to
		# load, and it is not claimed to be in. The Work card can still load the world again by hand.
		drop_environment()
		cue_left = -1.0
		var change := what()
		note("nothing the world runs changed on disk: nothing to load")
		world.ui.toast("%s %s merged, but none of the files this world runs from changed, so there's nothing to load here."
			% [change, "are" if change.ends_with("s") else "is"], "", Callable(), 10.0)
		waiting.clear()
		return
	var failed := probe(order)
	if not failed.is_empty():
		var fresh := fresh_errors(failed[0])
		if fresh != "":
			drop_environment()
			keep_running("%s doesn't compile (%s)" % [failed[0].trim_prefix("res://"), fresh])
			return
		restart_with(loading, "%s compiles only in a fresh start (%s)" % [failed[0].trim_prefix("res://"), failed[1]])
		return
	var reason := refusal(order)
	if reason != "":
		restart_with(loading, reason)
		return
	var names := PackedStringArray()
	for path in order:
		names.append(path.trim_prefix("res://"))
	note("reloading %s in place%s" % [environment_path.trim_prefix("res://"),
		(" with %s" % ", ".join(names)) if not names.is_empty() else ""])
	var driver = (get_script() as GDScript).new()
	driver.name = DRIVER
	driver.driving = true
	driver.scene_path = scene_path
	driver.environment_path = environment_path
	driver.plan = order
	driver.result = loading
	get_tree().root.add_child(driver)
	set_process(false)

## What is on disk can't be loaded at all (code that doesn't compile even in a fresh Godot, a baked world that doesn't
## read): a restart would load it broken, so this world keeps running as it is and says why. Loading it again (the
## Work card) tries again, once it is fixed.
func keep_running(why: String) -> void:
	var change := what()
	for id in waiting:
		if id != "rebuild":
			broken[id] = why
	waiting.clear()
	cue_left = -1.0
	set_process(true)
	note("%s didn't load: %s; the world keeps running without it" % [change, why])
	world.ui.toast("%s didn't load: %s, so your world keeps running without it." % [change, why.get_slice(" (", 0)], "", Callable(), 12.0)
	var shown: Dictionary = world.sidecar.latest_run(world.ui.contractor_page.contractor_id)
	if not shown.is_empty():
		world.ui.contractor_page.on_run(shown)

func restart_with(loading: Dictionary, reason: String) -> void:
	var state := capture(world)
	state["result"] = loading.merged({"restarted": reason})
	# The baked world read ahead is not needed now; collected, so nothing is left behind at the exit.
	drop_environment()
	if not restart(get_tree(), state):
		keep_running("it needs a fresh start (%s), and the game couldn't start again" % reason)

# ---- after a load --------------------------------------------------------------------------------------------------

## The new world picks up where the last one was: what was announced or delivered stays so, the connection's news is
## replayed (when it was handed on), Genesis keeps its mode, the page that was open opens again, and the change is
## said to be in.
func resume(from: Dictionary, adopted: bool) -> void:
	var ui = world.ui
	var heard: Dictionary = from.get("heard", {})
	if not heard.is_empty():
		var announced = heard.get("approvals", {})
		if announced is Dictionary:
			ui.hud.announced_approvals.merge(announced, true)
		world.couriers.done.merge(heard.get("couriers", {}), true)
		world.couriers.running.merge(heard.get("running", {}), true)
		world.notices.said.merge(heard.get("said", {}), true)
		world.notices.started.merge(heard.get("started", {}), true)
		# A question the last world walked its asker over for is not walked again.
		world.residents.questions_seen.merge(heard.get("questions", {}), true)
		# What happened while you were away stays on its page; after a restart the new connection's news is only
		# about the restart.
		world.away.restore(heard.get("since", {}), not adopted)
	ui.chat.drafts.merge(from.get("drafts", {}), true)
	if adopted:
		replay(world.sidecar)
		# The replay is what this client keeps; the rest only comes with a greeting (the council, the Lab...).
		world.sidecar.renew()
	place_created(from)
	if from.get("companion", "") == "stay":
		world.residents.set_companion_mode("stay")
	if from.get("photo", false):
		ui.set_photo_mode(true)
	elif not from.get("panel", {}).is_empty():
		reopen(ui, from["panel"])
	# Residents who already greeted the player don't greet them again.
	for id in from.get("greeted", []):
		if world.residents.residents.has(id):
			world.residents.residents[id].greeted = true
	var outcome: Dictionary = from.get("result", {})
	# After a load in place the driver says it once its cover has faded (the old "loading" line fades with it).
	if not outcome.is_empty() and not get_tree().root.has_node(DRIVER):
		announce(outcome)
	offer_rebuild()

## Genesis says the change is in (a toast says it when Genesis is not walking with you), or why the game restarted.
func announce(outcome: Dictionary) -> void:
	if outcome.has("restarted"):
		var change := str(outcome.get("what", "The change"))
		var object := change.to_lower() if change.begins_with("The ") else change
		var line := "Restarted to load %s: %s." % [object, str(outcome["restarted"]).trim_suffix(".")]
		world.ui.toast(line, "", Callable(), 10.0)
		print("%s Back at %s, looking %.0f°; page: %s." % [line, world.player.global_position, rad_to_deg(world.player.global_rotation.y),
			world.ui.current_view if world.ui.modal.visible else "none"])
		return
	var line := str(outcome.get("in", "The change is in your world now."))
	if world.notices.listening() and not world.ui.modal.visible and not world.ui.photo_mode:
		world.notices.say_now("loaded:%d" % Time.get_ticks_msec(), line)
		world.residents.speak()
	else:
		world.ui.toast(line)

## A connection handed on from the last world: this one hears what it last heard, in the order a new connection
## hears it, so every page, the board and the couriers draw the same state without asking the server.
static func replay(client: Node) -> void:
	client.state_changed.emit(client.state, "")
	if not client.server.is_empty():
		client.server_changed.emit(client.server)
	client.charter_changed.emit(client.charter)
	client.approvals_changed.emit(client.approvals)
	var runs: Array = client.runs.values()
	runs.sort_custom(func(a, b): return str(a.get("started_at", "")) < str(b.get("started_at", "")))
	for run in runs:
		client.run_changed.emit(run)
	client.questions_changed.emit(client.questions)
	client.genesis_changed.emit(client.genesis)
	client.repo_changed.emit(client.repo)
	client.threads_changed.emit(client.threads)
	client.board_changed.emit(client.board)
	client.rounds_changed.emit(client.rounds)

static func reopen(ui: CanvasLayer, panel: Dictionary) -> void:
	match str(panel.get("view", "")):
		"contractor":
			ui.show_contractor(str(panel.get("id", "")), str(panel.get("tab", "chat")))
		"approvals", "work":
			ui.show_work(false)
		"job":
			ui.show_job(str(panel.get("id", "")), false)
		"decisions":
			ui.work_page.show_decisions(false)
		"directory":
			ui.show_directory(false)
		"charter":
			ui.show_charter(false)
		"org":
			ui.show_org(false)
		"talk":
			ui.show_talk(false)
		"talk_thread":
			ui.show_thread(str(panel.get("id", "")), false)
		"board":
			ui.show_board(false)
		"board_item":
			ui.show_board_item(str(panel.get("id", "")), false)
		"about":
			ui.show_about()
		"since":
			ui.show_since(false)
		"controls":
			ui.show_controls()
		"browser":
			ui.show_browser()
		"server_log":
			ui.show_server_log()
		_:
			return
	if bool(panel.get("expanded", false)) != ui.expanded:
		ui.toggle_focus()
	# It was already open: no opening animation.
	ui.finish_transitions()

# ---- rebuilding the world here ---------------------------------------------------------------------------------

## The inputs the baked world was built from whose files differ now (another branch checked out, a merge whose world
## did not bake). Empty when they all match, or when the world carries no stamp (baked before stamps: unknown).
func stale_inputs() -> PackedStringArray:
	var differ := PackedStringArray()
	var environment_node := world.get_node_or_null("Environment")
	var stamp: Dictionary = environment_node.get_meta("bake", {}) if environment_node else {}
	var inputs: Dictionary = stamp.get("inputs", {})
	for path in inputs:
		if FileAccess.get_sha256(path) != str(inputs[path]):
			differ.append(path)
	return differ

## Offers, once for the same files, to rebuild a world whose code has changed since it was built. Never rebuilds
## without the click.
func offer_rebuild() -> void:
	if not active() or not rebuilding.is_empty() or cue_left >= 0.0:
		return
	var differ := stale_inputs()
	var key := ",".join(differ)
	if differ.is_empty() or key == stale_offered:
		return
	stale_offered = key
	world.ui.toast("The world's code changed since it was built — rebuild it?", "Rebuild", rebuild, 12.0)

## Bakes the checked-out code in the background, as `godot --headless --path . --script tools/bake_environment.gd`
## would by hand, then loads the result in place (after the user's click only).
func rebuild() -> void:
	if not rebuilding.is_empty() or not active():
		return
	for run in world.sidecar.runs.values():
		if run.get("merge", {}).get("baking", false) and not bake_stopped(run):
			world.ui.toast("The Hyprtown server is building the world with a merged change right now.")
			return
	var thread := Thread.new()
	var arguments := bake_arguments()
	thread.start(func() -> Dictionary:
		var output := []
		var code := OS.execute(OS.get_executable_path(), arguments, output, true)
		return {"code": code, "output": "\n".join(output)})
	rebuilding = {"thread": thread}
	world.ui.toast("Rebuilding the world from your code…", "", Callable(), 10.0)

## The bake's command line, as by hand.
func bake_arguments() -> PackedStringArray:
	return PackedStringArray(["--headless", "--path", ProjectSettings.globalize_path("res://"), "--script", BAKE])

## Whether a bake's output says it baked the scene this world reloads (`Baked res://scenes/nordic_environment.scn: …`;
## DECISIONS 193).
func baked_this_world(output: String) -> bool:
	return output.contains("Baked %s:" % environment_path)

func check_rebuild() -> void:
	var thread: Thread = rebuilding["thread"]
	if thread.is_alive():
		return
	var done: Dictionary = thread.wait_to_finish()
	rebuilding = {}
	var output := str(done.get("output", ""))
	if int(done.get("code", 1)) != 0 or not baked_this_world(output):
		var problem := ""
		for line in output.split("\n"):
			if line.contains("ERROR") or line.contains("Error"):
				problem = line.strip_edges()
				break
		world.ui.toast("The world didn't rebuild%s." % ((": " + problem.left(160)) if problem != "" else ""), "", Callable(), 12.0)
		return
	# Everything merged so far is in the rebuilt world.
	for run in world.sidecar.runs.values():
		if run.get("merge", {}).get("status", "") == "merged":
			applied[str(run.get("id", ""))] = true
	waiting["rebuild"] = {}
	forced = true
	quiet = 0.0
	offered = false

# ---- what the player had -------------------------------------------------------------------------------------

## Everything the next world needs to pick up where this one is, in plain values (it may go through a file). Each part
## is taken on its own, so one that fails (a script error returns null) loses only itself.
static func capture(w: Node) -> Dictionary:
	var state := {}
	for part in ["player", "movers", "companion", "greeted", "panel", "drafts", "photo", "quality", "light", "heard", "updates"]:
		var value = call_part(part, w)
		if value != null:
			state[part] = value
	return state

static func call_part(part: String, w: Node) -> Variant:
	match part:
		"player":
			return {"at": numbers(w.player.global_position), "yaw": w.player.global_rotation.y, "pitch": w.player.camera.rotation.x}
		"movers":
			return movers_of(w)
		"companion":
			return w.residents.companion_mode
		"greeted":
			return w.residents.residents.keys().filter(func(id): return w.residents.residents[id].greeted)
		"panel":
			return panel_of(w.ui)
		"drafts":
			return drafts_of(w.ui)
		"photo":
			return w.ui.photo_mode
		"quality":
			return w.quality
		"light":
			return w.light
		"heard":
			return heard_of(w)
		"updates":
			return updates_of(w.updates)
	return null

## Where the residents stand, by node path: [position, yaw].
static func movers_of(w: Node) -> Dictionary:
	var movers := {}
	for id in w.bodies:
		var body = w.bodies[id]
		if is_instance_valid(body) and body.is_inside_tree():
			movers[str(w.get_path_to(body))] = [numbers(body.global_position), body.global_rotation.y]
	return movers

## Every contractor's unsent draft, the open conversation's included.
static func drafts_of(ui: CanvasLayer) -> Dictionary:
	var drafts: Dictionary = ui.chat.drafts.duplicate()
	if ui.current_view == "contractor" and is_instance_valid(ui.chat.input) and ui.chat.contractor != "":
		drafts[ui.chat.contractor] = ui.chat.input.text
	for id in drafts.keys():
		if str(drafts[id]) == "":
			drafts.erase(id)
	return drafts

## What was already announced, said, delivered or under way, so the next world does not do it again.
static func heard_of(w: Node) -> Dictionary:
	return {"approvals": w.ui.hud.announced_approvals, "couriers": w.couriers.done,
		"running": w.couriers.running, "said": w.notices.said, "started": w.notices.started, "since": w.away.carry(), "questions": w.residents.questions_seen}

static func updates_of(updates: Node) -> Dictionary:
	var loaded: Dictionary = updates.applied.duplicate()
	# Whatever was waiting is loaded by the load this state is for.
	for id in updates.waiting:
		if id != "rebuild":
			loaded[id] = true
	return {"applied": loaded, "seen": updates.seen, "stale_offered": updates.stale_offered}

## The open page, if any: {view, expanded} and which contractor and tab, or which record.
static func panel_of(ui: CanvasLayer) -> Dictionary:
	if not is_instance_valid(ui.modal) or not ui.modal.visible or ui.current_view == "":
		return {}
	var panel := {"view": ui.current_view, "expanded": ui.expanded}
	if ui.current_view == "contractor":
		panel["id"] = ui.contractor_page.contractor_id
		panel["tab"] = ui.contractor_page.tab
	elif ui.current_view == "talk_thread":
		panel["id"] = ui.talk_page.open_id
	elif ui.current_view == "board_item":
		panel["id"] = ui.board_page.open_id
	elif ui.current_view == "job":
		panel["id"] = ui.work_page.job_id
	return panel

## What the last world left for this one: on the tree's root after an in-place load or, after a restart, in the file
## a --carry launch option names (read once).
static func take_carry(w: Node) -> Dictionary:
	var root := w.get_tree().root
	if root.has_meta(CARRY):
		var carried = root.get_meta(CARRY)
		root.remove_meta(CARRY)
		return carried if carried is Dictionary else {}
	var path := str(w.launch_options().get("carry", ""))
	if not path.begins_with("user://") or root.has_meta(CARRY_USED):
		return {}
	root.set_meta(CARRY_USED, true)
	var parsed = JSON.parse_string(FileAccess.get_file_as_string(path))
	DirAccess.remove_absolute(ProjectSettings.globalize_path(path))
	return parsed if parsed is Dictionary else {}

## The connection to the Agora server the last world handed on, moved into this one; null when there is none.
static func adopt_connection(w: Node) -> Node:
	var driver = w.get_tree().root.get_node_or_null(DRIVER)
	if driver == null or not is_instance_valid(driver.connection):
		return null
	var client: Node = driver.connection
	driver.connection = null
	client.reparent(w)
	return client

static func place_player(player: CharacterBody3D, from: Dictionary) -> void:
	var at: Dictionary = from.get("player", {})
	if at.is_empty():
		return
	player.global_position = vector(at["at"])
	player.global_rotation = Vector3(0.0, float(at["yaw"]), 0.0)
	player.camera.rotation.x = float(at["pitch"])
	player.reset_physics_interpolation()

## The residents stand where they were (their walks start again from there), before anything takes charge of them.
static func place_movers(w: Node, from: Dictionary) -> void:
	var movers: Dictionary = from.get("movers", {})
	for path in movers:
		var node := w.get_node_or_null(NodePath(path)) as Node3D
		if node:
			node.global_position = vector(movers[path][0])
			node.global_rotation.y = float(movers[path][1])

## Contractors created at runtime are placed once the replayed charter has brought them back, through their walkers.
func place_created(from: Dictionary) -> void:
	var movers: Dictionary = from.get("movers", {})
	for id in world.residents.residents:
		var resident = world.residents.residents[id]
		var path := str(world.get_path_to(resident.body)) if is_instance_valid(resident.body) else ""
		if path.contains("/Commons/") and movers.has(path):
			resident.walker.place(vector(movers[path][0]), float(movers[path][1]))

static func numbers(v: Vector3) -> Array:
	return [v.x, v.y, v.z]

static func vector(values) -> Vector3:
	return Vector3(float(values[0]), float(values[1]), float(values[2]))

## Starts a fresh copy of the game (the same project and world; the player's state in a file --carry names) and closes this one;
## false (and this one stays) if the copy could not be started. Never from a headless run (a test or tool): that would
## open a game window, with the player's own settings, so it only says why and exits with an error.
static func restart(tree: SceneTree, state: Dictionary) -> bool:
	var reason := str(state.get("result", {}).get("restarted", "?"))
	if DisplayServer.get_name() == "headless":
		printerr("A load had to restart, which a headless run never does: %s" % reason)
		tree.quit(1)
		return true
	var file := FileAccess.open(CARRY_FILE, FileAccess.WRITE)
	if file:
		file.store_string(JSON.stringify(state, "", false, true))
		file.close()
	var arguments := PackedStringArray(["--path", ProjectSettings.globalize_path("res://"), "--", "--carry=" + CARRY_FILE])
	note("restarting to load the change: " + reason)
	var pid := OS.create_process(OS.get_executable_path(), arguments)
	if pid <= 0:
		DirAccess.remove_absolute(ProjectSettings.globalize_path(CARRY_FILE))
		return false
	print("Restarting (as process %d) to load the change: %s" % [pid, reason])
	tree.quit()
	return true

# ---- what changed --------------------------------------------------------------------------------------------

## The project's files with these extensions under SCAN.
static func files(extensions: Array) -> PackedStringArray:
	var found := PackedStringArray()
	for folder in SCAN:
		walk(folder, extensions, found)
	return found

static func walk(folder: String, extensions: Array, found: PackedStringArray) -> void:
	for file in DirAccess.get_files_at(folder):
		if file.get_extension() in extensions:
			found.append(folder.path_join(file))
	for sub in DirAccess.get_directories_at(folder):
		if not sub.begins_with("."):
			walk(folder.path_join(sub), extensions, found)

## The scripts to reload: every loaded script whose file changed, and every loaded script that preloads, loads or
## extends one of them, ordered so that what a script refers to reloads before it.
static func reload_plan() -> PackedStringArray:
	var sources := {}
	var changed := {}
	for path in files(["gd"]):
		var script := ResourceLoader.get_cached_ref(path) as GDScript if ResourceLoader.has_cached(path) else null
		if script == null:
			continue
		var source := FileAccess.get_file_as_string(path)
		sources[path] = source
		if script.source_code != source:
			changed[path] = true
	var refers := {}
	var mention := RegEx.create_from_string("(?:load\\(\\s*|extends\\s+)\"(res://[^\"]+\\.gd)\"")
	for path in sources:
		var targets := {}
		for found in mention.search_all(sources[path]):
			var target := found.get_string(1)
			if sources.has(target) and target != path:
				targets[target] = true
		refers[path] = targets.keys()
	var grew := true
	while grew:
		grew = false
		for path in sources:
			if changed.has(path):
				continue
			for target in refers[path]:
				if changed.has(target):
					changed[path] = true
					grew = true
					break
	var order := PackedStringArray()
	var visited := {}
	for path in changed:
		visit(path, refers, changed, visited, order)
	return order

static func visit(path: String, refers: Dictionary, wanted: Dictionary, visited: Dictionary, order: PackedStringArray) -> void:
	if visited.has(path):
		return
	visited[path] = true
	for target in refers.get(path, []):
		if wanted.has(target):
			visit(target, refers, wanted, visited, order)
	order.append(path)

## Why these scripts can only load with a fresh start, or "": this file (it is running the load) or a class_name (a
## global name only a fresh start registers).
static func refusal(order: PackedStringArray) -> String:
	if order.has(SELF):
		return "the code that loads changes changed itself"
	var named := RegEx.create_from_string("(?m)^class_name\\s")
	for path in order:
		if named.search(FileAccess.get_file_as_string(path)):
			return "%s declares a class_name, which only a fresh start registers" % path.trim_prefix("res://")
	return ""

## Compiles each script's new source on a scratch copy, so nothing running changes: [path, error] of the first that
## fails, or [].
static func probe(order: PackedStringArray) -> Array:
	var errors := Catcher.new()
	OS.add_logger(errors)
	var failed := []
	for path in order:
		var copy := GDScript.new()
		copy.source_code = FileAccess.get_file_as_string(path)
		if copy.reload() != OK:
			failed = [path, errors.first() if errors.first() != "" else "it doesn't compile"]
			break
	OS.remove_logger(errors)
	return failed

## Whether a fresh start could compile this script: a separate headless Godot compiles it from the files on disk (it
## prints errors but always exits 0). Its first error, or "".
static func fresh_errors(path: String) -> String:
	var output := []
	OS.execute(OS.get_executable_path(), PackedStringArray(["--headless", "--path", ProjectSettings.globalize_path("res://"),
		"--check-only", "--script", path]), output, true)
	for line in "\n".join(output).split("\n"):
		if line.contains("SCRIPT ERROR:") or line.contains("Failed to load script"):
			return line.strip_edges().trim_prefix("SCRIPT ERROR:").strip_edges()
	return ""

## Shaders something outside the world still holds (the interface's glass) take their new code in place, includes
## first; the world's own were freed with it and load from disk.
static func refresh_shaders() -> void:
	for path in files(["gdshaderinc"]) + files(["gdshader"]):
		if not ResourceLoader.has_cached(path):
			continue
		var shader = ResourceLoader.get_cached_ref(path)
		var code := FileAccess.get_file_as_string(path)
		if (shader is Shader or shader is ShaderInclude) and shader.code != code:
			shader.code = code

## Other resources something still holds that changed on disk since the world loaded are read again in place (the
## baked world aside: the load reads its own).
static func refresh_resources(since: float) -> void:
	for path in files(["tres", "res", "tscn", "scn", "material"]):
		if path != ENVIRONMENT and ResourceLoader.has_cached(path) and FileAccess.get_modified_time(path) > since:
			ResourceLoader.load(path, "", ResourceLoader.CACHE_MODE_REPLACE)

## Disconnects everything listening to `node`'s own signals (the last world's pages and modules).
static func unhook(node: Object) -> void:
	for info in node.get_script().get_script_signal_list():
		for link in node.get_signal_connection_list(info["name"]):
			node.disconnect(info["name"], link["callable"])

# ---- the load itself (the driver) -----------------------------------------------------------------------------

func drive() -> void:
	frames += 1
	if frames == 1:
		var failure := swap()
		if failure != "":
			fail(failure)
		return
	if frames == COVER_FRAMES + 1:
		uncover()
	# The new world is up: watch it for a few frames, then step aside once the cover has gone.
	if catcher.first() == "" and (frames < WATCH_FRAMES or is_instance_valid(cover)):
		return
	var problem := catcher.first()
	OS.remove_logger(catcher)
	catcher = null
	if problem != "":
		fail("the world raised an error after loading it: " + problem)
		return
	note("loaded: " + str(result.get("in", "")))
	queue_free()

## In one frame the world goes, its changed code is reloaded, and it comes back. Why it could not, or "".
func swap() -> String:
	var tree := get_tree()
	var old := tree.current_scene
	if old == null or old.get("updates") == null:
		return "the world wasn't loaded"
	# The baked world first (read on a thread during the loading line): if it doesn't read, nothing is touched.
	if ResourceLoader.load_threaded_get_status(environment_path) != ResourceLoader.THREAD_LOAD_INVALID_RESOURCE:
		environment = ResourceLoader.load_threaded_get(environment_path)
	else:
		environment = ResourceLoader.load(environment_path, "", ResourceLoader.CACHE_MODE_IGNORE)
	if not environment is PackedScene:
		old.updates.keep_running("its baked world didn't read")
		queue_free()
		return ""
	carry = capture(old)
	carry["result"] = result
	var since: float = old.updates.loaded_at
	cover_up()
	catcher = Catcher.new()
	catcher.world_only = true
	OS.add_logger(catcher)
	# The connection to the Agora server lives on (unless its own code changed); its listeners go with the world.
	var client: Node = old.sidecar
	if is_instance_valid(client) and client.enabled and not plan.has(CONNECTION):
		unhook(client)
		client.reparent(self)
		connection = client
	tree.unload_current_scene()
	for path in plan:
		var script := ResourceLoader.get_cached_ref(path) as GDScript
		if script == null:
			continue
		script.source_code = FileAccess.get_file_as_string(path)
		# Nothing of the world is left, so the script starts afresh, statics too; one that something outside the world
		# still uses keeps its instances and their values.
		var err := script.reload(false)
		if err == ERR_ALREADY_IN_USE:
			err = script.reload(true)
		if err != OK:
			return "%s didn't reload (%s)" % [path.trim_prefix("res://"), error_string(err)]
	refresh_shaders()
	refresh_resources(since)
	# The world below instances this copy of the baked world. Read uncached, it already names the path (without being
	# in the cache), and taking over a path a resource already names does nothing: so it is cleared first.
	environment.set_path_cache("")
	environment.take_over_path(environment_path)
	tree.root.set_meta(CARRY, carry)
	var err := tree.change_scene_to_file(scene_path)
	if err != OK:
		return "the world didn't load (%s)" % error_string(err)
	note("the world went and came back (%s), the player kept where they stood" % scene_path.trim_prefix("res://"))
	return catcher.first()

## The last frame of the old world, laid over everything while the new one draws its first frames (a body is skinned
## only on its second), then faded: the load reads as one calm cut. Nothing to lay over in a headless run.
func cover_up() -> void:
	if DisplayServer.get_name() == "headless":
		return
	var texture := get_viewport().get_texture()
	var image := texture.get_image() if texture else null
	if image == null or image.is_empty():
		return
	var layer := CanvasLayer.new()
	layer.name = "Cover"
	layer.layer = 128
	add_child(layer)
	cover = TextureRect.new()
	cover.texture = ImageTexture.create_from_image(image)
	cover.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	cover.stretch_mode = TextureRect.STRETCH_SCALE
	cover.mouse_filter = Control.MOUSE_FILTER_IGNORE
	layer.add_child(cover)
	cover.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)

## The cover fades, and then the new world says the change is in.
func uncover() -> void:
	if not is_instance_valid(cover):
		announce_loaded()
		return
	cover_tween = create_tween()
	cover_tween.tween_property(cover, "modulate:a", 0.0, COVER_FADE)
	cover_tween.tween_callback(cover.get_parent().queue_free)
	cover_tween.tween_callback(announce_loaded)

func announce_loaded() -> void:
	var loaded = get_tree().current_scene
	if loaded != null and loaded.get("updates") != null:
		loaded.updates.announce(result)

func fail(reason: String) -> void:
	note("the load in place failed (%s)" % reason)
	if catcher:
		OS.remove_logger(catcher)
		catcher = null
	var state := carry.duplicate()
	state["result"] = result.merged({"restarted": reason})
	if not restart(get_tree(), state) and get_tree().current_scene == null:
		# No fresh copy could start and the world is gone: bring it back as the code now stands.
		get_tree().root.set_meta(CARRY, state)
		get_tree().change_scene_to_file(scene_path)
		queue_free()
