extends RefCounted
## The interface's saved preferences and the macOS accessibility settings they start from. Only a choice
## the user makes in the app is saved (user://interface.cfg); anything they never touched follows macOS:
##   [view]  glass = "frosted" | "solid"   Reduce Transparency, chosen in the "?" sheet
##   [view]  motion = "full" | "reduced"    Reduce Motion, chosen in the "?" sheet
##   [view]  nordic_light = "overcast" | "dusk"  the world's light, chosen in the "?" sheet (scripts/nordic/light.gd's LIGHTS)
##   [view]  nordic_weather = "calm" | "changing" | "rain"  the world's weather (scripts/nordic/weather.gd)
##   [view]  fov = 60 | 72 | 80             the camera's field of view (vertical degrees), chosen in the "?" sheet
##   [view]  dock_width, wide_width = 520     a docked window's width (points), dragged by its left edge
##   [view]  ui_size = 0 | 1.0 | 1.25 | 1.5   the interface's size, chosen in the "?" sheet (0: Auto, by the window's height)
##   [hints] controls_seen = true           the first-launch "Press ? for controls" toast was shown once
##   [genesis] follows = false              Genesis stays put instead of walking with you (it does by default)
## Increase Contrast (Tokens) comes from macOS only and is never saved; Reduce Motion follows the system's setting
## (macOS only: Linux reports none) until the user chooses in the "?" sheet.
const Tokens = preload("res://scripts/ui/tokens.gd")
const USER_FILE := "user://interface.cfg"
## The fields of view the "?" sheet offers (vertical degrees; across a 16:9 screen about 92, 104 and 112), and the
## default: 72, which the game has always had.
const FIELDS_OF_VIEW: Array[float] = [60.0, 72.0, 80.0]
const DEFAULT_FIELD_OF_VIEW := 72.0

## Where preferences are saved. Headless runs (tests, tools) keep them in memory only, so a test can never
## change the player's settings; a test that checks saving points this at a file of its own (use_file()).
static var path := "" if DisplayServer.get_name() == "headless" else USER_FILE
static var _config: ConfigFile

static func use_file(file: String) -> void:
	path = file
	_config = null

static func config() -> ConfigFile:
	if _config == null:
		_config = ConfigFile.new()
		# A missing file only means nothing has been chosen yet.
		if path != "" and FileAccess.file_exists(path):
			_config.load(path)
	return _config

static func save() -> void:
	if path != "":
		config().save(path)

## Solid (opaque) glass: the user's own choice if they made one, otherwise macOS Reduce Transparency.
static func solid_glass() -> bool:
	var fallback := "solid" if Tokens.reduce_transparency() else "frosted"
	return config().get_value("view", "glass", fallback) == "solid"

static func set_solid_glass(solid: bool) -> void:
	config().set_value("view", "glass", "solid" if solid else "frosted")
	save()

## The world's light as the user last chose it, or "" if they never did (the world then uses its default).
static func light() -> String:
	return str(config().get_value("view", "nordic_light", ""))

static func set_light(light: String) -> void:
	config().set_value("view", "nordic_light", light)
	save()

## The world's weather as the user last chose it ("calm", "changing" or "rain"; scripts/nordic/weather.gd), or
## "" if they never did (the world then uses its default, Weather.DEFAULT_MODE).
static func weather() -> String:
	return str(config().get_value("view", "nordic_weather", ""))

static func set_weather(mode: String) -> void:
	config().set_value("view", "nordic_weather", mode)
	save()

## Reduced motion: the user's own choice if they made one, otherwise the system's Reduce Motion (off where unknown).
static func reduced_motion() -> bool:
	var fallback := "reduced" if Tokens.reduce_motion() else "full"
	return config().get_value("view", "motion", fallback) == "reduced"

static func set_reduced_motion(reduced: bool) -> void:
	config().set_value("view", "motion", "reduced" if reduced else "full")
	save()

## True once per install: the "Press ? for controls" toast has not been shown. Never due where nothing is
## saved (headless), since it would then show on every launch.
static func controls_hint_due() -> bool:
	return path != "" and not config().get_value("hints", "controls_seen", false)

static func mark_controls_hint_shown() -> void:
	config().set_value("hints", "controls_seen", true)
	save()

## Genesis walks with you unless you last told it to stay or go home.
static func companion_follows() -> bool:
	return config().get_value("genesis", "follows", true)

static func set_companion_follows(follows: bool) -> void:
	config().set_value("genesis", "follows", follows)
	save()

## The camera's field of view (degrees, vertical: Camera3D keeps the height), as the user last chose it in the "?" sheet,
## else the default; anything not among FIELDS_OF_VIEW comes back as the nearest of them.
static func field_of_view() -> float:
	var chosen := float(config().get_value("view", "fov", DEFAULT_FIELD_OF_VIEW))
	var nearest := DEFAULT_FIELD_OF_VIEW
	for choice: float in FIELDS_OF_VIEW:
		if absf(choice - chosen) < absf(nearest - chosen):
			nearest = choice
	return nearest

static func set_field_of_view(degrees: float) -> void:
	config().set_value("view", "fov", degrees)
	save()

## The interface's sizes the "?" sheet offers: Auto (0: by the window's height, interface.gd auto_ui_size()), then fixed.
const UI_SIZES: Array[float] = [0.0, 1.0, 1.25, 1.5]

## The interface's size as the user chose it, or 0 for Auto.
static func ui_size() -> float:
	return float(config().get_value("view", "ui_size", 0.0))

static func set_ui_size(size: float) -> void:
	config().set_value("view", "ui_size", size)
	save()

## The width the user dragged a docked window to (scripts/ui/shell.gd; "dock" or "wide"), or 0 for the usual one.
static func dock_width(placement: String) -> float:
	return float(config().get_value("view", placement + "_width", 0.0))

## 0 forgets the width (back to the usual one).
static func set_dock_width(placement: String, width: float) -> void:
	if width <= 0.0:
		if config().has_section_key("view", placement + "_width"):
			config().erase_section_key("view", placement + "_width")
	else:
		config().set_value("view", placement + "_width", roundf(width))
	save()

# ---- camera motion (DECISIONS 114) --------------------------------------------------------------------------------------
##   [view] camera_motion = 0.0      how much the view moves with your body (a footstep's bob, a landing's dip), 0..1;
##                                   off by default, and always off with Reduce Motion
const CAMERA_MOTIONS: Array[float] = [0.0, 0.25, 0.5, 1.0]

static func camera_motion() -> float:
	if reduced_motion():
		return 0.0
	return clampf(float(config().get_value("view", "camera_motion", 0.0)), 0.0, 1.0)

## What was chosen, whatever Reduce Motion says (the "?" sheet shows it).
static func chosen_camera_motion() -> float:
	return clampf(float(config().get_value("view", "camera_motion", 0.0)), 0.0, 1.0)

static func set_camera_motion(amount: float) -> void:
	config().set_value("view", "camera_motion", clampf(amount, 0.0, 1.0))
	save()

# ---- sound (DECISIONS 107) ----------------------------------------------------------------------------------------
##   [sound] master = 1.0            everything the game plays (voices, screens, the world), 0..1
##   [sound] ambience = 0.6          the Nordic world's ambient sound (scripts/nordic/ambience.gd), 0..1: quiet by default
## The "?" sheet's choices for each (Off, Quiet, Normal; and Full for the ambience).
const MASTER_VOLUMES: Array[float] = [0.0, 0.4, 1.0]
const AMBIENCE_VOLUMES: Array[float] = [0.0, 0.35, 0.6, 1.0]
const DEFAULT_AMBIENCE := 0.6

static func master_volume() -> float:
	return clampf(float(config().get_value("sound", "master", 1.0)), 0.0, 1.0)

static func set_master_volume(volume: float) -> void:
	config().set_value("sound", "master", clampf(volume, 0.0, 1.0))
	save()

static func ambience_volume() -> float:
	return clampf(float(config().get_value("sound", "ambience", DEFAULT_AMBIENCE)), 0.0, 1.0)

static func set_ambience_volume(volume: float) -> void:
	config().set_value("sound", "ambience", clampf(volume, 0.0, 1.0))
	save()

# ---- voice (DECISIONS 97) ----------------------------------------------------------------------------------------
##   [voice] on = true              push-to-talk listens (the microphone opens only while the key or mic button is held)
##   [voice] engine = "local"       "local" (this computer, offline) or "cloud" (audio goes to the cloud provider)
##   [voice] speak = true           replies to what you said are spoken (a short summary; the full text is in the chat)
##   [voice] volume = 0.8           how loud the agents speak, 0..1
##   [voice] key = KEY_V            the push-to-talk key, by its place on the keyboard (a physical keycode)
const VOICE_ENGINES := ["local", "cloud"]
const VOICE_VOLUMES: Array[float] = [0.45, 0.8, 1.0]
const DEFAULT_TALK_KEY := KEY_V

static func voice_on() -> bool:
	return bool(config().get_value("voice", "on", true))

static func set_voice_on(on: bool) -> void:
	config().set_value("voice", "on", on)
	save()

## [voice] mic = ""              the input device's name ("" is the system default)
## [voice] keep_ready = false     keep the input stream open while Voice is on (headsets that switch profiles slowly)
static func mic_device() -> String:
	return str(config().get_value("voice", "mic", ""))

static func set_mic_device(device_name: String) -> void:
	config().set_value("voice", "mic", "" if device_name == "Default" else device_name)
	save()

## [voice] last_working_mic = ""  the last microphone that recorded sound (a named device, never "Default")
static func last_working_mic() -> String:
	return str(config().get_value("voice", "last_working_mic", ""))

static func set_last_working_mic(device_name: String) -> void:
	if device_name != "Default" and device_name != last_working_mic():
		config().set_value("voice", "last_working_mic", device_name)
		save()

static func keep_mic_ready() -> bool:
	return bool(config().get_value("voice", "keep_ready", false))

static func set_keep_mic_ready(on: bool) -> void:
	config().set_value("voice", "keep_ready", on)
	save()

static func voice_engine() -> String:
	var engine := str(config().get_value("voice", "engine", "local"))
	return engine if engine in VOICE_ENGINES else "local"

static func set_voice_engine(engine: String) -> void:
	config().set_value("voice", "engine", engine if engine in VOICE_ENGINES else "local")
	save()

static func voice_speaks() -> bool:
	return bool(config().get_value("voice", "speak", true))

static func set_voice_speaks(speaks: bool) -> void:
	config().set_value("voice", "speak", speaks)
	save()

static func voice_volume() -> float:
	return clampf(float(config().get_value("voice", "volume", 0.8)), 0.0, 1.0)

static func set_voice_volume(volume: float) -> void:
	config().set_value("voice", "volume", clampf(volume, 0.0, 1.0))
	save()

## The push-to-talk key (a physical keycode). Never a key the world already uses (WASD, E, G, F, B, the numbers, the
## screen key...).
static func talk_key() -> Key:
	var key := int(config().get_value("voice", "key", DEFAULT_TALK_KEY)) as Key
	return key if talk_key_allowed(key) else DEFAULT_TALK_KEY

static func set_talk_key(key: Key) -> bool:
	if not talk_key_allowed(key):
		return false
	config().set_value("voice", "key", int(key))
	save()
	return true

## Keys already taken by walking, interacting, travel, panels and the view, and keys that type nothing useful to
## hold (modifiers, Esc, Enter, Tab, Space). Nor the screen key.
static func talk_key_allowed(key: Key) -> bool:
	return world_key_free(key) and key != _stored_key("view", "screen_key", DEFAULT_SCREEN_KEY)

## A key the world itself doesn't use: not walking, E, G and F, B, the numbers, the view's F keys, modifiers, Esc,
## Enter, Tab or Space.
static func world_key_free(key: Key) -> bool:
	var taken := [KEY_W, KEY_A, KEY_S, KEY_D, KEY_E, KEY_G, KEY_F, KEY_B, KEY_SPACE, KEY_SHIFT, KEY_CTRL, KEY_ALT,
		KEY_META, KEY_ESCAPE, KEY_ENTER, KEY_KP_ENTER, KEY_TAB, KEY_F5, KEY_F8, KEY_F9, KEY_F11, KEY_CAPSLOCK, KEY_NONE]
	if key in taken or (key >= KEY_0 and key <= KEY_9):
		return false
	return key != KEY_UNKNOWN

static func _stored_key(section: String, name: String, fallback: Key) -> Key:
	return int(config().get_value(section, name, fallback)) as Key

## The key's name as a keycap shows it ("V", "F4").
static func talk_key_name() -> String:
	# Headless runs have no keyboard layout to ask (it would log an error): the key's US name.
	var shown := talk_key() if DisplayServer.get_name() == "headless" else DisplayServer.keyboard_get_keycode_from_physical(talk_key())
	return OS.get_keycode_string(shown if shown != KEY_NONE else talk_key())

## The screen key (DECISIONS 128; a physical keycode, C by default): uses the screen in view, seated or standing, and
## leaves it again. Never the talk key, nor a key the world already uses (E, WASD, Esc, F5, F11...).
##   [view] screen_key = KEY_C
const DEFAULT_SCREEN_KEY := KEY_C

static func screen_key() -> Key:
	var key := _stored_key("view", "screen_key", DEFAULT_SCREEN_KEY)
	return key if screen_key_allowed(key) else DEFAULT_SCREEN_KEY

static func set_screen_key(key: Key) -> bool:
	if not screen_key_allowed(key):
		return false
	config().set_value("view", "screen_key", int(key))
	save()
	return true

static func screen_key_allowed(key: Key) -> bool:
	return world_key_free(key) and key != _stored_key("voice", "key", DEFAULT_TALK_KEY) and key != KEY_V

## The screen key's name as a keycap shows it ("C").
static func screen_key_name() -> String:
	return key_name(screen_key())

## At a screen, left Alt with this physical key opens the answer sheet (DECISIONS 257, scripts/browser/screen_use.gd): J,
## as J is Work in the world. Left Alt only: AltGr types characters on other layouts. Every place that names the chord
## asks answer_chord_name().
const ANSWER_KEY := KEY_J

## "Alt+J", on this keyboard's layout.
static func answer_chord_name() -> String:
	return "Alt+" + key_name(ANSWER_KEY)

## A physical key's name on this keyboard's layout (its US name where there is no layout to ask: headless runs).
static func key_name(key: Key) -> String:
	var shown := key if DisplayServer.get_name() == "headless" else DisplayServer.keyboard_get_keycode_from_physical(key)
	return OS.get_keycode_string(shown if shown != KEY_NONE else key)
