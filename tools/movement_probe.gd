extends SceneTree
## Movement probe: every walking body in the Nordic world (the residents, Genesis walking with you) goes
## about its routine for some simulated minutes while tools/movement_watch.gd watches each one frame by frame and counts
## what reads as awkward (stuck, gave up, pops, sliding feet, spins, pivots, off the floor, through geometry, circling).
## Headless, in simulated time (--fixed-fps 60 runs as fast as the machine allows):
##   tools/run_godot.sh 600 /tmp/move.log --headless --fixed-fps 60 --path . --script tools/movement_probe.gd -- \
##     --minutes=5 [--map=.local/move.png] [--follow] [--quiet] [--dump=<body>] [--ledges]
## `--follow` also walks the player round the boardwalks for the last third, Genesis walking with them. `--map` draws
## the navigation mesh from above (height by shade), each body's track and where anything above happened. `--dump`
## prints a body's state through the two seconds before each time it gets stuck. `--ledges` checks the walkable
## contract on the navigation mesh instead (where it crosses a step of more than 22 cm, or lies more than 25 cm off the
## floor). It prints a table per body and a total line `MOVEMENT stuck=… gaveup=… pops=… …`; tests/movement_test.gd
## holds the counts to zero. Nothing here is a test by itself: read the positions it names.
const Watch = preload("res://tools/movement_watch.gd")

var minutes := 5.0
var map_path := ""
var follow := false
var quiet := false
var ledges_only := false
var dump := ""
var seed_value := 7

func _initialize() -> void:
	OS.set_environment("AGORA_PORT", "1")
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--minutes="):
			minutes = float(arg.trim_prefix("--minutes="))
		elif arg.begins_with("--map="):
			map_path = arg.trim_prefix("--map=")
		elif arg == "--follow":
			follow = true
		elif arg == "--quiet":
			quiet = true
		elif arg == "--ledges":
			ledges_only = true
		elif arg.begins_with("--seed="):
			seed_value = int(arg.trim_prefix("--seed="))
		elif arg.begins_with("--dump="):
			dump = arg.trim_prefix("--dump=")
	run.call_deferred()

func run() -> void:
	seed(seed_value)
	var scene: Node3D = load("res://scenes/nordic.tscn").instantiate()
	root.add_child(scene)
	for frame in 10:
		await physics_frame
	scene.sidecar.set_process(false)
	var watch := Watch.new(scene)
	watch.dump = dump
	watch.quiet = quiet
	# The walkers' mesh with the rooms' furniture in it (scripts/nordic/navigation.gd refine()).
	var region: NavigationRegion3D = scene.get_node("Environment/Navigation")
	var deadline := Time.get_ticks_msec() + 60000
	while not region.has_meta("refined") and Time.get_ticks_msec() < deadline:
		await process_frame
	if ledges_only:
		var found := watch.ledges()
		print("LEDGES %d" % found.size())
		for entry in found:
			print("  ledge at (%.1f, %.2f, %.1f): the floor steps %.2f m, the navigation mesh %.2f m above it" % [entry[0].x, entry[0].y, entry[0].z, entry[1], entry[2]])
		if map_path != "":
			for entry in found:
				watch.events.append(["through", "ledge", entry[0]])
			watch.draw_map(map_path)
		quit(0)
		return
	var residents = scene.residents
	# Brisk routines: pauses of a few seconds, so a few minutes hold many walks.
	residents.pauses = Vector2(2.0, 6.0)
	residents.set_companion_mode("home")
	# The player out of everyone's way (on the draft islet), unless it walks.
	scene.player.global_position = scene.get_node("Environment/Places/draft-islet/Arrival").global_position
	watch.watch_all()
	var frames := int(minutes * 60.0 * 60.0)
	var walk_from := int(frames * 2.0 / 3.0) if follow else frames + 1
	var route: Array = []
	for frame in frames:
		if frame == walk_from:
			route = watch.player_route()
			residents.set_companion_mode("follow")
		if not route.is_empty():
			route = watch.drive_player(route, 1.0 / 60.0)
		await process_frame
		watch.step(1.0 / 60.0)
	watch.report()
	if map_path != "":
		watch.draw_map(map_path)
	quit(0)
