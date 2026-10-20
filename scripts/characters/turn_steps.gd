extends SkeletonModifier3D
## Stepping round (DECISIONS 132): a standing body that turns on the spot, or shuffles a few centimetres (the end of a
## walk, a step aside), keeps each foot where it was put down and steps it to where the clip would have it, one foot
## at a time, lifted a few centimetres over a third of a second, instead of letting both feet skate round with the
## body. There is no turning clip in the mannequin's library, so the steps are made here, after the clip and the
## weight shift (scripts/characters/idle_life.gd), by two-bone reaching (scripts/seating/sit_pose.gd). Presentation only:
## scripts/contractor.gd turns it on while the body stands (idle, talk, think, wait) and off as it walks, works, kneels
## or sits, easing over a fifth of a second; bodies farther than SEEN_WITHIN from the camera skip it.
const SitPose = preload("res://scripts/seating/sit_pose.gd")

## Whether the body is standing (contractor.gd sets it).
var standing := false
## A step: how long it takes (seconds), how high the foot lifts (metres), and when a foot steps: once the body has
## turned this far from it (radians) or moved this far (metres) from where the clip would have it.
const STEP_TIME := 0.34
## At turns faster than TURN_PACE (rad/s) the steps quicken in proportion, down to STEP_QUICKEST seconds.
const TURN_PACE := 2.0
const STEP_QUICKEST := 0.2
const LIFT := 0.06
const TRIGGER_TURN := 0.32
const TRIGGER_MOVE := 0.08
const EASE := 0.2
const SEEN_WITHIN := 30.0
const LEGS := [["DEF-thigh.L", "DEF-shin.L", "DEF-foot.L"], ["DEF-thigh.R", "DEF-shin.R", "DEF-foot.R"]]

## For tests and the review: whether a foot is in the air, and how many steps it has taken.
var stepping := false
var steps := 0
## Each foot's last placement as this modifier left it (world space), for tests.
var feet: Array[Transform3D] = [Transform3D(), Transform3D()]

var _weight := 0.0
var _bones := []
var _planted: Array[Transform3D] = [Transform3D(), Transform3D()]
var _from := Transform3D()
var _foot := -1
var _clock := 0.0
var _valid := false
var _last := 1
var _turning := 0.0
var _last_facing := Vector3.ZERO

func _process_modification_with_delta(delta: float) -> void:
	_weight = move_toward(_weight, 1.0 if standing else 0.0, delta / EASE)
	var skeleton := get_skeleton()
	if _weight <= 0.0 or skeleton == null or not skeleton.is_inside_tree() or (_bones.is_empty() and not _find(skeleton)):
		_valid = false
		_foot = -1
		stepping = false
		return
	var camera := skeleton.get_viewport().get_camera_3d()
	if camera != null and camera.global_position.distance_squared_to(skeleton.global_position) > SEEN_WITHIN * SEEN_WITHIN:
		_valid = false
		_foot = -1
		stepping = false
		return
	var frame := skeleton.global_transform
	var facing := frame.basis.z
	_turning = absf(Vector2(_last_facing.x, _last_facing.z).angle_to(Vector2(facing.x, facing.z))) / maxf(delta, 0.0001) \
		if _last_facing != Vector3.ZERO else 0.0
	_last_facing = facing
	var clip: Array[Transform3D] = []
	var wanted: Array[Transform3D] = []
	for side in 2:
		var pose := skeleton.get_bone_global_pose(_bones[side][2])
		clip.append(pose)
		wanted.append(frame * pose)
	if not _valid:
		_planted = [wanted[0], wanted[1]]
		_valid = true
		_foot = -1
	if _foot < 0:
		# The foot furthest from where the clip wants it steps first (never the same one twice running if both are due).
		var due := -1
		var most := 1.0
		for side in 2:
			var amount := _offset(_planted[side], wanted[side])
			if amount > most or (amount > 1.0 and is_equal_approx(amount, most) and side != _last):
				most = amount
				due = side
		if due >= 0:
			_foot = due
			_from = _planted[due]
			_clock = 0.0
			steps += 1
	stepping = _foot >= 0
	if _foot >= 0:
		# Quicker steps for a quicker turn (a body turning round in a hurry), never under STEP_QUICKEST.
		_clock += delta / clampf(STEP_TIME * TURN_PACE / maxf(_turning, TURN_PACE), STEP_QUICKEST, STEP_TIME)
		var u := clampf(_clock, 0.0, 1.0)
		var eased := u * u * (3.0 - 2.0 * u)
		var target := wanted[_foot]
		var origin := _from.origin.lerp(target.origin, eased) + Vector3.UP * LIFT * sin(PI * u)
		var turn := Quaternion(_from.basis.orthonormalized()).slerp(Quaternion(target.basis.orthonormalized()), eased)
		_planted[_foot] = Transform3D(Basis(turn).scaled(target.basis.get_scale()), origin)
		if u >= 1.0:
			_planted[_foot] = target
			_last = _foot
			_foot = -1
	var inverse := frame.affine_inverse()
	for side in 2:
		var held := (inverse * _planted[side]).interpolate_with(clip[side], 1.0 - _weight) if _weight < 1.0 else inverse * _planted[side]
		SitPose.reach(skeleton, _bones[side], held.origin, Vector3(0.1 if side == 0 else -0.1, 0.0, 1.0), held.basis)
		feet[side] = frame * skeleton.get_bone_global_pose(_bones[side][2])

## How far a planted foot is from where the clip wants it, as a share of what makes it step.
func _offset(planted: Transform3D, wanted: Transform3D) -> float:
	var moved := Vector2(planted.origin.x - wanted.origin.x, planted.origin.z - wanted.origin.z).length()
	# The turn between them about the vertical: what the planted foot's rotation would have to turn by.
	var between := wanted.basis.orthonormalized() * planted.basis.orthonormalized().inverse()
	var across := between * Vector3.RIGHT
	var turned := absf(Vector2.RIGHT.angle_to(Vector2(across.x, across.z)))
	return maxf(moved / TRIGGER_MOVE, turned / TRIGGER_TURN)

func _find(skeleton: Skeleton3D) -> bool:
	_bones.clear()
	for chain: Array in LEGS:
		var ids := []
		for bone: String in chain:
			ids.append(skeleton.find_bone(bone))
		if ids.has(-1):
			_bones.clear()
			return false
		_bones.append(ids)
	return true
