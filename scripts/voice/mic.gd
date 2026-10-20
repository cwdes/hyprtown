extends Node
## The microphone, open only while the user holds push-to-talk (DECISIONS 97). An AudioStreamMicrophone plays into a
## muted bus of its own ("VoiceIn") whose AudioEffectCapture hands this node the frames; it turns them into 16-bit
## mono PCM, at 16 kHz when the mix rate divides evenly (48 kHz, 32 kHz), else at the mix rate. Nothing is written
## anywhere: the bytes go to the Agora server and are gone.
##
## Bluetooth headsets (DECISIONS 152): holding the key makes the headset switch from its music profile to its headset
## profile, which takes a moment and sometimes fails, and until then the microphone delivers digital silence (or
## nothing). While the first frames are silent on a device that may be Bluetooth, this node drops them (they are not
## part of the recording), says it is waking the microphone, and re-opens the stream once if the device list changes or
## nothing has come after WARM_REOPEN seconds. A recording that is silent from end to end is reported by silent().
##
## Which device (DECISIONS 172): the one the owner picked while it is plugged in; otherwise Automatic, the best wired,
## USB or 2.4 GHz-dongle input there is (scripts/voice/mic_devices.gd), never a Bluetooth headset's microphone, which
## this PC can't carry while the game plays sound; the system default only when there is nothing better. The device is
## set on the audio server before the stream opens, so a Bluetooth headset's microphone is never opened when another is
## in use and the headset stays in its full-quality music mode. While Voice is on and nothing is being recorded, the
## device list is looked at every few seconds: a USB input plugged in that Automatic now prefers is switched to, and
## said once ("Using your USB microphone").
##
## Tests feed it frames with feed() instead of a microphone (headless Godot has none).
signal devices_changed
const Settings = preload("res://scripts/ui/settings.gd")
const MicDevices = preload("res://scripts/voice/mic_devices.gd")
const BUS := "VoiceIn"
const TARGET_RATE := 16000
## A frame this quiet (peak) is digital silence; a whole recording below this RMS (about -54 dBFS) is silence too.
const SILENT_PEAK := 0.0005
const SILENT_RMS := 0.002
## How long the microphone may stay silent before "Waking the microphone…" shows, before it is re-opened (once), and
## before the wait is given up (and silence is recorded as silence).
const WARM_NOTICE := 0.3
const WARM_REOPEN := 0.8
const WARM_GIVE_UP := 4.0

var player: AudioStreamPlayer
var capture: AudioEffectCapture
## Whether the microphone is open now.
var open := false
## The rate the PCM is at, and how many mix frames make one of its samples.
var rate := TARGET_RATE
var step := 1
## The loudness of the last frames read (RMS, 0..1): the listening indicator shows it, so it moves only with sound.
var level := 0.0
## The input device in use ("Default" is the system's), and whether the first silence is being waited out.
var device := "Default"
var warming := false
var open_seconds := 0.0
## Seconds of silent pre-roll dropped, and whether the stream was re-opened.
var skipped := 0.0
var reopened := false
## Keeps the input stream open while Voice is on ("Keep mic ready"), for headsets that switch profiles slowly.
var keep_ready := false
## Where the input devices come from, and their names and kinds (pactl; tests replace both).
var device_lister := func() -> PackedStringArray: return AudioServer.get_input_device_list()
var info_reader := func() -> Dictionary: return MicDevices.read_info() if available() else {}
## What pactl said about each input ({id: {label, bus, form, plugged…}}), for the device list it was read for.
var info := {}
var _info_for := PackedStringArray()
var _info_task := -1
## Whether the device in use was chosen by Automatic (not the owner), and inputs that gave only digital silence when
## Automatic used them (left out of Automatic for the rest of the session).
var automatic := true
var no_signal := {}
## The device list as last looked at between recordings, and the inputs Automatic has already announced.
var _known := PackedStringArray()
var announced := {}
## Seconds between looks at the device list between recordings.
const LOOK_EVERY := 2.0
var _look := 0.0
var _devices := PackedStringArray()
var _poll := 0.0
var _energy := 0.0
var _count := 0
var _peak := 0.0
var _pending := PackedByteArray()

func _ready() -> void:
	var mix := int(AudioServer.get_mix_rate())
	step = maxi(1, mix / TARGET_RATE) if mix % TARGET_RATE == 0 else 1
	rate = mix / step
	var index := AudioServer.get_bus_index(BUS)
	if index < 0:
		AudioServer.add_bus()
		index = AudioServer.bus_count - 1
		AudioServer.set_bus_name(index, BUS)
		# Muted: the capture effect still sees the microphone, the speakers never play it.
		AudioServer.set_bus_mute(index, true)
		AudioServer.add_bus_effect(index, AudioEffectCapture.new())
	capture = AudioServer.get_bus_effect(index, 0) as AudioEffectCapture
	player = AudioStreamPlayer.new()
	player.name = "Microphone"
	player.bus = BUS
	add_child(player)

## Opens the microphone. False where Godot has no audio input (headless, or input disabled).
func start() -> bool:
	begin_recording()
	if not available():
		return false
	if player.stream == null:
		player.stream = AudioStreamMicrophone.new()
	if capture:
		capture.clear_buffer()
	if not player.playing:
		player.play()
	open = true
	return true

## Clears the last recording's state and picks the device (start() does this; tests call it alone).
func begin_recording() -> void:
	_pending = PackedByteArray()
	level = 0.0
	_energy = 0.0
	_count = 0
	_peak = 0.0
	skipped = 0.0
	open_seconds = 0.0
	reopened = false
	device = apply_device()
	_devices = device_lister.call()
	warming = may_be_bluetooth(device)
	refresh_info(_devices, true)  # a jack plugged in since is seen by the next press

func stop() -> void:
	open = false
	warming = false
	if player and player.playing and not keep_ready:
		player.stop()

## The saved input device while it is plugged in, else Automatic's choice (the system's when there is none). Set on
## the audio server, before any stream opens.
func apply_device() -> String:
	var chosen := choose()
	if available() and AudioServer.input_device != chosen:
		AudioServer.input_device = chosen
	return chosen

## The device to use now (see the header), without setting it.
func choose() -> String:
	var ids: PackedStringArray = device_lister.call()
	var wanted := Settings.mic_device()
	automatic = wanted == "" or not wanted in ids
	return choose_automatic(ids) if automatic else wanted

## Automatic's choice among `ids`: the best wired or USB input, else "Default" (the system's).
func choose_automatic(ids: PackedStringArray) -> String:
	refresh_info(ids)
	var best := MicDevices.best(ids, info, no_signal)
	return best if best != "" else "Default"

## Reads pactl's names and kinds again when the device list has changed (or `force`), off the main thread; the result
## lands in `info` and devices_changed fires.
func refresh_info(ids: PackedStringArray, force := false) -> void:
	if (ids == _info_for and not force) or _info_task >= 0:
		return
	_info_for = ids
	if not available():
		_info_read(info_reader.call())  # headless and tests: at once
		return
	var reader := info_reader
	_info_task = WorkerThreadPool.add_task(func():
		var read: Dictionary = reader.call()
		_info_read.call_deferred(read))

func _info_read(read: Dictionary) -> void:
	if _info_task >= 0:
		WorkerThreadPool.wait_for_task_completion(_info_task)
	_info_task = -1
	if read != info:
		info = read
		devices_changed.emit()

## Between recordings, every LOOK_EVERY seconds: a newly plugged-in USB input that Automatic now prefers is switched to.
## Returns what to say once ("Using your USB microphone (USB Audio Device)."), or "".
func look_for_devices(delta: float) -> String:
	_look += delta
	if _look < LOOK_EVERY or open:
		return ""
	_look = 0.0
	var ids: PackedStringArray = device_lister.call()
	if ids == _known:
		return ""
	var before := _known
	_known = ids
	devices_changed.emit()
	if before.is_empty():
		return ""  # the first look: what was there at the start is no news
	var now := choose()
	if not automatic or now == device or now in before or announced.has(now) \
			or not MicDevices.kind_of(now, info) in ["usb_mic", "usb"]:
		return ""
	announced[now] = true
	device = apply_device()
	return "Using %s (%s)." % [MicDevices.spoken_kind(now, info), label_of(now)]

## The owner's name for a device.
func label_of(id: String) -> String:
	return MicDevices.label_of(id, info)

## Bluetooth microphones, by the names PulseAudio / PipeWire and the headsets give. "Default" counts: it may well be
## one, and waiting out leading silence costs nothing on any other. A wired or USB input (alsa_input.…) never does, a
## USB gaming headset included.
static func may_be_bluetooth(device_name: String) -> bool:
	var lower := device_name.to_lower()
	if lower == "default":
		return true
	if lower.begins_with("alsa_input.") or lower.begins_with("alsa_output."):
		return false
	for word in ["bluez", "bluetooth", "airpods", "headset", "hands-free", "handsfree", "hfp", "a2dp", "buds"]:
		if word in lower:
			return true
	return false

## Keeps the stream open (or closes it) while no recording is made.
func set_keep_ready(on: bool) -> void:
	keep_ready = on
	if not available():
		return
	if on and not player.playing:
		device = apply_device()
		if player.stream == null:
			player.stream = AudioStreamMicrophone.new()
		player.play()
	elif not on and not open and player.playing:
		player.stop()

## Called each frame while recording: reads what has arrived and, while the microphone is still silent, waits, then
## re-opens the stream once (a profile switch makes the device vanish and return, or never answers).
func watch(delta: float) -> void:
	_pull()
	open_seconds += delta
	_poll += delta
	if reopened or not open:
		return
	var changed := false
	if _poll >= 0.25:
		_poll = 0.0
		changed = device_lister.call() != _devices
	if warming and open_seconds >= WARM_GIVE_UP:
		warming = false
	elif warming and open_seconds >= WARM_REOPEN:
		changed = true
	if changed and (warming or _count == 0):
		reopen()

func reopen() -> void:
	reopened = true
	_devices = device_lister.call()
	if not available():
		return
	player.stop()
	device = apply_device()
	if capture:
		capture.clear_buffer()
	player.play()

## Whether "Waking the microphone…" shows: silent for a moment on a device that may be Bluetooth.
func waking() -> bool:
	return open and warming and open_seconds >= WARM_NOTICE

## Nothing but silence was heard in this recording.
func silent() -> bool:
	return _count == 0 or sqrt(_energy / _count) < SILENT_RMS

## What the recording sounded like: {device, rms, peak, skipped, reopened} (no audio).
func summary() -> Dictionary:
	return {"device": device, "rms": snappedf(sqrt(_energy / maxi(_count, 1)), 0.00001), "peak": snappedf(_peak, 0.0001),
		"skipped": snappedf(skipped, 0.01), "reopened": reopened}

## "the system default microphone", or the device's name.
func device_label() -> String:
	return "the system default microphone" if device == "Default" else label_of(device)

## A recording ended: an input Automatic chose that gave nothing but digital silence (an analog jack with nothing really
## in it) is left out of Automatic for the rest of the session.
func recorded(was_silent: bool) -> void:
	if was_silent and automatic and device != "Default" and _peak < SILENT_PEAK \
			and MicDevices.kind_of(device, info) == "analog":
		no_signal[device] = true

## Godot can record here: a real audio driver with input enabled (project.godot's audio/driver/enable_input).
static func available() -> bool:
	return DisplayServer.get_name() != "headless" and bool(ProjectSettings.get_setting("audio/driver/enable_input", false))

## The PCM recorded since the last call (16-bit little-endian mono at `rate`).
func read() -> PackedByteArray:
	_pull()
	var out := _pending
	_pending = PackedByteArray()
	return out

func _pull() -> void:
	if open and capture and player.playing:
		var frames := capture.get_frames_available()
		if frames > 0:
			feed(capture.get_buffer(frames))

## Turns mix frames (stereo, -1..1) into PCM, averaging `step` frames into each sample.
func feed(frames: PackedVector2Array) -> void:
	var count := frames.size() / step
	if count <= 0:
		return
	var bytes := PackedByteArray()
	bytes.resize(count * 2)
	var energy := 0.0
	var peak := 0.0
	var scale := 0.5 / step
	for i in count:
		var sum := 0.0
		for j in step:
			var frame := frames[i * step + j]
			sum += frame.x + frame.y
		var sample := clampf(sum * scale, -1.0, 1.0)
		energy += sample * sample
		peak = maxf(peak, absf(sample))
		bytes.encode_s16(i * 2, int(sample * 32767.0))
	level = sqrt(energy / count)
	if warming:
		if peak < SILENT_PEAK:
			skipped += float(count) / rate  # the headset is still switching: not part of the recording
			level = 0.0
			return
		warming = false
	_energy += energy
	_count += count
	_peak = maxf(_peak, peak)
	_pending.append_array(bytes)
