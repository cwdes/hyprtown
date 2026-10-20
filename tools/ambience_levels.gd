extends SceneTree
## Records what the Nordic world's ambience (scripts/nordic/ambience.gd) sounds like where you stand: the game's own world
## offline, a listener at each named view (tools/nordic_views.gd), the mix on the master bus recorded for a few seconds
## after it settles and saved as a WAV, so its loudness can be measured rather than guessed (the owner judges levels by
## numbers when there are no speakers to hand). Runs headless: Godot's dummy audio driver still mixes in real time.
##   godot --headless --path . --script tools/ambience_levels.gd -- --out=<dir> [--views=Arrival,Jetty] [--seconds=10]
##       [--light=overcast|dusk] [--ambience=1.0]
##   python3 tools/sound_levels.py --wav <dir>           # each view's loudness (LUFS) and peak
## It prints "LEVEL <view> <beds and emitters sounding, by level>" per view and "LEVELS DONE". --ambience sets the
## Ambience bus's volume for the run (the "?" sheet's default is 0.6; 1.0 measures the levels as designed).
## Never touches the player's settings, and never talks to a server.
const NordicViews = preload("res://tools/nordic_views.gd")
const NordicLight = preload("res://scripts/nordic/light.gd")
const Ambience = preload("res://scripts/nordic/ambience.gd")

## The views measured by default: the judging views and one in each zone of the ambience.
const VIEWS := ["Arrival", "Hall", "Jetty", "Falls", "Overview", "route_lodge_post", "route_lodge_plot_north",
	"route_hall_landing", "detail_plunge_pool", "detail_shore", "route_post_draft", "interior_lodge_fire",
	"interior_home_living", "ref_05_hall_interior"]

var options := {}

func _initialize() -> void:
	OS.set_environment("AGORA_PORT", "1")
	for arg in OS.get_cmdline_user_args():
		var parts := arg.trim_prefix("--").split("=", true, 1)
		options[parts[0]] = parts[1] if parts.size() > 1 else ""
	run.call_deferred()

func run() -> void:
	var out := str(options.get("out", ""))
	if out == "":
		push_error("--out=<dir> is needed.")
		quit(1)
		return
	DirAccess.make_dir_recursive_absolute(out)
	# Headless runs play nothing unless asked (ambience.gd `audible`): this one is here to listen.
	Ambience.audible = true
	var scene: Node3D = load("res://scenes/nordic.tscn").instantiate()
	root.add_child(scene)
	await process_frame
	await physics_frame
	if options.has("light"):
		scene.set_light(str(options["light"]))
	scene.residents.still = true
	scene.couriers.still = true
	if scene.player:
		scene.player.process_mode = Node.PROCESS_MODE_DISABLED
	var ambience: Node = scene.ambience
	var bus := AudioServer.get_bus_index(Ambience.BUS)
	AudioServer.set_bus_volume_db(bus, linear_to_db(float(options.get("ambience", "1.0"))))
	AudioServer.set_bus_volume_db(0, 0.0)
	var record := AudioEffectRecord.new()
	AudioServer.add_bus_effect(0, record)
	var camera := Camera3D.new()
	scene.add_child(camera)
	camera.make_current()
	var seconds := float(options.get("seconds", "10"))
	var views: PackedStringArray = PackedStringArray(VIEWS)
	if options.has("views"):
		views = str(options["views"]).split(",")
	var environment: Node3D = scene.get_node("Environment")
	for view in views:
		var found := NordicViews.resolve(view, environment)
		if found.is_empty():
			print("NOVIEW %s" % view)
			continue
		camera.global_transform = found["transform"]
		# The beds ease in over a second and a half; the zones are read four times a second.
		await create_timer(3.0).timeout
		record.set_recording_active(true)
		await create_timer(seconds).timeout
		record.set_recording_active(false)
		var wav := record.get_recording()
		var path := out.path_join("%s.wav" % view)
		if wav:
			wav.save_to_wav(path)
		var sounding: Dictionary = ambience.sounding()
		var parts := PackedStringArray()
		for key: String in sounding:
			parts.append("%s %.2f" % [key, sounding[key]])
		print("LEVEL %s inside=%s open=%.2f wood=%.2f  %s" % [view, ambience.inside, ambience.weights.get("open", 0.0),
			ambience.weights.get("wood", 0.0), ", ".join(parts)])
	print("LEVELS DONE")
	scene.queue_free()
	await create_timer(0.3).timeout
	quit()
