extends Node
## Sits a body down on a seat and gets it up again (DECISIONS 102, 104): a contractor body (scripts/contractor.gd, a Nordic
## figure on the mannequin's skeleton) plays the mannequin's Sitting_Enter, Sitting_Idle and Sitting_Exit clips, and a
## SitPose (scripts/seating/sit_pose.gd) fits the seated pose to the seat: the hips on its surface, the lean of its
## back, the feet on the floor or a stool's ring, the hands on its armrests or the thighs. The player's own body uses
## it (scripts/seating/seating.gd), and so may anyone else's: it is presentation, never a sign of work.
##
##   var sitter := Sitter.attach(body)       # a child of the body
##   sitter.sit(seat)                        # sits down over ENTER_SECONDS (0: at once); `sat` when seated
##   sitter.rise()                           # gets up over EXIT_SECONDS; `risen` when standing
##
## It places the body: seated, its root stands on the floor in front of the seat (where the clip stands before it
## sits), facing the way the seat faces. It claims nothing: whoever uses it claims the seat.
const SitPose = preload("res://scripts/seating/sit_pose.gd")
const SeatSpots = preload("res://scripts/seating/seat_spots.gd")

signal sat
signal risen

## How long sitting down and getting up take (seconds), the clips played faster to fit: short, as the clips are slow.
const ENTER_SECONDS := 0.9
const EXIT_SECONDS := 0.7
## The hips bone over the seat's surface (metres, before the body's scale): the sit bones are below it.
const PELVIS := 0.1
## The ankle over the floor with the foot flat (the clips' own).
const ANKLE := 0.1
## A stool's foot ring: the ankle this far over it, the feet this far ahead of the hips.
const RING_ANKLE := 0.07
const RING_AHEAD := 0.2
## The knees come at least this far over a hard seat's front edge: a body whose thighs are too short for a deep seat
## sits that much further forward. On a soft one (a sofa's cushion, a lounge chair's sling) the knees may stop this far
## short of it instead (the front of the cushion gives under the calves), so the body sinks back against the back
## rather than perching forward and leaning back.
const KNEE_OVER := 0.04
const SOFT_KNEE_SHORT := 0.1
const SOFT := ["sofa", "lounge"]
## The body's back behind its hips bone (metres): how far ahead of a backrest the hips sit. A soft back gives this much
## under it.
const BACK_DEPTH := 0.11
const BACK_GIVE := 0.03
## How far a soft seat gives under the hips beyond its marker (metres): the marker is the cushion's top less its spec's
## sink (scripts/seating/seat_spots.gd), where the cushion is still firm enough to stand a hand on; the hips sink this
## much further into it.
const GIVE := {"sofa": 0.04, "lounge": 0.015, "armchair": 0.025, "reading_chair": 0.02, "window_bench": 0.02}
## How each kind of seat is sat on, in POSES[kind][variant]: the lower back's slump (radians), each knee's inside angle
## (degrees: about square on a chair, open in a lounge chair) or how the legs lie ("crossed": the ankles crossed, the
## left over the right; "ankle_on_knee": the left ankle resting on the right knee, its knee fallen out; "ring": both feet on a stool's ring; "one_down": one foot on
## the ring, the other reaching the floor), and where the hands lie [left, right] ("rest" an armrest, where the seat has
## them, else the thigh; "thigh", "lap", "seat" beside the hip, "shin" on the crossed leg's shin). A sitter's variant is
## chosen from its seat and its body, so two people on one bench sit differently and one person sits the same way each
## time; a seat's "pose_variant" metadata chooses (screenshots, tests).
const POSES := {
	"upright": [
		{"slump": 0.08, "bend": [92.0, 99.0], "hands": ["rest", "rest"]},
		{"slump": 0.1, "bend": [97.0, 90.0], "hands": ["rest", "thigh"]},
		{"slump": 0.12, "bend": [95.0, 104.0], "hands": ["lap", "lap"]},
	],
	"lounge": [
		{"slump": 0.12, "legs": "crossed", "bend": [128.0, 128.0], "hands": ["rest", "rest"]},
		{"slump": 0.14, "legs": "ankle_on_knee", "bend": [0.0, 104.0], "hands": ["shin", "rest"]},
		{"slump": 0.12, "bend": [112.0, 120.0], "spread": 0.21, "hands": ["lap", "rest"]},
	],
	"sofa": [
		{"slump": 0.2, "bend": [104.0, 112.0], "spread": 0.18, "hands": ["thigh", "seat"]},
		{"slump": 0.18, "legs": "crossed", "bend": [122.0, 122.0], "hands": ["lap", "lap"]},
		{"slump": 0.22, "bend": [110.0, 100.0], "spread": 0.19, "hands": ["seat", "thigh"]},
	],
	"bench": [
		{"slump": 0.2, "bend": [94.0, 101.0], "hands": ["thigh", "thigh"]},
		{"slump": 0.14, "bend": [108.0, 78.0], "hands": ["seat", "seat"]},
		{"slump": 0.22, "legs": "crossed", "bend": [104.0, 104.0], "hands": ["lap", "lap"]},
	],
	"stool": [
		{"slump": 0.16, "legs": "ring", "hands": ["thigh", "thigh"]},
		{"slump": 0.14, "legs": "one_down", "bend": [0.0, 150.0], "hands": ["lap", "lap"]},
	],
	"edge": [
		{"slump": 0.2, "bend": [112.0, 118.0], "hands": ["thigh", "seat"]},
		{"slump": 0.22, "legs": "crossed", "bend": [118.0, 118.0], "hands": ["thigh", "thigh"]},
	],
}
## The ankles apart (each off the middle) unless a pose says how far.
const FEET_APART := 0.14
## The fingers' bend at each joint (degrees): open and resting, a little more curled where they hang (over a knee).
const CURL := {"rest": 22.0, "thigh": 16.0, "lap": 20.0, "seat": 10.0, "shin": 26.0}
## A hand on the seat beside the hip: this far out from the middle, this far ahead of the hips.
const BESIDE := Vector2(0.27, 0.04)
## The eye, from the head bone, in its frame (up the head, out the face).
const EYE := Vector3(0.0, 0.085, 0.1)

var body: Node3D
var skeleton: Skeleton3D
var animation: AnimationPlayer
var pose: SitPose
## The seat sat on (or being sat on, or got up from), and the way the body faces on it.
var seat: Node3D
var facing := Vector3.FORWARD
## "standing", "sitting" (going down), "seated" or "rising".
var phase := "standing"
var _clock := 0.0
var _length := 0.0
## Where the clip holds the hips when seated (the skeleton's space), and the legs' lengths.
var seated_hips := Vector3(0.0, 0.57, -0.35)
var _thigh := 0.42
var _shin := 0.45

## A sitter for `body` (a contractor body with a skeleton and its animation player), added as its child.
static func attach(target: Node3D) -> Node:
	var made: Node = load("res://scripts/seating/sitter.gd").new()
	made.name = "Sitter"
	made.body = target
	target.add_child(made)
	return made

func _ready() -> void:
	skeleton = body.get("skeleton") as Skeleton3D
	animation = body.get("player") as AnimationPlayer
	set_process(false)
	if skeleton == null or animation == null:
		push_warning("Sitter: %s has no skeleton to sit with." % body.name)
		return
	pose = SitPose.new()
	pose.name = "SitPose"
	pose.influence = 0.0
	pose.active = false
	# Someone resting glances about; the player's own body looks where the player does (scripts/seating/seating.gd).
	pose.glance = true
	# The fingers' straight turns, which the pose bends them from (open and resting, not the idle clip's half fist).
	var held := animation.get_animation("A_TPose") if animation.has_animation("A_TPose") else null
	if held:
		for track in held.get_track_count():
			var bone := String(held.track_get_path(track).get_subname(0))
			if held.track_get_type(track) == Animation.TYPE_ROTATION_3D and (bone.begins_with("DEF-f_") or bone.begins_with("DEF-thumb")):
				pose.straight[bone] = held.rotation_track_interpolate(track, 0.0)
	skeleton.add_child(pose)
	var idle := animation.get_animation("Sitting_Idle") if animation.has_animation("Sitting_Idle") else null
	if idle:
		var track := idle.find_track(NodePath("Rig/Skeleton3D:DEF-hips"), Animation.TYPE_POSITION_3D)
		if track >= 0:
			# The track is in the hips' parent's frame (the root bone's), scaled by the body's motion scale.
			var hips := skeleton.find_bone("DEF-hips")
			var parent := skeleton.get_bone_parent(hips)
			var frame := skeleton.get_bone_global_rest(parent) if parent >= 0 else Transform3D.IDENTITY
			seated_hips = frame * (idle.position_track_interpolate(track, 0.0) * skeleton.motion_scale)
	_thigh = _length_between("DEF-thigh.L", "DEF-shin.L")
	_shin = _length_between("DEF-shin.L", "DEF-foot.L")

func _length_between(from: String, to: String) -> float:
	var a := skeleton.find_bone(from)
	var b := skeleton.find_bone(to)
	if a < 0 or b < 0:
		return 0.45
	return skeleton.get_bone_global_rest(a).origin.distance_to(skeleton.get_bone_global_rest(b).origin)

## Sits down on `on` over `seconds` (0: at once), facing `face` if given (a stool turns), else as the seat faces.
func sit(on: Node3D, face := Vector3.ZERO, seconds := ENTER_SECONDS) -> void:
	if pose == null:
		return
	seat = on
	facing = face.normalized() if face.length() > 0.01 else on.forward()
	place()
	pose.active = true
	body.set("activity", "sit")
	if body.get("life") != null:
		# Not standing: the standing body's weight shifts and breath give way to the seated pose's.
		body.get("life").standing = false
	phase = "sitting"
	_clock = 0.0
	_length = maxf(seconds, 0.0)
	if _length <= 0.0:
		_seated()
		return
	_play("Sitting_Enter", _length)
	pose.influence = 0.0
	set_process(true)

## Gets up over `seconds` (0: at once).
func rise(seconds := EXIT_SECONDS) -> void:
	if pose == null or phase == "standing":
		return
	phase = "rising"
	_clock = 0.0
	_length = maxf(seconds, 0.0)
	if _length <= 0.0:
		_stood()
		return
	_play("Sitting_Exit", _length)
	set_process(true)

## Finishes sitting down or getting up now (skipping the rest of the motion).
func finish() -> void:
	if phase == "sitting":
		_seated()
	elif phase == "rising":
		_stood()

func _process(delta: float) -> void:
	_clock += delta
	var t := clampf(_clock / maxf(_length, 0.001), 0.0, 1.0)
	if phase == "sitting":
		# The fitted pose comes in as the hips near the seat.
		pose.influence = smoothstep(0.3, 1.0, t)
		if t >= 1.0:
			_seated()
	elif phase == "rising":
		pose.influence = 1.0 - smoothstep(0.0, 0.55, t)
		if t >= 1.0:
			_stood()
	else:
		set_process(false)

func _seated() -> void:
	set_process(false)
	phase = "seated"
	pose.influence = 1.0
	animation.speed_scale = 1.0
	animation.play("Sitting_Idle", 0.15)
	sat.emit()

func _stood() -> void:
	set_process(false)
	phase = "standing"
	pose.influence = 0.0
	pose.active = false
	animation.speed_scale = 1.0
	body.set("activity", "")
	if body.has_method("set_activity"):
		body.call("set_activity", "idle")
	else:
		animation.play("Idle", 0.2)
	risen.emit()

func _play(clip: String, seconds: float) -> void:
	if not animation.has_animation(clip):
		return
	animation.play(clip, 0.1)
	animation.seek(0.0, true)
	animation.speed_scale = animation.get_animation(clip).length / seconds

## Puts the body in front of the seat facing `facing` (its root where the clip stands before sitting down) and aims the
## pose at the seat: the hips on its surface, the feet on the floor or the ring, the hands on its armrests or thighs.
func place() -> void:
	var turn := Basis(Vector3.UP, atan2(facing.x, facing.z))
	var on_floor: Vector3 = seat.floor_point()
	var hips_at: Vector3 = seat.global_position
	var kind: String = seat.kind
	var plan := plan_for(kind)
	var slump := float(plan.get("slump", 0.1))
	var soft: bool = kind in SOFT
	# Back against the backrest, where the seat's own mesh has one (scripts/seating/seat_spots.gd measured it): the hips
	# as far ahead of it as the back is deep, leaning back as it leans (within reason of what the seat says).
	var lean: float = seat.recline
	var behind := 0.0
	if seat.has_meta("back") and not seat.any_facing:
		var back: Vector2 = seat.get_meta("back")
		if not is_nan(back.y):
			lean = clampf(back.y, seat.recline - 0.1, seat.recline + 0.15)
		behind = back.x + (BACK_GIVE if soft else 0.0) - BACK_DEPTH - (SeatSpots.BACK_LOW - PELVIS) * tan(lean)
	var short: float = seat.depth + behind - (_thigh + (SOFT_KNEE_SHORT if soft else -KNEE_OVER))
	if short > 0.0 and not seat.any_facing:
		behind -= short
	hips_at -= facing * behind
	body.global_transform = Transform3D(turn, Vector3(hips_at.x, on_floor.y, hips_at.z) + facing * -seated_hips.z)
	var to_skeleton := skeleton.global_transform.affine_inverse()
	var give: float = GIVE.get(seat.furniture, GIVE.get(kind, 0.0))
	var hips := to_skeleton * hips_at
	hips.y += PELVIS - give
	pose.hips = hips
	var side_lean := 1.0 if variant(2) == 0 else -1.0
	# Leaning on a back, the pelvis rolls back further than the back leans by about the slump, so the shoulders still
	# lie on it over the rounded lower back; with no back it rolls back a little under the slump.
	pose.recline = lean + slump * 0.9 if seat.backed else 0.06
	pose.slump = slump
	pose.tilt = 0.045 * side_lean
	pose.twist = 0.05 * side_lean
	pose.legs = _legs(plan, hips)
	var hands := []
	var places: Array = plan.get("hands", ["thigh", "thigh"])
	for side in 2:
		var on: String = places[side]
		var hand := {"on": on, "curl": CURL.get(on, 16.0)}
		if on == "rest":
			if seat.rests.size() == 2:
				# The sitter's left is the seat's -X (it faces -Z): rests are [left, right]. The wrist a little behind
				# where the palm lies.
				var rest: Vector3 = to_skeleton * (seat.global_transform * (seat.rests[side] as Vector3))
				hand["at"] = rest + Vector3(0.0, 0.035, -SitPose.WRIST_BACK)
			else:
				hand["on"] = "thigh"
				hand["curl"] = CURL["thigh"]
		elif on == "seat":
			var out := BESIDE.x if side == 0 else -BESIDE.x
			hand["at"] = Vector3(out, hips.y - PELVIS + give + 0.035, hips.z + BESIDE.y)
		hands.append(hand)
	pose.hands = hands

## The way this sitter sits on this kind of seat: one of POSES[kind], by variant().
func plan_for(kind: String) -> Dictionary:
	var choices: Array = POSES.get(kind, POSES["upright"])
	return choices[variant(choices.size())]

## Which of `count` ways to sit: the seat's "pose_variant" if it has one, else one chosen by the seat and the body (the
## same each time this body sits here).
func variant(count: int) -> int:
	if seat.has_meta("pose_variant"):
		return int(seat.get_meta("pose_variant")) % count
	return absi(hash(str(seat.get_path()) + "|" + str(body.name))) % count

## Each leg's place for `plan` (SitPose.legs), the hips at `hips` (the skeleton's space).
func _legs(plan: Dictionary, hips: Vector3) -> Array:
	var bend: Array = plan.get("bend", [95.0, 95.0])
	var apart: float = plan.get("spread", FEET_APART)
	var legs := []
	match str(plan.get("legs", "")):
		"ring":
			var ring: float = seat.get_meta("ring", 0.22)
			for side in 2:
				var out := 1.0 if side == 0 else -1.0
				legs.append({"at": Vector3(0.13 * out, ring + RING_ANKLE, hips.z + RING_AHEAD + 0.03 * out)})
		"one_down":
			# The left foot on the ring, the right reaching down to the floor ahead.
			var ring: float = seat.get_meta("ring", 0.22)
			legs.append({"at": Vector3(0.12, ring + RING_ANKLE, hips.z + RING_AHEAD)})
			legs.append({"bend": bend[1], "x": -0.17, "y": ANKLE, "knee": Vector3(-0.2, 0.3, 1.0)})
		"crossed":
			# The right foot out on the floor, the left ankle crossed over it, its foot loose.
			legs.append({"bend": bend[0], "x": -0.035, "y": ANKLE + 0.075, "ahead": 0.03, "knee": Vector3(0.05, 0.3, 1.0),
				"toe": 0.35, "out": -0.15})
			legs.append({"bend": bend[1], "x": -0.075, "y": ANKLE, "knee": Vector3(-0.1, 0.3, 1.0), "out": 0.1})
		"ankle_on_knee":
			# The right foot on the floor, the left ankle resting across the right knee, the left knee fallen out.
			legs.append({"over": 1, "knee": Vector3(1.0, 0.5, 0.2), "toe": 0.3, "out": -0.6})
			legs.append({"bend": bend[1], "x": -0.1, "y": ANKLE, "knee": Vector3(-0.05, 0.3, 1.0)})
		_:
			for side in 2:
				var out := 1.0 if side == 0 else -1.0
				# Knees a little apart, falling further apart the more the legs open.
				var fall := 0.15 + clampf((float(bend[side]) - 95.0) / 60.0, 0.0, 0.3)
				legs.append({"bend": bend[side], "x": apart * out, "y": ANKLE, "knee": Vector3(fall * out, 0.3, 1.0),
					"out": 0.08})
	return legs

## Where the eye is: the head bone as posed now, out to the face.
func eye_point() -> Vector3:
	var head := bone("DEF-head")
	# The head may be shrunk away (first person): its turn, not its size.
	return Transform3D(head.basis.orthonormalized(), head.origin) * EYE

## A steady place for the first-person eye: the head bone's base as posed now, out to the face along the seat's facing
## and level, so the head's own turn and pitch (which swing the eyes round the neck) do not move it. Taken once when
## the body is seated (scripts/seating/seating.gd), it then stays put: the clip's breathing, the pose's breath and the
## head following the look move the drawn body, never the camera (no wobble while you sit and watch).
func eye_anchor() -> Vector3:
	var head := bone("DEF-head")
	var ahead := Vector3(facing.x, 0.0, facing.z)
	ahead = ahead.normalized() if ahead.length_squared() > 0.000001 else Vector3.FORWARD
	return head.origin + Vector3(0.0, EYE.y, 0.0) + ahead * EYE.z

## A bone as drawn now, in the world: the clip's pose blended with the fitted one as far as the pose's influence (the
## skeleton hands back its unmodified poses outside the modification, so the fitted ones are the pose's own record).
func bone(bone_name: String) -> Transform3D:
	var index := skeleton.find_bone(bone_name)
	if index < 0:
		return body.global_transform
	var at := skeleton.get_bone_global_pose(index)
	if pose != null and pose.active and pose.posed.has(bone_name):
		var fitted: Transform3D = pose.posed[bone_name]
		at = at.interpolate_with(fitted, pose.influence)
	return skeleton.global_transform * at

## Where the body stands before it sits and after it gets up: its root, in front of the seat.
func stand_point() -> Vector3:
	return body.global_position
