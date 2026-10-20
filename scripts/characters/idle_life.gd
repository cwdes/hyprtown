extends SkeletonModifier3D
## Life in a standing body (DECISIONS 104), on top of its idle clip: the mannequin's Idle repeats every 2.5 s with a
## centimetre of sway, which reads as a loop. Now and then the weight goes over onto one foot (the hips drift that way
## and drop a little, the pelvis tilts, the other knee eases, the chest stays about level) and stays there a while,
## then shifts back or across; and the chest rises on a slow breath. The feet stay where the clip plants them (two-bone
## reaching). Presentation only, never a sign of work: scripts/contractor.gd turns it on while a body stands (idle,
## talk, think, wait) and off while it walks, works, kneels or sits, easing in and out. Bodies far from the camera skip
## it (nobody could see a centimetre there), which keeps it cheap.
const SitPose = preload("res://scripts/seating/sit_pose.gd")

## Whether the body is standing (contractor.gd sets it); the shift eases in and out over EASE seconds.
var standing := false
## The weight's shift onto a foot: the hips this far over (metres), this far down, the pelvis tilted this much
## (radians), the chest tilted back this share of it.
const SHIFT := 0.028
const DROP := 0.008
const ROLL := 0.05
const CHEST_BACK := 0.7
## A breath: this long (seconds), the chest lifting this far (radians).
const BREATH_SECONDS := 4.6
const BREATH := 0.012
## How long the weight stays put (seconds, at random between), and how long a shift takes.
const HOLD := Vector2(3.5, 9.0)
const SHIFT_SECONDS := 1.4
const EASE := 0.5
## Farther from the camera than this (metres), nothing is done.
const SEEN_WITHIN := 30.0

const LEGS := [["DEF-thigh.L", "DEF-shin.L", "DEF-foot.L"], ["DEF-thigh.R", "DEF-shin.R", "DEF-foot.R"]]

## The hips and feet as this modifier left them (the skeleton's space): the skeleton hands back its unmodified poses
## outside the modification, so the tests read them here. Empty until it has moved anything.
var posed := {}

var _bones := {}
var _weight := 0.0
var _shift := 0.0
var _target := 0.0
var _hold := 0.0
var _clock := 0.0

func _ready() -> void:
	_clock = randf() * 30.0
	_hold = randf_range(0.5, HOLD.y)

func _process_modification_with_delta(delta: float) -> void:
	_weight = move_toward(_weight, 1.0 if standing else 0.0, delta / EASE)
	if _weight <= 0.0:
		return
	var skeleton := get_skeleton()
	if skeleton == null or (_bones.is_empty() and not _find(skeleton)):
		return
	var camera := skeleton.get_viewport().get_camera_3d() if skeleton.is_inside_tree() else null
	if camera != null and camera.global_position.distance_squared_to(skeleton.global_position) > SEEN_WITHIN * SEEN_WITHIN:
		return
	_clock += delta
	_hold -= delta
	if _hold <= 0.0:
		# Over onto a foot, or back to both: never the same twice running.
		var choices := [-1.0, 1.0, 0.0, -1.0, 1.0].filter(func(side: float): return side != _target)
		_target = choices[randi() % choices.size()]
		_hold = randf_range(HOLD.x, HOLD.y)
	_shift = move_toward(_shift, _target, delta / SHIFT_SECONDS)
	var eased := _shift * _shift * (3.0 - 2.0 * absf(_shift)) * signf(_shift) if _shift != 0.0 else 0.0
	var amount := eased * _weight
	# The feet where the clip plants them, before the hips move.
	var feet := []
	for chain: Array in _bones["legs"]:
		feet.append(skeleton.get_bone_global_pose(chain[2]))
	var hips := skeleton.get_bone_global_pose(_bones["hips"])
	posed["clip_hips"] = hips
	hips.origin += Vector3(SHIFT * amount, -DROP * absf(amount), 0.0)
	# Weight on the left foot (+X, the body's left): its hip rides up.
	hips.basis = Basis(Vector3.BACK, ROLL * amount) * hips.basis
	skeleton.set_bone_global_pose(_bones["hips"], hips)
	var chest := skeleton.get_bone_global_pose(_bones["chest"])
	var breath := sin(_clock * TAU / BREATH_SECONDS) * BREATH * _weight
	chest.basis = Basis(Vector3.BACK, -ROLL * CHEST_BACK * amount) * Basis(Vector3.RIGHT, -breath) * chest.basis
	skeleton.set_bone_global_pose(_bones["chest"], chest)
	for side in 2:
		var chain: Array = _bones["legs"][side]
		var foot: Transform3D = feet[side]
		SitPose.reach(skeleton, chain, foot.origin, Vector3(0.1 if side == 0 else -0.1, 0.0, 1.0), foot.basis)
	posed["DEF-hips"] = skeleton.get_bone_global_pose(_bones["hips"])
	for side in 2:
		posed[LEGS[side][2]] = skeleton.get_bone_global_pose(_bones["legs"][side][2])
		posed["clip_" + LEGS[side][2]] = feet[side]

func _find(skeleton: Skeleton3D) -> bool:
	_bones["hips"] = skeleton.find_bone("DEF-hips")
	_bones["chest"] = skeleton.find_bone("DEF-spine.003")
	var legs := []
	for chain: Array in LEGS:
		var ids := []
		for bone: String in chain:
			ids.append(skeleton.find_bone(bone))
		legs.append(ids)
	_bones["legs"] = legs
	if _bones["hips"] < 0 or _bones["chest"] < 0 or legs.any(func(ids: Array): return ids.has(-1)):
		_bones.clear()
		return false
	return true
