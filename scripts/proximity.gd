extends RefCounted
## The four proximity zones (docs/research/hci_thesis.md move 4, after Vogel & Balakrishnan's interactive public
## ambient displays): what a thing in the world shows depends on how near you are, the same way everywhere. Shared by
## the world (explainers) and the interface (the
## E prompt's reach: world.gd's INTERACT_RANGE is ACT_REACH). docs/NORDIC_LAYOUT.md, "Proximity zones", is the contract
## for future work.
##
##   zone       distance              what it shows                                     verb
##   GLANCE     across the water      read only, at a glance: is something there,       glance
##              (beyond NOTICE)       does something need me (a lit hall, an upright
##                                    card's amber edge, the sky display)
##   NOTICE     walking up (≤ 15 m)   one word or one line: an agent's state word, the  notice
##                                    table's plaque ("4 things since you left")
##   READ       at the table (≤ 3 m)  the objects themselves, legibly: tokens' and      read
##                                    markers' engraved words, the plaques under you
##   ACT        E or a name           voice, chat, the 2D twin, approvals: the only     act
##                                    zone where anything changes
##
## ACT is never reached by distance alone: you press E within ACT_REACH, or address the agent by name (voice,
## DECISIONS 97). Nothing comes forward on its own except a real record (an approval, a question, a finished task).
##
##   const Proximity = preload("res://scripts/proximity.gd")
##   var zone := Proximity.zone(player.global_position, table.global_position)
##   label.visible = Proximity.shows(zone, Proximity.READ)
const GLANCE := 0
const NOTICE := 1
const READ := 2
const ACT := 3
const NAMES := ["glance", "notice", "read", "act"]
## Within this you notice (the implicit zone): walking up to a pavilion, or into a room.
const NOTICE_RANGE := 15.0
## Within this you read (the subtle zone): standing at a table.
const READ_RANGE := 3.0
## Within this E acts on the nearest thing (the personal zone's reach; the interface's prompt shows it).
const ACT_REACH := 4.2
## Facing a thing: within this many degrees of where you look, on the level.
const FACING_DEGREES := 50.0

## The zone you are in for a thing at `target`, from `viewer` (horizontal distance: a table below you is as near as
## one beside you). `engaged`: you have pressed E at it or addressed it by name.
static func zone(viewer: Vector3, target: Vector3, engaged := false) -> int:
	if engaged:
		return ACT
	var apart := Vector2(target.x - viewer.x, target.z - viewer.z).length()
	if apart <= READ_RANGE:
		return READ
	if apart <= NOTICE_RANGE:
		return NOTICE
	return GLANCE

## Whether something drawn for `layer` shows in `zone`: each zone shows its own layer and every farther one.
static func shows(zone_now: int, layer: int) -> bool:
	return zone_now >= layer

static func name_of(zone_now: int) -> String:
	return NAMES[clampi(zone_now, 0, NAMES.size() - 1)]

## Whether `eye` (a camera or a body: it looks along -Z) faces `target` on the level within `degrees`.
static func facing(eye: Transform3D, target: Vector3, degrees := FACING_DEGREES) -> bool:
	var ahead := -eye.basis.z
	var to := target - eye.origin
	var flat_ahead := Vector2(ahead.x, ahead.z)
	var flat_to := Vector2(to.x, to.z)
	if flat_ahead.length() < 0.001 or flat_to.length() < 0.001:
		return true
	return rad_to_deg(absf(flat_ahead.angle_to(flat_to))) <= degrees
