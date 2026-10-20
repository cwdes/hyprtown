extends Node
## Runtime: the weathering decals (LOOK_PLAYBOOK action 16; DECISIONS 96): how water has moved over the pavilions and
## what stands in the sea, painted on with Godot's Decal (no mesh, cost by screen coverage, faded with distance).
##  * Damp at the foot of every outside concrete wall: dark and wet where it meets the rock or the deck, a ragged edge
##    of damp over it, moss low down (assets/nordic/decals/damp.png).
##  * Rain run off the walls' tops, where no roof overhangs them, and off the sills under glazing set above the floor:
##    a wash under the edge and runs of uneven length (drip.png). The concrete's own shader adds fainter streaks down
##    every face the rain reaches (shaders/nordic_concrete.gdshader).
##  * The old high-water mark on the boardwalks' piles and the landing's concrete: algae low, a pale salt line at its
##    top (tide.png), over the wet band the sea leaves at the waterline (shaders/nordic_damp.gdshader, DECISIONS 92),
##    never in place of it.
## The tie holes are recessed in the concrete itself (shaders/nordic_tie.gdshader). Every decal lies only on the
## surfaces put on LAYER (the buildings' shells and footings, the boardwalks, the cliff's concrete), never on the
## people walking by. The walls are read from the models' own concrete surfaces (their faces grouped by plane, as the
## window spill's glass is: scripts/nordic/interiors/interior_kit.gd), and whether a face is outside, where the ground
## meets it and whether a roof overhangs its top from the colliders. Added at runtime (scripts/world.gd), never baked.
##   environment.add_child(NordicDecals.new())   # places them under Environment/Decals and frees itself
const Layout = preload("res://scripts/nordic/layout.gd")
const Materials = preload("res://scripts/nordic/materials.gd")

const FOLDER := "res://assets/nordic/decals/"
## The render layer the decals lie on (the rain map has 1 << 18, the ground map 1 << 19).
const LAYER := 1 << 17
## Faded out from this far over this many metres (the wall's damp further: it carries a building from afar).
const FADE := Vector2(60.0, 20.0)
const FADE_FAR := Vector2(110.0, 30.0)
## The damp at a wall's foot: how far up and down from where the ground meets it, and its pieces' longest run.
const DAMP_UP := 0.95
const DAMP_DOWN := 0.12
const DAMP_RUN := 6.0
## How far a wall's decals reach in behind its face (_decal's `behind`): less than the thinnest wall.
const WALL_BEHIND := 0.02
## The high-water mark: from just under the sea to this high over it.
const TIDE := Vector2(-0.15, 1.05)

var _space: PhysicsDirectSpaceState3D
var _random := RandomNumberGenerator.new()
var _root: Node3D
var _textures := {}

func _ready() -> void:
	var environment := get_parent() as Node3D
	await get_tree().physics_frame
	await get_tree().physics_frame
	_space = environment.get_world_3d().direct_space_state
	_random.seed = 9401
	_root = Node3D.new()
	_root.name = "Decals"
	environment.add_child(_root)
	var counts := {"damp": 0, "drip": 0, "tide": 0}
	var buildings := environment.get_node_or_null("Buildings")
	if buildings:
		for label: String in Layout.BUILDINGS:
			var holder := buildings.get_node_or_null(label.to_pascal_case()) as Node3D
			if holder == null or holder.get_node_or_null("Model") == null:
				continue
			_lay_on(holder)
			for wall: Dictionary in _walls(holder, ["nordic_concrete"]):
				if not _outside(wall, holder):
					continue
				counts["damp"] += _damp(wall)
				counts["drip"] += _drips(wall, holder)
			counts["drip"] += _sills(holder)
	var boardwalks := environment.get_node_or_null("Boardwalks")
	if boardwalks:
		_lay_on(boardwalks)
		counts["tide"] += _tide_boardwalks()
	var cliff := environment.get_node_or_null("Cliff")
	if cliff:
		_lay_on(cliff)
		counts["tide"] += _tide_landing()
	print("Nordic decals: %d damp, %d drip, %d tide." % [counts["damp"], counts["drip"], counts["tide"]])
	queue_free()

## Every visual under `node` takes decals.
func _lay_on(node: Node) -> void:
	for visual in node.find_children("*", "GeometryInstance3D", true, false):
		if visual.name != "Waterline":
			(visual as VisualInstance3D).layers |= LAYER

func _texture(name: String) -> Texture2D:
	if not _textures.has(name):
		var path := FOLDER + name + ".png"
		_textures[name] = load(path) if ResourceLoader.exists(path) else null
	return _textures[name]

## A decal on a face through `centre` facing `out` (horizontal), `width` along it and from `bottom` to `top` (world y),
## reaching `depth` either side of the face, or, with `behind` 0 or more, `depth` out in front of it and only `behind`
## into it: a wall's own decals stop short of its far side, so they never lie on a room's floor or wall behind a thin
## wall. The picture's top is at the top.
func _decal(kind: String, centre: Vector3, out: Vector3, width: float, bottom: float, top: float, depth: float, fade: Vector2, modulate := Color.WHITE, behind := -1.0) -> Decal:
	var albedo := _texture(kind)
	if albedo == null:
		return null
	var decal := Decal.new()
	decal.name = "%s_%d" % [kind.to_pascal_case(), _root.get_child_count()]
	decal.texture_albedo = albedo
	decal.size = Vector3(width, depth * 2.0 if behind < 0.0 else depth + behind, top - bottom)
	var along := Vector3(-out.z, 0.0, out.x)
	# Its -Y projects onto the face (Y out of it), X along it, Z down it (the picture's top is toward -Z).
	decal.basis = Basis(-along, out, Vector3.DOWN)
	decal.position = Vector3(centre.x, (bottom + top) * 0.5, centre.z)
	if behind >= 0.0:
		decal.position += out * (depth - behind) * 0.5
	decal.cull_mask = LAYER
	decal.normal_fade = 0.35
	decal.upper_fade = 0.15
	decal.lower_fade = 0.15
	decal.modulate = modulate
	decal.albedo_mix = 1.0
	decal.distance_fade_enabled = true
	decal.distance_fade_begin = fade.x
	decal.distance_fade_length = fade.y
	if OS.get_environment("AGORA_DECAL_DEBUG") != "":
		# Every decal bright red, to find them.
		decal.modulate = Color(8.0, 0.3, 0.3, 1.0)
	_root.add_child(decal)
	return decal

## The faces of `materials` under holder that stand upright, grouped by plane, in world space: [{normal, along, at,
## from, to, bottom, top}] (from/to along `along` from `at`).
func _walls(holder: Node3D, materials: Array) -> Array:
	var planes: Array = []
	var by_key := {}
	for node in holder.find_children("*", "MeshInstance3D", true, false):
		var instance := node as MeshInstance3D
		if instance.mesh == null or not instance.is_visible_in_tree():
			continue
		var frame := instance.global_transform
		for surface in instance.mesh.get_surface_count():
			var material := instance.mesh.surface_get_material(surface)
			if material == null or not materials.has(material.resource_name):
				continue
			var arrays := instance.mesh.surface_get_arrays(surface)
			var points: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
			var index: PackedInt32Array = arrays[Mesh.ARRAY_INDEX]
			if index.is_empty():
				index = PackedInt32Array(range(points.size()))
			for t in range(0, index.size() - 2, 3):
				var a := frame * points[index[t]]
				var b := frame * points[index[t + 1]]
				var c := frame * points[index[t + 2]]
				var normal := (b - a).cross(c - a)
				if normal.length() < 1e-5 or absf(normal.normalized().y) > 0.15:
					continue
				normal.y = 0.0
				normal = normal.normalized()
				var centre := (a + b + c) / 3.0
				var key := "%d|%d|%d" % [roundi(normal.x * 40.0), roundi(normal.z * 40.0), roundi(centre.dot(normal) * 25.0)]
				var found: Dictionary = by_key.get(key, {})
				if found.is_empty():
					found = {"normal": normal, "along": Vector3(-normal.z, 0.0, normal.x), "at": centre, "from": INF,
						"to": -INF, "bottom": INF, "top": -INF, "area": 0.0}
					by_key[key] = found
					planes.append(found)
				for p in [a, b, c]:
					var u: float = (p - found["at"]).dot(found["along"])
					found["from"] = minf(found["from"], u)
					found["to"] = maxf(found["to"], u)
					found["bottom"] = minf(found["bottom"], p.y)
					found["top"] = maxf(found["top"], p.y)
				found["area"] += (b - a).cross(c - a).length() * 0.5
	# Only real walls: a metre wide and tall, mostly filled.
	return planes.filter(func(plane: Dictionary) -> bool:
		var w: float = plane["to"] - plane["from"]
		var h: float = plane["top"] - plane["bottom"]
		return w > 1.0 and h > 1.0 and plane["area"] > 0.35 * w * h)

func _point(plane: Dictionary, u: float, y: float, out := 0.0) -> Vector3:
	var p: Vector3 = plane["at"] + plane["along"] * u + plane["normal"] * out
	p.y = y
	return p

func _ray(from: Vector3, to: Vector3) -> Dictionary:
	var query := PhysicsRayQueryParameters3D.create(from, to)
	query.collide_with_areas = false
	return _space.intersect_ray(query)

## Outside: rays straight out from the face at a few places along it, at chest height over whatever it stands on there,
## meet nothing of its own building within OUTSIDE_REACH. The height is taken from the floor or ground at the face, not
## from the face's own foot: walls run on down below the floor (assets/nordic/buildings/README.md), so a ray from a
## room's wall at the foot's height ran out under the floor, met nothing, and called the room's walls outside.
const OUTSIDE_REACH := 30.0
func _outside(plane: Dictionary, holder: Node3D) -> bool:
	var clear := 0
	for share in [0.2, 0.5, 0.8]:
		var u: float = lerpf(plane["from"], plane["to"], share)
		var ground := _ground(plane, u)
		var y: float = minf(plane["bottom"] + 1.2, (plane["bottom"] + plane["top"]) * 0.5) if is_nan(ground) \
			else minf(ground + 1.4, plane["top"] - 0.1)
		var hit := _ray(_point(plane, u, y, 0.08), _point(plane, u, y, OUTSIDE_REACH))
		if hit.is_empty() or not holder.is_ancestor_of(hit["collider"]):
			clear += 1
	return clear >= 2

## Where the ground (rock, deck, step) meets the face at u, or NAN.
func _ground(plane: Dictionary, u: float) -> float:
	var hit := _ray(_point(plane, u, plane["top"] - 0.2, 0.18), _point(plane, u, plane["bottom"] - 3.0, 0.18))
	return hit["position"].y if not hit.is_empty() else NAN

func _damp(plane: Dictionary) -> int:
	var made := 0
	var width: float = plane["to"] - plane["from"]
	var pieces := maxi(1, ceili(width / DAMP_RUN))
	var step := width / pieces
	for k in pieces:
		var u0: float = plane["from"] + k * step
		var grounds: Array[float] = []
		for share in [0.15, 0.5, 0.85]:
			var g := _ground(plane, u0 + step * share)
			if not is_nan(g):
				grounds.append(g)
		if grounds.is_empty():
			continue
		var low: float = grounds.min()
		var high: float = grounds.max()
		# Not where the wall's foot is high over everything (a soffit), nor up a stepped run of rock.
		if low < plane["bottom"] - 0.5 or high - low > 1.2:
			continue
		var tone := _random.randf_range(0.8, 1.0)
		if _decal("damp", _point(plane, u0 + step * 0.5, 0.0), plane["normal"], step + 0.8, low - DAMP_DOWN,
				high + DAMP_UP * _random.randf_range(0.8, 1.25), 0.35, FADE_FAR, Color(1, 1, 1, tone), WALL_BEHIND):
			made += 1
	return made

## Rain off a wall's top where no roof overhangs it: a run or three, more at its ends.
func _drips(plane: Dictionary, holder: Node3D) -> int:
	var made := 0
	var width: float = plane["to"] - plane["from"]
	var count := clampi(roundi(width / 4.0), 1, 4)
	for k in count:
		var share := (k + _random.randf_range(0.25, 0.75)) / count
		if k == 0 and _random.randf() < 0.6:
			share = _random.randf_range(0.02, 0.08)
		elif k == count - 1 and _random.randf() < 0.6:
			share = _random.randf_range(0.92, 0.98)
		var u: float = lerpf(plane["from"], plane["to"], share)
		var top: float = plane["top"]
		var above := _ray(_point(plane, u, top + 0.05, 0.3), _point(plane, u, top + 4.0, 0.3))
		if not above.is_empty():
			continue
		var run := _random.randf_range(1.4, minf(3.6, top - plane["bottom"]))
		var w := _random.randf_range(0.5, 1.3)
		if _decal("drip", _point(plane, u, 0.0), plane["normal"], w, top - run, top - 0.01, 0.2, FADE, Color(1, 1, 1, _random.randf_range(0.6, 1.0)), WALL_BEHIND):
			made += 1
	return made

## Rain off the sills: under glazing set above the floor in a concrete wall, its width of runs down the concrete.
func _sills(holder: Node3D) -> int:
	var made := 0
	for glass: Dictionary in _walls(holder, ["nordic_glass"]):
		var bottom: float = glass["bottom"]
		# Concrete just under the glass, set back no more than the glass is from the wall's face.
		var u: float = (glass["from"] + glass["to"]) * 0.5
		var into := _ray(_point(glass, u, bottom - 0.25, 0.6), _point(glass, u, bottom - 0.25, -0.4))
		if into.is_empty() or not holder.is_ancestor_of(into["collider"]):
			continue
		var floor_hit := _ray(_point(glass, u, bottom - 0.05, 0.4), _point(glass, u, bottom - 3.0, 0.4))
		var ground: float = floor_hit["position"].y if not floor_hit.is_empty() else bottom - 2.0
		if bottom - ground < 0.5:
			continue
		var face: Vector3 = into["position"]
		var w: float = glass["to"] - glass["from"]
		var run := minf(bottom - ground, _random.randf_range(0.8, 2.0))
		if _decal("drip", Vector3(face.x, 0.0, face.z), glass["normal"], w * 0.9, bottom - run, bottom - 0.02, 0.15, FADE, Color.WHITE, WALL_BEHIND):
			made += 1
	return made

## The high-water mark along each boardwalk over the sea: one long decal down each straight leg, across its piles
## (the deck stands far over it, out of its box). It lies on every face of a pile alike (the picture changes only
## with height), so it draws to the faces along its projection too.
func _tide_boardwalks() -> int:
	var made := 0
	for route: String in Layout.BOARDWALKS:
		var points: Array = Layout.BOARDWALKS[route]
		for n in points.size() - 1:
			var a: Vector3 = points[n]
			var b: Vector3 = points[n + 1]
			var run := Vector3(b.x - a.x, 0.0, b.z - a.z)
			if run.length() < 1.0:
				continue
			var out := Vector3(run.z, 0.0, -run.x).normalized()
			var decal := _decal("tide", (a + b) * 0.5, out, run.length(), TIDE.x, TIDE.y, Layout.DECK_WIDTH * 0.75, FADE)
			if decal:
				decal.normal_fade = 0.0
				made += 1
	return made

## The high-water mark round the landing at the cliff's foot.
func _tide_landing() -> int:
	var made := 0
	var rect := Layout.LANDING
	var centre := Vector3(rect.get_center().x, 0.0, rect.get_center().y)
	for side: Vector3 in [Vector3.RIGHT, Vector3.BACK, Vector3.FORWARD]:
		var half := rect.size.x * 0.5 if side.x != 0.0 else rect.size.y * 0.5
		var length := rect.size.y if side.x != 0.0 else rect.size.x
		if _decal("tide", centre + side * half, side, length + 0.6, TIDE.x, TIDE.y, 0.5, FADE):
			made += 1
	return made
