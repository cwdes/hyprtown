extends RefCounted
## The "?" sheet: every shortcut in one place, so the world itself stays free of tips, and the few settings
## that used to crowd the toolbar and About (glass, graphics, fullscreen, hiding the interface). It is a
## shell page like any other, so Esc returns to the world; opened over another page, ‹ goes back to it.
const Tokens = preload("res://scripts/ui/tokens.gd")
const Kit = preload("res://scripts/ui/kit.gd")
const Settings = preload("res://scripts/ui/settings.gd")
const MicDevices = preload("res://scripts/voice/mic_devices.gd")
const Motion = preload("res://scripts/ui/motion.gd")
const Quality = preload("res://scripts/nordic/quality.gd")
const NordicLight = preload("res://scripts/nordic/light.gd")
const Ambience = preload("res://scripts/nordic/ambience.gd")
const Records = preload("res://scripts/ui/records.gd")
const MapView = preload("res://scripts/ui/map_view.gd")
const AsksChips = preload("res://scripts/ui/asks_chips.gd")
## The keys column, so every description lines up.
const KEYS_WIDTH := 150
## Shortcuts in groups (move, interact, travel, panels, view), each [[keys], what they do]. The groups are
## told apart by space rather than headings, so the whole sheet fits a 900 pt window without scrolling.
const GROUPS := [
	["Move", [[["W", "A", "S", "D"], "Walk"], [["⇧"], "Run while held"], [["Space"], "Jump"], [["Right drag"], "Look around"]]],
	# Genesis walking with you never takes E from anything else in reach: G talks to it, and the prompt says
	# "Talk to Genesis" on E only when nothing else is near and you face it.
	# E also sits you on a chair, sofa, bench or stool you face (scripts/seating/seating.gd); E, Esc or a walking key
	# gets you up, and F5 shows you seated. The screen key (Settings.screen_key(), rebound below: see show()) uses the
	# browser screen in view, seated or standing (scripts/browser/screen_use.gd, DECISIONS 128).
	["Interact", [[["E"], "Talk or inspect · sit on a seat you face"],
		[["C"], "Use the screen in view · again (or hold Esc) to leave · Alt+J there answers what needs you"],
		[["G", "F"], "Talk to Genesis · it walks with you, or stays"],
		[["Esc"], "Close panel, or leave Expand · drafts kept"]]],
	# The keys follow the bar: Home and each contractor, by who you'll meet (world.travel_stops()): see travel_keys().
	["Travel", [[["1", "2", "3"], "Travel to a place on the bar · Home, or someone who lives here"]]],
	# The talk key is the user's (Settings.talk_key(), rebound below): see show().
	["Voice", [[["V"], "Hold to talk: to the agent you face, the open chat, or one you name (“Genesis, …”)"]]],
	# Sending and a new line share a row, so the browser's fits and the sheet still needs no scrolling at 900 pt.
	["Panels", [[["?"], "Show these controls"], [["J"], "Work: what needs you, what's under way, what came back"],
		[["Enter"], "Send a message · ⇧ Enter for a new line"], [["B"], "Your browser · click its page to type there"]]],
	["View", [[["F5"], "Seated: see yourself, and back"], [["F8"], "Hide interface"], [["F9"], "Graphics fast / high / ultra"],
		[["F11"], "Fullscreen · using a screen: its page fills the window"]]],
]

var ui: CanvasLayer
## The settings on the open sheet, kept true when a key changes one (F9, F11).
var glass_choice: HBoxContainer
var ui_size_choice: HBoxContainer
var motion_choice: HBoxContainer
## How much the view moves with your body (Settings.CAMERA_MOTIONS: a footstep's bob, a landing's dip), off by default
## and held off while motion is Reduced (DECISIONS 114).
var camera_motion_choice: HBoxContainer
var graphics_choice: HBoxContainer
var light_choice: HBoxContainer
## The world's weather (scripts/nordic/weather.gd: Calm, Changing, Rain), saved.
var weather_choice: HBoxContainer
## The camera's field of view (Settings.FIELDS_OF_VIEW), saved.
var view_choice: HBoxContainer
var fullscreen_button: Button
## Voice (DECISIONS 97): on or off, where speech is turned into text and back, spoken replies, their loudness, the key.
var voice_choice: HBoxContainer
var engine_choice: HBoxContainer
var speak_choice: HBoxContainer
var volume_choice: HBoxContainer
var talk_key_button: Button
## The screen key (Settings.screen_key(), C by default), rebound like the talk key.
var screen_key_button: Button
var voice_status: Label
## The microphone picker and "Keep mic ready" (DECISIONS 152).
var mic_picker: OptionButton
var keep_choice: HBoxContainer
## Sound (DECISIONS 107): everything's volume, and the Nordic world's ambience's.
var sound_choice: HBoxContainer
var ambience_choice: HBoxContainer
## Waiting for the next key press to become the talk key, or (`rebinding_screen`) the screen key.
var rebinding := false
var rebinding_screen := false

func setup(owner_ui: CanvasLayer) -> void:
	ui = owner_ui

func show() -> void:
	var back := page_behind()
	ui.shell.begin("Controls", {"view": "controls", "back": back, "expandable": false})
	var content: VBoxContainer = ui.content
	getting_started(content)
	var table := GridContainer.new()
	table.name = "ControlsTable"
	table.columns = 2
	table.add_theme_constant_override("h_separation", 16)
	# 8: with the Light and Motion settings and the 44 pt header, the sheet still fits a 900 pt window without scrolling.
	table.add_theme_constant_override("v_separation", 8)
	content.add_child(table)
	for group in GROUPS:
		if group != GROUPS.front():
			# An empty row: twice the gap between groups.
			for column in 2:
				table.add_child(Control.new())
		for shortcut in group[1]:
			var keys := Kit.row(table, 4)
			keys.custom_minimum_size.x = KEYS_WIDTH
			keys.accessibility_name = group[0]
			var keys_shown: Array = shortcut[0]
			if group[0] == "Travel":
				keys_shown = Array(travel_keys())
			elif group[0] == "Voice":
				keys_shown = [Settings.talk_key_name()]
			elif shortcut[0] == ["C"]:
				keys_shown = [Settings.screen_key_name()]
			for key in keys_shown:
				if key == "–":
					Kit.label(keys, key, "Callout", Tokens.SECONDARY).size_flags_vertical = Control.SIZE_SHRINK_CENTER
				else:
					Kit.keycap(keys, key)
			# Wrapping, so the sheet fits a narrow docked window. The answer sheet's chord is named as Settings names it.
			var does := Kit.paragraph(table, str(shortcut[1]).replace("Alt+J", Settings.answer_chord_name()), "Body", Tokens.SECONDARY)
			does.size_flags_vertical = Control.SIZE_SHRINK_CENTER
			does.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	Kit.paragraph(content, "Shortcuts pause while you type in a chat or the browser's page.", "Caption", Tokens.TERTIARY)
	other_places(content)
	add_settings(content)

## "Getting started" at the top (usability fix 15): things to try, each a button that does it, and a small map of
## where everyone lives with you on it (finding 6; scripts/ui/map_view.gd). Only what this world has is offered.
func getting_started(content: VBoxContainer) -> void:
	var column := Kit.card(content)
	column.get_parent().name = "GettingStarted"
	Kit.label(column, "Getting started", "Subhead")
	var tries := Kit.flow(column, 8)
	tries.name = "Tries"
	var world: Node3D = ui.world
	var genesis: String = Records.contractor_name(world, "genesis")
	if not world.contractor_record("genesis").is_empty():
		try_button(tries, "TryWhatsNew", "Ask %s what's going on" % genesis, ask.bind("genesis", "What's going on?"))
	if ui.mail_pages.has_mail("correspondent"):
		try_button(tries, "TryMail", "See what's in your mail", ui.show_contractor.bind("correspondent", "mail"))
	var builder: int = world.stop_of("builder")
	if builder >= 0:
		try_button(tries, "TryBuilder", "Watch %s's work" % Records.contractor_name(world, "builder"), world.travel.bind(builder))
	if world.get("seating") != null and screen_sofa() != null:
		try_button(tries, "TrySofa", "Sit on the sofa and watch TV", sit_by_tv)
	try_button(tries, "TryWhoCan", "See who can do what", ui.show_directory)
	if world.get("away") != null and world.away.unseen():
		try_button(tries, "TrySince", "What happened since you left", ui.show_since)
	# Missed while you were away (scripts/finds.gd): what an agent came to tell you that you didn't get.
	var missed: int = world.finds.missed().size() if world.get("finds") != null else 0
	if missed > 0:
		try_button(tries, "TryMissed", "%d missed while you were away" % missed, ui.show_since)
	# Watches (DECISIONS 150): what agents keep an eye on for you, on the Since you left page with Cancel.
	var watching: int = ui.sidecar.watches.get("items", []).filter(func(w): return str(w.get("status", "")) == "watching").size()
	if watching > 0:
		try_button(tries, "TryWatches", "%d thing%s watched for you" % [watching, "" if watching == 1 else "s"], ui.show_since)
	elif not world.contractor_record("genesis").is_empty():
		try_button(tries, "TryTellMe", "Ask %s to tell you when…" % genesis,
			draft.bind("genesis", "Let me know when…"))
	# Work (DECISIONS 248): what needs you, what agents work on for you and what came back, in one place (J).
	var waiting: int = ui.work_page.waiting_count()
	var working: int = ui.work_page.working_count()
	try_button(tries, "TryJobs", ("Work: %d need%s you" % [waiting, "s" if waiting == 1 else ""]) if waiting > 0
		else (("Work: %d under way" % working) if working > 0 else "What came back from your agents"), ui.show_work)
	var map := MapView.new()
	map.setup(world)
	column.add_child(map)
	Kit.paragraph(column, "Click a dot, or press its number, to travel there. Hold %s and say “take me to the Mailman”." % Settings.talk_key_name(),
		"Caption", Tokens.TERTIARY)

func try_button(parent: Control, node_name: String, words: String, action: Callable) -> void:
	Kit.button(parent, words, action, "Small").name = node_name

## A question for a contractor, sent from its chat once the conversation has loaded.
func ask(contractor_id: String, words: String) -> void:
	var chips := AsksChips.new()
	chips.ui = ui
	chips.ask(contractor_id, words, true)

## A sofa that faces a screen (Home's living room and its TV), or null.
func screen_sofa() -> Node3D:
	for seat in ui.world.seating.seats:
		if is_instance_valid(seat) and str(seat.get("kind")) == "sofa" and seat.get("screen") != null:
			return seat
	return null

## Walks you to the sofa facing the TV and sits you there (the screen key there uses the screen).
func sit_by_tv() -> void:
	var seat := screen_sofa()
	if seat == null:
		return
	ui.close_panel()
	var player: Node3D = ui.world.player
	player.teleport_to(seat.floor_point() + seat.forward() * 1.4, seat.global_position)
	player.fade_in()
	ui.world.seating.sit(seat)

## The places nobody lives in, which the bar leaves off (the Nordic draft islet and the cliff's landing): one click each.
func other_places(content: VBoxContainer) -> void:
	var others: Array[Dictionary] = ui.world.other_places()
	if others.is_empty():
		return
	var line := Kit.flow(content, 8)
	line.name = "OtherPlaces"
	Kit.label(line, "Also:", "Caption", Tokens.SECONDARY).size_flags_vertical = Control.SIZE_SHRINK_CENTER
	for other in others:
		var go := Kit.button(line, str(other["label"]), ui.world.teleport.bind(int(other["place"])), "Small")
		go.name = "OtherPlace%d" % int(other["place"])
		go.tooltip_text = "Travel to %s" % other["label"]

## The number keys that travel, one per stop on the bar: "1 2 3", or "1 – 5" for more.
func travel_keys() -> PackedStringArray:
	var count := clampi(ui.world.travel_stops().size(), 1, 9)
	if count <= 3:
		var keys := PackedStringArray()
		for index in count:
			keys.append(str(index + 1))
		return keys
	return PackedStringArray(["1", "–", str(count)])

## The page the sheet opened over, so ‹ can return to it; nothing over the bare world.
func page_behind() -> Callable:
	if not ui.modal.visible:
		return Callable()
	match ui.current_view:
		"directory":
			return ui.show_directory
		"charter":
			return ui.show_charter
		"org":
			return ui.show_org
		"talk":
			return ui.show_talk
		"board":
			return ui.show_board
		"approvals", "work":
			return ui.show_work
		"job":
			return ui.show_job.bind(ui.work_page.job_id)
		"decisions":
			return ui.work_page.show_decisions
		"about":
			return ui.show_about
		"review":
			return ui.show_review
		"browser":
			return ui.show_browser
		"contractor":
			var contractor_id: String = ui.chat_contractor
			if contractor_id == "" and "contractor_id" in ui.contractor_page:
				contractor_id = ui.contractor_page.contractor_id
			if contractor_id != "":
				return ui.show_contractor.bind(contractor_id)
	return Callable()

func add_settings(content: VBoxContainer) -> void:
	var column := Kit.card(content)
	column.get_parent().name = "Settings"
	# About sits on the card's title line, so the three settings can take two lines and the sheet still fits 900 pt.
	var head := Kit.row(column, 12)
	# "Display" (usability fix 15): the look of the world and the window; Getting started comes first.
	Kit.label(head, "Display", "Subhead").size_flags_horizontal = Control.SIZE_EXPAND_FILL
	Kit.button(head, "About Hyprtown →", func(): ui.about_page.show(ui.show_controls), "Small").name = "AboutLink"
	var choices := Kit.flow(column, 8)
	choices.add_theme_constant_override("h_separation", 24)
	glass_choice = Kit.segmented(option(choices, "Glass"), PackedStringArray(["Frosted", "Solid"]),
		1 if ui.reduced_transparency else 0, set_glass, PackedStringArray(["GlassFrosted", "GlassSolid"]))
	glass_choice.get_child(1).tooltip_text = "Opaque panels. Follows the system's Reduce Transparency until you choose here."
	var sizes := PackedStringArray(["Auto", "100%", "125%", "150%"])
	ui_size_choice = Kit.segmented(option(choices, "Interface size"), sizes, maxi(0, Settings.UI_SIZES.find(Settings.ui_size())), set_ui_size,
		PackedStringArray(["UiSizeAuto", "UiSize100", "UiSize125", "UiSize150"]))
	ui_size_choice.get_child(0).tooltip_text = "Larger on a big screen: now %d%%" % roundi(ui.auto_ui_size(Vector2(ui.get_window().size)
		/ maxf(DisplayServer.screen_get_scale(), 0.01)) * 100.0)
	motion_choice = Kit.segmented(option(choices, "Motion"), PackedStringArray(["Full", "Reduced"]),
		1 if Motion.reduced() else 0, set_motion, PackedStringArray(["MotionFull", "MotionReduced"]))
	motion_choice.get_child(1).tooltip_text = "Panels and toasts fade instead of sliding and growing. Follows the system's Reduce Motion until you choose here."
	camera_motion_choice = Kit.segmented(option(choices, "Camera motion"), PackedStringArray(["Off", "25%", "50%", "100%"]),
		nearest(Settings.CAMERA_MOTIONS, Settings.chosen_camera_motion()), set_camera_motion,
		PackedStringArray(["CameraMotionOff", "CameraMotion25", "CameraMotion50", "CameraMotion100"]))
	update_camera_motion()
	graphics_choice = Kit.segmented(option(choices, "Graphics"), PackedStringArray(["Fast", "High", "Ultra"]),
		Quality.QUALITIES.find(ui.world.quality), set_graphics, PackedStringArray(["GraphicsFast", "GraphicsHigh", "GraphicsUltra"]))
	graphics_choice.get_child(0).tooltip_text = "For smaller machines: the world at 60% resolution with light shadows · F9"
	graphics_choice.get_child(1).tooltip_text = "For stills and video: full resolution, soft shadows and reflections, about three times Fast's frame time · F9"
	graphics_choice.get_child(2).tooltip_text = "For a desktop graphics card (the default on one): full resolution with the finest shadows and reflections · F9"
	# The world's lights: overcast and dusk.
	var names: Dictionary = NordicLight.LIGHT_NAMES
	var node_names := PackedStringArray()
	for key in names:
		node_names.append("Light" + str(key).capitalize().replace(" ", ""))
	light_choice = Kit.segmented(option(choices, "Light"), PackedStringArray(names.values()),
		light_index(), set_light, node_names)
	for index in names.size():
		light_choice.get_child(index).tooltip_text = LIGHT_TIPS.get(names.keys()[index], "")
	var weather: Node = ui.world.get("weather")
	if weather != null:
		var modes: Dictionary = weather.MODE_NAMES
		var mode_nodes := PackedStringArray()
		for key in modes:
			mode_nodes.append("Weather" + str(key).capitalize())
		weather_choice = Kit.segmented(option(choices, "Weather"), PackedStringArray(modes.values()),
			weather_index(), set_weather, mode_nodes)
		for index in modes.size():
			weather_choice.get_child(index).tooltip_text = WEATHER_TIPS.get(modes.keys()[index], "")
	view_choice = Kit.segmented(option(choices, "Field of view"), PackedStringArray(["Narrow", "Normal", "Wide"]),
		Settings.FIELDS_OF_VIEW.find(Settings.field_of_view()), set_field_of_view, PackedStringArray(["ViewNarrow", "ViewNormal", "ViewWide"]))
	for index in Settings.FIELDS_OF_VIEW.size():
		var degrees: float = Settings.FIELDS_OF_VIEW[index]
		view_choice.get_child(index).tooltip_text = "%d° tall, about %d° across a widescreen window" % [roundi(degrees), roundi(across(degrees))]
	var actions := Kit.flow(column, 8)
	fullscreen_button = Kit.button(actions, fullscreen_text(ui.hud.is_fullscreen()), Callable(), "Small")
	fullscreen_button.name = "Fullscreen"
	fullscreen_button.pressed.connect(func(): fullscreen_button.text = fullscreen_text(ui.hud.toggle_fullscreen()))
	Kit.button(actions, "Hide interface · F8 shows it again", ui.set_photo_mode.bind(true), "Small").name = "HideInterface"
	if ui.world.get("screen_use") != null:
		var screen_row := option(actions, "Screen key")
		screen_key_button = Kit.button(screen_row, Settings.screen_key_name(), start_rebinding.bind(true), "Small")
		screen_key_button.name = "ScreenKey"
		screen_key_button.tooltip_text = "Click, then press the key that uses the screen in view (not E, V, W A S D, Esc, F5 or F11)"
	add_voice_settings(content)

## Voice's settings: its own card, under the others.
func add_voice_settings(content: VBoxContainer) -> void:
	var column := Kit.card(content)
	column.get_parent().name = "VoiceSettings"
	Kit.label(column, "Sound and voice", "Subhead")
	var choices := Kit.flow(column, 8)
	choices.add_theme_constant_override("h_separation", 24)
	sound_choice = Kit.segmented(option(choices, "Sound"), PackedStringArray(["Off", "Quiet", "Normal"]),
		nearest(Settings.MASTER_VOLUMES, Settings.master_volume()), set_sound, PackedStringArray(["SoundOff", "SoundQuiet", "SoundNormal"]))
	sound_choice.get_child(0).tooltip_text = "Everything the game plays: voices, screens and the world"
	ambience_choice = Kit.segmented(option(choices, "Ambience"), PackedStringArray(["Off", "Quiet", "Normal", "Full"]),
		nearest(Settings.AMBIENCE_VOLUMES, Settings.ambience_volume()), set_ambience, PackedStringArray(["AmbienceOff", "AmbienceQuiet", "AmbienceNormal", "AmbienceFull"]))
	ambience_choice.get_child(2).tooltip_text = "The sea, the wind, the falls, the fires and the birds of the Nordic world, kept quiet under the voices"
	voice_choice = Kit.segmented(option(choices, "Voice"), PackedStringArray(["On", "Off"]),
		0 if Settings.voice_on() else 1, set_voice_on, PackedStringArray(["VoiceOn", "VoiceOff"]))
	voice_choice.get_child(0).tooltip_text = "Hold the talk key or the chat's mic to talk. The microphone is open only while you hold it."
	engine_choice = Kit.segmented(option(choices, "Speech"), PackedStringArray(["This computer", "Cloud"]),
		Settings.VOICE_ENGINES.find(Settings.voice_engine()), set_voice_engine, PackedStringArray(["SpeechLocal", "SpeechCloud"]))
	engine_choice.get_child(0).tooltip_text = "Whisper hears and Kokoro speaks on this computer. Works offline; nothing leaves it."
	speak_choice = Kit.segmented(option(choices, "Spoken replies"), PackedStringArray(["On", "Off"]),
		0 if Settings.voice_speaks() else 1, set_voice_speaks, PackedStringArray(["SpeakOn", "SpeakOff"]))
	speak_choice.get_child(0).tooltip_text = "What you said aloud is answered aloud: a short summary, never code or emails. The whole reply is in the chat."
	volume_choice = Kit.segmented(option(choices, "Voice volume"), PackedStringArray(["Quiet", "Normal", "Loud"]),
		volume_index(), set_voice_volume, PackedStringArray(["VolumeQuiet", "VolumeNormal", "VolumeLoud"]))
	var key_row := option(choices, "Talk key")
	talk_key_button = Kit.button(key_row, Settings.talk_key_name(), start_rebinding, "Small")
	talk_key_button.name = "TalkKey"
	talk_key_button.tooltip_text = "Click, then press the key to hold for talking"
	# The picker and "Keep mic ready" wrap like the choices above: on one row they were wider than the narrowest
	# docked window (661 of 400), which failed the smoke test and with it every Builder task's final checks.
	var mic_choices := Kit.flow(column, 8)
	mic_choices.add_theme_constant_override("h_separation", 24)
	var mic_row := option(mic_choices, "Microphone")
	mic_row.name = "MicRow"
	mic_picker = OptionButton.new()
	mic_picker.name = "MicPicker"
	mic_picker.fit_to_longest_item = false
	mic_picker.custom_minimum_size.x = 240
	mic_picker.clip_text = true
	mic_picker.tooltip_text = "Which microphone push-to-talk listens to. Automatic uses a wired, USB or 2.4 GHz-dongle headset when one is plugged in, never a Bluetooth headset (Bluetooth often can't carry a headset's microphone while the game plays sound)."
	mic_row.add_child(mic_picker)
	if ui.world.voice:
		ui.world.voice.mic.refresh_info(ui.world.voice.mic.device_lister.call(), true)
	fill_mic_picker()
	mic_picker.item_selected.connect(set_mic_device)
	if ui.world.voice and not ui.world.voice.mic.devices_changed.is_connected(fill_mic_picker):
		# pactl's names arrive a moment later, and a headset plugged in while the sheet is open shows at once.
		ui.world.voice.mic.devices_changed.connect(fill_mic_picker)
	keep_choice = Kit.segmented(option(mic_choices, "Keep mic ready"), PackedStringArray(["Off", "On"]),
		1 if Settings.keep_mic_ready() else 0, set_keep_mic_ready, PackedStringArray(["KeepReadyOff", "KeepReadyOn"]))
	keep_choice.get_child(1).tooltip_text = "Keeps the microphone open while Voice is on, for headsets that switch modes slowly. A Bluetooth headset then stays in headset mode, which lowers its playback quality, and the microphone is open all the time (still never recorded unless you hold the key)."
	var details: String = ui.world.voice.silent_details if ui.world.voice else ""
	if details != "":
		var detail_label := Kit.paragraph(column, "Details: " + details, "Caption", Tokens.TERTIARY)
		detail_label.name = "MicDetails"
	voice_status = Kit.paragraph(column, "", "Caption", Tokens.TERTIARY)
	voice_status.name = "VoiceStatus"
	refresh_voice()

## What the server says voice can do now, and Cloud offered only when it can be used.
func refresh_voice() -> void:
	if not is_instance_valid(voice_status):
		return
	var cloud: Dictionary = ui.sidecar.voice.get("cloud", {}).get("stt", {})
	var cloud_segment: Button = engine_choice.get_child(1)
	# Offered whenever the server has a cloud engine (one only lacking its key can be chosen again once it's added).
	cloud_segment.disabled = not cloud.get("ready", false) and not cloud.has("add_command") and Settings.voice_engine() != "cloud"
	cloud_segment.tooltip_text = "OpenAI hears and speaks: your recordings and the replies go to its servers." \
		if cloud.get("ready", false) else str(cloud.get("detail", "Cloud speech isn't available."))
	var local: Dictionary = ui.sidecar.voice.get("local", {})
	var lines := PackedStringArray()
	if ui.sidecar.voice.is_empty():
		lines.append("The Hyprtown server isn't connected, so voice can't be used now.")
	else:
		for part in ["stt", "tts"]:
			if not local.get(part, {}).get("ready", false):
				lines.append(str(local.get(part, {}).get("detail", "")))
	if lines.is_empty():
		lines.append("Recordings are never saved: what you say becomes a chat message only when it is sent.")
	voice_status.text = " ".join(lines)

## "Automatic" first (DECISIONS 172: the best wired or USB input, else the system default; it names what it uses now),
## then each input the audio server lists by its own name ("USB Audio Device", a Bluetooth headset's name; the id in its tooltip),
## Bluetooth ones marked; the saved one is selected (or Automatic, when it has gone). The list is read when the sheet
## opens and again when the devices change, so a headset connected since shows.
func fill_mic_picker() -> void:
	if not is_instance_valid(mic_picker):
		return
	var mic = ui.world.voice.mic if ui.world.voice else null
	var ids: PackedStringArray = mic.device_lister.call() if mic else AudioServer.get_input_device_list()
	var auto_now: String = mic.choose_automatic(ids) if mic else "Default"
	var info: Dictionary = mic.info if mic else {}
	mic_picker.clear()
	var saved := Settings.mic_device()
	mic_picker.add_item("Automatic" if auto_now == "Default" else "Automatic: %s" % MicDevices.label_of(auto_now, info))
	mic_picker.set_item_metadata(0, "Default")
	mic_picker.set_item_tooltip(0, "A wired, USB or 2.4 GHz-dongle headset when one is plugged in, else the system default; never a Bluetooth headset's microphone.")
	for device in ids:
		var kind := MicDevices.kind_of(device, info)
		if device == "Default" or kind == "monitor":
			continue
		var label := MicDevices.label_of(device, info)
		if kind == "bluetooth" and not "bluetooth" in label.to_lower():
			label += " (Bluetooth)"
		mic_picker.add_item(label)
		mic_picker.set_item_metadata(mic_picker.item_count - 1, device)
		mic_picker.set_item_tooltip(mic_picker.item_count - 1, device)
		if device == saved:
			mic_picker.select(mic_picker.item_count - 1)
	if saved == "" or mic_picker.selected < 0:
		mic_picker.select(0)

func set_mic_device(index: int) -> void:
	Settings.set_mic_device(str(mic_picker.get_item_metadata(index)))
	if ui.world.voice:
		ui.world.voice.mic.apply_device()

func set_keep_mic_ready(index: int) -> void:
	Settings.set_keep_mic_ready(index == 1)
	if ui.world.voice:
		ui.world.voice.warm()

func set_voice_on(index: int) -> void:
	Settings.set_voice_on(index == 0)
	if ui.world.voice:
		ui.world.voice.warm()
		ui.world.voice.refresh()

func set_voice_engine(index: int) -> void:
	Settings.set_voice_engine(Settings.VOICE_ENGINES[clampi(index, 0, Settings.VOICE_ENGINES.size() - 1)])
	# The server gets ready for it (Cloud looks for its key now) and says how it stands.
	ui.sidecar.voice_action("warm", {"engine": Settings.voice_engine()})
	refresh_voice()

func set_voice_speaks(index: int) -> void:
	Settings.set_voice_speaks(index == 0)
	if index != 0 and ui.world.voice:
		ui.world.voice.stop_speaking()

func volume_index() -> int:
	var best := 0
	for index in Settings.VOICE_VOLUMES.size():
		if absf(Settings.VOICE_VOLUMES[index] - Settings.voice_volume()) < absf(Settings.VOICE_VOLUMES[best] - Settings.voice_volume()):
			best = index
	return best

## The index of the choice nearest `value` among `values`.
static func nearest(values: Array[float], value: float) -> int:
	var best := 0
	for index in values.size():
		if absf(values[index] - value) < absf(values[best] - value):
			best = index
	return best

func set_sound(index: int) -> void:
	Settings.set_master_volume(Settings.MASTER_VOLUMES[clampi(index, 0, Settings.MASTER_VOLUMES.size() - 1)])
	Ambience.apply_volumes()

func set_ambience(index: int) -> void:
	Settings.set_ambience_volume(Settings.AMBIENCE_VOLUMES[clampi(index, 0, Settings.AMBIENCE_VOLUMES.size() - 1)])
	Ambience.apply_volumes()

func set_voice_volume(index: int) -> void:
	Settings.set_voice_volume(Settings.VOICE_VOLUMES[clampi(index, 0, Settings.VOICE_VOLUMES.size() - 1)])
	if ui.world.voice:
		ui.world.voice.speaker.volume = Settings.voice_volume()

## The next key press becomes the talk key, or with `screen` the screen key.
func start_rebinding(screen := false) -> void:
	rebinding = true
	rebinding_screen = screen
	var button := screen_key_button if screen else talk_key_button
	if is_instance_valid(button):
		button.text = "Press a key…"

## The next key press becomes the talk key or the screen key (Esc keeps the old one; a key the world already uses, or
## the other of the two, is refused). True when it took this press.
func take_key(event: InputEventKey) -> bool:
	var button := screen_key_button if rebinding_screen else talk_key_button
	if not rebinding or not is_instance_valid(button):
		rebinding = false
		return false
	rebinding = false
	var screen := rebinding_screen
	rebinding_screen = false
	if event.keycode != KEY_ESCAPE:
		var taken := Settings.set_screen_key(event.physical_keycode) if screen else Settings.set_talk_key(event.physical_keycode)
		if not taken:
			ui.toast("%s is already used in the world; choose another key." % OS.get_keycode_string(event.keycode))
	button.text = Settings.screen_key_name() if screen else Settings.talk_key_name()
	return true

## A setting's name and, after it, its control.
func option(parent: Node, title: String) -> HBoxContainer:
	var row := Kit.row(parent, 12)
	Kit.label(row, title, "Body").size_flags_vertical = Control.SIZE_SHRINK_CENTER
	return row

## A key changed a setting while the sheet is open (F9, F11): show what is now true. `fullscreen` is
## what the window was just asked for, since macOS takes a moment to get there.
func refresh(fullscreen: bool) -> void:
	if ui.current_view != "controls" or not is_instance_valid(graphics_choice):
		return
	for choice in [[glass_choice, 1 if ui.reduced_transparency else 0], [graphics_choice, Quality.QUALITIES.find(ui.world.quality)],
			[light_choice, light_index()]]:
		for segment: Button in choice[0].get_children():
			segment.set_pressed_no_signal(segment.get_index() == choice[1])
	fullscreen_button.text = fullscreen_text(fullscreen)

## Saved, and the interface is redrawn at that size now.
func set_ui_size(index: int) -> void:
	Settings.set_ui_size(Settings.UI_SIZES[clampi(index, 0, Settings.UI_SIZES.size() - 1)])
	ui.apply_ui_scale()

## Saved; every transition from now on follows it.
func set_motion(index: int) -> void:
	Settings.set_reduced_motion(index == 1)
	update_camera_motion()

## Saved: how much each footstep moves the view from now on.
func set_camera_motion(index: int) -> void:
	Settings.set_camera_motion(Settings.CAMERA_MOTIONS[clampi(index, 0, Settings.CAMERA_MOTIONS.size() - 1)])

## Camera motion is held off while motion is Reduced: its choices are disabled and say why.
func update_camera_motion() -> void:
	if not is_instance_valid(camera_motion_choice):
		return
	var held := Settings.reduced_motion()
	for segment: Button in camera_motion_choice.get_children():
		segment.disabled = held and segment.get_index() > 0
		segment.tooltip_text = "Off while motion is Reduced" if held and segment.get_index() > 0 else \
			("The view stays still as you walk" if segment.get_index() == 0 else "The view dips a little with each footstep (about %d mm at its most)" % roundi(12.0 * Settings.CAMERA_MOTIONS[segment.get_index()]))

func set_glass(index: int) -> void:
	ui.set_reduced_transparency(index == 1)
	# Saved, so it holds on the next launch instead of following macOS again.
	Settings.set_solid_glass(index == 1)

## Saved, and the view widens or narrows now.
func set_field_of_view(index: int) -> void:
	var degrees: float = Settings.FIELDS_OF_VIEW[clampi(index, 0, Settings.FIELDS_OF_VIEW.size() - 1)]
	Settings.set_field_of_view(degrees)
	ui.world.player.camera.fov = degrees

## How wide a view `tall` degrees high is across a 16:9 window.
static func across(tall: float) -> float:
	return rad_to_deg(2.0 * atan(tan(deg_to_rad(tall) * 0.5) * 16.0 / 9.0))

func set_graphics(index: int) -> void:
	ui.world.set_graphics(Quality.QUALITIES[index])

## What each light is, for its tooltip.
const LIGHT_TIPS := {
	"overcast": "Soft overcast over the skerries",
	"dusk": "Blue hour after the sun has gone behind the fjord's wall, the lamps and windows lit",
}

## What each weather is, for its tooltip.
const WEATHER_TIPS := {
	"calm": "The light as it is: no rain",
	"changing": "Now and then the cloud thickens, a drizzle or rain comes in off the sea and clears again, over minutes",
	"rain": "Rain: on the decks, the water and the glass, heard inside on the windows",
}

## Where the world's weather is among its modes (Changing while it holds a tool's stage).
func weather_index() -> int:
	var weather: Node = ui.world.get("weather")
	if weather == null:
		return 0
	return maxi(0, (weather.MODES as Array).find(weather.mode))

func set_weather(index: int) -> void:
	var weather: Node = ui.world.get("weather")
	if weather == null:
		return
	var modes: Array = weather.MODES
	var mode: String = modes[clampi(index, 0, modes.size() - 1)]
	weather.set_mode(mode)
	# Saved, so the world opens in it next time.
	Settings.set_weather(mode)

## Where the world's light is among its lights.
func light_index() -> int:
	return maxi(0, (NordicLight.LIGHT_NAMES as Dictionary).keys().find(ui.world.light))

func set_light(index: int) -> void:
	var keys: Array = (NordicLight.LIGHT_NAMES as Dictionary).keys()
	var light: String = keys[clampi(index, 0, keys.size() - 1)]
	ui.world.set_light(light)
	# Saved, so the world opens in it next time.
	Settings.set_light(light)

func fullscreen_text(fullscreen: bool) -> String:
	return "Leave fullscreen" if fullscreen else "Enter fullscreen · F11"

## Words for a contractor, left in its composer to finish (nothing is sent until you do).
func draft(contractor_id: String, words: String) -> void:
	var chips := AsksChips.new()
	chips.ui = ui
	chips.ask(contractor_id, words, false)
