extends RefCounted
## A job's parts (DECISIONS 159), drawn on its page in Work (scripts/ui/pages/work.gd, 248): the time its run has gone on,
## Stop and its run details while it is live, a change it applied with Undo, and for a job across agents (169) a lane per
## step. Every state and count is the server's record (sidecar/agora_sidecar/jobs.py).
const Tokens = preload("res://scripts/ui/tokens.gd")
const Kit = preload("res://scripts/ui/kit.gd")
const Records = preload("res://scripts/ui/records.gd")

var ui: CanvasLayer

func setup(owner_ui: CanvasLayer) -> void:
	ui = owner_ui

## A job across agents (DECISIONS 169): a lane per step, from the server's record: who does it, what for, where it
## stands, and its counts once it ended (a step on the data project: no words, counts only). Each step is its own job
## underneath, shown on this page rather than beside it in Work.
const STEP_STATES := {"waiting": "Not yet", "carrying": "On the way over", "ready": "Starting", "working": "Working",
	"declined": "Declined", "done": "Done", "stuck": "Stuck"}

func steps_box(card: VBoxContainer, item: Dictionary) -> void:
	var box := Kit.column(card, 4)
	box.name = "Steps"
	var lanes := {}
	var outcome = item.get("outcome")
	if outcome is Dictionary and outcome.get("lanes") is Array:
		for lane in outcome["lanes"]:
			lanes[int(lane.get("n", 0))] = lane
	for step in item["steps"]:
		var n := int(step.get("n", 0))
		var row := Kit.row(box, 8)
		row.name = "Step%d" % n
		var purpose := str(step.get("purpose", ""))
		var words := "%d. %s: %s" % [n, Records.contractor_name(ui.world, str(step.get("agent", ""))),
			("a step on your data project" if str(step.get("agent", "")) == "lab" else "a private step at its desk")
				if step.get("private", false) else purpose]
		if str(step.get("rerouted_from", "")) != "":
			words += " (rerouted from %s; it asks on its own card)" % Records.contractor_name(ui.world, str(step["rerouted_from"]))
		var counts := PackedStringArray()
		for count in (lanes.get(n, {}) as Dictionary).get("counts", []):
			counts.append("%s %s" % [str(snappedf(float(count.get("n", 0)), 0.01)).trim_suffix(".0"), str(count.get("what", ""))])
		if not counts.is_empty():
			words += " · " + ", ".join(counts)
		if str(step.get("why", "")) != "" and str(step.get("state", "")) in ["declined", "stuck", "ready"]:
			words += " · " + str(step["why"])
		var label := Kit.paragraph(row, words, "Callout", Tokens.PRIMARY)
		label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		var state := str(step.get("state", ""))
		var tone: Color = {"done": Tokens.SUCCESS, "working": Tokens.INFO, "carrying": Tokens.INFO, "stuck": Tokens.FAILED,
			"declined": Tokens.NEEDS_YOU}.get(state, Tokens.OFFLINE)
		Kit.chip(row, STEP_STATES.get(state, state.capitalize()), tone).name = "State"

## A live job: Stop, and its run's details while it runs.
func live_actions(card: VBoxContainer, item: Dictionary) -> void:
	var row := Kit.row(card, 8)
	row.name = "Actions"
	var spacer := Control.new()
	spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(spacer)
	var runs: Array = item.get("runs", [])
	var current: Dictionary = runs.back() if not runs.is_empty() else {}
	if str(current.get("log", "")) != "" and str(current.get("status", "")) == "running":
		var agent := str(item.get("agent_id", ""))
		var log_button := Kit.button(row, "Run details", ui.work_page.open_run.bind(agent, str(current.get("ref", ""))), "Small")
		log_button.name = "RunLog"
		log_button.tooltip_text = str(current["log"])
	var stop := Kit.button(row, "Stop", Callable(), "Small")
	stop.name = "Stop"
	stop.disabled = not ui.sidecar.is_ready()
	stop.pressed.connect(func():
		if ui.sidecar.stop_job(str(item.get("id", ""))):
			stop.disabled = true
			ui.toast("Stopping the job…")
		else:
			ui.toast("Not sent: the Hyprtown server is offline."))

## "0:42": the time since the run started, ticking while the page is open (from the record's started_at, UTC).
func elapsed_label(parent: Control, started_at: String) -> void:
	var label := Kit.label(parent, "", "Caption", Tokens.SECONDARY)
	label.name = "Elapsed"
	label.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	var started := Time.get_unix_time_from_datetime_string(started_at.left(19))
	var update := func():
		var seconds := maxi(0, int(Time.get_unix_time_from_system() - started))
		label.text = "%d:%02d" % [seconds / 60, seconds % 60] if seconds < 3600 else "%d:%02d:%02d" % [seconds / 3600, (seconds / 60) % 60, seconds % 60]
	update.call()
	var timer := Timer.new()
	timer.wait_time = 1.0
	timer.autostart = true
	timer.timeout.connect(update)
	label.add_child(timer)

## A change a run applied on its own (the sidecar's automerge.py or lab_merge.py): its commit, and Undo while the run's
## record says it is still in (a new commit puts its files back as they were).
func applied_link(row: Control, link: Dictionary, label: String) -> void:
	Kit.chip(row, label, Tokens.SUCCESS, str(link.get("path", "")))
	var run_id := str(link.get("run", ""))
	var run: Dictionary = ui.sidecar.runs.get(run_id, {})
	var merge: Dictionary = run.get("merge") if run.get("merge") is Dictionary else {}
	match str(merge.get("status", "merged")):
		"undone":
			Kit.chip(row, "Undone", Tokens.OFFLINE)
		"merged":
			var undo := Kit.button(row, "Undo", Callable(), "Small")
			undo.name = "Undo"
			undo.tooltip_text = "Takes this change back out: a new commit puts its files back as they were."
			undo.pressed.connect(func():
				if ui.sidecar.undo_change(run_id):
					undo.disabled = true
					undo.text = "Undoing…"
				else:
					ui.toast("Not sent: the Hyprtown server is offline."))
