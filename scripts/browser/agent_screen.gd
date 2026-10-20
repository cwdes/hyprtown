extends "res://scripts/browser/world_screen.gd"
## An agent screen (DECISIONS 123): a world browser screen (world_screen.gd) that shows an agent's work from its records,
## in the agents' own browser profile. Builder's hall has one, hung on the back wall beside the plinth
## (scripts/nordic/interiors/builders_hall.gd AGENT_SCREEN_AT, placed by interiors.gd), with a stool facing it.
##
## What it shows, and nothing else: the selected run (the one picked on Builder's Work tab, else Builder's newest, as
## the run rail in the floor follows) as the Agora server's page for it (sidecar/agora_sidecar/screens.py): its title
## and state, its preview pictures when the sandboxed render made them, else "No preview yet", and its change as a
## readable diff, else "No change yet"; with no run at all, "No run selected". Every word and picture there comes from
## the run's records; a sample, or anything from the offline test server, says SAMPLE. With the Agora server away it
## shows nothing but says so on its glass. The page is reloaded only when what it shows changes (the run's state, a new
## result, the review or the merge), so an idle screen paints nothing.
##
## The profile (`agents`, AGORA_HOME/browser/agents) shares nothing with the owner's: no cookies, history or cache; the
## browser host lets it load only the server's agent pages (browser/protocol/src/policy.rs), runs no script in them,
## keeps no session, downloads nothing and opens no window, and keeps the owner's profile from ever loading them. Used
## like the home screens: the screen key, C (standing, or seated on the stool facing it), the pointer and the wheel on
## the page, F11 full screen; there is no address to type and no new tab.

## Whose work it shows.
@export var contractor_id := "builder"

## The run picked on the Work tab when it isn't the newest ("" follows the newest), as the run rail does.
var pinned := ""
## What the screen shows now: the page's address ("" for nothing) and what of the run it was drawn from.
var target := ""
var drawn_from := ""
var sidecar: Node

func _init() -> void:
	profile = BrowserEngine.AGENTS_PROFILE
	remember_page = false
	home_url = "about:blank"
	label = "The Mason's work screen"

## Listens to the world's connection: the server coming and going, the runs, and the Work tab's pick.
func bind(owner_world: Node3D) -> void:
	sidecar = owner_world.get("sidecar")
	if sidecar != null:
		sidecar.state_changed.connect(func(_state: String, _detail: String): follow())
		# Each `ready` says where this server run's pages are.
		sidecar.received.connect(func(message: Dictionary):
			if str(message.get("type", "")) == "ready":
				follow())
		sidecar.run_changed.connect(func(run: Dictionary):
			if str(run.get("contractor_id", "")) == contractor_id:
				follow())
	var ui = owner_world.get("ui")
	if ui != null and ui.get("contractor_page") != null and ui.contractor_page.has_signal("run_picked"):
		ui.contractor_page.run_picked.connect(pick)
	follow()

## The Work tab picked `run_id` of `who` (scripts/ui/pages/contractor.gd run_picked).
func pick(who: String, run_id: String, is_newest: bool) -> void:
	if who != contractor_id:
		return
	pinned = "" if is_newest else run_id
	follow()

## The run this screen shows: the pinned one while the server still has it, else the contractor's newest; {} for none.
func selected_run() -> Dictionary:
	if sidecar == null:
		return {}
	if pinned != "" and sidecar.runs.has(pinned):
		return sidecar.runs[pinned]
	return sidecar.latest_run(contractor_id)

## What the screen should show now, from the records alone: {"url", "notice", "drawn_from"}.
func wanted() -> Dictionary:
	if sidecar == null or not sidecar.is_ready():
		return {"url": "", "notice": "The Hyprtown server isn't connected,\nso there's nothing to show here.", "drawn_from": ""}
	var base := str(sidecar.screen_pages)
	if base == "" or not base.begins_with(BrowserEngine.agent_pages()):
		return {"url": "", "notice": "This Hyprtown server doesn't serve agent screens.\nRestarting it brings them.", "drawn_from": ""}
	var run := selected_run()
	if run.is_empty():
		return {"url": base + "none", "notice": "", "drawn_from": "none"}
	var id := str(run.get("id", ""))
	# What the page is drawn from: a new state, result, review or merge changes the page; a helper's step doesn't.
	var review: Dictionary = run.get("review", {}) if run.get("review") is Dictionary else {}
	var merge: Dictionary = run.get("merge", {}) if run.get("merge") is Dictionary else {}
	var signature := "%s|%s|%d|%s|%s" % [id, run.get("status", ""), run.get("artifacts", []).size(), review.get("sha", ""),
		merge.get("status", "")]
	return {"url": base + "run/" + id, "notice": "", "drawn_from": signature}

## Brings the screen up to the records: its words while there's nothing to show, its page (opened, moved or reloaded)
## when what it is drawn from changed. Does nothing when nothing did.
func follow() -> void:
	var want := wanted()
	set_notice(str(want["notice"]))
	var url := str(want["url"])
	if url == "":
		return
	var changed := url != target or str(want["drawn_from"]) != drawn_from
	target = url
	drawn_from = str(want["drawn_from"])
	var view = current()
	if view == null or not changed:
		return
	if view.get_url() == url:
		view.reload(true)
	else:
		view.navigate(url)

func start_url() -> String:
	return target if target != "" else "about:blank"

## Wakes the browser only when there is a page to show: with nothing true to show (the server away), the glass says
## so and no browser starts for it.
func wake() -> bool:
	if (target == "" or notice != "") and state != "live":
		return false
	var woke := super.wake()
	if woke:
		follow()
	return woke

## The screen key with nothing to show says why, rather than opening an empty screen.
func use(seated := false) -> void:
	if notice != "" and state in ["off", "live"]:
		_toast(notice.replace("\n", " "))
		return
	super.use(seated)

func fixed_page() -> bool:
	return true

func address_words() -> String:
	var run := selected_run()
	if notice != "" or target == "":
		return "%s's work" % contractor_id.capitalize()
	if run.is_empty():
		return "%s's work · no run selected" % contractor_id.capitalize()
	return "%s's work · %s%s" % [contractor_id.capitalize(), str(run.get("title", "")),
		" (picked on the Work tab)" if pinned != "" and str(run.get("id", "")) == pinned else ""]
