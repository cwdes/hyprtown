extends SceneTree
## The Nordic interiors (scripts/nordic/interiors/README.md), each on its shell as the world places it, driven through
## the Agora server connection's own path (scripts/sidecar_client.gd handle(), the way real messages arrive):
##   - every interior instantiates on its shell at the shell's origin, finds the shell, puts a warm light at each of the
##     shell's Lamp_ markers, has no MultiMesh, stays within its triangle budget, and leaves the way in walkable;
##   - Builder's hall keeps the way in and the loft stair's foot clear, and nothing in it glows or lights for work with
##     no run;
##   - every room lights its shell's glass without a sun's highlight, takes the building's own lights as its fill, and
##     has reflections of its own;
##   - the mail room lights one pigeonhole per message in its bay (up to its cells) and a tray per category that has
##     any, from the mail desk's counts only; dark with no desk, before the inbox is read, or when it is not set up;
##     as last seen and unlit while the server is offline; the sample card only with the offline test model's mailbox;
##   - the lodge's live window shows a SubViewport's picture of Builder's benches and renders only while the viewer
##     is in or near the lodge;
##   - the map table in the Mason's studio (DECISIONS 186) puts a pin where each agent is, lights a home's windows only
##     while the runtime reports its agent at work, and shows a grant piece only while the world shows it;
##   - every interior is furnished with the Blender props (assets/nordic/props/) it is meant to have, merged into a
##     surface per material, a soft light at every lamp and candle among them, colliders for the big furniture; books
##     show the paper atlas; no prop glows of its own in Builder's hall (nothing there suggests work under way), and
##     no prop stands in the mail room's pigeonholes, whose light is the counts' alone.
##   godot --headless --path . --script tests/nordic_interiors_test.gd
const Preview = preload("res://scripts/nordic/interiors/preview.gd")
const Kit = preload("res://scripts/nordic/interiors/interior_kit.gd")
const Wait = preload("res://tests/wait.gd")
const Post = preload("res://scripts/nordic/interiors/correspondent_post.gd")
const WorldMap = preload("res://scripts/nordic/world_map.gd")
const Hall = preload("res://scripts/nordic/interiors/builders_hall.gd")

## Triangles each interior may have. Builder's hall's is 110,000 since its second pass (two full rows of fifteen stocked
## benches, each with its task lamp, and shelving to the ceiling, as 05 is): merged, a few dozen draw calls, about
## 2.5 ms of GPU at 1920 x 1080 in Ultra with a run on show (tools/previews/nordic_interiors_shot.gd's STATS).
## The council hall's is 130,000 since its second pass (DECISIONS 195: seven furnished studies and a hearth lounge
## behind the drum, eleven bookcases with their books among them; measured on its views in tools/bench.gd), 150,000
## since its third (the club: the studies' panelled walls and doorways, club chairs, screens, rugs).
const BUDGET := {"builders_hall": 110000, "correspondent_post": 40000, "lodge": 80000, "genesis_cliff_house": 60000,
	"council_hall": 150000}
## The Blender props each interior must be furnished with (scripts/nordic/interiors/README.md).
const FURNISHED := {
	"lodge": ["sofa", "sofa_dark", "armchair", "lounge_chair", "coffee_table", "rug", "bookshelf", "dining_table",
		"dining_chair", "kitchen_island", "kitchen_counter", "bar_stool", "plant_tree", "plant_floor", "floor_lamp", "table_lamp"],
	"builders_hall": ["shop_stool", "lounge_chair", "armillary", "doric_capital", "material_samples"],
	"correspondent_post": ["sorting_desk", "side_cabinet", "archive_boxes", "paper_stack", "library_ladder", "basket_scrolls"],
	"genesis_cliff_house": ["globe", "armillary", "candelabra", "brass_lamp", "candles", "basket_scrolls", "library_ladder_tall"],
	"council_hall": ["council_table", "council_chair", "council_chair_owner", "council_lamp", "council_lectern",
		"council_tripod", "bookshelf", "brass_lamp", "bench",
		# The studies (DECISIONS 195, tools/blender/props/eras.py): one telling piece from each, and the hearth's lounge.
		"kline", "krater", "specimen_table", "writing_ball", "cafe_chair", "campaign_desk", "map_board", "rolltop_desk",
		"stock_ticker", "chess_table", "slate", "home_computer", "snowboard", "shop_counter", "camp_table", "wax_bench",
		"skis", "sofa_dark",
		# The club round them (round three): the hearth's club chairs and drinks cabinet, the gallery's sconces and
		# screens, the low bookcases and banker's lamps, Grant's humidor, Rockefeller's carafe and Bible.
		"club_chair", "bar_cabinet", "wall_sconce", "club_screen", "low_bookcase", "bankers_lamp", "humidor", "carafe", "bible"],
}
const Props = preload("res://scripts/nordic/props.gd")
## From outside each door to inside its rooms, past the furniture (the ground plane at the first point's height).
const WALKS := {
	"lodge": [Vector3(3.8, -0.04, -9.0), Vector3(3.8, 0.0, -6.5), Vector3(4.2, 0.0, -1.3), Vector3(-4.6, 0.0, -1.25), Vector3(-4.6, 0.0, 3.0)],
	"builders_hall": [Vector3(12.25, -0.03, -6.6), Vector3(12.25, 0.0, -4.2), Vector3(8.0, 0.0, -3.7), Vector3(0.0, 0.0, -3.7), Vector3(-6.5, 0.0, -3.7), Vector3(-11.5, 0.0, -1.5)],
	"correspondent_post": [Vector3(1.66, -0.04, -5.4), Vector3(1.66, 0.0, -3.0), Vector3(2.3, 0.0, -1.0), Vector3(2.3, 0.0, 2.4)],
	"genesis_cliff_house": [Vector3(-6.0, 0.0, 0.65), Vector3(-3.6, 0.0, 0.65), Vector3(-1.5, 0.0, 0.1), Vector3(2.7, 0.0, -0.3)],
	# The council hall: across the stoa, in at the door, round the table, through the east opening to the alcove, then
	# along the drum's back into the gallery to Grant's desk and the hearth (DECISIONS 195).
	"council_hall": [Vector3(0.0, -0.03, -7.0), Vector3(0.0, 0.0, -4.9), Vector3(0.0, 0.0, -3.4), Vector3(3.2, 0.0, -1.3),
		Vector3(4.9, 0.0, 0.0), Vector3(6.7, 0.0, 0.0), Vector3(8.32, 0.0, -3.08), Vector3(6.7, 0.0, 0.3), Vector3(6.0, 0.0, 5.0),
		Vector3(8.0, 0.0, 6.6), Vector3(5.0, 0.0, 7.3), Vector3(3.73, 0.0, 10.3), Vector3(3.73, 0.0, 7.8), Vector3(1.9, 0.0, 7.8),
		Vector3(1.9, 0.0, 9.6), Vector3(0.9, 0.0, 10.9), Vector3(0.0, 0.0, 11.9)],
}

var finished := false

func _initialize() -> void:
	OS.set_environment("AGORA_PORT", "1")
	run.call_deferred()
	watchdog.call_deferred()

func watchdog() -> void:
	await create_timer(200.0).timeout
	if not finished:
		push_error("Nordic interiors test timed out.")
		quit(1)

func run() -> void:
	for building in Preview.BUILDINGS:
		await on_its_shell(building)
	await builders_hall()
	await mail_room()
	await lodge_window()
	await home_base()
	await world_module()
	# The Nordic cast keeps its loaded bodies for copying (scripts/characters/nordic.gd); let them go before quitting.
	load("res://scripts/characters/nordic.gd").release()
	finished = true
	Wait.done(self, "PASS: the Nordic interiors instantiate on their shells with a lamp at every Lamp_ marker, within budget, no MultiMesh, walkable; Builder's hall keeps its way in clear and lights nothing for work with no run; the mail room lights from the mail desk's counts only, honestly dark, stale or sample; the lodge's live window renders only while the viewer is near; the home base (the lodge's private wing) is furnished, lit, within budget and walkable")

func fresh() -> Node3D:
	var stage := Node3D.new()
	root.add_child(stage)
	return stage

func on_its_shell(building: String) -> void:
	var stage_root := fresh()
	var stage := Preview.stage(stage_root, building, {"light": false})
	await process_frame
	var interior: Node3D = stage["interior"]
	var holder: Node3D = stage["holder"]
	assert(interior.get_parent() == holder and interior.transform == Transform3D.IDENTITY, "%s sits at its building's origin." % building)
	var shell := Kit.shell(interior)
	assert(shell != null and shell.name == "Model", "%s finds its shell." % building)
	var markers := shell.find_children("Lamp_*", "Node3D", true, false)
	assert(markers.size() > 0, "%s's shell has Lamp_ markers." % building)
	for marker: Node3D in markers:
		var lit := false
		for light in interior.find_children("RoomLight_*", "Light3D", true, false):
			var offset: Vector3 = (light as Node3D).global_position - marker.global_position
			if Vector2(offset.x, offset.z).length() < 0.3 and absf(offset.y) < 0.6:
				lit = true
		assert(lit, "%s has a warm light at %s." % [building, marker.name])
	assert(interior.find_children("*", "MultiMeshInstance3D", true, false).is_empty(), "%s has no MultiMesh." % building)
	dressed(building, interior, holder, shell)
	assert(interior.triangles > 1000 and interior.triangles < BUDGET[building], "%s has %d triangles, within %d." % [building, interior.triangles, BUDGET[building]])
	print("%s: %d triangles, %d props placed" % [building, interior.triangles, interior.props_used.values().reduce(func(a, b): return a + b, 0)])
	furnished(building, interior)
	var stuck: String = await walk_through(holder, WALKS[building])
	assert(stuck == "", "%s: a player walks in past the furniture; stuck %s." % [building, stuck])
	stage_root.queue_free()
	await process_frame

## The room's own light and glass: the shell's glass takes no sun's highlight, the building's own lights at its Lamp_
## markers (scripts/nordic/buildings.gd's, the preview hangs them as the bake does) are the room's neutral fill, and
## the room has reflections of its own, which give it an indoor ambient only without global illumination.
func dressed(building: String, interior: Node3D, holder: Node3D, shell: Node3D) -> void:
	var panes := 0
	for node in shell.find_children("*", "MeshInstance3D", true, false):
		var instance := node as MeshInstance3D
		for surface in instance.mesh.get_surface_count():
			var material := instance.get_active_material(surface)
			if material != null and material.resource_name == "nordic_glass":
				# The furnished glazing's shader (Kit.glazing()) draws no light's highlight (specular_disabled).
				var glazing := material as ShaderMaterial
				assert(glazing != null and glazing.shader.resource_path == Kit.GLASS_SHADER
					and glazing.shader.code.contains("specular_disabled"), "%s's glass shows no sun's highlight." % building)
				panes += 1
	assert(panes > 0, "%s's shell has glass." % building)
	var fills := holder.get_children().filter(func(n): return String(n.name).begins_with("InteriorLight"))
	assert(not fills.is_empty(), "%s's building has its own lights." % building)
	for light: OmniLight3D in fills:
		if building == "genesis_cliff_house":
			# The world's landmark: its own lights warm and strong, so its window reads from across the islands.
			assert(light.light_color == Kit.WARM and float(light.get_meta("authored_energy")) == interior.LANDMARK_LIGHT,
				"%s takes its building's lights as the landmark's warm light." % building)
			continue
		assert(light.light_color == Kit.NEUTRAL and float(light.get_meta("authored_energy")) < 1.0,
			"%s takes its building's lights as a soft neutral fill." % building)
	var probes := interior.find_children("*", "ReflectionProbe", true, false)
	assert(not probes.is_empty(), "%s has reflections of its own." % building)
	assert(not interior.find_children("WindowFill_*", "SpotLight3D", true, false).is_empty(), "%s has the sky's light in through its glass." % building)

## The props an interior must have, merged (no node per prop), each lamp lit, books on the atlas, nothing glowing where
## only real data may light things.
func furnished(building: String, interior: Node3D) -> void:
	for prop: String in FURNISHED[building]:
		assert(Props.exists(prop), "The prop %s is built (tools/blender/props/build.sh)." % prop)
		assert(interior.props_used.get(prop, 0) > 0, "%s is furnished with a %s." % [building, prop])
	var furniture := interior.get_node("Furniture") as MeshInstance3D
	var names := []
	for surface in furniture.mesh.get_surface_count():
		names.append(furniture.mesh.surface_get_name(surface))
	assert(names.has("nordic_oak") or names.has("nordic_walnut"), "%s's props are merged into a surface per material: %s." % [building, names])
	assert(furniture.mesh.get_surface_count() < 40, "%s's furniture is a few surfaces, not a node per prop." % building)
	assert(interior.find_children("*", "Light3D", true, false).all(func(l): return not String(l.name).begins_with("PropLight") or not l.shadow_enabled),
		"%s's lamp lights cast no shadows." % building)
	var lamps: int = 0
	for prop in ["floor_lamp", "table_lamp", "brass_lamp", "candles", "candelabra", "desk_lamp", "oil_lamp", "kerosene_lamp", "tin_lantern", "bankers_lamp"]:
		lamps += int(interior.props_used.get(prop, 0))
	# Its own lamps' lights (the lodge's private wing, a room of its own under it, has its own: home_base()).
	var lights := interior.find_children("PropLight_*", "OmniLight3D", false, false)
	assert(lights.size() == lamps, "%s: a soft light at each of its %d lamps and candles (%d)." % [building, lamps, lights.size()])
	if names.has("books"):
		var books := furniture.mesh.surface_get_material(names.find("books")) as StandardMaterial3D
		assert(books.albedo_texture != null and books.albedo_texture.resource_path.ends_with("books.jpg"), "%s's books show the book atlas." % building)
	if building == "builders_hall":
		assert(lights.is_empty(), "Builder's hall's props bring no lights of their own.")
		for surface in furniture.mesh.get_surface_count():
			var material := furniture.mesh.surface_get_material(surface) as BaseMaterial3D
			if names[surface].begins_with("nordic_") and material != null:
				assert(not material.emission_enabled, "No prop in Builder's hall glows (%s): nothing suggests work the runtime has not reported." % names[surface])
	if building == "correspondent_post":
		# The pigeonholes (x -3.1..3.1, from the cabinet's top to the wall's top, z 3.22..3.7) hold nothing but what
		# the counts light.
		var cells := AABB(Vector3(-3.1, 1.08, 3.22), Vector3(6.2, 4.62, 0.48))
		for surface in furniture.mesh.get_surface_count():
			if not names[surface].begins_with("nordic_"):
				continue
			for point: Vector3 in furniture.mesh.surface_get_arrays(surface)[Mesh.ARRAY_VERTEX]:
				assert(not cells.has_point(point), "No prop stands in the pigeonholes (%s at %s)." % [names[surface], point])

# ---- Builder's hall ---------------------------------------------------------------------------------------------------

func builders_hall() -> void:
	var stage_root := fresh()
	var stage := Preview.stage(stage_root, "builders_hall", {"light": false})
	var hall: Node3D = stage["interior"]
	var sidecar: Node = stage["sidecar"]
	# Nothing stands in the way in at the door or round the loft stair's foot: no furniture's collider.
	for box: Array in hall.boxes:
		var reach: float = Vector2((box[1] as Vector3).x, (box[1] as Vector3).z).length() * 0.5
		var footprint := Rect2(Vector2(box[0].x, box[0].z) - Vector2(reach, reach), Vector2(reach, reach) * 2.0)
		for clear: Rect2 in [Hall.DOOR_CLEAR, Hall.STAIR_CLEAR]:
			assert(not footprint.intersects(clear), "Furniture at %s stands in %s, kept clear." % [box[0], clear])
	Preview.feed(sidecar, {"type": "ready", "live": false, "model": "", "contractors": []})
	await process_frame
	assert(hall.lit_homes.is_empty(), "No run: nothing in the hall glows or lights for work.")
	stage_root.queue_free()
	await process_frame

# ---- the mail room ----------------------------------------------------------------------------------------------------

func mail_room() -> void:
	var stage_root := fresh()
	var stage := Preview.stage(stage_root, "correspondent_post", {"light": false})
	var post: Node3D = stage["interior"]
	var sidecar: Node = stage["sidecar"]
	await process_frame
	assert(dark(post) and post.stack("important") == 0 and not post.sample_shown(), "No mail desk: the room is dark and empty.")
	Preview.feed(sidecar, {"type": "ready", "live": false, "model": "", "contractors": []})
	Preview.feed(sidecar, Preview.test_mail({}, false, "not_set_up"))
	await process_frame
	assert(dark(post), "Gmail not set up: dark.")
	var unread := Preview.test_mail({"important": 2}, false, "ready")
	unread["status"]["checked_at"] = ""
	Preview.feed(sidecar, unread)
	await process_frame
	assert(dark(post), "Set up but never read: dark (nothing is counted yet).")
	Preview.feed(sidecar, Preview.test_mail({"important": 3, "later": 12, "promotions": 41}))
	await process_frame
	assert(post.lit_cells("important") == 3 and post.lit_cells("later") == 12 and post.lit_cells("promotions") == 41,
		"One lit pigeonhole per message: %d %d %d." % [post.lit_cells("important"), post.lit_cells("later"), post.lit_cells("promotions")])
	assert(post.tray_lit("important") and post.tray_lit("later") and post.tray_lit("promotions"), "Each tray with mail is lit.")
	assert(post.stack("important") == 3 and post.stack("promotions") == Post.STACK_MAX, "The stacks follow the counts, up to a tray's fill.")
	assert(post.sample_shown() and post.sample_card.visible, "The offline test model's mailbox says it is a sample.")
	assert(post.numbers["later"].text == "12", "The tray shows its count.")
	Preview.feed(sidecar, Preview.test_mail({"important": 5, "later": 0, "promotions": 500}, false))
	await process_frame
	var cells: int = post.cells["promotions"].size()
	assert(post.lit_cells("important") == 5 and post.lit_cells("later") == 0 and post.lit_cells("promotions") == cells,
		"Counts change the lit cells; more mail than cells lights them all.")
	assert(not post.tray_lit("later") and post.tray_lit("important"), "An empty tray stays dark.")
	assert(not post.sample_shown() and not post.sample_card.visible, "Real counts carry no sample card.")
	# The server goes away: the client keeps the counts as last seen, with no status (scripts/sidecar_client.gd).
	sidecar.set_state("offline", "Sidecar not running.")
	sidecar.mail["status"] = {"sample": false}
	sidecar.mail_changed.emit(sidecar.mail)
	await process_frame
	assert(dark(post) and post.stack("important") == 5 and post.numbers["important"].visible, "Offline: the stacks as last seen, nothing lit.")
	Preview.feed(sidecar, {"type": "ready", "live": false, "model": "", "contractors": []})
	Preview.feed(sidecar, Preview.test_mail({"important": 1}, false, "off"))
	await process_frame
	assert(dark(post) and post.stack("important") == 0, "The charter's mail.read off: dark and empty.")
	stage_root.queue_free()
	await process_frame

func dark(post: Node3D) -> bool:
	for category in Post.CATEGORIES:
		if post.lit_cells(category) > 0 or post.tray_lit(category):
			return false
	return true

# ---- the home base -----------------------------------------------------------------------------------------------------

## The props the owner's home base (the lodge's private wing, DECISIONS 103) is furnished with.
const HOME_FURNISHED := ["sofa", "coffee_table", "rug", "lounge_chair", "armchair", "record_cabinet", "bar_cabinet",
	"desk", "desk_chair", "desk_lamp", "floor_lamp", "table_lamp", "plant_tree", "plant_floor", "side_table"]
const HOME_BUDGET := 90000   # 70,000 until 2026-10-10: the bronze horse (a 12,000-triangle scan), the globe, rounder amphorae
## From the main room's window corner through the doorway into the living room, past the sofa's end to the media
## wall's door, into the office and round to the desk; then to the reading chair by the glass.
const HOME_WALK := [Vector3(9.0, 0.0, -1.6), Vector3(9.1, 0.0, 1.0), Vector3(9.15, 0.0, 4.3), Vector3(9.25, 0.0, 6.2),
	Vector3(6.2, 0.0, 6.6), Vector3(5.6, 0.0, 7.45), Vector3(7.6, 0.0, 8.2)]

## The home base: furnished with its props (merged), a light at each lamp, its fire, the sky through its glass, a
## reflection probe for each room, within budget, walkable from the main room to the desk; nothing in it glows for work.
func home_base() -> void:
	var stage_root := fresh()
	var stage := Preview.stage(stage_root, "lodge", {"light": false})
	await process_frame
	var lodge: Node3D = stage["interior"]
	var holder: Node3D = stage["holder"]
	var wing: Node3D = lodge.get("wing")
	assert(wing != null and wing.get_parent() == lodge and wing.transform == Transform3D.IDENTITY, "The lodge's private wing is furnished, in the lodge's frame.")
	assert(wing.triangles > 5000 and wing.triangles < HOME_BUDGET, "The home base has %d triangles, within %d." % [wing.triangles, HOME_BUDGET])
	for prop: String in HOME_FURNISHED:
		assert(Props.exists(prop), "The prop %s is built (tools/blender/props/build.sh)." % prop)
		assert(wing.props_used.get(prop, 0) > 0, "The home base is furnished with a %s." % prop)
	var furniture := wing.get_node("Furniture") as MeshInstance3D
	assert(furniture.mesh.get_surface_count() < 40, "Its furniture is a few surfaces, not a node per prop.")
	assert(furniture.visibility_range_end > 40.0, "Its furniture is drawn while it can be seen through the glass, not from across the world.")
	var lamps := 0
	for prop in ["floor_lamp", "table_lamp", "desk_lamp", "candles"]:
		lamps += int(wing.props_used.get(prop, 0))
	var lights := wing.find_children("PropLight_*", "OmniLight3D", false, false)
	assert(lamps >= 4 and lights.size() == lamps, "A soft light at each of its %d lamps and candles (%d)." % [lamps, lights.size()])
	assert(lights.all(func(l): return not l.shadow_enabled), "Its lamp lights cast no shadows.")
	assert(wing.get_node_or_null("FireLight") != null and wing.get_node_or_null("Flames") != null, "The linear fire burns, with its light.")
	var probes := wing.find_children("*", "ReflectionProbe", false, false)
	assert(probes.size() == 2, "A reflection probe for each room: %d." % probes.size())
	assert(wing.find_children("WindowFill_*", "SpotLight3D", false, false).size() >= 4, "The sky's light in through its glass.")
	assert(wing.find_children("*", "SpotLight3D", false, false).filter(func(l): return l.light_color == Kit.BOUNCE).size() >= 2, "Each room's floor bounces the lamps' light (Kit.bounce()).")
	# Nothing glows but the lamps' shades, the fire and the light slots: no prop stands for work (AGENTS.md).
	for surface in furniture.mesh.get_surface_count():
		var material := furniture.mesh.surface_get_material(surface) as BaseMaterial3D
		var surface_name: String = furniture.mesh.surface_get_name(surface)
		if material != null and material.emission_enabled:
			assert(surface_name in ["nordic_shade", "nordic_flame"], "Only lamps glow in the home base (%s)." % surface_name)
	var stuck: String = await walk_through(holder, HOME_WALK)
	assert(stuck == "", "A player walks from the main room into the living room and the office, past the furniture; stuck %s." % stuck)
	stage_root.queue_free()
	await process_frame

# ---- the lodge's live window ------------------------------------------------------------------------------------------

func lodge_window() -> void:
	var stage_root := fresh()
	var stage := Preview.lodge_and_hall(stage_root, {"light": false})
	var lodge: Node3D = stage["interior"]
	var hall: Node3D = stage["hall"]["interior"]
	var camera: Camera3D = stage["camera"]
	await process_frame
	var screen: MeshInstance3D = lodge.screen
	assert(screen != null and screen.name == "WindowScreen" and screen.get_parent().name != lodge.name, "The window shows on the shell's WindowScreen.")
	var picture := screen.material_override as StandardMaterial3D
	assert(picture != null and picture.albedo_texture is ViewportTexture, "The screen shows a viewport's picture.")
	assert(lodge.camera.get_parent() == lodge.view, "Its camera renders into that viewport.")
	assert(lodge.camera.global_transform.origin.distance_to(hall.window_view().origin) < 0.01, "The window watches Builder's benches.")
	assert(await Wait.until(self, func(): return lodge.rendering(), 2.0), "With the viewer in the lodge the window renders.")
	# Live, it draws only while its screen could be on the screen of the eye (scripts/nordic/budget.gd).
	var Budget = load("res://scripts/nordic/budget.gd")
	Budget.eye = camera
	var screen_at: Vector3 = screen.global_position
	camera.look_at(screen_at, Vector3.UP)
	assert(await Wait.until(self, func(): return lodge.view.render_target_update_mode == SubViewport.UPDATE_ALWAYS, 2.0),
		"Facing its screen, the live window draws.")
	camera.look_at(camera.global_position * 2.0 - screen_at, Vector3.UP)
	assert(await Wait.until(self, func(): return lodge.view.render_target_update_mode == SubViewport.UPDATE_DISABLED, 2.0),
		"Turned away from its screen, it does not draw (and keeps its picture).")
	assert(lodge.rendering(), "It is still live.")
	camera.look_at(screen_at, Vector3.UP)
	assert(await Wait.until(self, func(): return lodge.view.render_target_update_mode == SubViewport.UPDATE_ALWAYS, 2.0),
		"Facing it again, it draws again.")
	Budget.eye = null
	camera.global_position = lodge.global_transform * Vector3(60.0, 1.6, 60.0)
	assert(await Wait.until(self, func(): return not lodge.rendering(), 2.0), "With the viewer far away it does not.")
	camera.global_position = lodge.global_transform * Vector3(6.0, 1.6, -11.0)   # on the deck: near
	assert(await Wait.until(self, func(): return lodge.rendering(), 2.0), "Near the lodge (on its deck) it renders again.")
	lodge.viewer = null
	assert(await Wait.until(self, func(): return not lodge.rendering(), 2.0), "With no viewer it does not render.")
	# Pointing it elsewhere: at a node.
	var marker := Node3D.new()
	stage_root.add_child(marker)
	marker.global_position = Vector3(30, 0, 30)
	lodge.watch(marker)
	var forward: Vector3 = -lodge.camera.global_transform.basis.z
	assert(forward.dot((marker.global_position - lodge.camera.global_position).normalized()) > 0.99, "watch(node) looks at the node.")
	stage_root.queue_free()
	await process_frame

# ---- in the world ----------------------------------------------------------------------------------------------------

## scripts/nordic/interiors/interiors.gd furnishes a world laid out as the Nordic world's bake lays it out
## (Environment/Buildings/<Name>/Model), binds the live rooms to the world's connection and points the lodge's window.
func world_module() -> void:
	# A world as scripts/world.gd is to the module: a node with `sidecar` and `player`.
	var stub := GDScript.new()
	stub.source_code = "extends Node3D\nvar sidecar: Node\nvar player: Node3D\n"
	stub.reload()
	var world := Node3D.new()
	world.set_script(stub)
	root.add_child(world)
	var buildings := Node3D.new()
	buildings.name = "Buildings"
	var environment := Node3D.new()
	environment.name = "Environment"
	world.add_child(environment)
	environment.add_child(buildings)
	var places := {"lodge": Vector3.ZERO, "builders_hall": Vector3(-95, 0, 30), "correspondent_post": Vector3(110, 0, -40), "genesis_cliff_house": Vector3(-110, 30, -20)}
	for building: String in places:
		var holder := Node3D.new()
		holder.name = building.to_pascal_case()
		holder.position = places[building]
		holder.rotation.y = 0.4
		buildings.add_child(holder)
		var model: Node3D = load(Preview.SHELL % building).instantiate()
		model.name = "Model"
		holder.add_child(model)
	world.sidecar = load("res://scripts/sidecar_client.gd").new()
	world.sidecar.enabled = false
	world.add_child(world.sidecar)
	world.player = Node3D.new()
	world.add_child(world.player)
	world.player.position = Vector3(4, 0, -10)
	# The bake's map on the hall's table (scripts/nordic/world_map.gd), in miniature: a home's windows and a grant piece;
	# an agent's body for its pin, and the grant piece the world shows or hides.
	var map := Node3D.new()
	map.name = "WorldMap"
	map.position = WorldMap.TABLE_AT
	map.set_meta("places", {"Lodge": Vector3(0.0, 0.08, 0.0)})
	buildings.get_node("BuildersHall").add_child(map)
	for piece in ["Windows_BuildersHall", "Grant_Jetty"]:
		var shown := MeshInstance3D.new()
		shown.name = piece
		shown.mesh = BoxMesh.new()
		map.add_child(shown)
	var grants := Node3D.new()
	grants.name = "Grants"
	environment.add_child(grants)
	var jetty := Node3D.new()
	jetty.name = "Jetty"
	jetty.visible = false
	grants.add_child(jetty)
	var body := Node3D.new()
	environment.add_child(body)
	body.position = Vector3(-33.0, 4.0, -7.0)
	# Who is where (scripts/residents.gd's `residents`), shown to the hall alone: the stub world has no routines.
	var people := GDScript.new()
	people.source_code = "extends Node\nvar residents := {}\n"
	people.reload()
	var crowd := Node.new()
	crowd.set_script(people)
	world.add_child(crowd)
	crowd.residents["builder"] = {"body": body}
	var interiors: Node = load("res://scripts/nordic/interiors/interiors.gd").new()
	world.add_child(interiors)
	interiors.setup(world)
	await process_frame
	for building: String in places:
		var room: Node3D = interiors.rooms.get(building)
		assert(room != null and room.get_parent().name == building.to_pascal_case() and room.transform == Transform3D.IDENTITY,
			"%s is furnished at its building's origin." % building)
	var hall: Node3D = interiors.rooms["builders_hall"]
	hall.residents = crowd
	hall.overlays()
	hall.statuses()
	assert(hall.map == map and hall.lit_homes.is_empty() and map.get_node("Windows_BuildersHall").material_override == null,
		"The map table: no home's windows lit with nothing reported.")
	assert(not map.get_node("Grant_Jetty").visible, "The map shows a grant piece only while the world does.")
	var pin: Node3D = hall.pins.get("builder")
	assert(pin != null and pin.position.distance_to(WorldMap.to_table(body.position)) < 0.001, "A pin where the agent is.")
	Preview.feed(world.sidecar, {"type": "ready", "live": false, "model": "", "contractors": []})
	Preview.feed(world.sidecar, Preview.test_run(2))
	Preview.feed(world.sidecar, Preview.test_mail({"important": 2}))
	await process_frame
	jetty.visible = true
	body.position = Vector3(18.0, 1.6, -36.0)
	hall.overlays()
	hall.statuses()
	assert(hall.lit_homes == ["BuildersHall"] and map.get_node("Windows_BuildersHall").material_override != null,
		"The run reported at work lights the Mason's home on the map, and only it: %s." % [hall.lit_homes])
	assert(map.get_node("Grant_Jetty").visible and pin.position.distance_to(WorldMap.to_table(body.position)) < 0.001,
		"The grant piece shows with the world's; the pin follows the agent.")
	assert(interiors.rooms["correspondent_post"].lit_cells("important") == 2, "The mail room follows the world's mail desk.")
	var lodge: Node3D = interiors.rooms["lodge"]
	assert(lodge.viewer == world.player and lodge.camera.global_transform.origin.distance_to(hall.window_view().origin) < 0.01,
		"The lodge's window watches Builder's benches for the player.")
	assert(await Wait.until(self, func(): return lodge.rendering(), 2.0), "The player on the lodge's deck: the window renders.")
	world.player.position = Vector3(-95, 0, 30)
	assert(await Wait.until(self, func(): return not lodge.rendering(), 2.0), "The player at the hall: it does not.")
	world.queue_free()
	await process_frame

# ---- walking ----------------------------------------------------------------------------------------------------------

## Walks a player-sized capsule (as tests/nordic_buildings_test.gd) through the points on the shell's and the
## furniture's colliders, a ground plane at the first point's height. "" when it got through, else where it stuck.
func walk_through(holder: Node3D, points: Array) -> String:
	var ground := StaticBody3D.new()
	var plane := CollisionShape3D.new()
	plane.shape = WorldBoundaryShape3D.new()
	ground.add_child(plane)
	ground.position.y = (points[0] as Vector3).y - 0.02
	holder.add_child(ground)
	var body := CharacterBody3D.new()
	var capsule := CollisionShape3D.new()
	capsule.shape = CapsuleShape3D.new()
	capsule.shape.radius = 0.3
	capsule.shape.height = 1.8
	capsule.position.y = 0.9
	body.add_child(capsule)
	body.floor_snap_length = 0.3
	body.floor_max_angle = deg_to_rad(46.0)
	holder.add_child(body)
	body.position = points[0] + Vector3(0, 0.05, 0)
	await physics_frame
	for target: Vector3 in points.slice(1):
		# Eight seconds of steps at 4 m/s, counted in steps, not on the clock: a window that stalls while it draws the
		# room the first time steps the physics only a few frames to catch up, and the walk is no further along.
		var steps := 8 * Engine.physics_ticks_per_second
		while true:
			var flat := Vector3(target.x - body.position.x, 0, target.z - body.position.z)
			if flat.length() < 0.25 and absf(body.position.y - target.y) < 0.12:
				break
			steps -= 1
			if steps < 0:
				return "at %s on the way to %s" % [body.position, target]
			var dt := 1.0 / Engine.physics_ticks_per_second
			var horizontal := flat.normalized() * minf(4.0, flat.length() / dt)
			body.velocity = Vector3(horizontal.x, body.velocity.y - 9.8 * dt, horizontal.z)
			if body.is_on_floor():
				body.velocity.y = minf(body.velocity.y, 0.0)
			body.move_and_slide()
			await physics_frame
	body.queue_free()
	ground.queue_free()
	return ""
