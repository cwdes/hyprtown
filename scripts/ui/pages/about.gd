extends RefCounted
## About: what this build does and does not do, the connection as it stands, and where the controls and
## settings live now (the "?" sheet). It says only what the build really does.
const Tokens = preload("res://scripts/ui/tokens.gd")
const Kit = preload("res://scripts/ui/kit.gd")
const PhoneSection = preload("res://scripts/ui/pages/phone.gd")
const GenesisSection = preload("res://scripts/ui/pages/genesis.gd")
const BuilderSection = preload("res://scripts/ui/pages/builder.gd")
const ModelsSection = preload("res://scripts/ui/pages/models.gd")
const SecContactSection = preload("res://scripts/ui/pages/sec_contact.gd")

var ui: CanvasLayer
## Genesis messaging your phone: its own section, which follows the server's reports in place.
var phone := PhoneSection.new()
## Genesis' own model calls today and their daily caps: its own section, which follows the server's reports in place.
var genesis := GenesisSection.new()
## Builder's engine (your Claude Code or the API) and its caps: its own section, which follows the server's reports.
var builder := BuilderSection.new()
## Which model each agent uses for chats and background work: its own section, which follows the server's reports.
var models := ModelsSection.new()
## The SEC contact email EDGAR needs: its own section, which follows the server's reports.
var sec_contact := SecContactSection.new()
var connection_dot: Panel
var connection_text: Label

func setup(owner_ui: CanvasLayer) -> void:
	ui = owner_ui
	phone.setup(owner_ui)
	genesis.setup(owner_ui)
	builder.setup(owner_ui)
	models.setup(owner_ui)
	sec_contact.setup(owner_ui)
	# The connection can change while About is open: it follows rather than going stale (a frame later,
	# once the identity capsule has taken in the new state).
	ui.sidecar.state_changed.connect(func(_state: String, _detail: String): update_connection.call_deferred())

## `back` shows ‹ to return where About was opened from (the "?" sheet opens it this way).
func show(back: Callable = Callable()) -> void:
	ui.shell.begin("About Hyprtown", {"subtitle": "A place for useful work", "view": "about", "back": back})
	# Sections sit further apart than the lines within them.
	var content := Kit.column(ui.content, 20)
	Kit.paragraph(content, "Contractors with lasting identities, each in its own place with its own memory, doing useful work within what the charter lets it do. A spatial way into your work, not a replacement for readable tools.")
	# What this build does, in short paragraphs by who does it, rather than one block.
	var build := section(content, "This build")
	build.add_theme_constant_override("separation", 8)
	Kit.paragraph(build, "The Mason does real, approved work on this repository: it proposes a task, helpers change the code on a private branch inside a sandbox, and nothing merges until you approve that exact commit. A scripted sample shows the same flow without a model.")
	Kit.paragraph(build, "When the Mason needs a decision only you can make, it asks Genesis, who answers it, tells the Mason to use its judgment, or brings the question to you, in the world or on your phone; Genesis also leaves a short note at each task's milestones, within daily limits you set below. After the Mason's merges you're asked whether to publish them to GitHub (fast-forward only) or to merge GitHub's newer work in first; every push and merge waits for your OK.")
	Kit.paragraph(build, "The Mailman sorts the Gmail inbox you set up and keeps track of your public-records requests.")
	Kit.paragraph(build, "While you're away, Genesis messages your phone about what needs you, and you can decide the cards it offers buttons for from there; you can text it, and each morning it sends a short brief from the records.")
	Kit.paragraph(build, "The Org tab shows who reports to whom: requests for help go up to Genesis, and only Genesis contacts you. Every contractor talks through the local Hyprtown server and keeps a private memory notebook. The Browser (B) is your own web browser in a panel: a headless Chrome on this computer with a profile of its own, which no contractor can use or see; downloads and file uploads are off for now.")
	var connection := section(content, "Connection")
	var line := Kit.row(connection, 8)
	line.name = "Connection"
	# The same colour as the identity capsule's dot (live, test model, offline or preview), level with
	# the first line of the summary however many lines it wraps to.
	var holder := Control.new()
	holder.custom_minimum_size = Vector2(8, 16)
	holder.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	holder.mouse_filter = Control.MOUSE_FILTER_IGNORE
	line.add_child(holder)
	connection_dot = Kit.status_dot(holder, ui.hud.status_color(), 8)
	connection_dot.position.y = 4
	connection_text = Kit.paragraph(line, ui.connection_summary(), "Callout")
	connection_text.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	phone.build(content)
	genesis.build(content)
	builder.build(content)
	models.build(content)
	sec_contact.build(content)
	section(content, "Not connected yet", "Voice, remote jobs and any account beyond publishing to your own GitHub repository when you approve each push, the Gmail inbox you set up (which tidies only what you approve) and messages with your phone through a Telegram bot of your own. Capabilities marked “not built yet” in the charter are exactly that.")
	section(content, "Privacy", "Conversations and memory notebooks stay on this computer in ~/.agent-agora, never in the repository. A message you have not sent yet is kept in memory only. What you sign in to in the Browser is kept in ~/.agent-agora/browser, apart from your own Chrome.")
	var controls := Kit.button(content, "Controls and settings  ?", ui.show_controls, "Small")
	controls.name = "ControlsLink"
	controls.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	# The server's own status and controls, under the connection line: when it started and on what code, its API
	# key, the login item, Restart when idle and its log, or Start (scripts/ui/pages/server.gd follows them in place).
	ui.server_view.build(connection)

func update_connection() -> void:
	if ui.current_view != "about" or not is_instance_valid(connection_text):
		return
	connection_text.text = ui.connection_summary()
	(connection_dot.get_theme_stylebox("panel") as StyleBoxFlat).bg_color = ui.hud.status_color()

## A heading and, optionally, a paragraph under it; returns the section's column.
func section(parent: Node, title: String, body: String = "") -> VBoxContainer:
	var column := Kit.column(parent, 4)
	Kit.label(column, title, "Subhead")
	if body != "":
		Kit.paragraph(column, body)
	return column
