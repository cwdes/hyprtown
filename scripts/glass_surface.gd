extends ColorRect
## A liquid-glass surface under a floating control (a panel, a capsule, a toast): a ColorRect MARGIN larger
## than its target on every side (room for the shadow), placed just before the target in the same plain
## Control parent, drawing the world frosted and lensed (shaders/glass.gdshader). It follows the target's
## rect, visibility, scale and pivot, and frees itself when the target leaves the tree. It never samples
## other glass: the interface copies the world once, before any glass draws.
const GLASS_SHADER = preload("res://shaders/glass.gdshader")
## Room for the shadow around the target; the shader needs margin >= shadow_offset + shadow_soft + 2.
const MARGIN := 48.0
## Small glass goes a little more opaque over the world, as Apple's small controls do, but frosts less and
## bends less: a capsule is thin. Panels: frost, tint over a dark .. bright world, bevel, refraction.
const PANEL := {"blur": 13.0, "tint_alpha": Vector2(0.22, 0.50), "bezel": 24.0, "refraction": 20.0}
const CAPSULE := {"blur": 6.0, "tint_alpha": Vector2(0.30, 0.58), "bezel": 14.0, "refraction": 10.0}
## A grown (expanded) window is thicker glass: stronger lensing, a deeper shadow.
const THICK_REFRACTION := 28.0

var target: Control
## "panel" or "capsule".
var kind := "panel"
var radius := 32.0
## 0..1: how far the glass has condensed out of the world (the open and close animation).
var materialize := 1.0

func attach(control: Control, corner_radius: float, surface_kind: String = "panel") -> void:
	target = control
	kind = surface_kind
	radius = corner_radius
	name = control.name + "Glass"
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	var glass := ShaderMaterial.new()
	glass.shader = GLASS_SHADER
	var spec: Dictionary = CAPSULE if kind == "capsule" else PANEL
	for parameter in spec:
		glass.set_shader_parameter(parameter, spec[parameter])
	material = glass
	control.get_parent().add_child(self)
	control.get_parent().move_child(self, control.get_index())
	control.item_rect_changed.connect(sync_surface)
	control.visibility_changed.connect(sync_surface)
	control.tree_exiting.connect(release)
	# Scale and pivot changes (a window growing in) send no signal. Checking just before each frame is
	# drawn, after tweens have run, keeps the glass exactly under its target.
	RenderingServer.frame_pre_draw.connect(follow_transform)
	sync_surface()

## Copies the target's rect, visibility, scale and pivot, and tells the shader the surface's size.
func sync_surface() -> void:
	if not is_instance_valid(target):
		return
	position = target.position - Vector2.ONE * MARGIN
	size = target.size + Vector2.ONE * MARGIN * 2.0
	scale = target.scale
	pivot_offset = target.get_combined_pivot_offset() + Vector2.ONE * MARGIN
	visible = target.visible
	var glass := material as ShaderMaterial
	glass.set_shader_parameter("surface_size", size)
	glass.set_shader_parameter("margin", MARGIN)
	glass.set_shader_parameter("corner_radius", radius)

func follow_transform() -> void:
	if is_instance_valid(target) and (target.scale != scale or target.get_combined_pivot_offset() + Vector2.ONE * MARGIN != pivot_offset):
		sync_surface()

func set_reduced_transparency(enabled: bool) -> void:
	(material as ShaderMaterial).set_shader_parameter("reduced_transparency", enabled)

func set_high_contrast(enabled: bool) -> void:
	(material as ShaderMaterial).set_shader_parameter("high_contrast", enabled)

func set_materialize(value: float) -> void:
	materialize = value
	(material as ShaderMaterial).set_shader_parameter("materialize", value)

## Thicker glass for a grown (expanded) window: stronger lensing, a deeper shadow.
func set_thick(enabled: bool) -> void:
	var glass := material as ShaderMaterial
	glass.set_shader_parameter("refraction", THICK_REFRACTION if enabled else PANEL["refraction"])
	glass.set_shader_parameter("shadow_alpha", 0.26 if enabled else 0.20)

## The scene's light as the glass catches it: `direction` in screen space (y down) towards the light, and its colour.
func set_light(direction: Vector2, color: Color) -> void:
	var glass := material as ShaderMaterial
	glass.set_shader_parameter("light_dir", direction)
	glass.set_shader_parameter("light_color", color)

## The target is leaving: so does its glass (the interface prunes it from its list).
func release() -> void:
	visible = false
	queue_free()
