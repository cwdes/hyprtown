extends SkeletonModifier3D
## Work shown with the hands (an agent at a task is animated doing something like that task): a procedural pose on top of whatever the body's clip plays (seated, the
## SitPose's; standing, the idle clip), the way DECISIONS 129's filing plays the mail desk's records. It never decides
## anything: a routine that follows a record (scripts/nordic/interiors/work_routine.gd and the rooms' routines) sets
## `mode` while the record says the work is under way and clears it when it isn't, and the pose eases in and out.
##
##   "type"    both hands over a keyboard at `desk`, typing in bursts (a finger tapping, the wrist dipping, the hands
##             drifting along the keys), the head on the screens in `looks` with now and then a glance down at the keys
##   "scroll"  the left hand resting on the keys, the right on the mouse beside them, the index finger clicking now and then
##   "write"   the right hand writing small lines at `desk` (a pen's grip), the left flat holding the paper, the head down
##   "lean"    both hands on a table's edge at `desk`, leaning over it, now and then one hand lifting to hover over what
##             lies there (the model in Builder's hall, the map in Genesis' cliff house)
##   "point"   the right arm raised toward `aim`, the index finger out, the head on it: a gesture at a screen
##   "stamp"   the left hand flat on a sheet at `desk`, the right fist lifting and coming down on it: a change committed,
##             a result stamped (DECISIONS 167)
##   "slump"   the arms let go (the clip's own hang), the chest sunk forward and the head down toward `desk` (a point on
##             the floor or the desk before it): a run that failed, a moment's pause before it goes on
##   "reach"   the right hand's fingertips on `aim` (a book's spine, a pile of letters, a pigeonhole, a card to the
##             board), the palm toward `reach_palm`
## Every mode names where the fingertips go and the wrist is corrected each frame from where they land, so they touch
## what the work is on (DECISIONS 177); the right hand holds `tool` (a pen to write, the stamp to stamp, a card, a letter).
## `lean_in` (0..1) leans the chest closer (reading something on the screen). Every target is a world point; the pose
## turns it into the skeleton's space each frame (+Z ahead, +X the body's left, +Y up), so the body may be seated,
## standing or turned.
##
## Presentation only, like everything a body does: it is not evidence of work. What makes it honest is who sets it.
const SitPose = preload("res://scripts/seating/sit_pose.gd")

## Each key tap (for a quiet click near the owner, and the tests): which hand, 0 left, 1 right.
signal tapped(side: int)

const MODES := ["type", "scroll", "write", "lean", "point", "stamp", "slump", "reach"]
## What the body is doing ("" for nothing: the pose eases out).
var mode := ""
## The work's place (world): the keyboard's middle, the paper, the middle of a table's near edge.
var desk := Vector3.INF
## Where the head looks (world): the first most of the time, the others now and then.
var looks: Array = []
## What a "point" points at, or a "reach" reaches for (world).
var aim := Vector3.INF
## Which way the palm faces on a "reach" (world; ZERO: down, as onto a table): toward a shelf or the board, say.
var reach_palm := Vector3.ZERO
## The mouse (world; INF: to the right of the keys).
var mouse_at := Vector3.INF
## What the right hand holds while it works: "auto" (a pen to write, the stamp to stamp), "" nothing, or "pen",
## "stamp", "card" (a card held up to the board).
var tool := "auto"
## Leaning closer to the screens, 0..1.
var lean_in := 0.0
## Standing on something (a step): the feet this far up and ahead of where the clip has them (a world offset: up the
## step and on to it), stepped up onto it and down from it over STEP_SECONDS, one foot then the other (ZERO: the floor).
var step_on := Vector3.ZERO
## Each finger bone's turn held straight, by bone name (the A_TPose clip's; see straight_from()).
var straight := {}
## How many keys it has struck, and the hands' and head's places as it left them (the skeleton's space), for the tests.
var taps := 0
var posed := {}

## Seconds to come in and to go; how quickly the hands and the head follow a new target (a time constant).
const EASE := 0.5
const FOLLOW := 0.18
const GAZE_FOLLOW := 0.3
## The chest's lean forward in each mode (radians, spread over the two lower spine bones), and how much more `lean_in`
## adds.
const LEAN := {"type": 0.05, "scroll": 0.05, "write": 0.2, "lean": 0.42, "point": 0.0, "stamp": 0.22, "slump": 0.5, "reach": 0.05}
## More lean, up to this much (radians), when the hands can't reach the work from where the body is (a standing body at
## a low desk bends over it), this much per metre short.
const REACH_LEAN := 0.55
const REACH_LEAN_PER_METRE := 2.2
const LEAN_IN := 0.16
## Standing, the bend is shared with the hips (2026-10-10, round two): this much of it is a turn of the pelvis over the
## planted feet (at most HIP_MOST radians), the knees giving the hips this much drop and this much back per radian of
## it, so a tall body at a low surface bends from the hips with its back long instead of hunching from the chest.
const HIP_SHARE := 0.6
const HIP_MOST := 0.6
const HIP_DROP := 0.06
const HIP_BACK := 0.12
## A standing point at something below the hips (a model on a low plinth) bends this much per metre it is below them.
const POINT_LOW_LEAN := 1.0
## A step up or down, seconds: a real step (DECISIONS 185). Up: the weight shifts over the trailing foot and the leading
## (right) foot is lifted, knee high, over the step's edge and set on its tread while the body is still low (the knee
## bent); then the body rises over it, leaning in, the weight going over the leading foot, as the trailing foot pushes
## off, comes up and is set beside it; then it settles. Down is the same played backward: the trailing foot reaches
## down to the floor as the standing knee bends, the body lowers, and the leading foot follows.
const STEP_SECONDS := 1.2
## Its phases, as shares of the step: the leading foot's lift, the body's rise, the trailing foot's lift.
const STEP_LEAD := Vector2(0.0, 0.36)
const STEP_RISE := Vector2(0.3, 0.82)
const STEP_TRAIL := Vector2(0.58, 0.94)
## How high (m) each foot is lifted over the straight line from the floor to the tread (the leading knee high, to clear
## the edge), the pelvis's lean into the rise (radians) and the weight's shift sideways over the standing foot (m).
const STEP_ARC := Vector2(0.16, 0.1)
const STEP_LEAN := 0.22
const STEP_SHIFT := 0.035
## Typing: the hands this far either side of the keyboard's middle, the wrists this far back from the keys they strike
## and this high over them; a tap's dip and length; bursts of typing and the pauses between them (seconds).
const KEYS_APART := 0.1
const WRIST_BACK := 0.075
const WRIST_UP := 0.04
const TAP_DIP := 0.012
## The keys' tops over the keyboard's point (its middle, on the desk), and how high the fingertips hover over them.
const KEY_TOP := 0.012
const KEY_HOVER := 0.006
## Writing: the fingertips this high over the pen's point. Stamping: the fist this high over the sheet at the stroke's
## bottom (the stamp's handle and block under it).
const PEN_GRIP := 0.03
const STAMP_HEIGHT := 0.085
## From the wrist to the middle fingertip, near enough (metres, the skeleton's): the first guess at the wrist, corrected
## from where the tip lands; how quickly the correction follows (seconds) and how far it may go.
const HAND_LENGTH := 0.17
const FIX_FOLLOW := 0.15
const FIX_MOST := 0.2
const TAP_SECONDS := 0.16
const TAP_EVERY := Vector2(0.09, 0.17)
const BURST := Vector2(1.2, 3.6)
const PAUSE := Vector2(0.4, 1.8)
## The mouse, to the body's right of the keys (metres along the skeleton's -X).
const MOUSE := 0.3
## The fingers' bend (degrees at each joint) in each mode: arched over keys, round a pen, flat on a table, a point.
const CURL := {"type": 30.0, "scroll": 24.0, "write": 48.0, "lean": 8.0, "point": 75.0, "rest": 18.0, "stamp": 80.0,
	"slump": 18.0, "reach": 22.0}
## The stamp's beat (seconds): up slowly, down hard, held on the sheet; and how high the fist lifts.
const STAMP_BEAT := 1.5
const STAMP_LIFT := 0.17
const TAP_CURL := 30.0
## A key struck, keyframed over the tap (0..1 of TAP_SECONDS -> the striking finger's extra bend, as a share of
## TAP_CURL): lifted off the key first, down onto it, held a moment, back to the home row. The fingers either side
## follow it a little (TAP_NEIGHBOUR); the thumb strikes the space bar now and then (TAP_THUMB of the taps).
const TAP_KEYS := [Vector2(0.0, 0.0), Vector2(0.22, -0.45), Vector2(0.5, 1.0), Vector2(0.68, 0.9), Vector2(1.0, 0.0)]
const TAP_NEIGHBOUR := 0.22
const TAP_THUMB := 0.12
## Each finger's own rest over the keys (degrees more bend): the index reaching, the little finger tucked.
const KEY_REST := {"f_index": -5.0, "f_middle": 0.0, "f_ring": 4.0, "f_pinky": 8.0}
## Writing: the pen's fingers (index, middle, thumb) flex with each stroke this much (degrees), the other two tucked.
const PEN_FLEX := 7.0
const PEN_TUCK := 22.0
## The last finger bone's length to its tip (metres, the skeleton's).
const TIP := 0.022
## The head turns this far at most (radians), and pitches within these.
const HEAD_TURN := 1.1
const HEAD_PITCH := Vector2(-0.85, 0.4)
const NECK_SHARE := 0.45

const HEAD := "DEF-head"
const NECK := "DEF-neck"
const SPINE := ["DEF-spine.001", "DEF-spine.002", "DEF-spine.003"]
const ARMS := [["DEF-upper_arm.L", "DEF-forearm.L", "DEF-hand.L"], ["DEF-upper_arm.R", "DEF-forearm.R", "DEF-hand.R"]]
const FINGERS := ["f_index", "f_middle", "f_ring", "f_pinky"]

var _bones := {}
var _head_rest := Basis()
var _weight := 0.0
var _clock := 0.0
var _rng := RandomNumberGenerator.new()
## Where each wrist is going (skeleton space, eased), the head's (yaw, pitch), the chest's lean.
var _wrist: Array = [Vector3.INF, Vector3.INF]
## Each hand's palm side in its own bone's frame (laid(); learnt from how its fingers curl).
var _palm_local: Array = [Vector3.BACK, Vector3.BACK]
## Each wrist's correction (skeleton space) from where its fingertip landed, how far each hand falls short of its
## work, and the arm's length.
var _fix: Array = [Vector3.ZERO, Vector3.ZERO]
var _short: Array = [0.0, 0.0]
var _arm_length := 0.55
## Where the pen's point (or the stamp's face) is (skeleton space), for the tool in the hand.
var _pen_point := Vector3.INF
var _props := {}
var _gaze := Vector2(0.0, -0.3)
var _lean := 0.0
## Typing: in a burst or a pause and for how long more; each hand's tap left (seconds), its finger and its drift along
## the keys; when the next tap comes. Which look the head is on and for how long more.
var _typing := true
var _phase_left := 1.0
var _tap: Array = [0.0, 0.0]
var _finger: Array = [0, 1]
var _drift: Array = [0.0, 0.0]
var _next_tap := 0.0
var _look_index := 0
var _look_left := 2.0
## Leaning: the hand that hovers over the table, and the clock of its lift.
var _hover := 0.0
## The share of the bend taken at the hips (eased: 0 seated, 1 standing), and the step's progress (0 on the floor, 1
## up) toward `step_on` (the last step's, kept while stepping down).
var _standing := 0.0
var _step := 0.0
var _stepped := Vector3.ZERO
## The hand that struck last (typing alternates between them, mostly).
var _last_side := 0

## The work pose on `body`'s skeleton (made the first time, a child of the skeleton after its seated pose), or null for
## a body without one.
static func on(body: Node3D) -> SkeletonModifier3D:
	var skeleton := body.get("skeleton") as Skeleton3D if body != null else null
	if skeleton == null:
		return null
	var found := skeleton.get_node_or_null("WorkPose") as SkeletonModifier3D
	if found != null:
		return found
	var made: SkeletonModifier3D = load("res://scripts/characters/work_pose.gd").new()
	made.name = "WorkPose"
	made.straight = straight_from(body.get("player") as AnimationPlayer)
	skeleton.add_child(made)
	return made

## The fingers' straight turns from the A_TPose clip (the hands open), by bone name: they bend from these (scripts/seating/
## sitter.gd reads them the same way for the seated pose).
static func straight_from(animation: AnimationPlayer) -> Dictionary:
	var out := {}
	var held := animation.get_animation("A_TPose") if animation != null and animation.has_animation("A_TPose") else null
	if held:
		for track in held.get_track_count():
			var bone := String(held.track_get_path(track).get_subname(0))
			if held.track_get_type(track) == Animation.TYPE_ROTATION_3D and (bone.begins_with("DEF-f_") or bone.begins_with("DEF-thumb")):
				out[bone] = held.rotation_track_interpolate(track, 0.0)
	return out

func _ready() -> void:
	_rng.randomize()
	_clock = _rng.randf() * 30.0
	influence = 0.0
	var parent := get_parent()
	if parent and not parent.child_entered_tree.is_connected(_on_sibling):
		parent.child_entered_tree.connect(_on_sibling)

## A seated pose added after this one (a sitter made later): it goes before this, so the hands work on the seated body.
func _on_sibling(node: Node) -> void:
	if node != self and node is SitPose:
		_before_me.call_deferred(node)

func _before_me(node: Node) -> void:
	var parent := get_parent()
	if parent and is_instance_valid(node) and node.get_parent() == parent and node.get_index() > get_index():
		parent.move_child(node, get_index())

## Whether the pose is showing (coming in, held or going).
func showing() -> bool:
	return _weight > 0.0

func _process_modification_with_delta(delta: float) -> void:
	var wanted := 1.0 if mode in MODES and (desk.is_finite() or (mode in ["point", "reach"] and aim.is_finite())) else 0.0
	_weight = move_toward(_weight, wanted, delta / EASE)
	influence = smoothstep(0.0, 1.0, _weight)
	if _weight <= 0.0:
		_wrist = [Vector3.INF, Vector3.INF]
		_fix = [Vector3.ZERO, Vector3.ZERO]
		_short = [0.0, 0.0]
		_step = 0.0
		posed.clear()
		_show_tool("")
		return
	var skeleton := get_skeleton()
	if skeleton == null or (_bones.is_empty() and not _find(skeleton)):
		return
	_clock += delta
	if wanted > 0.0:
		_rhythm(delta)
	var to_skeleton := skeleton.global_transform.affine_inverse()
	var keys: Vector3 = to_skeleton * desk if desk.is_finite() else (to_skeleton * aim if aim.is_finite() else Vector3(0.0, 0.8, 0.4))
	_bend(skeleton, keys, delta)
	_look(skeleton, to_skeleton, keys, delta)
	_pen_point = Vector3.INF
	posed.erase("goal.L")
	posed.erase("goal.R")
	for side in 2:
		_arm(skeleton, to_skeleton, side, keys, delta)
	posed["mode"] = mode
	posed["keys"] = keys
	_hold(skeleton)

# ---- the rhythm --------------------------------------------------------------------------------------------------------

## Typing comes in bursts with pauses between; each tap is one finger of one hand. The head moves between its looks.
func _rhythm(delta: float) -> void:
	for side in 2:
		_tap[side] = maxf(float(_tap[side]) - delta, 0.0)
	_phase_left -= delta
	if _phase_left <= 0.0:
		_typing = not _typing
		_phase_left = _rng.randf_range(BURST.x, BURST.y) if _typing else _rng.randf_range(PAUSE.x, PAUSE.y)
	var striking := (mode == "type" and _typing) or (mode == "scroll" and _rng.randf() < delta * 0.6)
	_next_tap -= delta
	if striking and _next_tap <= 0.0:
		# The hands mostly take turns; now and then a thumb on the space bar (finger 4).
		var side := 1 if mode == "scroll" else (1 - _last_side if _rng.randf() < 0.75 else _last_side)
		_last_side = side
		_tap[side] = TAP_SECONDS
		_finger[side] = 0 if mode == "scroll" else (4 if _rng.randf() < TAP_THUMB else _rng.randi_range(0, 3))
		if mode == "type":
			_drift[side] = clampf(float(_drift[side]) + _rng.randf_range(-0.018, 0.018), -0.035, 0.035)
		_next_tap = _rng.randf_range(TAP_EVERY.x, TAP_EVERY.y)
		taps += 1
		tapped.emit(side)
	_look_left -= delta
	if _look_left <= 0.0 and not looks.is_empty():
		# Mostly the first look (the main screen); now and then another, or (typing) a glance down at the keys.
		var roll := _rng.randf()
		if roll < 0.6 or looks.size() == 1:
			_look_index = 0
		elif mode == "type" and roll > 0.9:
			_look_index = -1
		else:
			_look_index = _rng.randi_range(1, looks.size() - 1)
		_look_left = _rng.randf_range(0.8, 1.6) if _look_index == -1 else _rng.randf_range(1.8, 4.5)
	_hover += delta
	if mode == "stamp":
		var before := fmod(_clock - delta, STAMP_BEAT)
		if before < 0.95 and fmod(_clock, STAMP_BEAT) >= 0.95:
			taps += 1
			tapped.emit(1)

# ---- the body ----------------------------------------------------------------------------------------------------------

## The body bending toward the work, eased: seated, at the chest; standing, from the hips as well (the pelvis turned
## over the feet, the knees giving, the feet where the clip has them), and up on a step when there is one.
func _bend(skeleton: Skeleton3D, keys: Vector3, delta: float) -> void:
	var target: float = LEAN.get(mode, 0.0) + LEAN_IN * clampf(lean_in, 0.0, 1.0)
	if mode != "point" and mode != "slump":
		target += minf(maxf(_short[0], _short[1]) * REACH_LEAN_PER_METRE, REACH_LEAN)
	var hip: int = _bones["hips"]
	var hips := skeleton.get_bone_global_pose(hip)
	_standing = move_toward(_standing, 0.0 if _seated(skeleton) else 1.0, delta / 0.4)
	if mode == "point" and _standing > 0.0:
		# Pointing out over something low (a model on a low plinth): bending down over it.
		target += clampf((hips.origin.y - keys.y) * POINT_LOW_LEAN, 0.0, 0.5)
	_lean = lerpf(_lean, target, 1.0 - exp(-delta / 0.6))
	if step_on != Vector3.ZERO:
		_stepped = skeleton.global_basis.inverse() * step_on
	_step = move_toward(_step, 1.0 if step_on != Vector3.ZERO else 0.0, delta / STEP_SECONDS)
	var bend_hips := minf(_lean * HIP_SHARE, HIP_MOST) * _standing
	if bend_hips > 0.001 or _step > 0.0:
		# The feet as the clip has them (the ankles and their turn), before the pelvis moves and carries them.
		var feet := []
		for chain: Array in _bones["legs"]:
			feet.append(skeleton.get_bone_global_pose(chain[2]))
		# A step (STEP_SECONDS): the leading (right) foot up first, then the body rising over it as the other pushes off.
		var rise := smoothstep(STEP_RISE.x, STEP_RISE.y, _step)
		var up := _stepped * rise
		var lifts: Array = [smoothstep(STEP_TRAIL.x, STEP_TRAIL.y, _step), smoothstep(STEP_LEAD.x, STEP_LEAD.y, _step)]
		# The weight over the trailing (left) foot while the leading one lifts, then over the leading one as it rises.
		var toward_left := signf((feet[0] as Transform3D).origin.x - (feet[1] as Transform3D).origin.x)
		var shift := STEP_SHIFT * (_bell(_step, 0.0, STEP_LEAD.y + 0.04) - _bell(_step, STEP_RISE.x, STEP_TRAIL.y))
		var step_lean := STEP_LEAN * _bell(_step, STEP_RISE.x, STEP_RISE.y + 0.1)
		hips.basis = Basis(Vector3.RIGHT, bend_hips + step_lean) * hips.basis
		hips.origin += up + Vector3(toward_left * shift, -HIP_DROP * bend_hips, -HIP_BACK * sin(bend_hips))
		skeleton.set_bone_global_pose(hip, hips)
		var moved := 0.0
		for side in 2:
			var chain: Array = _bones["legs"][side]
			var foot: Transform3D = feet[side]
			var lifted: float = lifts[side]
			# On the step the feet stand side by side on its tread (whatever stride the clip stands in), the ankle a
			# little behind its middle; a foot in the air between floor and step goes up over the step's edge.
			var on_step := Vector3(foot.origin.x * 0.55, minf((feet[0] as Transform3D).origin.y, (feet[1] as Transform3D).origin.y), -0.05) + _stepped
			var arc := (STEP_ARC.y if side == 0 else STEP_ARC.x) * sin(PI * lifted) if _step < 1.0 else 0.0
			var ankle := foot.origin.lerp(on_step, lifted) + Vector3.UP * arc
			SitPose.reach(skeleton, chain, ankle, Vector3(0.12 * (1.0 if side == 0 else -1.0), 0.0, 1.0), foot.basis)
			moved = maxf(moved, skeleton.get_bone_global_pose(chain[2]).origin.distance_to(ankle))
			posed["ankle." + ("L" if side == 0 else "R")] = skeleton.global_transform * skeleton.get_bone_global_pose(chain[2]).origin
		# How far each ankle ended from where it should be (the clip's place, or on the step): the tests.
		posed["feet_off"] = moved
	else:
		posed["feet_off"] = 0.0
	posed["hips_bend"] = bend_hips
	posed["step"] = _step
	var lower: Array = _bones["spine"]
	for index in 2:
		var bone: int = lower[index]
		var at := skeleton.get_bone_global_pose(bone)
		at.basis = Basis(Vector3.RIGHT, (_lean * 0.5) - bend_hips * 0.5) * at.basis
		skeleton.set_bone_global_pose(bone, at)

## 0 outside `a`..`b`, rising to 1 at its middle and back (eased).
static func _bell(t: float, a: float, b: float) -> float:
	return sin(PI * smoothstep(a, b, t)) if t > a and t < b else 0.0

## Whether the body is seated (its SitPose in): the bend then stays at the chest.
func _seated(skeleton: Skeleton3D) -> bool:
	var sit := skeleton.get_node_or_null("SitPose") as SkeletonModifier3D
	return sit != null and sit.active and sit.influence > 0.05

## The head on what it is looking at (eased), the neck taking part of the turn.
func _look(skeleton: Skeleton3D, to_skeleton: Transform3D, keys: Vector3, delta: float) -> void:
	var head: int = _bones[HEAD]
	var origin := skeleton.get_bone_global_pose(head).origin
	var point := keys
	if mode == "point" and aim.is_finite():
		point = to_skeleton * aim
	elif _look_index >= 0 and _look_index < looks.size() and (looks[_look_index] as Vector3).is_finite():
		point = to_skeleton * (looks[_look_index] as Vector3)
	var along := point - origin
	if along.length() < 0.01:
		return
	along = along.normalized()
	var wanted := Vector2(clampf(atan2(along.x, along.z), -HEAD_TURN, HEAD_TURN),
		clampf(asin(clampf(along.y, -1.0, 1.0)), HEAD_PITCH.x, HEAD_PITCH.y))
	_gaze = _gaze.lerp(wanted, 1.0 - exp(-delta / GAZE_FOLLOW))
	var target := (Basis(Vector3.UP, _gaze.x) * Basis(Vector3.RIGHT, -_gaze.y) * _head_rest).orthonormalized()
	var now := skeleton.get_bone_global_pose(head)
	var turn := (target * now.basis.orthonormalized().inverse()).get_rotation_quaternion()
	var neck: int = _bones[NECK]
	var held := skeleton.get_bone_global_pose(neck)
	held.basis = Basis(Quaternion.IDENTITY.slerp(turn, NECK_SHARE)) * held.basis
	skeleton.set_bone_global_pose(neck, held)
	now = skeleton.get_bone_global_pose(head)
	now.basis = target.scaled(now.basis.get_scale())
	skeleton.set_bone_global_pose(head, now)
	posed["gaze"] = _gaze

## One arm to where the work puts its hand, the hand laid as the work holds it and its fingers bent for it. Each mode
## names where the fingertips go (`goal`: on the keys, the mouse, the sheet, the table's edge, the thing reached for);
## the wrist is placed from that and then corrected from where the fingertip really lands (_fix: the hand's own length
## and the fingers' curl decide that, so it is measured each frame rather than assumed), so the contact is real.
func _arm(skeleton: Skeleton3D, to_skeleton: Transform3D, side: int, keys: Vector3, delta: float) -> void:
	var chain: Array = _bones["arms"][side]
	var out := 1.0 if side == 0 else -1.0
	var shoulder := skeleton.get_bone_global_pose(chain[0]).origin
	# Ahead, level, from the shoulder to the work.
	var ahead := Vector3(keys.x - shoulder.x, 0.0, keys.z - shoulder.z)
	ahead = ahead.normalized() if ahead.length() > 0.05 else Vector3.BACK
	var across := Vector3.UP.cross(ahead).normalized()  # the body's left, along the work
	var goal := Vector3.INF
	var fingers := ahead
	var pole := Vector3(0.55 * out, -0.7, -0.45)
	var palm := Vector3.DOWN
	var curl: float = CURL.get(mode, 20.0)
	var tapping := -1
	match mode:
		"type":
			# The fingers on the home row, each hand a hand's width from the middle, hovering a few millimetres over the
			# keys and coming down onto one for each tap.
			var key: Vector3 = keys + across * (KEYS_APART * out + float(_drift[side])) + ahead * 0.012
			goal = key + Vector3.UP * (KEY_TOP + KEY_HOVER - TAP_DIP * _pulse(side))
			fingers = (Basis(Vector3.UP, -0.18 * out) * ahead - Vector3.UP * 0.3).normalized()
			tapping = int(_finger[side]) if _tap[side] > 0.0 else -1
		"scroll":
			if side == 0:
				goal = keys + across * KEYS_APART + ahead * 0.012 + Vector3.UP * (KEY_TOP + KEY_HOVER)
				curl = CURL["type"]
			else:
				var mouse: Vector3 = (to_skeleton * mouse_at) if mouse_at.is_finite() else keys - across * MOUSE
				goal = mouse + ahead * (0.035 + 0.01 * sin(_clock * 0.7)) + Vector3.UP * (0.03 - 0.004 * _pulse(side))
				tapping = 0 if _tap[side] > 0.0 else -1
			fingers = (ahead - Vector3.UP * 0.3).normalized()
		"write":
			if side == 1:
				# Small lines across the page: a quick to-and-fro along the line, the pen lifting between words, the
				# fingertips a pen's grip above the paper.
				var line := fmod(_clock * 0.35, 1.0)
				var pen: Vector3 = keys - across * (-0.03 + 0.09 * line + 0.006 * sin(_clock * 13.0)) - ahead * (0.025 * floor(fmod(_clock * 0.35, 4.0)) - 0.02)
				pen += Vector3.UP * (0.004 * maxf(sin(_clock * 4.3), 0.0))
				_pen_point = pen
				goal = pen + Vector3.UP * PEN_GRIP - ahead * 0.015
				fingers = (Basis(Vector3.UP, 0.45) * ahead - Vector3.UP * 0.55).normalized()
			else:
				goal = keys + across * 0.14 + ahead * 0.04 + Vector3.UP * 0.006
				fingers = (Basis(Vector3.UP, -0.35) * ahead).normalized()
				curl = CURL["lean"]
		"lean":
			goal = keys + across * (0.26 * out) + ahead * 0.06 + Vector3.UP * 0.006
			fingers = (Basis(Vector3.UP, -0.15 * out) * ahead - Vector3.UP * 0.15).normalized()
			# Now and then the right hand lifts off the edge and hovers out over what is on the table, then comes back.
			var lift := 0.0 if side == 0 else clampf(sin(_hover * TAU / 9.0) * 1.6 - 0.6, 0.0, 1.0)
			if lift > 0.0:
				var over := keys + across * (-0.12 + 0.06 * sin(_hover * 0.9)) + ahead * 0.3 + Vector3.UP * 0.1
				goal = goal.lerp(over, lift)
				curl = lerpf(curl, CURL["rest"] + 10.0, lift)
				fingers = fingers.lerp((ahead - Vector3.UP * 0.6).normalized(), lift).normalized()
		"stamp":
			if side == 0:
				goal = keys + across * 0.15 + ahead * 0.04 + Vector3.UP * 0.006
				fingers = (Basis(Vector3.UP, -0.35) * ahead).normalized()
				curl = CURL["lean"]
			else:
				# The stamp's handle in the fist: up over most of the beat, down hard so its face meets the sheet, held
				# there a moment.
				var t := fmod(_clock, STAMP_BEAT)
				var lift := smoothstep(0.0, 0.8, t) if t < 0.85 else (1.0 - smoothstep(0.85, 0.95, t) if t < 0.95 else 0.0)
				_pen_point = keys - across * 0.04
				goal = _pen_point + Vector3.UP * (STAMP_HEIGHT + STAMP_LIFT * lift)
				fingers = (ahead - Vector3.UP * 0.9).normalized()
				palm = -across
		"reach":
			# A hand out to a thing (a book on a shelf, a letter, a card to the board), the fingertips on it.
			if side == 0 or not aim.is_finite():
				return
			goal = to_skeleton * aim
			var toward := goal - shoulder
			fingers = toward.normalized()
			palm = (to_skeleton.basis * reach_palm).normalized() if reach_palm != Vector3.ZERO else Vector3.DOWN
			pole = Vector3(0.3 * out, -1.0, -0.3)
			curl = CURL["reach"]
		"slump":
			return
		"point":
			if side == 0:
				return
			var target := to_skeleton * aim
			var toward := (target - shoulder).normalized()
			toward.y = clampf(toward.y, -0.3, 0.55)
			toward = toward.normalized()
			# A speaker's gesture: the arm out at the thing, beating a little with the words.
			var wrist_at := shoulder + toward * 0.5 + Vector3.UP * (0.025 * sin(_clock * 3.1))
			_place(skeleton, chain, side, wrist_at, toward, pole, Vector3.DOWN, curl, -1, delta)
			return
		_:
			return
	if posed.get("mode", "") != mode:
		_fix[side] = Vector3.ZERO
	# The wrist from the goal: back along the fingers by the hand's length, and up by the curl's drop; then the correction.
	var wrist: Vector3 = goal - fingers * HAND_LENGTH + Vector3.UP * (HAND_LENGTH * 0.35 * sin(deg_to_rad(curl))) + _fix[side]
	_short[side] = maxf(wrist.distance_to(shoulder) - _arm_length * 0.97, 0.0)
	var tip := _place(skeleton, chain, side, wrist, fingers, pole, palm, curl, tapping, delta)
	# Where the fingertip landed against where the work needs it: the next frame's wrist moves by the difference.
	# (Not while a finger strikes: the hand stays where it is and the finger goes down to the key.)
	var miss := goal - tip
	if tapping < 0:
		_fix[side] = ((_fix[side] as Vector3) + miss * minf(1.0, delta / FIX_FOLLOW)).limit_length(FIX_MOST)
	var tag := "L" if side == 0 else "R"
	posed["goal." + tag] = skeleton.global_transform * goal

## The arm to `wrist` (eased), the hand laid along `fingers` with its palm to `palm`, the fingers bent; the middle
## fingertip's place (skeleton space) as it lands.
func _place(skeleton: Skeleton3D, chain: Array, side: int, wrist: Vector3, fingers: Vector3, pole: Vector3, palm: Vector3,
		curl: float, tapping: int, delta: float) -> Vector3:
	if not (_wrist[side] as Vector3).is_finite():
		_wrist[side] = wrist
	_wrist[side] = (_wrist[side] as Vector3).lerp(wrist, 1.0 - exp(-delta / FOLLOW))
	SitPose.reach(skeleton, chain, _wrist[side], pole, laid(fingers, palm, _palm_local[side]))
	posed["palm." + ("L" if side == 0 else "R")] = (skeleton.global_basis * palm).normalized()
	posed["along." + ("L" if side == 0 else "R")] = (skeleton.global_basis * fingers).normalized()
	_bend_fingers(skeleton, side, curl, tapping, mode == "point" and side == 1)
	var tag := "L" if side == 0 else "R"
	posed["wrist." + tag] = _wrist[side]
	# The way the fingers really curl, in the hand's own frame: that is the palm's side (the rig's finger bones are
	# rolled against the hand's, so it is measured, not assumed; it never changes, so it is learnt once and kept).
	var knuckle: Transform3D = skeleton.get_bone_global_pose(_bones["fingers"]["f_middle.2." + tag])
	var tip := skeleton.get_bone_global_pose(_bones["fingers"]["f_middle.3." + tag])
	var hand_now := skeleton.get_bone_global_pose(chain[2])
	if curl >= 20.0 and not (mode == "point" and side == 1):
		var first := (knuckle.origin - skeleton.get_bone_global_pose(_bones["fingers"]["f_middle.1." + tag]).origin).normalized()
		var bent := tip.origin - knuckle.origin
		bent = bent - first * bent.dot(first)
		if bent.length() > 0.002:
			var local := hand_now.basis.orthonormalized().inverse() * bent.normalized()
			local.y = 0.0
			if local.length() > 0.1:
				_palm_local[side] = (_palm_local[side] as Vector3).lerp(local.normalized(), 0.5).normalized()
	# Where the middle fingertip is now (the contact the pose claims), in the world: the tests and the close-ups measure it.
	posed["tip." + tag] = skeleton.global_transform * (tip.origin + tip.basis.y.normalized() * TIP)
	var reach_out: Vector3 = tip.origin - knuckle.origin
	var first_dir := (knuckle.origin - hand_now.origin).normalized()
	posed["curl." + tag] = (reach_out - first_dir * reach_out.dot(first_dir)).normalized()
	return tip.origin + tip.basis.y.normalized() * TIP

## The hand's turn with its bone (Y) along `fingers` and its palm facing `palm`: `palm_local` is the palm's side in the
## hand bone's own frame (the way its fingers curl; measured in _arm). SitPose.lay_hand reads the palm from a resting
## clip; with the rig's rest it laid the hands on edge, the fingers curling sideways toward each other (2026-10-10).
static func laid(fingers: Vector3, palm := Vector3.DOWN, palm_local := Vector3.BACK) -> Basis:
	var along := fingers.normalized()
	var under := palm - along * palm.dot(along)
	if under.length() < 0.001:
		under = Vector3.BACK - along * Vector3.BACK.dot(along)
	under = under.normalized()
	var p := Vector3(palm_local.x, 0.0, palm_local.z).normalized()
	var source := Basis(p, Vector3.UP, p.cross(Vector3.UP))
	var target := Basis(under, along, under.cross(along))
	return target * source.transposed()

## Where a thing carried in a hand lies (a letter, an envelope): flat in the palm under the thumb, as a transform in the
## hand bone's own frame (for a child of a BoneAttachment3D on it, so it rides the hand whatever the clip does with it,
## at no cost a frame). Its +Y faces out of the palm, its +Z runs along the fingers. The palm's side is read from which
## way the rig's fingers curl, as laid() reads it (the finger bones bend about their own X, toward their +Z).
static func in_palm(skeleton: Skeleton3D, side: int) -> Transform3D:
	var suffix := ".L" if side == 0 else ".R"
	var hand := skeleton.find_bone("DEF-hand" + suffix)
	var finger := skeleton.find_bone("DEF-f_middle.01" + suffix)
	if hand < 0 or finger < 0:
		return Transform3D(Basis(), Vector3(0.0, 0.08, 0.03))
	var hand_rest := skeleton.get_bone_global_rest(hand)
	var finger_rest := skeleton.get_bone_global_rest(finger)
	var palm := hand_rest.basis.orthonormalized().inverse() * finger_rest.basis.orthonormalized().z
	palm.y = 0.0
	palm = palm.normalized() if palm.length() > 0.01 else Vector3.BACK
	# The palm's middle: most of the way to the knuckles, a finger's thickness out from it.
	var knuckle := (hand_rest.affine_inverse() * finger_rest.origin)
	var origin := Vector3(0.0, knuckle.y * 0.62, 0.0) + palm * 0.028
	var along := Vector3.UP
	return Transform3D(Basis(palm.cross(along).normalized(), palm, along), origin)

## A tap's shape over its length: down and back up.
func _pulse(side: int) -> float:
	var left: float = _tap[side]
	if left <= 0.0:
		return 0.0
	return sin(PI * (1.0 - left / TAP_SECONDS))

## A tap's keyframed shape (TAP_KEYS) at `side`'s point in it: the striking finger's extra bend as a share of TAP_CURL.
func _keyed(side: int) -> float:
	var left: float = _tap[side]
	if left <= 0.0:
		return 0.0
	var t := 1.0 - left / TAP_SECONDS
	for index in range(1, TAP_KEYS.size()):
		var b: Vector2 = TAP_KEYS[index]
		if t <= b.x:
			var a: Vector2 = TAP_KEYS[index - 1]
			return lerpf(a.y, b.y, smoothstep(0.0, 1.0, (t - a.x) / maxf(b.x - a.x, 0.001)))
	return 0.0

## The fingers bent `curl` degrees at each joint, each with its own rest over the keys; the one tapping (0 index .. 3
## little, 4 the thumb) lifted and struck down by the keyframed tap, the fingers beside it following a little; writing,
## the pen's fingers flexing with each stroke and the other two tucked; for a point, the index straight and the others
## curled in.
func _bend_fingers(skeleton: Skeleton3D, side: int, curl: float, tapping: int, pointing: bool) -> void:
	var suffix := ".L" if side == 0 else ".R"
	var out := 1.0 if side == 0 else -1.0
	var strike := _keyed(side) * TAP_CURL if tapping >= 0 else 0.0
	var typing := mode == "type" or (mode == "scroll" and side == 0)
	var penning := mode == "write" and side == 1
	for index in FINGERS.size():
		var finger: String = FINGERS[index]
		var bend := curl
		if typing:
			# Each finger a little its own over the home row, and never quite still between strokes.
			bend += float(KEY_REST[finger]) + 1.5 * sin(_clock * 1.3 + index * 1.1 + side * 2.0)
		elif penning:
			bend += PEN_FLEX * sin(_clock * 13.0 + index * 0.6) if index < 2 else PEN_TUCK
		if pointing and index == 0:
			bend = 4.0
		elif index == tapping:
			bend += strike
		elif tapping >= 0 and tapping < 4 and absi(index - tapping) == 1:
			bend += strike * TAP_NEIGHBOUR
		for joint in 3:
			var bone: int = _bones["fingers"][finger + "." + str(joint + 1) + suffix]
			var turn := Quaternion(Vector3.RIGHT, deg_to_rad(bend * SitPose.CURL_ALONG[joint] * SitPose.CURL_ACROSS[finger]))
			if joint == 0:
				turn = Quaternion(Vector3.BACK, deg_to_rad(SitPose.SPREAD[finger]) * out) * turn
			skeleton.set_bone_pose_rotation(bone, _bones["rest"][bone] * turn)
	var thumb := curl * (0.6 if not pointing else 0.7)
	if tapping == 4:
		thumb += strike * 0.8
	elif penning:
		thumb += PEN_FLEX * 0.6 * sin(_clock * 13.0 + 0.3)
	for joint in [2, 3]:
		var bone: int = _bones["fingers"]["thumb.0" + str(joint) + suffix]
		skeleton.set_bone_pose_rotation(bone, _bones["rest"][bone] * Quaternion(Vector3.RIGHT, deg_to_rad(thumb)))

func _find(skeleton: Skeleton3D) -> bool:
	for bone: String in [HEAD, NECK]:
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
	_bones["hips"] = skeleton.find_bone(SitPose.HIPS)
	var legs := []
	for chain: Array in SitPose.LEGS:
		var ids := []
		for bone: String in chain:
			ids.append(skeleton.find_bone(bone))
		legs.append(ids)
	if _bones["hips"] < 0 or legs[0].has(-1) or legs[1].has(-1):
		_bones.clear()
		return false
	_bones["legs"] = legs
	var arms := []
	for chain: Array in ARMS:
		var ids := []
		for bone: String in chain:
			ids.append(skeleton.find_bone(bone))
		if ids.has(-1):
			_bones.clear()
			return false
		arms.append(ids)
	_bones["arms"] = arms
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
			var key: String = short.replace(".0", ".") + suffix if short.begins_with("f_") else short + suffix
			fingers[key] = bone
			rest[bone] = straight.get("DEF-" + short + suffix, skeleton.get_bone_rest(bone).basis.get_rotation_quaternion())
	_bones["fingers"] = fingers
	_bones["rest"] = rest
	_head_rest = skeleton.get_bone_global_rest(_bones[HEAD]).basis.orthonormalized()
	var arm: Array = arms[1]
	var upper := skeleton.get_bone_global_rest(arm[0]).origin
	var elbow := skeleton.get_bone_global_rest(arm[1]).origin
	_arm_length = upper.distance_to(elbow) + elbow.distance_to(skeleton.get_bone_global_rest(arm[2]).origin)
	return true

# ---- what the hand holds ------------------------------------------------------------------------------------------------

## The tool in the right hand while it works, placed from where the hand really is: a pen from the fingertips to the
## paper, the stamp's handle in the fist and its face on the sheet at the stroke's bottom, a card held to the board.
func _hold(skeleton: Skeleton3D) -> void:
	var which := tool
	if which == "auto":
		which = {"write": "pen", "stamp": "stamp"}.get(mode, "")
	var tip: Vector3 = posed.get("tip.R", Vector3.INF)
	if which == "" or not tip.is_finite() or _weight < 0.6:
		_show_tool("")
		return
	var node := _show_tool(which)
	match which:
		"pen":
			# From the pinch down to the paper, leaning back over the hand.
			var point: Vector3 = skeleton.global_transform * _pen_point if _pen_point.is_finite() else tip - Vector3.UP * PEN_GRIP
			var down := point - tip
			if down.length() < 0.01:
				down = Vector3.DOWN * PEN_GRIP
			node.global_transform = Transform3D(_aligned(-down.normalized()), point)
		"stamp":
			# The handle's top in the fist (the curled middle fingertip is the fist's underside).
			node.global_transform = Transform3D(Basis(Vector3.UP, skeleton.global_rotation.y), tip + Vector3.UP * 0.015)
		"card", "letter":
			# Flat in the palm under the thumb, in the palm's plane: toward the board it is pinned to, toward the face
			# that reads it.
			var palm: Vector3 = posed.get("palm.R", Vector3.DOWN)
			var along: Vector3 = posed.get("along.R", Vector3.FORWARD)
			along = (along - palm * along.dot(palm)).normalized()
			var basis := Basis(palm.cross(along).normalized(), palm, along)
			node.global_transform = Transform3D(basis, tip + palm * 0.012 - along * (0.035 if which == "card" else 0.06))

## A basis whose +Y runs along `axis`.
static func _aligned(axis: Vector3) -> Basis:
	var y := axis.normalized()
	var x := Vector3.FORWARD.cross(y) if absf(y.dot(Vector3.FORWARD)) < 0.95 else Vector3.RIGHT.cross(y)
	x = x.normalized()
	return Basis(x, y, x.cross(y))

## Shows one tool (made the first time) and hides the others; returns it.
func _show_tool(which: String) -> Node3D:
	for key in _props:
		(_props[key] as Node3D).visible = key == which
	if which == "" or _props.has(which):
		return _props.get(which)
	var made := Node3D.new()
	made.name = "Held_" + which
	made.top_level = true
	add_child(made)
	for part: Array in TOOL_PARTS[which]:
		var piece := MeshInstance3D.new()
		var size: Vector3 = part[1]
		if part[0] == "cylinder":
			var cylinder := CylinderMesh.new()
			cylinder.top_radius = size.x
			cylinder.bottom_radius = size.z
			cylinder.height = size.y
			cylinder.radial_segments = 10
			cylinder.rings = 1
			piece.mesh = cylinder
		else:
			var box := BoxMesh.new()
			box.size = size
			piece.mesh = box
		piece.position = part[2]
		var material := StandardMaterial3D.new()
		material.albedo_color = part[3]
		material.roughness = part[4]
		material.metallic = part[5]
		piece.material_override = material
		made.add_child(piece)
	_props[which] = made
	return made

## The tools' parts in their own frame (+Y up the tool, its working end at the origin): [shape, size (a cylinder's
## top radius, height, bottom radius; a box's size), centre, colour, roughness, metallic].
const TOOL_PARTS := {
	"pen": [["cylinder", Vector3(0.0045, 0.12, 0.0045), Vector3(0, 0.068, 0), Color(0.06, 0.06, 0.065), 0.35, 0.2],
		["cylinder", Vector3(0.004, 0.012, 0.0008), Vector3(0, 0.004, 0), Color(0.78, 0.6, 0.3), 0.3, 1.0],
		["cylinder", Vector3(0.0048, 0.018, 0.0048), Vector3(0, 0.118, 0), Color(0.78, 0.6, 0.3), 0.3, 1.0]],
	"stamp": [["cylinder", Vector3(0.018, 0.022, 0.016), Vector3(0, -0.005, 0), Color(0.72, 0.52, 0.26), 0.35, 1.0],
		["cylinder", Vector3(0.009, 0.05, 0.011), Vector3(0, -0.041, 0), Color(0.42, 0.27, 0.15), 0.6, 0.0],
		["box", Vector3(0.06, 0.018, 0.075), Vector3(0, -0.075, 0), Color(0.72, 0.52, 0.26), 0.35, 1.0],
		["box", Vector3(0.058, 0.006, 0.073), Vector3(0, -0.087, 0), Color(0.08, 0.06, 0.06), 0.9, 0.0]],
	"card": [["box", Vector3(0.1, 0.0015, 0.075), Vector3(0, 0.0, 0.0), Color(0.93, 0.9, 0.82), 0.85, 0.0],
		["cylinder", Vector3(0.006, 0.01, 0.006), Vector3(0, 0.006, 0.02), Color(0.7, 0.08, 0.06), 0.5, 0.0]],
	"letter": [["box", Vector3(0.16, 0.003, 0.23), Vector3(0, 0.0, 0.0), Color(0.9, 0.86, 0.76), 0.85, 0.0]],
}
