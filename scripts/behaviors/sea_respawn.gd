extends Node
## No invisible wall at the sea anywhere: the player's wading limit (player.gd's wade_limit, on while its `sea_level` is
## set) is switched off for good, so from any rock, beach, deck or boardwalk a step or a jump into the sea is taken.
## Someone whose feet go deeper than wading (`wade` and a little) is put back on the nearest solid ground: the closest
## point of the navigation mesh with ground above the sea all round it, else where they last stood safely, else home.
## No fall damage; they keep facing the way they were. It reads as falling in, not a jump cut: a splash where they went
## in and the view going dark green-black over a third of a second, then back on the ground as it comes up again
## (DECISIONS 181). Nothing happens in a world without a sea.

## Below wading depth by this much (m) more, someone is in the water.
const IN_WATER := 0.05
## A safe spot has ground no lower than the sea within this much (m) of it on every side, so the body doesn't slip off.
const SAFE_RING := 0.45
## A new safe spot is kept only this far (m) from the last one, so the rays aren't cast every tick.
const SAFE_STEP := 0.25
## How far (m) from where they went in the navigation mesh's nearest point may be; further, the last safe spot is used.
const NEAREST_REACH := 40.0

## Emitted when the player has been put back on solid ground, with where.
signal returned(at: Vector3)
## Emitted when the player goes under (the splash), with where.
signal went_under(at: Vector3)

## Going under: seconds from the splash to being back on the ground (the view going dark meanwhile, in UNDER), then
## SURFACE seconds for the view to come back up.
const SINK := 0.35
const SURFACE := 0.5
const UNDER := Color(0.02, 0.07, 0.08)
var sinking := 0.0

var world: Node
var navigation: NavigationRegion3D
## The sea's surface and the wading depth the world gave the player, or NAN when there is no sea. The player's own copy
## of `sea_level` is NAN from setup on (no wading limit), so this is where the sea is known.
var sea_level := NAN
var wade := 0.35
## Where the player last stood with solid ground all round, or nowhere yet.
var last_safe := Vector3.INF

func setup(w: Node) -> void:
	world = w
	var player := player_body()
	var environment := world.get_node_or_null("Environment")
	if player == null or environment == null or not ("sea_level" in player) or is_nan(float(player.get("sea_level"))):
		return
	sea_level = float(player.get("sea_level"))
	wade = float(player.get("wade"))
	navigation = environment.get_node_or_null("Navigation") as NavigationRegion3D
	player.set("sea_level", NAN)

func _physics_process(delta: float) -> void:
	if is_nan(sea_level):
		return
	var player := player_body() as CharacterBody3D
	if player == null:
		return
	var feet := player.global_position
	if sinking > 0.0:
		# Gone under: the splash, the view going dark, then back on the ground.
		sinking -= delta
		player.velocity.x *= 0.85
		player.velocity.z *= 0.85
		if sinking <= 0.0:
			sinking = 0.0
			bring_back(player)
		return
	# Checked every tick whatever the body is doing, so a fall from a high rock is caught as soon as it is under.
	if feet.y < sea_level - wade - IN_WATER:
		go_under(player)
		return
	if not player.is_on_floor():
		return  # in the air: as it was when the feet left the ground
	if (last_safe.is_finite() and flat(feet, last_safe) < SAFE_STEP) or not safe(feet):
		return
	last_safe = feet

## Fallen in: a splash where they went in, the view going dark (the deep water's colour) over SINK seconds, then
## bring_back() (DECISIONS 181: the owner asked that the way back read clearly, not as a jarring teleport).
func go_under(player: CharacterBody3D) -> void:
	sinking = SINK
	var ambience = world.get("ambience") if world else null
	if ambience != null and ambience.has_method("play_shot"):
		ambience.play_shot("splash", Vector3(player.global_position.x, sea_level, player.global_position.z))
	if player.has_method("fade_out"):
		player.call("fade_out", SINK, UNDER)
	went_under.emit(player.global_position)

## Puts the player on the nearest solid ground, still facing the way they were.
func bring_back(player: CharacterBody3D) -> void:
	var from := player.global_position
	var at := nearest_ground(from)
	if not at.is_finite():
		var home: Vector3 = player.get("home")
		at = last_safe if last_safe.is_finite() else home
	var facing := -player.global_basis.z
	facing.y = 0.0
	if facing.length() < 0.01:
		facing = Vector3.FORWARD
	var camera := player.get("camera") as Camera3D
	var pitch := camera.rotation.x if camera else 0.0
	player.call("teleport_to", at, at + facing.normalized() * 10.0)
	if camera:
		camera.rotation.x = pitch
	if player.has_method("fade_in"):
		player.call("fade_in", SURFACE)
	returned.emit(at)

## The navigation mesh's point nearest `from` with ground above the sea under it (the feet there), or INF.
func nearest_ground(from: Vector3) -> Vector3:
	if navigation == null or not navigation.is_inside_tree():
		return Vector3.INF
	var map := navigation.get_navigation_map()
	if NavigationServer3D.map_get_iteration_id(map) == 0:
		return Vector3.INF
	var point := NavigationServer3D.map_get_closest_point(map, from)
	if point.distance_to(from) > NEAREST_REACH:
		return Vector3.INF
	# The mesh's edge keeps only a body's radius from a deck's or the shore's edge: step on away from the water until
	# there is ground all round.
	var away := Vector3(point.x - from.x, 0.0, point.z - from.z)
	away = away.normalized() if away.length() > 0.01 else Vector3.ZERO
	for step: float in [0.0, 0.3, 0.6, 0.9, 1.2]:
		var under := ground_at(point + away * step, 1.0, 1.5)
		if under.is_empty() or (under["position"] as Vector3).y < sea_level:
			continue
		var at: Vector3 = (under["position"] as Vector3) + Vector3(0.0, 0.05, 0.0)
		if safe(at):
			return at
	return Vector3.INF

## Whether the ground right under `feet` and SAFE_RING to every side is no lower than the sea.
func safe(feet: Vector3) -> bool:
	for offset: Vector3 in [Vector3.ZERO, Vector3(SAFE_RING, 0, 0), Vector3(-SAFE_RING, 0, 0), Vector3(0, 0, SAFE_RING), Vector3(0, 0, -SAFE_RING)]:
		var under := ground_at(feet + offset, 0.6, 1.2)
		if under.is_empty() or (under["position"] as Vector3).y < sea_level:
			return false
	return true

## What a ray finds from `above` metres over `at` down to `below` metres under it (the player left out), or {}.
func ground_at(at: Vector3, above: float, below: float) -> Dictionary:
	var player := player_body() as CollisionObject3D
	if player == null:
		return {}
	var query := PhysicsRayQueryParameters3D.create(at + Vector3(0.0, above, 0.0), at - Vector3(0.0, below, 0.0))
	query.exclude = [player.get_rid()]
	return player.get_world_3d().direct_space_state.intersect_ray(query)

func flat(a: Vector3, b: Vector3) -> float:
	return Vector2(a.x - b.x, a.z - b.z).length()

## The user's body, if it is in the world (its origin is at the feet).
func player_body() -> Node3D:
	var player = world.get("player") if world else null
	if is_instance_valid(player) and player is Node3D and player.is_inside_tree():
		return player
	return null
