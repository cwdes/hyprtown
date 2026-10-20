extends Marker3D
## One place to sit (DECISIONS 102): a marker on a seat's surface where the sitter's hips rest, facing the way they
## face (-Z, as the props do), carried by the furniture it belongs to. A sofa has a marker per cushion, a bench one per
## sitter. Seats are found from the furniture's own data (scripts/seating/seat_spots.gd), never hand-placed one by one;
## scripts/seating/seating.gd lets the player sit on them and scripts/seating/sitter.gd poses whoever sits.
##
## Presentation and a claim, nothing more: sitting grants nothing, and a seat someone (the player, an agent) is using
## is occupied until they get up.
signal occupancy_changed(seat: Node3D)

const GROUP := "seats"
## The kinds, which choose the pose (scripts/seating/sitter.gd) and the eye: an upright chair, a lounge chair (low and
## reclined), a sofa's cushion, a bench (no back), a stool (high, any way round) or an edge (a ledge or a step).
const KINDS := ["upright", "lounge", "sofa", "bench", "stool", "edge"]

## One of KINDS.
@export var kind := "upright"
## What it is part of, for the prompt ("Sit on the sofa"): a prop's name (assets/nordic/props) or a room's own seat.
@export var furniture := ""
## The seat's surface over the floor here (metres): the marker is on the surface, the floor this far below it.
@export var seat_height := 0.45
## How far the sitter leans back (radians): a lounge chair's sling, a sofa's soft back.
@export var recline := 0.0
## Whether it has a back to lean on (a chair, a sofa) or none (a bench, a stool): one with a back is sat on from the
## front or the side, never climbed into from behind.
@export var backed := true
## A stool turns: you sit facing whichever way you came to it, not the way it was placed.
@export var any_facing := false
## How far the seat's front edge is ahead of the marker (metres): the knees go over it.
@export var depth := 0.4
## Where the hands rest, in the seat's frame: an armrest each [left, right], or empty for the thighs.
@export var rests: Array = []
## The screen this seat faces, if any (a live window, a TV): sitting here, the screen key uses it
## (scripts/browser/screen_use.gd screen_in_view()). Null for most seats.
var screen: Node3D
## Who sits here (the player's body, an agent's), or null while it is free.
var occupant: Object

func _enter_tree() -> void:
	add_to_group(GROUP)

func is_free() -> bool:
	return occupant == null or not is_instance_valid(occupant)

## Takes the seat for `who`; false if someone else has it.
func claim(who: Object) -> bool:
	if not is_free() and occupant != who:
		return false
	occupant = who
	occupancy_changed.emit(self)
	return true

## Gives the seat up, if `who` has it.
func release(who: Object) -> void:
	if occupant == who:
		occupant = null
		occupancy_changed.emit(self)

## The floor under the sitter's hips (the seat's surface less its height).
func floor_point() -> Vector3:
	return global_transform * Vector3(0.0, -seat_height, 0.0)

## The way the sitter faces, level.
func forward() -> Vector3:
	var ahead := -global_basis.z
	ahead.y = 0.0
	return ahead.normalized() if ahead.length() > 0.001 else Vector3.FORWARD

## "the sofa", "the bench", "the reading chair": what the prompt says.
func label() -> String:
	var named: String = NAMES.get(furniture, NAMES.get(kind, "seat"))
	return "the " + named

## "Sit on the sofa", "Sit in the lounge chair".
func prompt() -> String:
	return ("Sit in " if furniture in INTO else "Sit on ") + label()

const NAMES := {
	"sofa": "sofa", "sofa_dark": "sofa", "lounge_sofa": "sofa", "armchair": "armchair", "lounge_chair": "lounge chair",
	"deck_chair": "deck chair", "dining_chair": "chair", "bar_stool": "stool", "shop_stool": "stool", "bench": "bench",
	"window_bench": "window seat", "reading_chair": "reading chair", "walnut_chair": "chair", "desk_chair": "desk chair",
	"council_chair": "chair", "council_chair_owner": "chair at the head of the table", "council_bench": "bench",
	"kline": "kline", "cafe_chair": "café chair", "camp_chair": "camp chair", "camp_stool": "camp stool", "swivel_chair": "swivel chair",
	"upright": "chair", "lounge": "lounge chair", "stool": "stool", "edge": "edge",
}
## Seats you sit in rather than on.
const INTO := ["armchair", "lounge_chair", "deck_chair", "reading_chair", "desk_chair", "council_chair_owner"]
