extends RefCounted
## The agents' walking routes, staged the same way for the movement review's clips (tools/film_view.gd
## --demo=route:<name>) and for the route probe's numbers (tools/route_probe.gd), so a before and an after are the same
## walk. Each starts the real behaviour the world uses (an errand's go_ask, a find, Genesis sent home, a resident's
## walk to a seat or a spot), from bodies placed where the route begins; nothing here claims work: the errand and the
## find are sample records the offline world never reports, and the clips say so.
##   errand    the Mailman walks a sample delivery from the post to the Lab: the post's deck, the boardwalks' corners,
##             the north path, the Lab's door (errands.gd, DECISIONS 166)
##   find      Genesis comes to find you from the cliff house: down the cliff stair, a jump out of your view on a long
##             way, the last stretch jogging then walking, the stop in front of you facing you (finds.gd, DECISIONS 154)
##   jog       Genesis comes to find you from its hall, near enough to walk all the way: jogging, then walking the last
##             stretch, the stop in front of you
##   home      Genesis, walking with you at the lodge, sent home: the boardwalks, the landing, the cliff stair's flights
##   pass      Mason and the Lab lead walk the east boardwalk toward each other and pass
##   seated    Mason sits on a bench by its hall; Genesis walks over to ask it something (the host gets up)
##   interior  the Lab lead about its lab: the board, out of the door and back in, the screens, its desk
##   edge      Mason sent to points out over the sea beside the post's boardwalk: it stops at the boards' edge
##   climb     the Mailman down the post's deck steps to the rock and back up
##   doors     the Lab lead through doorway after doorway: out of the Lab, through the lodge's three doors, back in
##   stairs    Genesis down the cliff stair from its house to the landing, every flight and turn, and back up
##   visits    Genesis on errands from its cliff house (as the board sends it): down the cliff stair to the Mailman at the
##             post, on to the Lab lead at the Lab, and home again up the stair
##   meet      Genesis on an errand down the cliff stair while the Mailman, on an errand to Genesis, comes up it: they meet
##             on the top flight, the Mailman stops there to talk, and Genesis goes on past it down to the shore
##   office    you get up from the desk chair in the lodge's home office (leaving its screen) and Mason comes to find you
##             from the Well: into the lodge, through the doorway into the private wing and on into the office, the stop
##             near you facing you (finds.gd; the doorway's floor, 2026-10-17)
##   sofa      the same from the living room's sofa in front of the TV
const Layout = preload("res://scripts/nordic/layout.gd")
const Levels = preload("res://scripts/charter_levels.gd")
const Walker_ = preload("res://scripts/walker.gd")

const NAMES := ["errand", "find", "jog", "home", "pass", "seated", "interior", "edge", "climb", "doors", "stairs", "visits", "meet",
	"office", "sofa"]

## Stages `name` in `world` (the Nordic world, loaded, its walkers' mesh rebaked; `short`: the doors route's first half
## and the stairs route's first two flights down, for the test) and returns {track: the body the camera
## follows, bodies: the contractor ids that walk, seconds: how long the route takes at most, done: Callable() -> bool},
## or {} when it can't be staged.
static func stage(world: Node3D, name: String, short := false) -> Dictionary:
	var residents = world.residents
	residents.set_companion_mode("home")
	match name:
		"errand":
			var r = residents.residents.get("correspondent")
			var host = residents.residents.get("lab")
			if r == null or host == null:
				return {}
			_hold(residents, host)
			host.walker.place(host.stand.origin, host.stand.basis.get_euler().y)
			host.state = "pause"
			host.timer = 120.0
			var id := "err_route_review"
			world.errands.records[id] = {"id": id, "state": "walking", "purpose": "handoff", "headline": "",
				"lines": [{"who": "correspondent", "text": "Sample delivery."}, {"who": "lab", "text": "On it."}]}
			world.errands.begin("correspondent", "lab", id)
			return {"track": "correspondent", "bodies": ["correspondent"], "seconds": 90.0,
				"done": func(): return residents.arrived_at("correspondent")}
		"find":
			var r = residents.residents.get("genesis")
			if r == null:
				return {}
			_hold(residents, r)
			r.walker.place(r.stand.origin, r.stand.basis.get_euler().y)
			r.state = "pause"
			r.timer = 120.0
			var item := {"id": "fnd_route_review", "walker": "genesis", "status": "coming", "message": "Sample: a find."}
			world.finds.begin(item)
			return {"track": "genesis", "bodies": ["genesis"], "seconds": 150.0,
				"done": func(): return world.finds.active.has("fnd_route_review") and str(world.finds.active["fnd_route_review"]["phase"]) in ["there", "said", "shown"]}
		"jog":
			var r = residents.residents.get("genesis")
			var lodge := world.get_node_or_null("Environment/Places/lodge/Arrival") as Node3D
			var hall := world.get_node_or_null("Environment/Places/world-workshop/Arrival") as Node3D
			if r == null or lodge == null or hall == null:
				return {}
			world.player.global_position = lodge.global_position
			_hold(residents, r)
			r.walker.place(hall.global_position, 0.0)
			r.state = "pause"
			r.timer = 120.0
			world.finds.begin({"id": "fnd_route_jog", "walker": "genesis", "status": "coming", "message": "Sample: a find."})
			return {"track": "genesis", "bodies": ["genesis"], "seconds": 60.0,
				"done": func(): return world.finds.active.has("fnd_route_jog") and str(world.finds.active["fnd_route_jog"]["phase"]) in ["there", "said", "shown"]}
		"home":
			var r = residents.residents.get("genesis")
			var lodge := world.get_node_or_null("Environment/Places/lodge/Arrival") as Node3D
			if r == null or lodge == null:
				return {}
			world.player.global_position = lodge.global_position
			residents.set_companion_mode("follow")
			residents.bring_along(r)
			r.body.scale = Vector3.ONE
			residents.set_companion_mode("home")
			# (Longer since DECISIONS 261: the cliff stair a tread a step.)
			return {"track": "genesis", "bodies": ["genesis"], "seconds": 240.0,
				"done": func(): return r.state == "pause"}
		"pass":
			var a = residents.residents.get("builder")
			var b = residents.residents.get("lab")
			if a == null or b == null:
				return {}
			_hold(residents, a)
			_hold(residents, b)
			var west: Vector3 = a.walker.nearest_floor(Vector3(-15.0, 2.8, -0.75))
			var east: Vector3 = a.walker.nearest_floor(Vector3(1.5, 1.6, 0.45))
			west.y = a.walker.ground.call(west)
			east.y = a.walker.ground.call(east)
			var toward := east - west
			a.walker.place(west, atan2(toward.x, toward.z))
			b.walker.place(east, atan2(-toward.x, -toward.z))
			var arrived := {"a": false, "b": false}
			a.walker.go_to(east, func(reached: bool): arrived["a"] = reached)
			b.walker.go_to(west, func(reached: bool): arrived["b"] = reached)
			return {"track": "builder", "bodies": ["builder", "lab"], "seconds": 30.0,
				"done": func(): return arrived["a"] and arrived["b"]}
		"seated":
			var host = residents.residents.get("builder")
			var r = residents.residents.get("genesis")
			var hall := world.get_node_or_null("Environment/Places/world-workshop/Arrival") as Node3D
			if host == null or r == null or hall == null:
				return {}
			_hold(residents, r)
			host.walker.place(host.stand.origin, host.stand.basis.get_euler().y)
			host.state = "pause"
			if not residents.go_rest(host):
				return {}
			var seat = host.seat
			# Genesis waits a little way off, along the boardwalk, until Mason sits; then sets off to ask it.
			var start: Vector3 = r.walker.nearest_floor(hall.global_position + Vector3(4.0, 0.0, -12.0))
			r.walker.place(start, 0.0)
			var asked := {"sent": false}
			return {"track": "genesis", "bodies": ["genesis", "builder"], "seconds": 60.0,
				"tick": func():
					if not asked["sent"] and host.state == "rest" and host.sitter != null and host.sitter.phase == "seated":
						asked["sent"] = true
						r.state = "pause"
						residents.go_ask("builder", "genesis"),
				"done": func(): return asked["sent"] and r.state == "ask" and r.visit_left >= 0.0 and seat != null}
		"interior":
			var r = residents.residents.get("lab")
			var lab := world.get_node_or_null("Environment/Places/lab/Arrival") as Node3D
			if r == null or lab == null:
				return {}
			_hold(residents, r)
			r.walker.place(r.stand.origin, r.stand.basis.get_euler().y)
			if r.spots.size() < 3:
				return {}
			# Its Stand is spots[0], the board spots[1], the screens spots[2].
			var legs: Array = [r.spots[1], Transform3D(Basis(), lab.global_position), r.spots[2], r.stand]
			var state := {"leg": 0, "done": false}
			var next := func(self_call: Callable) -> void:
				if state["leg"] >= legs.size():
					state["done"] = true
					return
				var spot: Transform3D = legs[state["leg"]]
				state["leg"] += 1
				var yaw: float = spot.basis.get_euler().y if spot.basis != Basis() else NAN
				r.walker.go_to(spot.origin, func(_reached: bool): self_call.call(self_call), false, false, yaw)
			next.call(next)
			return {"track": "lab", "bodies": ["lab"], "seconds": 70.0, "done": func(): return state["done"]}
		"edge":
			# Sent to points out over the sea beside the post's boardwalk (where it crosses open water): each walk ends
			# at the walkable floor's edge nearest it, on the boards, never off them.
			var r = residents.residents.get("builder")
			if r == null:
				return {}
			_hold(residents, r)
			var a: Vector3 = Layout.BOARDWALKS["post"][0]
			var b: Vector3 = Layout.BOARDWALKS["post"][1]
			var along := (b - a).normalized()
			var side := Vector3(-along.z, 0.0, along.x)
			var start: Vector3 = r.walker.nearest_floor(a.lerp(b, 0.25))
			start.y = r.walker.ground.call(start)
			r.walker.place(start, atan2(along.x, along.z))
			var targets: Array = [a.lerp(b, 0.4) + side * 3.0, a.lerp(b, 0.7) - side * 3.0, a.lerp(b, 0.85) + side * 2.0]
			var state := {"leg": 0}
			var next := func(self_call: Callable) -> void:
				if state["leg"] >= targets.size():
					state["leg"] = 99
					return
				var target: Vector3 = targets[state["leg"]]
				state["leg"] += 1
				r.walker.go_to(target, func(_reached: bool): self_call.call(self_call))
			next.call(next)
			return {"track": "builder", "bodies": ["builder"], "seconds": 30.0, "done": func(): return state["leg"] == 99}
		"doors":
			# Through one doorway after another: out of the Lab, into the lodge by its front door, out by its east door,
			# in by its courtyard door, out by its front door and back into the Lab. Each leg ends 3.5 m beyond the next
			# doorway's line from the side it is on, so the path goes through it.
			var r = residents.residents.get("lab")
			if r == null:
				return {}
			_hold(residents, r)
			r.walker.place(r.stand.origin, r.stand.basis.get_euler().y)
			var doors := {}
			for door: Dictionary in r.walker.thresholds:
				doors[str(door.get("name", ""))] = door
			var order := ["lab/Marker_Entrance", "lodge/Marker_Door_front", "lodge/Marker_Door_east", "lodge/Marker_Door_courtyard",
				"lodge/Marker_Door_front", "lab/Marker_Entrance"]
			if short:
				order = order.slice(0, 3)
			for name_ in order:
				if not doors.has(name_):
					return {}
			var state := {"leg": 0}
			var next := func(self_call: Callable) -> void:
				if state["leg"] >= order.size():
					state["leg"] = 99
					return
				var door: Dictionary = doors[order[state["leg"]]]
				state["leg"] += 1
				var at: Vector3 = door["at"]
				var across: Vector3 = door["across"]
				var side := -signf(Walker_.flat(r.body.global_position - at).dot(across))
				var target: Vector3 = r.walker.nearest_floor(at + across * side * 3.5)
				r.walker.go_to(target, func(_reached: bool): self_call.call(self_call))
			next.call(next)
			return {"track": "lab", "bodies": ["lab"], "seconds": 150.0, "done": func(): return state["leg"] == 99}
		"stairs":
			# Genesis down the cliff stair from its house to the landing at the foot, every flight and turn, and back up.
			var r = residents.residents.get("genesis")
			if r == null:
				return {}
			_hold(residents, r)
			r.walker.place(r.stand.origin, r.stand.basis.get_euler().y)
			var foot: Vector3 = r.walker.nearest_floor(Vector3(-95.0, Layout.LANDING_Y, -9.0))
			if short:
				# Down two flights and the landing between them, to the landing below.
				foot = r.walker.nearest_floor(Vector3(-100.6, 9.6, -16.2))
			var state := {"leg": 0}
			r.walker.go_to(foot, func(_reached: bool):
				state["leg"] = 1 if not short else 2
				if not short:
					r.walker.go_to(r.stand.origin, func(_r: bool): state["leg"] = 2))
			return {"track": "genesis", "bodies": ["genesis"], "seconds": 360.0, "done": func(): return state["leg"] == 2}
		"visits":
			# (`short`: from its house down the cliff stair to the Mailman at the post, and no further.)
			var r = residents.residents.get("genesis")
			var hosts: Array = ["correspondent"] if short else ["correspondent", "lab"]
			for host_id in hosts:
				var host = residents.residents.get(host_id)
				if host == null:
					return {}
				_hold(residents, host)
				host.walker.place(host.stand.origin, host.stand.basis.get_euler().y)
				host.state = "pause"
				host.timer = 600.0
			if r == null:
				return {}
			_hold(residents, r)
			r.walker.place(r.stand.origin, r.stand.basis.get_euler().y)
			r.state = "pause"
			r.timer = 600.0
			# Each errand as the world walks one (scripts/errands.gd); once the last is talked, Genesis goes home on its own
			# (residents.gd finish_ask: the companion back to its mode).
			var state := {"leg": -1}
			var send := func(leg: int) -> void:
				state["leg"] = leg
				var id := "err_route_visit_%d" % leg
				world.errands.records[id] = {"id": id, "state": "walking", "purpose": "handoff", "headline": "",
					"lines": [{"who": "genesis", "text": "Sample errand."}, {"who": hosts[leg], "text": "On it."}]}
				world.errands.begin("genesis", hosts[leg], id)
			return {"track": "genesis", "bodies": ["genesis"], "seconds": 180.0 if short else 600.0,
				"tick": func():
					if state["leg"] < 0:
						send.call(0)
					elif state["leg"] < hosts.size() and residents.arrived_at("genesis"):
						world.errands.part("genesis", true)
						if state["leg"] + 1 < hosts.size():
							send.call(state["leg"] + 1)
						else:
							state["leg"] = hosts.size(),
				"done": func(): return state["leg"] == hosts.size() and (short or r.state == "pause")}
		"meet":
			var r = residents.residents.get("genesis")
			var other = residents.residents.get("correspondent")
			var host = residents.residents.get("lab")
			if r == null or other == null or host == null:
				return {}
			for body in [r, other, host]:
				_hold(residents, body)
				body.state = "pause"
				body.timer = 600.0
			host.walker.place(host.stand.origin, host.stand.basis.get_euler().y)
			r.walker.place(r.stand.origin, r.stand.basis.get_euler().y)
			# The Mailman at the landing at the top flight's foot.
			other.walker.place(other.walker.nearest_floor(Vector3(-101.5, 19.7, -0.5)), PI)
			var state := {"frames": 0}
			var errand := func(id: String, from: String, to: String) -> void:
				world.errands.records[id] = {"id": id, "state": "walking", "purpose": "handoff", "headline": "",
					"lines": [{"who": from, "text": "Sample errand."}, {"who": to, "text": "On it."}]}
				world.errands.begin(from, to, id)
			return {"track": "genesis", "bodies": ["genesis", "correspondent"], "seconds": 150.0,
				"tick": func():
					state["frames"] += 1
					if state["frames"] == 1:
						errand.call("err_route_meet_down", "genesis", "lab")
					elif state["frames"] == 240:
						errand.call("err_route_meet_up", "correspondent", "genesis"),
				"done": func():
					var at: Vector3 = r.body.global_position
					return at.y < 2.0 and at.x > -97.0}
		"climb":
			var r = residents.residents.get("correspondent")
			if r == null:
				return {}
			_hold(residents, r)
			var frame: Transform3D = Layout.deck_step_frame(Layout.DECK_STEPS[0])
			var top: Vector3 = r.walker.nearest_floor(frame * Vector3(0.0, 0.0, 1.2))
			var foot: Vector3 = r.walker.nearest_floor(frame * Vector3(0.0, -0.45, -2.4))
			var down := frame.basis * Vector3.FORWARD
			r.walker.place(top, atan2(down.x, down.z))
			var state := {"leg": 0}
			r.walker.go_to(foot, func(_reached: bool):
				state["leg"] = 1
				r.walker.go_to(top, func(_r: bool): state["leg"] = 2, false, false, atan2(down.x, down.z)), false, false, atan2(down.x, down.z))
			return {"track": "correspondent", "bodies": ["correspondent"], "seconds": 20.0, "done": func(): return state["leg"] == 2}
		"office", "sofa":
			var r = residents.residents.get("builder")
			var seat := _home_seat(world, "desk_chair" if name == "office" else "sofa")
			if r == null or seat == null:
				return {}
			_hold(residents, r)
			r.walker.place(r.stand.origin, r.stand.basis.get_euler().y)
			r.state = "pause"
			r.timer = 600.0
			world.seating.sit_now(seat)
			# Half a second seated, up (the body rises), and the find begins once you stand.
			var id := "fnd_route_" + name
			var state := {"frames": 0, "sent": false}
			return {"track": "builder", "bodies": ["builder"], "seconds": 60.0,
				"tick": func():
					state["frames"] += 1
					if state["frames"] == 30:
						world.seating.stand()
					elif state["frames"] > 30 and not state["sent"] and world.seating.phase == "standing":
						state["sent"] = true
						world.finds.begin({"id": id, "walker": "builder", "status": "coming", "message": "Sample: a find."}),
				"done": func(): return world.finds.active.has(id) and str(world.finds.active[id]["phase"]) in ["there", "said", "shown"]}
	return {}

## The home wing's seat of `furniture` (scripts/nordic/interiors/home_wing.gd): the desk chair, or the sofa's middle cushion.
static func _home_seat(world: Node3D, furniture: String) -> Node3D:
	var wing := world.find_child("HomeWing", true, false)
	var found: Array[Node3D] = []
	for each: Node3D in world.seating.seats:
		if wing != null and is_instance_valid(each) and each.furniture == furniture and wing.is_ancestor_of(each):
			found.append(each)
	return found[found.size() / 2] if not found.is_empty() else null

## Takes a resident off its routine where it is (its home's routine puts its body down), for a staged walk.
static func _hold(residents, r) -> void:
	var routine = residents.routines.get(r.id)
	if routine != null and routine.has_method("yield_body"):
		routine.yield_body()
	residents.stand_now(r)
	r.ticket += 1
	r.state = "held"
	r.walker.stop()

## The charter's agents in the offline world, as data/charter.json grants them (tools/film_view.gd show_grants()): the
## Lab lead comes in with the charter.
static func show_grants(world: Node3D) -> void:
	var sidecar: Node = world.sidecar
	sidecar.set_process(false)
	var policy: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://data/charter.json"))
	var records: Array = []
	for record in world.seed["contractors"]:
		if not policy["grants"].has(record["id"]):
			continue
		records.append({"id": record["id"], "name": record["name"], "role": record.get("role", ""),
			"description": record.get("description", ""), "accent": record["accent"], "home_place_id": record["home_place_id"],
			"origin": "seed", "style": record["style"], "slot": -1, "created_by": null, "approved_at": null,
			"grants": Levels.modes(policy["grants"][record["id"]], policy["capabilities"])})
	sidecar.handle(JSON.stringify({"type": "ready", "live": false, "model": "offline-test", "contractors": []}))
	sidecar.handle(JSON.stringify({"type": "charter", "capabilities": policy["capabilities"],
		"delegation": policy["delegation"], "contractors": records}))
