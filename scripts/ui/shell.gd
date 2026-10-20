extends RefCounted
## The window every page opens in: one glass panel with a fixed header (back, avatar, title, the page's own
## header controls under it, Expand, close) above a body that either scrolls ("scroll") or is filled by the page
## ("fill", for the chat and the diff reader). Pages call begin() and fill `ui.content`.
##
##   InspectionPanel (ui.modal) > Window > PanelHeader [Back, Avatar, TitleColumn [PanelTitle, PanelSubtitle],
##                                                      Expand, Close]
##                                        HeaderSlot (the page's own header controls, under the title; hidden if none)
##                                        ContentScroll (ui.scroll) > ContentColumn > Content (ui.content)
##                              > Outgoing > [OutgoingClip > OutgoingPage (the page being replaced, fading),
##                                            ResizeHandle > Grabber]
##
## Placement (DECISIONS 86). The window docks to the right edge so the world stays in view in the middle and on
## the left: "dock" (every page by default) or "wide" (readers that want room: the diff reader, logs, the
## browser). Dragging its left edge resizes it, never leaving the world less than MIN_WORLD (the width is
## remembered per placement; a double-click restores the default), and Expand grows it over the whole window
## (focus mode), between the top band and the ornament. A docked window runs from the top margin to the bottom
## one while the bottom ornament has room to move aside into the world's part of the window (the chrome slides
## it there); otherwise it ends above the ornament. Pages that scroll fit their height to their content, from
## the top, so short pages do not end in empty glass and every title sits in the same place.
##
## History. Moving from page to page inside an open window keeps a trail, so ‹ always goes back to where you were, scrolled
## where you left it: a job opened from an agent's Work tab goes back there, an agent's page opened from a job goes back to
## the job. A page opened in a closed window has no trail, and its ‹ (if it has one) goes up to its parent, as it says.
## Switching tabs (an agent's Chat, Work and Profile; the directory's four) and a page redrawing itself add nothing.
##
## Motion. A closed window materializes open: the glass condenses out of the world while the window slides in a
## little from the right edge it is docked to, grows from 96 % and its content fades in; closing slides it back out. Moving to another page keeps the window: the
## old page fades out as the new one fades in, and the window moves to its new place. Expand grows the glass
## thicker and keeps prose to a readable measure. With Reduce Motion everything only fades.
##
## Continuity with the world (docs/research/case_studies_life.md, action 17). A window opened from something in the world
## (E at an agent, a courier's envelope, a table: grow_from(node) just before the page begins) grows out of
## that thing's place on the screen, from ORIGIN_SCALE about its projected point, into the dock, and goes back into it
## on closing while the thing is still in view; one opened from the interface (the Approvals button, a toast) opens as
## before. While a window is open the world dims a little (DIM: about a quarter of a stop, laid over the world under the
## interface, so the glass frosts the dimmed world too) rather than blurring, so the agents you supervise stay in view.
const Tokens = preload("res://scripts/ui/tokens.gd")
const Kit = preload("res://scripts/ui/kit.gd")
const Motion = preload("res://scripts/ui/motion.gd")
const Settings = preload("res://scripts/ui/settings.gd")
const Fonts = preload("res://scripts/ui/fonts.gd")
const Records = preload("res://scripts/ui/records.gd")
## An expanded window starts below this line, leaving the band above it to the identity capsule and toasts.
const TOP_BAND := 64.0
## A window ends at least this far above the window's bottom where the ornament stays under it.
const BOTTOM_BAND := 92.0
const SIDE := 24.0
const CLOSE_SECONDS := 0.18
## The docked window's default width for each placement: a fraction of the window, at least, at most.
const DOCK_WIDTH := {"dock": [0.36, 440.0, 600.0], "wide": [0.58, 640.0, 1180.0]}
## Resizing keeps the window at least this wide and leaves the world at least MIN_WORLD beside it.
const MIN_DOCK := 400.0
const MIN_WORLD := 360.0
## The resize handle: this wide, centred on the window's left edge.
const HANDLE_WIDTH := 12.0
## The grabber's opacity while the pointer is anywhere over a docked window: a hint that its edge can be dragged.
const GRABBER_HINT := 0.3
## A window that fits its page is never shorter than this (nor taller than the space).
const FIT_MIN := 240.0
## In Expand, prose keeps this measure; "wide" pages (readers, pictures) take the whole width.
const PROSE_CAP := 760.0
## The window grows in from this scale on opening and shrinks to CLOSE_SCALE on closing.
const OPEN_SCALE := 0.96
const CLOSE_SCALE := 0.98
## A docked window slides in from its right edge this far as it opens, and back out this far as it closes.
const OPEN_SLIDE := 28.0
const CLOSE_SLIDE := 16.0
## Spring responses (research §5.7, bounce 0): opening, and moving or resizing the window. Each tween runs
## SETTLE times the response so the spring comes to rest.
const OPEN_SPRING := 0.5
const MOVE_SPRING := 0.3
const SETTLE := 1.4
## Pages cross-fade over this long while the window moves.
const PAGE_FADE := 0.15
## A window growing out of something in the world starts at this scale about that thing's point on the screen.
const ORIGIN_SCALE := 0.18
## The world under an open window: a veil of black at this opacity (about -0.25 EV), eased in and out.
const DIM := 0.16
const DIM_IN := 0.35
const DIM_OUT := 0.25

var ui: CanvasLayer
var modal: PanelContainer
var modal_glass: ColorRect
var window: VBoxContainer
var header: HBoxContainer
var back_button: Button
var avatar: Control
var title_label: Label
## The title's own style: "Title", or "Headline" beside an avatar (fit_title() may step a long Title down).
var title_style := "Title"
var subtitle_label: Label
var slot: HBoxContainer
var slot_margin: MarginContainer
var header_inset: Control
var expand_button: Button
var close_button: Button
## The page's header actions (cleared by each begin()).
var actions: HBoxContainer
var handle: Control
var grabber: Panel
## The width the user dragged each placement to, or none yet (the default from DOCK_WIDTH).
var widths := {}
var dragging := false
var drag_from := 0.0
var drag_width := 0.0
var scroll: ScrollContainer
var column: MarginContainer
var content: VBoxContainer
var back := Callable()
## The page's own ‹ (its parent), kept apart from the trail's.
var page_back := Callable()
## Opening and closing (materialize, fade, scale).
var tween: Tween
## Moving or resizing the window between two rects.
var rect_tween: Tween
var rect_from := Rect2()
var rect_to := Rect2()
## The move changes the window's width, so the page's wrapping (and its measured height) is in flux.
var moving_width := false
## A new page fading in.
var page_tween: Tween
## The page being replaced: faded out above the new one, clipped to the body, outside the layout.
var outgoing_clip: Control
var outgoing: Control
var outgoing_tween: Tween
## A close animation is running: the window is still visible but on its way out.
var closing := false
## What the window grows out of and goes back into (a weak reference to a Node3D in the world), and that thing's point
## on the screen when it began to open (Vector2.INF: the window opens from the interface, as before).
var origin: WeakRef
var origin_point := Vector2.INF
## The veil over the world while a window is open (under the interface), and its tween.
var dim: ColorRect
var dim_tween: Tween
## The page fills the body ("fill") rather than scrolling in it.
var fill := false
## The page's readers and pictures take the whole width in Expand.
var wide := false
## The trail of pages this window came through (oldest first), each as entry() describes it, with its scroll offset; the
## page on screen now (`current`); and what to do once a page is laid out (`pending_scroll`: an offset to return to).
var history: Array[Dictionary] = []
var current := {}
var leaving := {}
var opened_fresh := true
var pending_scroll := -1
## Views that are tabs of one place: moving between them is not a step to go back from.
const TAB_GROUPS := [["directory", "org", "charter", "permissions"]]
## The height that fits the current page at its placement width, once measured; -1 until then.
var fit_height := -1.0
## The height each view fitted last time, so a page that comes back opens at its size straight away.
var fit_memory := {}
## The next fit applies at once (a window still opening, or one finished by finish()).
var instant_fit := true
## A closed window waits one frame, for its page to be laid out and measured, before it materializes.
var pending_open := false
## The page has been laid out since it was built, so its measured height can be trusted.
var laid_out := false

func setup(owner_ui: CanvasLayer) -> void:
	ui = owner_ui
	# Under everything the interface draws, before the copy of the world the glass frosts, so the glass shows the dimmed
	# world as the eye does.
	dim = ColorRect.new()
	dim.name = "WorldDim"
	dim.color = Color(0, 0, 0, 0)
	dim.mouse_filter = Control.MOUSE_FILTER_IGNORE
	dim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	dim.visible = false
	ui.add_child(dim)
	ui.move_child(dim, 0)
	modal = PanelContainer.new()
	modal.name = "InspectionPanel"
	modal.theme_type_variation = "GlassPanel"
	ui.root.add_child(modal)
	modal.set_anchors_preset(Control.PRESET_TOP_LEFT)
	modal.pivot_offset_ratio = Vector2(0.5, 0.5)
	modal_glass = ui.add_glass(modal, Tokens.RADIUS_PANEL, "panel")
	window = Kit.column(modal, 12)
	window.name = "Window"
	header = Kit.row(window, 12)
	header.name = "PanelHeader"
	# A title with its subtitle (as the face sets them) and a name beside its avatar take the same height, so the tabs under every
	# header sit at the same place on every page.
	header.custom_minimum_size.y = ceilf(Fonts.style("Title").get_height(Tokens.TYPE["Title"][0])
		+ Fonts.style("Caption").get_height(Tokens.TYPE["Caption"][0]))
	# In Expand the title keeps to the prose measure, level with the page under it (update_measure()).
	header_inset = Control.new()
	header_inset.name = "HeaderInset"
	header_inset.mouse_filter = Control.MOUSE_FILTER_IGNORE
	header_inset.visible = false
	header.add_child(header_inset)
	back_button = Kit.icon_button(header, "‹", go_back, "Back")
	back_button.name = "Back"
	var titles := Kit.column(header, 0)
	titles.name = "TitleColumn"
	titles.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	titles.alignment = BoxContainer.ALIGNMENT_CENTER
	title_label = Kit.label(titles, "", "Title")
	title_label.name = "PanelTitle"
	title_label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	title_label.mouse_filter = Control.MOUSE_FILTER_PASS
	title_label.resized.connect(fit_title)
	subtitle_label = Kit.label(titles, "", "Caption", Tokens.SECONDARY)
	subtitle_label.name = "PanelSubtitle"
	subtitle_label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	# A narrow window trims the subtitle; hovering it shows the whole line.
	subtitle_label.mouse_filter = Control.MOUSE_FILTER_PASS
	# The page's own actions on what it shows (an agent's "Go there"), beside the window's buttons: header_actions().
	actions = Kit.row(header, 8)
	actions.name = "HeaderActions"
	actions.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	expand_button = Kit.icon_button(header, "⤢", ui.toggle_focus, "Expand")
	expand_button.name = "Expand"
	close_button = Kit.icon_button(header, "×", ui.close_panel, "Close", "Close · Esc")
	close_button.name = "Close"
	# The page's own header controls (tabs) get a row of their own under the title, so a docked window's title
	# never has to give way to them.
	# In Expand it keeps to the prose measure as the page does (update_measure()), inside a margin that comes and goes
	# with it.
	slot_margin = MarginContainer.new()
	slot_margin.name = "HeaderSlotMargin"
	slot_margin.visible = false
	window.add_child(slot_margin)
	slot = Kit.row(slot_margin, 8)
	slot.name = "HeaderSlot"
	slot.visible = false
	slot.child_entered_tree.connect(func(_control: Node): slot.visible = true)
	slot.visibility_changed.connect(func(): slot_margin.visible = slot.visible)
	scroll = ScrollContainer.new()
	scroll.name = "ContentScroll"
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	# Tab moves through the page and scrolls to what it reaches; the edges fade where there is more.
	scroll.follow_focus = true
	scroll.scroll_hint_mode = ScrollContainer.SCROLL_HINT_MODE_ALL
	window.add_child(scroll)
	# The measure follows the scroll's width, which the column's own margins cannot change.
	scroll.resized.connect(update_measure)
	column = MarginContainer.new()
	column.name = "ContentColumn"
	column.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(column)
	content = Kit.column(column, 12)
	content.name = "Content"
	content.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	content.sort_children.connect(on_content_sorted)
	# A plain Control laid over the window takes no part in its layout (and adds no minimum size); inside it,
	# a clip anchored to the body holds the page being replaced while it fades.
	var layer := Control.new()
	layer.name = "Outgoing"
	layer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	modal.add_child(layer)
	outgoing_clip = Control.new()
	outgoing_clip.name = "OutgoingClip"
	outgoing_clip.clip_contents = true
	outgoing_clip.mouse_filter = Control.MOUSE_FILTER_IGNORE
	layer.add_child(outgoing_clip)
	outgoing_clip.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	build_handle(layer)
	for placement in DOCK_WIDTH:
		var saved := Settings.dock_width(placement)
		if saved > 0.0:
			widths[placement] = saved
	modal.hide()
	ui.modal = modal
	ui.scroll = scroll
	ui.content = content
	ui.get_viewport().size_changed.connect(layout_now)
	# A page is measured once its layout has settled: just before the frame is drawn. Headless runs never
	# draw, so there the check runs at the start of each frame instead.
	if DisplayServer.get_name() == "headless":
		ui.get_tree().process_frame.connect(on_frame)
	else:
		RenderingServer.frame_pre_draw.connect(on_frame)
	layout_now()

## A fresh, empty window. Options: subtitle, placement ("dock" | "wide"), view,
## animate (true), back (a Callable: shows ‹), avatar (a contractor record: shows its circle),
## layout ("scroll" | "fill": the page fills the body and scrolls its own parts), expandable (true),
## wide (false: in Expand, the page's readers and pictures take the whole width instead of the prose measure).
func begin(title: String, options: Dictionary = {}) -> void:
	ui.set_photo_mode(false)
	ui.panel_placement = options.get("placement", "dock")
	ui.current_view = options.get("view", "")
	ui.chat.detach()
	var was_open := modal.visible and not closing
	var animate: bool = options.get("animate", true)
	# The page being left, as it was (its scroll included), for the trail; the new page is noted once it is built.
	leaving = current.duplicate()
	if not leaving.is_empty():
		leaving["scroll"] = scroll.scroll_vertical
		if leaving.get("view") == "contractor":
			leaving["tab"] = ui.contractor_page.tab  # the tab it was on when left, not the one it opened on
	opened_fresh = not was_open or pending_open
	pending_scroll = -1
	note_page.call_deferred()
	# A window on its way out opens again; one still opening goes on opening.
	if closing and tween:
		tween.kill()
	closing = false
	free_outgoing()
	if was_open and not pending_open and animate:
		hand_off_page()
	slot.visible = false
	for container in [content, slot]:
		for child in container.get_children():
			container.remove_child(child)
			child.queue_free()
	for child in actions.get_children():
		actions.remove_child(child)
		child.queue_free()
	# The page is measured only after it has been laid out (a page built late in a frame, in a timer, is
	# laid out in the next one).
	laid_out = false
	content.queue_sort()
	# A new page starts at its top, whatever the previous one was scrolled to.
	scroll.scroll_vertical = 0
	fields_at_start = false
	fill = options.get("layout", "scroll") == "fill"
	scroll.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED if fill else ScrollContainer.SCROLL_MODE_AUTO
	# The column is at least as tall as the body, so a short page's own expanding parts (an empty state)
	# can centre themselves; a longer page scrolls as before.
	column.size_flags_vertical = Control.SIZE_EXPAND_FILL
	content.size_flags_vertical = Control.SIZE_EXPAND_FILL if fill else Control.SIZE_FILL
	wide = options.get("wide", false)
	update_measure()
	back = options.get("back", Callable())
	page_back = back
	back_button.visible = back.is_valid()
	if is_instance_valid(avatar):
		header.remove_child(avatar)
		avatar.queue_free()
		avatar = null
	var record: Dictionary = options.get("avatar", {})
	if not record.is_empty():
		avatar = Kit.avatar(header, record, 36)
		avatar.name = "Avatar"
		header.move_child(avatar, back_button.get_index() + 1)
	# A contractor's name sits beside its avatar at headline size; other pages get a title.
	title_style = "Headline" if avatar else "Title"
	title_label.theme_type_variation = title_style
	set_title(title, options.get("subtitle", ""))
	expand_button.visible = options.get("expandable", true)
	show_expanded_state()
	# A docked window grows out of the right edge it is docked to; an expanded one from its centre.
	modal.pivot_offset = Vector2.ZERO
	modal.pivot_offset_ratio = Vector2(0.5, 0.5) if ui.expanded else Vector2(1.0, 0.5)
	handle.visible = not ui.expanded
	modal.show()
	ui.world.player.panel_open = true
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	# The new page's height is unknown until it is laid out (target_rect() guesses meanwhile).
	fit_height = -1.0
	if page_tween:
		page_tween.kill()
	content.modulate.a = 1.0
	if was_open and not pending_open:
		# Moving between pages keeps the window: it never materializes again. The new page fades in over the
		# old one (handed off above) while the window moves to its place.
		if animate:
			fade_in_page()
		retarget(animate)
		return
	# A closed window (or one that has not begun to open) opens here, first unseen for a frame so that its
	# page can be laid out and measured.
	instant_fit = true
	kill_move()
	apply_rect(target_rect(true))
	sync_ornament(animate)
	pending_open = animate
	dim_world(true, animate)
	# Opened from something in the world: the window grows out of where it is on the screen.
	origin_point = point_of(origin.get_ref() if origin != null else null) if animate and not ui.expanded else Vector2.INF
	if animate:
		prepare_open()
	else:
		settle()

## Where a page puts an action on what it shows, in the header beside the window's buttons (small buttons only).
func header_actions() -> HBoxContainer:
	return actions

## Controls a page places in the header, in a row under the title (tabs, for example).
func header_slot() -> HBoxContainer:
	return slot

func set_title(title: String, subtitle: String = "") -> void:
	title_label.text = title
	title_label.tooltip_text = title
	fit_title()
	subtitle_label.text = subtitle
	subtitle_label.tooltip_text = subtitle
	subtitle_label.visible = subtitle != ""

## A title too long for the window (a job's, a change's) steps down from Title to Headline before it is cut short;
## its tooltip has it whole.
func fit_title() -> void:
	var style := title_style
	if style == "Title" and title_label.size.x > 0.0:
		var font := Fonts.style("Title")
		var width := font.get_string_size(title_label.text, HORIZONTAL_ALIGNMENT_LEFT, -1, Tokens.TYPE["Title"][0]).x
		if width > title_label.size.x:
			style = "Headline"
	if title_label.theme_type_variation != style:
		title_label.theme_type_variation = style

func go_back() -> void:
	if not history.is_empty():
		var last: Dictionary = history.back()
		if reopen(last):
			return
		history.pop_back()
	if page_back.is_valid():
		page_back.call()

# ---- history ------------------------------------------------------------------------------

## The page on screen as the trail keeps it: its view and the record it shows ({} when nothing is open).
func entry() -> Dictionary:
	if not modal.visible or ui.current_view == "":
		return {}
	var view: String = ui.current_view
	var page := {"view": view}
	match view:
		"contractor":
			page["id"] = ui.contractor_page.contractor_id
			page["tab"] = ui.contractor_page.tab
		"talk_thread":
			page["id"] = ui.talk_page.open_id
		"board_item":
			page["id"] = ui.board_page.open_id
		"job":
			page["id"] = ui.work_page.job_id
		"council_session":
			page["id"] = ui.council_page.open_id
	return page

## Whether the trail can bring `page` back.
func reopenable(page: Dictionary) -> bool:
	var view := str(page.get("view", ""))
	return view.begins_with("member:") or view in ["contractor", "talk_thread", "board_item", "job", "council_session",
		"work", "approvals", "decisions", "directory", "org", "charter", "permissions", "talk", "board", "council", "since", "about",
		"controls"]

## Opens `page` again (going back); false if it can't.
func reopen(page: Dictionary) -> bool:
	var id := str(page.get("id", ""))
	var view := str(page.get("view", ""))
	match view:
		"contractor": ui.show_contractor(id, str(page.get("tab", "chat")))
		"talk_thread": ui.show_thread(id)
		"board_item": ui.show_board_item(id)
		"job": ui.show_job(id)
		"council_session": ui.show_council_session(id)
		"work", "approvals": ui.show_work()
		"decisions": ui.work_page.show_decisions()
		"directory": ui.show_directory()
		"org": ui.show_org()
		"charter": ui.show_charter()
		"permissions": ui.show_permissions()
		"talk": ui.show_talk()
		"board": ui.show_board()
		"council": ui.show_council()
		"since": ui.show_since()
		"about": ui.show_about()
		"controls": ui.show_controls()
		_:
			if not view.begins_with("member:"):
				return false
			ui.show_member(view.trim_prefix("member:"))
	return true

static func same_page(a: Dictionary, b: Dictionary) -> bool:
	return str(a.get("view", "")) == str(b.get("view", "")) and str(a.get("id", "")) == str(b.get("id", ""))

static func same_place(a: Dictionary, b: Dictionary) -> bool:
	for group in TAB_GROUPS:
		if group.has(a.get("view", "")) and group.has(b.get("view", "")):
			return true
	return same_page(a, b)

## Once a page is built: the trail grows by the page left (a step), shrinks by one (a step back, to its scroll), or stays
## (a tab, a redraw, a window opened afresh, which starts a new trail); and ‹ follows it.
func note_page() -> void:
	var now := entry()
	if now.is_empty():
		return
	if opened_fresh:
		history.clear()
	elif not history.is_empty() and same_place(history.back(), now):
		var back_to: Dictionary = history.pop_back()
		if same_page(back_to, now):
			pending_scroll = int(back_to.get("scroll", 0))
	elif not leaving.is_empty() and not same_place(leaving, now) and reopenable(leaving):
		history.append(leaving)
		if history.size() > 20:
			history.pop_front()
	opened_fresh = false
	current = now
	back_button.visible = page_back.is_valid() or not history.is_empty()
	back_button.tooltip_text = "Back to " + title_of(history.back()) if not history.is_empty() else "Back"

## A page as the back button's tooltip names it.
func title_of(page: Dictionary) -> String:
	var view := str(page.get("view", ""))
	match view:
		"work", "approvals": return "Work"
		"job": return "the job"
		"board": return "the board"
		"board_item": return "its log"
		"contractor": return Records.contractor_name(ui.world, str(page.get("id", "")))
		"directory", "org", "charter", "permissions": return "Contractors"
		"decisions": return "your decisions"
		"since": return "Since you left"
		"controls": return "Controls"
	return "where you were"

# ---- opening and closing --------------------------------------------------------------

## Before the first frame of an opening: nothing of the window shows yet.
func prepare_open() -> void:
	window.modulate.a = 0.0
	if Motion.reduced():
		modal.scale = Vector2.ONE
		modal_glass.set_materialize(1.0)
		modal_glass.modulate.a = 0.0
	elif from_world():
		pivot_at(origin_point)
		modal.scale = Vector2.ONE * ORIGIN_SCALE
		modal_glass.modulate.a = 1.0
		modal_glass.set_materialize(0.0)
	else:
		modal.scale = Vector2.ONE * OPEN_SCALE
		if not ui.expanded:
			modal.position.x += OPEN_SLIDE
		modal_glass.modulate.a = 1.0
		modal_glass.set_materialize(0.0)

## The next window that opens grows out of `node` (a Node3D in the world: an agent's body, a table, the post), if it is
## on the screen then; null or anything else, the window opens from its edge as usual. It holds for that one opening.
func grow_from(node: Object) -> void:
	origin = weakref(node) if node is Node3D else null

## Whether the window opening (or closing) grows out of (or goes back into) something in the world.
func from_world() -> bool:
	return origin_point.is_finite() and not ui.expanded and not Motion.reduced()

## `node`'s point on the screen (its head, for a body: a little over its middle) while it is in front of the camera and
## within the window; Vector2.INF otherwise.
func point_of(node: Object) -> Vector2:
	if not node is Node3D or not is_instance_valid(node) or not (node as Node3D).is_inside_tree():
		return Vector2.INF
	var camera := ui.get_viewport().get_camera_3d()
	if camera == null:
		return Vector2.INF
	var spot := node as Node3D
	var height := float(spot.get("height")) * 0.85 if spot.get("height") else 1.2
	var at := spot.global_position + Vector3(0, height, 0)
	if camera.is_position_behind(at):
		return Vector2.INF
	var point := camera.unproject_position(at)
	# The 3D view's pixels to the interface's (the interface may be scaled).
	var view := ui.get_viewport().get_visible_rect()
	var scale: Vector2 = ui.root.size / view.size if view.size.x > 0.0 and view.size.y > 0.0 else Vector2.ONE
	point *= scale
	if not Rect2(Vector2.ZERO, ui.root.size as Vector2).has_point(point):
		return Vector2.INF
	return point

## The window scales about `point` (in the interface's coordinates).
func pivot_at(point: Vector2) -> void:
	modal.pivot_offset_ratio = Vector2.ZERO
	modal.pivot_offset = point - modal.position

## The world dims a little under an open window, and comes back as it closes.
func dim_world(on: bool, animate: bool) -> void:
	if not is_instance_valid(dim):
		return
	if dim_tween:
		dim_tween.kill()
	var target := DIM if on and not ui.photo_mode else 0.0
	if not animate:
		dim.color.a = target
		dim.visible = target > 0.0
		return
	dim.visible = true
	dim_tween = ui.create_tween()
	dim_tween.tween_property(dim, "color:a", target, DIM_IN if on else DIM_OUT).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
	if target <= 0.0:
		dim_tween.tween_callback(func(): dim.visible = false)

## Opening: the glass condenses out of the world (blur, lensing, tint and shadow build up) as the window
## grows to full size, and then the content fades in. With Reduce Motion the whole window just fades.
func open_animated() -> void:
	if tween:
		tween.kill()
	# Laid out now: the window may have moved to fit its page since it was prepared, so its pivot follows.
	if from_world():
		pivot_at(origin_point)
	tween = ui.create_tween().set_parallel(true)
	if Motion.reduced():
		tween.tween_property(modal_glass, "modulate:a", 1.0, Tokens.MOTION_REDUCED_FADE)
		tween.tween_property(window, "modulate:a", 1.0, Tokens.MOTION_REDUCED_FADE)
		return
	tween.tween_method(modal_glass.set_materialize, 0.0, 1.0, Tokens.MOTION_MATERIALIZE).set_trans(Tween.TRANS_QUART).set_ease(Tween.EASE_OUT)
	tween.tween_property(window, "modulate:a", 1.0, Tokens.MOTION_FADE).set_delay(Tokens.MOTION_TAP)
	tween.tween_method(grow, 0.0, 1.0, OPEN_SPRING * SETTLE)

## The opening's scale, 96 % to 100 % on a spring (the glass follows the window's scale and pivot); a docked window
## also slides in from the right edge it is docked to, OPEN_SLIDE on the same spring.
func grow(t: float) -> void:
	var k := spring_progress(t, OPEN_SPRING)
	if from_world():
		# Out of the thing it describes: the whole window scales up from its point, no slide.
		modal.scale = Vector2.ONE * lerpf(ORIGIN_SCALE, 1.0, k)
		return
	modal.scale = Vector2.ONE * lerpf(OPEN_SCALE, 1.0, k)
	if not ui.expanded and rect_tween == null:
		modal.position.x = target_rect().position.x + (1.0 - k) * OPEN_SLIDE

## The window at rest: glass fully formed, content opaque, no scale.
func settle() -> void:
	modal.scale = Vector2.ONE
	modal.modulate = Color.WHITE
	window.modulate.a = 1.0
	modal_glass.modulate.a = 1.0
	modal_glass.set_materialize(1.0)

func close(animate: bool = true) -> void:
	ui.world.player.panel_open = false
	ui.current_view = ""
	history.clear()
	current = {}
	ui.chat.detach()
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	var focused := ui.get_viewport().gui_get_focus_owner()
	if focused:
		focused.release_focus()
	if tween:
		tween.kill()
	kill_move()
	pending_open = false
	if not animate or not modal.visible:
		hide_now()
		ui.hud.slide_ornament(0.0, false)
		dim_world(false, false)
		return
	closing = true
	ui.hud.slide_ornament(0.0, true)
	dim_world(false, true)
	# Back into the thing it grew out of, if that is still on the screen.
	if origin_point.is_finite():
		origin_point = point_of(origin.get_ref() if origin != null else null)
	tween = ui.create_tween().set_parallel(true)
	if Motion.reduced():
		tween.tween_property(modal_glass, "modulate:a", 0.0, Tokens.MOTION_REDUCED_FADE)
		tween.tween_property(window, "modulate:a", 0.0, Tokens.MOTION_REDUCED_FADE)
	elif from_world():
		pivot_at(origin_point)
		tween.tween_method(modal_glass.set_materialize, modal_glass.materialize, 0.0, CLOSE_SECONDS * 1.2).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_IN)
		tween.tween_property(window, "modulate:a", 0.0, CLOSE_SECONDS).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_IN)
		tween.tween_property(modal, "scale", Vector2.ONE * ORIGIN_SCALE, CLOSE_SECONDS * 1.2).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_IN)
	else:
		tween.tween_method(modal_glass.set_materialize, modal_glass.materialize, 0.0, CLOSE_SECONDS).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_IN)
		tween.tween_property(window, "modulate:a", 0.0, CLOSE_SECONDS).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_IN)
		tween.tween_property(modal, "scale", Vector2.ONE * CLOSE_SCALE, CLOSE_SECONDS).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_IN)
		if not ui.expanded:
			tween.tween_property(modal, "position:x", modal.position.x + CLOSE_SLIDE, CLOSE_SECONDS).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_IN)
	tween.chain().tween_callback(hide_now)

func hide_now() -> void:
	closing = false
	modal.hide()
	free_outgoing()
	settle()
	origin = null
	origin_point = Vector2.INF

## Ends any transition at once, in its final state (tests and captures use this). A page not yet
## measured takes its fitted height, without animation, as soon as it has been laid out.
func finish() -> void:
	if tween:
		tween.kill()
	if page_tween:
		page_tween.kill()
	free_outgoing()
	kill_move()
	closing = false
	pending_open = false
	instant_fit = true
	modal.visible = ui.world.player.panel_open
	settle()
	if dim_tween:
		dim_tween.kill()
	dim_world(modal.visible, false)
	content.modulate.a = 1.0
	apply_rect(target_rect())
	sync_ornament(false)

## Expand fills the window with the page; Compact returns to the placement. Grown glass looks thicker.
func toggle_expanded() -> void:
	ui.expanded = not ui.expanded
	show_expanded_state()
	modal_glass.set_thick(ui.expanded)
	modal.pivot_offset_ratio = Vector2(0.5, 0.5) if ui.expanded else Vector2(1.0, 0.5)
	handle.visible = not ui.expanded
	update_measure()
	retarget(true)

func show_expanded_state() -> void:
	expand_button.text = "⤡" if ui.expanded else "⤢"
	expand_button.accessibility_name = "Compact" if ui.expanded else "Expand"
	expand_button.tooltip_text = "Compact · Esc" if ui.expanded else "Expand"
	# Esc compacts an expanded window first (interface.gd's escape()), so it closes only a docked one.
	close_button.tooltip_text = "Close" if ui.expanded and expand_button.visible else "Close · Esc"

# ---- page transitions ---------------------------------------------------------------------

## The page being replaced keeps its place and fades out above the new one: its controls move into a
## column of the same size in the clip over the body, where they can no longer be clicked or focused.
func hand_off_page() -> void:
	if content.get_child_count() == 0:
		return
	var ghost := VBoxContainer.new()
	ghost.name = "OutgoingPage"
	ghost.add_theme_constant_override("separation", content.get_theme_constant("separation"))
	outgoing_clip.offset_top = scroll.position.y
	outgoing_clip.add_child(ghost)
	ghost.position = scroll.get_global_transform().affine_inverse() * content.global_position
	ghost.size = content.size
	for child in content.get_children():
		content.remove_child(child)
		ghost.add_child(child)
	ghost.propagate_call("set_mouse_filter", [Control.MOUSE_FILTER_IGNORE])
	ghost.propagate_call("set_focus_mode", [Control.FOCUS_NONE])
	outgoing = ghost
	outgoing_tween = ui.create_tween()
	outgoing_tween.tween_property(ghost, "modulate:a", 0.0, PAGE_FADE).set_trans(Tween.TRANS_QUART).set_ease(Tween.EASE_OUT)
	outgoing_tween.tween_callback(free_outgoing)

func free_outgoing() -> void:
	if outgoing_tween:
		outgoing_tween.kill()
		outgoing_tween = null
	if is_instance_valid(outgoing):
		outgoing_clip.remove_child(outgoing)
		outgoing.queue_free()
	outgoing = null

## The page just built fades in, in place of the one it replaced.
func fade_in_page() -> void:
	if page_tween:
		page_tween.kill()
	content.modulate.a = 0.0
	page_tween = ui.create_tween()
	page_tween.tween_property(content, "modulate:a", 1.0, PAGE_FADE).set_trans(Tween.TRANS_QUART).set_ease(Tween.EASE_OUT)

## In Expand, prose keeps a readable measure (the column's side margins), unless the page is wide.
func update_measure() -> void:
	if not is_instance_valid(column):
		return
	var side := 0
	if ui.expanded and not wide:
		# Never narrower than the page's own minimum, or the margins would push the window wider.
		var measure := maxf(PROSE_CAP, content.get_combined_minimum_size().x)
		side = maxi(0, floori((scroll.size.x - measure) * 0.5))
	if column.get_theme_constant("margin_left") != side:
		column.add_theme_constant_override("margin_left", side)
		column.add_theme_constant_override("margin_right", side)
		# The header's title and the page's tabs line up with the page (the window's buttons stay at its corner).
		var gap := header.get_theme_constant("separation")
		header_inset.visible = side > gap
		header_inset.custom_minimum_size.x = maxf(0.0, side - gap)
		slot_margin.add_theme_constant_override("margin_left", side)
		slot_margin.add_theme_constant_override("margin_right", side)

# ---- geometry -----------------------------------------------------------------------------

## Places the window for the current placement and viewport size at once (on resize and when called).
func layout_now() -> void:
	if not is_instance_valid(modal):
		return
	kill_move()
	apply_rect(target_rect())
	sync_ornament(false)

## Each frame the window is open: once the page is laid out, fit centre and sheet windows to it, and start
## an opening that was waiting for that.
func on_frame() -> void:
	if not is_instance_valid(modal) or not modal.visible or closing:
		return
	update_grabber()
	# A new page's wrapping text reports its unwrapped width until it is laid out, which holds the measure
	# open; the scroll's width does not change when that settles, so check again here.
	update_measure()
	if not laid_out:
		return
	if fits_content() and not moving_width:
		var measured := measure_fit()
		if absf(measured - fit_height) >= 1.0:
			fit_height = measured
			fit_memory[ui.current_view] = measured
			retarget(not instant_fit)
	instant_fit = false
	if pending_scroll >= 0:
		scroll.scroll_vertical = pending_scroll
		pending_scroll = -1
	if pending_open:
		pending_open = false
		open_animated()

func on_content_sorted() -> void:
	laid_out = true
	if not fields_at_start:
		fields_at_start = true
		show_fields_from_start.call_deferred()

## Whether this page's text fields have been shown from their start (once per page, after its first layout).
var fields_at_start := false

## A page opens with every text field showing the start of its text, not the end: a long prefilled LineEdit
## otherwise scrolls to its caret at the end, and a TextEdit or nested scroll keeps the last offset.
func show_fields_from_start() -> void:
	for container in [content, slot]:
		_from_start(container)

func _from_start(node: Node) -> void:
	if node is LineEdit:
		(node as LineEdit).caret_column = 0
	elif node is TextEdit:
		(node as TextEdit).scroll_horizontal = 0
	elif node is ScrollContainer:
		(node as ScrollContainer).scroll_horizontal = 0
	for child in node.get_children():
		_from_start(child)

## Whether the window's height follows its page: pages that scroll, when docked.
func fits_content() -> bool:
	return not ui.expanded and not fill

## The height that shows the whole page: the panel's padding, the header, and the page as laid out.
func measure_fit() -> float:
	var padding := modal.get_theme_stylebox("panel").get_minimum_size().y
	var margins := column.get_theme_constant("margin_top") + column.get_theme_constant("margin_bottom")
	var tabs := slot.get_combined_minimum_size().y + window.get_theme_constant("separation") if slot.visible else 0.0
	return ceilf(padding + header.get_combined_minimum_size().y + window.get_theme_constant("separation") + tabs
		+ margins + content.get_combined_minimum_size().y)

## Where the window belongs now. A window that fits its page takes its fitted height from the top of its
## place. While the page is unmeasured it takes the height it fitted last time, or else keeps its height (or
## takes the most room, `use_max`).
func target_rect(use_max: bool = false) -> Rect2:
	var rect := placement_rect(ui.get_viewport().get_visible_rect().size)
	if not fits_content():
		return rect
	var room := rect.size.y
	var height := fit_height
	if height <= 0.0:
		height = fit_memory.get(ui.current_view, room if use_max else modal.size.y)
	rect.size.y = clampf(height, minf(FIT_MIN, room), room)
	return rect

## Docked: at the right edge, from the top margin to the bottom one when the ornament can move aside, else to
## above the ornament. Expanded: the whole window below the top band and above the ornament.
func placement_rect(viewport: Vector2) -> Rect2:
	if ui.expanded:
		return Rect2(SIDE, TOP_BAND, viewport.x - 2.0 * SIDE, maxf(viewport.y - TOP_BAND - BOTTOM_BAND, 120.0))
	var width := dock_width(viewport)
	var x := viewport.x - SIDE - width
	var bottom: float = Tokens.CHROME_TOP if ornament_fits_beside(viewport, x) else BOTTOM_BAND
	return Rect2(x, Tokens.CHROME_TOP, width, maxf(viewport.y - Tokens.CHROME_TOP - bottom, 120.0))

## The docked width: what the user dragged this placement to, or its default, within what leaves the world room.
func dock_width(viewport: Vector2) -> float:
	var spec: Array = DOCK_WIDTH.get(ui.panel_placement, DOCK_WIDTH["dock"])
	var width: float = widths.get(ui.panel_placement, clampf(viewport.x * spec[0], spec[1], spec[2]))
	var most := maxf(viewport.x - 2.0 * SIDE - MIN_WORLD, MIN_DOCK)
	return minf(clampf(width, MIN_DOCK, most), viewport.x - 2.0 * SIDE)

## Whether the bottom ornament fits in the world's part of the window, left of a window whose left edge is `x`.
func ornament_fits_beside(viewport: Vector2, x: float) -> bool:
	var ornament: Control = ui.hud.ornament
	return is_instance_valid(ornament) and x >= ornament.get_combined_minimum_size().x + 2.0 * SIDE and viewport.x > 0.0

## How far the ornament moves from the window's centre for a window at `rect`: to the middle of the world's
## part of the window while the window is docked and the ornament fits there, otherwise nowhere.
func ornament_shift(rect: Rect2) -> float:
	var viewport := ui.get_viewport().get_visible_rect().size
	if not modal.visible or closing or ui.expanded or not ornament_fits_beside(viewport, rect.position.x):
		return 0.0
	return roundf(rect.position.x * 0.5 - viewport.x * 0.5)

func sync_ornament(animate: bool) -> void:
	ui.hud.slide_ornament(ornament_shift(target_rect()), animate)

## Whether the window is open and docked (not expanded): the world beside it stays in view.
func docked() -> bool:
	return modal.visible and not closing and not ui.expanded

# ---- resizing -------------------------------------------------------------------------------

## A strip on the window's left edge that drags its width; a slim grabber shows there while the pointer is near.
func build_handle(layer: Control) -> void:
	handle = Control.new()
	handle.name = "ResizeHandle"
	handle.mouse_filter = Control.MOUSE_FILTER_STOP
	handle.mouse_default_cursor_shape = Control.CURSOR_HSIZE
	handle.tooltip_text = "Drag to resize · double-click for the usual width"
	layer.add_child(handle)
	# The layer is the window's content box: reach out over the panel's padding to its edge.
	var pad := modal.get_theme_stylebox("panel").get_margin(SIDE_LEFT)
	var pad_v := modal.get_theme_stylebox("panel").get_margin(SIDE_TOP)
	handle.anchor_top = 0.0
	handle.anchor_bottom = 1.0
	handle.offset_left = -pad - HANDLE_WIDTH * 0.5
	handle.offset_right = -pad + HANDLE_WIDTH * 0.5
	handle.offset_top = -pad_v + Tokens.RADIUS_PANEL
	handle.offset_bottom = pad_v - Tokens.RADIUS_PANEL
	grabber = Panel.new()
	grabber.name = "Grabber"
	grabber.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var pill := StyleBoxFlat.new()
	pill.bg_color = Color(1, 1, 1, 0.55)
	pill.set_corner_radius_all(Tokens.CAPSULE)
	grabber.add_theme_stylebox_override("panel", pill)
	handle.add_child(grabber)
	grabber.anchor_left = 0.5
	grabber.anchor_right = 0.5
	grabber.anchor_top = 0.5
	grabber.anchor_bottom = 0.5
	grabber.offset_left = -2.0
	grabber.offset_right = 2.0
	grabber.offset_top = -22.0
	grabber.offset_bottom = 22.0
	grabber.modulate.a = 0.0
	handle.gui_input.connect(on_handle_input)

## The grabber says the edge can be dragged: faint while the pointer is over a docked window, clear on the edge
## itself, full while dragging, and gone otherwise. It eases there over a few frames (at once with Reduce Motion).
func update_grabber() -> void:
	var want := 0.0
	if handle.visible and docked():
		var mouse := modal.get_global_mouse_position()
		if dragging:
			want = 1.0
		elif handle.get_global_rect().has_point(mouse):
			want = 0.85
		elif modal.get_global_rect().grow(HANDLE_WIDTH).has_point(mouse):
			want = GRABBER_HINT
	var now := grabber.modulate.a
	if not is_equal_approx(now, want):
		grabber.modulate.a = want if Motion.reduced() or absf(want - now) < 0.02 else lerpf(now, want, 0.3)

func on_handle_input(event: InputEvent) -> void:
	var button := event as InputEventMouseButton
	if button and button.button_index == MOUSE_BUTTON_LEFT:
		if button.double_click:
			dragging = false
			widths.erase(ui.panel_placement)
			Settings.set_dock_width(ui.panel_placement, 0.0)
			retarget(true)
			sync_ornament(true)
		elif button.pressed:
			dragging = true
			drag_from = handle.get_global_mouse_position().x
			drag_width = modal.size.x
		else:
			dragging = false
			if widths.has(ui.panel_placement):
				Settings.set_dock_width(ui.panel_placement, widths[ui.panel_placement])
		handle.accept_event()
	elif event is InputEventMouseMotion and dragging:
		resize_to(drag_width + drag_from - handle.get_global_mouse_position().x)
		handle.accept_event()

## Docks the window at `width` (kept within dock_width()'s limits) at once, with the ornament following.
func resize_to(width: float) -> void:
	widths[ui.panel_placement] = width
	widths[ui.panel_placement] = dock_width(ui.get_viewport().get_visible_rect().size)
	kill_move()
	apply_rect(target_rect())
	sync_ornament(false)

## Moves the window to target_rect(): on a spring, or at once (`animated` false, or Reduce Motion).
func retarget(animated: bool) -> void:
	var to := target_rect()
	var from := Rect2(modal.position, modal.size)
	kill_move()
	if not animated or Motion.reduced() or (from.position.is_equal_approx(to.position) and from.size.is_equal_approx(to.size)):
		apply_rect(to)
		ui.hud.slide_ornament(ornament_shift(to), false)
		return
	rect_from = from
	rect_to = to
	moving_width = not is_equal_approx(from.size.x, to.size.x)
	# A page that will fit keeps its full width while the window grows to it: a scroll bar shown on the way
	# would narrow it, rewrap it and change the height being grown to.
	if fits_content() and fit_height > 0.0 and fit_height <= to.size.y + 0.5:
		scroll.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_SHOW_NEVER
	ui.hud.slide_ornament(ornament_shift(to), true)
	rect_tween = ui.create_tween()
	rect_tween.tween_method(step_rect, 0.0, 1.0, MOVE_SPRING * SETTLE)
	rect_tween.tween_callback(end_move)
	# The window answers in the same frame it is asked to move, not the next.
	rect_tween.custom_step(1.0 / 60.0)

func step_rect(t: float) -> void:
	var k := spring_progress(t, MOVE_SPRING)
	apply_rect(Rect2(rect_from.position.lerp(rect_to.position, k), rect_from.size.lerp(rect_to.size, k)))

## A move ended or was cut short: the width is settled and the page scrolls normally again.
func end_move() -> void:
	rect_tween = null
	moving_width = false
	if not fill:
		scroll.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_AUTO

func kill_move() -> void:
	if rect_tween:
		rect_tween.kill()
	end_move()

func apply_rect(rect: Rect2) -> void:
	# A page's wrapping text reports its unwrapped width until it is first laid out; the cap keeps that
	# moment from widening the window.
	modal.custom_maximum_size = rect.size
	modal.position = rect.position
	modal.size = rect.size
	modal_glass.sync_surface()

## A tween's linear progress `t` as SwiftUI's spring with this response (bounce 0), landing exactly on 1.
func spring_progress(t: float, response: float) -> float:
	return 1.0 if t >= 1.0 else Motion.spring(t, response, 0.0, response * SETTLE)
