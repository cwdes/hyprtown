extends Node3D
## Footsteps in the Nordic world (docs/research/case_studies_life.md, action 8; DECISIONS 114): weight underfoot, kept
## quiet (Firewatch's, under everything else). Each step sounds from what is under the foot (scripts/nordic/surfaces.gd:
## timber boards, oak floors, concrete, granite, moss and heath, gravel), cut from one recording per surface; yours
## centred, quiet, with a room's reverb indoors; the walking bodies' (the residents) from their feet, quieter still,
## through the glass when you are inside and they are not.
##
## Steps follow walking only, and walking only as seen: the distance a body really covers (a body that is carried, sits
## or stands still makes none), so a step is never a sign of anything but a body crossing the ground; nothing here reads
## a record. Your steps come from your body's movement, with a heavier one when you land from a jump and a lighter last
## one when you stop; scripts/player.gd hears of each (footstep()) for the optional camera motion.
##
## Levels by measurement, as the ambience's (the owner has no speakers on now): every cut's level is its loudest 100 ms
## (RMS, dBFS; tools/sound_levels.py, steps()), and each surface's `level` is where that lands (dBFS, before the "?"
## sheet's Ambience volume): yours about 8 to 12 dB under the sea's bed, the others' a few dB under yours at two metres.
## Fetched with the ambience's sounds (tools/fetch_assets.py, CC0 from Freesound); without them the world is silent.
const Ambience = preload("res://scripts/nordic/ambience.gd")
const Surfaces = preload("res://scripts/nordic/surfaces.gd")

## Each surface: where a step lands (dBFS at full Ambience) and its cuts [file, start s, length s, level dBFS].
const STEPS := {
	"boards": [
		["steps_boards_399309.ogg", 2.79, 0.5, -37.9],
		["steps_boards_399309.ogg", 6.83, 0.5, -37.6],
		["steps_boards_399309.ogg", 10.32, 0.5, -36.8],
		["steps_boards_399309.ogg", 14.19, 0.5, -37.6],
		["steps_boards_399309.ogg", 21.85, 0.5, -37.1],
		["steps_boards_399309.ogg", 24.96, 0.31, -37.0],
		["steps_boards_399309.ogg", 27.42, 0.5, -36.7],
		["steps_boards_399309.ogg", 29.75, 0.42, -37.3],
		["steps_boards_399309.ogg", 35.27, 0.5, -37.1],
		["steps_boards_399309.ogg", 38.71, 0.5, -37.4],
		["steps_boards_399309.ogg", 40.24, 0.28, -36.8],
		["steps_boards_399309.ogg", 42.93, 0.4, -36.9],
		["steps_boards_399309.ogg", 49.53, 0.49, -37.7],
		["steps_boards_399309.ogg", 55.29, 0.3, -36.7],
	],
	"wood": [
		["steps_wood_164315.ogg", 1.58, 0.5, -36.6],
		["steps_wood_164315.ogg", 4.01, 0.5, -38.7],
		["steps_wood_164315.ogg", 7.13, 0.5, -35.3],
		["steps_wood_164315.ogg", 9.84, 0.5, -36.6],
		["steps_wood_164315.ogg", 12.69, 0.5, -39.4],
		["steps_wood_164315.ogg", 21.01, 0.46, -37.6],
		["steps_wood_164315.ogg", 22.17, 0.5, -37.0],
		["steps_wood_164315.ogg", 27.27, 0.35, -36.7],
		["steps_wood_164315.ogg", 31.96, 0.35, -34.4],
		["steps_wood_164315.ogg", 41.76, 0.34, -35.7],
		["steps_wood_164315.ogg", 42.75, 0.33, -34.2],
		["steps_wood_164315.ogg", 43.41, 0.34, -37.5],
		["steps_wood_164315.ogg", 43.75, 0.33, -37.2],
		["steps_wood_164315.ogg", 44.08, 0.4, -35.0],
	],
	"concrete": [
		["steps_concrete_546827.ogg", 3.53, 0.34, -28.1],
		["steps_concrete_546827.ogg", 16.43, 0.5, -28.7],
		["steps_concrete_546827.ogg", 19.39, 0.5, -28.6],
		["steps_concrete_546827.ogg", 24.4, 0.5, -29.2],
		["steps_concrete_546827.ogg", 28.46, 0.5, -28.1],
		["steps_concrete_546827.ogg", 36.65, 0.5, -28.6],
		["steps_concrete_546827.ogg", 37.68, 0.28, -28.9],
		["steps_concrete_546827.ogg", 44.81, 0.5, -28.4],
		["steps_concrete_546827.ogg", 45.9, 0.5, -29.2],
		["steps_concrete_546827.ogg", 59.96, 0.28, -28.7],
		["steps_concrete_546827.ogg", 64.37, 0.5, -28.4],
		["steps_concrete_546827.ogg", 74.65, 0.4, -29.2],
		["steps_concrete_546827.ogg", 81.27, 0.46, -28.6],
		["steps_concrete_546827.ogg", 81.73, 0.5, -28.3],
	],
	"rock": [
		["steps_rock_770084.ogg", 2.14, 0.5, -27.7],
		["steps_rock_770084.ogg", 3.47, 0.5, -28.9],
		["steps_rock_770084.ogg", 5.41, 0.5, -28.9],
		["steps_rock_770084.ogg", 6.73, 0.5, -27.8],
		["steps_rock_770084.ogg", 10.81, 0.5, -29.8],
		["steps_rock_770084.ogg", 14.11, 0.5, -28.4],
		["steps_rock_770084.ogg", 15.58, 0.5, -28.0],
		["steps_rock_770084.ogg", 17.09, 0.49, -29.0],
		["steps_rock_770084.ogg", 24.33, 0.39, -27.7],
		["steps_rock_770084.ogg", 26.24, 0.42, -28.6],
		["steps_rock_770084.ogg", 29.4, 0.48, -28.7],
		["steps_rock_770084.ogg", 30.71, 0.39, -27.7],
		["steps_rock_770084.ogg", 34.86, 0.49, -28.7],
		["steps_rock_770084.ogg", 35.35, 0.46, -30.0],
	],
	"moss": [
		["steps_moss_770095.ogg", 3.81, 0.5, -33.9],
		["steps_moss_770095.ogg", 4.31, 0.49, -33.4],
		["steps_moss_770095.ogg", 4.8, 0.5, -33.3],
		["steps_moss_770095.ogg", 5.67, 0.5, -32.9],
		["steps_moss_770095.ogg", 11.18, 0.5, -34.0],
		["steps_moss_770095.ogg", 11.68, 0.49, -33.4],
		["steps_moss_770095.ogg", 12.17, 0.5, -33.2],
		["steps_moss_770095.ogg", 13.04, 0.5, -32.9],
		["steps_moss_770095.ogg", 17.66, 0.5, -33.4],
		["steps_moss_770095.ogg", 18.96, 0.38, -34.1],
		["steps_moss_770095.ogg", 20.15, 0.5, -31.6],
		["steps_moss_770095.ogg", 24.38, 0.38, -34.0],
		["steps_moss_770095.ogg", 25.57, 0.5, -31.6],
		["steps_moss_770095.ogg", 32.4, 0.5, -31.2],
	],
	"gravel": [
		["steps_gravel_825854.ogg", 6.03, 0.5, -31.5],
		["steps_gravel_825854.ogg", 11.99, 0.48, -29.9],
		["steps_gravel_825854.ogg", 12.75, 0.49, -30.6],
		["steps_gravel_825854.ogg", 13.85, 0.5, -31.6],
		["steps_gravel_825854.ogg", 14.67, 0.5, -31.5],
		["steps_gravel_825854.ogg", 15.17, 0.5, -30.8],
		["steps_gravel_825854.ogg", 18.46, 0.37, -30.0],
		["steps_gravel_825854.ogg", 20.6, 0.5, -31.3],
		["steps_gravel_825854.ogg", 21.16, 0.36, -29.8],
		["steps_gravel_825854.ogg", 25.42, 0.29, -31.6],
		["steps_gravel_825854.ogg", 30.11, 0.46, -30.2],
		["steps_gravel_825854.ogg", 32.9, 0.5, -29.9],
		["steps_gravel_825854.ogg", 34.47, 0.5, -30.6],
		["steps_gravel_825854.ogg", 36.9, 0.48, -31.4],
	],
}
## Each surface's level (dBFS where a cut's loudest 100 ms lands, at full Ambience): soft ground quieter, gravel and the
## hollow boards a little louder.
const LEVELS := {"boards": -36.0, "wood": -38.0, "concrete": -38.0, "rock": -38.0, "moss": -41.0, "gravel": -36.5}
## The others' steps: this much under yours, at UNIT metres (falling 6 dB a doubling beyond), heard to REACH.
const OTHERS_DB := -3.0
const UNIT := 2.0
const REACH := 18.0
## A stride (metres between footfalls) at a pace of `speed` m/s: STRIDE.x + STRIDE.y * speed (yours: 1.6 m at a 5 m/s
## walk, 2.1 m at the 8.5 m/s run); a body's own at its pace, in proportion to its height.
const STRIDE := Vector2(0.9, 0.14)
const BODY_STRIDE := 0.42
## A landing after this long in the air is a heavier step (dB); the last step when you stop, a lighter one.
const AIRBORNE := 0.25
const LANDING_DB := 3.0
const LAST_DB := -4.0
## Moved further than this in a tick: carried or put down (a teleport), not walked.
const JUMP := 2.0

var world: Node
var surfaces: Surfaces
var ambience: Node
## Your steps' players (two, so a step's tail is not cut by the next) and the walking bodies' (positional, a few).
var _mine: Array[AudioStreamPlayer] = []
var _theirs: Array[AudioStreamPlayer3D] = []
var _turn := 0
var _rng := RandomNumberGenerator.new()
var _clock := 0.0
## You: where your feet were, how far they have come since the last footfall, how long in the air, whether walking.
var _last := Vector3.INF
var _walked := 0.0
var _air := 0.0
var _pace := 0.0
var _moving := false
var _stride_walked := 1.6
## The bodies: {body: [where it was, metres since its last footfall]}.
var _bodies := {}
var _since_census := 10.0
## The last steps heard, for tests and the motion review: [{"who", "kind", "at", "db", "gain" (over the step's level)}], newest last (at most 32).
var heard: Array[Dictionary] = []
## How many steps of each kind, yours and theirs, and by whom ("you", or a body's contractor id).
var counts := {}
var counts_by := {}

func _init() -> void:
	name = "Footsteps"

func setup(owner_world: Node, owner_surfaces: Surfaces, owner_ambience: Node) -> void:
	world = owner_world
	surfaces = owner_surfaces
	ambience = owner_ambience
	_rng.seed = 108
	for k in 2:
		var player := AudioStreamPlayer.new()
		player.name = "Mine%d" % k
		player.bus = Ambience.BUS
		add_child(player)
		_mine.append(player)
	for k in 4:
		var player := AudioStreamPlayer3D.new()
		player.name = "Theirs%d" % k
		player.bus = Ambience.OUTSIDE_BUS
		# A room's area sends a step inside it to the room's reverb.
		player.area_mask = Ambience.ROOM_LAYER
		player.unit_size = UNIT
		player.max_distance = REACH
		player.attenuation_model = AudioStreamPlayer3D.ATTENUATION_INVERSE_DISTANCE
		player.attenuation_filter_cutoff_hz = 6000.0
		player.attenuation_filter_db = -12.0
		player.doppler_tracking = AudioStreamPlayer3D.DOPPLER_TRACKING_DISABLED
		player.max_db = 0.0
		add_child(player)
		_theirs.append(player)

func _physics_process(delta: float) -> void:
	_clock += delta
	var player := world.get("player") as Node3D if world else null
	if player and player.is_inside_tree():
		_you(player, delta)
	_since_census += delta
	if _since_census > 3.0:
		_since_census = 0.0
		_census()
	_others()

# ---- you -------------------------------------------------------------------------------------------------------------

func _you(player: Node3D, delta: float) -> void:
	var p := player.global_position
	if _last == Vector3.INF or Vector2(p.x - _last.x, p.z - _last.z).length() > JUMP or player.get("held") == true:
		_last = p
		_walked = 0.0
		_moving = false
		return
	var moved := Vector2(p.x - _last.x, p.z - _last.z).length()
	_last = p
	_pace = lerpf(_pace, moved / maxf(delta, 0.001), 1.0 - exp(-delta / 0.15))
	var hit := _ground(p, [(player as CollisionObject3D).get_rid()] if player is CollisionObject3D else [])
	# In the air: nothing under the feet, or a body rising or falling off the floor (a jump's top is higher than the ray
	# reaches down).
	var body := player as CharacterBody3D
	var grounded := not hit.is_empty() and not (body != null and not body.is_on_floor() and absf(body.velocity.y) > 0.5)
	if hit.is_empty() or not grounded:
		_air += delta
		return
	if _air > AIRBORNE:
		# Down from a jump (or a drop): both feet, heavier.
		_air = 0.0
		_walked = 0.0
		_step_mine(hit, LANDING_DB, 1.4)
		return
	_air = 0.0
	if _pace < 0.3:
		if _moving and _walked > _stride_walked * 0.35:
			# The foot that comes alongside as you stop.
			_step_mine(hit, LAST_DB, 0.6)
		_moving = false
		_walked = 0.0
		return
	_walked += moved
	if not _moving:
		# Setting off: the first foot goes down almost at once.
		_moving = true
		_walked = stride(_pace) * 0.65
	_stride_walked = stride(_pace)
	if _walked >= _stride_walked:
		_walked -= _stride_walked
		_step_mine(hit, 0.0, 1.0)

## Metres between footfalls at `speed` m/s.
static func stride(speed: float) -> float:
	return STRIDE.x + STRIDE.y * speed

func _step_mine(hit: Dictionary, gain_db: float, weight: float) -> void:
	var kind := surfaces.kind_at(hit) if surfaces else "rock"
	var player := _mine[_turn % _mine.size()]
	_turn += 1
	# Indoors your steps sound in the room (its reverb), not through the glass.
	player.bus = Ambience.ROOM_BUS if ambience and ambience.get("inside") == true else Ambience.BUS
	var db := _play(player, kind, gain_db)
	_log("you", kind, hit["position"], db, gain_db)
	var you: Node = world.get("player") if world else null
	if you and you.has_method("footstep"):
		you.footstep(weight)

# ---- the walking bodies ----------------------------------------------------------------------------------------------

## The Nordic bodies with legs (scripts/contractor.gd puts them in "nordic_bodies"), yours left out.
func _census() -> void:
	var now := {}
	for body: Node in get_tree().get_nodes_in_group("nordic_bodies"):
		if body is Node3D and body.is_inside_tree():
			now[body] = _bodies.get(body, [Vector3.INF, 0.0])
	_bodies = now

func _others() -> void:
	var ear := Ambience.ear(self)
	if ear == Vector3.INF:
		return
	for key in _bodies.keys():
		if not is_instance_valid(key) or not (key as Node3D).is_inside_tree() or not (key as Node3D).is_visible_in_tree():
			_bodies.erase(key)
			continue
		var body := key as Node3D
		var state: Array = _bodies[body]
		var p := body.global_position
		var was: Vector3 = state[0]
		state[0] = p
		if was == Vector3.INF or p.distance_to(ear) > REACH:
			state[1] = 0.0
			continue
		var moved := Vector2(p.x - was.x, p.z - was.z).length()
		if moved > JUMP * 0.5 or str(body.get("activity")) not in ["walk", "run"]:
			state[1] = 0.0
			continue
		state[1] = float(state[1]) + moved
		var height := float(body.get("height")) if body.get("height") else 1.75
		# The body's own step as it is now (a tread on stairs, a jog's shorter than its clip's; DECISIONS 261), else one
		# from its height.
		var step := float(body.call("step_length")) if body.has_method("step_length") else 0.0
		if step < 0.15:
			step = BODY_STRIDE * height * (1.6 if str(body.get("activity")) == "run" else 1.0)
		if float(state[1]) >= step:
			state[1] = float(state[1]) - step
			var hit := _ground(p + Vector3(0, 0.05, 0), [])
			if not hit.is_empty():
				_step_theirs(body, hit)

func _step_theirs(body: Node3D, hit: Dictionary) -> void:
	var kind := surfaces.kind_at(hit) if surfaces else "rock"
	var player: AudioStreamPlayer3D = null
	for candidate in _theirs:
		if not candidate.playing:
			player = candidate
			break
	if player == null:
		return
	player.global_position = hit["position"] + Vector3(0, 0.05, 0)
	var db := _play(player, kind, OTHERS_DB)
	_log(str(body.get("contractor_id")), kind, hit["position"], db, OTHERS_DB)

# ---- sound -----------------------------------------------------------------------------------------------------------

## What is under `p` (a ray from just above it to a little below): the hit, or {} in the air.
func _ground(p: Vector3, exclude: Array) -> Dictionary:
	var query := PhysicsRayQueryParameters3D.create(p + Vector3(0, 0.3, 0), p - Vector3(0, 0.35, 0))
	query.exclude = exclude
	return get_world_3d().direct_space_state.intersect_ray(query)

## Plays a cut of `kind` on `player` at its level (+ `gain_db`), a little varied; returns the gain it played at.
func _play(player: Node, kind: String, gain_db: float) -> float:
	var cuts: Array = STEPS.get(kind, STEPS["rock"])
	var cut: Array = cuts[_rng.randi() % cuts.size()]
	var db := float(LEVELS.get(kind, -38.0)) - float(cut[3]) + gain_db + _rng.randf_range(-2.0, 1.0)
	counts[kind] = int(counts.get(kind, 0)) + 1
	if not Ambience.audible:
		return db
	var sound := Ambience.stream_file(str(cut[0]))
	if sound == null:
		return db
	player.set("stream", sound)
	player.set("volume_db", db)
	player.set("pitch_scale", _rng.randf_range(0.94, 1.06))
	player.call("play", float(cut[1]))
	var tween := create_tween()
	var length := float(cut[2]) / float(player.get("pitch_scale"))
	tween.tween_interval(maxf(length - 0.06, 0.0))
	tween.tween_property(player, "volume_db", db - 30.0, 0.06)
	tween.tween_callback(Callable(player, "stop"))
	return db

func _log(who: String, kind: String, at: Vector3, db: float, gain: float) -> void:
	counts_by[who] = int(counts_by.get(who, 0)) + 1
	heard.append({"who": who, "kind": kind, "at": at, "db": db, "gain": gain, "time": _clock})
	if heard.size() > 32:
		heard.pop_front()
