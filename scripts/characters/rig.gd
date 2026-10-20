extends RefCounted
## The mannequin's skeleton as plain data, plus the neutral stance every costume is modelled in.
##
## The mannequin is bound in a T-pose, but every clip we play starts from a relaxed stance. A costume
## is modelled in that stance instead (the first frame of "Idle"): a sleeve hangs where an arm hangs, a
## robe covers the staggered feet, and the idle pose deforms nothing at all. A part that rides one bone
## is authored in the mannequin's own T-pose coordinates, which are easy to read (arms along X, legs
## along -Y), and the bone's `delta` carries it into the stance.
##
## Bone names are short: "hips", "spine.003", "upper_arm.L", "f_index.01.R" (the rig's "DEF-" is dropped).

const NEUTRAL_CLIP := "Idle"

var names := PackedStringArray()
var index := {}
var parent := PackedInt32Array()
var rest: Array[Transform3D] = []      ## global, T-pose
var neutral: Array[Transform3D] = []   ## global, relaxed stance
var delta: Array[Transform3D] = []     ## T-pose -> stance, per bone
## Binds for meshes that are already modelled in the stance: skin matrix = pose * neutral^-1.
var skin: Skin

static func read(skeleton: Skeleton3D, clip: Animation) -> RefCounted:
	var rig = new()
	var count := skeleton.get_bone_count()
	for bone in count:
		var short := skeleton.get_bone_name(bone).trim_prefix("DEF-")
		rig.names.append(short)
		rig.index[short] = bone
		rig.parent.append(skeleton.get_bone_parent(bone))
		rig.rest.append(skeleton.get_bone_global_rest(bone))
	# The clip's first frame, composed by hand: a skeleton's cached global poses can lag behind its
	# local poses, and this must not touch the skeleton anyway. One track per bone and kind.
	var positions: Array[Vector3] = []
	var rotations: Array[Quaternion] = []
	var scales: Array[Vector3] = []
	for bone in count:
		var local := skeleton.get_bone_rest(bone)
		positions.append(local.origin)
		rotations.append(local.basis.get_rotation_quaternion())
		scales.append(local.basis.get_scale())
	for track in clip.get_track_count():
		var bone := skeleton.find_bone(clip.track_get_path(track).get_subname(0))
		if bone < 0:
			continue
		match clip.track_get_type(track):
			Animation.TYPE_POSITION_3D:
				positions[bone] = clip.position_track_interpolate(track, 0.0)
			Animation.TYPE_ROTATION_3D:
				rotations[bone] = clip.rotation_track_interpolate(track, 0.0)
			Animation.TYPE_SCALE_3D:
				scales[bone] = clip.scale_track_interpolate(track, 0.0)
	rig.skin = Skin.new()
	for bone in count:
		var local := Transform3D(Basis(rotations[bone]).scaled(scales[bone]), positions[bone])
		var above: int = rig.parent[bone]
		# Parents come before children in this rig, so one pass composes the whole chain.
		var pose: Transform3D = local if above < 0 else rig.neutral[above] * local
		rig.neutral.append(pose)
		rig.delta.append(pose * rig.rest[bone].affine_inverse())
		rig.skin.add_bind(bone, pose.affine_inverse())
	return rig

func id(bone: String) -> int:
	return index[bone]

## Where a joint is in the T-pose the mannequin was bound in.
func tpose(bone: String) -> Vector3:
	return rest[index[bone]].origin

## Where the same joint is in the relaxed stance costumes are modelled in.
func pos(bone: String) -> Vector3:
	return neutral[index[bone]].origin

## The rotation the stance applies to a bone's T-pose axes.
func turn(bone: String) -> Basis:
	return delta[index[bone]].basis

# ---- weights ----------------------------------------------------------------------------
# A weight list is a flat Array [bone, weight, bone, weight, ...] with at most four pairs.

func one(bone: String) -> Array:
	return [index[bone], 1.0]

## Blend down a chain of bones (say upper arm, forearm, hand) by where a point falls along the
## chain's joints in the stance. `blend` is the half-width, in metres, of the softening at each joint.
func along(chain: Array, point: Vector3, blend: float = 0.06) -> Array:
	var joints: Array[Vector3] = []
	for bone in chain:
		joints.append(neutral[index[bone]].origin)
	# The closest point on the polyline, as a distance travelled along it.
	var travelled := 0.0
	var best := INF
	var best_at := 0.0
	var marks: Array[float] = [0.0]
	for k in joints.size() - 1:
		var edge := joints[k + 1] - joints[k]
		var length := edge.length()
		var t := clampf((point - joints[k]).dot(edge) / (length * length), 0.0, 1.0) if length > 0.0001 else 0.0
		var gap := (joints[k] + edge * t).distance_to(point)
		if gap < best:
			best = gap
			best_at = travelled + t * length
		travelled += length
		marks.append(travelled)
	var result := []
	# Bone k owns the stretch after joint k; the hand of the chain owns everything past its joint.
	var previous := 1.0
	for k in chain.size():
		var upto := 0.0
		if k < chain.size() - 1:
			upto = smoothstep(-blend, blend, best_at - marks[k + 1])
		var weight := previous * (1.0 - upto)
		if weight > 0.001:
			result.append(index[chain[k]])
			result.append(weight)
		previous = previous * upto
	return result

## Blend two weight lists.
func mix(a: Array, b: Array, amount: float) -> Array:
	if amount <= 0.001:
		return a
	if amount >= 0.999:
		return b
	var table := {}
	for k in range(0, a.size(), 2):
		table[a[k]] = table.get(a[k], 0.0) + a[k + 1] * (1.0 - amount)
	for k in range(0, b.size(), 2):
		table[b[k]] = table.get(b[k], 0.0) + b[k + 1] * amount
	var result := []
	for bone in table:
		result.append(bone)
		result.append(table[bone])
	return result
