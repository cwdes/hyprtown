extends CanvasLayer
## The 2D interface's coordinator: the shared nodes, the public API the world, tools and tests use, and the
## routing of Agora server events to the modules in scripts/ui/, which build everything on screen.
## Permissions are drawn only from the sidecar's charter, the same records it enforces.
const GlassSurface = preload("res://scripts/glass_surface.gd")
const Tokens = preload("res://scripts/ui/tokens.gd")
const Kit = preload("res://scripts/ui/kit.gd")
const UiTheme = preload("res://scripts/ui/theme.gd")
const Records = preload("res://scripts/ui/records.gd")
const Shell = preload("res://scripts/ui/shell.gd")
const Settings = preload("res://scripts/ui/settings.gd")
const Chrome = preload("res://scripts/ui/chrome.gd")
const ChatView = preload("res://scripts/ui/chat_view.gd")
const DirectoryPage = preload("res://scripts/ui/pages/directory.gd")
const OrgPage = preload("res://scripts/ui/pages/org.gd")
const PermissionsPage = preload("res://scripts/ui/pages/permissions.gd")
const ContractorPage = preload("res://scripts/ui/pages/contractor.gd")
const ApprovalsPage = preload("res://scripts/ui/pages/approvals.gd")
const ArtifactPages = preload("res://scripts/ui/pages/artifacts.gd")
const MailPages = preload("res://scripts/ui/pages/mail.gd")
const LabPage = preload("res://scripts/ui/pages/lab_page.gd")
const AboutPage = preload("res://scripts/ui/pages/about.gd")
const SincePage = preload("res://scripts/ui/pages/since.gd")
const TalkPage = preload("res://scripts/ui/pages/talk.gd")
const BoardPage = preload("res://scripts/ui/pages/board.gd")
const JobsPage = preload("res://scripts/ui/pages/jobs.gd")
const WorkPage = preload("res://scripts/ui/pages/work.gd")
const CouncilPage = preload("res://scripts/ui/pages/council.gd")
const MemberPage = preload("res://scripts/ui/pages/member.gd")
const ExplainerPage = preload("res://scripts/ui/pages/explainer.gd")
const ControlsSheet = preload("res://scripts/ui/controls_sheet.gd")
const ServerView = preload("res://scripts/ui/pages/server.gd")
const BrowserPage = preload("res://scripts/ui/pages/browser.gd")
const ChartPage = preload("res://scripts/ui/pages/chart_page.gd")
## Where the glass is lit from when the scene has no sun to go by: the upper left.
const DEFAULT_LIGHT := Vector2(-0.55, -0.83)

var world: Node3D
var sidecar: Node
## Full-screen parent of every control; carries the theme.
var root: Control
## The window, its scroll and the column pages fill (built by the shell).
var modal: PanelContainer
var scroll: ScrollContainer
var content: VBoxContainer
var status_chip: Label
var identity_panel: PanelContainer
var approvals_button: Button
## Chrome that photo mode hides and that must stay on screen at every size.
var chrome: Array[Control] = []
## Every glass surface, so photo mode and Reduce Transparency reach all of them.
var surfaces: Array[ColorRect] = []
## The scene's light as the glass catches it (update_glass_light()): screen space, y down, towards the light.
var glass_light := DEFAULT_LIGHT
var glass_light_color := Color(1.0, 0.98, 0.95)
var expanded := false
var photo_mode := false
var reduced_transparency := false
var panel_placement := "dock"
## The open panel, so live sidecar updates can redraw it in place.
var current_view := ""
## The last status message shown, whatever shows it.
var last_toast := ""

var shell: Shell
var hud: Chrome
var chat: ChatView
var directory_page: DirectoryPage
var org_page: OrgPage
## Trust levels and daily budgets, the directory's Permissions tab (DECISIONS 140).
var permissions_page: PermissionsPage
var contractor_page: ContractorPage
var approvals_page: ApprovalsPage
var artifact_pages: ArtifactPages
## The Lab lead's Lab tab: the data project, its board's cards and sources, the records requests (lab_page.gd).
var lab_page: LabPage
var mail_pages: MailPages
var about_page: AboutPage
var since_page: SincePage
## Threads between agents (DECISIONS 142), retired for the board: kept readable for links to old threads.
var talk_page: TalkPage
## The task board, the directory's third tab (scripts/ui/pages/board.gd, DECISIONS 201).
var board_page: BoardPage
## A job's parts (its outcome, steps, live actions), drawn on the Work page's job page (scripts/ui/pages/jobs.gd, 159).
var jobs_page: JobsPage
## Work: what needs you, what's under way and what came back, and one page per job (scripts/ui/pages/work.gd, 248).
var work_page: WorkPage
## The owner's council: its members, its sessions and their outcomes (DECISIONS 189).
var council_page: CouncilPage
## One member of the council, talked with alone in the council hall (DECISIONS 195).
var member_page: MemberPage
## An explainer's 2D twin (scripts/ui/pages/explainer.gd).
var explainer_page: ExplainerPage
var controls_sheet: ControlsSheet
## The user's own web browser, on the world browser in the owner's profile (scripts/ui/pages/browser.gd).
var browser_page: BrowserPage
## A chart card opened large (scripts/ui/pages/chart_page.gd); Esc comes back to where it was.
var chart_page: ChartPage
## The Agora server's own status and controls (About), Start on the offline cards, and its log.
var server_view: ServerView

## The conversation on screen lives in `chat`; these read it for the world, tools and tests.
var chat_contractor: String:
	get: return chat.contractor if chat else ""
	set(value):
		if chat:
			chat.contractor = value
var chat_input: Control:
	get: return chat.input
var chat_log: Control:
	get: return chat.log
var pending_request: String:
	get: return chat.pending_request
var pending_label: Control:
	get: return chat.pending_label
var memory_label: Label:
	get: return chat.memory_label
var history_loaded: bool:
	get: return chat.history_loaded

func setup(owner_world: Node3D) -> void:
	world = owner_world
	sidecar = world.sidecar
	apply_ui_scale()
	get_window().dpi_changed.connect(apply_ui_scale)
	get_window().size_changed.connect(apply_ui_scale)
	Tokens.high_contrast = Tokens.increase_contrast()
	# One copy of the world; panels do not recursively blur other UI.
	var backbuffer := BackBufferCopy.new()
	backbuffer.name = "WorldBackdropCopy"
	backbuffer.copy_mode = BackBufferCopy.COPY_MODE_VIEWPORT
	add_child(backbuffer)
	hud = Chrome.new()
	hud.name = "Chrome"
	add_child(hud)
	root = Control.new()
	root.name = "SpatialInterface"
	root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.theme = UiTheme.make_theme(Tokens.high_contrast)
	add_child(root)
	chat = ChatView.new()
	directory_page = DirectoryPage.new()
	org_page = OrgPage.new()
	permissions_page = PermissionsPage.new()
	contractor_page = ContractorPage.new()
	approvals_page = ApprovalsPage.new()
	artifact_pages = ArtifactPages.new()
	mail_pages = MailPages.new()
	lab_page = LabPage.new()
	about_page = AboutPage.new()
	since_page = SincePage.new()
	talk_page = TalkPage.new()
	board_page = BoardPage.new()
	jobs_page = JobsPage.new()
	work_page = WorkPage.new()
	council_page = CouncilPage.new()
	member_page = MemberPage.new()
	explainer_page = ExplainerPage.new()
	controls_sheet = ControlsSheet.new()
	browser_page = BrowserPage.new()
	chart_page = ChartPage.new()
	for module in [chart_page, chat, directory_page, org_page, permissions_page, contractor_page, approvals_page, artifact_pages, mail_pages, lab_page, about_page, since_page, explainer_page, controls_sheet, browser_page, talk_page, board_page, jobs_page, work_page, council_page, member_page]:
		module.setup(self)
	# Chrome first, then the window, then overlays that must draw above the window.
	hud.setup(self)
	shell = Shell.new()
	shell.setup(self)
	hud.setup_overlays()
	sidecar.state_changed.connect(on_sidecar_state)
	sidecar.received.connect(chat.on_message)
	sidecar.charter_changed.connect(on_charter_changed)
	sidecar.approvals_changed.connect(on_approvals_changed)
	# What agents did on their own at "Do and tell me" (DECISIONS 140): the inbox and the digest list it.
	sidecar.reports_changed.connect(func(_reports: Dictionary):
		if current_view in ["work", "job", "since"]:
			refresh_view())
	sidecar.questions_changed.connect(func(_questions: Dictionary):
		if current_view in ["org", "work", "job", "decisions"]:
			refresh_view())
	sidecar.run_changed.connect(contractor_page.on_run)
	sidecar.preview_changed.connect(func(preview: Dictionary): toast(preview.get("detail", "")))
	server_view = ServerView.new()
	server_view.setup(self)
	# Starting the server, and its API key, change what the capsule and the chat's caption say.
	world.agora_server.changed.connect(func():
		hud.on_state(sidecar.state)
		chat.refresh_controls())
	sidecar.server_changed.connect(func(_server: Dictionary): chat.refresh_controls())
	on_sidecar_state(sidecar.state, "")

# ---- pages -----------------------------------------------------------------------

func show_directory(animate: bool = true) -> void:
	directory_page.show_directory(animate)

func show_charter(animate: bool = true) -> void:
	directory_page.show_charter(animate)

## How much each agent may do on its own, and its daily budget: the directory's Permissions tab.
func show_permissions(animate: bool = true) -> void:
	permissions_page.show(animate)

## Who reports to whom, the directory's Org tab.
func show_org(animate: bool = true) -> void:
	org_page.show(animate)

## The task board (the directory's Board tab); with an id, that item whole with its log.
func show_board(animate: bool = true) -> void:
	board_page.show(animate)

func show_board_item(item_id: String, animate: bool = true) -> void:
	board_page.show_item(item_id, animate)

## Threads between agents (retired for the board; old threads still open); with an id, that thread whole.
func show_talk(animate: bool = true) -> void:
	talk_page.show(animate)

func show_thread(thread_id: String, animate: bool = true) -> void:
	talk_page.show_thread(thread_id, animate)

## The owner's council (DECISIONS 189); with an id, that session whole.
func show_council(animate: bool = true) -> void:
	council_page.show(animate)

func show_council_session(session_id: String, animate: bool = true) -> void:
	council_page.show_session(session_id, animate)

## One member of the council, alone (DECISIONS 195): E near its body in the council hall. The page grows out of the
## body it was opened from.
func show_member(member_id: String, animate: bool = true) -> void:
	if not modal.visible and shell.origin == null and world != null and world.get("council_residents") != null:
		var member = world.council_residents.members.get(member_id)
		if member != null:
			shell.grow_from(member.body)
	member_page.show(member_id, animate)

## Work (scripts/ui/pages/work.gd): what needs you, what's under way and what came back. `focus` is a card, question or
## job to bring into view (a courier's envelope opens here with its card in view; a job's id opens its page).
func show_work(animate: bool = true, focus: String = "") -> void:
	work_page.show(animate, focus)

## Approvals are Work's first part, Needs you: every way in that asked for Approvals opens Work there.
func show_approvals(animate: bool = true, focus: String = "") -> void:
	work_page.show(animate, focus)

## One job whole: where it stands, the answer first, what changed, your words, how it went, its log.
func show_job(job_id: String, animate: bool = true) -> void:
	work_page.show_job(job_id, animate)

## `tab` is "chat", "work" or "profile"; it is optional so `show_contractor.bind(id)` keeps working.
## Whose window is open now (its chat, its work, its profile), or "": the nameplates go quiet for it.
func talking_to() -> String:
	return chat_contractor if world != null and world.player != null and world.player.panel_open else ""

func show_contractor(contractor_id: String, tab: String = "chat") -> void:
	# An agent's page grows out of its body, wherever it was opened from (E, its name said aloud), when nothing else
	# already says where (a courier's envelope).
	if not modal.visible and shell.origin == null and world != null:
		shell.grow_from(world.bodies.get(contractor_id))
	contractor_page.show(contractor_id, tab)

func show_artifact(run_id: String, artifact_id: String, back: Callable = Callable()) -> void:
	artifact_pages.show_artifact(run_id, artifact_id, back)

func show_review() -> void:
	artifact_pages.show_review()

## The Mailman's Mail tab: the inbox sorted, and tidy-ups to propose.
func show_mail() -> void:
	mail_pages.show_mail()

## The Lab lead's Lab tab, at a card of the board when one is named (E at the lab's board).
func show_lab(card := "") -> void:
	lab_page.show_lab(card)

func show_about() -> void:
	about_page.show()

## What happened while you were away, from the Agora server's records (scripts/away.gd keeps it).
func show_since(animate: bool = true) -> void:
	since_page.show(animate)

## Jobs live on Work now: with a job's id, its page; without, Work.
func show_jobs(animate: bool = true, focus: String = "") -> void:
	if focus != "":
		work_page.show_job(focus, animate)
	else:
		work_page.show(animate)

## An explainer as a page: the 2D twin of the object on its maker's table (the same `explainer` message).
func show_explainer(message: Dictionary, animate: bool = true) -> void:
	explainer_page.show(message, animate)

func show_controls() -> void:
	controls_sheet.show()

## The user's own web browser (B, or Browser on the ornament).
func show_browser() -> void:
	browser_page.show()

## A chart card large in the window (⤢ on a card); `back` is where ‹ and Esc return to.
func show_chart(chart_id: String, place: String, back: Callable = Callable()) -> void:
	chart_page.show(chart_id, place, back)

## The Agora server's log in the reader; `back` is where ‹ returns to.
func show_server_log(back: Callable = Callable()) -> void:
	server_view.show_log(back)

## "Not connected", for a page whose records live in the Agora server, with Start under it.
func not_connected(parent: Node, body: String) -> VBoxContainer:
	var card := Kit.not_connected(parent, body)
	Kit.paragraph(card, Records.OFFLINE_WHY, "Caption", Tokens.SECONDARY).name = "OfflineWhy"
	server_view.start_row(card)
	return card

func preview_light() -> void:
	artifact_pages.preview_light()

func restore_light() -> void:
	artifact_pages.restore_light()

## In a preview window: says plainly that this is a sandboxed copy with the change, not the user's world.
func show_preview_banner(title: String) -> void:
	hud.show_preview_banner(title)

## Redraw the open panel after a sidecar update, keeping the reader's place.
func refresh_view() -> void:
	if not modal.visible:
		return
	var offset := scroll.scroll_vertical
	match current_view:
		"directory": show_directory(false)
		"charter": show_charter(false)
		"org": show_org(false)
		"permissions": show_permissions(false)
		"talk": show_talk(false)
		"board": show_board(false)
		"approvals", "work": show_work(false)
		"job": work_page.show_job(work_page.job_id, false)
		"decisions": work_page.show_decisions(false)
		"since": show_since(false)
		"council": show_council(false)
		_:
			if current_view.begins_with("member:"):
				member_page.show(current_view.trim_prefix("member:"), false)
			else:
				return
	await get_tree().process_frame
	scroll.scroll_vertical = offset

func close_panel(animate: bool = true) -> void:
	shell.close(animate)

## Esc steps back one level: an expanded window returns to its dock first (as leaving fullscreen does), a docked one
## closes (a chat keeps its draft).
func escape() -> void:
	if modal.visible and current_view == "chart":
		chart_page.go_back()  # a chart opened large returns to its card
	elif modal.visible and expanded and shell.expand_button.visible:
		toggle_focus()
	else:
		close_panel()

func finish_transitions() -> void:
	shell.finish()
	prune_surfaces()
	for surface in surfaces:
		surface.sync_surface()

## Expand / Compact.
func toggle_focus() -> void:
	shell.toggle_expanded()

# ---- actions ---------------------------------------------------------------------

func submit_chat() -> void:
	chat.submit()

func try_change(run_id: String) -> void:
	toast("Opening the change in a sandboxed window…" if sidecar.try_change(run_id)
		else "The Hyprtown server is offline, so the change can't be opened.")

func start_sample(contractor_id: String) -> void:
	contractor_page.start_sample(contractor_id)

func artifact_of(run: Dictionary, kind: String) -> Dictionary:
	return Records.artifact_of(run, kind)

func connection_summary() -> String:
	return Records.connection_summary(sidecar)

## A short status message; `action` adds a button that runs it. `key` names the record it is about
## ("approval:<id>"), so the toast goes when that record is decided (scripts/ui/toasts.gd dismiss_where()).
func toast(text: String, action_text: String = "", action: Callable = Callable(), seconds: float = 4.0, key: String = "") -> void:
	last_toast = text
	# At a screen the screen's overlay has what needs you, and the rest waits for you to leave it (screen_use.gd).
	var screen_use = world.get("screen_use") if world != null else null
	if screen_use != null and screen_use.in_use() and screen_use.takes_toast(text, action_text, action, seconds, key):
		return
	hud.toast(text, action_text, action, seconds, key)

# ---- view state ------------------------------------------------------------------

## The interface is laid out in points at the display's scale (DECISIONS 39), times its size: Auto (the default) keeps
## one canvas px per point up to a window about 1100 points tall and grows in eighths from there, to at most half as large
## again (a maximized 1440p window at scale 1 draws it at 125 %), so text and controls keep their size against the world on
## a big screen; the "?" sheet's Interface size fixes it instead (Settings.ui_size()). 3D still renders at the window's
## full resolution.
const AUTO_UI_HEIGHT := 1100.0
const MAX_UI_SIZE := 1.5

static func auto_ui_size(window_points: Vector2) -> float:
	return clampf(floorf(window_points.y / AUTO_UI_HEIGHT * 8.0) / 8.0, 1.0, MAX_UI_SIZE)

## The size the interface is drawn at now (1.0 is one canvas px per point).
func ui_size() -> float:
	var chosen := Settings.ui_size()
	if chosen > 0.0:
		return chosen
	var screen := DisplayServer.screen_get_scale() if DisplayServer.get_name() != "headless" else 1.0
	return auto_ui_size(Vector2(get_window().size) / maxf(screen, 0.01))

func apply_ui_scale() -> void:
	# Headless runs (tests, tools) have no display to match and a 64 px window; they keep the project's
	# 1440x900 canvas.
	if DisplayServer.get_name() == "headless":
		return
	var window := get_window()
	var factor := DisplayServer.screen_get_scale() * ui_size()
	if window.content_scale_size != Vector2i.ZERO:
		window.content_scale_size = Vector2i.ZERO
	if not is_equal_approx(window.content_scale_factor, factor):
		window.content_scale_factor = factor

## A glass surface behind `target`, which must be a child of a plain Control such as `root` (a container
## would lay the glass out itself). `kind` is "panel" or "capsule" (small glass, a little more opaque).
func add_glass(target: Control, radius: float, kind: String = "panel") -> ColorRect:
	var surface := GlassSurface.new()
	surface.attach(target, radius, kind)
	surface.set_reduced_transparency(reduced_transparency)
	surface.set_high_contrast(Tokens.high_contrast)
	surface.set_light(glass_light, glass_light_color)
	surfaces.append(surface)
	return surface

func prune_surfaces() -> void:
	surfaces.assign(surfaces.filter(func(surface): return is_instance_valid(surface) and not surface.is_queued_for_deletion()))

## The glass catches the scene's light: the sun's direction as the camera sees it, in screen space, and its colour
## softened towards white so the glass stays neutral. It is held to come from above (glass lit from underneath
## reads as a mistake) and leans towards the upper left, so the rim does not swing about as the player turns.
## The chrome calls this a few times a second.
func update_glass_light() -> void:
	var sun: DirectionalLight3D = world.get_sun() if world != null and world.has_node("Environment/Sun") else null
	var camera := get_viewport().get_camera_3d()
	var direction := DEFAULT_LIGHT
	var color := Color(1.0, 0.98, 0.95)
	if sun != null and camera != null and sun.visible:
		# A directional light shines along its -Z: towards it is +Z, here in the camera's frame.
		var towards := camera.global_transform.basis.inverse() * sun.global_transform.basis.z
		var screen := Vector2(towards.x, -towards.y)
		if screen.length() > 0.05:
			screen = screen.normalized()
			screen.y = minf(screen.y, -0.35)
			direction = DEFAULT_LIGHT.lerp(screen.normalized(), 0.65).normalized()
		color = Color(1.0, 0.98, 0.95).lerp(sun.light_color, 0.35)
	if direction.is_equal_approx(glass_light) and color.is_equal_approx(glass_light_color):
		return
	glass_light = direction
	glass_light_color = color
	prune_surfaces()
	for surface in surfaces:
		surface.set_light(direction, color)

func set_reduced_transparency(enabled: bool) -> void:
	reduced_transparency = enabled
	prune_surfaces()
	for surface in surfaces:
		surface.set_reduced_transparency(enabled)

## Photo mode (F8): the world alone, with every panel and all chrome hidden.
func set_photo_mode(enabled: bool) -> void:
	photo_mode = enabled
	if enabled and is_instance_valid(modal):
		close_panel(false)
	hud.set_photo_mode(enabled)
	if world != null and world.get("notices") != null:
		world.notices.on_photo_mode(enabled)

# ---- Agora server events ------------------------------------------------------------

func on_sidecar_state(state: String, _detail: String) -> void:
	hud.on_state(state)
	chat.on_state(state)
	refresh_view()

func on_charter_changed(_charter: Dictionary) -> void:
	contractor_page.on_charter()
	refresh_view()

func on_approvals_changed(approvals: Dictionary) -> void:
	hud.on_approvals(approvals)
	refresh_view()
