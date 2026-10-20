extends RefCounted
## The live world's own agents, photographed by tools/shot.gd --world (the review renders of DECISIONS 262 and the
## shoulder accents after it). shot.gd builds this first (--build), then opens scenes/nordic.tscn as the game does; once
## the world has spawned its residents the normal way (the founding three from the bake, the Analyst with the
## charter), this holds the four, stands them in a row on the post boardwalk (as tools/previews/accents.gd's
## row), takes their nameplates off (the contact sheets name them) and poses them idle, wearing exactly what the game
## gives them. tools/previews/accents_live.sh puts the cameras east of the row.
##
## Each camera's fov carries the facing in its thousandths (80.001: the row turned away from the camera, 80.000 toward
## it), so one run photographs the row from the front and from behind.
const IDS := ["genesis", "builder", "correspondent", "lab"]
const FROM := Vector3(3.5, 1.6, 0.5)
const TO := Vector3(8.5, 1.6, -12.0)
const SPACING := 1.3
const SHIFT := -1.65

static var _stage: Node3D
static var _world: Node
static var _held := {}
static var _back := -1
static var _reported := false

static func build(stage: Node3D) -> void:
	_stage = stage
	stage.get_tree().process_frame.connect(_tick)

static func _tick() -> void:
	if _stage == null or not is_instance_valid(_stage):
		return
	if _world == null:
		for child in _stage.get_children():
			if child.get("residents") != null:
				_world = child
		if _world == null:
			return
	var residents = _world.get("residents")
	if residents == null:
		return
	for id in IDS:
		if not residents.residents.has(id):
			return
	var camera := _stage.get_tree().root.find_child("ShotCamera", true, false) as Camera3D
	var back := 0
	if camera != null:
		back = roundi(camera.fov * 1000.0) % 1000
	var along := (TO - FROM).normalized()
	var east := Vector3(-along.z, 0.0, along.x)
	var toward: Vector3 = -east if back == 1 else east
	var middle := FROM.lerp(TO, 0.5) + along * SHIFT
	for k in IDS.size():
		var r = residents.residents[IDS[k]]
		var body: Node3D = r.body
		if not _held.has(IDS[k]):
			_held[IDS[k]] = true
			residents.stand_now(r, true)
			var routine = residents.routines.get(IDS[k])
			if routine != null and routine.has_method("yield_body"):
				routine.yield_body()
			if r.get("ticket") != null:
				r.ticket += 1
			r.state = "stay"
			var plate = body.get("nameplate")
			if plate != null and is_instance_valid(plate):
				plate.queue_free()
				body.set("nameplate", null)
			body.pose("idle", 0.8)
		r.walker.place(middle + along * ((k - (IDS.size() - 1) * 0.5) * SPACING), atan2(toward.x, toward.z))
	if not _reported:
		_reported = true
		_report()
	if back != _back:
		_back = back
		print("FACING %s" % ("back" if back == 1 else "front"))

## What the live path put on each body: its colour, and every surface's material and the light it carries.
static func _report() -> void:
	var residents = _world.get("residents")
	for id in IDS:
		var body: Node3D = residents.residents[id].body
		var costume: MeshInstance3D = body.get("costume")
		var line := "LIVE %s kind=%s seam_color=%s accent=%s |" % [id, body.get("kind"), (body.get("seam_color") as Color).to_html(false), (body.get("accent") as Color).to_html(false)]
		for surface in costume.mesh.get_surface_count():
			var base := costume.mesh.surface_get_material(surface)
			var used := costume.get_surface_override_material(surface)
			if used == null:
				used = base
			var what := ""
			if used is BaseMaterial3D:
				var m := used as BaseMaterial3D
				what = "alb=%s" % m.albedo_color.to_html(false)
				if m.emission_enabled:
					what += " em=%s x%.2f" % [m.emission.to_html(false), m.emission_energy_multiplier]
			elif used is ShaderMaterial:
				what = (used as ShaderMaterial).shader.resource_path.get_file()
			line += " %s(%s)" % [base.resource_name if base else "?", what]
		print(line)
