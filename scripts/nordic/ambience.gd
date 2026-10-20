extends Node3D
## The Nordic world's ambient sound (docs/research/case_studies_life.md, action 1; DECISIONS 107). Nature only: the sea,
## the wind in the pines, the waterfall, water at the piles and on the skerries, the fires, the jetty's timber, gulls,
## oystercatchers at dusk and a raven on the cliff. None of it stands for anything the runtime does, so none of it ever
## follows a record (AGENTS.md: nothing moves or sounds for work the runtime hasn't reported).
##
## Three layers, after the case studies (Firewatch, The Witness, Hellblade II):
##   - beds, heard everywhere, each weighed by where the listener stands: the open sea's wash by how much open water is
##     round them, the wind in the pines by how many trees are near, and both by the light (dusk is thinner: Dredge);
##     the wind's level and brightness follow the gust at the listener (scripts/nordic/wind.gd, the gust the trees sway
##     in), so a gust is heard as it is seen crossing the heath;
##   - fixed emitters, positional: the falls (loud at the pool, still faint at the lodge, a landmark you hear), water
##     lapping at the boardwalks' piles and the jetty, the swell on the skerries' rocks facing it, each fire;
##   - one-shots, positional, on timers gated by the light: gulls by day (from a gull in the air when there is one,
##     scripts/nordic/birds.gd), oystercatchers at dusk, a raven along the cliff, the jetty's timber and mooring lines
##     creaking as the boat rides the swell (only while the jetty and the boat are there: they are grant architecture).
## Inside a pavilion (each room's box, the same as its reflection probe's; an Area3D per room), what plays in the room
## gets a short room reverb (its sources routed to the room bus by the area) and everything outside comes "through the
## glass": lower and duller. Step out and the world opens up.
##
## The buses (made here, not in a bus layout file, as the screens' and the microphone's are):
##   Master  <- Ambience (the "?" sheet's Ambience volume) <- AmbienceOutside (the glass: a low-pass and a cut while
##   you are inside) <- AmbienceWind (the wind beds: brighter in a gust)
##                                                         <- AmbienceRoom (a short room reverb, for the rooms' sources)
## Levels are set by measurement, not by ear (the owner has no speakers on now): every sound's loudness is measured
## (LUFS, `lufs` in SOUNDS, tools/sound_levels.py) and played at the loudness it should have where it is heard
## (`level`, LUFS at full weight, or at `unit` metres for a positional one), so a loud recording and a quiet one sit
## where they should. tools/ambience_levels.gd records what the mix gives at each judging view and zone.
## The sounds are third-party recordings (CC0, from Freesound), fetched by tools/fetch_assets.py into
## assets/external/freesound/, never committed; without them the world is silent, as before, and nothing else changes.
const Layout = preload("res://scripts/nordic/layout.gd")
const Wind = preload("res://scripts/nordic/wind.gd")
const Settings = preload("res://scripts/ui/settings.gd")
const Weather = preload("res://scripts/nordic/weather.gd")

const FOLDER := "res://assets/external/freesound/"
const BUS := "Ambience"
const OUTSIDE_BUS := "AmbienceOutside"
const WIND_BUS := "AmbienceWind"
const ROOM_BUS := "AmbienceRoom"
## The physics layer the rooms' areas sit on (only the ambience's own players look for it, so the voices and the
## screens are never re-routed by them).
const ROOM_LAYER := 1 << 19

## The sounds: each file (assets/manifest.json "freesound" says where it comes from and its licence) and its measured
## loudness (`lufs`, integrated, the whole file; tools/sound_levels.py); one-shots are cut from longer recordings
## (`cuts`: [start s, length s, its own loudness in LUFS]). `level` is the loudness it is played at: for a bed, where its
## weight is full; for a positional sound, at `unit` metres from it (it falls off 6 dB a doubling of distance beyond).
const SOUNDS := {
	"sea": {"file": "sea_185225.ogg", "lufs": -37.3, "level": -27.0},
	"surf": {"file": "surf_648860.ogg", "lufs": -18.6, "level": -26.0, "unit": 6.0},
	"lapping": {"file": "lapping_838025.ogg", "lufs": -31.7, "level": -30.0, "unit": 2.0},
	"pines": {"file": "pines_202989.ogg", "lufs": -34.9, "level": -29.0},
	"breeze": {"file": "breeze_184277.ogg", "lufs": -33.4, "level": -35.0},
	# The weather's rain (scripts/nordic/weather.gd; DECISIONS 122): outside, a drizzle on the plants and heavy rain
	# (heard through the glass from inside, as the rest of the outside is); inside a room, the rain on its glass, close,
	# a light patter and a heavy rain on the panes overhead; and water dripping off the roofs' edges near you.
	"rain_light": {"file": "rain_light_637564.ogg", "lufs": -39.8, "level": -33.0},
	"rain_heavy": {"file": "rain_heavy_200272.ogg", "lufs": -35.9, "level": -28.0},
	"rain_glass": {"file": "rain_glass_81819.ogg", "lufs": -27.1, "level": -35.0},
	"rain_glass_heavy": {"file": "rain_glass_heavy_717572.ogg", "lufs": -26.1, "level": -31.0},
	"drips": {"file": "drips_180948.ogg", "lufs": -36.9, "level": -34.0, "unit": 2.0},
	"falls": {"file": "falls_165108.ogg", "lufs": -14.3, "level": -24.0, "unit": 14.0},
	"fire": {"file": "fire_496130.ogg", "lufs": -33.0, "level": -27.0, "unit": 3.0},
	# The home wing's linear gas fire: a soft, steady roar of its own (DECISIONS 114), quieter than the hearth's logs.
	"gas_fire": {"file": "gas_fire_542698.ogg", "lufs": -17.4, "level": -34.0, "unit": 2.5},
	# A far boat's engine past the world's edge (scripts/nordic/sea_life.gd plays it with the boat): the stretch of the
	# recording where it heads off, heard from far out, faint.
	"far_boat": {"level": -30.0, "unit": 40.0, "reach": 900.0, "cuts": [["far_boat_264837.ogg", 35.0, 39.0, -34.0]]},
	# A fish jumping (sea_life.gd).
	"splash": {"level": -30.0, "unit": 6.0, "reach": 70.0, "cuts": [
		["splash_1_507091.ogg", 0.49, 4.45, -23.1],
		["splash_2_507092.ogg", 0.0, 2.22, -28.9],
	]},
	# The common gulls' calls: a ring-billed gull's, the common gull's closest relative (no CC0 common gull was found;
	# DECISIONS 114), from a common gull you can see (scripts/nordic/birds.gd).
	"small_gull": {"level": -28.0, "unit": 10.0, "reach": 140.0, "cuts": [
		["small_gull_1_567034.ogg", 6.94, 1.0, -33.4],
		["small_gull_1_567034.ogg", 69.2, 0.65, -30.8],
		["small_gull_1_567034.ogg", 71.84, 0.64, -32.8],
		["small_gull_1_567034.ogg", 73.19, 0.58, -27.6],
		["small_gull_1_567034.ogg", 74.91, 0.6, -32.8],
		["small_gull_1_567034.ogg", 77.71, 0.57, -30.9],
		["small_gull_1_567034.ogg", 79.02, 1.22, -31.9],
		["small_gull_1_567034.ogg", 87.04, 3.67, -21.5],
		["small_gull_1_567034.ogg", 91.47, 0.66, -32.1],
		["small_gull_1_567034.ogg", 93.01, 1.02, -30.5],
	]},
	"creak": {"level": -33.0, "unit": 3.0, "reach": 30.0, "cuts": [
		["creak_145721.ogg", 30.61, 3.83, -13.0],
		["creak_145721.ogg", 35.66, 4.5, -17.7],
		["creak_145721.ogg", 52.29, 4.5, -14.8],
		["creak_145721.ogg", 57.57, 4.5, -20.5],
	]},
	"gull": {"level": -26.0, "unit": 12.0, "reach": 160.0, "cuts": [
		["gull_1_538016.ogg", 8.26, 4.42, -14.0],
		["gull_1_538016.ogg", 13.76, 4.5, -13.9],
		["gull_2_538015.ogg", 0.0, 1.72, -13.1],
		["gull_2_538015.ogg", 2.48, 1.4, -14.5],
		["gull_2_538015.ogg", 6.7, 0.5, -23.1],
		["gull_2_538015.ogg", 7.57, 1.59, -22.6],
		["gull_2_538015.ogg", 10.95, 4.5, -16.1],
		["gull_2_538015.ogg", 18.79, 1.59, -22.7],
		["gull_3_744592.ogg", 1.35, 1.04, -24.5],
		["gull_3_744592.ogg", 2.66, 1.13, -24.2],
		["gull_3_744592.ogg", 3.88, 4.5, -13.5],
		["gull_3_744592.ogg", 11.11, 0.61, -17.2],
		["gull_4_73497.ogg", 0.0, 3.68, -26.3],
	]},
	"wader": {"level": -29.0, "unit": 15.0, "reach": 160.0, "cuts": [
		["wader_1_400068.ogg", 1.45, 1.84, -22.2],
		["wader_1_400068.ogg", 5.82, 4.42, -18.5],
		["wader_1_400068.ogg", 10.32, 3.06, -16.9],
		["wader_1_400068.ogg", 15.77, 1.02, -28.6],
		["wader_1_400068.ogg", 16.86, 4.5, -22.6],
		["wader_1_400068.ogg", 23.34, 1.44, -28.8],
		["wader_1_400068.ogg", 24.93, 4.44, -23.6],
		["wader_1_400068.ogg", 37.43, 4.09, -28.3],
		["wader_1_400068.ogg", 41.65, 1.59, -25.2],
		["wader_1_400068.ogg", 43.4, 0.86, -28.0],
		["wader_2_348211.ogg", 0.0, 3.39, -30.2],
		["wader_2_348211.ogg", 5.98, 1.51, -23.0],
		["wader_2_348211.ogg", 9.07, 2.65, -26.5],
		["wader_2_348211.ogg", 13.5, 0.71, -23.1],
		["wader_2_348211.ogg", 14.33, 2.53, -29.2],
		["wader_2_348211.ogg", 17.47, 2.94, -24.4],
		["wader_2_348211.ogg", 21.03, 0.74, -22.3],
		["wader_2_348211.ogg", 26.85, 3.87, -23.8],
		["wader_2_348211.ogg", 31.71, 0.68, -20.8],
		["wader_2_348211.ogg", 32.85, 3.34, -27.4],
		["wader_2_348211.ogg", 36.55, 2.51, -25.1],
		["wader_2_348211.ogg", 40.87, 0.66, -24.7],
		["wader_2_348211.ogg", 42.29, 0.61, -24.6],
		["wader_2_348211.ogg", 43.22, 3.76, -32.5],
		["wader_2_348211.ogg", 48.52, 2.0, -24.1],
		["wader_2_348211.ogg", 53.4, 0.55, -24.1],
		["wader_2_348211.ogg", 64.67, 0.71, -21.3],
		["wader_2_348211.ogg", 69.14, 1.15, -22.0],
		["wader_2_348211.ogg", 73.07, 2.18, -28.4],
		["wader_2_348211.ogg", 76.2, 0.84, -23.8],
		["wader_2_348211.ogg", 86.87, 3.21, -23.3],
		["wader_2_348211.ogg", 91.03, 1.23, -22.9],
		["wader_2_348211.ogg", 94.53, 0.74, -25.4],
	]},
	"raven": {"level": -27.0, "unit": 20.0, "reach": 220.0, "cuts": [
		["raven_1_519591.ogg", 3.25, 4.5, -34.4],
		["raven_2_790261.ogg", 0.54, 0.76, -32.5],
		["raven_2_790261.ogg", 1.68, 0.72, -31.8],
		["raven_2_790261.ogg", 2.84, 2.15, -37.4],
		["raven_2_790261.ogg", 6.42, 1.09, -33.8],
		["raven_2_790261.ogg", 9.46, 0.56, -42.9],
		["raven_2_790261.ogg", 10.75, 0.77, -33.8],
		["raven_2_790261.ogg", 11.69, 1.39, -34.8],
		["raven_2_790261.ogg", 13.23, 0.83, -43.7],
	]},
}

## How each light thins or fills the layers (Dredge: dusk sounds thinner): beds' and emitters' weights, and how often a
## one-shot comes (calls a minute on average; 0 never).
const LIGHT_MIX := {
	"overcast": {"sea": 1.0, "pines": 1.0, "breeze": 1.0, "gull": 5.0, "wader": 0.0, "raven": 0.8},
	"dusk": {"sea": 1.1, "pines": 0.75, "breeze": 0.7, "gull": 1.2, "wader": 2.2, "raven": 0.5},
}

## Where the falls sound from (its plunge, a little up the sheets) and the cliff top's line, where the raven flies.
const FALLS_AT := Vector3(-97.5, 6.0, 15.0)
const CLIFF_TOP := Vector3(-104.0, 74.0, 0.0)
## The most a one-shot's cut is lifted (dB).
const MAX_SHOT_GAIN := 6.0
## How many of each kind of emitter sound at once, the nearest (the rest are too far under them to matter).
const NEAREST := {"surf": 3, "lapping": 3, "fire": 2, "gas_fire": 1, "falls": 1, "drips": 2}
## How far from you a roof's drip is heard (m).
const DRIP_REACH := 14.0
## Inside: how much quieter and duller the outside is through the glass, and how quickly you notice (s).
const GLASS_CUT_DB := -7.0
const GLASS_CUTOFF := 1100.0
const OPEN_CUTOFF := 20000.0
const DOOR_TIME := 0.6
## The wind beds' brightness from a lull to a gust (Hz).
const LULL_CUTOFF := 1400.0
const GUST_CUTOFF := 6500.0

var world: Node
## Beds and emitters by key: Loop objects (two players crossfading round a recording).
var loops := {}
## Emitters' places, for tests and the level tool: {key: [Vector3...]}.
var spots := {}
## The rooms: [{"box": AABB, "frame": Transform3D, "area": Area3D}].
var rooms: Array = []
## The listener now: where, whether inside, how much (0 out .. 1 in, eased), and the weights the beds play at.
var listener := Vector3.ZERO
var inside := false
var indoors := 0.0
var weights := {}
var light := "overcast"
## The one-shots' players, and when each kind may sound next (seconds on this node's clock).
var shots: Array[AudioStreamPlayer3D] = []
var next_shot := {}
## The voice the one-shot being placed calls in (a common gull's for a common gull).
var _voice := ""
var clock := 0.0
var rng := RandomNumberGenerator.new()
## What it could not load (missing files: not fetched).
var missing := PackedStringArray()
## Land, for the beds' weights: a grid of LAND_CELL metres over the world (true where an island or the cliff is).
const LAND_CELL := 4.0
var _land := {}
var _trees := {}
const TREE_CELL := 10.0
var _since_zones := 1.0

static var _streams := {}
## The world's ambience while it runs (its rooms say what is indoors: scripts/characters/cloth_wind.gd asks).
static var active: Node
## Whether anything is actually played. Headless runs (the tests) work out everything but play nothing, so no test
## needs an audio device and none leaves the mixer holding a recording at exit; tools/ambience_levels.gd, which records
## the mix headless, turns it on.
static var audible := DisplayServer.get_name() != "headless"

func _init() -> void:
	name = "Ambience"

func _exit_tree() -> void:
	if active == self:
		active = null
	for player in find_children("*", "AudioStreamPlayer3D", true, false) + find_children("*", "AudioStreamPlayer", true, false):
		player.stop()
		player.set("stream", null)
	_streams.clear()

## Builds the buses, the rooms' areas, the beds and the emitters, and binds to the world (its light, its grants).
func setup(owner_world: Node) -> void:
	world = owner_world
	active = self
	rng.seed = 104
	ensure_buses()
	apply_volumes()
	_map_land()
	_map_trees()
	_rooms()
	_beds()
	_emitters()
	for k in 4:
		var player := AudioStreamPlayer3D.new()
		player.name = "Shot%d" % k
		player.bus = OUTSIDE_BUS
		player.area_mask = 0
		player.attenuation_model = AudioStreamPlayer3D.ATTENUATION_INVERSE_DISTANCE
		player.attenuation_filter_cutoff_hz = 6000.0
		player.attenuation_filter_db = -12.0
		player.doppler_tracking = AudioStreamPlayer3D.DOPPLER_TRACKING_DISABLED
		# Never louder than at its unit distance, however close a bird calls: a call is a detail, not a jolt.
		player.max_db = 0.0
		add_child(player)
		shots.append(player)
	for kind in ["gull", "wader", "raven", "creak"]:
		next_shot[kind] = rng.randf_range(2.0, 12.0)

# ---- the buses -------------------------------------------------------------------------------------------------------

## Makes the ambience's buses if they aren't there (once per run; they outlive a world switch, harmlessly).
static func ensure_buses() -> void:
	var ambience := _bus(BUS, "Master")
	if AudioServer.get_bus_effect_count(ambience) == 0:
		# Under 90 Hz the recordings carry mostly their microphones' handling and wind rumble, not the place.
		var rumble := AudioEffectHighPassFilter.new()
		rumble.cutoff_hz = 90.0
		AudioServer.add_bus_effect(ambience, rumble)
		# A splash at the piles or a gull overhead is a detail, never a jolt: the mix's peaks are held under a ceiling
		# (the levels are set by loudness; recordings of water can peak 25 dB over theirs).
		var ceiling := AudioEffectHardLimiter.new()
		ceiling.ceiling_db = -10.0
		ceiling.release = 0.25
		AudioServer.add_bus_effect(ambience, ceiling)
	var outside := _bus(OUTSIDE_BUS, BUS)
	if AudioServer.get_bus_effect_count(outside) == 0:
		var glass := AudioEffectLowPassFilter.new()
		glass.cutoff_hz = OPEN_CUTOFF
		glass.resonance = 0.5
		AudioServer.add_bus_effect(outside, glass)
	var wind := _bus(WIND_BUS, OUTSIDE_BUS)
	if AudioServer.get_bus_effect_count(wind) == 0:
		var dull := AudioEffectLowPassFilter.new()
		dull.cutoff_hz = LULL_CUTOFF
		dull.resonance = 0.5
		AudioServer.add_bus_effect(wind, dull)
	var room := _bus(ROOM_BUS, BUS)
	if AudioServer.get_bus_effect_count(room) == 0:
		# A small room of concrete, glass and oak: short, a little bright, the dry sound kept whole.
		var reverb := AudioEffectReverb.new()
		reverb.room_size = 0.28
		reverb.damping = 0.55
		reverb.spread = 0.7
		reverb.hipass = 0.2
		reverb.predelay_msec = 14.0
		reverb.dry = 1.0
		reverb.wet = 0.16
		AudioServer.add_bus_effect(room, reverb)

static func _bus(bus_name: String, send: String) -> int:
	var index := AudioServer.get_bus_index(bus_name)
	if index < 0:
		AudioServer.add_bus()
		index = AudioServer.bus_count - 1
		AudioServer.set_bus_name(index, bus_name)
	AudioServer.set_bus_send(index, send)
	return index

## The "?" sheet's volumes: the master's (everything: voices, screens, the world) and the ambience's.
static func apply_volumes() -> void:
	AudioServer.set_bus_volume_db(0, linear_to_db(maxf(Settings.master_volume(), 0.0001)))
	AudioServer.set_bus_mute(0, Settings.master_volume() <= 0.0)
	var index := AudioServer.get_bus_index(BUS)
	if index >= 0:
		AudioServer.set_bus_volume_db(index, linear_to_db(maxf(Settings.ambience_volume(), 0.0001)))
		AudioServer.set_bus_mute(index, Settings.ambience_volume() <= 0.0)

# ---- sounds ----------------------------------------------------------------------------------------------------------

## A sound's stream, or null if it hasn't been fetched (imported or not: a fetched file plays before Godot imports it).
static func stream(key: String) -> AudioStream:
	var sound: Dictionary = SOUNDS.get(key, {})
	if sound.has("file"):
		return stream_file(str(sound["file"]))
	if sound.has("cuts") and not (sound["cuts"] as Array).is_empty():
		return stream_file(str(sound["cuts"][0][0]))
	return null

## A recording by its file name in FOLDER (cached), or null if it isn't there.
static func stream_file(file: String) -> AudioStream:
	if _streams.has(file):
		return _streams[file]
	var result: AudioStream = null
	var path := FOLDER + file
	if ResourceLoader.exists(path):
		result = load(path) as AudioStream
	elif FileAccess.file_exists(path):
		result = AudioStreamOggVorbis.load_from_file(ProjectSettings.globalize_path(path))
	if result is AudioStreamOggVorbis:
		(result as AudioStreamOggVorbis).loop = false
	_streams[file] = result
	return result

## The gain (dB) that plays `key` at its `level` (or `lufs_override`, a cut's own loudness).
static func gain_db(key: String, lufs_override := INF) -> float:
	var sound: Dictionary = SOUNDS.get(key, {})
	var measured: float = lufs_override if lufs_override != INF else float(sound.get("lufs", -23.0))
	return float(sound.get("level", -40.0)) - measured

## Two players taking turns round one recording, each from a random place in it, crossfading (equal power) as one nears
## its end, so a bed never loops audibly and never clicks. `level` (linear, 0..1) is eased toward `target`.
class Loop:
	extends RefCounted
	var key := ""
	var players: Array = []
	var current := 0
	var length := 0.0
	var fade := 4.0
	var base_db := 0.0
	var level := 0.0
	var target := 0.0
	var ease_time := 1.5
	var crossing := -1.0
	var pitch := 1.0
	var silent := false
	var rng := RandomNumberGenerator.new()

	func _init(sound_key: String, a: Node, b: Node, sound: AudioStream, gain: float, seed_value: int) -> void:
		key = sound_key
		players = [a, b]
		base_db = gain
		rng.seed = seed_value
		for player: Node in players:
			player.set("stream", sound)
			player.set("volume_db", -80.0)
		length = sound.get_length() if sound else 0.0
		fade = clampf(length * 0.08, 1.0, 5.0)

	func playing() -> bool:
		return players[0].playing or players[1].playing

	func _start(index: int) -> void:
		var player: Node = players[index]
		player.set("pitch_scale", pitch)
		player.call("play", rng.randf_range(0.0, maxf(length - fade * 2.5, 0.0)))

	func update(delta: float) -> void:
		if length <= 0.0:
			return
		level = move_toward(level, target, delta / ease_time)
		if level <= 0.0005:
			if playing():
				for player: Node in players:
					player.call("stop")
			crossing = -1.0
			return
		if silent:
			return
		if not players[current].playing:
			_start(current)
			crossing = -1.0
		var other := 1 - current
		var at: float = players[current].call("get_playback_position")
		if crossing < 0.0 and at > length - fade * 1.2:
			_start(other)
			crossing = 0.0
		var mine := 1.0
		var theirs := 0.0
		if crossing >= 0.0:
			crossing += delta / fade
			mine = cos(minf(crossing, 1.0) * PI * 0.5)
			theirs = sin(minf(crossing, 1.0) * PI * 0.5)
			if crossing >= 1.0:
				players[current].call("stop")
				current = other
				crossing = -1.0
				mine = 1.0
				theirs = 0.0
		players[current].set("volume_db", base_db + linear_to_db(maxf(level * mine, 0.00001)))
		players[other].set("volume_db", base_db + linear_to_db(maxf(level * theirs, 0.00001)))

## A bed (heard everywhere, by weight) on `bus`.
func _bed(key: String, bus: String) -> Loop:
	var a := AudioStreamPlayer.new()
	var b := AudioStreamPlayer.new()
	for player in [a, b]:
		player.name = "%s%d" % [key.to_pascal_case(), get_child_count()]
		player.bus = bus
		add_child(player)
	var sound := stream(key)
	if sound == null:
		missing.append(key)
	var loop := Loop.new(key, a, b, sound, gain_db(key), rng.randi())
	loop.silent = not audible
	loops[key] = loop
	return loop

## An emitter (a looping positional sound) at `at`, heard to `reach` metres.
func _emitter(key: String, label: String, at: Vector3, reach: float, room := false) -> Loop:
	var sound := stream(key)
	if sound == null and not missing.has(key):
		missing.append(key)
	var holder := Node3D.new()
	holder.name = label
	holder.position = at
	add_child(holder)
	var pair: Array[AudioStreamPlayer3D] = []
	for k in 2:
		var player := AudioStreamPlayer3D.new()
		player.name = "Voice%d" % k
		player.bus = ROOM_BUS if room else OUTSIDE_BUS
		player.unit_size = float(SOUNDS.get(key, {}).get("unit", 3.0))
		player.max_distance = reach
		player.attenuation_model = AudioStreamPlayer3D.ATTENUATION_INVERSE_DISTANCE
		# Further off, duller (the air takes the highs first).
		player.attenuation_filter_cutoff_hz = 5000.0
		player.attenuation_filter_db = -14.0
		player.doppler_tracking = AudioStreamPlayer3D.DOPPLER_TRACKING_DISABLED
		# Never louder than at its unit distance, however near you stand (Godot caps the gain and the distance together).
		player.max_db = minf(gain_db(key), 0.0)
		# A source in a room takes the room's bus from its area (its reverb); outside ones never look.
		player.area_mask = ROOM_LAYER if room else 0
		holder.add_child(player)
		pair.append(player)
	var loop := Loop.new(key, pair[0], pair[1], sound, gain_db(key), rng.randi())
	loop.silent = not audible
	loop.set_meta("reach", reach)
	loop.set_meta("at", at)
	loops[label] = loop
	if not spots.has(key):
		spots[key] = []
	spots[key].append(at)
	return loop

# ---- where things are ------------------------------------------------------------------------------------------------

## Whether (x, z) is land: an island's hump (its crest over the sea, the ellipse it rises in) or the fjord's cliff.
static func is_land(x: float, z: float) -> bool:
	if x < Layout.CLIFF_FOOT + 1.5:
		return true
	for island: Dictionary in Layout.ISLANDS:
		for hump: Array in island["humps"]:
			if float(hump[4]) < 0.3:
				continue
			var turn := deg_to_rad(Layout.ICE + (float(hump[5]) if hump.size() > 5 else 0.0))
			var along := Vector2(sin(turn), -cos(turn))
			var offset := Vector2(x - float(hump[0]), z - float(hump[1]))
			var u := offset.dot(along) / float(hump[2])
			var v := offset.dot(Vector2(-along.y, along.x)) / float(hump[3])
			if u * u + v * v < 0.85:
				return true
	return false

func _map_land() -> void:
	var area := Rect2(-140.0, -110.0, 260.0, 220.0)
	for i in int(area.size.x / LAND_CELL):
		for j in int(area.size.y / LAND_CELL):
			var x := area.position.x + (i + 0.5) * LAND_CELL
			var z := area.position.y + (j + 0.5) * LAND_CELL
			if is_land(x, z):
				_land[Vector2i(floori(x / LAND_CELL), floori(z / LAND_CELL))] = true

func land_at(x: float, z: float) -> bool:
	return _land.has(Vector2i(floori(x / LAND_CELL), floori(z / LAND_CELL)))

## How open the water round `p` is: the share of points on rings 12, 30 and 60 m out that are sea (0 in the wood's heart
## or under the cliff, about 0.6 on a jetty, near 1 out on the water).
func openness(p: Vector3) -> float:
	var water := 0.0
	var total := 0.0
	for radius in [12.0, 30.0, 60.0]:
		for k in 12:
			var angle := TAU * k / 12.0
			var weight := 1.0 / sqrt(radius)
			total += weight
			if not land_at(p.x + cos(angle) * radius, p.z + sin(angle) * radius):
				water += weight
	return water / total

func _map_trees() -> void:
	var flora := world.get_node_or_null("Environment/Flora") if world else null
	if flora == null or not flora.has_meta("instances"):
		return
	var flora_script: GDScript = load("res://scripts/nordic/flora.gd")
	var placed: Dictionary = flora.get_meta("instances")
	for variant: String in placed:
		if not flora_script.TREES.has(variant):
			continue
		var floats: PackedFloat32Array = placed[variant]
		for start in range(0, floats.size(), flora_script.INSTANCE_FLOATS):
			var cell := Vector2i(floori(floats[start + 3] / TREE_CELL), floori(floats[start + 11] / TREE_CELL))
			_trees[cell] = int(_trees.get(cell, 0)) + 1

## How deep in the pines `p` is: trees within about 25 m, 0 on open rock to 1 in a stand.
func woodedness(p: Vector3) -> float:
	var centre := Vector2i(floori(p.x / TREE_CELL), floori(p.z / TREE_CELL))
	var count := 0.0
	for i in range(-3, 4):
		for j in range(-3, 4):
			var cell := centre + Vector2i(i, j)
			if not _trees.has(cell):
				continue
			var middle := Vector2((cell.x + 0.5) * TREE_CELL, (cell.y + 0.5) * TREE_CELL)
			var d := middle.distance_to(Vector2(p.x, p.z))
			count += float(_trees[cell]) * clampf(1.0 - (d - 10.0) / 20.0, 0.0, 1.0)
	return clampf(count / 60.0, 0.0, 1.0)

## The rooms: each pavilion room's box is its reflection probe's (interior_kit.gd reflections(), metadata `room`), so
## every furnished room is covered and nothing else; an Area3D on it sends what sounds in it to the room's reverb.
func _rooms() -> void:
	var buildings := world.get_node_or_null("Environment/Buildings") if world else null
	if buildings == null:
		return
	for probe: ReflectionProbe in buildings.find_children("*", "ReflectionProbe", true, false):
		if not probe.has_meta("room"):
			continue
		var area := Area3D.new()
		area.name = "Room%d" % rooms.size()
		area.collision_layer = ROOM_LAYER
		area.collision_mask = 0
		area.monitoring = false
		area.monitorable = true
		area.audio_bus_override = true
		area.audio_bus_name = ROOM_BUS
		var shape := CollisionShape3D.new()
		var box := BoxShape3D.new()
		box.size = probe.size
		shape.shape = box
		area.add_child(shape)
		add_child(area)
		area.global_transform = probe.global_transform
		rooms.append({"box": AABB(-probe.size * 0.5, probe.size), "frame": probe.global_transform, "area": area})

## Whether `p` is inside one of the rooms.
func in_room(p: Vector3) -> bool:
	for room: Dictionary in rooms:
		var local: Vector3 = (room["frame"] as Transform3D).affine_inverse() * p
		if (room["box"] as AABB).grow(-0.05).has_point(local):
			return true
	return false

func _beds() -> void:
	_bed("sea", OUTSIDE_BUS)
	_bed("pines", WIND_BUS)
	_bed("breeze", WIND_BUS)
	# The rain outside goes through the glass with everything else outside; the rain on the glass is the room's own,
	# close and unfiltered.
	_bed("rain_light", OUTSIDE_BUS)
	_bed("rain_heavy", OUTSIDE_BUS)
	_bed("rain_glass", BUS)
	_bed("rain_glass_heavy", BUS)

func _emitters() -> void:
	_emitter("falls", "Falls", FALLS_AT, 260.0)
	# Water lapping at the piles, where the boardwalks run over the sea, at least 16 m apart.
	var placed: Array[Vector3] = []
	for route: String in Layout.BOARDWALKS:
		var points: Array = Layout.BOARDWALKS[route]
		for k in points.size() - 1:
			var a: Vector3 = points[k]
			var b: Vector3 = points[k + 1]
			var steps := int(a.distance_to(b) / 3.0)
			for s in steps + 1:
				var p := a.lerp(b, float(s) / maxf(steps, 1))
				if land_at(p.x, p.z) or is_land(p.x, p.z):
					continue
				var far := true
				for q in placed:
					if q.distance_to(p) < 16.0:
						far = false
				if far:
					placed.append(Vector3(p.x, 0.2, p.z))
	for k in placed.size():
		_emitter("lapping", "Lapping%d" % k, placed[k], 24.0)
	# At the jetty's piles and the boat's hull (grant architecture: only while they are there; update() checks).
	var jetty := Transform3D(Layout.facing_basis(Layout.JETTY["facing"]), Layout.JETTY["at"])
	_emitter("lapping", "LappingJetty", jetty * Vector3(0.0, -1.4, -6.0), 24.0).set_meta("grant", "Jetty")
	# The swell on the skerries' rocks that face it: the shore of each outer islet toward the open sea.
	var surf := 0
	for island: Dictionary in Layout.ISLANDS:
		if not island["id"] in ["readonly", "draft", "far_east", "far_northeast", "southeast", "post", "south", "north"]:
			continue
		var hump: Array = island["humps"][0]
		var centre := Vector2(float(hump[0]), float(hump[1]))
		var toward := Wind.SWELL_FROM.normalized()
		var p := centre
		for step in 40:
			if not is_land(p.x, p.y):
				break
			p += toward * 1.0
		_emitter("surf", "Surf%d" % surf, Vector3(p.x, 0.4, p.y), 90.0)
		surf += 1
	# Water dripping off the roofs' edges in and after rain: two players moved to the drips nearest you (_drips()).
	for k in 2:
		_emitter("drips", "Drip%d" % k, Vector3(0.0, -1000.0, 0.0), DRIP_REACH)
	# Each fire (scripts/nordic/interiors: the lodge's hearth, the home wing's linear fire, the council hall's hearth), in its room.
	var buildings := world.get_node_or_null("Environment/Buildings") if world else null
	if buildings:
		for fire: Node3D in buildings.find_children("FireLight", "OmniLight3D", true, false):
			# The home wing's is a gas fire: its flame is a soft, steady roar of its own, not a crackle of logs.
			var gas := fire.get_parent().name == "HomeWing"
			var key := "gas_fire" if gas else "fire"
			var label := "%s%d" % ["GasFire" if gas else "Fire", (spots.get(key, []) as Array).size()]
			_emitter(key, label, fire.global_position + Vector3(0, -0.2, 0.3), 10.0 if gas else 12.0, true)

# ---- running ---------------------------------------------------------------------------------------------------------

func _process(delta: float) -> void:
	clock += delta
	var heard := ear(self)
	if heard != Vector3.INF:
		listener = heard
	inside = in_room(listener)
	indoors = move_toward(indoors, 1.0 if inside else 0.0, delta / DOOR_TIME)
	_glass()
	_since_zones += delta
	if _since_zones > 0.25:
		_since_zones = 0.0
		_zones()
	var gust := Wind.gust_now(Vector2(listener.x, listener.z))
	_wind(gust)
	for key: String in loops:
		var loop: Loop = loops[key]
		loop.update(delta)
	_one_shots(delta)

## Where the world is heard from: the viewport's current audio listener (a tool's, tools/film_view.gd), else its
## camera (the player's); Vector3.INF if neither. The gulls and the sea's life take it as where you are too.
static func ear(node: Node) -> Vector3:
	if not node.is_inside_tree():
		return Vector3.INF
	var viewport := node.get_viewport()
	var listener_node := viewport.get_audio_listener_3d()
	if listener_node:
		return listener_node.global_position
	var camera := viewport.get_camera_3d()
	return camera.global_position if camera else Vector3.INF

## The outside through the glass while you are in a room.
func _glass() -> void:
	var index := AudioServer.get_bus_index(OUTSIDE_BUS)
	if index < 0:
		return
	AudioServer.set_bus_volume_db(index, GLASS_CUT_DB * indoors)
	var glass := AudioServer.get_bus_effect(index, 0) as AudioEffectLowPassFilter
	if glass:
		glass.cutoff_hz = exp(lerpf(log(OPEN_CUTOFF), log(GLASS_CUTOFF), indoors))

## The wind's beds brighten in a gust and dull in a lull, as the trees are seen to bend.
func _wind(gust: float) -> void:
	var index := AudioServer.get_bus_index(WIND_BUS)
	if index < 0:
		return
	var filter := AudioServer.get_bus_effect(index, 0) as AudioEffectLowPassFilter
	if filter:
		filter.cutoff_hz = exp(lerpf(log(LULL_CUTOFF), log(GUST_CUTOFF), minf(gust, 1.0)))
	var swell := lerpf(0.45, 1.0, gust)
	if loops.has("pines"):
		loops["pines"].target = sqrt(weights.get("pines", 0.0)) * swell
	if loops.has("breeze"):
		loops["breeze"].target = sqrt(weights.get("breeze", 0.0)) * swell

## The beds' and emitters' weights from where the listener is and the light.
func _zones() -> void:
	var name_now = world.get("light") if world else null
	light = name_now if name_now is String and LIGHT_MIX.has(name_now) else "overcast"
	var mix: Dictionary = LIGHT_MIX[light]
	var open := openness(listener)
	var wood := woodedness(listener)
	weights = {
		"sea": clampf((open - 0.15) / 0.6, 0.0, 1.0) * float(mix["sea"]),
		"pines": wood * float(mix["pines"]),
		"breeze": clampf(1.0 - wood * 1.5, 0.0, 1.0) * float(mix["breeze"]),
		"open": open,
		"wood": wood,
	}
	# A weight is a share of the place; heard as a gain, its square root (a half-open shore is 3 dB under open water,
	# not 6).
	if loops.has("sea"):
		loops["sea"].target = sqrt(weights["sea"])
	_rain_beds()
	_drips()
	var grants := world.get_node_or_null("Environment/Grants") if world else null
	# Each kind of emitter in reach (and there: the jetty's only with the jetty), its nearest NEAREST[kind] only.
	var near := {}
	for label: String in loops:
		var loop: Loop = loops[label]
		if not loop.has_meta("reach"):
			continue
		loop.target = 0.0
		var distance := listener.distance_to(loop.get_meta("at"))
		if distance > float(loop.get_meta("reach")) + 4.0:
			continue
		if loop.has_meta("grant"):
			var piece := grants.get_node_or_null(str(loop.get_meta("grant"))) as Node3D if grants else null
			if piece == null or not piece.is_visible_in_tree():
				continue
		if not near.has(loop.key):
			near[loop.key] = []
		near[loop.key].append([distance, loop])
	for kind: String in near:
		var found: Array = near[kind]
		found.sort_custom(func(a: Array, b: Array) -> bool: return a[0] < b[0])
		for k in mini(found.size(), int(NEAREST.get(kind, 4))):
			(found[k][1] as Loop).target = 1.0 if kind != "drips" else sqrt(weights.get("drips", 0.0))

## What the weather makes heard (scripts/nordic/weather.gd): outside a drizzle's patter fading as heavy rain takes over;
## inside a room the rain on its glass, a light patter and then heavy rain (the outside's own rain comes through the
## glass, lower and duller, with the rest of the outside); the drips off the roofs while it rains and as they drain.
func _rain_beds() -> void:
	var weather := Weather.active
	var rain: float = weather.rain if weather != null else 0.0
	var wet: float = weather.wet if weather != null else 0.0
	var light_rain := smoothstep(0.0, 0.3, rain) * (1.0 - 0.6 * smoothstep(0.45, 1.0, rain))
	var heavy_rain := smoothstep(0.3, 1.0, rain)
	weights["rain"] = rain
	weights["rain_light"] = light_rain
	weights["rain_heavy"] = heavy_rain
	weights["drips"] = clampf(maxf(rain, wet * 0.55), 0.0, 1.0)
	var room := indoors
	if loops.has("rain_light"):
		loops["rain_light"].target = sqrt(light_rain)
	if loops.has("rain_heavy"):
		loops["rain_heavy"].target = sqrt(heavy_rain)
	if loops.has("rain_glass"):
		loops["rain_glass"].target = sqrt(light_rain) * room
	if loops.has("rain_glass_heavy"):
		loops["rain_glass_heavy"].target = sqrt(heavy_rain) * room

## The two drip players at the drips nearest you (scripts/nordic/rain.gd found them along the roofs' edges).
func _drips() -> void:
	var rain_node = world.get("rain") if world else null
	var points: Array = rain_node.drips if rain_node != null and weights.get("drips", 0.0) > 0.01 else []
	var nearest: Array = []
	for point: Vector4 in points:
		var at := Vector3(point.x, point.y, point.z)
		var distance := at.distance_to(listener)
		if distance < DRIP_REACH:
			nearest.append([distance, at])
	nearest.sort_custom(func(a: Array, b: Array) -> bool: return a[0] < b[0])
	for k in 2:
		var loop: Loop = loops.get("Drip%d" % k)
		if loop == null:
			continue
		# Halfway down the fall, where the drop is heard striking below rather than leaving the edge.
		var at: Vector3 = nearest[k][1] - Vector3(0.0, 1.5, 0.0) if k < nearest.size() else Vector3(0.0, -1000.0, 0.0)
		loop.set_meta("at", at)
		(loop.players[0] as Node3D).get_parent().position = at

# ---- one-shots -------------------------------------------------------------------------------------------------------

func _one_shots(_delta: float) -> void:
	var mix: Dictionary = LIGHT_MIX[light]
	for kind: String in next_shot:
		if clock < float(next_shot[kind]):
			continue
		var per_minute: float = mix.get(kind, 1.0) if kind != "creak" else 6.0
		# The birds keep quiet in the rain.
		if kind == "gull" or kind == "wader":
			per_minute *= 1.0 - 0.85 * float(weights.get("rain", 0.0))
		next_shot[kind] = clock + (60.0 / per_minute) * rng.randf_range(0.4, 1.6) if per_minute > 0.0 else clock + 30.0
		if per_minute <= 0.0:
			continue
		_voice = kind
		var at := _where(kind)
		if at != Vector3.INF:
			play_shot(_voice, at)

## Where a call comes from: a gull from a gull in the air near you (else somewhere over the water), the waders on a shore
## out from you, the raven along the cliff top; the timber at the jetty while it and the boat are there and the boat is
## riding the swell hard enough to work the lines. Vector3.INF: not now.
func _where(kind: String) -> Vector3:
	match kind:
		"gull":
			var birds := get_parent().get_node_or_null("Birds") if get_parent() else null
			if birds and birds.has_method("calling"):
				# A herring gull's call, or a common gull's from a common gull.
				var bird: Dictionary = birds.calling(listener)
				if not bird.is_empty():
					_voice = str(bird["voice"])
					return bird["at"]
			return _over_water(15.0, 55.0, 12.0)
		"wader":
			return _over_water(25.0, 70.0, 0.6)
		"raven":
			if listener.x > -20.0:
				return Vector3.INF
			return Vector3(CLIFF_TOP.x + rng.randf_range(-6.0, 4.0), CLIFF_TOP.y + rng.randf_range(-4.0, 8.0),
				clampf(listener.z + rng.randf_range(-40.0, 40.0), -60.0, 40.0))
		"creak":
			var grants := world.get_node_or_null("Environment/Grants") if world else null
			var boat := grants.get_node_or_null("Boat") as Node3D if grants else null
			if boat == null or not boat.is_visible_in_tree() or listener.distance_to(boat.global_position) > 30.0:
				return Vector3.INF
			# The lines take up when the swell lifts the boat fast.
			var p := Vector2(boat.global_position.x, boat.global_position.z)
			var lift := absf(Wind.swell(p, Wind.time + 0.2) - Wind.swell(p, Wind.time))
			if lift < 0.03 and Wind.gust_now(p) < 0.6:
				return Vector3.INF
			return boat.global_position + Vector3(rng.randf_range(-2.0, 2.0), 0.6, rng.randf_range(-1.0, 1.0))
	return Vector3.INF

## A point `low` to `high` metres from the listener over open water, `height` up (Vector3.INF if none found).
func _over_water(low: float, high: float, height: float) -> Vector3:
	for attempt in 8:
		var angle := rng.randf() * TAU
		var d := rng.randf_range(low, high)
		var p := listener + Vector3(cos(angle) * d, 0.0, sin(angle) * d)
		if not land_at(p.x, p.z):
			return Vector3(p.x, height + rng.randf_range(0.0, 6.0), p.z)
	return Vector3.INF

## Plays one call of `kind` (a cut from its recordings, chosen at random) at `at`.
func play_shot(kind: String, at: Vector3) -> AudioStreamPlayer3D:
	var cuts: Array = SOUNDS.get(kind, {}).get("cuts", [])
	if cuts.is_empty():
		return null
	# A cut: [file, start s, length s, its loudness].
	var cut: Array = cuts[rng.randi() % cuts.size()]
	var sound := stream_file(str(cut[0]))
	if sound == null:
		return null
	var player: AudioStreamPlayer3D = null
	for candidate in shots:
		if not candidate.playing:
			player = candidate
			break
	if player == null:
		return null
	player.stream = sound
	# Never nearer than its unit distance, so never louder than its level, however close a bird calls.
	var unit := float(SOUNDS[kind].get("unit", 10.0))
	if at.distance_to(listener) < unit:
		at = listener + (at - listener).normalized() * unit if at != listener else listener + Vector3(0.0, unit, 0.0)
	player.global_position = at
	player.unit_size = float(SOUNDS[kind].get("unit", 10.0))
	player.max_distance = float(SOUNDS[kind].get("reach", 120.0))
	player.pitch_scale = rng.randf_range(0.94, 1.06)
	# A very short, quiet cut measures low (the loudness gate barely opens), so its gain is capped: a faint call stays
	# faint rather than being lifted into a loud peak.
	player.volume_db = minf(gain_db(kind, float(cut[3])), MAX_SHOT_GAIN) + rng.randf_range(-3.0, 1.0)
	if not audible:
		return player
	player.play(float(cut[1]))
	player.set_meta("until", clock + float(cut[2]) / player.pitch_scale)
	_stop_later(player, float(cut[2]) / player.pitch_scale)
	return player

func _stop_later(player: AudioStreamPlayer3D, seconds: float) -> void:
	var tween := create_tween()
	tween.tween_interval(maxf(seconds - 0.15, 0.0))
	tween.tween_property(player, "volume_db", player.volume_db - 30.0, 0.15)
	tween.tween_callback(player.stop)

## What plays now, for tests and the level tool: {key: level} of the beds and emitters that are sounding.
func sounding() -> Dictionary:
	var result := {}
	for key: String in loops:
		var loop: Loop = loops[key]
		if loop.level > 0.001:
			result[key] = loop.level
	return result
