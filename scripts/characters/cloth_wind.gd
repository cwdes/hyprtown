extends Node
## Cloth in the wind (docs/research/case_studies_life.md, action 13; DECISIONS 114): Genesis's wool coat, the Mailman's
## oilskin poncho and Builder's canvas apron move with the one wind (shaders/nordic_cloth.gdshader: the hem swings
## downwind in a gust and flutters, the cloth on the shoulders still). This puts the cloth shader on those surfaces of a
## Nordic body (the glTF's own colour, maps and roughness carried over) and, a couple of times a second, says whether
## the body is out in the wind or indoors (in one of the pavilions' rooms, scripts/nordic/ambience.gd's: indoors the
## cloth hangs still), eased so a body stepping out of a door feels the wind come in. Presentation only: nothing here reads what the agent is doing.
const SHADER := preload("res://shaders/nordic_cloth.gdshader")

## The cloth that moves on each body, by material: [still above (m, the body's own height), free below, reach (m)].
const CLOTH := {
	"genesis": {"Wool": [1.05, 0.12, 0.055]},
	"correspondent": {"Oilskin": [1.22, 0.66, 0.045]},
	"builder": {"Canvas": [0.82, 0.42, 0.03]},
}
## How often the shelter is looked at (s), and how long the wind takes to come in or die away round the body.
const LOOK_EVERY := 0.5
const EASE := 1.2
const Ambience = preload("res://scripts/nordic/ambience.gd")

static var _materials := {}

var costume: MeshInstance3D
## 1 out in the wind, 0 under a roof (eased); and whether it is under one now.
var wind := 1.0
var sheltered := false
var _since := INF

## The cloth shader on `costume`'s cloth surfaces for a body of `kind`; returns the node that keeps its shelter up to
## date (added under `costume`), or null when the body has no cloth that moves.
static func dress(costume_node: MeshInstance3D, kind: String) -> Node:
	if not CLOTH.has(kind) or costume_node == null or costume_node.mesh == null:
		return null
	var cloth: Dictionary = CLOTH[kind]
	var dressed := false
	for surface in costume_node.mesh.get_surface_count():
		var base := costume_node.mesh.surface_get_material(surface) as BaseMaterial3D
		if base == null or not cloth.has(base.resource_name):
			continue
		costume_node.set_surface_override_material(surface, material(base, cloth[base.resource_name]))
		dressed = true
	if not dressed:
		return null
	var keeper: Node = load("res://scripts/characters/cloth_wind.gd").new()
	keeper.name = "ClothWind"
	keeper.costume = costume_node
	costume_node.add_child(keeper)
	return keeper

## The cloth material for a glTF material (shared by every body wearing it).
static func material(base: BaseMaterial3D, moves: Array) -> ShaderMaterial:
	var key := base.get_instance_id()
	if _materials.has(key):
		return _materials[key]
	var made := ShaderMaterial.new()
	made.shader = SHADER
	made.resource_name = base.resource_name
	made.set_shader_parameter("albedo", base.albedo_color)
	if base.albedo_texture:
		made.set_shader_parameter("albedo_map", base.albedo_texture)
	made.set_shader_parameter("has_normal_map", base.normal_enabled and base.normal_texture != null)
	if base.normal_texture:
		made.set_shader_parameter("normal_map", base.normal_texture)
	made.set_shader_parameter("normal_depth", base.normal_scale)
	made.set_shader_parameter("roughness", base.roughness)
	made.set_shader_parameter("specular", base.metallic_specular)
	made.set_shader_parameter("still_above", moves[0])
	made.set_shader_parameter("free_below", moves[1])
	made.set_shader_parameter("reach", moves[2])
	_materials[key] = made
	return made

static func release() -> void:
	_materials.clear()

func _process(delta: float) -> void:
	if costume == null or not costume.is_inside_tree():
		return
	_since += delta
	if _since >= LOOK_EVERY:
		_since = 0.0
		sheltered = indoors()
	var target := 0.0 if sheltered else 1.0
	if not is_equal_approx(wind, target):
		wind = move_toward(wind, target, delta / EASE)
		costume.set_instance_shader_parameter("cloth_wind", wind)

## Whether the body is indoors (in a pavilion's room; outside a world with rooms, never).
func indoors() -> bool:
	var rooms := Ambience.active
	return rooms != null and is_instance_valid(rooms) and rooms.has_method("in_room") \
		and rooms.in_room(costume.global_position + Vector3(0, 1.0, 0))
