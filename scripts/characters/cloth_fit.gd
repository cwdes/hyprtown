extends Node
## Long clothes that fall as cloth would where skinning alone would carry them through the body (DECISIONS 178): a
## Nordic body's mesh carries blend shapes for its clothes draped again in a few poses (tools/blender/characters/
## correct.py): "Seated" (the coat and the apron over the lap, falling from the knees instead of rising with the
## thighs) and, on the long skirts (Genesis' coat, the Mason's apron, the Mailman's poncho),
## "StepL"/"StepR" (one thigh swung forward, the cloth over the knee: a walk) and
## "LiftL"/"LiftR" (one lifted high: a jog, a stair). Each frame, after the pose modifiers, this reads how far each
## thigh swings forward of the stance in the body's own space and sets the shapes: seated once both thighs are well
## forward, else each leg's step and lift by its swing, one handing over to the other between the swings they were
## draped at. Presentation only: it reads the pose, it never makes one.
##
##   ClothFit.dress(body)   # scripts/contractor.gd, for a body whose mesh has the shapes; null otherwise
const THIGHS := ["DEF-thigh.L", "DEF-thigh.R"]
const SHINS := ["DEF-shin.L", "DEF-shin.R"]
const SIDES := ["L", "R"]
## The swings the shapes were draped at (degrees, correct.py STEP and LIFT): a swing this far is the whole shape.
const STEP := 35.0
const LIFT := 75.0
## The lift is allowed a little past its own swing, no further.
const MOST := 1.2
## Seated: both thighs forward between these (degrees from the stance) bring the shape in.
const SEATED := Vector2(35.0, 60.0)

var costume: MeshInstance3D
var skeleton: Skeleton3D
var _shapes := {}
var _thigh: Array[int] = []
var _shin: Array[int] = []
var _rest: Array[float] = []
## The weights last set, by shape name (for the tests).
var weights := {}

static func dress(body: Node3D) -> Node:
	var costume_node := body.get("costume") as MeshInstance3D
	var skeleton_node := body.get("skeleton") as Skeleton3D
	if costume_node == null or skeleton_node == null or not costume_node.mesh is ArrayMesh:
		return null
	if (costume_node.mesh as ArrayMesh).get_blend_shape_count() == 0:
		return null
	var made: Node = load("res://scripts/characters/cloth_fit.gd").new()
	made.name = "ClothFit"
	made.costume = costume_node
	made.skeleton = skeleton_node
	body.add_child(made)
	return made

func _ready() -> void:
	var mesh := costume.mesh as ArrayMesh
	for index in mesh.get_blend_shape_count():
		_shapes[String(mesh.get_blend_shape_name(index))] = index
	for side in 2:
		_thigh.append(skeleton.find_bone(THIGHS[side]))
		_shin.append(skeleton.find_bone(SHINS[side]))
		_rest.append(_swing(skeleton.get_bone_global_rest(_thigh[side]).origin, skeleton.get_bone_global_rest(_shin[side]).origin)
			if _thigh[side] >= 0 and _shin[side] >= 0 else 0.0)
	skeleton.skeleton_updated.connect(_update)

## How far the thigh points forward (degrees, in the body's side view): 0 straight down, + toward the front (+Z).
static func _swing(hip: Vector3, knee: Vector3) -> float:
	var down := knee - hip
	return rad_to_deg(atan2(down.z, -down.y))

func _update() -> void:
	if _thigh.has(-1) or _shin.has(-1):
		return
	var swing: Array[float] = []
	for side in 2:
		var hip := skeleton.get_bone_global_pose(_thigh[side]).origin
		var knee := skeleton.get_bone_global_pose(_shin[side]).origin
		swing.append(_swing(hip, knee) - _rest[side])
	var seated := smoothstep(SEATED.x, SEATED.y, minf(swing[0], swing[1])) if _shapes.has("Seated") else 0.0
	_weigh("Seated", seated)
	for side in 2:
		var s: float = swing[side]
		var step := clampf(s / STEP, 0.0, 1.0) if s <= STEP else clampf((LIFT - s) / (LIFT - STEP), 0.0, 1.0)
		var lift := clampf((s - STEP) / (LIFT - STEP), 0.0, MOST)
		_weigh("Step" + SIDES[side], step * (1.0 - seated))
		_weigh("Lift" + SIDES[side], lift * (1.0 - seated))


func _weigh(shape: String, value: float) -> void:
	if not _shapes.has(shape):
		return
	if absf(float(weights.get(shape, -1.0)) - value) < 0.002:
		return
	weights[shape] = value
	costume.set_blend_shape_value(_shapes[shape], value)
