extends SceneTree
const Levels = preload("res://scripts/charter_levels.gd")  # the file's levels as the modes the server sends
## CPU/state smoke checks only. These do not certify GPU glass, screenshots or accessibility.
const Tokens = preload("res://scripts/ui/tokens.gd")
const Fonts = preload("res://scripts/ui/fonts.gd")
const Markdown = preload("res://scripts/ui/markdown.gd")
const Records = preload("res://scripts/ui/records.gd")
const Settings = preload("res://scripts/ui/settings.gd")
const Motion = preload("res://scripts/ui/motion.gd")
const Wait = preload("res://tests/wait.gd")
var finished := false

func _initialize() -> void:
	# Hermetic: never talk to a sidecar the developer happens to be running.
	OS.set_environment("AGORA_PORT", "1")
	run.call_deferred()
	watchdog.call_deferred()

func watchdog() -> void:
	await create_timer(180.0).timeout
	if not finished:
		push_error("Smoke test timed out after an assertion or unfinished scene transition.")
		quit(1)

func run() -> void:
	assert(ResourceLoader.exists("res://scenes/nordic_environment.scn"), "Bake the world first (tools/run_tests.sh bakes it).")
	var scene: Node3D = load("res://scenes/nordic.tscn").instantiate()
	var environment: Node3D = scene.get_node("Environment")
	# Inspect before _ready: geometry and contractor IDs must really be saved.
	assert(environment.find_children("*", "MeshInstance3D", true, true).size() > 0, "The editor-visible environment has no saved meshes.")
	assert(environment.get_node("Sun") is DirectionalLight3D)
	assert(environment.get_node("Atmosphere") is WorldEnvironment)
	root.add_child(scene)
	await process_frame
	assert(scene.seed["schema_version"] == 3)
	assert(scene.destinations.size() == scene.seed["places"].size() and scene.destinations.size() > 3)
	assert(scene.get_node("Environment") == environment)
	for body in scene.bodies.values():
		assert(body.skeleton != null or body.kind == "helper", "Contractor bodies assemble from their models at runtime.")
	assert(scene.find_children("*", "WorldEnvironment", true, false).size() == 1)
	# One shadow-casting sun. Halls add unshadowed fill lights that only touch their own render layer.
	var suns := scene.find_children("*", "DirectionalLight3D", true, false).filter(func(light): return light.shadow_enabled)
	assert(suns.size() == 1 and suns[0].name == "Sun", "Expected exactly one shadow-casting sun.")
	check_quality(scene)
	var ids := {}
	for record in scene.seed["contractors"]:
		assert(not ids.has(record["id"]))
		ids[record["id"]] = true
		if record.has("appears"):
			# The Analyst joins with the charter (DECISIONS 148): never baked; offline, nothing names it yet.
			assert(not scene.bodies.has(record["id"]))
			continue
		assert(scene.seed["places"].any(func(place): return place["id"] == record["home_place_id"]))
		var saved_body: Node3D = environment.get_node("Places/" + record["home_place_id"] + "/" + record["id"])
		assert(saved_body.contractor_id == record["id"], "A contractor's stable ID was lost during baking.")
		assert(scene.bodies[record["id"]] == saved_body)
	for index in scene.destinations.size():
		var place: Dictionary = scene.seed["places"][index]
		var destination: Node3D = scene.destinations[index]
		assert(destination.name == place["id"])
		assert(destination.get_node("Arrival") is Marker3D)
		scene.teleport(index)
		# At the Arrival, or a few steps on toward whoever lives there (world.gd landing()).
		assert(scene.player.global_position.distance_to(destination.get_node("Arrival").global_position) < 8.0)
	var position_before_invalid_teleport: Vector3 = scene.player.position
	scene.teleport(-1)
	scene.teleport(99)
	assert(scene.player.position == position_before_invalid_teleport)
	var original_sun_color: Color = scene.get_sun().light_color
	scene.ui.show_contractor("builder")
	scene.ui.finish_transitions()
	assert(scene.player.panel_open)
	assert(scene.ui.modal.visible)
	assert(scene.ui.panel_placement == "dock")
	scene.ui.show_review()
	scene.ui.finish_transitions()
	assert(scene.ui.panel_placement == "dock")
	var compact_size: Vector2 = scene.ui.modal.size
	scene.ui.toggle_focus()
	assert(scene.ui.expanded)
	assert(scene.ui.modal.size.x > compact_size.x)
	scene.ui.toggle_focus()
	assert(not scene.ui.expanded)
	# Escape must escape a read-only CodeEdit as well as an unfocused world.
	var diff: CodeEdit = scene.ui.content.get_node("SampleDiff")
	assert(not diff.editable)
	await process_frame
	diff.grab_focus()
	assert(root.gui_get_focus_owner() == diff)
	assert(scene.player.keyboard_is_busy())
	var escape := InputEventKey.new()
	escape.keycode = KEY_ESCAPE
	escape.pressed = true
	scene.player._input(escape)
	scene.ui.finish_transitions()
	assert(not scene.player.panel_open)
	assert(not scene.ui.modal.visible)
	assert(root.gui_get_focus_owner() == null)
	scene.ui.show_review()
	scene.ui.preview_light()
	assert(not scene.player.panel_open)
	assert(scene.get_sun().light_color == Color("ffdda8"))
	scene.ui.restore_light()
	assert(scene.get_sun().light_color == original_sun_color,
		"Restore must use the authored light, not a hardcoded former color.")
	scene.ui.show_directory()
	scene.ui.finish_transitions()
	assert(scene.ui.modal.visible)
	check_glass_state(scene)
	check_design_system(scene)
	scene.ui.set_photo_mode(true)
	assert(not scene.player.panel_open)
	assert(not scene.ui.modal.visible)
	for control in scene.ui.chrome:
		assert(not control.visible)
	for surface in scene.ui.surfaces:
		assert(not surface.visible)
	scene.ui.set_photo_mode(false)
	for control in scene.ui.chrome:
		assert(control.visible)
	scene.ui.show_directory()
	scene.ui.close_panel()
	scene.ui.finish_transitions()
	assert(not scene.ui.modal.visible)
	assert(not scene.player.panel_open)
	await check_responsive_layout(scene)
	check_charter_and_approvals(scene)
	await check_runs(scene)
	check_tasks(scene)
	await check_shell(scene)
	await check_polish(scene)
	finished = true
	print("NOTE: headless checks do not validate GPU blur, visual quality, frame rate or native fullscreen.")
	scene.queue_free()
	await process_frame
	Wait.done(self, "PASS: saved environment and IDs, runtime binding, teleport, directory, review, focus/Escape, light restore, photo mode, glass state, design system, responsive panel bounds, the window shell, charter/approvals UI, runtime contractor spawning, a run's Work card, and task approvals, the 2D diff reader and merge state")

## The graphics a machine starts in: Ultra only on a desktop card that runs it, never on a laptop's or without one.
## The polish pass: Esc steps out of Expand before it closes; keyboard rings sit inside their controls (a scroll clips
## what lies outside it), dark on an accent fill; a segmented control's selection follows its buttons however they
## were pressed; the Motion setting is followed; every header has one height; places are said by the world's names.
func check_polish(scene: Node3D) -> void:
	var ui: CanvasLayer = scene.ui
	ui.show_directory()
	ui.finish_transitions()
	if ui.expanded:
		ui.toggle_focus()
	ui.toggle_focus()
	ui.finish_transitions()
	assert(ui.expanded and ui.shell.close_button.tooltip_text == "Close", "Expanded, Esc belongs to Compact.")
	var escape := InputEventKey.new()
	escape.keycode = KEY_ESCAPE
	escape.pressed = true
	scene.player._input(escape)
	ui.finish_transitions()
	assert(not ui.expanded and ui.modal.visible, "Esc compacts an expanded window first.")
	assert(ui.shell.close_button.tooltip_text == "Close · Esc")
	var directory_header: float = ui.shell.header.size.y
	ui.show_contractor("genesis")
	ui.finish_transitions()
	await process_frame
	assert(is_equal_approx(ui.shell.header.size.y, directory_header), "A name beside its avatar and a title over its subtitle take one height: %s, %s" % [ui.shell.header.size.y, directory_header])
	scene.player._input(escape)
	ui.finish_transitions()
	assert(not ui.modal.visible, "Then Esc closes it.")
	var theme: Theme = ui.root.theme
	for type in ["Row", "Button", "Small", "Segment", "IconButton", "LineEdit"]:
		var ring := theme.get_stylebox("focus", type) as StyleBoxFlat
		assert(ring.expand_margin_left == 0.0 and ring.border_width_left == 2 and not ring.draw_center, "%s's ring sits inside it." % type)
	assert((theme.get_stylebox("focus", "Primary") as StyleBoxFlat).border_color.is_equal_approx(Color(Tokens.ACCENT_INK, 0.85)),
		"On the accent the ring is the accent's ink.")
	var places: HBoxContainer = ui.hud.places
	var slider = places.get_parent().get_node("SegmentSlider")
	# The bar's own clock marks where the player stands every so often (chrome.gd update_place()): held while this
	# checks the slider, so it can't move the selection between the setting and the looking on a slow frame.
	ui.hud.place_clock = INF
	ui.hud.set_selected_place(1)
	await Wait.until(self, func(): return slider.selected == places.get_child(1) and slider.rect.size.x > 0.0)
	assert(slider.selected == places.get_child(1) and slider.rect.size.x > 0.0, "The selection slides to the place you are at.")
	ui.hud.set_selected_place(-1)
	await Wait.until(self, func(): return slider.selected == null)
	assert(slider.selected == null, "Nowhere in reach: nothing selected.")
	ui.hud.place_clock = 0.0
	Settings.set_reduced_motion(true)
	assert(Motion.reduced(), "The ? sheet's Motion setting reduces motion.")
	Settings.set_reduced_motion(false)
	assert(not Motion.reduced())
	Settings.config().erase_section_key("view", "motion")
	assert(Records.home_phrase(scene, "genesis") == "the cliff house", "Places are said by the world's own names.")

func check_quality(scene: Node3D) -> void:
	var Quality = load("res://scripts/nordic/quality.gd")
	for adapter in ["AMD Radeon RX 9070 XT (RADV GFX1201)", "AMD Radeon RX 7900 XTX", "NVIDIA GeForce RTX 4070 SUPER",
			"NVIDIA GeForce RTX 3080", "Intel(R) Arc(TM) B580 Graphics"]:
		assert(Quality.ultra_adapter(adapter), adapter + " runs Ultra.")
	for adapter in ["AMD Radeon RX 7600M XT", "NVIDIA GeForce RTX 4080 Laptop GPU", "NVIDIA GeForce GTX 1060 6GB", "AMD Radeon RX 6600",
			"AMD Radeon 780M Graphics (RADV PHOENIX)", "Intel(R) Arc(TM) Graphics", "Apple M2", "llvmpipe (LLVM 17.0.6, 256 bits)", ""]:
		assert(not Quality.ultra_adapter(adapter), adapter + " runs Fast.")
	# Switching levels sets everything again, so every level names every key.
	for level in Quality.QUALITIES:
		for key in Quality.PRESETS["fast"]:
			assert(Quality.PRESETS[level].has(key), "%s sets %s" % [level, key])
	if not Quality.QUALITIES.has(OS.get_environment("AGORA_QUALITY")):
		assert(Quality.default_quality() == "fast" and scene.quality == "fast", "A headless run has no graphics card: Fast.")

func check_glass_state(scene: Node3D) -> void:
	var ui: CanvasLayer = scene.ui
	assert(ui.find_children("*", "BackBufferCopy", true, false).size() == 1,
		"Glass should sample one backdrop rather than copy recursively for each panel.")
	assert(not ui.surfaces.is_empty())
	for reduced in [true, false]:
		ui.set_reduced_transparency(reduced)
		assert(ui.reduced_transparency == reduced)
		for surface in ui.surfaces:
			assert(surface.material is ShaderMaterial)
			assert(surface.material.get_shader_parameter("reduced_transparency") == reduced)
			assert(surface.material.get_shader_parameter("surface_size") == surface.size)

## The design system is wired in: named text styles at the token sizes, SF from the system, readers opaque
## whether or not they can be edited, markdown that can't inject tags, and one canvas px per point.
func check_design_system(scene: Node3D) -> void:
	var ui: CanvasLayer = scene.ui
	var theme: Theme = ui.root.theme
	for style in Tokens.TYPE:
		var type := Tokens.variation(style)
		assert(theme.get_type_variation_base(type) == "Label", "The theme lacks the text style " + style)
		assert(theme.get_font_size("font_size", type) == Tokens.TYPE[style][0], "Wrong size for the text style " + style)
	var reader := CodeEdit.new()
	reader.editable = false
	ui.root.add_child(reader)
	var read_only := reader.get_theme_stylebox("read_only") as StyleBoxFlat
	assert(read_only != null and read_only.bg_color.a == 1.0, "A read-only reader must be opaque.")
	assert(read_only == reader.get_theme_stylebox("normal"), "A reader looks the same whether or not it is editable.")
	assert(reader.get_theme_color("font_readonly_color").a >= 0.92, "Read-only text stays readable.")
	reader.free()
	var body := Fonts.style("Body")
	assert(body is FontVariation and (body as FontVariation).base_font is FontFile, "Text uses the embedded face.")
	assert(((body as FontVariation).base_font as FontFile).font_name == Fonts.FAMILY, "Text is set in the project's typeface (scripts/typeface.gd).")
	assert(Fonts.mono() is FontFile and Fonts.mono().font_name == "IBM Plex Mono", "Code is set in IBM Plex Mono.")
	assert(Fonts.FAMILY == "Chakra Petch", "The interface shares the project's typeface.")
	for style in Tokens.TYPE:
		assert(Tokens.TYPE[style][0] >= Tokens.MIN_TEXT_SIZE, "No text below the minimum size: " + style)
		var spec: Array = Tokens.TYPE[style]
		var height: float = Fonts.style(style).get_height(spec[0]) + Fonts.line_spacing(style)
		assert(absf(height - spec[2]) <= 1.0, "%s keeps its %d pt line: %s" % [style, spec[2], height])
	for example in [["**Cause:** x", "[b]Cause:[/b] x"], ["`a[0]`", "[code]a[lb]0][/code]"], ["docs/BUILDER_LOG.md", "docs/BUILDER_LOG.md"],
			["a * b * c", "a * b * c"], ["[offline test model] X", "[lb]offline test model] X"]]:
		assert(Markdown.to_bbcode(example[0]) == example[1], "Markdown %s gave %s" % [example[0], Markdown.to_bbcode(example[0])])
	assert(root.content_scale_factor == DisplayServer.screen_get_scale(), "The interface draws one canvas px per point.")

## The window: its header never scrolls, every page opens at its top, a "fill" page does not scroll as a
## whole, a docked window sits at the right edge and keeps the middle of the world clear, its ornament moves
## aside where it fits, an expanded one keeps to the bands, at the supported sizes, and a finished opening
## leaves the glass fully formed.
func check_shell(scene: Node3D) -> void:
	var ui = scene.ui
	var header: Control = ui.modal.find_child("PanelHeader", true, false)
	assert(header != null and not ui.scroll.is_ancestor_of(header), "The window's header must stay outside the scroll.")
	root.content_scale_size = Vector2i.ZERO
	root.size = Vector2i(1100, 700)
	await process_frame
	ui.show_charter()
	ui.finish_transitions()
	await process_frame
	ui.scroll.scroll_vertical = 400
	ui.show_about()
	assert(ui.scroll.scroll_vertical == 0, "A page must open at its top, not where the last one was scrolled.")
	ui.shell.begin("Fill", {"layout": "fill"})
	assert(ui.scroll.vertical_scroll_mode == ScrollContainer.SCROLL_MODE_DISABLED, "A fill page scrolls its own parts.")
	ui.shell.begin("Scroll")
	assert(ui.scroll.vertical_scroll_mode == ScrollContainer.SCROLL_MODE_AUTO)
	for size in [Vector2i(1100, 700), Vector2i(1440, 900), Vector2i(1920, 1200)]:
		root.size = size
		await process_frame
		for page in ["chat", "about", "controls", "change"]:
			for expanded in [false, true]:
				if page == "chat":
					ui.show_contractor("builder")
				elif page == "about":
					ui.show_about()
				elif page == "controls":
					ui.show_controls()
				else:
					ui.shell.begin("A change", {"placement": "wide", "layout": "fill", "wide": true})
				if ui.expanded != expanded:
					ui.toggle_focus()
				ui.finish_transitions()
				await process_frame
				var rect: Rect2 = ui.modal.get_global_rect()
				var ornament: Rect2 = ui.hud.ornament.get_global_rect()
				var where := "%s%s at %s" % [page, " expanded" if expanded else "", size]
				assert(not rect.grow(11.5).intersects(ornament), "The window keeps 12 clear of the ornament: " + where)
				assert(Rect2(Vector2.ZERO, Vector2(size)).encloses(ornament), "The ornament stays on screen: " + where)
				if expanded:
					assert(rect.position.y >= 64.0 - 0.5 and rect.end.y <= size.y - 92 + 0.5, "Expanded, the window keeps to the bands: " + where)
					assert(absf(ornament.get_center().x - size.x * 0.5) <= 1.0, "Expanded, the ornament is centred: " + where)
					continue
				assert(absf(rect.end.x - (size.x - 24)) <= 1.0 and absf(rect.position.y - 20.0) <= 0.5, "Docked at the right, 24 in and 20 down: " + where)
				assert(rect.position.x >= 24.0 + 360.0 - 0.5, "The world keeps at least 360 beside the window: " + where)
				if page != "change" and size.x >= 1440:
					assert(rect.position.x >= size.x * 0.55, "A docked page leaves the middle of the world clear: " + where)
					assert(ornament.end.x <= rect.position.x - 24.0 + 0.5, "The ornament moves aside, into the world: " + where)
					if page == "chat":
						assert(rect.end.y >= size.y - 20.5, "Beside the moved ornament a fill page runs the full height: " + where)
		if ui.expanded:
			ui.toggle_focus()
	# Every page fits the narrowest docked window: nothing is wider than the body, so nothing is cut off at its edge.
	root.size = Vector2i(1100, 700)
	await process_frame
	for page in ["about", "controls", "directory", "charter", "org", "permissions", "board", "council", "approvals", "since", "chat", "work",
			"profile", "mail"]:
		if page in ["chat", "work", "profile"]:
			ui.show_contractor("builder", page)
		elif page == "mail":
			ui.show_contractor("correspondent", page)
		else:
			ui.call("show_" + page)
		ui.finish_transitions()
		await process_frame
		await process_frame
		var body: float = ui.scroll.size.x
		assert(ui.content.get_combined_minimum_size().x <= body + 0.5,
			"%s is wider (%s) than the docked window's body (%s)" % [page, ui.content.get_combined_minimum_size().x, body])
	# Dragging the left edge resizes the docked window, within its limits; a double-click forgets the width.
	root.size = Vector2i(1440, 900)
	await process_frame
	ui.show_contractor("builder")
	ui.finish_transitions()
	var before: float = ui.modal.size.x
	ui.shell.resize_to(before + 120.0)
	assert(is_equal_approx(ui.modal.size.x, before + 120.0) and absf(ui.modal.get_global_rect().end.x - (1440 - 24)) <= 1.0, "Dragging widens the window from its left edge.")
	ui.shell.resize_to(5000.0)
	assert(ui.modal.get_global_rect().position.x >= 24.0 + 360.0 - 0.5, "Resizing never squeezes the world below 360.")
	ui.shell.resize_to(10.0)
	assert(ui.modal.size.x >= 400.0 - 0.5, "Nor the window below 400.")
	ui.shell.widths.erase("dock")
	ui.shell.layout_now()
	assert(is_equal_approx(ui.modal.size.x, before))
	assert(ui.shell.handle.visible, "A docked window can be resized.")
	ui.toggle_focus()
	assert(not ui.shell.handle.visible, "An expanded one cannot.")
	ui.toggle_focus()
	ui.close_panel(false)
	assert(is_equal_approx(ui.hud.ornament.get_global_rect().get_center().x, 720.0), "With no window the ornament is centred again.")
	ui.close_panel(false)
	ui.show_directory()
	ui.finish_transitions()
	var glass: ColorRect = ui.root.get_node("InspectionPanelGlass")
	assert(glass.material.get_shader_parameter("materialize") == 1.0, "Finishing the opening leaves the glass fully formed.")
	ui.close_panel(false)

func check_responsive_layout(scene: Node3D) -> void:
	# Use exact logical sizes in the headless window; do not confuse Retina pixels with UI units.
	root.content_scale_size = Vector2i.ZERO
	for size in [Vector2i(1100, 700), Vector2i(1920, 1200)]:
		root.size = size
		await process_frame
		await process_frame
		var viewport_rect := root.get_visible_rect()
		assert(viewport_rect.size.is_equal_approx(Vector2(size)), "Responsive test did not reach its requested logical size.")
		for control in scene.ui.chrome:
			assert(viewport_rect.encloses(control.get_global_rect()),
				"Navigation chrome extends outside its viewport at " + str(size))
		for panel in ["directory", "chat", "review", "controls"]:
			if panel == "directory":
				scene.ui.show_directory()
			elif panel == "chat":
				scene.ui.show_contractor("builder")
			elif panel == "controls":
				scene.ui.show_controls()
			else:
				scene.ui.show_review()
			scene.ui.finish_transitions()
			await process_frame
			assert(viewport_rect.encloses(scene.ui.modal.get_global_rect()),
				"Compact panel extends outside its viewport at " + str(size))
			# The bottom ornament stays usable beside every window: no window reaches within 12 of it.
			assert(not scene.ui.modal.get_global_rect().grow(11.5).intersects(scene.ui.hud.ornament.get_global_rect()),
				"The docked %s panel covers the ornament at %s" % [panel, size])
			scene.ui.toggle_focus()
			scene.ui.finish_transitions()
			await process_frame
			assert(viewport_rect.encloses(scene.ui.modal.get_global_rect()),
				"Focused panel extends outside its viewport at " + str(size))
			assert(not scene.ui.modal.get_global_rect().grow(11.5).intersects(scene.ui.hud.ornament.get_global_rect()),
				"The expanded %s panel covers the ornament at %s" % [panel, size])
			scene.ui.toggle_focus()
			scene.ui.finish_transitions()
		scene.ui.close_panel(false)

## Every text a control shows: Labels as written, RichTextLabels without their markup.
func labels_in(control: Node) -> Array:
	var texts := control.find_children("*", "Label", true, false).map(func(label): return label.text)
	texts.append_array(control.find_children("*", "RichTextLabel", true, false).map(func(label): return label.get_parsed_text()))
	return texts

## Feeds the world the messages a sidecar sends, with its socket paused, and checks every
## surface that draws them. The Python tests cover the sidecar; conversation_test.gd covers both.
func check_charter_and_approvals(scene: Node3D) -> void:
	var ui = scene.ui
	var environment: Node3D = scene.get_node("Environment")
	for slot in environment.get_node("Court/Commons").get_children():
		assert(slot.get_node("Stand") is Marker3D)
	# Offline: honest empty states instead of stale or invented data.
	ui.show_charter()
	assert(labels_in(ui.content).any(func(text): return text.to_lower() == "not connected"))
	ui.show_approvals()
	assert(labels_in(ui.content).any(func(text): return text.to_lower() == "not connected"))
	# Now the sidecar's own shapes, built from the real charter file.
	scene.sidecar.set_process(false)
	var policy: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://data/charter.json"))
	# Every grant in the real charter is built now; one that isn't must still read as not built (a test fixture).
	policy["capabilities"].append({"id": "calendar.read", "label": "Read your calendar", "summary": "A test fixture: not built.", "status": "planned"})
	policy["grants"]["correspondent"]["calendar.read"] = "ask"
	var records: Array = []
	for record in scene.seed["contractors"]:
		if not policy["grants"].has(record["id"]):
			continue  # not in the charter: the server leaves it out too
		records.append({"id": record["id"], "name": record["name"], "role": record["role"], "description": record["description"],
			"accent": record["accent"], "home_place_id": record["home_place_id"], "origin": "seed", "style": record["style"],
			"slot": -1, "created_by": null, "approved_at": null, "grants": Levels.modes(policy["grants"][record["id"]], policy["capabilities"])})
	records.append({"id": "coach", "name": "Coach", "role": "Fitness planning", "description": "Plans workouts.",
		"accent": "b98f73", "home_place_id": "commons", "origin": "created", "style": "", "slot": 0,
		"created_by": "genesis", "approved_at": "2026-09-28T20:00:00+00:00", "grants": {"memory.notebook": "allow"}})
	scene.sidecar.handle(JSON.stringify({"type": "ready", "live": false, "model": "offline-test", "contractors": []}))
	scene.sidecar.handle(JSON.stringify({"type": "charter", "capabilities": policy["capabilities"],
		"delegation": policy["delegation"], "contractors": records}))
	assert(scene.bodies.has("coach"), "An approved contractor must appear in the world.")
	assert(scene.bodies["coach"].get_parent() == environment.get_node("Court/Commons/Slot0/Stand"))
	assert(scene.contractor_records().size() == 5, "Genesis, Builder, the Mailman, the Analyst and Coach")
	var pending := {"id": "apr_1", "kind": "contractor.create", "requested_by": "genesis", "requested_at": "2026-09-28T21:00:00+00:00",
		"status": "pending", "summary": "Create Scout, Trail planning", "payload": {"id": "scout", "name": "Scout", "role": "Trail planning",
		"description": "Plans hikes.", "persona": "You are careful.", "reason": "The user hikes.", "capabilities": ["memory.notebook"]}}
	# Announced with a toast only while Work is not already open (scripts/ui/chrome.gd on_approvals).
	ui.close_panel(false)
	scene.sidecar.handle(JSON.stringify({"type": "approvals", "pending": 1, "items": [pending]}))
	assert(ui.approvals_button.text == "Work · 1")
	assert(ui.last_toast.contains("Genesis is asking for your approval"))
	# A request that replaces it (the same thing asked again) gets no toast of its own (DECISIONS 259).
	ui.last_toast = ""
	var again := pending.duplicate(true)
	again["id"] = "apr_2"
	again["payload"]["replaces"] = "apr_1"
	scene.sidecar.handle(JSON.stringify({"type": "approvals", "pending": 1, "items": [again]}))
	assert(ui.last_toast == "", "No second toast for the same thing asked again.")
	scene.sidecar.handle(JSON.stringify({"type": "approvals", "pending": 1, "items": [pending]}))
	ui.show_approvals()
	assert(ui.content.find_child("Approve", true, false) is Button)
	assert(labels_in(ui.content).has("Scout — Trail planning"))
	ui.show_charter()
	var charter_text := " ".join(labels_in(ui.content))
	assert(charter_text.contains("Genesis · asks you first"))
	assert(charter_text.contains("Not built yet"))
	assert(charter_text.contains("Coach — drafted by Genesis"))
	ui.show_contractor("builder")
	var chips := " ".join(labels_in(ui.content))
	assert(chips.contains("Sends changes to GitHub · asks you first"))  # world.change acts on its own since DECISIONS 168
	assert(not chips.contains("Drafts new helpers"), "Builder must not appear to hold a capability it lacks.")
	ui.show_contractor("coach")
	assert(" ".join(labels_in(ui.content)).contains("Drafted by Genesis"))
	ui.show_directory()
	assert(labels_in(ui.content).has("Coach"))
	ui.close_panel(false)

## Real tasks: two approvals (start with a budget, merge an exact commit), a readable 2D diff,
## and a Work card that shows cost, branch and where the change stands.
func check_tasks(scene: Node3D) -> void:
	var ui = scene.ui
	var start := {"id": "apr_t1", "kind": "task.start", "requested_by": "builder", "requested_at": "2026-09-29T10:00:00+00:00",
		"status": "pending", "summary": "Start work: Warmer lamps", "payload": {"title": "Warmer lamps",
		"brief": "Make the boardwalks' lamps warmer.", "budget_usd": 5.0}}
	scene.sidecar.handle(JSON.stringify({"type": "approvals", "pending": 1, "items": [start]}))
	ui.show_approvals()
	var text := " ".join(labels_in(ui.content))
	assert(text.to_upper().contains("MASON ASKS TO START WORK") and text.contains("Costs at most $5.00"), "The budget is shown before anything starts.")
	assert((ui.content.find_child("Approve", true, false) as Button).text == "Approve and start")
	var diff := "diff --git a/scripts/nordic/boardwalks.gd b/scripts/nordic/boardwalks.gd\n--- a/scripts/nordic/boardwalks.gd\n+++ b/scripts/nordic/boardwalks.gd\n@@ -1 +1 @@\n-old\n+new"
	var run := {"type": "run", "id": "run_k1", "contractor_id": "builder", "title": "Warmer lamps", "source": "task",
		"status": "completed", "lead_state": "idle", "lead_detail": "", "started_at": "2026-09-29T10:01:00+00:00", "seq": 30,
		"note": "", "budget_usd": 5.0, "model": "claude-opus-5-5", "branch": "builder/run-k1", "detail": "Waiting for your review in Approvals.",
		"usage": {"spent_usd": 0.42, "limit_usd": 5.0, "calls": 12},
		"helpers": [{"id": "h1", "role": "mason", "label": "Mason", "bench": 0, "state": "gone", "detail": ""}],
		"artifacts": [{"id": "run_k1-a1", "helper_id": "", "kind": "diff", "title": "Change", "body": diff},
			{"id": "run_k1-a2", "helper_id": "", "kind": "pictures", "title": "Before and after", "body": JSON.stringify(
				{"pairs": [{"view": "view:Jetty", "before": "review/before_0.jpg", "after": "review/after_0.jpg"},
					{"view": "0.5,1.7,11 > 0,1,-2 @60", "before": "../../secret.jpg", "after": "review/after_1.jpg"}]})}],
		"review": {"branch": "builder/run-k1", "base": "aaaa", "sha": "bbbbbbbbcccc", "summary": "Warmer, taller lamps.",
			"stat": {"files": ["scripts/nordic/boardwalks.gd", "scenes/nordic_atmosphere.tres"], "added": 1, "removed": 1},
			"checks": {"passed": true, "fake": false, "steps": [{"name": "bake", "passed": true, "seconds": 6.0, "summary": "Baked"}]}}}
	scene.sidecar.handle(JSON.stringify(run))
	var payload: Dictionary = run["review"].duplicate(true)
	payload.merge({"run_id": "run_k1", "title": "Warmer lamps"})
	var merge := {"id": "apr_t2", "kind": "task.merge", "requested_by": "builder", "requested_at": "2026-09-29T10:09:00+00:00",
		"status": "pending", "summary": "Merge Builder's change: Warmer lamps", "error": "Your working copy has uncommitted changes (1 file).",
		"payload": payload}
	var decided := start.duplicate(true)
	decided["status"] = "approved"
	ui.close_panel(false)
	scene.sidecar.handle(JSON.stringify({"type": "approvals", "pending": 1, "items": [merge, decided]}))
	assert(ui.last_toast.contains("ready for you to look at"), ui.last_toast)
	ui.show_approvals()
	text = " ".join(labels_in(ui.content))
	assert(text.to_upper().contains("CHANGE IS READY FOR REVIEW") and text.contains("commit bbbbbbbb") and text.contains("Not yet: Your working copy"))
	assert((ui.content.find_child("Approve", true, false) as Button).text == "Apply this change")
	assert(ui.content.find_child("TryChange", true, false) is Button, "A change waiting for review can be tried in a window.")
	(ui.content.find_child("ViewChange", true, false) as Button).pressed.emit()
	var reader := ui.content.find_child("ArtifactBody", true, false) as CodeEdit
	assert(reader.syntax_highlighter != null and reader.text.begins_with("diff --git"), "Changes read as a coloured 2D diff.")
	assert(" ".join(labels_in(ui.content)).contains("2 files changed · +1 −1 · commit bbbbbbbb"))
	# Before-and-after pictures are read from the run's own folder under AGORA_HOME, and nowhere else.
	var home := OS.get_environment("AGORA_HOME")
	var scratch := OS.get_user_data_dir().path_join("smoke_pictures")
	OS.set_environment("AGORA_HOME", scratch)
	DirAccess.make_dir_recursive_absolute(scratch.path_join("runs/run_k1/review"))
	var photo := Image.create(8, 5, false, Image.FORMAT_RGB8)
	photo.fill(Color("c08040"))
	for name in ["before_0", "after_0", "after_1"]:
		photo.save_jpg(scratch.path_join("runs/run_k1/review/%s.jpg" % name))
	photo.save_jpg(scratch.path_join("secret.jpg"))
	ui.show_approvals()
	(ui.content.find_child("ViewPictures", true, false) as Button).pressed.emit()
	var shown: Array = ui.content.find_children("Picture", "TextureRect", true, false)
	assert(shown.size() == 3, "Three of the four pictures load; the path outside the run's folder does not.")
	text = " ".join(labels_in(ui.content))
	assert(text.contains("Jetty viewpoint") and text.contains("Camera at 0.5,1.7,11 looking at 0,1,-2") and text.contains("No picture"))
	OS.set_environment("AGORA_HOME", home)
	ui.show_contractor("builder")
	text = " ".join(labels_in(ui.content))
	assert(text.contains("Warmer lamps · ready for your review") and text.contains("≈ $0.42 of $5.00") and text.contains("builder/run-k1"))
	run["merge"] = {"status": "merged", "into": "main", "sha": "bbbbbbbbcccc", "baking": true, "detail": "Merged into main. Building the world with it…"}
	scene.sidecar.handle(JSON.stringify(run))
	assert(" ".join(labels_in(ui.content)).contains("Building the world with it"))
	assert(ui.content.find_child("SeeItNow", true, false) == null, "Nothing loads before the merged world is baked.")
	run["merge"] = {"status": "merged", "into": "main", "sha": "bbbbbbbbcccc", "baking": false, "baked": true, "detail": "Merged into main. Your world can load it now."}
	scene.sidecar.handle(JSON.stringify(run))
	assert(" ".join(labels_in(ui.content)).contains("Warmer lamps · merged"))
	assert(ui.content.find_child("SeeItNow", true, false) is Button, "A merged, baked change loads by itself, or now.")
	# It waits to load into the game itself (tests/reload_test.gd loads one); here nothing the game runs has changed.
	assert(scene.updates.card_state(run) == "waiting" and not scene.updates.active() and scene.updates.reload_plan().is_empty())
	# A preview window says plainly that it is a sandboxed copy, not the user's world.
	ui.show_preview_banner("Warmer lamps")
	var banner: Node = ui.root.find_child("PreviewBanner", true, false)
	assert(banner != null and " ".join(labels_in(banner)).to_upper().contains("NOT YOUR WORLD YET") and ui.status_chip.text.to_upper() == "PREVIEW")
	banner.free()
	ui.on_sidecar_state(scene.sidecar.state, "")
	ui.close_panel(false)

## Runs arrive as snapshots; everything the Work card shows must follow from them.
func check_runs(scene: Node3D) -> void:
	var ui = scene.ui
	var run := {"type": "run", "id": "run_t1", "contractor_id": "builder", "title": "Sample: test", "source": "sample",
		"status": "running", "lead_state": "overseeing", "started_at": "2026-09-28T21:00:00+00:00", "seq": 4,
		"note": "SAMPLE: scripted", "artifacts": [],
		"helpers": [{"id": "h1", "role": "architect", "label": "Architect", "bench": 0, "state": "arriving", "detail": "Walking"}]}
	scene.sidecar.handle(JSON.stringify(run))
	run["helpers"][0]["state"] = "gone"
	run["artifacts"] = [{"id": "run_t1-h1", "helper_id": "h1", "kind": "plan", "title": "Test plan", "body": "SAMPLE: body"}]
	run["status"] = "completed"
	scene.sidecar.handle(JSON.stringify(run))
	ui.show_contractor("builder")
	var work := " ".join(labels_in(ui.content))
	assert(work.contains("Sample: test · finished"))
	assert(work.contains("Scripted sample"), "Sample runs are labelled as such.")
	assert(ui.content.find_child("PlaySample", true, false) is Button)
	ui.show_artifact("run_t1", "run_t1-h1")
	assert((ui.content.find_child("ArtifactBody", true, false) as CodeEdit).text == "SAMPLE: body")
	ui.show_contractor("genesis")
	assert(ui.content.find_child("Work", true, false) == null, "Only places with workbenches host helpers.")
	ui.close_panel(false)
