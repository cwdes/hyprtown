extends SceneTree
## The Nordic world's weather (docs/research/case_studies_life.md actions 6 and 7; DECISIONS 122):
##   - the state (scripts/nordic/weather.gd): tools and tests open in calm weather; a stage held for a still is there at
##     once, soaked as it would be; a change blends over its stage's time, the wetness lagging the rain (rising over a
##     minute or two of rain, still wet minutes after it stops, dry in the end); Changing cycles through every stage,
##     clear most of the time; the shaders' global and the CPU's wind follow it (stronger gusts in a storm);
##   - the light's layer (scripts/nordic/light.gd apply_weather()): in rain a darker sky (the Environment's background
##     energy), a lower exposure, nearer and thicker air, less sun, dimmer daylight in the rooms; back in calm weather,
##     the light's own values exactly; the sea's mirror of the sky as dark as the sky (NORDIC_GLOOM_SKY);
##   - the rain (scripts/nordic/rain.gd): emitting only while it rains or the roofs drain; the drips found along a
##     roof's edge and nowhere else (drip_points() on a made map);
##   - the sound (scripts/nordic/ambience.gd): the rain's beds by how hard it rains, the rain on the glass only inside,
##     the birds quieter; every new sound CC0 and in the manifest (nordic_life_test checks them all);
##   - the "?" sheet's Weather (Calm, Changing, Rain), saved;
##   - the smoke from the lodge's chimney in the rain's cloud, the Mailman's oilskin wet in it (its shader reads it).
## CPU/state checks only, offline: they say nothing about how it looks or sounds (tools/review_motion.sh --weather).
##   godot --headless --path . --script tests/nordic_weather_test.gd
const Wait = preload("res://tests/wait.gd")
const Weather = preload("res://scripts/nordic/weather.gd")
const Wind = preload("res://scripts/nordic/wind.gd")
const NordicLight = preload("res://scripts/nordic/light.gd")
const Rain = preload("res://scripts/nordic/rain.gd")
const RainMap = preload("res://scripts/nordic/rain_map.gd")
const Ambience = preload("res://scripts/nordic/ambience.gd")
const Settings = preload("res://scripts/ui/settings.gd")

var finished := false
var scene: Node3D

func _initialize() -> void:
	OS.set_environment("AGORA_PORT", "1")
	OS.set_environment("AGORA_WEATHER", "")
	run.call_deferred()
	watchdog.call_deferred()

func watchdog() -> void:
	await create_timer(120.0).timeout
	if not finished:
		push_error("Nordic weather test timed out.")
		quit(1)

func run() -> void:
	shaders()
	drips()
	assert(ResourceLoader.exists("res://scenes/nordic_environment.scn"), "Bake the Nordic world first: godot --headless --path . --script tools/bake_environment.gd")
	scene = load("res://scenes/nordic.tscn").instantiate()
	root.add_child(scene)
	await process_frame
	await physics_frame
	var weather: Node = scene.weather
	assert(weather != null and weather.get_parent().name == "Environment", "The world has its weather.")
	assert(weather.mode == "calm" and weather.rain == 0.0 and weather.wet == 0.0, "A test opens in calm weather: %s." % weather.state())
	assert(not scene.rain.particles.emitting, "No rain in calm weather.")
	var calm := light_now()
	state(weather)
	await layer(weather, calm)
	await sounds(weather)
	sheet(weather)
	await smoke(weather)
	scene.queue_free()
	await create_timer(0.3).timeout
	finished = true
	Wait.done(self, "PASS: the weather blends between clear, drizzle, rain and clearing over the light, the wetness lagging the rain; Changing cycles, clear most of the time; the light's layer darkens and thickens the air in rain and gives back the light exactly; the rain emits only while it rains or the roofs drain, the drips along roofs' edges; the rain's sound outside and on the glass inside, the birds quieter; the ? sheet's Weather; smoke in the rain's cloud")

## The shaders that answer the weather read its one global, and the sea's sky is as dark as the Environment makes the sky.
func shaders() -> void:
	var include := FileAccess.get_file_as_string("res://shaders/nordic_weather.gdshaderinc")
	assert(include.contains("const float NORDIC_GLOOM_SKY = %.2f;" % NordicLight.WEATHER["sky"]), "The sea's sky dims as the sky does.")
	assert(ProjectSettings.has_setting("shader_globals/nordic_weather"), "The global is declared.")
	for path in ["nordic_wet", "nordic_rock", "nordic_sea", "nordic_sky", "nordic_glass", "nordic_far", "nordic_cloth", "nordic_rain_drops"]:
		var text := FileAccess.get_file_as_string("res://shaders/%s.gdshader" % path)
		assert(text.contains("nordic_weather"), "%s answers the weather." % path)

## Drips only where a roof's edge stands over a lower floor (a made map: a 4 m roof over a 1 m deck).
func drips() -> void:
	var shelters := Image.create(100, 100, false, Image.FORMAT_RGBAH)
	var floors := Image.create(100, 100, false, Image.FORMAT_RGBAH)
	floors.fill(Color(0.01, 0, 0))
	shelters.fill(Color(0.01, 0, 0))
	for j in range(30, 70):
		for i in range(30, 70):
			shelters.set_pixel(i, j, Color(0.04, 0, 0))
			floors.set_pixel(i, j, Color(0.04, 0, 0))
	var found := Rain.drip_points(shelters, floors, Vector4(0.0, 0.0, 20.0, 20.0))
	assert(found.size() >= 20, "Drips all round the roof's edge: %d." % found.size())
	for point: Vector4 in found:
		var inside := point.x > 6.0 and point.x < 14.0 and point.z > 6.0 and point.z < 14.0
		var near_edge := absf(point.x - 6.0) < 0.6 or absf(point.x - 14.0) < 0.6 or absf(point.z - 6.0) < 0.6 or absf(point.z - 14.0) < 0.6
		assert(near_edge, "A drip at the edge, not under the roof or out in the open: %s." % point)
		assert(absf(point.y - 3.88) < 0.05 and absf(point.w - 1.0) < 0.05, "Hanging under the edge, falling to the deck: %s." % point)
		assert(not inside or near_edge)

## The state: a stage held at once; a blend over its time; the wetness lagging; the cycle.
func state(weather: Node) -> void:
	weather.hold_stage("rain")
	assert(weather.rain == 1.0 and weather.cloud == 1.0 and weather.wet == 1.0, "Rain held at once, soaked.")
	assert(Wind.storm > 0.5, "A storm's wind with it.")
	var p := Vector2(10.0, -20.0)
	var strongest := 0.0
	for k in 300:
		strongest = maxf(strongest, Wind.gust(p, k * 0.1))
	assert(strongest > 1.15, "Stronger gusts in a storm: %.2f." % strongest)
	var global = RenderingServer.global_shader_parameter_get("nordic_weather")
	if global != null:
		assert((global as Vector4).is_equal_approx(Vector4(1.0, 1.0, 1.0, weather.storm)), "The shaders read it: %s." % global)
	weather.hold_stage("clear")
	assert(weather.rain == 0.0 and weather.wet == 0.0 and Wind.storm == 0.0)
	# From clear to rain: the cloud gathers over the blend; the wetness follows the rain, slower.
	weather.blend_override = 0.0
	weather.set_mode("rain")
	weather.step(Weather.BLEND["rain"] * 0.5)
	assert(weather.rain > 0.2 and weather.rain < 0.8, "Half way into the rain: %.2f." % weather.rain)
	weather.step(Weather.BLEND["rain"] * 0.5 + 0.01)
	assert(is_equal_approx(weather.rain, 1.0) and is_equal_approx(weather.cloud, 1.0), "Raining after its blend.")
	assert(weather.wet > 0.1 and weather.wet < 0.9, "Wetting, not yet soaked: %.2f." % weather.wet)
	for k in 240:
		weather.step(1.0)
	assert(weather.wet > 0.95, "Soaked after a few minutes of rain: %.2f." % weather.wet)
	weather.set_mode("calm")
	for k in 180:
		weather.step(1.0)
	assert(weather.rain == 0.0 and weather.cloud == 0.0, "Clear again after the blend.")
	assert(weather.wet > 0.4, "Still wet minutes after the rain stopped: %.2f." % weather.wet)
	for k in 3600:
		weather.step(1.0)
	assert(weather.wet < 0.01, "Dry in the end: %.3f." % weather.wet)
	# Changing: every stage comes round, clear most of the time, raining some of it.
	weather.set_mode("changing")
	var seen := {}
	var raining := 0.0
	var clear := 0.0
	var total := 6.0 * 3600.0
	var t := 0.0
	while t < total:
		weather.step(2.0)
		t += 2.0
		seen[weather.stage] = true
		raining += 2.0 if weather.rain > 0.5 else 0.0
		clear += 2.0 if weather.cloud < 0.05 else 0.0
	assert(seen.size() == 4, "Every stage comes round: %s." % str(seen.keys()))
	assert(clear / total > 0.35 and raining / total > 0.05 and raining / total < 0.35,
		"Clear %.0f percent of the time, raining %.0f percent." % [clear / total * 100.0, raining / total * 100.0])
	weather.hold_stage("clear")

## What the light's layer touches, now.
func light_now() -> Dictionary:
	var environment: Environment = (scene.get_node("Environment/Atmosphere") as WorldEnvironment).environment
	var sun: DirectionalLight3D = scene.get_node("Environment/Sun")
	return {"sky": environment.background_energy_multiplier, "exposure": environment.tonemap_exposure,
		"begin": environment.fog_depth_begin, "end": environment.fog_depth_end, "haze": environment.get_meta("near_haze", 0.0),
		"sun": sun.light_energy, "saturation": environment.adjustment_saturation}

func layer(weather: Node, calm: Dictionary) -> void:
	assert(is_equal_approx(calm["sky"], 1.0), "Calm: the sky as the light draws it.")
	weather.hold_stage("rain")
	await process_frame
	var wet := light_now()
	assert(wet["sky"] < 0.8 and wet["exposure"] < calm["exposure"] and wet["begin"] < calm["begin"] * 0.6
		and wet["end"] < calm["end"] and wet["haze"] > calm["haze"] * 2.0 and wet["sun"] < calm["sun"] * 0.5
		and wet["saturation"] < calm["saturation"], "Rain: darker, thicker, greyer: %s against %s." % [wet, calm])
	# Dusk in the rain: the layer is laid over the new light.
	scene.set_light("dusk")
	await process_frame
	await process_frame
	var dusk_rain := light_now()
	var dusk: Dictionary = NordicLight.light_values("dusk")
	assert(absf(dusk_rain["begin"] - float(dusk["fog_begin"]) * NordicLight.WEATHER["fog_begin"]) < 0.5, "The rain over dusk's light.")
	scene.set_light("overcast")
	weather.hold_stage("clear")
	await process_frame
	await process_frame
	var back := light_now()
	for key in calm:
		assert(is_equal_approx(float(back[key]), float(calm[key])), "Calm again: the light's own %s (%s against %s)." % [key, back[key], calm[key]])

## The rain's sound: outside by how hard it rains, on the glass only inside; the birds quieter.
func sounds(weather: Node) -> void:
	var ambience: Node3D = scene.ambience
	for key in ["rain_light", "rain_heavy", "rain_glass", "rain_glass_heavy"]:
		assert(ambience.loops.has(key), "The %s bed." % key)
	assert((ambience.spots.get("drips", []) as Array).size() == 2, "Two drip players.")
	var camera := Camera3D.new()
	scene.add_child(camera)
	camera.make_current()
	camera.global_position = Ambience.Layout.JETTY["at"] + Vector3(0.0, 1.7, 0.0)
	weather.hold_stage("drizzle")
	# Heard once the ambience has weighed this weather (it does every quarter of a second).
	assert(await Wait.until(self, func(): return ambience.indoors == 0.0 and is_equal_approx(float(ambience.weights.get("rain", -1.0)), weather.rain)), "A drizzle heard.")
	assert(ambience.loops["rain_light"].target > 0.5, "A drizzle outside.")
	assert(ambience.loops["rain_heavy"].target < 0.1 and ambience.loops["rain_glass"].target == 0.0, "Only the drizzle, and no glass outside: %s, rain %.3f." % [str(ambience.weights), weather.rain])
	weather.hold_stage("rain")
	assert(await Wait.until(self, func(): return ambience.loops["rain_heavy"].target > 0.9), "Heavy rain outside.")
	var middle: Vector3 = (ambience.rooms[0]["frame"] as Transform3D).origin
	camera.global_position = middle
	assert(await Wait.until(self, func(): return ambience.inside and ambience.loops["rain_glass_heavy"].target > 0.9), "Rain on the glass inside.")
	assert(ambience.weights.get("drips", 0.0) > 0.9, "The roofs drip.")
	weather.hold_stage("clear")
	assert(await Wait.until(self, func(): return ambience.weights.get("rain", -1.0) == 0.0 and ambience.loops["rain_heavy"].target == 0.0 and ambience.loops["rain_glass_heavy"].target == 0.0), "Quiet when it clears.")
	camera.queue_free()
	# The rain node follows: emitting while it rains, stopping once clear and dry.
	weather.hold_stage("rain")
	assert(await Wait.until(self, func(): return scene.rain.particles.emitting), "Rain falls.")
	weather.hold_stage("clear")
	assert(await Wait.until(self, func(): return not scene.rain.particles.emitting and not scene.rain.particles.visible), "And stops.")

## The "?" sheet's Weather: Calm, Changing, Rain; choosing one sets the mode and saves it.
func sheet(weather: Node) -> void:
	scene.ui.show_controls()
	scene.ui.finish_transitions()
	var controls: Control = scene.ui.content
	for key in ["WeatherCalm", "WeatherChanging", "WeatherRain"]:
		assert(controls.find_child(key, true, false) != null, "The ? sheet offers %s." % key)
	scene.ui.controls_sheet.set_weather(2)
	assert(weather.mode == "rain" and Settings.weather() == "rain", "Rain chosen and saved.")
	scene.ui.controls_sheet.set_weather(0)
	assert(weather.mode == "calm" and Settings.weather() == "calm")
	weather.hold_stage("clear")

## The chimney smokes in the rain's cloud, by day too.
func smoke(weather: Node) -> void:
	var chimney: Node = scene.get_node_or_null("Environment/Smoke")
	if chimney == null:
		return
	weather.hold_stage("rain")
	assert(await Wait.until(self, func(): return chimney.amount > 0.5, 15.0), "Smoke in the rain: %.2f." % chimney.amount)
	weather.hold_stage("clear")
