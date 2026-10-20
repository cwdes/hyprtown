extends Node
## Walks one body over the world's navigation mesh (Environment/Navigation: baked by scripts/nordic/navigation.gd, which
## rebakes it at load with the rooms' furniture). A component: it moves `mover` (its parent unless set) in _process and, given a contractor body (scripts/contractor.gd),
## plays its walk and run clips at the pace it moves so the feet keep up with the ground, and the owner's
## `rest_activity` when it stands. It decides nothing about why anyone walks; its owner does (scripts/residents.gd for
## residents, scripts/couriers.gd for Genesis bringing a request).
##
##   var walker := Walker.new()
##   walker.body = body                  # optional: a contractor body to animate
##   body.add_child(walker)              # moves its parent; or set walker.mover and add it anywhere
##   walker.go_to(point, func(reached: bool): ...)   # walk there; go_to(point, done, true) runs;
##                                       # go_to(point, done, false, true) ends exactly there, even off the
##                                       # walkable mesh (a step up onto a plinth); a fifth argument, a facing (radians,
##                                       # as face_yaw), has it come in along that way, so it arrives facing it
##   walker.follow(node, 2.0)            # keep about 2 m behind a node (behind where it faces, to one side)
##   walker.face(point)                  # turn toward a point on the spot (face_yaw for an angle)
##   walker.stop()                       # stand where it is (a pending go_to hears false)
##   walker.place(point, yaw)            # a cut, not a walk: stand there now
##
## How it moves (DECISIONS 132): like someone walking, not a marker sliding along a line. It heads for a point a little
## way ahead along its path (about a metre at a walk), so it rounds each corner in an arc instead of pivoting on it, and
## its heading turns no faster than its pace allows (a tight arc at a walk, never a spin); a corner sharper than about
## 60 degrees ahead slows it before it gets there, a stair (the slope underfoot) slows it, and it eases into a stop at
## the end (and comes in along the way it should end up facing, when the owner says which). A turn sharper than about
## 100 degrees from a standstill is taken on the spot first, the feet stepping round (scripts/characters/turn_steps.gd)
## and the head leading (scripts/characters/notice.gd `lead`), then it sets off. Where its path goes through a doorway
## (`Walker.thresholds`, the Nordic pavilions' entrances) it crosses it square on. It stands on the colliders' floor (a
## ray down, in a world whose floors are not all at y = 0), easing up or down a step's edge rather than jumping, never
## on furniture or a rail. It keeps clear of every other walker and of what is registered with `Walker.watch(node,
## radius)` (the player) by reciprocal velocity obstacles (the navigation server's RVO avoidance: each yields part of the
## way to the other, the player never), and when it stands and someone walks straight at it, it steps aside (`yields`).
## Bodies have no colliders, so the player walks through them; this is what keeps a walker from walking into the player.
## Stuck (getting nowhere for a second and more), it asks for a new path, then for one from the nearest floor; stuck for
## good, it gives up (`arrived(false)`). Paths come from NavigationServer3D; right after the world loads the map needs a
## frame or two to sync, so a request that comes back empty is simply asked again, and when the map changes (the
## rebake) every walk asks again.
## Its routes' smoothness (DECISIONS 175): a path's near corners are set out from the edges as far as the floor allows
## and the ones it can do without are taken out (straighten()), so it neither sways from corner to corner nor presses on
## an edge; off the floor it walks back on at its pace, never jumps; a hairpin with room is rounded at a crawl, not
## stopped at; from a jog it slows as a runner does before it walks; walk_toward() keeps a walk to a moving goal going
## instead of starting it again, and ease_stop() ends one over its last steps. tools/route_probe.gd measures it.
## And (DECISIONS 181): it goes through a doorway along its throat, turning outside it (through_doorways()); its sharp
## corners are arcs it walks round at the pace their curve allows (round_corners()), so a stair's landing is walked, not
## stopped at; a long walk smooths its far corners as it nears them (refine()); a line looked along keeps to the path's
## level; a jog eases off over a few strides; and its heading eases out of a turn instead of swinging past.
## Moved every frame in _process, so physics interpolation is off for `mover` (with it on, bodies moved this
## way crashed the Forward+ renderer on Metal in Godot 4.7.2).

## A go_to ended: at the destination (true), or stopped, sent elsewhere or unable to get there (false).
signal arrived(reached: bool)
## The followed node is more than `lost_distance` away (once per time it happens): bring the follower along
## some other way, or let it be.
signal lost

## Paces (m/s). The Walk clip suits up to WALK_TOP and the Jog clip from RUN_LOW; between them neither fits
## the ground, so a walker changes gait (at RUN_UP going faster, RUN_DOWN slowing) rather than shuffle.
## The legs change gait by the pace the body really makes, not the pace it means to make (DECISIONS 261): the jog from
## RUN_UP, the walk again under RUN_DOWN, and never within GAIT_HOLD seconds of the last change unless the pace is
## GAIT_FAR past the line; while it means to run, the jog from RUN_DOWN and the walk under WALK_TOP at once (the room
## between is its hold), and never the jog under WALK_TOP (gait_for()). Following someone at a run, it means to run
## until it has really slowed under RUN_DOWN, not as soon as the pace it wants dips.
const WALK_TOP := 2.2
const RUN_LOW := 3.2
const RUN_UP := 3.0
const RUN_DOWN := 2.4
const RUN_TOP := 9.0
const GAIT_HOLD := 0.6
const GAIT_FAR := 0.6
## A walk of more than LONG_WALK_FROM metres goes at least LONG_WALK m/s for a body of size 1 (an errand between
## buildings, about 120 steps a minute; 1.6 m/s before DECISIONS 261, about 140), and that times the square root of its
## size for another (a bigger body's legs swing slower: Genesis, size 1.27, at 1.58 m/s and about 107 steps a minute).
const LONG_WALK := 1.4
const LONG_WALK_FROM := 14.0
## A hurry for a body that doesn't jog (scripts/contractor.gd jogs(): Genesis in its long coat): a brisk walk, BRISK_WALK
## m/s at size 1 (and the square root of its size times that), in the arms-down Walk_Formal clip.
const BRISK_WALK := 1.6
## Speeding up and slowing down at a walk (m/s²): from a standstill to a stroll in about half a second, through the
## slowest paces quickly (where no stride fits the ground), and a stop over about half a metre. Running, quicker.
const ACCEL := 2.2
const BRAKE := 1.9
const RUN_ACCEL := 6.0
## Slowing from a jog (m/s²): a runner eases off over a few strides rather than plant its feet (DECISIONS 181).
const RUN_BRAKE := 1.8
## How hard a body leans into a curve (m/s², v² / r): the pace it takes an arc of radius r at.
const CURVE_LEAN := 0.9
## Turning while it walks: its heading turns at most as fast as an arc of TURN_RADIUS metres at its pace allows (plus a
## little, so a slow walk can still turn), and never faster than TURN_TOP (rad/s); its heading eases into the turn.
const TURN_RADIUS := 0.55
const TURN_TOP := 3.0
## How quickly its turning eases in and out while it walks (rad/s²); it turns no faster than it can still ease out of
## the turn in time at a little less than that (ω² = 2 α θ), so a turn ends without swinging past and back (a wobble).
const TURN_EASE_WALK := 18.0
const TURN_SETTLE := TURN_EASE_WALK * 0.8
## Turning on the spot (rad/s at most, eased in and out over TURN_EASE seconds), the feet stepping round.
const TURN_STAND := 2.0
const TURN_HURRIED := 4.2
const TURN_EASE := 0.25
## Setting off toward something more than this far round (radians) from where it faces, it turns on the spot first, to
## within TURN_GO of the way.
const TURN_FIRST := 1.75
const TURN_GO := 0.45
## Walking into a turn sharper than TURN_FIRST but not doubling back (TURN_BACK), it goes on round it at HAIRPIN_PACE.
const TURN_BACK := 2.5
const HAIRPIN_PACE := 0.5
const CRAWL_MOST := 1.2
var _crawl := 0.0
var _crawl_corner := -1
## Whether there is floor to crawl round this corner on (-1 not looked yet, 0 no, 1 yes).
var _crawl_room := -1

## Room to round a hairpin at a crawl: floor half a metre ahead and half a metre to the side it turns to (a junction of
## boardwalks has it; the end of a stair's landing, against its wall, does not, and there it turns on the spot).
func crawl_room(off: float) -> bool:
	if _crawl_room < 0:
		var map := navigation_map()
		var here := mover.global_position
		var ahead := Vector3(sin(yaw), 0.0, cos(yaw))
		var side := Vector3(sin(yaw + signf(off) * PI * 0.5), 0.0, cos(yaw + signf(off) * PI * 0.5))
		_crawl_room = 1 if map_ready(map) and _on_mesh(map, here + ahead * 0.5) and _on_mesh(map, here + side * 0.5) \
			and _on_mesh(map, here + (ahead + side).normalized() * 0.6) and way_round() < TURN_BACK else 0
	return _crawl_room == 1

## How far round (radians) the path turns, all told, from the way it faces over its next two and a half metres: a
## stair's landing doubles back over two or three corners close together, each under a hairpin.
func way_round() -> float:
	var before := Vector3(sin(yaw), 0.0, cos(yaw))
	var at := flat(mover.global_position)
	var total := 0.0
	var left := 2.5
	for index in range(corner, path.size()):
		var leg := flat(path[index]) - at
		if leg.length() < 0.05:
			continue
		total += before.signed_angle_to(leg.normalized(), Vector3.UP)
		before = leg.normalized()
		left -= leg.length()
		at = flat(path[index])
		if left <= 0.0:
			break
	return absf(total)

## The point it heads for: this far ahead along the path (metres), and this many seconds of its pace further.
const LOOK_AHEAD := 0.55
const LOOK_AHEAD_TIME := 0.4
## How far a path's corner is moved off the edge it turns round (pad_corners()).
const CORNER_ROOM := 0.22
const CORNER_ROOMS: Array[float] = [0.5, 0.36, CORNER_ROOM]
const PADDED_CORNERS := 6
## Within this far of its path's line (metres) a body needs no check that it is on the floor: the path's legs keep
## their radius off every edge (a corner set out from one edge can bring its legs nearer another, so not by much).
const LEG_MARGIN := 0.12
## Within this far (in plan) of the mesh a step counts as on it: where two of its polygons meet, the nearest point the
## map gives can be a few millimetres off the step, and a body was put back for it (a hitch in mid-stride).
const ON_MESH := 0.03
## How far (m) the mesh may lie above or below a straight line between two points on it and still count as that line's
## level (a stair's ramp is straight; a plinth's side is a step of a third of a metre).
const LEVEL_SLACK := 0.25
## The fastest a corner of `bend` radians is taken is CORNER_ARC / bend (m/s): a right angle at about a brisk walk.
const CORNER_ARC := 2.6
## A corner turning further than this (radians, about 100 degrees) is walked to, not cut.
const HAIRPIN := 1.75
## A flight's end (a corner where a leg at least FLIGHT_LEG long and steeper than FLIGHT_SLOPE ends or begins, and the
## way turns) is walked to, not cut: a stair's walkable strip is a few centimetres wide (the mesh keeps a body's radius
## off its rails), so cutting toward a landing pressed the body against its side and turned it back, a heading that
## swung out and back at every landing (DECISIONS 183).
const FLIGHT_SLOPE := 0.3
const FLIGHT_LEG := 1.0
## Its pace at a corner of the path ahead, by how sharp it is: a slight one is taken at full pace, a right angle at about
## two thirds, a hairpin at a slow walk.
const CORNER_SLOWEST := 0.45
## On stairs a walking body takes one tread a step (DECISIONS 261): STAIR_TREAD metres (the cliff stair's; scripts/
## contractor.gd shortens the clip's step to the same) at STAIR_STEPS steps a second, on a slope as steep as the cliff
## stair's (about 34 degrees), and a share of the way there on a gentler one. In a hurry (Genesis coming to find you) it
## takes them two at a time at STAIR_HURRIED steps a second, or a find from the cliff house would take a minute and a
## half on the stair alone. Before, a walk on stairs went at STAIR_PACE of its pace with the walk's step of about three
## treads; a body running (following you at a run, a jog) still does, since nothing climbing a tread a step keeps up.
const STAIR_TREAD := 0.26
const STAIR_STEPS := 1.75
const STAIR_HURRIED := 2.0
const STAIR_PACE := 0.72
## Easing onto the floor: a change of at most STEP_SNAP metres in a frame is taken as it comes (a slope, a stair's
## ramp); a larger one (a step's edge) is eased at STEP_EASE metres a second going up and STEP_DROP going down. The
## navigation mesh follows rough rock only roughly (its detail is coarse, to keep its polygons few: scripts/nordic/
## navigation.gd), as much as most of a metre off over a crest between its samples, so the floor under the body is found
## from a little over a metre above the mesh down; a floor more than FLOOR_TRUST over the mesh is not trusted (walkers
## keep their radius off furniture and rails, so that would be a table's top): it stands at the mesh's height there.
const STEP_SNAP := 0.035
const STEP_EASE := 1.6
const STEP_DROP := 3.0
const FLOOR_TRUST := 1.0
## Held back by someone this long (seconds), it goes on past them slowly.
const PUSH_THROUGH := 1.1
## Doorways (`thresholds`) are crossed square on, from this far before to this far after.
const THRESHOLD_LEAD := 0.75
var walk_speed := 1.25
## A hurry's pace (go_to(..., true)): a jog (5 m/s, a sprint, before DECISIONS 261), or for a body that doesn't jog a
## brisk walk, BRISK_WALK for its size, so what its owner reckons from it (scripts/finds.gd: how long a way takes) is
## the pace it really goes at.
var run_speed := 3.3:
	get:
		return run_speed if jogs() else BRISK_WALK * sqrt(body_size())
var radius := 0.3
## What the body does while it stands (a contractor.gd activity). The owner sets it; the walker keeps it.
var rest_activity := "idle"
## Standing, it steps aside when someone walks straight into it: when they are within `yield_reach` metres
## plus `yield_lead` seconds of their pace (a companion makes way early; someone you walk up to, only late).
var yields := true
var yield_reach := 1.0
var yield_lead := 0.6
## Floor height under a point: the colliders' floor under it, found from the navigation mesh's height there (an owner
## may give another).
var ground: Callable
var lost_distance := 28.0

var mover: Node3D
var body: Node3D

enum Mode { STILL, GO, FOLLOW }
var mode := Mode.STILL
var destination := Vector3.ZERO
var on_arrive := Callable()
var hurry := false
## After the walkable path ends, go on in a straight line to the exact destination (e.g. up onto a plinth).
var exact := false
## Points a go_via walk passes on its way (a footpath's line).
var via := PackedVector3Array()
## The way to be facing on arrival (radians, as face_yaw), or NAN.
var arrive_yaw := NAN
var leader: Node3D
var follow_distance := 2.0
## Which side of the leader to keep: +1 its right, -1 its left (it changes sides rather than walk round).
var follow_side := 1.0
var is_lost := false
## At its spot while the leader stands: it stays put, even if the leader turns round to look at it.
var settled := false
var path := PackedVector3Array()
var corner := 0
var path_goal := Vector3.INF
## The pace it moves at (m/s, along the ground), its velocity, and the way it faces (radians, +Z at 0).
var speed := 0.0
var velocity := Vector3.ZERO
var yaw := 0.0
var target_yaw := NAN
## How fast its heading is turning now (rad/s): eased, so a turn starts and ends softly.
var turn_rate := 0.0
## Turning on the spot before it sets off (the way it means to go).
var turning_first := false
var running := false
var retry := 0.0
var repath_clock := 0.0
var progress_clock := 0.0
var progress_from := Vector3.ZERO
var stuck := 0
var waiting := 0.0
var step_aside := Vector3.ZERO
var step_clock := 0.0
## The slope it walks on (rise over run, smoothed) and the height it last stood at.
var slope := 0.0
## How much of a step up it is still easing onto (metres): the body's legs climb it (scripts/characters/climb_gait.gd).
var step_rise := 0.0
## The slope as a stair's (smoothed like `slope`, but a step's edge eased onto does not count): stairs underfoot.
var stair_slope := 0.0
var _floor_y := NAN
## Its avoidance agent on the navigation server, and the velocity the avoidance last allowed (frames since).
var _agent := RID()
var _safe := Vector3.ZERO
var _safe_age := 99
var _repath := false

## Every walker, and the other things walkers keep clear of: {node, radius, last, velocity, agent}.
static var everyone: Array = []
static var watched: Array = []
static var watched_frame := -1
## map_ready()'s answer this frame, for this map.
static var ready_frame := -1
static var ready_map := RID()
static var ready_answer := false
## Doorways walkers cross square on: [{"at": centre on the floor, "across": unit vector through the doorway (either
## way), "half": half its width}]. scripts/world.gd fills it in the Nordic world from the pavilions' entrances.
static var thresholds: Array = []
## Colliders the floor ray passes through (the player's capsule).
static var ground_exclude: Array[RID] = []

## Keeps walkers clear of a node that is not a walker (the player, a wanderer) until it is freed.
static func watch(node: Node3D, node_radius: float) -> void:
	for entry in watched:
		if entry["node"] == node:
			return
	var agent := RID()
	if node.is_inside_tree():
		agent = NavigationServer3D.agent_create()
		NavigationServer3D.agent_set_map(agent, node.get_world_3d().navigation_map)
		NavigationServer3D.agent_set_avoidance_enabled(agent, true)
		NavigationServer3D.agent_set_radius(agent, node_radius)
		NavigationServer3D.agent_set_height(agent, 1.8)
		NavigationServer3D.agent_set_max_speed(agent, 8.0)
		# Others make way for it; it is never steered by them.
		NavigationServer3D.agent_set_avoidance_priority(agent, 1.0)
		NavigationServer3D.agent_set_position(agent, node.global_position)
	if node is CollisionObject3D:
		ground_exclude.append((node as CollisionObject3D).get_rid())
	watched.append({"node": node, "radius": node_radius, "last": node.global_position, "velocity": Vector3.ZERO, "agent": agent})

func _init() -> void:
	ground = _floor_at

## The floor under `at`: the colliders' floor found from the navigation mesh's height there (within FLOOR_TRUST of
## it), or the mesh's height itself.
func _floor_at(at: Vector3) -> float:
	var map := navigation_map()
	if not map.is_valid() or not map_ready(map):
		return at.y
	var mesh_y := mesh_under(map, at, 0.5, 1.0, 2.5).y
	if mover == null or not mover.is_inside_tree():
		return mesh_y
	var from := Vector3(at.x, mesh_y + FLOOR_TRUST + 0.05, at.z)
	var query := PhysicsRayQueryParameters3D.create(from, Vector3(at.x, mesh_y - 0.8, at.z))
	query.exclude = ground_exclude
	var space := mover.get_world_3d().direct_space_state
	var hit := space.intersect_ray(query)
	# A boardwalk's collider slopes out past the boards onto the rock (so the player can step on from beside it,
	# scripts/nordic/boardwalks.gd): a body walks on the rock there, and steps up at the boards' edge.
	if not hit.is_empty() and not over_boards(hit["collider"], hit["position"]):
		query.exclude = ground_exclude + [(hit["collider"] as CollisionObject3D).get_rid()]
		var under := space.intersect_ray(query)
		if not under.is_empty():
			hit = under
	if hit.is_empty() or hit["position"].y - mesh_y > FLOOR_TRUST or mesh_y - hit["position"].y > 0.6:
		return mesh_y
	return hit["position"].y

## Whether `point` on `collider` is over drawn floor: always, except on a boardwalk's chamfered slab
## (Mesher.slab_collider: its hull's points come in pairs, the drawn top's corner and that corner spread out and down),
## where only over the boards themselves. The tops are found once per slab.
static var _tops := {}
static func over_boards(collider: Object, point: Vector3) -> bool:
	var body := collider as StaticBody3D
	if body == null or not body.is_inside_tree() or not str(body.get_path()).contains("/Boardwalks/"):
		return true
	var label := String(body.name)
	if not (label.begins_with("Walk") or label.begins_with("Landing") or label.begins_with("Joint")):
		return true
	var id := body.get_instance_id()
	if not _tops.has(id):
		var top := PackedVector2Array()
		var shape := body.get_child(0) as CollisionShape3D if body.get_child_count() > 0 else null
		var hull := shape.shape as ConvexPolygonShape3D if shape else null
		if hull != null and hull.points.size() >= 6 and hull.points.size() % 2 == 0:
			var xform := shape.global_transform
			for k in range(0, hull.points.size(), 2):
				var p: Vector3 = xform * hull.points[k]
				top.append(Vector2(p.x, p.z))
		_tops[id] = top
	var polygon: PackedVector2Array = _tops[id]
	return polygon.size() < 3 or Geometry2D.is_point_in_polygon(Vector2(point.x, point.z), polygon)

## The walkable mesh straight over or under `at`: where a vertical line from `up` metres over it to `down` under it
## meets the mesh (the nearest level to it where floors are stacked, as a deck over the rock), else the mesh's point
## nearest a longer line (`reach` either way), at its edge when `at` is off it.
static func mesh_under(map: RID, at: Vector3, up: float, down: float, reach: float) -> Vector3:
	var hit := NavigationServer3D.map_get_closest_point_to_segment(map, at + Vector3(0, up, 0), at - Vector3(0, down, 0), true)
	if hit != Vector3.ZERO and Vector2(hit.x - at.x, hit.z - at.z).length() < 0.01:
		return hit
	return NavigationServer3D.map_get_closest_point_to_segment(map, at + Vector3(0, reach, 0), at - Vector3(0, reach, 0))

func _ready() -> void:
	if mover == null:
		mover = get_parent() as Node3D
	if mover:
		mover.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
		yaw = mover.global_rotation.y
	everyone.append(self)
	if mover and mover.is_inside_tree():
		_make_agent()
		NavigationServer3D.map_changed.connect(_on_map_changed)

func _exit_tree() -> void:
	everyone.erase(self)
	if _agent.is_valid():
		NavigationServer3D.free_rid(_agent)
		_agent = RID()
	if everyone.is_empty():
		# The last walker gone (the world closing or reloading): the watched nodes' agents go too.
		for entry in watched:
			if (entry["agent"] as RID).is_valid():
				NavigationServer3D.free_rid(entry["agent"])
		watched.clear()
		ground_exclude.clear()
	if NavigationServer3D.map_changed.is_connected(_on_map_changed):
		NavigationServer3D.map_changed.disconnect(_on_map_changed)

func _make_agent() -> void:
	_agent = NavigationServer3D.agent_create()
	NavigationServer3D.agent_set_map(_agent, navigation_map())
	NavigationServer3D.agent_set_avoidance_enabled(_agent, true)
	NavigationServer3D.agent_set_radius(_agent, radius + 0.08)
	NavigationServer3D.agent_set_height(_agent, 1.8)
	NavigationServer3D.agent_set_max_speed(_agent, RUN_TOP)
	NavigationServer3D.agent_set_neighbor_distance(_agent, 5.0)
	NavigationServer3D.agent_set_max_neighbors(_agent, 8)
	NavigationServer3D.agent_set_time_horizon_agents(_agent, 1.6)
	NavigationServer3D.agent_set_time_horizon_obstacles(_agent, 0.5)
	NavigationServer3D.agent_set_avoidance_priority(_agent, 0.5)
	NavigationServer3D.agent_set_position(_agent, mover.global_position)
	NavigationServer3D.agent_set_avoidance_callback(_agent, _on_safe_velocity)

func _on_safe_velocity(safe: Vector3) -> void:
	_safe = flat(safe)
	_safe_age = 0

func _on_map_changed(map: RID) -> void:
	if mover and mover.is_inside_tree() and map == navigation_map() and mode != Mode.STILL:
		_repath = true

# ---- the API ---------------------------------------------------------------------------------------------------

## Walks to `point` (runs, with `run`) and calls `done(reached)` at the end; false if it is stopped, sent
## elsewhere or cannot get there. With `onto`, the last steps go straight to `point` itself, off the
## walkable mesh if need be (onto a plinth); otherwise it stops on the walkable point nearest it. With `facing`
## (radians, as face_yaw), it comes in along that way where there is room, so it arrives facing it.
func go_to(point: Vector3, done: Callable = Callable(), run: bool = false, onto: bool = false, facing: float = NAN) -> void:
	cancel()
	via = PackedVector3Array()
	mode = Mode.GO
	destination = point
	on_arrive = done
	hurry = run
	exact = onto
	arrive_yaw = facing
	target_yaw = NAN
	stuck = 0
	request_path(point)

## As go_to (with no callback) toward a goal that moves (someone it walks up to, asked again every second as they move):
## while the goal has moved less than `slack` metres since it was asked, and the pace is the same, the walk goes on as it
## is instead of starting over, so it keeps its line and its pace.
func walk_toward(point: Vector3, run: bool = false, slack: float = 0.5) -> void:
	if mode == Mode.GO and not on_arrive.is_valid() and hurry == run and via.is_empty() and not exact \
			and (not path.is_empty() or retry > 0.0) and flat(point - destination).length() < slack \
			and absf(point.y - destination.y) < 1.0:
		return
	go_to(point, Callable(), run)

## Comes to a stop soon, eased over the distance its pace needs (as at a walk's end), instead of at once: the walk is cut
## short that far ahead along its path. For an owner that decides where to stop by what it sees (near enough to the one
## it walks up to). Standing or nearly, it stops.
func ease_stop() -> void:
	if mode != Mode.GO or path.is_empty() or corner >= path.size() or speed < 0.25:
		stop()
		return
	var reach := speed * speed / (2.0 * BRAKE * 0.85) + 0.05
	var here := mover.global_position
	var points := PackedVector3Array([here])
	var from := here
	var end := path[path.size() - 1]
	for index in range(corner, path.size()):
		var leg := flat(path[index] - from).length()
		if leg >= reach:
			end = from.lerp(path[index], reach / maxf(leg, 0.001))
			break
		reach -= leg
		from = path[index]
		points.append(from)
	if points[points.size() - 1] != end:
		points.append(end)
	path = points
	corner = 1
	destination = end
	path_goal = end
	arrive_yaw = NAN
	exact = false

## As go_to, by way of `points` in order (the line of a footpath, so a stroll keeps to the path rather than crossing
## the heath), ending at the last of them.
func go_via(points: Array, done: Callable = Callable(), facing: float = NAN) -> void:
	if points.is_empty():
		return
	cancel()
	mode = Mode.GO
	destination = points[points.size() - 1]
	on_arrive = done
	hurry = false
	exact = false
	arrive_yaw = facing
	target_yaw = NAN
	stuck = 0
	via = PackedVector3Array(points.slice(0, points.size() - 1))
	request_path(destination)

## Keeps about `distance` behind `node` (behind where it faces, a little to one side), walking or running
## to stay there and standing when it stands.
func follow(node: Node3D, distance: float = 2.0) -> void:
	cancel()
	mode = Mode.FOLLOW
	leader = node
	follow_distance = distance
	is_lost = false
	settled = false
	arrive_yaw = NAN
	path = PackedVector3Array()
	path_goal = Vector3.INF
	repath_clock = 0.0

## Stands where it is.
func stop() -> void:
	cancel()
	mode = Mode.STILL
	path = PackedVector3Array()
	turning_first = false

## Turns toward `point` (when it stands).
func face(point: Vector3) -> void:
	if mover == null:
		return
	var toward := point - mover.global_position
	if Vector2(toward.x, toward.z).length() > 0.05:
		target_yaw = atan2(toward.x, toward.z)

func face_yaw(value: float) -> void:
	target_yaw = value

## A cut, not a walk: stands on the walkable point nearest `point` now (facing `facing`, if given).
func place(point: Vector3, facing: float = NAN) -> void:
	stop()
	var at := nearest_floor(point)
	at.y = ground.call(at)
	mover.global_position = at
	_floor_y = at.y
	speed = 0.0
	velocity = Vector3.ZERO
	turn_rate = 0.0
	if _agent.is_valid():
		NavigationServer3D.agent_set_position(_agent, at)
		NavigationServer3D.agent_set_velocity_forced(_agent, Vector3.ZERO)
	if not is_nan(facing):
		yaw = facing
		target_yaw = facing
		mover.global_rotation.y = facing

## Takes the body on from where it now stands (facing `facing`), as place() does, but without ending a walk it was
## sent on meanwhile (getting up off a seat: the walk sets off once it stands), whose way is asked again from here.
func settle(point: Vector3, facing: float) -> void:
	# Where it stands, not the mesh's nearest point (a seat's front can be a fifth of a metre off it): a jump there would
	# read as a lurch, and its first steps take it back onto the floor.
	var at := point
	at.y = ground.call(at)
	mover.global_position = at
	_floor_y = at.y
	speed = 0.0
	velocity = Vector3.ZERO
	turn_rate = 0.0
	yaw = facing
	mover.global_rotation.y = facing
	if _agent.is_valid():
		NavigationServer3D.agent_set_position(_agent, at)
		NavigationServer3D.agent_set_velocity_forced(_agent, Vector3.ZERO)
	if mode == Mode.GO:
		request_path(path_goal if path_goal.is_finite() else destination)
	elif mode == Mode.FOLLOW:
		repath_clock = 0.0

func is_moving() -> bool:
	return speed > 0.05 or (mode == Mode.GO and not path.is_empty())

## The walkable point nearest `point`, or `point` itself before the map has synced.
func nearest_floor(point: Vector3) -> Vector3:
	var map := navigation_map()
	if not map_ready(map):
		return point
	var closest := NavigationServer3D.map_get_closest_point(map, point)
	return Vector3(closest.x, point.y, closest.z)

# ---- paths ------------------------------------------------------------------------------------------------------

func navigation_map() -> RID:
	return mover.get_world_3d().navigation_map if mover and mover.is_inside_tree() else RID()

## Whether the map answers queries. Listing regions is not enough: right after the world loads again (a merged change
## coming in, scripts/updates.gd) the map keeps the last world's iteration for a frame, then for about eight physics
## frames has the new region but no polygons, and every query answers the origin. So a query must be answered by one
## of the map's current regions. Asked once a frame.
static func map_ready(map: RID) -> bool:
	var frame := Engine.get_process_frames()
	if frame == ready_frame and map == ready_map:
		return ready_answer
	ready_frame = frame
	ready_map = map
	ready_answer = false
	if map.is_valid() and NavigationServer3D.map_get_iteration_id(map) > 0:
		var regions := NavigationServer3D.map_get_regions(map)
		ready_answer = not regions.is_empty() and regions.has(NavigationServer3D.map_get_closest_point_owner(map, Vector3.ZERO))
	return ready_answer

func request_path(goal: Vector3) -> void:
	path_goal = goal
	path = PackedVector3Array()
	corner = 0
	var map := navigation_map()
	if map_ready(map):
		path = NavigationServer3D.map_get_path(map, mover.global_position, goal, true) if via.is_empty() or mode != Mode.GO \
			else path_via(map, goal)
	if path.is_empty():
		# Not synced yet (just loaded), or nowhere to go: ask again shortly.
		retry = 0.25
		return
	retry = 0.0
	smooth(map)
	# The first corner is where it already stands.
	if flat(path[0] - mover.global_position).length() < 0.05:
		corner = 1
	progress_clock = 0.0
	progress_from = mover.global_position

## The path as it is walked: through doorways, its near corners set out and those it can do without dropped, its sharp
## ones rounded, and brought in along the way it should end facing.
func smooth(map: RID) -> void:
	_pins = PackedVector3Array()
	_leads = PackedVector3Array()
	_landings = PackedVector3Array()
	path = through_doorways(path, map)
	path = pad_corners(path, map)
	path = straighten(path, map)
	path = round_corners(path, map)
	if mode == Mode.GO and not is_nan(arrive_yaw):
		path = approach(path, map)

## A long walk's path smoothed again from where it is (its far corners were left as the map gave them): the map's way
## from the corner it heads for, after the point on its leg it has reached (the map is not asked from where the body
## stands: on a stair's flight it can start a way from the mesh's point nearest the body in space, metres down it).
func refine(map: RID) -> void:
	if via.size() > 0 or corner < 1 or corner >= path.size():
		_unrefined = 0.0
		return
	var a := path[corner - 1]
	var b := path[corner]
	var t := clampf((flat(mover.global_position) - flat(a)).dot(flat(b - a)) / maxf(flat(b - a).length_squared(), 0.0001), 0.0, 1.0)
	var rest := NavigationServer3D.map_get_path(map, b, path_goal, true)
	if rest.is_empty() or flat(rest[0] - b).length() > 0.1:
		_unrefined = 0.0
		return
	var points := PackedVector3Array([a.lerp(b, t)])
	points.append_array(rest)
	path = points
	smooth(map)
	corner = 1

## The path from here through the `via` points still ahead (those before the one nearest here are passed) to `goal`.
func path_via(map: RID, goal: Vector3) -> PackedVector3Array:
	var here := mover.global_position
	var first := 0
	var nearest := INF
	for index in via.size():
		var distance := flat(via[index] - here).length()
		if distance < nearest:
			nearest = distance
			first = index
	if nearest < 1.0:
		first += 1
	var result := PackedVector3Array()
	var from := here
	for index in range(first, via.size() + 1):
		var to: Vector3 = via[index] if index < via.size() else goal
		var leg := NavigationServer3D.map_get_path(map, from, to, true)
		if leg.is_empty():
			return PackedVector3Array()
		if not result.is_empty():
			leg = leg.slice(1)
		result.append_array(leg)
		from = result[result.size() - 1]
	return result

## The path's corners moved off the edges they hug: a path from the navigation server turns at the very edge of the
## walkable mesh (round a wall's or a ledge's end), so a walker rounding it in an arc brushes the edge. Each corner moves
## CORNER_ROOM out from the turn (away from what it turns round), where that is floor.
func pad_corners(points: PackedVector3Array, map: RID) -> PackedVector3Array:
	if points.size() < 3:
		return points
	var result := points.duplicate()
	# The nearest few: a walk asks again before it gets far (a follower every fraction of a second), and each move is a
	# query of the map.
	for index in range(1, mini(points.size() - 1, PADDED_CORNERS + 1)):
		if pinned(points[index]) or near_doorway(points[index]):
			continue  # a doorway's own points (through_doorways()) stay where they are, and its jambs are left alone
		var into := flat(points[index] - points[index - 1])
		var out := flat(points[index + 1] - points[index])
		if into.length() < 0.05 or out.length() < 0.05:
			continue
		var away := into.normalized() - out.normalized()
		if away.length() < 0.15:
			continue
		# As far out as the floor allows, up to the arc's own reach inside the corner (a body heading for the point a metre
		# ahead cuts about a third of a metre inside a right angle): rounding it then stays on the floor instead of
		# pressing on the edge and being turned back onto its line.
		for room in CORNER_ROOMS:
			var moved := points[index] + away.normalized() * room
			var under := mesh_under(map, moved, 0.4, 0.4, 0.4)
			if flat(under - moved).length() < 0.02 and absf(under.y - points[index].y) < 0.3 \
					and (room <= CORNER_ROOM or (floor_line(map, result[index - 1], under) and floor_line(map, under, points[index + 1]))):
				result[index] = under
				break
	return result

## The path's near corners with those it can do without taken out: where the floor runs straight from one corner to one
## two or three further on, the ones between go. Round furniture and through a doorway the mesh's path turns every
## half metre or so, left and right, and a body following each turn swayed side to side (a slalom of half a radian a
## stride); a person walks the straight line. Only the first PADDED_CORNERS corners (a walk asks again before it gets
## further), each line looked at every 0.15 m.
func straighten(points: PackedVector3Array, map: RID) -> PackedVector3Array:
	_unrefined = 0.0
	if points.size() < 3:
		return points
	var result := PackedVector3Array([points[0]])
	var index := 0
	var last := mini(points.size() - 1, PADDED_CORNERS + 2)
	while index < last:
		var next := index + 1
		for skip in range(mini(index + 4, last), index + 1, -1):
			# Never past a doorway's own points: the line it would take instead could clip the doorway's jamb.
			var over_pin := false
			for between in range(index + 1, skip):
				over_pin = over_pin or pinned(points[between])
			if not over_pin and absf(points[skip].y - points[index].y) < 0.6 and floor_line(map, points[index], points[skip]):
				next = skip
				break
		result.append(points[next])
		index = next
	for rest in range(last + 1, points.size()):
		result.append(points[rest])
		_unrefined += flat(points[rest] - points[rest - 1]).length()
	return result

## How much of the path (metres, at its end) is beyond the corners set out, straightened and rounded: a long walk asks for
## its way again from where it is before it gets there (steer_go()), so its far corners are smoothed too.
var _unrefined := 0.0
var _unpress := 0.0
## A doorway's points (through_doorways()): the other smoothings leave them where they are.
var _pins := PackedVector3Array()

## The points before and after a doorway that hold its way through (through_doorways()): kept, but their corners may be
## rounded.
var _leads := PackedVector3Array()

## Whether `point` is one of a doorway's points: never set out or straightened away; `rounding` also its leads.
func pinned(point: Vector3, leads: bool = true) -> bool:
	for pin in _pins:
		if pin.distance_squared_to(point) < 0.0001:
			return true
	if leads:
		for pin in _leads:
			if pin.distance_squared_to(point) < 0.0001:
				return true
	return false

## The path's sharp corners (ROUND_FROM and more, short of doubling back) walked as arcs: each replaced by points on a
## circle of the widest radius in ROUND_RADII whose arc lies on the floor and fits the legs either side. Followed by the
## point ahead, an arc is walked round at an even, slower pace (corner_pace() reads its curve), instead of the body
## walking to a hairpin, braking and turning on the spot (a stair's landing, a junction of boardwalks) or swinging
## wide and back.
const ROUND_FROM := 1.0
const ROUND_MOST := 2.75
const ROUND_RADII: Array[float] = [0.9, 0.65, 0.45, 0.32]
const ARC_INSIDE := 0.25
const ROUNDED_CORNERS := 40
func round_corners(points: PackedVector3Array, map: RID) -> PackedVector3Array:
	if points.size() < 3:
		return points
	var result := PackedVector3Array([points[0]])
	# A walk's whole path (it is asked for once; a sharp corner far along it, at the foot of a long stair, is rounded too),
	# a follower's near corners (it asks again every fraction of a second).
	var last := mini(points.size() - 2, ROUNDED_CORNERS if mode == Mode.GO else PADDED_CORNERS + 2)
	var rounded_before := true
	var index := 0
	while index < points.size() - 2:
		index += 1
		var c := points[index]
		var prev := result[result.size() - 1]
		var next := points[index + 1]
		var into := flat(c - prev)
		var out := flat(next - c)
		var bend := into.angle_to(out) if into.length() > 0.1 and out.length() > 0.1 else 0.0
		# A turn at a stair's flight (onto it, off it, across a landing between two): the mesh's way zigzags over a few
		# corners there (to the landing's back and across), each too slight or too close to the next to round alone, and
		# an arc's ends would lie on the flight's slope; walked as one curve that leaves and joins the flight along it.
		if index <= last and bend > 0.2 and not pinned(c, false):
			var flight_in := is_flight(prev, c)
			var j := -1
			for k in range(index, mini(index + (4 if flight_in else 3), points.size() - 2) + 1):
				if is_flight(points[k], points[k + 1]):
					j = k
					break
			if j < 0 and flight_in:
				j = index
			if j >= 0:
				var room := into.length() * (0.9 if rounded_before or index == 1 else 0.48)
				var landing := round_landing(map, prev, points.slice(index, j + 1), points[j + 1], room)
				if not landing.is_empty():
					result.append_array(landing)
					_landings.append_array(landing)
					rounded_before = true
					index = j
					continue
		if index > last or pinned(c, false) or bend < ROUND_FROM or bend > ROUND_MOST:
			result.append(c)
			rounded_before = false
			continue
		var u := into.normalized()
		var w := out.normalized()
		var inward := (w - u * w.dot(u)).normalized()
		var tan_half := tan(bend * 0.5)
		# The leg in is this corner's alone when the corner before was rounded (its arc ends on it) or is the start; the
		# leg out is shared with the next corner unless that is the end.
		var room_in := into.length() * (0.9 if rounded_before or index == 1 else 0.48)
		var room_out := out.length() * (0.9 if index == points.size() - 2 else 0.75)
		var arc := PackedVector3Array()
		for radius in ROUND_RADII:
			var t := radius * tan_half
			if t > room_in or t > room_out:
				continue
			var p1 := c.lerp(prev, t / into.length())
			var p2 := c.lerp(next, t / out.length())
			var centre := flat(p1) + inward * radius
			var from := flat(p1) - centre
			var turn_sign := signf(u.cross(w).y)
			var count := maxi(2, int(ceil(bend / 0.3)))
			var candidate := PackedVector3Array()
			var fits := true
			for k in count + 1:
				var share := float(k) / count
				var at := centre + from.rotated(Vector3.UP, turn_sign * bend * share)
				var height := lerpf(p1.y, p2.y, share)
				var on := mesh_under(map, Vector3(at.x, height, at.z), 0.4, 0.4, 0.4)
				if flat(on - at).length() > 0.02 or absf(on.y - height) > 0.35:
					fits = false
					break
				if k > 0 and not _on_level(map, (candidate[k - 1] + on) * 0.5):
					fits = false
					break
				# Room inside it too: a body heading for the point ahead cuts a little inside an arc.
				var inside := on + (centre - flat(on)).normalized() * ARC_INSIDE
				if k > 0 and k < count and not _on_level(map, Vector3(inside.x, on.y, inside.z)):
					fits = false
					break
				candidate.append(on)
			if fits:
				arc = candidate
				break
		if arc.is_empty() and index + 2 < points.size():
			# Two corners close together turning the same way (a U-turn at the foot of a stair, round a wall's end): walked
			# as one curve from the leg before the first to the leg after the second.
			arc = round_pair(map, prev, c, points[index + 1], points[index + 2], room_in)
			if not arc.is_empty():
				result.append_array(arc)
				rounded_before = true
				index += 1
				continue
		if arc.is_empty():
			result.append(c)
			rounded_before = false
		else:
			result.append_array(arc)
			rounded_before = true
	result.append(points[points.size() - 1])
	return result

## Whether the leg from `a` to `b` is a stair's flight: FLIGHT_LEG long and more, steeper than FLIGHT_SLOPE.
static func is_flight(a: Vector3, b: Vector3) -> bool:
	var run := flat(b - a).length()
	return run >= FLIGHT_LEG and absf(b.y - a.y) > run * FLIGHT_SLOPE

## A turn at a flight as one curve (round_corners()): `mids`, the corners from where the leg from `a` ends to where the
## leg to `d` begins (one to five, within LANDING_SPAN of each other, on one level), turning the same way, together by
## more than ROUND_FROM, with a flight (is_flight()) on at least one side. The curve is a cubic one from the flight's end
## (or a point on the level leg up to `room_in` back from the first corner) to the next flight's foot (or a point on the
## level leg on), leaving and joining each leg along it, sampled every fifth of a metre, where all of it lies on that
## level of the mesh; else empty. A body heading down a flight for a point beyond its foot pressed against the flight's
## side and was turned back (DECISIONS 183).
const LANDING_SPAN := 2.5
## Round a turn at a flight the point ahead goes no further round than this (radians): heading().
const LANDING_LOOK := 0.6
## No tighter than this (m): a curve tighter than a body can walk round (a U-turn at the foot of the lodge's steps, back
## along their side) is left to the arcs, and it is walked to and turned at.
const LANDING_RADIUS := 0.3
func round_landing(map: RID, a: Vector3, mids: PackedVector3Array, d: Vector3, room_in: float) -> PackedVector3Array:
	var first := mids[0]
	var last := mids[mids.size() - 1]
	var flight_in := is_flight(a, first)
	var flight_out := is_flight(last, d)
	if not flight_in and not flight_out:
		return PackedVector3Array()
	var span := 0.0
	var turned := 0.0
	var way := flat(first - a)
	for k in range(1, mids.size() + 1):
		var to := mids[k] if k < mids.size() else d
		var leg := flat(to - mids[k - 1])
		if leg.length() < 0.02:
			continue
		if pinned(mids[k - 1], false) or absf(mids[k - 1].y - first.y) > LEVEL_SLACK:
			return PackedVector3Array()
		var angle := way.signed_angle_to(leg, Vector3.UP)
		if turned != 0.0 and absf(angle) > 0.05 and signf(angle) != signf(turned):
			return PackedVector3Array()
		turned += angle
		if k < mids.size():
			span += leg.length()
		way = leg
	if span > LANDING_SPAN or absf(turned) < ROUND_FROM or absf(turned) > 3.6:
		return PackedVector3Array()
	var u := flat(first - a).normalized()
	var w := flat(d - last).normalized()
	for reach: float in [0.9, 0.65, 0.45]:
		var p1 := first
		var p2 := last
		if not flight_in:
			var back := minf(reach, room_in)
			if back < 0.25:
				continue
			p1 = first.lerp(a, back / flat(first - a).length())
		if not flight_out:
			var on := minf(reach, flat(d - last).length() * 0.75)
			if on < 0.25:
				continue
			p2 = last.lerp(d, on / flat(d - last).length())
		var gap := flat(p2 - p1).length()
		for share: float in [0.6, 0.45, 0.32, 0.2]:
			var handle := maxf(gap, 0.6) * share
			var q1 := p1 + u * handle
			var q2 := p2 - w * handle
			var count := maxi(4, int(ceil((gap + handle) / 0.2)))
			var curve := PackedVector3Array()
			var fits := true
			for k in count + 1:
				var t := float(k) / count
				var at := p1 * pow(1.0 - t, 3) + q1 * 3.0 * pow(1.0 - t, 2) * t + q2 * 3.0 * (1.0 - t) * t * t + p2 * pow(t, 3)
				var height := lerpf(p1.y, p2.y, t)
				var on_mesh := mesh_under(map, Vector3(at.x, height, at.z), 0.4, 0.4, 0.4)
				if flat(on_mesh - at).length() > 0.02 or absf(on_mesh.y - height) > LEVEL_SLACK:
					fits = false
					break
				if k > 0 and not _on_level(map, (curve[k - 1] + on_mesh) * 0.5):
					fits = false
					break
				curve.append(on_mesh)
			if fits and _tightest(curve) >= LANDING_RADIUS:
				return curve
		if flight_in and flight_out:
			break
	return PackedVector3Array()

## The tightest radius (m) a line of points turns at, from each point's turn and the legs either side.
static func _tightest(points: PackedVector3Array) -> float:
	var tightest := INF
	for k in range(1, points.size() - 1):
		var a := flat(points[k] - points[k - 1])
		var b := flat(points[k + 1] - points[k])
		var angle := a.angle_to(b) if a.length() > 0.005 and b.length() > 0.005 else 0.0
		if angle > 0.01:
			tightest = minf(tightest, (a.length() + b.length()) * 0.5 / angle)
	return tightest

## The points of the turns at flights (round_landing()) in the path.
var _landings := PackedVector3Array()

## Whether `point` is on a turn at a flight (round_landing()).
func on_landing(point: Vector3) -> bool:
	for at in _landings:
		if at.distance_squared_to(point) < 0.0001:
			return true
	return false

## One curve for two corners `b` and `c` close together (under a metre and a half apart) that turn the same way, together
## up to about a U-turn: a cubic curve from a point on the leg from `a` (at most `room_in` back from `b`) to one on the leg
## to `d`, leaving and joining each leg along it, sampled every quarter metre or so, where all of it lies on the floor
## with room inside it; else empty.
func round_pair(map: RID, a: Vector3, b: Vector3, c: Vector3, d: Vector3, room_in: float) -> PackedVector3Array:
	var into := flat(b - a)
	var mid := flat(c - b)
	var out := flat(d - c)
	if into.length() < 0.1 or mid.length() < 0.05 or mid.length() > 1.5 or out.length() < 0.1 or pinned(b, false) or pinned(c, false):
		return PackedVector3Array()
	var first := into.signed_angle_to(mid, Vector3.UP)
	var second := mid.signed_angle_to(out, Vector3.UP)
	if signf(first) != signf(second) or absf(first + second) < ROUND_FROM or absf(first + second) > 3.8:
		return PackedVector3Array()
	var u := into.normalized()
	var w := out.normalized()
	for reach: float in [0.9, 0.65, 0.45]:
		var back := minf(reach, room_in)
		var on := minf(reach, out.length() * 0.75)
		if back < 0.25 or on < 0.25:
			continue
		var p1 := b.lerp(a, back / into.length())
		var p2 := c.lerp(d, on / out.length())
		var handle := maxf(flat(p2 - p1).length(), 0.6) * 0.6
		var q1 := p1 + u * handle
		var q2 := p2 - w * handle
		var count := maxi(4, int(ceil((back + mid.length() + on) / 0.25)))
		var curve := PackedVector3Array()
		var fits := true
		for k in count + 1:
			var t := float(k) / count
			var at := p1 * pow(1.0 - t, 3) + q1 * 3.0 * pow(1.0 - t, 2) * t + q2 * 3.0 * (1.0 - t) * t * t + p2 * pow(t, 3)
			var height := lerpf(p1.y, p2.y, t)
			var on_mesh := mesh_under(map, Vector3(at.x, height, at.z), 0.4, 0.4, 0.4)
			if flat(on_mesh - at).length() > 0.02 or absf(on_mesh.y - height) > 0.35:
				fits = false
				break
			if k > 0 and not _on_level(map, (curve[k - 1] + on_mesh) * 0.5):
				fits = false
				break
			curve.append(on_mesh)
		if fits:
			return curve
	return PackedVector3Array()

## Whether the straight line from `a` to `b` (in plan, at most 6 m of it) lies on the walkable mesh all along, looked at
## every 0.15 m (a quarter metre missed a table leg's corner).
static func floor_line(map: RID, a: Vector3, b: Vector3) -> bool:
	var length := flat(b - a).length()
	if length > 6.0:
		return false
	var count := int(ceil(length / 0.15))
	for k in range(1, count):
		var at := a.lerp(b, float(k) / count)
		if not _on_level(map, at):
			return false
	return true

static func _on_mesh(map: RID, at: Vector3) -> bool:
	var under := mesh_under(map, at, 0.4, 0.4, 0.4)
	return flat(under - at).length() < 0.02

## As _on_mesh(), and the mesh there at about `at`'s height: a line between two points of a path on the same level, not
## one that drops to the floor beside a raised deck or plinth and would climb its side (DECISIONS 181).
static func _on_level(map: RID, at: Vector3) -> bool:
	var under := mesh_under(map, at, 0.4, 0.4, 0.4)
	return flat(under - at).length() < 0.02 and absf(under.y - at.y) < LEVEL_SLACK

## The path through each doorway it passes (DECISIONS 181), straight along the doorway's throat (throat(): the narrow
## part of the walkable mesh there, which is a little way in from the door's marker and not always on its middle) where
## the path crosses it, kept a little in from its sides, instead of hugging a jamb as the mesh's own path does where it
## turns: its corners within the doorway (and DOOR_ZONE either side) taken out, the throat's two ends put in, and where the way in or out comes at it from the side
## by more than DOOR_STRAIGHT, a point THRESHOLD_LEAD before or after on its line, so the turn into it and out of it is
## made outside the doorway; crossing it on a slant (turning in one way and out the other) none, so as not to make the
## two turns an S. Square through and turning one way after, it walks a curve. Its points are
## pinned: the other smoothings leave them be, and the corners near a doorway are not set out toward its jambs.
const DOOR_ZONE := 0.6
const DOOR_STRAIGHT := 0.35
func through_doorways(points: PackedVector3Array, map: RID) -> PackedVector3Array:
	if thresholds.is_empty() or points.size() < 2:
		return points
	var result := points
	for door_index in thresholds.size():
		var door: Dictionary = thresholds[door_index]
		var neck := throat(map, door_index)
		if neck.is_empty():
			continue
		var start: Vector3 = neck["start"]
		var end: Vector3 = neck["end"]
		var middle := (start + end) * 0.5
		var across := flat(end - start).normalized() if flat(end - start).length() > 0.05 else (door["across"] as Vector3)
		var side := Vector3(-across.z, 0.0, across.x)
		var reach := float(neck["width"]) * 0.5 + 0.4
		var depth := flat(end - start).length() * 0.5 + DOOR_ZONE
		for index in range(1, result.size()):
			var a := result[index - 1]
			var b := result[index]
			var gate_a := middle - side * reach
			var gate_b := middle + side * reach
			var crossing = Geometry2D.segment_intersects_segment(Vector2(a.x, a.z), Vector2(b.x, b.z),
				Vector2(gate_a.x, gate_a.z), Vector2(gate_b.x, gate_b.z))
			if crossing == null or absf(((a + b) * 0.5).y - middle.y) > 1.2:
				continue
			var forward := flat(b - a).dot(across) > 0.0
			var way := across if forward else -across
			# The corners within the doorway go: from the last one before it to the first one after.
			var first := index - 1
			while first > 0 and _in_throat(result[first], middle, across, side, depth, reach):
				first -= 1
			var last := index
			while last < result.size() - 1 and _in_throat(result[last], middle, across, side, depth, reach):
				last += 1
			var from := result[first]
			var to := result[last]
			# Through the throat where the path itself crosses it, kept a little in from its sides (moving a walk that
			# already goes through to the middle would swing it out and back: an S of its own).
			var cross := Vector3(crossing.x, middle.y, crossing.y)
			var keep := maxf(float(neck["width"]) * 0.5 - 0.12, 0.0)
			var shift := side * clampf(flat(cross - middle).dot(side), -keep, keep)
			var enter := (start if forward else end) + shift
			var leave := (end if forward else start) + shift
			var into := flat(enter - from)
			var out := flat(to - leave)
			if into.length() < 0.05 or out.length() < 0.05 or into.dot(way) <= 0.0 or out.dot(way) <= 0.0:
				continue
			var added := PackedVector3Array()
			var leads := PackedVector3Array()
			# Turning into the doorway one way and out of it the other (crossing it on a slant): no points to hold its
			# square way either side, which would make the two turns an S; the body takes the throat in its stride.
			var turn_in := into.normalized().signed_angle_to(way, Vector3.UP)
			var turn_out := way.signed_angle_to(out.normalized(), Vector3.UP)
			var slant := signf(turn_in) != signf(turn_out) and absf(turn_in) > DOOR_STRAIGHT and absf(turn_out) > DOOR_STRAIGHT
			var lead := 0.0 if slant else minf(THRESHOLD_LEAD, into.length() * 0.6)
			if into.normalized().angle_to(way) > DOOR_STRAIGHT and lead > 0.3:
				var before := mesh_under(map, enter - way * lead, 0.4, 0.4, 0.4)
				if flat(before - (enter - way * lead)).length() < 0.05:
					added.append(before)
					leads.append(before)
			added.append(enter)
			if flat(leave - enter).length() > 0.1:
				added.append(leave)
			lead = 0.0 if slant else minf(THRESHOLD_LEAD, out.length() * 0.6)
			if out.normalized().angle_to(way) > DOOR_STRAIGHT and lead > 0.3:
				var after := mesh_under(map, leave + way * lead, 0.4, 0.4, 0.4)
				if flat(after - (leave + way * lead)).length() < 0.05:
					added.append(after)
					leads.append(after)
			# Each new leg on the floor all along, or the doorway is left as the mesh's path has it.
			var legs: Array = [from]
			legs.append_array(Array(added))
			legs.append(to)
			var clear := true
			for k in range(1, legs.size()):
				clear = clear and floor_line(map, legs[k - 1], legs[k])
			if not clear:
				continue
			var spliced := result.slice(0, first + 1)
			spliced.append_array(added)
			spliced.append_array(result.slice(last))
			result = spliced
			for point in added:
				if not leads.has(point):
					_pins.append(point)
			_leads.append_array(leads)
			break
	return result

static func _in_throat(point: Vector3, middle: Vector3, across: Vector3, side: Vector3, depth: float, reach: float) -> bool:
	var offset := flat(point - middle)
	return absf(offset.dot(across)) < depth and absf(offset.dot(side)) < reach and absf(point.y - middle.y) < 1.2

## Whether `point` is in or by a doorway's throat (thresholds; only those already found by throat()).
static func near_doorway(point: Vector3) -> bool:
	for neck: Dictionary in _throats.values():
		if neck.is_empty():
			continue
		var start: Vector3 = neck["start"]
		var end: Vector3 = neck["end"]
		var across := flat(end - start).normalized() if flat(end - start).length() > 0.05 else Vector3.FORWARD
		if _in_throat(point, (start + end) * 0.5, across, Vector3(-across.z, 0.0, across.x), flat(end - start).length() * 0.5 + DOOR_ZONE,
				float(neck["width"]) * 0.5 + 0.4):
			return true
	return false

## A doorway's throat on the walkers' mesh: across its marker (THRESHOLD_SCAN either way along the way through it, a row
## every 0.15 m) the walkable width at each row, looked at every 0.1 m over its half width and DOOR_SLACK either side; the
## narrowest rows, and those within 0.2 m of as narrow next to them, are the throat. {start, end: its middle at its two
## ends (start the side `across` points from), width}, or {} where the doorway is no narrower than open floor. Found once
## for each doorway while the map stays as it is (a few hundred looks at the mesh, a few milliseconds).
const THRESHOLD_SCAN := 1.2
const DOOR_SLACK := 0.5
static var _throats := {}
static var _throats_iteration := -1
static func throat(map: RID, door_index: int) -> Dictionary:
	var iteration := NavigationServer3D.map_get_iteration_id(map)
	if iteration != _throats_iteration:
		_throats.clear()
		_throats_iteration = iteration
	if _throats.has(door_index):
		return _throats[door_index]
	var door: Dictionary = thresholds[door_index]
	var at: Vector3 = door["at"]
	var across: Vector3 = door["across"]
	var side := Vector3(-across.z, 0.0, across.x)
	var half := float(door["half"]) + DOOR_SLACK
	var rows: Array = []
	var row := -THRESHOLD_SCAN
	while row <= THRESHOLD_SCAN + 0.001:
		# The longest walkable run along the row near the marker: its width and its middle.
		var best := [0.0, Vector3.INF]
		var run_from := INF
		var column := -half
		while column <= half + 0.05:
			var point := at + across * row + side * column
			var on := column <= half and _on_level(map, point)
			if on and not is_finite(run_from):
				run_from = column
			elif not on and is_finite(run_from):
				var width := column - 0.1 - run_from
				if width > float(best[0]):
					best = [width, at + across * row + side * (run_from + column - 0.1) * 0.5]
				run_from = INF
			column += 0.1
		rows.append([row, best[0], best[1]])
		row += 0.15
	# The narrowest row with floor (a doorway is narrower than the open floor either side of it).
	var narrowest := -1
	var widest := 0.0
	for k in rows.size():
		widest = maxf(widest, float(rows[k][1]))
		if float(rows[k][1]) > 0.05 and (narrowest < 0 or float(rows[k][1]) < float(rows[narrowest][1])):
			narrowest = k
	var result := {}
	if narrowest >= 0 and float(rows[narrowest][1]) < widest - 0.4:
		var low := narrowest
		while low > 0 and float(rows[low - 1][1]) > 0.05 and float(rows[low - 1][1]) <= float(rows[narrowest][1]) + 0.2:
			low -= 1
		var high := narrowest
		while high < rows.size() - 1 and float(rows[high + 1][1]) > 0.05 and float(rows[high + 1][1]) <= float(rows[narrowest][1]) + 0.2:
			high += 1
		var start: Vector3 = mesh_under(map, rows[low][2], 0.4, 0.4, 0.4)
		var end: Vector3 = mesh_under(map, rows[high][2], 0.4, 0.4, 0.4)
		result = {"start": start, "end": end, "width": float(rows[narrowest][1])}
	_throats[door_index] = result
	return result

## The path's last leg brought in along `arrive_yaw`, curving in: a point a stride and a half back along that way before
## the end, where it is floor on the same level with a clear line on to the end and from the corner before. Only for a
## leg coming in from the side: one already along the way needs nothing, and one coming in against it ends with a turn
## on the spot (a U-turn past the end would read worse).
func approach(points: PackedVector3Array, map: RID) -> PackedVector3Array:
	if points.size() < 2:
		return points
	var end := points[points.size() - 1]
	var way := Vector3(sin(arrive_yaw), 0.0, cos(arrive_yaw))
	var last := flat(end - points[points.size() - 2])
	if last.length() < 0.6:
		return points
	var along := last.normalized().dot(way)
	if along > 0.85 or along < -0.3:
		return points
	var back := minf(1.1, last.length() * 0.8)
	var want := end - way * back
	var before := mesh_under(map, Vector3(want.x, end.y, want.z), 0.4, 0.4, 0.4)
	if flat(before - want).length() > 0.15 or absf(before.y - end.y) > 0.3 \
			or not clear_line(before, end, true) or not clear_line(points[points.size() - 2], before, true):
		return points
	var result := points.duplicate()
	result.insert(result.size() - 1, before)
	return result

## The whole path's length in plan (metres).
func path_length() -> float:
	var total := 0.0
	for index in range(1, path.size()):
		total += flat(path[index] - path[index - 1]).length()
	return total

## How far along the path (and on to an exact destination) is left to walk.
func remaining() -> float:
	var here := mover.global_position
	if path.is_empty() or corner >= path.size():
		return flat(destination - here).length() if exact and mode == Mode.GO else 0.0
	var total := flat(path[corner] - here).length()
	for index in range(corner + 1, path.size()):
		total += flat(path[index] - path[index - 1]).length()
	if exact and mode == Mode.GO:
		total += flat(destination - path[path.size() - 1]).length()
	return total

static func flat(v: Vector3) -> Vector3:
	return Vector3(v.x, 0.0, v.z)

# ---- every frame -------------------------------------------------------------------------------------------

func _process(delta: float) -> void:
	if mover == null or not is_instance_valid(mover) or delta <= 0.0:
		return
	_look_clock -= 1
	# Far from the eye, the checks that only keep a body's line neat are made less often (each is a search of the map).
	if Engine.get_process_frames() % 30 == 0:
		var eye := mover.get_viewport().get_camera_3d() if mover.is_inside_tree() else null
		_far = eye != null and eye.global_position.distance_squared_to(mover.global_position) > FAR * FAR
	if watched_frame != Engine.get_process_frames():
		watched_frame = Engine.get_process_frames()
		update_watched(delta)
	if _repath:
		_repath = false
		if mode == Mode.GO:
			request_path(destination)
		elif mode == Mode.FOLLOW:
			repath_clock = 0.0
	var want := Vector3.ZERO
	match mode:
		Mode.GO:
			want = steer_go(delta)
		Mode.FOLLOW:
			want = steer_follow(delta)
	if not is_processing():
		# The walk's end handed the body to someone else (sitting down): it is theirs from here.
		speed = 0.0
		velocity = Vector3.ZERO
		return
	if want == Vector3.ZERO:
		want = make_way(delta)
	else:
		# Walking somewhere again: a step aside is over.
		step_aside = Vector3.ZERO
		step_clock = 0.0
	var free_path := mode == Mode.GO and step_aside == Vector3.ZERO
	var own := want
	want = avoid(want, delta)
	# Turned off its way by someone (the avoidance, or eased apart), its step is checked against the floor's edge even on
	# its path's line: on a stair's flight the walkable strip is hardly wider than the line.
	move(want, delta, free_path and want.is_equal_approx(own))
	turn(delta)
	animate(delta)

func steer_go(delta: float) -> Vector3:
	if retry > 0.0:
		retry -= delta
		if retry <= 0.0:
			request_path(path_goal)
			if path.is_empty():
				stuck += 1
				if stuck > 12:
					finish(false)
		return Vector3.ZERO
	var left := remaining()
	if left <= 0.03 or (left < 0.2 and speed < 0.15 and not turning_first):
		finish(true)
		return Vector3.ZERO
	if left < 0.3 and mode == Mode.GO and corner >= path.size() - 1:
		# Within a step of it but not heading at it (an arc that would circle the spot, or a spot on the edge it cannot
		# reach): there.
		var toward := flat(destination - mover.global_position) if exact else flat(path[path.size() - 1] - mover.global_position)
		var facing := Vector3(sin(yaw), 0.0, cos(yaw))
		if toward.length() > 0.01 and facing.dot(toward.normalized()) < 0.5:
			finish(true)
			return Vector3.ZERO
	check_progress(delta)
	# Pressed against an edge for a third of a second (cutting inside a tight arc onto a step's side): its way asked again
	# from where it stands, at most once a second, instead of pressing on until it counts as stuck.
	_unpress -= delta
	if _blocked > 20 and _unpress <= 0.0:
		_unpress = 1.0
		_blocked = 0
		request_path(path_goal)
		if path.is_empty():
			return Vector3.ZERO
		left = remaining()
	# A long walk nearing the part of its path that was not smoothed (its far corners still hug the edges): its way asked
	# again from here, on a straight stretch (not in the middle of a corner).
	if _unrefined > 0.5 and left < _unrefined + maxf(5.0, speed * 2.5) and corner < path.size() and flat(path[corner] - mover.global_position).length() > 1.2 \
			and (corner == 0 or off_leg(mover.global_position) < 0.15) and not near_doorway(mover.global_position) \
			and not near_doorway(path[corner]) and not _sharp_ahead(3.0) and absf(stair_slope) < 0.1:
		refine(navigation_map())
		left = remaining()
	# Told to walk on from a jog (near enough now): it keeps its jog until it has slowed to a walk's pace, braking as a
	# runner does, rather than walk with a jog's speed for a second or two.
	running = (hurry and jogs()) or (running and speed >= RUN_DOWN)
	var top := run_speed if hurry else (maxf(walk_speed, long_walk()) if left > LONG_WALK_FROM else walk_speed)
	top = minf(top, corner_pace(top))
	# Ease into the stop: v² = 2 a d, to a standstill just at the end.
	# (On a curve a little gentler than it can brake, so it keeps to it into the last centimetres and stops from a crawl,
	# not from half a walk.)
	top = minf(top, sqrt(2.0 * BRAKE * 0.85 * maxf(left - 0.02, 0.0)) + 0.04)
	return heading() * top

## Toward a point a little way ahead along the path (LOOK_AHEAD, more at pace), so each corner is rounded in an arc:
## the corners passed (the one it is nearest the line beyond) are let go, then the point is found that far along.
func heading() -> Vector3:
	var here := mover.global_position
	if corner >= path.size():
		corner = path.size()
		return flat(destination - here).normalized()
	# On to the next corner once this one is close (or passed: across the line through it square to the way it came) and
	# the way straight to the next is floor all along; right on it, regardless.
	while corner < path.size() - 1:
		var a := flat(path[corner])
		var to_corner := (a - flat(here)).length()
		var passed := false
		if corner > 0:
			var incoming := a - flat(path[corner - 1])
			passed = incoming.length() > 0.01 and (flat(here) - a).dot(incoming.normalized()) > 0.0
		# (The straight line is looked at a few times a second, not every frame: each look is a few queries of the map.)
		# Past it and it behind: on, whatever the line (never back for a corner it went by, a turn on the spot).
		var behind := passed and to_corner < 0.8 and Vector3(sin(yaw), 0.0, cos(yaw)).dot(a - flat(here)) < 0.0
		# (Up or down a flight, not before its end: its walkable strip is too narrow to cut across.)
		var cut := (passed or to_corner < 0.5) and not (corner > 0 and not passed and is_flight(path[corner - 1], path[corner]))
		if to_corner < 0.12 or behind or (cut and _look_due() and clear_line(here, path[corner + 1], true)):
			corner += 1
			_look_clock = 0
		else:
			break
	var reach := LOOK_AHEAD + LOOK_AHEAD_TIME * speed
	var from := flat(here)
	if _blocked > 6 and corner > 0 and corner < path.size():
		# Pressed against an edge rounding a corner.
		return back_on_line(from)
	var ahead := _ahead(from, reach)
	var target: Vector3 = ahead[0]
	var height: float = ahead[1]
	var index: int = ahead[2]
	if not exact and corner == path.size() - 1 and (flat(path[corner]) - from).length() < 0.05:
		corner = path.size()
	# Cutting the corner must not take it off the floor (a narrow way round a ledge): if the line to the point ahead
	# leaves the mesh, it heads for the corner itself; if not even the corner is in a clear line (it has drifted wide of
	# the path, against an edge), back onto the line of the leg it is on, a little ahead. Decided a few times a second (or
	# at once on a new corner), and kept between.
	if index == corner and corner > 0 and corner < path.size() and off_leg(from) < 0.25:
		# The point ahead is on the leg it walks, and it is on that leg's line: straight on (the path's legs are floor).
		_aim = AIM_AHEAD
		_aim_corner = corner
	elif corner != _aim_corner or _look_due():
		_aim_corner = corner
		# (Running, every few frames: at a jog the point ahead is two metres off, and a corner comes up fast.)
		_look_clock = (LOOK_EVERY if speed < WALK_TOP else 3) * (4 if _far else 1)
		_aim = AIM_AHEAD
		if corner < path.size() and target.distance_to(flat(path[corner])) > 0.05 and not clear_line(here, Vector3(target.x, height, target.z), true):
			# Not in a clear line (a doorway's jamb or a wall's end between): the furthest of a few points nearer along the
			# path that is, so an arc it has cut inside of (into a doorway off a narrow deck) is followed on round from
			# where it is rather than walked back to its first corner (an S); failing them, the corner itself.
			_aim = AIM_CORNER
			var to_corner := (flat(path[corner]) - from).length()
			for share: float in AIM_SHORTER:
				var shorter := lerpf(to_corner, reach, share)
				var point := _ahead(from, shorter)
				if clear_line(here, Vector3(point[0].x, point[1], point[0].z), true):
					_aim = AIM_SHORT
					_aim_reach = shorter
					target = point[0]
					height = point[1]
					break
			if _aim == AIM_CORNER:
				target = flat(path[corner])
				height = path[corner].y
		if corner > 0 and corner < path.size() and not clear_line(here, Vector3(target.x, height, target.z), true):
			_aim = AIM_LINE
	if _aim == AIM_CORNER and corner < path.size():
		target = flat(path[corner])
	elif _aim == AIM_SHORT and corner < path.size():
		target = _ahead(from, minf(reach, _aim_reach))[0]
	elif _aim == AIM_LINE and corner > 0 and corner < path.size():
		return back_on_line(from)
	var toward := target - from
	return toward.normalized() if toward.length() > 0.001 else Vector3.ZERO

## The point `reach` metres ahead along the path from `from` (in plan; past the corner it heads for, not cutting a hairpin,
## a flight's end or a landing's curve), its height and the index of the corner before it: [target, height, index].
func _ahead(from: Vector3, reach: float) -> Array:
	var target := flat(path[corner])
	# (Its height too, so a line to it is looked along on a stair's slope, not level from where it stands.)
	var height := path[corner].y
	var left := (target - from).length()
	var index := corner
	var came := target - from
	var curved := 0.0
	while left < reach and index < path.size() - 1:
		var next := flat(path[index + 1])
		var leg := (next - target).length()
		# A hairpin is not cut: it walks to the corner and turns there; nor a flight's end.
		if came.length() > 0.05 and leg > 0.05 and came.angle_to(next - target) > HAIRPIN:
			break
		if flight_end(index):
			break
		# Round a landing's curve (a strip as narrow as the curve is tight) the point ahead goes no further round than
		# LANDING_LOOK: a line to a point further round cut across where there is no floor.
		if came.length() > 0.05 and leg > 0.05:
			curved += came.angle_to(next - target)
		if curved > LANDING_LOOK and on_landing(path[index]):
			break
		came = next - target
		if left + leg >= reach:
			target = target.lerp(next, (reach - left) / maxf(leg, 0.001))
			height = lerpf(height, path[index + 1].y, (reach - left) / maxf(leg, 0.001))
			left = reach
			break
		left += leg
		target = next
		height = path[index + 1].y
		index += 1
	if exact and index >= path.size() - 1 and left < reach:
		var tail := flat(destination)
		var leg := (tail - target).length()
		target = target.lerp(tail, clampf((reach - left) / maxf(leg, 0.001), 0.0, 1.0))
	return [target, height, index]

## Whether the path's corner `index` is a flight's end: a stair's leg (FLIGHT_LEG and longer, steeper than FLIGHT_SLOPE)
## arriving at it or leaving it, and the way turning there at all.
func flight_end(index: int) -> bool:
	if index <= 0 or index >= path.size() - 1:
		return false
	var fa := flat(path[index] - path[index - 1])
	var fb := flat(path[index + 1] - path[index])
	if fa.length() < 0.02 or fb.length() < 0.02:
		return false
	var bend := fa.angle_to(fb)
	return bend > 0.03 and (is_flight(path[index - 1], path[index]) or is_flight(path[index], path[index + 1]))

## Whether the path turns sharply (ROUND_FROM or more at a corner) within `reach` metres ahead: a way asked again just
## before such a corner would start from too close to it to round it.
func _sharp_ahead(reach: float) -> bool:
	var before := flat(path[corner] - mover.global_position)
	var distance := before.length()
	for index in range(corner, path.size() - 1):
		if distance > reach:
			break
		var after := flat(path[index + 1] - path[index])
		if before.length() > 0.02 and after.length() > 0.02 and before.angle_to(after) >= ROUND_FROM:
			return true
		distance += after.length()
		before = after
	return false

## How far `at` is (in plan) from the line of the leg it is on, from the corner before to the one it heads for.
func off_leg(at: Vector3) -> float:
	var a := flat(path[corner - 1])
	var b := flat(path[corner])
	var t := clampf((flat(at) - a).dot(b - a) / maxf((b - a).length_squared(), 0.0001), 0.0, 1.0)
	return (flat(at) - a.lerp(b, t)).length()

## Whether it is time to look again along a straight line (LOOK_EVERY frames since the last look).
func _look_due() -> bool:
	return _look_clock <= 0

## Toward the line of the leg it is on (from the corner before to the one it heads for), a little ahead along it.
func back_on_line(from: Vector3) -> Vector3:
	var a := flat(path[corner - 1])
	var b := flat(path[corner])
	var t := clampf((from - a).dot(b - a) / maxf((b - a).length_squared(), 0.0001), 0.0, 1.0)
	var on_line := a.lerp(b, t)
	var ahead := on_line + (b - a).normalized() * 0.25 if (b - a).length() > 0.01 else b
	var back := ahead - from
	return back.normalized() if back.length() > 0.001 else (b - from).normalized()

## Whether the straight line from `from` toward `to` (in plan) stays on the walkable mesh over its first few metres
## (beyond them it follows the path, which is floor): points close together near the start (where a corner it rounds
## is) and further apart beyond, each with the mesh straight under or over it.
func clear_line(from: Vector3, to: Vector3, sloped: bool = false) -> bool:
	var map := navigation_map()
	if not map_ready(map):
		return true
	var length := flat(to - from).length()
	# Close together near the start (where a corner it is rounding is), every half metre on to three metres.
	var marks: Array[float] = [0.2, 0.5, 1.0, 1.8, 3.0]
	if length < 3.0:
		marks.append(length)
	for distance in marks:
		if distance > length:
			continue
		var share := distance / maxf(length, 0.001)
		var at := Vector3(lerpf(from.x, to.x, share), lerpf(from.y, to.y, share) if sloped else from.y, lerpf(from.z, to.z, share))
		var under := mesh_under(map, at, 0.5, 0.5, 1.5)
		if Vector2(under.x - at.x, under.z - at.z).length() > 0.02:
			return false
		# Looked along a slope (to a point whose height it knows), on the same level all along: not the floor below a
		# raised deck or a plinth beside it, where the line would end against its side.
		if sloped and absf(under.y - at.y) > LEVEL_SLACK:
			return false
	return true

## The fastest it should walk now for the corners ahead: at each corner within its braking reach a pace by how sharp it
## is (a slight bend at full pace, a hairpin at CORNER_SLOWEST of a walk), braked down to from where it is.
func corner_pace(top: float) -> float:
	if path.size() - corner < 2:
		return top
	var here := flat(mover.global_position)
	var best := top
	var distance := (flat(path[corner]) - here).length()
	var before := flat(path[corner]) - here
	# The leg it is on as the path has it (not from where it stands: on an arc that is a sliver).
	var leg_before := flat(path[corner] - path[corner - 1]).length() if corner > 0 else before.length()
	# An arc's points (round_corners()) come close together: looked at further ahead.
	for index in range(corner, mini(path.size() - 1, corner + 8)):
		var after := flat(path[index + 1] - path[index])
		if after.length() < 0.05 or before.length() < 0.05:
			before = after
			leg_before = after.length()
			continue
		var bend := before.normalized().angle_to(after.normalized())
		var at_corner := lerpf(top, CORNER_SLOWEST * walk_speed, clampf((bend - 0.5) / 2.2, 0.0, 1.0))
		# And no faster than the arc it can turn on (a running body takes a right angle at a jog, not a sprint).
		at_corner = minf(at_corner, maxf(CORNER_ARC / maxf(bend, 0.05), CORNER_SLOWEST * walk_speed))
		# The curve the corners make (an arc's: its radius from its legs and its bend), taken at a pace a body leans
		# into comfortably.
		if bend > 0.12:
			var curve := minf(leg_before, after.length()) / bend
			at_corner = minf(at_corner, maxf(sqrt(CURVE_LEAN * curve), 0.3))
			# And slow enough to turn as tightly as the curve does (its heading turns at most speed / TURN_RADIUS + 0.6).
			if curve < TURN_RADIUS:
				at_corner = minf(at_corner, maxf(0.6 / (1.0 / maxf(curve, 0.05) - 1.0 / TURN_RADIUS), 0.3))
		# A flight beyond the corner (a leg as steep as a stair): walked onto at a tread a step, slowed for before it.
		if not running and after.length() > 0.3:
			var steep := absf(path[index + 1].y - path[index].y) / after.length()
			if steep > 0.2:
				at_corner = minf(at_corner, lerpf(top, minf(top, stair_pace()), clampf((steep - 0.2) / 0.45, 0.0, 1.0)))
		if bend > TURN_BACK:
			# Doubling straight back: it all but stops there and turns round on the spot.
			at_corner = 0.2
		elif bend > HAIRPIN:
			# A hairpin (a junction of boardwalks, a stair's landing): slow, and round it at a crawl in a tight arc.
			at_corner = HAIRPIN_PACE
		var brake := RUN_BRAKE * 0.9 if running else BRAKE
		best = minf(best, sqrt(at_corner * at_corner + 2.0 * brake * distance))
		distance += after.length()
		before = after
		leg_before = after.length()
		if distance > 12.0:
			break
	return best

func steer_follow(delta: float) -> Vector3:
	if leader == null or not is_instance_valid(leader):
		mode = Mode.STILL
		return Vector3.ZERO
	var here := mover.global_position
	var gap := flat(leader.global_position - here).length()
	if gap > lost_distance:
		if not is_lost:
			is_lost = true
			lost.emit()
		return Vector3.ZERO
	is_lost = false
	var pace := leader_speed()
	if pace > 1.0 and leader is CharacterBody3D:
		# The leader walks back toward it: let them by (make_way steps aside) rather than circle round them.
		var direction := flat((leader as CharacterBody3D).velocity).normalized()
		var offset := flat(here - leader.global_position)
		var ahead := offset.dot(direction)
		if ahead > 0.0 and ahead < 3.5 and (offset - direction * ahead).length() < 1.3:
			settled = false
			return Vector3.ZERO
	if pace > 0.5:
		settled = false
	elif settled and gap > follow_distance - 0.6 and gap < follow_distance + 2.0:
		# The leader stands (perhaps turned round to look at it): no reason to move.
		running = false
		return Vector3.ZERO
	repath_clock -= delta
	var spot := follow_spot()
	if repath_clock <= 0.0 or retry > 0.0 or flat(spot - _spot_asked).length() > 0.5:
		# More often while the leader moves, so the path's end keeps up with the spot (less often while it is far off).
		repath_clock = (0.15 if gap < 8.0 else 0.4) if pace > 0.5 else 0.4
		_spot_asked = spot
		request_path(spot)
		var straight := flat(spot - here).length()
		if not path.is_empty() and path_length() > straight * 2.5 + 4.0:
			# The spot behind the leader is on the far side of something (a rail, the water under a boardwalk) a long way
			# round: it goes toward the leader instead, rather than turn back for it.
			request_path(nearest_floor(leader.global_position))
	if path.is_empty():
		return Vector3.ZERO
	var left := remaining() + flat(spot - path_goal).length()
	if left < 0.35 and pace < 0.3:
		running = false
		settled = true
		return Vector3.ZERO
	# The leader's pace, faster when behind (at least a slow walk to get there once the leader stands) and
	# braking into the spot. Moving, it keeps further back, room to stop when the leader does: it drops back
	# by walking slower, never by backing off.
	var excess := left - 0.2 - pace * 0.4
	var goal := maxf(pace + 1.3 * excess, 0.0)
	if excess > 0.0:
		goal = pace + minf(maxf(1.3 * excess, 0.6 if pace < 0.3 else 0.0), sqrt(2.0 * 2.5 * excess))
	# It takes up a run when it wants more than RUN_UP and leaves it only once it has really slowed under RUN_DOWN
	# (DECISIONS 261): wanting less for a moment (closing in, a corner ahead) it eases off as a runner does, its legs still
	# running, instead of walking at a run's speed and back again (55 changes of gait in 43 s before).
	if goal > RUN_UP:
		running = true
	elif running and speed < RUN_DOWN:
		running = false
	var top := clampf(goal, RUN_LOW, RUN_TOP) if running and goal >= RUN_DOWN else minf(goal, WALK_TOP)
	# Rounding the corners ahead at a pace it can take them at, running or walking.
	top = minf(top, corner_pace(maxf(top, 0.01)))
	return heading() * top

## The spot behind the leader and a little to one side, on the floor. It keeps its side unless the other
## side is clearly nearer (the leader turned round). But in front of a leader who stands (who turned round,
## perhaps to look at it), it comes up on the side it is on: going round them to get behind would hide it.
func follow_spot() -> Vector3:
	var here := mover.global_position
	var forward := -leader.global_basis.z
	forward.y = 0.0
	forward = forward.normalized() if forward.length() > 0.01 else Vector3.FORWARD
	var away := flat(here - leader.global_position)
	if leader_speed() < 0.3 and away.length() > 0.05 and away.normalized().dot(forward) > 0.2:
		return nearest_floor(leader.global_position + away.normalized() * follow_distance * 1.1)
	var right := Vector3(-forward.z, 0.0, forward.x)
	var behind := leader.global_position - forward * follow_distance
	var sideways := right * follow_distance * 0.5
	var keep := behind + sideways * follow_side
	var other := behind - sideways * follow_side
	if flat(other - here).length() + 1.0 < flat(keep - here).length():
		follow_side = -follow_side
		keep = other
	return nearest_floor(keep)

func leader_speed() -> float:
	if leader is CharacterBody3D:
		return flat((leader as CharacterBody3D).velocity).length()
	for entry in watched:
		if entry["node"] == leader:
			return flat(entry["velocity"]).length()
	return 0.0

## Standing, and someone walks straight at it: out of their way, sideways to their path.
func make_way(delta: float) -> Vector3:
	step_clock -= delta
	if step_clock > 0.0:
		return step_aside
	step_aside = Vector3.ZERO
	if not yields:
		return Vector3.ZERO
	var here := mover.global_position
	for entry in watched:
		var other = entry["node"]
		if not is_instance_valid(other):
			continue
		var moving: Vector3 = flat(entry["velocity"])
		if moving.length() < 1.0:
			continue
		var direction := moving.normalized()
		var offset := flat(here - (other as Node3D).global_position)
		var ahead := offset.dot(direction)
		if ahead <= 0.0 or ahead > yield_reach + moving.length() * yield_lead:
			continue
		var across := offset - direction * ahead
		if across.length() > radius + float(entry["radius"]) + 0.35:
			continue
		# Out to the side it is already on (its right, if dead ahead), at a brisk walk; the other side if that is off the
		# floor (the edge of a boardwalk), or not at all.
		var side := across.normalized() if across.length() > 0.05 else Vector3(-direction.z, 0, direction.x)
		if not clear_line(here, here + side * 1.0):
			side = -side
			if not clear_line(here, here + side * 1.0):
				return Vector3.ZERO
		step_aside = side * 1.6
		step_clock = 0.7
		return step_aside
	return Vector3.ZERO

## Keeps clear of the others: the navigation server's reciprocal avoidance (RVO) gives the velocity nearest the one
## wanted that walks into nobody within a second and a half; what it last gave is used (it answers after the physics
## step). Overlapping someone already (a placement, a cut), it eases apart. Waiting (`waiting`) counts the time the
## avoidance holds it back to under half the pace it wants along its way: slowed, or sent sideways (pressed against a
## stair's side by someone standing on the flight, its answer is all sideways and the floor's edge holds it). Held back
## PUSH_THROUGH seconds, it goes on slowly past, and keeps on while the avoidance would still hold it back.
func avoid(want: Vector3, delta: float) -> Vector3:
	var here := mover.global_position
	var result := want
	var answer := want
	if _agent.is_valid():
		NavigationServer3D.agent_set_position(_agent, here)
		NavigationServer3D.agent_set_velocity(_agent, want)
		_safe_age += 1
		if _safe_age <= 3 and want.length() > 0.01:
			# Never faster than it wants, and never backwards: rather than back away from someone it stops and lets
			# them by (overlapping, the avoidance answers a dash at full speed, which is not a step anyone takes).
			answer = _safe.limit_length(want.length())
			if answer.dot(want) < 0.0:
				# Only its sideways part: a step aside rather than back.
				var ahead := want.normalized()
				answer = (answer - ahead * answer.dot(ahead)).limit_length(want.length() * 0.6)
			result = answer
	var push := Vector3.ZERO
	for other in everyone:
		if other != self and other.mover != null and is_instance_valid(other.mover):
			push += _apart(here, other.mover.global_position, other.radius)
	for entry in watched:
		if is_instance_valid(entry["node"]):
			push += _apart(here, (entry["node"] as Node3D).global_position, float(entry["radius"]))
	# (Its progress along the way it wants, not its pace: the avoidance's answer, whether or not it is pushing past.)
	if want.length() > 0.2 and answer.dot(want.normalized()) < want.length() * 0.5:
		waiting = minf(waiting + delta, PUSH_THROUGH + 0.5)
	else:
		waiting = maxf(waiting - delta * (0.5 if waiting > PUSH_THROUGH else 1.0), 0.0)
	if waiting > PUSH_THROUGH:
		# Held back this long (two walkers each waiting for the other, or one standing in its way on a narrow flight):
		# it goes on slowly past (bodies have no colliders), along its way: not pushed off it, against a stair's side.
		return want.limit_length(0.6)
	return result + push

## Overlapping someone already (a placement, a cut): a push apart.
func _apart(here: Vector3, there: Vector3, other_radius: float) -> Vector3:
	var offset := Vector3(there.x - here.x, 0.0, there.z - here.z)
	var room := radius + other_radius + 0.1
	if absf(offset.x) > room or absf(offset.z) > room or absf(there.y - here.y) > 1.5:
		return Vector3.ZERO
	var distance := offset.length()
	if distance < 0.001 or distance >= room:
		return Vector3.ZERO
	return -offset / distance * (room - distance) * 2.0

static func update_watched(delta: float) -> void:
	for entry in watched.duplicate():
		var node = entry["node"]
		if not is_instance_valid(node):
			if (entry["agent"] as RID).is_valid():
				NavigationServer3D.free_rid(entry["agent"])
			watched.erase(entry)
			continue
		var now: Vector3 = (node as Node3D).global_position
		var moved: Vector3 = (now - entry["last"]) / delta
		# A cut (a teleport) is not a velocity.
		entry["velocity"] = Vector3.ZERO if moved.length() > 20.0 else (entry["velocity"] as Vector3).lerp(moved, 0.3)
		entry["last"] = now
		var agent: RID = entry["agent"]
		if agent.is_valid():
			NavigationServer3D.agent_set_position(agent, now)
			NavigationServer3D.agent_set_velocity_forced(agent, flat(entry["velocity"]))

## Moves like a walker, not a marker: its pace eases toward the one wanted (quickly through the slowest paces, a brisk
## stop), its heading turns toward the way wanted no faster than an arc at its pace allows, and it walks the way it
## faces. Sharply round from a standstill, it turns on the spot first. It stays on the walkable floor (steering round
## someone may push past its edge; a path, followed straight, never leaves it), stands on the floor there, and slows on
## a slope.
func move(want: Vector3, delta: float, on_path: bool) -> void:
	var here := mover.global_position
	_wanted = want
	var wanted := want.length()
	var goal_speed := wanted
	var goal_yaw := atan2(want.x, want.z) if wanted > 0.01 else yaw
	var off := wrapf(goal_yaw - yaw, -PI, PI) if wanted > 0.01 else 0.0
	# A turn this sharp from a standstill is taken on the spot (a stepping turn), then it sets off.
	if wanted > 0.01 and speed < 0.35 and absf(off) > TURN_FIRST and step_aside == Vector3.ZERO:
		turning_first = true
	if turning_first and (absf(off) < TURN_GO or wanted <= 0.01):
		turning_first = false
	if turning_first:
		goal_speed = 0.0
	elif wanted > 0.01:
		# Wide of the way: slower, so the arc is tight rather than wide (a right angle at about half pace); the way
		# behind it, it stops to turn round on the spot.
		if _crawl_corner != corner:
			_crawl_corner = corner
			_crawl = 0.0
			_crawl_room = -1
		if absf(off) < TURN_FIRST:
			goal_speed *= clampf(cos(off) * 0.8 + 0.35, 0.25, 1.0)
		elif absf(off) < TURN_BACK and speed >= 0.3 and _crawl < CRAWL_MOST and absf(slope) < 0.15 and absf(stair_slope) < 0.1 \
				and crawl_room(off):
			# (Once per corner, for at most CRAWL_MOST seconds.)
			_crawl += delta
			# Already walking into a hairpin: round it at a crawl in a tight arc rather than stop dead and turn on the spot
			# (a stop and a start at every junction of the boardwalks and every landing of the cliff stair).
			goal_speed = minf(goal_speed, HAIRPIN_PACE)
		else:
			# (Not on a stair, and not for long: a crawl that hasn't come round within CRAWL_MOST seconds stops and turns.)
			goal_speed = 0.0
		if absf(slope) > 0.2:
			var steep := clampf((absf(slope) - 0.2) / 0.45, 0.0, 1.0)
			goal_speed = goal_speed * lerpf(1.0, STAIR_PACE, steep) if running else lerpf(goal_speed, minf(goal_speed, stair_pace()), steep)
	var accel := RUN_ACCEL if step_aside != Vector3.ZERO else (ACCEL if goal_speed > speed else BRAKE * 1.25)
	if running and step_aside == Vector3.ZERO:
		accel = RUN_ACCEL if goal_speed > speed else RUN_BRAKE
	if goal_speed < speed and goal_speed < 0.05 and not turning_first and mode == Mode.STILL and not _arrived_soft:
		# Stopped by its owner (stop(), a greeting): a quick stop, a step's worth.
		accel = BRAKE * 2.0
	speed = move_toward(speed, goal_speed, accel * delta)
	# Stepping aside: sideways, without turning to face where it steps.
	if step_aside != Vector3.ZERO:
		var side := flat(step_aside)
		velocity = side.normalized() * speed if side.length() > 0.01 else Vector3.ZERO
	elif wanted > 0.01 and not turning_first:
		var top := minf(TURN_TOP, speed / TURN_RADIUS + 0.6)
		# Nearly straight behind, it keeps turning the way it is already turning (the shorter way flips from frame to frame).
		if absf(off) > 2.6 and absf(turn_rate) > 0.05:
			off = absf(off) * signf(turn_rate)
		var rate := signf(off) * minf(minf(absf(off) * 6.0, top), sqrt(2.0 * TURN_SETTLE * absf(off)))
		turn_rate = move_toward(turn_rate, rate, TURN_EASE_WALK * delta)
		yaw = wrapf(yaw + clampf(turn_rate * delta, -absf(off), absf(off)), -PI, PI)
		velocity = Vector3(sin(yaw), 0.0, cos(yaw)) * speed
		_walk_lead = clampf(wrapf(goal_yaw - yaw, -PI, PI) * 1.4, -0.9, 0.9) if absf(off) > 0.08 else 0.0
	else:
		velocity = Vector3(sin(yaw), 0.0, cos(yaw)) * speed
	var step := here + velocity * delta
	var map := navigation_map()
	# On its path's line it is on the floor already (the path's legs are), and the map is not asked: each ask is a search
	# of the whole mesh.
	# Not near the leg's ends, though: rounding a corner it cuts inside it, toward the edge the path turns round.
	var on_leg := on_path and corner > 0 and corner < path.size() and off_leg(step) < LEG_MARGIN \
		and flat(path[corner] - step).length() > LOOK_AHEAD + LOOK_AHEAD_TIME * speed + 0.3 \
		and flat(path[corner - 1] - step).length() > 0.8
	if speed > 0.001 and not on_leg and not (exact and on_path and corner >= path.size()) and map_ready(map):
		# Straight down onto the mesh: the closest point to the step itself (which stands on the floor, a little under
		# the mesh) would lie down the slope on rough ground and push the body sideways a little every frame.
		var closest := mesh_under(map, step, 0.45, 0.45, 0.9)
		if flat(closest - step).length() > ON_MESH:
			# Off the edge: slide along it (the part of the step into the edge taken out) rather than stop.
			var outward := flat(step - closest).normalized()
			var slide := velocity - outward * maxf(velocity.dot(outward), 0.0)
			var tried := here + slide * delta
			var under := mesh_under(map, tried, 0.45, 0.45, 0.9)
			if flat(under - tried).length() < ON_MESH:
				step = tried
			else:
				# Off the mesh already (an arc that cut a corner): back onto it, but no further in a frame than a step at
				# its pace. The mesh's nearest point can lie a fifth of a metre off, and a jump there reads as a lurch.
				var back := flat(Vector3(closest.x, step.y, closest.z) - here).limit_length(maxf(speed, 0.6) * delta)
				step = Vector3(here.x + back.x, step.y, here.z + back.z)
			_blocked += 1
		else:
			_blocked = maxi(_blocked - 1, 0)
	if speed > 0.001 or is_nan(_floor_y):
		var floor_y: float = ground.call(step)
		if is_nan(_floor_y):
			_floor_y = floor_y
		elif absf(floor_y - _floor_y) <= STEP_SNAP:
			_floor_y = floor_y
		else:
			_floor_y = move_toward(_floor_y, floor_y, (STEP_EASE if floor_y > _floor_y else STEP_DROP) * delta)
		var moved := flat(step - here).length()
		if moved > 0.001:
			slope = lerpf(slope, (floor_y - here.y) / moved, clampf(delta * 6.0, 0.0, 1.0))
			var level := (floor_y - here.y) / moved if absf(floor_y - here.y) <= STEP_SNAP + 0.01 else 0.0
			stair_slope = lerpf(stair_slope, level, clampf(delta * 6.0, 0.0, 1.0))
		step.y = _floor_y
		step_rise = maxf(floor_y - _floor_y, 0.0)
	velocity = flat(step - here) / delta
	mover.global_position = step

## Faces where it walks (move() turns it); standing, it turns to what it was asked to face, on the spot at a stepping
## pace, eased in and out; turning before it sets off, toward the way it means to go.
func turn(delta: float) -> void:
	var goal := target_yaw
	if turning_first:
		goal = atan2(velocity_wanted().x, velocity_wanted().z)
	elif speed > 0.15 or step_aside != Vector3.ZERO:
		mover.global_rotation.y = yaw
		_lead(_walk_lead if step_aside == Vector3.ZERO else 0.0)
		return
	if is_nan(goal):
		turn_rate = move_toward(turn_rate, 0.0, TURN_STAND / TURN_EASE * delta)
		yaw = wrapf(yaw + turn_rate * delta, -PI, PI)
		mover.global_rotation.y = yaw
		_lead(0.0)
		return
	var difference := wrapf(goal - yaw, -PI, PI)
	# Eased: no faster than it can still stop at the goal (ω² = 2 α θ), within TURN_STAND; in a hurry (running, or keeping
	# up with someone walking briskly who turned back), a quick turn round.
	var hurried := turning_first and (hurry or running or (mode == Mode.FOLLOW and leader_speed() > 1.0))
	var fastest := TURN_HURRIED if hurried else TURN_STAND
	var top := minf(fastest, sqrt(2.0 * fastest / TURN_EASE * absf(difference)))
	turn_rate = move_toward(turn_rate, signf(difference) * top, fastest / TURN_EASE * delta)
	var step := turn_rate * delta
	if absf(step) > absf(difference) or signf(step) != signf(difference) and absf(difference) < 0.01:
		step = difference
		turn_rate = 0.0
	yaw = wrapf(yaw + step, -PI, PI)
	mover.global_rotation.y = yaw
	# The head leads the turn: it looks round toward where the body is going.
	_lead(clampf(wrapf(goal - yaw, -PI, PI), -1.1, 1.1) if absf(difference) > 0.15 else 0.0)

## Frames in a row (less those since) its step has run off the mesh's edge: past a few, it heads back onto its path's
## line (heading()) instead of cutting the corner it is rounding.
var _blocked := 0
## It reached the end of its walk just now (finish(true)): what is left of its pace eases out at the walking brake.
var _arrived_soft := false
## How it steers (heading()): for the point ahead, for the corner itself, or back onto its leg's line; for which corner,
## and frames until it looks again. AIM_SHORT: for a point nearer along the path than the one ahead (`_aim_reach`
## metres), the furthest in a clear line of those AIM_SHORTER of the way from the corner to it.
const AIM_AHEAD := 0
const AIM_CORNER := 1
const AIM_LINE := 2
const AIM_SHORT := 3
const AIM_SHORTER: Array[float] = [0.75, 0.5, 0.25]
const LOOK_EVERY := 8
## Beyond this far from the camera (metres) a body looks along its lines a quarter as often (it still keeps to its path
## and checks the floor off it).
const FAR := 35.0
var _far := false
var _aim := AIM_AHEAD
var _aim_corner := -1
var _aim_reach := 0.0
var _look_clock := 0
## The follow spot last asked a path for.
var _spot_asked := Vector3.INF

## The way it means to walk, while it turns on the spot first, and how far its head leads a turn while it walks.
var _wanted := Vector3.ZERO
var _walk_lead := 0.0
func velocity_wanted() -> Vector3:
	return _wanted

## Where its head should lead (radians from its facing, + to its left), for the body's notice (scripts/characters/
## notice.gd): toward the turn it is taking or about to take.
func _lead(angle: float) -> void:
	if body == null or not is_instance_valid(body):
		return
	var notice = body.get("notice")
	if notice != null:
		notice.lead = angle

## The clip follows the pace: walk or run while moving, the owner's rest activity while standing.
func animate(delta: float = 0.0) -> void:
	if body == null or not is_instance_valid(body) or not body.has_method("set_activity"):
		return
	# The pace it really makes over the ground (sliding along an edge, it makes less than it means to).
	var pace := minf(speed, velocity.length())
	if body.has_method("set_climb"):
		body.set_climb(step_rise if pace > 0.1 else 0.0, clampf((absf(stair_slope) - 0.2) / 0.45, 0.0, 1.0), stair_slope >= 0.0)
	if body.has_method("set_brisk"):
		body.set_brisk(hurry and mode == Mode.GO and not jogs())
	_gait_clock += delta
	if pace > 0.1:
		# Pressed against an edge for a moment (following you round a corner at a run), its legs keep the gait of the pace
		# it means to make rather than change for the moment and back (DECISIONS 261).
		var gait := gait_for(speed if _blocked > 0 else pace)
		if body.activity != gait:
			body.set_activity(gait)
			_gait_clock = 0.0
		body.set_pace(pace)
	elif body.activity != rest_activity and (pace < 0.06 or not body.activity in ["walk", "run"]):
		body.set_activity(rest_activity)
	elif body.activity in ["walk", "run"]:
		body.set_pace(pace)

## Seconds since the legs last changed gait.
var _gait_clock := 0.0

## The gait for the pace the body really makes (DECISIONS 261): a walk until RUN_UP, a jog until under RUN_DOWN, held at
## least GAIT_HOLD seconds unless GAIT_FAR past the line. Meaning to run, the jog from RUN_DOWN and the walk again under
## WALK_TOP, at once: either clip fits the paces between, and that room is its hold. (A hold in time kept the walk clip
## to 2.8 m/s speeding up out of a corner and the jog down to 1.6 braking into one, and a jog that corners and steps slow
## crosses the line a dozen times in half a minute: Mason coming to find you in the home wing.) Never the jog under
## WALK_TOP, held or not.
func gait_for(pace: float) -> String:
	var now: String = body.activity
	var up := RUN_DOWN if running else RUN_UP
	var down := WALK_TOP if running else RUN_DOWN
	if now != "walk" and now != "run":
		return "run" if pace >= up else "walk"
	# Free to change: the hold over, or meaning to run (the room between its lines holds it instead).
	var free := running or _gait_clock >= GAIT_HOLD
	if now == "walk" and pace >= up and (free or pace >= up + GAIT_FAR):
		return "run"
	if now == "run" and pace < down and (free or pace < WALK_TOP):
		return "walk"
	return now

## Whether its body jogs when it hurries (a body without a say does): Genesis' long coat doesn't (scripts/contractor.gd).
func jogs() -> bool:
	return body == null or not is_instance_valid(body) or not body.has_method("jogs") or body.jogs()

## How big its body is (its clips' scale; 1 for the mannequin's size): a bigger body's walks are faster at the same
## cadence.
func body_size() -> float:
	var got = body.get("_scale") if body != null and is_instance_valid(body) else null
	return float(got) if got != null and float(got) > 0.1 else 1.0

## The least pace of a long walk (DECISIONS 261): about 120 steps a minute.
func long_walk() -> float:
	return LONG_WALK * sqrt(body_size())

## Its pace on stairs walking (a running body keeps STAIR_PACE of its own): a tread a step, two in a hurry.
func stair_pace() -> float:
	return STAIR_TREAD * 2.0 * STAIR_HURRIED if hurry else STAIR_TREAD * STAIR_STEPS

func check_progress(delta: float) -> void:
	progress_clock += delta
	if progress_clock < 1.2:
		return
	var moved := flat(mover.global_position - progress_from).length()
	progress_clock = 0.0
	progress_from = mover.global_position
	if moved > 0.25 or waiting > 0.0 or turning_first:
		stuck = maxi(stuck - 1, 0)
		return
	stuck += 1
	if stuck >= 4:
		finish(false)
	elif stuck >= 2:
		# Off the floor somehow (pushed, placed): back onto the nearest floor, then a new path.
		var map := navigation_map()
		if map_ready(map):
			var floor := NavigationServer3D.map_get_closest_point(map, mover.global_position)
			if flat(floor - mover.global_position).length() < 0.6:
				mover.global_position = Vector3(floor.x, mover.global_position.y, floor.z)
		request_path(path_goal)
	else:
		request_path(path_goal)

func finish(reached: bool) -> void:
	var done := on_arrive
	on_arrive = Callable()
	mode = Mode.STILL
	path = PackedVector3Array()
	exact = false
	stuck = 0
	turning_first = false
	# Its own walk's end: the last centimetres at the pace it came in at, eased (not an owner's sudden stop).
	_arrived_soft = reached
	if reached and not is_nan(arrive_yaw):
		target_yaw = arrive_yaw
	arrive_yaw = NAN
	if done.is_valid():
		done.call(reached)
	arrived.emit(reached)

func cancel() -> void:
	_arrived_soft = false
	var previous := on_arrive
	on_arrive = Callable()
	if previous.is_valid():
		previous.call(false)
