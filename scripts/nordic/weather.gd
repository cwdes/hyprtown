extends Node
## Runtime: the Nordic world's weather (docs/research/case_studies_life.md actions 6 and 7; DECISIONS 122). One small
## state that blends over 30 to 120 s between four stages, clear (the light as tuned), drizzle, rain and clearing, laid
## over whichever light is chosen (overcast or dusk) rather than being a third light:
##   rain   how hard it rains now (0 .. 1): the rain near the camera (scripts/nordic/rain.gd), the rings on the water
##          and in the pools, the drops arriving on the glass, the rain's sound (scripts/nordic/ambience.gd)
##   cloud  the gloom: a darker, flatter sky, a lower exposure, thicker air and mist, less daylight in the rooms
##          (scripts/nordic/light.gd apply_weather(), the sky's shader), ahead of the rain and lifting after it
##   storm  stronger gusts with shorter lulls (scripts/nordic/wind.gd, nordic_wind.gdshaderinc), and so louder wind
##   wet    what the rain adds to the light's own wetness: it rises over a minute or two of rain and dries over several
##          minutes after it stops (Lagarde: minutes to wet, longer to dry), so the decks shine and the pools stand on
##          after a shower has passed
## The shaders read all four from one global (`nordic_weather`, shaders/nordic_weather.gdshaderinc), set only when it
## changes; in calm weather nothing here does any work after the first frame.
##
## How it is chosen (the "?" sheet's Weather, saved): Calm (always clear), Changing (a slow cycle: clear for 7 to 15
## minutes, then a drizzle, often rain, then clearing) or Rain (it rains). The game opens in the saved choice, by
## default Changing (DEFAULT_MODE). Tools and tests open in Calm unless asked: `--weather=calm|changing|rain` picks a
## mode, `--weather=clear|drizzle|rain|clearing` (or AGORA_WEATHER) a stage held at once with the wetness it would have
## reached, so a still, a bench or a clip sees the same weather each time; `--weather-from=STAGE` starts a clip there and
## blends into the asked stage, and `--weather-blend=SECONDS` shortens the blends (for a clip of a change).
##
## Nature only: the weather stands for nothing the runtime does and reads no record.
##   environment.add_child(Weather.new()); weather.setup(world)   # scripts/world.gd
const NordicLight = preload("res://scripts/nordic/light.gd")
const Wind = preload("res://scripts/nordic/wind.gd")
const Settings = preload("res://scripts/ui/settings.gd")

const MODES := ["calm", "changing", "rain"]
## What the user sees each mode called, in the "?" sheet, in this order.
const MODE_NAMES := {"calm": "Calm", "changing": "Changing", "rain": "Rain"}
## The game's weather until the user chooses (DECISIONS 122): the world is the owner's home screen, and the same place
## in rain and in clear air is two places (Valheim, Juvet's "the view changes with the weather").
const DEFAULT_MODE := "changing"
## The stages, and what each holds.
const STAGES := {
	"clear": {"rain": 0.0, "cloud": 0.0, "storm": 0.0},
	"drizzle": {"rain": 0.3, "cloud": 0.6, "storm": 0.2},
	"rain": {"rain": 1.0, "cloud": 1.0, "storm": 0.7},
	"clearing": {"rain": 0.0, "cloud": 0.35, "storm": 0.25},
}
## How long the blend into each stage takes (s): the cloud gathers slowly, the rain comes on faster, the sky lifts
## slowly after.
const BLEND := {"clear": 120.0, "drizzle": 90.0, "rain": 45.0, "clearing": 70.0}
## How long each stage holds while the weather is Changing (s, least and most, after its blend), and what may follow.
const HOLD := {"clear": [420.0, 900.0], "drizzle": [100.0, 240.0], "rain": [150.0, 360.0], "clearing": [120.0, 260.0]}
const NEXT := {"clear": ["drizzle"], "drizzle": ["rain", "rain", "clearing"], "rain": ["clearing"], "clearing": ["clear"]}
## The wetness: toward its target (the rain, a drizzle soaking nearly as far over time) with this time constant at full
## rain (s; slower in a drizzle), and drying with DRY_TIME once the rain is less.
const WET_TIME := 70.0
const DRY_TIME := 420.0
## How far a drizzle (and each share of rain) soaks the world, given time.
const SOAK := 2.2
## The global's smallest change worth setting, and the light layer's (it touches materials and lights).
const PUBLISH_STEP := 0.0005
const LAYER_STEP := 0.004

## The weather now: rain, cloud, storm (blended between stages) and wet (lagging the rain).
var rain := 0.0
var cloud := 0.0
var storm := 0.0
var wet := 0.0
## The mode, and the stage it is in or heading for.
var mode := "calm"
var stage := "clear"
## The blend under way: from these values toward the stage's over `blend_time` seconds.
var _from := {"rain": 0.0, "cloud": 0.0, "storm": 0.0}
var _blend := 1.0
var blend_time := 60.0
## How long the stage holds after its blend (Changing), and the clock.
var _hold := 0.0
var clock := 0.0
## A shorter blend for clips (--weather-blend), 0 for the stage's own.
var blend_override := 0.0
var world: Node
var rng := RandomNumberGenerator.new()
var _published := Vector4(-1, -1, -1, -1)
var _layered := Vector2.ZERO
var _layer_cache := {}
var _light := ""
var _written_begin := -1.0

## The world's weather while it runs (the rain, the ambience and the smoke ask it).
static var active: Node

func _init() -> void:
	name = "Weather"
	# Before the rooms' exposure zone (scripts/nordic/interiors/exposure_zone.gd), which takes the exposure this sets as
	# its base in the same frame.
	process_priority = -10

func _exit_tree() -> void:
	if active == self:
		active = null
		Wind.storm = 0.0
		RenderingServer.global_shader_parameter_set("nordic_weather", Vector4.ZERO)

## Binds to the world and takes its weather: a tool's or test's `--weather`, else AGORA_WEATHER, else the saved choice
## in the game itself, else Calm.
func setup(owner_world: Node) -> void:
	world = owner_world
	active = self
	rng.seed = int(Time.get_unix_time_from_system()) if _is_game() else 120
	var options: Dictionary = world.call("launch_options") if world.has_method("launch_options") else {}
	blend_override = float(options.get("weather-blend", 0.0))
	var asked := str(options.get("weather", OS.get_environment("AGORA_WEATHER")))
	if asked == "":
		asked = (Settings.weather() if Settings.weather() != "" else DEFAULT_MODE) if _is_game() else "calm"
	# A stage (a tool's or test's) is held; "rain" is both, and only the game takes it as the mode.
	if STAGES.has(asked) and not (asked == "rain" and _is_game()):
		hold_stage(asked)
		# A clip of a change: from this stage (held, soaked as it would be) into the asked one, over its blend.
		var from := str(options.get("weather-from", ""))
		if STAGES.has(from):
			hold_stage(from)
			_go(asked, false)
	else:
		set_mode(asked if MODES.has(asked) else "calm", true)
	_apply()

## Whether this is the game (its world the running scene), not a tool or a test that loaded it.
func _is_game() -> bool:
	return world != null and world.is_inside_tree() and world.get_tree().current_scene == world

## The mode (the "?" sheet's Weather): Calm heads for clear, Rain for rain, Changing starts its cycle where the weather
## is. `at_once` jumps there (opening the world), else it blends.
func set_mode(choice: String, at_once := false) -> void:
	mode = choice if MODES.has(choice) else "calm"
	match mode:
		"calm":
			_go("clear", at_once)
		"rain":
			_go("rain", at_once)
		"changing":
			if at_once:
				# Somewhere in the cycle, most often clear, so opening the world is not always the same sky.
				var roll := rng.randf()
				_go("clear" if roll < 0.6 else ("drizzle" if roll < 0.75 else ("rain" if roll < 0.9 else "clearing")), true)
				_hold = rng.randf_range(0.2, 1.0) * float(HOLD[stage][1])
			elif stage == "clear":
				_hold = rng.randf_range(HOLD["clear"][0], HOLD["clear"][1]) * 0.25
	if at_once:
		wet = soaked(stage)

## Holds `name` (a stage) at once, soaked as it would be, with no cycle: for stills, benches and tests.
func hold_stage(name: String) -> void:
	mode = "hold"
	_go(name, true)
	wet = soaked(name)
	_apply()

## The wetness a stage reaches if it lasts (a clearing sky after rain is still wet).
static func soaked(name: String) -> float:
	match name:
		"rain":
			return 1.0
		"drizzle":
			return clampf(float(STAGES["drizzle"]["rain"]) * SOAK, 0.0, 1.0)
		"clearing":
			return 0.55
	return 0.0

func _go(name: String, at_once: bool) -> void:
	stage = name
	_from = {"rain": rain, "cloud": cloud, "storm": storm}
	blend_time = blend_override if blend_override > 0.0 else float(BLEND[name])
	_blend = 1.0 if at_once else 0.0
	_hold = rng.randf_range(HOLD[name][0], HOLD[name][1])
	if at_once:
		var to: Dictionary = STAGES[name]
		rain = to["rain"]
		cloud = to["cloud"]
		storm = to["storm"]

func _process(delta: float) -> void:
	step(delta)

## Moves the weather on by `seconds` (the clock of a test or a clip may call it).
func step(seconds: float) -> void:
	clock += seconds
	if _blend < 1.0:
		_blend = minf(_blend + seconds / maxf(blend_time, 0.01), 1.0)
		var to: Dictionary = STAGES[stage]
		var k := smoothstep(0.0, 1.0, _blend)
		rain = lerpf(_from["rain"], to["rain"], k)
		cloud = lerpf(_from["cloud"], to["cloud"], k)
		storm = lerpf(_from["storm"], to["storm"], k)
	elif mode == "changing":
		_hold -= seconds
		if _hold <= 0.0:
			var options: Array = NEXT[stage]
			_go(options[rng.randi() % options.size()], false)
	# The wetness lags: soaking toward the rain's target (faster the harder it rains), drying slowly after.
	var target := clampf(rain * SOAK, 0.0, 1.0)
	if target > wet:
		wet = minf(wet + (target - wet) * (1.0 - exp(-seconds * maxf(rain, 0.15) / WET_TIME)) * 1.0, target)
	else:
		wet = maxf(wet - (wet - target) * (1.0 - exp(-seconds / DRY_TIME)), target)
	_apply()

## Tells the shaders and the CPU's wind, and lays the light's layer, each only when it changed enough. In calm weather
## (all zero, and never anything else since the world opened) neither is touched again.
func _apply() -> void:
	var now := Vector4(rain, wet, cloud, storm)
	if (now - _published).length() > PUBLISH_STEP or (now == Vector4.ZERO and _published != Vector4.ZERO):
		_published = now
		RenderingServer.global_shader_parameter_set("nordic_weather", now)
		Wind.storm = storm
	var environment_node := world.get_node_or_null("Environment") if world else null
	if environment_node == null:
		return
	var light := str(world.get("light")) if world.get("light") != null else NordicLight.DEFAULT_LIGHT
	var layered := Vector2(cloud, rain)
	var atmosphere := environment_node.get_node_or_null("Atmosphere") as WorldEnvironment
	# A change of light (or the light set again) wrote the light's own values back: lay the weather over them again.
	var reset := layered != Vector2.ZERO and (light != _light or (atmosphere != null and atmosphere.environment != null \
		and not is_equal_approx(atmosphere.environment.fog_depth_begin, _written_begin)))
	if reset:
		_layer_cache.clear()
	if not (reset or (layered - _layered).length() > LAYER_STEP or (layered == Vector2.ZERO and _layered != Vector2.ZERO)):
		return
	_light = light
	_layered = layered
	NordicLight.apply_weather(environment_node, light, {"cloud": cloud, "rain": rain}, _layer_cache)
	if atmosphere != null and atmosphere.environment != null:
		_written_begin = atmosphere.environment.fog_depth_begin

## What the weather is now, for tests and tools.
func state() -> Dictionary:
	return {"mode": mode, "stage": stage, "rain": rain, "cloud": cloud, "storm": storm, "wet": wet}
