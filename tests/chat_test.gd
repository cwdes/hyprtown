extends SceneTree
const Levels = preload("res://scripts/charter_levels.gd")  # the file's levels as the modes the server sends
## The contractor page and its chat, headless, from fixtures shaped like the Agora server's messages (no
## server runs): tabs, the history scrolling on its own under a fixed header and composer, messages
## wrapping to the column, following the latest message, the composer's keys and growth, drafts, and the
## honest states (no typing dots without a request, failures with Retry that never resends).
##   godot --headless --path . --script tests/chat_test.gd
## Layout only: this does not judge the look; captures do (see docs/SETUP.md).
const Tokens = preload("res://scripts/ui/tokens.gd")
const Wait = preload("res://tests/wait.gd")
const ChatFormat = preload("res://scripts/ui/chat_format.gd")
const LONG_REPLY := "**Cause:** the fireplace light flickered because its energy was animated from two places at once. " + \
	"The wandering NPC script nudged every OmniLight3D in the workshop, and the fire's own AnimationPlayer set the same " + \
	"light_energy track, so each frame the two fought and the light jumped between them. The fix gives the fire its own " + \
	"light and leaves the others alone, and the bake now checks that no two animations drive one property. Nothing in " + \
	"your world changes until you approve the merge, and the sandboxed smoke test passed with the new light in place."
const LONG_ASK := "Open it. And what was the spending cap on that task? I want to compare it with the fireplace fix from " + \
	"yesterday, because that one ran for a long time and I am not sure whether the helpers were waiting on the bake or on " + \
	"me, and I would like the cap to leave room for a second bake if the first one fails."
const SHORT_ASK := "Did the checks pass?"
var finished := false
var scene: Node3D
var ui: CanvasLayer

func _initialize() -> void:
	# Hermetic: never talk to a sidecar the developer happens to be running.
	OS.set_environment("AGORA_PORT", "1")
	run.call_deferred()
	watchdog.call_deferred()

func watchdog() -> void:
	await create_timer(120.0).timeout
	if not finished:
		push_error("Chat test timed out after an assertion or an unfinished transition.")
		quit(1)

func frames(count: int = 2) -> void:
	for index in count:
		await process_frame

func key(code: Key, unicode: int = 0, shift: bool = false, echo: bool = false) -> InputEventKey:
	var event := InputEventKey.new()
	event.keycode = code
	event.physical_keycode = code
	event.unicode = unicode
	event.pressed = true
	event.shift_pressed = shift
	event.echo = echo
	return event

## Types text into whatever has focus, one key event per character, as a keyboard would.
func type_text(text: String) -> void:
	for character in text:
		var code: int = character.to_upper().unicode_at(0)
		root.push_input(key(code as Key, character.unicode_at(0)))

func feed(message: Dictionary) -> void:
	scene.sidecar.handle(JSON.stringify(message))

func history_fixture() -> Array:
	var messages := []
	for index in 18:
		messages.append({"role": "user", "text": "Question %d about the plaza lamps and the courtyard." % index})
		messages.append({"role": "assistant", "text": "Answer %d: the lamps along the colonnade are warmer now, and the helpers left the benches tidy." % index})
	messages.append({"role": "user", "text": LONG_ASK})
	messages.append({"role": "assistant", "text": LONG_REPLY})
	messages.append({"role": "user", "text": SHORT_ASK})
	messages.append({"role": "assistant", "text": "Yes. The bake and the smoke test passed in the sandbox."})
	return messages

func row_with(text: String) -> Control:
	for row in ui.chat_log.get_children():
		if row.get_meta("text", "") == text:
			return row
	return null

func at_end() -> bool:
	var bar: VScrollBar = ui.chat.history.get_v_scroll_bar()
	return bar.value >= bar.max_value - bar.page - 1.0

func run() -> void:
	scene = load("res://scenes/nordic.tscn").instantiate()
	root.add_child(scene)
	await process_frame
	root.content_scale_size = Vector2i.ZERO
	root.size = Vector2i(1440, 900)
	ui = scene.ui
	scene.sidecar.set_process(false)
	var policy: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://data/charter.json"))
	var records: Array = []
	for record in scene.seed["contractors"]:
		if not policy["grants"].has(record["id"]):
			continue  # not in the charter: the server leaves it out too
		records.append({"id": record["id"], "name": record["name"], "role": record["role"], "description": record["description"],
			"accent": record["accent"], "home_place_id": record["home_place_id"], "origin": "seed", "style": record["style"],
			"slot": -1, "created_by": null, "approved_at": null, "grants": Levels.modes(policy["grants"][record["id"]], policy["capabilities"])})
	feed({"type": "ready", "live": false, "model": "offline-test", "contractors": records.map(func(r): return r["id"])})
	feed({"type": "charter", "capabilities": policy["capabilities"], "delegation": policy["delegation"], "contractors": records})
	await check_tabs()
	await check_history()
	await check_wrap()
	await check_follow()
	await check_keys()
	await check_growth()
	await check_drafts()
	await check_reply_states()
	await check_conversation_view()
	await check_refusal()
	await check_captions()
	await check_run_questions()
	await check_work()
	await check_checkins()
	await check_offline()
	finished = true
	scene.queue_free()
	await process_frame
	Wait.done(self, "PASS: contractor tabs (no Work for Genesis), a history that scrolls alone under a fixed header and composer, messages wrapped to the column (centred when expanded), stick-to-bottom with ↓ Latest and the wheel, Enter/Shift+Enter/echo keys and visible keyboard focus, a composer that grows to six lines, drafts kept across close and Esc, typing dots only for a request, streamed replies, failures with a Retry that refills and never resends, a bottom-anchored log with one header per run, tool results as chips from the record (history events, live tool events, the offline bracket) linking to their page, markdown-lite with code blocks, links and long words wrapped, session-seen times only, typing only while a reply is in flight, ↓ New messages, starters only for held grants, honest captions (busy, server errors, test model, live), the Work tab's actions, its questions (never answerable on a finished run) and Genesis' notes (skipped ones say why, also on the merge card), and offline states")

## Chat, Work and Profile for Builder; no Work tab or card for Genesis, whose place has no workbenches.
func check_tabs() -> void:
	ui.show_contractor("genesis")
	ui.finish_transitions()
	assert(ui.content.find_child("TabChat", true, false) is Button)
	assert(ui.content.find_child("TabProfile", true, false) is Button)
	assert(ui.content.find_child("TabWork", true, false) == null, "Genesis has no benches, so no Work tab.")
	assert(ui.content.find_child("Work", true, false) == null)
	ui.show_contractor("builder", "profile")
	ui.finish_transitions()
	for name in ["TabChat", "TabWork", "TabProfile"]:
		assert(ui.content.find_child(name, true, false) is Button, "Builder's page lacks " + name)
	assert((ui.content.find_child("TabProfile", true, false) as Button).button_pressed)
	assert(ui.content.find_child("ProfilePane", true, false).visible and not ui.chat.pane.visible)
	assert((ui.modal.find_child("PanelSubtitle", true, false) as Label).text == "Construction agency · remembers you between sessions")
	var chips := " ".join(ui.content.find_child("Capabilities", true, false).find_children("*", "Label", true, false).map(func(l): return l.text))
	assert(chips.contains("Changes your world") and not chips.contains("Changes your world · asks you first") and not chips.contains("Drafts new helpers"))  # on its own since DECISIONS 168
	assert(ui.content.find_child("CharterLink", true, false) is Button)
	(ui.content.find_child("TabWork", true, false) as Button).pressed.emit()
	assert(ui.content.find_child("WorkPane", true, false).visible and ui.content.find_child("PlaySample", true, false) is Button)
	(ui.content.find_child("TabChat", true, false) as Button).pressed.emit()
	assert(ui.chat.pane.visible)
	ui.show_contractor("builder")
	ui.finish_transitions()
	await frames()

## The transcript scrolls in its own region: the window's scroll is off, the header and composer are
## outside the history, and a long history opens at its end.
func check_history() -> void:
	assert(not ui.chat_input.editable, "The composer waits for the saved transcript.")
	assert(ui.chat.caption.text.contains("Loading conversation"))
	feed({"type": "history", "contractor_id": "builder", "messages": history_fixture(), "notes": ["Prefers warm light"], "busy": false})
	await frames(4)
	assert(ui.history_loaded and ui.chat_input.editable)
	assert(ui.chat_log.find_child("Typing", false, false) == null, "No typing dots without a request in flight.")
	assert(ui.scroll.vertical_scroll_mode == ScrollContainer.SCROLL_MODE_DISABLED, "The window itself must not scroll the chat.")
	assert(ui.chat_log.get_parent() == ui.chat.history)
	assert(not ui.chat.history.is_ancestor_of(ui.chat_input), "The composer stays outside the history.")
	var header: Control = ui.modal.find_child("PanelHeader", true, false)
	assert(not ui.chat.history.is_ancestor_of(header) and header.get_global_rect().position.y >= ui.modal.get_global_rect().position.y)
	var bar: VScrollBar = ui.chat.history.get_v_scroll_bar()
	assert(bar.max_value > ui.chat.history.size.y, "The fixture should overflow the history.")
	assert(at_end(), "The history opens at the latest message.")
	assert(ui.chat.history.get_global_rect().end.y <= ui.chat.composer.get_global_rect().position.y + 0.5)
	assert(ui.memory_label.text.contains("Prefers warm light"))
	var reply := row_with(LONG_REPLY)
	assert(not (reply.get_meta("label") as RichTextLabel).get_parsed_text().contains("**"), "Markdown is rendered, not shown.")
	assert(ui.chat_log.get_children().all(func(row): return row.has_meta("role") and row.has_meta("text")))

## Messages wrap to the column instead of running off its edge; user bubbles hug short text.
func check_wrap() -> void:
	var column: float = ui.chat_log.size.x
	var reply: RichTextLabel = row_with(LONG_REPLY).get_meta("label")
	assert(reply.get_line_count() > 1 and reply.size.x <= ui.chat.history.size.x, "A long reply wraps within the history.")
	assert(reply.get_global_rect().end.x <= ui.chat_log.get_global_rect().end.x + 0.5)
	var long_ask: RichTextLabel = row_with(LONG_ASK).get_meta("label")
	var bubble: Control = long_ask.get_parent()
	assert(bubble.size.x <= 0.85 * column + 1.0 and long_ask.get_line_count() > 1, "A long message wraps at 85%% of the column (%s of %s)." % [bubble.size.x, column])
	assert(bubble.get_global_rect().end.x >= ui.chat_log.get_global_rect().end.x - 0.5, "User bubbles sit on the right.")
	var short: Control = (row_with(SHORT_ASK).get_meta("label") as Control).get_parent()
	assert(short.size.x < 0.5 * column, "A short bubble hugs its text.")
	# Wider and narrower windows rewrap every message. Expand and Compact animate the window; settle it first.
	ui.toggle_focus()
	ui.finish_transitions()
	await frames(3)
	assert(ui.chat_log.size.x > column and reply.size.x > column * 0.8)
	# Expanded, the conversation reads in one centred column, as Claude's does, not across the whole window.
	var log_rect: Rect2 = ui.chat_log.get_global_rect()
	assert(log_rect.size.x <= 760.5 and absf(log_rect.get_center().x - ui.modal.get_global_rect().get_center().x) <= 1.0)
	assert(ui.chat.composer.get_global_rect().size.x <= 760.5)
	ui.toggle_focus()
	ui.finish_transitions()
	await frames(3)
	assert(is_equal_approx(ui.chat_log.size.x, column) and reply.get_global_rect().end.x <= ui.chat_log.get_global_rect().end.x + 0.5)
	assert(at_end(), "Following keeps the end in view through a resize.")

## Stick to the bottom: scrolling up lets go and offers ↓ Latest; new text then leaves the reader where
## they are; ↓ Latest glides back and follows again.
func check_follow() -> void:
	var history: ScrollContainer = ui.chat.history
	var jump: Button = history.get_parent().get_node("JumpLatest")
	assert(ui.chat.follow and not jump.visible)
	history.scroll_vertical -= 300
	await frames()
	assert(not ui.chat.follow and jump.visible, "Scrolling up stops following and shows ↓ Latest.")
	var before := history.scroll_vertical
	ui.chat.add_turn("assistant", "A reply that arrives while you read further up.")
	await frames(3)
	assert(history.scroll_vertical == before, "New text must not pull the reader down.")
	jump.pressed.emit()
	await Wait.until(self, func(): return ui.chat.follow and at_end() and not jump.visible)
	assert(ui.chat.follow and at_end() and not jump.visible)
	ui.chat.add_turn("user", "And one more.")
	await frames(3)
	assert(at_end(), "Following keeps up with new messages.")
	# A real wheel turn over a message: the event reaches the history through the message's text.
	var wheel := InputEventMouseButton.new()
	wheel.button_index = MOUSE_BUTTON_WHEEL_UP
	wheel.pressed = true
	wheel.factor = 1.0
	wheel.position = history.get_global_rect().get_center()
	wheel.global_position = wheel.position
	var top := history.scroll_vertical
	root.push_input(wheel)
	await frames()
	assert(not ui.chat.follow and history.scroll_vertical < top, "The wheel scrolls the history and lets go of the end.")
	jump.pressed.emit()
	await Wait.until(self, func(): return ui.chat.follow and at_end())
	assert(ui.chat.follow and at_end())

## Enter sends, Shift+Enter adds a line, a held key from before focus types nothing, and shortcuts don't
## fire while typing.
func check_keys() -> void:
	var input: TextEdit = ui.chat_input
	# The composer takes focus on opening, shown as the caret and a brighter box rather than a ring;
	# Tab from the tabs brings the keyboard's ring.
	assert(root.gui_get_focus_owner() == input and not input.has_focus(true), "The composer takes (quiet) focus on opening.")
	assert(ui.chat.composer.has_theme_stylebox_override("panel"))
	(ui.content.find_child("TabProfile", true, false) as Button).grab_focus()
	await frames(1)
	assert(not ui.chat.composer.has_theme_stylebox_override("panel"))
	var tab := InputEventKey.new()
	tab.keycode = KEY_TAB
	tab.physical_keycode = KEY_TAB
	tab.pressed = true
	root.push_input(tab)
	await frames(1)
	assert(root.gui_get_focus_owner() == input and input.has_focus(true), "Tab moves from the tabs to the composer, visibly.")
	input.text = ""
	input.grab_focus()
	await frames()
	assert(root.gui_get_focus_owner() == input)
	root.push_input(key(KEY_E, 101, false, true))
	await frames(1)
	assert(input.text == "", "A key repeat that began before focus (the E that opened the panel) must not type.")
	var rows: int = ui.chat_log.get_child_count()
	type_text("line one")
	root.push_input(key(KEY_ENTER, 0, true))
	await frames(1)
	assert(input.text == "line one\n" and ui.chat_log.get_child_count() == rows and ui.pending_request == "", "Shift+Enter adds a line and sends nothing.")
	root.push_input(key(KEY_ENTER))
	await frames(1)
	assert(ui.chat.caption.text.contains("Could not send") and input.text == "line one\n", "A failed send keeps the text and says why.")
	assert(ui.chat_log.get_child_count() == rows)
	# Printable shortcuts type while the composer has focus: no teleport, no "?" sheet, no walking.
	input.text = ""
	var where: Vector3 = scene.player.global_position
	for pressed in [key(KEY_E, 101), key(KEY_2, 50), key(KEY_SLASH, 63, true)]:
		root.push_input(pressed)
	await frames(2)
	assert(input.text == "e2?", "Typed: " + input.text)
	assert(ui.modal.visible and ui.current_view == "contractor" and scene.player.global_position.is_equal_approx(where))

## The composer wraps and grows to six lines, then scrolls inside.
func check_growth() -> void:
	var input: TextEdit = ui.chat_input
	var line_height := input.get_line_height()
	input.text = "\n".join(PackedStringArray(range(20).map(func(i): return "line %d" % i)))
	await frames(3)
	assert(ui.chat.composer.size.y <= 6 * line_height + 18 + 0.5 and input.get_v_scroll_bar().visible, "Twenty lines cap at six (%s)." % ui.chat.composer.size.y)
	input.text = "one\ntwo"
	await frames(3)
	assert(absf(ui.chat.composer.size.y - (2 * line_height + 18)) <= 2.0, "Two lines are two lines tall (%s)." % ui.chat.composer.size.y)
	input.text = "Also summarise the shader part of the diff in two sentences, please."
	await frames(3)
	assert(input.get_total_visible_line_count() == 2 and input.get_v_scroll_bar().visible == false, "A long draft wraps onto the next line.")
	assert(ui.chat.history.get_global_rect().end.y <= ui.chat.composer.get_global_rect().position.y + 0.5, "The composer grows into the history's space.")
	input.text = ""

## A draft survives closing the panel and Esc, per contractor, in memory only.
func check_drafts() -> void:
	ui.chat_input.text = "draft text"
	ui.close_panel(false)
	ui.show_contractor("builder")
	ui.finish_transitions()
	assert(ui.chat_input.text == "draft text", "Closing keeps the draft.")
	var escape := InputEventKey.new()
	escape.keycode = KEY_ESCAPE
	escape.pressed = true
	scene.player._input(escape)
	ui.finish_transitions()
	assert(not ui.modal.visible)
	ui.show_contractor("genesis")
	ui.finish_transitions()
	assert(ui.chat_input.text == "", "Drafts belong to their contractor.")
	ui.show_contractor("builder")
	ui.finish_transitions()
	assert(ui.chat_input.text == "draft text", "Esc keeps the draft.")
	ui.chat_input.text = ""
	feed({"type": "history", "contractor_id": "builder", "messages": history_fixture(), "notes": [], "busy": false})
	await frames(3)

## Dots only for a request in flight, replies streamed as they arrive (drawn once a frame), refusals and
## failures said plainly, and Retry refilling the composer without sending.
func check_reply_states() -> void:
	var chat = ui.chat
	# Test-only state: a request the server accepted (the socket is closed in this test).
	chat.pending_request = "r1"
	chat.show_typing()
	await frames()
	assert(ui.chat_log.find_child("Typing", false, false) != null)
	var rows: int = ui.chat_log.get_child_count()
	feed({"type": "delta", "request_id": "r1", "contractor_id": "builder", "text": "Three files **changed**. "})
	feed({"type": "delta", "request_id": "r1", "contractor_id": "builder", "text": "The bake passed."})
	assert(ui.chat_log.find_child("Typing", false, false) == null, "The first reply event ends the dots.")
	assert(ui.chat_log.get_child_count() == rows, "The reply takes the dots' place.")
	await frames(1)
	var reply: RichTextLabel = ui.pending_label
	assert(reply.get_parsed_text() == "Three files changed. The bake passed.", reply.get_parsed_text())
	feed({"type": "done", "request_id": "r1", "contractor_id": "builder", "stop_reason": "refusal"})
	assert(ui.pending_request == "" and ui.chat_input.editable)
	var last: Node = ui.chat_log.get_child(ui.chat_log.get_child_count() - 1)
	assert(" ".join(last.find_children("*", "Label", true, false).map(func(l): return l.text)).contains("declined"), "A refusal is said, not hidden.")
	await frames(2)
	assert(at_end())
	# A failure keeps the conversation honest: the reason, and Retry, which never sends by itself.
	chat.pending_request = "x"
	chat.show_typing()
	feed({"type": "error", "request_id": "x", "contractor_id": "builder", "message": "Rate limited by the API. Try again shortly."})
	var failure: Control = ui.chat_log.find_child("TurnError", false, false)
	assert(failure != null and ui.chat_log.find_child("Typing", false, false) == null)
	assert(" ".join(failure.find_children("*", "Label", true, false).map(func(l): return l.text)).contains("Not answered: Rate limited"))
	var retry: Button = failure.find_child("Retry", true, false)
	assert(retry != null and ui.pending_request == "" and ui.chat_input.editable)
	ui.chat_input.text = ""
	var count: int = ui.chat_log.get_child_count()
	retry.pressed.emit()
	assert(ui.chat_input.text == SHORT_ASK and ui.chat_log.get_child_count() == count and ui.pending_request == "", "Retry refills the composer and sends nothing.")
	ui.chat_input.text = "Keep this"
	retry.pressed.emit()
	assert(ui.chat_input.text == "Keep this", "Retry never overwrites a draft.")
	ui.chat_input.text = ""

## Rows by kind, in order (skipping rows on their way out).
func rows_of(kind: String) -> Array:
	return ui.chat_log.get_children().filter(func(row): return not row.is_queued_for_deletion() and row.get_meta("kind", "") == kind)

func has_header(row: Node) -> bool:
	return row.find_child("Header", true, false) != null

## The conversation view: a short conversation sits at the bottom, by the composer; the contractor's runs of messages
## have one header each; tool results from the record (the server's "event" entries, the offline model's "[tool: …]")
## are chips that say what the record says and link to its page; markdown-lite renders (lists, code on its reader,
## links); a long word wraps; a live reply's tool event lands between its words, under one header with the time this
## window saw it; the typing dots show only while a reply is in flight; "↓ New messages" says so; and an empty
## conversation offers starters only for grants the contractor holds.
func check_conversation_view() -> void:
	var long_word := "x".repeat(140)
	var messages := [
		{"role": "user", "text": "Make a coach."},
		{"role": "assistant", "text": "I'll draft one."},
		{"role": "event", "tool": "propose_contractor", "error": false,
			"text": "Submitted for the user's approval. Nothing exists yet; the user decides in their Approvals inbox."},
		{"role": "assistant", "text": "**Coach** is drafted:\n\n- plans runs\n- keeps a log\n\n```gd\nvar x = [1]\n```\nSee https://example.com/a and " + long_word},
		{"role": "user", "text": "remember tea"},
		{"role": "assistant", "text": "[offline test model] Builder heard: remember tea [tool: Saved.]"},
	]
	feed({"type": "history", "contractor_id": "builder", "messages": messages, "notes": [], "busy": false})
	await frames(4)
	var history: ScrollContainer = ui.chat.history
	# Bottom-anchored: the last message ends at the history's bottom edge, with the room left above the first.
	var rows: Array = ui.chat_log.get_children()
	var last: Control = rows[-1]
	assert(history.get_v_scroll_bar().max_value <= history.size.y + 1.0, "This conversation fits without scrolling (%s in %s)." % [history.get_v_scroll_bar().max_value, history.size.y])
	assert(absf(last.get_global_rect().end.y - history.get_global_rect().end.y) <= 2.0, "A short conversation sits by the composer.")
	assert((rows[0] as Control).get_global_rect().position.y > history.get_global_rect().position.y + 16.0,
		"Room above the first message (%s below %s, log %s)." % [(rows[0] as Control).get_global_rect().position.y, history.get_global_rect().position.y, ui.chat_log.size])
	# One header per run of the contractor's messages; the tool's result belongs to its run.
	var replies := rows_of("assistant")
	var events := rows_of("event")
	assert(replies.size() == 3 and events.size() == 1)
	assert(has_header(replies[0]) and not has_header(events[0]) and not has_header(replies[1]) and has_header(replies[2]))
	assert(not has_header(rows_of("user")[0]), "The user's bubbles carry no header.")
	assert((replies[0].find_child("Name", true, false) as Label).text == "Mason")
	assert(not (replies[0].find_child("Time", true, false) as Label).visible, "The transcript holds no times; none is shown for it.")
	var chip: Control = events[0].find_child("EventChip", true, false)
	assert(words_in(chip).contains("Submitted for your approval") and chip.tooltip_text.begins_with("Submitted for the user's approval"),
		"The chip is worded from the record and keeps its exact text: " + words_in(chip))
	# Markdown-lite: lists, a code block on its own reader with Copy, a link, and a long word wrapped in the column.
	var body: Control = replies[1].find_child("Body", true, false)
	var code: Control = body.find_child("CodeBlock", true, false)
	assert(code != null and (code.find_child("Code", true, false) as RichTextLabel).get_parsed_text() == "var x = [1]")
	assert(code.find_child("Copy", true, false) is Button and (code.find_child("Language", true, false) as Label).text == "gd")
	var prose: RichTextLabel = replies[1].get_meta("label")
	assert(prose.get_parsed_text().begins_with("Coach is drafted:") and prose.text.contains("[ul") and not prose.get_parsed_text().contains("**"))
	var after_code: RichTextLabel = body.get_child(body.get_child_count() - 1)
	assert(after_code.text.contains("[url=https://example.com/a]"), "A web address is a link: " + after_code.text)
	assert(after_code.get_global_rect().end.x <= ui.chat_log.get_global_rect().end.x + 0.5 and after_code.get_line_count() > 2, "A long word wraps.")
	# The offline model's inline result: its words without the bracket, the test model named in the header, and a chip.
	var offline: Control = replies[2]
	assert((offline.get_meta("label") as RichTextLabel).get_parsed_text() == "Builder heard: remember tea")
	assert((offline.find_child("TestMark", true, false) as Label).visible)
	var noted: Control = offline.find_child("EventChip", true, false)
	assert(noted != null and words_in(noted).contains("Noted in memory") and noted.find_child("Open", true, false) is Button)
	# The chip's link opens the page it concerns.
	(chip.find_child("Open", true, false) as Button).pressed.emit()
	ui.finish_transitions()
	assert(ui.current_view == "work", "Submitted for your approval → Work, where it waits.")
	ui.show_contractor("builder")
	ui.finish_transitions()
	feed({"type": "history", "contractor_id": "builder", "messages": messages, "notes": [], "busy": false})
	await frames(3)
	# A live reply: dots under a header until the first words; a tool's result between its words, under the one header
	# with the time this window saw it; the dots never outlive the request.
	var chat = ui.chat
	chat.pending_request = "r2"
	chat.add_turn("user", "File a task for the lantern.")
	chat.show_typing()
	var typing: Control = ui.chat_log.find_child("Typing", false, false)
	assert(typing != null and has_header(typing))
	feed({"type": "delta", "request_id": "r2", "contractor_id": "builder", "text": "Filing it."})
	feed({"type": "tool", "request_id": "r2", "contractor_id": "builder", "tool": "propose_task", "error": false,
		"text": "Submitted for the user's approval, with the budget shown. Nothing has started; your helpers begin only once they approve it."})
	feed({"type": "delta", "request_id": "r2", "contractor_id": "builder", "text": "\n\n"})
	feed({"type": "delta", "request_id": "r2", "contractor_id": "builder", "text": "It waits for you."})
	feed({"type": "done", "request_id": "r2", "contractor_id": "builder", "stop_reason": "end_turn"})
	await frames(2)
	assert(ui.chat_log.find_child("Typing", false, false) == null and ui.pending_request == "")
	rows = ui.chat_log.get_children().filter(func(row): return not row.is_queued_for_deletion())
	var tail: Array = rows.slice(rows.size() - 3)
	assert(tail.map(func(row): return row.get_meta("kind")) == ["assistant", "event", "assistant"], str(tail.map(func(row): return row.get_meta("kind"))))
	assert(has_header(tail[0]) and not has_header(tail[1]) and not has_header(tail[2]))
	var when: Label = tail[0].find_child("Time", true, false)
	assert(when.visible and when.text == "· now", "A reply this window saw arrive shows when: " + when.text)
	assert(ui.chat.turn_text().contains("Filing it.") and ui.chat.turn_text().contains("Submitted for the user's approval"))
	# A reply still running elsewhere shows the dots, and only while the server says so.
	feed({"type": "history", "contractor_id": "builder", "messages": messages, "notes": [], "busy": true})
	await frames()
	assert(ui.chat_log.find_child("Typing", false, false) != null)
	feed({"type": "history", "contractor_id": "builder", "messages": messages, "notes": [], "busy": false})
	await frames()
	assert(ui.chat_log.find_child("Typing", false, false) == null)
	# Scrolled up, a new message is announced as such.
	feed({"type": "history", "contractor_id": "builder", "messages": history_fixture(), "notes": [], "busy": false})
	await frames(4)
	history = ui.chat.history
	var jump: Button = history.get_parent().get_node("JumpLatest")
	history.scroll_vertical -= 300
	await frames()
	assert(jump.visible and jump.text == "↓ Latest")
	ui.chat.add_turn("assistant", "Something new.")
	await frames()
	assert(jump.visible and jump.text == "↓ New messages")
	jump.pressed.emit()
	await Wait.until(self, func(): return ui.chat.follow and at_end() and not jump.visible)
	# An empty conversation offers starters for the grants this contractor holds, and nothing else.
	ui.show_contractor("genesis")
	ui.finish_transitions()
	feed({"type": "history", "contractor_id": "genesis", "messages": [], "notes": [], "busy": false})
	await frames(2)
	var starters: Control = ui.content.find_child("Suggestions", true, false)
	assert(starters != null)
	var offered: Array = starters.get_children().map(func(button): return button.name)
	# Shaped for ordinary goals (usability fix 1): what it can do, the mail, a helper.
	assert(offered.map(func(name): return str(name)) == ["Suggest_what_can_you_do", "Suggest_mail_brief", "Suggest_contractors_create"], str(offered))
	var remember: Button = starters.get_children().filter(func(button): return button.name == "Suggest_contractors_create")[0]
	remember.pressed.emit()
	assert(ui.chat_input.text == "Make me a helper who " and ui.pending_request == "", "A starter that writes is only put in the box.")
	ui.chat_input.text = ""
	ui.show_contractor("builder")
	ui.finish_transitions()
	feed({"type": "history", "contractor_id": "builder", "messages": history_fixture(), "notes": [], "busy": false})
	await frames(3)

## The line under the composer says what is true: still answering elsewhere, a server error that belongs to
## no message, the offline test model, or (only when nothing else needs saying) the keys.
func check_captions() -> void:
	assert(ui.chat.caption.text.begins_with("Offline test model"), "The test model is named, not hidden: " + ui.chat.caption.text)
	feed({"type": "history", "contractor_id": "builder", "messages": history_fixture(), "notes": [], "busy": true})
	await frames()
	assert(ui.chat.caption.text.contains("Still answering") and not ui.chat_input.editable, "A reply still running elsewhere locks the composer.")
	feed({"type": "history", "contractor_id": "builder", "messages": history_fixture(), "notes": [], "busy": false})
	await frames()
	assert(ui.chat_input.editable and not ui.chat.caption.text.contains("Still answering"))
	feed({"type": "error", "message": "that contractor is not conversational yet"})
	assert(ui.chat.caption.text == "that contractor is not conversational yet")
	scene.sidecar.live = true
	ui.chat.refresh_controls()
	assert(ui.chat.caption.text == "that contractor is not conversational yet", "A server error stays until something changes.")
	ui.show_contractor("builder")
	ui.finish_transitions()
	feed({"type": "history", "contractor_id": "builder", "messages": history_fixture(), "notes": [], "busy": false})
	await frames()
	assert(ui.chat.caption.text == "Enter to send · Shift+Enter for a new line", "Live, the caption teaches the keys.")
	# A live server without an API key can't answer: nothing is sent to be refused, and the caption says how to fix it.
	var status := {"type": "server", "key": {"state": "missing", "detail": "No API key."}, "restart": {"state": ""}, "code": {"changed": false}}
	feed(status)
	await frames()
	assert(ui.chat.caption.text.contains("no API key") and not ui.chat_input.editable, "Without a key the composer is locked.")
	assert(ui.content.find_child("CaptionKeyHelp", true, false).visible, "The caption offers how to add a key.")
	status["key"] = {"state": "ok", "source": "keychain"}
	feed(status)
	await frames()
	assert(ui.chat_input.editable and ui.chat.caption.text.begins_with("Enter to send"))
	scene.sidecar.live = false
	ui.chat.refresh_controls()

## Work: the questions the lead asked Genesis, from the run's events. One still waiting on a running run offers
## Answer; on a run that has finished it reads as withdrawn, with nothing to press.
func check_run_questions() -> void:
	var run := {"type": "run", "id": "run_q1", "contractor_id": "builder", "title": "Plaza lamps", "source": "task",
		"status": "running", "lead_state": "needs_you", "lead_detail": "Waiting for your answer: Warm or cool?",
		"started_at": "2026-09-29T09:00:00+00:00", "seq": 9, "note": "", "budget_usd": 5.0, "model": "offline-test",
		"helpers": [], "artifacts": [], "usage": {"spent_usd": 0.0, "limit_usd": 5.0, "calls": 3},
		"questions": [
			{"question_id": "q_aaaaaaaa", "status": "answered", "text": "Keep the posts?", "options": [], "decision": "answer",
				"answer": {"text": "Yes, the brief says so.", "by": "genesis"}, "closed_reason": ""},
			{"question_id": "q_bbbbbbbb", "status": "with_you", "text": "Warm or cool?", "options": ["Warm", "Cool"],
				"decision": "to_user", "answer": null, "closed_reason": ""}]}
	feed(run)
	ui.show_contractor("builder", "work")
	ui.finish_transitions()
	await frames()
	var first := ui.content.find_child("RunQuestion_q_aaaaaaaa", true, false) as Control
	var second := ui.content.find_child("RunQuestion_q_bbbbbbbb", true, false) as Control
	assert(first != null and second != null, "A row per question.")
	var first_text := " ".join(first.find_children("*", "Label", true, false).map(func(l): return l.text))
	assert(first_text.contains("Asked Genesis: Keep the posts?") and first_text.contains("Genesis answered: Yes, the brief says so."))
	var second_text := " ".join(second.find_children("*", "Label", true, false).map(func(l): return l.text))
	assert(second_text.contains("Waiting for your answer"))
	assert(second.find_child("AnswerQuestion", true, false) is Button, "A question waiting for you offers Answer.")
	var lead := ui.content.find_child("LeadDetail", true, false) as Label
	assert(lead.text == "Mason · Waiting for your answer", "The question's own row says the words, once: " + lead.text)
	run["status"] = "cancelled"
	run["seq"] = 10
	feed(run)
	await frames()
	second = ui.content.find_child("RunQuestion_q_bbbbbbbb", true, false) as Control
	second_text = " ".join(second.find_children("*", "Label", true, false).map(func(l): return l.text))
	assert(second_text.contains("Withdrawn (the task stopped)"), "Never Answer on a finished run: " + second_text)
	assert(second.find_child("AnswerQuestion", true, false) == null)
	ui.show_contractor("builder")
	ui.finish_transitions()

## Work: the latest run from its snapshot, with the one action that fits it, and nothing claimed that the
## server has not reported.
func check_work() -> void:
	var run := {"type": "run", "id": "run_w1", "contractor_id": "builder", "title": "Warmer lamps", "source": "task",
		"status": "completed", "lead_state": "idle", "lead_detail": "", "started_at": "2026-09-29T10:01:00+00:00", "seq": 3,
		"note": "", "budget_usd": 5.0, "model": "claude-opus-5-5", "branch": "builder/run-w1", "detail": "Waiting for your review in Approvals.",
		"usage": {"spent_usd": 0.42, "limit_usd": 5.0, "calls": 12},
		"helpers": [{"id": "h1", "role": "mason", "label": "Mason", "bench": 0, "state": "gone", "detail": ""}],
		"artifacts": [{"id": "run_w1-a1", "helper_id": "", "kind": "diff", "title": "Change", "body": "diff --git a/x b/x"}],
		"review": {"branch": "builder/run-w1", "base": "aaaa", "sha": "bbbbbbbbcccc", "summary": "**Warmer**, taller lamps.",
			"stat": {"files": ["scripts/nordic/boardwalks.gd"], "added": 1, "removed": 1},
			"checks": {"passed": true, "fake": false, "steps": [{"name": "bake", "passed": true, "seconds": 6.0, "summary": "Baked"}]}}}
	feed(run)
	var payload: Dictionary = run["review"].duplicate(true)
	payload.merge({"run_id": "run_w1", "title": "Warmer lamps"})
	feed({"type": "approvals", "pending": 1, "items": [{"id": "apr_w", "kind": "task.merge", "requested_by": "builder",
		"requested_at": "2026-09-29T10:09:00+00:00", "status": "pending", "summary": "Merge Builder's change: Warmer lamps", "payload": payload}]})
	ui.show_contractor("builder", "work")
	ui.finish_transitions()
	await frames()
	assert(ui.content.find_child("WorkPane", true, false).visible and not ui.chat.pane.visible)
	var review: Button = ui.content.find_child("ReviewInApprovals", true, false)
	assert(review != null and review.theme_type_variation == "Primary", "A change waiting for a merge decision points to Approvals.")
	assert(ui.content.find_child("ViewChange", true, false) is Button and ui.content.find_child("TryChange", true, false) is Button)
	var summary: RichTextLabel = ui.content.find_child("Summary", true, false)
	assert(summary.get_parsed_text() == "Warmer, taller lamps.", "The summary is markdown, rendered.")
	assert(summary.get_global_rect().end.x <= ui.content.find_child("Work", true, false).get_global_rect().end.x + 0.5, "The summary wraps inside its card.")
	run["status"] = "running"
	run["id"] = "run_w2"
	run["started_at"] = "2026-09-29T11:00:00+00:00"
	run.erase("review")
	feed(run)
	var cancel: Button = null
	for button in ui.content.find_children("*", "Button", true, false):
		if button.text == "Cancel run":
			cancel = button
	assert(cancel != null and cancel.theme_type_variation == "Destructive")
	assert(ui.content.find_child("PlaySample", true, false) == null, "No sample while a run is working.")
	# The socket is closed in this test, so the request can't leave: say so rather than "Cancelling…".
	cancel.pressed.emit()
	assert(ui.last_toast.begins_with("Not sent") and cancel.text == "Cancel run" and not cancel.disabled)
	ui.show_contractor("builder")
	ui.finish_transitions()

## Genesis' notes on the Work tab come from the run's check-ins: a note in Genesis' words with its cost, a skipped
## milestone saying why in grey; and the merge card in Approvals carries the review note.
func check_checkins() -> void:
	var run := {"type": "run", "id": "run_w3", "contractor_id": "builder", "title": "Warmer lamps", "source": "task",
		"status": "completed", "lead_state": "idle", "lead_detail": "", "started_at": "2026-09-29T12:01:00+00:00", "seq": 9,
		"note": "", "budget_usd": 5.0, "model": "claude-opus-5-5", "detail": "", "helpers": [], "artifacts": [],
		"usage": {"spent_usd": 0.42, "limit_usd": 5.0, "calls": 12},
		"review": {"branch": "builder/run-w3", "base": "aaaa", "sha": "dddddddd", "summary": "Warmer lamps.",
			"stat": {"files": ["scripts/nordic/boardwalks.gd"], "added": 1, "removed": 1}, "checks": {"passed": true, "steps": []}},
		"checkins": [{"milestone": "checks", "note": "", "usd": 0.0, "skipped": "cap", "at": "2026-09-29T12:05:00+00:00"},
			{"milestone": "review", "note": "Small change, checks passed. Nothing needs you but the merge.", "usd": 0.021,
				"skipped": "", "at": "2026-09-29T12:09:00+00:00"}]}
	feed(run)
	ui.show_contractor("builder", "work")
	ui.finish_transitions()
	await frames()
	var notes: Control = ui.content.find_child("GenesisNotes", true, false)
	assert(notes != null, "The Work tab shows Genesis' notes.")
	var review: Control = notes.find_child("GenesisNote_review", true, false)
	assert(words_in(review).contains("Genesis' note · ready for review") and words_in(review).contains("Nothing needs you but the merge.")
		and words_in(review).contains("$0.02"), words_in(review))
	var checks: Control = notes.find_child("GenesisNote_checks", true, false)
	assert(words_in(checks).contains("Genesis' check-in budget for today is used.") and not words_in(checks).contains("$"),
		"A skipped note says why and costs nothing.")
	var payload: Dictionary = run["review"].duplicate(true)
	payload.merge({"run_id": "run_w3", "title": "Warmer lamps"})
	feed({"type": "approvals", "pending": 1, "items": [{"id": "apr_w3", "kind": "task.merge", "requested_by": "builder",
		"requested_at": "2026-09-29T12:09:00+00:00", "status": "pending", "summary": "Merge Builder's change: Warmer lamps", "payload": payload}]})
	ui.show_approvals()
	ui.finish_transitions()
	await frames()
	var card_note: Control = ui.content.find_child("GenesisNote", true, false)
	assert(card_note != null and words_in(card_note) == "G Genesis' note Small change, checks passed. Nothing needs you but the merge.",
		"The merge card carries Genesis' review note, labelled.")
	# Genesis says it left a note only on the frame that brought one (its time is the run's latest), never for a
	# skipped one, and never for old notes an older run's frame carries.
	var notices = scene.notices
	var heard := func(key: String) -> bool: return notices.said.has(key) or notices.queue.any(func(entry): return entry["key"] == key)
	assert(not heard.call("checkin:run_w3:review"), "A note the frame didn't bring is not news.")
	var fresh: Dictionary = run.duplicate(true)
	fresh["id"] = "run_w4"
	fresh["updated_at"] = fresh["checkins"][1]["at"]
	feed(fresh)
	assert(heard.call("checkin:run_w4:review") and not heard.call("checkin:run_w4:checks"), "A new note is a line; a skipped one is not.")
	ui.show_contractor("builder")
	ui.finish_transitions()

## Every Label's text under a control, in order.
## A refusal reads in plain words (usability fix 5): who can't, what it would need in the charter's words and who can,
## never the capability id in view (it stays in the record, under Details), and "Ask Genesis" opens Genesis' chat with
## the question ready to send, sending nothing by itself.
func check_refusal() -> void:
	var record := "Not permitted: Mailman does not hold mail.brief (Today's important mail). Genesis can do this: the user could ask Genesis."
	var plain := ChatFormat.event("important_mail", record, true)
	assert(plain["title"] == "Mailman can't do that" and plain["detail"] == "That needs “Today's important mail”, which Genesis can do."
		and plain["ask"] == "Genesis" and plain["record"] == record, str(plain))
	var nobody := ChatFormat.event("", "Not permitted: Builder does not hold world.change (Change the world). No contractor holds it; only the user can grant it, by changing the charter.", true)
	assert(nobody["detail"].contains("no one here can do yet") and nobody["ask"] == "", str(nobody))
	var old := ChatFormat.event("", "Not permitted: Mailman does not hold mail.brief.", true)
	assert(old["title"] == "Mailman can't do that" and not old["detail"].contains("mail.brief"), str(old))
	ui.show_contractor("correspondent")
	ui.finish_transitions()
	feed({"type": "history", "contractor_id": "correspondent", "notes": [], "busy": false, "messages": [
		{"role": "user", "text": "Is there anything important in my mail today?"},
		{"role": "event", "tool": "important_mail", "error": true, "text": record}]})
	await frames(3)
	var chip: Control = rows_of("event")[0].find_child("EventChip", true, false)
	var title := (chip.find_child("Title", true, false) as Label).text
	var detail := (chip.find_child("Detail", true, false) as RichTextLabel).get_parsed_text()
	var shown_record: RichTextLabel = chip.find_child("Record", true, false)
	assert(title == "Mailman can't do that" and not (title + detail).contains("mail.brief"), title + " / " + detail)
	assert(not shown_record.visible and shown_record.get_parsed_text() == record, "The exact record waits under Details.")
	var details: Button = chip.find_child("ShowRecord", true, false)
	assert(details.text == "Details")
	details.pressed.emit()
	assert(shown_record.visible and details.text == "Hide details")
	var ask: Button = chip.find_child("AskInstead", true, false)
	assert(ask != null and ask.text == "Ask Genesis →")
	ask.pressed.emit()
	ui.finish_transitions()
	assert(ui.chat_contractor == "genesis" and ui.chat_input.text == "Is there anything important in my mail today?",
		"Genesis' chat opens with the question ready: %s / %s" % [ui.chat_contractor, ui.chat_input.text])
	ui.chat_input.text = ""
	ui.chat.drafts.erase("genesis")
	# Back to Builder's conversation, as the next checks expect.
	ui.show_contractor("builder")
	ui.finish_transitions()
	feed({"type": "history", "contractor_id": "builder", "messages": history_fixture(), "notes": [], "busy": false})
	await frames(3)

func words_in(control: Node) -> String:
	if control == null:
		return ""
	return " ".join(control.find_children("*", "Label", true, false).map(func(label): return label.text))

## Offline: the transcript can't load, the composer is locked and dimmed, and the caption says how to
## start the server; a reply in flight when the connection drops is marked as not answered.
func check_offline() -> void:
	feed({"type": "history", "contractor_id": "builder", "messages": history_fixture(), "notes": [], "busy": false})
	await frames()
	ui.chat.pending_request = "cut"
	ui.chat.show_typing()
	scene.sidecar.state = "offline"
	scene.sidecar.state_changed.emit("offline", "")
	await frames()
	var failure: Control = ui.chat_log.find_child("TurnError", false, false)
	assert(failure != null and " ".join(failure.find_children("*", "Label", true, false).map(func(l): return l.text)).contains("disconnected before answering"))
	assert(ui.chat_log.find_child("Typing", false, false) == null and ui.pending_request == "")
	assert(not ui.chat_input.editable)
	await Wait.until(self, func(): return is_equal_approx(ui.chat.composer.modulate.a, 0.6))
	assert(is_equal_approx(ui.chat.composer.modulate.a, 0.6), "A composer that can't send is dimmed.")
	assert(ui.chat.caption.text.contains("Hyprtown's helper program isn't running") and ui.content.find_child("CaptionStart", true, false).visible,
		"Offline, the caption offers Start.")
	assert(not ui.content.find_child("StartCommand", true, false).visible, "The terminal's command waits for a start that failed.")
	# A start that failed says why, and offers Try again, the log and the terminal's way.
	scene.agora_server.fail("nothing answered on port 1 after 90 seconds")
	await frames()
	assert(ui.chat.caption.text.contains("didn't start") and ui.content.find_child("CaptionTryAgain", true, false).visible)
	assert(ui.content.find_child("CaptionViewLog", true, false).visible and ui.content.find_child("StartCommand", true, false).visible)
	assert(ui.status_chip.text == "Offline", "A failed start is offline, not still starting.")
	scene.agora_server.finish()
	await frames()
	assert((ui.modal.find_child("PanelSubtitle", true, false) as Label).text.ends_with("Offline"))
	# A conversation never loaded this session has nothing to show offline (one that was stays readable, greyed:
	# usability_2_test).
	ui.chat.transcripts.erase("correspondent")
	ui.show_contractor("correspondent")
	ui.finish_transitions()
	await frames()
	var empty: Control = ui.content.find_child("EmptyState", true, false)
	assert(empty != null and " ".join(empty.find_children("*", "Label", true, false).map(func(l): return l.text)).contains("Not connected"))
	assert(ui.content.find_child("CaptionStart", true, false).visible)
	ui.close_panel(false)
