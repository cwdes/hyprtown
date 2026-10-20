extends RefCounted
## Bake-time: the future plots on the main island (Layout.PLOTS), kept free for the pavilions of agents approved later.
## Until one is used it shows only that it is work in progress, as the owner asked: timber stakes at its corners and
## along its sides with orange tops, a string line between them, and a site lamp on a tripod at one corner.
##   Plots/Plot<n> (turned with the plot) > Stakes, Strings, SiteLamp
## A contractor created through an approval stands on a plot, in creation order: world.gd places it at
## `Court/Commons/Slot<n>/Stand`, each plot's middle.
const Layout = preload("res://scripts/nordic/layout.gd")
const Terrain = preload("res://scripts/nordic/terrain.gd")
const Materials = preload("res://scripts/nordic/materials.gd")
const Mesher = preload("res://scripts/nordic/mesher.gd")
const Kit = preload("res://scripts/geometry.gd")

const STAKE_SPACING := 3.0
const STRING_HEIGHT := 0.45

static func build(world: Node3D) -> void:
	var root := Node3D.new()
	root.name = "Plots"
	world.add_child(root)
	var court := Node3D.new()
	court.name = "Court"
	world.add_child(court)
	var commons := Node3D.new()
	commons.name = "Commons"
	court.add_child(commons)
	var stakes := Mesher.begin()
	var tops := Mesher.begin()
	var strings := Mesher.begin()
	var lamps := Mesher.begin()
	var lenses := Mesher.begin()
	for index in Layout.PLOTS.size():
		var plot: Dictionary = Layout.PLOTS[index]
		var centre: Vector2 = plot["centre"]
		var size: Vector2 = plot["size"]
		var turn := deg_to_rad(plot["turn"])
		var node := Node3D.new()
		node.name = "Plot%d" % index
		node.position = Vector3(centre.x, Terrain.height_at(centre.x, centre.y), centre.y)
		node.rotation.y = -turn
		root.add_child(node)
		if plot.has("used_by"):
			# A building stands on it now (Layout.PLOTS' used_by): no stakes, no lamp, no slot for a newcomer.
			node.set_meta("used_by", plot["used_by"])
			continue
		var corners: Array[Vector2] = [Vector2(-size.x, -size.y) * 0.5, Vector2(size.x, -size.y) * 0.5, Vector2(size.x, size.y) * 0.5, Vector2(-size.x, size.y) * 0.5]
		var xform := Transform2D(turn, centre)
		for side in 4:
			var a: Vector2 = corners[side]
			var b: Vector2 = corners[(side + 1) % 4]
			var count := maxi(1, int(round(a.distance_to(b) / STAKE_SPACING)))
			for k in count:
				var local := a.lerp(b, float(k) / count)
				var world_point := xform * local
				var ground := Terrain.height_at(world_point.x, world_point.y)
				var at := Vector3(world_point.x, ground, world_point.y)
				var corner := k == 0
				var height := 0.75 if corner else 0.6
				Mesher.block(stakes, at + Vector3(-0.03, -0.25, -0.03), at + Vector3(0.03, height - 0.08, 0.03), 2.0)
				Mesher.block(tops, at + Vector3(-0.032, height - 0.08, -0.032), at + Vector3(0.032, height, 0.032), 2.0)
			# The string along this side, from corner to corner, a little sag between stakes being too fine to see.
			var pa := xform * a
			var pb := xform * b
			var ya := Terrain.height_at(pa.x, pa.y) + STRING_HEIGHT
			var yb := Terrain.height_at(pb.x, pb.y) + STRING_HEIGHT
			Mesher.post(strings, Vector3(pa.x, ya, pa.y), Vector3(pb.x, yb, pb.y), 0.006, 4)
		# The site lamp: a tripod at the plot's first corner, its lamp facing in.
		var lamp_at2 := xform * (corners[0] * 0.92)
		var lamp_at := Vector3(lamp_at2.x, Terrain.height_at(lamp_at2.x, lamp_at2.y), lamp_at2.y)
		for leg in 3:
			var angle := TAU * leg / 3.0 + 0.4
			Mesher.post(lamps, lamp_at + Vector3(cos(angle) * 0.35, -0.05, sin(angle) * 0.35), lamp_at + Vector3(0, 1.5, 0), 0.015, 5)
		Mesher.post(lamps, lamp_at + Vector3(0, 1.4, 0), lamp_at + Vector3(0, 1.75, 0), 0.02, 6)
		var inward := (Vector3(centre.x, lamp_at.y, centre.y) - lamp_at).normalized()
		Mesher.box(lenses, Transform3D(Basis.looking_at(inward, Vector3.UP), lamp_at + Vector3(0, 1.8, 0)), Vector3(0.22, 0.16, 0.08))
		var light := OmniLight3D.new()
		light.name = "LampLight"
		light.position = _local(node, lamp_at + Vector3(0, 1.8, 0) + inward * 0.3)
		light.light_color = Color("ffd6a0")
		light.light_energy = 1.6
		light.omni_range = 9.0
		light.omni_attenuation = 1.2
		node.add_child(light)
		# Where a created contractor would stand on it.
		var slot := Node3D.new()
		# Numbered among the free plots, so a created contractor's slot 0 is the first plot no building holds.
		slot.name = "Slot%d" % commons.get_child_count()
		slot.position = node.position
		commons.add_child(slot)
		var stand := Marker3D.new()
		stand.name = "Stand"
		stand.rotation.y = PI
		slot.add_child(stand)
	Mesher.instance(root, "Stakes", Mesher.commit(stakes, Materials.timber()))
	Mesher.instance(root, "StakeTops", Mesher.commit(tops, Kit.material(Color("e0632a"), 0.0, 0.6)), false)
	Mesher.instance(root, "Strings", Mesher.commit(strings, Kit.material(Color("f2b233"), 0.0, 0.8)), false)
	Mesher.instance(root, "SiteLamps", Mesher.commit(lamps, Materials.black_steel()))
	var glow := Mesher.instance(root, "SiteLampGlow", Mesher.commit(lenses, Materials.glow("lamp")), false)
	Materials.mark_glow(glow, "lamp", 3.0)
	print("Nordic plots: %d free, each staked out with a site lamp." % Layout.free_plots().size())

static func _local(node: Node3D, at: Vector3) -> Vector3:
	return node.transform.affine_inverse() * at
