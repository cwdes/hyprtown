extends SceneTree
## A screen hears the world, and Alt+J answers it (DECISIONS 257), with the Agora server's own message shapes and a
## stand-in page that records what it is sent (headless, offline):
##   - what already waits when you sit down is the pill, without a card or a chime; something new is one card and one
##     chime (two at once: "2 need you", still one chime), folding to the pill;
##   - left Alt+J opens the sheet even while a game holds the pointer: the page gets a key-up for what it held (Alt
##     included), is never told to give the pointer back, and hears nothing while the sheet is open; the sheet opens on
##     what just chimed, as Work's own card; Enter never approves; Approve sends Work's message for that card, and a
##     click as the sheet opens or just after it moves on decides nothing (one click never decides two cards);
##   - a card that confirms outside the game shows no Approve (nor "Approve and allow"); a private question no words;
##   - Esc closes it, the mouse is the game's again, and keys pressed in the sheet never reach the page, not even
##     their release; input to the page counts as you being here;
##   - a "tell" find is a quiet line only at a lull, reported previewed; nobody walks while you're at the screen; a
##     publish request counts in the pill without a card or a chime; a click on the pill opens the sheet;
##   - sitting without a screen isn't busy; leaving after a long while with two or more things waiting is one toast,
##     and a find folded into a toast still to come waits for it; after a short session a find whose card showed is
##     passed over and a tell whose line never showed comes; sitting facing a screen that shows a page (not using
##     it) holds walk-overs until you stand up.
##   godot --headless --path . --script tests/screen_notices_test.gd
const Wait = preload("res://tests/wait.gd")
const ScreenNotices = preload("res://scripts/browser/screen_notices.gd")

var finished := false
var scene: Node3D
var ui: CanvasLayer
var use: Node
var notices: Node
var page: StandIn

## The page: records the keys and buttons it is sent, and whether it was asked for the pointer back.
class StandIn extends RefCounted:
	signal cursor_changed(kind: int)
	signal pointer_lock_changed(locked: bool)
	signal fullscreen_changed(on: bool)
	signal editing_changed(on: bool)
	var keys: Array = []
	var buttons: Array = []
	var deltas := 0
	var released := 0
	## Whether it has a picture (a page showing).
	var frame := false
	func get_id() -> int: return 4242
	func set_hidden(_hidden: bool) -> void: pass
	func set_frame_rate(_fps: int) -> void: pass
	func set_focused(_focused: bool) -> void: pass
	func set_zoom(_level: float) -> void: pass
	func mouse_leave() -> void: pass
	func mouse_move(_at: Vector2) -> void: pass
	func mouse_delta(_by: Vector2) -> void: deltas += 1
	func mouse_wheel(_at: Vector2, _by: Vector2) -> void: pass
	func mouse_button(_at: Vector2, button: int, pressed: bool) -> void: buttons.append([button, pressed])
	func key(event: InputEventKey) -> void: keys.append([int(event.physical_keycode), event.pressed])
	func release_pointer() -> void: released += 1
	func is_fullscreen() -> bool: return false
	func exit_fullscreen() -> void: pass
	func is_editing() -> bool: return false
	func can_go_back() -> bool: return false
	func can_go_forward() -> bool: return false
	func is_loading() -> bool: return false
	func get_url() -> String: return "https://example.org/game"
	func get_title() -> String: return "A game"
	func get_cursor() -> int: return 0
	func has_frame() -> bool: return frame
	func get_frame_size() -> Vector2i: return Vector2i(1920, 1080)
	func is_closed() -> bool: return false
	func resize(_size: Vector2i, _scale: float) -> void: pass
	func get_texture() -> Texture2D: return null
	func set_speakers(_left, _right) -> void: pass

func _initialize() -> void:
	OS.set_environment("AGORA_PORT", "1")
	run.call_deferred()
	watchdog.call_deferred()

func watchdog() -> void:
	await create_timer(120.0).timeout
	if not finished:
		push_error("Screen notices test timed out after an assertion.")
		quit(1)

func feed(message: Dictionary) -> void:
	scene.sidecar.handle(JSON.stringify(message))

func frames(count: int = 3) -> void:
	for i in count:
		await process_frame

func sent(kind: String) -> Array:
	return scene.sidecar.outbox.filter(func(m): return str(m.get("type", "")) == kind)

func card(id: String, kind: String, asker: String, summary: String) -> Dictionary:
	return {"id": id, "kind": kind, "requested_by": asker, "status": "pending", "requested_at": "2026-10-17T01:0%s:00+00:00" % id.right(1),
		"summary": summary, "payload": {"run_id": "run_" + id}}

func key(code: Key, pressed: bool, alt := false, location := KEY_LOCATION_UNSPECIFIED) -> void:
	var event := InputEventKey.new()
	event.physical_keycode = code
	event.keycode = code
	event.pressed = pressed
	event.alt_pressed = alt
	event.location = location
	root.push_input(event)

func click_at(at: Vector2) -> void:
	for pressed in [true, false]:
		var event := InputEventMouseButton.new()
		event.button_index = MOUSE_BUTTON_LEFT
		event.pressed = pressed
		event.position = at
		event.global_position = at
		root.push_input(event)
		await frames()

func held(code: Key) -> bool:
	var down := false
	for entry in page.keys:
		if entry[0] == code:
			down = entry[1]
	return down

func sent_to_page(code: Key) -> int:
	return page.keys.filter(func(entry): return entry[0] == code).size()

func run() -> void:
	root.content_scale_size = Vector2i.ZERO
	root.size = Vector2i(1440, 900)
	assert(ResourceLoader.exists("res://scenes/nordic_environment.scn"), "Bake the Nordic world first.")
	scene = load("res://scenes/nordic.tscn").instantiate()
	root.add_child(scene)
	await frames()
	scene.sidecar.set_process(false)
	ui = scene.ui
	scene.sidecar.outbox = []
	feed({"type": "ready", "live": true, "model": "test", "contractors": ["genesis", "builder", "correspondent"]})
	use = scene.screen_use
	notices = use.notices
	ScreenNotices.quiet = false
	await sitting_is_not_busy()
	await the_pill_then_a_card()
	await the_sheet_over_a_game()
	await outside_and_private()
	await a_quiet_line_at_a_lull()
	await shown_cards_pass_over()
	await leaving_after_a_long_while()
	await a_folded_find_waits()
	await a_short_session()
	await watching_a_screen()
	finished = true
	scene.queue_free()
	await process_frame
	Wait.done(self, "PASS: sitting isn't busy; what waits is the pill, something new one card and one chime (two at once too); left Alt+J opens the sheet over a game that keeps its pointer lock, the page let go of its keys and hearing nothing meanwhile; the sheet shows Work's card, Enter never approves, Approve sends Work's message, the next one follows; Esc gives the game its mouse back and the sheet's keys never reach the page; page input is presence; a tell is a quiet line at a lull, previewed, and nobody walks; leaving after a long while is one toast")

func sitting_is_not_busy() -> void:
	var seat: Node3D = scene.seating.find("desk_chair")
	scene.seating.sit_now(seat)
	await frames()
	assert(scene.breakpoints.busy_reason() == "", "Seated with no screen in use isn't busy: %s" % scene.breakpoints.busy_reason())
	# Using the office screen from the chair (a stand-in page on it).
	var screen = scene.browser_screens.find("office")
	page = StandIn.new()
	screen.tabs = [page]
	screen.active = 0
	feed({"type": "approvals", "pending": 1, "items": [card("apr_1", "note.share", "genesis", "Create Coach")]})
	await frames()
	var rang: int = scene.chimes.played.size()
	use.enter(screen, true)
	await frames(5)
	assert(scene.breakpoints.busy_reason() == "screen" and scene.breakpoints.at_screen())
	assert(notices.pill.visible and notices.pill_text.text == "1 needs you", "What waits is the pill: %s" % notices.pill_text.text)
	assert(not notices.card.visible and scene.chimes.played.size() == rang, "No card and no chime for what already waited.")

func the_pill_then_a_card() -> void:
	var rang: int = scene.chimes.played.size()
	feed({"type": "approvals", "pending": 3, "items": [card("apr_1", "note.share", "genesis", "Create Coach"),
		card("apr_2", "note.share", "builder", "Sync"), card("apr_3", "note.share", "correspondent", "Create Clerk")]})
	assert(await Wait.until(self, func(): return notices.card.visible, 3.0), "Something new is a card.")
	assert(notices.card_title.text == "2 need you", "Two at once are one card: %s" % notices.card_title.text)
	assert(scene.chimes.played.size() == rang + 1 and scene.chimes.played.back()["motif"] == "approval", "And one chime.")
	assert(not notices.shown(notices.pill), "The card stands for the pill while it shows.")
	var card_box: Rect2 = notices.card.get_global_rect()
	var middle := Vector2(root.size) * 0.5
	assert(not card_box.has_point(middle) and card_box.position.x > middle.x, "Top right, clear of the middle: %s" % card_box)
	notices._card_until = notices._clock  # fold now
	assert(await Wait.until(self, func(): return notices.pill.visible and not notices.card.visible, 2.0), "It folds to the pill.")
	assert(notices.pill_text.text == "3 need you")

func the_sheet_over_a_game() -> void:
	page.pointer_lock_changed.emit(true)
	await frames()
	assert(use.pointer_locked)
	var before_input: int = scene.sidecar.last_input_msec
	await create_timer(0.05).timeout
	key(KEY_W, true)
	await frames()
	assert(held(KEY_W), "A game holding the pointer gets W.")
	assert(scene.sidecar.last_input_msec > before_input, "Input to the page is you being here.")
	key(KEY_ALT, true, false, KEY_LOCATION_LEFT)
	key(KEY_J, true, true)
	await frames()
	assert(notices.sheet_open(), "Left Alt+J opens the sheet over the game.")
	assert(sent_to_page(KEY_J) == 0, "Alt+J is never the page's.")
	assert(not held(KEY_W) and not held(KEY_ALT), "The page let go of W and Alt: %s" % [page.keys])
	assert(page.released == 0 and use.pointer_locked, "The game keeps its pointer lock, never told.")
	var sheet = notices.sheet
	assert(sheet.body.find_child("Approval_apr_3", true, false) != null or sheet.body.find_child("Approval_apr_2", true, false) != null,
		"It opens on what just chimed, as Work's card.")
	var shown: String = sheet.subject
	var mouse_moves: int = page.deltas
	var motion := InputEventMouseMotion.new()
	motion.relative = Vector2(30, 0)
	root.push_input(motion)
	key(KEY_D, true)
	await create_timer(0.5).timeout
	key(KEY_ENTER, true)
	key(KEY_ENTER, false)
	await frames()
	assert(page.deltas == mouse_moves and sent_to_page(KEY_D) == 0 and sent_to_page(KEY_ENTER) == 0, "The page hears nothing meanwhile.")
	assert(sent("resolve").is_empty(), "Enter never approves.")
	var approve := sheet.body.find_child("Approve", true, false) as Button
	assert(approve != null and approve.focus_mode == Control.FOCUS_NONE, "Approve is there, and never has the focus.")
	# A click in the sheet's first moment (a game's fire button still going) decides nothing: the sheet opens again and
	# is clicked at once.
	key(KEY_ESCAPE, true)
	key(KEY_ESCAPE, false)
	await frames()
	key(KEY_J, true, true)
	await frames(2)
	approve = sheet.body.find_child("Approve", true, false) as Button
	await click_at(approve.get_global_rect().get_center())
	assert(sent("resolve").is_empty(), "A click as the sheet opens decides nothing.")
	key(KEY_J, false, true)
	await create_timer(0.5).timeout
	await click_at(approve.get_global_rect().get_center())
	var resolve: Array = sent("resolve")
	assert(resolve.size() == 1 and resolve[0]["approval_id"] == shown.trim_prefix("card:") and resolve[0]["decision"] == "approve",
		"Approve sends Work's message for that card: %s" % [resolve])
	# The server's update: it was decided; the next one shows, saying it went through.
	var left := ["apr_1", "apr_2", "apr_3"].filter(func(id): return "card:" + id != shown)
	var rang: int = scene.chimes.played.size()
	feed({"type": "approvals", "pending": 2, "items": left.map(func(id): return card(id, "note.share", "genesis", "Create " + id))})
	await frames()
	assert(sheet.subject != shown and sheet.sent.visible, "On to the next, with Sent.")
	assert(scene.chimes.played.size() == rang, "Moving on doesn't chime.")
	# A second click just after (a double click) lands on the next card's Approve: it decides nothing.
	var next_approve := sheet.body.find_child("Approve", true, false) as Button
	await click_at(next_approve.get_global_rect().get_center())
	assert(sent("resolve").size() == 1, "One click never decides two cards: %s" % [sent("resolve")])
	key(KEY_ESCAPE, true)
	await frames()
	assert(not notices.sheet_open(), "Esc closes it.")
	assert(page.released == 0 and use.pointer_locked, "The game has the pointer again, no click needed.")
	key(KEY_D, false)
	key(KEY_ESCAPE, false)
	key(KEY_J, false)
	key(KEY_ALT, false, false, KEY_LOCATION_LEFT)
	await frames()
	assert(sent_to_page(KEY_D) == 0 and sent_to_page(KEY_ESCAPE) == 0 and sent_to_page(KEY_J) == 0,
		"Keys pressed in the sheet never reach the page, nor their release: %s" % [page.keys])
	key(KEY_W, true)
	await frames()
	assert(held(KEY_W), "The page has its keys again.")
	key(KEY_W, false)
	await frames()

## A card that confirms outside the game shows no Approve here (nor "Approve and allow"); a private question no words.
func outside_and_private() -> void:
	var items: Array = scene.sidecar.approvals.get("items", []).duplicate()
	var outside := card("apr_7", "note.share", "builder", "Publish the site")
	outside["confirm_outside"] = "it publishes"
	items.append(outside)
	feed({"type": "approvals", "pending": items.size(), "items": items})
	feed({"type": "questions", "waiting": 1, "items": [{"id": "q_p", "asker": "builder", "status": "with_you", "private": true,
		"text": "SECRET county numbers?", "options": [], "asked_at": "2026-10-17T01:09:00+00:00"}]})
	assert(await Wait.until(self, func(): return notices.shown(notices.card), 3.0))
	var words: Array = notices.pending().filter(func(e): return e["subject"] == "question:q_p").map(func(e): return e["words"])
	assert(words.size() == 1 and not str(words[0]).contains("SECRET"), "A private question's words stay at its desk: %s" % [words])
	assert(not notices.card_text.text.contains("SECRET"))
	key(KEY_ALT, true, false, KEY_LOCATION_LEFT)
	key(KEY_J, true, true)
	key(KEY_J, false, true)
	key(KEY_ALT, false, false, KEY_LOCATION_LEFT)
	await create_timer(0.5).timeout
	assert(notices.sheet_open())
	var sheet = notices.sheet
	sheet.subject = "card:apr_7"
	sheet.render()
	var approve := sheet.body.find_child("Approve", true, false) as Button
	assert(approve == null or not approve.is_visible_in_tree(), "No Approve on a card that confirms outside the game.")
	assert(sheet.body.find_child("ConfirmsOnDesktop", true, false) != null, "Open in Work: it confirms on your desktop.")
	sheet.subject = "question:q_p"
	sheet.render()
	assert(sheet.body.find_child("OpenPrivate", true, false) != null, "A private question: Open in Work.")
	var shown_words := PackedStringArray()
	for label in sheet.body.find_children("*", "Label", true, false):
		shown_words.append((label as Label).text)
	assert(not " ".join(shown_words).contains("SECRET"), "Its words don't show.")
	# "Approve and allow these sites" always confirms outside the game: the sheet never offers it.
	var allow := Button.new()
	allow.name = "ApproveAllow"
	sheet.body.add_child(allow)
	sheet._tame(sheet.body)
	assert(not allow.visible, "No Approve and allow in the sheet.")
	key(KEY_ESCAPE, true)
	key(KEY_ESCAPE, false)
	await frames()
	assert(not notices.sheet_open() and use.pointer_locked, "Closed, and the game still has the pointer.")

## The Mason's job came back (a find of class "tell").
var tell := {"id": "fnd_t", "agent_id": "builder", "walker": "genesis", "subject": "job:jb_1", "class": "tell",
	"message": "Builder finished “Darker room”: the lights are off.", "card": {"kind": "job", "id": "jb_1"},
	"urgency": "normal", "status": "coming", "created_at": "2026-10-17T01:10:00+00:00"}

func a_quiet_line_at_a_lull() -> void:
	var genesis = scene.residents.residents["genesis"]
	feed({"type": "finds", "items": [tell]})
	scene.sidecar.last_input_msec = Time.get_ticks_msec()
	await frames(10)
	assert(not notices.line.visible, "Not while the game holds the pointer and you play.")
	assert(scene.finds.active.has("fnd_t") and scene.finds.active["fnd_t"]["phase"] == "screen", "Nobody walks while you're at the screen.")
	assert(genesis.state != "find")
	page.pointer_lock_changed.emit(false)
	assert(await Wait.until(self, func(): return notices.line.visible, 2.0), "At a lull, a quiet line.")
	assert(notices.line_text.text.contains("lights are off"))
	assert(scene.sidecar.outbox.any(func(m): return m.get("type") == "find" and m.get("action") == "previewed" and m.get("id") == "fnd_t"),
		"Reported previewed.")
	# A card nothing waits on (a publish request) counts in the pill, without a card or a chime.
	await Wait.until(self, func(): return not notices.shown(notices.card), 10.0)
	var rang: int = scene.chimes.played.size()
	var items: Array = scene.sidecar.approvals.get("items", []).duplicate()
	items.append({"id": "apr_9", "kind": "repo.publish", "requested_by": "builder", "status": "pending",
		"requested_at": "2026-10-17T01:12:00+00:00", "summary": "Publish main", "payload": {}})
	feed({"type": "approvals", "pending": items.size(), "items": items})
	await create_timer(ScreenNotices.BURST + 0.3).timeout
	assert(not notices.shown(notices.card) and scene.chimes.played.size() == rang, "A publish request doesn't interrupt.")
	assert(notices.pill_text.text == "%d need you" % notices.pending().size() and notices.pending().size() == items.size() + 1,
		"It counts in the pill: %s" % notices.pill_text.text)
	# The page doesn't hold the pointer: a click on the pill opens the sheet.
	assert(await Wait.until(self, func(): return notices.pill.visible and notices.pill.size.x > 0.0, 2.0))
	var at: Vector2 = notices.pill.get_global_rect().get_center()
	var clicks := page.buttons.size()
	for pressed in [true, false]:
		var click := InputEventMouseButton.new()
		click.button_index = MOUSE_BUTTON_LEFT
		click.pressed = pressed
		click.position = at
		click.global_position = at
		root.push_input(click)
		await frames()
	assert(notices.sheet_open() and page.buttons.size() == clicks, "A click on the pill opens the sheet, never the page's.")
	await create_timer(0.5).timeout
	key(KEY_ESCAPE, true)
	key(KEY_ESCAPE, false)
	await frames()
	assert(not notices.sheet_open())

## A walk-over about a card whose toast already showed, and that still waits on you, isn't said again at the pause.
func shown_cards_pass_over() -> void:
	feed({"type": "finds", "items": [tell, {"id": "fnd_d", "agent_id": "genesis", "walker": "genesis", "subject": "card:apr_1",
		"class": "decide", "message": "Genesis asks you to approve: Create apr_1.", "card": {"kind": "approval", "id": "apr_1"},
		"urgency": "needs_you", "status": "coming", "created_at": "2026-10-17T01:11:00+00:00"}]})
	await frames(3)
	assert(scene.finds.active.has("fnd_d") and scene.finds.active["fnd_d"]["phase"] == "screen", "Held at the screen.")
	assert(ui.hud.announced_approvals.has("apr_1"), "Its card's toast was shown.")
	assert(scene.finds.shown_already("fnd_d", scene.finds.active["fnd_d"]), "Shown, and it still waits on you.")

func leaving_after_a_long_while() -> void:
	notices._began = notices._clock - ScreenNotices.SUMMARY_AFTER - 1.0
	ui.last_toast = ""
	use.leave()
	await frames()
	assert(ui.last_toast.begins_with("While you played: 1 came back · %d need you" % notices.pending().size()), "One toast: %s" % ui.last_toast)
	assert(scene.finds.active["fnd_d"]["phase"] == "shown", "The held card's find is in it too.")
	assert(scene.finds.active["fnd_t"]["phase"] == "shown" and scene.finds.active["fnd_t"].get("key") == ScreenNotices.SUMMARY_KEY,
		"The held find is in that toast; nobody walks.")
	assert(not notices.layer.visible)

## A find folded into a toast still to come waits for it: no countdown, never missed; the page its Open leads to opens it.
func a_folded_find_waits() -> void:
	var screen = scene.browser_screens.find("office")
	use.enter(screen, true)
	await frames(5)
	var later := tell.duplicate()
	later["id"] = "fnd_w"
	later["subject"] = "job:jb_2"
	feed({"type": "finds", "items": [later]})
	await frames(3)
	assert(scene.finds.active["fnd_w"]["phase"] == "screen")
	scene.finds.release_held(true, "not_yet_shown", "since")
	var timer: float = scene.finds.active["fnd_w"]["timer"]
	await create_timer(0.5).timeout
	assert(scene.finds.active.has("fnd_w") and is_equal_approx(scene.finds.active["fnd_w"]["timer"], timer), "It waits, without counting down.")
	assert(scene.finds.handled.get("fnd_w", "") != "unseen")
	use.leave()
	await frames()
	ui.show_since(false)
	await frames(3)
	var opened: bool = scene.sidecar.outbox.any(func(m): return m.get("type") == "find" and m.get("id") == "fnd_w" \
		and m.get("action") == "delivered" and m.get("ack") == "opened")
	assert(opened, "Opened with the page its toast's Open leads to.")
	ui.close_panel(false)

## A short session: nothing folds into a toast. Leaving, a find about a card the overlay showed and that still waits is
## passed over (nobody comes to say it); a tell whose line never showed comes as usual.
func a_short_session() -> void:
	var screen = scene.browser_screens.find("office")
	use.enter(screen, true)
	await frames(5)
	page.pointer_lock_changed.emit(true)
	var items: Array = scene.sidecar.approvals.get("items", []).duplicate()
	items.append(card("apr_8", "note.share", "builder", "Start the lamp run"))
	feed({"type": "approvals", "pending": items.size(), "items": items})
	assert(await Wait.until(self, func(): return notices.displayed("card:apr_8"), 3.0), "Its card showed at the screen.")
	var decide := {"id": "fnd_s", "agent_id": "builder", "walker": "builder", "subject": "card:apr_8", "class": "decide",
		"message": "Builder asks you to start the lamp run.", "card": {"kind": "approval", "id": "apr_8"}, "urgency": "needs_you",
		"status": "coming", "created_at": "2026-10-17T01:20:00+00:00"}
	var untold := tell.duplicate()
	untold["id"] = "fnd_u"
	untold["subject"] = "job:jb_3"
	scene.sidecar.last_input_msec = Time.get_ticks_msec()
	feed({"type": "finds", "items": [decide, untold]})
	await frames(3)
	assert(not notices.shown(notices.line), "The game holds the pointer and you play: its line hasn't shown.")
	use.leave()
	await frames(3)
	assert(scene.finds.handled.get("fnd_s", "") == "shown" and not scene.finds.active.has("fnd_s"), "Passed over: nobody comes.")
	assert(sent("find").any(func(m): return m.get("id") == "fnd_s" and m.get("action") == "shown"), "The server hears it was shown.")
	assert(scene.finds.active.has("fnd_u") and scene.finds.active["fnd_u"]["phase"] != "screen", "The untold one comes as usual.")
	scene.seating.stand(true)
	await frames()

## Sitting facing a screen that shows a page, without using it (the sofa and the TV playing): not busy, toasts come,
## but nobody walks into the view; standing up lets the walk-over come.
func watching_a_screen() -> void:
	var screen = scene.browser_screens.find("office")
	scene.seating.sit_now(scene.seating.find("desk_chair"))
	page.frame = true
	var was: String = screen.state
	screen.state = "live"
	await frames()
	assert(scene.breakpoints.watching() and scene.breakpoints.busy_reason() == "", "Watching: not busy.")
	var coming := tell.duplicate()
	coming["id"] = "fnd_v"
	coming["subject"] = "job:jb_4"
	feed({"type": "finds", "items": [coming]})
	await frames(5)
	assert(scene.finds.active["fnd_v"]["phase"] == "screen" and scene.finds.active["fnd_v"]["why"] == "watching", "It waits out of view.")
	scene.seating.stand(true)
	await frames(5)
	assert(scene.finds.active.has("fnd_v") and scene.finds.active["fnd_v"]["phase"] != "screen", "Standing up, it comes.")
	screen.state = was
	page.frame = false
