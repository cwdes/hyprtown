extends "res://scripts/browser/agent_screen.gd"
## A project's live preview on a building's screen (DECISIONS 205): a world browser screen (world_screen.gd, used with C,
## the pointer and the wheel, F11 full screen) that shows the project's site as the Agora server serves it
## (sidecar/agora_sidecar/previews.py), built in the sandbox from the owner's checkout, so it shows what was merged.
##
## Binding: set `project_id` (the registry's id) and call bind(world). The screen follows the server's `desks` message:
## the project's item's `preview` {url, profile, state, commit} says where the site is and how its build stands; the page
## is reloaded when a new build is ready (its commit or state changed), never on a timer. Offline, with no such project,
## or with no preview in its entry, the glass says so and no browser starts for it.
##
## The profile is the project's own, `preview-<id>` (AGORA_HOME/browser/preview-<id>, emptied each time the browser
## starts): the browser host lets it load only that project's preview address (http://<id>-<key>.preview.localhost:
## <port>/, the Agora server's port), runs the site's scripts, keeps nothing, downloads nothing and opens no file
## chooser or new window (browser/protocol/src/policy.rs). The owner's profile never loads it; the agents' neither.

## Whose preview it shows: the project's id in the registry (projects.py).
@export var project_id := ""

## The project's item in the last desks message ({} for none yet).
var item := {}

func _init() -> void:
	remember_page = false
	home_url = "about:blank"
	contractor_id = ""
	label = "the project's live preview"

## The project's own profile; never the owner's or the agents'.
func preview_profile() -> String:
	return "preview-" + project_id

func bind(owner_world: Node3D) -> void:
	profile = preview_profile()
	screen_id = preview_profile()
	sidecar = owner_world.get("sidecar")
	if sidecar != null:
		sidecar.state_changed.connect(func(_state: String, _detail: String): follow())
		sidecar.received.connect(func(message: Dictionary):
			if str(message.get("type", "")) == "desks":
				take(message))
	follow()

## A desks message: this project's item, then the screen follows it.
func take(message: Dictionary) -> void:
	item = {}
	var items: Array = message.get("items", []) if message.get("items") is Array else []
	for entry in items:
		if entry is Dictionary and str(entry.get("id", "")) == project_id:
			item = entry
	follow()

func wanted() -> Dictionary:
	if sidecar == null or not sidecar.is_ready():
		return {"url": "", "notice": "The Hyprtown server isn't connected,\nso there's nothing to show here.", "drawn_from": ""}
	if project_id == "" or item.is_empty():
		return {"url": "", "notice": "No project works here yet.", "drawn_from": ""}
	var preview = item.get("preview")
	if not (preview is Dictionary):
		return {"url": "", "notice": "%s has no live preview.\nIts entry can name one." % str(item.get("name", project_id)),
			"drawn_from": ""}
	var url := str(preview.get("url", ""))
	# Only its own project's address, in its own profile: anything else the server sent is not shown.
	if not url.begins_with("http://%s-" % project_id) or url.find(".preview.localhost:") < 0 \
			or str(preview.get("profile", "")) != preview_profile():
		return {"url": "", "notice": "This Hyprtown server doesn't serve previews.\nRestarting it brings them.", "drawn_from": ""}
	# A new build (its commit) or a change of state (building, ready, failed) reloads the page; nothing else does.
	return {"url": url, "notice": "", "drawn_from": "%s|%s" % [preview.get("state", ""), preview.get("commit", "")]}

func wake() -> bool:
	profile = preview_profile()
	return super.wake()

func address_words() -> String:
	var name := str(item.get("name", project_id))
	var preview = item.get("preview")
	if notice != "" or not (preview is Dictionary):
		return "%s · live preview" % name
	var words := {"building": "building…", "failed": "didn't build", "ready": "built from %s" % str(preview.get("commit", "")),
		"idle": "opening", "empty": "no site yet"}
	return "%s · live preview · %s" % [name, words.get(str(preview.get("state", "")), "")]
