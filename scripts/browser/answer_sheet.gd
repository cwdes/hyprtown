extends RefCounted
## The answer sheet (DECISIONS 257): left Alt+J at a screen opens it over the page, top centre, in the Kit's glass, and
## answers what needs you without leaving the screen. It shows one thing at a time, as Work shows it, opening on what
## the overlay's card last named (screen_notices.gd), with ‹ › (or Left and Right) through the rest, oldest first:
## - a card is Work's own card (approvals.gd approval_card(), its "what to know" lines and the job it belongs to,
##   DECISIONS 250), and Approve / Reject send Work's exact message for that card's id (sidecar_client resolve(); the
##   server refuses a card that was replaced). A card confirmed outside the game (outside.py: a publish, a permission
##   raise, a new project, the Lab's merges) shows no Approve here, only Open in Work with "Confirms on your desktop", so
##   no desktop page pops up over a game;
## - Genesis' question is Work's question card (questions.gd: one of its answers, or yours typed, by its own message);
## - a job's question, or a job waiting on you, is Work's card for the job (work.gd asks_card(): your typed answer is
##   your entry on its board item, which is what the job waits for);
## - a private lane's question shows only who asks and Open in Work.
## Anything on a card that would open a page (its job, the agent's chat, the pictures) leaves the screen first and then
## opens it, as Open in Work does at the item: no page opens over a screen in use. With nothing waiting it shows the last
## CAME_BACK things that came back, each with Open.
## While it is open the page hears nothing (screen_use.gd holds back its input and keeps a game's pointer lock); Esc,
## Alt+J or a click beside it closes it, and the page has the keys and the pointer again. No button takes the focus,
## and Enter only sends a typed answer (a field's), never Approve.
##   AnswerSheet > SheetColumn [SheetHead [Eyebrow, Sent, Previous, Next, CloseSheet], SheetScroll > SheetBody [the
##     item's card | Private | NothingNeedsYou, CameBack [Back_<job>...]], SheetFoot [SheetHint, OpenInWork]]
const Kit = preload("res://scripts/ui/kit.gd")
const Tokens = preload("res://scripts/ui/tokens.gd")
const Records = preload("res://scripts/ui/records.gd")
const Settings = preload("res://scripts/ui/settings.gd")
const Motion = preload("res://scripts/ui/motion.gd")

const WIDTH := 560.0
## Room kept under the sheet (the screen's hint line at the bottom).
const BOTTOM_ROOM := 96.0
const CAME_BACK := 3
## Presses in the sheet's first moment are the game's hands still moving: ignored (screen_use.gd).
const SETTLE := 0.4
## "Sent" shows this long after what was on show settled.
const SENT_SECONDS := 3.0
## Buttons on Work's cards that act in place (they send a message, or show more of the card, or leave the screen for Work
## themselves); every other one would open a page, and leaves the screen first. "Approve and allow these sites" isn't
## offered here: it always confirms outside the game (outside.py), so it is Work's.
const IN_PLACE := ["Approve", "Reject", "SendAnswer", "Details", "Undo", "OpenPrivate"]
const NOT_HERE := ["ApproveAllow"]

var notices: Node
var ui
var panel: PanelContainer
var surface: Control
var eyebrow: Label
var sent: PanelContainer
var previous: Button
var next: Button
var scroll: ScrollContainer
var body: VBoxContainer
var hint: Label
var open_work: Button
## The subject on show ("" for nothing waiting), what it was built from, and where it stood in the list.
var subject := ""
var _signature := "~"
var _index := 0
var _opened_msec := 0
## When the item on show last changed (a press just after, meant for the one before, is ignored: screen_use.gd).
var _changed_msec := 0
var _sent_until := 0.0
var _clock := 0.0
## The world's toasts don't show at a screen: what one says while the sheet is open ("Decision sent.", "Write your answer
## first.") shows in its foot a moment instead.
var _toast_seen := ""
var _toast_until := 0.0

func setup(owner: Node, root: Control) -> void:
	notices = owner
	ui = owner.ui
	panel = PanelContainer.new()
	panel.name = "AnswerSheet"
	panel.theme_type_variation = "GlassPanel"
	panel.mouse_filter = Control.MOUSE_FILTER_STOP
	panel.visible = false
	root.add_child(panel)
	var column := Kit.column(panel, 10)
	column.name = "SheetColumn"
	var head := Kit.row(column, 8)
	head.name = "SheetHead"
	eyebrow = Kit.label(head, "", "Eyebrow", Tokens.SECONDARY)
	eyebrow.name = "Eyebrow"
	eyebrow.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	sent = Kit.chip(head, "Sent", Tokens.SUCCESS)
	sent.name = "Sent"
	sent.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	sent.visible = false
	Kit.spacer(head)
	previous = Kit.icon_button(head, "‹", step.bind(-1), "Previous", "Previous · Left")
	previous.name = "Previous"
	next = Kit.icon_button(head, "›", step.bind(1), "Next", "Next · Right")
	next.name = "Next"
	var close_button := Kit.icon_button(head, "×", func(): notices.screen_use.close_sheet(), "Close",
		"Back to the page · Esc or %s" % Settings.answer_chord_name())
	close_button.name = "CloseSheet"
	for button in [previous, next, close_button]:
		button.theme_type_variation = "IconGhost"
		button.focus_mode = Control.FOCUS_NONE
	scroll = ScrollContainer.new()
	scroll.name = "SheetScroll"
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	column.add_child(scroll)
	body = Kit.column(scroll, Tokens.CARD_INNER)
	body.name = "SheetBody"
	body.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var foot := Kit.row(column, 8)
	foot.name = "SheetFoot"
	hint = Kit.label(foot, "", "Caption", Tokens.SECONDARY)
	hint.name = "SheetHint"
	hint.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	hint.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	hint.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	open_work = Kit.button(foot, "Open in Work", _open_in_work, "Small")
	open_work.name = "OpenInWork"
	open_work.focus_mode = Control.FOCUS_NONE
	open_work.tooltip_text = "Leaves the screen and opens Work at this"
	surface = ui.add_glass(panel, Tokens.RADIUS_PANEL, "panel")
	surface.visible = false

func is_open() -> bool:
	return panel != null and panel.visible

## Seconds since it opened (presses in its first SETTLE are ignored).
func age() -> float:
	return (Time.get_ticks_msec() - _opened_msec) / 1000.0

## Seconds since it opened or the item on show changed: a click in the first SETTLE of either is ignored, so one click
## (or a double click, or a game's fire button still going) never decides two things.
func settled() -> float:
	return (Time.get_ticks_msec() - maxi(_opened_msec, _changed_msec)) / 1000.0

func contains(control: Control) -> bool:
	return control != null and panel.is_ancestor_of(control)

func rect() -> Rect2:
	return panel.get_global_rect()

## Opens on `focus` when it still waits, else the oldest; with nothing waiting, what came back.
func open(focus: String) -> void:
	subject = focus
	_index = 0
	_signature = "~"
	_opened_msec = Time.get_ticks_msec()
	_sent_until = 0.0
	_toast_seen = str(ui.get("last_toast"))
	_toast_until = 0.0
	sent.visible = false
	panel.visible = true
	panel.modulate.a = 0.0
	var fade := Tokens.MOTION_REDUCED_FADE if Motion.reduced() else Tokens.MOTION_FADE
	panel.create_tween().tween_property(panel, "modulate:a", 1.0, fade)
	render()

func close() -> void:
	if panel == null or not panel.visible:
		return
	var focus := panel.get_viewport().gui_get_focus_owner() if panel.is_inside_tree() else null
	if focus != null and panel.is_ancestor_of(focus):
		focus.release_focus()
	panel.visible = false
	subject = ""
	_signature = "~"
	for child in body.get_children():
		child.queue_free()

## A record behind it changed: the item on show is rebuilt only when it changed (a typed answer keeps its place);
## gone (decided or answered, here or anywhere), the next one shows, with "Sent" a moment.
func records_changed() -> void:
	if is_open():
		render()

func step(by: int) -> void:
	var items: Array[Dictionary] = notices.pending()
	if items.size() < 2:
		return
	var index := _find(items, subject)
	index = clampi((index if index >= 0 else _index) + by, 0, items.size() - 1)
	subject = str(items[index]["subject"])
	render()

func process(delta: float) -> void:
	_clock += delta
	if sent.visible and _clock >= _sent_until:
		sent.visible = false
	var said := str(ui.get("last_toast"))
	if said != _toast_seen:
		_toast_seen = said
		_toast_until = _clock + SENT_SECONDS
	if _clock < _toast_until and said != "":
		hint.text = said
		return
	var locked: bool = bool(notices.screen_use.get("pointer_locked"))
	var back := "the game" if locked else "the page"
	hint.text = "Esc or %s: back to %s" % [Settings.answer_chord_name(), back]

func render() -> void:
	var items: Array[Dictionary] = notices.pending()
	var index := _find(items, subject)
	if index < 0 and subject != "" and _signature != "~":
		# What was on show settled (decided, answered, withdrawn): on to the next, saying so a moment.
		sent.visible = true
		_sent_until = _clock + SENT_SECONDS
	if index < 0:
		index = clampi(_index, 0, maxi(items.size() - 1, 0))
	var entry: Dictionary = items[index] if not items.is_empty() else {}
	if str(entry.get("subject", "")) != subject:
		_changed_msec = Time.get_ticks_msec()
	subject = str(entry.get("subject", ""))
	_index = index
	eyebrow.text = ("Needs you · %d of %d" % [index + 1, items.size()]) if not items.is_empty() \
		else ("Not connected" if not notices.world.sidecar.is_ready() else "Nothing needs you")
	previous.visible = items.size() > 1
	next.visible = items.size() > 1
	previous.disabled = index <= 0
	next.disabled = index >= items.size() - 1
	open_work.visible = not entry.is_empty()
	var signature := subject + "|" + JSON.stringify(entry.get("record", {})) + "|" + JSON.stringify(entry.get("job", {}))
	if entry.is_empty():
		signature = "|came back|%d|%s" % [ui.work_page.top_jobs().size(), notices.world.sidecar.is_ready()]
	if signature == _signature:
		return
	if _signature != "~":
		_changed_msec = Time.get_ticks_msec()  # what is on show was rebuilt: its buttons are new under the pointer
	_signature = signature
	for child in body.get_children():
		body.remove_child(child)
		child.queue_free()
	if entry.is_empty():
		_came_back()
	else:
		_item(entry)
		notices.opened(subject)
	_tame(body)
	scroll.scroll_vertical = 0

func _find(items: Array[Dictionary], wanted: String) -> int:
	for index in items.size():
		if str(items[index]["subject"]) == wanted:
			return index
	return -1

# ---- what it shows -------------------------------------------------------------------------------------------------

## One thing that waits, as Work's own card shows it.
func _item(entry: Dictionary) -> void:
	var record: Dictionary = entry["record"]
	var job: Dictionary = entry.get("job", {})
	if bool(entry.get("private", false)):
		_private(entry)
		return
	match str(entry["kind"]):
		"card":
			ui.approvals_page.approval_card(body, record)
			ui.work_page.context_line(body, record)
			if str(record.get("confirm_outside", "")) != "":
				_outside_only()
		"question":
			if str(record.get("job_id", "")) == "":
				ui.approvals_page.questions.card(body, record)
			elif not job.is_empty():
				ui.work_page.asks_card(body, job)
			else:
				_private(entry, "Its job isn't in the list the Hyprtown server sent: answer it in Work.")
		"job":
			ui.work_page.asks_card(body, job)

## A card confirmed outside the game: no Approve here (its desktop page would pop up over a game), only Open in Work;
## the card's own line about approving and then confirming gives way to that.
func _outside_only() -> void:
	var decision := body.find_child("Decision", true, false) as Control
	if decision != null:
		decision.visible = false
	var card := body.get_child(0) as Control
	var column: Node = card.get_child(0) if card != null and card.get_child_count() > 0 else body
	var own := body.find_child("ConfirmOutside", true, false) as Control
	var note := Kit.status_line(column, "Confirms on your desktop, so it isn't decided over the page: Open in Work to decide it.",
		Tokens.NEEDS_YOU, "Callout", Tokens.PRIMARY)
	note.name = "ConfirmsOnDesktop"
	if own != null:
		column.move_child(note, own.get_index())
		own.visible = false

## A private lane's question (or one this can't show): who asks, and Open in Work.
func _private(entry: Dictionary, why: String = "") -> void:
	var record: Dictionary = entry["record"]
	var asker := str(record.get("asker", record.get("agent_id", "")))
	var card := Kit.card(body)
	card.get_parent().name = "Private"
	var top := Kit.row(card, 8)
	var who: Dictionary = notices.world.contractor_record(asker)
	if not who.is_empty():
		Kit.avatar(top, who, 24)
	var said := "%s needs you on a job" % notices.name_of(asker) if str(entry["kind"]) == "job" else "%s has a question for you" % notices.name_of(asker)
	Kit.label(top, said, "Callout", Tokens.PRIMARY).size_flags_vertical = Control.SIZE_SHRINK_CENTER
	Kit.paragraph(card, why if why != "" else "It's from a private lane, so it's answered in Work, not over the page.", "Callout")
	Kit.button(card, "Open in Work", _open_in_work, "SmallPrimary").name = "OpenPrivate"

## Nothing waits: the last few things that came back, each with its answer line and Open.
func _came_back() -> void:
	if not notices.world.sidecar.is_ready():
		# Unknown, not nothing: the server keeps what waits on you.
		Kit.status_line(body, "Can't reach the Hyprtown server, so what waits on you is unknown until it's back.", Tokens.OFFLINE,
			"Callout", Tokens.PRIMARY).name = "Offline"
		return
	var nothing := Kit.paragraph(body, "Nothing needs you right now.", "Callout", Tokens.PRIMARY)
	nothing.name = "NothingNeedsYou"
	var work = ui.work_page
	var finished: Array = work.top_jobs().filter(func(job): return not str(job.get("state", "")) in work.LIVE)
	var heads: Array = work.group(finished).map(func(group_of): return group_of["head"])
	if heads.is_empty():
		return
	var box := Kit.column(body, 6)
	box.name = "CameBack"
	Kit.label(box, "Came back", "Subhead")
	for job: Dictionary in heads.slice(0, CAME_BACK):
		var id := str(job.get("id", ""))
		var agent := str(job.get("agent_id", ""))
		var row := Kit.row(box, 10)
		row.name = "Back_" + id
		var record: Dictionary = notices.world.contractor_record(agent)
		if not record.is_empty():
			Kit.avatar(row, record, 24).size_flags_vertical = Control.SIZE_SHRINK_BEGIN
		var words := Kit.column(row, 2)
		words.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		var title := Kit.label(words, str(job.get("title", "")).replace("\n", " "), "Callout", Tokens.PRIMARY)
		title.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		title.clip_text = true
		var state: Array = work.state_words(job)
		var lead := Kit.paragraph(words, "%s · %s" % [state[0], work.lead_of(job, 160)], "Caption")
		lead.max_lines_visible = 2
		lead.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		var open := Kit.button(row, "Open", ui.show_job.bind(id, true), "Small")
		open.name = "OpenJob"
		open.size_flags_vertical = Control.SIZE_SHRINK_CENTER

## Work's card as it is, with every button unfocusable (Enter never presses one) and every one that would open a page
## leaving the screen first.
func _tame(node: Node) -> void:
	for child in node.get_children():
		_tame(child)
	if node is Button:
		var button := node as Button
		button.focus_mode = Control.FOCUS_NONE
		var name := str(button.name)
		if name in NOT_HERE:
			button.visible = false
			return
		if name in IN_PLACE or name.begins_with("Answer_"):
			return
		for connection in button.pressed.get_connections():
			var callable: Callable = connection["callable"]
			button.pressed.disconnect(callable)
			button.pressed.connect(notices.leave_then.bind(callable))

## Open in Work: leaves the screen and opens Work at the item on show (a job's at its page).
func _open_in_work() -> void:
	var items: Array[Dictionary] = notices.pending()
	var index := _find(items, subject)
	var focus := ""
	if index >= 0:
		var entry: Dictionary = items[index]
		focus = str(entry["job"].get("id", "")) if entry.has("job") and not (entry["job"] as Dictionary).is_empty() else str(entry["id"])
	notices.leave_then(ui.show_work.bind(true, focus))

# ---- placing -------------------------------------------------------------------------------------------------------

## Top centre under the bar, as wide as WIDTH allows, as tall as its content up to the room under it.
func layout(window: Vector2, top: float) -> void:
	var width := minf(WIDTH, window.x - 48.0)
	var inner := width - 40.0
	if not is_equal_approx(body.custom_minimum_size.x, inner):
		body.custom_minimum_size.x = inner
	var room := maxf(window.y - top - BOTTOM_ROOM - 110.0, 120.0)
	var wanted := minf(body.get_combined_minimum_size().y, room)
	if not is_equal_approx(scroll.custom_minimum_size.y, wanted):
		scroll.custom_minimum_size.y = wanted
		panel.size = Vector2.ZERO
	panel.custom_minimum_size.x = width
	panel.position = Vector2(roundf((window.x - panel.size.x) * 0.5), roundf(top))
