extends "res://scripts/browser/agent_screen.gd"
## A Project Lab wall screen (DECISIONS 148): an agent screen (agent_screen.gd: the agents' own browser profile, no
## script, the Agora server's pages only) that shows one of the lab's dashboards, the server's page made from the data
## project's own files (sidecar/agora_sidecar/lab_screens.py): "anomalies", "flags" or "foia". Reloaded only when the
## Lab's record of the project changes, never on a timer; with the server away its glass says so. While the charter
## doesn't name the Lab lead, the page itself says the lab is empty.

## Which dashboard: "anomalies", "flags" or "foia" (lab.py SCREENS).
@export var page := "anomalies"

const LabRoutine = preload("res://scripts/nordic/interiors/lab_routine.gd")
const TITLES := {"anomalies": "Anomalies", "flags": "Data checks", "foia": "Records requests"}

func _init() -> void:
	# As agent_screen.gd's: the agents' own profile, a page that follows the records, nothing remembered.
	profile = BrowserEngine.AGENTS_PROFILE
	remember_page = false
	home_url = "about:blank"
	contractor_id = "lab"
	label = "the lab's %s screen" % TITLES.get(page, page)

func bind(owner_world: Node3D) -> void:
	sidecar = owner_world.get("sidecar")
	label = "the lab's %s screen" % TITLES.get(page, page).to_lower()
	if sidecar != null:
		sidecar.state_changed.connect(func(_state: String, _detail: String): follow())
		sidecar.received.connect(func(message: Dictionary):
			if str(message.get("type", "")) == "ready":
				follow())
		if sidecar.has_signal("lab_changed"):
			sidecar.lab_changed.connect(func(_lab: Dictionary): follow())
		# The Analyst reading one of this screen's files (its run's step or its chat call): the page marks that part.
		sidecar.run_changed.connect(func(run: Dictionary):
			if str(run.get("contractor_id", "")) == "lab":
				follow())
		if sidecar.has_signal("activity_changed"):
			sidecar.activity_changed.connect(func(_activity: Dictionary): follow())
	follow()

func wanted() -> Dictionary:
	if sidecar == null or not sidecar.is_ready():
		return {"url": "", "notice": "The Hyprtown server isn't connected,\nso there's nothing to show here.", "drawn_from": ""}
	var base := str(sidecar.screen_pages)
	if base == "" or not base.begins_with(BrowserEngine.agent_pages()):
		return {"url": "", "notice": "This Hyprtown server doesn't serve agent screens.\nRestarting it brings them.", "drawn_from": ""}
	var lab: Dictionary = sidecar.lab if sidecar.get("lab") is Dictionary else {}
	# What the page is drawn from: the project's files as the Lab read them (not its task's steps), and which of them
	# the Analyst reads now if this screen shows it (DECISIONS 167: the server marks that part from its own records;
	# the address only asks for a fresh page).
	var reading := LabRoutine.reading_of(sidecar)
	if LabRoutine.screen_of(reading) != page:
		reading = ""
	var signature := JSON.stringify([lab.get("state", ""), lab.get("dashboards", {}), lab.get("foia", {}), reading]).md5_text()
	var query := "?focus=" + reading.get_file().get_basename() if reading != "" else ""
	return {"url": base + "lab/" + page + query, "notice": "", "drawn_from": signature}

func address_words() -> String:
	return "Project Lab · " + TITLES.get(page, page)
