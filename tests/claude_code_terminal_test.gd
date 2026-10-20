extends SceneTree
## The Workshop's terminal, as the world takes part in it (scripts/nordic/interiors/claude_code_screen.gd;
## the server's side is sidecar/agora_sidecar/terminal.py, DECISIONS 274): the glass says only what the server's record
## says (the sessions, or why the terminal can't be laid here); framing the glass asks for the terminal with the glass's
## rectangle on the window, and only where the server can lay it; focus leaving the terminal lets the glass go, the
## game's window changing asks again, a click in the room leaves; the glass's words stay out of pictures of the window.
## Offline: the connection is fed the server's messages and what the world would send is read from its outbox.
##   godot --headless --path . --script tests/claude_code_terminal_test.gd
const Wait = preload("res://tests/wait.gd")
const Motion = preload("res://scripts/ui/motion.gd")
const ScreenUse = preload("res://scripts/browser/screen_use.gd")

var finished := false

func _initialize() -> void:
	OS.set_environment("AGORA_PORT", "1")
	run.call_deferred()
	watchdog.call_deferred()

func watchdog() -> void:
	await create_timer(120.0).timeout
	if not finished:
		push_error("Claude Code terminal test timed out after an assertion.")
		quit(1)

func shows(sent: Array) -> Array:
	return sent.filter(func(message): return message.get("type") == "terminal" and message.get("action") == "show")

func hides(sent: Array) -> Array:
	return sent.filter(func(message): return message.get("type") == "terminal" and message.get("action") == "hide")

func run() -> void:
	assert(ResourceLoader.exists("res://scenes/nordic_environment.scn"), "Bake the Nordic world first.")
	var scene: Node3D = load("res://scenes/nordic.tscn").instantiate()
	root.add_child(scene)
	await process_frame
	await physics_frame
	var room: Node3D = scene.interiors.rooms.get("claude_code")
	var screen: Node3D = room.screen
	assert(screen.sidecar == scene.sidecar, "The screen hears the world's connection.")
	assert(screen.words.text.begins_with("Not connected"), "Offline, the glass says so: %s" % screen.words.text)
	var sidecar = scene.sidecar
	sidecar.set_process(false)
	var sent: Array = []
	sidecar.outbox = sent
	sidecar.handle(JSON.stringify({"type": "ready", "live": false, "model": "offline-test", "contractors": []}))
	# Sat in the desk chair, as the owner sits.
	var chair: Node3D = null
	for seat: Node3D in scene.seating.seats:
		if seat.screen == screen:
			chair = seat
	Motion.forced = 0
	var player = scene.player
	player.teleport_to(chair.floor_point() + chair.forward() * 0.6, chair.global_position + chair.forward() * 3.0)
	await physics_frame
	scene.seating.sit(chair)
	assert(await Wait.until(self, func(): return scene.seating.phase == "seated", 8.0), "Seated in the desk chair.")
	# Where it can't be done (macOS, another desktop): the glass and C say why; nothing is asked of the server.
	var elsewhere := "Your terminal can be laid on this glass only under Hyprland on Linux. Here, open Claude Code in your own terminal."
	sidecar.handle(JSON.stringify({"type": "terminal", "available": false, "why": elsewhere, "state": "hidden", "reason": "",
		"sessions": [], "sessions_known": true, "sessions_note": ""}))
	assert(screen.words.text.contains("No Claude Code sessions.") and screen.words.text.contains(elsewhere), screen.words.text)
	scene.use_screen()
	await create_timer(ScreenUse.EASE + 0.3).timeout
	assert(screen.framed and shows(sent).is_empty(), "The glass framed, the terminal not asked for where it can't be laid.")
	scene.use_screen()
	await Wait.until(self, func(): return not screen.easing(), 2.0)
	# Where it can: the sessions on the glass, waiting on the owner first, as the server sorted them.
	sidecar.handle(JSON.stringify({"type": "terminal", "available": true, "why": "", "state": "hidden", "reason": "",
		"sessions": [{"name": "fix-ladder", "folder": "~/hyprtown", "state": "waiting", "waiting_for": "permission prompt"},
			{"name": "notes", "folder": "~", "state": "working", "waiting_for": ""}], "sessions_known": true, "sessions_note": ""}))
	var lines: PackedStringArray = screen.words.text.split("\n")
	assert(lines[0] == "Waiting on you (permission prompt) · fix-ladder · ~/hyprtown" and lines[1] == "Working · notes · ~",
		"The glass lists the sessions plainly: %s" % screen.words.text)
	# C: once the view has settled, the glass's rectangle on the window goes to the server.
	scene.use_screen()
	assert(await Wait.until(self, func(): return shows(sent).size() == 1, 3.0), "Framed, the terminal is asked for.")
	var show: Dictionary = shows(sent)[0]
	var size: Vector2i = screen.get_window().size
	assert(show["window"] == [size.x, size.y], "With the window's own size: %s" % [show["window"]])
	var rect := Rect2(show["rect"][0], show["rect"][1], show["rect"][2], show["rect"][3])
	assert(Rect2(Vector2.ZERO, Vector2(size)).encloses(rect), "The glass is inside the window: %s" % rect)
	var fill := maxf(rect.size.x / size.x, rect.size.y / size.y)
	assert(absf(fill - ScreenUse.FILL) < 0.03 and rect.get_center().distance_to(Vector2(size) * 0.5) < 0.02 * size.x,
		"At FILL and in the middle, as the server checks it: %s" % rect)
	sidecar.handle(JSON.stringify({"type": "terminal", "available": true, "state": "shown", "reason": "", "sessions": [], "sessions_known": true}))
	assert(screen.terminal_shown and Input.mouse_mode == Input.MOUSE_MODE_VISIBLE, "Shown, with the mouse free to click it.")
	# The owner clicked into the terminal and then back out: the server saw focus leave and hid it; the view lets go.
	sidecar.handle(JSON.stringify({"type": "terminal", "available": true, "state": "hidden", "reason": "focus", "sessions": [], "sessions_known": true}))
	assert(not screen.framed and hides(sent).is_empty(), "Focus leaving lets the glass go (the server already hid it).")
	await Wait.until(self, func(): return not screen.easing(), 2.0)
	# Again, and the game's window changes size under it: the glass is framed anew and asked for again.
	scene.use_screen()
	assert(await Wait.until(self, func(): return shows(sent).size() == 2, 3.0), "Asked for again.")
	sidecar.handle(JSON.stringify({"type": "terminal", "available": true, "state": "shown", "reason": "", "sessions": [], "sessions_known": true}))
	sidecar.handle(JSON.stringify({"type": "terminal", "available": true, "state": "hidden", "reason": "moved", "sessions": [], "sessions_known": true}))
	assert(screen.framed, "Still at the glass.")
	assert(await Wait.until(self, func(): return shows(sent).size() == 3, 3.0), "The game's window changed: asked for again.")
	sidecar.handle(JSON.stringify({"type": "terminal", "available": true, "state": "shown", "reason": "", "sessions": [], "sessions_known": true}))
	# Its words are kept out of a picture of the window (capture_view hides them for the frame it reads).
	var blanked: Array[Node3D] = sidecar.blank_private()
	assert(blanked.has(screen.words) and not screen.words.visible, "Hidden for the picture's frame.")
	sidecar.unblank(blanked)
	assert(screen.words.visible, "And back after it.")
	# A click in the room (the glass's clicks are the terminal's, outside the game) leaves, and the terminal is hidden.
	var click := InputEventMouseButton.new()
	click.button_index = MOUSE_BUTTON_LEFT
	click.pressed = true
	click.position = Vector2(8, 8)
	screen._input(click)
	assert(not screen.framed and hides(sent).size() == 1, "A click in the room leaves and hides the terminal.")
	# Getting up while it shows hides it too.
	await Wait.until(self, func(): return not screen.easing(), 2.0)
	scene.use_screen()
	assert(await Wait.until(self, func(): return shows(sent).size() == 4, 3.0))
	sidecar.handle(JSON.stringify({"type": "terminal", "available": true, "state": "shown", "reason": "", "sessions": [], "sessions_known": true}))
	scene.seating.stand(true)
	await process_frame
	assert(not screen.framed and hides(sent).size() == 2, "Getting up hides it.")
	Motion.forced = -1
	finished = true
	scene.queue_free()
	await process_frame
	Wait.done(self, "PASS: the glass says only what the server's record says, framing asks for the terminal at the glass's rectangle, focus leaving and clicks in the room let it go, a changed window asks again, and the glass's words stay out of pictures")
