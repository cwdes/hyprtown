extends Node
## One sound palette (docs/research/case_studies_life.md, action 15; after Season's single palette): a soft glass tone,
## like a finger round a wine glass's rim or a small bowl struck with felt, shared by everything the interface and the
## world announce, so the glass of the panels and the glass houses sound alike. Synthesised here (additive partials of a
## struck glass, a soft attack and a long decay), so there is no recording and nothing to license.
##
## Only real records sound (AGENTS.md: nothing for work the runtime hasn't reported), each as a short motif in E major's
## pentatonic, quiet (a tone's peak about -26 dBFS at the "?" sheet's Normal):
##   "approval"  E5 then B5, an open question: a request newly pending in Work (from the requester's body), but not
##               one that replaces a request already seen (the same thing asked again), or a question newly waiting
##               for you (from its asker's body; a job's question too, DECISIONS 256); at a screen, whatever needs
##               you, rung by its overlay instead (scripts/browser/screen_notices.gd)
##   "reply"     one tone in the agent's own pitch: a contractor's reply has arrived (its `done`), from its body
##   "done"      B5, G#5, E5, resolving: a run of this session's that finished completed (from its contractor's body)
##   "mail"      C#6 then G#5, a small bell: the mail desk sorted new important mail (from the post)
## Where the agent's body is within EARSHOT the tone comes from it (an AudioStreamPlayer3D at its head, so you hear where
## the reply came from, as its voice is: scripts/voice/speaker.gd), otherwise flat, a little quieter. A tone from a
## sample (the offline test server, the labelled sample run: scripts/provenance.gd) is the same note muted, like clay
## rung instead of glass: its fundamental only, shorter and softer. The first report after connecting only sets what
## is known (what was already waiting doesn't ring again), and a reply that is being spoken aloud doesn't chime.
## At a screen only "approval" rings, and only as its overlay rings it (scripts/browser/screen_notices.gd): a reply, a run
## done and mail make no sound there (DECISIONS 257: what came back is a quiet line, news nothing).
## Everything goes through the master bus (the "?" sheet's Sound); headless runs play nothing but keep `played`.
const Provenance = preload("res://scripts/provenance.gd")
const Ambience = preload("res://scripts/nordic/ambience.gd")

## Notes (Hz) in E major's pentatonic, around the fifth octave: soft, not piercing.
const E5 := 659.26
const GS5 := 830.61
const B5 := 987.77
const CS6 := 1108.73
const FS5 := 739.99
const CS5 := 554.37
## Each motif: [[note Hz, delay s, gain dB], ...].
const MOTIFS := {
	"approval": [[E5, 0.0, 0.0], [B5, 0.2, -2.0]],
	"reply": [[0.0, 0.0, 0.0]],
	"done": [[B5, 0.0, -1.0], [GS5, 0.17, -2.0], [E5, 0.34, 0.0]],
	"mail": [[CS6, 0.0, -2.0], [GS5, 0.24, -1.0]],
}
## Each agent's own note for its replies (anyone else's is E5).
const VOICES := {"genesis": B5, "builder": E5, "correspondent": GS5}
## A struck glass: partials (ratio to the fundamental), their levels and decays (s). The 2.76 and 5.4 partials are the
## inharmonic ones that make it glass rather than a sine; a beat of 0.7 Hz on the fundamental gives it its shimmer.
const PARTIALS := [[1.0, 1.0, 1.9], [2.0, 0.1, 0.9], [2.76, 0.2, 0.7], [5.4, 0.05, 0.3]]
const ATTACK := 0.012
const LENGTH := 2.2
const RATE := 32000
## The tone's peak (dBFS) before the master volume; flat (from the panel) a little under it.
const LEVEL := -26.0
const FLAT_DB := -3.0
## A sample's muted tone: this much quieter.
const SAMPLE_DB := -4.0
## Within this many metres of the player a tone comes from the body (as the voice: speaker.gd EARSHOT is 14).
const EARSHOT := 25.0
## Each motif rings at most once in this many seconds (a burst of records is one chime).
const SPACING := 1.5

var world: Node
var sidecar: Node
## What has sounded, newest last (at most 32): {"motif", "from" (contractor id, "post" or ""), "positional", "sample",
## "time"}. Tests and the motion review read it.
var played: Array[Dictionary] = []
## What the records already said, so only news rings: pending approval ids, running runs, important mail uids.
var _pending := {}
var _asked := {}
## Every request seen waiting this session: one that replaces one of them (its payload's `replaces`: the same publish
## asked again on newer commits, sidecar publish.py) is not news and doesn't ring again (DECISIONS 259).
var _seen_approvals := {}
var _running := {}
var _mail_seen := {}
var _known_approvals := false
var _known_questions := false
var _known_mail := false
var _last := {}
var _clock := 0.0
static var _tones := {}
static var _tones_lock := Mutex.new()
static var _task := -1

func _init() -> void:
	name = "Chimes"

func setup(owner_world: Node) -> void:
	world = owner_world
	sidecar = world.get("sidecar")
	# The tones are made off the main thread (a few tenths of a second of arithmetic each), once per run of the game.
	if Ambience.audible and _task < 0 and _tones.is_empty():
		_task = WorkerThreadPool.add_task(_make_all)
	if sidecar == null:
		return
	sidecar.approvals_changed.connect(_on_approvals)
	sidecar.questions_changed.connect(_on_questions)
	sidecar.run_changed.connect(_on_run)
	sidecar.mail_changed.connect(_on_mail)
	sidecar.received.connect(_on_message)
	sidecar.state_changed.connect(_on_state)

func _process(delta: float) -> void:
	_clock += delta

func _exit_tree() -> void:
	# The game closing (or the world reloading) waits for the tones being made.
	if _task >= 0:
		WorkerThreadPool.wait_for_task_completion(_task)
		_task = -1

# ---- the records -----------------------------------------------------------------------------------------------------

func _on_state(state: String, _detail: String) -> void:
	# Reconnecting: what is waiting then was waiting before; it doesn't ring again.
	if state != "ready":
		_known_approvals = false
		_known_questions = false
		_known_mail = false

func _on_approvals(approvals: Dictionary) -> void:
	if not sidecar.is_ready():
		return
	var now := {}
	for record in approvals.get("items", []):
		if str(record.get("status", "")) == "pending":
			now[str(record.get("id", ""))] = record
	# At a screen the overlay chimes for what needs you, at most once a minute (scripts/browser/screen_notices.gd).
	var screen_use = world.get("screen_use")
	if _known_approvals and not (screen_use != null and screen_use.in_use()):
		for id: String in now:
			var record: Dictionary = now[id]
			var payload = record.get("payload", {})
			var replaces := str(payload.get("replaces", "")) if payload is Dictionary else ""
			if not _pending.has(id) and not (replaces != "" and _seen_approvals.has(replaces)):
				ring("approval", str(record.get("requested_by", "")), Provenance.is_sample(sidecar, record))
				break
	for id: String in now:
		_seen_approvals[id] = true
	_pending = now
	_known_approvals = true

func _on_questions(questions: Dictionary) -> void:
	if not sidecar.is_ready():
		return
	var now := {}
	for record in questions.get("items", []):
		if str(record.get("status", "")) == "with_you":
			now[str(record.get("id", ""))] = record
	var screen_use = world.get("screen_use")
	if _known_questions and not (screen_use != null and screen_use.in_use()):
		for id: String in now:
			if not _asked.has(id):
				ring("approval", str(now[id].get("asker", "")), Provenance.is_sample(sidecar, now[id]))
				break
	_asked = now
	_known_questions = true

func _on_run(run: Dictionary) -> void:
	var id := str(run.get("id", ""))
	var status := str(run.get("status", ""))
	if status == "running":
		_running[id] = true
		return
	if _running.has(id):
		_running.erase(id)
		if status == "completed":
			ring("done", str(run.get("contractor_id", "")), Provenance.is_sample(sidecar, run))

func _on_mail(mail: Dictionary) -> void:
	if not sidecar.is_ready():
		return
	var fresh := []
	for record in mail.get("important", []):
		var uid := str(record.get("uid", ""))
		if bool(record.get("fresh", false)) and not _mail_seen.has(uid):
			fresh.append(uid)
		_mail_seen[uid] = true
	if _known_mail and not fresh.is_empty():
		ring("mail", "post", bool(mail.get("status", {}).get("sample", false)) or Provenance.is_sample(sidecar))
	_known_mail = true

func _on_message(message: Dictionary) -> void:
	if str(message.get("type", "")) != "done":
		return
	var who := str(message.get("contractor_id", ""))
	if who == "" or str(message.get("stop_reason", "")) in ["error", "cancelled"]:
		return
	# A reply being spoken aloud is heard as the voice; the chime would talk over it.
	var voice = world.get("voice")
	var speaker = voice.get("speaker") if voice != null else null
	if speaker != null and bool(speaker.get("playing")) and str(speaker.get("contractor_id")) == who:
		return
	ring("reply", who, Provenance.is_sample(sidecar))

# ---- sounding --------------------------------------------------------------------------------------------------------

## Rings `motif` from `from` (a contractor's id, "post", or "" for the panel), muted for a sample.
func ring(motif: String, from: String = "", sample := false) -> void:
	if not MOTIFS.has(motif):
		return
	# At a screen only what needs you chimes, rung by its overlay (rule 5): a reply, a run done or mail make no sound.
	var screen_use = world.get("screen_use") if world != null else null
	if motif != "approval" and screen_use != null and screen_use.in_use():
		return
	var key := motif + ":" + from
	if _last.has(key) and _clock - float(_last[key]) < SPACING:
		return
	_last[key] = _clock
	var source := _source(from)
	played.append({"motif": motif, "from": from, "positional": source != null, "sample": sample, "time": _clock})
	if played.size() > 32:
		played.pop_front()
	if not Ambience.audible:
		return
	for note: Array in MOTIFS[motif]:
		var hz := float(note[0])
		if hz <= 0.0:
			hz = float(VOICES.get(from, E5))
		var stream := made(hz, sample)
		if stream == null:
			continue   # still being made (the first seconds after the world opens)
		var gain := LEVEL + float(note[2]) + (SAMPLE_DB if sample else 0.0) + (0.0 if source != null else FLAT_DB)
		_play(stream, gain, float(note[1]), source)

## Where a tone comes from: the contractor's body (or the post) within EARSHOT, else null (flat).
func _source(from: String) -> Node3D:
	var target: Node3D = null
	if from == "post":
		target = world.get_node_or_null("Environment/Buildings/CorrespondentPost") as Node3D
	elif from != "":
		var bodies = world.get("bodies")
		if bodies is Dictionary and bodies.has(from) and is_instance_valid(bodies[from]):
			target = bodies[from]
	var player = world.get("player")
	if target == null or player == null or not target.is_inside_tree():
		return null
	if (player as Node3D).global_position.distance_to(target.global_position) > EARSHOT:
		return null
	return target

func _play(stream: AudioStream, gain_db: float, delay: float, source: Node3D) -> void:
	var player: Node
	if source != null:
		var spatial := AudioStreamPlayer3D.new()
		spatial.name = "Chime"
		# At the head (a body's height, or the post's door a few metres up).
		var height := float(source.get("height")) * 0.92 if source.get("height") else 2.2
		spatial.position = Vector3(0, maxf(height, 1.2), 0)
		spatial.unit_size = 6.0
		spatial.max_distance = EARSHOT * 3.0
		spatial.attenuation_model = AudioStreamPlayer3D.ATTENUATION_INVERSE_DISTANCE
		spatial.doppler_tracking = AudioStreamPlayer3D.DOPPLER_TRACKING_DISABLED
		source.add_child(spatial)
		player = spatial
	else:
		var flat := AudioStreamPlayer.new()
		flat.name = "Chime"
		add_child(flat)
		player = flat
	player.set("stream", stream)
	player.set("volume_db", gain_db)
	player.connect("finished", Callable(player, "queue_free"))
	if delay > 0.0:
		get_tree().create_timer(delay).timeout.connect(func():
			if is_instance_valid(player):
				player.call("play"))
	else:
		player.call("play")

## Every note the motifs and voices use, glass and clay (on a worker thread).
static func _make_all() -> void:
	var notes := {E5: true, GS5: true, B5: true, CS6: true}
	for hz in VOICES.values():
		notes[hz] = true
	for hz in notes:
		for sample in [false, true]:
			tone(hz, sample)

## A tone already made, or null.
static func made(hz: float, sample := false) -> AudioStreamWAV:
	_tones_lock.lock()
	var stream: AudioStreamWAV = _tones.get(_key(hz, sample))
	_tones_lock.unlock()
	return stream

static func _key(hz: float, sample: bool) -> String:
	return "%d:%s" % [roundi(hz * 10.0), sample]

## A glass tone at `hz` (cached): the partials summed with a soft attack, each dying away at its own rate; a sample's is
## the fundamental alone, shorter, like clay.
static func tone(hz: float, sample := false) -> AudioStreamWAV:
	var key := _key(hz, sample)
	var known := made(hz, sample)
	if known != null:
		return known
	var length := LENGTH * (0.5 if sample else 1.0)
	var count := int(length * RATE)
	var data := PackedByteArray()
	data.resize(count * 2)
	var peak := db_to_linear(-1.0)
	var samples := PackedFloat32Array()
	samples.resize(count)
	var top := 0.0
	for i in count:
		var t := float(i) / RATE
		var attack := minf(t / ATTACK, 1.0)
		var v := 0.0
		if sample:
			v = sin(TAU * hz * t) * exp(-t / 0.5)
		else:
			for partial: Array in PARTIALS:
				var f := hz * float(partial[0])
				v += float(partial[1]) * sin(TAU * f * t) * exp(-t / float(partial[2]))
			# The shimmer: a second fundamental a fraction of a hertz off.
			v += 0.35 * sin(TAU * (hz + 0.7) * t) * exp(-t / 1.9)
		# The tail eased to silence in its last tenth.
		var tail := clampf((length - t) / (length * 0.1), 0.0, 1.0)
		v *= attack * attack * (3.0 - 2.0 * attack) * tail
		samples[i] = v
		top = maxf(top, absf(v))
	var scale := peak / maxf(top, 1e-6)
	for i in count:
		data.encode_s16(i * 2, int(clampf(samples[i] * scale, -1.0, 1.0) * 32767.0))
	var stream := AudioStreamWAV.new()
	stream.format = AudioStreamWAV.FORMAT_16_BITS
	stream.mix_rate = RATE
	stream.stereo = false
	stream.data = data
	_tones_lock.lock()
	_tones[key] = stream
	_tones_lock.unlock()
	return stream
