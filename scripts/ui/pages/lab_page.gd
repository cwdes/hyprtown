extends RefCounted
## The Lab lead's Lab tab (DECISIONS 148): where the data project stands, from the Lab's record of its files
## (sidecar/agora_sidecar/lab.py, the `lab` message as scripts/sidecar_client.gd last heard it): the latest task, what
## changed since you looked, the board's cards with their sources and strings (E at a card on the lab's board opens it
## here), the records-request tracker with what the Mailman handed over, and the write-ups. Nothing here guesses; the
## offline test server's sample says SAMPLE.
##
##   The tab: LabPane > Scroll > column [LabStatus, SampleChip?, Task?, Changed, Card? (Back, Sources, Strings) |
##            Board (Card_<n> rows | NoBoard), Requests (Request_<n> rows | NoTracker), Findings, Rules]
const Tokens = preload("res://scripts/ui/tokens.gd")
const Kit = preload("res://scripts/ui/kit.gd")
const Records = preload("res://scripts/ui/records.gd")
const OWNER := "lab"
const CAPABILITY := "project.read"
const KIND_WORDS := {"person": "Person", "event": "Event", "pattern": "Pattern", "record": "Record",
	"place": "Place", "organization": "Organization", "document": "Document", "entity": "Entity"}

var ui: CanvasLayer
var box: VBoxContainer
## The card open on the tab ("" for the list).
var card_id := ""

func setup(owner_ui: CanvasLayer) -> void:
	ui = owner_ui
	ui.sidecar.lab_changed.connect(func(_lab): if on_screen(): fill())

## Opens the Lab tab of the Lab lead's page, at `card` when one is named; says why not when it hasn't joined.
func show_lab(card := "") -> void:
	if ui.world.contractor_record(OWNER).is_empty():
		ui.toast("The Lab lead hasn't joined yet: it comes in when the owner approves its charter change.")
		return
	card_id = card
	ui.show_contractor(OWNER, "lab")

func has_lab(contractor_id: String) -> bool:
	return ui.sidecar.charter_record(contractor_id).get("grants", {}).has(CAPABILITY)

func build_tab(parent: Control, _contractor_id: String) -> Control:
	box = ui.contractor_page.pane_column(parent, "LabPane")
	fill()
	return box.get_parent().get_parent()

func on_screen() -> bool:
	return is_instance_valid(box) and ui.current_view == "contractor" and ui.content.is_ancestor_of(box)

func fill() -> void:
	if not on_screen():
		return
	for child in box.get_children():
		box.remove_child(child)
		child.queue_free()
	var lab: Dictionary = ui.sidecar.lab
	var offline: bool = not ui.sidecar.is_ready()
	if lab.is_empty() or str(lab.get("state", "")) == "absent":
		if offline:
			ui.not_connected(box, "The lab is kept by %s, which isn't running. Start it to see the project." % Records.HELPER)
		else:
			Kit.status_line(box, str(lab.get("detail", "This Hyprtown server keeps no Project Lab yet.")), Tokens.OFFLINE).name = "LabStatus"
		return
	status(lab, offline)
	if not card_id.is_empty():
		card_view(lab)
		return
	task(lab)
	changed(lab, offline)
	board(lab)
	requests(lab)
	findings(lab)
	Kit.paragraph(box, "The Lab lead works from the project's own data and every claim names its source. A flag is not a finding: findings can be about real people and organizations, and say only what the data shows. It never contacts anyone, files a request or publishes; you do. Its tasks run on your own Claude Code subscription in a private copy of the project, and you approve each one and its exact change. Nothing is ever pushed.", "Caption").name = "Rules"

func status(lab: Dictionary, offline: bool) -> void:
	var project: Dictionary = lab.get("project", {}) if lab.get("project") is Dictionary else {}
	var line: HBoxContainer
	if offline:
		line = Kit.status_line(box, "%s isn't running: the project as last seen." % Records.HELPER, Tokens.OFFLINE)
	elif str(lab.get("state", "")) != "ready":
		line = Kit.status_line(box, str(lab.get("detail", "")), Tokens.NEEDS_YOU, "Callout", Tokens.PRIMARY)
	else:
		line = Kit.status_line(box, "%s · %s" % [project.get("name", "The project"), project.get("path", "")], Tokens.SUCCESS, "Callout", Tokens.PRIMARY)
	line.name = "LabStatus"
	var chips := Kit.flow(box, Tokens.CHIP_GAP)
	chips.name = "LabChips"
	if lab.get("sample", false):
		Kit.chip(chips, "Sample project (offline test server)", Tokens.OFFLINE,
			"Made-up data (data/lab_sample) so the lab can be tried offline. Nothing here is about a real person or business.")
	if project.get("registered", false):
		Kit.chip(chips, "Tasks can run", Tokens.SUCCESS, "The project is on the workspace allowlist you approved.")
	else:
		Kit.chip(chips, "Tasks wait for you", Tokens.NEEDS_YOU,
			"Claude Code tasks on the project need it on the workspace allowlist (workspace.PROJECTS), your change to approve.")
	if not offline:
		Kit.button(chips, "Look again", func(): ui.sidecar.lab_action("refresh"), "Small").name = "Refresh"

func task(lab: Dictionary) -> void:
	var run: Dictionary = lab.get("run", {}) if lab.get("run") is Dictionary else {}
	if run.is_empty():
		return
	var card := Kit.card(box)
	card.get_parent().name = "Task"
	Kit.label(card, "Latest task · on your Claude Code subscription", "Subhead")
	Kit.paragraph(card, str(run.get("title", "")), "Body", Tokens.PRIMARY)
	var status := str(run.get("status", ""))
	var words: String = str({"running": "In progress", "completed": "Finished", "failed": "Failed", "cancelled": "Cancelled",
		"interrupted": "Interrupted"}.get(status, status))
	var merge: Dictionary = run.get("merge", {}) if run.get("merge") is Dictionary else {}
	if not merge.is_empty():
		words = str(merge.get("detail", merge.get("status", "")))
	elif run.get("review") is Dictionary and not (run.get("review") as Dictionary).is_empty():
		words = "Waiting for your review in Work"
	elif status == "running" and str(run.get("lead_detail", "")) != "":
		words += " · " + str(run["lead_detail"])
	elif str(run.get("detail", "")) != "":
		words += " · " + str(run["detail"])
	Kit.paragraph(card, words, "Callout").name = "TaskState"

func changed(lab: Dictionary, offline: bool) -> void:
	var list: Array = lab.get("changed", [])
	var card := Kit.card(box)
	card.get_parent().name = "Changed"
	Kit.label(card, "Changed since you last looked", "Subhead")
	if list.is_empty():
		Kit.paragraph(card, "Nothing.", "Callout")
	for name in list.slice(0, 12):
		Kit.paragraph(card, "• " + str(name), "Caption", Tokens.PRIMARY)
	var commits: Array = (lab.get("project", {}) as Dictionary).get("commits", []) if lab.get("project") is Dictionary else []
	for commit in commits.slice(0, 4):
		Kit.paragraph(card, "%s · %s" % [Records.format_time(str(commit.get("at", ""))), commit.get("subject", "")], "Caption")
	if not list.is_empty() and not offline:
		var seen := Kit.button(card, "Mark as seen", func(): ui.sidecar.lab_action("seen"), "Small")
		seen.name = "MarkSeen"
		seen.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN

func board(lab: Dictionary) -> void:
	var data: Dictionary = lab.get("board", {}) if lab.get("board") is Dictionary else {}
	var cards: Array = data.get("cards", [])
	var card := Kit.card(box)
	card.get_parent().name = "Board"
	Kit.label(card, "The board · %d cards, %d strings" % [cards.size(), (data.get("strings", []) as Array).size()], "Subhead")
	if cards.is_empty():
		Kit.paragraph(card, "No board data yet: the project has no outputs/board.json.", "Callout").name = "NoBoard"
		return
	Kit.paragraph(card, "From %s, the project's own board data." % data.get("source", ""), "Caption")
	for index in cards.size():
		var item: Dictionary = cards[index]
		var row := Kit.row_button(card, "Card_%d" % index, func(): open_card(str(item.get("id", ""))), 52)
		var line := Kit.row_content(row)
		var words := Kit.column(line, 1)
		words.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		Kit.label(words, str(item.get("label", "")), "Body", Tokens.PRIMARY)
		Kit.paragraph(words, "%s · %s" % [KIND_WORDS.get(str(item.get("kind", "")), "Entity"), item.get("detail", "")], "Caption")
		row.accessibility_name = str(item.get("label", ""))

func open_card(id: String) -> void:
	card_id = id
	fill()

## One card: what it is, its sources, and each string to it with why it is there and its sources.
func card_view(lab: Dictionary) -> void:
	var data: Dictionary = lab.get("board", {}) if lab.get("board") is Dictionary else {}
	var back := Kit.button(box, "‹ The project", func():
		card_id = ""
		fill(), "Small")
	back.name = "Back"
	back.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	var found := {}
	var labels := {}
	for item in data.get("cards", []):
		labels[str(item.get("id", ""))] = str(item.get("label", ""))
		if str(item.get("id", "")) == card_id:
			found = item
	var card := Kit.card(box)
	card.get_parent().name = "Card"
	if found.is_empty():
		Kit.paragraph(card, "That card isn't on the board any more." if card_id != "" else "No card there: look straight at one and press E.", "Callout")
		return
	Kit.label(card, str(found.get("label", "")), "Subhead").autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	Kit.paragraph(card, "%s · %s" % [KIND_WORDS.get(str(found.get("kind", "")), "Entity"), found.get("detail", "")], "Caption")
	if found.get("kind", "") == "person":
		Kit.paragraph(card, "A person the project's data names. A card is a lead from those records, never a conclusion.", "Caption", Tokens.NEEDS_YOU)
	Kit.label(card, "Sources", "Callout")
	var sources := Kit.column(card, 2)
	sources.name = "Sources"
	for source in found.get("sources", []):
		Kit.paragraph(sources, "• " + source_words(source), "Caption", Tokens.PRIMARY).autowrap_mode = TextServer.AUTOWRAP_ARBITRARY
	var linked := Kit.column(card, 4)
	linked.name = "Strings"
	Kit.label(linked, "Strings", "Callout")
	for string in data.get("strings", []):
		var other := ""
		if str(string.get("from", "")) == card_id:
			other = str(string.get("to", ""))
		elif str(string.get("to", "")) == card_id:
			other = str(string.get("from", ""))
		else:
			continue
		Kit.paragraph(linked, "— %s: %s" % [labels.get(other, other), string.get("why", "")], "Body", Tokens.PRIMARY)
		for source in string.get("sources", []):
			Kit.paragraph(linked, "   " + source_words(source), "Caption")

static func source_words(source: Dictionary) -> String:
	if str(source.get("url", "")) != "":
		return str(source["url"])
	var where := str(source.get("file", ""))
	if str(source.get("row", "")) != "":
		where += ", row %s" % source["row"]
	if str(source.get("note", "")) != "":
		where += " (%s)" % source["note"]
	return where

func requests(lab: Dictionary) -> void:
	var foia: Dictionary = lab.get("foia", {}) if lab.get("foia") is Dictionary else {}
	var card := Kit.card(box)
	card.get_parent().name = "Requests"
	Kit.label(card, "Records requests", "Subhead")
	if not foia.get("found", false):
		Kit.paragraph(card, "No tracker yet: the project has no docs/requests/README.txt.", "Callout").name = "NoTracker"
		return
	for item in foia.get("items", []):
		var line := Kit.column(card, 1)
		line.name = "Request_" + str(item.get("number", ""))
		Kit.label(line, "#%s %s · %s" % [item.get("number", ""), item.get("agency", ""), item.get("state", "")], "Body", Tokens.PRIMARY)
		var bits := PackedStringArray()
		if str(item.get("sent_on", "")) != "":
			bits.append("sent " + str(item["sent_on"]))
		if str(item.get("ref", "")) != "":
			bits.append("ref " + str(item["ref"]))
		if str(item.get("next_date", "")) != "":
			bits.append("next date " + str(item["next_date"]))
		Kit.paragraph(line, " · ".join(bits) if not bits.is_empty() else str(item.get("status", "")), "Caption")
		for update in item.get("received", []):
			Kit.paragraph(line, "   From the Mailman, %s: %s" % [update.get("date", ""), update.get("summary", "")], "Caption", Tokens.PRIMARY)
	for next in foia.get("next", []):
		Kit.paragraph(card, "Next: " + str(next), "Caption")

func findings(lab: Dictionary) -> void:
	var list: Array = lab.get("findings", [])
	if list.is_empty():
		return
	var card := Kit.card(box)
	card.get_parent().name = "Findings"
	Kit.label(card, "Write-ups", "Subhead")
	for item in list.slice(0, 8):
		Kit.paragraph(card, "%s · %s" % [item.get("date", ""), item.get("title", "")], "Body", Tokens.PRIMARY)
		if str(item.get("status", "")) != "":
			Kit.paragraph(card, str(item["status"]), "Caption")
