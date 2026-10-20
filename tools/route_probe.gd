extends SceneTree
## The route probe: the agents' walks the movement review films (tools/route_scenes.gd: an errand, a find, going home,
## two passing, a visit to a seated host, about a room and through its door, the deck steps), each staged in a fresh
## Nordic world and watched frame by frame in simulated time, counting what reads as choppy on top of what
## tools/movement_watch.gd already counts (stuck, pops, pivots, slipping feet, off the floor, through things, falls):
##   stalls   halting mid-walk (under 0.1 m/s for a quarter second and more, a metre and more from the end, not turning
##            on the spot or waiting for someone)
##   dips     the pace dropping below 40% of what it was a second before and picking up again, away from a corner it
##            must slow for
##   brakes   stopping harder than 3 m/s² (a walk's eased stop is under 2); `run_brake` the hardest slowing from a jog
##            (over 3 m/s), m/s²
##   gait     seconds of the walk clip at a jog's pace (over 2.4 m/s) or the jog clip at a walk's (under 2.2)
##   wobble   the heading turning one way then the other (both over 0.4 rad/s) within half a second while walking
##   turn     the fastest the heading turned while walking (rad/s)
##   offmesh  seconds stood more than 8 cm (in plan) off the walkers' mesh
##   snaps    getting up off a seat in a single frame
##   over     the most a walk's end was overshot (m) and come back to
##   hidden   seconds the tracking camera the clips use (tools/follow_camera.gd) lost the body behind something
##   near     seconds that camera stood nearer the body than 70% of its distance (pulled in to something between them)
##   spot     turns on the spot mid-walk (within a second of walking at pace); `landing` those at a stair's landing
##   door     the largest S through a doorway (m: how far the body swung out against its turn, or to both sides of its
##            line going straight through), of `doors` crossings; `door_turn` the most turning it undid there (rad)
## Headless at a fixed 60 fps:
##   tools/run_godot.sh 900 <log> --headless --fixed-fps 60 --path . --script tools/route_probe.gd -- \
##       [--routes=errand,find,...] [--csv=<dir>] [--camera=legacy]
## It prints a line per route, `ROUTE <name> ...`, and `ROUTES total ...`. With --csv each tracked body's frames are
## written to <dir>/<route>_<body>.csv (time, x, y, z, yaw, speed, activity, mode).
const Scenes = preload("res://tools/route_scenes.gd")
const RouteWatch = preload("res://tools/route_watch.gd")

var routes: Array = Scenes.NAMES.duplicate()
var csv_dir := ""
var legacy_camera := false

func _initialize() -> void:
	OS.set_environment("AGORA_PORT", "1")
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--routes="):
			routes = Array(arg.trim_prefix("--routes=").split(","))
		elif arg.begins_with("--csv="):
			csv_dir = arg.trim_prefix("--csv=")
		elif arg == "--camera=legacy":
			legacy_camera = true
	run.call_deferred()

func run() -> void:
	var totals := {"hidden": 0.0, "near": 0.0, "spot": 0, "landing": 0, "door": 0.0, "door_turn": 0.0, "doors": 0, "stalls": 0, "dips": 0, "brakes": 0, "run_brake": 0.0, "gait": 0.0, "wobble": 0, "turn": 0.0, "offmesh": 0.0, "snaps": 0, "lurches": 0, "edge": 0.0,
		"over": 0.0, "stuck": 0, "pops": 0, "pivots": 0, "slip": 0.0, "through": 0, "falls": 0, "unfinished": 0}
	for name in routes:
		var watch := RouteWatch.new()
		watch.legacy_camera = legacy_camera
		var result: Dictionary = await watch.probe(self, str(name), csv_dir)
		if result.is_empty():
			print("ROUTE %s could not be staged" % name)
			totals["unfinished"] += 1
			continue
		for key in totals:
			if result.has(key):
				if key in ["turn", "over", "door", "door_turn", "run_brake"]:
					totals[key] = maxf(totals[key], result[key])
				else:
					totals[key] += result[key]
	print("ROUTES total " + " ".join(totals.keys().map(func(k): return "%s=%s" % [k, RouteWatch._fmt(totals[k])])))
	quit(0)

static func _fmt(v) -> String:
	return "%.2f" % v if v is float else str(v)

