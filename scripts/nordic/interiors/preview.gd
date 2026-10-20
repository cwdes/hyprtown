extends RefCounted
## A Nordic interior on its own, for the tests and the renders (scenes/nordic/interiors/previews/, tools/previews/
## nordic_interiors_shot.gd): the building's shell (its .glb with the photographed materials, and the warm
## `InteriorLight_*` scripts/nordic/buildings.gd hangs at its Lamp_ markers) and the interior under one holder, as the
## world places them (Environment/Buildings/<Name>/Model and its interior beside it); the world's own light
## (scripts/nordic/light.gd: its sky, sun, grade and quality presets) over a stand-in outside (dark ground at the shell's
## foot); a camera at a view like the reference's; and a Agora server connection that never connects
## (scripts/sidecar_client.gd with `enabled` false), so a test or a render feeds it the server's own messages through
## handle(), the path real ones take.
##
##   var stage := Preview.stage(parent, "builders_hall")      # {holder, interior, camera, sidecar}
##   Preview.feed(stage["sidecar"], {"type": "ready"})
const BuildingMaterials = preload("res://scripts/nordic/building_materials.gd")
const Buildings = preload("res://scripts/nordic/buildings.gd")
const NordicLight = preload("res://scripts/nordic/light.gd")
const SidecarClient = preload("res://scripts/sidecar_client.gd")

const SHELL := "res://assets/nordic/buildings/%s.glb"
const INTERIOR := "res://scenes/nordic/interiors/%s.tscn"
const BUILDINGS := ["builders_hall", "correspondent_post", "lodge", "genesis_cliff_house", "council_hall"]
## The reference-like views: [eye, target, vertical fov], in the building's frame.
const VIEWS := {
	"builders_hall": [Vector3(13.2, 1.62, 0.15), Vector3(-11.0, 1.05, -0.55), 58.0],       # 05, down the aisle
	"correspondent_post": [Vector3(2.0, 1.5, -2.6), Vector3(-1.3, 2.0, 3.6), 66.0],       # 07, the wall and table
	"lodge": [Vector3(8.4, 1.5, -6.9), Vector3(4.3, 1.35, 0.1), 60.0],                    # the live window
	"genesis_cliff_house": [Vector3(-3.75, 1.62, -0.55), Vector3(2.7, 1.45, 1.3), 66.0],   # through the library
	"council_hall": [Vector3(0.0, 1.65, -4.6), Vector3(0.0, 0.9, 1.5), 70.0],             # the round table from the door
}
## Where the outside ground lies under each building (its stair foot or terrace).
const GROUND := {"builders_hall": -0.67, "correspondent_post": -0.6, "lodge": -0.94, "genesis_cliff_house": -0.05,
	"council_hall": -0.68}

## Builds a stage for `building` under `parent`, the shell at `at`. Options: "quality" ("fast" or "ultra", as
## scripts/nordic/quality.gd's presets: no screen-space or global illumination, or SSAO, SSR and SDFGI), "light" (false for
## none: a stage beside another that already lit the world; else the world's light by name, "overcast" by default, or
## "dusk").
static func stage(parent: Node, building: String, options := {}) -> Dictionary:
	var holder := Node3D.new()
	holder.name = building.to_pascal_case()
	holder.position = options.get("at", Vector3.ZERO)
	parent.add_child(holder)
	if ResourceLoader.exists(SHELL % building):
		var model: Node3D = load(SHELL % building).instantiate()
		model.name = "Model"
		holder.add_child(model)
		BuildingMaterials.apply(model)
		# The world's warm lights at the shell's Lamp_ markers (the windows' glow from afar), as the bake hangs them.
		Buildings._interior_lights(holder, model)
	var interior: Node3D = load(INTERIOR % building).instantiate()
	interior.name = "Interior"
	holder.add_child(interior)
	var sidecar: Node = options.get("sidecar")
	if sidecar == null:
		sidecar = SidecarClient.new()
		sidecar.name = "Sidecar"
		sidecar.enabled = false
		parent.add_child(sidecar)
	if interior.has_method("bind"):
		interior.bind(sidecar)
	var lit = options.get("light", true)
	if not (lit is bool and lit == false):
		light(parent, str(options.get("quality", "fast")), lit if lit is String else NordicLight.DEFAULT_LIGHT)
		ground(parent, holder.position.y + GROUND.get(building, -0.5))
	var view: Array = VIEWS[building]
	var camera := Camera3D.new()
	camera.name = "View"
	var eye: Vector3 = holder.transform * (view[0] as Vector3)
	var target: Vector3 = holder.transform * (view[1] as Vector3)
	camera.position = eye
	camera.basis = Basis.looking_at(target - eye, Vector3.UP)
	camera.fov = view[2]
	camera.near = 0.05
	camera.far = 2000.0
	parent.add_child(camera)
	return {"holder": holder, "interior": interior, "camera": camera, "sidecar": sidecar}

## The lodge with Builder's hall standing off across the water (where the world has it, roughly), both on one
## connection, the lodge's window watching the hall's benches and the camera as the viewer near the lodge.
static func lodge_and_hall(parent: Node, options := {}) -> Dictionary:
	var lodge := stage(parent, "lodge", options)
	var hall_options := options.duplicate()
	hall_options["sidecar"] = lodge["sidecar"]
	hall_options["light"] = false
	hall_options["at"] = Vector3(-95.0, 0.0, 30.0)
	var hall := stage(parent, "builders_hall", hall_options)
	hall["camera"].queue_free()
	var lit = options.get("light", true)
	if not (lit is bool and lit == false):
		# The hall's lamps and windows at the light's shares too.
		NordicLight.set_light(parent, lit if lit is String else NordicLight.DEFAULT_LIGHT, {}, {"quality": str(options.get("quality", "fast"))})
	lodge["interior"].watch(hall["interior"])
	lodge["interior"].viewer = lodge["camera"]
	lodge["hall"] = hall
	return lodge

## A run as the Agora server reports it (sidecar/agora_sidecar/runs.py apply()): Builder's, with `helpers` helpers at
## benches 0, 1, 2 in the given states. For tests and the renders labelled as a test feed; never shown as real.
static func test_run(helpers: int, status := "running", states: Array = ["working", "thinking", "working"], run_id := "run-test-feed") -> Dictionary:
	var labels := ["Architect", "Mason", "Reviewer"]
	var list := []
	for index in helpers:
		list.append({"id": "h%d" % (index + 1), "role": labels[index % 3].to_lower(), "label": labels[index % 3],
			"bench": index % 3, "state": states[index % states.size()], "detail": ""})
	return {"type": "run", "id": run_id, "contractor_id": "builder", "title": "Test feed", "source": "test",
		"status": status, "started_at": "2026-10-06T19:00:00+00:00", "finished_at": null, "lead_state": "overseeing",
		"lead_detail": "", "helpers": list, "artifacts": [], "seq": 1, "updated_at": "2026-10-06T19:00:01+00:00"}

## The mail desk's report (sidecar/agora_sidecar/mail.py snapshot()) with these counts; `sample` as the offline test
## model's made-up mailbox says.
static func test_mail(counts: Dictionary, sample := true, state := "ready") -> Dictionary:
	var tally := {"important": 0, "later": 0, "promotions": 0, "unsorted": 0}
	tally.merge(counts, true)
	return {"type": "mail", "status": {"state": state, "address": "you@example.com" if sample else "owner@gmail.com",
		"sample": sample, "checked_at": "2026-10-06T19:00:00+00:00" if state == "ready" else "", "every_minutes": 15},
		"window_days": 7, "counts": tally, "important": [], "lists": [], "promotions_in_inbox": 0,
		"tidy": {"pending": "", "last": {}}, "spend_today": {"usd": 0.0, "calls": 0, "model": ""}}

## Gives the server's message to the connection as if it had arrived (scripts/sidecar_client.gd handle()).
static func feed(sidecar: Node, message: Dictionary) -> void:
	sidecar.handle(JSON.stringify(message))

## The world's own light (scripts/nordic/light.gd: `light` is one of its LIGHTS, "overcast" as the game opens), at
## `quality` (its sky, sun, grade and the quality preset's screen-space passes and global illumination, the viewport's
## anti-aliasing and scale among them), and the lamps' and windows' shares of their energy as the world sets them.
static func light(parent: Node3D, quality: String, light_name := NordicLight.DEFAULT_LIGHT) -> void:
	NordicLight.apply(parent, {"quality": quality, "light": light_name})
	NordicLight.set_light(parent, light_name, {}, {"quality": quality})
	NordicLight.set_quality(parent, {"quality": quality}, light_name)

## The outside, stood in for: dark wet ground under the building, out to the horizon.
static func ground(parent: Node, y: float) -> void:
	var plane := MeshInstance3D.new()
	plane.name = "Ground"
	var mesh := PlaneMesh.new()
	mesh.size = Vector2(1200, 1200)
	plane.mesh = mesh
	plane.position = Vector3(0, y, 0)
	var rock := StandardMaterial3D.new()
	rock.albedo_color = Color(0.14, 0.15, 0.15)
	rock.roughness = 0.55
	plane.material_override = rock
	parent.add_child(plane)
