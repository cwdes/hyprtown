extends SceneTree
const Levels = preload("res://scripts/charter_levels.gd")  # the file's levels as the modes the server sends
## Push-to-talk and spoken replies (DECISIONS 97), headless, from messages shaped like the Agora server's (no server
## and no microphone: the test feeds the microphone's frames and reads what would be sent). The talk key and the mic
## button, nothing sent while the words can still be cancelled, words said to nobody shown and never sent, Edit and
## typing taking the words out of the countdown, who you face, and every indicator (the bar, the mic, the composer's
## caption, the agent's nameplate) on only while that thing is really happening.
##   godot --headless --path . --script tests/voice_test.gd
const Wait = preload("res://tests/wait.gd")
const Settings = preload("res://scripts/ui/settings.gd")
const MicDevicesT = preload("res://scripts/voice/mic_devices.gd")
var finished := false
var scene: Node3D
var ui: CanvasLayer
var voice: Node
var sent: Array = []

func _initialize() -> void:
	OS.set_environment("AGORA_PORT", "1")
	run.call_deferred()
	watchdog.call_deferred()

func watchdog() -> void:
	await create_timer(150.0).timeout
	if not finished:
		push_error("Voice test timed out.")
		quit(1)

func frames(count: int = 2) -> void:
	for index in count:
		await process_frame

func key(code: Key, pressed: bool = true, unicode: int = 0) -> InputEventKey:
	var event := InputEventKey.new()
	event.keycode = code
	event.physical_keycode = code
	event.unicode = unicode
	event.pressed = pressed
	return event

func feed(message: Dictionary) -> void:
	scene.sidecar.handle(JSON.stringify(message))

## What was sent since the last call, of one type (and action).
func take(kind: String, action: String = "") -> Array:
	var found := sent.filter(func(m): return m.get("type") == kind and (action == "" or m.get("action") == action))
	sent.clear()
	return found

func bar_text() -> String:
	return voice.bar.label.text if voice.bar.panel.visible else ""

func plate(contractor_id: String) -> String:
	return scene.bodies[contractor_id].nameplate.text if scene.bodies[contractor_id].nameplate else ""

## A second of a 220 Hz tone at the mix rate, as the capture effect would hand it over.
func tone() -> PackedVector2Array:
	var mix := int(AudioServer.get_mix_rate())
	var out := PackedVector2Array()
	out.resize(mix / 5)
	for index in out.size():
		var sample := 0.3 * sin(TAU * 220.0 * index / mix)
		out[index] = Vector2(sample, sample)
	return out

func run() -> void:
	Settings.use_file("")
	scene = load("res://scenes/nordic.tscn").instantiate()
	root.add_child(scene)
	await process_frame
	ui = scene.ui
	voice = scene.voice
	scene.sidecar.set_process(false)
	scene.sidecar.outbox = sent
	voice.test_input = true
	var policy: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://data/charter.json"))
	var records: Array = []
	for record in scene.seed["contractors"]:
		if not policy["grants"].has(record["id"]):
			continue  # not in the charter: the server leaves it out too
		records.append({"id": record["id"], "name": record["name"], "role": record["role"], "description": record["description"],
			"accent": record["accent"], "home_place_id": record["home_place_id"], "origin": "seed", "style": record["style"],
			"slot": -1, "created_by": null, "approved_at": null, "grants": Levels.modes(policy["grants"][record["id"]], policy["capabilities"])})
	feed({"type": "ready", "live": false, "model": "offline-test", "contractors": records.map(func(r): return r["id"])})
	feed({"type": "charter", "capabilities": policy["capabilities"], "delegation": policy["delegation"], "contractors": records})
	var ready := {"ready": true, "detail": "test", "loaded": true}
	feed({"type": "voice", "local": {"stt": ready, "tts": ready}, "cloud": {"stt": {"ready": false, "detail": "later"},
		"tts": {"ready": false, "detail": "later"}}, "models": "/nowhere", "fetch": "python3 tools/fetch_voice.py"})
	await frames()
	await check_quiet_at_rest()
	await check_talk_key()
	await check_nobody()
	await check_cancel()
	await check_send_and_speak()
	await check_yes_to_two()
	await check_panel()
	await check_unavailable()
	await check_facing()
	await check_rebind()
	await check_bluetooth()
	await check_automatic_mic()
	finished = true
	scene.queue_free()
	await process_frame
	Wait.done(self, "PASS: the talk key and the mic button, audio streamed only while held, nothing sent during the countdown or when cancelled, words said to nobody shown then discarded and never sent, Edit and typing ending the countdown, spoken replies played and stopped, who you face, the talk key rebound (never onto a world key), and every indicator only while it is true")

## A Bluetooth headset that is still switching profiles: the silent pre-roll is dropped and "Waking the microphone…"
## shows; a device that vanishes and returns re-opens the stream once; a recording that is all silence is not sent
## as speech and says so, with the way to the picker; sound the server found no words in has its own words.
func check_bluetooth() -> void:
	assert(voice.mic.may_be_bluetooth("bluez_input.80:99:E7:00:00:00.0") and voice.mic.may_be_bluetooth("Wireless Earbuds"))
	assert(voice.mic.may_be_bluetooth("Default") and not voice.mic.may_be_bluetooth("Built-in Audio Analog Stereo"))
	var silence := PackedVector2Array()
	silence.resize(int(AudioServer.get_mix_rate()) / 5)
	voice.begin("key")
	var id: String = voice.utterance
	voice.mic.feed(silence)
	voice.mic.open_seconds = voice.mic.WARM_NOTICE + 0.1
	voice.refresh()
	assert(bar_text().begins_with("Waking the microphone"), "A silent start on a maybe-Bluetooth device says it wakes.")
	assert(voice.mic.read().is_empty() and voice.mic.skipped > 0.15, "The silent pre-roll is not part of the recording.")
	# The device list changes (the profile switch): the stream is re-opened, once.
	var devices := PackedStringArray(["Default", "bluez_input.A"])
	voice.mic.device_lister = func() -> PackedStringArray: return devices
	voice.mic.watch(0.3)
	devices = PackedStringArray(["Default"])
	voice.mic.watch(0.3)
	assert(voice.mic.reopened, "A device that vanished re-opens the microphone.")
	voice.mic.reopened = false
	voice.mic.watch(0.3)
	voice.mic.feed(tone())
	assert(not voice.mic.warming and not voice.mic.read().is_empty(), "The first sound ends the wait and is kept.")
	# All silence from end to end: nothing is sent as speech.
	voice.cancel()
	take("voice")
	voice.begin("key")
	voice.mic.feed(silence)
	voice.end_listening()
	assert(voice.phase == "silent" and take("voice", "end").is_empty(), "A silent recording is never sent to the server.")
	assert(bar_text().begins_with("I didn't hear anything") and voice.bar.picker.visible, "It says so, with the picker.")
	assert("Bluetooth" in bar_text() and voice.silent_details.begins_with("Device"), "Plain words, the detail kept apart.")
	assert(Settings.last_working_mic() == "" or Settings.last_working_mic() != "Default")
	voice.cancel()
	voice.phase = "idle"
	voice.refresh()
	# The server heard sound but found no words.
	voice.begin("key")
	voice.mic.feed(tone())
	voice.end_listening()
	feed({"type": "heard", "id": voice.utterance, "text": "", "to": null, "how": "", "state": "no_words"})
	assert(bar_text().begins_with("I heard sound but no words"))
	voice.phase = "idle"
	voice.refresh()
	take("voice")

## Nothing is shown and the microphone is closed until the user does something.
func check_quiet_at_rest() -> void:
	sent.clear()
	assert(voice.phase == "idle" and not voice.mic.open and bar_text() == "")
	for contractor_id in scene.bodies:
		assert(scene.bodies[contractor_id].voice_cue == "", "No agent shows a voice cue at rest.")
	assert(take("voice").is_empty(), "Nothing is sent at rest (the models are already loaded).")

## Holding the key listens and streams; letting go sends the recording to be heard.
func check_talk_key() -> void:
	root.push_input(key(KEY_V))
	await frames()
	assert(voice.phase == "listening" and voice.source == "key")
	assert(bar_text().begins_with("Listening") and voice.bar.mark.live, "The bar says it listens, with a live mark.")
	var start := take("voice", "start")
	assert(start.size() == 1 and start[0]["rate"] == voice.mic.rate)
	var utterance: String = start[0]["id"]
	voice.mic.feed(tone())
	await create_timer(voice.CHUNK_SECONDS + 0.1).timeout
	var chunks := take("voice", "chunk")
	assert(chunks.size() >= 1 and chunks[0]["id"] == utterance)
	assert(Marshalls.base64_to_raw(chunks[0]["data"]).size() == tone().size() / voice.mic.step * 2)
	assert(voice.mic.level > 0.1, "The level follows the sound fed in.")
	root.push_input(key(KEY_V, false))
	await frames()
	var ended := take("voice", "end")
	assert(ended.size() == 1 and ended[0]["id"] == utterance and ended[0]["engine"] == "local")
	assert(voice.phase == "hearing" and not voice.mic.open and not voice.bar.mark.live, "The microphone closes on release.")
	assert(bar_text() == "Hearing…")
	# A heard message for another recording changes nothing.
	feed({"type": "heard", "id": "someone-else", "text": "hi", "to": "genesis", "how": "named"})
	assert(voice.phase == "hearing")

func talk() -> String:
	voice.begin("key")
	var id: String = voice.utterance
	voice.mic.feed(tone())  # a recording that is all silence is never sent (check_bluetooth)
	voice.end_listening()
	sent.clear()
	return id

## Words said to nobody are shown, then discarded; nothing is ever sent for them.
func check_nobody() -> void:
	feed({"type": "heard", "id": voice.utterance, "text": "what a lovely evening", "to": null, "how": ""})
	assert(voice.phase == "nobody" and bar_text().begins_with("Nobody heard that: “what a lovely evening”"))
	voice.note_left = 0.05
	await Wait.until(self, func(): return voice.phase == "idle")
	assert(bar_text() == "" and take("say").is_empty(), "Unaddressed words never become a message.")

## Esc during the countdown drops the words: nothing is sent.
func check_cancel() -> void:
	var id := talk()
	feed({"type": "heard", "id": id, "text": "Genesis, what's new?", "to": "genesis", "how": "named"})
	assert(voice.phase == "confirming" and bar_text().begins_with("To Genesis: “Genesis, what's new?”"))
	assert(voice.bar.cancel.visible and voice.bar.edit.visible)
	root.push_input(key(KEY_ESCAPE))
	await frames()
	assert(voice.phase == "idle" and bar_text() == "" and take("say").is_empty())

## The countdown ends: the words go as a spoken message; the reply is answered aloud while sound plays, and the
## agent's nameplate says so only then.
func check_send_and_speak() -> void:
	var id := talk()
	feed({"type": "heard", "id": id, "text": "Genesis, what's new?", "to": "genesis", "how": "named"})
	assert(take("say").is_empty(), "Nothing goes before the countdown ends.")
	voice.confirm_left = 0.05
	await Wait.until(self, func(): return voice.phase == "idle")
	var say := take("say")
	assert(say.size() == 1 and say[0]["contractor_id"] == "genesis" and say[0]["text"] == "Genesis, what's new?")
	assert(say[0]["voice"] == true and say[0]["speak"] == true and say[0]["engine"] == "local")
	var request: String = say[0]["request_id"]
	assert(plate("genesis").contains("answering") and bar_text() == "Genesis is answering…")
	feed({"type": "status", "request_id": request, "contractor_id": "genesis", "state": "running"})
	feed({"type": "delta", "request_id": request, "contractor_id": "genesis", "text": "All quiet."})
	feed({"type": "done", "request_id": request, "contractor_id": "genesis", "stop_reason": "end_turn"})
	assert(plate("genesis").contains("answering"), "Still answering while the spoken reply is being made.")
	feed({"type": "voice_reply", "request_id": request, "contractor_id": "genesis", "text": "All quiet.", "volume": 1.0})
	var pcm := PackedByteArray()
	pcm.resize(24000 * 2)  # a second of silence
	feed({"type": "voice_audio", "request_id": request, "contractor_id": "genesis", "seq": 0, "last": true,
		"rate": 24000, "data": Marshalls.raw_to_base64(pcm), "ms": 300})
	await frames()
	assert(voice.speaker.playing and plate("genesis").contains("speaking"))
	assert(bar_text() == "Genesis: All quiet." and voice.bar.stop.visible)
	# A repeated piece is never played twice.
	feed({"type": "voice_audio", "request_id": request, "contractor_id": "genesis", "seq": 0, "last": true,
		"rate": 24000, "data": Marshalls.raw_to_base64(pcm), "ms": 300})
	voice.stop_speaking()
	await frames()
	assert(not voice.speaker.playing and voice.reply.is_empty())
	# The plate goes back to the name (and, within the notice zone, the state word scripts/nordic/agent_asks.gd gives it).
	assert(plate("genesis").begins_with("Genesis") and not plate("genesis").contains("speaking") and bar_text() == "",
		"The cue goes as soon as the sound stops.")
	assert(take("voice", "stop").is_empty(), "A reply that had finished arriving needs no stop.")

## "Yes" to an agent with two jobs waiting for your OK: one approval, the newest, and the note says the other still waits.
func check_yes_to_two() -> void:
	var job := func(id: String, title: String): return {"id": id, "kind": "job.start", "requested_by": "builder",
		"status": "pending", "summary": "Job: " + title, "payload": {"title": title}}
	feed({"type": "approvals", "pending": 2, "items": [job.call("apr_new", "Bluer boats"), job.call("apr_old", "Warmer lamps")]})
	take("resolve")
	assert(voice.approve_job_by_voice("builder", "Yes."))
	var resolved := take("resolve")
	assert(resolved.size() == 1 and resolved[0]["approval_id"] == "apr_new", str(resolved))
	assert(voice.note.contains("“Bluer boats”") and voice.note.contains("One more of its jobs still waits for your OK"), voice.note)
	feed({"type": "approvals", "pending": 0, "items": []})
	voice.phase = "idle"
	voice.note = ""

## With Builder's chat open: the mic button, the words in the composer with the countdown in its caption, and
## typing turning them into a draft that waits for Enter.
func check_panel() -> void:
	ui.show_contractor("builder")
	ui.finish_transitions()
	feed({"type": "history", "contractor_id": "builder", "messages": [], "notes": [], "busy": false})
	await frames()
	var chat = ui.chat
	assert(chat.mic_button.visible and chat.mic_button.get_parent().name == "ComposerRow")
	chat.mic_button.button_down.emit()
	await frames()
	assert(voice.phase == "listening" and voice.source == "button" and chat.mic_icon.live)
	assert(chat.caption.text.begins_with("Listening"))
	chat.mic_button.button_up.emit()  # a click: still listening
	assert(voice.phase == "listening")
	voice.mic.feed(tone())
	chat.mic_button.button_down.emit()  # the second click sends
	chat.mic_button.button_up.emit()
	await frames()
	var ended := take("voice", "end")
	assert(ended.size() == 1 and ended[0]["panel"] == "builder")
	assert(not chat.mic_icon.live and chat.caption.text == "Hearing…")
	feed({"type": "heard", "id": ended[0]["id"], "text": "is the deck done", "to": "builder", "how": "panel"})
	assert(voice.in_composer and chat.input.text == "is the deck done" and bar_text() == "")
	assert(chat.caption.text.begins_with("Sending in 2 s"))
	chat.input.text = "is the deck done yet?"
	chat.on_text_changed()
	assert(voice.phase == "idle" and chat.input.text == "is the deck done yet?")
	await create_timer(voice.CONFIRM_SECONDS + 0.2).timeout
	assert(take("say").is_empty(), "Edited words are a draft: sent only with Enter.")
	chat.input.text = ""
	# Edit from the bar, for words said to someone else than the open chat: they go to that chat, unsent.
	var id := talk()
	feed({"type": "heard", "id": id, "text": "Mailman, any letters?", "to": "correspondent", "how": "named"})
	assert(not voice.in_composer and bar_text().begins_with("To Mailman"))
	voice.edit_heard()
	ui.finish_transitions()
	await frames()
	assert(ui.chat.contractor == "correspondent" and ui.chat.input.text == "Mailman, any letters?")
	await create_timer(voice.CONFIRM_SECONDS + 0.2).timeout
	assert(take("say").is_empty())
	ui.chat.input.text = ""
	ui.close_panel(false)
	await frames()

## Voice off, no models: the key says why, and nothing is recorded or sent.
func check_unavailable() -> void:
	Settings.set_voice_on(false)
	root.push_input(key(KEY_V))
	root.push_input(key(KEY_V, false))
	await frames()
	assert(voice.phase == "note" and bar_text().begins_with("Voice is off") and take("voice").is_empty())
	Settings.set_voice_on(true)
	feed({"type": "voice", "local": {"stt": {"ready": false, "detail": "The model isn't downloaded. In the project folder: python3 tools/fetch_voice.py"},
		"tts": {"ready": false, "detail": "x"}}, "cloud": {}, "models": "/nowhere", "fetch": "python3 tools/fetch_voice.py"})
	sent.clear()
	voice.begin("key")
	assert(voice.phase == "note" and bar_text().contains("fetch_voice.py") and take("voice", "start").is_empty())
	var ready := {"ready": true, "detail": "test", "loaded": true}
	feed({"type": "voice", "local": {"stt": ready, "tts": ready}, "cloud": {}, "models": "/nowhere", "fetch": ""})
	# Typing in a field: the key types, and nobody listens.
	ui.show_contractor("genesis")
	ui.finish_transitions()
	feed({"type": "history", "contractor_id": "genesis", "messages": [], "notes": [], "busy": false})
	await frames()
	ui.chat.input.grab_focus()
	root.push_input(key(KEY_V, true, "v".unicode_at(0)))
	await frames()
	assert(voice.phase != "listening" and ui.chat.input.text == "v", "V types in the composer.")
	ui.chat.input.text = ""
	ui.close_panel(false)
	voice.phase = "idle"
	voice.refresh()
	await frames()

## The contractor in front of the player within a few metres is the one who hears; nobody behind or far away.
func check_facing() -> void:
	var player: CharacterBody3D = scene.player
	var builder: Node3D = scene.bodies["builder"]
	var spot := builder.global_position + Vector3(0, 0, 3.0)
	player.teleport_to(spot, builder.global_position + Vector3(0, 1.6, 0))
	await frames()
	assert(voice.facing_contractor() == "builder", "Facing Builder from 3 m.")
	player.teleport_to(spot, spot + (spot - builder.global_position) + Vector3(0, 1.6, 0))
	await frames()
	assert(voice.facing_contractor() != "builder", "Not with your back to it.")
	player.teleport_to(builder.global_position + Vector3(0, 0, 9.0), builder.global_position + Vector3(0, 1.6, 0))
	await frames()
	assert(voice.facing_contractor() != "builder", "Not from 9 m.")

## The "?" sheet's Talk key takes the next key, but never one the world already uses.
func check_rebind() -> void:
	ui.show_controls()
	ui.finish_transitions()
	await frames()
	var button: Button = ui.content.find_child("TalkKey", true, false)
	assert(button != null and button.text == "V")
	button.pressed.emit()
	root.push_input(key(KEY_E))
	await frames()
	assert(Settings.talk_key() == KEY_V and button.text == "V", "E is the world's.")
	button.pressed.emit()
	root.push_input(key(KEY_K))
	await frames()
	assert(Settings.talk_key() == KEY_K and button.text == "K" and voice.phase == "idle")
	Settings.set_talk_key(KEY_V)
	ui.close_panel(false)
	await frames()

## Automatic (DECISIONS 172): a wired or USB input before the system default, never a Bluetooth headset's microphone;
## an analog jack only when pactl says it is plugged in; a USB microphone plugged in while the game runs is switched to
## and said once; a device the owner picked is never switched away from. Names from pactl in the picker.
func check_automatic_mic() -> void:
	var mic = voice.mic
	var bt := "bluez_input.80:99:E7:00:00:00"
	var analog := "alsa_input.pci-0000_0e_00.6.analog-stereo"
	var usb := "alsa_input.usb-Generic_USB_Audio-00.mono-fallback"
	# Lambdas capture locals by value: the list lives in an array the lister reads.
	var devices := [PackedStringArray(["Default", bt, analog])]
	mic.device_lister = func() -> PackedStringArray: return devices[0]
	var pactl := [{"name": analog, "description": "Built-in Audio Analog Stereo", "active_port": "analog-input-front-mic",
		"ports": [{"name": "analog-input-front-mic", "availability": "not available"}], "properties": {"device.bus": "pci"}},
		{"name": bt, "description": "Wireless Earbuds", "ports": [], "properties": {"device.bus": "bluetooth", "device.api": "bluez5"}},
		{"name": usb, "description": "USB Audio Device", "ports": [], "properties": {"device.bus": "usb"}}]
	mic.info_reader = func() -> Dictionary: return MicDevicesT.parse_info(JSON.stringify(pactl))
	Settings.set_mic_device("")
	mic.refresh_info(devices[0], true)
	assert(mic.choose() == "Default", "Only the earbuds and an empty jack: the system default, as before.")
	pactl[0]["ports"][0]["availability"] = "available"
	mic.refresh_info(devices[0], true)
	assert(mic.choose() == analog, "A mic plugged into the computer's jack is used rather than the Bluetooth headset.")
	assert(mic.label_of(analog) == "Built-in Audio Analog Stereo" and mic.label_of(bt) == "Wireless Earbuds", "pactl's names.")
	# Plugged in while the game runs: switched to, and said once.
	mic.look_for_devices(mic.LOOK_EVERY)
	devices[0] = PackedStringArray(["Default", bt, analog, usb])
	var said: String = mic.look_for_devices(mic.LOOK_EVERY)
	assert(said == "Using your USB microphone (USB Audio Device)." and mic.device == usb, "A USB mic plugged in: used and said (%s)." % said)
	assert(not mic.may_be_bluetooth(usb) and not mic.may_be_bluetooth("alsa_input.usb-SteelSeries_Arctis_7_Headset-00.mono"),
		"A USB gaming headset is never taken for Bluetooth.")
	devices[0] = PackedStringArray(["Default", bt, analog])
	mic.look_for_devices(mic.LOOK_EVERY)
	devices[0] = PackedStringArray(["Default", bt, analog, usb])
	assert(mic.look_for_devices(mic.LOOK_EVERY) == "", "Said once only.")
	# Picked by the owner: kept, even the Bluetooth headset.
	Settings.set_mic_device(bt)
	assert(mic.choose() == bt and not mic.automatic, "A device the owner picked is never switched away from.")
	devices[0] = PackedStringArray(["Default", bt, analog])
	mic.look_for_devices(mic.LOOK_EVERY)
	devices[0] = PackedStringArray(["Default", bt, analog, "alsa_input.usb-Other_Mic-00.mono-fallback"])
	assert(mic.look_for_devices(mic.LOOK_EVERY) == "" and mic.choose() == bt, "Nor when a USB mic is plugged in.")
	# The picker: Automatic naming what it uses, then each input by its name.
	Settings.set_mic_device("")
	devices[0] = PackedStringArray(["Default", bt, usb])
	mic.refresh_info(devices[0], true)
	ui.controls_sheet.show()
	await frames()
	var picker: OptionButton = ui.controls_sheet.mic_picker
	assert(picker.get_item_text(0) == "Automatic: USB Audio Device", "Automatic says what it uses (%s)." % picker.get_item_text(0))
	var shown := []
	for index in picker.item_count:
		shown.append(picker.get_item_text(index))
	assert("Wireless Earbuds (Bluetooth)" in shown and "USB Audio Device" in shown, "Inputs by name (%s)." % [shown])
	ui.close_panel(false)
	await frames()
	mic.device_lister = func() -> PackedStringArray: return AudioServer.get_input_device_list()
	mic.info_reader = func() -> Dictionary: return {}
	Settings.set_mic_device("")
