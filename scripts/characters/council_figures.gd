extends RefCounted
## The council's figures in the Nordic world (DECISIONS 192): each member of the owner's council is a body of the cast
## (the plain ceramic figure, DECISIONS 178) glazed in a colour of its own, its seam in the member's accent, and
## wearing one or two pieces that name it at a glance from across the room:
##   Plato        warm marble glaze; an olive wreath, a scroll in the left hand
##   Aristotle    sandstone glaze; a philosopher's fillet, a codex in the left hand
##   Nietzsche    dark slate glaze; the walrus moustache
##   Grant        Union-blue glaze; a black slouch hat, a general's shoulder straps
##   Rockefeller  charcoal glaze; a silk top hat, the ledger in the left hand
## A figure not listed (Thucydides, Machiavelli, Franklin, the Test Stand) wears its accent as a glaze and a plain
## fillet. Presentation only: what a member is and does comes from the session's record (scripts/council.gd).
const Kit = preload("res://scripts/geometry.gd")
const Nordic = preload("res://scripts/characters/nordic.gd")

## member id -> [glaze (the ceramic's colour), pieces].
const LOOKS := {
	"plato": [Color(0.93, 0.9, 0.84), ["wreath", "scroll"]],
	"aristotle": [Color(0.82, 0.72, 0.56), ["fillet", "codex"]],
	"nietzsche": [Color(0.42, 0.44, 0.47), ["moustache"]],
	"grant": [Color(0.36, 0.43, 0.58), ["slouch_hat", "straps"]],
	"rockefeller": [Color(0.3, 0.3, 0.32), ["top_hat", "ledger"]],
	# The lenses (DECISIONS 195), until their own bodies: a glaze in their accent and nothing on the head (no likeness).
	"contrarian": [Color(0.36, 0.4, 0.48), []],
	"deployer": [Color(0.42, 0.52, 0.46), []],
	"toolmaker": [Color(0.58, 0.4, 0.34), []],
}
const OLIVE := Color(0.33, 0.4, 0.22)
const PARCHMENT := Color(0.86, 0.8, 0.66)
const LEATHER := Color(0.36, 0.2, 0.12)
const FELT := Color(0.07, 0.07, 0.08)
const GOLD := Color(0.78, 0.62, 0.3)
const HAIR := Color(0.2, 0.15, 0.11)
const OXBLOOD := Color(0.36, 0.08, 0.08)

static var _glazes := {}
static var _materials := {}

## The look of `member_id` on a built body (scripts/contractor.gd): its ceramic glazed, its pieces on its bones.
static func dress(body: Node3D, member_id: String, accent: Color) -> void:
	if str(body.get("kind")) == member_id:
		return  # a body of its own, dressed in Blender (DECISIONS 195; scripts/characters/nordic.gd COUNCIL)
	var look: Array = LOOKS.get(member_id, [accent.lerp(Color(0.85, 0.85, 0.85), 0.4), ["fillet"]])
	glaze(body, look[0])
	if body.get("skeleton") == null or not body.has_method("attach"):
		return
	for piece in look[1]:
		match piece:
			"wreath":
				wreath(body.attach("DEF-head"))
			"fillet":
				fillet(body.attach("DEF-head"), accent)
			"moustache":
				moustache(body.attach("DEF-head"))
			"slouch_hat":
				hat(body.attach("DEF-head"), 0.062, 0.15, 0.05)
			"top_hat":
				hat(body.attach("DEF-head"), 0.057, 0.11, 0.14)
			"straps":
				for side in ["L", "R"]:
					strap(body.attach("DEF-upper_arm." + side))
			"scroll":
				scroll(body.attach("DEF-hand.L"))
			"codex":
				book(body.attach("DEF-hand.L"), LEATHER, Vector3(0.13, 0.035, 0.18))
			"ledger":
				book(body.attach("DEF-hand.L"), OXBLOOD, Vector3(0.16, 0.04, 0.24))

static func glaze(body: Node3D, colour: Color) -> void:
	var shell: MeshInstance3D = body.get("costume")
	if shell == null or shell.mesh == null:
		return
	for surface in Nordic.surfaces(shell, Nordic.CERAMIC):
		var base := shell.mesh.surface_get_material(surface) as BaseMaterial3D
		if base == null:
			continue
		var key := "%d|%s" % [base.get_instance_id(), colour.to_html()]
		if not _glazes.has(key):
			var glazed := base.duplicate() as BaseMaterial3D
			glazed.albedo_color = base.albedo_color * colour
			_glazes[key] = glazed
		shell.set_surface_override_material(surface, _glazes[key])

static func ink(colour: Color, metal := 0.0, rough := 0.7) -> StandardMaterial3D:
	var key := "%s|%.2f|%.2f" % [colour.to_html(), metal, rough]
	if not _materials.has(key):
		_materials[key] = Kit.material(colour, metal, rough)
	return _materials[key]

static func part(socket: Node3D, mesh: Mesh, at: Transform3D, surface: Material) -> MeshInstance3D:
	var item := MeshInstance3D.new()
	item.mesh = mesh
	item.transform = at
	item.material_override = surface
	item.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
	socket.add_child(item)
	return item

## Bone space (the mannequin's rig): +Y along the bone (up the head, down the arm to the fingers), +Z the body's front.
static func wreath(socket: Node3D) -> void:
	var ring := TorusMesh.new()
	ring.inner_radius = 0.072
	ring.outer_radius = 0.088
	ring.rings = 24
	ring.ring_segments = 8
	part(socket, ring, Transform3D(Basis(Vector3.RIGHT, -0.18), Vector3(0, 0.118, 0.017)), ink(OLIVE))
	# Leaves: small flattened lozenges set round the band, pointing back.
	var leaf := SphereMesh.new()
	leaf.radius = 0.018
	leaf.height = 0.036
	leaf.radial_segments = 8
	leaf.rings = 4
	for i in 14:
		var angle := TAU * float(i) / 14.0
		var round_at := Vector3(sin(angle) * 0.084, 0.118 + cos(angle) * 0.012, cos(angle) * 0.084 + 0.017)
		var leaf_basis := Basis(Vector3.UP, angle + PI / 2).scaled(Vector3(1.6, 0.35, 0.7))
		part(socket, leaf, Transform3D(leaf_basis, round_at), ink(OLIVE.lightened(0.12)))

static func fillet(socket: Node3D, colour: Color) -> void:
	var band := TorusMesh.new()
	band.inner_radius = 0.075
	band.outer_radius = 0.085
	band.rings = 24
	band.ring_segments = 6
	part(socket, band, Transform3D(Basis(Vector3.RIGHT, -0.12), Vector3(0, 0.108, 0.017)), ink(colour.darkened(0.15)))

static func moustache(socket: Node3D) -> void:
	# The walrus: a heavy drooping brush over the mouth, its ends hanging past the corners.
	var brush := CapsuleMesh.new()
	brush.radius = 0.014
	brush.height = 0.09
	part(socket, brush, Transform3D(Basis(Vector3.BACK, PI / 2).scaled(Vector3(1.0, 1.0, 0.75)), Vector3(0, 0.045, 0.09)),
		ink(HAIR, 0.0, 0.9))
	for side in [-1.0, 1.0]:
		var end := CapsuleMesh.new()
		end.radius = 0.01
		end.height = 0.04
		part(socket, end, Transform3D(Basis(Vector3.BACK, side * 0.2), Vector3(side * 0.036, 0.03, 0.084)), ink(HAIR, 0.0, 0.9))

static func hat(socket: Node3D, crown_radius: float, brim_radius: float, crown_height: float) -> void:
	var at := Vector3(0, 0.142, 0.017)
	var brim := CylinderMesh.new()
	brim.top_radius = brim_radius
	brim.bottom_radius = brim_radius
	brim.height = 0.012
	part(socket, brim, Transform3D(Basis.IDENTITY, at), ink(FELT, 0.0, 0.85))
	var crown := CylinderMesh.new()
	crown.top_radius = crown_radius * (1.05 if crown_height > 0.1 else 0.85)
	crown.bottom_radius = crown_radius
	crown.height = crown_height
	part(socket, crown, Transform3D(Basis.IDENTITY, at + Vector3(0, crown_height / 2.0, 0)),
		ink(FELT, 0.0, 0.55 if crown_height > 0.1 else 0.85))
	var band := CylinderMesh.new()
	band.top_radius = crown_radius + 0.002
	band.bottom_radius = crown_radius + 0.002
	band.height = 0.02
	part(socket, band, Transform3D(Basis.IDENTITY, at + Vector3(0, 0.017, 0)), ink(GOLD if crown_height < 0.1 else FELT.lightened(0.15), 0.6, 0.4))

static func strap(socket: Node3D) -> void:
	# A shoulder strap: a dark panel edged in gold, lying along the top of the upper arm at the shoulder.
	part(socket, box_mesh(Vector3(0.05, 0.11, 0.012)), Transform3D(Basis(Vector3.RIGHT, PI / 2), Vector3(0, 0.05, 0.0)).translated_local(Vector3(0, 0, -0.045)),
		ink(GOLD, 0.6, 0.4))
	part(socket, box_mesh(Vector3(0.036, 0.095, 0.014)), Transform3D(Basis(Vector3.RIGHT, PI / 2), Vector3(0, 0.05, 0.0)).translated_local(Vector3(0, 0, -0.047)),
		ink(Color(0.12, 0.15, 0.24)))

static func scroll(socket: Node3D) -> void:
	var roll := CylinderMesh.new()
	roll.top_radius = 0.026
	roll.bottom_radius = 0.026
	roll.height = 0.26
	part(socket, roll, Transform3D(Basis(Vector3.BACK, PI / 2), Vector3(0, 0.08, 0.035)), ink(PARCHMENT, 0.0, 0.9))
	for side in [-1.0, 1.0]:
		var knob := CylinderMesh.new()
		knob.top_radius = 0.012
		knob.bottom_radius = 0.012
		knob.height = 0.03
		part(socket, knob, Transform3D(Basis(Vector3.BACK, PI / 2), Vector3(side * 0.143, 0.08, 0.035)), ink(LEATHER))

static func book(socket: Node3D, cover: Color, size: Vector3) -> void:
	part(socket, box_mesh(size), Transform3D(Basis(Vector3.RIGHT, PI / 2), Vector3(0, 0.08, 0.03)), ink(cover, 0.0, 0.6))
	part(socket, box_mesh(Vector3(size.x - 0.012, size.y - 0.012, size.z + 0.002)),
		Transform3D(Basis(Vector3.RIGHT, PI / 2), Vector3(0.007, 0.08, 0.03)), ink(PARCHMENT, 0.0, 0.9))

static func box_mesh(size: Vector3) -> BoxMesh:
	var mesh := BoxMesh.new()
	mesh.size = size
	return mesh
