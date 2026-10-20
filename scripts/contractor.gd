@tool
extends Node3D
## A contractor's body (scripts/characters/nordic.gd, assets/nordic/characters): a ceramic android with one glowing
## seam in the agent's colour, built in Blender on the Quaternius mannequin's skeleton so the mannequin's clips play on
## it. Presentation only: identity lives in the record, activity comes
## from events. Assembled at runtime (and in the editor), so the baked scene stores only who stands here.
const Kit = preload("res://scripts/geometry.gd")
const Nameplate = preload("res://scripts/nameplate.gd")
const Rig = preload("res://scripts/characters/rig.gd")
const Nordic = preload("res://scripts/characters/nordic.gd")
const Carried = preload("res://scripts/characters/carried.gd")
const IdleLife = preload("res://scripts/characters/idle_life.gd")
const TurnSteps = preload("res://scripts/characters/turn_steps.gd")
const ClimbGait = preload("res://scripts/characters/climb_gait.gd")
const Notice = preload("res://scripts/characters/notice.gd")
const ClothWind = preload("res://scripts/characters/cloth_wind.gd")
const ClothFit = preload("res://scripts/characters/cloth_fit.gd")
const MANNEQUIN := "res://assets/external/quaternius/universal_animation_library/Animation Library[Standard]/Godot/AnimationLibrary_Godot_Standard.glb"
## What a body is doing, mapped to Universal Animation Library clips.
const CLIPS := {
	"idle": "Idle", "talk": "Idle_Talking", "walk": "Walk", "run": "Jog_Fwd", "work": "Interact",
	"think": "Idle", "wait": "Idle", "pickup": "PickUp_Table", "kneel": "Fixing_Kneeling",
	# Something held up in one hand before the chest: a letter being read, a mug (the Mailman, post_routine.gd).
	"hold": "Idle_Torch",
}
const LOOPING := ["Interact", "Fixing_Kneeling", "Idle_Torch"]
## A body that doesn't jog walks in a hurry in this clip instead of Walk (DECISIONS 261): the same legs and timing, its
## arms held down, upright.
const BRISK_CLIP := "Walk_Formal"
## The mannequin idles with a slouch: its chest leans about 16 degrees. These bones are pitched back
## (degrees, about the parent's X axis) in every clip so bodies stand as tall as the concept art draws them.
const POSTURE := {"DEF-spine.002": -3.0, "DEF-spine.003": -8.0}
## How fast the Walk clip carries a body of scale 1 without its planted foot sliding (metres/second): the speed its
## foot moves back while it is down, measured on every body (DECISIONS 104; 0.92 before, which let the feet slip back
## by a seventh of the pace).
const CLIP_WALK_SPEED := 1.05
## The same for the run (Jog_Fwd): a long stride with a short contact, measured the same way.
const CLIP_RUN_SPEED := 5.87
## Steps a second in each clip at its own rate (two a cycle: Walk 1.33 s, Jog_Fwd 0.93 s).
const WALK_STEPS := 1.5
const RUN_STEPS := 2.14
## The jog's cadence (DECISIONS 261): Jog_Fwd at its own rate is a bound of 2.7 m a step at 129 steps a minute, so at a
## jog's pace it played in slow motion (Genesis took 86 steps a minute at 5 m/s). It plays at JOG_RATE + JOG_RISE × pace
## times its own rate instead (about 155 steps a minute at 3.3 m/s, 170 at 5), slower for a bigger body (over the square
## root of its size, as legs swing), never under its own pace's, and the step is shortened to match (climb_gait.gd).
const JOG_RATE := 0.95
const JOG_RISE := 0.075
## A stair's tread (metres): on stairs a walking body takes one a step (the cliff stair's are 0.26 m; scripts/walker.gd
## walks them at STAIR_TREAD × its cadence).
const STAIR_TREAD := 0.26
## On stairs the walk plays at most this times its own rate (about 145 steps a minute): coming onto a flight faster than
## its pace there, the steps are longer for a moment rather than frantic.
const STAIR_QUICKEST := 1.6
## The clip slows with the pace down to this fraction of itself (a step taken slowly as a body starts or stops) rather
## than sliding its feet; below it the body is nearly still and blends into its rest. (0.3 before DECISIONS 132, when a
## walker starting off or stopping spent long enough under it for the feet to slip.)
const SLOWEST_STRIDE := 0.15

## Loaded once and held: every body shares its meshes and animations, and a body made later must not reload (and
## re-free) the model under bodies that are already animating.
static var _mannequin: PackedScene
## The mannequin's clips (looping and straightened), shared by the Nordic bodies' own players.
static var _library: AnimationLibrary

static func mannequin() -> PackedScene:
	if _mannequin == null and ResourceLoader.exists(MANNEQUIN):
		_mannequin = load(MANNEQUIN)
		# Animations are shared resources: set looping once, before any body plays them.
		var probe := _mannequin.instantiate()
		var player: AnimationPlayer = probe.find_child("AnimationPlayer", true, false)
		for clip in LOOPING:
			player.get_animation(clip).loop_mode = Animation.LOOP_LINEAR
		for clip in CLIPS.values() + [BRISK_CLIP]:
			_straighten(player.get_animation(clip))
		_library = player.get_animation_library("")
		probe.free()
	return _mannequin

static func _straighten(animation: Animation) -> void:
	# The animations are cached resources: never straighten one twice.
	if animation.has_meta("straightened"):
		return
	animation.set_meta("straightened", true)
	for track in animation.get_track_count():
		var bone := String(animation.track_get_path(track).get_subname(0))
		if animation.track_get_type(track) != Animation.TYPE_ROTATION_3D or not POSTURE.has(bone):
			continue
		var pitch := Quaternion(Vector3.RIGHT, deg_to_rad(POSTURE[bone]))
		for key in animation.track_get_key_count(track):
			animation.track_set_key_value(track, key, pitch * (animation.track_get_key_value(track, key) as Quaternion))

## Let go of everything shared: the model, its clips, the bodies and what they carry.
static func release() -> void:
	_mannequin = null
	_library = null
	Carried.clear()
	Nordic.release()
	ClothWind.release()

@export var contractor_id := ""
@export var display_name := ""
@export var style := ""
@export var accent := Color("bdc9ac")
## A multiplier on the body's own height.
@export var body_scale := 1.0
@export var show_nameplate := true
## Activities a body stands still for: a Nordic body shifts its weight and breathes then (scripts/characters/idle_life.gd).
const STANDING := ["idle", "talk", "think", "wait", "hold"]
## How fast this body walks, so its feet keep pace with the ground.
var walk_speed := 1.05

var skeleton: Skeleton3D
var player: AnimationPlayer
## The name over the body (scripts/nameplate.gd), and what its status line says about the agent's voice.
var nameplate: Node3D
var voice_cue := ""
var state_word := ""
## The state word's ink on the plate: quiet, a little warmer for work and for a question waiting on you.
const STATE_INK := {"free": Color(0.68, 0.76, 0.7), "at work": Color(0.86, 0.76, 0.58), "supervising": Color(0.86, 0.76, 0.58),
	"blocked": Color(0.78, 0.7, 0.62), "needs you": Color(0.9, 0.8, 0.6), "unknown": Color(0.62, 0.64, 0.66)}
var activity := ""
var costume: MeshInstance3D
## A body's standing life (weight shifts, breath), or null.
var life: SkeletonModifier3D
## A body's feet stepping round as it turns on the spot (scripts/characters/turn_steps.gd), or null.
var steps: SkeletonModifier3D
## A body's legs on a step up and on stairs (scripts/characters/climb_gait.gd), or null.
var climb: SkeletonModifier3D
## A body's head turning to you when you come near (scripts/characters/notice.gd), or null (your own body has
## none).
var notice: SkeletonModifier3D
var _scale := 1.0
## The body's kind ("genesis", "builder", "correspondent", "townsfolk" the plain figure, ...); empty until it is
## assembled.
var kind := ""
## How tall the body stands (metres, its own scale included): the top of the head.
var height := 0.0
## The body's seam colour: the agent's colour. set_seam() changes it.
var seam_color := Color.WHITE
var _seams: Array[int] = []
## The trim in the agent's colour on its clothes (Nordic.ACCENT), if its body has one, and the seam's glow film.
var _accents: Array[int] = []
var _films: Array[int] = []
var _glow := 1.0

## Kept for the environment builder and world spawner: records in, presentation out.
func build(record: Dictionary, color: Color) -> void:
	contractor_id = record["id"]
	display_name = record.get("name", contractor_id.capitalize())
	style = record.get("style", "")
	accent = color
	name = contractor_id
	if is_inside_tree():
		assemble()

func _ready() -> void:
	assemble()

func assemble() -> void:
	if skeleton != null or kind != "":
		return
	_assemble_nordic()

func _nameplate(at: float) -> void:
	if show_nameplate and not Engine.is_editor_hint():
		# A Minecraft-style plate (scripts/nameplate.gd): white name on a dark rectangle, one line, facing the camera.
		var plate := Nameplate.new()
		plate.position = Vector3(0, at, 0)
		add_child(plate)
		plate.set_lines(display_name)
		plate.owner_id = contractor_id
		nameplate = plate

## What the agent is doing with its voice, on the nameplate's status line (scripts/voice/voice.gd decides, from the
## server's events and the sound actually playing): "answering", "speaking" or "" for nothing.
func set_voice_cue(cue: String) -> void:
	voice_cue = cue
	_plate_lines()

## The state word after the name while you are within the notice zone ("free", "at work", "supervising", "blocked",
## "needs you", "unknown"; "" outside it), from scripts/nordic/agent_asks.gd. A voice cue takes the line while it lasts.
func set_state_word(word: String) -> void:
	if word == state_word:
		return
	state_word = word
	_plate_lines()

func _plate_lines() -> void:
	if nameplate == null or not is_instance_valid(nameplate):
		return
	var words := {"answering": "answering…", "speaking": "speaking"}
	if words.has(voice_cue):
		nameplate.set_lines(display_name, words[voice_cue], accent.lightened(0.35))
	else:
		nameplate.set_lines(display_name, state_word, STATE_INK.get(state_word, Color(0.8, 0.82, 0.84)))

## The body (scripts/characters/nordic.gd): the model's own skeleton playing the mannequin's clips, scaled in motion
## to its legs. False (and no body) when its model or the mannequin's clips are missing.
func _assemble_nordic() -> bool:
	var chosen := Nordic.kind_for(style, contractor_id)
	if not Nordic.exists(chosen):
		push_warning("The Nordic %s body is missing: run tools/blender/characters/build.sh." % chosen)
		return false
	if mannequin() == null:
		push_warning("Contractor bodies need the mannequin's clips: run `python3 tools/fetch_assets.py`.")
		return false
	var body := Nordic.instance(chosen)
	if body == null:
		return false
	kind = chosen
	body.name = "Body"
	body.scale = Vector3.ONE * body_scale
	add_child(body)  # Unowned: never written into a saved scene, rebuilt on every load.
	costume = body.find_children("*", "MeshInstance3D", true, false)[0]
	height = costume.get_aabb().end.y * body_scale
	_seams = Nordic.surfaces(costume, Nordic.SEAM)
	_accents = Nordic.surfaces(costume, Nordic.ACCENT)
	_films = Nordic.surfaces(costume, Nordic.SEAM_GLOW)
	if not _seams.is_empty():
		seam_color = accent
	glow(1.0)
	# The coat's hem, the poncho, the apron: moved by the wind (scripts/characters/cloth_wind.gd).
	ClothWind.dress(costume, kind)
	_nameplate(height + 0.22 * body_scale)
	skeleton = body.find_child("Skeleton3D", true, false)
	skeleton.motion_scale = Nordic.motion_scale(skeleton, _library.get_animation(Rig.NEUTRAL_CLIP))
	_scale = skeleton.motion_scale * body_scale
	player = AnimationPlayer.new()
	player.name = "AnimationPlayer"
	# Its root is the model (..), whose Rig/Skeleton3D is where the clips' tracks point, as in the mannequin.
	body.add_child(player)
	player.add_animation_library("", _library)
	life = IdleLife.new()
	life.name = "IdleLife"
	skeleton.add_child(life)
	steps = TurnSteps.new()
	steps.name = "TurnSteps"
	skeleton.add_child(steps)
	climb = ClimbGait.new()
	climb.name = "ClimbGait"
	skeleton.add_child(climb)
	# Long clothes draped again where the pose would carry them through the body: seated, stepping.
	ClothFit.dress(self)
	if contractor_id != "you":
		# Its steps are heard as it walks (scripts/nordic/footsteps.gd).
		add_to_group("nordic_bodies")
		# After every pose modifier (it keeps itself last): the head turns from the pose the body has.
		notice = Notice.new()
		notice.name = "Notice"
		skeleton.add_child(notice)
	set_activity("idle")
	player.seek(randf() * player.current_animation_length, true)
	return true

## The agent's colour on the body: its seam and its trim.
func set_seam(colour: Color) -> void:
	seam_color = colour
	glow(_glow)

## How brightly the body's light burns, 0..1: its seam (and a glowing trim's light).
func glow(level: float) -> void:
	_glow = level
	if costume == null:
		return
	for surface in _seams:
		var designed := costume.mesh.surface_get_material(surface) as BaseMaterial3D
		costume.set_surface_override_material(surface, Nordic.seam_light(designed, seam_color, level))
	for surface in _accents:
		var cloth := costume.mesh.surface_get_material(surface) as BaseMaterial3D
		costume.set_surface_override_material(surface, Nordic.accent_cloth(cloth, seam_color, level))
	for surface in _films:
		costume.set_surface_override_material(surface, Nordic.seam_film(seam_color, level))

## A socket on one of the skeleton's bones, for something a body carries (a parcel in the hands).
## Whatever is added to it follows the animation; nothing here grants a body any ability.
func attach(bone: String) -> Node3D:
	var socket := BoneAttachment3D.new()
	socket.name = bone.trim_prefix("DEF-").capitalize().replace(" ", "")
	socket.bone_name = bone
	skeleton.add_child(socket)
	return socket

## Presentation of an activity reported by the runtime. Animation is never evidence of work.
func set_activity(next: String) -> void:
	if next == activity or player == null:
		return
	activity = next
	if life != null:
		life.active = true
		life.standing = next in STANDING
	if steps != null:
		steps.standing = next in STANDING
	if climb != null:
		climb.walking = next in ["walk", "run"]
	if notice != null:
		notice.active = true
	player.play(BRISK_CLIP if next == "walk" and brisk else CLIPS.get(next, "Idle"), 0.3)
	player.speed_scale = stride() if next in ["walk", "run"] else 1.0
	_shorten()

## Whether the body jogs when it hurries (scripts/walker.gd run_speed). Genesis' long coat doesn't (DECISIONS 261):
## at a jog it ballooned round a leaping stride, so in a hurry it walks briskly (BRISK_CLIP). Following you at a run it
## still runs, or it would be left behind.
func jogs() -> bool:
	return kind != "genesis"

## Walking in a hurry (scripts/walker.gd), a body that doesn't jog: the brisk clip, from the same moment of the step.
var brisk := false
func set_brisk(on: bool) -> void:
	if on == brisk:
		return
	brisk = on
	if player != null and activity == "walk":
		var at := player.current_animation_position
		player.play(BRISK_CLIP if brisk else CLIPS["walk"], 0.3)
		player.seek(at, true)

## The floor under a walking body rises: `rise` metres of a step still to climb, and `stairs` (0..1) how stair-like the
## slope is, climbing or not (scripts/walker.gd).
func set_climb(rise: float, stairs: float, ascending: bool) -> void:
	_stairs = stairs
	if climb != null:
		climb.rise = rise
		climb.stairs = stairs
		climb.ascending = ascending
	if player != null and activity in ["walk", "run"]:
		player.speed_scale = stride()
		_shorten()

## The pace a walking or running body moves at (m/s), as it changes: the feet keep up with the ground.
func set_pace(speed: float) -> void:
	walk_speed = speed
	if player != null and activity in ["walk", "run"]:
		player.speed_scale = stride()
		_shorten()

## How stair-like the floor under a walking body is (0..1, set_climb()).
var _stairs := 0.0

## The clip's rate. A small body takes quicker steps: the clip's step is scaled with the body, and the pace it walks at is
## not. The step itself is shortened (step_share(), climb_gait.gd) on stairs and at a jog, and the clip plays that much
## quicker, so the foot that is down keeps still on the ground (DECISIONS 261).
func stride() -> float:
	if activity == "run":
		return maxf(walk_speed / (CLIP_RUN_SPEED * _scale), (JOG_RATE + JOG_RISE * walk_speed) / sqrt(_scale))
	return clampf(walk_speed / (CLIP_WALK_SPEED * _scale * step_share()), SLOWEST_STRIDE, 2.6)

## The share of the clip's own step the feet take (1: the clip's): at a jog, what its quicker cadence leaves of the
## bound; on stairs, one tread of the walk's step of about three (two in a hurry).
func step_share() -> float:
	if activity == "run":
		return minf(walk_speed / (CLIP_RUN_SPEED * _scale * stride()), 1.0)
	if _stairs <= 0.0:
		return 1.0
	# (Two treads a step walking in a hurry, as scripts/walker.gd stair_pace() does.)
	var tread := maxf(STAIR_TREAD * (2.0 if brisk else 1.0) / (CLIP_WALK_SPEED / WALK_STEPS * _scale),
		walk_speed / (CLIP_WALK_SPEED * _scale * STAIR_QUICKEST))
	return lerpf(1.0, minf(tread, 1.0), clampf(_stairs, 0.0, 1.0))

## How far a step carries the body now (metres): its pace over its steps a second (the footsteps' sound, scripts/nordic/
## footsteps.gd).
func step_length() -> float:
	if player == null or activity not in ["walk", "run"]:
		return 0.0
	var cadence := player.speed_scale * (RUN_STEPS if activity == "run" else WALK_STEPS)
	return walk_speed / maxf(cadence, 0.05)

func _shorten() -> void:
	if climb != null:
		climb.stride = step_share() if activity in ["walk", "run"] else 1.0

## Freeze the body at one moment of an activity (previews and tests; never for the running world).
func pose(next: String, at: float = 0.0) -> void:
	activity = next
	if life != null:
		# A frozen moment is the clip's own.
		life.standing = false
		life.active = false
	if steps != null:
		steps.standing = false
	if notice != null:
		notice.active = false
	if player == null:
		return
	player.play(CLIPS.get(next, "Idle"), 0.0)
	player.seek(at, true)
	player.pause()
