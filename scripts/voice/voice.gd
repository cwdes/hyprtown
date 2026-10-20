extends Node
## Push-to-talk (DECISIONS 97). Hold the talk key (V unless rebound in the "?" sheet) or the chat's mic button and
## speak; let go and the Agora server transcribes it and says who it was for (sidecar/agora_sidecar/voice/): the
## contractor you named ("Genesis, ..."), else the one whose chat is open, else the one in front of you within a few
## metres. The words show for a moment (CONFIRM_SECONDS) in which Esc or Cancel drops them and Edit puts them in the
## chat to change; then they go to that contractor as an ordinary message, marked as spoken. Words said to nobody are
## shown and discarded: nothing reaches a model unless it was said to someone. The reply to something you said is
## answered aloud, a short summary in the contractor's own voice (scripts/voice/speaker.gd), from its body when you
## are near it; the full reply is in the chat.
##
## Honest indicators only: the microphone is open only while you hold the key or button ("Listening", its mark moving
## with the sound it really hears), "Hearing" only while the server transcribes, "answering" at the agent only while
## the server reports its reply running, and "speaking" only while sound plays. Nothing is shown otherwise.
signal changed

const Mic = preload("res://scripts/voice/mic.gd")
const Speaker = preload("res://scripts/voice/speaker.gd")
const VoiceBar = preload("res://scripts/ui/voice_bar.gd")
const Settings = preload("res://scripts/ui/settings.gd")
const Tokens = preload("res://scripts/ui/tokens.gd")
## What each contractor can do, from its grants: the answer to "<name>, what can you do?" (thesis move 5).
const Asks = preload("res://scripts/asks.gd")
## How long the words wait before they are sent, to cancel or edit them.
const CONFIRM_SECONDS := 2.0
## How long words said to nobody stay on screen before they are discarded, and how long a note stays.
const NOBODY_SECONDS := 5.0
const NOTE_SECONDS := 5.0
## Who you face: the nearest contractor within this many metres and this many degrees of where you look.
const FACING_RANGE := 5.0
const FACING_DEGREES := 50.0
## A recording stops by itself just before the server's limit (60 s).
const MAX_SECONDS := 58.0
const CHUNK_SECONDS := 0.2
## A held button shorter than this was a click: listening goes on until the next click.
const CLICK_SECONDS := 0.35
## The spoken reply hasn't come this long after the written one finished: stop waiting for it.
const SPEECH_WAIT_SECONDS := 10.0
## After a spoken reply, "Open the chat" stays this long (usability fix 20): the whole reply is there.
const AFTER_SECONDS := 6.0
## Genesis walking with you stands just behind: it is "the one in front of you" only this near (usability fix 20).
const COMPANION_FACING_RANGE := 1.5

var world: Node3D
var ui: CanvasLayer
var sidecar: Node
var mic: Mic
var speaker: Speaker
var bar: VoiceBar
## What push-to-talk is doing: "idle", "listening" (the microphone is open), "hearing" (the server transcribes),
## "confirming" (the words wait to be sent), "nobody" (said to no one: shown, then discarded) or "note" (a message).
var phase := "idle"
## The recording being made or heard, and how it was started ("key" or "button").
var utterance := ""
var source := ""
var listened := 0.0
## What was heard: {text, to, how}.
var heard := {}
var confirm_left := 0.0
var note := ""
var note_tone: Color = Tokens.SECONDARY
var note_left := 0.0
## The reply to something said: {request_id, contractor_id, answering, waiting_speech, speak, words, volume}.
var reply := {}
## Tests run without a microphone: frames come from Mic.feed() instead.
var test_input := false
## The words sit in the open chat's composer while they wait (the chat shows the countdown), not in the bar.
var in_composer := false
var _counter := 0
var _chunk_clock := 0.0
var _button_down_at := -1.0
var _cue := {}
var _speech_wait := 0.0
## The reply as last refreshed, so its end can be noticed; and whose chat "Open the chat" opens.
var _last_reply := {}
var after_who := ""
var after_left := 0.0

func setup(owner_world: Node3D) -> void:
	world = owner_world
	ui = world.ui
	sidecar = world.sidecar
	mic = Mic.new()
	mic.name = "Mic"
	add_child(mic)
	speaker = Speaker.new()
	speaker.name = "Speaker"
	add_child(speaker)
	speaker.setup(world)
	speaker.started.connect(func(_request, _who): refresh())
	speaker.finished.connect(on_spoken)
	bar = VoiceBar.new()
	bar.setup(ui, self)
	sidecar.received.connect(on_message)
	sidecar.voice_changed.connect(func(_voice: Dictionary):
		warm()
		ui.controls_sheet.refresh_voice()
		refresh())
	sidecar.state_changed.connect(on_connection)
	changed.connect(ui.chat.on_voice_changed)
	refresh()

# ---- what can be done ---------------------------------------------------------------------------------------------

## Why push-to-talk can't listen now, or "" when it can.
func unavailable() -> String:
	if not Settings.voice_on():
		return "Voice is off. Turn it on in the ? sheet."
	if not sidecar.is_ready():
		return "The Hyprtown server is offline, so nobody can hear you."
	var engine := Settings.voice_engine()
	var part: Dictionary = sidecar.voice.get(engine, {}).get("stt", {})
	if part.is_empty():
		return "The Hyprtown server doesn't do voice yet. Restart it to update."
	if not part.get("ready", false):
		return str(part.get("detail", "Speech to text isn't available."))
	if not test_input and not Mic.available():
		return "This copy of the game can't use a microphone."
	return ""

## Load the server's models as soon as voice is on and the server is there, so the first words are quick.
func warm() -> void:
	mic.set_keep_ready(Settings.voice_on() and Settings.keep_mic_ready())
	if Settings.voice_on() and sidecar.is_ready() and not sidecar.voice.is_empty():
		var local: Dictionary = sidecar.voice.get(Settings.voice_engine(), {})
		if not local.get("stt", {}).get("loaded", true) or not local.get("tts", {}).get("loaded", true):
			sidecar.voice_action("warm", {"engine": Settings.voice_engine()})

## The contractor whose chat is on screen, or "".
func panel_contractor() -> String:
	if ui.chat.contractor != "" and is_instance_valid(ui.chat.input) and ui.chat.input.is_visible_in_tree():
		return ui.chat.contractor
	return ""

## Where the owner stands, when it decides who hears words said to nobody: "council_hall" (scripts/council_residents.gd),
## or "". The server checks it and chooses who hears (DECISIONS 196).
func owner_place() -> String:
	var council = world.get("council_residents") if world else null
	return str(council.owner_place()) if council != null and council.has_method("owner_place") else ""

## The contractor nearest in front of the player within FACING_RANGE metres, or "".
func facing_contractor() -> String:
	var player: Node3D = world.player
	if player == null:
		return ""
	var camera: Camera3D = player.camera if "camera" in player else null
	var eye: Vector3 = camera.global_position if camera else player.global_position + Vector3(0, 1.7, 0)
	var ahead: Vector3 = -(camera.global_transform.basis.z if camera else player.global_transform.basis.z)
	ahead.y = 0.0
	if ahead.length() < 0.01:
		return ""
	ahead = ahead.normalized()
	var best := ""
	var nearest := FACING_RANGE
	for contractor_id in world.bodies:
		var body: Node3D = world.bodies[contractor_id]
		if not is_instance_valid(body) or not sidecar.can_talk(contractor_id):
			continue
		var to: Vector3 = body.global_position - Vector3(eye.x, body.global_position.y, eye.z)
		var distance := to.length()
		# Genesis following you is behind you whenever you turn round: it hears "the one in front of you" only up close.
		var residents = world.get("residents")
		if residents != null and residents.is_following(contractor_id) and distance > COMPANION_FACING_RANGE:
			continue
		if distance > nearest or distance < 0.05:
			continue
		if rad_to_deg(ahead.angle_to(to.normalized())) > FACING_DEGREES:
			continue
		nearest = distance
		best = contractor_id
	return best

# ---- input --------------------------------------------------------------------------------------------------------

## The talk key starts listening when the world has the keyboard (a chat or field that is typing gets the letter).
func _unhandled_key_input(event: InputEvent) -> void:
	var key := event as InputEventKey
	if key == null or not key.pressed or key.echo or key.physical_keycode != Settings.talk_key():
		return
	if key.ctrl_pressed or key.meta_pressed or key.alt_pressed or world.player.keyboard_is_busy():
		return
	if phase == "listening":
		end_listening()  # a listening started by a click ends with the key too
	else:
		begin("key")
	get_viewport().set_input_as_handled()

## Letting go of the key sends; Esc cancels what voice is doing before it closes anything.
func _input(event: InputEvent) -> void:
	var key := event as InputEventKey
	if key == null or key.echo:
		return
	if key.pressed and ui.controls_sheet.rebinding and ui.controls_sheet.take_key(key):
		get_viewport().set_input_as_handled()  # the "?" sheet's Talk key: this press is the new key
		return
	if not key.pressed and key.physical_keycode == Settings.talk_key() and phase == "listening" and source == "key":
		end_listening()
		get_viewport().set_input_as_handled()
	elif key.pressed and key.keycode == KEY_ESCAPE and (phase in ["listening", "confirming"] or speaker.playing):
		cancel()
		get_viewport().set_input_as_handled()

## The chat's mic button: hold to talk, or click to start and click again to send.
func button_down() -> void:
	if phase == "listening":
		end_listening()
		return
	_button_down_at = Time.get_ticks_msec() / 1000.0
	begin("button")

func button_up() -> void:
	if phase == "listening" and source == "button" and _button_down_at >= 0.0 \
			and Time.get_ticks_msec() / 1000.0 - _button_down_at >= CLICK_SECONDS:
		end_listening()
	_button_down_at = -1.0

# ---- listening ----------------------------------------------------------------------------------------------------

func begin(how: String) -> void:
	var why := unavailable()
	if why != "":
		show_note(why, Tokens.FAILED)
		return
	stop_speaking()
	if phase == "confirming":
		drop_heard()
	_counter += 1
	utterance = "talk-%d-%d" % [Time.get_ticks_msec(), _counter]
	if not sidecar.voice_action("start", {"id": utterance, "rate": mic.rate}):
		show_note("The Hyprtown server connection dropped.", Tokens.FAILED)
		return
	mic.keep_ready = Settings.keep_mic_ready()
	if test_input:
		mic.begin_recording()
		mic.open = true
	elif not mic.start():
		sidecar.voice_action("cancel", {"id": utterance})
		show_note("The microphone didn't open.", Tokens.FAILED)
		return
	source = how
	listened = 0.0
	_chunk_clock = 0.0
	note = ""
	phase = "listening"
	refresh()

## Sends what the microphone has heard so far.
func flush() -> void:
	var pcm := mic.read()
	if not pcm.is_empty():
		sidecar.voice_action("chunk", {"id": utterance, "data": Marshalls.raw_to_base64(pcm)})

func end_listening() -> void:
	if phase != "listening":
		return
	flush()
	var summary := mic.summary()
	var silent := mic.silent()
	mic.recorded(silent)
	mic.stop()
	if not silent:
		Settings.set_last_working_mic(mic.device)
	if silent:
		# Nothing but silence was recorded: not sent as speech.
		sidecar.voice_action("cancel", {"id": utterance})
		utterance = ""
		show_silent()
		return
	sidecar.voice_action("end", {"id": utterance, "panel": panel_contractor(), "facing": facing_contractor(),
		"place": owner_place(), "engine": Settings.voice_engine(), "mic": summary})
	phase = "hearing"
	refresh()

## Esc or Cancel: stops listening (nothing is transcribed), drops words waiting to be sent, or stops speaking.
func cancel() -> void:
	if phase == "listening":
		mic.stop()
		sidecar.voice_action("cancel", {"id": utterance})
		utterance = ""
		phase = "idle"
	elif phase == "confirming":
		drop_heard()
		phase = "idle"
	elif speaker.playing or reply.get("waiting_speech", false):
		stop_speaking()
	refresh()

## The honest words for a silent recording, with the way to the microphone picker.
func show_silent() -> void:
	var text := "I didn't hear anything — check your microphone (it's set to %s)." % mic.device_label()
	if Mic.may_be_bluetooth(mic.device):
		text = "I didn't hear anything. This computer's Bluetooth can't carry a headset microphone while the game plays sound — use a wired, USB or 2.4 GHz-dongle headset, or a webcam. It's set to %s." % mic.device_label()
	var s := mic.summary()
	silent_details = "Device %s · level %s · %s s of silent start dropped · re-opened: %s." % [mic.device_label(), s["rms"], s["skipped"],
		"yes" if s["reopened"] else "no"]
	var last := Settings.last_working_mic()
	if last != "" and last != mic.device and last in AudioServer.get_input_device_list():
		silent_details += " Last working microphone: %s." % mic.label_of(last)
	show_note(text, Tokens.FAILED)
	phase = "silent"
	refresh()

## The technical side of the last silent recording, shown under "Details" in the ? sheet's picker.
var silent_details := ""

## The last microphone that recorded sound, if it is still plugged in and not the one in use.
func last_working_other() -> String:
	var last := Settings.last_working_mic()
	return last if last != "" and last != mic.device and last in AudioServer.get_input_device_list() else ""

## "Use <last working>": picks it and tries again.
func use_last_working() -> void:
	var last := last_working_other()
	if last != "":
		Settings.set_mic_device(last)
		mic.apply_device()
		phase = "idle"
		show_note("Microphone set to %s. Try again." % mic.label_of(last), Tokens.SECONDARY)

## "Choose microphone": the "?" sheet, where the picker is.
func open_picker() -> void:
	if phase == "silent":
		phase = "idle"
	ui.controls_sheet.show()
	refresh()

func drop_heard() -> void:
	if in_composer and is_instance_valid(ui.chat.input) and ui.chat.contractor == heard.get("to", ""):
		if ui.chat.input.text == heard.get("text", ""):
			ui.chat.input.text = ""
	in_composer = false
	heard = {}

# ---- what was heard -----------------------------------------------------------------------------------------------

func on_heard(message: Dictionary) -> void:
	if message.get("id", "") != utterance or phase != "hearing":
		return
	utterance = ""
	var text := str(message.get("text", "")).strip_edges()
	var to = message.get("to")
	# "Take me to Builder", "go home": the world travels there, whoever was addressed; nothing goes to a model.
	var stop: int = world.stop_named(text) if not message.has("error") and world.has_method("stop_named") else -1
	if stop >= 0:
		var where: String = world.travel_stops()[stop]["label"]
		world.travel(stop)
		show_note("Going to %s." % where, Tokens.SECONDARY)
		return
	if message.has("error"):
		show_note(str(message["error"]), Tokens.FAILED)
	elif str(message.get("state", "")) == "silent":
		show_silent()
	elif text == "" and str(message.get("state", "")) == "no_words":
		show_note("I heard sound but no words. Try again a little closer, or check your microphone (it's set to %s)." \
			% mic.device_label(), Tokens.SECONDARY)
	elif text == "":
		show_note("Didn't catch that.", Tokens.SECONDARY)
	elif to == null or str(to) == "" or not sidecar.can_talk(str(to)):
		# Said to nobody: shown, then discarded. Nothing goes to any contractor.
		heard = {"text": text}
		phase = "nobody"
		note_left = NOBODY_SECONDS
	else:
		heard = {"text": text, "to": str(to), "how": str(message.get("how", ""))}
		phase = "confirming"
		confirm_left = CONFIRM_SECONDS
		in_composer = false
		var chat = ui.chat
		if panel_contractor() == heard["to"] and chat.input.editable and chat.input.text.strip_edges() == "":
			chat.input.text = text
			chat.put_caret_at_end()
			in_composer = true
	refresh()

## The user typed in the composer while the words waited: they are a draft now, sent only with Enter.
func composer_edited() -> void:
	if phase == "confirming" and in_composer and ui.chat.input.text != heard.get("text", ""):
		in_composer = false
		heard = {}
		phase = "idle"
		refresh()

## Edit: the words go to the addressed contractor's chat, to change and send there.
func edit_heard() -> void:
	if phase != "confirming":
		return
	var to: String = heard["to"]
	var text: String = heard["text"]
	heard = {}
	phase = "idle"
	if not in_composer:
		ui.chat.drafts[to] = text
		ui.show_contractor(to)
	in_composer = false
	refresh()

## The words go to the contractor they were said to, marked as spoken.
func send_heard() -> void:
	var to: String = heard["to"]
	var text: String = heard["text"]
	# "Yes" to an agent whose job waits for your OK (DECISIONS 159): the same request as Approve on its card.
	if not in_composer and approve_job_by_voice(to, text):
		heard = {}
		phase = "idle"
		refresh()
		return
	# "What can you do?" is answered from its grants (the charter the server enforces), in its own voice; no model.
	if not in_composer and Asks.asks_what(text):
		heard = {}
		phase = "idle"
		answer_what(to)
		return
	var extra := {"voice": true, "speak": Settings.voice_speaks(), "engine": Settings.voice_engine()}
	var request_id := ""
	if in_composer and ui.chat.contractor == to and ui.chat.input.text == text:
		request_id = ui.chat.submit(extra)
	else:
		request_id = sidecar.say(to, text, extra)
	in_composer = false
	heard = {}
	phase = "idle"
	if request_id == "":
		show_note("Couldn't send that; the Hyprtown server connection dropped.", Tokens.FAILED)
		return
	reply = {"request_id": request_id, "contractor_id": to, "answering": true, "speak": extra["speak"],
		"waiting_speech": false, "words": "", "volume": 1.0, "said": text}
	refresh()

## What counts as a spoken yes to a job (the whole utterance, punctuation aside): nothing longer, so "yes, but…" goes to
## the agent as words.
const YES := ["yes", "yeah", "yep", "yes please", "go ahead", "yes go ahead", "do it", "go for it", "approved",
	"approve it", "sure", "ok", "okay", "sounds good", "yes do it"]

## A spoken yes to an agent whose job waits for your OK (DECISIONS 159): approved with the same request the card's
## Approve button sends, said in a note. Only that agent's job.start, and only while the server has it waiting.
func approve_job_by_voice(to: String, text: String) -> bool:
	var said := text.to_lower()
	for mark in [".", ",", "!", "?", "“", "”", "\""]:
		said = said.replace(mark, "")
	if not " ".join(said.split(" ", false)) in YES:
		return false
	var waiting: Array = sidecar.approvals.get("items", []).filter(func(item):
		return item.get("kind") == "job.start" and item.get("status") == "pending" and str(item.get("requested_by", "")) == to \
			and not item.get("suggestion", false))
	if waiting.is_empty() or not sidecar.resolve(str(waiting[0]["id"]), true):
		return false
	# One yes approves one job, the newest (the one just proposed); another of its jobs still waiting is said, so a yes
	# is never taken for both.
	var others := waiting.size() - 1
	show_note("Approved %s's job: “%s”. It works on its own now and comes to tell you the outcome.%s" % [
		name_of(to), str(waiting[0].get("payload", {}).get("title", "")),
		"" if others == 0 else " %s more of its jobs still wait%s for your OK in Work." % [
			"One" if others == 1 else str(others), "s" if others == 1 else ""]], Tokens.SUCCESS)
	return true

## The world's own lines read aloud in an agent's voice (fixed templates filled from records; the server's speech, no
## model): played like a reply when voice replies are on. False when they are off or the server is away.
func narrate(contractor_id: String, text: String) -> bool:
	if not Settings.voice_speaks() or not sidecar.is_ready():
		return false
	_counter += 1
	var request_id := "narrate-%d-%d" % [Time.get_ticks_msec(), _counter]
	if not sidecar.voice_action("narrate", {"request_id": request_id, "contractor_id": contractor_id, "text": text.left(1200),
			"engine": Settings.voice_engine()}):
		return false
	reply = {"request_id": request_id, "contractor_id": contractor_id, "answering": false, "speak": true,
		"waiting_speech": true, "words": "", "volume": 1.0, "said": ""}
	_speech_wait = SPEECH_WAIT_SECONDS
	refresh()
	return true

## What `contractor_id` can do, said from its grants (scripts/asks.gd): shown in the bar, and aloud when spoken
## replies are on (the server's speech of fixed words, no model).
func answer_what(contractor_id: String) -> void:
	var words := Asks.answer(sidecar, contractor_id, name_of(contractor_id))
	note = "%s: %s" % [name_of(contractor_id), words]
	note_tone = Tokens.PRIMARY
	note_left = NOTE_SECONDS + 6.0
	phase = "note"
	narrate(contractor_id, words)
	refresh()

## "Open the chat" after a spoken reply.
func open_reply_chat() -> void:
	var who := after_who
	after_who = ""
	after_left = 0.0
	if phase == "after":
		phase = "idle"
	if who != "":
		ui.show_contractor(who)
	refresh()

# ---- the reply ----------------------------------------------------------------------------------------------------

func on_message(message: Dictionary) -> void:
	var kind := str(message.get("type", ""))
	if kind == "heard":
		on_heard(message)
		return
	if reply.is_empty() or str(message.get("request_id", "")) != reply["request_id"]:
		return
	match kind:
		"done":
			reply["answering"] = false
			reply["waiting_speech"] = reply["speak"] and message.get("stop_reason", "") != "refusal"
			_speech_wait = SPEECH_WAIT_SECONDS
			if not reply["waiting_speech"]:
				reply = {}
		"error":
			# The chat shows a failed turn; the bar says so when the chat isn't open on it.
			if panel_contractor() != reply["contractor_id"]:
				show_note("%s didn't answer: %s" % [name_of(reply["contractor_id"]), message.get("message", "")], Tokens.FAILED)
			reply = {}
		"voice_reply":
			reply["words"] = str(message.get("text", ""))
			reply["volume"] = float(message.get("volume", 1.0))
			if message.has("error"):
				show_note("Couldn't speak the reply: " + str(message["error"]), Tokens.SECONDARY)
				reply = {}
			elif reply["words"] == "":
				reply = {}  # nothing to say aloud
		"voice_audio":
			if not Settings.voice_speaks():
				stop_speaking()  # turned off since: the rest isn't made
				return
			reply["waiting_speech"] = not bool(message.get("last", false))
			_speech_wait = SPEECH_WAIT_SECONDS
			speaker.volume = Settings.voice_volume()
			speaker.agent_volume = float(reply.get("volume", 1.0))
			speaker.enqueue(message)
	refresh()

func on_spoken(request_id: String, _contractor_id: String) -> void:
	if not reply.is_empty() and reply["request_id"] == request_id and not reply.get("waiting_speech", false):
		reply = {}
	refresh()

## Stops the agent speaking now (and the server synthesizing the rest).
func stop_speaking() -> void:
	if not reply.is_empty() and (speaker.playing or reply.get("waiting_speech", false)):
		if reply.get("waiting_speech", false):
			sidecar.voice_action("stop", {"request_id": reply["request_id"]})  # the rest isn't made
		reply = {}
	# Stopped by you: no "Open the chat" after it (that follows a reply that ends by itself).
	_last_reply = {}
	speaker.stop()
	refresh()

func on_connection(state: String, _detail: String) -> void:
	if state != "ready":
		if phase == "listening":
			mic.stop()
		if phase in ["listening", "hearing"]:
			show_note("The Hyprtown server disconnected before hearing that.", Tokens.FAILED)
		reply = {}
		_last_reply = {}
		speaker.stop()
	refresh()

# ---- each frame ---------------------------------------------------------------------------------------------------

func _process(delta: float) -> void:
	if phase == "idle" and Settings.voice_on():
		# A USB microphone plugged in while the game runs: Automatic switches to it and says so, once (DECISIONS 172).
		var said := mic.look_for_devices(delta)
		if said != "":
			show_note(said, Tokens.SECONDARY)
	if phase == "listening":
		listened += delta
		_chunk_clock += delta
		if _chunk_clock >= CHUNK_SECONDS:
			_chunk_clock = 0.0
			flush()
		if test_input:
			mic.open_seconds += delta
		else:
			mic.watch(delta)
		bar.set_level(mic.level * 4.0)
		if is_instance_valid(ui.chat.mic_icon):
			ui.chat.mic_icon.level = mic.level * 4.0
		if listened >= MAX_SECONDS:
			end_listening()
	elif phase == "confirming":
		var shown := ceili(confirm_left)
		confirm_left -= delta
		if confirm_left <= 0.0:
			send_heard()
		elif ceili(confirm_left) != shown:
			refresh()  # the countdown's second, in the bar or the composer's caption
	elif phase in ["nobody", "note", "silent"]:
		note_left -= delta
		if note_left <= 0.0:
			heard = {}
			note = ""
			phase = "idle"
			refresh()
	elif phase == "after":
		after_left -= delta
		if after_left <= 0.0 or panel_contractor() == after_who:
			after_who = ""
			phase = "idle"
			refresh()
	if reply.get("waiting_speech", false) and not speaker.playing:
		_speech_wait -= delta
		if _speech_wait <= 0.0:
			reply = {}
			refresh()

func show_note(text: String, tone: Color) -> void:
	note = text
	note_tone = tone
	note_left = NOTE_SECONDS
	phase = "note"
	refresh()

# ---- showing it ---------------------------------------------------------------------------------------------------

func name_of(contractor_id: String) -> String:
	return str(world.contractor_record(contractor_id).get("name", contractor_id.capitalize()))

## What the agent's nameplate says now: "answering" while the server reports its reply running (and the spoken reply
## is being made), "speaking" while its voice plays, else nothing.
func agent_cue() -> Dictionary:
	if reply.is_empty():
		return {}
	if speaker.playing and speaker.request_id == reply["request_id"]:
		return {"contractor_id": reply["contractor_id"], "cue": "speaking"}
	if reply.get("answering", false) or reply.get("waiting_speech", false):
		return {"contractor_id": reply["contractor_id"], "cue": "answering"}
	return {}

func refresh() -> void:
	# A reply to something you said has ended: its whole text is in the chat, one click away for a few seconds.
	if not _last_reply.is_empty() and reply.is_empty() and str(_last_reply.get("said", "")) != "" and phase == "idle" \
			and panel_contractor() != str(_last_reply.get("contractor_id", "")):
		after_who = str(_last_reply["contractor_id"])
		after_left = AFTER_SECONDS
		phase = "after"
	_last_reply = reply
	var cue := agent_cue()
	if cue != _cue:
		if not _cue.is_empty():
			set_cue(_cue["contractor_id"], "")
		if not cue.is_empty():
			set_cue(cue["contractor_id"], cue["cue"])
		_cue = cue
	refresh_view()
	changed.emit()

func set_cue(contractor_id: String, cue: String) -> void:
	var body = world.bodies.get(contractor_id)
	if body != null and is_instance_valid(body) and body.has_method("set_voice_cue"):
		body.set_voice_cue(cue)

## The bar's words for the moment (scripts/ui/voice_bar.gd).
func view() -> Dictionary:
	var key := Settings.talk_key_name()
	match phase:
		"listening":
			var how := "Release %s to send" % key if source == "key" else "Click the mic again to send"
			if mic.waking():
				return {"text": "Waking the microphone… (%s) · Esc cancels" % mic.device_label(), "tone": Tokens.SECONDARY,
					"live": true, "level": 0.0, "buttons": ["cancel"]}
			return {"text": "Listening on %s… %s · Esc cancels" % [mic.device_label(), how], "tone": Tokens.PRIMARY, "live": true,
				"level": mic.level * 4.0, "buttons": ["cancel"]}
		"hearing":
			return {"text": "Hearing…", "tone": Tokens.SECONDARY}
		"confirming":
			if in_composer:
				return {}
			return {"text": "To %s: “%s” · sending in %d s" % [name_of(heard["to"]), heard["text"], ceili(confirm_left)],
				"tone": Tokens.PRIMARY, "buttons": ["cancel", "edit"]}
		"nobody":
			return {"text": "Nobody heard that: “%s”. Face someone or say their name." % heard.get("text", ""),
				"tone": Tokens.SECONDARY}
		"note":
			return {"text": note, "tone": note_tone}
		"silent":
			return {"text": note, "tone": note_tone, "buttons": ["picker", "last"] if last_working_other() != "" else ["picker"],
				"tooltip": silent_details}
		"after":
			return {"text": "%s's whole reply is in the chat" % name_of(after_who), "tone": Tokens.SECONDARY, "buttons": ["open"]}
	# A council member read aloud has its own subtitles (scripts/council.gd): the bar stays out of the way.
	if not reply.is_empty() and panel_contractor() != reply["contractor_id"] and not str(reply["contractor_id"]).begins_with("council."):
		var who := name_of(reply["contractor_id"])
		if speaker.playing and speaker.request_id == reply["request_id"]:
			return {"text": "%s: %s" % [who, reply.get("words", "")], "tone": Tokens.PRIMARY, "buttons": ["stop"]}
		if reply.get("answering", false) or reply.get("waiting_speech", false):
			return {"text": "%s is answering…" % who, "tone": Tokens.SECONDARY}
	return {}

func refresh_view() -> void:
	bar.show_view(view())
