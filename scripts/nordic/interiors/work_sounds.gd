extends Node3D
## The quiet clicks of a keyboard in use (2026-10-08): synthesised here (no recording, nothing downloaded), a few short
## variations of a soft plastic tick played at the keyboard as the hands strike keys (scripts/characters/work_pose.gd
## `tapped`). Heard only near it: nothing plays while the owner is further than REACH metres away, and it falls off
## quickly within that. Like the hands, it sounds only while a routine is following a record of work.
const Ambience = preload("res://scripts/nordic/ambience.gd")

const RATE := 22050
## Within this far (metres) of the owner's eye it plays; quiet even then.
const REACH := 5.0
const VOLUME_DB := -21.0
const VARIANTS := 5

static var _ticks: Array[AudioStreamWAV] = []

var players: Array[AudioStreamPlayer3D] = []
var _next := 0
## How many clicks it played (the tests).
var played := 0

func _ready() -> void:
	if _ticks.is_empty():
		for k in VARIANTS:
			_ticks.append(tick(k))
	for k in 3:
		var player := AudioStreamPlayer3D.new()
		player.name = "Click%d" % k
		player.bus = Ambience.ROOM_BUS if AudioServer.get_bus_index(Ambience.ROOM_BUS) >= 0 else &"Master"
		player.unit_size = 0.6
		player.max_distance = REACH
		player.volume_db = VOLUME_DB
		player.attenuation_model = AudioStreamPlayer3D.ATTENUATION_INVERSE_SQUARE_DISTANCE
		player.doppler_tracking = AudioStreamPlayer3D.DOPPLER_TRACKING_DISABLED
		add_child(player)
		players.append(player)

## One key's tick: a click of filtered noise over a short low knock, its pitch and decay a little different each time.
static func tick(variant: int) -> AudioStreamWAV:
	var rng := RandomNumberGenerator.new()
	rng.seed = 7919 + variant * 31
	var length := 0.05
	var count := int(RATE * length)
	var data := PackedByteArray()
	data.resize(count * 2)
	var knock := rng.randf_range(180.0, 260.0)
	var bright := rng.randf_range(0.35, 0.6)
	var low := 0.0
	var samples := PackedFloat32Array()
	samples.resize(count)
	var top := 0.0
	for i in count:
		var t := float(i) / RATE
		var noise := rng.randf_range(-1.0, 1.0)
		# A one-pole low-pass over the noise: a soft plastic tick, not a hiss.
		low += (noise - low) * bright
		var v := low * exp(-t / 0.006) + 0.5 * sin(TAU * knock * t) * exp(-t / 0.012)
		samples[i] = v
		top = maxf(top, absf(v))
	for i in count:
		data.encode_s16(i * 2, int(clampf(samples[i] / maxf(top, 1e-6) * 0.7, -1.0, 1.0) * 32767.0))
	var stream := AudioStreamWAV.new()
	stream.format = AudioStreamWAV.FORMAT_16_BITS
	stream.mix_rate = RATE
	stream.stereo = false
	stream.data = data
	return stream

## A click, if the owner is near.
func click() -> void:
	if players.is_empty() or not is_inside_tree():
		return
	var camera := get_viewport().get_camera_3d()
	if camera == null or camera.global_position.distance_to(global_position) > REACH:
		return
	var player := players[_next]
	_next = (_next + 1) % players.size()
	player.stream = _ticks[randi() % _ticks.size()]
	player.pitch_scale = randf_range(0.92, 1.1)
	player.play()
	played += 1
