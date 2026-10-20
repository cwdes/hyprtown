extends RefCounted
## The Mason's map on its own, in a dark room under a pendant, rebuilt from the baked Nordic world in one of the map
## study's styles (scripts/nordic/world_map.gd `options`), for tools/shot.gd's --build. The style comes from the
## environment, so one shot.gd run shoots one style:
##   MAP_STYLE=white MAP_LIGHT=sky godot --path . --script tools/shot.gd -- --build=res://tools/previews/map_study.gd \
##       --look=none --quality=ultra --size=1600x900 --format=jpg --sheet=none --out=/tmp/map --cam="..."
## MAP_STYLE: photo (as it is) | photo_cut (no falls, the cliff cut off at its foot) | relief (the cliff standing as a
## relief at the table's end) | aerial (the photo ground, the forest's own impostors as trees) | white (an architect's
## birch model, sponge trees) | white_impostor (the white model with the real trees). MAP_LIGHT: pendant (the studio's
## three spots) | sky (a skylight: the overcast sky's light from above). MAP_SCALE: 40 (1:40, the default) or 30, 50.
const WorldMap = preload("res://scripts/nordic/world_map.gd")
const NordicLight = preload("res://scripts/nordic/light.gd")
const Kit = preload("res://scripts/nordic/interiors/interior_kit.gd")
const InteriorMesh = preload("res://scripts/nordic/interiors/interior_mesh.gd")

const ENVIRONMENT := "res://scenes/nordic_environment.scn"
const STYLES := {
	"photo": {},
	"photo_cut": {"falls": false, "west": -96.0, "sea": "teal"},
	"relief": {"falls": false, "west": -96.0, "cliff": "relief", "sea": "teal"},
	"aerial": {"falls": false, "west": -96.0, "trees": "impostor", "sea": "teal"},
	"aerial_relief": {"falls": false, "west": -96.0, "trees": "impostor", "cliff": "relief", "sea": "teal"},
	# The relief's two low forms (DECISIONS 193): the face squashed to a third, or to half and cut off above Genesis' house.
	"aerial_compressed": {"falls": false, "west": -95.0, "trees": "impostor", "cliff": "relief", "sea": "teal", "squash": 0.3},
	"aerial_section": {"falls": false, "west": -95.0, "trees": "impostor", "cliff": "relief", "sea": "teal", "squash": 0.5, "relief_top": 44.0},
	"white": {"falls": false, "west": -96.0, "ground": "white", "buildings": "white", "sea": "acrylic", "trees": "model", "contour": 0.5},
	"white_impostor": {"falls": false, "west": -96.0, "ground": "white", "buildings": "white", "sea": "acrylic", "trees": "impostor", "contour": 0.5},
	"white_relief": {"falls": false, "west": -96.0, "ground": "white", "buildings": "white", "sea": "acrylic", "trees": "impostor", "contour": 0.5, "cliff": "relief"},
	"white_gloss": {"falls": false, "west": -96.0, "ground": "white", "buildings": "white", "sea": "gloss", "trees": "model", "contour": 0.5},
}

static func build(stage: Node3D) -> void:
	var style := OS.get_environment("MAP_STYLE")
	if style == "":
		style = "photo"
	var light := OS.get_environment("MAP_LIGHT")
	if light == "":
		light = "pendant"
	var scale := float(OS.get_environment("MAP_SCALE")) if OS.get_environment("MAP_SCALE") != "" else 40.0
	var options: Dictionary = STYLES.get(style, {}).duplicate()
	WorldMap.options = options
	WorldMap.SCALE = 1.0 / scale
	if options.has("west"):
		var area: Rect2 = WorldMap.AREA
		WorldMap.AREA = Rect2(options["west"], area.position.y, area.end.x - options["west"], area.size.y)
	# The world's light over the room (its sky's ambient reaches in only through the skylight).
	NordicLight.apply(stage, {"quality": "ultra", "light": "overcast"})
	NordicLight.set_light(stage, "overcast", {}, {"quality": "ultra"})
	NordicLight.set_quality(stage, {"quality": "ultra"}, "overcast")
	var environment: Node3D = (load(ENVIRONMENT) as PackedScene).instantiate()
	var started := Time.get_ticks_msec()
	var map := WorldMap.build(environment)
	print("MAPSTUDY %s: built in %d ms" % [style, Time.get_ticks_msec() - started])
	map.get_parent().remove_child(map)
	environment.free()
	# Built for the hall's well (WorldMap lays it at the shell's marker): on the stage it lies at the studio's TABLE_AT.
	map.position = WorldMap.TABLE_AT
	var room := Node3D.new()
	room.name = "Room"
	# The table's middle at the stage's origin (the map is laid at the studio's TABLE_AT).
	room.position = Vector3(-WorldMap.TABLE_AT.x, 0.0, -WorldMap.TABLE_AT.z)
	stage.add_child(room)
	room.add_child(map)
	table(room, map)
	lights(room, map, light)
	var probe := Kit.reflections(room, AABB(Vector3(-10.0, 0.0, -9.0), Vector3(20.0, 4.2, 18.0)), Vector3(0.0, 1.6, -2.5))
	probe.cull_mask = 0xFFFFF
	probe.interior = true

## The room: a polished dark floor, concrete walls and a smoked oak ceiling round the table (as the studio's), and the
## table itself: an oak rim round the model's edge over its block of birch ply on a dark base (builders_hall.gd's).
static func table(room: Node3D, map: Node3D) -> void:
	var m := InteriorMesh.new()
	var edge := WorldMap.footprint()
	var outer := edge.grow(0.07)
	var rim_top := WorldMap.TABLE_AT.y + 0.018
	var tray := WorldMap.TABLE_AT.y + WorldMap.DEPTH * WorldMap.SCALE - 0.012
	for strip: Rect2 in [Rect2(outer.position.x, outer.position.y, outer.size.x, 0.07), Rect2(outer.position.x, edge.end.y, outer.size.x, 0.07),
			Rect2(outer.position.x, edge.position.y, 0.07, edge.size.y), Rect2(edge.end.x, edge.position.y, 0.07, edge.size.y)]:
		m.box("oak", Vector3(strip.position.x, rim_top - 0.04, strip.position.y), Vector3(strip.end.x, rim_top, strip.end.y))
	m.box("ply", Vector3(outer.position.x + 0.004, tray, outer.position.y + 0.004), Vector3(outer.end.x - 0.004, rim_top - 0.04, outer.end.y - 0.004))
	var base := outer.grow(-0.42)
	m.box("graphite", Vector3(base.position.x, 0.0, base.position.y), Vector3(base.end.x, tray, base.end.y))
	# The room round it.
	var floor_box := Rect2(-10.0, -9.0, 20.0, 18.0)
	m.box("polished", Vector3(floor_box.position.x, -0.002, floor_box.position.y), Vector3(floor_box.end.x, 0.0, floor_box.end.y))
	m.box("concrete", Vector3(floor_box.position.x, 0.0, floor_box.end.y), Vector3(floor_box.end.x, 4.2, floor_box.end.y + 0.3))
	m.box("concrete", Vector3(floor_box.position.x - 0.3, 0.0, floor_box.position.y), Vector3(floor_box.position.x, 4.2, floor_box.end.y))
	m.box("concrete", Vector3(floor_box.end.x, 0.0, floor_box.position.y), Vector3(floor_box.end.x + 0.3, 4.2, floor_box.end.y))
	m.box("concrete", Vector3(floor_box.position.x, 0.0, floor_box.position.y - 0.3), Vector3(floor_box.end.x, 4.2, floor_box.position.y))
	var ceiling := InteriorMesh.new()
	if OS.get_environment("MAP_LIGHT") == "sky":
		# A skylight over the table: the ceiling with a hole the model's size and a half.
		var hole := edge.grow(0.6)
		ceiling.box("oak_dark", Vector3(floor_box.position.x, 4.2, floor_box.position.y), Vector3(floor_box.end.x, 4.3, hole.position.y))
		ceiling.box("oak_dark", Vector3(floor_box.position.x, 4.2, hole.end.y), Vector3(floor_box.end.x, 4.3, floor_box.end.y))
		ceiling.box("oak_dark", Vector3(floor_box.position.x, 4.2, hole.position.y), Vector3(hole.position.x, 4.3, hole.end.y))
		ceiling.box("oak_dark", Vector3(hole.end.x, 4.2, hole.position.y), Vector3(floor_box.end.x, 4.3, hole.end.y))
		# The skylight's upstand, so the sky is seen through a deep reveal.
		for side: Array in [[Vector3(hole.position.x - 0.2, 4.2, hole.position.y - 0.2), Vector3(hole.end.x + 0.2, 5.4, hole.position.y)],
				[Vector3(hole.position.x - 0.2, 4.2, hole.end.y), Vector3(hole.end.x + 0.2, 5.4, hole.end.y + 0.2)],
				[Vector3(hole.position.x - 0.2, 4.2, hole.position.y), Vector3(hole.position.x, 5.4, hole.end.y)],
				[Vector3(hole.end.x, 4.2, hole.position.y), Vector3(hole.end.x + 0.2, 5.4, hole.end.y)]]:
			ceiling.box("concrete", side[0], side[1])
	else:
		ceiling.box("oak_dark", Vector3(floor_box.position.x, 4.2, floor_box.position.y), Vector3(floor_box.end.x, 4.3, floor_box.end.y))
	var polished: BaseMaterial3D = load("res://scripts/nordic/interiors/builders_hall.gd").polished_concrete()
	var oak_dark := (Kit.material("oak") as BaseMaterial3D).duplicate() as BaseMaterial3D
	oak_dark.albedo_color = oak_dark.albedo_color * Kit.SMOKED_OAK
	m.commit(room, "Table", true, {"polished": polished, "ply": plain(WorldMap.SECTION[0], 0.8)})
	ceiling.commit(room, "Ceiling", true, {"oak_dark": oak_dark})
	var scale := Kit.engraving(room, "THE WORLD AT 1:%d" % int(round(1.0 / WorldMap.SCALE)), Vector3(outer.end.x - 0.035, rim_top + 0.0005, edge.position.y + 0.55), 0.0, 0.00045)
	scale.rotation = Vector3(-PI / 2, PI / 2, 0.0)

static func plain(colour: Color, roughness: float) -> StandardMaterial3D:
	var made := StandardMaterial3D.new()
	made.albedo_color = colour
	made.roughness = roughness
	return made

## The light: the studio's pendant (three neutral spots low over the model, the middle one shadowing) and a dim fill,
## or a skylight (the overcast sky's light straight down through the ceiling's hole, as the world is lit outdoors) with
## the pendant off.
static func lights(room: Node3D, map: Node3D, kind: String) -> void:
	var edge := WorldMap.footprint()
	var x := edge.get_center().x
	var z0 := edge.position.y + 0.25
	var z1 := edge.end.y - edge.size.y * 0.22
	if kind == "sky":
		# A broad, soft, cool light from the skylight's opening: the sky's own light, shadowing (the trees and roofs
		# stand on their shadows as in an aerial photograph under an overcast).
		var sky := SpotLight3D.new()
		sky.name = "Skylight"
		sky.position = Vector3(x, 5.2, edge.get_center().y)
		sky.rotation = Vector3(-PI / 2, 0, 0)
		sky.light_color = Color(0.88, 0.92, 1.0)
		sky.light_energy = 6.0
		sky.spot_range = 7.0
		sky.spot_angle = 48.0
		sky.spot_angle_attenuation = 0.6
		sky.shadow_enabled = true
		sky.shadow_blur = 2.5
		sky.light_size = 0.0
		room.add_child(sky)
		for dz in [-1.2, 1.2]:
			var fill := SpotLight3D.new()
			fill.name = "SkyFill"
			fill.position = Vector3(x, 5.0, edge.get_center().y + dz)
			fill.rotation = Vector3(-PI / 2, 0, 0)
			fill.light_color = Color(0.85, 0.9, 1.0)
			fill.light_energy = 2.0
			fill.spot_range = 7.0
			fill.spot_angle = 60.0
			fill.spot_angle_attenuation = 0.5
			room.add_child(fill)
	else:
		var m := InteriorMesh.new()
		var y := 2.95
		m.box("steel", Vector3(x - 0.045, y, z0), Vector3(x + 0.045, y + 0.07, z1))
		m.box("downlight", Vector3(x - 0.03, y - 0.002, z0 + 0.02), Vector3(x + 0.03, y, z1 - 0.02), Transform3D.IDENTITY, Color.WHITE, ["top"])
		m.commit(room, "Pendant", false)
		for k in 3:
			var z := lerpf(z0 + 0.35, z1 - 0.35, float(k) / 2.0)
			var spot := Kit.downlight(room, "TableLight_%d" % k, Vector3(x, y - 0.02, z), 3.8, 4.5, 56.0, k == 1, Color(1.0, 0.92, 0.82))
			spot.spot_angle_attenuation = 1.1
			spot.shadow_blur = 0.8
	# The room's own dim downlights.
	for at: Vector3 in [Vector3(-6.0, 4.19, -0.5), Vector3(6.0, 4.19, -0.5), Vector3(0.0, 4.19, -6.0), Vector3(0.0, 4.19, 6.0)]:
		Kit.downlight(room, "RoomLight", at, 0.3, 8.5, 48.0, false)
