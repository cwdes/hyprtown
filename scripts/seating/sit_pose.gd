extends SkeletonModifier3D
## A seated pose fitted to a seat (DECISIONS 102, 104), on top of whatever the body's clip plays (the mannequin's
## Sitting_Idle, which breathes): the hips set down on the seat's surface (into a soft one by its give) and leaned back
## as far as the seat reclines, the lower back rounded a little and the shoulders a little uneven, the head turned
## where the sitter looks, each leg bent as far as the seat asks (knees about square on a chair, out long in a lounge
## chair, one drawn up, the ankles crossed) with its foot flat on the floor or a stool's ring, and each hand laid open on
## an armrest, a thigh, the lap, a raised knee or the seat beside it, its fingers relaxed (not the clip's half fist).
## Runs after the animation each frame, so a chair, a low lounge chair and a bar stool all get their own pose from the
## one clip; scripts/seating/sitter.gd chooses the pose for the seat. Its influence fades it in and out as the body sits
## down and gets up. With `hide_head` the head is shrunk away, for the first-person eye that sits where it was.
##
## Every target is in the skeleton's space (the body's own frame: +Z ahead, +X its left, +Y up).

## The hips bone's position, or INF to leave it where the clip puts it.
var hips := Vector3.INF
## How far the hips roll back (radians): the back against a reclined backrest.
var recline := 0.0
## How far the lower back rounds forward over the hips (radians, spread over the spine's two lower bones): a slump.
var slump := 0.0
## The chest's tilt to one side (radians about its forward axis; + leans it to its right, dropping that shoulder) and
## its turn (radians about up; + to its left): one shoulder a little lower, the chest a little turned, as nobody sits
## square.
var tilt := 0.0
var twist := 0.0
## Where the head looks: (yaw + to the body's left, pitch + up), radians from straight ahead and level. The neck takes
## part of it and the chest a little of a wide turn; beyond HEAD_TURN the head stops.
var look := Vector2(0.0, -0.12)
## The head glances about by itself (slowly, a little): someone resting, not the player, whose view sets `look`.
var glance := false
## Each leg [left, right]: {"at": the ankle's place} (a stool's foot ring), {"over": the other leg's index} (the ankle
## resting across that leg's knee, placed after it), or {"bend": the knee's inside angle in degrees, "x": the ankle off
## the middle, "y": the ankle's height, "ahead": metres more (+) or less ahead}; any with
## "knee": the way the knee points (default ahead, up and a little out), "toe": the foot pitched toe down (radians),
## "out": turned out (radians). Empty: the legs as the clip holds them.
var legs: Array = []
## Each hand [left, right]: {"on": "thigh" | "lap" | "shin" | "rest" | "seat", "at": the wrist's place for a rest (an
## armrest) or the seat, "curl": the fingers' bend at each joint (degrees)}. Empty: the arms as the clip holds them.
var hands: Array = []
## Each finger bone's turn held straight (by bone name: the mannequin's A_TPose; scripts/seating/sitter.gd reads it): the
## fingers bend from it. Without it they bend from the rest, which is the idle clip's half fist.
var straight := {}
## Shrinks the head away (the first-person eye is where it was).
var hide_head := false
## The pose as this modifier left it, in the skeleton's space, by bone name (the hips, the head, the feet, the hands):
## the skeleton gives its bones' unmodified poses back outside the modification, so the eye (and the tests) read it
## here. Empty until it has run.
var posed := {}
const KEPT := ["DEF-hips", "DEF-head", "DEF-spine.003", "DEF-thigh.L", "DEF-thigh.R", "DEF-shin.L", "DEF-shin.R",
	"DEF-foot.L", "DEF-foot.R", "DEF-hand.L", "DEF-hand.R", "DEF-forearm.L", "DEF-forearm.R", "DEF-upper_arm.L",
	"DEF-upper_arm.R", "DEF-f_middle.03.L", "DEF-f_middle.03.R"]

const HIPS := "DEF-hips"
const NECK := "DEF-neck"
const HEAD := "DEF-head"
const SPINE := ["DEF-spine.001", "DEF-spine.002", "DEF-spine.003"]
const LEGS := [["DEF-thigh.L", "DEF-shin.L", "DEF-foot.L"], ["DEF-thigh.R", "DEF-shin.R", "DEF-foot.R"]]
const ARMS := [["DEF-upper_arm.L", "DEF-forearm.L", "DEF-hand.L"], ["DEF-upper_arm.R", "DEF-forearm.R", "DEF-hand.R"]]
const FINGERS := ["f_index", "f_middle", "f_ring", "f_pinky"]
## How a finger's bend is shared along it (knuckle, middle, tip), and the little finger's more than the index's.
const CURL_ALONG := [0.55, 1.0, 0.75]
const CURL_ACROSS := {"f_index": 0.8, "f_middle": 1.0, "f_ring": 1.1, "f_pinky": 1.25}
## The fingers a little apart at the knuckles (degrees, the index's out, the little finger's the other way).
const SPREAD := {"f_index": 4.0, "f_middle": 0.0, "f_ring": -3.0, "f_pinky": -7.0}
## Where a hand rests on a thigh: this far from the hip joint towards the knee, this high over the bone (the thigh's
## top), and the wrist this far back from where the palm lies.
const ON_THIGH := 0.55
const THIGH_TOP := 0.085
## An ankle crossed over the other knee rests this far over it and this far back from its front (metres).
const ACROSS_KNEE := Vector2(0.09, -0.03)
const WRIST_BACK := 0.07
## The head turns this far at most either way (radians), and pitches within these.
const HEAD_TURN := 1.15
const HEAD_PITCH := Vector2(-0.75, 0.45)
## Of a turn of the head: the neck's share, and the chest's of whatever is beyond NECK_ALONE.
const NECK_SHARE := 0.45
const CHEST_SHARE := 0.3
const NECK_ALONE := 0.5
## A breath: this long (seconds), the chest lifting this far (radians).
const BREATH_SECONDS := 4.2
const BREATH := 0.018

var _bones := {}
## The head's turn standing straight (its rest): level and ahead.
var _head_rest := Basis()
var _clock := 0.0

func _process_modification_with_delta(delta: float) -> void:
	var skeleton := get_skeleton()
	if skeleton == null:
		return
	if _bones.is_empty() and not _find(skeleton):
		return
	_clock += delta
	# The feet's and hands' own turn as the clip has them (flat on the floor, palms down on the thighs), before the hips
	# lean back and carry them round.
	var turns := {}
	for group in ["legs", "arms"]:
		for chain: Array in _bones[group]:
			turns[chain[2]] = skeleton.get_bone_global_pose(chain[2]).basis
	var hip: int = _bones[HIPS]
	var pose := skeleton.get_bone_global_pose(hip)
	if hips.is_finite():
		pose.origin = hips
	if recline != 0.0:
		pose.basis = Basis(Vector3.RIGHT, -recline) * pose.basis
	skeleton.set_bone_global_pose(hip, pose)
	var gaze := look
	if glance:
		# Slow and small: two out-of-step waves, so it never repeats exactly or snaps.
		gaze = Vector2(0.38 * sin(_clock * 0.23) + 0.16 * sin(_clock * 0.61 + 1.3), -0.14 + 0.07 * sin(_clock * 0.37 + 0.4))
	gaze = Vector2(clampf(gaze.x, -HEAD_TURN, HEAD_TURN), clampf(gaze.y, HEAD_PITCH.x, HEAD_PITCH.y))
	_bend_spine(skeleton, gaze)
	_turn_head(skeleton, gaze)
	if legs.size() == 2:
		# A leg crossed over the other goes after it, onto its knee.
		for side in (([1, 0] if (legs[0] as Dictionary).has("over") else [0, 1]) as Array):
			_place_leg(skeleton, side, legs[side], turns)
	if hands.size() == 2:
		for side in 2:
			_place_hand(skeleton, side, hands[side], turns)
	for bone: String in KEPT:
		posed[bone] = skeleton.get_bone_global_pose(skeleton.find_bone(bone))
	if hide_head:
		var head: int = _bones[HEAD]
		var shrunk := skeleton.get_bone_global_pose(head)
		shrunk.basis = shrunk.basis.scaled(Vector3.ONE * 0.01)
		skeleton.set_bone_global_pose(head, shrunk)

## The lower back rounded forward by `slump`, the chest tilted and turned (and turned a little more with a wide look).
func _bend_spine(skeleton: Skeleton3D, gaze: Vector2) -> void:
	var lower: Array = _bones["spine"]
	for index in 2:
		var bone: int = lower[index]
		var at := skeleton.get_bone_global_pose(bone)
		at.basis = Basis(Vector3.RIGHT, slump * 0.5) * at.basis
		skeleton.set_bone_global_pose(bone, at)
	var beyond := signf(gaze.x) * maxf(absf(gaze.x) - NECK_ALONE, 0.0)
	var chest: int = lower[2]
	var held := skeleton.get_bone_global_pose(chest)
	# Breathing (the clip barely does seated): the chest lifts a little on each breath.
	var breath := sin(_clock * TAU / BREATH_SECONDS) * BREATH
	held.basis = Basis(Vector3.UP, twist + beyond * CHEST_SHARE) * Basis(Vector3.BACK, tilt) * Basis(Vector3.RIGHT, -breath) * held.basis
	skeleton.set_bone_global_pose(chest, held)

## The head looking `gaze` from level ahead: the neck takes part of the turn, the head the rest.
func _turn_head(skeleton: Skeleton3D, gaze: Vector2) -> void:
	var head: int = _bones[HEAD]
	var neck: int = _bones[NECK]
	var wanted := (Basis(Vector3.UP, gaze.x) * Basis(Vector3.RIGHT, -gaze.y) * _head_rest).orthonormalized()
	var now := skeleton.get_bone_global_pose(head)
	var turn := (wanted * now.basis.orthonormalized().inverse()).get_rotation_quaternion()
	var held := skeleton.get_bone_global_pose(neck)
	held.basis = Basis(Quaternion.IDENTITY.slerp(turn, NECK_SHARE)) * held.basis
	skeleton.set_bone_global_pose(neck, held)
	now = skeleton.get_bone_global_pose(head)
	now.basis = wanted.scaled(now.basis.get_scale())
	skeleton.set_bone_global_pose(head, now)

func _place_leg(skeleton: Skeleton3D, side: int, leg: Dictionary, turns: Dictionary) -> void:
	var chain: Array = _bones["legs"][side]
	var out := 1.0 if side == 0 else -1.0
	var hip_joint := skeleton.get_bone_global_pose(chain[0]).origin
	var ankle: Vector3
	if leg.has("at"):
		ankle = leg["at"]
	elif leg.has("over"):
		# Across the other knee: on top of it, a little to this side and back from its front.
		var other: Array = _bones["legs"][int(leg["over"])]
		ankle = skeleton.get_bone_global_pose(other[1]).origin + Vector3(0.05 * out, ACROSS_KNEE.x, ACROSS_KNEE.y)
	else:
		var thigh: float = _bones["thigh"]
		var shin: float = _bones["shin"]
		var inside := deg_to_rad(float(leg.get("bend", 95.0)))
		var span := sqrt(thigh * thigh + shin * shin - 2.0 * thigh * shin * cos(inside))
		var height := float(leg.get("y", 0.1))
		var drop := hip_joint.y - height
		var ahead := sqrt(maxf(span * span - drop * drop, 0.0025))
		ankle = Vector3(float(leg.get("x", 0.15 * out)), height, hip_joint.z + ahead + float(leg.get("ahead", 0.0)))
	var knee: Vector3 = leg.get("knee", Vector3(0.15 * out, 0.3, 1.0))
	var foot: Basis = turns[chain[2]]
	if leg.has("out"):
		foot = Basis(Vector3.UP, float(leg["out"]) * out) * foot
	if leg.has("toe"):
		foot = Basis(Vector3.RIGHT, float(leg["toe"])) * foot
	reach(skeleton, chain, ankle, knee, foot)

func _place_hand(skeleton: Skeleton3D, side: int, hand: Dictionary, turns: Dictionary) -> void:
	var arm: Array = _bones["arms"][side]
	var out := 1.0 if side == 0 else -1.0
	var on := str(hand.get("on", "thigh"))
	var leg: Array = _bones["legs"][side]
	var hip_joint := skeleton.get_bone_global_pose(leg[0]).origin
	var knee := skeleton.get_bone_global_pose(leg[1]).origin
	var along := (knee - hip_joint).normalized()
	var up := (Vector3.UP - along * Vector3.UP.dot(along)).normalized()
	var wrist: Vector3
	var ahead: Vector3
	var elbow := Vector3(0.8 * out, -0.2, -0.6)
	var droop := 0.0
	match on:
		"rest":
			# Along the armrest, the wrist a little loose, the fingers over its edge.
			wrist = hand["at"]
			ahead = Vector3(-0.15 * out, 0.0, 1.0)
			elbow = Vector3(0.7 * out, -0.5, -0.5)
			droop = 0.22
		"seat":
			# On the seat beside the hip, fingers ahead and a little out, the arm taking some weight.
			wrist = hand["at"]
			ahead = Vector3(0.35 * out, 0.0, 1.0)
			elbow = Vector3(0.3 * out, 0.0, -1.0)
		"shin":
			# On the crossed leg's shin, by its ankle: palm down, fingers over the front of it.
			var foot := skeleton.get_bone_global_pose(leg[2]).origin
			wrist = knee.lerp(foot, 0.55) + Vector3(0.0, 0.07, -0.02)
			ahead = Vector3(-0.6 * out, -0.2, 0.75)
			elbow = Vector3(0.8 * out, -0.3, -0.5)
		"lap":
			# Over the middle of the lap, fingers in towards the other hand, the left one over the right.
			var other: Array = _bones["legs"][1 - side]
			var middle := (hip_joint + skeleton.get_bone_global_pose(other[0]).origin) * 0.5
			var other_knee := skeleton.get_bone_global_pose(other[1]).origin
			var lap_along := ((knee + other_knee) * 0.5 - middle).normalized()
			wrist = middle + lap_along * 0.2 + Vector3(0.07 * out, THIGH_TOP + (0.035 if side == 0 else 0.0), 0.0)
			ahead = Vector3(-0.85 * out, 0.0, 0.55)
		_:
			# On the thigh, a little past halfway to the knee, fingers along it and turned in.
			wrist = hip_joint.lerp(knee, ON_THIGH) + up * THIGH_TOP - along * WRIST_BACK
			ahead = Basis(Vector3.UP, -0.3 * out) * along
	var laid := lay_hand(turns[arm[2]], ahead.normalized())
	if droop != 0.0:
		laid = Basis(laid.x.normalized(), droop) * laid
	reach(skeleton, arm, wrist, elbow, laid)
	_relax_fingers(skeleton, side, float(hand.get("curl", 18.0)))

## The fingers open and resting: each joint bent `curl` degrees (shared along the finger and across the hand), the
## thumb loosely along the index.
func _relax_fingers(skeleton: Skeleton3D, side: int, curl: float) -> void:
	var suffix := ".L" if side == 0 else ".R"
	var out := 1.0 if side == 0 else -1.0
	for finger: String in FINGERS:
		for joint in 3:
			var bone: int = _bones["fingers"][finger + "." + str(joint + 1) + suffix]
			var bend := deg_to_rad(curl * CURL_ALONG[joint] * CURL_ACROSS[finger])
			var turn := Quaternion(Vector3.RIGHT, bend)
			if joint == 0:
				turn = Quaternion(Vector3.BACK, deg_to_rad(SPREAD[finger]) * out) * turn
			skeleton.set_bone_pose_rotation(bone, _bones["rest"][bone] * turn)
	for joint in [2, 3]:
		var bone: int = _bones["fingers"]["thumb.0" + str(joint) + suffix]
		skeleton.set_bone_pose_rotation(bone, _bones["rest"][bone] * Quaternion(Vector3.RIGHT, deg_to_rad(curl * 0.6)))

func _find(skeleton: Skeleton3D) -> bool:
	for bone: String in [HIPS, NECK, HEAD]:
		_bones[bone] = skeleton.find_bone(bone)
		if _bones[bone] < 0:
			_bones.clear()
			return false
	var spine := []
	for bone: String in SPINE:
		spine.append(skeleton.find_bone(bone))
	if spine.has(-1):
		_bones.clear()
		return false
	_bones["spine"] = spine
	for group in ["legs", "arms"]:
		var chains := []
		for chain: Array in (LEGS if group == "legs" else ARMS):
			var ids := []
			for bone: String in chain:
				ids.append(skeleton.find_bone(bone))
			if ids.has(-1):
				_bones.clear()
				return false
			chains.append(ids)
		_bones[group] = chains
	var fingers := {}
	var rest := {}
	for suffix in [".L", ".R"]:
		var names := ["thumb.02", "thumb.03"]
		for finger: String in FINGERS:
			for joint in 3:
				names.append(finger + ".0" + str(joint + 1))
		for short: String in names:
			var bone := skeleton.find_bone("DEF-" + short + suffix)
			if bone < 0:
				_bones.clear()
				return false
			# Keyed "f_index.1.L" and "thumb.02.L".
			var key: String = short.replace(".0", ".") + suffix if short.begins_with("f_") else short + suffix
			fingers[key] = bone
			rest[bone] = straight.get("DEF-" + short + suffix, skeleton.get_bone_rest(bone).basis.get_rotation_quaternion())
	_bones["fingers"] = fingers
	_bones["rest"] = rest
	var legs_bones: Array = _bones["legs"][0]
	_bones["thigh"] = skeleton.get_bone_global_rest(legs_bones[0]).origin.distance_to(skeleton.get_bone_global_rest(legs_bones[1]).origin)
	_bones["shin"] = skeleton.get_bone_global_rest(legs_bones[1]).origin.distance_to(skeleton.get_bone_global_rest(legs_bones[2]).origin)
	_head_rest = skeleton.get_bone_global_rest(_bones[HEAD]).basis.orthonormalized()
	_clock = randf() * 60.0
	return true

## A hand's turn laid flat with its fingers along `ahead`: the axis of it that faces down in `clip` (the palm's, as the
## clip rests it on the thigh) faces straight down, the bone (its Y) runs along `ahead`.
static func lay_hand(clip: Basis, ahead: Vector3) -> Basis:
	var palm := 0
	var down := 0.0
	for axis in [0, 2]:
		var facing := clip[axis].normalized().dot(Vector3.DOWN)
		if absf(facing) > absf(down):
			down = facing
			palm = axis
	var along := ahead.normalized()
	var under := (Vector3.DOWN - along * Vector3.DOWN.dot(along)).normalized() * signf(down)
	var laid := Basis()
	laid[1] = along
	laid[palm] = under
	if palm == 0:
		laid[2] = laid[0].cross(laid[1])
	else:
		laid[0] = laid[1].cross(laid[2])
	return laid

## Two-bone reaching: turns `chain` (upper, lower, end) so the end bone's origin is at `target` (or as near as the
## limb reaches), the middle joint bending towards `pole`. The end keeps the turn it had in the world (a foot flat), or
## `turn` when given, or (`hold` false) turns with the middle bone as a child does.
static func reach(skeleton: Skeleton3D, chain: Array, target: Vector3, pole: Vector3, turn: Variant = null, hold := true) -> void:
	var upper := skeleton.get_bone_global_pose(chain[0])
	var middle := skeleton.get_bone_global_pose(chain[1])
	var end := skeleton.get_bone_global_pose(chain[2])
	var keep: Basis = turn if turn is Basis else end.basis
	var first := upper.origin.distance_to(middle.origin)
	var second := middle.origin.distance_to(end.origin)
	var to := target - upper.origin
	if first < 0.001 or second < 0.001 or to.length() < 0.001:
		return
	var span := clampf(to.length(), absf(first - second) + 0.002, first + second - 0.002)
	var along := to.normalized()
	var reached := upper.origin + along * span
	var cos_a := clampf((first * first + span * span - second * second) / (2.0 * first * span), -1.0, 1.0)
	var side := pole - along * pole.dot(along)
	if side.length() < 0.0001:
		side = Vector3.FORWARD.cross(along)
	side = side.normalized()
	var joint := upper.origin + along * (first * cos_a) + side * (first * sqrt(1.0 - cos_a * cos_a))
	upper.basis = Basis(Quaternion((middle.origin - upper.origin).normalized(), (joint - upper.origin).normalized())) * upper.basis
	skeleton.set_bone_global_pose(chain[0], upper)
	middle = skeleton.get_bone_global_pose(chain[1])
	end = skeleton.get_bone_global_pose(chain[2])
	var now := (end.origin - middle.origin).normalized()
	var wanted := (reached - middle.origin).normalized()
	if now.dot(wanted) < 0.99999:
		middle.basis = Basis(Quaternion(now, wanted)) * middle.basis
		skeleton.set_bone_global_pose(chain[1], middle)
	if not hold:
		return
	end = skeleton.get_bone_global_pose(chain[2])
	end.basis = keep
	skeleton.set_bone_global_pose(chain[2], end)
