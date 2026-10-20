extends Node
## Plays an agent's spoken reply (DECISIONS 97) as it arrives from the Agora server, piece by piece: from the agent's
## body in the world (an AudioStreamPlayer3D at its head) when the body is within earshot of the player, otherwise
## flat, as from the chat panel. `playing` is true only while sound is really coming out; the indicators follow it.
signal started(request_id: String, contractor_id: String)
signal finished(request_id: String, contractor_id: String)

## Beyond this many metres from the player an agent's voice is played flat (from the panel), not from its body.
const EARSHOT := 14.0

var world: Node3D
var request_id := ""
var contractor_id := ""
var volume := 0.8
## The agent's own loudness from its voice (data/voices.json), 0..1.
var agent_volume := 1.0
var playing := false
var _queue: Array[AudioStreamWAV] = []
var _last_seen := false
var _player: Node
var _expected := 0

func setup(owner_world: Node3D) -> void:
	world = owner_world

## A piece of the reply: 16-bit mono PCM at `rate`. Pieces of another reply than the one playing replace it.
func enqueue(message: Dictionary) -> void:
	var request := str(message.get("request_id", ""))
	if request != request_id:
		stop()
		request_id = request
		contractor_id = str(message.get("contractor_id", ""))
		_expected = 0
	if int(message.get("seq", -1)) != _expected:
		return  # out of order or a repeat: never play a piece twice
	_expected += 1
	var stream := AudioStreamWAV.new()
	stream.format = AudioStreamWAV.FORMAT_16_BITS
	stream.mix_rate = int(message.get("rate", 24000))
	stream.stereo = false
	stream.data = Marshalls.base64_to_raw(str(message.get("data", "")))
	_queue.append(stream)
	_last_seen = bool(message.get("last", false))
	if not playing:
		_play_next()

## Stops speaking now and forgets the rest.
func stop() -> void:
	_queue.clear()
	_last_seen = false
	var was := playing
	playing = false
	if is_instance_valid(_player):
		_player.queue_free()
	_player = null
	if was:
		finished.emit(request_id, contractor_id)
	request_id = ""
	contractor_id = ""

func _play_next() -> void:
	if _queue.is_empty():
		var was := playing
		playing = false
		if is_instance_valid(_player):
			_player.queue_free()
		_player = null
		if was and _last_seen:
			var done_request := request_id
			var done_contractor := contractor_id
			request_id = ""
			contractor_id = ""
			finished.emit(done_request, done_contractor)
		return
	var stream: AudioStreamWAV = _queue.pop_front()
	if not is_instance_valid(_player):
		_player = _make_player()
	_player.stream = stream
	_player.volume_db = linear_to_db(maxf(0.0001, volume * agent_volume))
	_player.play()
	if not playing:
		playing = true
		started.emit(request_id, contractor_id)

func _make_player() -> Node:
	var body: Node3D = world.bodies.get(contractor_id) if world and "bodies" in world else null
	var near: bool = body != null and is_instance_valid(body) and world.player != null \
		and world.player.global_position.distance_to(body.global_position) <= EARSHOT
	var player: Node
	if near:
		var spatial := AudioStreamPlayer3D.new()
		spatial.name = "Voice"
		spatial.position = Vector3(0, maxf(1.2, float(body.get("height")) * 0.92 if body.get("height") else 1.6), 0)
		spatial.unit_size = 4.0
		spatial.max_distance = EARSHOT * 3.0
		spatial.attenuation_model = AudioStreamPlayer3D.ATTENUATION_INVERSE_DISTANCE
		body.add_child(spatial)
		player = spatial
	else:
		var flat := AudioStreamPlayer.new()
		flat.name = "Voice"
		add_child(flat)
		player = flat
	player.finished.connect(_play_next)
	return player
