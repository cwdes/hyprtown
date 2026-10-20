extends SkeletonModifier3D
## A body notices you (docs/research/case_studies_life.md, action 9; DECISIONS 114): come within about RANGE metres of a
## Nordic body, in front of it or to its side, and after a short beat its head turns to you (the neck taking part of the
## turn, and past SHOULDERS_FROM the chest and shoulders a share of what is left), eased in, following you as you move,
## within a neck's natural reach. It holds the look, glances off now and then (out to the side, down), and after a while
## of nothing happening it loses interest for a few seconds and looks out at the world; stop in front of it and look at
## it, and it gives you a small nod, once each time you come up. Walk away and it lets go.
##
## The androids are faceless: the head's turn is the eye contact. It is presence, never work: it reads only where you
## are (the player's eye, set by scripts/player.gd), never a record, starts no clip and moves nothing but the chest,
## the neck and the head, on top of whatever the body is doing (standing with its weight shifting,
## scripts/characters/idle_life.gd; sitting, scripts/seating/sit_pose.gd; walking). Bodies farther than LEAVE metres
## from you skip it altogether.
##
## It must come after the pose modifiers on its skeleton: it moves itself to the end when one is added after it.

## Where your eye is (world space; Vector3.INF: nowhere, nobody notices), the way you look, and how long you have stood
## still (seconds). scripts/player.gd sets them every frame; a test may set them itself.
static var eye := Vector3.INF
static var eye_look := Vector3.FORWARD
static var eye_still := 0.0

## The body is talking with you (scripts/residents.gd): it keeps its eyes on you and does not get bored.
var engaged := false
## Someone it is talking with on an errand (scripts/errands.gd, from the server's record): while set (world space, the
## visitor's head), it looks there instead of at you, held and never bored. Vector3.INF: nobody.
var visitor := Vector3.INF
## Where the body is about to turn (radians from its facing, + to its left; scripts/walker.gd sets it while it walks a
## bend or turns on the spot): the head leads the turn when it is not looking at you (DECISIONS 132).
var lead := 0.0

## Within this far (metres) it notices you, and lets go beyond LEAVE.
const RANGE := 5.0
const LEAVE := 6.5
## How far either way of straight ahead it can see you (radians from its body's facing): a little behind the shoulder.
const CONE := 1.95
## How far the head can turn (radians, all the body's share together) and look down or up.
const TURN := 1.35
const PITCH := Vector2(-0.6, 0.4)
## Of a turn beyond SHOULDERS_FROM, the chest's share (at most CHEST_MOST); of the rest, the neck's (the head the rest).
const SHOULDERS_FROM := 0.6
const CHEST_SHARE := 0.5
const CHEST_MOST := 0.45
const NECK_SHARE := 0.45
const NECK_PITCH_SHARE := 0.4
## How much of the look it gives (1 would be the whole turn, on top of nothing the clip does); bored, this share of it.
const WEIGHT := 0.9
const BORED_WEIGHT := 0.22
## Leading a turn: how much of the turn the head gives, how quickly it comes in and goes (seconds), looking a little down
## the way it goes.
const LEAD_WEIGHT := 0.8
const LEAD_EASE := 0.3
const LEAD_PITCH := -0.08
## Seconds: the beat before it turns (between), how long the look takes to come in and to let go, how quickly the
## head follows you (a time constant) and at most how fast it turns (radians a second).
const BEAT := Vector2(0.25, 0.65)
const EASE_IN := 0.7
const EASE_OUT := 1.1
const FOLLOW := 0.16
const FASTEST := 3.2
## Glances away: every so often (seconds between), for so long, so far to one side (radians).
const GLANCE_EVERY := Vector2(4.0, 9.0)
const GLANCE_FOR := Vector2(0.7, 1.8)
const GLANCE_ANGLE := Vector2(0.45, 0.95)
## Losing interest: after this long holding the look with nothing happening (you neither moving nor talking), for so long.
const BORED_AFTER := Vector2(14.0, 26.0)
const BORED_FOR := Vector2(3.5, 7.0)
## The nod: you standing still this long, within this far, in front of it (radians from its facing) and looking at it
## (the cosine of the angle off the middle of your view); this deep (radians) over NOD_TIME.
const NOD_STILL := 0.6
const NOD_RANGE := 3.4
const NOD_FRONT := 0.6
const NOD_LOOKED_AT := 0.93
const NOD_DEPTH := 0.2
const NOD_TIME := 0.9

const CHEST := "DEF-spine.003"
const NECK := "DEF-neck"
const HEAD := "DEF-head"

## What it is doing now, for tests and the motion review: noticing you, its gaze (yaw + to its left, pitch + up,
## radians from its body's facing), how much of the look it gives (0..1), whether a nod is under way and how many it
## has given, and whether it is glancing away or bored.
var noticing := false
var gaze := Vector2.ZERO
var weight := 0.0
var nodding := false
var nods := 0
var glancing := false
var bored := false
## The way the head faces as this left it (the body's frame): the skeleton hands back the unmodified pose outside the
## modification, so tests read it here.
var facing := Vector3.BACK

var _bones := {}
var _head_rest := Basis()
var _beat := -1.0
var _glance_in := 0.0
var _glance_left := 0.0
var _glance := Vector2.ZERO
var _held := 0.0
var _bored_at := 0.0
var _bored_left := 0.0
var _nod := -1.0
var _nodded := false
var _since_eye_moved := 0.0
var _last_eye := Vector3.INF
var _rng := RandomNumberGenerator.new()
## The head's turn is a turn being led (not a look at you), until it looks at you again.
var _led := false

func _ready() -> void:
	_rng.randomize()
	_glance_in = _rng.randf_range(GLANCE_EVERY.x, GLANCE_EVERY.y)
	_bored_at = _rng.randf_range(BORED_AFTER.x, BORED_AFTER.y)
	var parent := get_parent()
	if parent and not parent.child_entered_tree.is_connected(_on_sibling):
		parent.child_entered_tree.connect(_on_sibling)

## A pose modifier added after this one (a sitter's): this goes back to the end, so it turns the head of the pose.
func _on_sibling(node: Node) -> void:
	if node != self and node is SkeletonModifier3D:
		_to_end.call_deferred()

func _to_end() -> void:
	var parent := get_parent()
	if parent and get_index() != parent.get_child_count() - 1:
		parent.move_child(self, -1)

func _process_modification_with_delta(delta: float) -> void:
	var skeleton := get_skeleton()
	if skeleton == null or not skeleton.is_inside_tree() or (_bones.is_empty() and not _find(skeleton)):
		return
	var frame := skeleton.global_transform
	var head: int = _bones[HEAD]
	var head_pose := skeleton.get_bone_global_pose(head)
	var head_world := frame * head_pose.origin
	var seen := visitor if visitor != Vector3.INF else eye
	var distance := head_world.distance_to(seen) if seen != Vector3.INF else INF
	var leading := absf(lead) > 0.08
	if distance > LEAVE + 2.0 and weight <= 0.0 and not leading:
		noticing = false
		_beat = -1.0
		_nodded = false
		return
	# Where you are from its head, in the body's own frame (+Z ahead, +X its left, +Y up).
	var toward := Vector3.ZERO
	if seen != Vector3.INF:
		toward = (frame.affine_inverse() * seen) - head_pose.origin
	var yaw := atan2(toward.x, toward.z)
	var pitch := atan2(toward.y, Vector2(toward.x, toward.z).length())
	var wants := seen != Vector3.INF and absf(yaw) < CONE and distance < (LEAVE if noticing else RANGE)
	if wants and not noticing:
		if _beat < 0.0:
			_beat = _rng.randf_range(BEAT.x, BEAT.y)
		_beat -= delta
		if _beat <= 0.0:
			noticing = true
			_held = 0.0
			_glance_in = _rng.randf_range(GLANCE_EVERY.x, GLANCE_EVERY.y)
	elif not wants:
		noticing = false
		_beat = -1.0
	if distance > LEAVE:
		_nodded = false
	_life(delta, distance, yaw)
	var full := WEIGHT * (BORED_WEIGHT if bored else 1.0)
	var target_weight := full if noticing else 0.0
	if not noticing and leading:
		full = LEAD_WEIGHT
		target_weight = LEAD_WEIGHT
	var ease := LEAD_EASE if leading and not noticing else (EASE_IN if target_weight > weight else EASE_OUT)
	weight = move_toward(weight, target_weight, delta / ease)
	# Where it looks: at you, within its reach, off to one side while it glances away, dipped in a nod; or, not looking at
	# you, the way it is turning.
	var want := Vector2(clampf(yaw, -TURN, TURN), clampf(pitch, PITCH.x, PITCH.y))
	if noticing:
		_led = false
	elif leading:
		_led = true
	if _led:
		want = Vector2(clampf(lead, -TURN, TURN), LEAD_PITCH if leading else 0.0)
	elif glancing or bored:
		want = Vector2(clampf(want.x + _glance.x, -TURN, TURN), clampf(_glance.y, PITCH.x, PITCH.y))
	if _nod >= 0.0:
		var u := clampf(_nod / NOD_TIME, 0.0, 1.0)
		# Down quickly, up a little slower: a nod, not a bob.
		var dip := sin(PI * pow(u, 0.7))
		want.y -= NOD_DEPTH * dip
	var follow := 1.0 - exp(-delta / FOLLOW) if delta > 0.0 else 1.0
	var step := (want - gaze) * follow
	if step.length() > FASTEST * delta and delta > 0.0:
		step = step.normalized() * FASTEST * delta
	gaze += step
	if weight > 0.001:
		_turn(skeleton, smoothstep(0.0, 1.0, weight / maxf(full, 0.001)) * full)
	facing = _facing(skeleton.get_bone_global_pose(head).basis)

## Glances away, getting bored, and the nod.
func _life(delta: float, distance: float, yaw: float) -> void:
	# Whether you have moved (stood still, walked up, turned to it): a wandering eye wakes a bored body.
	if _last_eye != Vector3.INF and eye != Vector3.INF and _last_eye.distance_to(eye) > 0.02:
		_since_eye_moved = 0.0
	else:
		_since_eye_moved += delta
	_last_eye = eye
	if _nod >= 0.0:
		_nod += delta
		if _nod > NOD_TIME:
			_nod = -1.0
			nodding = false
	if not noticing:
		glancing = false
		bored = false
		return
	_held += delta
	if glancing:
		_glance_left -= delta
		if _glance_left <= 0.0:
			glancing = false
			_glance_in = _rng.randf_range(GLANCE_EVERY.x, GLANCE_EVERY.y)
	elif not bored and _nod < 0.0:
		_glance_in -= delta
		if _glance_in <= 0.0:
			glancing = true
			_glance_left = _rng.randf_range(GLANCE_FOR.x, GLANCE_FOR.y)
			var side := 1.0 if _rng.randf() < 0.5 else -1.0
			_glance = Vector2(side * _rng.randf_range(GLANCE_ANGLE.x, GLANCE_ANGLE.y), _rng.randf_range(-0.3, 0.02))
	if bored:
		_bored_left -= delta
		# Bored until its time is up, or until you move or speak to it.
		if _bored_left <= 0.0 or engaged or _since_eye_moved < 0.1:
			bored = false
			_held = 0.0
			_bored_at = _rng.randf_range(BORED_AFTER.x, BORED_AFTER.y)
	elif not engaged and _since_eye_moved > 2.0 and _held > _bored_at and _nod < 0.0:
		bored = true
		glancing = false
		_bored_left = _rng.randf_range(BORED_FOR.x, BORED_FOR.y)
		# Out at the world: well off to one side, eyes level.
		_glance = Vector2((1.0 if _rng.randf() < 0.5 else -1.0) * _rng.randf_range(0.8, 1.2), _rng.randf_range(-0.12, 0.05))
	# You stopped in front of it and look at it: a small nod, once each time you come up.
	if not _nodded and _nod < 0.0 and eye_still > NOD_STILL and distance < NOD_RANGE and absf(yaw) < NOD_FRONT \
			and weight > 0.5 * WEIGHT and _looked_at():
		_nod = 0.0
		_nodded = true
		nodding = true
		nods += 1
		glancing = false
		bored = false

## Whether you look at its head (near the middle of your view).
func _looked_at() -> bool:
	var skeleton := get_skeleton()
	if skeleton == null or eye == Vector3.INF:
		return false
	var head_world := skeleton.global_transform * skeleton.get_bone_global_pose(_bones[HEAD]).origin
	return eye_look.normalized().dot((head_world - eye).normalized()) > NOD_LOOKED_AT

## Turns the chest, the neck and the head so the head looks `gaze`, `amount` of the way from where the pose had it.
func _turn(skeleton: Skeleton3D, amount: float) -> void:
	var head: int = _bones[HEAD]
	var neck: int = _bones[NECK]
	var chest: int = _bones[CHEST]
	var now := _facing(skeleton.get_bone_global_pose(head).basis)
	var from := Vector2(atan2(now.x, now.z), asin(clampf(now.y, -1.0, 1.0)))
	var turn := Vector2(wrapf(gaze.x - from.x, -PI, PI), gaze.y - from.y) * amount
	var shoulders := signf(turn.x) * minf(maxf(absf(turn.x) - SHOULDERS_FROM * amount, 0.0) * CHEST_SHARE, CHEST_MOST)
	var held := skeleton.get_bone_global_pose(chest)
	held.basis = Basis(Vector3.UP, shoulders) * held.basis
	skeleton.set_bone_global_pose(chest, held)
	var neck_yaw := (turn.x - shoulders) * NECK_SHARE
	var across := Basis(Vector3.UP, from.x + shoulders + neck_yaw) * Vector3.RIGHT
	held = skeleton.get_bone_global_pose(neck)
	held.basis = Basis(across, -turn.y * NECK_PITCH_SHARE) * Basis(Vector3.UP, neck_yaw) * held.basis
	skeleton.set_bone_global_pose(neck, held)
	# The head the rest of the way: from where it faces now to where it should.
	var pose := skeleton.get_bone_global_pose(head)
	var faces := _facing(pose.basis)
	var aim := Basis(Vector3.UP, from.x + turn.x) * Basis(Vector3.RIGHT, -(from.y + turn.y)) * Vector3.BACK
	if faces.dot(aim) < 0.99999:
		pose.basis = Basis(Quaternion(faces, aim.normalized())) * pose.basis
		skeleton.set_bone_global_pose(head, pose)

## The way a head turned `basis` faces (the body's frame): its rest faces +Z.
func _facing(basis: Basis) -> Vector3:
	return ((basis.orthonormalized() * _head_rest.inverse()) * Vector3.BACK).normalized()

func _find(skeleton: Skeleton3D) -> bool:
	for bone: String in [CHEST, NECK, HEAD]:
		var index := skeleton.find_bone(bone)
		if index < 0:
			_bones.clear()
			return false
		_bones[bone] = index
	_head_rest = skeleton.get_bone_global_rest(_bones[HEAD]).basis.orthonormalized()
	return true
