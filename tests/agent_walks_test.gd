extends SceneTree
## How agents walk their real routes (tools/route_scenes.gd, each in a fresh Nordic world, headless at a fixed 60 fps;
## tools/route_watch.gd watches them frame by frame):
##   - errand: the Mailman from the post to the Lab over the boardwalks and the north path, through two doors;
##   - edge: Mason sent to points out over the sea beside the post's boardwalk;
##   - pass: Mason and the Lab lead walking the east boardwalk toward each other;
##   - seated: Genesis walking over to Mason, who sits on a bench by its hall;
##   - jog: Genesis coming to find you from its hall, jogging and then walking;
##   - doors: the Lab lead through doorway after doorway (out of the Lab, in by the lodge's front door, out by its east);
##   - stairs: Genesis down the cliff stair from its house, two flights and the landing between them;
##   - meet: Genesis on an errand down the cliff stair while the Mailman, on an errand to Genesis, comes up it and stops
##     to talk on the top flight: Genesis waits a moment (walker.gd PUSH_THROUGH) and goes on past, held up at most
##     MEET_HOLD seconds, not pressed against the flight's side until it counts as stuck (2026-10-13, the task board's
##     walks both ways).
##   - office, sofa: Mason coming to find you from the Well just as you get up from the home office's desk chair (from its
##     screen) or the living room's sofa: into the lodge's private wing (its doorway's floor was a slot the walkers' mesh
##     stopped at, so it stood outside until the find gave up; 2026-10-17), the stop near you facing you.
## On every one: no foot ever over the sea (the walkers keep to the walkable floor with the player's edge walls gone,
## DECISIONS 166's sea respawn is the player's alone), never more than a few frames off the walkers' mesh, no lurch (a
## frame's move further than its pace), the heading never turning faster than 3.3 rad/s while walking, no walk's end
## overshot by more than 10 cm, and nobody stuck, falling, popping or walking through anything. Also: a seated host gets
## up (over the sitter's rise, not in a frame) and stands before its visitor stops in front of it; a find's last steps
## ease into the stop (no braking harder than 3 m/s²) and it ends facing you; going from a jog to a walk it never walks
## at a jog's pace (the walk clip's legs at 5 m/s). And (DECISIONS 181): through a doorway no S, the body swinging out
## against its turn by at most DOOR_S and undoing at most DOOR_TURN of its turning there; at a stair's landing no stop to turn on the spot (it walks round the turn);
## the heading turning one way then the other (a wobble) no more than WOBBLE_PER_MINUTE times a minute on any route;
## a jog slowing for a corner or to a walk never braking harder than about 3 m/s² while it is still over 3 m/s.
##   godot --headless --fixed-fps 60 --path . --script tests/agent_walks_test.gd
const Wait = preload("res://tests/wait.gd")
const RouteWatch = preload("res://tools/route_watch.gd")
const Walker = preload("res://scripts/walker.gd")
const Finds = preload("res://scripts/finds.gd")
const DOOR_S := 0.25
const DOOR_TURN := 0.9
const WOBBLE_PER_MINUTE := 16.0
const MEET_HOLD := 2.0
var finished := false

func _initialize() -> void:
	OS.set_environment("AGORA_PORT", "1")
	run.call_deferred()
	watchdog.call_deferred()

func watchdog() -> void:
	# (Simulated seconds at --fixed-fps 60: the routes take about six minutes of them, under a minute of the clock.)
	await create_timer(600.0).timeout
	if not finished:
		push_error("Agent walks test timed out.")
		quit(1)

func run() -> void:
	assert(ResourceLoader.exists("res://scenes/nordic_environment.scn"), "Bake the Nordic world first.")
	for name in ["errand", "edge", "pass", "seated", "jog", "doors", "stairs", "meet", "office", "sofa"]:
		var watch := RouteWatch.new()
		watch.verbose = false
		# (The doors and stairs routes' first part: out of the Lab and through two of the lodge's doors; two flights down.)
		watch.short = true
		var seen := {"host_seated_at_talk": false, "stood_before": false, "edge_end_wet": false, "facing": INF, "near": INF,
			"last": Vector3.INF, "held": 0.0, "hold": 0.0}
		watch.each_frame = func(scene: Node3D, _staged: Dictionary, _frame: int) -> void: observe(name, scene, seen, watch)
		var result: Dictionary = await watch.probe(self, name)
		watch.each_frame = Callable()
		assert(not result.is_empty(), "The %s route is staged." % name)
		var label := "%s: %s" % [name, result]
		assert(result["unfinished"] == 0, "The walk gets there. " + label)
		assert(result["edge"] == 0.0 and result["falls"] == 0 and not seen["edge_end_wet"], "No foot over the sea. " + label)
		assert(result["offmesh"] < 0.1, "On the walkers' floor. " + label)
		assert(result["lurches"] == 0, "No lurch. " + label)
		assert(result["turn"] <= 3.3, "The heading turns at most 3.3 rad/s walking. " + label)
		assert(result["over"] <= 0.1, "No walk's end overshot. " + label)
		assert(result["stuck"] == 0 and result["pops"] == 0 and result["through"] == 0, "Nobody stuck, popping or walking through things. " + label)
		assert(result["snaps"] == 0, "Nobody gets up off a seat in a frame. " + label)
		assert(result["gait"] < 0.1, "No walking at a jog's pace, no jogging at a walk's. " + label)
		assert(result["door"] <= DOOR_S and result["door_turn"] <= DOOR_TURN, "Through a doorway in a curve, not an S. " + label)
		assert(result["landing"] == 0, "No stop to turn on the spot at a stair's landing. " + label)
		assert(result["wobble"] <= ceili(WOBBLE_PER_MINUTE * result["seconds"] / 60.0), "The heading doesn't wobble. " + label)
		match name:
			"seated":
				assert(seen["stood_before"] and not seen["host_seated_at_talk"], "Mason, sitting, gets up as Genesis comes and stands when it arrives. " + label)
			"jog":
				assert(result["stalls"] == 0, "Coming to find you it never halts on the way. " + label)
				assert(result["run_brake"] <= 3.3, "Jogging, it slows for corners and to a walk without braking hard. " + label)
				assert(seen["facing"] < 0.5, "It ends facing you (%.2f rad off)." % seen["facing"])
			"pass", "edge":
				assert(result["brakes"] == 0, "Every stop eased. " + label)
			"doors":
				assert(result["doors"] >= 3, "The Lab lead went through each doorway. " + label)
			"stairs":
				assert(result["spot"] == 0, "Down the cliff stair without stopping to turn on the spot. " + label)
				assert(result["wobble"] == 0, "Round the landing between the flights without correcting its heading. " + label)
			"office", "sofa":
				assert(seen["near"] <= Finds.ARRIVED and seen["facing"] < 0.5, "Mason reaches you in the home wing and faces you (%.2f m off, %.2f rad). %s" % [seen["near"], seen["facing"], label])
			"meet":
				assert(seen["hold"] <= MEET_HOLD, "Genesis goes on past the Mailman on the cliff stair (held up %.2f s). %s" % [seen["hold"], label])
		print("  %s ok" % name)
	finished = true
	for frame in 30:
		await process_frame
	Wait.done(self, "PASS: agents walk their routes on the walkable floor (never a foot over the sea), without lurches, overshoots, wobbles or snapping up off a seat; through doorways without an S, round stair landings without stopping; a seated host stands to meet its visitor; a find eases into its stop facing you")

## Per frame, what the counts don't say: the seated host's state when its visitor arrives, where the edge walk's stops
## are, and which way the find's walker faces you once it has stopped.
func observe(name: String, scene: Node3D, seen: Dictionary, watch) -> void:
	var residents = scene.residents
	match name:
		"seated":
			var host = residents.residents["builder"]
			var visitor = residents.residents["genesis"]
			if visitor.state == "ask" and visitor.visit_left < 0.0 and host.sitter != null and host.sitter.phase in ["rising", "standing"]:
				seen["stood_before"] = true
			if visitor.state == "ask" and visitor.visit_left >= 0.0 and not visitor.walker.is_moving() and host.sitter != null \
					and host.sitter.phase in ["seated", "sitting"]:
				seen["host_seated_at_talk"] = true
		"meet":
			# The longest Genesis is held up on the cliff (under 0.3 m/s while it walks, above the shore).
			var r = residents.residents["genesis"]
			var at: Vector3 = r.body.global_position
			if seen["last"] != Vector3.INF and at.y > 2.2 and r.walker.is_moving() \
					and Vector2(at.x - seen["last"].x, at.z - seen["last"].z).length() * 60.0 < 0.3:
				seen["held"] += 1.0 / 60.0
				seen["hold"] = maxf(seen["hold"], seen["held"])
			else:
				seen["held"] = 0.0
			seen["last"] = at
		"edge":
			var r = residents.residents["builder"]
			if not r.walker.is_moving() and watch.over_water(r.body, r.body.global_position):
				seen["edge_end_wet"] = true
		"jog", "office", "sofa":
			var r = residents.residents["genesis" if name == "jog" else "builder"]
			var entry: Dictionary = scene.finds.active.get("fnd_route_" + name, {})
			if not entry.is_empty() and str(entry["phase"]) != "walk" and not r.walker.is_moving() and r.walker.turn_rate == 0.0:
				var toward: Vector3 = scene.player.global_position - r.body.global_position
				var forward := Vector3(sin(r.walker.yaw), 0.0, cos(r.walker.yaw))
				seen["facing"] = absf(Vector2(forward.x, forward.z).angle_to(Vector2(toward.x, toward.z)))
				seen["near"] = Vector2(toward.x, toward.z).length()
