extends RefCounted
## A contractor's conversation, laid out like a calm messaging app. The transcript scrolls in its own region,
## anchored at the bottom so a short conversation sits just above the composer, and stays on the latest message
## until the reader scrolls up ("↓ New messages" then brings them back). The user's messages are bubbles on the
## right; the contractor's replies read as prose under a group header (its avatar, name and, when known, the time)
## on the first message of each run, with consecutive messages grouped. Replies render markdown-lite (bold, lists,
## inline code in Plex Mono, links that open in the agora's Browser, fenced code on its own reader with Copy). A
## tool's result is an event chip, worded from the record and linking to the page it concerns (Approvals, the
## notebook, Work, Contractors), with the record's exact text in its tooltip. The composer below wraps long drafts and
## grows to six lines (Enter sends, Shift+Enter starts a new line). The header, tabs and composer never scroll.
##
## Every state shown comes from an Agora server event: typing dots only between a sent message and its first reply
## event (or while the server says an earlier reply is still running), streamed text exactly as it arrives, tool
## chips only from the record (the server's "event" entries and "tool" events, or the offline model's own "[tool: …]"),
## and failures as they are. There is no Stop button (the server cannot cancel a reply). The saved transcript holds no
## times, so a time is shown only for what this window saw happen (sent, or arriving) in this session. Drafts live in
## memory for the session and are never written to disk.
##
##   ChatPane > HistoryStack > History (history) > ChatLog (log) > UserTurn | AssistantTurn | ToolEvent | Typing | TurnError
##                           > EmptyState [Suggestions], JumpLatest
##            > Composer > [ChatInput (input), Send]
##            > ComposerCaption > [dot, CaptionText], CaptionActions [CaptionStart, CaptionTryAgain, CaptionViewLog,
##                                CaptionKeyHelp], StartCommand
## An AssistantTurn is Reply > [Header (avatar, name, time, test-model mark)] Body > [Text, CodeBlock | EventChip…];
## a ToolEvent is Reply > [Header] EventChip.
const Tokens = preload("res://scripts/ui/tokens.gd")
const UiTheme = preload("res://scripts/ui/theme.gd")
const Kit = preload("res://scripts/ui/kit.gd")
const Motion = preload("res://scripts/ui/motion.gd")
const Records = preload("res://scripts/ui/records.gd")
const Fonts = preload("res://scripts/ui/fonts.gd")
const ChatFormat = preload("res://scripts/ui/chat_format.gd")
const ChartCard = preload("res://scripts/ui/chart_card.gd")
const MicIcon = preload("res://scripts/ui/mic_icon.gd")
const Settings = preload("res://scripts/ui/settings.gd")

## Within this many px of the end counts as reading the latest message (use-stick-to-bottom's threshold).
const SLACK := 70.0
## The composer grows with its text up to this many lines, then scrolls inside.
const MAX_LINES := 6
## A user bubble is at most this share of the column, as in Claude.
const BUBBLE_SHARE := 0.85
## A group header's avatar, and the gap under the header.
const HEADER_AVATAR := 22
const KEY_HINT := "Enter to send · Shift+Enter for a new line"
const START_COMMAND := "uv run --project sidecar agora-sidecar"
## Starters for an empty conversation, one per grant the contractor holds (only those it holds are offered), the
## first three in this order: [capability ("" for plain conversation, which every contractor has), words, sends]. They
## are shaped for ordinary goals (usability fix 1): what it can do, your mail, a helper. A question that only reads is
## sent as it is; one that would write something (a note, a proposal, a task) is put in the composer to finish, and
## nothing is sent until the user sends it.
const SUGGESTIONS := [
	["", "What can you do?", true],
	["mail.brief", "Anything important in my mail?", true],
	["mail.read", "What's new in my mail?", true],
	["contractors.create", "Make me a helper who…", false],
	["agora.status", "What's going on?", true],
	["world.change", "Build …", false],
	["memory.notebook", "Remember that…", false],
]
## Where an event chip's link goes, and its words.
const LINKS := {"approvals": "Work →", "notebook": "Notebook →", "work": "Work →", "contractors": "Contractors →"}

var ui: CanvasLayer
## The contractor this conversation belongs to, or "" when none is on screen.
var contractor := ""
## The Chat tab's whole pane; the contractor page shows and hides it.
var pane: VBoxContainer
## The transcript's own scroll region: the only part of the chat that scrolls.
var history: ScrollContainer
## One row per message (plus tool events, the typing dots and failures), each with "role", "kind" and "text" metadata.
var log: VBoxContainer
var input: TextEdit
var send: Button
## Push-to-talk beside Send (scripts/voice/voice.gd): hold it to talk, or click to start and again to send. Shown only
## while Voice is on. Its mark fills and moves with the sound only while the microphone is open.
var mic_button: Button
var mic_icon: Control
var composer: PanelContainer
var caption: Label
var memory_label: Label
var pending_request := ""
## The reply streaming in (its text, a RichTextLabel), and after it the last reply or failure shown.
var pending_label: Control
## Input stays locked until the saved transcript arrives, so it can't replace a live reply.
var history_loaded := false
## The contractor is still answering a message sent earlier (from this panel or elsewhere).
var remote_busy := false
## Unsent text per contractor, for this session only (never written to disk).
var drafts := {}
## The last transcript the window loaded per contractor, with the turns since, for this session only (in memory, never
## written to disk): offline, the conversation stays readable, greyed, though nothing can be sent (usability fix 14).
var transcripts := {}
## This chat shows the transcript as last loaded because the server is offline.
var showing_last_known := false
## Following the latest message: new text keeps the history at its end until the reader scrolls up.
var follow := true

var _record := {}
var _stack: Control
var _jump: Button
var _empty: Control
var _empty_kind := ""
var _typing: Control
var _caption_dot: Panel
var _caption_command: Control
## The caption's buttons by name: Start (the Agora server), Try again, View log, and How to add a key.
var _caption_actions: HBoxContainer
var _caption_buttons := {}
var _notice := ""
var _memory_title: Label
var _notes_known := false
## The reply row being streamed, its raw text so far, and whether a render is already queued. A tool event ends the
## row; the words after it start the next row of the same group.
var _reply_row: Control
var _raw := ""
## Every word of the reply being streamed, across its rows (for the transcript kept for offline reading).
var _turn_text := ""
var _render_queued := false
## Whether this turn has written any words yet (across its rows).
var _turn_wrote := false
## What the pending request said, so a failure can offer it back.
var _sent_text := ""
## Each row's spacing group ("user" or "assistant"): 8 px within a group, 18 between turns.
var _last_group := ""
var _group_before_typing := ""
## The column the messages wrap to, and the scroll bar's gutter beside it.
var _column := 0.0
var _gutter := 12.0
## Drops key repeats that began before the composer took focus (the held E that opened the panel).
var _repeat_guard := false
var _last_scroll := 0.0
var _scrolling := false
var _jump_tween: Tween
var _dim_tween: Tween
## Rows added while the reader was scrolled up: the pill then says "New messages", not "Latest".
var _unseen := false
## The composer's box at rest and while its field has focus, and the keyboard focus ring drawn around it.
var _box_lit: StyleBox
var _ring: StyleBox
## When this window saw a message happen (sent, or its first words arriving), by contractor, role and text, in unix
## seconds: the transcript holds no times, so these are the only ones shown, and a reload finds them again here.
var _seen := {}
## Wrapping labels inside chips that hug their text up to the column (label, the room the chip takes around it).
var _fits: Array = []
var _chip_styles := {}

func setup(owner_ui: CanvasLayer) -> void:
	ui = owner_ui

## Builds the Chat pane into `parent` for a contractor, restores its draft and asks the server for the
## saved transcript.
func build(parent: Control, contractor_id: String) -> void:
	contractor = contractor_id
	_record = ui.world.contractor_record(contractor_id)
	history_loaded = false
	remote_busy = false
	pending_request = ""
	pending_label = null
	memory_label = null
	follow = true
	_unseen = false
	_notice = ""
	_notes_known = false
	_reply_row = null
	_raw = ""
	_turn_wrote = false
	_sent_text = ""
	_typing = null
	_empty = null
	_empty_kind = ""
	_last_group = ""
	_column = 0.0
	_fits = []
	pane = Kit.column(parent, Tokens.CARD_GAP)
	pane.name = "ChatPane"
	pane.size_flags_vertical = Control.SIZE_EXPAND_FILL
	build_history()
	build_composer()
	build_caption()
	input.text = drafts.get(contractor_id, "")
	put_caret_at_end()
	# Offline: the conversation as last loaded, greyed, to read but not to answer (usability fix 14).
	showing_last_known = not ui.sidecar.is_ready() and transcripts.has(contractor_id)
	if showing_last_known:
		load_history(transcripts[contractor_id])
		log.modulate.a = 0.6
	# Until the History is laid out, wrap to the page's column so nothing is measured unbounded.
	var estimate: float = parent.size.x
	if estimate <= 0.0:
		estimate = ui.content.size.x if ui.content.size.x > 0.0 else ui.modal.size.x - 2.0 * Tokens.PANEL_PAD_H
	set_column(estimate)
	# Relative times ("4 min") age while the page is open: one cheap pass every half minute.
	var clock := Timer.new()
	clock.name = "TimeRefresh"
	clock.wait_time = 30.0
	clock.autostart = true
	clock.timeout.connect(refresh_times)
	pane.add_child(clock)
	refresh_controls()
	on_voice_changed()
	if ui.sidecar.can_talk(contractor_id):
		ui.sidecar.open_contractor(contractor_id)
	focus_soon()

func build_history() -> void:
	# A plain Control: the history fills it and the "↓ Latest" pill floats over it, and neither's size
	# leaks into the window's layout.
	_stack = Control.new()
	_stack.name = "HistoryStack"
	_stack.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_stack.mouse_filter = Control.MOUSE_FILTER_IGNORE
	pane.add_child(_stack)
	history = ScrollContainer.new()
	history.name = "History"
	history.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	# The column never changes width when the scroll bar appears.
	history.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_RESERVE
	# Clicking a message to copy it must not jump the transcript.
	history.follow_focus = false
	history.scroll_hint_mode = ScrollContainer.SCROLL_HINT_MODE_ALL
	_stack.add_child(history)
	# The bar sits in the window's padding, outside the column, so bubbles line up with the tabs and composer.
	_gutter = history.get_v_scroll_bar().get_combined_minimum_size().x + history.get_theme_constant("scrollbar_h_separation")
	history.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	history.offset_right = _gutter
	log = Kit.column(history, Tokens.SAME_ROLE_GAP)
	log.name = "ChatLog"
	log.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	# Bottom-anchored: the log is at least as tall as the history and keeps its messages at its end, so a short
	# conversation sits just above the composer, where new messages arrive, rather than floating at the top.
	log.alignment = BoxContainer.ALIGNMENT_END
	history.resized.connect(func():
		if is_instance_valid(log):
			log.custom_minimum_size.y = floorf(history.size.y))
	# Godot 4.7 wraps fit-content rich text only below a maximum width; the log hands its width to every message.
	log.propagate_maximum_size = true
	var bar := history.get_v_scroll_bar()
	bar.value_changed.connect(on_scrolled)
	bar.changed.connect(on_extent_changed)
	history.gui_input.connect(on_history_input)
	# Measured on the holder, whose width the window alone decides: the History can't shrink while its
	# messages still claim the old width, so its own size would never report the narrower column.
	_stack.resized.connect(fit_column)
	_jump = Kit.button(_stack, "↓ Latest", jump_to_latest, "Floating")
	_jump.name = "JumpLatest"
	_jump.custom_minimum_size.y = 28
	_jump.set_anchors_and_offsets_preset(Control.PRESET_CENTER_BOTTOM, Control.PRESET_MODE_MINSIZE, 16)
	_jump.grow_horizontal = Control.GROW_DIRECTION_BOTH
	_jump.grow_vertical = Control.GROW_DIRECTION_BEGIN
	_jump.pivot_offset_ratio = Vector2(0.5, 1.0)
	_jump.accessibility_name = "Jump to the latest message"
	_jump.hide()

func build_composer() -> void:
	composer = PanelContainer.new()
	composer.name = "Composer"
	composer.theme_type_variation = "ComposerBox"
	pane.add_child(composer)
	# A click anywhere in the box, not only on the text line, puts the caret in the field.
	composer.gui_input.connect(func(event: InputEvent):
		if event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT and is_instance_valid(input):
			input.grab_focus())
	# The field and its buttons share one row; a later voice button (push-to-talk) takes its place beside Send.
	var line := Kit.row(composer, 8)
	line.name = "ComposerRow"
	input = TextEdit.new()
	input.name = "ChatInput"
	input.theme_type_variation = "ComposerInput"
	input.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	# One line sits level with the Send circle; longer drafts grow upward from the box's bottom edge.
	input.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	input.wrap_mode = TextEdit.LINE_WRAPPING_BOUNDARY
	input.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	input.scroll_fit_content_height = true
	# Tab moves on to Send instead of typing a tab.
	input.tab_input_mode = false
	var name := contractor_name()
	input.placeholder_text = "Message %s…" % name
	input.accessibility_name = "Message " + name
	line.add_child(input)
	# The field grows with its text to six lines, then scrolls inside (4.7 caps fit-content height here).
	input.custom_maximum_size.y = MAX_LINES * input.get_line_height()
	input.gui_input.connect(on_key)
	input.text_changed.connect(on_text_changed)
	input.text_set.connect(on_text_changed)
	input.focus_entered.connect(func(): _repeat_guard = true)
	# The field itself is bare, so the box shows focus: a brighter hairline, and the accent ring when the
	# focus came from the keyboard.
	_box_lit = composer.get_theme_stylebox("panel", "ComposerBoxFocus")
	_ring = UiTheme.ring(Tokens.RADIUS_COMPOSER)
	input.focus_entered.connect(show_focus)
	input.focus_exited.connect(show_focus)
	composer.draw.connect(func():
		if is_instance_valid(input) and input.has_focus(true):
			_ring.draw(composer.get_canvas_item(), Rect2(Vector2.ZERO, composer.size)))
	mic_button = Kit.icon_button(line, "", Callable(), "Talk", "")
	mic_button.name = "Talk"
	mic_button.size_flags_vertical = Control.SIZE_SHRINK_END
	mic_icon = MicIcon.new()
	mic_icon.name = "TalkMark"
	mic_icon.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mic_icon.offset_left = 6
	mic_icon.offset_top = 6
	mic_icon.offset_right = -6
	mic_icon.offset_bottom = -6
	mic_button.add_child(mic_icon)
	mic_button.button_down.connect(func():
		if ui.world.voice:
			ui.world.voice.button_down())
	mic_button.button_up.connect(func():
		if ui.world.voice:
			ui.world.voice.button_up())
	send = Kit.icon_button(line, "↑", func(): submit(), "Send message", "Send · Enter")
	send.name = "Send"
	send.theme_type_variation = "IconPrimary"
	send.size_flags_vertical = Control.SIZE_SHRINK_END

func build_caption() -> void:
	var box := Kit.column(pane, 6)
	box.name = "ComposerCaption"
	var line := Kit.row(box, 6)
	line.alignment = BoxContainer.ALIGNMENT_CENTER
	_caption_dot = Kit.status_dot(line, Tokens.OFFLINE)
	caption = Kit.label(line, "", "Caption", Tokens.TERTIARY)
	caption.name = "CaptionText"
	caption.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	caption.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_caption_actions = Kit.row(box, 8)
	_caption_actions.name = "CaptionActions"
	_caption_actions.alignment = BoxContainer.ALIGNMENT_CENTER
	var starter: Node = ui.world.agora_server
	for spec in [["CaptionStart", "Start it", starter.start, "SmallPrimary"],
			["CaptionTryAgain", "Try again", starter.start, "SmallPrimary"],
			["CaptionViewLog", "View log", func(): ui.show_server_log(), "Small"],
			["CaptionKeyHelp", "How to add a key", func(): ui.show_about(), "Small"]]:
		var button := Kit.button(_caption_actions, spec[1], spec[2], spec[3])
		button.name = spec[0]
		_caption_buttons[spec[0]] = button
	_caption_command = Kit.code_chip(box, START_COMMAND)
	_caption_command.name = "StartCommand"
	_caption_command.size_flags_horizontal = Control.SIZE_SHRINK_CENTER

## The page is going away: keep the draft, forget the rest.
func detach() -> void:
	if contractor != "" and is_instance_valid(input):
		drafts[contractor] = input.text
	contractor = ""
	pending_request = ""
	pending_label = null
	_reply_row = null
	_typing = null

# ---- turns --------------------------------------------------------------------------

## One message of the transcript, added at the end. Its role and raw text ride along as metadata for tests and
## tools. `animate` is for messages happening now, not ones loaded from the saved transcript; `at` is when this
## window saw it happen (unix seconds), -1 to look it up among the times seen this session.
func add_turn(role: String, text: String, animate: bool = false, at: float = -1.0) -> Control:
	if role == "event":
		return add_event("", text, false, animate, at)
	var row := MarginContainer.new()
	row.set_meta("role", role)
	row.set_meta("text", text)
	row.set_meta("at", at if at >= 0.0 else seen_at(role, text))
	if role == "user":
		row.name = "UserTurn"
		row.set_meta("kind", "user")
		start_row(row, "user")
		var line := Kit.row(row, 0)
		line.alignment = BoxContainer.ALIGNMENT_END
		var bubble := PanelContainer.new()
		bubble.name = "Bubble"
		bubble.theme_type_variation = "Bubble"
		# Hover says when it was sent, when this window saw it.
		bubble.mouse_filter = Control.MOUSE_FILTER_PASS
		line.add_child(bubble)
		# Plain text: what the user typed is shown exactly, brackets and all.
		var words := Kit.rich(bubble, text, "ChatText", false)
		words.name = "Text"
		# Wraps at the cap and hugs shorter text (a fit-content label reports min(text width, maximum)).
		words.custom_maximum_size.x = bubble_cap()
		row.set_meta("label", words)
		refresh_row_time(row)
		if animate:
			Motion.pop_in(bubble, 0.92, Vector2(1, 1))
	else:
		row.name = "AssistantTurn"
		row.set_meta("kind", "assistant")
		var reply := start_reply_row(row)
		var body := Kit.column(reply, 10)
		body.name = "Body"
		var words := text_block(body)
		words.name = "Text"
		row.set_meta("label", words)
		render_body(row, text)
		if animate:
			row.modulate.a = 0.0
			Motion.fade(row, 1.0, Tokens.MOTION_FADE)
	note_new_row()
	refresh_empty()
	return row

## A tool's result as its own row in the contractor's group: what the record says, as a chip.
func add_event(tool: String, text: String, failed: bool, animate: bool = false, at: float = -1.0) -> Control:
	var row := MarginContainer.new()
	row.name = "ToolEvent"
	row.set_meta("role", "event")
	row.set_meta("kind", "event")
	row.set_meta("text", text)
	row.set_meta("tool", tool)
	row.set_meta("at", at if at >= 0.0 else seen_at("event", text))
	var reply := start_reply_row(row)
	var info := ChatFormat.event(tool, text, failed)
	event_chip(reply, info)
	if str(info.get("chart", "")) != "":
		# make_chart's chart under its chip (scripts/ui/chart_card.gd): drawn live from its record, its marks and sources.
		# The card asks for the chart as this conversation may have it (a private lane's whole only in its own).
		ChartCard.make(reply, str(info["chart"]), ui.sidecar, clampf(_column - reply_stop() - 40.0, 260.0, 520.0), contractor,
			ui.show_contractor.bind(contractor))
	if animate:
		row.modulate.a = 0.0
		Motion.fade(row, 1.0, Tokens.MOTION_FADE)
	note_new_row()
	refresh_empty()
	return row

## The contractor's side of a row: its column, under a group header when it starts the contractor's run of messages.
func start_reply_row(row: MarginContainer) -> VBoxContainer:
	var starts := start_row(row, "assistant")
	row.add_theme_constant_override("margin_right", reply_stop())
	var reply := Kit.column(row, 6)
	reply.name = "Reply"
	if starts:
		group_header(row, reply)
	return reply

## Avatar (the contractor's colour and initial), name, and the time when this window saw it; the test model's mark
## when the reply carries it.
func group_header(row: Control, parent: Control) -> HBoxContainer:
	var header := Kit.row(parent, 8)
	header.name = "Header"
	Kit.avatar(header, _record, HEADER_AVATAR)
	var who := Kit.label(header, contractor_name(), "Label")
	who.name = "Name"
	who.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	# The time and the mark read as one quiet line after the name ("· 4 min · Offline test model").
	var meta := Kit.row(header, 4)
	meta.name = "Meta"
	meta.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	var when := Kit.label(meta, "", "Caption", Tokens.SECONDARY)
	when.name = "Time"
	when.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	when.mouse_filter = Control.MOUSE_FILTER_PASS
	when.hide()
	var mark := Kit.label(meta, "· Offline test model", "Caption", Tokens.SECONDARY)
	mark.name = "TestMark"
	mark.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	mark.tooltip_text = "Written by the offline test model: a canned reply; no AI ran."
	mark.mouse_filter = Control.MOUSE_FILTER_PASS
	mark.hide()
	row.set_meta("header", header)
	refresh_row_time(row)
	return header

## Adds a row to the log with the gap its group needs: 18 between turns, 8 within one. True when it starts a group.
func start_row(row: MarginContainer, group: String) -> bool:
	var gap := 0
	var starts := group != _last_group
	if _last_group != "":
		gap = 0 if not starts else Tokens.TURN_GAP - Tokens.SAME_ROLE_GAP
	row.add_theme_constant_override("margin_top", gap)
	row.set_meta("group", group)
	_last_group = group
	log.add_child(row)
	return starts

func clear_log() -> void:
	for child in log.get_children():
		log.remove_child(child)
		child.queue_free()
	_last_group = ""
	_typing = null
	_reply_row = null
	_fits = []

## A new row while the reader is scrolled up: the pill says there are new messages below.
func note_new_row() -> void:
	if not follow:
		_unseen = true
		update_jump()

# ---- a message's body: prose, code and tool results -------------------------------------------------------------

## Draws `text` into an AssistantTurn's body: its prose and code blocks, and the offline model's inline tool result as
## a chip. Rows are updated in place (a streaming reply redraws once a frame), rebuilding only from the first block
## that changed kind. The first prose block is always the row's "Text" label, so a label held while streaming stays
## the same node.
func render_body(row: Control, text: String) -> void:
	var body: VBoxContainer = row.get_node("Reply/Body")
	var parts := ChatFormat.offline(text)
	var header = row.get_meta("header") if row.has_meta("header") else null
	if header is Control and is_instance_valid(header):
		(header as Control).get_node("Meta/TestMark").visible = parts["test"]
	var blocks := ChatFormat.blocks(parts["body"])
	if parts["tool"] != "":
		blocks.append({"kind": "event", "tool": "", "text": parts["tool"]})
	var words: RichTextLabel = row.get_meta("label")
	var rest := blocks
	if not blocks.is_empty() and blocks[0]["kind"] == "text":
		set_rich(words, blocks[0]["bbcode"])
		words.show()
		rest = blocks.slice(1)
	else:
		set_rich(words, "")
		words.hide()
	# The body's other children, after Text, follow `rest` in order.
	var index := 0
	for block in rest:
		var at := index + 1
		var existing: Control = body.get_child(at) if at < body.get_child_count() else null
		if existing and existing.get_meta("block", "") == block["kind"]:
			match block["kind"]:
				"text":
					set_rich(existing as RichTextLabel, block["bbcode"])
				"code":
					set_code(existing, block["text"], block["lang"])
				"event":
					if existing.get_meta("record", "") != block["text"]:
						replace_child(body, existing, make_block(body, block))
		else:
			while body.get_child_count() > at:
				var gone := body.get_child(body.get_child_count() - 1)
				body.remove_child(gone)
				gone.queue_free()
			make_block(body, block)
		index += 1
	while body.get_child_count() > rest.size() + 1:
		var gone := body.get_child(body.get_child_count() - 1)
		body.remove_child(gone)
		gone.queue_free()

func replace_child(parent: Control, old: Control, new: Control) -> void:
	var at := old.get_index()
	parent.remove_child(old)
	old.queue_free()
	parent.move_child(new, at)

func make_block(body: Control, block: Dictionary) -> Control:
	match block["kind"]:
		"text":
			var words := text_block(body)
			set_rich(words, block["bbcode"])
			return words
		"code":
			return code_block(body, block["text"], block["lang"])
		_:
			var chip := event_chip(body, ChatFormat.event(block.get("tool", ""), block["text"]))
			chip.set_meta("block", "event")
			chip.set_meta("record", block["text"])
			return chip

## A prose block: selectable, links clickable (they open in the agora's Browser, the address shown on hover).
func text_block(parent: Control) -> RichTextLabel:
	var words := Kit.rich(parent, "", "ChatText", true)
	words.set_meta("block", "text")
	words.meta_clicked.connect(open_link)
	words.meta_hover_started.connect(func(meta: Variant): words.tooltip_text = "Open %s in the Browser" % str(meta))
	words.meta_hover_ended.connect(func(_meta: Variant): words.tooltip_text = "")
	return words

func set_rich(words: RichTextLabel, bbcode: String) -> void:
	if words.text != bbcode:
		words.text = bbcode

## Fenced code on its own opaque reader, in Plex Mono, wrapping (never scrolling sideways in a narrow window), with
## its language when given and Copy.
func code_block(parent: Control, text: String, lang: String) -> Control:
	var holder := PanelContainer.new()
	holder.name = "CodeBlock"
	holder.theme_type_variation = "CodeBlock"
	holder.set_meta("block", "code")
	holder.mouse_filter = Control.MOUSE_FILTER_PASS
	parent.add_child(holder)
	var column := Kit.column(holder, 4)
	var top := Kit.row(column, 8)
	top.name = "CodeTop"
	var language := Kit.label(top, lang, "Caption", Tokens.TERTIARY)
	language.name = "Language"
	language.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	language.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	var copy := Kit.button(top, "Copy", Callable(), "InlineQuiet")
	copy.name = "Copy"
	copy.tooltip_text = "Copy this code"
	copy.pressed.connect(func():
		DisplayServer.clipboard_set(str(holder.get_meta("code", "")))
		copy.text = "Copied"
		ui.get_tree().create_timer(1.5).timeout.connect(func():
			if is_instance_valid(copy):
				copy.text = "Copy"))
	var code := Kit.rich(column, "", "BodyText", true)
	code.name = "Code"
	code.autowrap_mode = TextServer.AUTOWRAP_ARBITRARY
	code.add_theme_color_override("default_color", Color(Tokens.INK, 0.92))
	set_code(holder, text, lang)
	return holder

func set_code(holder: Control, text: String, lang: String) -> void:
	if holder.has_meta("code") and holder.get_meta("code") == text:
		return
	holder.set_meta("code", text)
	(holder.find_child("Language", true, false) as Label).text = lang
	var code: RichTextLabel = holder.find_child("Code", true, false)
	code.text = "[code]%s[/code]" % text.replace("[", "[lb]")

## A tool's result as a compact chip: a dot in its tone, the title, its detail, the page it concerns, and for a read
## (whose result can be long) or a refusal its exact words behind Details (usability fix 2: plain words first, the
## technical record one click away). A refusal that names who can help offers to ask them. The tooltip is the
## record's own text.
func event_chip(parent: Control, info: Dictionary) -> PanelContainer:
	var chip := PanelContainer.new()
	chip.name = "EventChip"
	var tone: Color = Tokens.resolve(info["tone"])
	if not _chip_styles.has(tone):
		var style := UiTheme.box(Tokens.FILL_CARD, 12, 12, 7, Color(tone, 0.32), 1)
		style.border_width_top = 0
		style.border_width_right = 0
		style.border_width_bottom = 0
		style.border_width_left = 2
		_chip_styles[tone] = style
	chip.add_theme_stylebox_override("panel", _chip_styles[tone])
	chip.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	chip.mouse_filter = Control.MOUSE_FILTER_PASS
	chip.set_meta("kind", info["kind"])
	if info["kind"] != "read" and info["record"] != "":
		chip.tooltip_text = info["record"]
	parent.add_child(chip)
	var column := Kit.column(chip, 2)
	var top := Kit.row(column, 8)
	top.name = "Top"
	Kit.status_dot(top, info["tone"], 7)
	var title := Kit.label(top, info["title"], "Label")
	title.name = "Title"
	title.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	var link: String = info["link"]
	if link == "work" and not ui.contractor_page.has_work(_record):
		link = ""
	if link != "":
		var go := Kit.button(top, LINKS[link], open_page.bind(link), "InlineLink")
		go.name = "Open"
		go.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	if info["detail"] != "":
		var detail := Kit.rich(column, info["detail"], "BodyText", false)
		detail.name = "Detail"
		detail.add_theme_color_override("default_color", Tokens.resolve(Tokens.SECONDARY))
		detail.add_theme_font_size_override("normal_font_size", 13)
		fit(detail, 34.0)
	if str(info.get("ask", "")) != "" and holder_id(str(info["ask"])) != "":
		var ask := Kit.button(top, "Ask %s →" % info["ask"], ask_instead.bind(holder_id(str(info["ask"]))), "InlineLink")
		ask.name = "AskInstead"
		ask.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		ask.tooltip_text = "Opens %s's chat with your last message ready to send; nothing is sent until you send it" % info["ask"]
	if info["kind"] in ["read", "failed"] and info["record"] != "" and (info["kind"] == "read" or info["record"] != info["detail"]):
		var words := Kit.rich(column, info["record"], "BodyText", false)
		words.name = "Record"
		words.add_theme_color_override("default_color", Tokens.resolve(Tokens.SECONDARY))
		words.add_theme_font_size_override("normal_font_size", 13)
		words.hide()
		fit(words, 34.0)
		var toggle := Kit.button(top, "Details", Callable(), "InlineQuiet")
		toggle.name = "ShowRecord"
		toggle.tooltip_text = "What the tool returned, exactly as the record has it"
		toggle.pressed.connect(func():
			words.visible = not words.visible
			toggle.text = "Hide details" if words.visible else "Details")
	return chip

## The contractor a refusal names as able to help, by its name as the record says it ("" if it isn't here).
func holder_id(holder_name: String) -> String:
	for record in ui.world.contractor_records():
		if str(record.get("name", "")) == holder_name:
			return str(record["id"])
	return ""

## Ask instead: the other contractor's chat opens with your last message in its composer, to send or change; nothing is
## sent by itself.
func ask_instead(other: String) -> void:
	var said := ""
	for row in log.get_children():
		if row.get_meta("role", "") == "user":
			said = str(row.get_meta("text", ""))
	if said != "" and str(drafts.get(other, "")).strip_edges() == "":
		drafts[other] = said
	ui.show_contractor(other)

## A wrapping label inside a chip hugs its text, up to the column less `inset`.
func fit(words: RichTextLabel, inset: float) -> void:
	words.size_flags_horizontal = Control.SIZE_FILL
	words.custom_maximum_size.x = maxf(_column - reply_stop() - inset, 120.0)
	_fits.append([words, inset])

## An event chip's link: the page that holds what the record is about.
func open_page(link: String) -> void:
	match link:
		"approvals":
			ui.show_approvals()
		"notebook":
			ui.show_contractor(contractor, "profile")
		"work":
			ui.show_contractor(contractor, "work")
		"contractors":
			ui.show_directory()

## A link in a reply opens in the agora's Browser (the user's own browser panel), never anywhere by itself; only web
## addresses are links at all (ChatFormat).
func open_link(meta: Variant) -> void:
	var address := str(meta)
	if not (address.begins_with("https://") or address.begins_with("http://")):
		return
	ui.show_browser()
	await ui.get_tree().process_frame
	await ui.get_tree().process_frame
	ui.browser_page.navigate(address)

## The widest text a user bubble may hold: 85 % of the column less the bubble's padding.
func bubble_cap() -> float:
	return floorf(maxf(BUBBLE_SHARE * _column - 28.0, 120.0))

## Replies stop short of the column's right edge on wide columns, as Claude's do (up to 56 px).
func reply_stop() -> int:
	return int(clampf((_column - 384.0) * 0.175, 0.0, 56.0))

## The window changed size (resize, Expand): rewrap every message to the new column.
func fit_column() -> void:
	if is_instance_valid(_stack) and _stack.size.x > 1.0:
		set_column(_stack.size.x)

func set_column(width: float) -> void:
	width = floorf(width)
	if width < 1.0 or width == _column or not is_instance_valid(log):
		return
	_column = width
	log.custom_maximum_size.x = width
	for row in log.get_children():
		match row.get_meta("kind", ""):
			"user":
				(row.get_meta("label") as Control).custom_maximum_size.x = bubble_cap()
			"assistant", "event", "typing":
				row.add_theme_constant_override("margin_right", reply_stop())
	var kept: Array = []
	for entry in _fits:
		if is_instance_valid(entry[0]):
			(entry[0] as Control).custom_maximum_size.x = maxf(_column - reply_stop() - entry[1], 120.0)
			kept.append(entry)
	_fits = kept
	fit_caption()

# ---- times ------------------------------------------------------------------------------------------------------

## When this window saw a message happen, or -1.
func seen_at(role: String, text: String) -> float:
	return _seen.get("%s|%s|%s" % [contractor, role, text.strip_edges()], -1.0)

func mark_seen(role: String, text: String, at: float) -> void:
	_seen["%s|%s|%s" % [contractor, role, text.strip_edges()]] = at

func now() -> float:
	return Time.get_unix_time_from_system()

## A row's time as its header says it ("now", "4 min", "14:02"), and on hover exactly; nothing when unknown.
func refresh_row_time(row: Control) -> void:
	var at: float = row.get_meta("at", -1.0)
	if row.get_meta("kind", "") == "user":
		var bubble := row.find_child("Bubble", true, false) as Control
		if bubble:
			bubble.tooltip_text = ("Sent " + ChatFormat.clock_time(at)) if at >= 0.0 else ""
		return
	var header = row.get_meta("header") if row.has_meta("header") else null
	if not (header is Control and is_instance_valid(header)):
		return
	var when: Label = (header as Control).get_node("Meta/Time")
	when.visible = at >= 0.0
	if at >= 0.0:
		when.text = "· " + ChatFormat.relative_time(at, now())
		when.tooltip_text = ChatFormat.clock_time(at)

func refresh_times() -> void:
	if not is_instance_valid(log):
		return
	for row in log.get_children():
		if row.has_meta("header") or row.get_meta("kind", "") == "user":
			refresh_row_time(row)

# ---- the reply as it arrives -----------------------------------------------------------

## Three pulsing dots under the contractor's header: shown only from a request the server accepted until its first
## reply event, or while the server reports an earlier reply still running.
func show_typing() -> void:
	hide_typing()
	var row := MarginContainer.new()
	row.name = "Typing"
	row.set_meta("kind", "typing")
	_group_before_typing = _last_group
	var reply := start_reply_row(row)
	var dots := Kit.row(reply, 8)
	dots.name = "Dots"
	# One line tall, so the reply's first line takes its place without a jump.
	dots.custom_minimum_size.y = 23
	for index in 3:
		Kit.status_dot(dots, Tokens.INK, 6)
	dots.accessibility_name = "%s is answering" % contractor_name()
	_typing = row
	if Motion.reduced():
		for dot in dots.get_children():
			dot.modulate.a = 0.6
	else:
		row.create_tween().set_loops().tween_method(pulse_dots.bind(dots), 0.0, 1.0, 1.8)
	note_new_row()
	refresh_empty()

## Each dot breathes between 0.29 and full opacity over 1.8 s, 0.2 s behind the one before.
func pulse_dots(phase: float, dots: HBoxContainer) -> void:
	for index in dots.get_child_count():
		var at := phase - index * 0.2 / 1.8
		dots.get_child(index).modulate.a = lerpf(0.29, 1.0, 0.5 - 0.5 * cos(TAU * at))

func hide_typing() -> void:
	if is_instance_valid(_typing):
		log.remove_child(_typing)
		_typing.queue_free()
		_last_group = _group_before_typing
	_typing = null

## Streamed text goes straight into the reply; it is drawn at most once a frame, whatever the delta rate. Blank text
## before any words (the gap the server sends between a tool call's rounds) starts nothing.
func on_delta(text: String) -> void:
	if not is_instance_valid(_reply_row):
		if text.strip_edges() == "":
			return
		hide_typing()
		_raw = ""
		_reply_row = add_turn("assistant", "", true, now())
		pending_label = _reply_row.get_meta("label")
	_raw += text
	_turn_text += text
	if not _render_queued:
		_render_queued = true
		render_reply.call_deferred()

func render_reply() -> void:
	_render_queued = false
	if not is_instance_valid(_reply_row):
		return
	var shown := _raw.strip_edges()
	if shown != "":
		_turn_wrote = true
	_reply_row.set_meta("text", shown)
	render_body(_reply_row, shown)

## A tool ran during the reply (the server's "tool" event): the words so far end, its chip follows, and later words
## start a new message in the same group.
func on_tool(message: Dictionary) -> void:
	if _render_queued:
		render_reply()
	close_reply_row()
	hide_typing()
	var text := str(message.get("text", ""))
	mark_seen("event", text, now())
	add_event(str(message.get("tool", "")), text, bool(message.get("error", false)), true, now())

## The streaming row is finished: remember when it was seen, and let the next words start a new row.
func close_reply_row() -> void:
	if is_instance_valid(_reply_row):
		mark_seen("assistant", str(_reply_row.get_meta("text", "")), float(_reply_row.get_meta("at", now())))
	_reply_row = null
	_raw = ""

## The reply ended: draw the last of it now, and say so when there was nothing to read or the model declined.
func finish_reply(stop_reason: String) -> void:
	hide_typing()
	if _render_queued or is_instance_valid(_reply_row):
		render_reply()
	var wrote := _turn_wrote
	if stop_reason == "refusal" or not wrote:
		if not is_instance_valid(_reply_row):
			_reply_row = add_turn("assistant", "", true, now())
			pending_label = _reply_row.get_meta("label")
		var reply: Node = _reply_row.get_node("Reply")
		if stop_reason == "refusal":
			Kit.label(reply, "The model declined to answer this.", "Caption", Tokens.SECONDARY)
		else:
			Kit.label(reply, "Finished without a written reply.", "Caption", Tokens.SECONDARY)
	close_reply_row()
	_turn_wrote = false

## The message was not answered: a red dot, the reason, and Retry, which offers the text back.
func fail_pending(reason: String) -> void:
	if _render_queued:
		render_reply()
	hide_typing()
	set_body_activity(contractor, "idle")
	var sent := _sent_text if _sent_text != "" else last_user_text()
	var row := MarginContainer.new()
	row.name = "TurnError"
	row.set_meta("kind", "error")
	# It belongs to the message above it, so it keeps that turn's tighter spacing.
	start_row(row, "user")
	var line := Kit.row(row, 8)
	Kit.status_dot(line, Tokens.FAILED)
	var words := Kit.paragraph(line, "Not answered: " + reason, "Callout", Tokens.SECONDARY)
	words.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var again := Kit.button(line, "Retry", retry.bind(sent), "Small")
	again.name = "Retry"
	again.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	again.tooltip_text = "Put the message back in the box. Nothing is sent until you send it."
	if not is_instance_valid(_reply_row):
		pending_label = words
	close_reply_row()
	_turn_wrote = false
	pending_request = ""
	_sent_text = ""
	note_new_row()
	refresh_controls()

## Puts a failed message back in the composer to edit or send again. It never sends by itself: a failed
## turn may already have run tools (a note saved, a task filed), so sending twice could do things twice.
func retry(text: String) -> void:
	if not is_instance_valid(input):
		return
	if input.text.strip_edges() == "":
		input.text = text
		put_caret_at_end()
		drafts[contractor] = text
	refresh_send()
	move_focus_here(ui.get_viewport().gui_get_focus_owner())

func last_user_text() -> String:
	for index in range(log.get_child_count() - 1, -1, -1):
		var row := log.get_child(index)
		if row.get_meta("role", "") == "user":
			return str(row.get_meta("text", ""))
	return ""

## Everything the contractor's side said since the last user message, as the records have it (its replies' raw
## text and its tools' results), one per line: for tests and tools.
func turn_text() -> String:
	var parts := PackedStringArray()
	for index in range(log.get_child_count() - 1, -1, -1):
		var row := log.get_child(index)
		if row.is_queued_for_deletion():
			continue
		if row.get_meta("role", "") == "user":
			break
		if row.has_meta("text"):
			parts.insert(0, str(row.get_meta("text")))
	return "\n".join(parts)

# ---- sending ------------------------------------------------------------------------------

## Sends the composer's text; `extra` marks words the user spoke (scripts/voice/voice.gd). Returns the request's id, or
## "" when nothing was sent.
func submit(extra: Dictionary = {}) -> String:
	if not is_instance_valid(input) or not input.editable:
		return ""
	var text := input.text.strip_edges()
	if text == "":
		return ""
	var request_id: String = ui.sidecar.say(contractor, text, extra)
	if request_id == "":
		# The text stays in the composer, so nothing is lost.
		_notice = "Could not send; the Hyprtown server connection dropped."
		refresh_controls()
		return ""
	_notice = ""
	input.text = ""
	drafts.erase(contractor)
	pending_request = request_id
	_sent_text = text
	_turn_text = ""
	_raw = ""
	_reply_row = null
	_turn_wrote = false
	set_body_activity(contractor, "talk")
	mark_seen("user", text, now())
	# Sending always brings the conversation back to its end.
	follow = true
	_unseen = false
	add_turn("user", text, true)
	show_typing()
	scroll_to_end()
	refresh_controls()
	return request_id

func on_key(event: InputEvent) -> void:
	var key := event as InputEventKey
	if key == null or not key.pressed:
		return
	# A key held since before the composer took focus (the E that opened this panel) arrives as repeats;
	# they never type. The first fresh press ends the guard.
	if key.echo and _repeat_guard:
		input.accept_event()
		return
	if not key.echo:
		_repeat_guard = false
	if key.keycode in [KEY_ENTER, KEY_KP_ENTER] and not input.has_ime_text():
		# Enter (or ⌘ Enter) sends; Shift or Option adds a line. A held Enter sends once.
		if key.shift_pressed or key.alt_pressed:
			if input.editable:
				input.insert_text_at_caret("\n")
		elif not key.echo:
			submit()
		input.accept_event()

func on_text_changed() -> void:
	if contractor != "" and is_instance_valid(input):
		drafts[contractor] = input.text
	refresh_send()
	if ui.world.voice:
		ui.world.voice.composer_edited()

func put_caret_at_end() -> void:
	var last := input.get_line_count() - 1
	input.set_caret_line(last)
	input.set_caret_column(input.get_line(last).length())

func set_body_activity(contractor_id: String, activity: String) -> void:
	var body = ui.world.bodies.get(contractor_id)
	if body != null and is_instance_valid(body) and body.has_method("set_activity"):
		body.set_activity(activity)

## Puts the caret in the composer a frame after the page opens, once it can take a message.
func focus_soon() -> void:
	await ui.get_tree().process_frame
	focus_composer(false)

## `take` also takes focus from another control (a tab the user just chose); otherwise only when nothing has it.
func focus_composer(take: bool) -> void:
	if not is_instance_valid(input) or not input.is_visible_in_tree() or not ui.sidecar.can_talk(contractor):
		return
	var owner := ui.get_viewport().gui_get_focus_owner()
	if take or owner == null or owner == input:
		move_focus_here(owner)

## Focus arriving from code shows only the caret, unless it moves on from a control the keyboard had
## focused: then the ring follows it, so keyboard users can see where they are.
func move_focus_here(owner: Control) -> void:
	if owner == input:
		return
	input.grab_focus(not (owner != null and owner.has_focus(true)))

func show_focus() -> void:
	if not is_instance_valid(composer):
		return
	if input.has_focus():
		composer.add_theme_stylebox_override("panel", _box_lit)
	else:
		composer.remove_theme_stylebox_override("panel")
	composer.queue_redraw()

## A starter from the empty conversation: a question that only reads is sent; one that would write is put in the
## composer to finish ("Remember that " with the caret after it).
func use_suggestion(words: String, sends: bool) -> void:
	if not is_instance_valid(input) or not input.editable:
		return
	if sends:
		input.text = words
		submit()
		return
	input.text = words.trim_suffix("…").trim_suffix(" …").strip_edges(false, true) + " "
	put_caret_at_end()
	refresh_send()
	move_focus_here(ui.get_viewport().gui_get_focus_owner())

# ---- following the latest message -------------------------------------------------------------

## The reader scrolled (or we did). Moving up lets go of the end at once; coming back within SLACK of it
## follows again. A shrinking transcript clamps to the end, which also counts as following.
func on_scrolled(value: float) -> void:
	var bar := history.get_v_scroll_bar()
	var end := bar.max_value - bar.page
	if not _scrolling:
		if value < _last_scroll - 0.5 and value < end - 0.5:
			follow = false
		elif value >= end - SLACK:
			follow = true
			_unseen = false
	_last_scroll = value
	update_jump()

## The transcript grew or the window resized: stay on the latest message while following.
func on_extent_changed() -> void:
	if follow:
		scroll_to_end()
	else:
		update_jump()

func on_history_input(event: InputEvent) -> void:
	var bar := history.get_v_scroll_bar()
	if bar.max_value <= bar.page:
		return
	var wheel_up: bool = event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_WHEEL_UP
	var pan_up: bool = event is InputEventPanGesture and (event as InputEventPanGesture).delta.y < 0.0
	if wheel_up or pan_up:
		# Even a small nudge up means "stop following", before the scroll itself lands.
		follow = false
		if _jump_tween and _jump_tween.is_valid():
			_jump_tween.kill()

func scroll_to_end() -> void:
	if not is_instance_valid(history):
		return
	if _jump_tween and _jump_tween.is_valid():
		_jump_tween.kill()
	var bar := history.get_v_scroll_bar()
	_scrolling = true
	history.scroll_vertical = ceili(bar.max_value)
	_scrolling = false
	_last_scroll = bar.value
	update_jump()

## "↓ Latest" / "↓ New messages": glide to the end and follow again.
func jump_to_latest() -> void:
	follow = true
	_unseen = false
	set_jump_visible(false)
	if Motion.reduced():
		scroll_to_end()
		return
	var bar := history.get_v_scroll_bar()
	if _jump_tween and _jump_tween.is_valid():
		_jump_tween.kill()
	_jump_tween = history.create_tween()
	_jump_tween.tween_property(history, "scroll_vertical", ceili(bar.max_value - bar.page), 0.25).set_trans(Tween.TRANS_QUART).set_ease(Tween.EASE_OUT)
	_jump_tween.tween_callback(scroll_to_end)

func update_jump() -> void:
	if not is_instance_valid(_jump):
		return
	var bar := history.get_v_scroll_bar()
	var shown := not follow and bar.value < bar.max_value - bar.page - 1.0
	if not shown:
		_unseen = false
	_jump.text = "↓ New messages" if _unseen else "↓ Latest"
	_jump.accessibility_name = "Jump to the new messages" if _unseen else "Jump to the latest message"
	set_jump_visible(shown)

func set_jump_visible(shown: bool) -> void:
	if shown == _jump.visible:
		return
	_jump.visible = shown
	if shown and not Motion.reduced():
		_jump.scale = Vector2.ONE * 0.9
		_jump.modulate.a = 0.0
		var tween := _jump.create_tween().set_parallel(true)
		tween.tween_property(_jump, "scale", Vector2.ONE, Tokens.MOTION_FADE).set_trans(Tween.TRANS_QUART).set_ease(Tween.EASE_OUT)
		tween.tween_property(_jump, "modulate:a", 1.0, Tokens.MOTION_FADE)

# ---- states ---------------------------------------------------------------------------------------

## Locks and unlocks the composer and says why, from the connection and the transcript's state.
func refresh_controls() -> void:
	if not is_instance_valid(input):
		return
	var can_talk: bool = ui.sidecar.can_talk(contractor)
	# A server without an API key can't answer: nothing is sent to be refused.
	var no_key: bool = ui.sidecar.key_state() == "missing"
	var open := can_talk and history_loaded and not remote_busy and not no_key
	input.editable = open and pending_request == ""
	refresh_send()
	# A composer that can't take a message for a while is dimmed, as Claude's is. Waiting for a reply is
	# not, and neither is the frame or two the transcript takes to load (its caption says so).
	set_dimmed(not can_talk or remote_busy or no_key)
	refresh_caption(can_talk)
	sync_remote_typing()
	refresh_empty()
	refresh_notebook()

## An earlier reply the server reports still running (from another window, or the phone) shows the dots too, and
## only while the server says so.
func sync_remote_typing() -> void:
	if pending_request != "" or not is_instance_valid(log):
		return
	var answering: bool = remote_busy and history_loaded and ui.sidecar.is_ready()
	if answering and not is_instance_valid(_typing):
		show_typing()
	elif not answering and is_instance_valid(_typing):
		hide_typing()

func refresh_send() -> void:
	if is_instance_valid(send):
		send.disabled = not input.editable or input.text.strip_edges() == ""

## Push-to-talk changed (scripts/voice/voice.gd): the mic button, and the caption while it concerns this chat.
func on_voice_changed() -> void:
	if not is_instance_valid(mic_button) or contractor == "":
		return
	var voice: Node = ui.world.voice
	mic_button.visible = Settings.voice_on()
	var listening: bool = voice != null and voice.phase == "listening"
	mic_icon.live = listening
	if not listening:
		mic_icon.level = 0.0
	var key := Settings.talk_key_name()
	mic_button.tooltip_text = "Click to stop listening and send" if listening else \
		"Hold to talk, or click to start and again to send · or hold %s when you're not typing" % key
	mic_button.accessibility_name = "Stop listening and send" if listening else "Talk"
	refresh_caption(ui.sidecar.can_talk(contractor))

## What push-to-talk is doing, for the caption, while it concerns this chat: [text, dot colour], or [].
func voice_caption() -> Array:
	var voice: Node = ui.world.voice
	if voice == null:
		return []
	match voice.phase:
		"listening":
			var how := "release %s to send" % Settings.talk_key_name() if voice.source == "key" else "click the mic again to send"
			return ["Listening… %s · Esc cancels" % how, Tokens.INFO]
		"hearing":
			return ["Hearing…", Tokens.INFO]
		"confirming":
			if voice.in_composer:
				return ["Sending in %d s · Esc cancels · type to change it first" % ceili(voice.confirm_left), Tokens.INFO]
	if not voice.reply.is_empty() and voice.reply["contractor_id"] == contractor and voice.speaker.playing \
			and voice.speaker.request_id == voice.reply["request_id"]:
		return ["Speaking a summary · Esc stops · the whole reply is above", Tokens.SUCCESS]
	return []

func set_dimmed(dimmed: bool) -> void:
	var target := 0.6 if dimmed else 1.0
	if is_equal_approx(composer.modulate.a, target):
		return
	if _dim_tween and _dim_tween.is_valid():
		_dim_tween.kill()
	if Motion.reduced() or not composer.is_visible_in_tree():
		composer.modulate.a = target
		return
	_dim_tween = composer.create_tween()
	_dim_tween.tween_property(composer, "modulate:a", target, Tokens.MOTION_HOVER)

## One honest line under the composer: what is wrong first, then what is true of this conversation, and
## the keys only when nothing else needs saying.
func refresh_caption(can_talk: bool) -> void:
	if not ui.sidecar.is_ready():
		server_caption()
	elif not can_talk:
		set_caption("This contractor has no persona yet, so it cannot talk.", Tokens.SECONDARY)
	elif ui.sidecar.key_state() == "missing":
		set_caption("The Hyprtown server has no API key, so contractors can't answer.", Tokens.SECONDARY, Tokens.FAILED, false,
			["CaptionKeyHelp"])
	elif not voice_caption().is_empty():
		var said := voice_caption()
		set_caption(said[0], Tokens.SECONDARY, said[1])
	elif _notice != "":
		set_caption(_notice, Tokens.SECONDARY, Tokens.FAILED)
	elif not history_loaded:
		set_caption("Loading conversation…", Tokens.SECONDARY)
	elif remote_busy:
		set_caption("Still answering an earlier message…", Tokens.SECONDARY, Tokens.NEEDS_YOU)
	elif not ui.sidecar.live:
		set_caption("Offline test model: replies are canned; no AI is running.", Tokens.SECONDARY, Tokens.NEEDS_YOU)
	else:
		set_caption(KEY_HINT, Tokens.TERTIARY)

## Offline: Start, or what the world is doing to start the server (scripts/agora_server.gd), or why it didn't.
func server_caption() -> void:
	var starter: Node = ui.world.agora_server
	match starter.state:
		"starting", "restarting":
			set_caption(starter.detail, Tokens.SECONDARY, Tokens.INFO)
		"failed":
			set_caption(starter.detail + ". Or start it in a terminal, in the project folder:", Tokens.SECONDARY, Tokens.FAILED,
				true, ["CaptionTryAgain", "CaptionViewLog"])
		_:
			set_caption(("Offline: you can read this, not send. %s isn't running." if showing_last_known else "%s isn't running.") % Records.HELPER,
				Tokens.SECONDARY, Tokens.OFFLINE, false, ["CaptionStart"])

## `actions` names the caption's buttons to show.
func set_caption(text: String, tone: Color, dot: Variant = null, command: bool = false, actions: Array = []) -> void:
	caption.text = text
	caption.add_theme_color_override("font_color", Tokens.resolve(tone))
	_caption_dot.visible = dot != null
	if dot != null:
		(_caption_dot.get_theme_stylebox("panel") as StyleBoxFlat).bg_color = Tokens.resolve(dot)
	_caption_command.visible = command
	for key in _caption_buttons:
		(_caption_buttons[key] as Button).visible = actions.has(key)
	_caption_actions.visible = not actions.is_empty()
	fit_caption()

## A centred caption with its dot beside it: the label is as wide as its text, and wraps past the column.
func fit_caption() -> void:
	if not is_instance_valid(caption) or caption.text == "":
		return
	var font := caption.get_theme_font("font")
	var natural := font.get_string_size(caption.text, HORIZONTAL_ALIGNMENT_LEFT, -1, caption.get_theme_font_size("font_size")).x
	var room := maxf(_column - (14.0 if _caption_dot.visible else 0.0), 80.0)
	caption.custom_minimum_size.x = minf(ceilf(natural) + 1.0, room)

## What the history shows while it holds no messages: why there is nothing, or an invitation to start with a few
## starters drawn from what the contractor's charter actually lets it do.
func refresh_empty() -> void:
	if not is_instance_valid(_stack):
		return
	var kind := ""
	var has_rows := log.get_children().any(func(row): return not row.is_queued_for_deletion())
	if not has_rows:
		if not ui.sidecar.is_ready():
			kind = "offline"
		elif not ui.sidecar.can_talk(contractor):
			kind = "mute"
		elif history_loaded:
			kind = "empty"
	if kind == _empty_kind:
		return
	_empty_kind = kind
	if is_instance_valid(_empty):
		_stack.remove_child(_empty)
		_empty.queue_free()
	_empty = null
	if kind == "":
		return
	var name := contractor_name()
	match kind:
		"offline":
			_empty = Kit.empty_state(_stack, "Not connected", "The conversation appears when %s is running. %s" % [Records.HELPER, Records.OFFLINE_WHY], _record)
		"mute":
			_empty = Kit.empty_state(_stack, "%s can't talk yet" % name, "It has no persona yet.", _record)
		_:
			_empty = Kit.empty_state(_stack, "Ask %s anything" % name, str(_record.get("role", "")), _record)
			add_suggestions(_empty)
	_empty.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_empty.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_stack.move_child(_empty, _jump.get_index())

## Up to three starters, each for a grant the contractor holds now (the charter the server enforces).
func add_suggestions(box: Control) -> void:
	var grants: Dictionary = ui.sidecar.charter_record(contractor).get("grants", {})
	var chosen := []
	for spec in SUGGESTIONS:
		if spec[0] == "" or (grants.has(spec[0]) and ui.sidecar.capability(spec[0]).get("status", "") == "active"):
			chosen.append(spec)
	if chosen.is_empty():
		return
	var gap := Control.new()
	gap.custom_minimum_size.y = 6
	gap.mouse_filter = Control.MOUSE_FILTER_IGNORE
	box.add_child(gap)
	var flow := Kit.flow(box, 8)
	flow.name = "Suggestions"
	flow.alignment = FlowContainer.ALIGNMENT_CENTER
	flow.mouse_filter = Control.MOUSE_FILTER_IGNORE
	for spec in chosen.slice(0, 3):
		var button := Kit.button(flow, spec[1], use_suggestion.bind(spec[1], spec[2]), "Small")
		button.name = "Suggest_" + (str(spec[0]).replace(".", "_") if spec[0] != "" else "what_can_you_do")
		button.tooltip_text = "Sends this question" if spec[2] else "Puts this in the box to finish; nothing is sent until you send it"

# ---- the memory notebook (shown on the Profile tab) ------------------------------------------------

## The notebook's heading and list, filled from the server's notes; `memory_label` holds the list.
func build_notebook(parent: Control) -> void:
	_memory_title = Kit.label(parent, "Memory notebook", "Subhead")
	memory_label = Kit.paragraph(parent, "", "Callout")
	memory_label.name = "MemoryNotebook"
	refresh_notebook()

func show_notes(notes: Array) -> void:
	_notes_known = true
	if not is_instance_valid(memory_label):
		return
	_memory_title.text = "Memory notebook" if notes.is_empty() else "Memory notebook (%d)" % notes.size()
	if notes.is_empty():
		var record: Dictionary = ui.sidecar.charter_record(contractor)
		if not record.is_empty() and not record.get("grants", {}).has("memory.notebook"):
			# One that holds no notebook: say so rather than promise notes that can never come.
			memory_label.text = "None: the charter gives %s no notebook, so it keeps nothing about you beyond this conversation." % contractor_name()
		else:
			memory_label.text = "Nothing noted yet. Notes %s keeps about you appear here." % contractor_name()
		return
	var lines := PackedStringArray()
	for index in notes.size():
		lines.append("%d. %s" % [index + 1, notes[index]])
	memory_label.text = "\n".join(lines)

func refresh_notebook() -> void:
	if not is_instance_valid(memory_label) or _notes_known:
		return
	if not ui.sidecar.is_ready():
		memory_label.text = "Unknown while the Hyprtown server is offline."
	elif not ui.sidecar.can_talk(contractor):
		memory_label.text = "Unavailable until this contractor can talk."
	else:
		memory_label.text = "Loading…"

# ---- Agora server events ------------------------------------------------------------------------------

## The connection changed: a reply in flight is lost when it drops; the transcript reloads when it returns.
func on_state(state: String) -> void:
	if contractor == "":
		return
	if state != "ready":
		if pending_request != "":
			# The reply was cut off; say so instead of leaving dots and a locked composer forever.
			fail_pending("the Hyprtown server disconnected before answering.")
		remote_busy = false
	else:
		_notice = ""
		if ui.sidecar.can_talk(contractor):
			history_loaded = false
			ui.sidecar.open_contractor(contractor)
	refresh_controls()

## While another reply is still running, check back until it finishes.
func poll_while_busy(contractor_id: String) -> void:
	await ui.get_tree().create_timer(2.5).timeout
	if remote_busy and contractor == contractor_id and ui.sidecar.can_talk(contractor_id):
		ui.sidecar.open_contractor(contractor_id)

## The turn just finished joins the transcript kept for offline reading.
func remember_turn() -> void:
	if not transcripts.has(contractor):
		return
	if _sent_text != "":
		transcripts[contractor].append({"role": "user", "text": _sent_text})
	if _turn_text != "":
		transcripts[contractor].append({"role": "assistant", "text": _turn_text})
	_turn_text = ""

## The saved transcript: messages, and the tools' results between them (role "event", with "tool" and "error").
func load_history(messages: Array) -> void:
	clear_log()
	for entry in messages:
		var role := str(entry.get("role", ""))
		if role == "event":
			add_event(str(entry.get("tool", "")), str(entry.get("text", "")), bool(entry.get("error", false)))
		elif role in ["user", "assistant"]:
			add_turn(role, str(entry.get("text", "")))

func on_message(message: Dictionary) -> void:
	if contractor == "" or message.get("contractor_id", contractor) != contractor:
		return
	match message.get("type"):
		"history":
			# A reply streaming now would be replaced by an older copy of the transcript.
			if pending_request != "":
				return
			var first := not history_loaded
			history_loaded = true
			transcripts[contractor] = (message.get("messages", []) as Array).duplicate(true)
			showing_last_known = false
			log.modulate.a = 1.0
			load_history(message.get("messages", []))
			# What it did on its own at "Do and tell me" (charter v2's reports, oldest first), after the conversation.
			var told: Array = message.get("reports", [])
			for index in range(told.size() - 1, -1, -1):
				add_event("report", str(told[index].get("text", "")), false)
			show_notes(message.get("notes", []))
			remote_busy = message.get("busy", false)
			refresh_controls()
			if remote_busy:
				poll_while_busy(contractor)
			if first:
				focus_composer(false)
		"memory":
			show_notes(message.get("notes", []))
		"delta":
			if pending_request != "" and message.get("request_id") == pending_request:
				on_delta(str(message.get("text", "")))
		"tool":
			if pending_request != "" and message.get("request_id") == pending_request:
				on_tool(message)
		"done":
			if pending_request != "" and message.get("request_id") == pending_request:
				finish_reply(str(message.get("stop_reason", "")))
				remember_turn()
				pending_request = ""
				_sent_text = ""
				set_body_activity(contractor, "idle")
				refresh_controls()
				focus_composer(false)
			elif remote_busy:
				ui.sidecar.open_contractor(contractor)  # an earlier reply finished; show it
		"error":
			if pending_request != "" and message.get("request_id", "") == pending_request:
				fail_pending(str(message.get("message", "")))
			elif not message.has("request_id"):
				# Not about a reply in progress: report it without touching the transcript.
				_notice = str(message.get("message", ""))
				refresh_controls()

func contractor_name() -> String:
	return str(_record.get("name", contractor.capitalize()))
