extends SkeletonModifier3D
## Climbing (DECISIONS 140): a walking body's legs when the floor under it rises. Presentation only, after the clip, the
## weight shift and the turning steps, by two-bone reaching (scripts/seating/sit_pose.gd).
##
## Stepping up (a boardwalk's end, a plinth): the walker eases a body up a step's edge (scripts/walker.gd STEP_EASE), and
## before this the legs knew nothing of it. `rise` is how much of the step is still to climb; the leading foot is lifted
## by it, so the foot is on the step while the hips rise to meet it, the trailing foot half as much.
## Stairs: `stairs` (0..1, from the slope underfoot, scripts/walker.gd) lifts the swinging foot higher and a little
## ahead (the knee up), and leans the back forward (more going up than down).
## Shorter steps (DECISIONS 261): `stride` (scripts/contractor.gd) is how much of the clip's own step the feet take, each
## foot's way forward and back of its hip scaled by it. The clip plays that much quicker and the walker goes no faster,
## so the foot that is down still keeps still on the ground: on stairs a step is one tread (the walk's own is about
## three), and the jog (a bounding stride of 2.7 m) becomes a jog. Shortening the step by playing the clip quicker alone
## made the feet slip (DECISIONS 151); here the step itself is shorter.
const SitPose = preload("res://scripts/seating/sit_pose.gd")

## Set by scripts/contractor.gd: the body is walking or running; the step still to climb (metres); how stair-like the
## slope is (0..1); whether it climbs (else descends); and the share of the clip's step its feet take (1: the clip's).
var walking := false
var rise := 0.0
var stairs := 0.0
var ascending := true
var stride := 1.0

const EASE := 0.15
const SEEN_WITHIN := 30.0
const MAX_RISE := 0.5
## A swinging foot's extra lift on stairs (metres), and how far ahead it reaches.
const KNEE_LIFT := 0.1
const REACH_AHEAD := 0.04
## The back's forward lean going up (radians), shared over the spine's two lower bones; a little going down.
const LEAN_UP := 0.16
const LEAN_DOWN := 0.04
const SWING_HEIGHT := 0.07
const LEGS := [["DEF-thigh.L", "DEF-shin.L", "DEF-foot.L"], ["DEF-thigh.R", "DEF-shin.R", "DEF-foot.R"]]
const SPINE := ["DEF-spine.001", "DEF-spine.002"]

## For tests and the review: the lift each foot was given this frame (metres), and the lean applied (radians).
var lifted: Array[float] = [0.0, 0.0]
var leaned := 0.0

var _weight := 0.0
var _smooth_rise := 0.0
var _smooth_stairs := 0.0
var _bones := []
var _spine := []

func _process_modification_with_delta(delta: float) -> void:
	var skeleton := get_skeleton()
	# (The stride is the contractor's, set with the clip's rate: never eased here, or the feet would slip while it eased.)
	var short := clampf(stride, 0.2, 1.0) if walking else 1.0
	var want := walking and (rise > 0.02 or stairs > 0.05)
	_weight = move_toward(_weight, 1.0 if want else 0.0, delta / EASE)
	_smooth_rise = lerpf(_smooth_rise, rise if walking else 0.0, clampf(delta * 14.0, 0.0, 1.0))
	_smooth_stairs = lerpf(_smooth_stairs, stairs if walking else 0.0, clampf(delta * 8.0, 0.0, 1.0))
	lifted = [0.0, 0.0]
	leaned = 0.0
	if (_weight <= 0.0 and short > 0.995) or skeleton == null or not skeleton.is_inside_tree() or (_bones.is_empty() and not _find(skeleton)):
		return
	var camera := skeleton.get_viewport().get_camera_3d()
	if camera != null and camera.global_position.distance_squared_to(skeleton.global_position) > SEEN_WITHIN * SEEN_WITHIN:
		return
	var feet: Array[Transform3D] = []
	for side in 2:
		feet.append(skeleton.get_bone_global_pose(_bones[side][2]))
	var low := minf(feet[0].origin.y, feet[1].origin.y)
	var lead := 0 if feet[0].origin.z >= feet[1].origin.z else 1
	var stair := _smooth_stairs * _weight
	var step := minf(_smooth_rise, MAX_RISE) * _weight
	# The back leans forward into the climb.
	leaned = stair * (LEAN_UP if ascending else LEAN_DOWN)
	if leaned > 0.0:
		for bone: int in _spine:
			var pose := skeleton.get_bone_global_pose(bone)
			pose.basis = Basis(Vector3.RIGHT, leaned * 0.5) * pose.basis
			skeleton.set_bone_global_pose(bone, pose)
	for side in 2:
		var swing := clampf((feet[side].origin.y - low) / SWING_HEIGHT, 0.0, 1.0)
		var up := step * (1.0 if side == lead else 0.5) + stair * KNEE_LIFT * swing * (1.0 if ascending else 0.4)
		var ahead := stair * REACH_AHEAD * swing * (1.0 if ascending else 0.0)
		lifted[side] = up
		if up < 0.002 and ahead < 0.002 and short > 0.995:
			continue
		var target := feet[side].origin + Vector3(0.0, up, ahead)
		if short <= 0.995:
			var hip := skeleton.get_bone_global_pose(_bones[side][0]).origin.z
			target.z = hip + (feet[side].origin.z - hip) * short + ahead
		SitPose.reach(skeleton, _bones[side], target, Vector3(0.1 if side == 0 else -0.1, 0.0, 1.0), feet[side].basis)

func _find(skeleton: Skeleton3D) -> bool:
	_bones.clear()
	_spine.clear()
	for chain: Array in LEGS:
		var ids := []
		for bone: String in chain:
			ids.append(skeleton.find_bone(bone))
		if ids.has(-1):
			_bones.clear()
			return false
		_bones.append(ids)
	for bone: String in SPINE:
		var id := skeleton.find_bone(bone)
		if id >= 0:
			_spine.append(id)
	return true
