extends Node
## What can I ask you? (docs/research/hci_thesis.md moves 4 and 5; DECISIONS 118, reworked in 126): the agent's own
## nameplate (scripts/nameplate.gd) says who lives there and what you can ask of it, drawn from the charter the world
## receives (scripts/asks.gd) like the grant architecture and the Can do chips, and from the runs the server reports.
## There is no object in the world for it: the first answer, a brass plate on a steel post by each door, outshone the
## windows and the lamps and was taken away. Through the proximity zones (scripts/proximity.gd), the same everywhere:
##   glance  (beyond 15 m)  the nameplate alone, as it fades in with distance
##   notice  (within 15 m)  one state word after the name: "free", "at work", "supervising", "blocked", "paused",
##                          "queued" (its jobs, runs and board items, as its job card reads them), "needs you", or
##                          "unknown" while the Agora server is unreachable (never "free" when nothing is known: move
##                          13's honest unknown)
##   read    (within 3 m, and facing the agent)  a small dark card over the nameplate: what it can do, one line per grant
##                          in plain words ("(asks you first)" where it waits for you), then how to ask: E, or say its
##                          name and "what can you do?". It eases in and out; it is gone while you talk with the agent.
## Until the charter has arrived it lists nothing it can't vouch for: "Ask when Agora's helper program is running."
## Presentation only: it grants, checks and changes nothing.
const Asks = preload("res://scripts/asks.gd")
const Proximity = preload("res://scripts/proximity.gd")
const WorkSigns = preload("res://scripts/nordic/work_signs.gd")
const Records = preload("res://scripts/ui/records.gd")

## How often the zones are measured.
const INTERVAL := 0.2

var world: Node3D
var clock := 0.0

func setup(owner_world: Node3D) -> void:
	world = owner_world
	var sidecar: Node = world.sidecar
	sidecar.charter_changed.connect(func(_charter): clock = 0.0)
	sidecar.state_changed.connect(func(_state, _detail): clock = 0.0)
	sidecar.run_changed.connect(func(_run): clock = 0.0)
	if sidecar.has_signal("board_changed"):
		sidecar.board_changed.connect(func(_board): clock = 0.0)

## One word for what it is doing now, from the server's records: "unknown" offline, never a guess.
func state_word(contractor_id: String) -> String:
	var sidecar: Node = world.sidecar
	if not sidecar.is_ready():
		return "unknown"
	# The one reading the job card and the door signs share (jobs, runs, chat turns, desks, board items).
	var reading := WorkSigns.status(sidecar, contractor_id)
	match str(reading.get("state", "")):
		"waiting":
			return "needs you"
		"working":
			var item: Dictionary = sidecar.board_work(contractor_id) if sidecar.has_method("board_work") else {}
			return "supervising" if str(item.get("state", "")) == "supervising" else "at work"
		"blocked":
			return "blocked"
		"paused", "queued":
			return str(reading["state"])
	return "free"

## What its live job waits on and what clears it, from the server's one reading of the job (sidecar jobs.py
## `status_of`, DECISIONS 231): "" when nothing waits. A private lane's job says only its state.
func waits_text(contractor_id: String) -> String:
	var job := WorkSigns.job_of(world.sidecar, contractor_id)
	if not WorkSigns.LIVE.has(str(job.get("state", ""))):
		return ""
	var said: Dictionary = job.get("status", {}) if job.get("status") is Dictionary else {}
	var state := str(said.get("state", ""))
	var head: String = {"needs_you": "Needs you", "paused": "Paused", "queued": "Queued",
		"checking": "Being checked"}.get(state, "")
	if head == "":
		return ""
	if bool(job.get("private", false)):
		return head + "\n"
	var text := head + ": " + str(said.get("why", "")).trim_prefix("Paused: ")
	if str(said.get("clears", "")) != "":
		text += "\nWhat clears it: " + str(said["clears"])
	return text + "\n"

## The card's words: what its job waits on (if anything), what it can do, and how to ask, with no blank lines between
## (the card is kept short: DECISIONS 263).
func can_do_text(contractor_id: String) -> String:
	var sidecar: Node = world.sidecar
	if not Asks.known(sidecar, contractor_id):
		return "What it can do shows here when Hyprtown's helper program is running."
	var lines := Asks.can_do(sidecar, contractor_id)
	var text := waits_text(contractor_id) + "Can do\n"
	if lines.is_empty():
		text += "Talk with you; nothing more\n"
	for line in lines:
		text += "· " + line + "\n"
	return text + "Ask: E, or say “%s, what can you do?”" % Records.contractor_name(world, contractor_id)

func _process(delta: float) -> void:
	clock -= delta
	if clock > 0.0 or world == null or world.player == null:
		return
	clock = INTERVAL
	var eye: Vector3 = world.player.global_position
	var look: Transform3D = world.player.camera.global_transform if world.player.camera != null else world.player.global_transform
	for contractor_id in world.bodies:
		var body: Node3D = world.bodies[contractor_id]
		if not is_instance_valid(body) or body.get("nameplate") == null:
			continue
		var zone := Proximity.zone(eye, body.global_position)
		body.set_state_word(state_word(contractor_id).to_lower() if Proximity.shows(zone, Proximity.NOTICE) else "")
		var near := Proximity.shows(zone, Proximity.READ)
		var asking := near and Proximity.facing(look, body.global_position)
		# A line it just said in a thread (scripts/meetings.gd) takes the card's place over its plate meanwhile.
		var meetings = world.get("meetings")
		if meetings != null and meetings.speaking(contractor_id):
			asking = false
		(body.nameplate as Node).call("set_ask", can_do_text(contractor_id) if near else "", asking)

## The words as they show now for `contractor_id`: its plate, and the card while it shows (tests and tools).
func words(contractor_id: String) -> String:
	var body = world.bodies.get(contractor_id)
	if body == null or body.get("nameplate") == null:
		return ""
	var plate: Node = body.nameplate
	var shown: String = plate.text
	if plate.ask_shown:
		shown += "\n" + plate.ask_text
	return shown
