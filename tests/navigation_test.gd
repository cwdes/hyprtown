extends SceneTree
## The chrome around the world and how you move through it: the identity capsule and its states, the
## ornament (places without digits, Contractors, Approvals, "?"), the keys and when they pause, the "?"
## sheet and its settings, toasts and the context prompt. Headless, fed with the Agora server's own
## message shapes; keys go through the viewport as a keyboard would send them.
##   godot --headless --path . --script tests/navigation_test.gd
const Settings = preload("res://scripts/ui/settings.gd")
const Motion = preload("res://scripts/ui/motion.gd")
const Wait = preload("res://tests/wait.gd")
const SAVED := "user://navigation_test_interface.cfg"
var finished := false

func _initialize() -> void:
	# Hermetic: never talk to an Agora server the developer happens to be running.
	OS.set_environment("AGORA_PORT", "1")
	run.call_deferred()
	watchdog.call_deferred()

func watchdog() -> void:
	await create_timer(150.0).timeout
	if not finished:
		push_error("Navigation test timed out after an assertion or unfinished transition.")
		quit(1)

func run() -> void:
	# The mocks' frame, in logical px (the headless window is otherwise square).
	root.content_scale_size = Vector2i.ZERO
	root.size = Vector2i(1440, 900)
	var scene: Node3D = load("res://scenes/nordic.tscn").instantiate()
	root.add_child(scene)
	# Residents stay at their Stands (no strolling), so E and the prompt find Builder right after travel.
	scene.residents.still = true
	await process_frame
	# Fixtures only from here on: the socket stays quiet.
	scene.sidecar.set_process(false)
	check_old_chrome_gone(scene)
	check_ornament(scene)
	await check_status(scene)
	await check_keys(scene)
	await check_sheet(scene)
	await check_prompt(scene)
	await check_toasts(scene)
	check_toast_lifecycle(scene)
	check_busy_rule(scene)
	await check_jump(scene)
	await check_settings(scene)
	finished = true
	scene.queue_free()
	await process_frame
	Wait.done(self, "PASS: old toolbar, dock and hint line gone; identity states and About; ornament places without digits, travel and the current place; 1-3, E, ? and Esc with and without a panel and while typing; the controls sheet, its keys and settings; the context prompt; toasts, their band and actions; photo mode; the busy rule; saved preferences")

# ---- helpers ------------------------------------------------------------------------------

## A key press and release, as the keyboard sends it: `unicode` is the character it types.
func tap(keycode: Key, unicode: int = 0, shift: bool = false) -> void:
	for pressed in [true, false]:
		var event := InputEventKey.new()
		event.keycode = keycode
		event.physical_keycode = keycode
		event.unicode = unicode
		event.shift_pressed = shift
		event.pressed = pressed
		root.push_input(event)

## A left click at a point of the window, with the pointer moved there first (buttons need the hover).
func click(at: Vector2) -> void:
	var motion := InputEventMouseMotion.new()
	motion.position = at
	motion.global_position = at
	root.push_input(motion)
	for pressed in [true, false]:
		var event := InputEventMouseButton.new()
		event.button_index = MOUSE_BUTTON_LEFT
		event.position = at
		event.global_position = at
		event.pressed = pressed
		root.push_input(event)

func release_focus() -> void:
	var focused := root.gui_get_focus_owner()
	if focused:
		focused.release_focus()

## At the place's Arrival, or a few steps on from it toward whoever lives there (world.gd landing()).
func at_place(scene: Node3D, index: int) -> bool:
	return scene.player.global_position.distance_to(scene.destinations[index].get_node("Arrival").global_position) < 8.0

func labels_in(control: Node) -> Array:
	var texts := control.find_children("*", "Label", true, false).map(func(label): return label.text)
	texts.append_array(control.find_children("*", "RichTextLabel", true, false).map(func(label): return label.get_parsed_text()))
	return texts

func visible_toasts(ui: CanvasLayer) -> Array:
	return ui.root.get_node("Toasts").get_children().filter(func(node): return node is PanelContainer and node.visible)

## Every shown toast has finished sliding or moving into its place.
func toasts_settled(ui: CanvasLayer) -> bool:
	return ui.hud.toasts.shown.all(func(slot): return slot["tween"] == null or not (slot["tween"] as Tween).is_valid())

func ready_fixture(scene: Node3D, live: bool) -> void:
	scene.sidecar.handle(JSON.stringify({"type": "ready", "live": live, "model": "claude-test-model" if live else "offline-test",
		"contractors": ["genesis", "builder", "correspondent"]}))

# ---- checks -------------------------------------------------------------------------------

func check_old_chrome_gone(scene: Node3D) -> void:
	var ui: CanvasLayer = scene.ui
	for old in ["ViewControls", "Destinations", "NavigationHint"]:
		assert(ui.root.find_child(old, true, false) == null, old + " should be gone")
	assert(ui.chrome.map(func(control): return String(control.name)) == ["Identity", "Ornament"])
	assert(not "hint" in ui.hud, "Status goes to toasts, not a hint line.")

func check_ornament(scene: Node3D) -> void:
	var ui: CanvasLayer = scene.ui
	var ornament: Control = ui.root.get_node("Ornament")
	var texts: Array = ornament.find_children("*", "Button", true, false).map(func(button): return button.text)
	# The places are named by who you'll meet there, not by the building (usability fix 2).
	for name in ["Genesis", "Mason", "Mailman", "Contractors", "?"]:
		assert(texts.has(name), "The ornament holds " + name)
	assert(not texts.has("Mason's hall") and (ornament.find_child("Place2", true, false) as Button).tooltip_text.begins_with("Travel to Mason at Mason's hall · 3"),
		(ornament.find_child("Place2", true, false) as Button).tooltip_text)
	for text: String in texts:
		assert(text == "" or not text[0].is_valid_int(), "No digits on the places: " + text)
	assert(ornament.is_ancestor_of(ui.approvals_button) and ui.approvals_button.text == "Work", "Work: what needs you, under way, came back.")
	assert(ornament.find_child("Help", true, false) is Button)
	assert(ornament.find_child("Charter", true, false) == null, "Charter moved to Contractors and the profiles.")
	# Geometry: 48 tall, 20 above the bottom, centred, no wider than 720.
	var rect := ornament.get_global_rect()
	var viewport := root.get_visible_rect().size
	assert(is_equal_approx(rect.size.y, 48.0) and is_equal_approx(rect.end.y, viewport.y - 20.0) and rect.size.x <= 720.0)
	assert(absf(rect.get_center().x - viewport.x * 0.5) <= 1.0)
	var identity: Rect2 = ui.identity_panel.get_global_rect()
	assert(identity.position.is_equal_approx(Vector2(24, 20)) and is_equal_approx(identity.size.y, 32.0))
	# Places travel, and say that where you stand grants nothing.
	var construction: Button = ornament.find_child("Place2", true, false)
	assert(construction.text == "Mason" and construction.tooltip_text.contains("3"))
	assert(construction.tooltip_text.contains("doesn't change what anyone may do"))
	scene.teleport(0)
	construction.pressed.emit()
	assert(at_place(scene, 2), "Clicking a place travels there.")
	ui.hud.update_place()
	assert(construction.button_pressed and not ornament.find_child("Place0", true, false).button_pressed, "The place you are at is selected.")
	# Far out over the water, away from every place.
	scene.player.global_position = Vector3(400.0, 0.0, 400.0)
	ui.hud.update_place()
	for index in 3:
		assert(not ornament.find_child("Place%d" % index, true, false).button_pressed, "Away from every place, none is selected.")
	scene.player.teleport_to(scene.player.home, scene.player.home_look)

func check_status(scene: Node3D) -> void:
	var ui: CanvasLayer = scene.ui
	var dot_color := func() -> Color: return (ui.hud.status_dot.get_theme_stylebox("panel") as StyleBoxFlat).bg_color
	ui.on_sidecar_state("offline", "")
	assert(ui.status_chip.text == "Offline")
	var offline: Color = dot_color.call()
	assert(ui.hud.identity_button.tooltip_text.to_lower().contains("offline"))
	ready_fixture(scene, false)
	assert(ui.status_chip.text == "Test model")
	var test: Color = dot_color.call()
	assert(ui.hud.identity_button.accessibility_name == "Hyprtown status: Test model. Open About")
	ready_fixture(scene, true)
	ui.on_sidecar_state("ready", "")
	assert(ui.status_chip.text == "Live" and ui.hud.identity_button.tooltip_text.contains("claude-test-model"))
	var live: Color = dot_color.call()
	assert(offline != test and test != live and live != offline, "Each state has its own colour.")
	ui.show_preview_banner("Warmer lamps")
	assert(ui.status_chip.text == "Preview" and not [offline, test, live].has(dot_color.call()))
	ui.root.get_node("PreviewBanner").free()
	ready_fixture(scene, false)
	ui.on_sidecar_state("ready", "")
	assert(ui.status_chip.text == "Test model")
	# The identity capsule opens About, by pointer and by keyboard.
	release_focus()
	click(ui.identity_panel.get_global_rect().get_center())
	ui.finish_transitions()
	assert(ui.current_view == "about", "Clicking the identity capsule opens About.")
	var about := " ".join(labels_in(ui.content))
	assert(about.contains("Not connected yet") and about.contains("The Mason does real, approved work"))
	assert(about.contains("offline test model"), "About says how the server is connected.")
	assert(ui.content.find_child("ControlsLink", true, false) is Button)
	# The connection changing while About is open: About follows, and so does the identity capsule.
	scene.sidecar.set_state("offline", "Sidecar not running.")
	await process_frame
	assert(" ".join(labels_in(ui.content)).contains("helper program isn't running") and ui.status_chip.text == "Offline")
	ready_fixture(scene, false)
	await process_frame
	assert(" ".join(labels_in(ui.content)).contains("offline test model") and ui.status_chip.text == "Test model")
	await check_server_status(scene)
	ui.close_panel(false)
	ui.hud.identity_button.grab_focus()
	tap(KEY_ENTER)
	ui.finish_transitions()
	assert(ui.current_view == "about", "Enter on the focused identity capsule opens About.")
	ui.close_panel(false)
	await process_frame

## The login item's record (AGORA_HOME/login-item.json) is used only when it names this port and a file that exists:
## a LaunchAgent's plist in a gui/<uid> domain, or a systemd user unit named agora-sidecar.service.
func check_login_records() -> void:
	var Starter = load("res://scripts/agora_server.gd")
	var folder := OS.get_cache_dir().path_join("agora-login-record-test")
	DirAccess.make_dir_recursive_absolute(folder)
	var unit := folder.path_join("agora-sidecar.service")
	var plist := folder.path_join("org.agentagora.server.plist")
	for path in [unit, plist]:
		FileAccess.open(path, FileAccess.WRITE).store_string("stand-in\n")
	var systemd := {"kind": "systemd", "unit": unit, "domain": "user", "port": 8765}
	assert(Starter.login_record(systemd, 8765) == systemd, "A systemd unit that exists is the login item.")
	assert(Starter.login_record(systemd, 9000).is_empty(), "Not for another port.")
	assert(Starter.login_record({"kind": "systemd", "unit": folder.path_join("other.service"), "port": 8765}, 8765).is_empty(),
		"Only the unit named agora-sidecar.service.")
	var launchd := {"domain": "gui/501", "plist": plist, "port": 8765}
	assert(Starter.login_record(launchd, 8765) == launchd, "A LaunchAgent's record is the login item, as before.")
	assert(Starter.login_record({"domain": "user", "plist": plist, "port": 8765}, 8765).is_empty(), "Only a gui/<uid> domain.")
	for path in [unit, plist]:
		DirAccess.remove_absolute(path)
	assert(Starter.login_record(systemd, 8765).is_empty(), "Not once the unit is gone.")
	DirAccess.remove_absolute(folder)

## About's own part for the Agora server, from its status: how and when it started, what it runs, its key and login
## item, a code change and Restart when idle; a waiting restart can be called off; offline, Start instead.
func check_server_status(scene: Node3D) -> void:
	var ui: CanvasLayer = scene.ui
	var status := {"type": "server", "pid": 4242, "started_at": "2026-09-30T20:19:12+00:00", "started_by": "login-item",
		"managed": true, "fake": true, "commit": "abc1234", "subject": "Warmer lamps", "dirty": false, "repo": "/tmp/repo",
		"login_item": {"installed": true}, "key": {"state": "not_needed"}, "restart": {"state": ""},
		"code": {"changed": true, "files": ["sidecar/agora_sidecar/server.py"]}, "log": ""}
	scene.sidecar.handle(JSON.stringify(status))
	var details := " ".join(labels_in(ui.content))
	assert(details.contains("by the login item") and details.contains("abc1234") and details.contains("code changed"), details)
	assert(details.contains("starts at login"), "The login item is reported.")
	assert(ui.content.find_child("RestartWhenIdle", true, false) is Button and ui.content.find_child("ViewLog", true, false) is Button)
	status["login_item"] = {"installed": true, "kind": "systemd", "unit": "/tmp/units/agora-sidecar.service"}
	scene.sidecar.handle(JSON.stringify(status))
	details = " ".join(labels_in(ui.content))
	assert(details.contains("starts at login") and details.contains("systemd user service"), "On Linux the login item is a systemd user service.")
	check_login_records()
	status["restart"] = {"state": "waiting", "waiting_for": ["Builder's task “Warmer lamps”"]}
	status["key"] = {"state": "missing", "detail": "No API key.", "add_command": "security add-generic-password -U -a \"$USER\" -s anthropic-api-key -w"}
	status["login_item"] = {"installed": false}
	scene.sidecar.handle(JSON.stringify(status))
	details = " ".join(labels_in(ui.content))
	assert(details.contains("waiting for Builder's task") and ui.content.find_child("CallOffRestart", true, false) is Button)
	assert(ui.content.find_child("RestartWhenIdle", true, false) == null, "A waiting restart is called off, not asked again.")
	assert(details.contains("No API key") and details.contains("security add-generic-password"), "Without a key, About says how to add one.")
	assert(details.contains("--install-login-item"), "Without a login item, About says how to install one.")
	scene.sidecar.set_state("offline", "")
	await process_frame
	assert(ui.content.find_child("Start", true, false) is Button and ui.content.find_child("TerminalStart", true, false) != null,
		"Offline, About offers Start, and the terminal's way.")
	assert(ui.status_chip.text == "Offline")
	scene.sidecar.server = {}
	ready_fixture(scene, false)
	await process_frame

func check_keys(scene: Node3D) -> void:
	var ui: CanvasLayer = scene.ui
	# No panel, nothing focused: 2 travels to Construction.
	scene.teleport(0)
	release_focus()
	tap(KEY_2, 50)
	assert(at_place(scene, 1), "2 travels to the second place.")
	# J opens Work and closes it again (DECISIONS 248).
	tap(KEY_J, 106)
	ui.finish_transitions()
	assert(ui.modal.visible and ui.current_view == "work", "J opens Work.")
	tap(KEY_J, 106)
	ui.finish_transitions()
	assert(not ui.modal.visible, "J again closes it.")
	# With a panel open, 3 still travels and the panel closes.
	ui.show_directory()
	ui.finish_transitions()
	release_focus()
	tap(KEY_3, 51)
	ui.finish_transitions()
	assert(at_place(scene, 2) and not ui.modal.visible and not scene.player.panel_open, "3 travels over an open panel and closes it.")
	# A button with focus (clicked earlier) does not stop the keys.
	ui.approvals_button.grab_focus()
	tap(KEY_1, 49)
	assert(at_place(scene, 0), "A focused button leaves the number keys alone.")
	release_focus()
	# E near a contractor talks to it; far from everything it says what to do instead.
	scene.teleport(2)
	tap(KEY_E, 101)
	ui.finish_transitions()
	assert(ui.current_view == "contractor" and ui.chat_contractor == "builder", "E near Builder opens Builder.")
	tap(KEY_E, 101)
	assert(ui.current_view == "contractor", "E does nothing while a panel is open.")
	ui.close_panel(false)
	scene.player.teleport_to(scene.player.home, scene.player.home_look)
	tap(KEY_E, 101)
	assert(not ui.modal.visible and ui.last_toast == "Move closer to a contractor, or open Contractors.")
	# While typing, the keys type: the composer gets "2" and "?", nothing travels or opens.
	ready_fixture(scene, false)
	ui.show_contractor("builder")
	ui.finish_transitions()
	scene.sidecar.handle(JSON.stringify({"type": "history", "contractor_id": "builder", "messages": [], "notes": []}))
	await process_frame
	assert(ui.chat_input.editable, "The composer opens once the conversation has loaded.")
	ui.chat_input.grab_focus()
	var standing: Vector3 = scene.player.global_position
	tap(KEY_2, 50)
	tap(KEY_SLASH, 63, true)
	tap(KEY_E, 101)
	assert(ui.chat_input.text == "2?e", "Typed into the composer: " + ui.chat_input.text)
	assert(ui.modal.visible and ui.current_view == "contractor" and scene.player.global_position == standing)
	# Esc leaves from inside the text field too.
	tap(KEY_ESCAPE)
	ui.finish_transitions()
	assert(not ui.modal.visible and root.gui_get_focus_owner() == null)
	# "?" opens the sheet, and again or Esc closes it.
	tap(KEY_SLASH, 63, true)
	ui.finish_transitions()
	assert(ui.current_view == "controls" and ui.modal.visible, "? opens the controls sheet.")
	tap(KEY_SLASH, 63, true)
	ui.finish_transitions()
	assert(not ui.modal.visible, "? again closes it.")
	tap(KEY_SLASH, 63, true)
	ui.finish_transitions()
	tap(KEY_ESCAPE)
	ui.finish_transitions()
	assert(not ui.modal.visible, "Esc closes the sheet.")
	# Over another page, the sheet's ‹ returns to that page.
	ui.show_directory()
	ui.finish_transitions()
	release_focus()
	tap(KEY_SLASH, 63, true)
	ui.finish_transitions()
	assert(ui.current_view == "controls")
	var back: Button = ui.modal.find_child("Back", true, false)
	assert(back.visible)
	back.pressed.emit()
	ui.finish_transitions()
	assert(ui.current_view == "directory", "‹ goes back to the page the sheet opened over.")
	# F8 hides everything and brings it back.
	tap(KEY_F8)
	assert(ui.photo_mode and not ui.modal.visible and ui.chrome.all(func(control): return not control.visible))
	tap(KEY_F8)
	assert(not ui.photo_mode and ui.chrome.all(func(control): return control.visible))
	await process_frame

func check_sheet(scene: Node3D) -> void:
	var ui: CanvasLayer = scene.ui
	ui.show_controls()
	ui.finish_transitions()
	assert(ui.panel_placement == "dock" and ui.current_view == "controls")
	assert(not ui.modal.find_child("Back", true, false).visible, "Over the bare world there is nothing to go back to.")
	var text := " ".join(labels_in(ui.content))
	for words in ["Walk", "Run while held", "Jump", "Field of view", "Look around", "Talk or inspect", "Travel to a place on the bar", "Close panel", "Show these controls",
			"Hide interface", "Graphics", "Light", "Fullscreen", "Your browser", "Work: what needs you", "sit on a seat you face", "Seated: see yourself", "Shortcuts pause while you type in a chat or the browser's page."]:
		assert(text.contains(words), "The sheet lists " + words)
	var table: Node = ui.content.find_child("ControlsTable", true, false)
	assert(table is GridContainer and table.columns == 2)
	var caps: Array = table.find_children("*", "PanelContainer", true, false).filter(
		func(node): return node.theme_type_variation == "Keycap").map(func(cap): return cap.get_child(0).text)
	for key in ["W", "A", "S", "D", "Space", "E", "1", str(scene.travel_stops().size()), "Esc", "?", "B", "F5", "F8", "F9", "F11"]:
		assert(caps.has(key), "A keycap for " + key)
	# Field of view: the camera widens at once, and the choice is kept (in memory here: a headless run saves nothing).
	var camera: Camera3D = scene.player.camera
	assert(camera.fov == Settings.DEFAULT_FIELD_OF_VIEW and (ui.content.find_child("ViewNormal", true, false) as Button).button_pressed)
	(ui.content.find_child("ViewWide", true, false) as Button).pressed.emit()
	assert(camera.fov == 80.0 and Settings.field_of_view() == 80.0, "Wide widens the view.")
	(ui.content.find_child("ViewNormal", true, false) as Button).pressed.emit()
	assert(camera.fov == Settings.DEFAULT_FIELD_OF_VIEW and Settings.field_of_view() == Settings.DEFAULT_FIELD_OF_VIEW)
	# Glass: Solid reaches every surface, and Frosted comes back.
	ui.set_reduced_transparency(false)
	(ui.content.find_child("GlassSolid", true, false) as Button).pressed.emit()
	assert(ui.reduced_transparency)
	ui.prune_surfaces()
	for surface in ui.surfaces:
		assert(surface.material.get_shader_parameter("reduced_transparency") == true, "Solid reaches " + surface.name)
	(ui.content.find_child("GlassFrosted", true, false) as Button).pressed.emit()
	assert(not ui.reduced_transparency)
	# A headless run has no graphics card, so the game started in Fast.
	assert(scene.quality == "fast" and (ui.content.find_child("GraphicsFast", true, false) as Button).button_pressed)
	(ui.content.find_child("GraphicsUltra", true, false) as Button).pressed.emit()
	assert(scene.quality == "ultra")
	var atmosphere: Environment = (scene.get_node("Environment/Atmosphere") as WorldEnvironment).environment
	assert(atmosphere.ssao_enabled and not atmosphere.sdfgi_enabled, "Ultra is High's light at its finest (no SDFGI, DECISIONS 84).")
	(ui.content.find_child("GraphicsHigh", true, false) as Button).pressed.emit()
	assert(scene.quality == "high" and not atmosphere.sdfgi_enabled)
	(ui.content.find_child("GraphicsFast", true, false) as Button).pressed.emit()
	assert(scene.quality == "fast" and not atmosphere.ssao_enabled)
	# F9 over the sheet steps through the levels and back to Fast; the sheet shows what is now true.
	tap(KEY_F9)
	assert(scene.quality == "high" and (ui.content.find_child("GraphicsHigh", true, false) as Button).button_pressed)
	assert(ui.last_toast == "Graphics: high")
	tap(KEY_F9)
	assert(scene.quality == "ultra" and (ui.content.find_child("GraphicsUltra", true, false) as Button).button_pressed)
	tap(KEY_F9)
	assert(scene.quality == "fast" and (ui.content.find_child("GraphicsFast", true, false) as Button).button_pressed)
	# Light: dusk brings the sun down behind the fjord's wall, and the overcast puts it back up.
	var sun: DirectionalLight3D = scene.get_sun()
	assert(scene.light == "overcast" and (ui.content.find_child("LightOvercast", true, false) as Button).button_pressed)
	(ui.content.find_child("LightDusk", true, false) as Button).pressed.emit()
	assert(scene.light == "dusk" and sun.basis.z.y < 0.1, "Dusk's sun is low.")
	(ui.content.find_child("LightOvercast", true, false) as Button).pressed.emit()
	assert(scene.light == "overcast" and sun.basis.z.y > 0.3, "The overcast's sun is higher.")
	assert((ui.content.find_child("Fullscreen", true, false) as Button).text.contains("fullscreen"))
	(ui.content.find_child("AboutLink", true, false) as Button).pressed.emit()
	ui.finish_transitions()
	assert(ui.current_view == "about")
	var back: Button = ui.modal.find_child("Back", true, false)
	assert(back.visible, "About opened from the sheet goes back to it.")
	back.pressed.emit()
	ui.finish_transitions()
	assert(ui.current_view == "controls")
	(ui.content.find_child("HideInterface", true, false) as Button).pressed.emit()
	assert(ui.photo_mode and not ui.modal.visible)
	ui.set_photo_mode(false)
	await process_frame

func check_prompt(scene: Node3D) -> void:
	var ui: CanvasLayer = scene.ui
	var prompt: Control = ui.root.get_node("ContextPrompt")
	var words: Label = prompt.find_child("PromptText", true, false)
	ui.close_panel(false)
	scene.player.teleport_to(scene.player.home, scene.player.home_look)
	await Wait.until(self, func(): return not prompt.visible)
	assert(not prompt.visible, "Nothing in reach, no prompt.")
	scene.teleport(2)
	await Wait.until(self, func(): return prompt.visible and words.text == "Talk to Mason")
	assert(prompt.visible and words.text == "Talk to Mason", "Near Builder: " + words.text)
	assert(not ui.chrome.has(prompt), "The prompt comes and goes; it is not chrome.")
	# 12 above the ornament, centred.
	var ornament: Rect2 = ui.root.get_node("Ornament").get_global_rect()
	var rect := prompt.get_global_rect()
	assert(is_equal_approx(rect.end.y, ornament.position.y - 12.0) and absf(rect.get_center().x - ornament.get_center().x) <= 1.0)
	ui.show_directory()
	assert(not prompt.visible, "A panel open hides the prompt at once (E would do nothing).")
	ui.close_panel(false)
	await Wait.until(self, func(): return prompt.visible)
	assert(prompt.visible)
	ui.set_photo_mode(true)
	assert(not prompt.visible, "Photo mode hides the prompt.")
	await create_timer(0.25).timeout
	assert(not prompt.visible, "and keeps it hidden.")
	ui.set_photo_mode(false)
	scene.player.teleport_to(scene.player.home, scene.player.home_look)
	await process_frame

func check_toasts(scene: Node3D) -> void:
	var ui: CanvasLayer = scene.ui
	ui.close_panel(false)
	ui.hud.toasts.clear()
	# An approval is announced once, with a Review action that opens Approvals.
	var pending := {"id": "apr_1", "kind": "contractor.create", "requested_by": "genesis", "requested_at": "2026-09-28T21:00:00+00:00",
		"status": "pending", "summary": "Create Scout, Trail planning", "payload": {"id": "scout", "name": "Scout", "role": "Trail planning",
		"description": "Plans hikes.", "persona": "You are careful.", "reason": "The user hikes.", "capabilities": ["memory.notebook"]}}
	scene.sidecar.handle(JSON.stringify({"type": "approvals", "pending": 1, "items": [pending]}))
	assert(ui.last_toast.contains("is asking for your approval"))
	assert(ui.approvals_button.text == "Work · 1")
	await Wait.until(self, func(): return toasts_settled(ui))  # the toast has slid into place
	var shown := visible_toasts(ui)
	assert(shown.size() == 1)
	var review: Button = shown[0].find_child("ToastAction", true, false)
	assert(review.visible and review.text == "Review")
	var toast_rect: Rect2 = shown[0].get_global_rect()
	# Within half a pixel: the settled toast can sit a few ten-thousandths off, beyond is_equal_approx.
	assert(absf(toast_rect.position.y - 20.0) < 0.5 and toast_rect.size.x <= 480.5)
	review.pressed.emit()
	ui.finish_transitions()
	assert(ui.current_view == "work", "Review opens Work, at the card.")
	assert(visible_toasts(ui).is_empty(), "Acting on a toast dismisses it.")
	# The same request again is not announced twice.
	ui.last_toast = ""
	scene.sidecar.handle(JSON.stringify({"type": "approvals", "pending": 1, "items": [pending]}))
	assert(ui.last_toast == "")
	# Over an expanded window: one toast, on one line, in the band above the window.
	ui.show_directory()
	ui.toggle_focus()
	ui.finish_transitions()
	ui.toast("First message")
	ui.toast("A second message, long enough that it would wrap onto a second line if a panel were not open under the band where toasts go")
	shown = visible_toasts(ui)
	assert(shown.size() == 1 and ui.hud.toasts.visible_count() == 1, "At most one toast over an expanded window.")
	assert(shown[0].get_global_rect().end.y <= ui.modal.get_global_rect().position.y, "The toast stays above the window.")
	ui.toggle_focus()
	ui.finish_transitions()
	# Beside a docked window: two toasts, stacked, in the world's part of the window.
	ui.show_contractor("builder")
	ui.finish_transitions()
	ui.toast("Third message")
	await Wait.until(self, func(): return toasts_settled(ui))
	shown = visible_toasts(ui)
	assert(shown.size() == 2, "Two toasts fit beside the chat panel.")
	var panel_left: float = ui.modal.get_global_rect().position.x
	var identity_right: float = ui.identity_panel.get_global_rect().end.x
	for toast: Control in shown:
		var rect := toast.get_global_rect()
		assert(rect.end.x <= panel_left - 16.0 + 0.5 and rect.position.x >= identity_right + 16.0 - 0.5, "Toasts keep clear of the chat panel.")
	assert(not shown[0].get_global_rect().intersects(shown[1].get_global_rect()), "Stacked toasts do not overlap.")
	# Photo mode hides them.
	ui.set_photo_mode(true)
	assert(visible_toasts(ui).is_empty())
	ui.set_photo_mode(false)
	ui.toast("Goes away by itself", "", Callable(), 0.1)
	assert(visible_toasts(ui).size() == 1)
	await Wait.until(self, func(): return visible_toasts(ui).is_empty())
	assert(visible_toasts(ui).is_empty(), "A toast dismisses itself.")
	# Reduce Motion: a toast appears in its place and only fades in.
	Motion.forced = 1
	ui.toast("In place")
	shown = visible_toasts(ui)
	assert(shown.size() == 1 and is_equal_approx(shown[0].position.y, 20.0), "No slide with Reduce Motion.")
	Motion.forced = -1
	ui.hud.toasts.clear()

## Toasts follow the record (usability fix 6): a decided request's "Review" toast goes at once; requests arriving
## together are one toast; none while Approvals is open; offline, the Review toasts give way to one saying nothing can
## be reviewed, which goes when the connection is back.
func check_toast_lifecycle(scene: Node3D) -> void:
	var ui: CanvasLayer = scene.ui
	ui.close_panel(false)
	ui.hud.toasts.clear()
	var item := func(id: String, status: String = "pending") -> Dictionary:
		return {"id": id, "kind": "mail.tidy", "requested_by": "correspondent", "requested_at": "2026-09-28T21:00:00+00:00",
			"status": status, "summary": "Tidy your inbox: archive 4 messages", "payload": {}}
	var send := func(items: Array) -> void:
		var waiting := items.filter(func(entry): return entry["status"] == "pending").size()
		scene.sidecar.handle(JSON.stringify({"type": "approvals", "pending": waiting, "items": items}))
	send.call([item.call("apr_t1")])
	assert(Array(ui.hud.toasts.keys()) == ["approval:apr_t1"], "A new request's toast carries its record: %s" % ui.hud.toasts.keys())
	assert(ui.last_toast == "Mailman is asking for your approval: Tidy your inbox: archive 4 messages", ui.last_toast)
	send.call([item.call("apr_t1", "approved")])
	assert(ui.hud.toasts.keys().is_empty(), "Decided: its Review toast goes at once.")
	send.call([item.call("apr_t2"), item.call("apr_t3")])
	assert(ui.last_toast == "2 requests are waiting for you", "Two at once are one toast: " + ui.last_toast)
	send.call([item.call("apr_t2", "rejected"), item.call("apr_t3")])
	assert(ui.hud.toasts.keys().size() == 1, "A grouped toast stays while one of its requests still waits.")
	send.call([item.call("apr_t2", "rejected"), item.call("apr_t3", "approved")])
	assert(ui.hud.toasts.keys().is_empty(), "…and goes once none does.")
	ui.show_approvals()
	ui.last_toast = ""
	send.call([item.call("apr_t4")])
	assert(ui.last_toast == "", "Work is open: the new request shows there, with no toast over it.")
	ui.close_panel(false)
	send.call([item.call("apr_t4"), item.call("apr_t5")])
	assert(Array(ui.hud.toasts.keys()) == ["approval:apr_t5"])
	scene.sidecar.set_state("offline", "Sidecar not running.")
	assert(Array(ui.hud.toasts.keys()) == ["offline:review"], "Offline, nothing can be reviewed: %s" % ui.hud.toasts.keys())
	assert(ui.last_toast.begins_with("Requests can't be reviewed while Hyprtown's helper program isn't running"), ui.last_toast)
	ready_fixture(scene, false)
	assert(ui.hud.toasts.keys().is_empty(), "Back: the offline toast goes too.")
	# Genesis' line bringing a request goes too once it is decided ("It needs your approval" never outlives it).
	scene.notices.say_now("bring:approval:apr_t6", "Here is my draft. It needs your approval.")
	send.call([item.call("apr_t6")])
	assert(scene.notices.is_showing(), "Still waiting: the line stays.")
	send.call([item.call("apr_t6", "approved")])
	assert(not scene.notices.is_showing(), "Decided: the line goes.")
	send.call([])
	ui.hud.toasts.clear()

func check_busy_rule(scene: Node3D) -> void:
	var ui: CanvasLayer = scene.ui
	ui.approvals_button.grab_focus()
	assert(not scene.player.keyboard_is_busy(), "A focused button is not typing.")
	var field := TextEdit.new()
	ui.root.add_child(field)
	field.grab_focus()
	assert(scene.player.keyboard_is_busy(), "A focused text field is.")
	field.free()
	release_focus()

## Space jumps about half a metre, from the ground only (not again in the air, not after falling a while), and not
## while a text field has the keyboard (Space types a space) or a panel is open; a button clicked earlier doesn't take
## it from the jump (and isn't pressed again).
func check_jump(scene: Node3D) -> void:
	var ui: CanvasLayer = scene.ui
	var player: CharacterBody3D = scene.player
	ui.close_panel(false)
	ui.finish_transitions()
	release_focus()
	player.teleport_to(player.home, player.home_look)
	assert(await Wait.until(self, func(): return player.is_on_floor(), 3.0), "The player stands at home.")
	var ground: float = player.global_position.y
	# On the ground: up about JUMP_HEIGHT and down again.
	tap(KEY_SPACE, 32)
	var top := await highest(player, 0.8)
	assert(top - ground > 0.45 and top - ground < 0.65, "Space jumps about half a metre: %.2f m." % (top - ground))
	assert(await Wait.until(self, func(): return player.is_on_floor(), 2.0), "and lands.")
	# In the air: no second jump.
	tap(KEY_SPACE, 32)
	await Wait.until(self, func(): return player.global_position.y - ground > 0.4, 1.0)
	tap(KEY_SPACE, 32)
	top = await highest(player, 0.8)
	assert(top - ground < 0.65, "No jump in the air: %.2f m." % (top - ground))
	assert(await Wait.until(self, func(): return player.is_on_floor(), 2.0))
	# Falling (put a metre up, past the moment just after leaving the ground): Space does nothing.
	player.teleport_to(player.home + Vector3(0, 1.5, 0), player.home_look + Vector3(0, 1.5, 0))
	for tick in 12:
		await physics_frame
	var falling: float = player.global_position.y
	tap(KEY_SPACE, 32)
	top = await highest(player, 0.3)
	assert(top <= falling + 0.01, "No jump while falling.")
	assert(await Wait.until(self, func(): return player.is_on_floor(), 2.0))
	ground = player.global_position.y
	# Typing: Space goes to the field.
	var field := LineEdit.new()
	ui.root.add_child(field)
	field.grab_focus()
	tap(KEY_SPACE, 32)
	top = await highest(player, 0.5)
	assert(field.text == " " and top - ground < 0.05, "Space types in a text field, and the player stays on the ground.")
	field.free()
	release_focus()
	# A panel open: Space is the panel's.
	ui.show_directory()
	ui.finish_transitions()
	release_focus()
	tap(KEY_SPACE, 32)
	top = await highest(player, 0.5)
	assert(top - ground < 0.05, "No jump with a panel open.")
	ui.close_panel(false)
	ui.finish_transitions()
	# A button clicked earlier keeps the focus: Space still jumps, and doesn't press it again.
	ui.approvals_button.grab_focus()
	tap(KEY_SPACE, 32)
	top = await highest(player, 0.8)
	assert(top - ground > 0.45 and not ui.modal.visible, "Space jumps over a focused button and leaves it alone.")
	assert(await Wait.until(self, func(): return player.is_on_floor(), 2.0))
	release_focus()

## The highest the player's feet get over the next `seconds`.
func highest(player: CharacterBody3D, seconds: float) -> float:
	var top := player.global_position.y
	var until := Time.get_ticks_msec() + seconds * 1000.0
	while Time.get_ticks_msec() < until:
		await physics_frame
		top = maxf(top, player.global_position.y)
	return top

## Glass is saved only when chosen, the first-launch toast shows once and only in the game itself, and a
## headless run reads and writes nothing of the player's.
func check_settings(scene: Node3D) -> void:
	var ui: CanvasLayer = scene.ui
	assert(Settings.path == "", "Headless runs never touch user://interface.cfg.")
	assert(not Settings.controls_hint_due() and not ui.hud.show_first_launch_hint(), "No first-launch toast in headless runs.")
	Settings.use_file(SAVED)
	DirAccess.remove_absolute(ProjectSettings.globalize_path(SAVED))
	assert(Settings.controls_hint_due())
	assert(not ui.hud.show_first_launch_hint(), "Not for a tool that loads the world itself.")
	current_scene = scene
	# The first launch meets Genesis (usability fix 1): the view turns to face it, and it says what it's for.
	ui.close_panel(false)
	scene.notices.last_line = ""
	assert(ui.hud.show_first_launch_hint(), "The game shows it once.")
	assert(not ui.hud.show_first_launch_hint(), "Only once.")
	assert(await Wait.until(self, func(): return scene.notices.last_line == scene.FIRST_LINE, 4.0), "Genesis introduces itself: " + scene.notices.last_line)
	var genesis: Node3D = scene.bodies["genesis"]
	assert(await Wait.until(self, func(): return scene.residents.looked_at(genesis, 8.0), 3.0), "The view turns to face Genesis.")
	current_scene = null
	Settings.set_solid_glass(true)
	assert(Settings.light() == "", "The light follows the world's default until chosen.")
	Settings.set_light("dusk")
	var saved := ConfigFile.new()
	assert(saved.load(SAVED) == OK and saved.get_value("view", "glass") == "solid" and saved.get_value("hints", "controls_seen") == true)
	assert(saved.get_value("view", "nordic_light") == "dusk")
	Settings.use_file(SAVED)
	assert(Settings.solid_glass() and not Settings.controls_hint_due(), "Choices hold on the next launch.")
	assert(Settings.light() == "dusk")
	DirAccess.remove_absolute(ProjectSettings.globalize_path(SAVED))
	Settings.use_file("")
