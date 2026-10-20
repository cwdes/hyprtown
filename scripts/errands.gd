extends Node
## Errands in the world (DECISIONS 166): agents walking to each other, only from the Agora server's records
## (sidecar/agora_sidecar/errands.py, the `errands` report). No record, no walk.
## - An errand that is "walking" or "talking" sends its visitor (the record's `from`) over to its host (`to`), wherever
##   the host is (scripts/residents.gd go_ask with the errand's id). One visitor carries every errand it has for the same
##   host in one walk, as the server batched them; while the record says it waits at the door (`travel.waiting`: the
##   host is talking with someone else), it stands off by the door until its turn.
## - A handoff (the Mailman's records delivery to the Lab) is carried: an envelope in the visitor's right hand, one per
##   errand up to three, in the sender's colour.
## - There, the record's own lines (fixed templates the server filled from the record, never a model's words) are said
##   one after another over the speakers' heads, each talking with its hands a moment, aloud in their voices when you
##   are within earshot and spoken replies are on. The host turns to the visitor: a free host stops and faces it, a host
##   at its bench or desk stays at its work and only turns its head (scripts/characters/notice.gd `visitor`).
## - Once the record has moved past talking (accepted, declined, working, done or stuck) and every line is said, an
##   accepted handoff's envelope passes to the host's hand and is put away, and the visitor goes back to its routine (the
##   companion to its mode). What the host does next is its own records' (the Analyst at its desk only while its job
##   runs: scripts/nordic/interiors/lab_routine.gd).
## - Offline, an errand no longer in the report, or one that ended before the visitor got there: the walk ends where it
##   is and nothing is said or handed over.
const Settings = preload("res://scripts/ui/settings.gd")
const Couriers = preload("res://scripts/couriers.gd")
const Kit = preload("res://scripts/geometry.gd")
const Residents = preload("res://scripts/residents.gd")
const WorkPose = preload("res://scripts/characters/work_pose.gd")
## An envelope in the palm (WorkPose.in_palm's frame): its face (+Z) out of the palm, its long side (X) along the fingers.
const IN_PALM := Basis(Vector3(0, 0, 1), Vector3(1, 0, 0), Vector3(0, 1, 0))

## States in which the visitor is on its way or talking.
const ON_FOOT := ["walking", "talking"]
## Seconds between one line and the next, how long a speaker talks with its hands, and how long they stand after the
## last line before parting.
const LINE_GAP := 2.8
const TALK_SECONDS := 2.2
const LINGER := 2.5
## How long the host holds a handed-over envelope before it is put away.
const HOLD_SECONDS := 2.0
## A visitor on an errand walks a little briskly (m/s; scripts/walker.gd's own pace is 1.25).
const ERRAND_PACE := 1.45
## Within this many metres of either of them you hear the lines (as a meeting's, scripts/meetings.gd).
const EARSHOT := 4.0

var world: Node3D
## Visits now, by visitor id: {host, ids: [errand ids], said: {errand id: lines said}, next_line: seconds until the
## next may be said, linger: seconds left after the last (-1 while lines remain), envelope: Node3D, holder: id, pace}.
var visits := {}
## Errand records by id, as last reported.
var records := {}
## Errands whose visit has started this session (each walks once) and whose envelope was handed over.
var started := {}
## Lines said this session (the tests): [[who, text]].
var spoken: Array = []

func setup(owner_world: Node3D) -> void:
	world = owner_world
	world.sidecar.errands_changed.connect(on_errands)
	world.sidecar.state_changed.connect(func(_state: String, _detail: String):
		if not world.sidecar.is_ready():
			end_all())

# ---- the records ----------------------------------------------------------------------------------------------------

func on_errands(report: Dictionary) -> void:
	if not world.sidecar.is_ready():
		end_all()
		return
	records.clear()
	for item in report.get("items", []):
		if item is Dictionary and str(item.get("id", "")) != "":
			records[str(item["id"])] = item
	# Visits that lost their record, or whose errands all went stuck with nothing said, end where they are. (The
	# server's modelled walk may arrive and be answered before the body gets there: then the visitor still walks on and
	# says what the record says once there.)
	for visitor in visits.keys():
		var visit: Dictionary = visits[visitor]
		visit["ids"] = visit["ids"].filter(func(id): return records.has(id))
		var dropped: bool = visit["ids"].all(func(id): return str(records[id].get("state", "")) == "stuck" \
			and records[id].get("lines", []).is_empty())
		if visit["ids"].is_empty() or dropped:
			part(visitor, false)
	# New walks: a record on foot, its visit not started this session.
	for id in records:
		var item: Dictionary = records[id]
		if str(item.get("state", "")) not in ON_FOOT or started.has(id):
			continue
		var visitor := str(item.get("from", ""))
		var host := str(item.get("to", ""))
		if visits.has(visitor):
			if str(visits[visitor]["host"]) == host:
				started[id] = true
				visits[visitor]["ids"].append(id)
				refresh_envelope(visitor)
			continue  # on another errand: this one waits for the next report after that visit
		begin(visitor, host, id)
	# The door: a visitor waits off while its record says so.
	for visitor in visits:
		var waiting := false
		for id in visits[visitor]["ids"]:
			var item: Dictionary = records[id]
			waiting = waiting or (str(item.get("state", "")) == "walking" and item.get("travel", {}).get("waiting", false))
		var r = world.residents.residents.get(visitor)
		if r != null and r.state == "ask":
			r.ask_gap = Residents.DOOR_GAP if waiting else Residents.MEET_GAP

func begin(visitor: String, host: String, id: String) -> void:
	started[id] = true
	if not world.residents.go_ask(host, visitor, id):
		return  # no body here, held still, or busy on something that outranks it: the record stands on its own
	var r = world.residents.residents.get(visitor)
	var visit := {"host": host, "ids": [id], "said": {}, "next_line": 0.0, "linger": -1.0, "envelope": null,
		"holder": visitor, "hold_left": -1.0, "pace": r.walker.walk_speed}
	r.walker.walk_speed = maxf(r.walker.walk_speed, ERRAND_PACE)
	visits[visitor] = visit
	refresh_envelope(visitor)
	var headline := str(records[id].get("headline", ""))
	if headline != "":
		world.ui.toast(headline, "", Callable(), 6.0)

func end_all() -> void:
	for visitor in visits.keys():
		part(visitor, false)

# ---- each frame -----------------------------------------------------------------------------------------------------

func _process(delta: float) -> void:
	for visitor in visits.keys():
		var visit: Dictionary = visits[visitor]
		var r = world.residents.residents.get(visitor)
		if r == null or not is_instance_valid(r.body) or r.state != "ask" or str(r.errand) == "":
			part(visitor, false)  # the walk was taken over (coming to find you) or given up
			continue
		hold(visit)
		var host = world.residents.residents.get(visit["host"])
		look(host, r if world.residents.arrived_at(visitor) else null)
		if not world.residents.arrived_at(visitor):
			continue
		visit["next_line"] -= delta
		if visit["hold_left"] >= 0.0:
			visit["hold_left"] -= delta
		if visit["next_line"] <= 0.0 and say_next(visit):
			visit["next_line"] = LINE_GAP
			continue
		if visit["next_line"] > 0.0 or pending(visit):
			continue
		hand_over(visitor, visit)
		if visit["linger"] < 0.0:
			visit["linger"] = LINGER
		visit["linger"] -= delta
		if visit["linger"] <= 0.0 and visit["hold_left"] <= 0.0:
			part(visitor, true)

## The next line of the visit's errands not yet said (the record's own words), over its speaker's head.
func say_next(visit: Dictionary) -> bool:
	for id in visit["ids"]:
		var lines: Array = records[id].get("lines", [])
		var said: int = visit["said"].get(id, 0)
		if said < lines.size():
			visit["said"][id] = said + 1
			var line: Dictionary = lines[said]
			say(str(line.get("who", "")), str(line.get("text", "")))
			return true
	return false

## Whether any of its errands is still on foot (the receiver hasn't answered yet), or has lines not yet said.
func pending(visit: Dictionary) -> bool:
	for id in visit["ids"]:
		var item: Dictionary = records[id]
		if str(item.get("state", "")) in ON_FOOT or visit["said"].get(id, 0) < item.get("lines", []).size():
			return true
	return false

func say(who: String, words: String) -> void:
	if who == "" or words == "":
		return
	spoken.append([who, words])
	world.meetings.say_over(who, words)
	var r = world.residents.residents.get(who)
	if r != null:
		r.talk_timer = TALK_SECONDS
	var body: Node3D = world.bodies.get(who)
	if body != null and is_instance_valid(body) and Settings.voice_speaks() \
			and world.player.global_position.distance_to(body.global_position) <= EARSHOT:
		world.voice.narrate(who, words)

## The host's head on the visitor while they talk (its body stays at its work), or let go.
func look(host, visitor) -> void:
	if host == null or not is_instance_valid(host.body):
		return
	var notice = host.body.get("notice")
	if notice == null:
		return
	if visitor != null and is_instance_valid(visitor.body):
		notice.visitor = visitor.body.global_position + Vector3(0.0, 1.55, 0.0)
		notice.engaged = true
	elif notice.visitor != Vector3.INF:
		notice.visitor = Vector3.INF
		notice.engaged = false

## The walk is over: the visitor back to its routine (or the companion to its mode), the host's head let go, the
## envelope put away.
func part(visitor: String, talked: bool) -> void:
	var visit: Dictionary = visits.get(visitor, {})
	visits.erase(visitor)
	if visit.is_empty():
		return
	put_away(visit)
	look(world.residents.residents.get(visit["host"]), null)
	var r = world.residents.residents.get(visitor)
	if r == null or not is_instance_valid(r.body):
		return
	r.walker.walk_speed = visit["pace"]
	if r.state == "ask" and str(r.errand) != "":
		world.residents.finish_ask(r)
	if not talked:
		r.talk_timer = 0.0

# ---- the envelope -----------------------------------------------------------------------------------------------------

## As many envelopes (up to three) as the visit's handoffs, in the sender's colour, in the visitor's right hand.
func refresh_envelope(visitor: String) -> void:
	var visit: Dictionary = visits.get(visitor, {})
	if visit.is_empty():
		return
	var count := 0
	for id in visit["ids"]:
		if str(records[id].get("purpose", "")) == "handoff":
			count += 1
	if count == 0 or visit["holder"] != visitor:
		return
	put_away(visit)
	var record: Dictionary = world.contractor_record(visitor)
	var tint := Color(str(record.get("accent", "bdc9ac")))
	var bundle := Node3D.new()
	bundle.name = "ErrandEnvelope"
	for index in clampi(count, 1, 3):
		var piece := MeshInstance3D.new()
		piece.name = "Envelope%d" % index
		piece.mesh = Kit.cached("envelope|%s" % tint.to_html(), func(): return Couriers.envelope_mesh(tint))
		piece.material_override = Kit.vertex_color(0.7)
		piece.position = Vector3((index - (clampi(count, 1, 3) - 1) * 0.5) * 0.055, index * 0.02, -index * 0.01)
		piece.rotation.z = deg_to_rad([0.0, -10.0, 9.0][index])
		bundle.add_child(piece)
	var body: Node3D = world.bodies.get(visitor)
	if body == null or not is_instance_valid(body):
		return
	body.add_child(bundle)
	bundle.scale = Vector3.ONE * 0.9
	visit["envelope"] = bundle
	hold(visit)

## Whether the envelope's holder is in hand now (the bones move every frame).
func hold(visit: Dictionary) -> void:
	var bundle: Node3D = visit.get("envelope")
	if bundle == null or not is_instance_valid(bundle):
		return
	var body := bundle.get_parent() as Node3D
	var skeleton: Skeleton3D = body.get("skeleton") if body != null else null
	var bone := skeleton.find_bone("DEF-hand.R") if skeleton else -1
	if bone < 0:
		bundle.position = Vector3(0.24, 1.0, 0.18) + Couriers.IN_HAND
		bundle.basis = Basis(Vector3.RIGHT, deg_to_rad(-12.0)).scaled(bundle.basis.get_scale())
		return
	# In the palm under the thumb, the envelopes' faces out of it and their long side along the fingers (2026-10-10:
	# they hung a little way off the hand bone, whichever way the hand turned).
	if not visit.has("palm") or visit.get("palm_of") != body:
		visit["palm"] = WorkPose.in_palm(skeleton, 1)
		visit["palm_of"] = body
	var palm: Transform3D = visit["palm"]
	var hand: Transform3D = skeleton.global_transform * skeleton.get_bone_global_pose(bone)
	var at := hand * Transform3D(palm.basis * IN_PALM, palm.origin + palm.basis.z * 0.03)
	var size := bundle.basis.get_scale()
	bundle.global_transform = Transform3D(at.basis.orthonormalized().scaled(size), at.origin)

## An accepted handoff passes to the host's hand, held a moment, then put away (it is in the host's records now).
func hand_over(visitor: String, visit: Dictionary) -> void:
	var bundle: Node3D = visit.get("envelope")
	if bundle == null or not is_instance_valid(bundle) or visit["holder"] != visitor:
		return
	var accepted := false
	for id in visit["ids"]:
		var item: Dictionary = records[id]
		if str(item.get("purpose", "")) == "handoff" and str(item.get("state", "")) in ["accepted", "working", "done"]:
			accepted = true
	if not accepted:
		return
	var host: Node3D = world.bodies.get(visit["host"])
	if host == null or not is_instance_valid(host):
		return
	bundle.reparent(host, false)
	visit["holder"] = visit["host"]
	visit["hold_left"] = HOLD_SECONDS
	hold(visit)

func put_away(visit: Dictionary) -> void:
	var bundle: Node3D = visit.get("envelope")
	visit["envelope"] = null
	if bundle != null and is_instance_valid(bundle):
		bundle.queue_free()
